# DrFamilyOi — 6-Pillar Security & Integrity Hardening Design Spec

- **Date:** 2026-12-02
- **Path Classification:** Architectural (6 cross-cutting security & reliability subsystems spanning live Supabase Postgres/Storage, Flutter/Android mobile client, CI/CD Backup & DR, and BE/Admin handoff)
- **Design Ethos (`ponytail ultra`):** Minimum architecture that completely closes verified vulnerabilities using native platform features (PostgreSQL RLS/column grants/triggers/Vault/`pgcrypto`, `flutter_secure_storage` already in `pubspec.yaml`, Android `allowBackup="false"`/`networkSecurityConfig`, Sentry `beforeSend`, GitHub Actions `pg_dump` + restore drill). Zero new Flutter dependencies, zero breaking changes to active Spring Boot BE / Web Admin flows, and explicit `ponytail:` comments wherever a simplification is intentional.

---

## 1. Shared Understanding & Scope

- **Target Environment:** `drfamilyoi-mobile` (Flutter/Android) + live Supabase database `drfamilyoi-db` (`jneuoddkouwtrlaepgpc`, PostgreSQL 17.6, Supabase Free tier) + handoff spec for `drfamilyoi-backend` (Spring Boot) and Admin Web.
- **Execution Mode (Confirmed):**
  1. Write this design spec and implementation plan.
  2. Implement all SQL migrations (`051`, `107`, `159`–`162`), apply them directly to live `drfamilyoi-db`, and verify via live SQL checks + Supabase Security Advisor.
  3. Implement all Flutter, Android native, and CI/DR changes in `drfamilyoi-mobile`, verified with unit tests and `flutter analyze`.
  4. Deliver a concise BE/Admin handoff checklist (`docs/security-handoff-be-admin.md`) for controls outside this repository.

---

## 2. Verified Live Audit Baseline (Pre-Hardening)

| Pillar | Already Solid | Verified Gaps (Live DB + Mobile Repo) |
|---|---|---|
| **1. Strict RBAC + Ownership** | 100% tables RLS-enabled; `users.role` & `pharmacist_profiles` column-locked; `consultation_sessions`/`payments`/`orders`/`reports` server-only writes. | **P0:** `import_drug_batch`, `sync_longchau_drug_batch`, `get_dashboard_stats()`, `get_dashboard_stats(uuid)`, `get_revenue_last_7_days()` are `SECURITY DEFINER` callable by `anon` with no auth check. **P1:** `051_hide_fcm_token` & `107_reject_revoked_sessions` unapplied on live; default `GRANT ALL` to `anon` on private tables; 6 policies bound to `{public}`; 9 functions missing `search_path`; unrestricted INSERT columns on `payout_accounts`/`pharmacist_credentials`/`pharmacist_applications`; `auth_leaked_password_protection` disabled; missing sign-out state wipe & client route guards. |
| **2. Sensitive Data Encryption** | TLS in-transit + Supabase AES-256 disk; `pgcrypto` + `supabase_vault` installed; no `service_role`/Zego `appSign` in APK. | `flutter_secure_storage` installed but unused (Supabase JWT tokens stored in plaintext `SharedPreferences`); `AndroidManifest.xml` missing `allowBackup="false"` & `usesCleartextTraffic="false"`; `payout_accounts.account_number` & `pharmacist_applications.account_number` & `pharmacist_payouts.bank_snapshot` stored plaintext in DB; `offline_rx_actions` & native alarms persist across logout. |
| **3. Private File Storage** | 6/8 sensitive buckets `public = false`; `temporary-health-reports` uses SHA-256 hash + opaque path; `getPublicUrl` only on `avatars`. | `certificates` & `prescriptions` have `NULL` size/MIME limits; `AttachmentDownloads.java` lacks `..` path-traversal sanitization and writes medical files to public Gallery/Downloads without warning; `consultation-attachments` signed URL TTL is 3600s and globally cached across logout; picked temp files (CCCD/CCHN/prescriptions/attachments/avatar) never deleted; no orphan attachment cleanup. |
| **4. Payment & Transaction Integrity** | Server-side pricing, `FOR UPDATE` locking, idempotent `confirm_payment`, immutable `consultation_invoices`, append-only `pharmacist_earnings`, locked PAID `pharmacist_payouts`. | Missing `UNIQUE (gateway, gateway_txn_id)` replay guard; no trigger blocking payment status rollback or post-create amount mutation; `order_payouts` & `call_quota_ledger` lack immutability triggers; `payments`/`subscriptions` retain write grants for `anon`/`authenticated`; legacy `settle_payment`/`request_withdrawal` still present; S66 order payment allows double-tap during polling; `ConsultationPaymentView` skips/reuses `attemptId`; `PaymentWebView` allows `http:`/`data:`/unfiltered `intent://`; `earnings_repo.dart` uses `double` for commission preview. |
| **5. Backup & Disaster Recovery** | Idempotent SQL conventions and PGlite test scripts exist. | **P0:** Supabase Free plan provides **0 automated backups and 0 PITR**; ~52 MB Storage unbacked-up; zero backup/restore workflows or DR runbook; 130+ manual SQL Editor migrations drifted with duplicate numbers and non-executable `database/schema.sql`. |
| **6. Audit & Monitoring** | `emr_access_logs` (46 rows) logs EMR views; Sentry sets `sendDefaultPii = false` and UUID-only user ID. | **P0:** `lib/main.dart:60-66` pipes ALL `debugPrint` straight to `Sentry.logger.info` with zero `beforeSend`/`beforeBreadcrumb` scrubbing; Android `Log.i` prints plaintext drug names & alarm payloads; BE HTTP clients bypass `SentryHttpClient`; no centralized immutable `security_audit_logs` for role/ban/approval/payout/payment/family/settings/report-export actions; no anomaly check or patient EMR access view. |

