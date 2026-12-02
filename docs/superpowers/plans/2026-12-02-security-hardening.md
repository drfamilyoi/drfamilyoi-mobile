# DrFamilyOi 6-Pillar Security & Integrity Hardening Implementation Plan

> **For agentic workers:** Executing inline via `executing-plans` per user approval ("viết implementation plan rồi tự động triển khai toàn bộ 6 trụ cột cho đến khi verify xong toàn vẹn"). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Implement and verify all 6 security/reliability pillars (Strict RBAC + Ownership, Sensitive Data Encryption, Private File Storage, Payment & Transaction Integrity, Backup & Disaster Recovery, Audit & Monitoring) across live Supabase DB (`jneuoddkouwtrlaepgpc`), Flutter/Android (`drfamilyoi-mobile`), CI workflows, and BE/Admin handoff docs.

**Architecture:** Database enforcement lives in idempotent SQL migrations (`051`, `107`, `159`–`162`) tracked via Supabase `apply_migration` and stored in `migrations/` + `CLAUDE.md`. Mobile hardening uses existing `flutter_secure_storage`, native Android config (`allowBackup="false"`, `network_security_config.xml`), clean logout state wipe, Sentry PII/PHI scrubbing + BE tracing, payment WebView/idempotency fixes, and GitHub Actions AES-256 encrypted backups with automated Postgres 17 restore verification.

**Tech Stack:** PostgreSQL 17.6 (Supabase, `pgcrypto`, `supabase_vault`, `pg_cron`), Flutter 3.41 / Dart 3.11 (`flutter_secure_storage`, `sentry_flutter`, `supabase_flutter`), Android (Java/Kotlin/XML), GitHub Actions (`pg_dump`/`pg_restore`/`openssl`).

**Spec:** `docs/superpowers/specs/2026-12-02-security-hardening-design.md`

## Global Constraints

- `ponytail ultra`: zero new Flutter dependencies (`pubspec.yaml` unchanged), native platform features first, `ponytail:` comments on deliberate simplifications.
- Zero breaking changes to Spring Boot BE (`drfamilyoi-backend`) or Web Admin: `get_dashboard_stats()` & `get_revenue_last_7_days()` stay callable by authenticated `ADMIN` + `service_role`; bank account encryption runs transparently in `BEFORE` triggers; `PaymentWebView` keeps VNPay/MoMo/PayOS bank app handoff.
- Offline-first medication alarms must remain functional on Android (`AlarmManager` / `BootReceiver`), while wiping alarms & offline queue immediately on sign-out / account switch.
- Exact integer VND math everywhere; never use floating-point for financial rounding.
- Every live DB migration must be verified with live SQL checks and `supabase.get_issues(type='security')`.

## Review Focus

1. **Pre-request hook failure safety (`107_reject_revoked_sessions`):** Verify `anon`, valid `authenticated` JWT, and `service_role` requests still succeed immediately after setting `pgrst.db_pre_request`, and verify rollback command exists.
2. **Transparent bank account encryption edge cases (`160`):** Passing already-masked `******1234` during an unrelated `UPDATE` (e.g., admin changing `status = 'VERIFIED'`) MUST NOT overwrite `account_number_enc` with encrypted asterisks!
3. **Existing `payments` & `call_quota_ledger` workflows (`161`):** `confirm_payment` late-webhook (`FAILED`/`CANCELLED` → `PAID` → `REFUND_PENDING`) and migration `106` `consultation_bookings_quota` (`session_id` `NULL` → UUID) MUST remain permitted by integrity triggers.
4. **Supabase session migration (`SecureSupabaseLocalStorage`):** Existing logged-in users with sessions in legacy `SharedPreferences` must migrate transparently without forced logout; corrupted secure storage must fail gracefully.
5. **Sentry scrubber safety (`SentryPiiScrubber`):** Scrubbing must never throw on null/nested maps/URLs and must redact emails, VN phones, JWTs, Bearer headers, and query param values.

---

### Task 1: Live DB RBAC, Column/Table Grants & Revoked Sessions (`051`, `107`, `159`)

**Files:**
- Apply existing: `migrations/051_hide_fcm_token.sql`, `migrations/107_reject_revoked_sessions.sql`
- Create & apply: `migrations/159_security_rbac_and_grants.sql`

- [ ] Apply `051_hide_fcm_token.sql` and `107_reject_revoked_sessions.sql` to live `drfamilyoi-db` via `apply_migration`.
- [ ] Write and apply `159_security_rbac_and_grants.sql`:
  - Lock `import_drug_batch(jsonb)`, `sync_longchau_drug_batch(jsonb)`, `get_dashboard_stats(uuid)` to `service_role` only.
  - Guard `get_dashboard_stats()` and `get_revenue_last_7_days()` with `current_user = 'service_role' OR public.is_admin()` + `SET search_path = ''`, revoke from `anon`.
  - Fix `SET search_path` on all 9 flagged functions; add `private.can_access_patient` check to `get_member_adherence` and revoke `anon` execute on `get_member_adherence`, `get_accessible_patients`.
  - Revoke `anon` table privileges on all private/domain tables; revoke `authenticated` write privileges on server-owned tables.
  - Scope the 6 `{public}` RLS policies to `TO authenticated` with `(select auth.uid())`.
  - Apply column-level `INSERT` grants on `payout_accounts`, `pharmacist_credentials`, `pharmacist_applications`.
  - Revoke `anon`/`authenticated` `EXECUTE` on trigger functions and internal `private.*` mutators.
