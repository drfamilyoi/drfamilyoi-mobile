-- 162 · Tamper-evident sensitive-action audit log, EMR immutability & anomaly monitoring.
--
-- Provides centralized, append-only, SHA-256 hash-chained traceability (`public.security_audit_logs`)
-- across all sensitive actions:
--   - users: role escalation/change, ban/unban, soft-delete
--   - pharmacist_applications: status transitions, precheck acknowledgement (redacted)
--   - pharmacist_profiles: suspension, clinical reviewer toggle, fee updates
--   - payout_accounts: submission & review (bank_bin + account_last4 only; never plaintext account)
--   - pharmacist_payouts: status transitions & admin approvals
--   - payments: status transitions & refund escalations
--   - family_relationships / family_groups / family_feature_switches: caregiver/deputy access changes
--   - temporary_health_reports: health report PDF exports (never token hash or storage path)
--   - platform_settings: commission/pricing setting changes
--
-- Also makes `public.emr_access_logs` append-only with composite indexes and adds:
--   - `admin_security_audit_logs(...)`: paginated filterable audit query (ADMIN / service_role)
--   - `verify_audit_log_chain(int)`: verifies SHA-256 hash chain integrity (ADMIN / service_role)
--   - `security_anomaly_summary(timestamptz)`: detects anomalous sensitive activity (ADMIN / service_role)
--   - `my_emr_access_logs(int)`: lets patients see which pharmacists viewed their EMR
--
-- Idempotent; safe to re-run.

begin;

-- ---------------------------------------------------------------------------
-- 1. Immutable Hash-Chained Audit Log Table
-- ---------------------------------------------------------------------------

create table if not exists public.security_audit_logs (
  seq          bigint generated always as identity primary key,
  id           uuid not null default gen_random_uuid() unique,
  occurred_at  timestamptz not null default clock_timestamp(),
  actor_id     uuid,
  actor_role   text not null,
  action       text not null,
  target_table text not null,
  target_id    text not null,
  severity     text not null default 'INFO' check (severity in ('INFO', 'WARN', 'HIGH', 'CRITICAL')),
  metadata     jsonb not null default '{}'::jsonb,
  prev_hash    text not null,
  entry_hash   text not null
);

create index if not exists security_audit_logs_occurred_idx
  on public.security_audit_logs (occurred_at desc);
create index if not exists security_audit_logs_actor_idx
  on public.security_audit_logs (actor_id, occurred_at desc) where actor_id is not null;
create index if not exists security_audit_logs_target_idx
  on public.security_audit_logs (target_table, target_id, occurred_at desc);
create index if not exists security_audit_logs_severity_idx
  on public.security_audit_logs (severity, occurred_at desc);

alter table public.security_audit_logs enable row level security; -- 0 policies on purpose
revoke all on table public.security_audit_logs from public, anon, authenticated;

