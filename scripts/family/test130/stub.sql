do $$ begin create role anon; create role authenticated; create role service_role; exception when duplicate_object then null; end $$;
create schema auth; create schema private;
grant usage on schema private, auth, public to authenticated;
create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.sub', true), '')::uuid $$;
create function auth.role() returns text language sql stable as $$ select 'authenticated' $$;
grant execute on function auth.uid(), auth.role() to authenticated;

create table public.users(id uuid primary key, email text, full_name text, avatar_url text, deleted_at timestamptz);
create table public.family_groups(id uuid primary key default gen_random_uuid(), host_id uuid not null references public.users, name text, created_at timestamptz default now());
create table public.family_relationships(id uuid primary key default gen_random_uuid(), caregiver_id uuid, patient_id uuid, relationship varchar, can_edit bool default true, created_at timestamptz default now(), leave_requested bool default false, group_id uuid, section varchar);
create table public.family_invites(id uuid primary key default gen_random_uuid(), caregiver_id uuid, token varchar unique, status varchar default 'pending', expires_at timestamptz, created_at timestamptz default now(), invitee_id uuid, group_id uuid);
create view private.family_occupancy as
  select host_id user_id, id group_id, 'HOST'::text role, null::uuid relationship_id from public.family_groups
  union all select patient_id, group_id, 'MEMBER', id from public.family_relationships;
create function public.group_capacity(uuid) returns int language sql as $$ select 6 $$;

-- live bodies (095)
CREATE OR REPLACE FUNCTION private.member_active(p_host uuid, p_member uuid) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $function$
  select exists(select 1 from public.family_relationships r join public.family_groups g
    on g.id=r.group_id and g.host_id=r.caregiver_id where r.caregiver_id=p_host and r.patient_id=p_member); $function$;
CREATE OR REPLACE FUNCTION private.default_group(p_host uuid) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $function$
declare v uuid; begin
  if exists(select 1 from private.family_occupancy where user_id=p_host and role<>'HOST') then raise exception 'ALREADY_IN_GROUP'; end if;
  select id into v from public.family_groups where host_id=p_host;
  if v is null then insert into public.family_groups(host_id,name) values(p_host,'Gia đình của tôi') returning id into v; end if;
  return v; end $function$;
CREATE OR REPLACE FUNCTION private.family_group_fill() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $function$
begin
  if new.group_id is null then new.group_id := private.default_group(new.caregiver_id);
  elsif not exists (select 1 from public.family_groups g where g.id = new.group_id and g.host_id = new.caregiver_id) then
    raise exception using errcode = '42501', message = 'Nhóm không thuộc chủ nhóm này.'; end if;
  return new; end; $function$;
CREATE OR REPLACE FUNCTION private.family_invite_capacity() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $function$ begin
  if not exists(select 1 from public.family_groups where id=new.group_id and host_id=new.caregiver_id) then raise exception 'INVALID_GROUP'; end if;
  if (select count(*) from private.family_occupancy where group_id=new.group_id)>=public.group_capacity(new.caregiver_id) then raise exception 'GROUP_FULL'; end if;
  if new.expires_at<=clock_timestamp() then raise exception 'INVITE_INVALID'; end if;
  return new; end $function$;
create trigger family_invites_group before insert on public.family_invites for each row execute function private.family_group_fill();
create trigger z342_invite_capacity before insert on public.family_invites for each row execute function private.family_invite_capacity();
create function private.can_access_patient(p_patient uuid) returns boolean language sql as $$ select false $$;
create function private.can_edit_patient(p_patient uuid) returns boolean language sql as $$ select false $$;
create function private.caregiver_of(p_patient_folder text, p_need_edit boolean) returns boolean language sql as $$ select false $$;
create function public.get_accessible_patients() returns table(patient_id uuid, display_name text, avatar_url text, relationship text, can_edit boolean, is_self boolean) language sql as $$ select null::uuid,null,null,null,null::bool,null::bool where false $$;
create function public.my_family_context() returns jsonb language sql as $$ select null::jsonb $$;
create function public.invite_family_member_by_email(p_email text, p_group uuid default null) returns uuid language sql as $$ select null::uuid $$;

alter table public.family_invites enable row level security;
create policy "invites caregiver read" on public.family_invites for select to authenticated using ((select auth.uid()) = caregiver_id);
create policy "invites caregiver revoke" on public.family_invites for update to authenticated using ((select auth.uid()) = caregiver_id) with check ((select auth.uid()) = caregiver_id and status='revoked');
grant select (invitee_id,created_at,expires_at,group_id,status,id,token,caregiver_id) on public.family_invites to authenticated;
grant update (status) on public.family_invites to authenticated;
grant select on public.family_relationships, public.family_groups, public.users to authenticated;

create table public.medication_plans(id serial primary key, patient_id uuid, name text);
alter table public.medication_plans enable row level security;
create policy "plans read accessible" on public.medication_plans for select to authenticated using (private.can_access_patient(patient_id));
create policy "plans write editable" on public.medication_plans for all to authenticated using (private.can_edit_patient(patient_id)) with check (private.can_edit_patient(patient_id));
grant all on public.medication_plans to authenticated; grant usage on sequence medication_plans_id_seq to authenticated;

-- data: host H, members A (deputy-to-be), B (can_edit), C (can_edit false); outsider X hosting own group with member Y
insert into public.users(id,email,full_name) values
 ('00000000-0000-0000-0000-0000000000a1','h@x','Host'),('00000000-0000-0000-0000-0000000000a2','a@x','A'),
 ('00000000-0000-0000-0000-0000000000a3','b@x','B'),('00000000-0000-0000-0000-0000000000a4','c@x','C'),
 ('00000000-0000-0000-0000-0000000000a5','x@x','X'),('00000000-0000-0000-0000-0000000000a6','y@x','Y'),
 ('00000000-0000-0000-0000-0000000000a7','new@x','New');
insert into public.family_groups(id,host_id,name) values ('00000000-0000-0000-0000-0000000000b1','00000000-0000-0000-0000-0000000000a1','G1'),('00000000-0000-0000-0000-0000000000b2','00000000-0000-0000-0000-0000000000a5','G2');
insert into public.family_relationships(id,caregiver_id,patient_id,relationship,can_edit,group_id) values
 ('00000000-0000-0000-0000-0000000000c2','00000000-0000-0000-0000-0000000000a1','00000000-0000-0000-0000-0000000000a2','Con',true,'00000000-0000-0000-0000-0000000000b1'),
 ('00000000-0000-0000-0000-0000000000c3','00000000-0000-0000-0000-0000000000a1','00000000-0000-0000-0000-0000000000a3','Bố',true,'00000000-0000-0000-0000-0000000000b1'),
 ('00000000-0000-0000-0000-0000000000c4','00000000-0000-0000-0000-0000000000a1','00000000-0000-0000-0000-0000000000a4','Mẹ',false,'00000000-0000-0000-0000-0000000000b1'),
 ('00000000-0000-0000-0000-0000000000c6','00000000-0000-0000-0000-0000000000a5','00000000-0000-0000-0000-0000000000a6','Con',true,'00000000-0000-0000-0000-0000000000b2');
insert into public.medication_plans(patient_id,name) values ('00000000-0000-0000-0000-0000000000a1','host med'),('00000000-0000-0000-0000-0000000000a3','B med'),('00000000-0000-0000-0000-0000000000a4','C med'),('00000000-0000-0000-0000-0000000000a6','Y med');
