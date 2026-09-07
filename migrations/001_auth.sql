-- 001_auth.sql — wire Supabase Auth to public.users, and close the open door.
-- Run in: Supabase Dashboard → SQL Editor. Idempotent; safe to re-run.
--
-- Two problems this fixes:
--   1. public.users.id defaulted to uuid_generate_v4() with no link to auth.users,
--      so a signup produced an auth identity and a profile row that never met.
--   2. No RLS anywhere. The anon key ships inside the APK; without RLS that key
--      reads and writes every row of every table, health data included.

begin;

-- ---------------------------------------------------------------------------
-- 1. public.users.id IS the auth.users id.
alter table public.users alter column id drop default;

do $$
begin
  if not exists (
    select 1 from pg_constraint where conname = 'users_id_fkey'
  ) then
    alter table public.users
      add constraint users_id_fkey foreign key (id)
      references auth.users (id) on delete cascade
      -- ponytail: NOT VALID skips the 8 pre-existing seed rows (a demo family +
      -- 2 pharmacists, seeded 2026-07-20) that have no auth identity. New rows
      -- are still enforced. To let those seed accounts log in, create matching
      -- auth.users rows with the same ids, then `validate constraint`.
      not valid;
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- 2. Profile row is created by the auth system, not the client.
-- SECURITY DEFINER is required: the trigger runs as the auth service inserting
-- into a table the new user cannot yet write to. It returns trigger, so it is
-- not callable as a Data API endpoint. search_path pinned per Supabase guidance.
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.users (id, email, full_name, phone)
  values (
    new.id,
    new.email,
    coalesce(nullif(new.raw_user_meta_data ->> 'full_name', ''), split_part(new.email, '@', 1)),
    new.phone
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- ---------------------------------------------------------------------------
-- 3. RLS.
-- users: read and edit your own row. Inserts come from the trigger only;
-- deletes go through the account-deletion flow, never straight from a client.
alter table public.users enable row level security;

drop policy if exists "users read own" on public.users;
create policy "users read own" on public.users
  for select to authenticated
  using ( (select auth.uid()) = id );

drop policy if exists "users update own" on public.users;
create policy "users update own" on public.users
  for update to authenticated
  using ( (select auth.uid()) = id )
  with check ( (select auth.uid()) = id );

-- health_profiles: yours alone. WITH CHECK on update stops re-parenting a row
-- onto another user_id.
alter table public.health_profiles enable row level security;

drop policy if exists "health_profiles read own" on public.health_profiles;
create policy "health_profiles read own" on public.health_profiles
  for select to authenticated
  using ( (select auth.uid()) = user_id );

drop policy if exists "health_profiles insert own" on public.health_profiles;
create policy "health_profiles insert own" on public.health_profiles
  for insert to authenticated
  with check ( (select auth.uid()) = user_id );

drop policy if exists "health_profiles update own" on public.health_profiles;
create policy "health_profiles update own" on public.health_profiles
  for update to authenticated
  using ( (select auth.uid()) = user_id )
  with check ( (select auth.uid()) = user_id );

-- ponytail: RLS on, zero policies = deny-all for anon/authenticated. That is the
-- safe default and costs nothing today, because no screen reads these yet — they
-- are all mockups. Each feature module adds its own policies when it goes live.
-- Do NOT add a blanket "TO authenticated" policy here to make a screen work;
-- that is authentication without authorization (any user reads any row).
alter table public.family_relationships        enable row level security;
alter table public.prescriptions               enable row level security;
alter table public.medication_plans            enable row level security;
alter table public.medication_schedules        enable row level security;
alter table public.medication_logs             enable row level security;
alter table public.consultation_sessions       enable row level security;
alter table public.payments                    enable row level security;
alter table public.wallets                     enable row level security;
alter table public.withdraw_requests           enable row level security;
alter table public.chat_messages               enable row level security;
alter table public.reports                     enable row level security;
alter table public.clinical_monographs         enable row level security;
alter table public.commercial_drugs            enable row level security;
alter table public.medicine_knowledge_vectors  enable row level security;
alter table public.daily_tips                  enable row level security;

commit;
