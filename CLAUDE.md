# DrFamilyOi — app Flutter

App quản lý thuốc cho gia đình Việt. Flutter (Android) + Supabase, kèm một BE
server riêng trên Render cho những thứ client không giữ được.

Đọc hết file này trước khi wire màn hình đầu tiên. Phần lớn thời gian debug của
dự án này rơi vào đúng những chỗ ghi dưới đây.

## Bước 0 trước mọi màn hình: kiểm tra RLS

**14 trong 17 bảng đang bật RLS mà không có policy nào.** RLS bật + 0 policy =
chặn tất cả: đọc trả về mảng rỗng **không báo lỗi**, ghi thì fail, log không nói
gì cả. Nhìn y hệt bug client.

Trước khi nối một màn hình vào bảng nào, chạy:

```sql
select policyname, cmd from pg_policies where tablename = '<tên bảng>';
```

Ra 0 dòng thì **viết policy là một phần công việc của màn hình đó**, chưa phải
lúc đi sửa Dart.

Chỉ `users`, `health_profiles`, `chat_messages` là đã có policy.

### File `migrations/005_feature_policies.sql`

Bản nháp cho 14 bảng còn lại: 26 policy, 5 hàm helper, 10 index.

- **KHÔNG chạy cả file.** Chưa ai review, và mỗi bảng một mô hình truy cập khác
  nhau — own-row cho `medication_*`, theo người tham gia cho
  `consultation_sessions`, theo quan hệ chăm sóc cho `family_relationships`,
  đọc công khai cho các bảng tra cứu.
- Lấy block của bảng mình, đối chiếu với màn hình mình đang làm, chạy block đó.
- Ba bảng tra cứu (`daily_tips`, `commercial_drugs`, `clinical_monographs`) chỉ
  cần cho đọc công khai, không có gì tranh cãi — ai làm màn tra dược thư cứ chạy.
  025 đã gồm block của hai bảng sau.

## Mail OTP — đã dựng xong (18/09/2026)

S03/S04 chờ mã 6 số. Template mặc định của Supabase chỉ có magic link, nên cả ba
template đã được thay bằng bản trong `docs/`, và SMTP trỏ sang Brevo:

| | |
|---|---|
| SMTP | `smtp-relay.brevo.com:587`, user `b90324001@smtp-brevo.com` |
| Sender | `DrFamilyOi <anhkhoadovan@gmail.com>` — **tạm**, đổi sang domain thật trước khi phát hành |
| Confirm signup + Magic Link | `docs/email-otp-signup.html` |
| Reset Password | `docs/email-recovery.html` |
| Email OTP length | **6** — mặc định của project là 8, app hardcode 6 |
| Giới hạn | Brevo free 300 mail/ngày; Supabase 30 mail/giờ, mỗi user cách nhau 60s |

`scripts/setup-email-otp.sh` set lại đúng chừng đó bằng một lệnh Management API —
dùng khi đổi sender sang domain thật hoặc dựng project mới.

Ba cái bẫy, đều im lặng:

- Ô Source không mở cho tới khi SMTP riêng đã lưu. Làm bằng script thì khỏi vướng.
- Sender phải trùng đúng địa chỉ đã verify bên Brevo, sai là mail rơi im lặng.
- **Đổi "Email OTP length" là hỏng S03.** Pinput ở `auth_screens.dart` khoá cứng
  6 ô; mã 8 số về thì không gõ vào đâu được. Một chỗ chỉnh duy nhất là dashboard.
- SMTP key của Brevo hết hạn sau 90 ngày không dùng.

## Thứ tự đăng ký: OTP trước, mật khẩu sau

5 bước: email (S05) → OTP (S03) → mật khẩu (S45) → hồ sơ (S46) → điều khoản
(S47). `auth.users` sinh ra ở bước OTP, không phải ở bước cuối — đổi lại là
không bao giờ tồn tại tài khoản gắn với một email chưa chứng minh được quyền sở
hữu. `createAccount()` giờ chỉ `updateUser` + ghi `users.full_name`, không còn
`signUp()`.

Hệ quả cần biết:

- Bỏ dở giữa chừng để lại một auth user chưa có mật khẩu. Quay lại S05 với cùng
  email sẽ nhận OTP mới và đi tiếp từ chỗ đó — Supabase trả về đúng user cũ.
- Phân biệt "đã đăng ký xong" bằng `terms_accepted_at` trong **metadata của auth
  user** (`hasCompletedSignUp()`, `email_taken()` từ 016), chỉ `createAccount()`
  ghi ở bước cuối. Không dùng `full_name`: Google điền nó ngay lần đăng nhập đầu
  (đó là lỗi cũ: tài khoản Google mới bỏ qua S46/S47). Cũng không dùng
  `users.full_name`: trigger 001 điền nó bằng phần trước `@`. Gõ email đã có tài
  khoản vào S05 là đăng nhập, S03 đẩy thẳng về S14 chứ không cho đặt lại mật khẩu.
