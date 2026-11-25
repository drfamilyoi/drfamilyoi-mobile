-- 136 · Đơn thuốc (DFOI-455 bảng + luật, DFOI-463 hàng đợi, DFOI-458 thanh toán, DFOI-459 phía máy chủ). Khoa, 24/11/2026.
-- Từng mang số 133 (chạy trên live 24/11 TRƯỚC 131–134 của Huy). Đổi số khi merge dev vì trùng
-- 133_quoted_consultation_routing. 134 của Huy đã `create or replace public.confirm_payment` đè lên bộ chia — chạy
-- lại file này là sửa (khối bộ chia tự nhận ra và chuyển thân hiện tại sang private.confirm_payment_core).
--
-- Một dược sĩ = một nhà thuốc (DFOI-441), nên đơn trỏ tới pharmacist_id. Mọi chuyển trạng thái là hàm service_role
-- (BE /api/v1/orders), trả JSON đơn + "pushes" [{tokens, title, body, type, orderId}] để BE gửi rồi bỏ đi.
--   PENDING → ACCEPTED → AWAITING_PAYMENT → SHIPPING → DELIVERED;  CANNOT_FULFIL (từ chối / hết hàng đợi); CANCELLED.
-- Hàng đợi: dược sĩ tư vấn gần nhất (đang trực) trước, rồi dược sĩ đang trực theo rating_avg; không nhận trong
-- platform_settings.order_accept_minutes (5) phút thì tự chuyển (cron orders-routing → claim_order_timeouts). Nhà thuốc
-- đã từ chối / quá giờ không bao giờ quay lại hàng đợi của đơn đó (order_pharmacy_history unique).
-- Mỗi lần giao cho một nhà thuốc mở một phiên chat miễn phí gắn với đơn (consultation_sessions.free + order_id, 135):
-- không video, không lượt, không tiền, và KHÔNG tính là "phiên đang mở" của bệnh nhân (trigger, unique index,
-- plan_call_create, quoted_plan_call_create của Huy; free_consult_create đã bỏ qua ở 135).
-- Thanh toán: payments.purpose = 'ORDER'. public.confirm_payment thành bộ chia: ORDER → private.confirm_order_payment,
-- còn lại → private.confirm_payment_core (thân cũ, chuyển nguyên). Trả xong: SHIPPING + order_payouts (5%
-- order_commission_rate, 95% "chuyển" ngay vào TK VERIFIED của dược sĩ — giả lập), không vào bảng lương tháng.
-- Đã nhận hàng: thuốc vào medication_plans của người được mua hộ (hoặc người mua), chưa có giờ uống.
--
-- Chạy sau 135. Chạy TRƯỚC khi deploy BE có /api/v1/orders. App cũ không bị ảnh hưởng. Cron orders-routing tự đặt
-- (chép lệnh của bookings-due); trước khi BE lên nó gọi vào 404 mỗi phút, vô hại.
-- **Sau 136, đừng `create or replace function public.confirm_payment`** — sửa private.confirm_payment_core. Lỡ làm rồi
-- thì chạy lại 136.
-- Chạy lại được. Kiểm: scripts/payments/test136.mjs

-- ============================================================== cài đặt
alter table public.platform_settings
  add column if not exists order_accept_minutes integer not null default 5,
  add column if not exists order_commission_rate numeric(5,4) not null default 0.05;
alter table public.platform_settings drop constraint if exists platform_settings_order_rules;
alter table public.platform_settings add constraint platform_settings_order_rules
  check (order_accept_minutes between 1 and 60 and order_commission_rate between 0 and 1);

-- ============================================================== bảng
create table if not exists public.orders (
  id               uuid primary key default gen_random_uuid(),
  code             bigint generated always as identity unique,
  user_id          uuid not null references public.users(id) on delete cascade,
  for_member_id    uuid references public.users(id) on delete set null,
  pharmacist_id    uuid references public.users(id) on delete set null,
  session_id       uuid references public.consultation_sessions(id) on delete set null,
  status           text not null default 'PENDING' check (status in
                     ('PENDING','ACCEPTED','AWAITING_PAYMENT','SHIPPING','DELIVERED','CANNOT_FULFIL','CANCELLED')),
  delivery_method  text not null check (delivery_method in ('DELIVERY','PICKUP')),
  delivery_address text check (char_length(delivery_address) <= 500),
  delivery_fee_vnd integer not null default 0 check (delivery_fee_vnd between 0 and 1000000),
  subtotal_vnd     integer check (subtotal_vnd >= 0),
  total_vnd        integer check (total_vnd >= 0),
  note             text check (char_length(note) <= 1000),
  cancel_reason    text check (char_length(cancel_reason) <= 500),
  cancelled_by     uuid references public.users(id) on delete set null,
  routed_at        timestamptz,
  priced_at        timestamptz,
  paid_at          timestamptz,
  delivered_at     timestamptz,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  constraint orders_address check (delivery_method = 'PICKUP' or delivery_address is not null)
);
create index if not exists orders_user on public.orders (user_id, created_at desc);
create index if not exists orders_pharmacist on public.orders (pharmacist_id, status);
create index if not exists orders_routing on public.orders (routed_at) where status = 'PENDING';

create table if not exists public.order_items (
  id                 uuid primary key default gen_random_uuid(),
  order_id           uuid not null references public.orders(id) on delete cascade,
  commercial_drug_id uuid not null references public.commercial_drugs(id),
  drug_name          text not null,
  quantity           integer not null check (quantity between 1 and 1000),
  unit_price_vnd     integer check (unit_price_vnd between 1 and 100000000),
  available          boolean not null default true,
  unique (order_id, commercial_drug_id)
);

create table if not exists public.order_pharmacy_history (
  id            uuid primary key default gen_random_uuid(),
  order_id      uuid not null references public.orders(id) on delete cascade,
  pharmacist_id uuid not null references public.users(id) on delete cascade,
  session_id    uuid references public.consultation_sessions(id) on delete set null,
  routed_at     timestamptz not null default now(),
  closed_at     timestamptz,
  outcome       text check (outcome in ('ACCEPTED','REFUSED','TIMEOUT','TRANSFERRED','CANCELLED','DELIVERED')),
  reason        text check (char_length(reason) <= 500),
  unique (order_id, pharmacist_id)
);

alter table public.consultation_sessions drop constraint if exists consultation_sessions_order_fk;
alter table public.consultation_sessions add constraint consultation_sessions_order_fk
  foreign key (order_id) references public.orders(id) on delete set null;
