# DrFamilyOi - Mobile Application

## DFOI-238 · Pharmacist instant TEXT queue

Production P15 / pharmacist.consultationRequests uses the existing authenticated Spring pending/accept/reject APIs.
Oldest-first full paired-cursor pagination, server waiting information, serialized decisions/race reconciliation and
visible foreground5second refresh reuse notification/account/reconnect/lifecycle infrastructure. On Duty is required
by the server for acceptance; Off-Duty viewing/rejection remains available. Accepted sessions use the pharmacist/chat
registry seam; workspace241 remains teammate scope with an honest unavailable state.
108 isolated tests PASS, analyzer clean;3 actual live Flutter/API/hosted phases PASS with exact fixture cleanup0.
Physical Android delivery/cold launch, workspace241 integration, production51 eligibility, external234 expiry
scheduling and deployed latency remain PENDING. Publication on codex/dfoi-238-pharmacist-queue is authorized by Huy;
shared ledgers record the final published hash and completed six-ticket implementation sequence. Parent47/48/27
acceptance is not complete. No migration, merge/deploy/Jira change. See [manifest, contract and verification](docs/dfoi-238-verification.md).

## DFOI-240 · Patient TEXT consultation chat

Production patient chat replaces the pending destination. Acceptance and consultation notification
routing open the same authorized session. Shared authenticated message DTO/repository/store/widgets
preserve exact UUID/content retries, GET-nextAfter-only string pagination, deduplication and completed
read-only history. Reuses existing account/push/reconnect/visibility infrastructure;5second foreground
fallback. No pharmacist workspace, media, ending/rating, notes, EMR or complaints.

89 isolated tests PASS; analyzer no issues. Actual mobile repository/store against local Spring plus
hosted Auth/database: ACTIVE and COMPLETED live phases PASS; both runs' fixtures revoked/deleted,
zero counts and original baseline verified. Phone delivery/cold launch, teammate integration and
deployed latency remain PENDING. No migrations/configuration/merge/deploy/Jira change. Publication on
`codex/dfoi-240-patient-chat` is authorized by Huy; shared handoff ledger records the final commit.
See [manifest, evidence and remaining verification](docs/dfoi-240-verification.md).

## DFOI-236 · Patient instant consultation

The Dược sĩ tab now uses the authenticated Spring directory/request flow under
`lib/screens/consultation`, with live tokens, duty selection, submit/wait/cancel,
own request restoration and foreground5second state fetching. Consultation FCM/local
taps use typed role/session routing and refetch authorized state. Chat UI remains a
production TEXT chat implemented byDFOI-240; no prototype chat success is presented.
23 consultation tests plus relevant regressions:69 isolated tests PASS; targeted
analyzer no issues. See [changed files, actual routing contract and Huy-only device/API steps](docs/dfoi-236-manual-verification.md).
No new SQL/storage/migration for236;063/064/066 stay applied. Production eligibility51,
external scheduling234,238/teammate241, phone delivery and deployed latency remain pending.
Publication branch `codex/dfoi-236-patient-consultation`; shared handoff ledger records
the published commit. Live/device verification remains pending; no deployment/Jira change.

DrFamilyOi is a comprehensive Healthcare, Medication Reminder, and Online Pharmacy Consultation platform. This mobile application serves multiple roles including Patients, Caregivers, and Licensed Pharmacists, providing a seamless experience for managing health records, medication schedules, and professional consultations.

## Technology Stack & Architecture

- Frontend: Flutter (Mobile cross-platform), ReactJS (Web Dashboard)
- Backend: Java Spring Boot (Core REST API, JWT Auth), Python FastAPI (AI Agent Service, LangGraph)
- Database: PostgreSQL (Supabase) with pgvector, Redis, Firebase Realtime DB (Chat)

## Required Configuration

1. Rename `env.json.example` to `env.json`.
2. Replace every placeholder in `env.json`:
   - `SUPABASE_URL`: Supabase project API URL.
   - `SUPABASE_ANON_KEY`: Supabase publishable or legacy anon key.
   - `GOOGLE_WEB_CLIENT_ID`: Google OAuth Web application client ID.
   - `BACKEND_BASE_URL`: Public HTTPS base URL of the Spring Boot Render service, used for temporary health-report QR links and the AI assistant (S28). The assistant falls back to `https://drfamilyoi-backend.onrender.com` when unset.