- Google đi cùng wizard: lần đầu đăng nhập Google (S02/S05) nhảy vào S46 →
  S47, chỉ bỏ email/OTP/mật khẩu vì Google thay cho cả ba. Splash S01 đăng xuất
  phiên nào chưa xong wizard, nếu không thì mở lại app là vào thẳng S14.
- `signInWithOtp()` cần **cả hai** template "Confirm signup" và "Magic Link" có
  `{{ .Token }}` — GoTrue chọn cái nào là tuỳ email đã có trong `auth.users`
  chưa. Bỏ sót một cái thì đúng nửa số người dùng nhận link và S03 chờ mãi.

### Đăng ký email rồi đăng nhập Google cùng địa chỉ

Supabase tự liên kết hai identity vào cùng một `auth.users` khi email của
provider đã verified — Google luôn verified, và luồng trên đảm bảo email của ta
cũng vậy. Không có code liên kết nào ở client, và cũng không nên có.

Chỗ nguy hiểm duy nhất là liên kết vào một email **chưa** verified: ai đó đăng ký
trước bằng email người khác rồi chờ chủ thật đăng nhập Google là chiếm được tài
khoản. Luồng OTP-trước đóng đúng lỗ đó. Giữ nguyên hai thứ: **Confirm email bật**
trong dashboard, và không bao giờ tạo user bằng `signUp()` mà bỏ qua xác thực.

## Hai chế độ, một cổng đăng nhập

Cả app có **một** phiên Supabase. Dược sĩ là user có hồ sơ đã duyệt, không phải
một kiểu đăng nhập khác, nên chỉ S02 là màn đăng nhập. p01/p02 của app dược sĩ
cũ đã bỏ. Mọi thứ nối hai nửa app nằm trong `lib/mode_switch.dart`:

- Chế độ dược sĩ là một route đè lên app người dùng (`enterPharmacistMode`).
  Chưa có phiên thì chỉ vào được **p50**, tức wizard đăng ký dược sĩ riêng
  (p50 → p38 → p39 → p51 → p41 → p03). Route khác sẽ bị đưa về S02.
- **Tài khoản dược sĩ (đã duyệt hoặc tạm ngưng) luôn ở trong chế độ dược sĩ**,
  cả lúc đăng nhập lẫn lúc mở lại app. Khi vào, app người dùng bên dưới bị gỡ
  đi. p36 không có dòng chuyển chế độ, back ở màn đầu thì đóng app, và cách duy
  nhất để thoát là đăng xuất. Hồ sơ vừa được duyệt ngay trong chế độ dược sĩ
  (p05) cũng khoá luôn bằng `lockPharmacistMode()`. Người chưa được duyệt vẫn
  lùi về app người dùng được.
- "Đã có tài khoản? Đăng nhập" ở p50 về S02 và bật `pharmacistModePending`.
  Mọi đường ra khỏi cửa đăng nhập (kể cả S01 khi còn phiên) phải đi qua
  `goHome()`, không `goRoot('s14')` trống tay. `goHome()` phân giải trạng thái
  trước khi điều hướng: dược sĩ vào thẳng p11/p49; ai đang có cờ hẹn thì vào
  S14 rồi mở chế độ dược sĩ ở p03/p05; còn lại vào S14.
- Mất phiên ở đâu cũng về S02: `listenForSignOut()` nghe `signedOut` ở gốc.
  Nút đăng xuất gọi `signOutEverywhere()` và **không tự điều hướng**. Cửa
  đăng nhập và wizard đăng ký tự lo việc mất phiên (S01 tự đăng xuất rồi tự đi
  tiếp), nên listener bỏ qua các route `s01–s05, s45–s48` — trừ S45 có route
  arg (`reset`, `change`, `change-otp`): ở đó đang đăng nhập thật.
- Mật khẩu không bao giờ đá người dùng ra: đặt lại xong (S45 `reset`, sau mã ở
  S03) là vào app qua `goHome()`; đổi mật khẩu (S45 `change`, hoặc bằng mã
  email: S45 → S03 `change:` → S45 `change-otp`) thì về S53. Bên dược sĩ, p40
  (mật khẩu hiện tại, hoặc mã email: p40 → p38 → p39) lưu xong về màn đã mở p40
  và đăng xuất **các máy khác** (`SignOutScope.others`), máy này giữ phiên.
- Thoát chế độ dược sĩ sau khi wizard p50 đã mở phiên: đăng ký xong thì app
  người dùng về S14, bỏ dở thì đăng xuất.

## Gọi Supabase hay gọi BE server?