---

## 3. Detailed Architecture by Pillar

### Pillar 1: Strict RBAC + Resource Ownership

#### 1.1 Database (`051`, `107`, and `migrations/159_security_rbac_and_grants.sql`)
1. **Apply existing security migrations on live:**
   - `051_hide_fcm_token.sql` (verified 0 `select('*')` on `users` in `lib/`).
   - `107_reject_revoked_sessions.sql` (`pgrst.db_pre_request = 'public.reject_revoked_session'`, paired with already-live `SessionGuardClient`).
2. **Close P0 `SECURITY DEFINER` holes:**
   - `import_drug_batch(jsonb)`, `sync_longchau_drug_batch(jsonb)`, `get_dashboard_stats(uuid)`: `REVOKE ALL FROM public, anon, authenticated; GRANT EXECUTE TO service_role;`.
   - `get_dashboard_stats()` and `get_revenue_last_7_days()`: `REVOKE ALL FROM public, anon; GRANT EXECUTE TO authenticated, service_role;` + enforce at top of body:
     ```sql
     if current_user <> 'service_role' and not public.is_admin() then
       raise exception 'forbidden: admin required' using errcode = '42501';
     end if;
     ```
     (Preserves compatibility if Admin Web invokes via authenticated `ADMIN` JWT while blocking `anon`, `PATIENT`, and `PHARMACIST`.)
   - Add `SET search_path = ''` (with fully qualified schema names) to all 9 functions flagged by Supabase linter (`custom_access_token_hook`, `get_dashboard_stats()`, `get_dashboard_stats(uuid)`, `get_member_adherence`, `get_revenue_last_7_days`, `lock_report_assessment_on_resolve`, `review_pharmacist_application`, `set_report_resolved_at`, `touch_updated_at`).
   - Add explicit `private.can_access_patient(p_member_id)` guard in `get_member_adherence` (when `auth.uid() IS NOT NULL`) and revoke `anon` execute on `get_member_adherence` and `get_accessible_patients`.
