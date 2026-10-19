-- 073 · Nhiều nhóm gia đình, hạn mức gói, hết hạn và huỷ gói (DFOI-233, DFOI-295)
--
-- §1 Nhóm. Trước 073 "nhóm" chỉ là family_relationships.caregiver_id: mỗi chủ nhóm một nhóm.
--    Giờ một chủ nhóm có nhiều nhóm (family_groups); caregiver_id giữ nguyên vì mọi chỗ cấp quyền
--    đều dựa vào nó. Thành viên vẫn chỉ ở một nhóm (BR-17). Lời mời/thành viên không kèm nhóm
--    (app cũ, invite_family_member_by_email cũ) rơi vào nhóm đầu tiên của chủ nhóm.
-- §2 Hạn mức, SUY RA từ gói đang hiệu lực của chủ nhóm, không lưu: nhóm thứ n > max_groups thì
--    đóng băng; thành viên thứ n > group_capacity − 1 của một nhóm thì tạm khoá. Gia hạn là mở lại
--    ngay (DFOI-233 AC5), job chạy hai lần không đổi gì (AC6). Thành viên bị khoá/đóng băng: chủ
--    nhóm mất quyền xem (can_access_patient, can_edit_patient, caregiver_of,
--    get_accessible_patients, push quên thuốc của 069); thành viên vẫn rời nhóm được.
-- §3 Gói: huỷ ngay, không hoàn tiền (cancelled_at); job hết hạn báo một lần (expiry_notified_at);
--    lịch hẹn sắp tới của người không còn được tư vấn (067) bị huỷ và trả khung giờ.
--
-- Chạy sau 060, 067, 068, 069. Chạy lại được. Kiểm: scripts/payments/test073.mjs.
-- Trước khi chạy trên live: 0 dòng là đúng (không ai đang ở hai nhóm):
--   select patient_id from public.family_relationships group by 1 having count(*) > 1;

-- ============================================================================ §1 nhóm
begin;

create schema if not exists private;

create table if not exists public.family_groups (
  id uuid primary key default gen_random_uuid(),
  host_id uuid not null references public.users (id) on delete cascade,
  name text not null check (char_length(btrim(name)) between 1 and 60),
  created_at timestamptz not null default now()
);
create index if not exists family_groups_by_host on public.family_groups (host_id, created_at);

alter table public.family_relationships
  add column if not exists group_id uuid references public.family_groups (id) on delete cascade;
alter table public.family_invites
  add column if not exists group_id uuid references public.family_groups (id) on delete cascade;
create index if not exists family_relationships_by_group on public.family_relationships (group_id);
create index if not exists family_invites_by_group on public.family_invites (group_id);

-- Backfill: một nhóm cho mỗi chủ nhóm đã có thành viên hoặc lời mời.
insert into public.family_groups (host_id, name, created_at)
select h.host, 'Gia đình của tôi', coalesce(h.first, now())
  from (select caregiver_id as host, min(created_at) as first
          from (select caregiver_id, created_at from public.family_relationships
                union all
                select caregiver_id, created_at from public.family_invites) x
         where caregiver_id is not null
         group by caregiver_id) h
 where not exists (select 1 from public.family_groups g where g.host_id = h.host);

update public.family_relationships fr
   set group_id = (select g.id from public.family_groups g
                    where g.host_id = fr.caregiver_id order by g.created_at, g.id limit 1)
 where fr.group_id is null and fr.caregiver_id is not null;
update public.family_invites i
   set group_id = (select g.id from public.family_groups g
                    where g.host_id = i.caregiver_id order by g.created_at, g.id limit 1)
 where i.group_id is null;

