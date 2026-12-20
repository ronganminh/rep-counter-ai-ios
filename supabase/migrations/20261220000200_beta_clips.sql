-- Beta clip upload (PM 2026-12-20, L-D72). TestFlight / staging builds with
-- ENABLE_BETA_CLIP_UPLOAD let a tester who opted in send the video of a set
-- with the app's count and their own count, to improve rep counting.
--
-- Storage: private bucket 'beta-clips', one folder per user
-- (<user_id>/<clip_id>.mp4), at most 15 MB a file, mp4 / mov only, no public
-- URL. A user uploads, reads and deletes only their own folder, at most 20
-- files in 24 hours. Table beta_clips: metadata only (no PII besides user_id).
-- Clips and rows older than 30 days are removed by the purge-beta-clips Edge
-- Function (Storage API; owner schedules it with pg_cron). Account deletion
-- removes the folder (delete-account) and the rows (cascade).

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('beta-clips', 'beta-clips', false, 15728640,
  array['video/mp4', 'video/quicktime'])
on conflict (id) do update
  set public = false,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

-- Files the caller put in beta-clips in the last 24 hours (daily cap).
-- Security definer so the insert policy does not read storage.objects
-- through its own RLS; it only counts the caller's own files.
create or replace function public.beta_clip_uploads_today()
returns integer language sql stable security definer set search_path = '' as $$
  select count(*)::integer from storage.objects
  where bucket_id = 'beta-clips' and owner = auth.uid()
    and created_at > now() - interval '24 hours'
$$;
revoke all on function public.beta_clip_uploads_today() from public, anon;
grant execute on function public.beta_clip_uploads_today() to authenticated;

drop policy if exists "beta-clips: owner uploads to own folder" on storage.objects;
create policy "beta-clips: owner uploads to own folder"
  on storage.objects for insert to authenticated
  with check (
    bucket_id = 'beta-clips'
    and (storage.foldername(name))[1] = (select auth.uid()::text)
    and public.beta_clip_uploads_today() < 20
  );

drop policy if exists "beta-clips: owner reads own folder" on storage.objects;
create policy "beta-clips: owner reads own folder"
  on storage.objects for select to authenticated
  using (
    bucket_id = 'beta-clips'
    and (storage.foldername(name))[1] = (select auth.uid()::text)
  );

drop policy if exists "beta-clips: owner deletes own folder" on storage.objects;
create policy "beta-clips: owner deletes own folder"
  on storage.objects for delete to authenticated
  using (
    bucket_id = 'beta-clips'
    and (storage.foldername(name))[1] = (select auth.uid()::text)
  );

create table if not exists public.beta_clips (
  id uuid primary key,
  user_id uuid not null default auth.uid()
    references auth.users (id) on delete cascade,
  storage_path text not null unique check (char_length(storage_path) <= 200),
  exercise_id text not null check (exercise_id ~ '^[a-z_]{1,40}$'),
  app_reps integer not null check (app_reps between 0 and 10000),
  user_reps integer not null check (user_reps between 0 and 10000),
  camera_angle text check (camera_angle in ('front', 'side', 'diagonal')),
  duration_ms integer check (duration_ms between 0 and 600000),
  size_bytes integer check (size_bytes between 1 and 15728640),
  fps_before real check (fps_before between 0 and 240),
  fps_during real check (fps_during between 0 and 240),
  app_version text check (char_length(app_version) <= 40),
  platform text check (platform in ('ios', 'android')),
  created_at timestamptz not null default now()
);

create index if not exists beta_clips_created_idx on public.beta_clips (created_at);
create index if not exists beta_clips_user_idx on public.beta_clips (user_id, created_at);

alter table public.beta_clips enable row level security;
revoke all on public.beta_clips from public, anon, authenticated;
grant select, delete on public.beta_clips to authenticated;
grant select, delete on public.beta_clips to service_role;

drop policy if exists "beta_clips: owner reads" on public.beta_clips;
create policy "beta_clips: owner reads"
  on public.beta_clips for select to authenticated
  using ((select auth.uid()) = user_id);

drop policy if exists "beta_clips: owner deletes" on public.beta_clips;
create policy "beta_clips: owner deletes"
  on public.beta_clips for delete to authenticated
  using ((select auth.uid()) = user_id);

-- The app records a clip after its file is uploaded. The path must be in
-- the caller's folder and the file must exist there; at most 20 rows in 24
-- hours ('daily_limit', 54000).
create or replace function public.beta_clip_add(
  p_id uuid, p_exercise_id text, p_app_reps integer, p_user_reps integer,
  p_camera_angle text, p_duration_ms integer, p_size_bytes integer,
  p_fps_before real, p_fps_during real, p_app_version text, p_platform text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_user uuid := auth.uid();
  v_path text;
begin
  if v_user is null then
    raise exception 'not_signed_in' using errcode = '28000';
  end if;
  if p_id is null then
    raise exception 'invalid_argument' using errcode = '22023';
  end if;
  v_path := v_user::text || '/' || p_id::text || '.mp4';
  if not exists (select 1 from storage.objects
                 where bucket_id = 'beta-clips' and name = v_path
                   and owner = v_user) then
    raise exception 'clip_not_uploaded' using errcode = '22023';
  end if;
  if (select count(*) from public.beta_clips
      where user_id = v_user and created_at > now() - interval '24 hours') >= 20 then
    raise exception 'daily_limit' using errcode = '54000';
  end if;
  insert into public.beta_clips (id, user_id, storage_path, exercise_id,
    app_reps, user_reps, camera_angle, duration_ms, size_bytes, fps_before,
    fps_during, app_version, platform)
  values (p_id, v_user, v_path, p_exercise_id, p_app_reps, p_user_reps,
    p_camera_angle, p_duration_ms, p_size_bytes, p_fps_before, p_fps_during,
    p_app_version, p_platform);
  return jsonb_build_object('id', p_id, 'storage_path', v_path);
exception
  when check_violation or not_null_violation or unique_violation then
    raise exception 'invalid_argument' using errcode = '22023';
end $$;

revoke all on function public.beta_clip_add(uuid, text, integer, integer,
  text, integer, integer, real, real, text, text) from public, anon;
grant execute on function public.beta_clip_add(uuid, text, integer, integer,
  text, integer, integer, real, real, text, text) to authenticated;

-- purge-beta-clips (service role): files and rows older than 30 days,
-- oldest first. A file whose row was never written (upload interrupted) is
-- listed with a null id. The function deletes each file through the Storage
-- API, then the rows.
create or replace function public.beta_clips_expired(p_limit integer default 500)
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', x.id, 'storage_path', x.storage_path) order by x.created_at), '[]')
  from (
    select c.id, c.storage_path, c.created_at from public.beta_clips c
    where c.created_at < now() - interval '30 days'
    union all
    select null::uuid, o.name, o.created_at from storage.objects o
    where o.bucket_id = 'beta-clips'
      and o.created_at < now() - interval '30 days'
      and not exists (select 1 from public.beta_clips c
                      where c.storage_path = o.name)
    order by 3
    limit greatest(1, least(p_limit, 1000))
  ) x
$$;
revoke all on function public.beta_clips_expired(integer)
  from public, anon, authenticated;
grant execute on function public.beta_clips_expired(integer) to service_role;