3. **Defense-in-Depth SQL Grants & Policies:**
   - `REVOKE ALL` from `anon` on all private/domain tables (`users`, `health_profiles`, `payments`, `subscriptions`, `payout_accounts`, `pharmacist_applications`, `pharmacist_profiles`, `pharmacist_credentials`, `availability_periods`, `account_requests`, `medication_plans`, `medication_schedules`, `medication_logs`, `vital_readings`, `prescriptions`, `ai_chat_sessions`, `ai_chat_messages`, `ai_message_feedback`, `call_records`, `wallets`, `withdraw_requests`, `broadcasts`, `broadcast_deliveries`, `report_assessments`, `report_events`, `report_routing_rules`, `pharmacist_flag_events`, `medicine_knowledge_vectors`, `clinical_monographs`, `commercial_drugs`, `foods`, `food_tags`).
   - `REVOKE INSERT, UPDATE, DELETE, TRUNCATE` from `authenticated` on server-owned tables (`payments`, `subscriptions`, `call_records`, `clinical_monographs`, `commercial_drugs`, `commercial_drug_details`, `foods`, `food_tags`, `wallets`, `withdraw_requests`, `broadcasts`, `broadcast_deliveries`, `report_assessments`, `report_events`, `report_routing_rules`, `pharmacist_flag_events`, `medicine_knowledge_vectors`, `prescriptions`).
   - Recreate the 6 `{public}` RLS policies (`account_requests`, `availability_periods`, `payout_accounts`, `pharmacist_applications`, `pharmacist_credentials`, `pharmacist_profiles`) scoped strictly `TO authenticated` with `(select auth.uid())`.
   - Restrict `authenticated` INSERT columns via column grants:
     - `payout_accounts`: `(user_id, bank_bin, bank_name, account_number, account_holder_name, payment_qr_path, status)`
     - `pharmacist_credentials`: `(user_id, kind, title, reference, issuer, issued_on, expires_on, file_path, verified)`
     - `pharmacist_applications`: restrict `authenticated` `INSERT` strictly to applicant-owned fields (`user_id, status, certificate_name, licence_number, licence_issuer, licence_issued_on, licence_year, specialties, workplace, years_experience, certificate_path, id_document_paths, portrait_path, extra_certificate_paths, terms_version, terms_accepted_at, bank_bin, bank_name, account_number, account_holder_name, payment_qr_path, proposed_fee_vnd, pharmacy_name, pharmacy_address, pharmacy_phone, pharmacy_gpp_number, pharmacy_logo_path`) — never `reviewed_by`, `reviewed_at`, `rejection_reason`, or `precheck_*`. Retain `authenticated` `UPDATE` on `pharmacist_applications` and `payout_accounts` strictly because RLS `applications_admin_update` / `payout_admin_update` restricts `UPDATE` to `public.is_admin()`, while revoking `DELETE`/`TRUNCATE`.
   - Revoke `EXECUTE` from `public, anon, authenticated` on trigger functions and internal `private.*` mutators (`end_order_chat`, `order_dto`, `order_for_pharmacist`, `order_new_push`, `order_next_pharmacist`, `order_push`, `order_route_next`, `plan_session_settle`, `quota_on_phone`, `quota_on_subscription`, `report_order_from_session`, `family_switches_on_leave`, `call_records_participants`, `grant_pharmacist_on_approval`, `handle_new_user`, `lock_report_assessment_on_resolve`, `set_report_resolved_at`, `touch_updated_at`, `guard_on_duty_suspended`).

#### 1.2 Mobile Client (`drfamilyoi-mobile`)
- **Complete Session Isolation on Logout / Account Switch (`lib/mode_switch.dart`):**
  - Centralize `clearUserLocalState()` invoked in `onSignedOut()` and `onAccountSwitched()`:
    1. Cancel all scheduled native alarms & wipe `drfamilyoi_daily_alarms` + `drfamilyoi_snooze_counts` (`MedicationTasks.clearLocalData()`).
    2. Clear `offline_rx_actions` queue in `SharedPreferences` (and tag future queued entries with `userId` so stale cross-user entries are dropped on sync).
    3. Clear global `cart`, `ApplicationDraft.current`, `consultationAttachments.clearCache()`, `sentInviteEmails`, reset `myFullName`, and evict `PaintingBinding.instance.imageCache`.
- **Route Guards:**
  - `MedicationTasks.openS25Screen()`: abort if `!auth.isSignedIn`.
  - `enterPharmacistMode()`: when `route != 'p50'`, verify resolved `PharmStage` allows accessing pharmacist/application routes before pushing.

