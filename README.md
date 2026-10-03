# DrFamilyOi - Mobile Application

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

## Database Migrations

Run manually in the Supabase SQL editor, in numerical order. Record the status here after running.

| Migration | Status |
|---|---|
| 001-004, 006-011 | Executed |
| 005 | Draft, pending execution - run block by block per screen |
| 012 `email_taken_metadata` | Executed on 2026-09-20 |
| 013-018 | Executed |
| 024 `temporary_health_reports` | Executed on 2026-09-29 |
| 027 `vital_readings` | Applied manually to hosted Supabase as saved query 028 |
| 029 `expand_vital_reading_ranges` | Superseded by 030; not required separately once 030 is applied |
| 030 `vital_reading_bp_details` | Pending - adds BP heart rate/medication status and supersedes the 029 range constraint |
| 031 `vital_reading_insulin_units` | Pending - adds optional insulin units to glucose readings; run after 030 |
| 032 `patient_caregiver_dashboard` | Pending manual execution - restores safe family RLS and installs DFOI-39 medication timeline/access RPCs |

The Home tab uses the production patient/caregiver medication dashboard. Without
migration 032, configured Supabase builds will show a retryable database error;
unconfigured developer builds use deterministic local dashboard data. Never run
the older draft migration 005 wholesale to enable this screen. After migration
032 succeeds, run the SELECT-only checks in
`docs/dfoi-39-supabase-verification.sql`.