Mặc định là **gọi thẳng Supabase**. Client giữ `sb_publishable_...`, đó là định
danh chứ không phải mật khẩu, và RLS mới là lớp bảo vệ. Đừng dựng proxy cho
những thứ client tự làm được.

BE server chỉ ôm những gì client không thể giữ: key của nhà cung cấp, URL webhook
công khai, và việc phải chạy khi app đã đóng.

```
https://drfamilyoi-backend.onrender.com
```

Spring Boot, deploy từ nhánh `dev` của repo BE, từ 28/09/2026. Server Node cũ
(`node-ts-be-server.onrender.com`) đã xoá. Render free ngủ khi rảnh, request đầu
có thể mất ~30s.

| Endpoint | Dùng khi |
|---|---|
| `GET /me` | Kiểm tra nhanh cả chuỗi auth có chạy không |
| `POST /ai/chat` | Trợ lý AI (S28, `lib/features/ai/`) — giữ key Gemini; agent tra `find_drugs` (025) và `find_foods` (032) trước khi trả lời. Hội thoại lưu ở Supabase (033, app ghi thẳng), BE vẫn stateless. Nhờ soạn lịch thì trả thêm `schedule` (DFOI-46): thẻ UC-41 ở S28 → S30 → S19 điền sẵn, người dùng tự lưu. S27 (DFOI-57) hỏi một câu cố định qua endpoint này |
| `POST /ai/medication-check` | Trước khi S19 lưu một thuốc (`checkBeforeSaving`, có xung đột thì mở S23) và ở S24 (gửi `{}`: chỉ các thuốc đang dùng — **bỏ hẳn khoá `name`**, `"name": null` là 400). DFOI-42/60. Có `name` thì chỉ trả xung đột dính tới thuốc đó (lưu Vitamin C không hiện lại cặp Warfarin–Aspirin cũ); `{}` trả mọi xung đột. Không gọi AI — chạy được cả khi chưa có key Gemini. `unverified` = thuốc không tra được; `uncheckedProfile` = dị ứng/bệnh nền quá ngắn để đối chiếu ("Gan", "Sữa") — app nói rõ là chưa kiểm, không im lặng. Máy chủ bận thì vẫn cho lưu kèm toast "chưa kiểm tra được". Tương tác: câu trong chuyên luận **và** 39 cặp tuyển chọn của 044 (kiểm trên dữ liệu thật 05/10, chỉ chuyên luận thì bắt 8/25 cặp kinh điển) — cặp tuyển chọn có `source` (tờ HDSD) thay cho `evidence`, kèm câu "chưa được dược sĩ duyệt" tới khi duyệt. `foods` = lưu ý thực phẩm (Warfarin ↔ rau giàu vitamin K): không bao giờ chặn lưu, không tính vào `risk`; S23 liệt kê cùng xung đột, hoặc S19 lưu xong mở S23 chỉ để đọc (`SavedWithNotes`). "Không thấy" vẫn không phải "an toàn" |
| `POST /family/invites/{id}/notify` | Ngay sau `invite_family_member_by_email` (`inviteByEmail`, không chờ, lỗi bỏ qua): push "Lời mời vào nhóm gia đình" tới người được mời, kênh Android `family_invites`, data `type=FAMILY_INVITE`. Bấm thông báo (app đang chạy hoặc chạy nền) mở S11; app đã tắt hẳn thì mở như thường. BE chỉ nhận lời mời chờ của chính người gọi, 10 phút một push mỗi lời mời; 202 cả khi không gửi được |
| `POST /payments` | Mở một khoản thanh toán cho phiên tư vấn |
| `ALL /payments/webhook/:gateway` | MoMo / VNPay gọi vào, không phải client |
| `POST /withdrawals` | Dược sĩ rút tiền |
| `POST /pharmacist/apply` | **Hỏng, cố ý** — còn ghi cột thời 007. App ghi thẳng Supabase |
| `POST /pharmacist/applications/:id/review` | Admin duyệt |
| `POST /jobs/reminders` | Cron gọi, không phải client |

Gọi kèm access token của user: `Authorization: Bearer <access_token>`. Repo BE ở
`github.com/drfamilyoi/drfamilyoi-backend` (nhánh `dev`), `CLAUDE.md` trong đó ghi
chi tiết.

## Ba thứ không được làm

**1. Không ghi `users.role` từ bất kỳ đâu.** Trước đây user tự set mình thành
`PHARMACIST` được — lỗ đó đã bịt bằng column grant trong `migrations/004`. Giờ
role chỉ đổi qua `review_pharmacist_application()` trên BE. Client chỉ được ghi
6 cột: `full_name, phone, address, avatar_url, fcm_token, updated_at`.

**2. Không tính tiền ở client.** Giá tư vấn là 30.000₫, do server quyết
(`CONSULTATION_PRICE_VND`). Sàn giữ 30%, dược sĩ nhận 21.000₫, tính trong
`settle_payment` (`migrations/009`). Client không gửi số tiền lên.

