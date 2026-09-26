# Pharmacist Merge Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship one APK containing both the user app and the pharmacist app, with the pharmacist side reachable from the profile row and from a new line on the sign-in screen.

**Architecture:** `lib/pharmacist/` (19 files) is copied in wholesale — it is self-contained and collides with nothing. Pharmacist mode is a full-screen route holding a nested `MaterialApp`, so both themes and both route maps survive untouched and "exit pharmacist mode" is a `pop`. One Supabase client, one `auth.users` row, one JWT; the pharmacist sign-up wizard is re-ordered to email-verify-first and calls the *existing* `features/auth/auth_service.dart` rather than growing a second auth implementation.

**Tech Stack:** Flutter (Android), Supabase (`jneuoddkouwtrlaepgpc`), `shared_preferences`, `flutter_test`.

**Spec:** `docs/superpowers/specs/2026-09-21-pharmacist-merge-design.md`

**Worktree:** `D:\Claudecode-android\drfamilyoi-merge-pharmacist`, branch `feat/merge-pharmacist`. Never `git push` without asking.

---

## File Structure

**Created**

| File | Responsibility |
|---|---|
| `lib/mode_switch.dart` | The entire seam between the two apps: enter/exit pharmacist mode, and the `shared_preferences` last-mode flag. Prefixed import of `pharmacist/app.dart` — the only place the two libraries meet. |
| `lib/prototype/screens/pharmacist_entry.dart` | Pure function mapping `PharmStage` → the profile row's label and target. Pure so it tests without a widget. |
| `lib/pharmacist/screens/screens_l.dart` | `P50` (email) and `P51` (personal profile) — the two sign-up steps the pharmacist app lacks. |
| `migrations/013_pharmacist_merge.sql` | Pharmacist tables, RLS, storage bucket, dev auto-approve. |
| `migrations/014_drop_auto_approve.sql` | Written, **not run**. The release gate. |
| `test/mode_switch_test.dart` | Last-mode flag round-trip. |
| `test/pharmacist_entry_test.dart` | All five `PharmStage` values → label/target. |

**Copied from `origin/dev`**

`lib/pharmacist/**` (19 files — `app.dart`, `design.dart`, 6 under `data/`, 11 `screens_*.dart` holding 49 routes), `test/pharmacist_routes_test.dart`, `test/rules_test.dart`.

**Modified**

| File | Change |
|---|---|
| `lib/main.dart` | One `Supabase.initialize` sets both `auth.supabaseReady` and `Backend.ready`; `Auth.listen()`; auto-enter last mode. |
| `lib/pharmacist/app.dart` | `PharmacistApp` gains an `initialRoute` parameter; `p50`/`p51` registered in `kRoutes`. |
| `lib/pharmacist/data/session.dart` | Delete `Auth.signUp()`. Add the `pharmSignupFlow` flag. |
| `lib/pharmacist/screens/screens_a.dart` | `P02`'s sign-up CTA points at `p50`. |
| `lib/pharmacist/screens/screens_k.dart` | `P38`/`P39`/`P41` branch on `pharmSignupFlow`. |
| `lib/pharmacist/screens/screens_i.dart` | `P36` gains the exit row; its Đăng xuất actually signs out. |
| `lib/prototype/app.dart` | Remove `'s54'` from `kRoutes`. |
| `lib/prototype/screens/screens_profile.dart` | Profile row reads `PharmStage`. Delete `S54`. |
| `lib/features/auth/auth_screens.dart` | New "Hoặc đăng ký làm dược sĩ?" line under "Chưa có tài khoản?". |

**Deleted**

`S54` (class + `'s54'` route), `Auth.signUp()` in `session.dart`.

---

## Task 1: Bring the pharmacist app across

Copy only. Nothing is wired; the app still boots into user mode exactly as before. This task exists on its own so that if anything later goes wrong, the "did the copy break it?" question is already answered.

**Files:**
- Create: `lib/pharmacist/**` (19 files, from `origin/dev`)
- Create: `test/pharmacist_routes_test.dart`, `test/rules_test.dart` (from `origin/dev`)

- [ ] **Step 1: Confirm the branches are where we think they are**

```bash
git fetch origin
git log --oneline -1 origin/dev
```

Expected: `2d6a9a1 fix: đóng các AC còn hở của DFOI-190, 192, 193, 194, 196`

If the SHA differs, `origin/dev` moved since this plan was written — stop and re-read `lib/pharmacist/` before continuing, because the code excerpts in later tasks may be stale.

- [ ] **Step 2: Confirm nothing will be overwritten**

```bash
git ls-tree -r --name-only HEAD -- lib/pharmacist test/pharmacist_routes_test.dart test/rules_test.dart
```

Expected: **no output.** Any output means a path collision this plan did not anticipate — stop and report it.

- [ ] **Step 3: Copy the files in**

```bash
git checkout origin/dev -- lib/pharmacist test/pharmacist_routes_test.dart test/rules_test.dart
git status --short
```

Expected: 21 files staged as `A` (added) — 19 under `lib/pharmacist/`, plus the two test files.

- [ ] **Step 4: Verify it compiles against the user app's pubspec**

```bash
flutter pub get
flutter analyze lib/pharmacist
```

Expected: `No issues found!`

The user app's `pubspec.yaml` is a strict superset of the pharmacist app's, so no dependency should be missing. If `flutter analyze` reports an unresolved import, that assumption was wrong — report which package before adding anything.

- [ ] **Step 5: Run the whole suite**

```bash
flutter test
```

Expected: all tests pass, including the two new files. `pharmacist_routes_test.dart` builds all 49 pharmacist routes at 390×844; `rules_test.dart` covers `PasswordRules`, `normalizeEmail`, `isValidLicenceNumber`, `payoutNameMatchesCertificate`.

- [ ] **Step 6: Commit**

