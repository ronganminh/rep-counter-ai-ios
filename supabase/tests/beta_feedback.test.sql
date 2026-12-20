-- Beta feedback (L-D70): contract, owner-only insert and read, bad values
-- rejected, no access for anon, cascade on account deletion.
\set ON_ERROR_STOP 1
begin;

\set bf_contract `cat "$CONTRACTS_DIR/beta_feedback.json"`
select set_config('t.contract', :'bf_contract', false);
select test.check_contract(current_setting('t.contract')::jsonb,
  'functions', 'authenticated');

do $$
begin
  assert not has_table_privilege('anon', 'public.beta_feedback', 'select');
  assert not has_table_privilege('anon', 'public.beta_feedback', 'insert');
  assert not has_table_privilege('authenticated', 'public.beta_feedback', 'update');
  assert not has_table_privilege('authenticated', 'public.beta_feedback', 'delete');
end $$;

select test.new_user() as u1 \gset
select test.new_user() as u2 \gset
select set_config('t.u1', :'u1', false), set_config('t.u2', :'u2', false);

select test.as_user(:'u1');
select public.beta_feedback_add('squat', 12, 10, 'front', '2.0.0+22', 'ios');
select public.beta_feedback_add('situp', 8, 8, null, null, null);

-- A bad value is a 22023, not a raw constraint error.
do $$
declare v_state text;
begin
  begin
    perform public.beta_feedback_add('squat', -1, 10, 'front', null, 'ios');
    assert false, 'negative reps accepted';
  exception when others then v_state := sqlstate; end;
  assert v_state = '22023', v_state;
  begin
    perform public.beta_feedback_add('squat', 1, 1, 'above', null, 'ios');
    assert false, 'unknown angle accepted';
  exception when others then v_state := sqlstate; end;
  assert v_state = '22023', v_state;
end $$;

-- A user cannot write a row for someone else.
do $$
declare v_state text;
begin
  begin
    insert into public.beta_feedback (user_id, exercise_id, app_reps, user_reps)
    values (current_setting('t.u2')::uuid, 'squat', 1, 2);
    assert false, 'wrote a row for another user';
  exception when others then v_state := sqlstate; end;
  assert v_state = '42501', v_state;
end $$;

do $$
begin
  assert (select count(*) from public.beta_feedback) = 2;
end $$;

select test.as_user(:'u2');
do $$
begin
  assert (select count(*) from public.beta_feedback) = 0, 'u2 sees u1 rows';
end $$;

-- At most 50 reports per user in 24 hours (54000); other users unaffected.
select test.as_user(:'u2');
do $$
declare v_state text;
begin
  for i in 1..50 loop
    perform public.beta_feedback_add('squat', i, i, null, null, null);
  end loop;
  begin
    perform public.beta_feedback_add('squat', 1, 1, null, null, null);
    assert false, '51st report accepted';
  exception when others then v_state := sqlstate; end;
  assert v_state = '54000', v_state;
end $$;
select test.as_user(:'u1');
select public.beta_feedback_add('squat', 3, 3, null, null, null);

-- Retention: reports older than 180 days are purged; app roles cannot purge.
reset role;
insert into public.beta_feedback (user_id, exercise_id, app_reps, user_reps, created_at)
values (current_setting('t.u1')::uuid, 'squat', 1, 2, now() - interval '181 days');
do $$
declare v_n int;
begin
  v_n := public.purge_beta_feedback();
  assert v_n = 1, 'purged ' || v_n;
  assert (select count(*) from public.beta_feedback
           where created_at < now() - interval '180 days') = 0, 'old row left';
  assert (select count(*) from public.beta_feedback
           where user_id = current_setting('t.u1')::uuid) > 0, 'recent rows gone';
end $$;
select test.as_user(:'u1');
do $$
begin
  begin
    perform public.purge_beta_feedback();
    assert false, 'user could purge';
  exception when insufficient_privilege then null;
  end;
end $$;

reset role;
delete from auth.users where id = current_setting('t.u1')::uuid;
do $$
begin
  assert (select count(*) from public.beta_feedback
           where user_id = current_setting('t.u1')::uuid) = 0, 'no cascade';
end $$;

rollback;