alter table public.reports add column if not exists order_id uuid references public.orders(id) on delete set null;

-- ============================================================== đọc (RLS); ghi chỉ qua hàm
create or replace function private.order_visible(p_order uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.orders o
                  where o.id = p_order
                    and (o.user_id = auth.uid() or o.pharmacist_id = auth.uid()
                         or exists (select 1 from public.order_pharmacy_history h
                                     where h.order_id = o.id and h.pharmacist_id = auth.uid())));
$$;
revoke all on function private.order_visible(uuid) from public, anon;
grant execute on function private.order_visible(uuid) to authenticated;

alter table public.orders enable row level security;
alter table public.order_items enable row level security;
alter table public.order_pharmacy_history enable row level security;
revoke all on public.orders, public.order_items, public.order_pharmacy_history from public, anon, authenticated;
grant select on public.orders, public.order_items, public.order_pharmacy_history to authenticated;
drop policy if exists orders_read on public.orders;
create policy orders_read on public.orders for select to authenticated using (private.order_visible(id));
drop policy if exists order_items_read on public.order_items;
create policy order_items_read on public.order_items for select to authenticated using (private.order_visible(order_id));
drop policy if exists order_history_read on public.order_pharmacy_history;
create policy order_history_read on public.order_pharmacy_history for select to authenticated
  using (private.order_visible(order_id));

-- ============================================================== chat của đơn không chặn tư vấn
drop index if exists public.consultation_sessions_one_active_patient;
create unique index if not exists consultation_sessions_one_active_patient on public.consultation_sessions (patient_id)
  where status = 'ACTIVE' and order_id is null;

create or replace function private.one_active_session()
returns trigger language plpgsql security definer set search_path = '' as $function$
begin
  if new.status <> 'ACTIVE' or new.order_id is not null or (tg_op = 'UPDATE' and old.status = 'ACTIVE') then -- 136
    return new;
  end if;
  -- Khoá theo bệnh nhân tới hết giao dịch: hai lần nhận / vào phiên cùng lúc của cùng một bệnh nhân chạy lần lượt,
  -- lần sau thấy phiên của lần trước. Dược sĩ không bị giới hạn số phiên.
  if new.patient_id is not null then
    perform pg_advisory_xact_lock(hashtextextended('active-session:' || new.patient_id::text, 0));
    if exists (select 1 from public.consultation_sessions s
                where s.patient_id = new.patient_id and s.status = 'ACTIVE' and s.id <> new.id
                  and s.order_id is null) then -- 136
      raise exception 'conflict: patient already in another session';
    end if;
  end if;
  return new;
end;
$function$;

-- plan_call_create: thân 112, chỉ thêm "and order_id is null" ở kiểm tra phiên đang mở.
create or replace function public.plan_call_create(p_actor uuid, p_pharmacist uuid default null,
                                                   p_topic text default null, p_note text default null,
                                                   p_attachments uuid[] default null)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_now   timestamptz := now();
  r       public.plan_call_requests%rowtype;
  v_src   jsonb;
  v_topic text := nullif(btrim(coalesce(p_topic, '')), '');
  v_note  text := nullif(btrim(coalesce(p_note, '')), '');
  v_ids   uuid[] := array(select distinct x from unnest(coalesce(p_attachments, '{}')) x where x is not null);
  v_ok    integer;
begin
  if p_actor is null then
    raise exception 'forbidden: not signed in';
  end if;
  perform 1 from public.users where id = p_actor and deleted_at is null for update;
  if not found then
    raise exception 'forbidden: not signed in';
  end if;
  if char_length(v_topic) > 200 then raise exception 'invalid: topic must be 1 to 200 characters'; end if;
  if char_length(v_note) > 2000 then raise exception 'invalid: note must be at most 2000 characters'; end if;
  if cardinality(v_ids) > 5 then raise exception 'invalid: at most 5 attachments'; end if;
  update public.plan_call_requests set status = 'EXPIRED', closed_at = expires_at, close_reason = 'TIMEOUT'
   where patient_id = p_actor and status = 'OPEN' and expires_at <= v_now;
  select * into r from public.plan_call_requests where patient_id = p_actor and status = 'OPEN';
  if found then
    update public.plan_call_requests set expires_at = v_now + interval '60 seconds' where id = r.id returning * into r;
    return private.plan_request_dto(r, v_now) || jsonb_build_object('existing', true, 'pharmacistTokens', '[]'::jsonb);
  end if;
  if exists (select 1 from public.consultation_sessions
              where patient_id = p_actor and status = 'ACTIVE' and order_id is null) then -- 136
    raise exception 'conflict: you already have an active session';
  end if;
  if p_pharmacist is not null and (p_pharmacist = p_actor or not private.plan_pharmacist_ok(p_pharmacist, true)) then
    raise exception 'conflict: pharmacist not on duty';
  end if;
  v_src := public.consultation_call_source(p_actor);
  if v_src ->> 'source' = 'NONE' then
    raise exception 'conflict: no plan calls left';
  end if;
  if cardinality(v_ids) > 0 then
    select count(*) into v_ok from public.consultation_attachments a
     where a.id = any(v_ids) and a.owner_id = p_actor and a.message_id is null
       and (a.payment_id is null or exists (select 1 from public.payments op
                                             where op.id = a.payment_id and op.patient_id = p_actor
                                               and op.session_id is null and op.booking_id is null
                                               and op.status in ('PENDING', 'FAILED', 'CANCELLED')))
       and (a.plan_request_id is null or exists (select 1 from public.plan_call_requests o
                                                  where o.id = a.plan_request_id and o.patient_id = p_actor
                                                    and o.session_id is null and o.status <> 'OPEN'));
    if v_ok <> cardinality(v_ids) then raise exception 'invalid: unknown or already used attachment'; end if;
  end if;
  insert into public.plan_call_requests (patient_id, pharmacist_id, created_at, expires_at, topic, request_note)
  values (p_actor, p_pharmacist, v_now, v_now + interval '60 seconds', v_topic, v_note) returning * into r;
  if cardinality(v_ids) > 0 then
    update public.consultation_attachments set plan_request_id = r.id, payment_id = null where id = any(v_ids);
  end if;
  return private.plan_request_dto(r, v_now) || jsonb_build_object('existing', false,
    'source', v_src ->> 'source', 'callMinutes', v_src -> 'maxCallMinutes',
    'pharmacistTokens', coalesce((select jsonb_agg(distinct t)
        from public.pharmacist_profiles p
        cross join lateral jsonb_array_elements_text(private.user_push_tokens(p.user_id)) t
       where p.on_duty is true and p.user_id <> p_actor and private.plan_pharmacist_ok(p.user_id, true)
         and (p_pharmacist is null or p.user_id = p_pharmacist)), '[]'::jsonb));
