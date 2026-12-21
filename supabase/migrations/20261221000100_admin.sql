-- Admin web (PM 2026-12-21, L-D73): /admin on the VPS + the admin-api Edge
-- Function. Nothing here is reachable from the app or the browser directly:
-- every table and function is for the service role only, and admin-api
-- checks the caller (valid JWT, MFA aal2, row in admin_users) before it
-- calls any of them.
--
-- * admin_users: who may use /admin. Written only by the service role or in
--   the SQL editor (the owner adds a row with one statement, see
--   supabase/README.md). admin-api can never add an admin.
-- * admin_audit_log: one row per admin write and per view of AI content or
--   a beta video (who, when, which user, what; never a password or AI
--   content). Append-only: no role may update or delete rows (grants +
--   trigger). Deliberately no foreign keys: the log outlives the accounts
--   it mentions.
-- * admin_api_calls: per-admin request times for the rate limit (rows older
--   than a day are removed on the next call).
-- * admin_* functions: security definer, empty search_path, executable only
--   by service_role.

create table if not exists public.admin_users (
  user_id uuid primary key references auth.users (id) on delete cascade,
  created_at timestamptz not null default now()
);

alter table public.admin_users enable row level security;
revoke all on public.admin_users from public, anon, authenticated;
grant select, insert, delete on public.admin_users to service_role;

create table if not exists public.admin_audit_log (
  id bigint generated always as identity primary key,
  admin_id uuid not null,
  action text not null check (action ~ '^[a-z_.]{1,60}$'),
  target_user_id uuid,
  detail jsonb not null default '{}'::jsonb
    check (jsonb_typeof(detail) = 'object'
           and octet_length(detail::text) <= 4096),
  created_at timestamptz not null default now()
);

create index if not exists admin_audit_log_created_idx
  on public.admin_audit_log (created_at);
create index if not exists admin_audit_log_target_idx
  on public.admin_audit_log (target_user_id, created_at);
create index if not exists admin_audit_log_admin_idx
  on public.admin_audit_log (admin_id, action, created_at);

alter table public.admin_audit_log enable row level security;
revoke all on public.admin_audit_log
  from public, anon, authenticated, service_role;
grant select, insert on public.admin_audit_log to service_role;

create or replace function public.admin_audit_log_immutable()
returns trigger language plpgsql set search_path = '' as $$
begin
  -- Only purge_admin_audit_log (one-year retention, L-D73) may delete, and
  -- only inside its own transaction.
  if tg_op = 'DELETE'
     and current_setting('repcoach.admin_audit_purge', true) = 'on' then
    return null;
  end if;
  raise exception 'admin_audit_log is append-only' using errcode = '42501';
end $$;

drop trigger if exists admin_audit_log_no_change on public.admin_audit_log;
create trigger admin_audit_log_no_change
  before update or delete or truncate on public.admin_audit_log
  for each statement execute function public.admin_audit_log_immutable();

create table if not exists public.admin_api_calls (
  id bigint generated always as identity primary key,
  admin_id uuid not null,
  is_write boolean not null,
  created_at timestamptz not null default now()
);

create index if not exists admin_api_calls_admin_idx
  on public.admin_api_calls (admin_id, created_at);

alter table public.admin_api_calls enable row level security;
revoke all on public.admin_api_calls
  from public, anon, authenticated, service_role;

-- Records one call and says whether it is within the limits (per admin,
-- last 60 seconds): p_max_total calls, of which p_max_write writes. A call
-- over the limit is not recorded, so waiting a minute always unblocks.
create or replace function public.admin_rate_hit(
  p_admin uuid, p_write boolean, p_max_total integer, p_max_write integer)
returns boolean language plpgsql security definer set search_path = '' as $$
declare
  v_total integer;
  v_write integer;
begin
  perform pg_advisory_xact_lock(
    hashtextextended('admin_rate:' || p_admin::text, 0));
  delete from public.admin_api_calls
    where created_at < now() - interval '1 day';
  select count(*), count(*) filter (where is_write)
    into v_total, v_write
    from public.admin_api_calls
    where admin_id = p_admin and created_at > now() - interval '60 seconds';
  if v_total >= p_max_total or (p_write and v_write >= p_max_write) then
    return false;
  end if;
  insert into public.admin_api_calls (admin_id, is_write)
  values (p_admin, p_write);
  return true;
end $$;