**3. Không upload file ra ngoài thư mục của mình.** Cả ba bucket (`avatars`,
`certificates`, `prescriptions`) khoá theo uuid của chủ sở hữu ở segment đầu:

```
avatars/<user_id>/photo.jpg
```

Sai dạng này là bị RLS từ chối với một lỗi permission rất khó hiểu. Tiền lệ đã
có: `uploadAvatar()` trong `lib/features/profile/profile_service.dart` — dùng
`image_picker`, ghi đúng `avatars/<uid>/avatar.<ext>`, ghi ngược URL vào
`users.avatar_url` kèm query cache-bust. Bucket `avatars` phải bật Public trong
dashboard thì URL công khai mới đọc được.

## Migration

Nguồn sự thật của schema nằm ở `database/schema.sql` (bản dump, không chạy được)
và thư mục `migrations/`. Chạy trong Supabase SQL editor, theo thứ tự số.

| | |
|---|---|
| 001–003 | Auth, đóng 2 policy hở, unique index |
| 004 | Bịt lỗ `users.role`, mở policy cho `storage.objects` |
| 005 | **Bản nháp, chưa chạy** — xem phần trên |
| 006, 009 | Hàm tiền: `settle_payment`, `request_withdrawal`, hoa hồng 30% |
| 007 | `pharmacist_applications` + đường duy nhất đổi role |
| 008 | `claim_due_reminders` cho job nhắc thuốc |
| 010 | Ba bucket storage. `avatars` public, hai bucket kia private |
| 011 | `email_taken()` — S05 báo "email đã tồn tại", S04 báo "email chưa đăng ký". **Chưa chạy thì S05/S04 lỗi ngay ở nút gửi mã.** |
| 012 | `email_taken()` đọc `full_name` từ metadata auth thay vì `users.full_name` (trigger 001 điền cột đó bằng phần trước `@`, nên nó không bao giờ rỗng). **Chưa chạy thì người bỏ dở wizard bị S05 báo "email đã tồn tại".** |
| 013 | **Đã chạy 21/09/2026.** Gộp schema dược sĩ: 5 bảng mới, thay hẳn `pharmacist_applications` của 007 (bảng cũ đếm được 0 dòng trước khi drop), bucket `pharmacist-docs`. Kiểm tra sau khi chạy ra đủ 6 bảng có policy. Kèm `auto_approve_application()` **chỉ dành cho dev** |
| 014 | **Chưa chạy, cố ý** — gỡ tự duyệt. Đồ án capstone, không phát hành, nên tự duyệt giữ tới khi cần thử luồng duyệt thật |
| 015 | Trả lại khoá ngoại `pharmacist_profiles.application_id` |
| 016 | **Đã chạy 24/09/2026.** `email_taken()` đọc `terms_accepted_at` thay cho `full_name`, backfill cờ cho mọi tài khoản đã có mật khẩu. Chưa chạy thì người đăng ký email trước đây, lần đầu đăng nhập Google, bị bắt đi lại S46/S47 |
| 017 | **Đã chạy 25/09/2026.** Ba hàm duyệt của Admin, chỉ `service_role`/SQL editor gọi được — xem mục dưới. Thêm `payout_accounts.rejection_reason`. Có 017 rồi thì chạy 014 lúc nào cũng được mà không khoá cửa vào chế độ dược sĩ |
| 018 | **Đã chạy 25/09/2026.** Khoá cột `pharmacist_profiles`: trước đó dược sĩ PATCH được mọi cột hàng của mình, kể cả `suspended` (tự gỡ tạm ngưng) và `licence_number`. Chỉ mở 7 cột app ghi. Thêm cột mới mà app cần ghi thì phải thêm vào grant |
| 019 | **Đã chạy 27/09/2026.** Thông tin nhận tiền lưu dạng thô: thêm `bank_bin` (BIN NAPAS 6 số), bỏ `not null` ở `payment_qr_path`. p44/p32 đọc ảnh VietQR ngay trên máy hoặc cho nhập tay, không tải ảnh QR lên nữa; QR dựng lại bằng `buildVietQr` (`lib/pharmacist/data/vietqr.dart`). **Chưa chạy thì nộp hồ sơ dược sĩ và đề nghị đổi tài khoản đều lỗi**. Số 019 chỉ còn file này; hàm mời thành viên gia đình (từng cũng mang số 019) đã chuyển sang 036 |
| 020 | **Đã chạy 27/09/2026.** Giấu `pharmacist_profiles.suspension_reason` khỏi người khác (grant SELECT theo cột), chủ hồ sơ đọc qua `my_suspension_reason()`. Hệ quả: **`select=*` trên `pharmacist_profiles` bị từ chối** — liệt kê cột. Thêm cột mới thì thêm vào grant SELECT. Chạy cùng bản app có nó (p49 gọi hàm mới) |
| 021 | **Chưa chạy.** Bảng token Zalo OA cho OTP qua ZNS — RLS bật, 0 policy **cố ý** (chỉ service_role). Xem `docs/zns-setup.md` |
| 023 | **Chưa chạy.** `monthly_active_users()` — số người dùng hoạt động 30 ngày, đếm từ `auth.sessions` + `last_sign_in_at`, chỉ trả một con số. Grant `authenticated`; hiện ở S02 thì phải thêm `anon`. App gọi `supabase.rpc('monthly_active_users')` |
| 024 | **Đã chạy 29/09/2026.** Bucket riêng tư `temporary-health-reports`, bảng metadata chỉ dành cho database role `service_role`, và RPC thay báo cáo theo user cho DFOI-59. Backend dùng `SUPABASE_SECRET_KEY=sb_secret_...`; không đưa key này vào Flutter. |
| 025 | **Đã chạy 29/09/2026.** Tra thuốc cho trợ lý AI: mở đọc `commercial_drugs` + `clinical_monographs` (block 6 của 005), `pg_trgm` + `unaccent`, RPC `find_drugs(names[])` và `monograph_names()` (security invoker, chỉ `authenticated`). **Chạy trước khi deploy BE có agent** — thiếu thì mọi câu hỏi AI trả 502 |
| 026 | **Đã chạy** (trước khi merge mobile #24, 30/09/2026). `find_drugs` khớp tên hoạt chất theo khoá chính tả (`drug_key()`: Amoxicillin = Amoxicilin, chl→cl, y→i, muối kali/natri), tách `hoat_chat_chinh` theo `; , + / & :` và "và". `commercial_drugs.monograph_id` rỗng ở mọi dòng nên thuốc chỉ nối được tới chuyên luận qua bước này — thiếu nó thì trợ lý không biết Augmentin có amoxicilin, kiểm dị ứng theo biệt dược không chạy. Chạy sau 025, chạy lại được |
| 027 | **Đã chạy thủ công trên hosted Supabase dưới tên query 028.** `vital_readings` lưu lịch sử huyết áp/đường huyết theo thời gian, có own-row RLS cho `authenticated`. |
| 028 | **Bỏ trống.** 027 đã chạy trên hosted dưới tên query 028. Không dùng lại số này |
| 029 | **Được thay thế bởi 030.** Không cần chạy riêng nếu 030 đã được áp dụng. |
| 030 | **Chưa chạy.** Thêm `heart_rate` và `is_medication_taken` cho bản ghi huyết áp; cập nhật constraint thành tâm trương 15–250, nhịp tim 15–300 và đường huyết 1,0–60,0. Migration này thay thế constraint của 029 nên có thể chạy trực tiếp sau khi bảng đã tồn tại. |
| 031 | **Chưa chạy.** Thêm `insulin_units numeric(6,2)` tùy chọn cho bản ghi đường huyết và cập nhật shape constraint. Chạy sau 030; khoảng 0,01–1.000 chỉ là kiểm tra dữ liệu nhập/lưu trữ, không phải hướng dẫn liều dùng. |
| 032 | **Đã chạy 05/10/2026.** Thực phẩm cho trợ lý AI: `foods` (853 món chụp từ API tra cứu của Viện Dinh dưỡng + món USDA, giá trị /100 g, `tags` = nhóm tương tác thuốc–thực phẩm, `usda_fields` = cột lấy từ USDA SR Legacy, `citation` = câu trích nguồn — **dùng số của món nào thì trích nguyên câu đó**), `food_tags`, RPC `find_foods(names[])` (khớp tên Việt, alias, tên Anh; chỉ `authenticated`). File này chỉ có schema, dữ liệu ở 035: chạy 032 rồi 035 ngay sau, cả hai sau 025 (cần `f_unaccent`). Ngưỡng tag là tạm, chờ dược sĩ duyệt |
| 033 | **Đã chạy 03/10/2026.** Lịch sử trò chuyện AI (DFOI-222): `ai_chat_sessions` + `ai_chat_messages`, RLS own-row; trigger security definer cập nhật `updated_at`/`message_count`/`preview` của phiên. Chưa chạy thì S28 vẫn chat được nhưng không lưu, S50 báo lỗi. |
| 034 | **Đã chạy 03/10/2026.** Đánh giá câu trả lời AI (DFOI-223): `ai_message_feedback`, một phiếu 👍/👎 mỗi tin trợ lý (unique `message_id, user_id`), lý do/ghi chú chỉ khi 👎, RLS own-row và chỉ chấm tin trợ lý của chính mình. Câu query cuối file liệt kê các câu bị 👎 kèm câu hỏi — dùng khi xem lại chất lượng trợ lý. Chạy sau 033 |
| 035 | **Đã chạy 05/10/2026.** Quá lớn để lưu thành query đặt tên/chia sẻ trong SQL editor của Supabase — chạy lại thì mở file này. Dữ liệu `foods` cho 032 (859 món, một câu insert ~250 KB), **sinh bởi `scripts/foods/build.py`** — sửa CSV nguồn rồi build lại, đừng sửa tay. Chạy ngay sau 032. Trước đây mang số 032, trùng với file schema |
| 036 | **Chưa rõ đã chạy chưa.** Hàm cho mời thành viên gia đình (Phú, DFOI-38): `get_user_id_by_email()`, `force_add_family_member()`, security definer. Trước đây mang số 019, trùng với 019 payout. **Hở, 042 xoá cả hai hàm** — đừng chạy lại 036 sau 042 |
| 037 | **Đã giữ chỗ.** `patient_caregiver_dashboard` — Huy, `feature/dfoi-39-patient-caregiver-dashboard` (trên nhánh đang là `032_…`) |
| 038 | **Đã chạy 06/10/2026.** `get_family_group_members()` (Phú, dfoi-41, từng là 023) sửa kiểu cột; chỉ chủ nhóm hoặc thành viên của chính nhóm đó gọi được, chặn anon. Chạy sau 022 |
| 039 | **Đã chạy 06/10/2026.** `claim_missed_dose_alerts()` (Phú, DFOI-44, từng là 024), chỉ `service_role` |
| 040 | **Đã giữ chỗ.** `daily_health_tips` — Huy, `feature/dfoi-58-daily-health-tips` (đang là `025_…`) |
| 041 | **Đã chạy 05/10/2026** (55 005 dòng, 0 số mũ). Lần đầu BƯỚC 3 lỗi vì `ham_luong varchar(1000)` (Prevenar 20) — đã nới lên 2000; schema.sql không ghi độ dài varchar, bảng thật có. Thay toàn bộ `commercial_drugs` bằng bản dump API của DAV ngày 03/10/2026 (55 005 thuốc) — bảng cũ nhập qua Excel có 24 297 `so_dang_ky` bị đổi thành số mũ ("8.9311E+11"). Giữ mọi cột cũ (008/025/026 đọc), thêm `dav_id` (unique); mọi dòng mang **uuid mới**. Dữ liệu không commit. Chạy cả file 041 (tạo bảng nạp) → `python scripts/drugs/load.py` (REST, cần `SUPABASE_URL` + `SUPABASE_SECRET_KEY`; hoặc dán các file `build.py` sinh ra) → chạy lại cả file 041 (kiểm đủ dòng rồi thay trọn một lần). **Từ chối nếu `medication_plans.commercial_drug_id` còn trỏ vào bảng** — không tự null. Kiểm trên PGlite: `scripts/drugs/test041.mjs` |
| 042 | **Đã chạy 06/10/2026.** Bịt lỗ nhóm gia đình: 022 tắt RLS `family_relationships` nên ai cũng tự gắn mình làm caregiver của người khác và đọc thuốc của họ (005 block 4 cho caregiver đọc qua bảng này); 036 làm được điều đó kể cả khi chưa đăng nhập; token mời ai cũng đọc được. Bật lại RLS, dòng quan hệ chỉ sinh ra qua `accept_family_invite`, client chỉ sửa được `leave_requested`, xoá `force_add_family_member`/`get_user_id_by_email`. Chạy sau 022, 036, 038. Kiểm trên PGlite: `scripts/family/test042.mjs` |
| 043 | **Đã chạy 06/10/2026.** `043_family_edit_and_email_invites`. (1) Chủ nhóm mặc định sửa được thuốc của thành viên (quyết định 06/10/2026): `accept_family_invite` tạo quan hệ với `can_edit = true`. Quan hệ đã có **không** tự bật (trước 042 có thể có dòng tạo mà người kia không đồng ý) — kiểm từng dòng rồi bật trong SQL editor. Client vẫn không ghi được `can_edit`. (2) Mời bằng email: `invite_family_member_by_email()` chỉ tạo lời mời chờ gắn với đúng người đó (`family_invites.invitee_id`), người nhận thấy ở S11 qua `my_family_invites()` rồi chấp nhận (S99) hoặc `decline_family_invite()`. **Không bao giờ thêm thẳng người khác vào nhóm** (cái lỗ của 036). Chạy sau 042. Kiểm: `scripts/family/test042.mjs` |
| 044 | **Đã chạy 07/10/2026.** `drug_interactions`: 39 cặp tương tác tuyển chọn (28 thuốc–thuốc, 11 thuốc–thực phẩm theo `food_tags` của 032), viết tay từ tờ HDSD được FDA duyệt — chuyên luận thường trống phần tương tác. RLS chỉ đọc cho `authenticated`; sửa/duyệt trong SQL editor. **Chưa được dược sĩ duyệt**: dược sĩ duyệt từng dòng bằng `update … set reviewed_by, reviewed_at` (câu mẫu đầu file), BE cache 1 giờ. Kèm alias "rượu" cho foods 14012 (trước đó "rượu" khớp nhầm "Rươi"; nguồn ở `scripts/foods/aliases.csv`, 035 đã build lại). Chạy sau 032/035, **trước khi deploy BE có `InteractionTable`** (thiếu bảng thì BE chỉ dùng chuyên luận, không lỗi). Kiểm: `scripts/interactions/test044.mjs`. Sửa nội dung một dòng rồi chạy lại thì dòng đó mất dấu duyệt; dòng bỏ khỏi file bị xoá |
| 045 | **Đã chạy 07/10/2026.** `045_family_invites_lockdown`: thay policy FOR ALL của 022 trên `family_invites` bằng ba policy hẹp + grant theo cột — client chỉ còn tạo mã/QR chung (`caregiver_id, token, expires_at`, không `invitee_id`) và thu hồi (`status = 'revoked'`). Trước đó người đăng nhập tự chèn được lời mời giả gắn với bất kỳ ai (dội S11 của người khác, mỗi hàng giả là một push). Mời email, chấp nhận, từ chối vẫn qua RPC của 042/043. Chạy sau 043. Kiểm: `scripts/family/test042.mjs` (in `045 OK`) |
| 046 | **Đã chạy 07/10/2026.** `046_fcm_token_one_owner`: một `fcm_token` chỉ thuộc một tài khoản — trigger security definer `private.fcm_token_one_owner`: ghi token cho tài khoản này thì gỡ token đó khỏi mọi tài khoản khác; chạy lần đầu gỡ mọi token đang trùng (chủ thật ghi lại khi mở app). Trước đó đăng xuất không xoá token, máy dùng chung vẫn nhận nhắc thuốc (có tên thuốc) và lời mời của người cũ. App giờ xoá token khi đăng xuất (`unregisterPushToken`); trigger lo trường hợp đăng xuất lúc mất mạng. Kiểm: `scripts/users/test046.mjs` |
| 046 (Huy) | **Đã chạy** (Huy tự chạy, 07/10/2026). `046_drug_dictionary` — **trùng số với dòng trên, chấp nhận**: cả hai đã chạy trên hosted, đừng đổi số file nào. Nhánh `feature/dfoi-50-drug-dictionary-search` |
| 047–049 | **Huy giữ** (`047_drug_dictionary`, `048_drug_dictionary_search_performance`, `049_drug_dictionary_packaging`), cùng nhánh dfoi-50 |
| 050 | **Huy giữ** — `050_drug_dictionary_hide_inactive_registrations`, mobile PR #50 |
| 051 | **Chưa chạy, chờ bản app.** `051_hide_fcm_token`: grant SELECT `users` theo cột, mọi cột trừ `fcm_token` (cùng cách với 020). Trước đó người nhà / bên kia phiên tư vấn đọc được token qua policy 002, ghi nó vào hàng của mình là trigger 046 gỡ token của nạn nhân → nhắc thuốc dừng im lặng. Hệ quả: **`select=*` trên `users` bị từ chối** — liệt kê cột; thêm cột mới vào `users` thì chạy lại file (nó đọc danh sách cột thật). **Chạy sau khi bản app có `loadProfile()` liệt kê cột đã tới mọi máy** (kể cả bản QA), bản cũ lỗi màn hồ sơ. Kiểm: `scripts/users/test051.mjs`. Số kế tiếp còn trống: **052** |

Viết migration mới thì đánh số tiếp, để `create or replace` / `if not exists`
cho chạy lại được, và ghi câu query kiểm tra ở cuối file.

Mỗi số chỉ một file. Trước khi tạo migration, lấy số kế tiếp **chưa dùng trên
`mobile/dev` và chưa giữ chỗ trong bảng trên**, rồi thêm dòng giữ chỗ của mình vào
bảng ngay trong PR đó. Ai đang có nhánh mở thì đổi tên file sang số đã giữ trước
khi merge. Số bỏ trống (028) cứ để trống, đừng dồn số.

## OTP qua Zalo ZNS — code xong, chưa bật

Supabase Auth sinh OTP số điện thoại như thường; Send SMS Hook gọi Edge Function
`supabase/functions/send-sms-zns` để gửi mã qua một template ZNS thay vì SMS.
Edge Function chứ không phải BE Render: hook chỉ chờ vài giây, Render free ngủ
dậy mất ~30s. Toàn bộ việc ngoài code (OA, template, secret, bật hook, token
đầu tiên) ở `docs/zns-setup.md`. Màn đăng nhập bằng SĐT chưa làm.

## Việc của Admin trong lúc dev

Chưa có web Admin. Ba việc Admin làm bằng tay trong SQL editor, qua các hàm của
017. Mỗi hàm kiểm `p_admin` có role ADMIN, nên cần một tài khoản ADMIN trước:

```sql
update public.users set role = 'ADMIN' where email = '<email của bạn>';
```

| Việc | Gọi |
|---|---|
| Duyệt / từ chối đề nghị đổi tài khoản nhận tiền (p32) | `select review_payout_change('<payout id>', '<admin id>', true, null);` — từ chối: `false, '<lý do>'`, lý do hiện trên p32 |
| Xác minh chứng chỉ tải sau (p09) | `select verify_credential('<credential id>', '<admin id>');` |
| Duyệt / từ chối hồ sơ dược sĩ | `select review_pharmacist_application('<application id>', '<admin id>', true, null);` — **hiện chưa cần**: trigger tự duyệt của 013 duyệt mọi hồ sơ ngay khi nộp. Muốn thử p05 thì đặt hồ sơ về `PENDING` và `users.role` về `PATIENT` bằng tay |

Từ chối không gửi push, dược sĩ thấy lý do khi mở p32. Từ chối phải có lý do,
thiếu thì hàm báo `reason required`.

Đừng đổi tên tham số của `review_pharmacist_application`: `PharmacistService`
của Spring Boot (`drfamilyoi/drfamilyoi-backend`) gọi đúng
`p_application, p_admin, p_approve, p_notes`.

Flow test đầy đủ cho màn dược sĩ: `docs/qa/2026-09-25-sprint2-pharmacist.md`.

## Git

**Nhánh chính giờ là `dev`** trên remote `mobile` (`drfamilyoi-mobile`), từ
26/09/2026. `dev` = `feat/merge-pharmacist` + PR #17 của Phú (dựng lại nền,
đổi sang `phosphoricons_flutter`). Mở nhánh mới từ `mobile/dev` cho mỗi việc,
PR về `dev`. Hai app đã gộp thành một APK; chế độ dược sĩ nằm trong
`lib/pharmacist/`, vào qua `enterPharmacistMode()`.

