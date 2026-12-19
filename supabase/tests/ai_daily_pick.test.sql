-- BR-05 PR C (L-D67): price per kind (daily_pick 0, week_plan 1), the
-- monthly limit counts daily picks, the per-user daily limit does not, one
-- daily pick per user per UTC day, and RLS on ai_daily_pick.
\set ON_ERROR_STOP 1
begin;

\set credits_contract `cat "$CONTRACTS_DIR/credits.json"`
select set_config('t.contract', :'credits_contract', false);
select test.check_contract(current_setting('t.contract')::jsonb,
  'service_functions', 'service_role', array['anon', 'authenticated']);

do $$
begin
  -- One consume function only (the old three-argument call uses the default).
  assert (select count(*) from pg_proc
          where proname = 'ai_credit_consume'
            and pronamespace = 'public'::regnamespace) = 1;
  assert (select relrowsecurity from pg_class
          where oid = 'public.ai_daily_pick'::regclass);
  assert has_table_privilege('authenticated', 'public.ai_daily_pick', 'select');
  assert not has_table_privilege('authenticated', 'public.ai_daily_pick', 'insert');
  assert not has_table_privilege('authenticated', 'public.ai_daily_pick', 'update');
  assert not has_table_privilege('authenticated', 'public.ai_daily_pick', 'delete');
  assert not has_table_privilege('anon', 'public.ai_daily_pick', 'select');
  assert not has_function_privilege('authenticated',
    'public.ai_daily_pick_claim(uuid, text)', 'execute');
  assert not has_function_privilege('authenticated',
    'public.ai_credit_consume(uuid, text, text, int)', 'execute');
end $$;

select test.new_user() as u1 \gset
select test.new_user() as u2 \gset
select set_config('t.u1', :'u1', false), set_config('t.u2', :'u2', false);

create temp table t (k text primary key, v jsonb);
grant all on t to authenticated, anon, service_role;

select test.as_service();
-- Prices: daily_pick 0 (balance unchanged), week_plan 1, the old call 1.
insert into t values ('pick', public.ai_credit_consume(:'u1', 'p1', 'daily_pick', 0));
insert into t values ('pick-again', public.ai_credit_consume(:'u1', 'p1', 'daily_pick', 0));
insert into t values ('week', public.ai_credit_consume(:'u1', 'w1', 'week_plan', 1));
insert into t values ('old-call', public.ai_credit_consume(:'u1', 'c1', 'coach_chat'));
insert into t values ('bad-amount', to_jsonb(test.error_of(format(
  'select public.ai_credit_consume(%L, ''x1'', ''week_plan'', 2)', :'u1'))));
insert into t values ('neg-amount', to_jsonb(test.error_of(format(
  'select public.ai_credit_consume(%L, ''x2'', ''week_plan'', -1)', :'u1'))));
-- A refund gives back what was taken: 0 for the free pick, 1 otherwise.
insert into t values ('pick2', public.ai_credit_consume(:'u1', 'p2', 'daily_pick', 0));
insert into t values ('pick2-refund', public.ai_credit_refund(:'u1', 'p2'));
insert into t values ('week-refund', public.ai_credit_refund(:'u1', 'w1'));
insert into t values ('usage-u1', public.ai_usage_counts(:'u1'));
reset role;

