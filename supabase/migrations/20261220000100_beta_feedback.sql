-- Beta exercises (PM 2026-12-20, L-D70): "Count wrong?" reports from
-- TestFlight / staging builds with ENABLE_BETA_EXERCISES. One row per report:
-- the exercise, what the app counted, what the person counted, and an
-- optional camera angle. No video, no image, no pose data.
--
-- The app writes through beta_feedback_add (PostgREST RPC) as the signed-in
-- user; RLS lets a user insert and read only their own rows. Rows go with
-- the account (cascade, and delete-account's USER_TABLES).

create table if not exists public.beta_feedback (
  id bigint generated always as identity primary key,
  user_id uuid not null default auth.uid()
    references auth.users (id) on delete cascade,
  exercise_id text not null check (exercise_id ~ '^[a-z_]{1,40}$'),
  app_reps integer not null check (app_reps between 0 and 10000),
  user_reps integer not null check (user_reps between 0 and 10000),
  camera_angle text check (camera_angle in ('front', 'side', 'diagonal')),
  app_version text check (char_length(app_version) <= 40),
  platform text check (platform in ('ios', 'android')),
  created_at timestamptz not null default now()
);

create index if not exists beta_feedback_exercise_idx
  on public.beta_feedback (exercise_id, created_at);

alter table public.beta_feedback enable row level security;
revoke all on public.beta_feedback from public, anon, authenticated;
grant select, insert on public.beta_feedback to authenticated;
grant select, delete on public.beta_feedback to service_role;

drop policy if exists "beta_feedback: owner can insert" on public.beta_feedback;
create policy "beta_feedback: owner can insert"
  on public.beta_feedback for insert to authenticated
  with check ((select auth.uid()) = user_id);

drop policy if exists "beta_feedback: owner can read" on public.beta_feedback;
create policy "beta_feedback: owner can read"
  on public.beta_feedback for select to authenticated
  using ((select auth.uid()) = user_id);

-- The app's one call. Security invoker, so the policies above apply.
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
