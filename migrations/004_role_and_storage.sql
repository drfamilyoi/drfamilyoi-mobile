-- 004_role_and_storage.sql — two holes that are ours to close.
-- Run in: Supabase Dashboard → SQL Editor. Idempotent; safe to re-run.
--
--   1. users.role was self-writable → any user could become a PHARMACIST.
--   2. storage.objects had zero policies → no upload could succeed anywhere.
--
-- The 14 tables still sitting at RLS-on/zero-policies are NOT touched here;
-- they belong to the feature owners. Draft shapes are in 005_feature_policies.sql.

begin;

-- ---------------------------------------------------------------------------
-- 1. users.role — privilege escalation left open by 001.
--
-- "users update own" (001) is row-level, so it covered every column of the row,
-- including `role`. A user could PATCH their own row to role = 'PHARMACIST' and
-- pick up whatever a pharmacist is trusted with. Column grants are the fix; they
-- AND with RLS, so the row filter still applies on top.
--
-- Also fences off rating_avg / rating_count (self-review) and deleted_at
-- (undeleting yourself). email is not here on purpose: it is changed through
-- auth.updateUser and mirrored down by the 001 trigger, never written directly.
revoke update on public.users from authenticated;
grant update (full_name, phone, address, avatar_url, fcm_token, updated_at)
  on public.users to authenticated;

-- ---------------------------------------------------------------------------
-- 2. Caregiver lookup for the storage policies below.
--
-- Lives in `private`, not `public`: PostgREST only exposes configured schemas,
-- so this cannot be reached as an RPC endpoint.
--
-- SECURITY DEFINER matters here and is not decoration. family_relationships is
-- itself RLS-on with zero policies, so an inline `exists (select ... from
-- family_relationships)` inside a policy would run as the caller, match nothing,
-- and the caregiver branch would be silently dead while looking correct. This
-- reads it as owner, so the storage rules work now and do not quietly change
-- meaning when someone finally adds policies to that table.
create schema if not exists private;
revoke all on schema private from public;
grant usage on schema private to authenticated;

create or replace function private.caregiver_of(p_patient_folder text, p_need_edit boolean)
returns boolean language sql stable security definer set search_path = '' as $fn$
  select exists (
    select 1 from public.family_relationships fr
    where fr.patient_id::text = p_patient_folder
      and fr.caregiver_id = (select auth.uid())
      and (not p_need_edit or fr.can_edit)
  );
$fn$;

grant execute on function private.caregiver_of(text, boolean) to authenticated;

commit;

-- ---------------------------------------------------------------------------
-- 3. storage.objects — zero policies, three buckets, so no upload could succeed
-- anywhere today. A bucket being "public" only opens reads; INSERT is still RLS.
--
-- Convention for all three buckets: the first path segment is the owning user's
-- uuid, e.g. `avatars/<uid>/photo.jpg`. The client must upload to that path.
--
-- Every comparison is text-to-text, with the ::text cast on the COLUMN and
-- never on the path. Casting a folder name to uuid would throw on any object
-- someone uploaded under a non-uuid prefix and take the whole query down.
--
-- Own transaction: on some projects the SQL editor role does not own
-- storage.objects, and that failure must not roll back section 1.
begin;

drop policy if exists "avatars read all" on storage.objects;
create policy "avatars read all" on storage.objects
  for select to authenticated
  using ( bucket_id = 'avatars' );

drop policy if exists "avatars write own folder" on storage.objects;
create policy "avatars write own folder" on storage.objects
  for all to authenticated
  using ( bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text )
  with check ( bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text );

-- Certificates are a pharmacist's own licence scans: nobody else reads them
-- from the client. Admin review happens server-side on service_role.
drop policy if exists "certificates own folder" on storage.objects;
create policy "certificates own folder" on storage.objects
  for all to authenticated
  using ( bucket_id = 'certificates' and (storage.foldername(name))[1] = (select auth.uid())::text )
  with check ( bucket_id = 'certificates' and (storage.foldername(name))[1] = (select auth.uid())::text );

-- Prescription images: the patient, plus any caregiver they linked. Read by the
-- access rule, write by the edit rule (can_edit on the link).
drop policy if exists "prescriptions read accessible" on storage.objects;
create policy "prescriptions read accessible" on storage.objects
  for select to authenticated
  using (
    bucket_id = 'prescriptions'
    and (
      (storage.foldername(name))[1] = (select auth.uid())::text
      or private.caregiver_of((storage.foldername(name))[1], false)
    )
  );

drop policy if exists "prescriptions write editable" on storage.objects;
create policy "prescriptions write editable" on storage.objects
  for all to authenticated
  using (
    bucket_id = 'prescriptions'
    and (
      (storage.foldername(name))[1] = (select auth.uid())::text
      or private.caregiver_of((storage.foldername(name))[1], true)
    )
  )
  with check (
    bucket_id = 'prescriptions'
    and (
      (storage.foldername(name))[1] = (select auth.uid())::text
      or private.caregiver_of((storage.foldername(name))[1], true)
    )
  );

commit;

-- ---------------------------------------------------------------------------
-- 4. Indexes for the columns caregiver_of() filters on. Without these the
-- lookup is a seq scan on every prescription image read.
begin;
create index if not exists family_relationships_caregiver_id_idx on public.family_relationships (caregiver_id);
create index if not exists family_relationships_patient_id_idx   on public.family_relationships (patient_id);
commit;

-- ---------------------------------------------------------------------------
-- If section 3 fails with "must be owner of table objects", the SQL editor role
-- lacks storage ownership on this project — create those four in the dashboard
-- under Storage → Policies instead. Sections 1, 2 and 4 are unaffected.
--
-- Verify the escalation is closed (expect exactly the six granted columns):
--
--   select column_name, privilege_type
--     from information_schema.column_privileges
--    where table_name = 'users' and grantee = 'authenticated'
--      and privilege_type = 'UPDATE'
--    order by 1;
--
-- Verify storage (expect 5 rows):
--
--   select polname from pg_policy
--    where polrelid = 'storage.objects'::regclass order by 1;