3. For Android Firebase/Google services, place the matching project file at `android/app/google-services.json`.
4. Run the app with:

   ```powershell
   flutter pub get
   flutter run --dart-define-from-file=env.json
   ```

   In Android Studio, select the shared main.dart (Supabase) run configuration.

Note: `env.json` is ignored by Git. Do not put a Google client secret, Supabase service-role key, Firebase service-account file, cron secret, or other server-only secret in this Flutter app.

## Sentry

- Cấu hình trong `env.json`: `SENTRY_DSN` (bỏ trống thì Sentry tắt, không gửi dữ liệu khi chạy test/CI) và `SENTRY_ENVIRONMENT` (`local` | `dev` | `production`, mặc định `local`).
- `local`: `tracesSampleRate = 1.0`, bật SDK debug log, `debugPrint` chỉ in console.
- `dev`: `tracesSampleRate = 1.0`, `debugPrint` đồng thời gửi lên Sentry Logs.
- `production`: `tracesSampleRate = 0.2`, `debugPrint` đồng thời gửi lên Sentry Logs.
- Tự động theo dõi điều hướng (`SentryNavigatorObserver`), HTTP call tới Supabase (`SentryHttpClient`), mobile vitals, và chỉ gắn Supabase user ID (không PII).
- Upload debug symbols thủ công khi build release obfuscate (cần `sentry.properties` chứa `auth_token`, file đã gitignore):
  `flutter build apk --release --obfuscate --split-debug-info=build/symbols && dart run sentry_dart_plugin`

## Database Migrations

Run manually in the Supabase SQL editor, in numerical order. Record the status here after running.

| Migration | Status |
|---|---|
| 066 `consultation_chat` | APPLIED by Huy2026-10-12. Structural066/064/063 and authorized rollback behavior PASS. Authorized disposable local API run:59 HTTP checks/20 response assertions PASS, exact fixture cleanup0 and original baseline restored. Concurrency DEFERRED/PENDING; phone/mobile routing/deployed latency/actual244 integration pending. Do not reapply066. Publication branch codex/dfoi-239-consultation-chat; shared handoff records hashes. Backend239 runbook has full evidence. Flutter chat/model/storage/media excluded;063/064 untouched. |
| 064 `consultation_pharmacist_decisions` | Applied per Huy on 2026-10-11 after successful preflight. Authorized read-only plugin verification confirms installed function bodies, constraints/index/RLS/grants and expiry boundary false/true/true. Huy-authorized rollback-only `064_verify_actions.sql` passed; zero persisted fixtures. 101 authorized local live API/concurrency assertions passed;16 sessions/34 logical events verified and all fixtures cleaned. Real FCM/device/deployed checks remain pending. Do not rerun064; backend `docs/dfoi-237-manual-verification.md` has exact steps. No Flutter screen changes. |
| 063 `consultation_request_api` | Applied by Huy; hosted structure/access, rollback behavior and local backend integrations verified on 2026-10-11. For another environment: run `scripts/consultations/063_preflight.sql`, resolve incompatible legacy rows, apply063, then run `063_verify.sql` / staging `063_verify_actions.sql`. Backend `docs/dfoi-235-manual-verification.md` records results and pending eligibility/FCM/device/schedule gates. |
| 001-004, 006-011 | Executed |
| 005 | Draft, pending execution - run block by block per screen |
| 012 `email_taken_metadata` | Executed on 2026-09-20 |
| 013-018 | Executed |
| 024 `temporary_health_reports` | Executed on 2026-09-29 |
| 027 `vital_readings` | Applied manually to hosted Supabase as saved query 028 |
| 029 `expand_vital_reading_ranges` | Superseded by 030; not required separately once 030 is applied |
| 030 `vital_reading_bp_details` | Pending - adds BP heart rate/medication status and supersedes the 029 range constraint |
| 031 `vital_reading_insulin_units` | Pending - adds optional insulin units to glucose readings; run after 030 |
| 057 `daily_health_tips` | Applied manually 06/10/2026 - active-tip reads, Admin CRUD, 30 starter tips and the `daily-tip-images` bucket |
