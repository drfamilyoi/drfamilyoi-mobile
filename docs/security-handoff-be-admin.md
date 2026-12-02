# DrFamilyOi — Security Hardening Handoff Checklist (BE Spring Boot, Admin Web & Ops)

Controls that live **outside** `drfamilyoi-mobile` (and therefore could not be directly edited in this repo) to complete all 6 security pillars end-to-end.

---

## 1. Supabase Dashboard (Manual — 2 Minutes)

1. **Enable Leaked Password Protection (HaveIBeenPwned):**
   - Supabase Dashboard → **Authentication → Attack Protection / Password Settings** → Enable **Leaked Password Protection**.
   - Closes remaining Supabase Security Advisor warning `auth_leaked_password_protection`.
2. **Export & Save Vault DEK Off-Site:**
   - Run once in SQL Editor as `postgres`:
     ```sql
     SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'dfoi_pii_encryption_key';
     ```
   - Save in the team password manager (needed only if restoring a backup onto a brand-new Supabase project).
3. **Configure GitHub Actions Backup Secrets** (see `docs/disaster-recovery-runbook.md` §2):
   - `SUPABASE_DB_URL`, `BACKUP_ENCRYPTION_KEY` (required), plus optional `SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY`, and Cloudflare R2/S3 secrets.

---

## 2. Spring Boot Backend (`drfamilyoi/drfamilyoi-backend`)

### 2.1 Payment & Transaction Integrity (Pillar 4)
- **Idempotency Keys:** Accept & enforce `Idempotency-Key` header (stored in Redis 24h or Postgres unique constraint) on:
  - `POST /api/v1/orders`
  - `POST /api/v1/orders/{id}/checkout`
  - `POST /subscriptions/checkout`
  - `POST /api/v1/consultations/checkout` (already supports `attemptId` — mobile now always sends `attemptId` even when `priceVersion` is null and rotates it on retry after `FAILED`/`CANCELLED`).
- **Webhook Hardening (`ALL /payments/webhook/:gateway`):**
  - Verify cryptographic HMAC/signature using constant-time comparison (`MessageDigest.isEqual`) on raw request payload for VNPay (`vnp_SecureHash`), MoMo (`signature`), and PayOS (`signature`).
  - Reject webhook timestamps skewed > 5 minutes and rely on DB `payments_gateway_txn_unique` (`161`) to reject cross-payment transaction replay.
  - Ensure `POST /payments/webhook/*` logs only payment `reference` + `gateway`, never raw customer phone/email/card info.

### 2.2 Strict RBAC + Ownership & Encrypted Payouts (Pillars 1 & 2)
- **Revoked Sessions (`107`):** Ensure `RevokedSessionFilter` checks GoTrue `/auth/v1/user` and returns `401` with header `X-Session-Revoked: 1` (paired with live PostgREST `pgrst.db_pre_request = 'public.reject_revoked_session'`).
- **Admin Dashboard RPCs (`159`):**
  - `import_drug_batch`, `sync_longchau_drug_batch`, and `get_dashboard_stats(uuid)` now require `service_role`.
  - `get_dashboard_stats()` and `get_revenue_last_7_days()` require `service_role` or an authenticated `ADMIN` JWT.
- **Encrypted Bank Accounts (`160`):**
  - `POST /api/v1/pharmacist-applications` needs **zero code change**: inserting plaintext `account_number` is transparently encrypted into `private.payout_account_secrets` and masked (`******1234`) by trigger `zz_encrypt_application_account`.
  - `claim_due_payouts` automatically injects the decrypted `accountNumber` inside its `service_role` claim DTO via `private.payout_claim`, while `pharmacist_payouts.bank_snapshot` remains masked at rest.
  - Never log `bank.accountNumber` in BE application logs!

### 2.3 Audit & Anomaly Monitoring (Pillar 6)
- **Wire Admin Audit Endpoints:**
  - `GET /admin/audit-logs` → call `public.admin_security_audit_logs(...)` (supports filtering by `action`, `actor`, `target_table`, `severity`, `from`, `until`, `before_seq`).
  - `GET /admin/audit-logs/verify` → call `public.verify_audit_log_chain(1000)` to prove SHA-256 hash chain integrity (`intact: true`).
