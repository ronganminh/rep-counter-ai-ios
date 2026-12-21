-- Beta feedback limit (QA P2 on #151, L-D72): at most 50 "Count wrong?"
-- reports per user in 24 hours, so a broken client cannot write thousands of
-- rows. Same signature and result as 20261220000100; over the limit is 54000.
create or replace function public.beta_feedback_add(
  p_exercise_id text, p_app_reps integer, p_user_reps integer,
  p_camera_angle text, p_app_version text, p_platform text)
returns jsonb language plpgsql security invoker set search_path = '' as $$
declare
  v_id bigint;
begin
  if auth.uid() is null then
    raise exception 'not_signed_in' using errcode = '28000';
  end if;
  if (select count(*) from public.beta_feedback
       where user_id = auth.uid()
         and created_at > now() - interval '24 hours') >= 50 then
    raise exception 'daily_limit' using errcode = '54000';
  end if;
  insert into public.beta_feedback (user_id, exercise_id, app_reps, user_reps,
    camera_angle, app_version, platform)
  values (auth.uid(), p_exercise_id, p_app_reps, p_user_reps,
    p_camera_angle, p_app_version, p_platform)
  returning id into v_id;
  return jsonb_build_object('id', v_id);
exception
  when check_violation or not_null_violation then
    raise exception 'invalid_argument' using errcode = '22023';
end $$;

revoke all on function public.beta_feedback_add(text, integer, integer, text, text, text)
  from public, anon;
grant execute on function public.beta_feedback_add(text, integer, integer, text, text, text)
  to authenticated;
