-- 006 · Money functions for the backend server.
--
-- WHAT THIS IS FOR
-- The Render server settles consultation payments and pharmacist withdrawals.
-- Both operations move a balance, and both are the kind of thing that must not
-- half-happen. Doing them from Node would mean read-modify-write:
--
--     select balance -> add the payment -> update balance
--
-- Two gateway retries landing together both read the old balance and one credit
-- disappears. Same for a withdrawal racing itself into an overdraft. So the
-- arithmetic lives here, in single statements, where Postgres makes it atomic
-- for free. The server calls these over PostgREST rpc() and does no maths.
--
-- WHO CAN CALL THEM
-- service_role only. These write tables no client may write, so execute is
-- revoked from public/anon/authenticated. They are deliberately NOT
-- security definer: service_role already bypasses RLS, and adding definer
-- rights would only widen what a mistaken grant could reach.
--
-- NOT IN HERE
-- Client-side read policies for payments / wallets / withdraw_requests ("select
-- own only"). Those belong to the feature owners; drafts are in
-- 005_feature_policies.sql. This migration adds no policies and no tables.
--
-- Run in the Supabase SQL editor. Safe to re-run.

begin;

-- ---------------------------------------------------------------------------
-- settle_payment · called by POST /payments/webhook/:gateway
--
-- Marks a PENDING payment paid and credits the pharmacist's wallet in one
-- transaction, so "paid but not credited" is not a state that can exist.
--
-- The update is the idempotency guard as well as the amount check: a gateway
-- replaying the same IPN finds status <> 'PENDING' and no second credit happens.
-- p_amount must equal the amount we recorded when the payment was created — a
-- gateway callback claiming a different figure is either a bug or an attack,
-- and either way the answer is not to take its word for it.
--
-- Returns one of:
--   PAID          settled and credited
--   ALREADY_PAID  a replay; nothing changed, the caller should still say 200
--   MISMATCH      amount differs or the row was not PENDING — investigate
--   UNKNOWN       no such payment id
--   PAID_NO_PAYEE settled, but the session has no pharmacist to credit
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
  v_session    uuid;
  v_pharmacist uuid;
  v_status     text;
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

  -- The payment is real either way, so it stays PAID. The caller logs this and
  -- a human pays the pharmacist out by hand. Should be unreachable: the server
  -- refuses to create a payment for a session with no pharmacist assigned.
  if v_pharmacist is null then return 'PAID_NO_PAYEE'; end if;

  -- ponytail: the pharmacist gets the full amount. When the team decides on a
  -- platform commission this becomes `p_amount * (1 - rate)` here — one place,
  -- and inside the same transaction, which is the reason it is worth keeping
  -- the arithmetic in SQL.
  insert into public.wallets (pharmacist_id, balance, total_earned, updated_at)
  values (v_pharmacist, p_amount, p_amount, now())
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

-- ---------------------------------------------------------------------------
-- request_withdrawal · called by POST /withdrawals
--
-- Debits the wallet and files the request together. The balance check is the
-- WHERE clause of the debit rather than a separate select, so two requests in
-- flight cannot both see "enough" and overdraw.
--
-- Money is held at request time: balance drops now, and an admin rejecting the
-- request has to put it back. There is no "held" column in the schema to do
-- this more gently, and holding is the safer of the two mistakes — a rejected
-- withdrawal owes the pharmacist a credit, whereas not holding lets them
-- request the same balance twice. Whoever builds the admin approval screen owns
-- the refund path; it is not written yet.
--
-- Raises (the server maps these to status codes):
--   not a pharmacist / amount must be positive / insufficient balance
create or replace function public.request_withdrawal(
  p_pharmacist     uuid,
  p_amount         numeric,
  p_bank_name      text,
  p_account_number text,
  p_account_name   text
)
returns uuid
language plpgsql
set search_path = ''
as $fn$
declare
  v_id uuid;
begin
  if p_amount is null or p_amount <= 0 then
    raise exception 'amount must be positive';
  end if;

  if (select role from public.users where id = p_pharmacist) is distinct from 'PHARMACIST' then
    raise exception 'not a pharmacist';
  end if;

  update public.wallets
     set balance    = balance - p_amount,
         version    = version + 1,
         updated_at = now()
   where pharmacist_id = p_pharmacist
     and balance >= p_amount;

  if not found then
    raise exception 'insufficient balance';
  end if;

  insert into public.withdraw_requests
    (pharmacist_id, amount, bank_name, bank_account_number, bank_account_name)
  values
    (p_pharmacist, p_amount, p_bank_name, p_account_number, p_account_name)
  returning id into v_id;

  return v_id;
end;
$fn$;

revoke execute on function public.request_withdrawal(uuid, numeric, text, text, text) from public;
revoke execute on function public.request_withdrawal(uuid, numeric, text, text, text) from anon, authenticated;
grant  execute on function public.request_withdrawal(uuid, numeric, text, text, text) to service_role;

commit;

-- ---------------------------------------------------------------------------
-- Verify. Both should come back with rolname = service_role and nothing else.
--
--   select p.proname, r.rolname
--     from pg_proc p
--     join pg_namespace n on n.oid = p.pronamespace
--     cross join lateral aclexplode(p.proacl) a
--     join pg_roles r on r.oid = a.grantee
--    where n.nspname = 'public'
--      and p.proname in ('settle_payment', 'request_withdrawal')
--      and a.privilege_type = 'EXECUTE';
