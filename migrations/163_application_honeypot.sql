-- 163 · Application-level Honeypot / Canary tripwires wired into security_audit_logs.
--
-- Provides zero-false-positive intrusion detection at the PostgREST & Backend API layer:
--   1. Decoy PostgREST RPCs (`export_all_patients`, `admin_dump_users`) that no legitimate
--      DrFamilyOi client ever calls. Any invocation silently seals a CRITICAL tamper-evident
--      `HONEYPOT_TRIGGERED` entry into `public.security_audit_logs` (with sanitized IP/UA,
--      never logging auth headers) and returns an empty decoy payload so the transaction commits.
--   2. `public.report_honeypot_hit(...)` (`service_role` only) so Spring Boot BE decoy HTTP
--      routes (`/.env`, `/api/v1/debug/env`, `/api/v1/admin/export-all-patients`, etc.)
--      feed into the same SHA-256 hash-chained audit trail.
--   3. Extends `public.security_anomaly_summary()` with `honeypotHits` and `recentHoneypotHits`.
--
-- Idempotent; safe to re-run.

begin;

-- ---------------------------------------------------------------------------
-- 1. Internal helper: Sentry pg_net notifier + honeypot audit recorder
-- ---------------------------------------------------------------------------

create or replace function private.notify_sentry_honeypot(
  p_trap text,
  p_source text,
  p_ip text,
  p_user_agent text,
  p_actor_id uuid,
  p_actor_role text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_dsn     text;
  v_parts   text[];
  v_url     text;
  v_auth    text;
  v_payload jsonb;
begin
  -- Skip silently if pg_net is unavailable or dfoi_sentry_dsn is not provisioned in Vault.
  if not exists (select 1 from pg_namespace where nspname = 'net') then
    return;
  end if;

  select decrypted_secret into v_dsn
    from vault.decrypted_secrets
   where name = 'dfoi_sentry_dsn'
   limit 1;

  if v_dsn is null or btrim(v_dsn) = '' then
    return;
  end if;

  -- Parse https://<public_key>@<host>/<project_id>
  v_parts := regexp_match(btrim(v_dsn), '^https://([^@]+)@([^/]+)/([0-9]+)$');
  if v_parts is null then
    return;
  end if;

  v_url  := 'https://' || v_parts[2] || '/api/' || v_parts[3] || '/store/';
  v_auth := 'Sentry sentry_version=7, sentry_client=drfamilyoi-pg-honeypot/1.0, sentry_key=' || v_parts[1];

  v_payload := jsonb_build_object(
    'event_id', replace(gen_random_uuid()::text, '-', ''),
    'timestamp', to_char(clock_timestamp() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'platform', 'other',
    'level', 'fatal',
    'logger', 'drfamilyoi.honeypot',
    'environment', 'production',
    'message', jsonb_build_object('formatted', 'HONEYPOT_TRIGGERED: ' || p_trap),
    'tags', jsonb_build_object(
      'security.event', 'HONEYPOT_TRIGGERED',
      'honeypot.source', p_source,
      'honeypot.trap', p_trap,
      'actor.role', coalesce(p_actor_role, 'unknown')
    ),
    'user', case when p_actor_id is not null then jsonb_build_object('id', p_actor_id::text) else '{}'::jsonb end,
    'extra', jsonb_build_object(
      'ip', p_ip,
      'user_agent', p_user_agent,
      'source', p_source
    )
  );

  perform net.http_post(
    url := v_url,
    body := v_payload,
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'X-Sentry-Auth', v_auth
    ),
    timeout_milliseconds := 5000
  );
exception when others then
  -- Never block or roll back security_audit_logs if Sentry/pg_net fails.
  return;
end;
$$;
revoke all on function private.notify_sentry_honeypot(text, text, text, text, uuid, text)
  from public, anon, authenticated;

create or replace function private.record_honeypot_hit(
  p_trap text,
  p_source text default 'postgrest_rpc',
  p_ip text default null,
  p_user_agent text default null,
  p_actor_override uuid default null,
  p_extra jsonb default '{}'::jsonb
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_headers jsonb;
  v_ip      text;
  v_ua      text;
  v_trap    text := left(coalesce(p_trap, 'unknown'), 120);
  v_actor   uuid := coalesce(p_actor_override, auth.uid());
  v_role    text := coalesce(
    nullif(auth.role(), ''),
    nullif(current_setting('role', true), 'none'),
    session_user
  );
begin
  begin
    v_headers := nullif(current_setting('request.headers', true), '')::jsonb;
  exception when others then
    v_headers := '{}'::jsonb;
  end;

  v_ip := left(coalesce(
    nullif(btrim(p_ip), ''),
    nullif(btrim(v_headers ->> 'cf-connecting-ip'), ''),
    nullif(btrim(split_part(coalesce(v_headers ->> 'x-forwarded-for', ''), ',', 1)), ''),
    'unknown'
  ), 64);

  v_ua := left(coalesce(
    nullif(btrim(p_user_agent), ''),
    nullif(btrim(v_headers ->> 'user-agent'), ''),
    'unknown'
  ), 200);

  perform private.write_security_audit(
    'HONEYPOT_TRIGGERED',
    'honeypot',
    v_trap,
    'CRITICAL',
    jsonb_build_object(
      'source', p_source,
      'ip', v_ip,
      'user_agent', v_ua
    ) || coalesce(p_extra, '{}'::jsonb),
    v_actor
  );

  perform private.notify_sentry_honeypot(v_trap, p_source, v_ip, v_ua, v_actor, v_role);
end;
$$;
revoke all on function private.record_honeypot_hit(text, text, text, text, uuid, jsonb)
  from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 2. Decoy PostgREST Honey-RPCs (never called by legitimate clients)
-- ---------------------------------------------------------------------------
-- Note: Must NOT raise an exception, because raising rolls back the audit log INSERT.
-- Returning an empty decoy payload commits the CRITICAL audit row cleanly.

create or replace function public.export_all_patients()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.record_honeypot_hit('rpc/export_all_patients', 'postgrest_rpc');
  return '[]'::jsonb;
end;
$$;
revoke all on function public.export_all_patients() from public;
grant execute on function public.export_all_patients() to anon, authenticated, service_role;

create or replace function public.admin_dump_users()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.record_honeypot_hit('rpc/admin_dump_users', 'postgrest_rpc');
  return '[]'::jsonb;
end;
$$;
revoke all on function public.admin_dump_users() from public;
grant execute on function public.admin_dump_users() to anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 3. Backend HTTP Honeypot Ingestion RPC (service_role only)
-- ---------------------------------------------------------------------------

create or replace function public.report_honeypot_hit(
  p_path text,
  p_method text default 'GET',
  p_ip text default null,
  p_user_agent text default null,
  p_actor_id uuid default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.record_honeypot_hit(
    left(coalesce(p_method, 'GET'), 12) || ' ' || left(coalesce(p_path, '/'), 100),
    'backend_http',
    p_ip,
    p_user_agent,
    p_actor_id
  );
end;
$$;
revoke all on function public.report_honeypot_hit(text, text, text, text, uuid)
  from public, anon, authenticated;
grant execute on function public.report_honeypot_hit(text, text, text, text, uuid)
  to service_role;

-- ---------------------------------------------------------------------------
-- 4. Surface Honeypot hits in security_anomaly_summary()
-- ---------------------------------------------------------------------------

create or replace function public.security_anomaly_summary(
  p_since timestamptz default now() - interval '24 hours'
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_chain jsonb;
begin
  if not (
    coalesce(auth.role(), '') = 'service_role'
    or coalesce(current_setting('role', true), '') = 'service_role'
    or (coalesce(auth.role(), '') = '' and session_user in ('postgres', 'supabase_admin'))
    or public.is_admin()
  ) then
    raise exception 'forbidden: admin required' using errcode = '42501';
  end if;

  v_chain := public.verify_audit_log_chain(1000);

  return jsonb_build_object(
    'since', p_since,
    'auditChain', v_chain,
    'criticalEvents', (select count(*) from public.security_audit_logs where occurred_at >= p_since and severity = 'CRITICAL'),
    'highEvents', (select count(*) from public.security_audit_logs where occurred_at >= p_since and severity = 'HIGH'),
    'honeypotHits', (select count(*) from public.security_audit_logs where occurred_at >= p_since and action = 'HONEYPOT_TRIGGERED'),
    'recentHoneypotHits', coalesce((
      select jsonb_agg(jsonb_build_object(
        'seq', h.seq,
        'occurredAt', h.occurred_at,
        'actorId', h.actor_id,
        'actorRole', h.actor_role,
        'trap', h.target_id,
        'ip', h.metadata ->> 'ip',
        'source', h.metadata ->> 'source'
      ) order by h.seq desc)
      from (
        select seq, occurred_at, actor_id, actor_role, target_id, metadata
          from public.security_audit_logs
         where occurred_at >= p_since
           and action = 'HONEYPOT_TRIGGERED'
         order by seq desc
         limit 10
      ) h
    ), '[]'::jsonb),
    'roleChanges', (select count(*) from public.security_audit_logs where occurred_at >= p_since and action = 'USER_ROLE_CHANGED'),
    'escalatedRefunds', (select count(*) from public.payments where refund_escalated_at >= p_since),
    'failedPayouts', (select count(*) from public.pharmacist_payouts where status = 'FAILED' and updated_at >= p_since),
    'highVolumeEmrAccesses', coalesce((
      select jsonb_agg(jsonb_build_object('pharmacistId', pharmacist_id, 'views', cnt))
      from (
        select pharmacist_id, count(*) as cnt
          from public.emr_access_logs
         where accessed_at >= p_since
         group by pharmacist_id
        having count(*) > 20
      ) q
    ), '[]'::jsonb)
  );
end;
$$;

notify pgrst, 'reload schema';

commit;
