-- 160 · Field-level AES-256 encryption for financial account numbers using Supabase Vault + pgcrypto.
--
-- Architecture (`ponytail ultra`):
--   - A 256-bit DEK (`dfoi_pii_encryption_key`) lives exclusively in `vault.secrets` (never in SQL/code/git).
--   - Ciphertext is isolated in `private.payout_account_secrets` (unreachable via PostgREST, 0 client grants),
--     keeping `public.payout_accounts` and `public.pharmacist_applications` compatible with `select=*` while
--     storing only masked values (`******1234`) + `account_last4` on disk in `public`.
--   - A transparent `BEFORE INSERT OR UPDATE` trigger encrypts any plaintext `account_number` and masks it
--     before hitting disk, while preserving ciphertext on unrelated updates (e.g., admin status transitions).
--   - Owner-only RPCs (`my_payout_accounts`, `my_resubmit_application_draft`) decrypt strictly for `auth.uid()`.
--   - `private.payout_claim` (`service_role` only) decrypts transiently for payroll disbursement while
--     `pharmacist_payouts.bank_snapshot` stays masked at rest.
--
-- Idempotent; safe to re-run.

begin;

-- ---------------------------------------------------------------------------
-- 1. Provision 256-bit DEK in Supabase Vault (idempotent, never logged/hardcoded)
-- ---------------------------------------------------------------------------
do $$
begin
  if not exists (select 1 from vault.secrets where name = 'dfoi_pii_encryption_key') then
    perform vault.create_secret(
      encode(extensions.gen_random_bytes(32), 'hex'),
      'dfoi_pii_encryption_key',
      'AES-256 data encryption key for sensitive financial account numbers'
    );
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- 2. Private ciphertext store + crypto helpers
-- ---------------------------------------------------------------------------
create table if not exists private.payout_account_secrets (
  source_table       text not null check (source_table in ('payout_accounts', 'pharmacist_applications')),
  record_id          uuid not null,
  account_number_enc bytea not null,
  updated_at         timestamptz not null default now(),
  primary key (source_table, record_id)
);

alter table private.payout_account_secrets enable row level security;
revoke all on table private.payout_account_secrets from public, anon, authenticated;

create or replace function private.mask_account_number(p_raw text)
returns text
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_clean text := regexp_replace(coalesce(p_raw, ''), '\s+', '', 'g');
  v_len   int  := char_length(v_clean);
begin
  if v_len = 0 then return p_raw; end if;
  if v_clean ~ '^\*+' then return v_clean; end if;
  if v_len <= 4 then return repeat('*', 4) || v_clean; end if;
  return repeat('*', greatest(v_len - 4, 4)) || right(v_clean, 4);
end;
$$;
revoke all on function private.mask_account_number(text) from public, anon, authenticated;

create or replace function private.encrypt_sensitive(p_plain text)
returns bytea
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_key text;
begin
  if p_plain is null or btrim(p_plain) = '' then
    return null;
  end if;
  select decrypted_secret into v_key
    from vault.decrypted_secrets
   where name = 'dfoi_pii_encryption_key'
   limit 1;
  if v_key is null then
    raise exception 'encryption key missing from vault';
  end if;
  -- Vault DEK is a 256-bit CSPRNG key (not a human password), so s2k-mode=1 (salted)
  -- keeps full AES-256 + per-row random salt without slow PBKDF2 stretching.
  return extensions.pgp_sym_encrypt(btrim(p_plain), v_key, 'cipher-algo=aes256, s2k-mode=1');
end;
$$;
revoke all on function private.encrypt_sensitive(text) from public, anon, authenticated;

create or replace function private.decrypt_sensitive(p_cipher bytea)
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_key text;
begin
  if p_cipher is null then
    return null;
  end if;
  select decrypted_secret into v_key
    from vault.decrypted_secrets
   where name = 'dfoi_pii_encryption_key'
   limit 1;
  if v_key is null then
    raise exception 'encryption key missing from vault';
  end if;
  return extensions.pgp_sym_decrypt(p_cipher, v_key);
end;
$$;
revoke all on function private.decrypt_sensitive(bytea) from public, anon, authenticated;

