-- 188_db_rls_and_index_optimization.sql
--
-- Safe, zero-behavior-change database optimization derived from live catalog &
-- Supabase Advisor audit on drfamilyoi-db (2026-12-07):
--   1. Fix 10 `auth_rls_initplan` policies (`auth.uid()` -> `(select auth.uid())`)
--      so Postgres caches the JWT uid once per statement instead of per row.
--   2. Eliminate all 9 `multiple_permissive_policies` overlaps by splitting
--      `FOR ALL` write policies into `INSERT / UPDATE / DELETE` and merging
--      split `SELECT` / `UPDATE` policies with `OR` (100% identical visibility).
--   3. Drop 2 redundant indexes on `medication_logs` (identical to the unique
--      constraint `medication_logs_schedule_date_time_key`) and 1 unused GIN FTS
--      index on `commercial_drugs`.
--   4. Add 13 hot-path foreign-key covering indexes + 1 partial index on
--      `medication_logs` for pending dose reminders.
--   5. Drop temporary one-off backup/staging tables (`private.dfoi_500_backup`,
--      `private.dfoi_502_backup`, `public.thuocbietduoc_import`).
--   6. Preserve Application Honeypot functions (`admin_dump_users`,
--      `export_all_patients` from migration 163) untouched.
--
-- Idempotent (`DROP ... IF EXISTS` / `CREATE INDEX IF NOT EXISTS`).

begin;

-- ============================================================================
-- 1. Fix `auth_rls_initplan` (wrap bare `auth.uid()` in `(select auth.uid())`)
-- ============================================================================

drop policy if exists "subscriptions read own" on public.subscriptions;
create policy "subscriptions read own" on public.subscriptions
  for select to authenticated
  using (user_id = (select auth.uid()));

drop policy if exists "calls read participant" on public.call_records;
create policy "calls read participant" on public.call_records
  for select to authenticated
  using (((select auth.uid()) = pharmacist_id) or ((select auth.uid()) = patient_id));

drop policy if exists "call_quota_read_own" on public.call_quota_ledger;
create policy "call_quota_read_own" on public.call_quota_ledger
  for select to authenticated
  using ((owner_id = (select auth.uid())) or (member_id = (select auth.uid())));

drop policy if exists "kpi_read_own" on public.pharmacist_kpi_results;
create policy "kpi_read_own" on public.pharmacist_kpi_results
  for select to authenticated
  using (pharmacist_id = (select auth.uid()));

drop policy if exists "order_payouts_read_own" on public.order_payouts;
create policy "order_payouts_read_own" on public.order_payouts
  for select to authenticated
  using (pharmacist_id = (select auth.uid()));

drop policy if exists "addresses own read" on public.user_addresses;
create policy "addresses own read" on public.user_addresses
  for select to authenticated
  using (user_id = (select auth.uid()));

drop policy if exists "addresses own insert" on public.user_addresses;
create policy "addresses own insert" on public.user_addresses
  for insert to authenticated
  with check (user_id = (select auth.uid()));

drop policy if exists "addresses own update" on public.user_addresses;
create policy "addresses own update" on public.user_addresses
  for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

drop policy if exists "addresses own delete" on public.user_addresses;
create policy "addresses own delete" on public.user_addresses
  for delete to authenticated
  using (user_id = (select auth.uid()));

-- ============================================================================
-- 2. Eliminate `multiple_permissive_policies` (preserve exact row access)
-- ============================================================================

-- 2a. medication_plans (`plans read accessible` already covers every editable row)
drop policy if exists "plans write editable" on public.medication_plans;
drop policy if exists "plans insert editable" on public.medication_plans;
drop policy if exists "plans update editable" on public.medication_plans;
drop policy if exists "plans delete editable" on public.medication_plans;

create policy "plans insert editable" on public.medication_plans
  for insert to authenticated
  with check (private.can_edit_patient(patient_id));

create policy "plans update editable" on public.medication_plans
  for update to authenticated
  using (private.can_edit_patient(patient_id))
  with check (private.can_edit_patient(patient_id));

create policy "plans delete editable" on public.medication_plans
  for delete to authenticated
  using (private.can_edit_patient(patient_id));

