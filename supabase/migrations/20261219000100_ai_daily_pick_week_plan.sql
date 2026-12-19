-- BR-05 PR C (L-D67): price per kind, the free daily pick and the week plan.
--
-- 1. ai_credit_consume takes the price (p_amount, 0 or 1; DN-3 = B). The
--    ai-request function passes it from its KIND_COST table: daily_pick 0,
--    every other kind 1. The old three-argument call still works (the
--    default is 1), so a function deployed before this one keeps charging 1.
--    A price of 0 writes a zero-amount 'consume' row: nothing is taken from
--    the balance, the request id stays used (duplicates as before), and the
--    request counts toward AI_MONTHLY_LIMIT_TOTAL but not toward the
--    per-user daily limit.
-- 2. Refunds give back what was taken (0 for a free request), never more.
-- 3. ai_daily_pick: at most one daily pick per user per UTC day. The first
--    request of the day claims the day; the answer is kept for that day so
--    a second request gets the same answer without a provider call. Only
--    the owner can read their rows; older days are removed when a new day
--    is claimed, and everything goes with the account (cascade).
--    Retention (privacy policy §15, L-D68): purge_ai_daily_pick() removes
--    rows older than 7 days for users who stop opening the app; the owner
--    schedules it daily with pg_cron (supabase/README.md).
-- 4. New request kinds: daily_pick (0) and week_plan (1).
--
-- Down (manual, not run by tooling): unschedule purge-ai-daily-pick, drop
-- purge_ai_daily_pick and the ai_daily_pick functions and
-- table, re-create ai_credit_consume(uuid, text, text) and ai_credit_refund
-- from 20261125000200_reminder_batch.sql / 20261029000200_ai_credits.sql,
-- and restore the request_kind check without the two new kinds.

-- 4. Kinds.
alter table public.ai_credit_ledger
  drop constraint if exists ai_credit_ledger_request_kind_check;
alter table public.ai_credit_ledger
  add constraint ai_credit_ledger_request_kind_check
  check (request_kind in ('coach_chat', 'advanced_analysis', 'progress_review',
                          'workout_review', 'plan_suggestion', 'reminder_batch',
                          'daily_pick', 'week_plan'));

-- 1. One function with the price as a fourth argument (default 1). The
-- three-argument version is dropped so that calls are never ambiguous.
drop function if exists public.ai_credit_consume(uuid, text, text);

create or replace function public.ai_credit_consume(
  p_user uuid, p_request_id text, p_kind text, p_amount int default 1)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_status text;
begin
  if p_user is null or p_request_id is null or p_amount is null
     or p_amount not in (0, 1)
     or p_kind not in ('coach_chat', 'advanced_analysis', 'progress_review',
                       'workout_review', 'plan_suggestion', 'reminder_batch',
                       'daily_pick', 'week_plan') then
    raise exception 'invalid_argument' using errcode = '22023';
  end if;
  perform public.ai_credit_lock(p_user);
  perform public.ai_credit_grant_week(p_user);
  if exists (select 1 from public.ai_credit_ledger
             where user_id = p_user and request_id = p_request_id
               and kind = 'consume') then
    v_status := 'duplicate';
  elsif public.ai_credit_balance_of(p_user) < p_amount then
    v_status := 'insufficient';
  else
    insert into public.ai_credit_ledger
      (user_id, kind, amount, request_id, request_kind)
    values (p_user, 'consume', -p_amount, p_request_id, p_kind);
    v_status := 'charged';
  end if;
  return public.ai_credit_state(p_user) || jsonb_build_object('status', v_status);
end $$;