- **Daily Security Anomaly Alert Cron:**
  - Add `POST /jobs/security/anomalies` (protected by `X-Cron-Secret`, scheduled daily via `pg_cron`) calling `public.security_anomaly_summary(now() - interval '24 hours')`.
  - Send Sentry alert / Telegram / email notification whenever:
    - `auditChain.intact == false` (CRITICAL!)
    - `roleChanges > 0` or `criticalEvents > 0`
    - `escalatedRefunds > 0` or `failedPayouts > 0`
    - `highVolumeEmrAccesses` is non-empty (`> 20` EMR views/pharmacist/24h).
- **Sentry Backend PII Scrubbing:** Configure `beforeSend` in Spring Boot `sentry-spring-boot-starter` to strip `Authorization`, `Cookie`, `account_number`, phone/email, and `medical_data`.
- **Application-Level HTTP Honeypot (`163_application_honeypot.sql`):**
  - Register a `OncePerRequestFilter` (`HoneypotFilter`) before auth/routing for decoy paths (`/.env`, `/wp-login.php`, `/actuator/env`, `/api/v1/debug/env`, `/api/v1/admin/export-all-patients`).
  - On match: asynchronously invoke `POST /rest/v1/rpc/report_honeypot_hit` (`service_role`) with `{p_path, p_method, p_ip, p_user_agent, p_actor_id}`, emit `Sentry.captureMessage("HONEYPOT_TRIGGERED: " + path, SentryLevel.FATAL)`, and return `404 Not Found` (never reveal it is a trap).
  ```java
  @Component
  @Order(Ordered.HIGHEST_PRECEDENCE + 5)
  public class HoneypotFilter extends OncePerRequestFilter {
      private static final Set<String> TRAPS = Set.of(
          "/.env", "/wp-login.php", "/actuator/env",
          "/api/v1/debug/env", "/api/v1/admin/export-all-patients"
      );
      private final SupabaseAdminClient supabase; // service_role RPC caller

      public HoneypotFilter(SupabaseAdminClient supabase) { this.supabase = supabase; }

      @Override
      protected void doFilterInternal(HttpServletRequest req, HttpServletResponse res, FilterChain chain)
              throws ServletException, IOException {
          String path = req.getRequestURI();
          if (TRAPS.contains(path)) {
              String ip = Optional.ofNullable(req.getHeader("X-Forwarded-For"))
                  .map(v -> v.split(",")[0].trim()).orElse(req.getRemoteAddr());
              CompletableFuture.runAsync(() -> supabase.rpc("report_honeypot_hit", Map.of(
                  "p_path", path,
                  "p_method", req.getMethod(),
                  "p_ip", ip,
                  "p_user_agent", Objects.toString(req.getHeader("User-Agent"), "unknown")
              )));
              Sentry.captureMessage("HONEYPOT_TRIGGERED: " + req.getMethod() + " " + path, SentryLevel.FATAL);
              res.sendError(HttpServletResponse.SC_NOT_FOUND);
              return;
          }
          chain.doFilter(req, res);
      }
  }
  ```

---

## 3. Admin Web (`drfamilyoi-frontend`)

- **Payout & Application Views:** Expect `payout_accounts.account_number` and `pharmacist_applications.account_number` to display masked (`******1234`) from direct PostgREST reads (by design — full account number is never exposed to browser admin tables).
- **Users Queries (`051`):** Never query `users?select=*` (blocked because `fcm_token` is hidden from `authenticated`); always list explicit columns.
- **Audit Log Screen:** Display rows from `GET /admin/audit-logs` (or `rpc('admin_security_audit_logs')` as `ADMIN`) with a "Verify Hash Chain" button calling `verify_audit_log_chain()`.

---

## 4. Mobile Release Readiness (Before Play Store Distribution)

- Replace shared `android/keystore/debug.keystore` release signing in `android/app/build.gradle.kts` with an external release keystore stored in CI secrets (`KEYSTORE_B64`, `KEYSTORE_PASSWORD`, `KEY_ALIAS`, `KEY_PASSWORD`) and update `/.well-known/assetlinks.json` with the release SHA-256 fingerprint.
- Enable R8 shrinking/obfuscation (`isMinifyEnabled = true`, `isShrinkResources = true`) and build release artifacts with `--obfuscate --split-debug-info=build/symbols`, injecting `SENTRY_AUTH_TOKEN` via CI env instead of local `sentry.properties`.
- Remove `continue-on-error: true` on `flutter test` in `.github/workflows/ci.yml` once font assets in widget tests are bundled cleanly.
