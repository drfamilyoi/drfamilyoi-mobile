-- 005_feature_policies.sql — DRAFT. NOT RUN. NOT OURS.
--
-- The 14 public tables that 001 left at RLS-on/zero-policies (deny-all). Whoever
-- owns each feature owns its policies; this file is a starting shape, derived
-- from the schema's foreign keys and the split in docs/backend-boundary.md.
--
-- Nobody has reviewed this against real screens. Before running any section,
-- check it against the flow it is meant to serve. Read 001's warning first:
-- do NOT relax one of these into a blanket "to authenticated" policy to make a
-- screen work — that is authentication without authorization.
--
-- Not included, on purpose:
--   medicine_knowledge_vectors  → stays deny-all, service_role only (the AI endpoint)
--   payments / wallets / withdraw_requests writes → server-side only
--   users.role grants, storage.objects           → already done in 004

begin;

-- ---------------------------------------------------------------------------
-- 0. Helpers. `private` is not exposed by PostgREST, so these cannot be called
-- as RPC endpoints. SECURITY DEFINER lets a policy on one table look through to
-- another without that table's own RLS hiding the row it needs to check.

create schema if not exists private;
revoke all on schema private from public;
grant usage on schema private to authenticated;

create or replace function private.is_pharmacist()
returns boolean language sql stable security definer set search_path = '' as $fn$
  select exists (
    select 1 from public.users u
    where u.id = (select auth.uid()) and u.role = 'PHARMACIST'
  );
$fn$;

-- Read access to a patient's records: yourself, or a caregiver they linked.
create or replace function private.can_access_patient(p_patient uuid)
returns boolean language sql stable security definer set search_path = '' as $fn$
  select p_patient is not null and (
    p_patient = (select auth.uid())
    or exists (
      select 1 from public.family_relationships fr
      where fr.patient_id = p_patient
        and fr.caregiver_id = (select auth.uid())
    )
  );
$fn$;

-- Write access: same, but the link must carry can_edit.
create or replace function private.can_edit_patient(p_patient uuid)
returns boolean language sql stable security definer set search_path = '' as $fn$
  select p_patient is not null and (
    p_patient = (select auth.uid())
    or exists (
      select 1 from public.family_relationships fr
      where fr.patient_id = p_patient
        and fr.caregiver_id = (select auth.uid())
        and fr.can_edit
    )
  );
$fn$;

-- ponytail: two id->patient_id resolvers instead of repeating the join inside
-- every schedule/log policy. Schedules and logs have no patient_id of their own.
create or replace function private.plan_patient(p_plan uuid)
returns uuid language sql stable security definer set search_path = '' as $fn$
  select mp.patient_id from public.medication_plans mp where mp.id = p_plan;
$fn$;

create or replace function private.schedule_patient(p_schedule uuid)
returns uuid language sql stable security definer set search_path = '' as $fn$
  select mp.patient_id
    from public.medication_schedules ms
    join public.medication_plans mp on mp.id = ms.plan_id
   where ms.id = p_schedule;
$fn$;

grant execute on all functions in schema private to authenticated;

-- ---------------------------------------------------------------------------
-- 1. family_relationships — the access-granting table. Get this one wrong and
-- every rule below it is moot.
--
-- The PATIENT creates the link. If a caregiver could insert their own row they
-- would be granting themselves another person's health record in one INSERT.
alter table public.family_relationships enable row level security;

drop policy if exists "family read own side" on public.family_relationships;
create policy "family read own side" on public.family_relationships
  for select to authenticated
  using ( (select auth.uid()) in (caregiver_id, patient_id) );

drop policy if exists "family insert by patient" on public.family_relationships;
create policy "family insert by patient" on public.family_relationships
  for insert to authenticated
  with check ( (select auth.uid()) = patient_id );

drop policy if exists "family update by patient" on public.family_relationships;
create policy "family update by patient" on public.family_relationships
  for update to authenticated
  using ( (select auth.uid()) = patient_id )
  with check ( (select auth.uid()) = patient_id );

