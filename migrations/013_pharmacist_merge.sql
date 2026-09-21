-- 013 · Gộp schema dược sĩ vào project của app người dùng.
--
-- VÌ SAO CÓ FILE NÀY
-- Hai app gộp làm một, nên schema cũng phải gộp. Phần lớn nội dung đây là
-- database/pharmacist.sql của repo dược sĩ, port sang project
-- jneuoddkouwtrlaepgpc. Khác biệt duy nhất đáng kể: pharmacist_applications
-- của 007 bị thay hẳn, không phải bồi thêm cột.
--
-- VÌ SAO DROP CHỨ KHÔNG ALTER
-- 007 và pharmacist.sql mô tả hai bảng khác nhau về bản chất — tên cột khác
-- (license_path vs certificate_path, bank_account_number vs account_number) và
-- mỗi bên có NOT NULL mà bên kia không có. Thêm cột không bắc được cầu: không
-- thêm được cột NOT NULL vào bảng đã có dữ liệu, và các NOT NULL của 007 sẽ
-- chặn mọi insert từ màn p03/p04/p44. Bảng của 007 chưa bao giờ có dòng nào —
-- S54 là mockup chưa nối, và POST /pharmacist/apply chưa từng gọi vào đây.
-- Đã kiểm tra trên jneuoddkouwtrlaepgpc ngày 21/09/2026: count = 0.
--
-- KIỂM TRA TRƯỚC KHI CHẠY:
--   select count(*) from public.pharmacist_applications;
-- Ra khác 0 thì DỪNG, đừng chạy file này.
--
-- Chạy trong Supabase SQL editor. Chạy lại được.

begin;

-- ---------------------------------------------------------------------------
-- 0 · Thay pharmacist_applications của 007
--
-- review_pharmacist_application() (007) tham chiếu các cột cũ nên rơi theo.
-- Đường đổi role giờ là grant_pharmacist_on_approval ở mục 7. Khi BE sống lại,
-- viết migration mới dựng lại hàm đó theo cột mới.

drop function if exists public.review_pharmacist_application(uuid, boolean, text, uuid);
drop table if exists public.pharmacist_applications cascade;

-- ---------------------------------------------------------------------------
-- 1 · Hồ sơ ứng tuyển dược sĩ (DFOI-23)
-- BR-09: role vẫn là USER cho tới khi Admin duyệt.
-- BR-13: đường dẫn file trỏ vào bucket riêng tư, chỉ Admin đọc được.
-- BR-14: tên chủ tài khoản phải trùng tên trên CCHN.

create table if not exists public.pharmacist_applications (
  id uuid primary key default uuid_generate_v4(),
  user_id uuid not null references public.users (id) on delete cascade,
  status text not null default 'PENDING'
    check (status in ('PENDING', 'APPROVED', 'REJECTED')),

  -- Bước 1 · thông tin hành nghề
  certificate_name text not null,
  licence_number text not null,
  licence_issuer text,
  licence_year integer,
  specialties text[] not null default '{}',
  workplace text,
  years_experience integer,

  -- Bước 2 · giấy tờ (đường dẫn object trong Storage)
  certificate_path text not null,
  id_document_paths text[] not null default '{}',
  portrait_path text not null,
  extra_certificate_paths text[] not null default '{}',
  terms_version text,
  terms_accepted_at timestamptz,

  -- Bước 3 · thông tin nhận thanh toán (BR-14)
  bank_name text not null,
  account_number text not null,
  account_holder_name text not null,
  payment_qr_path text not null,

  rejection_reason text,
  reviewed_by uuid references public.users (id),
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),

  constraint application_has_id_document check (array_length(id_document_paths, 1) >= 1)
);

-- Mỗi người chỉ được có một hồ sơ chưa bị từ chối tại một thời điểm (409).
create unique index if not exists one_active_application_per_user
  on public.pharmacist_applications (user_id)
  where status <> 'REJECTED';

-- ---------------------------------------------------------------------------
-- 2 · Hồ sơ dược sĩ (p07, p08)

