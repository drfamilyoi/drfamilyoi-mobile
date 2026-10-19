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