-- Nhóm đầu tiên của một chủ nhóm; chưa có thì tạo.
create or replace function private.default_group(p_host uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_id uuid;
begin
  perform 1 from public.users where id = p_host for update;
  select id into v_id from public.family_groups where host_id = p_host order by created_at, id limit 1;
  if v_id is null then
    insert into public.family_groups (host_id, name) values (p_host, 'Gia đình của tôi') returning id into v_id;
  end if;
  return v_id;
end;
$fn$;

create or replace function private.family_group_fill()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  if new.group_id is null then
    new.group_id := private.default_group(new.caregiver_id);
  elsif not exists (select 1 from public.family_groups g
                     where g.id = new.group_id and g.host_id = new.caregiver_id) then
    raise exception using errcode = '42501', message = 'Nhóm không thuộc chủ nhóm này.';
  end if;
  return new;
end;
$fn$;

drop trigger if exists family_relationships_group on public.family_relationships;
create trigger family_relationships_group before insert on public.family_relationships
  for each row execute function private.family_group_fill();
drop trigger if exists family_invites_group on public.family_invites;
create trigger family_invites_group before insert on public.family_invites
  for each row execute function private.family_group_fill();

revoke execute on function private.default_group(uuid) from public, anon, authenticated;
revoke execute on function private.family_group_fill() from public, anon, authenticated;

alter table public.family_groups enable row level security;
drop policy if exists "groups host" on public.family_groups;
create policy "groups host" on public.family_groups
  for all to authenticated
  using (host_id = (select auth.uid())) with check (host_id = (select auth.uid()));
drop policy if exists "groups member read" on public.family_groups;
create policy "groups member read" on public.family_groups
  for select to authenticated
  using (exists (select 1 from public.family_relationships fr
                  where fr.group_id = family_groups.id and fr.patient_id = (select auth.uid())));

-- Tạo nhóm chỉ qua create_family_group (kiểm max_groups); đổi tên và xoá thì trực tiếp.
-- Xoá nhóm xoá luôn thành viên và lời mời của nó (on delete cascade).
revoke all on public.family_groups from anon, authenticated;
grant select, delete on public.family_groups to authenticated;
grant update (name) on public.family_groups to authenticated;
grant insert (group_id) on public.family_invites to authenticated; -- 045 cấp theo cột

notify pgrst, 'reload schema';
commit;

-- ============================================================================ §2 hạn mức
begin;

-- Gold tối đa 3 nhóm (quyết định 19/10/2026). Gói Gia đình vẫn không giới hạn (null).
update public.subscription_packages set max_groups = 3 where code = 'GOLD';

-- Số người tối đa mỗi nhóm (kể cả chủ nhóm) theo gói đang hiệu lực của chủ nhóm.
create or replace function public.group_capacity(p_host uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $fn$
  select k.group_capacity from public.subscription_packages k where k.code = public.active_package(p_host);
$fn$;

-- Nhóm thứ n (theo created_at) của chủ nhóm bị đóng băng khi n > max_groups; null = không giới hạn.
create or replace function private.group_frozen(p_group uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $fn$
  select coalesce((
    select r.n > k.max_groups
      from (select g.id, g.host_id,
                   row_number() over (partition by g.host_id order by g.created_at, g.id) as n
              from public.family_groups g
             where g.host_id = (select host_id from public.family_groups where id = p_group)) r
      join public.subscription_packages k on k.code = public.active_package(r.host_id)
     where r.id = p_group), false);
$fn$;

-- Chủ nhóm còn quyền với thành viên này không: nhóm không đóng băng và thành viên nằm trong hạn mức.
-- ponytail: xếp hạng lại nhóm mỗi lần gọi; một nhóm tối đa 6 thành viên nên rẻ.
create or replace function private.member_active(p_host uuid, p_member uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $fn$
  select coalesce((
    select not private.group_frozen(m.group_id) and m.n <= public.group_capacity(p_host) - 1
      from (select fr.patient_id, fr.group_id,
                   row_number() over (partition by fr.group_id order by fr.created_at nulls last, fr.id) as n
              from public.family_relationships fr
             where fr.caregiver_id = p_host) m
     where m.patient_id = p_member
     limit 1), false);
$fn$;

revoke execute on function public.group_capacity(uuid) from public, anon, authenticated;
revoke execute on function private.group_frozen(uuid) from public, anon, authenticated;
revoke execute on function private.member_active(uuid, uuid) from public, anon, authenticated;

-- Bốn chỗ cấp quyền cho chủ nhóm: như trên live, thêm member_active.
create or replace function private.can_access_patient(p_patient uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $fn$
  select p_patient is not null and auth.uid() is not null and (
    p_patient = auth.uid() or exists (
      select 1 from public.family_relationships fr
       where fr.patient_id = p_patient and fr.caregiver_id = auth.uid()
         and private.member_active(fr.caregiver_id, fr.patient_id)));
$fn$;

create or replace function private.can_edit_patient(p_patient uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $fn$
  select p_patient is not null and auth.uid() is not null and (
    p_patient = auth.uid() or exists (
      select 1 from public.family_relationships fr
       where fr.patient_id = p_patient and fr.caregiver_id = auth.uid() and fr.can_edit is true
         and private.member_active(fr.caregiver_id, fr.patient_id)));
$fn$;

create or replace function private.caregiver_of(p_patient_folder text, p_need_edit boolean)
returns boolean
language sql
stable
security definer
set search_path = ''
as $fn$
  select exists (
    select 1 from public.family_relationships fr
     where fr.patient_id::text = p_patient_folder and fr.caregiver_id = (select auth.uid())
       and (not p_need_edit or fr.can_edit)
       and private.member_active(fr.caregiver_id, fr.patient_id));
$fn$;

create or replace function public.get_accessible_patients()
returns table (patient_id uuid, display_name text, avatar_url text, relationship text, can_edit boolean, is_self boolean)
language sql
stable
security definer
set search_path = ''
as $fn$
  select u.id as patient_id,
         coalesce(nullif(u.full_name, ''), u.email)::text as display_name,
         u.avatar_url::text as avatar_url,
         'Bản thân'::text as relationship,
         true as can_edit,
         true as is_self
  from public.users u
  where u.id = auth.uid() and u.deleted_at is null
  union all
  select u.id as patient_id,
         coalesce(nullif(u.full_name, ''), u.email)::text as display_name,
         u.avatar_url::text as avatar_url,
         fr.relationship::text as relationship,
         fr.can_edit as can_edit,
         false as is_self
  from public.family_relationships fr
  join public.users u on u.id = fr.patient_id
  where fr.caregiver_id = auth.uid()
    and fr.patient_id <> auth.uid()
    and u.deleted_at is null
    and private.member_active(fr.caregiver_id, fr.patient_id)
  order by is_self desc, display_name;
$fn$;

-- Thêm group_id và locked. Đổi kiểu trả về nên phải drop.
drop function if exists public.get_family_group_members(uuid);
create function public.get_family_group_members(cg_id uuid)
returns table (rel_id uuid, caregiver_id uuid, patient_id uuid, relationship character varying,
  can_edit boolean, created_at timestamp with time zone, patient_email character varying,
  patient_full_name character varying, patient_avatar_url character varying, leave_requested boolean,
  group_id uuid, locked boolean)
language sql
stable
security definer
set search_path = ''
as $fn$
  select fr.id, fr.caregiver_id, fr.patient_id, fr.relationship, fr.can_edit, fr.created_at,
         u.email, u.full_name, u.avatar_url, fr.leave_requested,
         fr.group_id, not private.member_active(fr.caregiver_id, fr.patient_id)
    from public.family_relationships fr
    join public.users u on fr.patient_id = u.id
   where fr.caregiver_id = cg_id
     -- Chủ nhóm thấy mọi nhóm của mình; thành viên chỉ thấy nhóm mình đang ở.
     and (cg_id = auth.uid() or fr.group_id = (
       select me.group_id from public.family_relationships me
        where me.caregiver_id = cg_id and me.patient_id = auth.uid() limit 1))
   order by fr.created_at, fr.id;
$fn$;
revoke execute on function public.get_family_group_members(uuid) from public, anon;
grant execute on function public.get_family_group_members(uuid) to authenticated;

create or replace function public.get_my_family_groups()
returns table (id uuid, name text, created_at timestamptz, frozen boolean, capacity integer, member_count integer)
language sql
stable
security definer
set search_path = ''
as $fn$
  select g.id, g.name, g.created_at, private.group_frozen(g.id), public.group_capacity(g.host_id),
         (select count(*)::integer from public.family_relationships fr where fr.group_id = g.id)
    from public.family_groups g
   where g.host_id = auth.uid()
   order by g.created_at, g.id;
$fn$;
revoke execute on function public.get_my_family_groups() from public, anon;
grant execute on function public.get_my_family_groups() to authenticated;

create or replace function public.create_family_group(p_name text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_name text := nullif(btrim(p_name), '');
  v_max integer;
  v_count integer;
  v_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Cần đăng nhập để tạo nhóm.';
  end if;
  if v_name is null or char_length(v_name) > 60 then
    raise exception 'Tên nhóm cần từ 1 đến 60 ký tự.';
  end if;
  perform 1 from public.users where id = auth.uid() for update;
  select k.max_groups into v_max from public.subscription_packages k where k.code = public.active_package(auth.uid());
  select count(*) into v_count from public.family_groups where host_id = auth.uid();
  if v_max is not null and v_count >= v_max then
    if v_max = 1 then
      raise exception 'Gói Miễn phí chỉ có một nhóm. Nâng cấp gói Gia đình hoặc Gold để tạo thêm nhóm.';
    end if;
    raise exception 'Gói hiện tại tối đa % nhóm.', v_max;
  end if;
  insert into public.family_groups (host_id, name) values (auth.uid(), v_name) returning id into v_id;
  return v_id;
end;
$fn$;
revoke execute on function public.create_family_group(text) from public, anon;
grant execute on function public.create_family_group(text) to authenticated;

-- Như trên live (043), thêm: vào đúng nhóm của lời mời, không vào nhóm đóng băng, đếm theo gói.
create or replace function public.accept_family_invite(invite_token text, patient_relationship text)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  invite_row record;
  member_count int;
  existing_caregiver uuid;
begin
  if auth.uid() is null then
    raise exception 'Cần đăng nhập để tham gia nhóm.';
  end if;

  select * into invite_row from public.family_invites where token = invite_token limit 1;

  if not found or invite_row.status = 'expired' or invite_row.expires_at < now() then
    raise exception 'Mã mời/QR không hợp lệ hoặc đã hết hạn.';
  end if;
  if invite_row.status = 'revoked' then
    raise exception 'Lời mời này đã bị người quản lý nhóm thu hồi.';
  end if;
  if invite_row.status != 'pending' then
    raise exception 'Mã mời/QR không hợp lệ hoặc đã hết hạn.';
  end if;
  -- Lời mời bằng email chỉ người được mời dùng được, kể cả khi người khác có token.
  if invite_row.invitee_id is not null and invite_row.invitee_id <> auth.uid() then
    raise exception 'Mã mời/QR không hợp lệ hoặc đã hết hạn.';
  end if;
  if invite_row.caregiver_id = auth.uid() then
    raise exception 'Bạn không thể tham gia nhóm do chính mình làm chủ.';
  end if;

  -- BR-17: tối đa một nhóm
  select caregiver_id into existing_caregiver from public.family_relationships where patient_id = auth.uid() limit 1;
  if existing_caregiver is not null then
    if existing_caregiver = invite_row.caregiver_id then
      raise exception 'Bạn đã tham gia vào nhóm gia đình này.';
    else
      raise exception 'Bạn đã là thành viên của một nhóm gia đình khác.';
    end if;
  end if;

  perform 1 from public.family_groups where id = invite_row.group_id for update;
  if private.group_frozen(invite_row.group_id) then
    raise exception 'Nhóm này đang tạm khoá vì gói của chủ nhóm đã hết hạn.';
  end if;
  select count(*) into member_count from public.family_relationships where group_id = invite_row.group_id;
  if member_count >= public.group_capacity(invite_row.caregiver_id) - 1 then
    raise exception 'Nhóm gia đình này đã đủ người theo gói hiện tại của chủ nhóm.';
  end if;

  insert into public.family_relationships (caregiver_id, patient_id, relationship, can_edit, group_id)
  values (invite_row.caregiver_id, auth.uid(), patient_relationship, true, invite_row.group_id);

  -- Lời mời bằng email dùng một lần; mã/QR thì dùng tiếp tới khi hết hạn.
  if invite_row.invitee_id is not null then
    update public.family_invites set status = 'accepted' where id = invite_row.id;
  end if;
end;
$fn$;

-- Như trên live (043), thêm p_group (null = nhóm đầu tiên). Bản một tham số phải bỏ, không thì
-- lời gọi một tham số nhập nhằng giữa hai bản.
drop function if exists public.invite_family_member_by_email(text);
create or replace function public.invite_family_member_by_email(p_email text, p_group uuid default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_invitee uuid;
  v_group uuid;
  v_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Cần đăng nhập để mời thành viên.';
  end if;
  v_group := coalesce(p_group, private.default_group(auth.uid()));
  if not exists (select 1 from public.family_groups where id = v_group and host_id = auth.uid()) then
    raise exception 'Không tìm thấy nhóm này.';
  end if;
  if private.group_frozen(v_group) then
    raise exception 'Nhóm này đang tạm khoá vì gói của chủ nhóm đã hết hạn.';
  end if;
  if (select count(*) from public.family_relationships where group_id = v_group)
       >= public.group_capacity(auth.uid()) - 1 then
    raise exception 'Nhóm gia đình này đã đủ người theo gói hiện tại của chủ nhóm.';
  end if;

  select id into v_invitee from public.users
   where lower(email) = lower(btrim(p_email)) and deleted_at is null
   limit 1;
  if v_invitee is null then
    raise exception 'Không tìm thấy tài khoản DrFamilyOi nào với email này.';
  end if;
  if v_invitee = auth.uid() then
    raise exception 'Bạn không thể tự mời chính mình.';
  end if;
  if exists (select 1 from public.family_relationships
              where caregiver_id = auth.uid() and patient_id = v_invitee) then
    raise exception 'Người này đã ở trong nhóm của bạn.';
  end if;

  select id into v_id from public.family_invites
   where caregiver_id = auth.uid() and invitee_id = v_invitee and group_id = v_group
     and status = 'pending' and expires_at > now()
   limit 1;
  if v_id is not null then
    return v_id;
  end if;

  insert into public.family_invites (caregiver_id, invitee_id, token, expires_at, group_id)
  values (auth.uid(), v_invitee,
          'DFOI-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 10)),
          now() + interval '7 days', v_group)
  returning id into v_id;
  return v_id;
end;
$fn$;
revoke execute on function public.invite_family_member_by_email(text, uuid) from public, anon;
grant execute on function public.invite_family_member_by_email(text, uuid) to authenticated;

-- Như 069, thêm: không báo chủ nhóm về thành viên bị khoá/đóng băng.
create or replace function public.claim_missed_dose_alerts(p_overdue_minutes integer default 30)
returns table (
  log_id         uuid,
  patient_id     uuid,
  patient_name   text,
  caregiver_id   uuid,
  caregiver_fcm  text,
  medicine       text,
  dosage         text,
  due_date       date,
  due_time       time,
  minutes_late   integer
)
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_now   timestamp := (now() at time zone 'Asia/Ho_Chi_Minh');
begin
  if p_overdue_minutes >= 120 then
    raise exception 'invalid: p_overdue_minutes must be < 120';
  end if;

  return query
  with missed_claimed as (
    update public.medication_logs l
       set status = 'MISSED',
           alerted_at = now()
      from public.medication_schedules s
      join public.medication_plans p on p.id = s.plan_id
     where l.schedule_id = s.id
       and l.status = 'PENDING'
       and p.status = 'ACTIVE'
       and (l.scheduled_date + l.scheduled_time) <= v_now - make_interval(mins => p_overdue_minutes)
       and l.alerted_at is null
       and (l.scheduled_date + l.scheduled_time) > v_now - interval '2 hours'
    returning
      l.id as c_log_id,
      l.schedule_id as c_schedule_id,
      l.scheduled_date as c_due_date,
      l.scheduled_time as c_due_time,
      p.patient_id as c_patient_id,
      p.custom_medicine_name as c_medicine,
      p.commercial_drug_id as c_drug_id,
      p.dosage as c_dosage
  )
  select
    mc.c_log_id,
    mc.c_patient_id,
    coalesce(u_pat.full_name, 'Người thân')::text as patient_name,
    fr.caregiver_id,
    u_cg.fcm_token::text as caregiver_fcm,
    coalesce(mc.c_medicine, cd.ten_thuoc, 'Thuốc uống')::text as medicine,
    coalesce(mc.c_dosage, '')::text as dosage,
    mc.c_due_date,
    mc.c_due_time,
    round(extract(epoch from (v_now - (mc.c_due_date + mc.c_due_time))) / 60)::integer as minutes_late
  from missed_claimed mc
  join public.users u_pat on u_pat.id = mc.c_patient_id
  join public.family_relationships fr on fr.patient_id = mc.c_patient_id
  join public.users u_cg on u_cg.id = fr.caregiver_id
  left join public.commercial_drugs cd on cd.id = mc.c_drug_id
  where u_cg.fcm_token is not null
    and u_cg.deleted_at is null
    and private.member_active(fr.caregiver_id, fr.patient_id);
end;
$fn$;
revoke execute on function public.claim_missed_dose_alerts(integer) from public, anon, authenticated;
grant  execute on function public.claim_missed_dose_alerts(integer) to service_role;

notify pgrst, 'reload schema';
commit;

-- ============================================================================ §3 huỷ và hết hạn
begin;

alter table public.subscriptions
  add column if not exists cancelled_at timestamptz,
  add column if not exists cancel_reason text,
  add column if not exists expiry_notified_at timestamptz;
do $$ begin
  alter table public.subscriptions add constraint subscriptions_cancel_reason check (char_length(cancel_reason) <= 500);
exception when duplicate_object then null; end $$;

-- Kỳ đã hết trước khi có job: không báo bù.
update public.subscriptions set expiry_notified_at = ends_at
 where ends_at <= now() and expiry_notified_at is null;

-- Như 060, bỏ kỳ đã huỷ.
create or replace function public.active_package(p_user uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $fn$
  select coalesce(
    (select s.package
       from public.subscriptions s
       join public.subscription_packages k on k.code = s.package
      where s.user_id = p_user and s.cancelled_at is null
        and now() >= s.starts_at and now() < s.ends_at
      order by k.sort desc
      limit 1),
    'FREE');
$fn$;

-- Như 060; kỳ mới không nối sau kỳ đã huỷ.
create or replace function public.activate_subscription(
  p_reference text, p_amount numeric, p_gateway_txn text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_pay   public.payments%rowtype;
  v_start timestamptz;
  v_sub   uuid;
begin
  select * into v_pay from public.payments where reference = p_reference for update;
  if not found then
    raise exception 'payment not found';
  end if;
  if v_pay.status = 'PAID' then
    select s.id into v_sub from public.subscriptions s where s.payment_id = v_pay.id;
    return v_sub;
  end if;
  if v_pay.package is null then
    raise exception 'not a subscription payment';
  end if;
  if p_amount is distinct from v_pay.amount then
    raise exception 'amount mismatch: expected %, got %', v_pay.amount, p_amount;
  end if;

  perform 1 from public.users where id = v_pay.patient_id for update;
  select greatest(now(), coalesce(max(ends_at), now())) into v_start
    from public.subscriptions
   where user_id = v_pay.patient_id and package = v_pay.package and cancelled_at is null;

  update public.payments
     set status = 'PAID', paid_at = now(), gateway_txn_id = p_gateway_txn,
         failure_reason = null, updated_at = now()
   where id = v_pay.id;

  insert into public.subscriptions (user_id, package, starts_at, ends_at, payment_id)
  values (v_pay.patient_id, v_pay.package, v_start, v_start + interval '1 month', v_pay.id)
  returning id into v_sub;
  return v_sub;
end;
$fn$;

-- Lịch hẹn sắp tới (REQUESTED còn hạn chờ, hoặc CONFIRMED) của người không còn được tư vấn → huỷ.
-- Trả về để BE báo cả hai bên. Đổi trạng thái là trả khung giờ: EXCLUDE của 068 chỉ tính
-- REQUESTED/CONFIRMED. Lịch đang diễn ra không đụng: "Vào phiên" của 068 tự kiểm gói.
drop function if exists private.cancel_uncovered_bookings();
create or replace function private.cancel_uncovered_bookings(p_patients uuid[] default null)
returns jsonb
language sql
volatile
security definer
set search_path = ''
as $fn$
  with c as (
    update public.consultation_bookings b
       set status = 'CANCELLED', reject_reason = 'Gói Gold đã kết thúc', decided_at = now()
     where b.starts_at > now()
       and (b.status = 'CONFIRMED' or (b.status = 'REQUESTED' and b.expires_at > now()))
       and (p_patients is null or b.patient_id = any (p_patients))
       and not public.consultation_covered(b.patient_id)
    returning b.id, b.starts_at, b.patient_id, b.pharmacist_id)
  select coalesce(jsonb_agg(jsonb_build_object(
           'bookingId', c.id, 'startsAt', c.starts_at,
           'patientName', coalesce(nullif(pu.full_name, ''), 'Bệnh nhân'), 'patientToken', pu.fcm_token,
           'pharmacistName', coalesce(nullif(ph.full_name, ''), 'Dược sĩ'), 'pharmacistToken', ph.fcm_token)
           order by c.starts_at), '[]'::jsonb)
    from c
    join public.users pu on pu.id = c.patient_id
    join public.users ph on ph.id = c.pharmacist_id;
$fn$;
revoke execute on function private.cancel_uncovered_bookings(uuid[]) from public, anon, authenticated;

-- Job hết hạn (BE /jobs/subscriptions/expiry, pg_cron 5 phút). Đánh dấu kỳ đã hết đúng một lần
-- (UPDATE khoá dòng: hai lần chạy song song không báo hai lần). Chỉ báo người bị hạ gói — kỳ nối
-- tiếp cùng gói đã chạy thì im lặng. Hạ gói tự có hiệu lực (suy từ ngày), job chỉ báo và huỷ lịch.
create or replace function public.claim_subscription_expiries()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_expired jsonb;
begin
  with claimed as (
    update public.subscriptions s
       set expiry_notified_at = now()
     where s.ends_at <= now() and s.expiry_notified_at is null and s.cancelled_at is null
    returning s.user_id, s.package)
  select coalesce(jsonb_agg(jsonb_build_object(
           'userId', c.user_id, 'package', c.package, 'packageName', k.name,
           'currentName', cur.name, 'token', u.fcm_token)), '[]'::jsonb)
    into v_expired
    from (select distinct user_id, package from claimed) c
    join public.users u on u.id = c.user_id
    join public.subscription_packages k on k.code = c.package
    join public.subscription_packages cur on cur.code = public.active_package(c.user_id)
   where cur.sort < k.sort;
  return jsonb_build_object('expired', v_expired, 'bookings', private.cancel_uncovered_bookings());
end;
$fn$;

-- Huỷ gói (DFOI-295): ngay, không hoàn tiền; huỷ cả kỳ đang chạy lẫn kỳ nối tiếp. p_dry_run: làm
-- thật rồi hoàn tác — hộp thoại xác nhận nói đúng những gì sẽ xảy ra, không có luật thứ hai.
create or replace function public.cancel_subscription(p_user uuid, p_reason text, p_dry_run boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_subs jsonb;
  v_locked jsonb;
  v_frozen jsonb;
  v_bookings jsonb;
begin
  if char_length(p_reason) > 500 then
    raise exception 'invalid: reason too long';
  end if;
  perform 1 from public.users where id = p_user for update;
  begin
    with c as (
      update public.subscriptions s
         set cancelled_at = now(), cancel_reason = nullif(btrim(p_reason), '')
       where s.user_id = p_user and s.cancelled_at is null and s.ends_at > now()
      returning s.package, s.starts_at, s.ends_at)
    select jsonb_agg(jsonb_build_object('package', c.package, 'packageName', k.name,
             'startsAt', c.starts_at, 'endsAt', c.ends_at) order by c.starts_at)
      into v_subs
      from c join public.subscription_packages k on k.code = c.package;
    if v_subs is null then
      raise exception 'conflict: no active subscription';
    end if;

    select coalesce(jsonb_agg(coalesce(nullif(u.full_name, ''), u.email) order by fr.created_at, fr.id), '[]'::jsonb)
      into v_locked
      from public.family_relationships fr
      join public.users u on u.id = fr.patient_id
     where fr.caregiver_id = p_user
       and not private.group_frozen(fr.group_id)
       and not private.member_active(fr.caregiver_id, fr.patient_id);
    select coalesce(jsonb_agg(g.name order by g.created_at, g.id), '[]'::jsonb)
      into v_frozen
      from public.family_groups g
     where g.host_id = p_user and private.group_frozen(g.id);
    v_bookings := private.cancel_uncovered_bookings(array(
      select p_user union select fr.patient_id from public.family_relationships fr where fr.caregiver_id = p_user));

    if p_dry_run then
      raise exception using errcode = 'P0D01', message = 'dry run';
    end if;
  exception when sqlstate 'P0D01' then
    null; -- ponytail: xem trước = huỷ thật bị hoàn tác (savepoint); biến vẫn giữ kết quả
  end;
  return jsonb_build_object(
    'subscriptions', v_subs, 'lockedMembers', v_locked, 'frozenGroups', v_frozen, 'bookings', v_bookings,
    'token', (select fcm_token from public.users where id = p_user));
end;
$fn$;

revoke execute on function public.claim_subscription_expiries() from public, anon, authenticated;
grant  execute on function public.claim_subscription_expiries() to service_role;
revoke execute on function public.cancel_subscription(uuid, text, boolean) from public, anon, authenticated;
grant  execute on function public.cancel_subscription(uuid, text, boolean) to service_role;

notify pgrst, 'reload schema';
commit;

-- ---------------------------------------------------------------------------
-- Kiểm tra sau khi chạy.
--
-- Mỗi chủ nhóm có ít nhất một nhóm, không thành viên/lời mời nào thiếu nhóm (0 và 0):
--   select (select count(*) from public.family_relationships where group_id is null) rels,
--          (select count(*) from public.family_invites where group_id is null) invites;
-- Hàm của BE chỉ service_role gọi được (false, false):
--   select has_function_privilege('authenticated', 'public.cancel_subscription(uuid,text,boolean)', 'EXECUTE'),
--          has_function_privilege('authenticated', 'public.claim_subscription_expiries()', 'EXECUTE');
-- Thành viên đang bị khoá theo gói hiện tại (Free host có > 4 thành viên):
--   select fr.caregiver_id, fr.patient_id from public.family_relationships fr
--    where not private.member_active(fr.caregiver_id, fr.patient_id);
