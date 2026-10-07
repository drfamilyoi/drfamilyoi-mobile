# DrFamilyOi Mobile

DrFamilyOi is a comprehensive digital family healthcare, medication reminder, and telehealth consultation platform. The mobile application serves patients, caregivers, and licensed pharmacists, enabling centralized health record management, reliable medication tracking, prescription digitization, and professional telehealth consultations.

## Project Structure

```text
drfamilyoi-mobile/
|-- android/
|   |-- app/
|   |   `-- src/main/
|   |       |-- AndroidManifest.xml
|   |       `-- java/com/drfamilyoi/drfamilyoi_mobile_pharmacist/
|   |           |-- AlarmPlayer.java          # Handles looping audio playback and system notifications
|   |           |-- AlarmReceiver.java        # BroadcastReceiver handling AlarmManager wake events
|   |           |-- AlarmService.java         # ForegroundService maintaining active alarm state
|   |           `-- MainActivity.java         # Native bridge and lock-screen window flag manager
|-- assets/                                   # Audio assets, raw alarms, and application graphics
|-- lib/
|   |-- core/                                 # Global constants, network helpers, and shared utilities
|   |-- features/
|   |   |-- auth/                             # Authentication flows and Push Notification services
|   |   `-- rx/                               # Prescription workflows, OCR service, and MedicationTasks engine
|   |-- prototype/                            # Broadsheet design system, theme tokens, and prototype screens
|   |   |-- design.dart                       # Shared typography, colors, and layout primitives
|   |   `-- screens/                          # Feature screens (Today, Prescriptions, AI, Pharmacist, Safety)
|   |-- main.dart                             # Application entry point, service initialization, and router
|   `-- mode_switch.dart                      # Dynamic role switching between Patient and Pharmacist modes
|-- pubspec.yaml                              # Flutter dependencies and asset manifest
`-- README.md                                 # Project documentation
```

## Key Features

- Offline Medication Alarms: Guaranteed alarm delivery using native Android AlarmManager and persistent Foreground Services, ensuring audio alarms and lock-screen notification banners trigger reliably even when the device is locked, offline, or the application process has been terminated.
- OCR Prescription Digitization: Automated extraction of medication names, dosages, and dosing intervals from uploaded prescription images using OCR processing.
- Medication Schedule Management: Flexible scheduling of daily medication plans, dosage quantities, meal timings, and pre-reminder notifications.
- Offline-to-Online Data Sync: Local caching of dose actions and medication logs with automatic synchronization to Supabase upon network reconnection.
- Medication Refill Reminders: Automated tracking of remaining medicine stock with threshold-based reminders to reorder critical medications.
- Telehealth and Pharmacy Consultation: Role-based communication interface connecting patients and caregivers with licensed pharmacists for medication review.

## Technology Stack

- Mobile Frontend: Flutter SDK (Dart)
- Native Platform: Android Java (AlarmManager, ForegroundService, NotificationCompat, PowerManager WakeLocks)
- State and Architecture: Clean Architecture with Repository pattern, Provider, and Bloc
- Database and Storage: Supabase (PostgreSQL with Row Level Security), Shared Preferences local storage
- Push Notifications and Auth: Firebase Cloud Messaging, Firebase Authentication, Supabase Auth

## Prerequisites

- Flutter SDK: version 3.11.0 or higher
- Android SDK: API Level 34 (Android 14) recommended, minimum API Level 26 (Android 8.0)
- Java Development Kit (JDK): version 17
- Android Studio or Visual Studio Code with Flutter extensions

## Installation and Setup

### 1. Clone the Repository

```bash
git clone https://github.com/drfamilyoi/drfamilyoi-mobile.git
cd drfamilyoi-mobile
```

### 2. Environment Configuration

1. Copy the example configuration file:

```bash
cp env.json.example env.json
```

2. Populate `env.json` with your project credentials:

```json
{
  "SUPABASE_URL": "https://your-project.supabase.co",
  "SUPABASE_ANON_KEY": "your-supabase-anon-key",
  "GOOGLE_WEB_CLIENT_ID": "your-google-web-client-id",
  "BACKEND_BASE_URL": "https://drfamilyoi-backend.onrender.com"
}
```

3. Place your Firebase configuration file `google-services.json` inside the `android/app/` directory:

```text
android/app/google-services.json
```

### 3. Install Dependencies

```bash
flutter pub get
```

### 4. Run the Application

Execute the application with the environment definitions loaded:

```bash
flutter run --dart-define-from-file=env.json
```

### 5. Build Release APK

To generate an optimized release build for Android:

```bash
flutter build apk --release --dart-define-from-file=env.json
```

The compiled package will be located at `build/app/outputs/flutter-apk/app-release.apk`.

## Device-Specific Configuration for Background Alarms

For aggressive background-killing Android skins (such as OPPO ColorOS, Xiaomi MIUI, or Vivo FuntouchOS):

1. Allow Background Activity: Navigate to System Settings > Apps > DrFamilyOi > Battery Usage > Allow background activity.
2. Enable Auto-Launch: Navigate to System Settings > Apps > DrFamilyOi > Battery Usage > Allow auto-launch (required on ColorOS for terminated app alarms).
3. Grant Exact Alarms: Ensure the Alarms and Reminders permission is enabled under System Settings > Special App Access > Alarms and Reminders.

## Project Contributors

- PhuLM
- ThinhPH
- DatLT
- HuyTM
- KhoaDVA

## Migrations Status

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
