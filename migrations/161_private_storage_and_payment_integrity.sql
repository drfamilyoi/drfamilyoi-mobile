-- 161 · Private file storage hardening + Payment & Transaction Integrity guards.
--
-- Storage (Pillar 3):
--   1. Adds explicit size & MIME limits on private buckets `certificates` (5 MB) and
--      `prescriptions` (10 MB) that previously had NULL limits.
--   2. Rejects `..` path traversal sequences in `consultation_attachments.file_name`.
--   3. Adds `cleanup_orphan_consultation_attachments()` (`service_role` only) and schedules
--      daily `pg_cron` job `purge-orphan-attachments` at 03:30 UTC.
--
-- Payment & Transaction Integrity (Pillar 4):
--   1. Adds `UNIQUE (gateway, gateway_txn_id)` partial index to prevent gateway replay across payments.
--   2. Validates existing `NOT VALID` check constraints on `public.payments`.
--   3. Adds `payments_integrity_guard` trigger: forbids DELETE, forbids mutating immutable
--      financial/identity fields, and enforces monotonic status transitions.
--   4. Adds immutability triggers on `public.order_payouts` and `public.call_quota_ledger`.
--   5. Drops dead legacy money functions `settle_payment` and `request_withdrawal` (retired 09/10/2026).
--
-- Idempotent; safe to re-run. 166 removed the generated columns (reference, net_vnd) from the
-- guards here: as first run on live they rejected every UPDATE of payments / order_payouts.

begin;

-- ---------------------------------------------------------------------------
-- 1. Private Storage Bucket Limits & Orphan Attachment Purge
-- ---------------------------------------------------------------------------

update storage.buckets
   set public = false,
       file_size_limit = 5242880,
       allowed_mime_types = array['image/jpeg', 'image/png', 'image/webp', 'application/pdf']
 where id = 'certificates';

update storage.buckets
   set public = false,
       file_size_limit = 10485760,
       allowed_mime_types = array['image/jpeg', 'image/png', 'image/webp', 'application/pdf']
 where id = 'prescriptions';

alter table public.consultation_attachments
  drop constraint if exists consultation_attachments_name;

alter table public.consultation_attachments
  add constraint consultation_attachments_name check (
    char_length(file_name) between 1 and 200
    and file_name !~ '[/\\]'
    and file_name !~ '\.\.'
  );

create or replace function public.cleanup_orphan_consultation_attachments(
  p_older_than interval default interval '24 hours'
)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_paths   text[];
  v_deleted integer := 0;
begin
  with orphans as (
    select id, storage_path
      from public.consultation_attachments
     where payment_id is null
       and message_id is null
       and plan_request_id is null
       and created_at < now() - p_older_than
     order by created_at
     limit 200
     for update skip locked
  ),
  removed as (
    delete from public.consultation_attachments a
     using orphans o
     where a.id = o.id
    returning o.storage_path
  )
  select coalesce(array_agg(storage_path), '{}'), count(*)
    into v_paths, v_deleted
    from removed;

  if v_deleted > 0 then
    delete from storage.objects
     where bucket_id = 'consultation-attachments'
       and name = any(v_paths);
  end if;

  return v_deleted;
end;
$$;
revoke all on function public.cleanup_orphan_consultation_attachments(interval) from public, anon, authenticated;
grant execute on function public.cleanup_orphan_consultation_attachments(interval) to service_role;

do $$
begin
  if exists (select 1 from pg_namespace where nspname = 'cron') then
    if exists (select 1 from cron.job where jobname = 'purge-orphan-attachments') then
      perform cron.unschedule('purge-orphan-attachments');
    end if;
    perform cron.schedule(
      'purge-orphan-attachments',
      '30 3 * * *',
      $cmd$select public.cleanup_orphan_consultation_attachments(interval '24 hours');$cmd$
    );
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- 2. Payment Anti-Replay, Constraint Validation & Monotonic State Machine
-- ---------------------------------------------------------------------------

create unique index if not exists payments_gateway_txn_unique
  on public.payments (gateway, gateway_txn_id)
  where gateway_txn_id is not null and btrim(gateway_txn_id) <> '';

alter table public.payments validate constraint payments_status_check;
alter table public.payments validate constraint payments_purpose_check;
alter table public.payments validate constraint payments_consultation_shape;
alter table public.payments validate constraint payments_refund_reason_check;

