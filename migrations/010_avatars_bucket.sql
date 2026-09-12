-- 010 · The avatars bucket.
--
-- WHAT THIS IS FOR
-- 004 wrote the policies for storage.objects but never created the buckets —
-- they were made by hand in the dashboard, which means a fresh project has the
-- policies and no bucket to apply them to. This is the missing half.
--
-- WHY `public = true` MATTERS, AND WHY ONLY HERE
-- S08 stores the upload's URL in users.avatar_url and every screen renders it
-- with a plain Image.network. That only works on a public bucket. A private one
-- would need a signed URL, which expires — and a column holding an expired URL
-- is worse than no column.
--
-- The other two buckets must NOT get this treatment. certificates holds licence
-- scans and prescriptions holds photographs of people's medication; public
-- means anyone holding the URL reads them without logging in. They stay private
-- and are read through signed URLs at the moment they are shown.
--
-- WHAT PUBLIC DOES NOT DO
-- It opens reads, nothing else. Uploads are still refused unless
-- "avatars write own folder" from 004 exists, so run 004 first — a bucket that
-- is public but has no write policy fails every upload with a permission error
-- that says nothing about the cause.
--
-- SIZE AND TYPE
-- The client already shrinks to maxWidth 800 / quality 85, which lands around
-- 100–200 KB. The 5 MB ceiling is not for that path; it is for anyone reaching
-- the bucket some other way. The mime list is what image_picker can hand us.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('avatars', 'avatars', true, 5242880,
        array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update
  set public             = true,
      file_size_limit    = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

-- The other two, created here so a fresh project has all three. Private, and
-- the on-conflict branch deliberately does not touch `public`: if someone had a
-- reason to change one of these, re-running a migration must not undo it.
insert into storage.buckets (id, name, public, file_size_limit)
values ('certificates', 'certificates', false, 10485760),
       ('prescriptions', 'prescriptions', false, 10485760)
on conflict (id) do nothing;

-- ---------------------------------------------------------------------------
-- CHECK
--
-- avatars public, the other two not:
--   select id, public, file_size_limit from storage.buckets
--    where id in ('avatars', 'certificates', 'prescriptions') order by id;
--
-- And the half that actually allows the upload — 2 rows, or 004 has not run:
--   select policyname, cmd from pg_policies
--    where tablename = 'objects' and policyname like 'avatars%';