| | |
|---|---|
| `mobile/dev` | **Nhánh chính** |
| `mobile/feat/merge-pharmacist` | Đứng yên ở `30789fe`, đã nằm trong `dev` |
| `mobile/user-app` | Đã bỏ. Bản app người dùng trước khi gộp, không có các fix sau đó |
| `origin/dev` (`drfamilyoi-mobile-pharmacist`) | App dược sĩ trước khi gộp, đã chép nguyên vào `lib/pharmacist/`. **Khác `mobile/dev`** — cùng tên, khác repo |
| `origin/user-app` | Bản sao cũ đứng yên từ `8821904` |

Icon: `phosphoricons_flutter` trả `PhosphorDuotoneIconData`, **không phải
`IconData`**. Truyền nó vào `Icon(...)` là TypeError lúc build (không lỗi lúc
analyze khi biến là `dynamic`). Dùng `PhosphorIcon(...)`.

Build từ thư mục/nhánh nào thì ra APK đó. Một clone còn đứng ở `user-app` sẽ
build ra app cũ: không có fix màn dược sĩ nháy lúc khởi động, không có luồng
Google mới. Nhìn `git branch -vv` trước khi build, tên thư mục không nói gì.

Hai thứ dễ mất việc người khác:

- `mobile/user-app` từng bị force-push ít nhất hai lần (`7550add` → `8bf23c2` →
  `d33b4fb`). `git fetch` trước khi làm gì, đừng rebase nhánh chung, đừng
  force-push nhánh chung.
- Mọi nhánh ở đây chung gốc `376941f`, nên git merge được bất kỳ cặp nào mà
  không cản. Đừng merge `user-app` hay `origin/dev` ngược vào nhánh chính.

## Cấu trúc

```
lib/prototype/   55 màn tap-through, bám theo danh sách 100 use case
lib/features/    phần đã nối thật (auth, profile)
lib/pharmacist/  chế độ dược sĩ; screens/ chia file theo chức năng (duty, bookings…)
lib/data/models/ model sinh từ schema
migrations/      SQL, chạy tay trong Supabase
docs/            backend-boundary.md — bảng phân chia từng bảng
```

Màn prototype đặt tên theo số (S07, S28, S54…) và use case (UC-15, UC-43…). Nối
một màn vào dữ liệu thật thì giữ nguyên số đó để còn tra ngược.

Bên dược sĩ, class là **số + chức năng** (`P11OnDuty`, `P36Settings`), route key
vẫn chỉ là số (`'p11'`). Màn mới đặt theo đúng kiểu đó; đừng bỏ số.