end;
$$;

-- Khiếu nại gửi từ chat của đơn tự gắn order_id (S42 không phải đổi).
-- quoted_plan_call_create: thân Huy 133, chỉ thêm "and order_id is null" ở kiểm tra phiên đang mở.
create or replace function public.quoted_plan_call_create(
  p_actor uuid, p_pharmacist uuid, p_version bigint, p_auto_voice boolean,
  p_topic text, p_note text, p_attachments uuid[])
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_now   timestamptz := now();
  r       public.plan_call_requests%rowtype;
  v_src   jsonb;
  v_quote jsonb;
  v_free boolean;
  v_topic text := nullif(btrim(coalesce(p_topic, '')), '');
  v_note  text := nullif(btrim(coalesce(p_note, '')), '');
  v_ids   uuid[] := array(select distinct x from unnest(coalesce(p_attachments, '{}')) x where x is not null);
  v_ok    integer;
begin
  if p_actor is null then
    raise exception 'forbidden: not signed in';
  end if;
  perform 1 from public.users where id = p_actor and deleted_at is null
    and role in ('PATIENT','USER','HOST','MEMBER') for no key update;
  if not found then
    raise exception 'forbidden: not signed in';
  end if;
  if char_length(v_topic) > 200 then raise exception 'invalid: topic must be 1 to 200 characters'; end if;
  if char_length(v_note) > 2000 then raise exception 'invalid: note must be at most 2000 characters'; end if;
  if cardinality(v_ids) > 5 then raise exception 'invalid: at most 5 attachments'; end if;
  update public.plan_call_requests set status = 'EXPIRED', closed_at = expires_at, close_reason = 'TIMEOUT'
   where patient_id = p_actor and status = 'OPEN' and expires_at <= v_now;
  select * into r from public.plan_call_requests where patient_id = p_actor and status = 'OPEN';
  if found then
    if r.pharmacist_id is distinct from p_pharmacist or r.auto_voice <> coalesce(p_auto_voice, false) then
      raise exception 'conflict: you already have a consultation request';
    end if;
    update public.plan_call_requests set expires_at = v_now + interval '60 seconds' where id = r.id returning * into r;
    return private.plan_request_dto(r, v_now) || jsonb_build_object('existing', true, 'pharmacistTokens', '[]'::jsonb);
  end if;
  if exists (select 1 from public.consultation_sessions where patient_id = p_actor and status = 'ACTIVE'
               and order_id is null) then -- 136
    raise exception 'conflict: you already have an active session';
  end if;
  v_quote := private.check_consultation_quote(p_actor, p_pharmacist, p_version, true);
  if v_quote ->> 'code' = '4204' then raise exception 'conflict: consultation price changed'; end if;
  if v_quote ->> 'code' <> '0' then raise exception 'conflict: pharmacist not on duty'; end if;
  v_free := (v_quote #>> '{data,free}')::boolean;
  if not v_free then
    v_src := public.consultation_call_source(p_actor);
    if v_src ->> 'source' is distinct from 'GROUP_QUOTA' then raise exception 'conflict: no plan calls left'; end if;
  end if;
  if cardinality(v_ids) > 0 then
    select count(*) into v_ok from public.consultation_attachments a
     where a.id = any(v_ids) and a.owner_id = p_actor and a.message_id is null
       and (a.payment_id is null or exists (select 1 from public.payments op
                                             where op.id = a.payment_id and op.patient_id = p_actor
                                               and op.session_id is null and op.booking_id is null
                                               and op.status in ('PENDING', 'FAILED', 'CANCELLED')))
       and (a.plan_request_id is null or exists (select 1 from public.plan_call_requests o
                                                  where o.id = a.plan_request_id and o.patient_id = p_actor
                                                    and o.session_id is null and o.status <> 'OPEN'));
    if v_ok <> cardinality(v_ids) then raise exception 'invalid: unknown or already used attachment'; end if;
  end if;
  insert into public.plan_call_requests (patient_id, pharmacist_id, created_at, expires_at, topic, request_note, consultation_mode, auto_voice)
  values (p_actor, p_pharmacist, v_now, v_now + interval '60 seconds', v_topic, v_note,
          case when v_free then 'FREE' else 'PLAN' end, coalesce(p_auto_voice, false)) returning * into r;
  if cardinality(v_ids) > 0 then
    update public.consultation_attachments set plan_request_id = r.id, payment_id = null where id = any(v_ids);
  end if;
  return private.plan_request_dto(r, v_now) || jsonb_build_object('existing', false,
    'source', v_src ->> 'source', 'callMinutes', v_src -> 'maxCallMinutes',
    'pharmacistTokens', coalesce((select jsonb_agg(distinct t)
        from public.pharmacist_profiles p
        cross join lateral jsonb_array_elements_text(private.user_push_tokens(p.user_id)) t
       where p.on_duty is true and p.user_id <> p_actor and private.plan_pharmacist_ok(p.user_id, true)
         and (p_pharmacist is null or p.user_id = p_pharmacist)), '[]'::jsonb));
end;
$$;

revoke all on function public.quoted_plan_call_create(uuid,uuid,bigint,boolean,text,text,uuid[]) from public, anon, authenticated;
grant execute on function public.quoted_plan_call_create(uuid,uuid,bigint,boolean,text,text,uuid[]) to service_role;

create or replace function private.consultation_video_allowed(p_session public.consultation_sessions)
returns boolean language sql stable security definer set search_path = '' as $$
  select p_session.order_id is null -- 136: chat đơn thuốc chỉ nhắn tin + gọi thoại
    and (p_session.consultation_mode is distinct from 'FREE'
    or public.active_package(p_session.patient_id) in ('FAMILY', 'GOLD')
    or (private.quota_owner(p_session.patient_id) <> p_session.patient_id
        and public.active_package(private.quota_owner(p_session.patient_id)) in ('FAMILY', 'GOLD')
        and private.quota_member_allowed(private.quota_owner(p_session.patient_id), p_session.patient_id)))
$$;
revoke all on function private.consultation_video_allowed(public.consultation_sessions) from public, anon, authenticated;

create or replace function private.report_order_from_session()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.order_id is null and new.session_id is not null then
    new.order_id := (select s.order_id from public.consultation_sessions s where s.id = new.session_id);
  end if;
  return new;
end;
$$;
drop trigger if exists reports_order_from_session on public.reports;
create trigger reports_order_from_session before insert on public.reports
  for each row execute function private.report_order_from_session();

-- ============================================================== tiện ích
create or replace function private.order_code(o public.orders)
returns text language sql immutable set search_path = '' as $$ select 'DH' || lpad(o.code::text, 6, '0') $$;

create or replace function private.vnd_text(p integer)
returns text language sql immutable set search_path = '' as $$
  select replace(to_char(coalesce(p, 0), 'FM999,999,999,990'), ',', '.') || '₫' $$;

-- Một push cho một người (không có người / không token: mảng rỗng, BE bỏ qua).
create or replace function private.order_push(p_user uuid, p_title text, p_body text, p_type text, p_order uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select case when p_user is null then '[]'::jsonb else jsonb_build_array(jsonb_build_object(
    'tokens', private.user_push_tokens(p_user), 'title', p_title, 'body', p_body, 'type', p_type, 'orderId', p_order)) end;
$$;

create or replace function private.order_dto(o public.orders)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', o.id, 'code', private.order_code(o), 'status', o.status,
    'userId', o.user_id, 'userName', (select u.full_name from public.users u where u.id = o.user_id),
    'forMemberId', o.for_member_id, 'forMemberName', (select u.full_name from public.users u where u.id = o.for_member_id),
    'pharmacistId', o.pharmacist_id, 'pharmacistName', (select u.full_name from public.users u where u.id = o.pharmacist_id),
    -- DFOI-441 (Huy): đổi sang bảng nhà thuốc khi có.
    'pharmacyName', (select p.workplace from public.pharmacist_profiles p where p.user_id = o.pharmacist_id),
    'sessionId', o.session_id, 'deliveryMethod', o.delivery_method, 'deliveryAddress', o.delivery_address,
    'deliveryFeeVnd', o.delivery_fee_vnd, 'subtotalVnd', o.subtotal_vnd, 'totalVnd', o.total_vnd, 'note', o.note,
    'cancelReason', o.cancel_reason, 'cancelledBy', o.cancelled_by,
    'createdAt', o.created_at, 'routedAt', o.routed_at, 'pricedAt', o.priced_at, 'paidAt', o.paid_at,
    'deliveredAt', o.delivered_at,
    'items', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'drugId', i.commercial_drug_id, 'name', i.drug_name,
               'quantity', i.quantity, 'unitPriceVnd', i.unit_price_vnd, 'available', i.available) order by i.drug_name, i.id)
               from public.order_items i where i.order_id = o.id), '[]'::jsonb),
    'history', coalesce((select jsonb_agg(jsonb_build_object('pharmacistId', h.pharmacist_id,
               'pharmacistName', (select u.full_name from public.users u where u.id = h.pharmacist_id),
               'routedAt', h.routed_at, 'closedAt', h.closed_at, 'outcome', h.outcome, 'reason', h.reason) order by h.routed_at)
               from public.order_pharmacy_history h where h.order_id = o.id), '[]'::jsonb));
