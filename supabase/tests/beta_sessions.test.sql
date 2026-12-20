-- Beta sessions (L-D72, R2): contract, owner-only read, no app writes,
-- reserve limits (3 per user per day, 7 GiB global incl. recent uploads,
-- no per-session size limit), existing rows, purge, cascade.
\set ON_ERROR_STOP 1
begin;

\set bs_contract `cat "$CONTRACTS_DIR/beta_sessions.json"`
select set_config('t.contract', :'bs_contract', false);
select test.check_contract(current_setting('t.contract')::jsonb,
  'service_functions', 'service_role', array['anon', 'authenticated']);

do $$
declare
  c jsonb := current_setting('t.contract')::jsonb;
begin
  assert (c #>> '{limits,global_cap_bytes}')::bigint = 7516192768;
  assert (c #>> '{limits,sessions_per_user_per_day}')::int = 3;
  assert c #>> '{sql_errors,exists}' = 'BS409';
  assert c #>> '{sql_errors,daily_limit}' = 'BS429';
  assert c #>> '{sql_errors,storage_full}' = 'BS507';
  assert not (c -> 'limits') ? 'max_session_bytes';
  assert not has_table_privilege('anon', 'public.beta_sessions', 'select');
  assert not has_table_privilege('anon', 'public.beta_sessions', 'insert');
  assert has_table_privilege('authenticated', 'public.beta_sessions', 'select');
  assert not has_table_privilege('authenticated', 'public.beta_sessions', 'insert');
  assert not has_table_privilege('authenticated', 'public.beta_sessions', 'update');
  assert not has_table_privilege('authenticated', 'public.beta_sessions', 'delete');
  assert has_table_privilege('service_role', 'public.beta_sessions', 'delete');
end $$;

select test.new_user() as u1 \gset
select test.new_user() as u2 \gset
select set_config('t.u1', :'u1', false), set_config('t.u2', :'u2', false);

select test.as_service();

-- A new reservation: row with the key, existing false, totals.
do $$
declare
  u1 uuid := current_setting('t.u1')::uuid;
  v_id uuid := '11111111-1111-4111-8111-111111111111';
  r jsonb;
begin
  r := public.beta_session_reserve(u1, v_id, 'squat', 2000000000, 16777216,
    '{"app_reps": 10, "user_reps": 11}');
  assert (r ->> 'existing')::boolean = false, r::text;
  assert r ->> 'object_key' = format('beta/%s/%s.mp4', u1, v_id), r::text;
  assert (r ->> 'bytes')::bigint = 2000000000;
  assert (r ->> 'part_size')::int = 16777216;
  assert r ->> 'status' = 'uploading';
  assert (r ->> 'total_bytes')::bigint = 2000000000, r::text;
  assert r -> 'sidecar' ->> 'app_reps' = '10';
  assert not r ? 'user_id';

  -- Same user, still uploading: returned as is, nothing new counted.
  r := public.beta_session_reserve(u1, v_id, 'squat', 2000000000, 16777216, '{}');
  assert (r ->> 'existing')::boolean, r::text;
  assert r -> 'sidecar' ->> 'app_reps' = '10';
  assert (select count(*) from public.beta_sessions) = 1;
end $$;

-- Another user with the same id, or a completed row: exists (BS409).
do $$
begin
  assert test.error_of(format(
    $q$select public.beta_session_reserve(%L, '11111111-1111-4111-8111-111111111111',
       'squat', 10, 16777216, '{}')$q$, current_setting('t.u2'))) = 'BS409';
end $$;

update public.beta_sessions set status = 'complete', completed_at = now()
 where id = '11111111-1111-4111-8111-111111111111';
do $$
begin
  assert test.error_of(format(
    $q$select public.beta_session_reserve(%L, '11111111-1111-4111-8111-111111111111',
       'squat', 10, 16777216, '{}')$q$, current_setting('t.u1'))) = 'BS409';
  -- Bad values are 22023.
  assert test.error_of(format(
    $q$select public.beta_session_reserve(%L, gen_random_uuid(), 'Squat!', 10, 16777216, '{}')$q$,
    current_setting('t.u2'))) = '22023';
  assert test.error_of(format(
    $q$select public.beta_session_reserve(%L, gen_random_uuid(), 'squat', 0, 16777216, '{}')$q$,
    current_setting('t.u2'))) = '22023';
  assert test.error_of(format(
    $q$select public.beta_session_reserve(%L, gen_random_uuid(), 'squat', 10, 1024, '{}')$q$,
    current_setting('t.u2'))) = '22023';
  assert test.error_of(
    $q$select public.beta_session_reserve(gen_random_uuid(), gen_random_uuid(), 'squat', 10, 16777216, '{}')$q$)
    = '22023', 'unknown user';
end $$;

-- 3 sessions per user in 24 hours (BS429); a session older than 24 h does
-- not count; u2 is not affected by u1.
do $$
declare
  u1 uuid := current_setting('t.u1')::uuid;
  u2 uuid := current_setting('t.u2')::uuid;
begin
  perform public.beta_session_reserve(u1, gen_random_uuid(), 'squat', 10, 16777216, '{}');
  perform public.beta_session_reserve(u1, gen_random_uuid(), 'squat', 10, 16777216, '{}');
  assert test.error_of(format(
    $q$select public.beta_session_reserve(%L, gen_random_uuid(), 'squat', 10, 16777216, '{}')$q$,
    u1)) = 'BS429';
  update public.beta_sessions set created_at = now() - interval '25 hours'
   where id = '11111111-1111-4111-8111-111111111111';
  perform public.beta_session_reserve(u1, gen_random_uuid(), 'squat', 10, 16777216, '{}');
  perform public.beta_session_reserve(u2, gen_random_uuid(), 'squat', 10, 16777216, '{}');
end $$;

-- Global cap 7 GiB: completed rows (any age) and uploads from the last
-- 24 hours count; uploads older than 24 h do not. No per-session limit.
do $$
declare
  u2 uuid := current_setting('t.u2')::uuid;
  v_base bigint := (public.beta_sessions_usage() ->> 'total_bytes')::bigint;
  r jsonb;
begin
  -- 2e9 complete (25 h old) + 40 small.
  assert v_base = 2000000040, v_base::text;
  -- One session larger than 1 GiB is fine (no per-session cap).
  r := public.beta_session_reserve(u2, '22222222-2222-4222-8222-222222222222',
    'pushup', 5516192728, 16777216, '{}');
  assert (r ->> 'total_bytes')::bigint = 7516192768, r::text;
  -- Exactly at the cap; one byte more is storage_full.
  assert test.error_of(format(
    $q$select public.beta_session_reserve(%L, gen_random_uuid(), 'squat', 1, 16777216, '{}')$q$,
    u2)) = 'BS507';
  -- The big upload goes stale (> 24 h, never completed): no longer counted.
  update public.beta_sessions set created_at = now() - interval '25 hours'
   where id = '22222222-2222-4222-8222-222222222222';
  assert (public.beta_sessions_usage() ->> 'total_bytes')::bigint = v_base;
  perform public.beta_session_reserve(u2, gen_random_uuid(), 'squat', 1, 16777216, '{}');
  -- Completed rows count whatever their age.
  update public.beta_sessions set status = 'complete'
   where id = '22222222-2222-4222-8222-222222222222';
  assert test.error_of(format(
    $q$select public.beta_session_reserve(%L, gen_random_uuid(), 'squat', 1, 16777216, '{}')$q$,
    u2)) = 'BS507';
end $$;

-- Owner reads only their rows; no writes.
select test.as_user(:'u1');
do $$
begin
  assert (select count(*) from public.beta_sessions) = 4,
    (select count(*) from public.beta_sessions)::text;
  assert (select bool_and(user_id = current_setting('t.u1')::uuid)
          from public.beta_sessions);
  assert test.error_of($q$update public.beta_sessions set bytes = 1$q$) = '42501';
  assert test.error_of($q$delete from public.beta_sessions$q$) = '42501';
  assert test.error_of(format(
    $q$insert into public.beta_sessions (id, user_id, object_key, exercise_id, bytes, part_size)
       values (gen_random_uuid(), %L, 'x', 'squat', 1, 16777216)$q$,
    current_setting('t.u1'))) = '42501';
  assert test.error_of(format(
    $q$select public.beta_session_reserve(%L, gen_random_uuid(), 'squat', 1, 16777216, '{}')$q$,
    current_setting('t.u1'))) = '42501';
  assert test.error_of($q$select public.purge_beta_sessions()$q$) = '42501';
  assert test.error_of($q$select public.beta_sessions_usage()$q$) = '42501';
end $$;

select test.as_anon();
do $$
begin
  assert test.error_of($q$select count(*) from public.beta_sessions$q$) = '42501';
end $$;

-- Purge: rows older than 30 days, unfinished uploads older than 7 days.
reset role;
update public.beta_sessions set created_at = now() - interval '31 days'
 where id = '11111111-1111-4111-8111-111111111111';
update public.beta_sessions set created_at = now() - interval '8 days'
 where id = '22222222-2222-4222-8222-222222222222';  -- complete: kept
insert into public.beta_sessions (id, user_id, object_key, exercise_id, bytes,
  part_size, created_at)
values ('33333333-3333-4333-8333-333333333333', :'u2', 'beta/x/3.mp4', 'squat', 5,
  16777216, now() - interval '8 days');  -- uploading: purged
select test.as_service();
do $$
begin
  assert public.purge_beta_sessions() = 2;
  assert not exists (select 1 from public.beta_sessions where id in (
    '11111111-1111-4111-8111-111111111111', '33333333-3333-4333-8333-333333333333'));
  assert exists (select 1 from public.beta_sessions
                  where id = '22222222-2222-4222-8222-222222222222');
  assert public.purge_beta_sessions() = 0;
end $$;

-- Cascade on account deletion.
reset role;
delete from auth.users where id = current_setting('t.u1')::uuid;
do $$
begin
  assert (select count(*) from public.beta_sessions
           where user_id = current_setting('t.u1')::uuid) = 0, 'no cascade';
  assert (select count(*) from public.beta_sessions
           where user_id = current_setting('t.u2')::uuid) > 0;
end $$;

rollback;
