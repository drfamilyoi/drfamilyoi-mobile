-- 024 · Temporary health-report PDFs for DFOI-59.
--
-- The backend is the only reader and writer. QR URLs contain only an opaque
-- random token; the raw token is never stored, only its SHA-256 hash. Objects
-- use random names without a user id or personal information.

begin;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('temporary-health-reports', 'temporary-health-reports', false, 5242880,
        array['application/pdf'])
on conflict (id) do update
  set public = false,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

create table if not exists public.temporary_health_reports (
  owner_id uuid primary key references auth.users(id) on delete cascade,
  token_hash text not null unique check (token_hash ~ '^[0-9a-f]{64}$'),
  object_path text not null unique check (object_path ~ '^[A-Za-z0-9_-]{43}\.pdf$'),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null check (expires_at > created_at)
);

create index if not exists temporary_health_reports_expires_at_idx
  on public.temporary_health_reports (expires_at);

alter table public.temporary_health_reports enable row level security;
revoke all on public.temporary_health_reports from public, anon, authenticated;
-- service_role is the fixed Supabase database role. A modern sb_secret_ key
-- authorizes the backend as this role; it is not the legacy key's variable name.
grant select, insert, update, delete on public.temporary_health_reports to service_role;

-- Serialize replacement per owner across every backend instance. Returning the
-- previous random object path lets the backend delete it after the new row is
-- visible, immediately invalidating the previous QR token.
create or replace function public.replace_temporary_health_report(
  p_owner_id uuid,
  p_token_hash text,
  p_object_path text,
  p_expires_at timestamptz
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  previous_object_path text;
begin
  perform pg_advisory_xact_lock(hashtextextended(p_owner_id::text, 0));

  select object_path into previous_object_path
    from public.temporary_health_reports
   where owner_id = p_owner_id;

  insert into public.temporary_health_reports
      (owner_id, token_hash, object_path, created_at, expires_at)
  values
      (p_owner_id, p_token_hash, p_object_path, now(), p_expires_at)
  on conflict (owner_id) do update
    set token_hash = excluded.token_hash,
        object_path = excluded.object_path,
        created_at = excluded.created_at,
        expires_at = excluded.expires_at;

  return previous_object_path;
end;
$$;

revoke all on function public.replace_temporary_health_report(uuid, text, text, timestamptz)
  from public, anon, authenticated;
grant execute on function public.replace_temporary_health_report(uuid, text, text, timestamptz)
  to service_role;

commit;

-- Verification:
--   select id, public, file_size_limit, allowed_mime_types
--     from storage.buckets where id = 'temporary-health-reports';
--   select relrowsecurity from pg_class
--    where oid = 'public.temporary_health_reports'::regclass;