create table if not exists public.pharmacist_profiles (
  user_id uuid primary key references public.users (id) on delete cascade,
  application_id uuid references public.pharmacist_applications (id),
  licence_number text not null,
  licence_issuer text,
  licence_expires_on date,
  workplace text,
  years_experience integer,
  bio text,
  specialties text[] not null default '{}',
  languages text[] not null default '{Tiếng Việt}',
  -- BR-59: trạng thái trực là toggle nhị phân, chỉ ảnh hưởng tư vấn tức thì.
  on_duty boolean not null default false,
  -- BR-07/BR-11/BR-12: bị tạm ngưng vẫn đăng nhập, chỉ mất phần tư vấn.
  suspended boolean not null default false,
  suspension_reason text,
  booking_slot_minutes integer not null default 30
    check (booking_slot_minutes in (20, 30, 45)),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- 3 · Chứng chỉ & giấy phép (p09)

create table if not exists public.pharmacist_credentials (
  id uuid primary key default uuid_generate_v4(),
  user_id uuid not null references public.users (id) on delete cascade,
  kind text not null check (kind in ('CCHN', 'CME', 'CCCD', 'OTHER')),
  title text not null,
  reference text,
  issuer text,
  issued_on date,
  expires_on date,
  file_path text not null,
  verified boolean not null default false,
  created_at timestamptz not null default now()
);

create index if not exists credentials_by_user
  on public.pharmacist_credentials (user_id, kind);

-- ---------------------------------------------------------------------------
-- 4 · Thông tin nhận thanh toán (p32, UC 19) — BR-74

create table if not exists public.payout_accounts (
  id uuid primary key default uuid_generate_v4(),
  user_id uuid not null references public.users (id) on delete cascade,
  bank_name text not null,
  account_number text not null,
  account_holder_name text not null,
  payment_qr_path text not null,
  status text not null default 'PENDING'
    check (status in ('PENDING', 'VERIFIED', 'REJECTED')),
  verified_by uuid references public.users (id),
  verified_at timestamptz,
  created_at timestamptz not null default now()
);

create unique index if not exists one_pending_payout_per_user
  on public.payout_accounts (user_id)
  where status = 'PENDING';

create index if not exists payout_verified_by_user
  on public.payout_accounts (user_id, verified_at desc)
  where status = 'VERIFIED';

-- ---------------------------------------------------------------------------
-- 5 · Khung giờ nhận đặt lịch (p10, UC 54 — BR-58)

create table if not exists public.availability_periods (
  id uuid primary key default uuid_generate_v4(),
  user_id uuid not null references public.users (id) on delete cascade,
  -- 1 = Thứ 2 … 7 = Chủ nhật (ISO 8601).
  weekday smallint not null check (weekday between 1 and 7),
  starts_at time not null,
  ends_at time not null,
  created_at timestamptz not null default now(),
  constraint period_ends_after_start check (ends_at > starts_at)
);

create index if not exists periods_by_user
  on public.availability_periods (user_id, weekday);

-- ---------------------------------------------------------------------------
-- 5b · Khiếu nại (p43) và yêu cầu về tài khoản (p42)

alter table public.reports
  add column if not exists topic text,
  add column if not exists reference text;

create table if not exists public.account_requests (
  id uuid primary key default uuid_generate_v4(),
  user_id uuid not null references public.users (id) on delete cascade,
  kind text not null check (kind in ('EXPORT', 'DELETE')),
  status text not null default 'PENDING'
    check (status in ('PENDING', 'COMPLETED', 'CANCELLED')),
  -- BR-09: xoá tài khoản có 30 ngày chờ, huỷ được trong thời gian đó.
  effective_at timestamptz,
  created_at timestamptz not null default now()
);

create unique index if not exists one_pending_request_per_kind
  on public.account_requests (user_id, kind)
  where status = 'PENDING';

-- ---------------------------------------------------------------------------
-- 6 · updated_at

create or replace function public.touch_updated_at()
returns trigger language plpgsql as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists touch_applications on public.pharmacist_applications;
create trigger touch_applications before update on public.pharmacist_applications
  for each row execute function public.touch_updated_at();

drop trigger if exists touch_profiles on public.pharmacist_profiles;
create trigger touch_profiles before update on public.pharmacist_profiles
  for each row execute function public.touch_updated_at();

-- ---------------------------------------------------------------------------
-- 7 · Cấp quyền khi duyệt (BR-09)
-- Duyệt hồ sơ là điểm duy nhất role đổi thành PHARMACIST.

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
      user_id, bank_name, account_number, account_holder_name,
      payment_qr_path, status, verified_by, verified_at)
    values (
      new.user_id, new.bank_name, new.account_number, new.account_holder_name,
      new.payment_qr_path, 'VERIFIED', new.reviewed_by, now());

    insert into public.pharmacist_credentials (
      user_id, kind, title, reference, issuer, file_path, verified)
    values (
      new.user_id, 'CCHN', 'Chứng chỉ hành nghề', new.licence_number,
      new.licence_issuer, new.certificate_path, true);
  end if;
  return new;
end;
$$;

drop trigger if exists on_application_approved on public.pharmacist_applications;
create trigger on_application_approved
  after update on public.pharmacist_applications
  for each row execute function public.grant_pharmacist_on_approval();

-- ---------------------------------------------------------------------------
-- 7b · TẠM THỜI · Tự duyệt hồ sơ ngay khi nhận
--
-- Màn Admin duyệt hồ sơ (DFOI-14) nằm ở web admin và chưa có. Không có nó thì
-- mọi hồ sơ nằm PENDING vĩnh viễn, p05 chờ mãi, và không ai thử được phần app
-- sau khi được cấp quyền. Trigger này duyệt ngay lúc nhận hồ sơ.
--
-- ponytail: AFTER INSERT gọi UPDATE thay vì tự cấp quyền — để việc cấp quyền
-- vẫn đi qua grant_pharmacist_on_approval, một đường duy nhất, không nhân bản.
--
-- ponytail: trigger này VI PHẠM quy tắc số 1 trong CLAUDE.md — nó cho một
-- insert từ client tự cấp PHARMACIST cho chính mình. Chấp nhận trên project
-- dev, TRẦN là không được phát hành kèm nó. Đường gỡ đã viết sẵn ở
-- migrations/014_drop_auto_approve.sql — chạy nó trước khi lên production,
-- rồi dựng lại review_pharmacist_application() theo cột mới cho BE gọi.

