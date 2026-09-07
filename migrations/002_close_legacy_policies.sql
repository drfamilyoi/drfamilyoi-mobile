-- 002_close_legacy_policies.sql — two pre-existing policies were open doors.
-- Idempotent; safe to re-run. Both originals are quoted below so this is revertible.
--
--   "Cho phép mọi người đọc bảng users"  SELECT to public  USING (true)
--       → the anon key ships in the APK, so this published every user's email,
--         phone and full name to anyone who unzipped it.
--   "Quyền gửi tin nhắn chat"            INSERT to public  WITH CHECK (none)
--       → anyone could post a message into any consultation session, as anyone.
--
-- Policies are OR'd, so the narrow policies in 001 were doing nothing while
-- these two stood.

begin;

drop policy if exists "Cho phép mọi người đọc bảng users" on public.users;

-- Replaces it: your own row, plus the people you are actually in a
-- conversation or a family with — which is what a pharmacist/patient UI needs.
-- ponytail: two EXISTS beat a role matrix. Add a role check only if a screen
-- turns up that needs to read users outside both relationships.
drop policy if exists "users read own or related" on public.users;
create policy "users read own or related" on public.users
  for select to authenticated
  using (
    (select auth.uid()) = id
    or exists (
      select 1 from public.consultation_sessions cs
      where (cs.patient_id = (select auth.uid()) and cs.pharmacist_id = public.users.id)
         or (cs.pharmacist_id = (select auth.uid()) and cs.patient_id = public.users.id)
    )
    or exists (
      select 1 from public.family_relationships fr
      where (fr.caregiver_id = (select auth.uid()) and fr.patient_id = public.users.id)
         or (fr.patient_id = (select auth.uid()) and fr.caregiver_id = public.users.id)
    )
  );

-- Now redundant with the policy above.
drop policy if exists "users read own" on public.users;

-- The old UPDATE policy was to public and had no WITH CHECK, so a row could be
-- updated into someone else's id. 001 added the correct one; drop the loose one.
drop policy if exists "User tự sửa profile" on public.users;

drop policy if exists "Quyền gửi tin nhắn chat" on public.chat_messages;
create policy "chat insert own in own session" on public.chat_messages
  for insert to authenticated
  with check (
    sender_id = (select auth.uid())
    and exists (
      select 1 from public.consultation_sessions cs
      where cs.id = chat_messages.session_id
        and ((select auth.uid()) in (cs.patient_id, cs.pharmacist_id))
    )
  );

-- The SELECT policy on chat_messages is already scoped to session participants;
-- only its role is wrong (public includes anon, who has no auth.uid() and so
-- matches nothing — harmless, but tighten it while we are here).
drop policy if exists "Quyền đọc tin nhắn chat" on public.chat_messages;
create policy "chat read own session" on public.chat_messages
  for select to authenticated
  using (exists (
    select 1 from public.consultation_sessions cs
    where cs.id = chat_messages.session_id
      and ((select auth.uid()) in (cs.patient_id, cs.pharmacist_id))
  ));

commit;
