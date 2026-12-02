-- 159 · Strict RBAC, least-privilege SQL grants, and SECURITY DEFINER lockdown.
--
-- Closes P0/P1 findings from the live security audit:
--   1. Revokes anon/authenticated access to SECURITY DEFINER drug-import and
--      parameterized admin RPCs (`import_drug_batch`, `sync_longchau_drug_batch`,
--      `get_dashboard_stats(uuid)`).
--   2. Enforces `service_role` or `public.is_admin()` inside `get_dashboard_stats()`
--      and `get_revenue_last_7_days()`, revoking `anon`.
--   3. Pins `search_path = ''` on all 9 functions flagged by Supabase Security Advisor
--      and enforces `private.can_access_patient()` in `get_member_adherence()`.
--   4. Revokes excess `anon` grants on all private/domain tables, revokes client
--      write grants on server-owned tables, restricts INSERT columns on
--      `payout_accounts`, `pharmacist_credentials`, and `pharmacist_applications`,
--      and scopes `{public}` RLS policies strictly `TO authenticated`.
--
-- Idempotent; safe to re-run.

begin;

-- ---------------------------------------------------------------------------
-- 1. P0 SECURITY DEFINER RPC lockdown
-- ---------------------------------------------------------------------------

revoke all on function public.import_drug_batch(jsonb) from public, anon, authenticated;
grant execute on function public.import_drug_batch(jsonb) to service_role;

revoke all on function public.sync_longchau_drug_batch(jsonb) from public, anon, authenticated;
grant execute on function public.sync_longchau_drug_batch(jsonb) to service_role;