```bash
git add lib/pharmacist test/pharmacist_routes_test.dart test/rules_test.dart
git commit -m "feat: mang lib/pharmacist và hai test của nó sang app người dùng

Copy nguyên khối, chưa nối gì. pubspec và android/ của user-app đã bao
trùm bản dược sĩ nên không thêm dependency nào.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

## Task 2: Schema — migration 013 and the release gate 014

This task writes SQL and hands it to the human to run in the Supabase SQL editor. **Nothing in Dart depends on it until Task 5**, but it must land first: `Auth.resolve()` queries `pharmacist_applications` and `pharmacist_profiles`, and RLS-on-with-no-policy returns an empty result with no error — the exact silent failure CLAUDE.md opens with.

**Files:**
- Create: `migrations/013_pharmacist_merge.sql`
- Create: `migrations/014_drop_auto_approve.sql`

- [ ] **Step 1: Ask the human to run the decision query first**

The two branches define `pharmacist_applications` incompatibly. `007` (already applied) has `license_path`, `bank_account_number`, `bank_account_name`, `admin_notes`. `database/pharmacist.sql` (what the pharmacist screens actually write) has `certificate_path`, `account_number`, `account_holder_name`, `rejection_reason`, plus NOT NULL `certificate_name`, `licence_number`, `portrait_path`, `payment_qr_path`.

These cannot be bridged by adding columns: you cannot add a NOT NULL column to a populated table without a default, and `007`'s own NOT NULLs (`license_path`, `bank_name`, `bank_account_number`, `bank_account_name`) would reject every insert the pharmacist app makes.

Ask the human to run this in the SQL editor of `jneuoddkouwtrlaepgpc` and report the number:

```sql
select count(*) from public.pharmacist_applications;
```

- **`0`** → proceed to Step 2. Nothing writes this table today: `S54` was an unwired mockup and `POST /pharmacist/apply` on the BE server was never called against it.
- **anything else** → **STOP.** Real applications exist. Report the count and ask how to migrate them; do not drop the table.

- [ ] **Step 2: Write `migrations/013_pharmacist_merge.sql`**

```sql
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
  on_duty boolean not null default false,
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
-- ponytail: trigger này VI PHẠM quy tắc số 1 trong CLAUDE.md — nó cho một
-- insert từ client tự cấp PHARMACIST cho chính mình. Chấp nhận trên project
-- dev vì màn Admin duyệt (DFOI-14) chưa có, mà không có nó thì mọi hồ sơ nằm
-- PENDING vĩnh viễn và không ai thử được phần app sau khi được cấp quyền.
--
-- TRẦN: không được phát hành kèm trigger này. Đường gỡ đã viết sẵn ở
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
```

Note this migration deliberately does **not** port `provision_user()` from `database/pharmacist.sql` — the `on_auth_user_created` trigger in `migrations/001_auth.sql` already does that job, and two triggers on the same event would fight.

- [ ] **Step 3: Write `migrations/014_drop_auto_approve.sql`**

```sql
-- 014 · Gỡ tự duyệt hồ sơ. CHƯA CHẠY.
--
-- 013 mục 7b cài một trigger tự duyệt mọi hồ sơ dược sĩ ngay lúc nhận, để thử
-- được phần app sau khi được cấp quyền khi màn Admin duyệt (DFOI-14) chưa có.
-- Trigger đó cho một insert từ client tự cấp PHARMACIST cho chính mình.
--
-- CHẠY FILE NÀY TRƯỚC KHI PHÁT HÀNH. Sau khi chạy, mọi hồ sơ nằm PENDING cho
-- tới khi có người có role ADMIN update status — nên đường duyệt thật
-- (màn admin, hoặc review_pharmacist_application() dựng lại theo cột mới của
-- 013) phải sống trước, nếu không không ai thành dược sĩ được nữa.
--
-- Chạy trong Supabase SQL editor. Chạy lại được.

begin;

drop trigger if exists on_application_auto_approve on public.pharmacist_applications;
drop function if exists public.auto_approve_application();

commit;

-- ---------------------------------------------------------------------------
-- KIỂM TRA
-- Mong đợi: 0 dòng.
--
-- select tgname from pg_trigger where tgname = 'on_application_auto_approve';
```

- [ ] **Step 4: Ask the human to run 013 in the Supabase SQL editor**

Project `jneuoddkouwtrlaepgpc`. Then ask them to run the verification query from the bottom of the file.

Expected, 6 rows:

```
account_requests         | 1
availability_periods     | 2
payout_accounts          | 3
pharmacist_applications  | 3
pharmacist_credentials   | 2
pharmacist_profiles      | 2
```

Fewer than 6 rows means a table has RLS on with no policy — the silent-empty-result failure. Do not move on until all six appear.

- [ ] **Step 5: Record what was run**

Append this row to the migration table in `CLAUDE.md` (the table under `## Migration`), after the `012` row:

```markdown
| 013 | Gộp schema dược sĩ: 5 bảng mới, thay hẳn `pharmacist_applications` của 007, bucket `pharmacist-docs`. Kèm `auto_approve_application()` **chỉ dành cho dev** |
| 014 | **Chưa chạy** — gỡ tự duyệt. Điều kiện chặn trước khi phát hành |
```

- [ ] **Step 6: Commit**

```bash
git add migrations/013_pharmacist_merge.sql migrations/014_drop_auto_approve.sql CLAUDE.md
git commit -m "feat(db): 013 gộp schema dược sĩ, 014 gỡ tự duyệt (chưa chạy)

pharmacist_applications của 007 bị thay hẳn chứ không bồi cột: hai bên
khác tên cột và mỗi bên có NOT NULL bên kia không có. Bảng cũ chưa từng
có dòng nào.

013 kèm trigger tự duyệt, vi phạm có chủ đích quy tắc 1 của CLAUDE.md để
thử được phần sau cấp quyền khi chưa có màn Admin. 014 là đường gỡ.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

## Task 3: One Supabase client for both halves

**Files:**
- Modify: `lib/main.dart`
- Modify: `lib/pharmacist/app.dart` (add `initialRoute`)

- [ ] **Step 1: Give `PharmacistApp` an `initialRoute`**

In `lib/pharmacist/app.dart`, replace the `PharmacistApp` class with:

```dart
class PharmacistApp extends StatelessWidget {
  /// Chế độ dược sĩ mở thẳng vào đâu. Mặc định `p01` — màn splash tự phân giải
  /// trạng thái rồi đẩy tiếp, đúng hành vi khi app dược sĩ còn chạy riêng.
  /// Người dùng chuyển chế độ từ app chính thì đã biết trạng thái rồi, truyền
  /// đích vào đây để khỏi nháy qua splash.
  final String initialRoute;
  const PharmacistApp({super.key, this.initialRoute = 'p01'});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'An Dược Dược sĩ',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        scaffoldBackgroundColor: T.ground,
        textTheme: GoogleFonts.sourceSerif4TextTheme(),
        colorScheme: ColorScheme.fromSeed(
            seedColor: T.primary, primary: T.primary, surface: T.ground),
        useMaterial3: true,
      ),
      initialRoute: initialRoute,
      onGenerateRoute: (settings) {
        final b = kRoutes[settings.name];
        if (b == null) return null;
        return _transparent.contains(settings.name)
            ? PageRouteBuilder(
                opaque: false,
                barrierColor: Colors.transparent,
                pageBuilder: (c, _, _) => b(c),
                settings: settings)
            : MaterialPageRoute(builder: b, settings: settings);
      },
    );
  }
}
```

- [ ] **Step 2: Wire both readiness flags from the single init**

In `lib/main.dart`, add these two imports next to the existing ones:

```dart
import 'pharmacist/data/backend.dart';
import 'pharmacist/data/session.dart' show Auth;
```

Then, inside the `if (supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty)` block, immediately after `auth.supabaseReady = true;`, add:

```dart
    // Một client, hai nửa app. Backend.ready là cờ tương đương của phía dược
    // sĩ; không bật thì mọi màn p* rơi về dữ liệu mẫu và không ai biết vì sao.
    Backend.ready = true;
    // Phiên dược sĩ tự cập nhật sau OAuth redirect và khi token hết hạn.
    Auth.listen();
```

- [ ] **Step 3: Verify it analyses and the suite still passes**

```bash
flutter analyze lib
flutter test
```

Expected: 22 pre-existing `info` issues (the baseline — see Notes), none in lines this task wrote, and all tests pass.

- [ ] **Step 4: Commit**

```bash
git add lib/main.dart lib/pharmacist/app.dart
git commit -m "feat: một Supabase client cho cả hai nửa app

Một lần initialize bật cả supabaseReady lẫn Backend.ready, Auth.listen()
chạy cùng. PharmacistApp nhận initialRoute để chuyển chế độ khỏi nháy
qua splash.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

## Task 4: The bridge and the last-mode flag

TDD: the flag is the only testable logic here, so it gets the test.

**Files:**
- Create: `lib/mode_switch.dart`
- Create: `test/mode_switch_test.dart`
- Modify: `lib/main.dart`

- [ ] **Step 1: Write the failing test**

Create `test/mode_switch_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:drfamilyoi_mobile_pharmacist/mode_switch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('chưa chọn gì thì mặc định là chế độ người dùng', () async {
    expect(await lastModeWasPharmacist(), isFalse);
  });

  test('ghi rồi đọc lại ra đúng giá trị', () async {
    await rememberMode(pharmacist: true);
    expect(await lastModeWasPharmacist(), isTrue);

    await rememberMode(pharmacist: false);
    expect(await lastModeWasPharmacist(), isFalse);
  });
}
```