-- 2b. medication_schedules (`schedules read accessible` already covers every editable row)
drop policy if exists "schedules write editable" on public.medication_schedules;
drop policy if exists "schedules insert editable" on public.medication_schedules;
drop policy if exists "schedules update editable" on public.medication_schedules;
drop policy if exists "schedules delete editable" on public.medication_schedules;

create policy "schedules insert editable" on public.medication_schedules
  for insert to authenticated
  with check (private.can_edit_patient(private.plan_patient(plan_id)));

create policy "schedules update editable" on public.medication_schedules
  for update to authenticated
  using (private.can_edit_patient(private.plan_patient(plan_id)))
  with check (private.can_edit_patient(private.plan_patient(plan_id)));

create policy "schedules delete editable" on public.medication_schedules
  for delete to authenticated
  using (private.can_edit_patient(private.plan_patient(plan_id)));

-- 2c. medication_logs (`logs read accessible` already covers every editable row)
drop policy if exists "logs write editable" on public.medication_logs;
drop policy if exists "logs insert editable" on public.medication_logs;
drop policy if exists "logs update editable" on public.medication_logs;
drop policy if exists "logs delete editable" on public.medication_logs;

create policy "logs insert editable" on public.medication_logs
  for insert to authenticated
  with check (private.can_edit_patient(private.schedule_patient(schedule_id)));

create policy "logs update editable" on public.medication_logs
  for update to authenticated
  using (private.can_edit_patient(private.schedule_patient(schedule_id)))
  with check (private.can_edit_patient(private.schedule_patient(schedule_id)));

create policy "logs delete editable" on public.medication_logs
  for delete to authenticated
  using (private.can_edit_patient(private.schedule_patient(schedule_id)));

-- 2d. availability_periods (`periods_read` allows all authenticated SELECTs)
drop policy if exists "periods_own_write" on public.availability_periods;
drop policy if exists "periods_own_insert" on public.availability_periods;
drop policy if exists "periods_own_update" on public.availability_periods;
drop policy if exists "periods_own_delete" on public.availability_periods;

create policy "periods_own_insert" on public.availability_periods
  for insert to authenticated
  with check (user_id = (select auth.uid()));

create policy "periods_own_update" on public.availability_periods
  for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

create policy "periods_own_delete" on public.availability_periods
  for delete to authenticated
  using (user_id = (select auth.uid()));

-- 2e. daily_tips (keep inactive tips readable by admins when splitting FOR ALL)
drop policy if exists "daily tips read active" on public.daily_tips;
create policy "daily tips read active" on public.daily_tips
  for select to authenticated
  using ((is_active = true) or public.is_admin());

drop policy if exists "daily tips admin manage" on public.daily_tips;
drop policy if exists "daily tips admin insert" on public.daily_tips;
drop policy if exists "daily tips admin update" on public.daily_tips;
drop policy if exists "daily tips admin delete" on public.daily_tips;

create policy "daily tips admin insert" on public.daily_tips
  for insert to authenticated
  with check (public.is_admin());

create policy "daily tips admin update" on public.daily_tips
  for update to authenticated
  using (public.is_admin())
  with check (public.is_admin());

create policy "daily tips admin delete" on public.daily_tips
  for delete to authenticated
  using (public.is_admin());

-- 2f. family_groups (keep host SELECT access when splitting `groups host` FOR ALL)
drop policy if exists "groups member read" on public.family_groups;
create policy "groups member read" on public.family_groups
  for select to authenticated
  using (
    (host_id = (select auth.uid()))
    or exists (
      select 1
      from public.family_relationships fr
      where fr.group_id = family_groups.id
        and fr.patient_id = (select auth.uid())
    )
  );

drop policy if exists "groups host" on public.family_groups;
drop policy if exists "groups host insert" on public.family_groups;
drop policy if exists "groups host update" on public.family_groups;
drop policy if exists "groups host delete" on public.family_groups;

create policy "groups host insert" on public.family_groups
  for insert to authenticated
  with check (host_id = (select auth.uid()));

create policy "groups host update" on public.family_groups
  for update to authenticated
  using (host_id = (select auth.uid()))
  with check (host_id = (select auth.uid()));