create or replace function public.get_dashboard_stats(p_admin uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_role text;
begin
  select role into v_role from public.users where id = p_admin;
  if v_role is distinct from 'ADMIN' then
    raise exception 'forbidden: not an admin' using errcode = '42501';
  end if;

  return (
    with
    new_users_this_month as (
      select count(*) as val from public.users
      where role in ('PATIENT', 'CAREGIVER')
        and deleted_at is null
        and date_trunc('month', created_at) = date_trunc('month', now())
    ),
    new_users_last_month as (
      select count(*) as val from public.users
      where role in ('PATIENT', 'CAREGIVER')
        and deleted_at is null
        and date_trunc('month', created_at) = date_trunc('month', now() - interval '1 month')
    ),
    gmv_current as (
      select coalesce(sum(amount), 0) as val from public.payments
      where status = 'PAID'
        and date_trunc('month', paid_at) = date_trunc('month', now())
    ),
    gmv_last as (
      select coalesce(sum(amount), 0) as val from public.payments
      where status = 'PAID'
        and date_trunc('month', paid_at) = date_trunc('month', now() - interval '1 month')
    ),
    verified_pharmacists as (
      select count(*) as val from public.pharmacist_applications where status = 'APPROVED'
    ),
    unresolved_complaints as (
      select count(*) as val from public.reports where status in ('OPEN', 'IN_PROGRESS', 'PENDING')
    ),
    pending_pharmacist_apps as (
      select count(*) as val from public.pharmacist_applications where status = 'PENDING'
    ),
    pending_withdraw_requests as (
      select count(*) as val from public.withdraw_requests where status = 'PENDING'
    ),
    pending_withdraw_amount as (
      select coalesce(sum(amount), 0) as val from public.withdraw_requests where status = 'PENDING'
    )
    select jsonb_build_object(
      'new_users_this_month',      (select val from new_users_this_month),
      'new_users_last_month',      (select val from new_users_last_month),
      'gmv_current_month',         (select val from gmv_current),
      'gmv_last_month',            (select val from gmv_last),
      'verified_pharmacists',      (select val from verified_pharmacists),
      'unresolved_complaints',     (select val from unresolved_complaints),
      'pending_pharmacist_apps',   (select val from pending_pharmacist_apps),
      'pending_withdraw_requests', (select val from pending_withdraw_requests),
      'pending_withdraw_amount',   (select val from pending_withdraw_amount)
    )
  );
end;
$$;
revoke all on function public.get_dashboard_stats(uuid) from public, anon, authenticated;
grant execute on function public.get_dashboard_stats(uuid) to service_role;

create or replace function public.get_dashboard_stats()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not (
    coalesce(auth.role(), '') = 'service_role'
    or coalesce(current_setting('role', true), '') = 'service_role'
    or (coalesce(auth.role(), '') = '' and session_user in ('postgres', 'supabase_admin'))
    or public.is_admin()
  ) then
    raise exception 'forbidden: admin required' using errcode = '42501';
  end if;

  return (
    with
    new_users_this_month as (
      select count(*) as val from public.users
      where role in ('PATIENT', 'CAREGIVER')
        and deleted_at is null
        and date_trunc('month', created_at) = date_trunc('month', now())
    ),
    new_users_last_month as (
      select count(*) as val from public.users
      where role in ('PATIENT', 'CAREGIVER')
        and deleted_at is null
        and date_trunc('month', created_at) = date_trunc('month', now() - interval '1 month')
    ),
    gmv_current as (
      select coalesce(sum(amount), 0) as val from public.payments
      where status = 'PAID'
        and date_trunc('month', paid_at) = date_trunc('month', now())
    ),
    gmv_last as (
      select coalesce(sum(amount), 0) as val from public.payments
      where status = 'PAID'
        and date_trunc('month', paid_at) = date_trunc('month', now() - interval '1 month')
    ),
    verified_pharmacists as (
      select count(*) as val from public.pharmacist_applications where status = 'APPROVED'
    ),
    unresolved_complaints as (
      select count(*) as val from public.reports where status in ('OPEN', 'IN_PROGRESS', 'PENDING')
    ),
    pending_pharmacist_apps as (
      select count(*) as val from public.pharmacist_applications where status = 'PENDING'
    ),
    pending_withdraw_requests as (
      select count(*) as val from public.withdraw_requests where status = 'PENDING'
    ),
    pending_withdraw_amount as (
      select coalesce(sum(amount), 0) as val from public.withdraw_requests where status = 'PENDING'
    )
    select jsonb_build_object(
      'new_users_this_month',      (select val from new_users_this_month),
      'new_users_last_month',      (select val from new_users_last_month),
      'gmv_current_month',         (select val from gmv_current),
      'gmv_last_month',            (select val from gmv_last),
      'verified_pharmacists',      (select val from verified_pharmacists),
      'unresolved_complaints',     (select val from unresolved_complaints),
      'pending_pharmacist_apps',   (select val from pending_pharmacist_apps),
      'pending_withdraw_requests', (select val from pending_withdraw_requests),
      'pending_withdraw_amount',   (select val from pending_withdraw_amount)
    )
  );
end;
$$;
revoke all on function public.get_dashboard_stats() from public, anon;
grant execute on function public.get_dashboard_stats() to authenticated, service_role;

create or replace function public.get_revenue_last_7_days()
returns table(date date, revenue numeric)
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not (
    coalesce(auth.role(), '') = 'service_role'
    or coalesce(current_setting('role', true), '') = 'service_role'
    or (coalesce(auth.role(), '') = '' and session_user in ('postgres', 'supabase_admin'))
    or public.is_admin()
  ) then
    raise exception 'forbidden: admin required' using errcode = '42501';
  end if;

  return query
    select
      d::date as date,
      coalesce(sum(p.amount), 0) as revenue
    from generate_series(
      now() - interval '6 days',
      now(),
      interval '1 day'
    ) as d
    left join public.payments p
      on p.status = 'PAID'
     and date_trunc('day', p.paid_at) = date_trunc('day', d)
    group by d
    order by d asc;
end;
$$;
revoke all on function public.get_revenue_last_7_days() from public, anon;
grant execute on function public.get_revenue_last_7_days() to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 2. Pin search_path & ownership checks on remaining functions
-- ---------------------------------------------------------------------------

create or replace function public.get_member_adherence(p_member_id uuid, p_days integer)
returns jsonb
language plpgsql
set search_path = ''
as $$
declare
  v_today date := (now() at time zone 'Asia/Ho_Chi_Minh')::date;
  v_start_date date;
  v_on_time int := 0;
  v_late int := 0;
  v_missed int := 0;
  v_skipped int := 0;
  v_recent_missed jsonb := '[]'::jsonb;
  v_weekly_trend jsonb := '[]'::jsonb;
begin
  if auth.uid() is not null and not private.can_access_patient(p_member_id) then
    raise exception 'forbidden: cannot access patient adherence' using errcode = '42501';
  end if;

  v_start_date := v_today - p_days;

  select
    coalesce(sum(case when l.status = 'TAKEN' and l.taken_at <= ((l.scheduled_date + l.scheduled_time) at time zone 'Asia/Ho_Chi_Minh') + interval '30 minutes' then 1 else 0 end), 0),
    coalesce(sum(case when l.status = 'TAKEN' and l.taken_at > ((l.scheduled_date + l.scheduled_time) at time zone 'Asia/Ho_Chi_Minh') + interval '30 minutes' then 1 else 0 end), 0),
    coalesce(sum(case when l.status = 'MISSED' then 1 else 0 end), 0),
    coalesce(sum(case when l.status = 'SKIPPED' then 1 else 0 end), 0)
  into v_on_time, v_late, v_missed, v_skipped
  from public.medication_logs l
  join public.medication_schedules s on l.schedule_id = s.id
  join public.medication_plans p on s.plan_id = p.id
  where p.patient_id = p_member_id
    and l.scheduled_date >= v_start_date
    and l.scheduled_date <= v_today;

  with missed_logs as (
    select l.scheduled_time, l.scheduled_date, l.status, s.plan_id
    from public.medication_logs l
    join public.medication_schedules s on l.schedule_id = s.id
    join public.medication_plans p on s.plan_id = p.id
    where p.patient_id = p_member_id
      and l.status in ('MISSED', 'SKIPPED')
      and l.scheduled_date >= v_start_date
      and l.scheduled_date <= v_today
    order by l.scheduled_date desc, l.scheduled_time desc
    limit 3
  )
  select coalesce(jsonb_agg(
    jsonb_build_object(
      'drug_name', coalesce(p.custom_medicine_name, 'Thuốc'),
      'scheduled_time', ml.scheduled_time,
      'scheduled_date', ml.scheduled_date,
      'status', ml.status
    )
  ), '[]'::jsonb)
  into v_recent_missed
  from missed_logs ml
  join public.medication_plans p on ml.plan_id = p.id;

  with weeks as (
    select generate_series(0, 4) as week_idx
  ),
  week_stats as (
    select
      (v_today - l.scheduled_date) / 7 as week_idx,
      count(*) as total_doses,
      sum(case when l.status = 'TAKEN' and l.taken_at <= ((l.scheduled_date + l.scheduled_time) at time zone 'Asia/Ho_Chi_Minh') + interval '30 minutes' then 1 else 0 end) as on_time_doses
    from public.medication_logs l
    join public.medication_schedules s on l.schedule_id = s.id
    join public.medication_plans p on s.plan_id = p.id
    where p.patient_id = p_member_id
      and l.scheduled_date >= v_today - 34
      and l.scheduled_date <= v_today
    group by (v_today - l.scheduled_date) / 7
  )
  select coalesce(jsonb_agg(
    coalesce(
      case when ws.total_doses > 0 then (ws.on_time_doses * 100) / ws.total_doses else 0 end,
      0
    ) order by w.week_idx desc
  ), '[]'::jsonb)
  into v_weekly_trend
  from weeks w
  left join week_stats ws on w.week_idx = ws.week_idx;

  return jsonb_build_object(
    'on_time', v_on_time,
    'late', v_late,
    'missed', v_missed,
    'skipped', v_skipped,
    'recent_missed', v_recent_missed,
    'weekly_trend', v_weekly_trend
  );
end;
$$;
revoke all on function public.get_member_adherence(uuid, integer) from public, anon;
grant execute on function public.get_member_adherence(uuid, integer) to authenticated, service_role;

alter function public.custom_access_token_hook(jsonb) set search_path = '';
alter function public.lock_report_assessment_on_resolve() set search_path = '';
alter function public.review_pharmacist_application(uuid, uuid, boolean, text) set search_path = '';
alter function public.set_report_resolved_at() set search_path = '';
alter function public.touch_updated_at() set search_path = '';

-- Revoke anon execute from authenticated-only / trigger / internal helper functions.
revoke all on function public.is_admin() from public, anon;
grant execute on function public.is_admin() to authenticated, service_role;

revoke all on function public.get_accessible_patients() from public, anon;
grant execute on function public.get_accessible_patients() to authenticated, service_role;

revoke all on function public.call_records_participants() from public, anon, authenticated;
revoke all on function public.grant_pharmacist_on_approval() from public, anon, authenticated;
revoke all on function public.handle_new_user() from public, anon, authenticated;
revoke all on function public.lock_report_assessment_on_resolve() from public, anon, authenticated;
revoke all on function public.set_report_resolved_at() from public, anon, authenticated;
revoke all on function public.touch_updated_at() from public, anon, authenticated;
revoke all on function public.guard_on_duty_suspended() from public, anon, authenticated;

revoke all on function private.can_access_patient(uuid) from public, anon;
grant execute on function private.can_access_patient(uuid) to authenticated, service_role;

revoke all on function private.can_edit_patient(uuid) from public, anon;
grant execute on function private.can_edit_patient(uuid) to authenticated, service_role;

revoke all on function private.caregiver_of(text, boolean) from public, anon;
grant execute on function private.caregiver_of(text, boolean) to authenticated, service_role;

revoke all on function private.end_order_chat(uuid, timestamptz) from public, anon, authenticated;
revoke all on function private.order_dto(public.orders) from public, anon, authenticated;
revoke all on function private.order_for_pharmacist(uuid, uuid) from public, anon, authenticated;
revoke all on function private.order_new_push(public.orders) from public, anon, authenticated;
revoke all on function private.order_next_pharmacist(uuid, uuid) from public, anon, authenticated;
revoke all on function private.order_push(uuid, text, text, text, uuid) from public, anon, authenticated;
revoke all on function private.order_route_next(uuid, text, text, timestamptz) from public, anon, authenticated;
revoke all on function private.plan_session_settle() from public, anon, authenticated;
revoke all on function private.quota_on_phone() from public, anon, authenticated;
revoke all on function private.quota_on_subscription() from public, anon, authenticated;
revoke all on function private.report_order_from_session() from public, anon, authenticated;
revoke all on function private.family_switches_on_leave() from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 3. Defense-in-depth table & column privileges
-- ---------------------------------------------------------------------------

-- No public table is intended for anonymous direct reads/writes.
revoke all on table
  public.account_requests,
  public.ai_chat_messages,
  public.ai_chat_sessions,
  public.ai_message_feedback,
  public.availability_periods,
  public.broadcast_deliveries,
  public.broadcasts,
  public.call_records,
  public.clinical_monographs,
  public.commercial_drug_details,
  public.commercial_drugs,
  public.food_tags,
  public.foods,
  public.health_profiles,
  public.medication_logs,
  public.medication_plans,
  public.medication_schedules,
  public.medicine_knowledge_vectors,
  public.payments,
  public.payout_accounts,
  public.pharmacist_applications,
  public.pharmacist_credentials,
  public.pharmacist_flag_events,
  public.pharmacist_profiles,
  public.prescriptions,
  public.report_assessments,
  public.report_events,
  public.report_routing_rules,
  public.subscription_packages,
  public.subscriptions,
  public.users,
  public.vital_readings,
  public.wallets,
  public.withdraw_requests,
  public.payable_calls
from anon;

-- Server-owned / read-only catalog tables: revoke client writes from authenticated.
revoke insert, update, delete, truncate, trigger, references on table
  public.payments,
  public.subscriptions,
  public.subscription_packages,
  public.call_records,
  public.clinical_monographs,
  public.commercial_drugs,
  public.commercial_drug_details,
  public.foods,
  public.food_tags,
  public.wallets,
  public.withdraw_requests,
  public.broadcasts,
  public.broadcast_deliveries,
  public.report_assessments,
  public.report_events,
  public.report_routing_rules,
  public.pharmacist_flag_events,
  public.medicine_knowledge_vectors,
  public.prescriptions
from authenticated;

revoke select on table
  public.wallets,
  public.withdraw_requests,
  public.broadcasts,
  public.broadcast_deliveries,
  public.report_assessments,
  public.report_events,
  public.report_routing_rules,
  public.pharmacist_flag_events,
  public.medicine_knowledge_vectors,
  public.prescriptions
from authenticated;

-- Users & pharmacist_profiles: clients never INSERT/DELETE/TRUNCATE directly.
revoke insert, delete, truncate, trigger, references on table
  public.users,
  public.pharmacist_profiles
from authenticated;

-- Restrict INSERT columns on payout_accounts, pharmacist_credentials, and pharmacist_applications
-- so clients cannot pre-populate admin review/verification fields.
revoke insert, delete, truncate, trigger, references on table public.payout_accounts from authenticated;
grant insert (
  user_id, bank_bin, bank_name, account_number, account_holder_name, payment_qr_path, status
) on public.payout_accounts to authenticated;

revoke insert, update, delete, truncate, trigger, references on table public.pharmacist_credentials from authenticated;
grant insert (
  user_id, kind, title, reference, issuer, issued_on, expires_on, file_path, verified
) on public.pharmacist_credentials to authenticated;

revoke insert, delete, truncate, trigger, references on table public.pharmacist_applications from authenticated;
grant insert (
  user_id, status, certificate_name, licence_number, licence_issuer, licence_issued_on,
  licence_year, specialties, workplace, years_experience, certificate_path, id_document_paths,
  portrait_path, extra_certificate_paths, terms_version, terms_accepted_at, bank_bin,
  bank_name, account_number, account_holder_name, payment_qr_path, proposed_fee_vnd,
  pharmacy_name, pharmacy_address, pharmacy_phone, pharmacy_gpp_number, pharmacy_logo_path
) on public.pharmacist_applications to authenticated;

-- ---------------------------------------------------------------------------
-- 4. Scope legacy {public} RLS policies strictly TO authenticated + initplan
-- ---------------------------------------------------------------------------

drop policy if exists "requests_own" on public.account_requests;
create policy "requests_own" on public.account_requests
  for all to authenticated
  using (user_id = (select auth.uid()) or public.is_admin())
  with check (user_id = (select auth.uid()));

drop policy if exists "periods_own_write" on public.availability_periods;
create policy "periods_own_write" on public.availability_periods
  for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

drop policy if exists "periods_read" on public.availability_periods;
create policy "periods_read" on public.availability_periods
  for select to authenticated
  using ((select auth.uid()) is not null);

drop policy if exists "payout_admin_update" on public.payout_accounts;
create policy "payout_admin_update" on public.payout_accounts
  for update to authenticated
  using (public.is_admin())
  with check (public.is_admin());

drop policy if exists "payout_own_insert" on public.payout_accounts;
create policy "payout_own_insert" on public.payout_accounts
  for insert to authenticated
  with check (user_id = (select auth.uid()) and status = 'PENDING');

drop policy if exists "payout_own_read" on public.payout_accounts;
create policy "payout_own_read" on public.payout_accounts
  for select to authenticated
  using (user_id = (select auth.uid()) or public.is_admin());

drop policy if exists "applications_admin_update" on public.pharmacist_applications;
create policy "applications_admin_update" on public.pharmacist_applications
  for update to authenticated
  using (public.is_admin())
  with check (public.is_admin());

drop policy if exists "applications_own_insert" on public.pharmacist_applications;
create policy "applications_own_insert" on public.pharmacist_applications
  for insert to authenticated
  with check (user_id = (select auth.uid()) and status = 'PENDING');

drop policy if exists "applications_own_read" on public.pharmacist_applications;
create policy "applications_own_read" on public.pharmacist_applications
  for select to authenticated
  using (user_id = (select auth.uid()) or public.is_admin());

drop policy if exists "credentials_own" on public.pharmacist_credentials;
create policy "credentials_own" on public.pharmacist_credentials
  for select to authenticated
  using (user_id = (select auth.uid()) or public.is_admin());

drop policy if exists "credentials_own_insert" on public.pharmacist_credentials;
create policy "credentials_own_insert" on public.pharmacist_credentials
  for insert to authenticated
  with check (user_id = (select auth.uid()) and verified = false);

drop policy if exists "profiles_own_update" on public.pharmacist_profiles;
create policy "profiles_own_update" on public.pharmacist_profiles
  for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

drop policy if exists "profiles_read" on public.pharmacist_profiles;
create policy "profiles_read" on public.pharmacist_profiles
  for select to authenticated
  using ((select auth.uid()) is not null);

notify pgrst, 'reload schema';

commit;

-- Verification queries:
-- select has_function_privilege('anon', 'public.import_drug_batch(jsonb)', 'EXECUTE');        -- false
-- select has_function_privilege('authenticated', 'public.import_drug_batch(jsonb)', 'EXECUTE'); -- false
-- select has_function_privilege('anon', 'public.get_dashboard_stats()', 'EXECUTE');           -- false
-- select has_function_privilege('anon', 'public.get_revenue_last_7_days()', 'EXECUTE');       -- false
-- select has_column_privilege('authenticated', 'public.users', 'fcm_token', 'SELECT');        -- false
-- select rolconfig from pg_roles where rolname = 'authenticator';                             -- has pgrst.db_pre_request