- [ ] **Step 2: Run it and watch it fail**

```bash
flutter test test/mode_switch_test.dart
```

Expected: FAIL — `Target of URI doesn't exist: 'package:drfamilyoi_mobile_pharmacist/mode_switch.dart'`.

- [ ] **Step 3: Write `lib/mode_switch.dart`**

```dart
// Chỗ duy nhất hai nửa app chạm nhau.
//
// Chế độ dược sĩ là một route toàn màn hình chứa MaterialApp riêng của nó, nên
// hai theme và hai bảng route giữ nguyên, và thoát ra chỉ là pop. Đổi lại,
// import phải có prefix: hai design.dart cùng khai báo T, serif, go.
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'pharmacist/app.dart' as pharm;

const _kLastModePharmacist = 'last_mode_pharmacist';

/// Chế độ dùng lần trước. Chưa chọn bao giờ — máy mới, vừa cài lại — thì là
/// chế độ người dùng.
Future<bool> lastModeWasPharmacist() async {
  final prefs = await SharedPreferences.getInstance();
  return prefs.getBool(_kLastModePharmacist) ?? false;
}

Future<void> rememberMode({required bool pharmacist}) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setBool(_kLastModePharmacist, pharmacist);
}

/// Mở chế độ dược sĩ chồng lên app người dùng. Trả về khi người dùng thoát ra.
Future<void> enterPharmacistMode(BuildContext context,
    {String route = 'p11'}) async {
  await rememberMode(pharmacist: true);
  if (!context.mounted) return;
  await Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute(builder: (_) => pharm.PharmacistApp(initialRoute: route)),
  );
  // Về được tới đây nghĩa là đã pop khỏi chế độ dược sĩ.
  await rememberMode(pharmacist: false);
}

/// Widget dựng thẳng chế độ dược sĩ, dùng cho lần mở app vào thẳng chế độ cũ.
Widget pharmacistRoot({String route = 'p11'}) =>
    pharm.PharmacistApp(initialRoute: route);
```

- [ ] **Step 4: Run the test and watch it pass**

```bash
flutter test test/mode_switch_test.dart
```

Expected: `+2: All tests passed!`

- [ ] **Step 5: Open into the remembered mode on launch**

In `lib/main.dart`, add the import:

```dart
import 'mode_switch.dart';
```

Then replace the final `runApp(const DrFamilyOiApp());` with:

```dart
  // Vào thẳng chế độ dược sĩ chỉ khi cờ bật VÀ hồ sơ đã được duyệt. Cờ bật
  // nhưng đang chờ duyệt, bị từ chối, bị tạm ngưng, hoặc chưa đăng nhập đều
  // rơi về chế độ người dùng — dòng trong hồ sơ vẫn là đường vào, và không ai
  // bị thả vào một màn bị khoá ngay khi mở app.
  if (auth.supabaseReady && await lastModeWasPharmacist()) {
    try {
      // Auth.resolve() đi qua guard(), tức là mất mạng thì nó NÉM. Ở trong
      // main() một cú ném không bắt là app không mở được — mở app lúc offline
      // hoá ra lại là đường crash. Hỏng ở đây chỉ nên rơi về chế độ người dùng.
      final session = await Auth.resolve();
      if (session.stage == PharmStage.approved) {
        runApp(pharmacistRoot());
        return;
      }
      // Chỉ xoá cờ khi thật sự biết trạng thái là gì. Xoá ở nhánh lỗi thì một
      // lần mở app lúc mất mạng sẽ quên luôn chế độ dược sĩ của người ta.
      await rememberMode(pharmacist: false);
    } catch (e) {
      debugPrint('Không phân giải được phiên dược sĩ, mở chế độ người dùng ($e)');
    }
  }

  runApp(const DrFamilyOiApp());
```

Widen the `session.dart` import at the top of `main.dart` so `PharmStage` resolves:

```dart
import 'pharmacist/data/session.dart' show Auth, PharmStage;
```

- [ ] **Step 6: Verify**

```bash
flutter analyze lib
flutter test
```

Expected: 22 pre-existing `info` issues (the baseline — see Notes), none in lines this task wrote, and all tests pass.

- [ ] **Step 7: Commit**

```bash
git add lib/mode_switch.dart lib/main.dart test/mode_switch_test.dart
git commit -m "feat: cầu nối hai chế độ + nhớ chế độ dùng lần trước

MaterialApp lồng trong một route toàn màn hình: giữ nguyên hai theme,
hai bảng route, và thoát ra chỉ là pop. Cờ trong shared_preferences.

Vào thẳng chế độ dược sĩ chỉ khi cờ bật VÀ stage là approved — chờ
duyệt, bị từ chối, bị tạm ngưng đều rơi về chế độ người dùng thay vì
thả người ta vào một màn bị khoá.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

## Task 5: The profile row

TDD: extract the label/target decision as a pure function first, test all five stages, then wire it.

**Files:**
- Create: `lib/prototype/screens/pharmacist_entry.dart`
- Create: `test/pharmacist_entry_test.dart`
- Modify: `lib/prototype/screens/screens_profile.dart:154` and the `S54` class
- Modify: `lib/prototype/app.dart` (remove `'s54'`)

- [ ] **Step 1: Write the failing test**

Create `test/pharmacist_entry_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';

import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/session.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/pharmacist_entry.dart';

void main() {
  test('chưa nộp hồ sơ thì mời đăng ký, đi tới bước thông tin hành nghề', () {
    final e = pharmacistEntryFor(PharmStage.user);
    expect(e.title, 'Đăng ký làm dược sĩ');
    expect(e.route, 'p03');
    expect(e.isSwitch, isFalse);
  });

  test('khách chưa đăng nhập nhìn giống người chưa nộp hồ sơ', () {
    expect(pharmacistEntryFor(PharmStage.guest).route, 'p03');
  });

  test('đang chờ duyệt thì báo trạng thái, đi tới màn chờ', () {
    final e = pharmacistEntryFor(PharmStage.pending);
    expect(e.title, 'Hồ sơ dược sĩ đang chờ duyệt');
    expect(e.route, 'p05');
    expect(e.isSwitch, isFalse);
  });

  test('bị từ chối thì mời nộp lại', () {
    final e = pharmacistEntryFor(PharmStage.rejected);
    expect(e.title, 'Hồ sơ bị từ chối · nộp lại');
    expect(e.route, 'p05');
  });

  test('đã duyệt thì thành nút chuyển chế độ', () {
    final e = pharmacistEntryFor(PharmStage.approved);
    expect(e.title, 'Chuyển sang chế độ dược sĩ');
    expect(e.route, 'p11');
    expect(e.isSwitch, isTrue);
  });

  test('bị tạm ngưng vẫn vào được, nhưng đúng màn tạm ngưng', () {
    final e = pharmacistEntryFor(PharmStage.suspended);
    expect(e.title, 'Tài khoản dược sĩ đang tạm ngưng');
    expect(e.route, 'p49');
    expect(e.isSwitch, isTrue);
  });
}
```

- [ ] **Step 2: Run it and watch it fail**

```bash
flutter test test/pharmacist_entry_test.dart
```

Expected: FAIL — `Target of URI doesn't exist: '.../prototype/screens/pharmacist_entry.dart'`.

- [ ] **Step 3: Write `lib/prototype/screens/pharmacist_entry.dart`**

