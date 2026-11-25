-- 130_family_deputy (DFOI-439, Fu 18/11/2026): the host can make one or more members "phó nhóm" (deputy).
--
-- A deputy, while still an active member of the group, may:
--   * view the medication plans, schedules, logs and prescription photos of the OTHER members of the group
--     (private.can_access_patient / private.caregiver_of), the same way the host does;
--   * add and edit medication for those members when the host's relationship row allows editing
--     (can_edit = true — private.can_edit_patient);
--   * invite people into the host's group (code/QR via create_family_invite_code, email via
--     invite_family_member_by_email) and revoke pending invites of that group.
-- Host-only, unchanged: grant/revoke deputy (set_family_deputy), remove members, member sections, plan
-- feature switches (AI / plan calls), group name, missed-dose minutes, disband. The deputy never gets the
-- host's own health data (the host has no family_relationships row as a patient).
--
-- Invites stay owned by the host (family_invites.caregiver_id = host_id: capacity, accept and preview are
-- unchanged); invited_by records who actually sent it so the BE push (POST /family/invites/{id}/notify)
-- can accept the deputy as caller.
--
-- Client writes: family_relationships only has UPDATE(leave_requested) for authenticated (045/095), so
-- is_deputy can only change through set_family_deputy. Safe to re-run.
-- Run after 095 and 125. No BE deploy needed for the DB part; BE notify for deputy invites needs BE PR.

alter table public.family_relationships add column if not exists is_deputy boolean not null default false;
alter table public.family_invites add column if not exists invited_by uuid references public.users(id) on delete set null;
grant select (is_deputy) on public.family_relationships to authenticated;
grant select (invited_by) on public.family_invites to authenticated;

-- Group in which p_user is an active deputy, or null.
create or replace function private.deputy_group(p_user uuid)
returns uuid language sql stable security definer set search_path to '' as $$
  select r.group_id from public.family_relationships r
    join public.family_groups g on g.id = r.group_id and g.host_id = r.caregiver_id
   where r.patient_id = p_user and r.is_deputy is true and g.host_id <> p_user
   order by r.created_at, r.id limit 1;
$$;
revoke all on function private.deputy_group(uuid) from public, anon;

-- True when the caller is an active deputy of the group holding p_patient as a member (never the deputy
-- themself — that is covered by p_patient = auth.uid()). p_need_edit also requires the host's can_edit.
create or replace function private.deputy_of(p_patient uuid, p_need_edit boolean)
returns boolean language sql stable security definer set search_path to '' as $$
  select p_patient is not null and auth.uid() is not null and p_patient <> auth.uid() and exists (
    select 1 from public.family_relationships t
     where t.patient_id = p_patient
       and t.group_id = private.deputy_group(auth.uid())
       and (not p_need_edit or t.can_edit is true)
       and private.member_active(t.caregiver_id, t.patient_id));
$$;
revoke all on function private.deputy_of(uuid, boolean) from public, anon;

create or replace function private.can_access_patient(p_patient uuid)
returns boolean language sql stable security definer set search_path to '' as $$
  select p_patient is not null and auth.uid() is not null and (
    p_patient = auth.uid() or exists (
      select 1 from public.family_relationships fr
       where fr.patient_id = p_patient and fr.caregiver_id = auth.uid()
         and private.member_active(fr.caregiver_id, fr.patient_id))
    or private.deputy_of(p_patient, false));
$$;

create or replace function private.can_edit_patient(p_patient uuid)
returns boolean language sql stable security definer set search_path to '' as $$
  select p_patient is not null and auth.uid() is not null and (
    p_patient = auth.uid() or exists (
      select 1 from public.family_relationships fr
       where fr.patient_id = p_patient and fr.caregiver_id = auth.uid() and fr.can_edit is true
         and private.member_active(fr.caregiver_id, fr.patient_id))
    or private.deputy_of(p_patient, true));
$$;

-- Storage (prescriptions bucket): folder name is the patient uuid.
create or replace function private.caregiver_of(p_patient_folder text, p_need_edit boolean)
returns boolean language sql stable security definer set search_path to '' as $$
  select exists (
    select 1 from public.family_relationships fr
     where fr.patient_id::text = p_patient_folder and fr.caregiver_id = (select auth.uid())
       and (not p_need_edit or fr.can_edit)
       and private.member_active(fr.caregiver_id, fr.patient_id))
  or exists (
    select 1 from public.family_relationships t
     where t.patient_id::text = p_patient_folder and t.patient_id <> (select auth.uid())
       and t.group_id = private.deputy_group((select auth.uid()))
       and (not p_need_edit or t.can_edit)
       and private.member_active(t.caregiver_id, t.patient_id));
