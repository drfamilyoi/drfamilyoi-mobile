-- 086 · DFOI-339/340/341 · Giá tư vấn theo từng dược sĩ, thay cho bậc kinh nghiệm của 082.
--
-- Dược sĩ đề xuất giá khi nộp hồ sơ (proposed_fee_vnd); Admin duyệt hồ sơ là đồng ý giá đó,
-- cả hai đường duyệt (trigger grant_pharmacist_on_approval và RPC review_pharmacist_application)
-- chép nó sang pharmacist_profiles.consultation_fee_vnd. Sau đó giá chỉ đổi qua
-- pharmacist_fee_change_requests được Admin duyệt.
--
-- consultation_fees() giữ nguyên kiểu trả về; tier/multiplier luôn NULL. Nhờ vậy
-- create_consultation_payment, hoá đơn và lịch sử (082/084)
-- (viết lại 02/11 theo schema live sau khi Huy gỡ phần lifecycle: không gọi private.lifecycle_active)
-- không phải sửa: thanh toán mới có tier/multiplier NULL, thanh toán cũ giữ nguyên.
--
-- CHẠY KHI: APK đọc được tier = null đã ở mọi máy thử (app cũ crash ở S31/S55). Chạy xong deploy BE.
-- Bảng bậc giá và base_fee_vnd bỏ ở 090, sau khi BE mới đã lên.
-- Kiểm: scripts/fees/test086.sql.
-- THỨ TỰ VỚI LIFECYCLE CỦA HUY: 086 chạy trước. Bản lifecycle chạy sau phải dựng trên bản 086 của
-- consultation_fees, grant_pharmacist_on_approval, review_pharmacist_application, resubmit_pharmacist_application,
-- request_fee_change và ba hàm admin_* ở §5 — create or replace của bên chạy sau ghi đè im lặng bên chạy trước.

-- ============================================================================ §1 cột + backfill
begin;

alter table public.platform_settings
  add column if not exists min_consultation_fee_vnd integer not null default 50000
    check (min_consultation_fee_vnd > 0 and min_consultation_fee_vnd % 1000 = 0);

alter table public.pharmacist_applications add column if not exists proposed_fee_vnd integer;
alter table public.pharmacist_profiles add column if not exists consultation_fee_vnd integer;

-- Giá đang tính theo bậc, làm tròn 1.000, không dưới 50.000 (chốt với Khoa 02/11).
-- Phải chạy TRƯỚC khi §3 viết lại consultation_fees.
update public.pharmacist_profiles p
   set consultation_fee_vnd = greatest(50000, (round(f.fee_vnd / 1000.0) * 1000)::integer)
  from public.consultation_fees(array(select user_id from public.pharmacist_profiles)) f
 where f.pharmacist_id = p.user_id and p.consultation_fee_vnd is null;
-- Dược sĩ không có giá (tạm ngưng, bị cấm): mức tối thiểu.
update public.pharmacist_profiles set consultation_fee_vnd = 50000 where consultation_fee_vnd is null;

update public.pharmacist_applications a
   set proposed_fee_vnd = coalesce(
         (select p.consultation_fee_vnd from public.pharmacist_profiles p where p.application_id = a.id), 50000)
 where a.proposed_fee_vnd is null;

alter table public.pharmacist_profiles alter column consultation_fee_vnd set not null;
alter table public.pharmacist_applications alter column proposed_fee_vnd set not null;

alter table public.pharmacist_profiles drop constraint if exists consultation_fee_step;
alter table public.pharmacist_profiles add constraint consultation_fee_step
  check (consultation_fee_vnd > 0 and consultation_fee_vnd % 1000 = 0);
alter table public.pharmacist_applications drop constraint if exists proposed_fee_step;
alter table public.pharmacist_applications add constraint proposed_fee_step
  check (proposed_fee_vnd > 0 and proposed_fee_vnd % 1000 = 0);

-- 020 cấp SELECT theo cột: thiếu dòng này thì app không đọc được giá của chính mình.
grant select (consultation_fee_vnd) on public.pharmacist_profiles to authenticated;

commit;

-- ============================================================================ §2 mức tối thiểu
begin;

