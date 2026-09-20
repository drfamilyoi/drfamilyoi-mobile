# Required configuration

1. Rename `env.json.example` to `env.json`.
2. Replace every placeholder in `env.json`:
   - `SUPABASE_URL`: Supabase project API URL.
   - `SUPABASE_ANON_KEY`: Supabase publishable or legacy anon key.
   - `GOOGLE_WEB_CLIENT_ID`: Google OAuth **Web application** client ID.
3. For Android Firebase/Google services, place the matching project file at `android/app/google-services.json`.
4. Run the app with:

   ```powershell
   flutter pub get
   flutter run --dart-define-from-file=env.json
   ```

   In Android Studio, select the shared **main.dart (Supabase)** run configuration.

## Migration đã chạy trên Supabase

Chạy tay trong SQL editor, theo thứ tự số. Ghi lại ở đây khi chạy xong.

| Migration | Trạng thái |
|---|---|
| 001–004, 006–011 | đã chạy |
| 005 | **bản nháp, chưa chạy** — chạy từng block theo màn hình |
| 012 `email_taken_metadata` | đã chạy 20/09/2026 |

`env.json` is ignored by Git. Do not put a Google client secret, Supabase service-role key, Firebase service-account file, cron secret, or other server-only secret in this Flutter app.

# drfamilyoi_mobile_pharmacist

DrFamilyOi Pharmacist is a mobile application designed for licensed pharmacists to manage consultation requests, communicate with patients, provide professional medication guidance, review consultation history, and support safer medication management for families.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.