---

### Pillar 2: Sensitive Data Encryption

#### 2.1 Database Field-Level Encryption (`migrations/160_sensitive_data_encryption.sql`)
- **Key Management:** Generate 256-bit random DEK inside Supabase Vault (`vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'), 'dfoi_pii_encryption_key', 'AES-256 DEK for financial/PII columns')`) idempotently if absent. Key never appears in SQL migrations, Dart/Java code, or git.
- **Helpers (in `private`, `SECURITY DEFINER`, `service_role` internal use only):**
  - `private.encrypt_sensitive(p_plain text) returns bytea` → `extensions.pgp_sym_encrypt(p_plain, key, 'cipher-algo=aes256')`
  - `private.decrypt_sensitive(p_cipher bytea) returns text` → `extensions.pgp_sym_decrypt(p_cipher, key)`
  - `private.mask_account_number(p_raw text) returns text` → `repeat('*', greatest(char_length(digits) - 4, 4)) || right(digits, 4)`
- **Encrypted Columns & Transparent Trigger:**
  - Add `account_number_enc bytea` and `account_last4 text` to `public.payout_accounts` and `public.pharmacist_applications`.
  - `REVOKE SELECT (account_number_enc)` from `anon, authenticated` (never exposed via PostgREST!).
  - Backfill all existing rows in `payout_accounts` (27), `pharmacist_applications` (17), and mask plaintext `accountNumber` in `pharmacist_payouts.bank_snapshot`.
  - Attach `BEFORE INSERT OR UPDATE` trigger on `payout_accounts` and `pharmacist_applications`:
    - If `NEW.account_number` is non-empty and does not start with `****`, encrypt into `NEW.account_number_enc`, set `NEW.account_last4 := right(NEW.account_number, 4)`, and replace `NEW.account_number := private.mask_account_number(NEW.account_number)`.
    - Ensures Spring Boot BE (`POST /api/v1/pharmacist-applications`) and Flutter (`proposePayoutChange`) require zero write-path breaking changes!
- **Updated Downstream Functions:**
  - `grant_pharmacist_on_approval()` and `review_pharmacist_application()`: copy `account_number_enc`, `account_last4`, and masked `account_number` to `payout_accounts`.
  - `private.confirm_order_payment()`: read `coalesce(v_acct.account_last4, right(v_acct.account_number, 4))`.
  - `private.verified_bank()`: store masked `accountNumber` + `accountLast4` in `pharmacist_payouts.bank_snapshot` (zero plaintext at rest in `pharmacist_payouts`).
  - `private.payout_claim()`: join `payout_accounts` by `(p.bank_snapshot->>'payoutAccountId')::uuid` and emit decrypted `accountNumber` ONLY inside the transient `service_role` claim payload returned to BE payroll worker.
- **Owner-Only Decryption RPCs (`authenticated`):**
  - `public.my_payout_accounts()` — returns caller's own `payout_accounts` rows (`WHERE user_id = auth.uid()`) with decrypted `account_number` for p32 VietQR rendering.
  - `public.my_resubmit_application_draft()` — returns caller's latest `CHANGES_REQUESTED` application (`WHERE user_id = auth.uid()`) with decrypted `account_number` for p03/p44 resubmit.
- **Mobile Integration (`lib/pharmacist/data/pharmacist_repo.dart`):**
  - Switch `payoutAccounts()` and `loadDraftForResubmit()` to call these two RPCs (fallback to table read if RPC missing in local test doubles).

#### 2.2 Mobile At-Rest & In-Transit Hardening
1. **Encrypt Supabase Auth Session (`lib/features/auth/secure_local_storage.dart` + `lib/main.dart`):**
   - Implement `SecureSupabaseLocalStorage extends LocalStorage` and `SecureGotrueAsyncStorage implements GotrueAsyncStorage` using `FlutterSecureStorage(aOptions: AndroidOptions(encryptedSharedPreferences: true), iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device))`.
   - On first read, if secure storage is empty and legacy `SharedPreferences` contains `supabasePersistSessionKey`, migrate it once to secure storage and delete the plaintext key (zero forced logouts!).
   - Wire into `Supabase.initialize(authOptions: FlutterAuthClientOptions(localStorage: ..., pkceAsyncStorage: ...))`.
   - `ponytail:` Native Android `drfamilyoi_daily_alarms` remains in device-protected app-private `SharedPreferences` (now excluded from OS backup via `allowBackup="false"`) so `BootReceiver` / `AlarmManager` can ring reliably offline before Flutter boots, and is wiped immediately on sign-out.
