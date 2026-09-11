-- 009 · The platform commission.
--
-- Decided 2026-09-11: the platform keeps 30% of a consultation, the pharmacist
-- receives 70%. 006 shipped with the pharmacist receiving the full amount
-- because no rate had been set; this replaces settle_payment with the same
-- function plus that split.
--
-- The payment row still records what the patient actually paid. Only the wallet
-- credit is reduced — otherwise the books stop matching what the gateway
-- settled, and reconciling a dispute becomes guesswork.
--
-- The rate is a constant one line below. It is expected to change: the pay
-- model is still described as "a fixed amount per assist, subject to change".
-- When it does, write another migration rather than editing this one, so the
-- date a rate changed stays visible next to the payments it applied to.
--
-- Run in the Supabase SQL editor. Safe to re-run.

begin;

create or replace function public.settle_payment(
  p_payment uuid,
  p_amount  numeric,
  p_txn     text
)
returns text
language plpgsql
set search_path = ''
as $fn$
declare
  -- Platform's share. 0.30 means the pharmacist is credited 70%.
  v_commission constant numeric := 0.30;
  v_session    uuid;
  v_pharmacist uuid;
  v_status     text;
  v_payout     numeric;
begin
  update public.payments
     set status = 'PAID',
         paid_at = now(),
         transaction_id = p_txn
   where id = p_payment
     and status = 'PENDING'
     and amount = p_amount
  returning session_id into v_session;

  if not found then
    select status into v_status from public.payments where id = p_payment;
    if v_status is null then return 'UNKNOWN'; end if;
    if v_status = 'PAID' then return 'ALREADY_PAID'; end if;
    return 'MISMATCH';
  end if;

  select pharmacist_id into v_pharmacist
    from public.consultation_sessions where id = v_session;

  if v_pharmacist is null then return 'PAID_NO_PAYEE'; end if;

  -- Rounded to whole đồng: VND has no subunit, and a wallet carrying fractions
  -- produces a balance nobody can actually be paid.
  v_payout := round(p_amount * (1 - v_commission));

  insert into public.wallets (pharmacist_id, balance, total_earned, updated_at)
  values (v_pharmacist, v_payout, v_payout, now())
  on conflict (pharmacist_id) do update
     set balance      = wallets.balance + excluded.balance,
         total_earned = wallets.total_earned + excluded.total_earned,
         version      = wallets.version + 1,
         updated_at   = now();

  return 'PAID';
end;
$fn$;

revoke execute on function public.settle_payment(uuid, numeric, text) from public;
revoke execute on function public.settle_payment(uuid, numeric, text) from anon, authenticated;
grant  execute on function public.settle_payment(uuid, numeric, text) to service_role;

commit;

-- ---------------------------------------------------------------------------
-- Verify. At the 30,000₫ consultation price this must return 21000:
--   select round(30000 * (1 - 0.30));
--
-- And the grant is unchanged — service_role only:
--   select r.rolname
--     from pg_proc p
--     join pg_namespace n on n.oid = p.pronamespace
--     cross join lateral aclexplode(p.proacl) a
--     join pg_roles r on r.oid = a.grantee
--    where n.nspname = 'public' and p.proname = 'settle_payment'
--      and a.privilege_type = 'EXECUTE';