$$;

-- Medication owners the caller may see: self, members of a hosted group, and (deputy) the other members.
create or replace function public.get_accessible_patients()
returns table(patient_id uuid, display_name text, avatar_url text, relationship text, can_edit boolean, is_self boolean)
language sql stable security definer set search_path to '' as $$
  select u.id, coalesce(nullif(u.full_name, ''), u.email)::text, u.avatar_url::text,
         'Bản thân'::text, true, true
    from public.users u
   where u.id = auth.uid() and u.deleted_at is null
  union all
  select u.id, coalesce(nullif(u.full_name, ''), u.email)::text, u.avatar_url::text,
         fr.relationship::text, fr.can_edit, false
    from public.family_relationships fr
    join public.users u on u.id = fr.patient_id
   where fr.caregiver_id = auth.uid() and fr.patient_id <> auth.uid() and u.deleted_at is null
     and private.member_active(fr.caregiver_id, fr.patient_id)
  union all
  select u.id, coalesce(nullif(u.full_name, ''), u.email)::text, u.avatar_url::text,
         fr.relationship::text, fr.can_edit, false
    from public.family_relationships fr
    join public.users u on u.id = fr.patient_id
   where fr.group_id = private.deputy_group(auth.uid()) and fr.patient_id <> auth.uid()
     and u.deleted_at is null and private.member_active(fr.caregiver_id, fr.patient_id)
  order by 6 desc, 2;
$$;

-- Adds is_deputy to the caller's context (role stays HOST/MEMBER from family_occupancy).
create or replace function public.my_family_context()
returns jsonb language sql stable security definer set search_path to '' as $$
  select jsonb_build_object('id', g.id, 'name', g.name, 'host_id', g.host_id,
    'role', o.role, 'capacity', public.group_capacity(g.host_id), 'member_count',
    (select count(*) from private.family_occupancy x where x.group_id = g.id),
    'is_deputy', private.deputy_group(auth.uid()) is not distinct from g.id and o.role <> 'HOST')
  from private.family_occupancy o join public.family_groups g on g.id = o.group_id where o.user_id = auth.uid();
$$;

-- Relationship ids of the deputies in the caller's group (any member may read who the deputies are).
create or replace function public.family_deputies()
returns table(rel_id uuid)
language sql stable security definer set search_path to '' as $$
  select r.id from public.family_relationships r
    join private.family_occupancy o on o.group_id = r.group_id
   where o.user_id = auth.uid() and r.is_deputy is true;
$$;
revoke all on function public.family_deputies() from public, anon;
grant execute on function public.family_deputies() to authenticated;

-- Host only: grant or revoke deputy for one member row of their own group.
create or replace function public.set_family_deputy(p_rel uuid, p_deputy boolean)
returns void language plpgsql security definer set search_path to '' as $$
begin
  if auth.uid() is null then raise exception using errcode = '42501', message = 'AUTH_REQUIRED'; end if;
  if p_deputy is null then raise exception 'invalid: deputy' using errcode = '22023'; end if;
  update public.family_relationships r
     set is_deputy = p_deputy
    from public.family_groups g
   where r.id = p_rel and g.id = r.group_id and g.host_id = auth.uid() and r.patient_id <> g.host_id;
  if not found then raise exception using errcode = '42501', message = 'forbidden: host only'; end if;
end $$;
revoke all on function public.set_family_deputy(uuid, boolean) from public, anon;
grant execute on function public.set_family_deputy(uuid, boolean) to authenticated;

-- Host or deputy: the group the caller may invite into, with its host. Raises 42501 otherwise.
create or replace function private.invite_target(p_group uuid, out o_group uuid, out o_host uuid)
language plpgsql stable security definer set search_path to '' as $$
begin
  select g.id, g.host_id into o_group, o_host from public.family_groups g
   where g.id = coalesce(p_group, private.deputy_group(auth.uid()),
                         (select h.id from public.family_groups h where h.host_id = auth.uid() limit 1))
     and (g.host_id = auth.uid() or g.id = private.deputy_group(auth.uid()));
  if o_group is null then raise exception using errcode = '42501', message = 'INVALID_GROUP'; end if;
end $$;
revoke all on function private.invite_target(uuid) from public, anon;

