-- 019 · Thông tin nhận tiền lưu dạng thô, không lưu ảnh QR.
--
-- Trước đây p44/p32 bắt tải một ảnh QR lên bucket pharmacist-docs và giữ
-- đường dẫn ở payment_qr_path. Giờ app đọc ảnh VietQR ngay trên máy (hoặc để
-- dược sĩ nhập tay), chỉ lưu (bank_bin, account_number); QR cần thì dựng lại
-- từ hai cột đó (lib/pharmacist/data/vietqr.dart → buildVietQr).
--
-- bank_bin là mã BIN 6 số của NAPAS (970436 = Vietcombank). bank_name vẫn ghi
-- tên ngắn để Admin đọc được trong SQL editor.
--
-- Hàng cũ giữ nguyên: bank_bin null, payment_qr_path còn trỏ tới ảnh cũ. App
-- không vẽ QR cho hàng không có BIN.
--
-- Chạy trong Supabase SQL editor. Chạy lại được.

begin;

alter table public.pharmacist_applications
  add column if not exists bank_bin text,
  alter column payment_qr_path drop not null;

alter table public.payout_accounts
  add column if not exists bank_bin text,
  alter column payment_qr_path drop not null;

alter table public.pharmacist_applications
  drop constraint if exists application_bank_bin_format,
  add constraint application_bank_bin_format check (bank_bin ~ '^[0-9]{6}$');

alter table public.payout_accounts
  drop constraint if exists payout_bank_bin_format,
  add constraint payout_bank_bin_format check (bank_bin ~ '^[0-9]{6}$');

-- Như 013 mục 7, thêm bank_bin khi chép thông tin nhận tiền sang payout_accounts.
create or replace function public.grant_pharmacist_on_approval()
returns trigger
language plpgsql
security definer set search_path = public
as $$
begin
  if new.status = 'APPROVED' and old.status <> 'APPROVED' then
    update public.users set role = 'PHARMACIST', updated_at = now()
      where id = new.user_id;

    insert into public.pharmacist_profiles (
      user_id, application_id, licence_number, licence_issuer,
      workplace, years_experience, specialties)
    values (
      new.user_id, new.id, new.licence_number, new.licence_issuer,
      new.workplace, new.years_experience, new.specialties)
    on conflict (user_id) do update
      set application_id = excluded.application_id,
          licence_number = excluded.licence_number;

    -- Thông tin nhận tiền trong hồ sơ được duyệt cùng lúc (BR-14).
    insert into public.payout_accounts (
      user_id, bank_bin, bank_name, account_number, account_holder_name,
      payment_qr_path, status, verified_by, verified_at)
    values (
      new.user_id, new.bank_bin, new.bank_name, new.account_number,
      new.account_holder_name, new.payment_qr_path, 'VERIFIED',
      new.reviewed_by, now());

    insert into public.pharmacist_credentials (
      user_id, kind, title, reference, issuer, file_path, verified)
    values (
      new.user_id, 'CCHN', 'Chứng chỉ hành nghề', new.licence_number,
      new.licence_issuer, new.certificate_path, true);
  end if;
  return new;
end;
$$;

commit;

-- ---------------------------------------------------------------------------
-- Kiểm tra.
--
-- 1. Hai cột mới, payment_qr_path hết not null:
--   select table_name, column_name, is_nullable from information_schema.columns
--    where table_name in ('pharmacist_applications', 'payout_accounts')
--      and column_name in ('bank_bin', 'payment_qr_path')
--    order by 1, 2;
--   → 4 dòng, cả 4 is_nullable = YES
--
-- 2. Nộp một hồ sơ mới từ app (p44). Trigger tự duyệt của 013 chạy ngay, nên:
--   select bank_bin, bank_name, account_number, payment_qr_path
--     from public.payout_accounts order by created_at desc limit 1;
--   → bank_bin 6 số, payment_qr_path null