create or replace function private.compute_audit_entry_hash(
  p_prev_hash text,
  p_occurred_at timestamptz,
  p_actor_id uuid,
  p_actor_role text,
  p_action text,
  p_target_table text,
  p_target_id text,
  p_severity text,
  p_metadata jsonb
)
returns text
language sql
immutable
set search_path = ''
as $$
  select encode(
    extensions.digest(
      p_prev_hash
      || '|' || to_char(p_occurred_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"')
      || '|' || coalesce(p_actor_id::text, 'SYSTEM')
      || '|' || p_actor_role
      || '|' || p_action
      || '|' || p_target_table
      || '|' || p_target_id
      || '|' || p_severity
      || '|' || coalesce(p_metadata::text, '{}'),
      'sha256'
    ),
    'hex'
  );
$$;
revoke all on function private.compute_audit_entry_hash(text, timestamptz, uuid, text, text, text, text, text, jsonb)
  from public, anon, authenticated;

create or replace function private.audit_log_seal()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_prev text;
begin
  perform pg_advisory_xact_lock(hashtext('dfoi_security_audit_logs_chain'));
  select entry_hash into v_prev
    from public.security_audit_logs
   order by seq desc
   limit 1;

  new.occurred_at := coalesce(new.occurred_at, clock_timestamp());
  new.prev_hash   := coalesce(v_prev, 'GENESIS');
  new.metadata    := coalesce(new.metadata, '{}'::jsonb);
  new.entry_hash  := private.compute_audit_entry_hash(
    new.prev_hash, new.occurred_at, new.actor_id, new.actor_role,
    new.action, new.target_table, new.target_id, new.severity, new.metadata
  );
  return new;
end;
$$;
revoke all on function private.audit_log_seal() from public, anon, authenticated;

create or replace function private.audit_log_immutable()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  raise exception 'forbidden: % is append-only', tg_table_name using errcode = '42501';
end;
$$;
revoke all on function private.audit_log_immutable() from public, anon, authenticated;

drop trigger if exists zz_security_audit_seal on public.security_audit_logs;
create trigger zz_security_audit_seal
  before insert on public.security_audit_logs
  for each row execute function private.audit_log_seal();

drop trigger if exists zz_security_audit_immutable on public.security_audit_logs;
create trigger zz_security_audit_immutable
  before update or delete on public.security_audit_logs
  for each row execute function private.audit_log_immutable();

-- Harden emr_access_logs: append-only + composite indexes for anomaly & patient audit queries.
drop trigger if exists zz_emr_access_logs_immutable on public.emr_access_logs;
create trigger zz_emr_access_logs_immutable
  before update or delete on public.emr_access_logs
  for each row execute function private.audit_log_immutable();

create index if not exists emr_access_logs_pharmacist_time_idx
  on public.emr_access_logs (pharmacist_id, accessed_at desc);
create index if not exists emr_access_logs_patient_time_idx
  on public.emr_access_logs (patient_id, accessed_at desc);

-- ---------------------------------------------------------------------------
-- 2. Internal Audit Writer + Automatic Redacted Triggers
-- ---------------------------------------------------------------------------

create or replace function private.write_security_audit(
  p_action text,
  p_target_table text,
  p_target_id text,
  p_severity text default 'INFO',
  p_metadata jsonb default '{}'::jsonb,
  p_actor_override uuid default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := coalesce(p_actor_override, auth.uid());
  v_role  text := coalesce(
    nullif(auth.role(), ''),
    nullif(current_setting('role', true), 'none'),
    session_user
  );
begin
  insert into public.security_audit_logs (
    actor_id, actor_role, action, target_table, target_id, severity, metadata
  ) values (
    v_actor, v_role, p_action, p_target_table, coalesce(p_target_id, ''), p_severity, coalesce(p_metadata, '{}'::jsonb)
  );
end;
$$;
revoke all on function private.write_security_audit(text, text, text, text, jsonb, uuid)
  from public, anon, authenticated;

-- 2a. users (role, ban, soft delete)
create or replace function private.audit_users_sensitive()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.role is distinct from old.role then
    perform private.write_security_audit(
      'USER_ROLE_CHANGED', 'users', new.id::text, 'CRITICAL',
      jsonb_build_object('old_role', old.role, 'new_role', new.role)
    );
  end if;
  if new.banned_at is distinct from old.banned_at then
    perform private.write_security_audit(
      case when new.banned_at is not null then 'USER_BANNED' else 'USER_UNBANNED' end,
      'users', new.id::text, 'HIGH',
      jsonb_build_object('banned_at', new.banned_at, 'has_reason', new.ban_reason is not null)
    );
  end if;
  if new.deleted_at is distinct from old.deleted_at then
    perform private.write_security_audit(
      case when new.deleted_at is not null then 'USER_SOFT_DELETED' else 'USER_RESTORED' end,
      'users', new.id::text, 'HIGH',
      jsonb_build_object('deleted_at', new.deleted_at)
    );
  end if;
  return new;
end;
$$;
revoke all on function private.audit_users_sensitive() from public, anon, authenticated;

drop trigger if exists zz_audit_users_sensitive on public.users;
create trigger zz_audit_users_sensitive
  after update of role, banned_at, deleted_at on public.users
  for each row execute function private.audit_users_sensitive();

-- 2b. pharmacist_applications
create or replace function private.audit_pharmacist_applications()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    perform private.write_security_audit(
      'PHARMACIST_APPLICATION_SUBMITTED', 'pharmacist_applications', new.id::text, 'INFO',
      jsonb_build_object('applicant_id', new.user_id, 'status', new.status),
      new.user_id
    );
  elsif tg_op = 'UPDATE' then
    if new.status is distinct from old.status then
      perform private.write_security_audit(
        'PHARMACIST_APPLICATION_STATUS_CHANGED', 'pharmacist_applications', new.id::text, 'HIGH',
        jsonb_build_object('applicant_id', new.user_id, 'old_status', old.status, 'new_status', new.status),
        new.reviewed_by
      );
    end if;
    if new.precheck_acknowledged_by is distinct from old.precheck_acknowledged_by
       and new.precheck_acknowledged_by is not null then
      perform private.write_security_audit(
        'PHARMACIST_PRECHECK_ACKNOWLEDGED', 'pharmacist_applications', new.id::text, 'WARN',
        jsonb_build_object('applicant_id', new.user_id, 'precheck_status', new.precheck_status),
        new.precheck_acknowledged_by
      );
    end if;
  end if;
  return new;
end;
$$;
revoke all on function private.audit_pharmacist_applications() from public, anon, authenticated;

drop trigger if exists zz_audit_pharmacist_applications on public.pharmacist_applications;
create trigger zz_audit_pharmacist_applications
  after insert or update of status, precheck_acknowledged_by on public.pharmacist_applications
  for each row execute function private.audit_pharmacist_applications();

-- 2c. pharmacist_profiles
create or replace function private.audit_pharmacist_profiles()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.suspended is distinct from old.suspended then
    perform private.write_security_audit(
      case when new.suspended then 'PHARMACIST_SUSPENDED' else 'PHARMACIST_UNSUSPENDED' end,
      'pharmacist_profiles', new.user_id::text, 'HIGH',
      jsonb_build_object('suspended', new.suspended)
    );
  end if;
  if new.is_clinical_reviewer is distinct from old.is_clinical_reviewer then
    perform private.write_security_audit(
      'CLINICAL_REVIEWER_CHANGED', 'pharmacist_profiles', new.user_id::text, 'CRITICAL',
      jsonb_build_object('old', old.is_clinical_reviewer, 'new', new.is_clinical_reviewer)
    );
  end if;
  if new.consultation_fee_vnd is distinct from old.consultation_fee_vnd then
    perform private.write_security_audit(
      'CONSULTATION_FEE_CHANGED', 'pharmacist_profiles', new.user_id::text, 'INFO',
      jsonb_build_object('old_vnd', old.consultation_fee_vnd, 'new_vnd', new.consultation_fee_vnd)
    );
  end if;
  return new;
end;
$$;
revoke all on function private.audit_pharmacist_profiles() from public, anon, authenticated;

drop trigger if exists zz_audit_pharmacist_profiles on public.pharmacist_profiles;
create trigger zz_audit_pharmacist_profiles
  after update of suspended, is_clinical_reviewer, consultation_fee_vnd on public.pharmacist_profiles
  for each row execute function private.audit_pharmacist_profiles();

-- 2d. payout_accounts (strictly redacted: bank_bin + account_last4 only)
create or replace function private.audit_payout_accounts()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    perform private.write_security_audit(
      'PAYOUT_ACCOUNT_CREATED', 'payout_accounts', new.id::text, 'HIGH',
      jsonb_build_object('user_id', new.user_id, 'bank_bin', new.bank_bin, 'account_last4', coalesce(new.account_last4, right(new.account_number, 4)), 'status', new.status),
      coalesce(new.verified_by, new.user_id)
    );
  elsif tg_op = 'UPDATE' and new.status is distinct from old.status then
    perform private.write_security_audit(
      'PAYOUT_ACCOUNT_STATUS_CHANGED', 'payout_accounts', new.id::text, 'HIGH',
      jsonb_build_object('user_id', new.user_id, 'bank_bin', new.bank_bin, 'account_last4', coalesce(new.account_last4, right(new.account_number, 4)), 'old_status', old.status, 'new_status', new.status),
      new.verified_by
    );
  end if;
  return new;
end;
$$;
revoke all on function private.audit_payout_accounts() from public, anon, authenticated;

drop trigger if exists zz_audit_payout_accounts on public.payout_accounts;
create trigger zz_audit_payout_accounts
  after insert or update of status on public.payout_accounts
  for each row execute function private.audit_payout_accounts();

-- 2e. pharmacist_payouts
create or replace function private.audit_pharmacist_payouts()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' or new.status is distinct from old.status then
    perform private.write_security_audit(
      case when tg_op = 'INSERT' then 'PAYOUT_CREATED' else 'PAYOUT_STATUS_CHANGED' end,
      'pharmacist_payouts', new.id::text,
      case when new.status in ('PAID', 'FAILED') then 'HIGH' else 'INFO' end,
      jsonb_build_object(
        'pharmacist_id', new.pharmacist_id,
        'period', new.period,
        'net_vnd', new.net_vnd,
        'old_status', case when tg_op = 'UPDATE' then old.status end,
        'new_status', new.status
      ),
      new.approved_by
    );
  end if;
  return new;
end;
$$;
revoke all on function private.audit_pharmacist_payouts() from public, anon, authenticated;

drop trigger if exists zz_audit_pharmacist_payouts on public.pharmacist_payouts;
create trigger zz_audit_pharmacist_payouts
  after insert or update of status on public.pharmacist_payouts
  for each row execute function private.audit_pharmacist_payouts();

-- 2f. payments
create or replace function private.audit_payments()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.status is distinct from old.status then
    perform private.write_security_audit(
      'PAYMENT_STATUS_CHANGED', 'payments', new.id::text,
      case when new.status in ('REFUND_PENDING', 'REFUNDED') then 'WARN' else 'INFO' end,
      jsonb_build_object(
        'reference', new.reference,
        'purpose', new.purpose,
        'gateway', new.gateway,
        'amount', new.amount,
        'old_status', old.status,
        'new_status', new.status,
        'refund_reason', new.refund_reason
      )
    );
  end if;
  if new.refund_escalated_at is not null and old.refund_escalated_at is null then
    perform private.write_security_audit(
      'PAYMENT_REFUND_ESCALATED', 'payments', new.id::text, 'HIGH',
      jsonb_build_object('reference', new.reference, 'amount', new.amount, 'refund_reason', new.refund_reason, 'attempts', new.refund_attempts)
    );
  end if;
  return new;
end;
$$;
revoke all on function private.audit_payments() from public, anon, authenticated;

drop trigger if exists zz_audit_payments on public.payments;
create trigger zz_audit_payments
  after update of status, refund_escalated_at on public.payments
  for each row execute function private.audit_payments();

-- 2g. family_relationships, family_groups, family_feature_switches
create or replace function private.audit_family_access()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_table_name = 'family_relationships' then
    if tg_op = 'INSERT' then
      perform private.write_security_audit(
        'FAMILY_MEMBER_ADDED', 'family_relationships', new.id::text, 'WARN',
        jsonb_build_object('group_id', new.group_id, 'caregiver_id', new.caregiver_id, 'patient_id', new.patient_id, 'can_edit', new.can_edit)
      );
    elsif tg_op = 'DELETE' then
      perform private.write_security_audit(
        'FAMILY_MEMBER_REMOVED', 'family_relationships', old.id::text, 'WARN',
        jsonb_build_object('group_id', old.group_id, 'caregiver_id', old.caregiver_id, 'patient_id', old.patient_id)
      );
    elsif new.can_edit is distinct from old.can_edit or new.is_deputy is distinct from old.is_deputy then
      perform private.write_security_audit(
        'FAMILY_PERMISSION_CHANGED', 'family_relationships', new.id::text, 'WARN',
        jsonb_build_object('group_id', new.group_id, 'patient_id', new.patient_id, 'old_can_edit', old.can_edit, 'new_can_edit', new.can_edit, 'old_is_deputy', old.is_deputy, 'new_is_deputy', new.is_deputy)
      );
    end if;
  elsif tg_table_name = 'family_groups' then
    if tg_op = 'DELETE' then
      perform private.write_security_audit(
        'FAMILY_GROUP_DISBANDED', 'family_groups', old.id::text, 'WARN',
        jsonb_build_object('host_id', old.host_id)
      );
    end if;
  elsif tg_table_name = 'family_feature_switches' then
    perform private.write_security_audit(
      'FAMILY_FEATURE_SWITCH_' || tg_op, 'family_feature_switches',
      coalesce(new.group_id, old.group_id)::text || ':' || coalesce(new.member_id, old.member_id)::text,
      'INFO',
      jsonb_build_object('feature', coalesce(new.feature, old.feature), 'enabled', case when tg_op <> 'DELETE' then new.enabled end)
    );
  end if;
  return coalesce(new, old);
end;
$$;
revoke all on function private.audit_family_access() from public, anon, authenticated;

drop trigger if exists zz_audit_family_relationships on public.family_relationships;
create trigger zz_audit_family_relationships
  after insert or delete or update of can_edit, is_deputy on public.family_relationships
  for each row execute function private.audit_family_access();

drop trigger if exists zz_audit_family_groups on public.family_groups;
create trigger zz_audit_family_groups
  after delete on public.family_groups
  for each row execute function private.audit_family_access();

drop trigger if exists zz_audit_family_feature_switches on public.family_feature_switches;
create trigger zz_audit_family_feature_switches
  after insert or update or delete on public.family_feature_switches
  for each row execute function private.audit_family_access();

-- 2h. temporary_health_reports (export audit — never logs token_hash or object_path)
create or replace function private.audit_health_report_exports()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.write_security_audit(
    'HEALTH_REPORT_EXPORTED', 'temporary_health_reports', new.owner_id::text, 'INFO',
    jsonb_build_object('expires_at', new.expires_at, 'replaced', tg_op = 'UPDATE'),
    new.owner_id
  );
  return new;
end;
$$;
revoke all on function private.audit_health_report_exports() from public, anon, authenticated;

drop trigger if exists zz_audit_health_report_exports on public.temporary_health_reports;
create trigger zz_audit_health_report_exports
  after insert or update on public.temporary_health_reports
  for each row execute function private.audit_health_report_exports();

-- 2i. platform_settings
create or replace function private.audit_platform_settings()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.write_security_audit(
    'PLATFORM_SETTINGS_UPDATED', 'platform_settings', 'singleton', 'CRITICAL',
    jsonb_build_object('old', to_jsonb(old), 'new', to_jsonb(new))
  );
  return new;
end;
$$;
revoke all on function private.audit_platform_settings() from public, anon, authenticated;

drop trigger if exists zz_audit_platform_settings on public.platform_settings;
create trigger zz_audit_platform_settings
  after update on public.platform_settings
  for each row execute function private.audit_platform_settings();

-- ---------------------------------------------------------------------------
-- 3. Admin Audit Query, Chain Verification, Anomaly Summary & Patient EMR Log RPCs
-- ---------------------------------------------------------------------------

create or replace function public.admin_security_audit_logs(
  p_action text default null,
  p_actor uuid default null,
  p_target_table text default null,
  p_severity text default null,
  p_from timestamptz default null,
  p_until timestamptz default null,
  p_limit integer default 50,
  p_before_seq bigint default null
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_limit int := least(greatest(coalesce(p_limit, 50), 1), 200);
begin
  if not (
    coalesce(auth.role(), '') = 'service_role'
    or coalesce(current_setting('role', true), '') = 'service_role'
    or (coalesce(auth.role(), '') = '' and session_user in ('postgres', 'supabase_admin'))
    or public.is_admin()
  ) then
    raise exception 'forbidden: admin required' using errcode = '42501';
  end if;

  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'seq', l.seq,
      'id', l.id,
      'occurredAt', l.occurred_at,
      'actorId', l.actor_id,
      'actorRole', l.actor_role,
      'action', l.action,
      'targetTable', l.target_table,
      'targetId', l.target_id,
      'severity', l.severity,
      'metadata', l.metadata,
      'entryHash', l.entry_hash
    ) order by l.seq desc)
    from (
      select *
        from public.security_audit_logs
       where (p_action is null or action = p_action)
         and (p_actor is null or actor_id = p_actor)
         and (p_target_table is null or target_table = p_target_table)
         and (p_severity is null or severity = p_severity)
         and (p_from is null or occurred_at >= p_from)
         and (p_until is null or occurred_at <= p_until)
         and (p_before_seq is null or seq < p_before_seq)
       order by seq desc
       limit v_limit
    ) l
  ), '[]'::jsonb);