-- Code/QR invite for host or deputy. The token comes from the app (DFOI- + 10 chars of A-Z0-9, the same
-- generator as before), lives 24 h. Same capacity check as the insert trigger (family_invite_capacity).
create or replace function public.create_family_invite_code(p_token text, p_group uuid default null)
returns public.family_invites language plpgsql security definer set search_path to '' as $$
declare t record; v public.family_invites;
begin
  if auth.uid() is null then raise exception using errcode = '42501', message = 'AUTH_REQUIRED'; end if;
  if p_token is null or p_token !~ '^DFOI-[A-Z0-9]{10}$' then raise exception 'invalid: token' using errcode = '22023'; end if;
  perform pg_advisory_xact_lock(342, 1);
  t := private.invite_target(p_group);
  insert into public.family_invites(caregiver_id, invited_by, token, expires_at, group_id)
    values (t.o_host, auth.uid(), p_token, clock_timestamp() + interval '24 hours', t.o_group)
    returning * into v;
  return v;
end $$;
revoke all on function public.create_family_invite_code(text, uuid) from public, anon;
grant execute on function public.create_family_invite_code(text, uuid) to authenticated;

-- 095 body, now for host or deputy: the invite belongs to the host, invited_by is the caller.
create or replace function public.invite_family_member_by_email(p_email text, p_group uuid default null)
returns uuid language plpgsql security definer set search_path to '' as $$
declare t record; u uuid; v uuid; begin
  if auth.uid() is null then raise exception using errcode='42501',message='AUTH_REQUIRED'; end if;
  perform pg_advisory_xact_lock(342,1);
  if p_group is null and private.deputy_group(auth.uid()) is null then
    perform private.default_group(auth.uid()); -- host with no group yet: same as before
  end if;
  t := private.invite_target(p_group);
  if (select count(*) from private.family_occupancy where group_id=t.o_group)>=public.group_capacity(t.o_host) then raise exception 'GROUP_FULL'; end if;
  select id into u from public.users where lower(email)=lower(btrim(p_email)) and deleted_at is null;
  if u is null then raise exception 'Không tìm thấy tài khoản DrFamilyOi nào với email này.'; end if;
  -- No private group metadata is returned for occupied recipients.
  if exists(select 1 from private.family_occupancy where user_id=u) then raise exception 'ALREADY_IN_GROUP'; end if;
  select id into v from public.family_invites where group_id=t.o_group and invitee_id=u and status='pending' and expires_at>clock_timestamp() order by created_at,id limit 1;
  if v is not null then return v; end if;
  insert into public.family_invites(caregiver_id,invited_by,invitee_id,token,expires_at,group_id)
    values(t.o_host,auth.uid(),u,'DFOI-'||upper(replace(gen_random_uuid()::text,'-','')),clock_timestamp()+interval '7 days',t.o_group) returning id into v;
  return v;
end $$;

-- Deputies read and revoke the pending invites of their group (the host keeps "invites caregiver *").
drop policy if exists "invites deputy read" on public.family_invites;
create policy "invites deputy read" on public.family_invites for select to authenticated
  using (group_id = private.deputy_group((select auth.uid())));
drop policy if exists "invites deputy revoke" on public.family_invites;
create policy "invites deputy revoke" on public.family_invites for update to authenticated
  using (group_id = private.deputy_group((select auth.uid())))
  with check (group_id = private.deputy_group((select auth.uid())) and status = 'revoked');

-- RLS policies call these as the caller.
grant execute on function private.deputy_group(uuid) to authenticated;
grant execute on function private.deputy_of(uuid, boolean) to authenticated;

-- Check (needs real JWTs; the SQL editor has no auth.uid()):
--   host:    select set_family_deputy('<member rel id>', true);           -- ok
--   member:  select set_family_deputy('<other rel id>', true);            -- 42501
--   deputy:  select * from get_accessible_patients();                     -- self + other members, not host
--   deputy:  select create_family_invite_code('DFOI-ABCDEFGHJK');         -- row with caregiver_id = host
--   deputy:  select private.can_edit_patient('<other member id>');        -- = that member's can_edit
--   revoked: select set_family_deputy('<rel id>', false); then the old deputy reads [] from medication_plans
--            of other members.
--   select count(*) from public.family_relationships where is_deputy;    -- 0 right after running
-- Undo:
--   drop policy "invites deputy read" on public.family_invites; drop policy "invites deputy revoke" on public.family_invites;
--   drop function public.set_family_deputy(uuid, boolean), public.family_deputies(), public.create_family_invite_code(text, uuid);
--   re-run the 095 bodies of can_access_patient, can_edit_patient, caregiver_of, get_accessible_patients,
--   my_family_context, invite_family_member_by_email; then drop private.invite_target, deputy_of, deputy_group
--   and the two columns.