$$;

create or replace function private.end_order_chat(p_session uuid, p_now timestamptz)
returns void language sql security definer set search_path = '' as $$
  update public.consultation_sessions set status = 'COMPLETED', ended_at = p_now
   where id = p_session and status = 'ACTIVE';
$$;

-- ============================================================== hàng đợi (DFOI-463)
-- ponytail: thứ tự cố định (tư vấn gần nhất, rồi rating_avg); câu hỏi Review 3 chốt khác thì sửa ở đây.
create or replace function private.order_next_pharmacist(p_order uuid, p_user uuid)
returns uuid language sql stable security definer set search_path = '' as $$
  select x.id from (
    (select s.pharmacist_id as id, 0 as rank, null::numeric as rating
       from public.consultation_sessions s
      where s.patient_id = p_user and s.accepted_at is not null and s.order_id is null
      order by s.accepted_at desc limit 1)
    union all
    select p.user_id, 1, u.rating_avg from public.pharmacist_profiles p join public.users u on u.id = p.user_id
     where p.on_duty is true
  ) x
  where x.id is not null and x.id <> p_user and private.plan_pharmacist_ok(x.id, true)
    and not exists (select 1 from public.order_pharmacy_history h where h.order_id = p_order and h.pharmacist_id = x.id)
  order by x.rank, x.rating desc nulls last, x.id
  limit 1;
$$;

-- Đóng nhà thuốc hiện tại (nếu còn mở) với p_outcome, giao cho nhà thuốc kế tiếp; hết hàng đợi → CANNOT_FULFIL.
-- Trả về dược sĩ mới (null = hết hàng đợi). Người gọi đã khoá hàng đơn.
create or replace function private.order_route_next(p_order uuid, p_outcome text, p_reason text, p_now timestamptz)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  o         public.orders%rowtype;
  v_next    uuid;
  v_session uuid;
begin
  select * into o from public.orders where id = p_order for update;
  if o.pharmacist_id is not null then
    update public.order_pharmacy_history set closed_at = p_now, outcome = coalesce(p_outcome, 'TRANSFERRED'),
           reason = coalesce(p_reason, reason)
     where order_id = o.id and pharmacist_id = o.pharmacist_id and closed_at is null;
    perform private.end_order_chat(o.session_id, p_now);
  end if;
  v_next := private.order_next_pharmacist(o.id, o.user_id);
  if v_next is null then
    update public.orders set status = 'CANNOT_FULFIL', pharmacist_id = null, session_id = null, routed_at = null,
           cancel_reason = 'NO_PHARMACY', updated_at = p_now where id = o.id;
    return null;
  end if;
  insert into public.consultation_sessions (patient_id, pharmacist_id, status, created_at, accepted_at, topic, free, order_id)
  values (o.user_id, v_next, 'ACTIVE', p_now, p_now, 'Đơn thuốc ' || private.order_code(o), true, o.id)
  returning id into v_session;
  insert into public.order_pharmacy_history (order_id, pharmacist_id, session_id, routed_at)
  values (o.id, v_next, v_session, p_now);
  update public.orders set status = 'PENDING', pharmacist_id = v_next, session_id = v_session, routed_at = p_now,
         cancel_reason = null, updated_at = p_now where id = o.id;
  return v_next;
end;
$$;