2. **Android Transport & Backup Lock (`android/app/src/main/AndroidManifest.xml` + `res/xml/network_security_config.xml`):**
   - Set `android:allowBackup="false"`, `android:usesCleartextTraffic="false"`, and `android:networkSecurityConfig="@xml/network_security_config"`.
   - `network_security_config.xml`: `<base-config cleartextTrafficPermitted="false">` globally, with `<debug-overrides>` / localhost emulator exception (`10.0.2.2`, `127.0.0.1`) only for local dev.

---

### Pillar 3: Private File Storage

#### 3.1 Database & Storage Buckets (`migrations/161_private_storage_and_payment_integrity.sql`)
- Set explicit limits on legacy private buckets currently having `NULL` constraints:
  - `certificates`: `public = false`, `file_size_limit = 5242880` (5 MB), `allowed_mime_types = array['image/jpeg','image/png','image/webp','application/pdf']`.
  - `prescriptions`: `public = false`, `file_size_limit = 10485760` (10 MB), `allowed_mime_types = array['image/jpeg','image/png','image/webp','application/pdf']`.
- Tighten `consultation_attachments_name` CHECK constraint to also reject `..` (`file_name !~ '\.\.'`).
- Add `public.cleanup_orphan_consultation_attachments(p_older_than interval default interval '24 hours')` (`SECURITY DEFINER`, `service_role` only): deletes unlinked rows (`payment_id IS NULL AND message_id IS NULL AND plan_request_id IS NULL AND created_at < now() - p_older_than`) and removes their `storage.objects` records; schedule daily `pg_cron` job `purge-orphan-attachments` (`30 3 * * *`).

#### 3.2 Mobile Attachment & Temp-File Lifecycle
- **Signed URL TTL (`lib/features/consultation/consultation_attachments.dart`):**
  - Reduce `createSignedUrl(path, 3600)` → `createSignedUrl(path, 300)` (5 min) and cache duration `50 min` → `4 min`.
  - Add `clearCache()` on `ConsultationAttachmentStore`, invoked on sign-out/account switch.
