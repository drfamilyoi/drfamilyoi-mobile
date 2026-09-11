-- 007 · Pharmacist applications (UC-15 / S54).
--
-- WHY THIS EXISTS
-- 004 revoked UPDATE on public.users and re-granted it on six columns, which
-- closed a privilege escalation: before that, any user could set their own
-- role to 'PHARMACIST'. Closing it left S54 with no path at all — there was
-- nowhere for an application to live and no way for a role to legitimately
-- change. This migration is that path.
--
-- The shape comes from S54: a practising licence and a diploma in the
-- `certificates` bucket, a specialty and years of experience, bank details for
-- payouts, and a status the applicant can watch. The screen is explicit that an
-- applicant stays a PATIENT while pending, and stays a PATIENT if rejected.
--
-- WHO WRITES WHAT
-- Applicants read their own rows and write nothing — the row is created by the
-- server (POST /pharmacist/apply) after it checks the storage paths belong to
-- the caller. Only review_pharmacist_application() flips a role, and only
-- service_role may call it.
--
-- Run in the Supabase SQL editor. Safe to re-run.

begin;

create table if not exists public.pharmacist_applications (
  id uuid not null default uuid_generate_v4(),
  user_id uuid not null,
  specialty character varying,
  years_experience integer,
  -- Paths inside the `certificates` bucket, always <uid>/<filename> per the
  -- storage contract 004 set. Stored as paths, not URLs: the bucket is private,
  -- so a reviewer needs a signed URL minted at read time anyway.
  license_path text not null,
  diploma_path text,
  bank_name character varying not null,
  bank_account_number character varying not null,
  bank_account_name character varying not null,
  payout_qr_path text,
  status character varying not null default 'PENDING',
  admin_notes text,
  reviewed_by uuid,
  reviewed_at timestamp with time zone,
  created_at timestamp with time zone default current_timestamp,
  constraint pharmacist_applications_pkey primary key (id),
  constraint pharmacist_applications_user_id_fkey
    foreign key (user_id) references public.users(id),
  constraint pharmacist_applications_reviewed_by_fkey
    foreign key (reviewed_by) references public.users(id),
  constraint pharmacist_applications_status_check
    check (status in ('PENDING', 'APPROVED', 'REJECTED'))
);

-- One open application per person. Partial, so a rejected applicant can apply
-- again — S54 promises they keep their account and get a reason, which only
-- makes sense if they can fix it and resubmit.
create unique index if not exists pharmacist_applications_one_pending
  on public.pharmacist_applications (user_id)
  where status = 'PENDING';

create index if not exists pharmacist_applications_status_idx
  on public.pharmacist_applications (status, created_at desc);

alter table public.pharmacist_applications enable row level security;

-- The applicant can watch their own application — that is the whole client-side
-- need, so S54 reads it directly and no GET endpoint exists. There is
-- deliberately no insert or update policy: every write goes through the server.
drop policy if exists "pharmacist_applications read own"
  on public.pharmacist_applications;
create policy "pharmacist_applications read own"
  on public.pharmacist_applications
  for select to authenticated
  using (user_id = (select auth.uid()));

-- ---------------------------------------------------------------------------
-- review_pharmacist_application · called by POST /pharmacist/applications/:id/review
--
-- The role flip and the application status change in one transaction. Split
-- across two round trips from Node, a failure between them leaves either an
-- approved application whose owner is still a PATIENT, or a PHARMACIST with no
-- approved application behind them — the second being a silent re-opening of
-- the escalation 004 closed.
--
-- The reviewer's ADMIN role is checked here rather than in TypeScript because
-- this function is the thing that can change a role. The check belongs next to
-- the power it guards.
--
-- Raises: not an admin / application not found / already reviewed
create or replace function public.review_pharmacist_application(
  p_application uuid,
  p_admin       uuid,
  p_approve     boolean,
  p_notes       text default null
)
returns text
language plpgsql
set search_path = ''
as $fn$
declare
  v_user   uuid;
  v_status text;
begin
  if (select role from public.users where id = p_admin) is distinct from 'ADMIN' then
    raise exception 'not an admin';
  end if;

  select user_id, status into v_user, v_status
    from public.pharmacist_applications where id = p_application;

  if v_user is null then
    raise exception 'application not found';
  end if;
  if v_status <> 'PENDING' then
    raise exception 'already reviewed';
  end if;

  update public.pharmacist_applications
     set status = case when p_approve then 'APPROVED' else 'REJECTED' end,
         admin_notes = p_notes,
         reviewed_by = p_admin,
         reviewed_at = now()
   where id = p_application;

  -- Rejection changes nothing about the account, exactly as S54 promises.
  if p_approve then
    update public.users
       set role = 'PHARMACIST', updated_at = now()
     where id = v_user;
  end if;

  return case when p_approve then 'APPROVED' else 'REJECTED' end;
end;
$fn$;

revoke execute on function public.review_pharmacist_application(uuid, uuid, boolean, text) from public;
revoke execute on function public.review_pharmacist_application(uuid, uuid, boolean, text) from anon, authenticated;
grant  execute on function public.review_pharmacist_application(uuid, uuid, boolean, text) to service_role;

commit;

-- ---------------------------------------------------------------------------
-- Verify.
--
-- One policy, select only, on the new table:
--   select policyname, cmd from pg_policies
--    where tablename = 'pharmacist_applications';
--
-- Execute granted to service_role and nobody else:
--   select r.rolname
--     from pg_proc p
--     join pg_namespace n on n.oid = p.pronamespace
--     cross join lateral aclexplode(p.proacl) a
--     join pg_roles r on r.oid = a.grantee
--    where n.nspname = 'public'
--      and p.proname = 'review_pharmacist_application'
--      and a.privilege_type = 'EXECUTE';
--
-- And the escalation stays closed — this should still return exactly the six
-- columns 004 granted, with `role` not among them:
--   select column_name from information_schema.column_privileges
--    where table_name = 'users' and grantee = 'authenticated' and privilege_type = 'UPDATE';