do $$
begin
  assert (select v ->> 'status' from t where k = 'pick') = 'charged';
  assert (select v ->> 'balance' from t where k = 'pick') = '10', 'daily_pick is free';
  assert (select v ->> 'status' from t where k = 'pick-again') = 'duplicate';
  assert (select v ->> 'balance' from t where k = 'week') = '9', 'week_plan costs 1';
  assert (select v ->> 'balance' from t where k = 'old-call') = '8', 'old call costs 1';
  assert (select v #>> '{}' from t where k = 'bad-amount') = '22023';
  assert (select v #>> '{}' from t where k = 'neg-amount') = '22023';
  assert (select (v ->> 'refunded')::boolean from t where k = 'pick2-refund');
  assert (select v ->> 'balance' from t where k = 'pick2-refund') = '8',
    'refunding a free request gives nothing';
  assert (select v ->> 'balance' from t where k = 'week-refund') = '9';
  -- Delivered: p1 (daily_pick) and c1. Refunded p2, w1 do not count.
  -- The per-user daily count leaves the daily pick out.
  assert (select (v ->> 'user_today')::int from t where k = 'usage-u1') = 1,
    (select v::text from t where k = 'usage-u1');
  assert (select (v ->> 'total_month')::int from t where k = 'usage-u1') = 2,
    (select v::text from t where k = 'usage-u1');
end $$;

-- A free request is never refused for an empty balance.
select test.as_service();
select public.ai_credit_consume(:'u2', 'spend-' || i, 'coach_chat', 1)
  from generate_series(1, 10) i;
insert into t values ('u2-empty', public.ai_credit_consume(:'u2', 'w-x', 'week_plan', 1));
insert into t values ('u2-pick', public.ai_credit_consume(:'u2', 'p-x', 'daily_pick', 0));
reset role;

do $$
begin
  assert (select v ->> 'status' from t where k = 'u2-empty') = 'insufficient';
  assert (select v ->> 'status' from t where k = 'u2-pick') = 'charged';
  assert (select v ->> 'balance' from t where k = 'u2-pick') = '0';
end $$;

-- The day: claim, save, the second call gets the stored answer.
select test.as_service();
insert into t values ('claim1', public.ai_daily_pick_claim(:'u1', 'd1'));
insert into t values ('claim1-busy', public.ai_daily_pick_claim(:'u1', 'd2'));
insert into t values ('save1', to_jsonb(public.ai_daily_pick_save(:'u1', 'd1',
  '{"exercise_id": "push_up", "sets": 3, "reps": 12, "seconds": null, "rest_seconds": 60, "reason": "You did 3 x 11 on Monday."}')));
insert into t values ('save1-again', to_jsonb(public.ai_daily_pick_save(:'u1', 'd1', '{"x": 1}')));
insert into t values ('claim2', public.ai_daily_pick_claim(:'u1', 'd3'));
-- u2: claim, then released (nothing was sent), then claimed again.
insert into t values ('u2-claim', public.ai_daily_pick_claim(:'u2', 'e1'));
insert into t values ('u2-release', to_jsonb(public.ai_daily_pick_release(:'u2', 'e1')));
insert into t values ('u2-claim-again', public.ai_daily_pick_claim(:'u2', 'e2'));
insert into t values ('save-bad', to_jsonb(test.error_of(format(
  'select public.ai_daily_pick_save(%L, ''e2'', ''[1]'')', :'u2'))));
reset role;

do $$
declare
  c2 jsonb := (select v from t where k = 'claim2');
begin
  assert test.has_shape((select v from t where k = 'claim1'),
    current_setting('t.contract')::jsonb
      #> '{service_functions,ai_daily_pick_claim,returns}');
  assert (select v ->> 'status' from t where k = 'claim1') = 'claimed';
  assert (select v ->> 'day' from t where k = 'claim1')
    = to_char(now() at time zone 'utc', 'YYYY-MM-DD');
  -- While the first call runs (or after it failed) there is no second call.
  assert (select v ->> 'status' from t where k = 'claim1-busy') = 'used';
  assert (select v -> 'answer' from t where k = 'claim1-busy') = 'null'::jsonb;
  assert (select v from t where k = 'save1') = 'true'::jsonb;
  assert (select v from t where k = 'save1-again') = 'false'::jsonb, 'saved once';
  assert c2 ->> 'status' = 'cached', c2::text;
  assert c2 #>> '{answer,exercise_id}' = 'push_up';
  assert (c2 #>> '{answer,reps}')::int = 12;
  assert (c2 ->> 'balance')::int = 9;
  assert (select v from t where k = 'u2-release') = 'true'::jsonb;
  assert (select v ->> 'status' from t where k = 'u2-claim-again') = 'claimed';
  assert (select v #>> '{}' from t where k = 'save-bad') = '22023';
end $$;

-- An old day is removed when a new day is claimed.
update public.ai_daily_pick set day = day - 1 where user_id = :'u1';
select test.as_service();
insert into t values ('claim-next-day', public.ai_daily_pick_claim(:'u1', 'd4'));
reset role;
do $$
begin
  assert (select v ->> 'status' from t where k = 'claim-next-day') = 'claimed';
  assert (select count(*) from public.ai_daily_pick
          where user_id = current_setting('t.u1')::uuid) = 1;
end $$;
select test.as_service();
select public.ai_daily_pick_save(:'u1', 'd4', '{"exercise_id": "squat"}');
reset role;

-- RLS: the owner reads their own row only; nobody writes from the app.
select test.as_user(:'u1');
insert into t values ('u1-rows', (select to_jsonb(count(*)) from public.ai_daily_pick));
insert into t values ('u1-own', (select answer from public.ai_daily_pick
  where user_id = :'u1'));
insert into t values ('u1-insert', to_jsonb(test.error_of(format(
  'insert into public.ai_daily_pick (user_id, day, request_id) values (%L, current_date + 1, ''z'')',
  :'u1'))));
insert into t values ('u1-update', to_jsonb(test.error_of(
  'update public.ai_daily_pick set answer = ''{}''')));
insert into t values ('u1-claim', to_jsonb(test.error_of(format(
  'select public.ai_daily_pick_claim(%L, ''z'')', :'u1'))));
reset role;
select test.as_user(:'u2');
insert into t values ('u2-sees-u1', (select to_jsonb(count(*)) from public.ai_daily_pick
  where user_id = :'u1'));
reset role;
select test.as_anon();
insert into t values ('anon', to_jsonb(test.error_of(
  'select count(*) from public.ai_daily_pick')));
reset role;

do $$
begin
  assert (select v from t where k = 'u1-rows') = '1'::jsonb;
  assert (select v ->> 'exercise_id' from t where k = 'u1-own') = 'squat';
  assert (select v #>> '{}' from t where k = 'u1-insert') = '42501';
  assert (select v #>> '{}' from t where k = 'u1-update') = '42501';
  assert (select v #>> '{}' from t where k = 'u1-claim') = '42501';
  assert (select v from t where k = 'u2-sees-u1') = '0'::jsonb;
  assert (select v #>> '{}' from t where k = 'anon') = '42501';
end $$;

-- Retention (policy §15): rows older than 7 days are purged, newer kept;
-- no app role may call the purge.
insert into public.ai_daily_pick (user_id, day, request_id)
values (:'u2', (now() at time zone 'utc')::date - 8, 'old-8'),
       (:'u2', (now() at time zone 'utc')::date - 3, 'recent-3');
do $$
begin
  assert public.purge_ai_daily_pick() >= 1;
  assert not exists (select 1 from public.ai_daily_pick where request_id = 'old-8');
  assert exists (select 1 from public.ai_daily_pick where request_id = 'recent-3');
  assert not has_function_privilege('authenticated',
    'public.purge_ai_daily_pick(interval)', 'execute');
  assert not has_function_privilege('anon',
    'public.purge_ai_daily_pick(interval)', 'execute');
  assert not has_function_privilege('service_role',
    'public.purge_ai_daily_pick(interval)', 'execute');
end $$;

delete from auth.users where id = :'u1';
do $$
begin
  assert not exists (select 1 from public.ai_daily_pick
                     where user_id = current_setting('t.u1')::uuid);
end $$;

rollback;