end;
$$;
revoke all on function public.admin_security_audit_logs(text, uuid, text, text, timestamptz, timestamptz, integer, bigint) from public, anon;
grant execute on function public.admin_security_audit_logs(text, uuid, text, text, timestamptz, timestamptz, integer, bigint) to authenticated, service_role;

create or replace function public.verify_audit_log_chain(p_limit integer default 1000)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_limit int := least(greatest(coalesce(p_limit, 1000), 1), 10000);
  v_checked int := 0;
  v_prev_hash text := null;
  v_expected text;
  v_broken bigint := null;
  r record;
begin
  if not (
    coalesce(auth.role(), '') = 'service_role'
    or coalesce(current_setting('role', true), '') = 'service_role'
    or (coalesce(auth.role(), '') = '' and session_user in ('postgres', 'supabase_admin'))
    or public.is_admin()
  ) then
    raise exception 'forbidden: admin required' using errcode = '42501';
  end if;

  for r in
    select *
      from (select * from public.security_audit_logs order by seq desc limit v_limit) sub
     order by seq asc
  loop
    v_checked := v_checked + 1;
    if v_prev_hash is not null and r.prev_hash is distinct from v_prev_hash then
      v_broken := r.seq;
      exit;
    end if;
    v_expected := private.compute_audit_entry_hash(
      r.prev_hash, r.occurred_at, r.actor_id, r.actor_role,
      r.action, r.target_table, r.target_id, r.severity, r.metadata
    );
    if r.entry_hash is distinct from v_expected then
      v_broken := r.seq;
      exit;
    end if;
    v_prev_hash := r.entry_hash;
  end loop;

  return jsonb_build_object(
    'checked', v_checked,
    'intact', v_broken is null,
    'firstBrokenSeq', v_broken
  );
