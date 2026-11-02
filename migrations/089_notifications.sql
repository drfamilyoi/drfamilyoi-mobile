-- 089 · DFOI-361 · Hộp thư thông báo (chuông) + tuỳ chọn thông báo.
--
-- Ghi: chỉ máy chủ. (1) trigger trên broadcast_deliveries (DFOI-22 của Dat) ghi một hàng cho mọi
-- người được nhắm tới, kể cả không có fcm_token; (2) record_notification do BE gọi.
-- Đọc: app đọc thẳng (RLS own-row), đánh dấu đã đọc qua mark_notifications_read.
-- Tuỳ chọn chỉ điều khiển push, không điều khiển hộp thư. Không có hàng = mọi thứ bật.
-- Chạy sau khi bảng broadcasts / broadcast_deliveries đã có (live có từ DFOI-22). Kiểm: scripts/notifications/test089.sql.

begin;

create table if not exists public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users (id) on delete cascade,
  category text not null check (category in ('GENERAL', 'PROMOTION', 'TRANSACTION')),
  type text not null,
  title text not null,
  body text not null,
  data jsonb not null default '{}'::jsonb,
  broadcast_id uuid references public.broadcasts (id),
  created_at timestamptz not null default now(),
  read_at timestamptz
);
create index if not exists notifications_inbox on public.notifications (user_id, created_at desc, id desc);
create index if not exists notifications_unread on public.notifications (user_id) where read_at is null;
create unique index if not exists notifications_one_per_broadcast
  on public.notifications (user_id, broadcast_id) where broadcast_id is not null;

alter table public.notifications enable row level security;
revoke all on public.notifications from anon, authenticated;
grant select on public.notifications to authenticated;
drop policy if exists "inbox own read" on public.notifications;
create policy "inbox own read" on public.notifications for select to authenticated using (user_id = (select auth.uid()));

create table if not exists public.notification_preferences (
  user_id uuid primary key references public.users (id) on delete cascade,
  medication_reminders boolean not null default true,
  consultation_messages boolean not null default true,
  promotions boolean not null default true,
  updated_at timestamptz not null default now()
);
alter table public.notification_preferences enable row level security;
revoke all on public.notification_preferences from anon, authenticated;
grant select, insert, update on public.notification_preferences to authenticated;
drop policy if exists "prefs own" on public.notification_preferences;
create policy "prefs own" on public.notification_preferences for all to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

-- Một loại → đúng một nhóm lọc (bảng ánh xạ trong DFOI-361).
create or replace function public.notification_category(p_type text)
returns text
language sql
immutable
set search_path = ''
as $fn$
  select case
    when p_type = 'PROMOTION' then 'PROMOTION'
    when p_type like 'SUBSCRIPTION\_%' or p_type like 'PAYMENT\_%' or p_type like 'PAYOUT\_%'
      or p_type like 'FEE\_CHANGE\_%' or p_type in ('INVOICE_ISSUED', 'CONSULTATION_PAID', 'CONSULTATION_PAYMENT_EXPIRED')
      then 'TRANSACTION'
    else 'GENERAL'
  end;
$fn$;

-- Người nhận suy từ dữ liệu push: phần lớn hàm phía máy chủ chỉ trả token, không trả id.
create or replace function private.inbox_recipient(p_type text, p_data jsonb, p_token text)
returns uuid
language sql
stable
security definer
set search_path = ''
as $fn$
  select coalesce(
    nullif(p_data->>'recipientId', '')::uuid,
    (select case when coalesce(p_data->>'recipient_role', p_data->>'role') = 'PHARMACIST' then s.pharmacist_id else s.patient_id end
       from public.consultation_sessions s
      where s.id = nullif(coalesce(p_data->>'session_id', p_data->>'sessionId'), '')::uuid),
    (select case when p_data->>'role' = 'PHARMACIST' or (p_data->>'role' is null and p_type = 'BOOKING_REQUESTED')
                 then b.pharmacist_id else b.patient_id end
       from public.consultation_bookings b where b.id = nullif(p_data->>'bookingId', '')::uuid),
    (select p.pharmacist_id from public.pharmacist_payouts p where p.id = nullif(p_data->>'payoutId', '')::uuid),
    -- Token chỉ là đường cuối: token đổi chủ (046) thì hàng có thể rơi vào tài khoản mới trên cùng máy.
    -- Push nào cũng nên mang id (recipientId / sessionId + role / bookingId / payoutId).
    (select u.id from public.users u where p_token is not null and u.fcm_token = p_token));