```dart
// Dòng "dược sĩ" trong màn hồ sơ đổi mặt theo trạng thái hành nghề.
//
// Tách phần quyết định ra khỏi widget để test được cả sáu trạng thái mà không
// phải dựng Supabase hay bơm một frame.
import '../../pharmacist/data/session.dart';

class PharmacistEntry {
  final String title;
  final String subtitle;

  /// Route trong bảng route của app dược sĩ, không phải của app người dùng.
  final String route;

  /// Đã là dược sĩ thật — dòng này là nút chuyển chế độ, không phải lời mời.
  final bool isSwitch;

  const PharmacistEntry({
    required this.title,
    required this.subtitle,
    required this.route,
    required this.isSwitch,
  });
}

PharmacistEntry pharmacistEntryFor(PharmStage stage) => switch (stage) {
      PharmStage.approved => const PharmacistEntry(
          title: 'Chuyển sang chế độ dược sĩ',
          subtitle: 'Bảng trực, phiên tư vấn và thu nhập',
          route: 'p11',
          isSwitch: true,
        ),
      PharmStage.suspended => const PharmacistEntry(
          title: 'Tài khoản dược sĩ đang tạm ngưng',
          subtitle: 'Đăng nhập được, phần tư vấn bị khoá · BR-12',
          route: 'p49',
          isSwitch: true,
        ),
      PharmStage.pending => const PharmacistEntry(
          title: 'Hồ sơ dược sĩ đang chờ duyệt',
          subtitle: 'Admin thẩm định chứng chỉ và thông tin nhận tiền · BR-14',
          route: 'p05',
          isSwitch: false,
        ),
      PharmStage.rejected => const PharmacistEntry(
          title: 'Hồ sơ bị từ chối · nộp lại',
          subtitle: 'Xem lý do và nộp lại hồ sơ · UC-15',
          route: 'p05',
          isSwitch: false,
        ),
      // Khách chưa đăng nhập nhìn giống người đã đăng nhập mà chưa nộp hồ sơ:
      // cả hai đều chưa có hồ sơ nào, và cả hai đều bắt đầu từ cùng một chỗ.
      PharmStage.guest || PharmStage.user => const PharmacistEntry(
          title: 'Đăng ký làm dược sĩ',
          subtitle: 'Nộp chứng chỉ hành nghề & thông tin nhận tiền · UC-15',
          route: 'p03',
          isSwitch: false,
        ),
    };
```

- [ ] **Step 4: Run the test and watch it pass**

```bash
flutter test test/pharmacist_entry_test.dart
```

Expected: `+6: All tests passed!`

- [ ] **Step 5: Wire the row**

In `lib/prototype/screens/screens_profile.dart`, add to the imports at the top of the file:

```dart
import '../../mode_switch.dart';
import '../../pharmacist/data/session.dart';
import 'pharmacist_entry.dart';
```

Replace line 154 — the whole `HairlineRow(title: 'Đăng ký làm dược sĩ', ...)` line — with:

```dart
          ValueListenableBuilder<PharmSession>(
            valueListenable: currentSession,
            builder: (context, session, _) {
              final entry = pharmacistEntryFor(session.stage);
              return HairlineRow(
                title: entry.title,
                subtitle: entry.subtitle,
                chevron: true,
                onTap: () => enterPharmacistMode(context, route: entry.route),
              );
            },
          ),
```

`currentSession` is the `ValueNotifier<PharmSession>` from `pharmacist/data/session.dart`; `Auth.listen()` (wired in Task 3) keeps it current, so the row re-labels itself the moment an application is approved without the user reopening the screen.

- [ ] **Step 6: Delete `S54`**

In `lib/prototype/app.dart`, delete this line from `kRoutes`:

```dart
  's54': (_) => const S54(),
```

In `lib/prototype/screens/screens_profile.dart`, delete the entire `S54` class — it starts at the comment `// 54 · Đăng ký làm dược sĩ (UC-15)` and ends at the closing brace of the class. Delete any private helper classes used only by `S54`.

- [ ] **Step 7: Verify nothing still references `s54`**

```bash
grep -rn "s54\|S54" lib/ test/
```

Expected: **no output.** Any hit is a dangling reference — `go(context, 's54')` fails silently at runtime because `onGenerateRoute` returns `null` for unknown names.

- [ ] **Step 8: Run the full suite**

```bash
flutter analyze lib
flutter test
```

Expected: 22 pre-existing `info` issues (the baseline — see Notes), none in lines this task wrote, and all tests pass, including `prototype_today_test.dart` which pumps prototype routes.

- [ ] **Step 9: Commit**

```bash
git add lib/prototype lib/mode_switch.dart test/pharmacist_entry_test.dart
git commit -m "feat: dòng dược sĩ trong hồ sơ đổi mặt theo trạng thái hành nghề

Chưa nộp → đăng ký (p03) · chờ duyệt → p05 · bị từ chối → p05 ·
đã duyệt → chuyển chế độ (p11) · tạm ngưng → p49.

Phần quyết định tách thành hàm thuần để test cả sáu stage không cần
dựng widget. Nghe currentSession nên nhãn tự đổi khi hồ sơ được duyệt.

Xoá S54: bản mockup chưa nối, p03/p04/p44 đã làm đúng việc đó và có
nối Supabase thật.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

## Task 6: The way back out

Two bugs surface the moment pharmacist mode is nested: there is no exit, and `p36`'s "Đăng xuất" only navigates — it never calls `signOut()`, so inside a nested app it strands the user on `p02` still signed in.

**Files:**
- Modify: `lib/pharmacist/screens/screens_i.dart` (`P36`, from line 609)

- [ ] **Step 1: Add the exit row**

In `lib/pharmacist/screens/screens_i.dart`, inside `P36`'s `body` `Column`, immediately after the `NavRow('Điều khoản cộng tác & quyền riêng tư', ...)` entry, add:

```dart
            const SectionHead('Chế độ', top: 16),
            NavRow('Chuyển sang chế độ người dùng',
                icon: PhosphorIconsDuotone.arrowsLeftRight,
                onTap: () => Navigator.of(context, rootNavigator: true).pop()),
```

`rootNavigator: true` reaches past this nested `MaterialApp`'s own Navigator to the user app's, which is what holds the route the pharmacist app lives on. Without it the pop is swallowed by the pharmacist Navigator and nothing happens.

- [ ] **Step 2: Make Đăng xuất actually sign out**

Still in `P36`, replace the `Btn('Đăng xuất', ...)` entry with:

```dart
            Btn('Đăng xuất',
                bg: Colors.transparent,
                fg: T.red,
                border: T.red,
                pad: 12,
                size: 13,
                caps: true,
                onTap: () async {
                  // Huỷ phiên trước, rồi rời hẳn chế độ dược sĩ. goRoot('p02')
                  // như trước chỉ đổi màn bên trong MaterialApp lồng: người
                  // dùng vẫn đăng nhập, và vẫn kẹt trong chế độ dược sĩ.
                  await Auth.signOut();
                  if (!context.mounted) return;
                  Navigator.of(context, rootNavigator: true).pop();
                }),
```

- [ ] **Step 3: Add the import `Auth` needs**

At the top of `lib/pharmacist/screens/screens_i.dart`, confirm `import '../data/session.dart';` is present. If it is not, add it alongside the other `../data/` imports.

- [ ] **Step 4: Verify**

```bash
flutter analyze lib/pharmacist
flutter test test/pharmacist_routes_test.dart
```

Expected: `No issues found!` and the route test passes — `p36` still builds at 390×844.

- [ ] **Step 5: Commit**

```bash
git add lib/pharmacist/screens/screens_i.dart
git commit -m "feat(p36): đường ra khỏi chế độ dược sĩ, và Đăng xuất huỷ phiên thật