-- Mức tối thiểu đọc từ platform_settings, không viết cứng trong CHECK. Chỉ kiểm khi giá được
-- ghi hoặc đổi: Admin nâng mức tối thiểu sau này không làm hỏng các hàng cũ.
-- tg_argv[0] = tên cột giá của bảng đó.
create or replace function private.enforce_min_consultation_fee()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_new integer := (to_jsonb(new) ->> tg_argv[0])::integer;
  v_min integer;
begin
  if tg_op = 'UPDATE' and (to_jsonb(old) ->> tg_argv[0]) is not distinct from (to_jsonb(new) ->> tg_argv[0]) then
    return new;
  end if;
  select s.min_consultation_fee_vnd into v_min from public.platform_settings s where s.id;
  if v_new is null or v_new < v_min then
    raise exception 'invalid: Giá tư vấn tối thiểu là % ₫/phiên', v_min;
  end if;
  return new;
end;
$fn$;
revoke execute on function private.enforce_min_consultation_fee() from public, anon, authenticated;

drop trigger if exists applications_min_fee on public.pharmacist_applications;
create trigger applications_min_fee before insert or update of proposed_fee_vnd on public.pharmacist_applications
  for each row execute function private.enforce_min_consultation_fee('proposed_fee_vnd');
drop trigger if exists profiles_min_fee on public.pharmacist_profiles;
create trigger profiles_min_fee before insert or update of consultation_fee_vnd on public.pharmacist_profiles
  for each row execute function private.enforce_min_consultation_fee('consultation_fee_vnd');

commit;

-- ============================================================================ §3 giá đọc từ hồ sơ
begin;

-- Điều kiện WHERE giữ đúng bản live ngày 02/11 (sau khi Huy gỡ lifecycle, chạy thử trên live 02/11: test086 OK).
create or replace function public.consultation_fees(p_pharmacists uuid[])
returns table (pharmacist_id uuid, tier smallint, multiplier numeric, fee_vnd integer)
language sql
stable
security definer
set search_path = ''
as $fn$
  select p.user_id, null::smallint, null::numeric, p.consultation_fee_vnd
    from public.pharmacist_profiles p
    join public.users u on u.id = p.user_id
    join public.pharmacist_applications a on a.id = p.application_id and a.user_id = p.user_id
   where p.user_id = any (p_pharmacists)
     and a.status = 'APPROVED' and not p.suspended
     and u.role = 'PHARMACIST' and u.deleted_at is null;
$fn$;

commit;

-- ============================================================================ §4 hai đường duyệt hồ sơ
begin;

-- Bản live 02/11 + consultation_fee_vnd ở cả insert lẫn on conflict.
create or replace function public.grant_pharmacist_on_approval()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $fn$
begin
  if new.status = 'APPROVED' and old.status <> 'APPROVED' then
    update public.users set role = 'PHARMACIST', updated_at = now()
      where id = new.user_id;

    insert into public.pharmacist_profiles (
      user_id, application_id, licence_number, licence_issuer,
      workplace, years_experience, specialties, consultation_fee_vnd)
    values (
      new.user_id, new.id, new.licence_number, new.licence_issuer,
      new.workplace, new.years_experience, new.specialties, new.proposed_fee_vnd)
    on conflict (user_id) do update
      set application_id = excluded.application_id,
          licence_number = excluded.licence_number,
          consultation_fee_vnd = excluded.consultation_fee_vnd;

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
$fn$;

-- Bản live 02/11 (của Dat, BE PharmacistService gọi đúng 4 tham số này) + consultation_fee_vnd.
-- Hàng hồ sơ đã được trigger ở trên tạo khi UPDATE status chạy; câu upsert dưới đây vẫn phải
-- có cột giá vì NOT NULL được kiểm trước khi xét ON CONFLICT.
create or replace function public.review_pharmacist_application(
  p_application uuid, p_admin uuid, p_approve boolean, p_notes text default null)
returns text
language plpgsql
security definer
as $fn$
declare
  v_app record;
