-- DFOI-441/442. Preserve accounts and dependent records. Apply before deploying
-- the corresponding application form and Admin review. No account or history is deleted.
begin;

alter table public.pharmacist_applications
  add column pharmacy_name text,
  add column pharmacy_address text,
  add column pharmacy_phone text,
  add column pharmacy_gpp_number text,
  add column pharmacy_logo_path text;

create table public.pharmacies (
  id uuid primary key default gen_random_uuid(),
  pharmacist_id uuid not null unique references public.pharmacist_profiles(user_id) on delete cascade,
  name text,
  address text,
  phone text,
  gpp_number text,
  logo_path text,
  needs_admin_details boolean generated always as (
    nullif(btrim(name), '') is null or nullif(btrim(address), '') is null
    or nullif(btrim(phone), '') is null or nullif(btrim(gpp_number), '') is null
    or nullif(btrim(logo_path), '') is null
  ) stored
);

alter table public.pharmacies enable row level security;
revoke all on table public.pharmacies from public, anon, authenticated;
grant select on table public.pharmacies to authenticated;
grant select, insert, update, delete on table public.pharmacies to service_role;
create policy pharmacies_read_own on public.pharmacies for select to authenticated
  using (pharmacist_id = (select auth.uid()));

revoke update (workplace) on public.pharmacist_profiles from authenticated;

insert into public.pharmacies (pharmacist_id, name)
select user_id, nullif(btrim(workplace), '') from public.pharmacist_profiles;

-- All approval paths create or update the profile. Attach the pharmacy in that
-- same transaction. Existing approved rows and subsequent Admin edits survive.
create function private.attach_pharmacist_pharmacy() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.pharmacies (pharmacist_id, name, address, phone, gpp_number, logo_path)
  select new.user_id, coalesce(a.pharmacy_name, nullif(btrim(new.workplace), '')),
         a.pharmacy_address, a.pharmacy_phone, a.pharmacy_gpp_number, a.pharmacy_logo_path
    from (select 1) as profile
    left join public.pharmacist_applications a on a.id = new.application_id and a.user_id = new.user_id
  on conflict (pharmacist_id) do nothing;
  return new;
end;
$$;
revoke all on function private.attach_pharmacist_pharmacy() from public, anon, authenticated;
create trigger pharmacist_profile_attach_pharmacy after insert on public.pharmacist_profiles
  for each row execute function private.attach_pharmacist_pharmacy();

create function private.validate_pharmacy_application() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if nullif(btrim(new.pharmacy_name), '') is null
    or nullif(btrim(new.pharmacy_address), '') is null
    or nullif(btrim(new.pharmacy_phone), '') is null
    or nullif(btrim(new.pharmacy_gpp_number), '') is null
    or not coalesce(new.pharmacy_logo_path like new.user_id::text || '/pharmacy-logo-%', false)
    or not exists (select 1 from storage.objects
                   where bucket_id = 'pharmacist-docs' and name = new.pharmacy_logo_path) then
    raise exception 'pharmacy declaration is required' using errcode = '23514';
  end if;
  if length(new.pharmacy_name) > 150 or length(new.pharmacy_address) > 300
     or length(new.pharmacy_gpp_number) > 80
     or new.pharmacy_phone !~ '^\+?[0-9][0-9 .()-]{6,24}$' then
    raise exception 'invalid pharmacy declaration' using errcode = '23514';
  end if;
  return new;
end;
$$;
revoke all on function private.validate_pharmacy_application() from public, anon, authenticated;
create trigger application_validate_pharmacy_insert before insert on public.pharmacist_applications
  for each row execute function private.validate_pharmacy_application();
create trigger application_validate_pharmacy_resubmit before update on public.pharmacist_applications
  for each row when (old.status = 'CHANGES_REQUESTED' and new.status = 'PENDING')
  execute function private.validate_pharmacy_application();

notify pgrst, 'reload schema';
commit;

-- Verify: zero profiles without a pharmacy. Unique pharmacist_id prohibits duplicates.
-- select count(*) from public.pharmacist_profiles p left join public.pharmacies f
--   on f.pharmacist_id = p.user_id where f.id is null;
