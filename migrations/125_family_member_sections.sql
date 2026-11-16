-- 125_family_member_sections.sql — optional member sections in the single family group (Fu, 16/11/2026).
-- APPLIED on live 16/11/2026 (approved by Fu). Safe to run before or after the app that uses it: without this file the app shows one flat
-- member list, exactly as before. Re-runnable (`if not exists` / `create or replace`).
--
-- The host may tag each member with a free-text section ("Nhà nội", "Nhà ngoại", "Người lớn", "Trẻ em", ...)
-- purely to group the member list. A section has no effect on access, quota or notifications.
--   * `family_relationships.section`: null = no section ("Chung"), otherwise 1–40 trimmed characters.
--   * `set_family_member_section(p_rel, p_section)` (authenticated): only the host of the member's group;
--     anyone else gets 42501 (PostgREST 403). Blank or null clears the section.
--   * `family_member_sections()` (authenticated): (rel_id, section) for every member of the caller's own
--     group, host or member alike (private.family_occupancy from 095). Outside a group it returns nothing.
-- Clients never write the column directly: it is not added to any column grant.

begin;

alter table public.family_relationships add column if not exists section varchar(40);

do $$ begin
  alter table public.family_relationships
    add constraint family_relationships_section_shape
    check (section is null or (section = btrim(section) and char_length(section) between 1 and 40));
exception when duplicate_object then null;
end $$;

create or replace function public.set_family_member_section(p_rel uuid, p_section text)
returns void
language plpgsql security definer set search_path = '' as $$
declare v_section text := nullif(btrim(coalesce(p_section, '')), '');
begin
  if auth.uid() is null then raise exception using errcode = '42501', message = 'AUTH_REQUIRED'; end if;
  if char_length(v_section) > 40 then raise exception 'invalid: section too long'; end if;
  update public.family_relationships r
     set section = v_section
    from public.family_groups g
   where r.id = p_rel and g.id = r.group_id and g.host_id = auth.uid();
  if not found then raise exception using errcode = '42501', message = 'forbidden: not the host of this member'; end if;
end $$;

create or replace function public.family_member_sections()
returns table(rel_id uuid, section text)
language sql stable security definer set search_path = '' as $$
  select r.id, r.section::text
    from public.family_relationships r
    join private.family_occupancy o on o.group_id = r.group_id
   where o.user_id = auth.uid();
$$;

revoke execute on function public.set_family_member_section(uuid, text) from public, anon;
revoke execute on function public.family_member_sections() from public, anon;
grant execute on function public.set_family_member_section(uuid, text) to authenticated, service_role;
grant execute on function public.family_member_sections() to authenticated, service_role;

commit;

-- Check (SQL editor has no auth.uid(), so both functions act as an anonymous caller there):
--   select column_name, data_type from information_schema.columns
--    where table_name = 'family_relationships' and column_name = 'section';        → 1 row, character varying
--   select count(*) from public.family_member_sections();                            → 0
--   select public.set_family_member_section(gen_random_uuid(), 'Nhà nội');            → ERROR 42501 AUTH_REQUIRED
-- With a host JWT: rpc('set_family_member_section', {p_rel, p_section: 'Nhà nội'}) then
-- rpc('family_member_sections') returns that row; with a member JWT the set call is 403.
-- Remove: drop function public.family_member_sections(); drop function public.set_family_member_section(uuid, text);
--         alter table public.family_relationships drop column section;