begin
  if (select role from public.users where id = p_admin) is distinct from 'ADMIN' then
    raise exception 'not an admin';
  end if;

  select * into v_app from public.pharmacist_applications where id = p_application;
  if v_app is null then
    raise exception 'application not found';
  end if;
  if v_app.status != 'PENDING' then
    raise exception 'already reviewed';
  end if;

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
    user_id, application_id, licence_number, licence_issuer,
    workplace, years_experience, specialties, consultation_fee_vnd, created_at, updated_at
  ) values (
    v_app.user_id, p_application, v_app.licence_number, v_app.licence_issuer,
    v_app.workplace, v_app.years_experience, v_app.specialties, v_app.proposed_fee_vnd, now(), now()
  )
  on conflict (user_id) do update set
    application_id = excluded.application_id,
    licence_number = excluded.licence_number,
    licence_issuer = excluded.licence_issuer,
    workplace = excluded.workplace,
    years_experience = excluded.years_experience,
    specialties = excluded.specialties,
    consultation_fee_vnd = excluded.consultation_fee_vnd,
    updated_at = now();

  insert into public.payout_accounts (
    user_id, bank_name, account_number, account_holder_name, payment_qr_path, status, bank_bin
  ) values (
    v_app.user_id, v_app.bank_name, v_app.account_number, v_app.account_holder_name,
    v_app.payment_qr_path, 'VERIFIED', v_app.bank_bin
  );

  insert into public.wallets (pharmacist_id, balance, total_earned)
  values (v_app.user_id, 0, 0)
  on conflict (pharmacist_id) do nothing;

  return 'APPROVED';
end;
$fn$;
revoke execute on function public.review_pharmacist_application(uuid, uuid, boolean, text) from public, anon, authenticated;
grant  execute on function public.review_pharmacist_application(uuid, uuid, boolean, text) to service_role;

-- Gửi lại sau CHANGES_REQUESTED: chỉ đổi giá đề xuất (Admin thương lượng giá bằng ghi chú).
-- Sửa giấy tờ = bị từ chối rồi nộp hồ sơ mới. Trước 086 app không có đường này: người bị
-- yêu cầu bổ sung rơi về p03 và insert hỏng ở one_active_application_per_user.
create or replace function public.resubmit_pharmacist_application(p_proposed_fee integer)
returns text
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_uid uuid := auth.uid();
  v_id uuid;
begin
  if v_uid is null or exists (select 1 from public.users u where u.id = v_uid and (u.deleted_at is not null or u.banned_at is not null)) then
    raise exception 'forbidden: account restricted';
  end if;
  select a.id into v_id from public.pharmacist_applications a
   where a.user_id = v_uid and a.status = 'CHANGES_REQUESTED'
   order by a.created_at desc limit 1
   for update;
  if v_id is null then
    raise exception 'not found: Không có hồ sơ nào đang chờ bổ sung';
  end if;
  update public.pharmacist_applications
     set proposed_fee_vnd = p_proposed_fee, status = 'PENDING',
         rejection_reason = null, reviewed_by = null, reviewed_at = null
   where id = v_id;   -- applications_min_fee kiểm mức tối thiểu
  return 'PENDING';
end;
$fn$;
revoke execute on function public.resubmit_pharmacist_application(integer) from public, anon;
grant execute on function public.resubmit_pharmacist_application(integer) to authenticated;

commit;

-- ============================================================================ §5 đề nghị đổi giá
begin;

create table if not exists public.pharmacist_fee_change_requests (
  id uuid primary key default gen_random_uuid(),
  pharmacist_id uuid not null references public.users (id),
  current_fee_vnd integer not null,
  requested_fee_vnd integer not null check (requested_fee_vnd > 0 and requested_fee_vnd % 1000 = 0),
  reason text not null check (char_length(btrim(reason)) between 20 and 500),
  status text not null default 'PENDING' check (status in ('PENDING', 'APPROVED', 'REJECTED')),
  admin_reason text check (admin_reason is null or char_length(btrim(admin_reason)) between 10 and 500),
  reviewed_by uuid references public.users (id),
  reviewed_at timestamptz,
  created_at timestamptz not null default now()
);
create unique index if not exists one_pending_fee_change
  on public.pharmacist_fee_change_requests (pharmacist_id) where status = 'PENDING';
create index if not exists fee_change_by_status
  on public.pharmacist_fee_change_requests (status, created_at desc);
create index if not exists fee_change_by_pharmacist
  on public.pharmacist_fee_change_requests (pharmacist_id, created_at desc);

