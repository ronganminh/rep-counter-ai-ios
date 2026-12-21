-- Admin (L-D73): contract, no access for anon / authenticated, append-only
-- audit log, rate limit, list / detail / overview, credits, seed history.
\set ON_ERROR_STOP 1
begin;

\set admin_contract `cat "$CONTRACTS_DIR/admin_api.json"`
select set_config('t.contract', :'admin_contract', false);
select test.check_contract(current_setting('t.contract')::jsonb,
  'functions', 'service_role', array['anon', 'authenticated']);

do $$
declare t text;
begin
  foreach t in array array['public.admin_users', 'public.admin_audit_log',
                           'public.admin_api_calls'] loop
    assert (select relrowsecurity from pg_class where oid = t::regclass),
      format('%s: RLS off', t);
    assert not has_table_privilege('anon', t, 'select'), t;
    assert not has_table_privilege('anon', t, 'insert'), t;
    assert not has_table_privilege('authenticated', t, 'select'), t;
    assert not has_table_privilege('authenticated', t, 'insert'), t;
    assert not has_table_privilege('authenticated', t, 'update'), t;
    assert not has_table_privilege('authenticated', t, 'delete'), t;
  end loop;
  -- Nobody may change or remove audit rows, not even the service role.
  assert not has_table_privilege('service_role', 'public.admin_audit_log', 'update');
  assert not has_table_privilege('service_role', 'public.admin_audit_log', 'delete');
  assert has_table_privilege('service_role', 'public.admin_audit_log', 'insert');
  -- Only SQL adds admins; the service role may read them (admin-api).
  assert has_table_privilege('service_role', 'public.admin_users', 'select');
  assert not has_table_privilege('service_role', 'public.admin_users', 'update');
end $$;

select test.new_user('owner@example.com') as adm \gset
select test.new_user('user1@example.com') as u1 \gset
select test.new_user('tester1@repcoach-ai.duckdns.org') as t1 \gset
select test.new_user('tester7@repcoach-ai.duckdns.org') as t7 \gset
select test.new_user('reviewer-apple@repcoach-ai.duckdns.org') as rv \gset
select set_config('t.adm', :'adm', false), set_config('t.u1', :'u1', false),
       set_config('t.t1', :'t1', false);
insert into public.admin_users (user_id) values (:'adm');
update auth.users set raw_app_meta_data = '{"provider":"google"}',
  last_sign_in_at = now() where id = :'u1';

-- A signed-in user (even the admin, through PostgREST) sees nothing.
select test.as_user(:'adm');
do $$
begin
  assert test.error_of('select * from public.admin_users') = '42501';
  assert test.error_of('select * from public.admin_audit_log') = '42501';
  assert test.error_of(format(
    'insert into public.admin_users (user_id) values (%L)',
    current_setting('t.u1'))) = '42501';
  assert test.error_of('select public.admin_overview()') = '42501';
  assert test.error_of('select public.admin_list_users(null, null, 10, 0)') = '42501';
  assert test.error_of(format('select public.admin_credit_adjust(%L, 5, false)',
    current_setting('t.adm'))) = '42501';
  assert test.error_of(format(
    'select public.admin_seed_history(%L, ''[]'', ''[]'')',
    current_setting('t.adm'))) = '42501';
end $$;
reset role;

select test.as_anon();
do $$
begin
  assert test.error_of('select * from public.admin_users') = '42501';
  assert test.error_of('select public.admin_overview()') = '42501';
end $$;
reset role;

-- Service role (admin-api).
select test.as_service();
insert into public.admin_audit_log (admin_id, action, target_user_id, detail)
values (:'adm', 'user.ban', :'u1', '{}');
do $$
begin
  assert (select count(*) from public.admin_audit_log) = 1;
  -- Append-only.
  assert test.error_of('update public.admin_audit_log set action = ''x''') = '42501';
  assert test.error_of('delete from public.admin_audit_log') = '42501';
  -- A bad action name is refused.
  assert test.error_of(format(
    'insert into public.admin_audit_log (admin_id, action) values (%L, ''DROP'')',
    current_setting('t.adm'))) = '23514';
end $$;
reset role;
-- The trigger holds even for the owner.
do $$
begin
  assert test.error_of('delete from public.admin_audit_log') = '42501';
  assert test.error_of('truncate public.admin_audit_log') = '42501';
end $$;

-- One-year retention: only purge_admin_audit_log deletes, only old rows.
insert into public.admin_audit_log (admin_id, action, target_user_id, created_at)
values (:'adm', 'user.ban', :'u1', now() - interval '366 days');
do $$
begin
  assert public.purge_admin_audit_log() = 1, 'old row not purged';
  assert (select count(*) from public.admin_audit_log) = 1, 'recent row purged';
  assert test.error_of('select public.purge_admin_audit_log(interval ''30 days'')') = '22023';
  -- The bypass does not outlive the purge.
  assert test.error_of('delete from public.admin_audit_log') = '42501';