-- Accounts this admin created in the last hour (from the audit log, which
-- has one user.create row per account), for the account-creation limit.
create or replace function public.admin_created_last_hour(p_admin uuid)
returns integer language sql stable security definer set search_path = '' as $$
  select count(*)::int from public.admin_audit_log
  where admin_id = p_admin and action = 'user.create'
    and created_at > now() - interval '1 hour'
$$;

-- Numbers K of existing testerK@repcoach-ai.duckdns.org accounts.
create or replace function public.admin_tester_numbers()
returns integer[] language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(n order by n), '{}')
  from (
    select substring(email from '^tester([0-9]{1,6})@repcoach-ai\.duckdns\.org$')::int as n
    from auth.users
    where email ~ '^tester[0-9]{1,6}@repcoach-ai\.duckdns\.org$'
  ) t
$$;

-- Overview: users, active users (a workout, an AI request or a sign-in in
-- the window), workouts per ISO week (North Star, last 8 weeks), beta
-- storage, AI requests this month by kind. There is no cost column: the
-- provider bill is not in the database, so ai_cost_month is null.
create or replace function public.admin_overview()
returns jsonb language sql stable security definer set search_path = '' as $$
  with active as (
    select user_id, started_at as at from public.workouts
      where deleted_at is null
    union all
    select user_id, created_at from public.ai_credit_ledger
      where kind = 'consume'
    union all
    select id, last_sign_in_at from auth.users
      where last_sign_in_at is not null
  )
  select jsonb_build_object(
    'users', (select count(*) from auth.users),
    'dau', (select count(distinct user_id) from active
            where at > now() - interval '1 day'),
    'wau', (select count(distinct user_id) from active
            where at > now() - interval '7 days'),
    'workouts_per_week', coalesce((
      select jsonb_agg(jsonb_build_object('week', w.week, 'workouts', w.n,
                                          'users', w.u) order by w.week)
      from (
        select date_trunc('week', started_at at time zone 'UTC')::date as week,
               count(*) as n, count(distinct user_id) as u
        from public.workouts
        where deleted_at is null
          and started_at >= date_trunc('week', now()) - interval '7 weeks'
        group by 1
      ) w), '[]'::jsonb),
    'beta_bytes', (public.beta_sessions_usage() ->> 'total_bytes')::bigint,
    'beta_cap_bytes', 7::bigint * 1024 * 1024 * 1024,
    'ai_requests_month', coalesce((
      select jsonb_object_agg(k.request_kind, k.n)
      from (
        select coalesce(request_kind, 'unknown') as request_kind,
               count(*) as n
        from public.ai_credit_ledger
        where kind = 'consume'
          and created_at >= date_trunc('month', now())
        group by 1
      ) k), '{}'::jsonb),
    'ai_cost_month', null
  )
$$;

-- One page of users, newest first. p_filter: null/'' (all), 'tester',
-- 'reviewer', 'beta' (has a beta session or a "Count wrong?" report),
-- 'banned', 'admin'. Consent choices live only on the phone, so they are
-- not listed here.
create or replace function public.admin_list_users(
  p_search text, p_filter text, p_limit integer, p_offset integer)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_search text := nullif(trim(coalesce(p_search, '')), '');
  v_filter text := nullif(coalesce(p_filter, ''), '');
  v_limit integer := least(greatest(coalesce(p_limit, 50), 1), 200);
  v_offset integer := greatest(coalesce(p_offset, 0), 0);
  v_pattern text;
  v_total bigint;
  v_rows jsonb;