-- Dược sĩ đọc hàng của mình; mọi ghi đi qua hàm (security definer). Hàng giữ lại làm lịch sử giá.
alter table public.pharmacist_fee_change_requests enable row level security;
revoke all on public.pharmacist_fee_change_requests from anon, authenticated;
grant select on public.pharmacist_fee_change_requests to authenticated;
drop policy if exists "fee change own read" on public.pharmacist_fee_change_requests;
create policy "fee change own read" on public.pharmacist_fee_change_requests
  for select to authenticated using (pharmacist_id = (select auth.uid()));

create or replace function public.request_fee_change(p_requested integer, p_reason text)
returns public.pharmacist_fee_change_requests
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_uid uuid := auth.uid();
  v_current integer;
  v_min integer;
  v_row public.pharmacist_fee_change_requests;
begin
  if v_uid is null or exists (select 1 from public.users u where u.id = v_uid and (u.deleted_at is not null or u.banned_at is not null)) then
    raise exception 'forbidden: account restricted';
  end if;
  select p.consultation_fee_vnd into v_current
    from public.pharmacist_profiles p join public.users u on u.id = p.user_id
   where p.user_id = v_uid and u.role = 'PHARMACIST' and not p.suspended;
  if v_current is null then
    raise exception 'forbidden: Chỉ dược sĩ đã duyệt, không bị tạm ngưng mới đề nghị đổi giá được';
  end if;
  select s.min_consultation_fee_vnd into v_min from public.platform_settings s where s.id;
  if p_requested is null or p_requested < v_min or p_requested % 1000 <> 0 then
    raise exception 'invalid: Giá mới phải từ % ₫ và chia hết cho 1.000 ₫', v_min;
  end if;
  if p_requested = v_current then
    raise exception 'invalid: Giá mới trùng giá hiện tại';
  end if;
  if char_length(btrim(coalesce(p_reason, ''))) not between 20 and 500 then
    raise exception 'invalid: Lý do cần từ 20 đến 500 ký tự';
  end if;
  begin
    insert into public.pharmacist_fee_change_requests (pharmacist_id, current_fee_vnd, requested_fee_vnd, reason)
    values (v_uid, v_current, p_requested, btrim(p_reason))
    returning * into v_row;
  exception when unique_violation then
    raise exception 'conflict: Bạn đã có một đề nghị đang chờ duyệt';
  end;
  return v_row;
end;
$fn$;
revoke execute on function public.request_fee_change(integer, text) from public, anon;
grant execute on function public.request_fee_change(integer, text) to authenticated;

-- Danh sách cho Admin, kèm bối cảnh: thâm niên trên nền tảng, số phiên xong, đánh giá, lần đổi giá gần nhất.
create or replace function public.admin_fee_change_requests(p_admin uuid, p_status text, p_limit integer, p_offset integer)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $fn$
begin
  perform private.require_admin(p_admin);
  if p_status is not null and p_status not in ('PENDING', 'APPROVED', 'REJECTED') then
    raise exception 'invalid: status';
  end if;
  return jsonb_build_object(
    'total', (select count(*) from public.pharmacist_fee_change_requests r where p_status is null or r.status = p_status),
    'items', coalesce((
      select jsonb_agg(x order by x->>'createdAt' desc) from (
        select jsonb_build_object(
          'id', r.id, 'status', r.status, 'reason', r.reason, 'adminReason', r.admin_reason,
          'currentFeeVnd', r.current_fee_vnd, 'requestedFeeVnd', r.requested_fee_vnd,
          'changePercent', round((r.requested_fee_vnd - r.current_fee_vnd) * 100.0 / r.current_fee_vnd, 1),
          'createdAt', r.created_at, 'reviewedAt', r.reviewed_at,
          'pharmacist', jsonb_build_object('id', u.id, 'fullName', u.full_name, 'avatarUrl', u.avatar_url,
            'ratingAvg', u.rating_avg, 'ratingCount', u.rating_count,
            'daysOnPlatform', (current_date - p.created_at::date),
            'completedSessions', (select count(*) from public.consultation_sessions s
                                   where s.pharmacist_id = u.id and s.status = 'COMPLETED'),
            'lastFeeChangeAt', (select max(h.reviewed_at) from public.pharmacist_fee_change_requests h
                                 where h.pharmacist_id = u.id and h.status = 'APPROVED'))) x
          from public.pharmacist_fee_change_requests r
          join public.users u on u.id = r.pharmacist_id
          join public.pharmacist_profiles p on p.user_id = r.pharmacist_id
         where p_status is null or r.status = p_status
         order by r.created_at desc
         limit greatest(1, least(coalesce(p_limit, 20), 100)) offset greatest(coalesce(p_offset, 0), 0)) q), '[]'::jsonb));