-- 2. Refund what the charge took (0 for a free request: the row still marks
-- the request as not delivered, so it leaves the usage counts).
create or replace function public.ai_credit_refund(
  p_user uuid, p_request_id text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_refunded boolean := false;
  v_taken int;
begin
  if p_user is null or p_request_id is null then
    raise exception 'invalid_argument' using errcode = '22023';
  end if;
  perform public.ai_credit_lock(p_user);
  select -amount into v_taken from public.ai_credit_ledger
    where user_id = p_user and request_id = p_request_id and kind = 'consume';
  if found then
    insert into public.ai_credit_ledger (user_id, kind, amount, request_id)
    values (p_user, 'refund', v_taken, p_request_id)
    on conflict do nothing;
    v_refunded := found;
  end if;
  return public.ai_credit_state(p_user) || jsonb_build_object('refunded', v_refunded);
end $$;

-- Usage for the limits: the monthly total counts every delivered request,
-- daily picks included; the per-user daily limit leaves daily picks out.
create or replace function public.ai_usage_counts(p_user uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'user_today', (
      select count(*) from public.ai_credit_ledger c
      where c.user_id = p_user and c.kind = 'consume'
        and c.request_kind is distinct from 'daily_pick'
        and c.created_at >= date_trunc('day', now() at time zone 'utc') at time zone 'utc'
        and not exists (select 1 from public.ai_credit_ledger r
                        where r.user_id = c.user_id and r.request_id = c.request_id
                          and r.kind = 'refund')),
    'total_month', (
      select count(*) from public.ai_credit_ledger c
      where c.kind = 'consume'
        and c.created_at >= date_trunc('month', now() at time zone 'utc') at time zone 'utc'
        and not exists (select 1 from public.ai_credit_ledger r
                        where r.user_id = c.user_id and r.request_id = c.request_id
                          and r.kind = 'refund')))
$$;

-- 3. The daily pick of a UTC day. answer is null while the provider call
-- runs and after it failed (no second provider call that day).
create table if not exists public.ai_daily_pick (
  user_id uuid not null references auth.users (id) on delete cascade,
  day date not null,
  request_id text not null check (char_length(request_id) between 1 and 80),
  answer jsonb check (answer is null or jsonb_typeof(answer) = 'object'),
  created_at timestamptz not null default now(),
  primary key (user_id, day)
);

alter table public.ai_daily_pick enable row level security;
revoke all on public.ai_daily_pick from public, anon, authenticated;
grant select on public.ai_daily_pick to authenticated;
grant select, insert, update, delete on public.ai_daily_pick to service_role;

drop policy if exists "ai_daily_pick: owner can read" on public.ai_daily_pick;
create policy "ai_daily_pick: owner can read"
  on public.ai_daily_pick for select to authenticated
  using ((select auth.uid()) = user_id);

create or replace function public.ai_daily_pick_day()
returns date language sql stable set search_path = '' as $$
  select (now() at time zone 'utc')::date
$$;

-- ai-request (service role): claims today's pick for p_request_id.
-- status: 'claimed' (call the provider) | 'cached' (answer = today's pick) |
-- 'used' (today's pick was already asked for and has no answer).
create or replace function public.ai_daily_pick_claim(
  p_user uuid, p_request_id text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_day date := public.ai_daily_pick_day();
  v_row public.ai_daily_pick;
  v_status text;
begin
  if p_user is null or p_request_id is null then
    raise exception 'invalid_argument' using errcode = '22023';
  end if;
  perform public.ai_credit_lock(p_user);
  delete from public.ai_daily_pick where user_id = p_user and day < v_day;
  select * into v_row from public.ai_daily_pick
    where user_id = p_user and day = v_day;
  if not found then
    insert into public.ai_daily_pick (user_id, day, request_id)
    values (p_user, v_day, p_request_id);
    v_status := 'claimed';
  elsif v_row.answer is not null then
    v_status := 'cached';
  else
    v_status := 'used';
  end if;
  return jsonb_build_object(
    'status', v_status,
    'day', v_day,
    'answer', case when v_status = 'cached' then v_row.answer end,
    'balance', public.ai_credit_balance_of(p_user));
end $$;

-- ai-request (service role): stores the answer of the claim p_request_id.
create or replace function public.ai_daily_pick_save(
  p_user uuid, p_request_id text, p_answer jsonb)
returns boolean language plpgsql security definer set search_path = '' as $$
begin
  if p_user is null or p_request_id is null
     or jsonb_typeof(p_answer) is distinct from 'object' then
    raise exception 'invalid_argument' using errcode = '22023';
  end if;
  update public.ai_daily_pick set answer = p_answer
    where user_id = p_user and request_id = p_request_id and answer is null;
  return found;
end $$;

-- ai-request (service role): gives the day back when nothing was sent to
-- the provider (a usage limit or a ledger error before the call).
create or replace function public.ai_daily_pick_release(
  p_user uuid, p_request_id text)
returns boolean language plpgsql security definer set search_path = '' as $$
begin
  if p_user is null or p_request_id is null then
    raise exception 'invalid_argument' using errcode = '22023';
  end if;
  delete from public.ai_daily_pick
    where user_id = p_user and request_id = p_request_id and answer is null;
  return found;
end $$;

-- Retention: daily pick answers older than 7 days are removed (policy §15).
-- Run by the owner's pg_cron schedule (supabase/README.md); no app role
-- can call it.
create or replace function public.purge_ai_daily_pick(
  p_older_than interval default interval '7 days')
returns int language plpgsql security definer set search_path = '' as $$
declare
  v_rows int;
begin
  delete from public.ai_daily_pick
    where day < (now() at time zone 'utc')::date - p_older_than;
  get diagnostics v_rows = row_count;
  return v_rows;
end $$;

revoke execute on function public.purge_ai_daily_pick(interval)
  from public, anon, authenticated, service_role;

revoke execute on function
  public.ai_credit_consume(uuid, text, text, int),
  public.ai_credit_refund(uuid, text),
  public.ai_usage_counts(uuid),
  public.ai_daily_pick_day(),
  public.ai_daily_pick_claim(uuid, text),
  public.ai_daily_pick_save(uuid, text, jsonb),
  public.ai_daily_pick_release(uuid, text)
from public, anon, authenticated;

grant execute on function
  public.ai_credit_consume(uuid, text, text, int),
  public.ai_credit_refund(uuid, text),
  public.ai_usage_counts(uuid),
  public.ai_daily_pick_claim(uuid, text),
  public.ai_daily_pick_save(uuid, text, jsonb),
  public.ai_daily_pick_release(uuid, text)
to service_role;
