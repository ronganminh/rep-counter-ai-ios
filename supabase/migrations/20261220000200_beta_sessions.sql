-- Beta session upload (PM 2026-12-20, L-D72). Staging / TestFlight builds with
-- ENABLE_BETA_CLIP_UPLOAD record a whole workout (video, no audio) and, for a
-- tester who opted in, upload it to Cloudflare R2 (bucket
-- repcoach-beta-sessions) through presigned multipart URLs handed out by the
-- beta-upload Edge Function. Objects: beta/<user_id>/<session_id>.mp4 and the
-- sidecar beta/<user_id>/<session_id>.json. Contract:
-- supabase/contracts/beta_sessions.json.
--
-- This table holds the metadata only. The owner reads their own rows; every
-- write goes through beta-upload with the service role. It is also the meter
-- that keeps the bucket inside the R2 free tier: beta_session_reserve refuses a
-- new session when the total would pass 7 GiB (no per-session size limit, PM
-- rev 2), and allows 3 sessions per user in 24 hours.
--
-- Retention: the R2 bucket lifecycle deletes objects 30 days after upload
-- (set on the bucket by the owner). purge_beta_sessions (pg_cron, daily)
-- deletes rows older than 30 days, and upload rows never completed after 7
-- days (R2 aborts incomplete multipart uploads after 7 days by default).
-- Account deletion: delete-account removes the R2 objects, then the rows
-- (USER_TABLES and the cascade below).
--
-- Errors raised by beta_session_reserve (mapped by beta-upload):
--   BS409 exists        the session id is taken (completed, or another user)
--   BS429 daily_limit   3 sessions by this user in the last 24 hours
--   BS507 storage_full  the total would pass 7 GiB (7516192768 bytes)
--   22023 invalid_request  a value fails the table checks

create table if not exists public.beta_sessions (
  id uuid primary key,
  user_id uuid not null references auth.users (id) on delete cascade,
  object_key text not null unique,
  exercise_id text not null check (exercise_id ~ '^[a-z0-9_]{1,40}$'),
  bytes bigint not null check (bytes > 0),
  part_size integer not null check (part_size >= 5242880),
  status text not null default 'uploading'
    check (status in ('uploading', 'complete')),
  upload_id text check (char_length(upload_id) <= 1024),
  sidecar jsonb not null default '{}'::jsonb
    check (jsonb_typeof(sidecar) = 'object'
           and octet_length(sidecar::text) <= 16384),
  created_at timestamptz not null default now(),
  completed_at timestamptz
);

create index if not exists beta_sessions_user_idx
  on public.beta_sessions (user_id, created_at);
create index if not exists beta_sessions_created_idx
  on public.beta_sessions (created_at);

alter table public.beta_sessions enable row level security;
revoke all on public.beta_sessions from public, anon, authenticated;
grant select on public.beta_sessions to authenticated;
grant select, insert, update, delete on public.beta_sessions to service_role;

drop policy if exists "beta_sessions: owner can read" on public.beta_sessions;
create policy "beta_sessions: owner can read"
  on public.beta_sessions for select to authenticated
  using ((select auth.uid()) = user_id);

-- Bytes counted against the 7 GiB cap: completed sessions, and uploads
-- started in the last 24 hours (older unfinished uploads are abandoned).
create or replace function public.beta_sessions_usage()
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('total_bytes', coalesce(sum(bytes), 0))
  from public.beta_sessions
  where status = 'complete'
     or (status = 'uploading' and created_at > now() - interval '24 hours')
$$;

revoke all on function public.beta_sessions_usage() from public, anon, authenticated;
grant execute on function public.beta_sessions_usage() to service_role;

-- Reserves a session for p_user (beta-upload, service role). Serialised by an
-- advisory lock so two uploads cannot both pass the cap. An uploading row of
-- the same user is returned as is (existing true) so the app can resume.
create or replace function public.beta_session_reserve(
  p_user uuid, p_id uuid, p_exercise_id text, p_bytes bigint,
  p_part_size integer, p_sidecar jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_row public.beta_sessions;
  v_total bigint;
begin
  perform pg_advisory_xact_lock(hashtext('beta_sessions_cap'));

  select * into v_row from public.beta_sessions where id = p_id;
  if found then
    if v_row.user_id = p_user and v_row.status = 'uploading' then
      return to_jsonb(v_row) - 'user_id'
        || jsonb_build_object('existing', true,
             'total_bytes', (public.beta_sessions_usage() ->> 'total_bytes')::bigint);
    end if;
    raise exception 'exists' using errcode = 'BS409';
  end if;

  if p_user is null or p_bytes is null or p_bytes <= 0 then
    raise exception 'invalid_request' using errcode = '22023';
  end if;

  if (select count(*) from public.beta_sessions
       where user_id = p_user
         and created_at > now() - interval '24 hours') >= 3 then
    raise exception 'daily_limit' using errcode = 'BS429';
  end if;

  v_total := (public.beta_sessions_usage() ->> 'total_bytes')::bigint + p_bytes;
  if v_total > 7516192768 then
    raise exception 'storage_full' using errcode = 'BS507';
  end if;

  begin
    insert into public.beta_sessions
      (id, user_id, object_key, exercise_id, bytes, part_size, sidecar)
    values (p_id, p_user, format('beta/%s/%s.mp4', p_user, p_id),
      p_exercise_id, p_bytes, p_part_size, coalesce(p_sidecar, '{}'::jsonb))
    returning * into v_row;
  exception
    when check_violation or not_null_violation or foreign_key_violation then
      raise exception 'invalid_request' using errcode = '22023';
  end;

  return to_jsonb(v_row) - 'user_id'
    || jsonb_build_object('existing', false, 'total_bytes', v_total);
end $$;

revoke all on function public.beta_session_reserve(uuid, uuid, text, bigint, integer, jsonb)
  from public, anon, authenticated;
grant execute on function public.beta_session_reserve(uuid, uuid, text, bigint, integer, jsonb)
  to service_role;

-- Daily (pg_cron, see supabase/README.md). The objects themselves expire by
-- the R2 bucket lifecycle (30 days); this keeps the rows, and so the cap, in
-- step. Returns how many rows were removed.
create or replace function public.purge_beta_sessions()
returns integer language plpgsql security definer set search_path = '' as $$
declare
  v_count integer;
begin
  delete from public.beta_sessions
   where created_at < now() - interval '30 days'
      or (status = 'uploading' and created_at < now() - interval '7 days');
  get diagnostics v_count = row_count;
  return v_count;
end $$;

revoke all on function public.purge_beta_sessions() from public, anon, authenticated;
grant execute on function public.purge_beta_sessions() to service_role;