end;
$$;
revoke all on function public.verify_audit_log_chain(integer) from public, anon;
grant execute on function public.verify_audit_log_chain(integer) to authenticated, service_role;

create or replace function public.security_anomaly_summary(
  p_since timestamptz default now() - interval '24 hours'
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_chain jsonb;
begin
  if not (
    coalesce(auth.role(), '') = 'service_role'
    or coalesce(current_setting('role', true), '') = 'service_role'
    or (coalesce(auth.role(), '') = '' and session_user in ('postgres', 'supabase_admin'))
    or public.is_admin()
  ) then
    raise exception 'forbidden: admin required' using errcode = '42501';
  end if;

  v_chain := public.verify_audit_log_chain(1000);

  return jsonb_build_object(
    'since', p_since,
    'auditChain', v_chain,
    'criticalEvents', (select count(*) from public.security_audit_logs where occurred_at >= p_since and severity = 'CRITICAL'),
    'highEvents', (select count(*) from public.security_audit_logs where occurred_at >= p_since and severity = 'HIGH'),
    'roleChanges', (select count(*) from public.security_audit_logs where occurred_at >= p_since and action = 'USER_ROLE_CHANGED'),
    'escalatedRefunds', (select count(*) from public.payments where refund_escalated_at >= p_since),
    'failedPayouts', (select count(*) from public.pharmacist_payouts where status = 'FAILED' and updated_at >= p_since),
    'highVolumeEmrAccesses', coalesce((
      select jsonb_agg(jsonb_build_object('pharmacistId', pharmacist_id, 'views', cnt))
      from (
        select pharmacist_id, count(*) as cnt
          from public.emr_access_logs
         where accessed_at >= p_since
         group by pharmacist_id
        having count(*) > 20
      ) q
    ), '[]'::jsonb)
  );
end;
$$;
revoke all on function public.security_anomaly_summary(timestamptz) from public, anon;
grant execute on function public.security_anomaly_summary(timestamptz) to authenticated, service_role;

create or replace function public.my_emr_access_logs(p_limit integer default 50)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_limit int := least(greatest(coalesce(p_limit, 50), 1), 100);
begin
  if v_uid is null then
    raise exception 'forbidden: sign in required' using errcode = '42501';
  end if;

  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', l.id,
      'sessionId', l.session_id,
      'pharmacistId', l.pharmacist_id,
      'pharmacistName', coalesce(nullif(u.full_name, ''), 'Dược sĩ'),
      'accessedAt', l.accessed_at
    ) order by l.accessed_at desc)
    from (
      select *
        from public.emr_access_logs
       where patient_id = v_uid
       order by accessed_at desc
       limit v_limit
    ) l
    left join public.users u on u.id = l.pharmacist_id
  ), '[]'::jsonb);
end;
$$;
revoke all on function public.my_emr_access_logs(integer) from public, anon;
grant execute on function public.my_emr_access_logs(integer) to authenticated, service_role;

-- Seed genesis marker entry so chain verification has >= 1 row immediately.
select private.write_security_audit(
  'SECURITY_AUDIT_INITIALIZED', 'security_audit_logs', '162', 'INFO',
  jsonb_build_object('migration', '162_security_audit_logs')
);

notify pgrst, 'reload schema';

commit;
