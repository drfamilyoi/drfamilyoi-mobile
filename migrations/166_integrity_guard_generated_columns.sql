-- 166 · Fix the integrity guards of 161: they compared STORED GENERATED columns.
--
-- In a BEFORE UPDATE trigger, Postgres has not computed generated columns yet: NEW.<generated column>
-- is NULL. 161 compared two of them against OLD, so the check was true on EVERY update:
--
--   payments.reference      = 'DFOI' || order_code     → every UPDATE of payments raised
--                                                         "immutable payment columns cannot be modified"
--   order_payouts.net_vnd   = gross_vnd - commission    → every UPDATE of order_payouts raised
--                                                         "invalid order_payouts mutation"
--
-- Effect since 161 ran (02/12/2026): confirm_payment / activate_subscription / fail_payment / cancel all
-- failed, so no payment ever left PENDING — S38 waited forever and no plan was activated (DFOI89–92 on
-- live). Same for consultation checkouts, order checkouts, refunds and order payouts.
--
-- Fix: drop the two generated columns from the checks. Nothing is lost: a generated column cannot be
-- written at all, and its inputs (order_code; gross_vnd, commission_vnd) are still guarded.
--
-- Run after 161. Idempotent. No BE deploy, no app release needed. Rollback: re-run block 2/3 of 161
-- (that restores the bug).

begin;

create or replace function private.payments_integrity_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'forbidden: payments ledger rows cannot be deleted' using errcode = '42501';
  end if;

  -- `reference` is GENERATED ('DFOI' || order_code): NULL in NEW here, and order_code is checked.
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

  -- `net_vnd` is GENERATED from gross_vnd and commission_vnd, both checked here.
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

commit;

-- Kiểm (rolls back, keeps nothing): a PENDING subscription payment confirms instead of raising.
--   do $$ declare r jsonb; begin
--     r := to_jsonb(public.confirm_payment(
--            (select reference from public.payments where status = 'PENDING' and package is not null
--              order by created_at desc limit 1), (select amount from public.payments where status = 'PENDING'
--              and package is not null order by created_at desc limit 1), 'kiem-166'));
--     raise exception 'ROLLBACK %', r;   -- expect outcome CONFIRMED
--   end $$;
--
-- Still guarded (must raise "immutable payment columns cannot be modified"):
--   do $$ begin update public.payments set amount = amount + 1
--     where id = (select id from public.payments limit 1); raise exception 'NOT GUARDED'; end $$;