MaterialApp lồng nghĩa là pop phải đi qua rootNavigator, nếu không nó bị
Navigator của chính app dược sĩ nuốt mất.

Đăng xuất trước đây chỉ goRoot('p02') — không gọi signOut, nên người
dùng vẫn đăng nhập và vẫn kẹt trong chế độ dược sĩ.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

## Task 7: Pharmacist sign-up, email-verify-first

The pharmacist app's current order creates the account last, via `Auth.signUp()`. This task deletes that and re-orders the wizard to match the user app: email → OTP → password → profile → terms, then the professional application.

Every step calls the **existing** `features/auth/auth_service.dart`. No new auth logic.

**Files:**
- Modify: `lib/pharmacist/data/session.dart` (delete `Auth.signUp`, add `pharmSignupFlow`)
- Create: `lib/pharmacist/screens/screens_l.dart` (`P50`, `P51`)
- Modify: `lib/pharmacist/app.dart` (register `p50`, `p51`)
- Modify: `lib/pharmacist/screens/screens_a.dart` (`P02` CTA → `p50`)
- Modify: `lib/pharmacist/screens/screens_k.dart` (`P38`, `P39`, `P41` branch on the flag)

- [ ] **Step 1: Delete `Auth.signUp()` and add the flow flag**

In `lib/pharmacist/data/session.dart`, delete this entire block (the comment header and the method):

```dart
  // -------------------------------------------------------------------------
  // Đăng ký (bước 0 của DFOI-23: ứng viên phải là User trước đã)

  static Future<void> signUp({
    required String email,
    required String password,
    required String fullName,
  }) async {
    if (!Backend.ready) return;
    await guard(() => Backend.auth.signUp(
          email: email,
          password: password,
          data: {'full_name': fullName},
        ));
  }
```

Then, at the bottom of the file next to `currentSession`, add:

```dart
/// Bật trong lúc wizard đăng ký dược sĩ đang chạy (p50 → p38 → p39 → p51 → p41).
///
/// p38, p39 và p41 phục vụ cả luồng quên-mật-khẩu lẫn luồng đăng ký; cờ này là
/// thứ duy nhất phân biệt chúng.
///
/// ponytail: một biến module cho một wizard đi thẳng, không rẽ nhánh — cùng
/// kiểu với `_resetEmail` ở screens_k.dart. Đổi sang provider khi nào nó rẽ.
bool pharmSignupFlow = false;
```

Removing `Auth.signUp()` is the point of this step. It called `Backend.auth.signUp()`, which mints an account before the email is proven — the account-takeover hole the OTP-first order exists to close (CLAUDE.md, "Đăng ký email rồi đăng nhập Google cùng địa chỉ"). It had no callers.

- [ ] **Step 2: Verify it had no callers**

```bash
grep -rn "Auth.signUp" lib/ test/
```

Expected: **no output.**

- [ ] **Step 3: Write `lib/pharmacist/screens/screens_l.dart`**

```dart
// Group L — hai bước đăng ký mà app dược sĩ chưa có.
//
// Thứ tự khớp app người dùng: email (p50) → OTP (p38) → mật khẩu (p39) →
// hồ sơ (p51) → điều khoản (p41) → rồi mới tới hồ sơ hành nghề (p03).
// Tài khoản ra đời ở bước OTP, không phải ở bước cuối — không bao giờ tồn tại
// tài khoản gắn với một email chưa chứng minh được quyền sở hữu.
//
// Toàn bộ logic gọi features/auth/auth_service.dart của app người dùng. Đây
// chỉ là vỏ giao diện theo phong cách dược sĩ: một luật OTP, một bản cài đặt.
import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../features/auth/auth_service.dart' as auth;
import '../data/rules.dart';
import '../data/session.dart';
import '../design.dart';

/// 50 · Email hành nghề — bước 1/5 của đăng ký dược sĩ.
class P50 extends StatefulWidget {
  const P50({super.key});
  @override
  State<P50> createState() => _P50State();
}

class _P50State extends State<P50> {
  final _email = TextEditingController(text: auth.signUpDraft.email);
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _next() async {
    final email = normalizeEmail(_email.text);
    auth.signUpDraft.email = email;
    pharmSignupFlow = true;

    if (!auth.supabaseReady) return go(context, 'p38');

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // signInWithOtp() không bao giờ báo "already registered" — nó nhận cả
      // email đã có tài khoản và lặng lẽ đăng nhập người đó ở bước sau. Hỏi
      // trước (migrations/011, 012) thì mới nói được câu đúng.
      if (await auth.emailTaken(email)) {
        if (mounted) {
          setState(() =>
              _error = 'Email này đã có tài khoản. Hãy đăng nhập rồi nộp hồ sơ hành nghề.');
        }
        return;
      }
      await auth.sendSignUpOtp(email);
      if (!mounted) return;
      notify(context, 'Đã gửi mã xác thực tới $email.');
      go(context, 'p38');
    } catch (_) {
      if (mounted) {
        setState(() =>
            _error = 'Không gửi được mã. Kiểm tra kết nối rồi thử lại.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PScreen(
        top: PharmTopBar(
          kicker: 'Đăng ký · bước 1/5',
          title: 'Email hành nghề',
          back: true,
          onBack: () {
            pharmSignupFlow = false;
            back(context);
          },
        ),
        padding: const EdgeInsets.all(T.pageH),
        bottom: const HomePill(),
        body: gap(17, [
          body('Chúng tôi gửi mã 6 số tới địa chỉ này. Xác thực email trước, '
              'đặt mật khẩu sau — tài khoản chỉ ra đời khi email đã được chứng minh.'),
          Field.input('Email hành nghề',
              controller: _email,
              hint: 'khoa.tran@anduoc.vn',
              keyboardType: TextInputType.emailAddress,
              onChanged: (_) => setState(() {}),
              size: 17),
          const Panel(
            'Sau khi có tài khoản, bạn còn ba bước hồ sơ hành nghề: thông tin '
            'CCHN, giấy tờ, và thông tin nhận tiền. Admin thẩm định cả ba (BR-14).',
            icon: PhosphorIconsDuotone.identificationCard,
            iconColor: T.primary,
          ),
        ]),
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ErrorNote(_error),
            Btn('Gửi mã xác thực',
                busy: _busy, enabled: isValidEmail(_email.text), onTap: _next),
            const SizedBox(height: 9),
            LinkBtn('Đã có tài khoản? Đăng nhập',
                size: 13,
                onTap: () {
                  pharmSignupFlow = false;
                  goRoot(context, 'p02');
                }),
          ],
        ),
      );
}

/// 51 · Hồ sơ cá nhân — bước 4/5. Tên thật, để đối chiếu với tên trên CCHN
/// ở bước nộp hồ sơ (BR-14).
class P51 extends StatefulWidget {
  const P51({super.key});
  @override
  State<P51> createState() => _P51State();
}

class _P51State extends State<P51> {
  final _name = TextEditingController(text: auth.signUpDraft.fullName);
  final _dob = TextEditingController();
  DateTime? _birthday;
  int _gender = 0;

  static const _genders = ['Nam', 'Nữ', 'Khác'];
  static const _genderCodes = ['MALE', 'FEMALE', 'OTHER'];

  @override
  void dispose() {
    _name.dispose();
    _dob.dispose();
    super.dispose();
  }

  Future<void> _pickBirthday() async {
    final now = DateTime.now();
    // ponytail: showDatePicker là của chính nền tảng — đã bản địa hoá, đã
    // accessible, đã xử lý năm nhuận. Không thêm package lịch.
    final picked = await showDatePicker(
      context: context,
      initialDate: _birthday ?? DateTime(now.year - 30),
      firstDate: DateTime(now.year - 120),
      lastDate: now,
      helpText: 'Chọn ngày sinh',
    );
    if (picked == null) return;
    setState(() {
      _birthday = picked;
      _dob.text = '${picked.day.toString().padLeft(2, '0')}/'
          '${picked.month.toString().padLeft(2, '0')}/${picked.year}';
    });
  }

  void _next() {
    auth.signUpDraft
      ..fullName = normalizeName(_name.text)
      ..gender = _genderCodes[_gender]
      ..dateOfBirth = _birthday == null
          ? null
          : '${_birthday!.year}-${_birthday!.month.toString().padLeft(2, '0')}'
              '-${_birthday!.day.toString().padLeft(2, '0')}';
    go(context, 'p41');
  }

  @override
  Widget build(BuildContext context) => PScreen(
        top: PharmTopBar(
          kicker: 'Đăng ký · bước 4/5',
          title: 'Hồ sơ cá nhân',
          back: true,
          onBack: () => back(context),
        ),
        padding: const EdgeInsets.all(T.pageH),
        bottom: const HomePill(),
        body: gap(17, [
          body('Ghi đúng họ tên như trên Chứng chỉ hành nghề. Tên chủ tài khoản '
              'nhận tiền phải trùng tên này (BR-14).'),
          Field.input('Họ và tên',
              controller: _name,
              hint: 'Trần Minh Khoa',
              onChanged: (_) => setState(() {}),
              size: 17),
          // `Field.input` không có `textCapitalization`; `readOnly` thì có, và
          // nó chặn bàn phím bật lên để ô này chỉ mở được bằng date picker.
          GestureDetector(
            onTap: _pickBirthday,
            behavior: HitTestBehavior.opaque,
            child: Field.input('Ngày sinh',
                controller: _dob,
                hint: 'dd/mm/yyyy',
                readOnly: true,
                size: 17),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHead('Giới tính'),
              chips([
                for (var i = 0; i < _genders.length; i++)
                  Chip2(_genders[i],
                      selected: _gender == i,
                      onTap: () => setState(() => _gender = i)),
              ]),
            ],
          ),
        ]),
        footer: Btn('Tiếp tục',
            enabled: normalizeName(_name.text).isNotEmpty, onTap: _next),
      );
}
```