begin
  if v_filter is not null
     and v_filter not in ('tester', 'reviewer', 'beta', 'banned', 'admin') then
    raise exception 'invalid_filter' using errcode = '22023';
  end if;
  if v_search is not null then
    v_pattern := '%' || replace(replace(replace(v_search, '\', '\\'),
                                        '%', '\%'), '_', '\_') || '%';
  end if;
  with matched as (
    select u.* from auth.users u
    where (v_pattern is null or u.email ilike v_pattern)
      and (v_filter is null
        or (v_filter = 'tester'
            and u.email ~ '^tester[0-9]+@repcoach-ai\.duckdns\.org$')
        or (v_filter = 'reviewer'
            and u.email ~ '^reviewer-[a-z]+@repcoach-ai\.duckdns\.org$')
        or (v_filter = 'beta' and (
              exists (select 1 from public.beta_sessions b
                      where b.user_id = u.id)
           or exists (select 1 from public.beta_feedback f
                      where f.user_id = u.id)))
        or (v_filter = 'banned' and u.banned_until > now())
        or (v_filter = 'admin' and exists (
              select 1 from public.admin_users a where a.user_id = u.id)))
  ), page as (
    select * from matched order by created_at desc, id
    limit v_limit offset v_offset
  )
  select (select count(*) from matched),
    coalesce(jsonb_agg(jsonb_build_object(
      'id', p.id,
      'email', p.email,
      'provider', coalesce(p.raw_app_meta_data ->> 'provider', 'email'),
      'created_at', p.created_at,
      'last_sign_in_at', p.last_sign_in_at,
      'banned', coalesce(p.banned_until > now(), false),
      'admin', exists (select 1 from public.admin_users a
                       where a.user_id = p.id),
      'account_type', coalesce(p.raw_app_meta_data ->> 'repcoach_account_type',
                               'user'),
      'beta_upload', coalesce(
        (p.raw_app_meta_data ->> 'repcoach_beta_upload')::boolean, true),
      'workouts', (select count(*) from public.workouts w
                   where w.user_id = p.id and w.deleted_at is null),
      'reps', (select coalesce(sum(w.reps), 0) from public.workouts w
               where w.user_id = p.id and w.deleted_at is null),
      'ai_credits', public.ai_credit_balance_of(p.id),
      'ai_used', (select count(*) from public.ai_credit_ledger l
                  where l.user_id = p.id and l.kind = 'consume'),
      'beta_sessions', (select count(*) from public.beta_sessions b
                        where b.user_id = p.id),
      'beta_feedback', (select count(*) from public.beta_feedback f
                        where f.user_id = p.id)
    ) order by p.created_at desc, p.id), '[]'::jsonb)
    into v_total, v_rows
  from page p;
  return jsonb_build_object('total', v_total, 'limit', v_limit,
                            'offset', v_offset, 'users', v_rows);
end $$;

-- One user's details. No AI content: answers are fetched one at a time,
-- and audited, by admin-api.
create or replace function public.admin_user_detail(p_user uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'workouts', coalesce((
      select jsonb_agg(jsonb_build_object(
        'client_id', w.client_id, 'started_at', w.started_at,
        'exercise_id', w.exercise_id, 'reps', w.reps,
        'duration_seconds', w.duration_seconds, 'manual', w.manual,
        'partial', w.partial) order by w.started_at desc)
      from (select * from public.workouts
            where user_id = p_user and deleted_at is null
            order by started_at desc limit 100) w), '[]'::jsonb),
    'ai_requests', coalesce((
      select jsonb_agg(jsonb_build_object(
        'request_id', l.request_id, 'kind', l.request_kind,
        'amount', l.amount, 'created_at', l.created_at,
        'refunded', exists (select 1 from public.ai_credit_ledger r
                            where r.user_id = p_user and r.kind = 'refund'
                              and r.request_id = l.request_id),
        'has_content', exists (select 1 from public.ai_daily_pick d
                               where d.user_id = p_user
                                 and d.request_id = l.request_id
                                 and d.answer is not null))
        order by l.created_at desc)
      from (select * from public.ai_credit_ledger
            where user_id = p_user and kind = 'consume'
            order by created_at desc limit 50) l), '[]'::jsonb),
    'credit_ledger', coalesce((
      select jsonb_agg(jsonb_build_object('kind', c.kind, 'amount', c.amount,
        'created_at', c.created_at) order by c.created_at desc)
      from (select * from public.ai_credit_ledger
            where user_id = p_user and kind <> 'consume'
            order by created_at desc limit 20) c), '[]'::jsonb),
    'ai_credits', public.ai_credit_balance_of(p_user),
    'beta_feedback', coalesce((
      select jsonb_agg(jsonb_build_object('id', f.id,
        'exercise_id', f.exercise_id, 'app_reps', f.app_reps,
        'user_reps', f.user_reps, 'camera_angle', f.camera_angle,
        'app_version', f.app_version, 'platform', f.platform,
        'created_at', f.created_at) order by f.created_at desc)
      from public.beta_feedback f where f.user_id = p_user), '[]'::jsonb),
    'beta_sessions', coalesce((
      select jsonb_agg(jsonb_build_object('id', b.id,
        'exercise_id', b.exercise_id, 'bytes', b.bytes, 'status', b.status,
        'sidecar', b.sidecar, 'created_at', b.created_at,
        'completed_at', b.completed_at) order by b.created_at desc)
      from public.beta_sessions b where b.user_id = p_user), '[]'::jsonb),
    'audit', coalesce((
      select jsonb_agg(jsonb_build_object('action', a.action,
        'admin_id', a.admin_id, 'created_at', a.created_at)
        order by a.created_at desc)
      from (select * from public.admin_audit_log
            where target_user_id = p_user
            order by created_at desc limit 20) a), '[]'::jsonb)
  )
$$;

-- Adds p_amount credits (p_set false) or sets the balance to p_amount
-- (p_set true) with one admin_adjust ledger row. Returns the new balance.
create or replace function public.admin_credit_adjust(
  p_user uuid, p_amount integer, p_set boolean)
returns integer language plpgsql security definer set search_path = '' as $$
declare
  v_delta integer;
begin
  if p_amount is null or p_amount < -1000 or p_amount > 1000
     or (p_set and p_amount < 0) then
    raise exception 'invalid_amount' using errcode = '22023';
  end if;
  if not exists (select 1 from auth.users where id = p_user) then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  perform public.ai_credit_lock(p_user);
  -- This week's allowance first, as the app's balance call would, so
  -- "set to N" is not undone by the next weekly top-up.
  perform public.ai_credit_grant_week(p_user);
  v_delta := case when p_set
                  then p_amount - public.ai_credit_balance_of(p_user)
                  else p_amount end;
  if v_delta <> 0 then
    if v_delta < -1000 or v_delta > 1000 then
      raise exception 'invalid_amount' using errcode = '22023';
    end if;
    insert into public.ai_credit_ledger (user_id, kind, amount)
    values (p_user, 'admin_adjust', v_delta);
  end if;
  return public.ai_credit_balance_of(p_user);
end $$;

-- Sample history for a new account (create_user with sample_history): the
-- same workouts and plan documents as tool/seed_demo_accounts.py, written
-- through the app's own sync functions acting as that user for this
-- transaction only.
create or replace function public.admin_seed_history(
  p_user uuid, p_workouts jsonb, p_plans jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_claims text := current_setting('request.jwt.claims', true);
begin
  if not exists (select 1 from auth.users where id = p_user) then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  perform set_config('request.jwt.claims',
    json_build_object('sub', p_user, 'role', 'authenticated')::text, true);
  perform public.sync_push_workouts(p_workouts);
  perform public.sync_push_plans(p_plans);
  perform set_config('request.jwt.claims', coalesce(v_claims, ''), true);
end $$;

revoke all on function public.admin_rate_hit(uuid, boolean, integer, integer)
  from public, anon, authenticated;
revoke all on function public.admin_created_last_hour(uuid)
  from public, anon, authenticated;
revoke all on function public.admin_tester_numbers()
  from public, anon, authenticated;
revoke all on function public.admin_overview() from public, anon, authenticated;
revoke all on function public.admin_list_users(text, text, integer, integer)
  from public, anon, authenticated;
revoke all on function public.admin_user_detail(uuid)
  from public, anon, authenticated;
revoke all on function public.admin_credit_adjust(uuid, integer, boolean)
  from public, anon, authenticated;
revoke all on function public.admin_seed_history(uuid, jsonb, jsonb)
  from public, anon, authenticated;
revoke all on function public.admin_audit_log_immutable()
  from public, anon, authenticated;

-- Retention (PM 2026-12-21): audit rows are kept one year. Run daily by
-- pg_cron (supabase/README.md); no API role may call it.
create or replace function public.purge_admin_audit_log(
  p_older_than interval default interval '365 days')
returns int language plpgsql security definer set search_path = '' as $$
declare v_rows int;
begin
  if p_older_than < interval '365 days' then
    raise exception 'admin audit rows are kept at least 365 days'
      using errcode = '22023';
  end if;
  perform set_config('repcoach.admin_audit_purge', 'on', true);
  delete from public.admin_audit_log where created_at < now() - p_older_than;
  get diagnostics v_rows = row_count;
  perform set_config('repcoach.admin_audit_purge', 'off', true);
  return v_rows;
end $$;
revoke execute on function public.purge_admin_audit_log(interval)
  from public, anon, authenticated, service_role;

grant execute on function public.admin_rate_hit(uuid, boolean, integer, integer)
  to service_role;
grant execute on function public.admin_created_last_hour(uuid) to service_role;
grant execute on function public.admin_tester_numbers() to service_role;
grant execute on function public.admin_overview() to service_role;
grant execute on function public.admin_list_users(text, text, integer, integer)
  to service_role;
grant execute on function public.admin_user_detail(uuid) to service_role;
grant execute on function public.admin_credit_adjust(uuid, integer, boolean)
  to service_role;
grant execute on function public.admin_seed_history(uuid, jsonb, jsonb)
  to service_role;
