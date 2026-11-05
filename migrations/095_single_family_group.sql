-- DFOI-342. HUY-MANUAL ONLY. Run reviewed cleanup and this file in ONE maintenance
-- transaction (remove this file's BEGIN/COMMIT when composing). 092/093/094 reserved
-- by 368/369; neither is a prerequisite. Requires 073, 080 and 089.
begin;
lock table public.family_groups, public.family_relationships, public.family_invites
  in access exclusive mode;

-- Fail closed: this migration never chooses which real membership to delete.
do $$ begin
  if exists (select user_id from (
    select host_id user_id from public.family_groups union all
    select patient_id from public.family_relationships) x group by 1 having count(*) > 1)
    or exists (select 1 from public.family_relationships r left join public.family_groups g
      on g.id=r.group_id where g.id is null or r.caregiver_id<>g.host_id or r.patient_id=g.host_id)
    or exists (select 1 from public.family_groups g where
      1+(select count(*) from public.family_relationships r where r.group_id=g.id)>6)
  then raise exception 'DFOI342_CLEANUP_REQUIRED'; end if;
end $$;

-- Minimal 373 compatibility; all existing/future plans have the approved six seats.
alter table public.subscription_packages add column if not exists max_group_members integer;
update public.subscription_packages set max_group_members=6, group_capacity=6;
alter table public.subscription_packages alter column max_group_members set default 6;
alter table public.subscription_packages alter column max_group_members set not null;
alter table public.subscription_packages drop constraint if exists dfoi342_capacity_six;
alter table public.subscription_packages add constraint dfoi342_capacity_six
  check (max_group_members=6 and group_capacity=6);

-- Internal occupancy index, not an alternative caregiver permission store.
create table if not exists private.family_occupancy (
  user_id uuid primary key references public.users(id) on delete cascade,
  group_id uuid not null references public.family_groups(id) on delete cascade,
  role text not null check (role in ('HOST','MEMBER')),
  relationship_id uuid unique references public.family_relationships(id) on delete cascade,
  check ((role='HOST') = (relationship_id is null))
);
create unique index if not exists family_one_host on private.family_occupancy(group_id) where role='HOST';
alter table private.family_occupancy enable row level security;
revoke all on private.family_occupancy from public, anon, authenticated, service_role;
insert into private.family_occupancy(user_id,group_id,role)
select host_id,id,'HOST' from public.family_groups on conflict do nothing;
insert into private.family_occupancy(user_id,group_id,role,relationship_id)
select patient_id,group_id,'MEMBER',id from public.family_relationships on conflict do nothing;
do $$ begin
  if exists (
    (select host_id,id,'HOST'::text,null::uuid from public.family_groups union all
      select patient_id,group_id,'MEMBER',id from public.family_relationships)
    except select user_id,group_id,role,relationship_id from private.family_occupancy
  ) or exists (
    select user_id,group_id,role,relationship_id from private.family_occupancy except
    (select host_id,id,'HOST'::text,null::uuid from public.family_groups union all
      select patient_id,group_id,'MEMBER',id from public.family_relationships)
  ) then raise exception 'OCCUPANCY_MISMATCH'; end if;
end $$;

-- All family writers acquire one transaction lock BEFORE any row locks. Deliberately
-- coarse for household-scale traffic; covers old clients and service-role DML too.
create or replace function private.family_write_lock() returns trigger
language plpgsql security definer set search_path='' as $$ begin
  if current_setting('transaction_isolation')<>'read committed' then
    raise exception 'FAMILY_REQUIRES_READ_COMMITTED';
  end if;
  perform pg_advisory_xact_lock(342,1);
  return null;
end $$;
do $$ declare t text; begin
  foreach t in array array['family_groups','family_relationships','family_invites'] loop
    execute format('drop trigger if exists a342_write_lock on public.%I',t);
    execute format('create trigger a342_write_lock before insert or update or delete on public.%I for each statement execute function private.family_write_lock()',t);
  end loop;
end $$;

create or replace function public.group_capacity(p_host uuid) returns integer
language sql stable security definer set search_path='' as $$
  select coalesce((select max_group_members from public.subscription_packages
    where code=public.active_package(p_host)),6);
$$;
create or replace function private.group_frozen(p_group uuid) returns boolean
language sql stable security definer set search_path='' as $$ select false $$;
create or replace function private.member_active(p_host uuid,p_member uuid) returns boolean
language sql stable security definer set search_path='' as $$
  select exists(select 1 from public.family_relationships r join public.family_groups g
    on g.id=r.group_id and g.host_id=r.caregiver_id
    where r.caregiver_id=p_host and r.patient_id=p_member);
$$;

create or replace function private.default_group(p_host uuid) returns uuid
language plpgsql security definer set search_path='' as $$
declare v uuid; begin
  perform pg_advisory_xact_lock(342,1);
  if exists(select 1 from private.family_occupancy where user_id=p_host and role<>'HOST')
    then raise exception 'ALREADY_IN_GROUP'; end if;
  select id into v from public.family_groups where host_id=p_host;
  if v is null then
    insert into public.family_groups(host_id,name) values(p_host,'Gia đình của tôi') returning id into v;
  end if;
  return v;
end $$;

create or replace function private.family_identity_guard() returns trigger
language plpgsql security definer set search_path='' as $$ begin
  if tg_table_name='family_groups' then
    if new.id is distinct from old.id or new.host_id is distinct from old.host_id
      or new.created_at is distinct from old.created_at then raise exception 'HOST_TRANSFER_FORBIDDEN'; end if;
  elsif tg_table_name='family_relationships' then
    if new.id is distinct from old.id or new.group_id is distinct from old.group_id
      or new.caregiver_id is distinct from old.caregiver_id or new.patient_id is distinct from old.patient_id
      or new.created_at is distinct from old.created_at then raise exception 'MEMBERSHIP_IDENTITY_IMMUTABLE'; end if;
  else
    if new.id is distinct from old.id or new.group_id is distinct from old.group_id
      or new.caregiver_id is distinct from old.caregiver_id or new.invitee_id is distinct from old.invitee_id
      or new.token is distinct from old.token or new.expires_at is distinct from old.expires_at
      or new.created_at is distinct from old.created_at
      or (old.status<>'pending' and new.status is distinct from old.status)
      then raise exception 'INVITE_IMMUTABLE'; end if;
  end if;
  return new;
end $$;
do $$ declare t text; begin
  foreach t in array array['family_groups','family_relationships','family_invites'] loop
    execute format('drop trigger if exists a342_identity on public.%I',t);
    execute format('create trigger a342_identity before update on public.%I for each row execute function private.family_identity_guard()',t);
  end loop;
end $$;

create or replace function private.family_occupancy_insert() returns trigger
language plpgsql security definer set search_path='' as $$
declare v_user uuid; begin
  if tg_table_name='family_groups' then v_user:=new.host_id;
  else
    v_user:=new.patient_id;
    if not exists(select 1 from public.family_groups where id=new.group_id and host_id=new.caregiver_id)
      then raise exception 'INVALID_GROUP'; end if;
  end if;
  if exists(select 1 from private.family_occupancy where user_id=v_user)
    then raise exception 'ALREADY_IN_GROUP'; end if;
  if tg_table_name='family_relationships' then
    if (select count(*) from private.family_occupancy where group_id=new.group_id)>=public.group_capacity(new.caregiver_id)
      then raise exception 'GROUP_FULL'; end if;
  end if;
  begin
    if tg_table_name='family_groups' then
      insert into private.family_occupancy(user_id,group_id,role) values(v_user,new.id,'HOST');
    else
      insert into private.family_occupancy(user_id,group_id,role,relationship_id)
        values(v_user,new.group_id,'MEMBER',new.id);
    end if;
  exception when unique_violation then raise exception 'ALREADY_IN_GROUP'; end;
  return new;
end $$;
drop trigger if exists z342_occupancy on public.family_groups;
create trigger z342_occupancy after insert on public.family_groups for each row execute function private.family_occupancy_insert();
drop trigger if exists z342_occupancy on public.family_relationships;
create trigger z342_occupancy after insert on public.family_relationships for each row execute function private.family_occupancy_insert();

-- Existing fill trigger runs first, validating host/group for legacy null group IDs.
create or replace function private.family_invite_capacity() returns trigger
language plpgsql security definer set search_path='' as $$ begin
  if not exists(select 1 from public.family_groups where id=new.group_id and host_id=new.caregiver_id)
    then raise exception 'INVALID_GROUP'; end if;
  if (select count(*) from private.family_occupancy where group_id=new.group_id)>=public.group_capacity(new.caregiver_id)
    then raise exception 'GROUP_FULL'; end if;
  if new.expires_at<=clock_timestamp() then raise exception 'INVITE_INVALID'; end if;
  return new;
end $$;
drop trigger if exists z342_invite_capacity on public.family_invites;
create trigger z342_invite_capacity before insert on public.family_invites for each row execute function private.family_invite_capacity();

create or replace function public.create_family_group(p_name text) returns uuid
language plpgsql security definer set search_path='' as $$
declare v uuid; begin
  if auth.uid() is null then raise exception using errcode='42501',message='AUTH_REQUIRED'; end if;
  perform pg_advisory_xact_lock(342,1);
  if exists(select 1 from private.family_occupancy where user_id=auth.uid()) then raise exception 'ALREADY_IN_GROUP'; end if;
  if nullif(btrim(p_name),'') is null or char_length(btrim(p_name))>60 then raise exception 'INVALID_GROUP_NAME'; end if;
  insert into public.family_groups(host_id,name) values(auth.uid(),btrim(p_name)) returning id into v;
  return v;
end $$;

create or replace function public.accept_family_invite(invite_token text,patient_relationship text) returns void
language plpgsql security definer set search_path='' as $$
declare i public.family_invites; begin
  if auth.uid() is null then raise exception using errcode='42501',message='AUTH_REQUIRED'; end if;
  perform pg_advisory_xact_lock(342,1);
  select * into i from public.family_invites where token=invite_token for update;
  if not found or i.status<>'pending' or i.expires_at<=clock_timestamp()
    or (i.invitee_id is not null and i.invitee_id<>auth.uid()) then raise exception 'INVITE_INVALID'; end if;
  -- Validate token/recipient before revealing even the caller's occupancy outcome.
  if exists(select 1 from private.family_occupancy where user_id=auth.uid()) then raise exception 'ALREADY_IN_GROUP'; end if;
  perform 1 from public.family_groups where id=i.group_id and host_id=i.caregiver_id for update;
  if not found then raise exception 'INVITE_INVALID'; end if;
  if (select count(*) from private.family_occupancy where group_id=i.group_id)>=public.group_capacity(i.caregiver_id)
    then raise exception 'GROUP_FULL'; end if;
  if nullif(btrim(patient_relationship),'') is null or char_length(patient_relationship)>100 then raise exception 'INVALID_RELATIONSHIP'; end if;
  insert into public.family_relationships(caregiver_id,patient_id,relationship,can_edit,group_id)
    values(i.caregiver_id,auth.uid(),btrim(patient_relationship),true,i.group_id);
  if i.invitee_id is not null then update public.family_invites set status='accepted' where id=i.id; end if;
end $$;

create or replace function public.invite_family_member_by_email(p_email text,p_group uuid default null) returns uuid
language plpgsql security definer set search_path='' as $$
declare g uuid; u uuid; v uuid; begin
  if auth.uid() is null then raise exception using errcode='42501',message='AUTH_REQUIRED'; end if;
  perform pg_advisory_xact_lock(342,1);
  g:=coalesce(p_group,private.default_group(auth.uid()));
  if not exists(select 1 from public.family_groups where id=g and host_id=auth.uid()) then raise exception using errcode='42501',message='INVALID_GROUP'; end if;
  if (select count(*) from private.family_occupancy where group_id=g)>=public.group_capacity(auth.uid()) then raise exception 'GROUP_FULL'; end if;
  select id into u from public.users where lower(email)=lower(btrim(p_email)) and deleted_at is null;
  if u is null then raise exception 'Không tìm thấy tài khoản DrFamilyOi nào với email này.'; end if;
  -- No private group metadata is returned for occupied recipients.
  if exists(select 1 from private.family_occupancy where user_id=u) then raise exception 'ALREADY_IN_GROUP'; end if;
  select id into v from public.family_invites where group_id=g and invitee_id=u and status='pending' and expires_at>clock_timestamp() order by created_at,id limit 1;
  if v is not null then return v; end if;
  insert into public.family_invites(caregiver_id,invitee_id,token,expires_at,group_id)
    values(auth.uid(),u,'DFOI-'||upper(replace(gen_random_uuid()::text,'-','')),clock_timestamp()+interval '7 days',g) returning id into v;
  return v;
end $$;

-- Exact-group API; the old zero-argument helper is disabled, including old clients.
create or replace function public.disband_family_group() returns void
language plpgsql security definer set search_path='' as $$ begin raise exception 'GROUP_ID_REQUIRED'; end $$;
revoke all on function public.disband_family_group() from public,anon,authenticated,service_role;
create or replace function public.disband_family_group(p_group uuid) returns void
language plpgsql security definer set search_path='' as $$ begin
  if auth.uid() is null then raise exception using errcode='42501',message='AUTH_REQUIRED'; end if;
  perform pg_advisory_xact_lock(342,1);
  delete from public.family_groups where id=p_group and host_id=auth.uid();
  if not found then raise exception using errcode='42501',message='INVALID_GROUP'; end if;
  -- Only FK-linked memberships/invites/occupancy are removed. No subscription or ledger writes.
end $$;

-- Legacy leave_requested=true becomes immediate leave. Authenticated identities
-- cannot transfer/change membership. Existing DELETE own-side RLS stays in force.
create or replace function private.family_immediate_leave() returns trigger
language plpgsql security definer set search_path='' as $$ begin
  if new.leave_requested is true then
    delete from public.family_relationships where id=old.id;
    return null;
  end if;
  return new;
end $$;
drop trigger if exists z342_immediate_leave on public.family_relationships;
create trigger z342_immediate_leave before update on public.family_relationships for each row execute function private.family_immediate_leave();

create or replace function private.family_departure_notice() returns trigger
language plpgsql security definer set search_path='' as $$ begin
  perform public.record_notification(old.caregiver_id,'FAMILY_MEMBER_LEFT','Thành viên đã rời nhóm',
    'Một thành viên đã rời nhóm. Quyền chăm sóc của nhóm đã kết thúc.',jsonb_build_object('groupId',old.group_id),null);
  return old;
end $$;
drop trigger if exists z342_departure_notice on public.family_relationships;
create trigger z342_departure_notice after delete on public.family_relationships for each row execute function private.family_departure_notice();

-- Joined and hosted reads use one capacity contract. No caller-supplied user ID.
create or replace function public.my_family_context() returns jsonb
language sql stable security definer set search_path='' as $$
  select jsonb_build_object('id',g.id,'name',g.name,'host_id',g.host_id,
    'role',o.role,'capacity',public.group_capacity(g.host_id),'member_count',
    (select count(*) from private.family_occupancy x where x.group_id=g.id))
  from private.family_occupancy o join public.family_groups g on g.id=o.group_id where o.user_id=auth.uid();
$$;
-- Recheck a claimed notification immediately before delivery. Delayed messages
-- carry generic copy; opening them still requires current medication/health RLS.
create or replace function public.family_alert_target(p_caregiver uuid,p_patient uuid,p_log uuid) returns text
language sql stable security definer set search_path='' as $$
  select u.fcm_token::text from public.users u
  where u.id=p_caregiver and u.deleted_at is null and private.member_active(p_caregiver,p_patient)
    and exists(select 1 from public.medication_logs l join public.medication_schedules s on s.id=l.schedule_id
      join public.medication_plans p on p.id=s.plan_id where l.id=p_log and p.patient_id=p_patient);
$$;
revoke all on function public.family_alert_target(uuid,uuid,uuid) from public,anon,authenticated;
grant execute on function public.family_alert_target(uuid,uuid,uuid) to service_role;

create or replace function private.family_notification_visible(p_type text,p_data jsonb) returns boolean
language plpgsql stable security definer set search_path='' as $$ begin
  if p_type<>'MISSED_DOSE' then return true; end if;
  if coalesce(p_data->>'patientId','') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then return false; end if;
  return private.can_access_patient((p_data->>'patientId')::uuid);
end $$;
revoke all on function private.family_notification_visible(text,jsonb) from public,anon;
grant execute on function private.family_notification_visible(text,jsonb) to authenticated;
drop policy if exists dfoi342_departed_alerts on public.notifications;
create policy dfoi342_departed_alerts on public.notifications as restrictive for select to authenticated
  using (private.family_notification_visible(type,data));
revoke all on function public.my_family_context(),public.disband_family_group(uuid) from public,anon;
grant execute on function public.my_family_context(),public.disband_family_group(uuid) to authenticated;
-- Revoke default PUBLIC execution on every new internal helper (including future direct calls).
revoke all on function private.family_write_lock(),private.family_identity_guard(),
  private.family_occupancy_insert(),private.family_invite_capacity(),private.family_immediate_leave(),
  private.family_departure_notice() from public,anon,authenticated,service_role;
notify pgrst,'reload schema';
commit;