create policy "groups host delete" on public.family_groups
  for delete to authenticated
  using (host_id = (select auth.uid()));

-- 2g. family_invites (merge caregiver + deputy SELECT and UPDATE policies)
drop policy if exists "invites deputy read" on public.family_invites;
drop policy if exists "invites caregiver read" on public.family_invites;
create policy "invites caregiver read" on public.family_invites
  for select to authenticated
  using (
    ((select auth.uid()) = caregiver_id)
    or (group_id = private.deputy_group((select auth.uid())))
  );

drop policy if exists "invites deputy revoke" on public.family_invites;
drop policy if exists "invites caregiver revoke" on public.family_invites;
create policy "invites caregiver revoke" on public.family_invites
  for update to authenticated
  using (
    ((select auth.uid()) = caregiver_id)
    or (group_id = private.deputy_group((select auth.uid())))
  )
  with check (
    (
      ((select auth.uid()) = caregiver_id)
      or (group_id = private.deputy_group((select auth.uid())))
    )
    and (status::text = 'revoked'::text)
  );

-- 2h. payments (merge patient + pharmacist SELECT and fix bare `auth.uid()`)
drop policy if exists "payments read as pharmacist" on public.payments;
drop policy if exists "payments read own" on public.payments;
create policy "payments read own" on public.payments
  for select to authenticated
  using (
    (patient_id = (select auth.uid()))
    or (
      (pharmacist_id = (select auth.uid()))
      and (purpose = 'CONSULTATION'::text)
      and ((session_id is not null) or (booking_id is not null))
    )
  );

-- ============================================================================
-- 3. Drop duplicate & unused indexes
-- ============================================================================

-- Both duplicate `medication_logs_schedule_date_time_key` UNIQUE (schedule_id, scheduled_date, scheduled_time)
drop index if exists public.medication_logs_one_per_dose;
drop index if exists public.medication_logs_schedule_date_time_idx;

-- Unused GIN FTS index on 151 MB table (live search uses trigram + prefix indexes)
drop index if exists public.idx_commercial_drugs_name;

-- ============================================================================
-- 4. Hot-path foreign-key covering indexes + pending-reminder partial index
-- ============================================================================

create index if not exists medication_logs_pending_due_idx
  on public.medication_logs (scheduled_date, scheduled_time)
  where status = 'PENDING';

create index if not exists commercial_drugs_monograph_id_idx
  on public.commercial_drugs (monograph_id);

create index if not exists medication_plans_commercial_drug_id_idx
  on public.medication_plans (commercial_drug_id);

create index if not exists orders_session_id_idx
  on public.orders (session_id);

create index if not exists orders_prescription_id_idx
  on public.orders (prescription_id);

create index if not exists orders_for_member_id_idx
  on public.orders (for_member_id);

create index if not exists order_items_commercial_drug_id_idx
  on public.order_items (commercial_drug_id);

create index if not exists consultation_sessions_order_id_idx
  on public.consultation_sessions (order_id);

create index if not exists plan_call_requests_session_id_idx
  on public.plan_call_requests (session_id);

create index if not exists plan_call_requests_pharmacist_id_idx
  on public.plan_call_requests (pharmacist_id);

create index if not exists prescription_purchase_requests_pharmacist_id_idx
  on private.prescription_purchase_requests (pharmacist_id);

create index if not exists prescription_purchase_requests_session_id_idx
  on private.prescription_purchase_requests (session_id);

create index if not exists broadcast_deliveries_user_id_idx
  on public.broadcast_deliveries (user_id);

create index if not exists ai_chat_messages_user_id_idx
  on public.ai_chat_messages (user_id);

-- ============================================================================
-- 5. Drop temporary one-off ticket backups & empty import staging table
-- ============================================================================

drop table if exists private.dfoi_500_backup;
drop table if exists private.dfoi_502_backup;
drop table if exists public.thuocbietduoc_import;

commit;

-- Run separately outside a transaction block if desired to reclaim dead tuples on 151 MB table:
-- VACUUM ANALYZE public.commercial_drugs;
-- VACUUM ANALYZE public.medication_logs;
-- VACUUM ANALYZE public.notifications;