- [ ] Verify via live SQL queries & `get_issues(type='security')`: 0 exposed `anon` admin/drug-import RPCs, 0 mutable `search_path` warnings, `fcm_token` hidden from `authenticated`, `authenticator.rolconfig` has `reject_revoked_session`.

---

### Task 2: DB Field-Level Encryption via Vault + `pgcrypto` (`160`)

**Files:**
- Create & apply: `migrations/160_sensitive_data_encryption.sql`

- [ ] Create DEK `'dfoi_pii_encryption_key'` in `vault.secrets` idempotently.
- [ ] Implement `private.encrypt_sensitive(text)`, `private.decrypt_sensitive(bytea)`, `private.mask_account_number(text)` (`service_role`/internal only).
- [ ] Add `account_number_enc bytea` + `account_last4 text` to `payout_accounts` and `pharmacist_applications`; revoke `SELECT (account_number_enc)` from `anon, authenticated`.
- [ ] Backfill all existing rows in `payout_accounts`, `pharmacist_applications`, and mask `pharmacist_payouts.bank_snapshot->>'accountNumber'`.
- [ ] Attach idempotent `BEFORE INSERT OR UPDATE` trigger that encrypts plaintext `account_number` (ignoring already-masked values starting with `****` so admin status updates never corrupt `account_number_enc`!).
- [ ] Update `grant_pharmacist_on_approval()`, `review_pharmacist_application()`, `private.confirm_order_payment()`, `private.verified_bank()`, `private.payout_claim()`.
- [ ] Add owner-only RPCs `public.my_payout_accounts()` and `public.my_resubmit_application_draft()`.
- [ ] Verify round-trip encryption/decryption and admin-update preservation in a rolled-back live SQL transaction.

---

### Task 3: Private File Storage & Payment Integrity in DB (`161`)

**Files:**
- Create & apply: `migrations/161_private_storage_and_payment_integrity.sql`

- [ ] Set `file_size_limit` and `allowed_mime_types` on `certificates` (5 MB) and `prescriptions` (10 MB) buckets; reject `..` in `consultation_attachments.file_name`.
- [ ] Create `public.cleanup_orphan_consultation_attachments(interval)` (`service_role`) and schedule daily `pg_cron` job `purge-orphan-attachments`.
- [ ] Create `UNIQUE INDEX payments_gateway_txn_unique ON public.payments (gateway, gateway_txn_id) WHERE gateway_txn_id IS NOT NULL AND gateway_txn_id <> ''`.
- [ ] Validate `payments_status_check`, `payments_purpose_check`, `payments_consultation_shape`, `payments_refund_reason_check`.
- [ ] Add `payments_integrity_guard` trigger (forbid DELETE, forbid mutating immutable financial columns, enforce valid monotonic status transitions including late-payment `FAILED|CANCELLED -> PAID`).
- [ ] Add immutability triggers on `order_payouts` (lock `PAID`) and `call_quota_ledger` (append-only except one-time `session_id` `NULL -> uuid`).
- [ ] Drop dead legacy `settle_payment` and `request_withdrawal`.
- [ ] Verify every guard rejects invalid mutations and permits valid transitions in a rolled-back live SQL transaction.

---

### Task 4: Tamper-Evident Audit Logs & Anomaly Monitoring (`162`)

**Files:**
- Create & apply: `migrations/162_security_audit_logs.sql`

- [ ] Create `public.security_audit_logs` (RLS on, 0 client policies, `REVOKE ALL` from client roles) with advisory-locked SHA-256 hash-chain `BEFORE INSERT` trigger and unconditional append-only `BEFORE UPDATE OR DELETE` trigger.
- [ ] Add append-only trigger and composite indexes on `public.emr_access_logs`.
- [ ] Attach redacted `AFTER` audit triggers on `users`, `pharmacist_applications`, `pharmacist_profiles`, `payout_accounts`, `pharmacist_payouts`, `payments`, `family_relationships`, `family_groups`, `family_feature_switches`, `temporary_health_reports`, `platform_settings`.
- [ ] Create `admin_security_audit_logs(...)`, `verify_audit_log_chain(int)`, `security_anomaly_summary(timestamptz)` (`service_role` or `is_admin()`), and `my_emr_access_logs(int)` (`authenticated` own rows only).
- [ ] Verify trigger capture, immutability rejection, and `verify_audit_log_chain().intact = true` on live DB.

---

### Task 5: Flutter Auth Storage, Logout Isolation, Sentry Scrubbing & BE Tracing