$fn$;
revoke execute on function private.inbox_recipient(text, jsonb, text) from public, anon, authenticated;

-- BE ghi một hàng. p_user null thì tự tìm người nhận. Trả id hàng, hoặc null khi bỏ qua.
create or replace function public.record_notification(
  p_user uuid, p_type text, p_title text, p_body text, p_data jsonb, p_token text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_user uuid;
  v_id uuid;
begin
  if p_type is null or p_type in ('INCOMING_CALL', 'CALL_ENDED', 'CONSULTATION_MESSAGE', 'CONSULT_MESSAGE', 'BROADCAST')
     or coalesce(p_title, '') = '' then
    return null;   -- tạm thời / data-only / broadcast (trigger lo)
  end if;
  v_user := coalesce(p_user, private.inbox_recipient(p_type, coalesce(p_data, '{}'::jsonb), p_token));
  if v_user is null then return null; end if;
  insert into public.notifications (user_id, category, type, title, body, data)
  values (v_user, public.notification_category(p_type), p_type, left(p_title, 200), left(coalesce(p_body, ''), 1000),
          coalesce(p_data, '{}'::jsonb))
  returning id into v_id;
  return v_id;
end;
$fn$;
revoke execute on function public.record_notification(uuid, text, text, text, jsonb, text) from public, anon, authenticated;
grant execute on function public.record_notification(uuid, text, text, text, jsonb, text) to service_role;

-- AC9/AC10: mọi người được nhắm tới, có token hay không.
create or replace function private.broadcast_to_inbox()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  insert into public.notifications (user_id, category, type, title, body, data, broadcast_id)
  select new.user_id, 'GENERAL', 'BROADCAST', b.title, b.body,
         jsonb_build_object('type', 'BROADCAST', 'broadcast_id', b.id, 'category', 'SYSTEM_ANNOUNCEMENT'), b.id
    from public.broadcasts b where b.id = new.broadcast_id
  on conflict (user_id, broadcast_id) where broadcast_id is not null do nothing;
  return new;
end;
$fn$;
revoke execute on function private.broadcast_to_inbox() from public, anon, authenticated;
drop trigger if exists broadcast_to_inbox on public.broadcast_deliveries;
create trigger broadcast_to_inbox after insert on public.broadcast_deliveries
  for each row execute function private.broadcast_to_inbox();

-- p_ids null = tất cả (AC7). Trả số hàng vừa đánh dấu.
create or replace function public.mark_notifications_read(p_ids uuid[] default null)
returns integer
language sql
security definer
set search_path = ''
as $fn$
  with done as (
    update public.notifications set read_at = now()
     where user_id = auth.uid() and read_at is null and (p_ids is null or id = any (p_ids))
    returning 1)
  select count(*)::integer from done;
$fn$;
revoke execute on function public.mark_notifications_read(uuid[]) from public, anon;
grant execute on function public.mark_notifications_read(uuid[]) to authenticated;

-- BE hỏi trước khi push loại tuỳ chọn. Thông báo hệ thống không bao giờ đi qua hàm này.
create or replace function public.push_allowed(p_user uuid, p_pref text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $fn$
  select coalesce((select case p_pref
                            when 'medication_reminders' then p.medication_reminders
                            when 'consultation_messages' then p.consultation_messages
                            when 'promotions' then p.promotions
                          end
                     from public.notification_preferences p where p.user_id = p_user), true);
$fn$;
revoke execute on function public.push_allowed(uuid, text) from public, anon, authenticated;
grant execute on function public.push_allowed(uuid, text) to service_role;

commit;

-- Kiểm:
-- select policyname, cmd from pg_policies where tablename in ('notifications','notification_preferences'); -- 2 dòng
-- select tgname from pg_trigger where tgrelid = 'public.broadcast_deliveries'::regclass;                   -- broadcast_to_inbox