- **Native Path-Traversal Fix + Public-Storage Warning (`AttachmentDownloads.java` + `attachment_downloads.dart`):**
  - In `AttachmentDownloads.java`, sanitize `name` natively (extract basename, strip `/`, `\`, `..`, control chars, fallback to `"tep"`).
  - In `attachment_downloads.dart`, show a clear confirmation dialog warning that saving to public Gallery/Downloads makes medical files visible to other apps & cloud photo backups before proceeding.
- **Temp File Cleanup:**
  - Delete picked/cropped temp cache files immediately after reading bytes or completing upload/dispose in `lib/pharmacist/data/picker.dart`, `lib/screens/orders/prescription_purchase.dart`, `lib/features/consultation/consultation_attachments.dart`, and `lib/screens/personal_profile/avatar_image_flow.dart`.

---

### Pillar 4: Payment & Transaction Integrity

#### 4.1 Database Guards (`migrations/161_private_storage_and_payment_integrity.sql`)
1. **Anti-Replay Unique Index:**
   - `CREATE UNIQUE INDEX IF NOT EXISTS payments_gateway_txn_unique ON public.payments (gateway, gateway_txn_id) WHERE gateway_txn_id IS NOT NULL AND gateway_txn_id <> '';`
2. **Validate Existing Constraints:**
   - `VALIDATE CONSTRAINT` on `payments_status_check`, `payments_purpose_check`, `payments_consultation_shape`, `payments_refund_reason_check` (live DB verified 0 invalid rows).
3. **Payment State-Machine & Immutability Trigger (`payments_integrity_guard`):**
   - `BEFORE UPDATE OR DELETE ON public.payments`:
     - Block `DELETE` unconditionally.
     - Block modification of `patient_id`, `purpose`, `amount`, `currency`, `reference`, `order_code`, `list_price_vnd`, `package`, `period`, `order_id`, `created_at` after insert.
     - Enforce monotonic status transitions:
       - `PENDING` → `PAID`, `FAILED`, `CANCELLED`
       - `FAILED` / `CANCELLED` → `PAID` (late gateway confirmation only; immediately refunded by `confirm_payment`)
       - `PAID` → `SETTLED`, `REFUND_PENDING`
       - `SETTLED` → `REFUND_PENDING`
       - `REFUND_PENDING` → `REFUNDED`
       - Any other transition (e.g., `PAID`/`SETTLED`/`REFUNDED` → `PENDING`/`FAILED`/`CANCELLED`) raises `check_violation` (`23514`).
4. **Ledger Immutability Triggers:**
   - `order_payouts`: block `DELETE` and any `UPDATE` once `status = 'PAID'`; `NO_ACCOUNT` may only update to `PAID` (with `payout_account_id`, `bank_name`, `account_last4`, `transfer_ref`).
   - `call_quota_ledger`: block `DELETE`; block `UPDATE` except one-time binding of `session_id` from `NULL` → non-null on `DEDUCT` rows (used by `consultation_bookings_quota` from migration 106).
5. **Drop Dead Legacy Money Functions:**
   - `DROP FUNCTION IF EXISTS public.settle_payment(uuid, numeric, text);`
   - `DROP FUNCTION IF EXISTS public.request_withdrawal(uuid, numeric, text, text, text);`

#### 4.2 Mobile Payment Fixes
- **`lib/screens/orders/s66_orders.dart`:** Keep checkout button disabled / show waiting-for-confirmation banner throughout `_poll` (not reset in `finally` right after WebView pops), and trigger an immediate poll on `AppLifecycleState.resumed`.
- **`lib/screens/consultation/consultation_payment_view.dart`:** Always send `attemptId` (even when `priceVersion == null`) and regenerate `_attempt` when retrying from `_Stage.failed`.
- **`lib/features/subscription/payment_webview.dart`:** Reject `file:`, `data:`, `javascript:`, and cleartext `http:` in non-local WebView loads & `S.browser_fallback_url`; block `intent://` payloads targeting our own package (`com.drfamilyoi.*`) while preserving legitimate Vietnamese banking app handoff (`VNPay`/`MoMo`/`PayOS`).
- **`lib/pharmacist/data/earnings_repo.dart`:** Replace floating-point `(commissionable * rate).round()` with exact integer basis-point arithmetic (`(commissionable * commissionBps + 5000) ~/ 10000`).

---

### Pillar 5: Backup & Disaster Recovery

1. **Automated Daily Encrypted Backup & Restore Verification (`.github/workflows/backup-db.yml`):**
   - Runs daily at `02:00 UTC` (09:00 VN) and on `workflow_dispatch`.
   - Uses `pg_dump --format=custom --no-owner --no-privileges` (schemas: `public`, `private`, `dfoi_consultation`, `auth`, `storage` metadata) against GitHub Secret `SUPABASE_DB_URL`.
   - **Automated Restore Drill in CI:** Spins up an ephemeral `postgres:17` service container in the same job, verifies dump integrity via `pg_restore --list` and restores schema + data of application schemas into a clean DB so broken dumps fail loudly!
   - Encrypts archive with AES-256-CBC + PBKDF2 (`openssl enc -aes-256-cbc -pbkdf2 -iter 200000 -salt`) using GitHub Secret `BACKUP_ENCRYPTION_KEY`, generates `.sha256`, and uploads as 30-day GitHub Artifact (plus optional off-site upload to Cloudflare R2 / S3 when `BACKUP_S3_BUCKET` secret is present).
   - Optional Storage objects encrypted backup via `scripts/dr/backup-storage.mjs` when `SUPABASE_SERVICE_ROLE_KEY` is configured.
2. **Local Scripts & Runbook:**
   - `scripts/dr/backup.sh` & `scripts/dr/restore.sh` (reusable locally and in CI).
   - `scripts/dr/backup-storage.mjs` (downloads all Supabase Storage buckets via REST API using `service_role`, tars & encrypts).
   - `docs/disaster-recovery-runbook.md`: defines RPO (24h automated / on-demand pre-release), RTO (<30 min), exact GitHub Secrets list, step-by-step restore commands, and migration governance rules (sequential tracking via `apply_migration` / `migrations/` registry, no duplicate numbers, never re-run legacy overwrites).

---

### Pillar 6: Audit & Monitoring (Sensitive Action Traceability)

#### 6.1 Tamper-Evident Central Audit Log (`migrations/162_security_audit_logs.sql`)
- **Table `public.security_audit_logs`:**
  - `seq bigint generated always as identity primary key`, `id uuid unique default gen_random_uuid()`, `occurred_at timestamptz default clock_timestamp()`, `actor_id uuid`, `actor_role text`, `action text`, `target_table text`, `target_id text`, `severity text check (severity in ('INFO','WARN','HIGH','CRITICAL'))`, `metadata jsonb`, `prev_hash text`, `entry_hash text`.
  - RLS enabled, 0 client policies, `REVOKE ALL FROM public, anon, authenticated`.
  - **Tamper-Evident Hash Chain:** `BEFORE INSERT` trigger acquires `pg_advisory_xact_lock(hashtext('security_audit_logs_chain'))`, reads previous `entry_hash` (or `'GENESIS'`), computes `SHA-256(prev_hash || '|' || occurred_at || '|' || actor || '|' || action || '|' || target_table || '|' || target_id || '|' || metadata)`.
  - **Append-Only Enforcement:** `BEFORE UPDATE OR DELETE` trigger unconditionally raises `42501` on both `security_audit_logs` and `emr_access_logs` (+ add composite indexes on `emr_access_logs (pharmacist_id, accessed_at desc)` and `(patient_id, accessed_at desc)`).
- **Automatic DB Audit Triggers (Zero PII/Secret Leakage in `metadata`):**
  1. `users`: `ROLE_CHANGED` (`CRITICAL`), `USER_BANNED`/`USER_UNBANNED` (`HIGH`), `USER_SOFT_DELETED` (`HIGH`).
  2. `pharmacist_applications`: `APPLICATION_STATUS_CHANGED` (`HIGH` on `APPROVED`/`REJECTED`/`CHANGES_REQUESTED`), `PRECHECK_ACKNOWLEDGED` (`WARN`).
  3. `pharmacist_profiles`: `PHARMACIST_SUSPENSION_CHANGED` (`HIGH`), `CLINICAL_REVIEWER_CHANGED` (`CRITICAL`), `CONSULTATION_FEE_CHANGED` (`INFO`).
  4. `payout_accounts`: `PAYOUT_ACCOUNT_SUBMITTED` / `PAYOUT_ACCOUNT_REVIEWED` (`HIGH` — logs `bank_bin`, `account_last4`, `status` ONLY).
  5. `pharmacist_payouts`: `PAYOUT_STATUS_CHANGED` (`HIGH` — logs `period`, `net_vnd`, `old_status`, `new_status`, `approved_by`).
  6. `payments`: `PAYMENT_STATUS_CHANGED` (`INFO`), `REFUND_ESCALATED` (`HIGH`).
  7. `family_relationships` / `family_groups` / `family_feature_switches`: `FAMILY_ACCESS_CHANGED` (`WARN` — add/remove member, `can_edit`, `is_deputy`, group disband, feature switch).
  8. `temporary_health_reports`: `HEALTH_REPORT_EXPORTED` (`INFO` — logs `owner_id` & `expires_at`, never token hash/path).
  9. `platform_settings`: `PLATFORM_SETTINGS_UPDATED` (`CRITICAL`).
- **Audited Query & Anomaly RPCs:**
  - `public.admin_security_audit_logs(...)` (`SECURITY DEFINER`, `service_role` or `is_admin()`): paginated filter by action, actor, table, severity, date range, cursor `before_seq`.
  - `public.verify_audit_log_chain(p_limit int default 1000)` (`SECURITY DEFINER`, `service_role` or `is_admin()`): verifies SHA-256 chain integrity and reports `{checked, intact, first_broken_seq}`.
  - `public.security_anomaly_summary(p_since timestamptz default now() - interval '24 hours')` (`SECURITY DEFINER`, `service_role` or `is_admin()`): returns counts/alerts for role escalations, escalated refunds, failed payouts, high-volume EMR views (`>20` per pharmacist per window), and chain intact boolean.
  - `public.my_emr_access_logs(p_limit int default 50)` (`SECURITY DEFINER`, `authenticated` only): returns patient's own EMR view log (`pharmacist_name`, `session_id`, `accessed_at`).

#### 6.2 Mobile Sentry Scrubbing, Logcat Hygiene & BE Tracing
- **Remove Raw `debugPrint` Pipe (`lib/main.dart:60-66`):** Delete the override forwarding every `debugPrint` to `Sentry.logger.info`.
- **PII/PHI Scrubber (`lib/core/monitoring/sentry_scrubber.dart`):**
  - Pure, unit-tested redaction helpers wired into `options.beforeSend` and `options.beforeBreadcrumb`:
    - Redacts emails, Vietnamese phone numbers, JWTs (`eyJ...`), `Bearer ...` headers, `account_number`, and strips query parameter values from PostgREST/BE URLs in breadcrumbs.
- **Shared Monitored HTTP Client (`lib/core/network/monitored_http_client.dart`):**
  - Factory returning `SentryHttpClient(client: SessionGuardClient(TimeoutClient()))` (when Sentry enabled) or `SessionGuardClient(TimeoutClient())`, wired into Spring Boot BE API clients so distributed tracing correlates Mobile ↔ Render BE ↔ Supabase.
- **Android Logcat Hygiene (`MainActivity.java`, `AlarmScheduler.java`, `AlarmService.java`):**
  - Replace plaintext `drugName` and `payload` in `Log.i` calls with opaque alarm `id` only.

---

## 4. Verification Criteria

1. **Live Supabase DB Verification:**
   - `get_issues(type='security')` shows 0 exposed `anon` mutator/admin RPCs (`import_drug_batch`, `sync_longchau_drug_batch`, `get_dashboard_stats`, `get_revenue_last_7_days`), 0 mutable `search_path` warnings on custom functions.
   - `authenticator.rolconfig` contains `pgrst.db_pre_request=public.reject_revoked_session`.
   - `users.fcm_token` has 0 `SELECT` grants for `authenticated`.
   - `payout_accounts.account_number` and `pharmacist_applications.account_number` contain only masked values (`****...`) while `account_number_enc` is populated and round-trip decrypts cleanly via `private.decrypt_sensitive` and owner RPCs.
   - `payments` rejects invalid status rollback & duplicate `(gateway, gateway_txn_id)` in rolled-back test transaction.
   - `security_audit_logs` captures trigger events, rejects `UPDATE`/`DELETE`, and `verify_audit_log_chain()` returns `intact = true`.
   - `certificates` & `prescriptions` buckets have non-null `file_size_limit` and `allowed_mime_types`; `purge-orphan-attachments` cron job is active.
2. **Flutter & Android Verification:**
   - Unit tests pass for `SentryPiiScrubber`, `SecureSupabaseLocalStorage`, `PaymentWebView` URL/intent policy, exact integer commission math, and sign-out state cleanup.
   - `flutter analyze --no-fatal-infos --no-fatal-warnings` passes with 0 errors.
3. **Backup & DR Verification:**
   - `.github/workflows/backup-db.yml`, `scripts/dr/backup.sh`, `scripts/dr/restore.sh`, `scripts/dr/backup-storage.mjs`, and `docs/disaster-recovery-runbook.md` pass syntax checks and are documented with exact secret setup.
4. **Handoff Completeness:**
   - `docs/security-handoff-be-admin.md` lists every out-of-repo action (Supabase Leaked Password Protection toggle, BE idempotency/webhook HMAC, daily anomaly alert cron, release keystore + R8).