**Files:**
- Create: `lib/features/auth/secure_local_storage.dart`
- Create: `lib/core/monitoring/sentry_scrubber.dart`
- Create: `lib/core/network/monitored_http_client.dart`
- Modify: `lib/main.dart`, `lib/mode_switch.dart`, `lib/features/rx/medication_tasks.dart`, `lib/features/consultation/consultation_attachments.dart`, `lib/features/family/family_service.dart`, `lib/features/profile/profile_service.dart`, `lib/pharmacist/data/pharmacist_repo.dart`, and BE HTTP client constructors.
- Test: `test/security_hardening_test.dart`

- [ ] Write unit tests first (TDD) for `SentryPiiScrubber`, `SecureSupabaseLocalStorage` migration/fallback, and `PaymentWebView` URL/intent validator + exact integer commission math.
- [ ] Implement `SecureSupabaseLocalStorage` & `SecureGotrueAsyncStorage` using `FlutterSecureStorage` with legacy `SharedPreferences` migration, and wire into `lib/main.dart`.
- [ ] Remove raw `debugPrint -> Sentry.logger.info` pipe in `lib/main.dart`; wire `SentryPiiScrubber.beforeSend` & `beforeBreadcrumb`; wire `createMonitoredHttpClient()` into BE API clients.
- [ ] Implement `clearUserLocalState()` in `lib/mode_switch.dart` (cancel alarms + clear `drfamilyoi_daily_alarms`/`drfamilyoi_snooze_counts`, clear `offline_rx_actions`, `cart`, `ApplicationDraft.current`, `consultationAttachments.clearCache()`, `sentInviteEmails`, reset `myFullName`, evict `imageCache`) and guard `openS25Screen()` + `enterPharmacistMode()`.
- [ ] Wire `pharmacist_repo.dart` `payoutAccounts()` & `loadDraftForResubmit()` to `my_payout_accounts` / `my_resubmit_application_draft` RPCs.

---

### Task 6: Android Native Security, Attachment Lifecycle & Payment UI Fixes

**Files:**
- Create: `android/app/src/main/res/xml/network_security_config.xml`
- Modify: `android/app/src/main/AndroidManifest.xml`, `AttachmentDownloads.java`, `MainActivity.java`, `AlarmScheduler.java`, `AlarmService.java`
- Modify: `lib/features/consultation/consultation_attachments.dart`, `lib/features/consultation/attachment_downloads.dart`, `lib/screens/orders/prescription_purchase.dart`, `lib/pharmacist/data/picker.dart`, `lib/screens/personal_profile/avatar_image_flow.dart`
- Modify: `lib/screens/orders/s66_orders.dart`, `lib/screens/consultation/consultation_payment_view.dart`, `lib/features/subscription/payment_webview.dart`, `lib/pharmacist/data/earnings_repo.dart`

- [ ] Add `allowBackup="false"`, `usesCleartextTraffic="false"`, and `network_security_config.xml`.
- [ ] Sanitize download filenames natively in `AttachmentDownloads.java` (strip `..`/`/`/`\`); strip `drugName`/`payload` from `Log.i` in `MainActivity.java`, `AlarmScheduler.java`, `AlarmService.java`.
- [ ] Lower `consultation-attachments` signed URL TTL to `300s` (cache 4m); show public-storage warning dialog in `attachment_downloads.dart`; delete temp files after pick/upload in `picker.dart`, `prescription_purchase.dart`, `consultation_attachments.dart`, `avatar_image_flow.dart`.
- [ ] Fix `S66OrderDetail` double-pay lock during polling + resume poll; fix `ConsultationPaymentView` `attemptId` always-set & retry regeneration; harden `PaymentWebView` URL/intent policy; fix exact integer commission math in `earnings_repo.dart`.

---

### Task 7: Backup & Disaster Recovery Automation, Runbook & BE/Admin Handoff

**Files:**
- Create: `.github/workflows/backup-db.yml`, `scripts/dr/backup.sh`, `scripts/dr/restore.sh`, `scripts/dr/backup-storage.mjs`
- Create: `docs/disaster-recovery-runbook.md`, `docs/security-handoff-be-admin.md`
- Modify: `CLAUDE.md` (register migrations `051`, `107`, `159`–`162` as applied on live)

- [ ] Create daily encrypted backup + automated Postgres 17 restore-drill GitHub Actions workflow + local scripts + Storage backup script.
- [ ] Write `docs/disaster-recovery-runbook.md` and `docs/security-handoff-be-admin.md`.
- [ ] Update `CLAUDE.md` migration table with `051`, `107`, `159`–`162`.

---

### Task 8: Full Verification Before Completion

- [ ] Run live Supabase `get_issues(type='security')` and SQL verification suite proving all 6 DB pillars pass.
- [ ] Run `flutter test test/security_hardening_test.dart` and `flutter analyze --no-fatal-infos --no-fatal-warnings`.
- [ ] Verify shell/JS script syntax and YAML validity for `.github/workflows/backup-db.yml` and `scripts/dr/*`.
