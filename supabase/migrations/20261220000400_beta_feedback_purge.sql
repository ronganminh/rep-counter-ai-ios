-- Beta feedback retention (PM 2026-12-20, L-D72): "Count wrong?" reports are
-- deleted automatically after 180 days (data minimisation), and with the
-- account (on delete cascade, 20261220000100). purge_beta_feedback() is for
-- pg_cron only; no app role can call it (supabase/README.md).
--
-- Down (manual): select cron.unschedule('purge-beta-feedback');
--   drop function public.purge_beta_feedback(interval);

create or replace function public.purge_beta_feedback(
  p_older_than interval default interval '180 days')
returns int language plpgsql security definer set search_path = '' as $$
declare
  v_rows int;
begin
  delete from public.beta_feedback where created_at < now() - p_older_than;
  get diagnostics v_rows = row_count;
  return v_rows;
end $$;

revoke execute on function public.purge_beta_feedback(interval)
  from public, anon, authenticated, service_role;