end $$;
select test.as_service();
do $$
begin
  assert test.error_of('select public.purge_admin_audit_log()') = '42501';
end $$;
reset role;

select test.as_service();
-- Rate limit: 3 per minute of which 1 write.
do $$
declare a uuid := current_setting('t.adm')::uuid;
begin
  assert public.admin_rate_hit(a, true, 3, 1);
  assert not public.admin_rate_hit(a, true, 3, 1), 'second write allowed';
  assert public.admin_rate_hit(a, false, 3, 1);
  assert public.admin_rate_hit(a, false, 3, 1);
  assert not public.admin_rate_hit(a, false, 3, 1), 'fourth call allowed';
  -- Another admin has their own budget.
  assert public.admin_rate_hit(current_setting('t.u1')::uuid, true, 3, 1);
end $$;

-- Account creation count and tester numbers.
insert into public.admin_audit_log (admin_id, action, target_user_id)
values (:'adm', 'user.create', :'t1'), (:'adm', 'user.create', :'t7');
do $$
begin
  assert public.admin_created_last_hour(current_setting('t.adm')::uuid) = 2;
  assert public.admin_tester_numbers() = array[1, 7],
    public.admin_tester_numbers()::text;
end $$;

-- Credits: add, set (after this week's allowance), bad values.
do $$
declare u uuid := current_setting('t.u1')::uuid;
begin
  -- This week's allowance (10) is granted first, as the app would.
  assert public.admin_credit_adjust(u, 5, false) = 15;
  assert public.admin_credit_adjust(u, 3, true) = 3;
  assert test.error_of(format('select public.admin_credit_adjust(%L, -1, true)', u)) = '22023';
  assert test.error_of(format('select public.admin_credit_adjust(%L, 2000, false)', u)) = '22023';
  assert test.error_of(format('select public.admin_credit_adjust(%L, 1, false)',
    gen_random_uuid())) = 'P0002';
end $$;

-- Seed history through the app's own sync functions, as that user.
select public.admin_seed_history(:'u1',
  '[{"client_id":"demo-w1","raw":{"id":"demo-w1","exercise_id":"push_up","started_at":"2026-12-07T20:00:00Z","reps":15,"duration_seconds":210},"client_updated_at":"2026-12-21T12:00:00Z","deleted_at":null}]',
  '[{"plan_id":"demo-plan","doc":{"plan":{"id":"demo-plan"},"sessions":[]},"client_updated_at":"2026-12-21T12:00:00Z","deleted_at":null}]');
do $$
declare u uuid := current_setting('t.u1')::uuid;
begin
  assert (select count(*) from public.workouts where user_id = u) = 1;
  assert (select reps from public.workouts where user_id = u) = 15;
  assert (select count(*) from public.plans where user_id = u) = 1;
  -- The impersonation does not outlive the call.
  assert auth.uid() is null, 'claims left behind';
end $$;

-- List, filters, search, paging; overview; detail.
do $$
declare
  r jsonb;
  u1 jsonb;
begin
  r := public.admin_list_users(null, null, 2, 0);
  assert (r ->> 'total')::int = 5, r::text;
  assert jsonb_array_length(r -> 'users') = 2;
  r := public.admin_list_users('USER1', '', 50, 0);
  assert (r ->> 'total')::int = 1, r::text;
  u1 := r -> 'users' -> 0;
  assert u1 ->> 'provider' = 'google';
  assert (u1 ->> 'workouts')::int = 1 and (u1 ->> 'reps')::int = 15;
  assert (u1 ->> 'ai_credits')::int = 3;
  assert (public.admin_list_users(null, 'tester', 50, 0) ->> 'total')::int = 2;
  assert (public.admin_list_users(null, 'reviewer', 50, 0) ->> 'total')::int = 1;
  assert (public.admin_list_users(null, 'admin', 50, 0) ->> 'total')::int = 1;
  assert (public.admin_list_users(null, 'beta', 50, 0) ->> 'total')::int = 0;
  -- LIKE wildcards in the search are literal.
  assert (public.admin_list_users('%', null, 50, 0) ->> 'total')::int = 0;
  assert test.error_of('select public.admin_list_users(null, ''x'', 10, 0)') = '22023';

  r := public.admin_overview();
  assert (r ->> 'users')::int = 5, r::text;
  assert (r ->> 'dau')::int >= 1;
  assert (r ->> 'beta_cap_bytes')::bigint = 7516192768;
  assert r -> 'ai_cost_month' = 'null'::jsonb;

  r := public.admin_user_detail(current_setting('t.u1')::uuid);
  assert jsonb_array_length(r -> 'workouts') = 1;
  assert jsonb_array_length(r -> 'audit') = 1, r::text;
  assert not (r -> 'workouts' -> 0) ? 'raw', 'raw workout leaked';
end $$;
reset role;

-- Account deletion cascades the admin row; the audit log stays.
delete from auth.users where id = :'adm';
do $$
begin
  assert (select count(*) from public.admin_users) = 0;
  assert (select count(*) from public.admin_audit_log) = 3;
end $$;

rollback;