-- Either side can walk away from the link.
drop policy if exists "family delete own side" on public.family_relationships;
create policy "family delete own side" on public.family_relationships
  for delete to authenticated
  using ( (select auth.uid()) in (caregiver_id, patient_id) );

-- ---------------------------------------------------------------------------
-- 2. consultation_sessions.
alter table public.consultation_sessions enable row level security;

-- Participants see their own. Pharmacists also see the unclaimed queue — that
-- is the only way a WAITING request is visible to the person who takes it.
drop policy if exists "sessions read participant" on public.consultation_sessions;
create policy "sessions read participant" on public.consultation_sessions
  for select to authenticated
  using (
    (select auth.uid()) in (patient_id, pharmacist_id)
    or (status = 'WAITING' and pharmacist_id is null and private.is_pharmacist())
  );

drop policy if exists "sessions insert own" on public.consultation_sessions;
create policy "sessions insert own" on public.consultation_sessions
  for insert to authenticated
  with check ( (select auth.uid()) = patient_id );

drop policy if exists "sessions update participant" on public.consultation_sessions;
create policy "sessions update participant" on public.consultation_sessions
  for update to authenticated
  using ( (select auth.uid()) in (patient_id, pharmacist_id) )
  with check ( (select auth.uid()) in (patient_id, pharmacist_id) );

-- Claiming: the one case where you update a row you are not yet on. USING picks
-- the unclaimed row, WITH CHECK forces you to put yourself in it.
drop policy if exists "sessions claim by pharmacist" on public.consultation_sessions;
create policy "sessions claim by pharmacist" on public.consultation_sessions
  for update to authenticated
  using ( status = 'WAITING' and pharmacist_id is null and private.is_pharmacist() )
  with check ( pharmacist_id = (select auth.uid()) );

-- ---------------------------------------------------------------------------
-- 3. prescriptions.
alter table public.prescriptions enable row level security;

drop policy if exists "rx read accessible" on public.prescriptions;
create policy "rx read accessible" on public.prescriptions
  for select to authenticated
  using ( private.can_access_patient(patient_id) );

drop policy if exists "rx insert editable" on public.prescriptions;
create policy "rx insert editable" on public.prescriptions
  for insert to authenticated
  with check ( private.can_edit_patient(patient_id) and created_by = (select auth.uid()) );

drop policy if exists "rx update editable" on public.prescriptions;
create policy "rx update editable" on public.prescriptions
  for update to authenticated
  using ( private.can_edit_patient(patient_id) )
  with check ( private.can_edit_patient(patient_id) );

drop policy if exists "rx delete editable" on public.prescriptions;
create policy "rx delete editable" on public.prescriptions
  for delete to authenticated
  using ( private.can_edit_patient(patient_id) );

-- ---------------------------------------------------------------------------
-- 4. medication_plans / _schedules / _logs — one ownership rule, three hops.
alter table public.medication_plans enable row level security;

drop policy if exists "plans read accessible" on public.medication_plans;
create policy "plans read accessible" on public.medication_plans
  for select to authenticated
  using ( private.can_access_patient(patient_id) );

drop policy if exists "plans write editable" on public.medication_plans;
create policy "plans write editable" on public.medication_plans
  for all to authenticated
  using ( private.can_edit_patient(patient_id) )
  with check ( private.can_edit_patient(patient_id) );

alter table public.medication_schedules enable row level security;

drop policy if exists "schedules read accessible" on public.medication_schedules;
create policy "schedules read accessible" on public.medication_schedules
  for select to authenticated
  using ( private.can_access_patient(private.plan_patient(plan_id)) );

drop policy if exists "schedules write editable" on public.medication_schedules;
create policy "schedules write editable" on public.medication_schedules
  for all to authenticated
  using ( private.can_edit_patient(private.plan_patient(plan_id)) )
  with check ( private.can_edit_patient(private.plan_patient(plan_id)) );

alter table public.medication_logs enable row level security;

drop policy if exists "logs read accessible" on public.medication_logs;
create policy "logs read accessible" on public.medication_logs
  for select to authenticated
  using ( private.can_access_patient(private.schedule_patient(schedule_id)) );