- [ ] **Step 4: Register the two routes**

In `lib/pharmacist/app.dart`, add the import next to the other screen imports:

```dart
import 'screens/screens_l.dart';
```

And add to `kRoutes`, after the `'p49'` entry:

```dart
  // L — đăng ký dược sĩ, hai bước app dược sĩ chưa có
  'p50': (_) => const P50(),
  'p51': (_) => const P51(),
```

- [ ] **Step 5: Point `P02`'s sign-up CTA at `p50`**

In `lib/pharmacist/screens/screens_a.dart`, find the `Btn.outline('Đăng ký & tải bằng cấp', onTap: () => go(context, 'p03'))` at roughly line 292 and change the destination:

```dart
              Btn.outline('Đăng ký & tải bằng cấp',
                  onTap: () => go(context, 'p50')),
```

- [ ] **Step 6: Make `P38` serve both flows**

In `lib/pharmacist/screens/screens_k.dart`, add the import:

```dart
import '../../features/auth/auth_service.dart' as auth;
```

In `_P38State`, replace `_verify()` and `_resend()` with:

```dart
  /// Email đang xác thực: luồng đăng ký dùng bản nháp dùng chung với app
  /// người dùng, luồng quên mật khẩu dùng biến của riêng screens_k.
  String get _email => pharmSignupFlow ? auth.signUpDraft.email : _resetEmail;

  Future<void> _verify() async {
    if (_code.length != 6) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (pharmSignupFlow) {
        // Xác thực xong là tài khoản ra đời, và phiên mở ra ở đây chính là thứ
        // cho hai bước sau ghi mật khẩu và tên vào.
        await auth.verifySignUpOtp(_email, _code);
      } else {
        await Auth.verifyResetCode(email: _email, token: _code);
      }
      if (!mounted) return;
      go(context, 'p39');
    } on PharmError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Mã xác thực không đúng.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resend() async {
    try {
      if (pharmSignupFlow) {
        await auth.sendSignUpOtp(_email);
      } else {
        await Auth.sendResetCode(_email);
      }
      if (mounted) notify(context, 'Đã gửi lại mã.');
    } on PharmError catch (e) {
      if (mounted) notify(context, e.message, bad: true);
    } catch (_) {
      if (mounted) notify(context, 'Không gửi lại được mã.', bad: true);
    }
  }
```

Then in `_P38State.build`, replace the two uses of `_resetEmail` in the `RichText` with `_email`:

```dart
                TextSpan(
                    text: _email.isEmpty ? 'email đã đăng ký' : _email,
                    style: serif(14,
                        weight: FontWeight.w600, height: 1.55, color: T.n800)),
```

And change the kicker so the screen says which flow it is in:

```dart
        top: PharmTopBar(
          kicker: pharmSignupFlow ? 'Đăng ký · bước 2/5' : 'Verify OTP · UC-06',
          title: 'Xác thực danh tính',
          back: true,
          onBack: () => back(context),
        ),
```

- [ ] **Step 7: Make `P39` serve both flows**

In `_P39State`, replace `_save()` with:

```dart
  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (pharmSignupFlow) {
        // Wizard đăng ký: mật khẩu chỉ vào bản nháp. createAccount() ở p41 mới
        // là chỗ ghi nó lên Supabase, cùng một lượt với tên — đúng như S45/S47
        // của app người dùng. Ghi ngay ở đây thì bỏ dở p51 sẽ để lại một tài
        // khoản có mật khẩu mà không có tên, tức là không phân biệt được với
        // tài khoản đã đăng ký xong.
        auth.signUpDraft.password = _password.text;
        if (!mounted) return;
        go(context, 'p51');
        return;
      }
      await Auth.setPassword(_password.text);
      if (!mounted) return;
      await Auth.signOut();
      if (!mounted) return;
      notify(context, 'Đã đổi mật khẩu. Đăng nhập lại để tiếp tục.');
      goRoot(context, 'p02');
    } on PharmError catch (e) {
      if (!mounted) return;
      setState(() {
        _reused = e.message.contains('khác mật khẩu');
        _error = e.message;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
```

In `_P39State.build`, make the two flow-dependent strings conditional — the top bar:

```dart
      top: PharmTopBar(
        kicker: pharmSignupFlow ? 'Đăng ký · bước 3/5' : 'New password · UC-09',
        title: pharmSignupFlow ? 'Đặt mật khẩu' : 'Đặt mật khẩu mới',
        back: true,
        onBack: () => back(context),
      ),
```

and the submit button:

```dart
          Btn(pharmSignupFlow ? 'Tiếp tục' : 'Đổi mật khẩu & đăng nhập',
              busy: _busy, enabled: rules.ok && _matches, onTap: _save),
```

The "Khác mật khẩu đang dùng" rule line stays — during sign-up there is no previous password, so `notReused` is true from the start and the row simply reads as satisfied.

- [ ] **Step 8: Make `P41` the wizard's last step**

`P41` is currently a `StatelessWidget` whose button sets a draft flag and pops. It now needs to await `createAccount()`, so it becomes stateful. In `lib/pharmacist/screens/screens_k.dart`, replace the `P41` class with:

```dart
/// 41 · Điều khoản & quyền riêng tư — consent record (UC 03, BR-04).
///
/// Hai vai: bước 5/5 của wizard đăng ký (tạo tài khoản rồi đi tiếp sang hồ sơ
/// hành nghề), và một màn đọc lại mở từ p36. `pharmSignupFlow` phân biệt.
class P41 extends StatefulWidget {
  const P41({super.key});

  static const version = 'v2.1';

  @override
  State<P41> createState() => _P41State();
}

class _P41State extends State<P41> {
  bool _busy = false;
  String? _error;

  Future<void> _accept() async {
    ApplicationDraft.current.termsAccepted = true;

    if (!pharmSignupFlow) return back(context);

    auth.signUpDraft.acceptedTerms = true;
    if (!auth.supabaseReady) {
      pharmSignupFlow = false;
      return goRoot(context, 'p03');
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // Tài khoản auth đã ra đời ở bước OTP; đây là chỗ biến nó thành tài khoản
      // dùng được — mật khẩu, tên, hồ sơ sức khoẻ.
      await auth.createAccount();
      await Auth.resolve();
      if (!mounted) return;
      pharmSignupFlow = false;
      notify(context, 'Tạo tài khoản thành công. Tiếp tục nộp hồ sơ hành nghề.');
      goRoot(context, 'p03');
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'Không tạo được tài khoản. Kiểm tra kết nối rồi thử lại.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PScreen(
        top: PharmTopBar(
          kicker: pharmSignupFlow ? 'Đăng ký · bước 5/5' : 'Privacy · UC-05',
          title: 'Điều khoản & quyền riêng tư',
          back: true,
          onBack: () => back(context),
          trailing: P41.version,
        ),
        bottom: const HomePill(),
        body: gap(15, [
          body(
              'Bản ${P41.version} là bản đang có hiệu lực. Bản mới có hiệu lực sau 30 ngày kể từ khi thông báo.'),
          Column(
            children: [
              const SectionHead('Bạn đồng ý những gì'),
              _Clause('Xử lý dữ liệu y tế của bệnh nhân',
                  'Chỉ trong phạm vi phiên tư vấn đang diễn ra. Quyền xem EMR bị thu hồi ngay khi phiên kết thúc và mọi lần mở đều ghi nhật ký.'),
              _Clause('Lưu trữ nội dung tư vấn',
                  'Tin nhắn, ghi chú SOAP và lời khuyên được lưu tối thiểu 5 năm theo quy định hồ sơ hành nghề.'),
              _Clause('Ghi hình cuộc gọi video',
                  'Cuộc gọi được ghi và cả hai bên đều thấy chỉ báo "Đang ghi hình" trong suốt cuộc gọi.'),
              _Clause('Trách nhiệm chuyên môn',
                  'Bạn tư vấn trong phạm vi hành nghề dược. Ca cần chẩn đoán phải chuyển sang bác sĩ.'),
              _Clause('Thù lao & hợp đồng cộng tác',
                  'Thù lao tính 500 đ cho mỗi phút gọi thoại/video kết nối trọn vẹn. Admin chuyển khoản thủ công vào ngày 05 hằng tháng cho tháng liền trước.'),
              _Clause('Giấy tờ hành nghề',
                  'CCHN, CCCD và ảnh mã QR nhận tiền lưu ở bucket riêng tư, chỉ Admin thẩm định xem được (BR-13).'),
            ],
          ),
          const Panel.neutral(
              'Rút lại chấp thuận đồng nghĩa với việc ngừng nhận tư vấn. Lịch sử phiên và các kỳ thanh toán vẫn xem được.',
              icon: PhosphorIconsDuotone.info),
        ]),
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ErrorNote(_error),
            Btn(pharmSignupFlow ? 'Đồng ý & tạo tài khoản' : 'Tôi đã đọc và đồng ý',
                busy: _busy, onTap: _accept),
            const SizedBox(height: 9),
            Btn('Tải bản PDF',
                bg: Colors.transparent,
                fg: T.ink,
                border: T.ink,
                pad: 12,
                size: 13,
                caps: true,
                icon: PhosphorIconsDuotone.arrowSquareOut,
                onTap: () => notify(
                    context, 'Bản PDF sẽ được gửi tới email hành nghề của bạn.')),
          ],
        ),
      );
}
```

- [ ] **Step 9: Verify all 50 pharmacist routes still build**

```bash
flutter analyze lib
flutter test test/pharmacist_routes_test.dart
```

Expected: the 22-issue analyze baseline (see Notes), none of them in lines this task wrote, and the route test passes with `p50`/`p51` now included.

`kRoutes` holds **48** entries before this task (`p01`–`p49`, with no `p28`), so expect **50** after. The "49 routes" in `pharmacist_routes_test.dart`'s own comment is that file being slightly off about itself; the test iterates `kRoutes.keys`, so it adapts either way.

- [ ] **Step 10: Run the full suite**

```bash
flutter test
```

Expected: all tests pass.

- [ ] **Step 11: Commit**