create or replace function private.read_bank_account_number(p_table text, p_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select private.decrypt_sensitive(s.account_number_enc)
    from private.payout_account_secrets s
   where s.source_table = p_table
     and s.record_id = p_id;
$$;
revoke all on function private.read_bank_account_number(text, uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 3. Add account_last4 column + transparent encryption triggers
-- ---------------------------------------------------------------------------
alter table public.payout_accounts
  add column if not exists account_last4 text;

alter table public.pharmacist_applications
  add column if not exists account_last4 text;

create or replace function private.encrypt_bank_account_trigger()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_clean text;
begin
  new.id := coalesce(new.id, gen_random_uuid());
  if new.account_number is null or btrim(new.account_number) = '' then
    return new;
  end if;

  v_clean := regexp_replace(new.account_number, '\s+', '', 'g');

  -- Already masked (e.g., admin status update touching other columns): never overwrite ciphertext.
  if v_clean ~ '^\*+' then
    if new.account_last4 is null then
      new.account_last4 := right(v_clean, 4);
    end if;
    return new;
  end if;

  insert into private.payout_account_secrets (source_table, record_id, account_number_enc, updated_at)
  values (tg_table_name, new.id, private.encrypt_sensitive(v_clean), now())
  on conflict (source_table, record_id) do update
    set account_number_enc = excluded.account_number_enc,
        updated_at = excluded.updated_at;

  new.account_last4  := right(v_clean, 4);
  new.account_number := private.mask_account_number(v_clean);
  return new;
end;
$$;
revoke all on function private.encrypt_bank_account_trigger() from public, anon, authenticated;

create or replace function private.delete_bank_account_secret_trigger()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from private.payout_account_secrets
   where source_table = tg_table_name
     and record_id = old.id;
  return old;
end;
$$;
revoke all on function private.delete_bank_account_secret_trigger() from public, anon, authenticated;

drop trigger if exists zz_encrypt_payout_account on public.payout_accounts;
create trigger zz_encrypt_payout_account
  before insert or update of account_number on public.payout_accounts
  for each row execute function private.encrypt_bank_account_trigger();

drop trigger if exists zz_delete_payout_account_secret on public.payout_accounts;
create trigger zz_delete_payout_account_secret
  after delete on public.payout_accounts
  for each row execute function private.delete_bank_account_secret_trigger();

drop trigger if exists zz_encrypt_application_account on public.pharmacist_applications;
create trigger zz_encrypt_application_account
  before insert or update of account_number on public.pharmacist_applications
  for each row execute function private.encrypt_bank_account_trigger();

drop trigger if exists zz_delete_application_account_secret on public.pharmacist_applications;
create trigger zz_delete_application_account_secret
  after delete on public.pharmacist_applications
  for each row execute function private.delete_bank_account_secret_trigger();

-- ---------------------------------------------------------------------------
-- 4. Backfill existing plaintext rows + mask pharmacist_payouts.bank_snapshot
-- ---------------------------------------------------------------------------
update public.payout_accounts
   set account_number = account_number
 where account_number is not null
   and btrim(account_number) <> ''
   and account_number !~ '^\*+';

update public.pharmacist_applications
   set account_number = account_number
 where account_number is not null
   and btrim(account_number) <> ''
   and account_number !~ '^\*+';

-- Mask historical bank_snapshot entries in pharmacist_payouts (temporarily lifting paid lock in this tx).
alter table public.pharmacist_payouts disable trigger pharmacist_payouts_lock_paid;

update public.pharmacist_payouts
   set bank_snapshot = jsonb_set(
         jsonb_set(
           bank_snapshot,
           '{accountNumber}',
           to_jsonb(private.mask_account_number(bank_snapshot ->> 'accountNumber')),
           true
         ),
         '{accountLast4}',
         to_jsonb(right(regexp_replace(coalesce(bank_snapshot ->> 'accountNumber', ''), '\s+', '', 'g'), 4)),
         true
       )
 where bank_snapshot ? 'accountNumber'
   and coalesce(bank_snapshot ->> 'accountNumber', '') <> ''
   and (bank_snapshot ->> 'accountNumber') !~ '^\*+';

alter table public.pharmacist_payouts enable trigger pharmacist_payouts_lock_paid;

-- ---------------------------------------------------------------------------
-- 5. Update downstream functions to preserve encrypted secrets seamlessly
-- ---------------------------------------------------------------------------

create or replace function public.grant_pharmacist_on_approval()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_plain_acct text;
begin
  if new.status = 'APPROVED' and old.status <> 'APPROVED' then
    update public.users set role = 'PHARMACIST', updated_at = now() where id = new.user_id;

    insert into public.pharmacist_profiles (
      user_id, application_id, licence_number, licence_issuer, licence_issued_on,
      workplace, years_experience, specialties, consultation_fee_vnd)
    values (
      new.user_id, new.id, new.licence_number, new.licence_issuer, new.licence_issued_on,
      new.workplace, new.years_experience, new.specialties, new.proposed_fee_vnd)
    on conflict (user_id) do update
      set application_id = excluded.application_id,
          licence_number = excluded.licence_number,
          licence_issued_on = excluded.licence_issued_on,
          consultation_fee_vnd = excluded.consultation_fee_vnd;

    v_plain_acct := coalesce(
      private.read_bank_account_number('pharmacist_applications', new.id),
      new.account_number
    );

    insert into public.payout_accounts (
      user_id, bank_bin, bank_name, account_number, account_holder_name,
      payment_qr_path, status, verified_by, verified_at)
    values (
      new.user_id, new.bank_bin, new.bank_name, v_plain_acct,
      new.account_holder_name, new.payment_qr_path, 'VERIFIED',
      new.reviewed_by, now());

    insert into public.pharmacist_credentials (
      user_id, kind, title, reference, issuer, issued_on, file_path, verified)
    values (
      new.user_id, 'CCHN', 'Chứng chỉ hành nghề', new.licence_number,
      new.licence_issuer, new.licence_issued_on, new.certificate_path, true);
  end if;
  return new;
end;
$$;
revoke all on function public.grant_pharmacist_on_approval() from public, anon, authenticated;

create or replace function public.review_pharmacist_application(
  p_application uuid,
  p_admin uuid,
  p_approve boolean,
  p_notes text default null
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_app record;
  v_plain_acct text;
begin
  if (select role from public.users where id = p_admin) is distinct from 'ADMIN' then
    raise exception 'not an admin';
  end if;
  select * into v_app from public.pharmacist_applications where id = p_application;
  if v_app is null then raise exception 'application not found'; end if;
  if v_app.status != 'PENDING' then raise exception 'already reviewed'; end if;
  if p_approve = false then
    update public.pharmacist_applications
       set status = 'REJECTED', rejection_reason = p_notes,
           reviewed_by = p_admin, reviewed_at = now(), updated_at = now()
     where id = p_application;
    return 'REJECTED';
  end if;

  update public.pharmacist_applications
     set status = 'APPROVED', reviewed_by = p_admin, reviewed_at = now(), updated_at = now()
   where id = p_application;

  update public.users set role = 'PHARMACIST' where id = v_app.user_id;

  insert into public.pharmacist_profiles (
    user_id, application_id, licence_number, licence_issuer, licence_issued_on,
    workplace, years_experience, specialties, consultation_fee_vnd, created_at, updated_at
  ) values (
    v_app.user_id, p_application, v_app.licence_number, v_app.licence_issuer, v_app.licence_issued_on,
    v_app.workplace, v_app.years_experience, v_app.specialties, v_app.proposed_fee_vnd, now(), now()
  )
  on conflict (user_id) do update set
    application_id = excluded.application_id,
    licence_number = excluded.licence_number,
    licence_issuer = excluded.licence_issuer,
    licence_issued_on = excluded.licence_issued_on,
    workplace = excluded.workplace,
    years_experience = excluded.years_experience,
    specialties = excluded.specialties,
    consultation_fee_vnd = excluded.consultation_fee_vnd,
    updated_at = now();

  v_plain_acct := coalesce(
    private.read_bank_account_number('pharmacist_applications', v_app.id),
    v_app.account_number
  );

  insert into public.payout_accounts (
    user_id, bank_name, account_number, account_holder_name, payment_qr_path, status, bank_bin
  ) values (
    v_app.user_id, v_app.bank_name, v_plain_acct, v_app.account_holder_name,
    v_app.payment_qr_path, 'VERIFIED', v_app.bank_bin
  );

  update public.pharmacist_credentials
     set issued_on = coalesce(v_app.licence_issued_on, issued_on)
   where user_id = v_app.user_id
     and kind = 'CCHN'
     and (reference is not distinct from v_app.licence_number or issued_on is null);
  if not found then
    insert into public.pharmacist_credentials (
      user_id, kind, title, reference, issuer, issued_on, file_path, verified
    ) values (
      v_app.user_id, 'CCHN', 'Chứng chỉ hành nghề', v_app.licence_number,
      v_app.licence_issuer, v_app.licence_issued_on, v_app.certificate_path, true
    );
  end if;

  insert into public.wallets (pharmacist_id, balance, total_earned)
  values (v_app.user_id, 0, 0)
  on conflict (pharmacist_id) do nothing;

  return 'APPROVED';
end;
$$;
revoke all on function public.review_pharmacist_application(uuid, uuid, boolean, text) from public, anon, authenticated;
grant execute on function public.review_pharmacist_application(uuid, uuid, boolean, text) to service_role;

-- bank_snapshot stores masked accountNumber + accountLast4 only.
create or replace function private.verified_bank(p_pharmacist uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'payoutAccountId', a.id,
    'bankName', a.bank_name,
    'bankBin', a.bank_bin,
    'accountNumber', a.account_number,
    'accountLast4', coalesce(a.account_last4, right(a.account_number, 4)),
    'accountHolderName', a.account_holder_name,
    'verifiedAt', a.verified_at
  )
    from public.payout_accounts a
   where a.user_id = p_pharmacist and a.status = 'VERIFIED'
   order by a.verified_at desc nulls last
   limit 1;
$$;
revoke all on function private.verified_bank(uuid) from public, anon, authenticated;

-- Transiently decrypts accountNumber ONLY inside the service_role payroll claim DTO.
create or replace function private.payout_claim(p public.pharmacist_payouts)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'payoutId', p.id,
    'pharmacistId', p.pharmacist_id,
    'period', p.period,
    'netVnd', p.net_vnd,
    'bank', case
      when p.bank_snapshot ? 'payoutAccountId' then
        jsonb_set(
          p.bank_snapshot,
          '{accountNumber}',
          to_jsonb(coalesce(
            private.read_bank_account_number('payout_accounts', (p.bank_snapshot ->> 'payoutAccountId')::uuid),
            p.bank_snapshot ->> 'accountNumber'
          )),
          true
        )
      else p.bank_snapshot
    end,
    'attempt', p.attempts + 1
  );
$$;
revoke all on function private.payout_claim(public.pharmacist_payouts) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 6. Owner-only decryption RPCs for Flutter p32 VietQR & p03/p44 resubmit
-- ---------------------------------------------------------------------------

create or replace function public.my_payout_accounts()
returns table(
  id uuid,
  bank_bin text,
  bank_name text,
  account_number text,
  account_last4 text,
  account_holder_name text,
  status text,
  verified_at timestamptz,
  rejection_reason text,
  created_at timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'forbidden: sign in required' using errcode = '42501';
  end if;

  return query
    select
      a.id,
      a.bank_bin,
      a.bank_name,
      coalesce(private.read_bank_account_number('payout_accounts', a.id), a.account_number) as account_number,
      coalesce(a.account_last4, right(a.account_number, 4)) as account_last4,
      a.account_holder_name,
      a.status,
      a.verified_at,
      a.rejection_reason,
      a.created_at
    from public.payout_accounts a
    where a.user_id = v_uid
    order by a.created_at desc;
end;
$$;
revoke all on function public.my_payout_accounts() from public, anon;
grant execute on function public.my_payout_accounts() to authenticated, service_role;

create or replace function public.my_resubmit_application_draft()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_row public.pharmacist_applications%rowtype;
begin
  if v_uid is null then
    raise exception 'forbidden: sign in required' using errcode = '42501';
  end if;

  select * into v_row
    from public.pharmacist_applications
   where user_id = v_uid
     and status = 'CHANGES_REQUESTED'
   order by created_at desc
   limit 1;

  if not found then
    return null;
  end if;

  return jsonb_build_object(
    'certificate_name', v_row.certificate_name,
    'licence_number', v_row.licence_number,
    'licence_issuer', v_row.licence_issuer,
    'licence_issued_on', v_row.licence_issued_on,
    'specialties', v_row.specialties,
    'workplace', v_row.workplace,
    'pharmacy_name', v_row.pharmacy_name,
    'pharmacy_address', v_row.pharmacy_address,
    'pharmacy_phone', v_row.pharmacy_phone,
    'pharmacy_gpp_number', v_row.pharmacy_gpp_number,
    'years_experience', v_row.years_experience,
    'bank_bin', v_row.bank_bin,
    'account_number', coalesce(
      private.read_bank_account_number('pharmacist_applications', v_row.id),
      v_row.account_number
    ),
    'account_holder_name', v_row.account_holder_name
  );
end;
$$;
revoke all on function public.my_resubmit_application_draft() from public, anon;
grant execute on function public.my_resubmit_application_draft() to authenticated, service_role;

notify pgrst, 'reload schema';

commit;

-- Verification:
-- select count(*) filter (where account_number !~ '^\*+') as plaintext_left from public.payout_accounts;        -- 0
-- select count(*) filter (where account_number !~ '^\*+') as plaintext_left from public.pharmacist_applications; -- 0
-- select source_table, count(*) from private.payout_account_secrets group by 1;