-- "Mark as taken" is the core daily interaction, so logs are writable by anyone
-- who may edit the plan behind them.
drop policy if exists "logs write editable" on public.medication_logs;
create policy "logs write editable" on public.medication_logs
  for all to authenticated
  using ( private.can_edit_patient(private.schedule_patient(schedule_id)) )
  with check ( private.can_edit_patient(private.schedule_patient(schedule_id)) );

-- ---------------------------------------------------------------------------
-- 5. reports — file one, read your own. Triage is admin work, done server-side.
alter table public.reports enable row level security;

drop policy if exists "reports read own" on public.reports;
create policy "reports read own" on public.reports
  for select to authenticated
  using ( (select auth.uid()) = reporter_id );

drop policy if exists "reports insert own" on public.reports;
create policy "reports insert own" on public.reports
  for insert to authenticated
  with check (
    reporter_id = (select auth.uid())
    and exists (
      select 1 from public.consultation_sessions cs
      where cs.id = reports.session_id
        and ((select auth.uid()) in (cs.patient_id, cs.pharmacist_id))
    )
  );

-- ---------------------------------------------------------------------------
-- 6. Reference data — readable by any signed-in user, written by ingest only.
alter table public.clinical_monographs enable row level security;
drop policy if exists "monographs read all" on public.clinical_monographs;
create policy "monographs read all" on public.clinical_monographs
  for select to authenticated using ( true );

alter table public.commercial_drugs enable row level security;
drop policy if exists "drugs read all" on public.commercial_drugs;
create policy "drugs read all" on public.commercial_drugs
  for select to authenticated using ( true );

alter table public.daily_tips enable row level security;
drop policy if exists "tips read active" on public.daily_tips;
create policy "tips read active" on public.daily_tips
  for select to authenticated using ( is_active );

-- ---------------------------------------------------------------------------
-- 7. Money — read your own, never write. Every write goes through the server,
-- which uses service_role and validates first (amount <= balance, and so on).
alter table public.payments enable row level security;
drop policy if exists "payments read own" on public.payments;
create policy "payments read own" on public.payments
  for select to authenticated
  using ( (select auth.uid()) = patient_id );

alter table public.wallets enable row level security;
drop policy if exists "wallet read own" on public.wallets;
create policy "wallet read own" on public.wallets
  for select to authenticated
  using ( (select auth.uid()) = pharmacist_id );

alter table public.withdraw_requests enable row level security;
drop policy if exists "withdrawals read own" on public.withdraw_requests;
create policy "withdrawals read own" on public.withdraw_requests
  for select to authenticated
  using ( (select auth.uid()) = pharmacist_id );

commit;

-- ---------------------------------------------------------------------------
-- 8. Indexes for the columns the policies above filter on. Without these every
-- policy check is a seq scan, and the cost lands on every single query.
-- (family_relationships' two indexes are already created by 004.)
begin;
create index if not exists consultation_sessions_patient_id_idx    on public.consultation_sessions (patient_id);
create index if not exists consultation_sessions_pharmacist_id_idx on public.consultation_sessions (pharmacist_id);
create index if not exists prescriptions_patient_id_idx     on public.prescriptions (patient_id);
create index if not exists medication_plans_patient_id_idx  on public.medication_plans (patient_id);
create index if not exists medication_schedules_plan_id_idx on public.medication_schedules (plan_id);
create index if not exists medication_logs_schedule_id_idx  on public.medication_logs (schedule_id);
create index if not exists chat_messages_session_id_idx     on public.chat_messages (session_id);
create index if not exists payments_patient_id_idx          on public.payments (patient_id);
create index if not exists withdraw_requests_pharmacist_id_idx on public.withdraw_requests (pharmacist_id);
create index if not exists reports_reporter_id_idx          on public.reports (reporter_id);
commit;

-- ---------------------------------------------------------------------------
-- Known limit, whoever picks this up: RLS is row-level, not column-level. A
-- participant who may update consultation_sessions may update any column of it,
-- including status and rating. Column grants cannot help — the pharmacist claim
-- flow has to write status. The fix is a state-machine trigger, not a policy.