end;
$fn$;

-- Duyệt / từ chối trong một giao dịch. Khoá hàng: hai Admin cùng bấm thì người sau nhận conflict.
create or replace function public.admin_review_fee_change(p_admin uuid, p_request uuid, p_approve boolean, p_reason text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_req public.pharmacist_fee_change_requests;
begin
  perform private.require_admin(p_admin);
  select * into v_req from public.pharmacist_fee_change_requests where id = p_request for update;
  if not found then raise exception 'not found: fee change request'; end if;
  if v_req.status <> 'PENDING' then raise exception 'conflict: Đề nghị đã được xử lý'; end if;
  if p_approve then
    update public.pharmacist_profiles set consultation_fee_vnd = v_req.requested_fee_vnd, updated_at = now()
     where user_id = v_req.pharmacist_id;
    update public.pharmacist_fee_change_requests
       set status = 'APPROVED', reviewed_by = p_admin, reviewed_at = now()
     where id = p_request returning * into v_req;
  else
    if char_length(btrim(coalesce(p_reason, ''))) not between 10 and 500 then
      raise exception 'invalid: Lý do từ chối cần từ 10 đến 500 ký tự';
    end if;
    update public.pharmacist_fee_change_requests
       set status = 'REJECTED', admin_reason = btrim(p_reason), reviewed_by = p_admin, reviewed_at = now()
     where id = p_request returning * into v_req;
  end if;
  return jsonb_build_object('id', v_req.id, 'pharmacistId', v_req.pharmacist_id, 'status', v_req.status,
    'currentFeeVnd', v_req.current_fee_vnd, 'requestedFeeVnd', v_req.requested_fee_vnd,
    'adminReason', v_req.admin_reason, 'reviewedAt', v_req.reviewed_at);
end;
$fn$;

-- Trang cài đặt giá chỉ còn hoa hồng và mức tối thiểu (bậc giá bỏ ở 090).
create or replace function public.admin_update_platform_pricing(p_admin uuid, p_commission_rate numeric, p_min_fee_vnd integer)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  perform private.require_admin(p_admin);
  if p_commission_rate is null or p_commission_rate not between 0 and 1 then
    raise exception 'invalid: commission rate';
  end if;
  if p_min_fee_vnd is null or p_min_fee_vnd <= 0 or p_min_fee_vnd % 1000 <> 0 then
    raise exception 'invalid: minimum fee';
  end if;
  update public.platform_settings
     set commission_rate = p_commission_rate, min_consultation_fee_vnd = p_min_fee_vnd,
         updated_by = p_admin, updated_at = now()
   where id;
  return (select jsonb_build_object('commissionRate', s.commission_rate, 'minConsultationFeeVnd', s.min_consultation_fee_vnd,
                                    'updatedAt', s.updated_at, 'updatedBy', s.updated_by)
            from public.platform_settings s where s.id);
end;
$fn$;

revoke execute on function public.admin_fee_change_requests(uuid, text, integer, integer) from public, anon, authenticated;
revoke execute on function public.admin_review_fee_change(uuid, uuid, boolean, text) from public, anon, authenticated;
revoke execute on function public.admin_update_platform_pricing(uuid, numeric, integer) from public, anon, authenticated;
grant execute on function public.admin_fee_change_requests(uuid, text, integer, integer) to service_role;
grant execute on function public.admin_review_fee_change(uuid, uuid, boolean, text) to service_role;
grant execute on function public.admin_update_platform_pricing(uuid, numeric, integer) to service_role;

commit;

-- Kiểm nhanh (ngoài test086):
-- select user_id, consultation_fee_vnd from public.pharmacist_profiles order by 2;   -- 50/50/50/50/60/60 nghìn
-- select * from public.consultation_fees(array(select user_id from public.pharmacist_profiles));  -- tier, multiplier NULL
-- select policyname, cmd from pg_policies where tablename = 'pharmacist_fee_change_requests';      -- 1 dòng SELECT