```bash
git add lib/pharmacist test/
git commit -m "feat: đăng ký dược sĩ theo thứ tự xác thực email trước

p50 email → p38 OTP → p39 mật khẩu → p51 hồ sơ → p41 điều khoản → p03.
Tài khoản ra đời ở bước OTP, không phải bước cuối.

Cả năm bước gọi features/auth/auth_service.dart có sẵn — không có logic
auth thứ hai. p38/p39/p41 phân biệt hai luồng bằng cờ pharmSignupFlow.

Xoá Auth.signUp(): không ai gọi, và nó gọi thẳng Backend.auth.signUp()
— tạo tài khoản mà bỏ qua xác thực email, đúng lỗ chiếm tài khoản mà
thứ tự OTP-trước sinh ra để bịt.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

## Task 8: The sign-in screen entry point

**Files:**
- Modify: `lib/features/auth/auth_screens.dart` (around line 361–372)

- [ ] **Step 1: Add the line**

In `lib/features/auth/auth_screens.dart`, add the import:

```dart
import '../../mode_switch.dart';
```

Then replace the trailing `Center(child: GestureDetector(...))` block in `S02`'s build — the one containing `'Chưa có tài khoản? '` — with:

```dart
          Center(
            child: GestureDetector(
              onTap: () => go(context, 's05'),
              child: RichText(
                text: TextSpan(style: serif(13, color: T.n700), children: [
                  const TextSpan(text: 'Chưa có tài khoản? '),
                  TextSpan(text: 'Đăng ký ngay',
                      style: serif(13, weight: FontWeight.w600, color: T.green)),
                ]),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Center(
            child: GestureDetector(
              // Vào thẳng wizard đăng ký dược sĩ. Nhãn nói "đăng ký" nên một
              // chạm phải tới được đó; p02 vẫn mở được từ p50.
              onTap: () => enterPharmacistMode(context, route: 'p50'),
              child: RichText(
                text: TextSpan(style: serif(13, color: T.n700), children: [
                  const TextSpan(text: 'Hoặc '),
                  TextSpan(text: 'đăng ký làm dược sĩ?',
                      style: serif(13, weight: FontWeight.w600, color: T.green)),
                ]),
              ),
            ),
          ),
```

- [ ] **Step 2: Verify**

```bash
flutter analyze lib
flutter test
```

Expected: 22 pre-existing `info` issues (the baseline — see Notes), none in lines this task wrote, and all tests pass, including `auth_test.dart`.

- [ ] **Step 3: Commit**

```bash
git add lib/features/auth/auth_screens.dart
git commit -m "feat(S02): dòng 'Hoặc đăng ký làm dược sĩ?' dưới 'Chưa có tài khoản?'

Vào thẳng p50 — bước email của wizard đăng ký dược sĩ.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

## Task 9: End-to-end check on a device

Nothing here is automated; these are the paths that only break in a real app with a real Supabase behind it.

- [ ] **Step 1: Build and install**

```bash
flutter run --dart-define-from-file=env.json
```

Expected: the user app opens at `s01`, exactly as before the merge.

- [ ] **Step 2: Walk the pharmacist sign-up**

From `s02`, tap "Hoặc đăng ký làm dược sĩ?" → the theme flips to the pharmacist palette and `p50` appears. Use an address that has never signed up. Walk `p50 → p38 → p39 → p51 → p41`.

Expected: a 6-digit code arrives by email (Brevo, 300/day, 60s between sends per user); `p41`'s "Đồng ý & tạo tài khoản" lands on `p03`.

If `p38` never accepts a code, check the "Confirm signup" *and* "Magic Link" templates both contain `{{ .Token }}` — GoTrue picks by whether the address already exists in `auth.users`, and missing one breaks exactly half of users. Check too that "Email OTP length" is still **6**; `OtpInput` has six boxes.

- [ ] **Step 3: Submit the professional application**

Walk `p03 → p04 → p44`. Expected: the submit succeeds, and because `auto_approve_application()` is live, `p05` resolves to approved almost immediately and pushes to `p06`.

If upload fails with a permission error, check the object path is `pharmacist-docs/<uid>/...` — the first path segment must be the owner's uuid or RLS rejects it.

- [ ] **Step 4: Check the switch both ways**

Exit to user mode via `p36` → "Chuyển sang chế độ người dùng". Open the profile tab.

Expected: the row now reads **"Chuyển sang chế độ dược sĩ"**. Tap it → straight into `p11`, no splash.

- [ ] **Step 5: Check the last-mode memory**

While in pharmacist mode, kill the app and reopen it.

Expected: it opens directly into pharmacist mode at `p11`.

Then exit to user mode, kill and reopen. Expected: it opens into the user app at `s01`.

- [ ] **Step 6: Check sign-out**

From `p36`, tap "Đăng xuất". Expected: the session is dropped **and** the app returns to user mode — not stranded on `p02` inside the nested app.

- [ ] **Step 7: Report**

Report which steps passed and which did not, with the actual error text for any failure. Do not mark this task complete on a partial pass.

---

## Notes for whoever executes this

- **`flutter analyze lib` reports 22 pre-existing issues, all `info`.** That is the baseline, measured after Task 3. "No issues found!" is only true for `flutter analyze lib/pharmacist`. Do not fix these — they are outside every task in this plan. The ones that matter, because later tasks edit the same files:

  | File | Issues | Touched by |
  |---|---|---|
  | `prototype/design.dart` | 3 × `use_null_aware_elements` | — |
  | `prototype/screens/screens_profile.dart` | 3 × `unnecessary_underscores` (lines 64, 725) | Task 5 |
  | `prototype/screens/screens_rx.dart` | 3 × `curly_braces_in_flow_control_structures` | — |
  | `prototype/screens/screens_today.dart` | 2 × `unnecessary_underscores` | — |
  | `features/auth/auth_screens.dart` | 2 × `unintended_html_in_doc_comment` (line 385) | Task 8 |
  | `prototype/screens/screens_pharmacist.dart` | 1 × `unnecessary_underscores` | — |
  | `features/profile/profile_service.dart` | 1 × `use_null_aware_elements` | — |
  | `screens/mocks/chat/widgets/chat_input.dart` | 1 × `deprecated_member_use` | — |

  The gate for each task is **"22 issues, and none of them in a line you wrote"** — not zero.

- **`flutter pub get` on some machines rewrites `pubspec.lock` downward** (`test` 1.18.0 → 1.17.0, `test_api`, `test_core`, `vm_service`). Never commit that; `git checkout -- pubspec.lock` discards it. Committing it would downgrade dev dependencies for everyone.

- **Never `git push`.** `mobile/user-app` is shared and has been force-pushed at least twice. Ask first, every time.
- **`flutter test` after every task**, not just at the end. The pharmacist route test builds all 51 screens and is the fastest way to catch a broken import.
- **RLS failures are silent.** A screen showing an empty list is more likely a missing policy than a Dart bug. `select policyname, cmd from pg_policies where tablename = '<table>';` before debugging Dart.
- **`014` is a release gate, not a suggestion.** While `auto_approve_application()` is live, any signed-in user can grant themselves `PHARMACIST` by inserting an application row.

---

## Follow-up after the merge lands

Not in scope for the 9 tasks. Recorded here so it does not evaporate with the branch.

1. **Delete the dead `S07` / `S08` / `S09`** in `lib/prototype/screens/screens_profile.dart` (~300 lines). They are declared but never instantiated: route `'s07'` builds `TabShell(5)` → `PersonalProfileView`, and `'s08'` / `'s09'` build `PersonalProfileEditView` / `HealthProfileView` from `lib/screens/`. Pre-existing dead code, but Task 5 had to put the pharmacist row in **both** the dead `S07` and the live `PersonalProfileView`, so there are now two copies to keep in sync and only one that runs. Deleting `S07` removes the hazard.

2. **One shared debug keystore for Google sign-in** (decided 21/09/2026). Native Google sign-in needs the app's package name + signing SHA-1 registered as an Android OAuth client in GCP project `drfamilyoi-fa28`; today `android/app/google-services.json` has zero `oauth_client` entries, so it fails for everyone with `ApiException: 10 DEVELOPER_ERROR` while email/password keeps working. Registering each developer's own debug fingerprint is a recurring tax — distribute one `debug.keystore` and reference it from `android/app/build.gradle.kts` instead. Check that `GOOGLE_WEB_CLIENT_ID` in `env.json` belongs to the same GCP project. For release, Play App Signing re-signs the APK, so register the SHA-1 Play Console shows, not the upload key's.

3. **Two different Google sign-in mechanisms now live in one app.** The user half uses native `google_sign_in` → `signInWithIdToken` (needs SHA-1). The pharmacist half uses `signInWithOAuth` with an external browser (needs no SHA-1, but needs a deep link back). `AndroidManifest.xml` has **no** `VIEW`/`BROWSABLE` intent-filter, so the pharmacist half's Google login likely cannot return to the app at all. Pick one mechanism.

4. **Drop `firebase_auth`** from `pubspec.yaml`. It is declared but imported nowhere — Firebase is here for FCM only.

5. **Run `migrations/014_drop_auto_approve.sql` before any release.** While `auto_approve_application()` is live, any signed-in user can grant themselves `PHARMACIST` by inserting an application row. A real approval path (admin screen, or `review_pharmacist_application()` rebuilt against 013's columns) must exist first, or nobody can become a pharmacist afterwards.

6. **`ApplicationDraft.current.termsAccepted` is set before the account attempt** (`screens_k.dart`, `_P41State._accept`), so an abandoned or failed `p41` still leaves the application draft marked as consented. Harmless given the pre-set behaviour is intended, but it decouples the flag from any actually recorded consent.

7. **Migration 013 dropped `review_pharmacist_application()`** — the function `CLAUDE.md` names as the only legitimate path for a role change, and the one the live BE's `POST /pharmacist/applications/:id/review` calls. Stated plainly for handover: once `014` removes auto-approve and `013` has already removed the review function, **nobody can become a pharmacist by any route** until that path is rebuilt against 013's column names. This is an ordering constraint on item 1, not a separate defect.

8. **`build.gradle.kts:38` signs release builds with the debug key.** Pre-existing (`// TODO: Add your own signing config`), but it now matters more: the shared debug keystore from item 3 would become the release signing key. A key cannot be changed after the first Play upload, so a real release `signingConfig` must land before shipping.