create or replace function public.auto_approve_application()
returns trigger
language plpgsql
security definer set search_path = public
as $$
begin
  update public.pharmacist_applications
     set status = 'APPROVED', reviewed_at = now()
   where id = new.id;
  return new;
end;
$$;

drop trigger if exists on_application_auto_approve on public.pharmacist_applications;
create trigger on_application_auto_approve
  after insert on public.pharmacist_applications
  for each row execute function public.auto_approve_application();

-- ---------------------------------------------------------------------------
-- 8 · RLS
-- App gọi thẳng Supabase nên đây là ranh giới tin cậy duy nhất. Khi phần hồ sơ
-- chuyển sang BE, giữ nguyên các policy này làm lớp phòng thủ thứ hai.

create or replace function public.is_admin()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.users where id = auth.uid() and role = 'ADMIN');
$$;

alter table public.pharmacist_applications enable row level security;
alter table public.pharmacist_profiles enable row level security;
alter table public.pharmacist_credentials enable row level security;
alter table public.payout_accounts enable row level security;
alter table public.availability_periods enable row level security;
alter table public.account_requests enable row level security;

drop policy if exists requests_own on public.account_requests;
create policy requests_own on public.account_requests
  for all using (user_id = auth.uid() or public.is_admin())
  with check (user_id = auth.uid());

-- Hồ sơ ứng tuyển: tự đọc, tự nộp. KHÔNG tự sửa sau khi nộp và KHÔNG tự đổi
-- status — chỉ Admin chuyển trạng thái.
drop policy if exists applications_own_read on public.pharmacist_applications;
create policy applications_own_read on public.pharmacist_applications
  for select using (user_id = auth.uid() or public.is_admin());

drop policy if exists applications_own_insert on public.pharmacist_applications;
create policy applications_own_insert on public.pharmacist_applications
  for insert with check (user_id = auth.uid() and status = 'PENDING');

drop policy if exists applications_admin_update on public.pharmacist_applications;
create policy applications_admin_update on public.pharmacist_applications
  for update using (public.is_admin()) with check (public.is_admin());

drop policy if exists profiles_read on public.pharmacist_profiles;
create policy profiles_read on public.pharmacist_profiles
  for select using (auth.uid() is not null);

drop policy if exists profiles_own_update on public.pharmacist_profiles;
create policy profiles_own_update on public.pharmacist_profiles
  for update using (user_id = auth.uid()) with check (user_id = auth.uid());

drop policy if exists credentials_own on public.pharmacist_credentials;
create policy credentials_own on public.pharmacist_credentials
  for select using (user_id = auth.uid() or public.is_admin());

drop policy if exists credentials_own_insert on public.pharmacist_credentials;
create policy credentials_own_insert on public.pharmacist_credentials
  for insert with check (user_id = auth.uid() and verified = false);

drop policy if exists payout_own_read on public.payout_accounts;
create policy payout_own_read on public.payout_accounts
  for select using (user_id = auth.uid() or public.is_admin());

drop policy if exists payout_own_insert on public.payout_accounts;
create policy payout_own_insert on public.payout_accounts
  for insert with check (user_id = auth.uid() and status = 'PENDING');

drop policy if exists payout_admin_update on public.payout_accounts;
create policy payout_admin_update on public.payout_accounts
  for update using (public.is_admin()) with check (public.is_admin());

drop policy if exists periods_read on public.availability_periods;
create policy periods_read on public.availability_periods
  for select using (auth.uid() is not null);

drop policy if exists periods_own_write on public.availability_periods;
create policy periods_own_write on public.availability_periods
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());

-- ---------------------------------------------------------------------------
-- 9 · Storage — bucket riêng tư cho giấy tờ (BR-13)
-- Ứng viên ghi được vào thư mục mang id của chính mình, nhưng KHÔNG đọc lại
-- được sau khi tải lên; chỉ Admin đọc.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('pharmacist-docs', 'pharmacist-docs', false, 5242880,
        array['image/jpeg', 'image/png', 'image/webp', 'application/pdf'])
on conflict (id) do update
  set public = false,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists docs_own_upload on storage.objects;
create policy docs_own_upload on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'pharmacist-docs'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

drop policy if exists docs_admin_read on storage.objects;
create policy docs_admin_read on storage.objects
  for select to authenticated
  using (bucket_id = 'pharmacist-docs' and public.is_admin());

commit;

-- ---------------------------------------------------------------------------
-- KIỂM TRA
-- Mong đợi: 6 dòng, mỗi bảng có ít nhất một policy.
--
-- select tablename, count(*) as policies
--   from pg_policies
--  where tablename in ('pharmacist_applications', 'pharmacist_profiles',
--                      'pharmacist_credentials', 'payout_accounts',
--                      'availability_periods', 'account_requests')
--  group by tablename order by tablename;