create or replace function private.payments_integrity_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'forbidden: payments ledger rows cannot be deleted' using errcode = '42501';
  end if;

  if new.patient_id is distinct from old.patient_id
     or new.purpose is distinct from old.purpose
     or new.amount is distinct from old.amount
     or new.currency is distinct from old.currency
     or new.order_code is distinct from old.order_code
     or new.list_price_vnd is distinct from old.list_price_vnd
     or new.package is distinct from old.package
     or new.period is distinct from old.period
     or new.order_id is distinct from old.order_id
     or new.created_at is distinct from old.created_at then
    raise exception 'immutable payment columns cannot be modified' using errcode = '23514';
  end if;

  if new.status is distinct from old.status then
    if not (
      (old.status = 'PENDING' and new.status in ('PAID', 'FAILED', 'CANCELLED'))
      -- Late gateway callback on expired/cancelled checkout: confirmed as PAID then auto-refunded.
      or (old.status in ('FAILED', 'CANCELLED') and new.status = 'PAID')
      or (old.status = 'PAID' and new.status in ('SETTLED', 'REFUND_PENDING'))
      or (old.status = 'SETTLED' and new.status = 'REFUND_PENDING')
      or (old.status = 'REFUND_PENDING' and new.status = 'REFUNDED')
    ) then
      raise exception 'invalid payment status transition: % -> %', old.status, new.status
        using errcode = '23514';
    end if;
  end if;

  return new;
end;
$$;
revoke all on function private.payments_integrity_guard() from public, anon, authenticated;

drop trigger if exists payments_integrity_guard on public.payments;
create trigger payments_integrity_guard
  before update or delete on public.payments
  for each row execute function private.payments_integrity_guard();

-- ---------------------------------------------------------------------------
-- 3. Order Payouts & Call Quota Ledger Immutability
-- ---------------------------------------------------------------------------

create or replace function private.order_payouts_integrity_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'forbidden: order_payouts cannot be deleted' using errcode = '42501';
  end if;

  if old.status = 'PAID' then
    raise exception 'forbidden: PAID order_payouts row is immutable' using errcode = '42501';
  end if;

  if new.order_id is distinct from old.order_id
     or new.payment_id is distinct from old.payment_id
     or new.pharmacist_id is distinct from old.pharmacist_id
     or new.gross_vnd is distinct from old.gross_vnd
     or new.commission_rate is distinct from old.commission_rate
     or new.commission_vnd is distinct from old.commission_vnd
     or new.status not in ('NO_ACCOUNT', 'PAID') then
    raise exception 'invalid order_payouts mutation' using errcode = '23514';
  end if;

  return new;
end;
$$;
revoke all on function private.order_payouts_integrity_guard() from public, anon, authenticated;

drop trigger if exists order_payouts_integrity_guard on public.order_payouts;
create trigger order_payouts_integrity_guard
  before update or delete on public.order_payouts
  for each row execute function private.order_payouts_integrity_guard();

create or replace function private.call_quota_ledger_append_only()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'forbidden: call_quota_ledger is append-only' using errcode = '42501';
  end if;

  -- Migration 106 (consultation_bookings_quota) binds session_id once when a booking enters a session.
  if old.entry_type = 'DEDUCT'
     and old.booking_id is not null
     and old.session_id is null
     and new.session_id is not null
     and new.owner_id = old.owner_id
     and new.member_id is not distinct from old.member_id
     and new.subscription_id is not distinct from old.subscription_id
     and new.grant_id is not distinct from old.grant_id
     and new.booking_id = old.booking_id
     and new.source = old.source
     and new.entry_type = old.entry_type
     and new.amount = old.amount
     and new.unit is not distinct from old.unit
     and new.cycle_start is not distinct from old.cycle_start
     and new.cycle_end is not distinct from old.cycle_end
     and new.reason is not distinct from old.reason
     and new.created_at = old.created_at then
    return new;
  end if;

  raise exception 'forbidden: call_quota_ledger is append-only' using errcode = '42501';
end;
$$;
revoke all on function private.call_quota_ledger_append_only() from public, anon, authenticated;

drop trigger if exists call_quota_ledger_append_only on public.call_quota_ledger;
create trigger call_quota_ledger_append_only
  before update or delete on public.call_quota_ledger
  for each row execute function private.call_quota_ledger_append_only();

-- Drop retired legacy money functions (006/009; unused since 09/10/2026).
drop function if exists public.settle_payment(uuid, numeric, text);
drop function if exists public.request_withdrawal(uuid, numeric, text, text, text);

notify pgrst, 'reload schema';

commit;