create or replace function private.order_new_push(o public.orders)
returns jsonb language sql stable security definer set search_path = '' as $$
  select private.order_push(o.pharmacist_id, 'Đơn thuốc mới',
    'Đơn ' || private.order_code(o) || ' đang chờ bạn nhận trong '
      || (select coalesce(s.order_accept_minutes, 5) from public.platform_settings s) || ' phút.',
    'ORDER_NEW', o.id);
$$;

-- ============================================================== người dùng
create or replace function public.order_create(p_actor uuid, p_args jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_now     timestamptz := now();
  o         public.orders%rowtype;
  v_member  uuid;
  v_method  text := upper(coalesce(p_args ->> 'deliveryMethod', ''));
  v_address text := nullif(btrim(coalesce(p_args ->> 'deliveryAddress', '')), '');
  v_note    text := nullif(btrim(coalesce(p_args ->> 'note', '')), '');
  v_items   jsonb := coalesce(p_args -> 'items', '[]'::jsonb);
  v_n       integer;
begin
  if p_actor is null then raise exception 'forbidden: not signed in'; end if;
  perform 1 from public.users where id = p_actor and deleted_at is null for update;
  if not found then raise exception 'forbidden: not signed in'; end if;
  begin
    v_member := nullif(p_args ->> 'forMemberId', '')::uuid;
  exception when invalid_text_representation then
    raise exception 'invalid: forMemberId';
  end;
  if v_member = p_actor then v_member := null; end if;
  if v_member is not null and not exists (select 1 from public.family_relationships r
                                           where r.caregiver_id = p_actor and r.patient_id = v_member) then
    raise exception 'forbidden: not your family member';
  end if;
  if v_method not in ('DELIVERY', 'PICKUP') then raise exception 'invalid: deliveryMethod must be DELIVERY or PICKUP'; end if;
  if v_method = 'DELIVERY' then
    v_address := coalesce(v_address, nullif(btrim((select u.address from public.users u where u.id = p_actor)), ''));
    if v_address is null then raise exception 'invalid: delivery address required'; end if;
    if char_length(v_address) > 500 then raise exception 'invalid: address at most 500 characters'; end if;
  else
    v_address := null;
  end if;
  if char_length(v_note) > 1000 then raise exception 'invalid: note at most 1000 characters'; end if;
  if jsonb_typeof(v_items) <> 'array' or jsonb_array_length(v_items) not between 1 and 30 then
    raise exception 'invalid: 1 to 30 items';
  end if;
  insert into public.orders (user_id, for_member_id, delivery_method, delivery_address, note, created_at, updated_at)
  values (p_actor, v_member, v_method, v_address, v_note, v_now, v_now) returning * into o;
  begin
    insert into public.order_items (order_id, commercial_drug_id, drug_name, quantity)
    select o.id, d.id, d.ten_thuoc, (i ->> 'quantity')::integer
      from jsonb_array_elements(v_items) i
      join public.commercial_drugs d on d.id = (i ->> 'drugId')::uuid and coalesce(d.is_active, true);
    get diagnostics v_n = row_count;
  exception when invalid_text_representation or check_violation or unique_violation or not_null_violation
                 or numeric_value_out_of_range then
    raise exception 'invalid: items must be distinct drugs with quantity 1 to 1000';
  end;
  if v_n <> jsonb_array_length(v_items) then raise exception 'invalid: unknown drug'; end if;
  perform private.order_route_next(o.id, null, null, v_now);
  select * into o from public.orders where id = o.id;
  return private.order_dto(o) || jsonb_build_object('pushes', private.order_new_push(o));
end;
$$;

create or replace function public.order_list(p_actor uuid, p_role text, p_status text default null)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('items', coalesce(jsonb_agg(private.order_dto(o) order by o.created_at desc, o.id), '[]'::jsonb))
    from (select * from public.orders o
           where (p_status is null or o.status = p_status)
             and case upper(coalesce(p_role, 'USER'))
                   when 'PHARMACIST' then o.pharmacist_id = p_actor
                     or exists (select 1 from public.order_pharmacy_history h where h.order_id = o.id and h.pharmacist_id = p_actor)
                   else o.user_id = p_actor end
           order by o.created_at desc limit 100) o;
$$;

create or replace function public.order_detail(p_actor uuid, p_order uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare o public.orders%rowtype;
begin
  select * into o from public.orders where id = p_order;
  if not found or not (o.user_id = p_actor or o.pharmacist_id = p_actor
                       or exists (select 1 from public.order_pharmacy_history h
                                   where h.order_id = o.id and h.pharmacist_id = p_actor)) then
    raise exception 'not found: order';
  end if;
  return private.order_dto(o);
end;
$$;

-- Bệnh nhân huỷ trước khi trả (459 AC1); dược sĩ đang giữ đơn huỷ trước khi trả, phải có lý do (457 AC3/AC4).
create or replace function public.order_cancel(p_actor uuid, p_order uuid, p_reason text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  o        public.orders%rowtype;
  v_now    timestamptz := now();
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_push   jsonb;
begin
  select * into o from public.orders where id = p_order for update;
  if not found then raise exception 'not found: order'; end if;
  if p_actor is distinct from o.user_id and p_actor is distinct from o.pharmacist_id then
    raise exception 'forbidden: not your order';
  end if;
  if o.status not in ('PENDING', 'ACCEPTED', 'CANNOT_FULFIL', 'AWAITING_PAYMENT') then
    raise exception 'conflict: a paid order cannot be cancelled';
  end if;
  if p_actor = o.pharmacist_id and p_actor <> o.user_id and v_reason is null then
    raise exception 'invalid: reason required';
  end if;
  if char_length(v_reason) > 500 then raise exception 'invalid: reason at most 500 characters'; end if;
  update public.order_pharmacy_history set closed_at = v_now, outcome = 'CANCELLED', reason = coalesce(v_reason, reason)
   where order_id = o.id and closed_at is null;
  perform private.end_order_chat(o.session_id, v_now);
  update public.payments set status = 'CANCELLED', failure_reason = 'order cancelled', updated_at = v_now
   where order_id = o.id and status = 'PENDING';
  update public.orders set status = 'CANCELLED', cancel_reason = v_reason, cancelled_by = p_actor, routed_at = null,
         updated_at = v_now where id = o.id returning * into o;
  v_push := case when p_actor = o.user_id
    then private.order_push(o.pharmacist_id, 'Khách đã huỷ đơn', 'Đơn ' || private.order_code(o) || ' đã bị khách huỷ.',
                            'ORDER_CANCELLED', o.id)
    else private.order_push(o.user_id, 'Đơn bị hủy', 'Nhà thuốc đã huỷ đơn ' || private.order_code(o) || ': ' || v_reason,
                            'ORDER_CANCELLED', o.id) end;
  return private.order_dto(o) || jsonb_build_object('pushes', v_push);
end;
$$;

-- CANNOT_FULFIL (nhà thuốc từ chối, hoặc hết hàng đợi) → thử nhà thuốc kế tiếp.
create or replace function public.order_transfer(p_actor uuid, p_order uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  o     public.orders%rowtype;
  v_now timestamptz := now();
begin
  select * into o from public.orders where id = p_order for update;
  if not found or o.user_id is distinct from p_actor then raise exception 'not found: order'; end if;
  if o.status <> 'CANNOT_FULFIL' then raise exception 'conflict: order is %', o.status; end if;
  perform private.order_route_next(o.id, 'TRANSFERRED', null, v_now);
  select * into o from public.orders where id = o.id;
  return private.order_dto(o) || jsonb_build_object('pushes', private.order_new_push(o));
end;
$$;

-- "Đã nhận hàng" (459 AC2): DELIVERED, thuốc vào danh sách của người được mua hộ — chưa có giờ uống.
create or replace function public.order_received(p_actor uuid, p_order uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  o       public.orders%rowtype;
  v_now   timestamptz := now();
  v_today date := (now() at time zone 'Asia/Ho_Chi_Minh')::date;
  v_n     integer;
begin
  select * into o from public.orders where id = p_order for update;
  if not found or o.user_id is distinct from p_actor then raise exception 'not found: order'; end if;
  if o.status <> 'SHIPPING' then raise exception 'conflict: order is %', o.status; end if;
  update public.order_pharmacy_history set closed_at = v_now, outcome = 'DELIVERED'
   where order_id = o.id and pharmacist_id = o.pharmacist_id and closed_at is null;
  perform private.end_order_chat(o.session_id, v_now);
  update public.orders set status = 'DELIVERED', delivered_at = v_now, updated_at = v_now where id = o.id returning * into o;
  insert into public.medication_plans (patient_id, commercial_drug_id, custom_medicine_name, dosage, instructions,
                                       stock_quantity, start_date, end_date, status, schedule_mode)
  select coalesce(o.for_member_id, o.user_id), i.commercial_drug_id, i.drug_name, '1',
         'Thêm tự động từ đơn ' || private.order_code(o) || '. Mở thuốc để đặt giờ uống.',
         i.quantity, v_today, date '9999-12-31', 'ACTIVE', 'CUSTOM'
    from public.order_items i where i.order_id = o.id and i.available;
  get diagnostics v_n = row_count;
  return private.order_dto(o) || jsonb_build_object('addedPlans', v_n,
    'pushes', private.order_push(o.pharmacist_id, 'Khách đã nhận hàng',
                                 'Đơn ' || private.order_code(o) || ' đã giao xong.', 'ORDER_DELIVERED', o.id));
end;
$$;

-- ============================================================== dược sĩ (phía máy chủ của DFOI-457)
create or replace function private.order_for_pharmacist(p_actor uuid, p_order uuid)
returns public.orders language plpgsql security definer set search_path = '' as $$
declare o public.orders%rowtype;
begin
  if not private.plan_pharmacist_ok(p_actor, false) then
    raise exception 'forbidden: approved non-suspended pharmacist required';
  end if;
  select * into o from public.orders where id = p_order for update;
  if not found then raise exception 'not found: order'; end if;
  if o.pharmacist_id is distinct from p_actor then raise exception 'forbidden: not your order'; end if;
  return o;
end;
$$;

create or replace function public.order_accept(p_actor uuid, p_order uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  o     public.orders%rowtype := private.order_for_pharmacist(p_actor, p_order);
  v_now timestamptz := now();
begin
  if o.status <> 'PENDING' then raise exception 'conflict: order is %', o.status; end if;
  update public.order_pharmacy_history set outcome = 'ACCEPTED'
   where order_id = o.id and pharmacist_id = p_actor and closed_at is null;
  update public.orders set status = 'ACCEPTED', routed_at = null, updated_at = v_now where id = o.id returning * into o;
  return private.order_dto(o) || jsonb_build_object('pushes', private.order_push(o.user_id, 'Nhà thuốc đã nhận đơn',
    'Đơn ' || private.order_code(o) || ' đang được soạn.', 'ORDER_ACCEPTED', o.id));
end;
$$;

-- Từ chối rõ ràng (A4): bệnh nhân chọn chuyển nhà thuốc khác hoặc huỷ. Chat vẫn mở để bàn thuốc thay thế (464).
create or replace function public.order_refuse(p_actor uuid, p_order uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  o        public.orders%rowtype := private.order_for_pharmacist(p_actor, p_order);
  v_now    timestamptz := now();
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
begin
  if o.status not in ('PENDING', 'ACCEPTED') then raise exception 'conflict: order is %', o.status; end if;
  if v_reason is null then raise exception 'invalid: reason required'; end if;
  if char_length(v_reason) > 500 then raise exception 'invalid: reason at most 500 characters'; end if;
  update public.order_pharmacy_history set closed_at = v_now, outcome = 'REFUSED', reason = v_reason
   where order_id = o.id and pharmacist_id = p_actor and closed_at is null;
  update public.orders set status = 'CANNOT_FULFIL', cancel_reason = v_reason, routed_at = null, updated_at = v_now
   where id = o.id returning * into o;
  return private.order_dto(o) || jsonb_build_object('pushes', private.order_push(o.user_id, 'Nhà thuốc không xử lý được đơn',
    v_reason || '. Bạn có thể chuyển đơn ' || private.order_code(o) || ' cho nhà thuốc khác hoặc huỷ.',
    'ORDER_CANNOT_FULFIL', o.id));
end;
$$;

-- "Lên đơn" (p60): mỗi dòng một quyết định — có bán (kèm đơn giá) hay không; phí giao chỉ khi DELIVERY.
-- p_args = {items: [{id, unitPriceVnd?, available?}], deliveryFeeVnd?}
create or replace function public.order_price(p_actor uuid, p_order uuid, p_args jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  o     public.orders%rowtype := private.order_for_pharmacist(p_actor, p_order);
  v_now timestamptz := now();
  v_fee integer;
  v_n   integer;
  v_sub integer;
begin
  if o.status <> 'ACCEPTED' then raise exception 'conflict: order is %', o.status; end if;
  begin
    v_fee := coalesce((p_args ->> 'deliveryFeeVnd')::integer, 0);
    update public.order_items i
       set available = coalesce((x ->> 'available')::boolean, true),
           unit_price_vnd = case when coalesce((x ->> 'available')::boolean, true)
                                 then (x ->> 'unitPriceVnd')::integer end
      from jsonb_array_elements(coalesce(p_args -> 'items', '[]'::jsonb)) x
     where i.order_id = o.id and i.id = (x ->> 'id')::uuid;
    get diagnostics v_n = row_count;
  exception when invalid_text_representation or check_violation or numeric_value_out_of_range then
    raise exception 'invalid: prices must be whole đồng from 1 to 100,000,000';
  end;
  if v_fee < 0 or v_fee > 1000000 then raise exception 'invalid: delivery fee 0 to 1,000,000'; end if;
  if o.delivery_method = 'PICKUP' and v_fee <> 0 then raise exception 'invalid: pickup has no delivery fee'; end if;
  if v_n <> (select count(*) from public.order_items where order_id = o.id) then
    raise exception 'invalid: every line needs a decision';
  end if;
  if exists (select 1 from public.order_items where order_id = o.id and available and unit_price_vnd is null) then
    raise exception 'invalid: every available line needs a price';
  end if;
  select sum(quantity * unit_price_vnd) into v_sub from public.order_items where order_id = o.id and available;
  if v_sub is null then raise exception 'invalid: at least one line must be available'; end if;
  update public.orders set subtotal_vnd = v_sub, delivery_fee_vnd = v_fee, total_vnd = v_sub + v_fee,
         status = 'AWAITING_PAYMENT', priced_at = v_now, updated_at = v_now where id = o.id returning * into o;
  return private.order_dto(o) || jsonb_build_object('pushes', private.order_push(o.user_id, 'Đơn đã có giá',
    'Đơn ' || private.order_code(o) || ' tổng ' || private.vnd_text(o.total_vnd) || '. Thanh toán để nhà thuốc giao hàng.',
    'ORDER_PRICED', o.id));
end;
$$;

-- ============================================================== cron orders-routing (mỗi phút)
create or replace function public.claim_order_timeouts(p_now timestamptz default now())
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  r        record;
  o        public.orders%rowtype;
  v_min    integer := (select coalesce(s.order_accept_minutes, 5) from public.platform_settings s);
  v_next   uuid;
  v_pushes jsonb := '[]'::jsonb;
  v_n      integer := 0;
begin
  for r in select id from public.orders
            where status = 'PENDING' and routed_at <= p_now - make_interval(mins => v_min)
            order by routed_at for update skip locked loop
    v_next := private.order_route_next(r.id, 'TIMEOUT', 'Quá ' || v_min || ' phút chưa nhận', p_now);
    select * into o from public.orders where id = r.id;
    v_pushes := v_pushes || case when v_next is not null then private.order_new_push(o)
      else private.order_push(o.user_id, 'Chưa có nhà thuốc nhận đơn',
             'Chưa có nhà thuốc nhận đơn ' || private.order_code(o) || '. Bạn có thể sửa giỏ thuốc hoặc huỷ đơn.',
             'ORDER_UNASSIGNED', o.id) end;
    v_n := v_n + 1;
  end loop;
  return jsonb_build_object('forwarded', v_n, 'pushes', v_pushes);
end;
$$;

-- ============================================================== thanh toán (DFOI-458)
alter table public.payments add column if not exists order_id uuid references public.orders(id) on delete set null;
create index if not exists payments_order on public.payments (order_id) where order_id is not null;
alter table public.payments drop constraint if exists payments_purpose_check;
alter table public.payments add constraint payments_purpose_check
  check (purpose in ('SUBSCRIPTION', 'CONSULTATION', 'ORDER')) not valid;

create table if not exists public.order_payouts (
  id                uuid primary key default gen_random_uuid(),
  order_id          uuid not null unique references public.orders(id),
  payment_id        uuid not null unique references public.payments(id),
  pharmacist_id     uuid not null references public.users(id),
  gross_vnd         integer not null check (gross_vnd > 0),
  commission_rate   numeric(5,4) not null,
  commission_vnd    integer not null check (commission_vnd >= 0),
  net_vnd           integer generated always as (gross_vnd - commission_vnd) stored,
  payout_account_id uuid references public.payout_accounts(id) on delete set null,
  bank_name         text,
  account_last4     text,
  status            text not null check (status in ('PAID', 'NO_ACCOUNT')),
  transfer_ref      text not null,
  created_at        timestamptz not null default now()
);
alter table public.order_payouts enable row level security;
revoke all on public.order_payouts from public, anon, authenticated;
grant select on public.order_payouts to authenticated;
drop policy if exists order_payouts_read_own on public.order_payouts;
create policy order_payouts_read_own on public.order_payouts for select to authenticated using (pharmacist_id = auth.uid());

-- Mở một thanh toán cho đơn đang chờ trả. Số tiền do máy chủ tính; p_charge_divisor chỉ BE truyền (PayOS chế độ thử).
create or replace function public.create_order_payment(p_actor uuid, p_order uuid, p_gateway text,
                                                       p_charge_divisor integer default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  o     public.orders%rowtype;
  v_now timestamptz := now();
  p     public.payments%rowtype;
begin
  if p_gateway is null or p_gateway not in ('VNPAY', 'MOMO', 'PAYOS') then raise exception 'invalid: gateway'; end if;
  select * into o from public.orders where id = p_order for update;
  if not found or o.user_id is distinct from p_actor then raise exception 'forbidden: not your order'; end if;
  if o.status <> 'AWAITING_PAYMENT' or coalesce(o.total_vnd, 0) <= 0 then
    raise exception 'conflict: order is %', o.status;
  end if;
  insert into public.payments (patient_id, amount, list_price_vnd, gateway, payment_method, status, purpose, order_id,
                               created_at, updated_at)
  values (p_actor, case when coalesce(p_charge_divisor, 0) > 0 then greatest(1, o.total_vnd / p_charge_divisor)
                        else o.total_vnd end,
          o.total_vnd, p_gateway, p_gateway, 'PENDING', 'ORDER', o.id, v_now, v_now)
  returning * into p;
  return jsonb_build_object('paymentId', p.id, 'reference', p.reference, 'orderCode', p.order_code,
    'amount', p.amount, 'createdAt', p.created_at);
end;
$$;

create or replace function private.confirm_order_payment(p_reference text, p_amount numeric, p_gateway_txn text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_now  timestamptz := clock_timestamp();
  v_pay  public.payments%rowtype;
  o      public.orders%rowtype;
  v_rate numeric;
  v_acct public.payout_accounts%rowtype;
begin
  select * into v_pay from public.payments where reference = p_reference for update;
  if not found then raise exception 'payment not found'; end if;
  if v_pay.status in ('PAID', 'SETTLED', 'REFUND_PENDING', 'REFUNDED') then
    return jsonb_build_object('outcome', 'ALREADY_CONFIRMED', 'purpose', 'ORDER', 'paymentId', v_pay.id,
      'orderId', v_pay.order_id);
  end if;
  if p_amount is distinct from v_pay.amount then
    raise exception 'amount mismatch: expected %, got %', v_pay.amount, p_amount;
  end if;
  update public.payments set status = 'PAID', paid_at = v_now, gateway_txn_id = p_gateway_txn, failure_reason = null,
         updated_at = v_now where id = v_pay.id;
  select * into o from public.orders where id = v_pay.order_id for update;
  if not found or o.status <> 'AWAITING_PAYMENT' or v_pay.list_price_vnd is distinct from o.total_vnd then
    -- Trả muộn (đơn đã huỷ, đã được trả ở trang khác, hoặc giá đã đổi): tiền về lại, cron payments-refunds trả.
    perform private.request_refund(v_pay.id, 'LATE_PAYMENT', null);
    return jsonb_build_object('outcome', 'CONFIRMED', 'purpose', 'ORDER', 'paymentId', v_pay.id,
      'orderId', v_pay.order_id, 'patientId', v_pay.patient_id, 'refundReason', 'LATE_PAYMENT');
  end if;
  update public.orders set status = 'SHIPPING', paid_at = v_now, updated_at = v_now where id = o.id returning * into o;
  update public.payments set status = 'CANCELLED', failure_reason = 'superseded', updated_at = v_now
   where order_id = o.id and status = 'PENDING' and id <> v_pay.id;
  select coalesce(s.order_commission_rate, 0.05) into v_rate from public.platform_settings s;
  select * into v_acct from public.payout_accounts
   where user_id = o.pharmacist_id and status = 'VERIFIED' order by verified_at desc nulls last limit 1;
  -- ponytail: chuyển tiền giả lập — ghi là đã chuyển; cổng chi thật thì thay ở đây.
  insert into public.order_payouts (order_id, payment_id, pharmacist_id, gross_vnd, commission_rate, commission_vnd,
                                    payout_account_id, bank_name, account_last4, status, transfer_ref)
  values (o.id, v_pay.id, o.pharmacist_id, o.total_vnd, v_rate, round(o.total_vnd * v_rate)::integer,
          v_acct.id, v_acct.bank_name, right(v_acct.account_number, 4),
          case when v_acct.id is null then 'NO_ACCOUNT' else 'PAID' end, 'MOCK-' || private.order_code(o))
  on conflict (order_id) do nothing;
  return jsonb_build_object('outcome', 'CONFIRMED', 'purpose', 'ORDER', 'paymentId', v_pay.id, 'orderId', o.id,
    'orderCode', private.order_code(o), 'patientId', v_pay.patient_id, 'pharmacistId', o.pharmacist_id,
    'pharmacistTokens', private.user_push_tokens(o.pharmacist_id));
end;
$$;
revoke all on function private.confirm_order_payment(text, numeric, text) from public, anon, authenticated;

-- Bộ chia: thân hiện tại của public.confirm_payment chuyển nguyên sang private.confirm_payment_core. Chỉ khi
-- public.confirm_payment chưa phải bộ chia — lần chạy đầu, hoặc ai đó đã create or replace đè lên (134 của Huy).
do $$
begin
  if pg_get_functiondef('public.confirm_payment(text,numeric,text)'::regprocedure) !~ 'confirm_order_payment' then
    drop function if exists private.confirm_payment_core(text, numeric, text);
    alter function public.confirm_payment(text, numeric, text) set schema private;
    alter function private.confirm_payment(text, numeric, text) rename to confirm_payment_core;
  end if;
end $$;
revoke all on function private.confirm_payment_core(text, numeric, text) from public, anon, authenticated;

create or replace function public.confirm_payment(p_reference text, p_amount numeric, p_gateway_txn text)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  if (select p.purpose from public.payments p where p.reference = p_reference) = 'ORDER' then
    return private.confirm_order_payment(p_reference, p_amount, p_gateway_txn);
  end if;
  return private.confirm_payment_core(p_reference, p_amount, p_gateway_txn);
end;
$$;

-- ============================================================== quyền
do $$
declare f text;
begin
  foreach f in array array[
    'public.order_create(uuid,jsonb)', 'public.order_list(uuid,text,text)', 'public.order_detail(uuid,uuid)',
    'public.order_cancel(uuid,uuid,text)', 'public.order_transfer(uuid,uuid)', 'public.order_received(uuid,uuid)',
    'public.order_accept(uuid,uuid)', 'public.order_refuse(uuid,uuid,text)', 'public.order_price(uuid,uuid,jsonb)',
    'public.claim_order_timeouts(timestamptz)', 'public.create_order_payment(uuid,uuid,text,integer)',
    'public.confirm_payment(text,numeric,text)'] loop
    execute format('revoke execute on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to service_role', f);
  end loop;
end $$;

-- ============================================================== cron (chép lệnh của bookings-due, đổi đường dẫn)
do $$
begin
  if exists (select 1 from pg_namespace where nspname = 'cron') then
    if exists (select 1 from cron.job where jobname = 'bookings-due') then
      perform cron.schedule('orders-routing', '* * * * *',
        (select replace(j.command, '/jobs/bookings/due', '/jobs/orders/routing') from cron.job j where j.jobname = 'bookings-due'));
    end if;
  end if;
end $$;

-- Kiểm:
--   select count(*) from pg_policies where tablename in ('orders','order_items','order_pharmacy_history','order_payouts'); → 4
--   select to_regprocedure('private.confirm_payment_core(text,numeric,text)') is not null;                                → true
--   select pg_get_functiondef('public.confirm_payment(text,numeric,text)'::regprocedure) ~ 'confirm_order_payment';      → true
--   select jobname, schedule from cron.job where jobname = 'orders-routing';                                               → * * * * *
--   select indexdef ~ 'order_id IS NULL' from pg_indexes where indexname = 'consultation_sessions_one_active_patient';       → true
-- Gỡ cron: select cron.unschedule('orders-routing');
