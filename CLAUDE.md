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
- Dược sĩ dùng app bằng tài khoản người dùng **khác** (DFOI-324): P07 → "Dùng tài
  khoản người dùng" mở S02 (arg `'switch'`, có nút back, không DoubleBackToExit)
  hoặc S05 trên Navigator gốc, đè lên chế độ dược sĩ, **không đăng xuất trước** —
  huỷ là quay lại P07 với phiên còn nguyên. Tài khoản khác vào phiên (đăng nhập,
  hoặc OTP của S05) thì `onAccountSwitched()` gỡ route chế độ dược sĩ cũ và dọn
  `aiChat`; `enterPharmacistMode` thấy uid đã đổi thì không tự điều hướng. Push
  của dược sĩ thôi về máy này nhờ trigger 046. Chặn khi đang trong ca hoặc còn
  phiên ACTIVE (`userAccountBlocker`).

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
| `POST /ai/chat` | Trợ lý AI (S28, `lib/features/ai/`) — giữ key Gemini; agent tra `find_drugs` (025), `find_foods` (032) và `find_lifestyle` (087, chỉ nêu chủ đề) trước khi trả lời. Hội thoại lưu ở Supabase (033, app ghi thẳng), BE vẫn stateless. Nhờ soạn lịch thì trả thêm `schedule` (DFOI-46): thẻ UC-41 ở S28 → S30 → S19 điền sẵn, người dùng tự lưu. S27 (DFOI-57) hỏi một câu cố định qua endpoint này. **Luật cứng sau model** (`SafetyRules`, BE): câu tự hại trả lời cố định trước cả hạn mức và Gemini; quá liều / dấu hiệu cấp cứu (115), đổi–ngưng liều, trẻ em, thai kỳ, hỏi hộ, bản nháp đổi liều/xoá lịch thì nâng `risk` + một câu cố định + nút hỏi dược sĩ; chỉ nâng, không hạ. Model `gemini-4-hydrogen` từ 22/11/2026. Tài liệu bảo vệ: `docs/ai-safety-defense.md`. **Hạn mức theo gói** (DFOI-318, 102): mỗi tin trừ 1 trước khi gọi Gemini, Gemini lỗi thì trả lại; hết lượt là 429 `{code: AI_QUOTA_EXHAUSTED, pool, period, limit, resetsAt, plan, upgradeTo}` (khác 429 `too many requests` của giới hạn 30 lần/giờ). S28 đọc `rpc('my_ai_quota')`; "Giải thích thêm" ở S23/S24 cũng tính 1 tin và vào lịch sử |
| `POST /ai/medication-check` | Trước khi S19 lưu một thuốc (`checkBeforeSaving`, có xung đột thì mở S23) và ở S24 (gửi `{}`: chỉ các thuốc đang dùng — **bỏ hẳn khoá `name`**, `"name": null` là 400). DFOI-42/60. Có `name` thì chỉ trả xung đột dính tới thuốc đó (lưu Vitamin C không hiện lại cặp Warfarin–Aspirin cũ); `{}` trả mọi xung đột. Không gọi AI — chạy được cả khi chưa có key Gemini. `unverified` = thuốc không tra được; `uncheckedProfile` = dị ứng/bệnh nền quá ngắn để đối chiếu ("Gan", "Sữa") — app nói rõ là chưa kiểm, không im lặng. Máy chủ bận thì vẫn cho lưu kèm toast "chưa kiểm tra được". `{"names": [...]}` (1–30, S22 lưu cả đơn, DFOI-343) kiểm các thuốc đó với nhau và với thuốc đang dùng. `DUPLICATE` (CAUTION) = hai thuốc cùng hoạt chất (Hapacol + Panadol). "Thuốc đang dùng" là ACTIVE **và** `end_date >= hôm nay`. Tương tác: câu trong chuyên luận **và** 39 cặp tuyển chọn của 044 (kiểm trên dữ liệu thật 05/10, chỉ chuyên luận thì bắt 8/25 cặp kinh điển) — cặp tuyển chọn có `source` (tờ HDSD) thay cho `evidence`, kèm câu "chưa được dược sĩ duyệt" tới khi duyệt. `foods` = lưu ý thực phẩm (Warfarin ↔ rau giàu vitamin K): không bao giờ chặn lưu, không tính vào `risk`; S23 liệt kê cùng xung đột, hoặc S19 lưu xong mở S23 chỉ để đọc (`SavedWithNotes`). "Không thấy" vẫn không phải "an toàn" |
| `POST /ai/prescription-ocr` | S21 → S22 (DFOI-41): multipart `image` (JPG/PNG/WEBP, ≤ 8 MB), Gemini đọc ảnh toa và trả `{drugs: [{name, strength, perTime, instructions, durationDays, quantity, quantityUnit, unclear}]}` (`quantity`/`unclear` từ BE `feat/ocr-quantity-unclear`; BE cũ không gửi thì app coi như không có). BE không lưu ảnh. `OcrService` gọi trước (chờ 45 s vì Render ngủ); lỗi gì, mất mạng hay chưa đăng nhập thì đọc trên máy bằng ML Kit (`joinRows` + `parsePrescription`). `sourceInfo` ở S22 nói đường nào đã chạy. Cả hai không ra thuốc nào thì S21 hiện màn dự phòng (DFOI-313): `OcrFailure` mọi trường hợp mở đầu bằng "Không nhận dạng được đơn thuốc. Vui lòng thử lại.", kèm lý do OCR_001 ảnh không có chữ, OCR_002 có chữ mà không ra thuốc (không phải đơn thuốc), OCR_003 ML Kit lỗi — kèm mẹo chụp và Chụp lại / Chọn ảnh khác / Nhập tay; OCR_004 là bị từ chối quyền camera. Ảnh lấy từ camera hoặc thư viện (S18, bộ chọn ảnh hệ thống — DFOI-314) và bị xoá khi rời S21. Chung hạn mức 30 lần/giờ với `/ai/chat`. Kết quả nào cũng chỉ là nháp, không thuốc nào được lưu mà không qua luật kiểm của S19 và kiểm tra an toàn (DFOI-291). S22 (DFOI-343): tick các dòng đủ liều + lịch theo bữa (`OcrDraft`, `medicationError`), dòng thiếu số ngày tick được và hỏi "Uống mấy ngày?" (số ngày hoặc Dài hạn; "Chọn tất cả" hỏi một lần), độ tin cậy thấp phải xác nhận, thuốc cùng tên đang dùng thì không lưu thêm (chạm để sửa thuốc cũ), ô bị khoá chỉ báo lý do chứ không mở S19; "Xác nhận & lưu" kiểm cả lô một lần (`checkAll`), có xung đột thì chưa lưu gì và S23 (`BatchConflicts`) cho bỏ chọn / quay lại / "Vẫn lưu cả lô" (chỉ khi không có HIGH). Chạm một dòng vẫn mở S19 lưu riêng. **Độ tin cậy** (`ocr_confidence.dart`, Fu 18/11) không còn cố định 95%: trừ điểm theo dược thư (`lookupOcrName` qua `search_drug_dictionary*`: khớp / gần giống — gợi ý "Dùng tên …" / không có), chữ số lẫn trong tên (n ↔ 11), hàm lượng lặp, `unclear` của Gemini, ML Kit, thiếu liều/lịch/số ngày; < 70% đỏ và phải xác nhận, < 85% vàng. **Số lượng trên đơn** (`quantity`, chỉ khi cùng đơn vị viên) thành tồn kho và được đối chiếu với liều × số cữ × số ngày (`CourseCheck`: "Thiếu 1 viên…" / "Dư …"); chia hết thì tự điền số ngày. Dòng lưu ở S19 đếm vào "Đã lưu" |
| `POST /family/invites/{id}/notify` | Ngay sau `invite_family_member_by_email` (`inviteByEmail`, không chờ, lỗi bỏ qua): push "Lời mời vào nhóm gia đình" tới người được mời, kênh Android `family_invites`, data `type=FAMILY_INVITE`. Bấm thông báo (app đang chạy hoặc chạy nền) mở S11; app đã tắt hẳn thì mở như thường. BE chỉ nhận lời mời chờ của chính người gọi, 10 phút một push mỗi lời mời; 202 cả khi không gửi được |
| `POST /subscriptions/checkout` | S38 mua/gia hạn gói (DFOI-51; GOLD bán lại từ 096): `{package: FAMILY\|GOLD, gateway: VNPAY\|MOMO\|PAYOS, period?: MONTHLY\|YEARLY}` (mặc định MONTHLY) → `checkoutUrl` (mở bằng trình duyệt) và với PayOS thêm `qrCode` (VietQR). App **không gửi số tiền**. 409 `checkout in progress` (DFOI-398, 114): đã có thanh toán gói đang mở < 15 phút — S38 đọc dòng PENDING của mình, cho "Để sau" hoặc huỷ bằng `POST /payments/{id}/cancel` (nhận cả thanh toán gói) rồi mở lại. 409 `lower plan than active` (DFOI-385, migration 116): không mua gói thấp hơn gói đang hiệu lực của chính mình — chỉ gia hạn cùng gói hoặc nâng cấp |
| `POST/GET /api/v1/orders`, `GET …/{id}`, `POST …/{id}/cancel\|transfer\|received\|checkout` (người dùng), `POST …/{id}/accept\|refuse\|price` (dược sĩ), `POST /jobs/orders/routing` (cron) | Đơn thuốc (DFOI-455/458/459/463, migration 136). Tạo: `{forMemberId?, deliveryMethod: DELIVERY\|PICKUP, deliveryAddress?, note?, items: [{drugId, quantity}]}` (1–30 dòng). `GET ?role=USER\|PHARMACIST&status=&limit=&before=` (155, DFOI-472: `status` cách nhau dấu phẩy, `GONE` = đơn đã rời dược sĩ; trả `{items, next}`, `next` làm `before` của trang sau; S66/p59 đọc 20 đơn mỗi trang). Lên đơn: `{items: [{id, unitPriceVnd?, available?, packaging?, rx?, rxReason?}], deliveryFeeVnd?}` (phí 0–100.000₫, DFOI-498; `rx` = liều của dòng, DFOI-497 / 182). Checkout `{gateway}` → `{paymentId, amount, checkoutUrl, qrCode}`, rồi `GET /payments/{id}` như S38. Huỷ chỉ trước khi trả (409 `a paid order cannot be cancelled`); dược sĩ huỷ / từ chối phải có `reason`. Push kênh `orders`, data `type` + `orderId`: `ORDER_NEW`/`ORDER_PAID`/`ORDER_CANCELLED`/`ORDER_DELIVERED` → dược sĩ, `ORDER_ACCEPTED`/`ORDER_PRICED`/`ORDER_CANNOT_FULFIL`/`ORDER_UNASSIGNED`/`ORDER_CANCELLED` → người dùng. S66 (`'s66'`, không đối số = danh sách, có id = chi tiết) |
| `POST /api/v1/orders/{id}/items/{itemId}/substitute`, `…/substitute/answer` | Thuốc thay thế (DFOI-464, migration 138): dược sĩ giữ đơn ACCEPTED gửi `{drugId, quantity?, note?}` từ p59 (chọn ở dược thư); khách trả lời `{accept}` ở S66 hoặc thẻ ghim trên chat của đơn, app kiểm tương tác lại (`POST /ai/medication-check {names, patientId}`) trước khi chọn. Còn đề nghị chờ khách thì `/price` 409. Push đơn kênh `orders` mang `orderId`, `role`, `recipientId`; BE ghi một hàng hộp thư mỗi người. Dược sĩ mở p59, khách mở S66 (DFOI-460) |
| `POST /api/v1/consultations/checkout` | S31 (bảng gửi yêu cầu) và S55 → `ConsultationPaymentView` (DFOI-308): trả trước từng phiên/lịch hẹn, `confirm_payment` mới tạo yêu cầu. 409/4101 khung vừa có người đặt, 503/4201 cổng chưa cấu hình, 502/4202 Giá cố định `platform_settings.consultation_price_vnd` (106, 50.000₫). Còn lượt thì app không mở checkout. **Không có `pharmacistId` (và không `startsAt`) = tìm nhanh trả phí** (130): nút "Gọi dược sĩ ngay · giá" ở S31 khi hết lượt; trả xong `GET /payments/{id}` có `planRequestId` → `PlanCallWaitingView(paid: true)`, mọi dược sĩ đang trực nhận push `PLAN_CALL_REQUEST`, người nhận đầu tiên thành dược sĩ của thanh toán. Huỷ / hết hạn tự hoàn tiền. 409/4004 không ai trực, 409/4016 đang có yêu cầu/phiên khác |
| `POST /api/v1/history/{rpc}` | Ba RPC lịch sử của 084 (`consultation_history`, `…_item`, `…_totals`) qua BE với token của người gọi, cache Redis 30 s mỗi người, xoá sớm khi kết thúc / đánh giá phiên. `HistoryApi` gọi đây trước, lỗi hoặc quá 6 s thì gọi thẳng RPC như cũ. Redis (Render Key Value `drfamilyoi-cache`) còn cache danh bạ dược sĩ 30 s, `find_drugs`/`find_foods` 24 h và đếm 30 tin/giờ của AI; thiếu `REDIS_URL` hay Redis lỗi thì mọi thứ như không có cache. Cài đặt ngoài code + cách gỡ: `docs/redis.md` của repo BE |
| `POST /jobs/payments/refunds` | Cron `*/5` (DFOI-308), không phải client: hoàn tiền tự động cho yêu cầu/lịch hẹn không thành |
| `GET /payments/{id}` | Màn chờ của S38: hỏi lại tới khi `PAID`/`FAILED`/`CANCELLED`. Quá 10 giây còn chờ thì BE tự hỏi cổng — mất callback vẫn kích hoạt được. URL quay về app không phải bằng chứng thanh toán |
| `GET /subscriptions/cancel-preview`, `POST /subscriptions/cancel` | S39 huỷ gói (DFOI-295): xem trước đúng những gì bị ảnh hưởng (nhóm đóng băng, thành viên tạm khoá, số lịch hẹn bị huỷ — bằng chính hàm huỷ chạy rồi hoàn tác), rồi huỷ ngay, không hoàn tiền, `{reason?}` ≤ 500 ký tự. 409 = không còn gói nào để huỷ. Push `SUBSCRIPTION_CANCELLED` kênh `payments` → S39 |
| `POST /jobs/subscriptions/expiry` | Cron 5 phút (DFOI-233), không phải client: báo `SUBSCRIPTION_EXPIRED` một lần cho người bị hạ gói, huỷ lịch hẹn sắp tới của người không còn Gold — push `BOOKING_CANCELLED` (kênh `bookings`, data `bookingId` + `role`) cho cả bệnh nhân (`PATIENT` → S51) và dược sĩ (`PHARMACIST` → p47) |
| `ALL /payments/webhook/:gateway` | VNPay / MoMo / PayOS gọi vào, không phải client. `POST /payments` theo phiên và `POST /withdrawals` đã gỡ 09/10/2026 |
| `POST /pharmacist/apply` | **Hỏng, cố ý** — còn ghi cột thời 007. Đừng gọi |
| `POST /api/v1/pharmacist-applications` | p44 nộp hồ sơ dược sĩ (DFOI-384, từ bản app này; trước đó app ghi thẳng Supabase): multipart theo `PharmacistApplicationForm` — `licenceNumber` (luật DFOI-337, bỏ khoảng trắng), `licenceIssuedOn` `yyyy-MM-dd` (01/01/1990…hôm nay), `proposedFeeVnd` 50000, `specialties` là phần lặp không tên tệp, giấy tờ là tệp. BE tải lên `pharmacist-docs/<uid>/` rồi mới tạo hồ sơ (lỗi thì xoá tệp). 400/409 `{error}` hiện trên form |
| `POST /pharmacist/applications/:id/review` | Admin duyệt |
| `POST /jobs/application-prechecks` | Cron mỗi phút (DFOI-336, migration 118), không phải client: kiểm trước hồ sơ dược sĩ PENDING — đủ tệp (CCHN 1, CCCD 2 mặt, chân dung 1), định dạng theo magic bytes, ≤ 5 MB và ảnh ≥ 600 px cạnh ngắn, số CCHN đúng mẫu, Gemini đọc CCHN + CCCD rồi đối chiếu số CCHN / nơi cấp / ngày cấp / họ tên / ngày sinh / số CCCD. Không có key Gemini hay Gemini lỗi thì phần đối chiếu là NEEDS_REVIEW, không chặn hẳn |
| `POST /admin/pharmacist-applications/{id}/precheck` | Admin chạy lại kiểm trước ngay (chỉ hồ sơ PENDING, 409 khác), trả `{precheck_status, precheck_detail}`. `…/review` nhận thêm `acknowledged: true` khi Admin đã tự đối chiếu các mục NEEDS_REVIEW; cổng duyệt của 118 trả 409 `conflict: precheck not passed` |
| `POST /jobs/reminders` | Cron gọi, không phải client |
| `POST /jobs/missed-doses` | Cron gọi (mỗi 5 phút), không phải client (DFOI-44/294): gọi `claim_missed_dose_alerts` (039/069) rồi push người chăm sóc, kênh `missed_doses`, data `type=MISSED_DOSE`, `patientId`, `logId`. Bấm thông báo mở S16 (liều hôm nay của mọi thành viên, DFOI-311; chạm thành viên mở S13 với `get_member_adherence`), không bao giờ mở S25. **Chỉ đặt lịch cron khi APK có kênh `missed_doses` đã ở mọi máy thử**: bản cũ không có kênh, hiện push trên kênh báo thức thuốc (kênh FCM mặc định) và bấm vào mở S25 |
| `POST /jobs/dose-taken` | Cron mỗi phút (DFOI-361, migration 117), không phải client: `claim_dose_taken_alerts` → "Đã uống {thuốc}" / "{tên} đã uống {thuốc} {liều} lúc {HH:mm}." tới người chăm sóc của thành viên vừa uống (không gửi người bấm), kênh `general`, data `type=DOSE_TAKEN`, `patientId`, `scheduleId`, `logId`. Luôn có dòng hộp thư; push chỉ khi bật "Nhắc uống thuốc" và có token. Bấm mở S16 như `MISSED_DOSE` |
| `POST /jobs/plan-calls` | Cron mỗi phút (DFOI-377), không phải client: `claim_plan_call_timeouts` (099), push `CALL_ENDED` cho cuộc hết giờ và `CONSULT_ENDED` cho phiên dùng lượt đã tự kết thúc |
| `POST /api/v1/consultations/plan-calls`, `GET …/plan-calls/{id}`, `POST …/{id}/cancel`, `GET …/plan-calls/pending`, `POST …/{id}/accept`, `POST …/{id}/reject` | Ghép nhanh bằng lượt (DFOI-376, migration 103) — **chỉ tạo phiên**, không tự gọi. Hub S31 "Gọi dược sĩ ngay" (khi `my_call_quota.source ≠ NONE`) → màn chờ `PlanCallWaitingView` (3 phút, hỏi lại mỗi 3 s, "Huỷ yêu cầu", hết giờ "Hiện chưa có dược sĩ rảnh") → có người nhận thì mở chat của phiên; gọi bằng nút gọi sẵn có. Mọi dược sĩ đang trong ca nhận push `PLAN_CALL_REQUEST` (kênh `consultation_requests`, mở p15); p15 có phần "Gọi theo gói" (`PlanCallInbox`, cũ nhất trước, hỏi lại mỗi 5 s). Nhận đầu tiên thắng (khoá hàng), người sau 409 `already taken`; `accepted: false` = bệnh nhân vừa hết lượt. Bệnh nhân nhận `PLAN_CALL_ACCEPTED` (`sessionId`). Lỗi là `{error}` như `/calls`. Từ chối / huỷ / hết hạn không trừ lượt; lịch sử hiện "Trừ 1 lượt". **Từ 135:** body `{free: true, topic, note?, attachmentIds?}` = tư vấn miễn phí (DFOI-445): chỉ dược sĩ 0₫ / "Nhận khách hàng mới" thấy và nhận, phiên `consultation_mode = FREE`, không trừ lượt, video theo luật của 133; 409 `no free pharmacist` → S31 gợi ý đặt lịch / dược sĩ có phí. |
| `POST /api/v1/consultations/{id}/extend` | "Gia hạn" của bệnh nhân trong cuộc gọi dùng lượt (DFOI-377): trừ thêm 1 lượt, thêm 5/10 phút, một lần mỗi phiên. 409 hết lượt / đã gia hạn / hết giờ, 403 không phải bệnh nhân |
| `GET /api/v1/consultations/pharmacists`, `POST /api/v1/consultations`, `GET /api/v1/consultations[/{id}]`, `POST …/{id}/cancel` | **403/4002 từ 082 — chỉ còn tạo qua checkout.** Bệnh nhân chọn dược sĩ và gửi yêu cầu tư vấn tức thì (DFOI-47/235/236, Huy; S31 + màn chờ ở `lib/screens/consultation/`). Yêu cầu hết hạn sau 15 phút ở máy chủ. Chỉ người có gói gồm tư vấn (GOLD, của mình hoặc của chủ nhóm gia đình — `consultation_covered`, 067) mới tạo được; không thì 403/4002. Phản hồi bọc `{code,message,data}` |
| `GET /api/v1/consultations/pending`, `POST …/{id}/accept`, `POST …/{id}/reject` | Hộp yêu cầu của dược sĩ p15 (DFOI-27/237/238, Huy). **Phải đang trong ca mới nhận** (409/4011); ngoài ca vẫn xem và từ chối được. Nhận xong mở p19 của đúng phiên qua `consultationDestinationHandlers[(pharmacist, chat)]` (DFOI-241) |
| `GET/POST /api/v1/consultations/{id}/messages` | Chat chữ của phiên đã nhận, hai phía (DFOI-48/239, Huy; migration 066). Gửi `{id: uuid tự đặt, content, messageType: TEXT}`, hoặc `messageType: ATTACHMENT` + `attachmentIds` (≤ 5 tệp đã tải lên bucket `consultation-attachments`, chú thích được trống — DFOI-335, migration 085); gửi lại đúng id + nội dung là `duplicate: true`, khác nội dung là 409/4014. `GET ?after=<chuỗi số>&limit=` — **chỉ** tiến bằng `nextAfter` của GET. Phiên ACTIVE mới gửi được (không cần đang trong ca), COMPLETED chỉ đọc (409/4013). Push `CONSULTATION_MESSAGE` kênh `consultation_messages`. Màn chat dùng chung `ConsultationChatController`: chat của bệnh nhân (`patient.consultationChat`, `consultation_chat_view.dart`; route s33 cũ chỉ còn là chỗ giữ) và p19 của dược sĩ; màn đang mở tải lại mỗi 5 s |
| `GET /api/v1/consultations/mine?status=ACTIVE\|COMPLETED` | Phiên của người gọi ở vai nào cũng được: p17 liệt kê ca đang dở (DFOI-29 AC5), S42 gắn phiên đã xong vào khiếu nại |
| `POST /api/v1/consultations/{id}/end`, `POST …/rating` | Kết thúc (bên nào cũng được, bấm lại khi đã xong thì trả phiên như cũ, push `CONSULT_ENDED`) và đánh giá 1–5 sao (chỉ bệnh nhân, chỉ phiên COMPLETED, một lần; `users.rating_avg/rating_count` tính lại cùng giao dịch). DFOI-49 |
| `GET/PUT /api/v1/consultations/{id}/note` | Ghi chú riêng của dược sĩ của phiên (DFOI-30), bệnh nhân không bao giờ đọc được; sửa được tới khi phiên COMPLETED |
| `GET /api/v1/consultations/{id}/emr` | Hồ sơ bệnh nhân cho dược sĩ của phiên ACTIVE (p20/p21, DFOI-28/242/243, Huy): mỗi lần mở ghi một dòng nhật ký `emr_access_logs`. 403 khi phiên đã kết thúc hoặc người gọi không phải dược sĩ của phiên. Cần migration 071 |
| `GET /api/v1/pharmacist/reviews?page&size` | Trang đánh giá của chính dược sĩ gọi (DFOI-31): trung bình, số lượt, phân bố sao, danh sách mới nhất trước; bệnh nhân hiện bằng tên gọi |
| `POST/GET /api/v1/reports`, `PATCH /admin/reports/{id}` | Khiếu nại (DFOI-55): mã `KN000001`, tin nhắn đính kèm được chụp lại lúc gửi. Admin (DFOI-20) đổi trạng thái `OPEN/IN_PROGRESS/RESOLVED` + trả lời qua PATCH, người gửi nhận push `REPORT_UPDATED` |
| `GET /api/v1/bookings/slots?pharmacistId=`, `POST /api/v1/bookings`, `GET /api/v1/bookings[/{id}]`, `POST …/{id}/accept`, `POST …/{id}/reject`, `POST …/{id}/join` | **Từ 106: `POST /api/v1/bookings` tạo lịch bằng lượt (còn lượt), hết lượt 403/4002 → checkout.** Từ 176 (DFOI-495) nhận thêm `attachmentIds` (≤ 5): S55 cho đính kèm tệp ghi chú ở cả lịch trả phí, bằng lượt và 0₫. Đặt lịch tư vấn theo khung giờ (DFOI-232, migration 068). Bệnh nhân bấm "Đặt lịch" ở thẻ dược sĩ của S31 (kể cả dược sĩ ngoài ca) → S55 chọn khung trong 8 ngày tới (177) (giờ VN, khung bắt đầu cách hiện tại ≥ 1 giờ) và **gửi lại nguyên chuỗi `startsAt` của `/slots`**; xong về S51. Hết lượt thì 403/4002 → thanh toán; 409/4101 khung vừa có người đặt, 409/4102 đã có 3 lịch chờ/đã xác nhận. Dược sĩ duyệt ở p46 (tab Chờ duyệt / Đã xác nhận / Đã đóng, `sort=startsAt\|createdAt`) và p47 (xác nhận, từ chối kèm lý do ≤ 500 ký tự; 409/4103 là yêu cầu đã hết hạn hoặc đã xử lý). `join` mở từ 5 phút trước giờ hẹn tới hết giờ (409/4104), trả `sessionId`: bệnh nhân vào chat tư vấn, dược sĩ vào p19. Push kênh `bookings`, data `type` + `bookingId`: `BOOKING_REQUESTED` → dược sĩ, mở p47; `BOOKING_CONFIRMED` / `BOOKING_REJECTED` / `BOOKING_EXPIRED` → bệnh nhân, mở S51. Đổi lịch (UC-61) và huỷ (UC-62) chưa làm |
| `POST /api/v1/consultations/{id}/calls`, `POST /api/v1/calls/{callId}/join`, `POST …/{callId}/end` | Gọi thoại/video trong phiên tư vấn (DFOI-56/256, migration 072, ZegoCloud). Bên nào của phiên ACTIVE cũng gọi được: nút gọi ở chat của bệnh nhân và ở p19 → `{type: VOICE\|VIDEO}` trả `{callId, roomId, appId, userId, token}` — app chỉ dùng token, **không bao giờ có AppSign**. 403 không phải người của phiên / phiên không ACTIVE, 409 phiên đã có cuộc đang mở, 503 máy chủ chưa cấu hình gọi. Bên kia nhận push `INCOMING_CALL` (kênh `calls`, data `callId, sessionId, callType, callerName`), bấm Nghe → `join` (409 = cuộc đã kết thúc). Gác máy, từ chối, hết 45 giây không ai vào (CONS_013), lỗi, rời màn: luôn gọi `end` (lặp lại vô hại); bên kia nhận `CALL_ENDED` (chỉ data) và đóng màn. Đồng hồ trên màn chỉ để xem — thời lượng tính tiền lấy từ callback của ZegoCloud. Từ 091 (DFOI-362) đổ chuông **mọi máy** đang đăng nhập của bên được gọi; `join`/`end` gửi `{deviceId}` (id ngẫu nhiên mỗi bản cài, `lib/features/auth/device_id.dart`): máy nghe trước thắng, máy khác nhận `CALL_ANSWERED` (data `callId, deviceId`) và đóng màn đổ chuông, nghe muộn là 409 "đã được nghe trên thiết bị khác". Máy đã đăng ký nhận `INCOMING_CALL` **chỉ có data** (kèm `calleeId`): app tự dựng thông báo reo (`call_notification.dart`, kênh `call_ring`: full-screen trên màn khoá, reo lặp tới khi xử lý, tối đa 50 s), chỉ khi người đang đăng nhập máy đó là người được gọi — máy đã đăng xuất (kể cả lúc mất mạng) không reo. Nền/đã tắt: `onBackgroundMessage` gỡ thông báo khi `CALL_ANSWERED`, thay bằng "Cuộc gọi nhỡ" khi `CALL_ENDED` lúc còn reo. App cũ (chỉ `users.fcm_token`) vẫn nhận thông báo Android tự hiện như trước |

Gọi kèm access token của user: `Authorization: Bearer <access_token>`. Repo BE ở
`github.com/drfamilyoi/drfamilyoi-backend` (nhánh `dev`), `CLAUDE.md` trong đó ghi
chi tiết.

## Ba thứ không được làm

**1. Không ghi `users.role` từ bất kỳ đâu.** Trước đây user tự set mình thành
`PHARMACIST` được — lỗ đó đã bịt bằng column grant trong `migrations/004`. Giờ
role chỉ đổi qua `review_pharmacist_application()` trên BE. Client chỉ được ghi
6 cột: `full_name, phone, address, avatar_url, fcm_token, updated_at`.

**2. Không tính tiền ở client.** Từ Sprint 4 (09/10/2026) không còn phí theo
phiên, ví hay rút tiền. Người dùng mua gói tháng: giá nằm ở bảng
`subscription_packages` (060), BE mở thanh toán bằng `create_subscription_payment()`
và chỉ kích hoạt gói qua `activate_subscription()` sau khi đã kiểm chữ ký callback
hoặc hỏi lại cổng. Dược sĩ nhận `payout_rate_per_call()` (062, 30.000₫) cho mỗi
phiên có cuộc gọi kết nối từ 60 giây (`payable_calls`, 061); thời lượng chỉ lấy
từ sự kiện phía máy chủ. Client không gửi số tiền, không báo thời lượng gọi.
`settle_payment` / `request_withdrawal` (006, 009) còn đó nhưng không ai gọi. Từ 082 tư vấn trả trước từng phiên qua `POST /api/v1/consultations/checkout`; app vẫn không gửi số tiền.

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
| 006, 009 | Hàm tiền của mô hình cũ: `settle_payment`, `request_withdrawal`, hoa hồng 30%. **Không còn ai gọi** từ 09/10/2026 (060–062 thay); bảng `wallets` / `withdraw_requests` giữ nguyên |
| 007 | `pharmacist_applications` + đường duy nhất đổi role |
| 008 | `claim_due_reminders` cho job nhắc thuốc |
| 010 | Ba bucket storage. `avatars` public, hai bucket kia private |
| 011 | `email_taken()` — S05 báo "email đã tồn tại", S04 báo "email chưa đăng ký". **Chưa chạy thì S05/S04 lỗi ngay ở nút gửi mã.** |
| 012 | `email_taken()` đọc `full_name` từ metadata auth thay vì `users.full_name` (trigger 001 điền cột đó bằng phần trước `@`, nên nó không bao giờ rỗng). **Chưa chạy thì người bỏ dở wizard bị S05 báo "email đã tồn tại".** |
| 013 | **Đã chạy 21/09/2026.** Gộp schema dược sĩ: 5 bảng mới, thay hẳn `pharmacist_applications` của 007 (bảng cũ đếm được 0 dòng trước khi drop), bucket `pharmacist-docs`. Kiểm tra sau khi chạy ra đủ 6 bảng có policy. Kèm `auto_approve_application()` **chỉ dành cho dev** |
| 014 | **Không cần chạy nữa.** Trigger tự duyệt của 013 (`auto_approve_application` / `on_application_auto_approve`) đã mất trên live ngày 02/11/2026 (phần lifecycle của Huy xoá, bản gỡ của Huy không trả lại) và Khoa quyết định để vậy: hồ sơ dược sĩ chờ Admin duyệt trên web admin |
| 015 | Trả lại khoá ngoại `pharmacist_profiles.application_id` |
| 016 | **Đã chạy 24/09/2026.** `email_taken()` đọc `terms_accepted_at` thay cho `full_name`, backfill cờ cho mọi tài khoản đã có mật khẩu. Chưa chạy thì người đăng ký email trước đây, lần đầu đăng nhập Google, bị bắt đi lại S46/S47 |
| 017 | **Đã chạy 25/09/2026.** Ba hàm duyệt của Admin, chỉ `service_role`/SQL editor gọi được — xem mục dưới. Thêm `payout_accounts.rejection_reason`. Có 017 rồi thì chạy 014 lúc nào cũng được mà không khoá cửa vào chế độ dược sĩ |
| 018 | **Đã chạy 25/09/2026.** Khoá cột `pharmacist_profiles`: trước đó dược sĩ PATCH được mọi cột hàng của mình, kể cả `suspended` và `licence_number`. Chỉ mở 7 cột app ghi. Thêm cột mới mà app cần ghi thì phải thêm vào grant |
| 019 | **Đã chạy 27/09/2026.** Thông tin nhận tiền lưu dạng thô: thêm `bank_bin` (BIN NAPAS 6 số), bỏ `not null` ở `payment_qr_path`. p44/p32 đọc ảnh VietQR ngay trên máy hoặc cho nhập tay, không tải ảnh QR lên nữa; QR dựng lại bằng `buildVietQr` (`lib/pharmacist/data/vietqr.dart`). **Chưa chạy thì nộp hồ sơ dược sĩ và đề nghị đổi tài khoản đều lỗi**. Số 019 chỉ còn file này; hàm mời thành viên gia đình từng mang số 019 đã chuyển sang 036 |
| 020 | **Đã chạy 27/09/2026.** Giấu `pharmacist_profiles.suspension_reason` khỏi người khác (grant SELECT theo cột), chủ hồ sơ đọc qua `my_suspension_reason()`. Hệ quả: **`select=*` trên `pharmacist_profiles` bị từ chối** — phải liệt kê cột. Thêm cột mới thì thêm vào grant SELECT. Chạy cùng bản app có nó |
| 021 | **Đã chạy 06/11/2026, bỏ dùng cùng ngày** (ZNS cần OA doanh nghiệp — xem mục OTP số điện thoại). Bảng token Zalo OA, rỗng cho OTP qua ZNS — RLS bật, 0 policy **cố ý** (chỉ `service_role`). Xem `docs/zns-setup.md` |
| 022 | **Chưa rõ đã chạy chưa** (Phú). `022_family_invites`: bảng `family_invites` (lời mời theo token, `pending/accepted/revoked`), RLS + policy `FOR ALL` của chủ nhóm và policy đọc cho mọi người đăng nhập. 045 thay hai policy này bằng policy hẹp |
| 023 | **Chưa chạy.** `monthly_active_users()` — số người dùng hoạt động 30 ngày, đếm từ `auth.sessions` + `last_sign_in_at`, chỉ trả một con số. Grant `authenticated`; hiện ở S02 thì phải thêm `anon`. App gọi `supabase.rpc('monthly_active_users')` |
| 024 | **Đã chạy 29/09/2026.** Bucket riêng tư `temporary-health-reports`, bảng metadata chỉ dành cho database role `service_role`, và RPC thay báo cáo theo user cho DFOI-59. Backend dùng `SUPABASE_SECRET_KEY`; không đưa key này vào Flutter |
| 025 | **Đã chạy 29/09/2026.** Tra thuốc cho trợ lý AI: mở đọc `commercial_drugs` + `clinical_monographs`, `pg_trgm` + `unaccent`, RPC `find_drugs(names[])` và `monograph_names()` |
| 026 | **Đã chạy** (trước khi merge mobile #24, 30/09/2026). `find_drugs` khớp tên hoạt chất theo khoá chính tả, tách `hoat_chat_chinh` và nối biệt dược với chuyên luận |
| 027 | **Đã chạy thủ công trên hosted Supabase dưới tên query 028.** `vital_readings` lưu lịch sử huyết áp/đường huyết theo thời gian, có own-row RLS cho `authenticated` |
| 028 | **Bỏ trống.** 027 đã chạy trên hosted dưới tên query 028. Không dùng lại số này |
| 029 | **Được thay thế bởi 030.** Không cần chạy riêng nếu 030 đã được áp dụng |
| 030 | **Đã chạy** (kiểm 14/10/2026: `vital_readings` có `heart_rate`, `insulin_units`). Thêm `heart_rate` và `is_medication_taken` cho bản ghi huyết áp; cập nhật constraint và thay thế constraint của 029 |
| 031 | **Đã chạy** (kiểm 14/10/2026: `vital_readings` có `heart_rate`, `insulin_units`). Thêm `insulin_units numeric(6,2)` tùy chọn cho bản ghi đường huyết. Chạy sau 030 |
| 032 | **Đã chạy 05/10/2026.** Thực phẩm cho trợ lý AI: `foods`, `food_tags`, RPC `find_foods(names[])`. File này chỉ có schema, dữ liệu ở 035 |
| 033 | **Đã chạy 03/10/2026.** Lịch sử trò chuyện AI (DFOI-222): `ai_chat_sessions` + `ai_chat_messages`, RLS own-row |
| 034 | **Đã chạy 03/10/2026.** Đánh giá câu trả lời AI (DFOI-223): `ai_message_feedback`, một phiếu 👍/👎 mỗi tin trợ lý |
| 035 | **Đã chạy 05/10/2026.** Dữ liệu `foods` cho 032, sinh bởi `scripts/foods/build.py` |
| 036 | **Chưa rõ đã chạy chưa.** Hàm mời thành viên gia đình: `get_user_id_by_email()`, `force_add_family_member()`. **Hở, 042 xoá cả hai hàm** — đừng chạy lại 036 sau 042 |
| 037 | **Đã giữ chỗ.** `patient_caregiver_dashboard` — Huy, `feature/dfoi-39-patient-caregiver-dashboard` |
| 038 | **Đã chạy 06/10/2026.** `get_family_group_members()`, chỉ chủ nhóm hoặc thành viên của chính nhóm đó gọi được |
| 039 | **Đã chạy 06/10/2026.** `claim_missed_dose_alerts()`, chỉ `service_role` |
| 040 | **Bỏ trống.** DFOI-58 đã chuyển sang migration 057 để tránh trùng số với các nhánh khác. |
| 041 | **Đã chạy 05/10/2026.** Thay toàn bộ `commercial_drugs` bằng bản dump API của DAV ngày 03/10/2026, tổng cộng 55.005 thuốc |
| 042 | **Đã chạy 06/10/2026.** Bật lại RLS và bịt lỗ bảo mật nhóm gia đình |
| 043 | **Đã chạy 06/10/2026.** `043_family_edit_and_email_invites`: quyền chỉnh sửa thuốc mặc định và lời mời qua email |
| 044 | **Đã chạy 07/10/2026.** `drug_interactions`: 39 cặp tương tác tuyển chọn, RLS chỉ đọc cho `authenticated`, duyệt trong SQL Editor |
| 045 | **Đã chạy 07/10/2026.** `045_family_invites_lockdown`: thay policy `FOR ALL` bằng các policy hẹp và grant theo cột |
| 046 | **Đã chạy 07/10/2026.** `046_fcm_token_one_owner`: một `fcm_token` chỉ thuộc một tài khoản |
| 051 | **Đã chạy 02/12/2026.** `051_hide_fcm_token`: grant SELECT `users` theo cột, loại trừ `fcm_token` |
| 052 | **Đã chạy 07/10/2026.** DFOI-50. `052_drug_dictionary.sql` |
| 053 | **Đã chạy 07/10/2026.** DFOI-50. `053_drug_dictionary.sql` |
| 054 | **Đã chạy 07/10/2026.** DFOI-50. `054_drug_dictionary_search_performance.sql` |
| 055 | **Đã chạy 07/10/2026.** DFOI-50. `055_drug_dictionary_packaging.sql` |
| 056 | **Đã chạy 07/10/2026.** DFOI-50. `056_drug_dictionary_hide_inactive_registrations.sql` |
| 057 | **Đã chạy 06/10/2026.** DFOI-58/DFOI-216: policy đọc mẹo đang hoạt động, quyền CRUD chỉ cho Admin, 30 nội dung khởi tạo và bucket public `daily-tip-images`. Ảnh đã được tải lên và gắn với mọi bài. |
| 058 | **Đã chạy 08/10/2026.** `medication_logs.status` chỉ còn chữ hoa (`PENDING/TAKEN/MISSED/SKIPPED`, trigger nâng chữ hoa + check), lùi 7 tiếng `taken_at` của các dòng `'taken'` do app cũ ghi thiếu múi giờ, `get_member_adherence` so giờ hẹn theo giờ VN (trước đây coi là UTC, trễ tới 7 tiếng vẫn là đúng giờ). Hàm này trước đó chỉ có trên hosted. Cùng ngày, 300 dòng `TAKEN` của dữ liệu mẫu (tạo 07/10 lúc 02:44 và 02:55 UTC, giờ tròn giây) cũng được lùi 7 tiếng bằng tay — chúng ghi giờ VN như thể UTC. Viết seed mới thì ghi `taken_at` có múi giờ (`+07`) |
| 059 | **Chưa chạy — chạy trước khi cài bản app có nó.** `medication_plans.stock_quantity` thành `numeric(10,2)` (nửa viên, ml), thêm `remind_before` và `alarm_enabled` (lựa chọn chuông của S19). Thuốc dài hạn là `end_date = 9999-12-31`, không đổi null-ability vì job 008 và hai RPC timeline lọc `between start_date and end_date`. Chưa chạy thì lưu thuốc ở S19 báo lỗi (cột không tồn tại) |
| 060 | **Đã chạy 10/10/2026.** `060_subscriptions_payments` (DFOI-51/16): `subscription_packages` (3 gói, đọc công khai cho `authenticated`), `subscriptions` (own-row, không cột trạng thái — hiệu lực suy từ ngày), `payments` thêm `package`, `gateway`, `list_price_vnd`, `order_code` (identity) và `reference` = `'DFOI' \|\| order_code`. Bốn hàm chỉ `service_role`: `create_subscription_payment`, `activate_subscription` (callback lặp không gia hạn hai lần, sai tiền thì từ chối, gia hạn sớm cùng gói thì nối tiếp), `fail_payment`, `active_package` (cho DFOI-47). Hàng cũ của `payments` giữ nguyên — check trạng thái là `NOT VALID`. Kiểm: `scripts/payments/test060.mjs` |
| 061 | **Đã chạy 10/10/2026.** `061_call_records` — hợp đồng với DFOI-56 (Thịnh): BE ghi `started_at` / `connected_at` / `ended_at` từ sự kiện máy chủ, trigger điền dược sĩ/bệnh nhân từ phiên, `connected_seconds` là cột sinh. View `payable_calls`: một dòng mỗi phiên có cuộc kết nối từ 60 giây — chỗ duy nhất định nghĩa cuộc được trả tiền. Chạy sau 060 |
| 062 | **Đã chạy 10/10/2026.** `062_pharmacist_payouts` (DFOI-17/32/33): `payout_rate_per_call()` = 30.000₫, `pharmacist_payouts` (chốt ngày 1, hạn ngày 5, `amount_vnd`/`due_date` là cột sinh, dòng PAID bị trigger khoá), view `pharmacist_payout_status` (OVERDUE suy ra theo giờ VN) và `pharmacist_month_earnings`, hàm `compute_monthly_payouts` / `record_payout_paid` chỉ `service_role`. Lịch `pg_cron` ở cuối file (hai job `payouts-compute`, `payouts-overdue`) — đặt khi BE có `/jobs/payouts/*`. Chạy sau 061 |
| 063, 064 | **Đã chạy 11/10/2026 (Huy).** Yêu cầu tư vấn và nhận/từ chối (DFOI-235/237): CHECK trạng thái, `accepted_at`, `ended_by`, `request_note`, thu hết quyền client trên `consultation_sessions` và `chat_messages`, RPC `consultation_request_api` chỉ `service_role`. File ở nhánh `codex/dfoi-23x` của Huy |
| 065 | **Đã chạy 12/10/2026.** `065_consultation_workspace` (DFOI-29/30/31/49/55 + phần BE của DFOI-48): `chat_messages` chỉ tin chữ 1–4000 ký tự, `consultation_notes`, `consultation_sessions.rated_at`, `reports` đổi dạng (trạng thái `OPEN/IN_PROGRESS/RESOLVED`, `reference` = `KN` + số, `attachments` là ảnh chụp tin nhắn, thu quyền client). 14 hàm chỉ `service_role`, lỗi có tiền tố `invalid:`/`forbidden:`/`not found:`/`conflict:` để BE trả 400/403/404/409. Kiểm: `scripts/consultations/test065.mjs`. Từ khi chạy, client không đọc/ghi `reports` trực tiếp được nữa — p43 bản cũ (trước PR này) lỗi tới khi cài bản mới |
| 066 | **Đã chạy 12/10/2026 (Huy).** `066_consultation_chat` (DFOI-239): `chat_messages.message_sequence` đánh số theo phiên bằng trigger (đánh cả tin do hàm của 065 ghi), schema riêng `dfoi_consultation` (bộ đếm, `message_events`, `request_events`), RPC `consultation_chat_api` chỉ `service_role`. Chạy cùng 065 được — hai bộ hàm cùng tồn tại; BE chỉ còn dùng bộ của 066 cho chat |
| 067 | **Đã chạy 13/10/2026.** `067_consultation_eligibility` (DFOI-51 × DFOI-47): `consultation_covered(user)` — gói đang hiệu lực của chính người đó hoặc của chủ nhóm gia đình có `includes_consultation` (GOLD). BE gọi trước khi tạo yêu cầu tư vấn; chỉ `service_role` |
| 068 | **Đã chạy 13/10/2026.** `068_consultation_bookings` (DFOI-232): lịch hẹn tư vấn ở **bảng riêng** `consultation_bookings` (không phải `consultation_sessions` — mọi dòng PENDING ở đó bị sweep 15 phút của yêu cầu tức thì). Không trùng giờ nhờ `EXCLUDE USING gist` (cần `btree_gist`). RPC `consultation_booking_api` chỉ `service_role` (slots/create/list/detail/accept/reject/join/sweep). "Vào phiên" tạo phiên ACTIVE thẳng, không qua PENDING |
| 069 | **Đã chạy 15/10/2026.** `069_missed_dose_lower_bound` (DFOI-294): `claim_missed_dose_alerts` chỉ nhận liều trễ từ 30 phút tới 2 giờ — không có cận dưới thì lần chạy đầu lật ~224 dòng PENDING cũ sang MISSED và push "trễ 11520 phút". Chạy sau 039, **chạy trước khi đặt pg_cron `missed-doses`**, và chỉ đặt khi APK có bản này đã nằm trên mọi máy thử. Liều trễ quá 2 giờ giữ nguyên PENDING, không bao giờ báo (job nghỉ quá ~90 phút thì bỏ sót chúng) — cố ý. Chỉ xét kế hoạch `ACTIVE`. Job chỉ tìm thấy liều khi cron `reminders` (008) đã tạo các dòng log PENDING (cron này đang chạy trên live) |
| 070 | **Đã chạy 15/10/2026.** `070_on_duty_suspended_guard` (DFOI-26 AC3, UC-85): trigger trên `pharmacist_profiles` — dược sĩ vừa bị tạm ngưng thì tự ra ca, đang tạm ngưng mà đặt `on_duty = true` thì lỗi 42501 (PostgREST trả 403). Trước đó chỉ nút ở p11 bị khoá |
| 071 | **Đã chạy 15/10/2026.** `071_consultation_emr` (DFOI-28: 242 BE, 243 app): `emr_access_logs` (RLS bật, 0 policy) + `consult_emr(actor, session)` chỉ `service_role` — hồ sơ bệnh nhân cho dược sĩ của phiên ACTIVE, mỗi lần mở ghi một dòng nhật ký. BE `GET /api/v1/consultations/{id}/emr` cần nó. Chạy sau 030, 031 (đọc `vital_readings.heart_rate` / `insulin_units`). Kiểm: `scripts/consultations/test071.mjs` |
| 072 | **Đã chạy 15/10/2026.** `072_consultation_calls` (DFOI-56/255): `call_records.caller_id` + `caller_joined_at` / `callee_joined_at`, mỗi phiên tối đa một cuộc gọi đang mở (cuộc quá 90 giây chưa kết nối coi như đã đóng ở `started_at` + 90 s: `join` trả 409, không kết nối được bằng lượt vào phòng sau 90 giây), RPC `call_start/call_join/call_end/call_event` chỉ `service_role`, trigger đóng cuộc đang mở khi phiên rời ACTIVE. `connected_at` và thời lượng chỉ từ callback phía máy chủ của ZegoCloud: lúc **cả hai** đã vào phòng, một bên ngồi một mình không ra tiền; `call_end` của app chỉ rút ngắn, không kéo dài. Chạy sau 061 + 065. **Chạy trước khi deploy BE có `/calls`**; trước khi chạy, câu kiểm ở đầu file (phiên có hai cuộc gọi đang mở) phải ra 0 dòng. Kiểm: `scripts/consultations/test072.mjs` |
| 073 | **Đã chạy 19/10/2026** (chạy trước khi deploy BE có `/subscriptions/cancel` và trước khi cài bản app có nó) (thiếu 073 thì S11 lỗi vì không có `get_my_family_groups`). Sau khi BE lên, đặt cron: `select cron.schedule('subscriptions-expiry', '*/5 * * * *', $$<lệnh của payments-reconcile, đổi đường dẫn thành /jobs/subscriptions/expiry>$$);`. `073_subscription_downgrade` (DFOI-233/295): `family_groups` — một chủ nhóm nhiều nhóm, `group_id` trên thành viên và lời mời (trigger điền nhóm đầu khi thiếu, backfill một nhóm cho mỗi chủ nhóm cũ). Gia đình và Gold tối đa 3 nhóm (`max_groups`). Hạn mức **suy ra**, không lưu: nhóm thứ n > `max_groups` đóng băng, thành viên thứ n > `group_capacity − 1` tạm khoá (vào sau bị khoá trước) — `private.member_active` chặn chủ nhóm ở `can_access_patient`/`can_edit_patient`/`caregiver_of`/`get_accessible_patients` và push quên thuốc. `accept_family_invite` đếm theo gói của chủ nhóm (Miễn phí 5 người) và từ chối nhóm đóng băng. `subscriptions.cancelled_at` (huỷ ngay, không hoàn tiền) — `active_package` bỏ kỳ đã huỷ. `claim_subscription_expiries` / `cancel_subscription(p_dry_run)` chỉ `service_role`; `claim_missed_dose_alerts` thành SECURITY DEFINER. `invite_family_member_by_email` có thêm `p_group`; `get_family_group_members` trả thêm `group_id, locked`. Kiểm: `scripts/payments/test073.mjs` |
| 074 | **Đã chạy 20/10/2026.** `074_call_end_notice` (DFOI-306): bên kia luôn nhận `CALL_ENDED` khi cuộc gọi kết thúc. `call_records.end_notified_at` chiếm đúng một lần — `call_end` hoặc callback `room_logout` của ZegoCloud, bên nào tới trước báo; `call_event` trả `jsonb` (`{other_token}`) thay cho `void`, BE push khi có token thay vì khi `ended`. Trước đó logout tới trước `/end` là máy bên kia đổ chuông tới 50 s, và app người gọi bị tắt thì luôn như vậy. Chạy sau 072, deploy BE trước hay sau đều được. Kiểm: `scripts/consultations/test074.mjs` |
| 074 (file thứ hai) | **Chưa rõ đã chạy chưa** (Huy, 20/10/2026). Số 074 có **hai file** — đừng dùng lại số này. `074_consultation_attention`: `dfoi_consultation.room_receipts` (tin đã xem theo phiên × người), `booking_due_notifications` (outbox báo lịch hẹn sắp tới), RPC `consultation_attention_api` — không bao giờ mở cho role client. Chạy xong deploy BE/app rồi đặt cron bằng 075 |
| 075 | **Chưa rõ đã chạy chưa** (Huy). `075_consultation_attention_cron`: cron `bookings-due` mỗi phút gọi BE `POST /jobs/bookings/due`, chép lệnh (URL + secret) từ job `bookings-expiry`. Chạy sau khi BE có `/jobs/bookings/due`. 109 chép lệnh từ job này |
| 076 | **Chưa rõ đã chạy chưa** (Huy). `076_consultation_recipient_attention`: thay `consultation_attention_api` — badge tin nhắn tắt khi người nhận đọc, phiên đã kết thúc không còn chưa đọc. Chạy sau 074 |
| 077 | **Chưa rõ đã chạy chưa** (Huy). `077_consultation_unread_counts`: thay `consultation_attention_api`, thêm số tin chưa đọc theo phiên vào `summary`. Chạy sau 076 |
| 078 | **Chưa rõ đã chạy chưa** (Huy). `078_consultation_pharmacist_experience`: sửa tại chỗ thân `dfoi_consultation.request_api` để danh bạ dược sĩ trả thêm `yearsExperience`; gặp thân hàm lạ thì dừng, không ghi đè. Chạy sau 064 |
| 079 | **Chưa rõ đã chạy chưa** (Huy). `079_customer_pharmacist_profile`: `consultation_profile_api` — hồ sơ dược sĩ cho bệnh nhân (chỉ các trường cho phép) + đánh giá ẩn danh của phiên đã xong; không trả danh tính bệnh nhân, ghi chú, thông tin nhận tiền hay chứng chỉ |
| 080 | **Đã chạy 25/10/2026.** Bản app có nó cần 080 (S52 đọc cột mới, thiếu thì S52 lỗi). `080_group_missed_dose_minutes` (DFOI-311): `family_groups.missed_dose_alert_minutes` (10–119, mặc định 30), chủ nhóm chọn ở S52 (15/30/60/90 hoặc tự nhập). `claim_missed_dose_alerts` lấy mốc theo nhóm của người uống (không ở nhóm nào thì 30), cận dưới thành mốc + 90 phút (mốc 30 vẫn là 2 giờ như 069). Chạy sau 073. Ngày 25/10 đã bỏ dòng test `least(p_overdue_minutes, 10)` còn sót trên live từ 22/10 (chạy lại đúng hàm của 073) |
| 081 | **Đã chạy 26/10/2026.** Bản app có nó cần 081 (S19/S57 đọc cột mới, thiếu thì lỗi). `081_meal_time_schedules` (họp review 06/10, mục 3; DFOI-40): giờ ăn trên `health_profiles` (`breakfast_time/lunch_time/dinner_time`, mặc định 07:00/11:30/18:30), `medication_plans.schedule_mode` (`MEAL`/`CUSTOM`, thuốc cũ giữ `CUSTOM`) + `meal_offset_minutes`, `medication_schedules.meal`. `set_meal_times(sáng, trưa, tối)` (security invoker, chỉ `authenticated`): lưu giờ ăn rồi dời mọi cữ theo bữa của chính người gọi (thuốc ACTIVE, MEAL), dời luôn log hôm nay của cữ đó để job 008 không tạo liều thứ hai (log PENDING dời về giờ đã qua thì ghi `alerted_at`: job bỏ liều không báo người nhà nhầm); giờ ăn phải 01:00–23:00, đúng thứ tự, cách nhau ≥ 90 phút (`invalid:`). Chạy sau 080 |
| 082 | **Đã chạy 28/10/2026.** `082_consultation_payments` (DFOI-308): giá theo hạng kinh nghiệm (`platform_settings`, `consultation_price_tiers`, `consultation_fee(s)`), `payments` thêm phần tư vấn + hoàn tiền, `consultation_slot_holds`, `pharmacist_earnings` (chỉ ghi thêm), `consultation_invoices` (bất biến), outbox `payment_events`; trigger trên phiên/lịch hẹn tự hoàn hoặc chốt; Gold ngừng bán và huỷ ngay; `years_experience` chỉ Admin sửa. **Chạy rồi deploy BE ngay.** Kiểm: `scripts/payments/test082.mjs` |
| 083 | **Đã chạy 28/10/2026.** `083_pharmacist_payouts` (DFOI-309): xoá mô hình 062 cũ và ví; `pharmacist_payouts` (PROCESSING/PAID/FAILED, khoá khi PAID, không xoá được), `claim_due_payouts` (từ ngày 05 VN, net > 0, trừ hoa hồng 30%), `complete_payout` / `fail_payout` (thử lại 3 ngày rồi báo Admin), `admin_retry_payout`, `admin_add_adjustment`, `admin_finance_summary`. Chạy sau 082. Kiểm: `scripts/payments/test083.mjs` |
| 084 | **Đã chạy 28/10/2026.** `084_consultation_history` (DFOI-310): `consultation_history`, `consultation_history_item`, `consultation_history_totals` — security definer, chỉ `auth.uid()`, grant `authenticated` (D15: không qua BE). S54/S58 bệnh nhân, P28/P52 dược sĩ đọc thẳng. SQL editor không có `auth.uid()` nên luôn rỗng — kiểm bằng JWT thật. Chạy sau 083. Kiểm: `scripts/payments/test084.mjs` |
| 085 | **Chưa chạy — chạy trước khi deploy BE có `attachmentIds` và trước khi cài bản app có nó.** `085_consultation_attachments` (DFOI-335, UC-69): bucket riêng tư `consultation-attachments` (50 MB/tệp, ảnh/video/PDF/Office/txt), bảng `consultation_attachments` (own-row, client chỉ chèn dòng của tệp mình vừa tải lên). Ghi chú S31/S55: tệp tải lên ngay khi chọn (trạng thái từng tệp, thử lại tại chỗ, chưa xong thì không cho gửi), rồi gắn qua `link_consultation_note_attachments(payment, ids)` ngay sau checkout, trước khi mở cổng — chuyển được tệp từ thanh toán cũ chưa thành yêu cầu; đọc bằng `consultation_note_attachments(session?, booking?)`. Chat: tin `ATTACHMENT` (chú thích được trống, `chat_messages_text_only` → `chat_messages_content_shape`), `send_message` nhận `attachmentIds` (≤ 5), `message_dto` trả `attachments[]`. Storage SELECT chỉ người tải lên hoặc người của phiên/lịch hẹn đã gắn. Chạy sau 066 + 082 |
| 086 | **Đã chạy 02/11/2026** (sau khi chạy thử rollback trên live; trước khi APK tới mọi máy — app cũ lỗi ở S31/S55 tới khi cài bản mới). Phần lifecycle của Huy chạy sau phải dựng trên bản 086 của các hàm chung (ghi đầu file). `086_negotiated_consultation_fee` (DFOI-339/340/341): giá theo từng dược sĩ `pharmacist_profiles.consultation_fee_vnd` (≥ `platform_settings.min_consultation_fee_vnd` = 50.000, bước 1.000, trigger `enforce_min_consultation_fee`), `pharmacist_applications.proposed_fee_vnd` chép sang khi duyệt ở **cả hai** đường (trigger + `review_pharmacist_application`), `pharmacist_fee_change_requests` (một đề nghị PENDING mỗi dược sĩ), `request_fee_change` / `resubmit_pharmacist_application` (authenticated), `admin_fee_change_requests` / `admin_review_fee_change` / `admin_update_platform_pricing` (service_role). `consultation_fees()` giữ kiểu trả về, `tier`/`multiplier` luôn NULL. Backfill 50/50/50/50/60/60 nghìn. Kiểm: `scripts/fees/test086.sql` |
| 087 | **Đã chạy 02/11/2026.** `087_lifestyle_interactions` (DFOI-277): 5 `food_tags` lối sống (`tap_luyen`, `lai_xe`, `giac_ngu`, `nang`, `hut_thuoc`) + ~25 hàng `drug_interactions` (lối sống và thêm thuốc–thực phẩm), chưa duyệt. Agent nêu chủ đề bằng tool `find_lifestyle` (BE). Kiểm tên thuốc khớp chuyên luận: câu Kiểm 1 cuối file ra 0 dòng. Câu hỏi demo + `scripts/ai/demo-eval.mjs` |
| 088 | **Đã chạy 02/11/2026** (xoá 1 số chưa xác minh). APK cũ ghi phone ở S08 bị 403 tới khi cài bản mới; đăng ký mới cần Phone provider đã bật. `088_phone_verification` (DFOI-353): thu quyền ghi `users.phone` của client, trigger `on_auth_phone_verified` trên `auth.users` chép số đã xác minh sang `public.users.phone` chỉ khi đã có `terms_accepted_at`, `phone_available` (authenticated) / `phone_registered` (anon), xoá số cũ chưa xác minh. Mã OTP: Twilio Verify trial + số thử (mục OTP số điện thoại) |
| 089 | **Đã chạy 02/11/2026**, trước khi BE có `Inbox` lên. `089_notifications` (DFOI-361): `notifications` (own-row SELECT, chỉ máy chủ ghi), `notification_preferences` (own-row, không có hàng = bật hết), `notification_category(type)`, `record_notification` + `push_allowed` (service_role), trigger `broadcast_to_inbox` trên `broadcast_deliveries` (mọi người được nhắm tới, kể cả không có token), `mark_notifications_read(ids|null)` (authenticated). Kiểm: `scripts/notifications/test089.sql` |
| 090 | **Đã chạy 02/11/2026**, sau khi BE của DFOI-339 đã lên. `090_drop_price_tiers`: bỏ `consultation_price_tiers`, `platform_settings.base_fee_vnd`, `admin_update_pricing` |
| 091 | **Chưa chạy — chạy trước khi cài bản app có nó** (app mới gọi `register_push_device`, thiếu 091 thì chỉ log lỗi, gọi vẫn chạy như cũ) **và trước khi deploy BE có DFOI-362** (BE đó gửi `p_device`, thiếu 091 là join/end của app mới lỗi). `091_multi_device_calls` (DFOI-362): `user_devices` (một dòng mỗi tài khoản × máy, RLS bật 0 policy cố ý — client chỉ qua `register_push_device` / `unregister_push_device`), `call_records.callee_device`. `call_start` trả `callee_tokens` (mọi máy + `users.fcm_token`), `call_join(p_device)` chiếm cuộc gọi cho máy nghe trước dưới khoá hàng (máy sau: `conflict: answered on another device`), `call_end(p_device)` của máy thua không đóng cuộc của máy thắng, `end_tokens` báo `CALL_ENDED` mọi máy hai bên. `users.fcm_token` giữ nguyên cho mọi push khác; đăng xuất chỉ gỡ nó khi nó là token của máy đó. Kiểm: `scripts/consultations/test091.mjs` |
| 092 | **Chưa rõ đã chạy chưa** (Huy, 05/11/2026). `092_my_reviews` (DFOI-368): `pharmacist_reviews_filtered(actor, limit, offset, min, max)` — đánh giá của chính dược sĩ, lọc theo số sao, phân trang; chỉ thêm, không backfill cache điểm |
| 093 | **Chưa rõ đã chạy chưa** (Huy, 05/11/2026). `093_ranked_directory` (DFOI-369): danh bạ dược sĩ xếp hạng bằng snapshot gắn với người xem (`dfoi_consultation.directory_snapshots` / `_items` / `_cursors`, sống 15 phút, RLS bật). `request_api` cũ giữ nguyên. Độc lập với 092 |
| 094 | **Chưa rõ đã chạy chưa** (Huy, 05/11/2026). `094_negotiated_payment_shape` (DFOI-369): nới check `payments_consultation_shape` (`NOT VALID`) — sau 086 `tier`/`multiplier` luôn NULL nên bản check của 082 từ chối mọi thanh toán tư vấn mới. Không backfill, không đổi giá. Chạy sau 086/090 |
| 095 | **Đã có trên live** (kiểm 09/11/2026: `my_family_context()` của 095 trả 200 trên live — file này từng ghi "NOT applied", sai). DFOI-342. `095_single_family_group`: mỗi người chỉ thuộc một nhóm (bất kể vai), tối đa sáu người kể cả chủ nhóm, rời nhóm có hiệu lực ngay, giải tán đúng nhóm và thu hồi thông báo liên quan. Bản dọn dữ liệu đi kèm: xem `docs/DFOI-342-VERIFICATION.md` |
| 096 | **Đã chạy 08/11/2026** (chạy trước khi deploy BE có `period`). `096_subscription_plans` (DFOI-373, phần DB): ba gói Miễn phí / "Gia đình là số 1" (179.000₫ tháng, 1.790.000₫ năm, 4 lượt gọi/tháng) / "Sức khỏe là Vàng" (399.000₫, 3.990.000₫, 6 lượt, 10 phút, ưu tiên + chọn dược sĩ), GOLD bán lại. Cột mới: `yearly_price_vnd`, `monthly_call_quota`, `trial_calls`, `max_call_minutes`, `ai_daily_limit`, `priority_matching`, `can_choose_pharmacist`, `session_summary`; `price_vnd` vẫn là giá tháng. `payments.period` / `subscriptions.period` (`MONTHLY`/`YEARLY`), `create_subscription_payment(..., p_period)`, kỳ năm kéo dài 1 năm. Kiểm: `scripts/payments/test096.mjs` |
| 097 | **Đã chạy 08/11/2026.** `097_call_log` (DFOI-367): `call_records.ended_by`, `call_end` ghi người gác máy, `consultation_calls(actor, session)` (service_role) cho BE `GET /api/v1/consultations/{id}/calls` — mỗi cuộc gọi kèm `outcome` suy ở máy chủ: COMPLETED, ONGOING, CANCELLED (người gọi gác trước 40 s), MISSED. Chỉ đọc, không đổi cách tính tiền. Chạy sau 091. Kiểm: `scripts/consultations/test097.mjs` |
| 098 | **Đã chạy 08/11/2026** (chạy sau 096, trước khi deploy BE của 374). `098_call_quota_ledger` (DFOI-374 + DB của 375): `call_quota_ledger` (sổ, mỗi GRANT là một túi: tháng của gói hoặc lượt thử; RLS chỉ đọc dòng của mình), `consultation_sessions.call_source/call_minutes`, `private.trial_phones` (một số một lần trọn đời). Cấp chu kỳ theo ngày mua khi mua và lần đọc đầu của chu kỳ (không cron); nâng gói = hết số cũ, cấp đủ gói mới. `consultation_call_source` / `quota_reserve` / `quota_return` / `admin_call_quota_ledger` (service_role), `my_call_quota()` (authenticated). Thành viên tự mua gói thì dùng túi của mình; số phút theo gói đã cấp túi; cuộc gọi kết nối ≥ 60 s thì `quota_return` không trả. `private.quota_member_allowed`: 104 thay thân hàm (DFOI-378). Kiểm: `scripts/payments/test098.mjs` |
| 099 | **Đã chạy 08/11/2026** (chạy sau 097 + 098, rồi deploy BE có `/jobs/plan-calls` + `/extend`, rồi đặt cron `plan-calls` mỗi phút). `099_plan_call_rules` (DFOI-377): một lượt = một phiên dùng lượt; mọi cuộc gọi trong phiên dùng chung `call_minutes × lượt`. Trigger `zz_plan_session_settle`: < 60 s trả lượt; còn lại giữ ceil(tổng/giới hạn) lượt, ghi `pharmacist_earnings` kind `PLAN_CALL` (20.000₫, 40.000₫ khi lượt Vàng > 5 phút; `platform_settings.plan_call_rate_vnd/plan_call_long_rate_vnd`). Mở thêm kind `KPI_BONUS` cho 101. `consultation_calls` thêm `plan {limitSeconds, usedSeconds, canExtend}`; `plan_call_extend` (bệnh nhân, một lần); `claim_plan_call_timeouts` (đóng cuộc hết giờ, kết thúc phiên rảnh 2 phút — bệnh nhân vắng = trả lượt). Kiểm: `scripts/payments/test099.mjs` |
| 100 | **Đã chạy 08/11/2026** (chạy sau 091, trước khi deploy BE của 370). `100_callee_busy` (DFOI-370): `call_start` từ chối `conflict: callee busy <PHARMACIST\|PATIENT>` khi người được gọi đang có cuộc khác (đang nói, hoặc đổ chuông < 90 s), không tạo dòng, không push; trả thêm `callee_role`. Kiểm: `scripts/consultations/test100.mjs` |
| 101 | **Đã chạy 08/11/2026** (chạy sau 099, rồi deploy BE có `/admin/payouts/{id}/approve` ngay (không có nó kỳ mới nằm chờ)). `101_payroll_kpi` (DFOI-379/380, phần duyệt của 328): `compute_kpi_bonus` (từ ngày 05, một lần mỗi tháng: điểm đánh giá ≥ 10 lượt và ≥ 4.0, tỉ lệ nhận, phiên chat đã đánh giá; quỹ = `kpi_pool_rate` 5% doanh thu gói tháng trước; `pharmacist_kpi_results` own-row; ghi `KPI_BONUS`). `claim_due_payouts` gọi KPI trước, giữ dòng của phiên đang khiếu nại, phí 30% chỉ trên CONSULTATION/REVERSAL/ADJUSTMENT, kỳ mới ở `PENDING_APPROVAL`; `admin_approve_payout` → PROCESSING. Kiểm: `scripts/payments/test101.mjs` |
| 102 | **Đã chạy 09/11/2026; chạy lại bản sửa cùng ngày** (túi nhóm dùng chung bộ đếm OWN của chủ nhóm — lập nhóm giữa ngày không sinh thêm hạn mức; chỉ `create or replace` hàm, chạy lại được). **Chạy trước khi deploy BE có `ai_quota_reserve`** (BE đó gọi hàm mỗi tin, thiếu là `/ai/chat` trả 502) **và trước khi cài bản app đọc `my_ai_quota`**. Chạy sau 096. `102_ai_chat_quota` (DFOI-318): `subscription_packages.ai_weekly_limit` (FREE = 5 / 7 ngày cuộn; null = theo ngày với `ai_daily_limit`, 00:00 VN). `ai_quota_windows` (một dòng mỗi chủ túi × túi `OWN/GROUP/FREE` × cửa sổ) + `ai_quota_usage` (một dòng mỗi tin, `returned_at` khi trả) — RLS bật, 0 policy cố ý. Chủ nhóm trả phí chỉ trừ túi nhóm; thành viên trừ gói riêng trước rồi túi nhóm (Miễn phí thì thẳng túi nhóm, hết thì 429; túi nhóm = bộ đếm OWN của chủ nhóm); chủ nhóm tắt AI (`private.family_feature_allowed(member, 'AI_CHAT')`, 104 thay thân hàm (DFOI-378)) → gói riêng hoặc Miễn phí. `ai_quota_reserve(user)` / `ai_quota_return(usage)` chỉ `service_role`, khoá `pg_advisory_xact_lock` theo túi; `my_ai_quota()` (authenticated) cho S28. Kiểm: `scripts/ai/test102.mjs` |
| 103 | **Đã chạy** (kiểm 09/11/2026: `plan_call_requests` có trên live; chạy trước BE có `/api/v1/consultations/plan-calls` và app có "Gọi dược sĩ ngay"). Chạy sau 084, 091, 098, 099. `103_plan_quick_match` (DFOI-376): ghép nhanh bằng lượt **chỉ tạo phiên** — `plan_call_requests` (OPEN tối đa 3 phút, một yêu cầu OPEN mỗi bệnh nhân, hết hạn suy ra lúc đọc; cron `plan-calls` dọn) + `plan_call_request_rejections` (từ chối chỉ ẩn với dược sĩ đó), RLS bật 0 policy cố ý. `plan_call_create/detail/cancel/pending/accept/reject` chỉ `service_role`: hộp xếp cũ nhất trước với mọi gói, `accept` khoá hàng yêu cầu rồi tạo phiên ACTIVE + `quota_reserve` cùng giao dịch (bấm sau: `conflict: already taken`; vừa hết lượt: `accepted = false`, yêu cầu CANCELLED `NO_QUOTA`). Từ chối / hết hạn / huỷ không chạm sổ lượt. `quota_owner`: túi gói của mình hết thì lùi sang túi chủ nhóm (AC11); khoá người dùng rồi chủ túi. `consultation_call_source` thêm `ownRemaining`, bỏ `priorityMatching`/`canChoosePharmacist`, **rồi** bỏ cột `priority_matching`, `can_choose_pharmacist`, `session_summary`. `consultation_history` (vai bệnh nhân) thêm phiên dùng lượt còn bị trừ: `planCall`, `units`, không giá ("Trừ 1 lượt"). Kiểm: `scripts/payments/test103.mjs` |
| 104 | **Đã chạy 10/11/2026** (trước khi cài bản app có S62). Chạy sau 102 + 103. Không cần deploy BE. `104_family_feature_switches` (DFOI-378): `family_feature_switches` (nhóm × thành viên × `AI_CHAT`/`PLAN_CALLS`; không có dòng = bật, rời nhóm thì xoá; RLS bật 0 policy cố ý). Thay thân `private.family_feature_allowed` (102) và `private.quota_member_allowed` (098) — tắt chỉ mất phần của nhóm, gói riêng và lượt thử giữ nguyên. `set_family_feature(member, feature, enabled)` (authenticated, chỉ chủ nhóm, sai người 42501 → 403), `family_plan_overview()` (authenticated, chỉ chủ nhóm: lượt nhóm còn, hạn chu kỳ, túi AI hôm nay, mỗi thành viên `callsUsed`/`aiToday`/hai công tắc — chỉ số đếm). SQL editor không có `auth.uid()`. **Đừng chạy lại 098/102 sau 104 — lỡ chạy thì chạy lại 104 (098/102 đặt lại `select true`).** Gia hạn (UC) sau khi bị tắt: `plan.canExtend` = false (104 thay `consultation_calls`). Kiểm: `scripts/payments/test104.mjs` |
| 105 | **Đã chạy** (kiểm 10/11/2026: sửa 0 dòng, "Warfarin 1" ra chuyên luận Warfarin). `105_drug_ingredient_swapped_columns`: chỉ sửa dữ liệu `commercial_drugs`, không đổi hàm, không cần deploy BE/app. 425 dòng DAV ghi hoạt chất sai cột (`hoat_chat_chinh = '1mg'`, tên ở `ham_luong`; hoặc rỗng/`--`) — "Warfarin 1" chọn từ dược thư không ra chuyên luận nên `/ai/medication-check` bỏ qua Warfarin + Aspirin. Đổi chỗ / chép `ham_luong` sang; 337 dòng ra chuyên luận sau khi sửa. Nạp lại dump DAV (041) thì chạy lại |
| 106 | **Đã chạy 10/11/2026** (sau khi BE #78 đã deploy — từ lúc deploy tới khi chạy, ghép nhanh/đặt lịch bằng lượt lỗi). Chạy trước khi deploy BE có `POST /api/v1/bookings` mở lại + `pharmacistId` ở plan-calls, và trước khi cài bản app có "Tư vấn miễn phí". Chạy sau 103. `106_free_calls_fixed_price` (lỗi Huy báo 09/11: còn lượt thử vẫn phải trả tiền khi chọn dược sĩ): `plan_call_requests.pharmacist_id` — yêu cầu gửi thẳng một dược sĩ (chỉ dược sĩ đó thấy/nhận, họ từ chối thì đóng ngay, ngoài ca → `conflict: pharmacist not on duty`); `plan_call_create(p_actor, p_pharmacist default null)` thay bản một tham số. Lịch hẹn bằng lượt: `plan_booking_create(actor, args)` (service_role) = 068 `create` + `private.quota_hold_booking` trong một khối con (hết lượt → 403/4002, không lịch nào được tạo); `call_quota_ledger.booking_id`, DEDUCT của lịch nhận `session_id` lúc vào phiên (trigger `consultation_bookings_quota`), RETURN khi REJECTED/EXPIRED/CANCELLED trước khi vào phiên; `claim_plan_call_timeouts`: phiên từ lịch hẹn chưa gọi thì giữ tới 2 phút trước giờ kết thúc (sau cuộc gọi cuối vẫn rảnh 2 phút), lịch CONFIRMED quá giờ kết thúc không ai vào thì trả lượt (`BOOKING_NO_SHOW`, báo `noShowReturns`). DTO yêu cầu có thêm `closeReason` và `pharmacistId`. Giới hạn đã biết: lượt trả về sau khi chu kỳ/lượt thử đã hết hạn thì mất theo chu kỳ đó; hiếm: khoá hàng users có thể deadlock giữa đặt lịch và quét hết hạn — Postgres huỷ một bên, BE trả lỗi, bấm lại. Giá cố định: `platform_settings.consultation_price_vnd` = 50.000, `consultation_fees()` trả giá này cho mọi dược sĩ; phần dược sĩ 70% vẫn ở bảng lương tháng (101), không đổi. Cột giá của 086 giữ nguyên (mặc định 50.000), `resubmit_pharmacist_application(p_proposed_fee default null)`. **Đừng chạy lại 103 sau 106** (tạo lại `plan_call_create(uuid)` một tham số, trùng với bản hai tham số có mặc định). Kiểm: `scripts/payments/test106.mjs` |
| 107 | **Đã chạy 02/12/2026.** `107_reject_revoked_sessions` (DFOI-388): hàm pre-request của PostgREST `public.reject_revoked_session` (gắn bằng `alter role authenticator set pgrst.db_pre_request`) — token `authenticated` có `session_id` không còn trong `auth.sessions` (đổi mật khẩu ở máy khác → `signOut(others)`, hoặc đã đăng xuất) bị 401 kèm header `X-Session-Revoked: 1`; anon/service_role đi qua. BE kiểm cùng điều đó qua GoTrue (`RevokedSessionFilter`, tin 30 s). App (`SessionGuardClient`, bọc client Supabase và mọi client BE) thấy header thì đăng xuất về S02 kèm toast. **Chạy trên mọi request REST — lỗi là cả app lỗi.** Gỡ: `alter role authenticator reset pgrst.db_pre_request; notify pgrst, 'reload config';`. Kiểm: `scripts/payments/test107.mjs` |
| 108 | **Chưa chạy — chạy trước khi deploy BE có `patientId` và trước khi cài bản app có nó.** `108_member_medication` (từng mang số 096 trên `prototype/v2`, đổi số khi merge `dev` vì trùng `096_subscription_plans`): `member_meal_times(p_member)`, `member_medical_data(p_member)` (authenticated, security definer, kiểm `private.can_edit_patient`, sai quyền là 42501). Chủ nhóm thêm và sửa thuốc của thành viên qua S13/S19; `POST /ai/medication-check` nhận thêm `patientId` để đối chiếu đúng hồ sơ người uống. Chuông chỉ hẹn trên máy người uống (`MedicationTasks.armsHere`). Kiểm: `scripts/family/test108.sql` |
| 109 | **Chưa chạy.** `109_plan_calls_cron` (DFOI-376/377): đặt cron `plan-calls` mỗi phút gọi BE `POST /jobs/plan-calls` — 099 dặn mà chưa ai đặt (kiểm 12/11/2026: live không có job này), nên phiên dùng lượt không tự kết thúc, cuộc gọi không bị cắt ở 5/10 phút, lịch hẹn bằng lượt bỏ trống không được trả lượt. Lệnh chép từ job `bookings-due` (đổi đường dẫn), không chứa mật khẩu cron. Chạy sau 099. Gỡ: `select cron.unschedule('plan-calls');` |
| 110 | **Chưa chạy — chạy trước khi deploy BE nhánh `fixes` và trước khi cài app có bảng yêu cầu cho "Gọi dược sĩ ngay" / "Tư vấn miễn phí".** BE cũ vẫn chạy với 110 (tham số mới có mặc định). Chạy sau 102, 103, 104, 106 (+ 085). `110_quota_rules_and_plan_request_note` (Huy, 12/11): (1) AI gói trả phí: cửa sổ **24 giờ cuộn từ tin đầu tiên** của túi (nhóm: ai nhắn trước mở cho cả nhóm), không còn 00:00 VN; Miễn phí giữ 5 tin / 7 ngày; nhóm của chủ Miễn phí không có túi chung; S62 `aiToday` đếm theo cửa sổ đang chạy. (2) **Lượt thử chỉ cho người Miễn phí**: `private.quota_pick` — túi gói mình → túi chủ nhóm (được phép) → lượt thử (gói hiện tại = FREE) → NONE, dùng chung cho `consultation_call_source` (thêm `trialEligible`), `quota_reserve`, `quota_hold_booking`. (3) Yêu cầu dùng lượt có `topic` (≤ 200) / `request_note` (≤ 2000) / tệp (`consultation_attachments.plan_request_id`, ≤ 5): `plan_call_create(actor, pharmacist, topic, note, attachments)` (một bản hàm), `plan_call_accept` chép chủ đề + ghi chú sang phiên, p15 thấy chủ đề/ghi chú/số tệp, dược sĩ đọc tệp **sau khi nhận**. Giá trả phí vẫn 50.000₫ (106). **Đừng chạy lại 103/106 sau 110.** Kiểm: `scripts/payments/test110.mjs` |
| 111 | **Đã chạy** (app cũ không bị ảnh hưởng; app mới thiếu 111 thì mục ẩn như trước). Không cần deploy BE. `111_am_i_clinical_reviewer` (DFOI-355/359): `docs/sql/05_clinical_review.sql` của BE thêm `pharmacist_profiles.is_clinical_reviewer` mà không cấp SELECT cột cho `authenticated` (grant theo cột từ 020), nên `isClinicalReviewer()` bị từ chối, trả false, và mục "Kiểm duyệt chuyên môn" ở P36 ẩn với mọi dược sĩ. RPC `am_i_clinical_reviewer()` (security definer, chỉ `authenticated`) trả cờ của chính người gọi, false khi bị tạm ngưng; cột vẫn không mở cho client (không lộ ai là người kiểm duyệt). SQL editor không có `auth.uid()` nên luôn false — kiểm bằng JWT dược sĩ. Chạy sau 020 + `docs/sql/05` |
| 112 | **Đã chạy** (kiểm 12/11/2026: trigger + hai index có trên live). Luật "dược sĩ một phiên" đã bỏ ở 113. Không cần deploy BE (BE đã map `conflict:` → 409). Chạy sau 110. `112_plan_wait_keepalive_one_session` (fix #2, Huy 12/11): (1) yêu cầu dùng lượt chờ không giới hạn — mỗi lần `plan_call_detail` (giờ là volatile) dời `expires_at` thêm 60 giây; app tắt hẳn thì 60 giây sau hết hạn như cũ; DTO thêm `waitedSeconds`. (2) `plan_call_pending` trả rỗng khi dược sĩ ngoài ca. (3) Mỗi người một phiên ACTIVE (bệnh nhân lẫn dược sĩ, mọi đường tạo phiên): trigger `consultation_sessions_one_active` (khoá cố vấn theo người, báo `conflict: pharmacist/patient already in another session`) + hai unique index một phần; `plan_call_create` báo `conflict: you already have an active session`. (4) `plan_call_accept`: UPDATE cuối chỉ khi còn OPEN. Trước khi chạy, câu kiểm đầu file phải ra 0. **Đừng chạy lại 110 sau 112** (lỡ chạy thì chạy lại 112). |
| 113 | **Đã chạy** (kiểm 13/11/2026: không còn index `consultation_sessions_one_active_pharmacist` trên live). Chạy sau 112. Không cần deploy BE hay bản app mới. `113_pharmacist_multiple_sessions` (fix #2, Huy 12/11): bệnh nhân vẫn chỉ một phiên ACTIVE một lúc, **dược sĩ được nhiều phiên cùng lúc** — bỏ index `consultation_sessions_one_active_pharmacist`, trigger `consultation_sessions_one_active` chỉ kiểm bệnh nhân (`conflict: patient already in another session`). **Đừng chạy lại 112 sau 113** (lỡ chạy thì chạy lại 113). |
| 114 | **Đã chạy 13/11/2026**, dựng trên bản live có kiểm tra DFOI-385 của 116 (Huy) — **đừng chạy lại 116 sau 114** (mất khoá một thanh toán mở; lỡ chạy thì chạy lại 114). Deploy BE có DFOI-398 càng sớm càng tốt (BE cũ gặp lỗi mới thì trả 502, app báo "Không mở được cổng thanh toán"). Không cần bản app mới để an toàn; app mới thì hỏi "Huỷ và thanh toán lại" thay vì báo lỗi. `114_one_open_subscription_checkout` (DFOI-398): `create_subscription_payment` khoá hàng users rồi từ chối `conflict: checkout in progress <id>` khi tài khoản còn một thanh toán gói PENDING tạo chưa tới 15 phút (hạn trang VNPay/PayOS) — hai máy bấm cùng lúc không còn trả tiền hai lần. Theo tài khoản, không theo nhóm. Không mất tiền ở bất kỳ nhánh nào: huỷ qua `POST /payments/{id}/cancel` hỏi cổng trước, trả muộn trên dòng đã huỷ vẫn cấp kỳ (082). Kiểm: `scripts/payments/test114.mjs` |
| 115 | **Đã chạy** (kiểm 13/11/2026: `claim_plan_call_timeouts` dùng 5 phút trên live). Chạy sau 106 (110/112/113 không đụng hàm này). Không cần deploy BE hay bản app mới. `115_plan_session_idle_5min` (DFOI-402): phiên dùng lượt tự kết thúc sau **5 phút rảnh** thay vì 2 (`claim_plan_call_timeouts`, thân hàm lấy từ live 13/11). Phiên từ lịch hẹn chưa gọi tính rảnh từ `ends_at - 5 phút`, nên vẫn đóng đúng lúc lịch kết thúc như trước. Gỡ: đổi lại `'2 minutes'` và chạy lại file này — **đừng chạy lại 106 để gỡ** (ghi đè hàm của 110/112). Số 114 đã dùng trên nhánh khác (`114_one_open_subscription_checkout.sql`) |
| 116 | **Đã chạy 13/11/2026** (kiểm trên live: `create_subscription_payment` có kiểm tra này; 114 của DFOI-398 chạy sau, dựng trên 116 và giữ nguyên kiểm tra — **đừng chạy lại 116 sau 114**). `116_block_plan_downgrade` (DFOI-385): `create_subscription_payment` (thân lấy từ live 13/11) từ chối gói có `sort` thấp hơn gói đang hiệu lực **của chính người mua** (`active_package`) — `conflict: lower plan than active`. Cùng gói (mọi kỳ hạn) và nâng gói vẫn mua được như cũ. BE kiểm trước (409 `lower plan than active`), app khoá gói thấp hơn ở S38/S39. Số 114 đã dùng trên nhánh khác, 115 là DFOI-402 |
| 117 | **Đã chạy 13/11/2026 dưới tên 115** (đổi sang 117 vì 115 là DFOI-402 trên `dev`; cron `dose-taken` đã đặt; tới khi BE có `/jobs/dose-taken` lên, cron gọi vào 404 mỗi phút, vô hại) (BE đó gọi hàm mỗi phút; thiếu 117 thì job trả 502, không hại gì khác). App cũ vẫn nhận push (kênh `general`), bấm vào chỉ mở app. `117_dose_taken_notifications` (DFOI-361, "Đã uống ___" Thịnh thêm 11/11): `medication_logs.taken_by` (trigger `zz_dose_taken_by` ghi `auth.uid()` lúc chuyển sang TAKEN, chạy sau `medication_logs_upper_status`) + `taken_notified_at` (mọi dòng TAKEN có sẵn được đánh dấu: lần chạy đầu không gửi lịch sử). `claim_dose_taken_alerts()` (service_role) đánh dấu mỗi liều một lần (bỏ đánh dấu rồi đánh dấu lại không gửi nữa; offline đồng bộ trong 2 ngày vẫn gửi) và trả một dòng mỗi người chăm sóc còn hiệu lực (`member_active`), **trừ người bấm**, kèm `push = push_allowed(…, 'medication_reminders')`. `family_notification_visible` (095) ẩn cả DOSE_TAKEN khi rời nhóm. Đặt cron `dose-taken` mỗi phút (chép lệnh `bookings-due`). Kiểm: `scripts/payments/test117.mjs` |
| 118 | **Đã chạy 13/11/2026.** `118_application_precheck` (DFOI-336): cột `precheck_*` trên `pharmacist_applications`, `claim_application_prechecks()` cho cron BE `POST /jobs/application-prechecks`, cổng duyệt chỉ khi PASSED hoặc NEEDS_REVIEW đã có Admin xác nhận. Hồ sơ test giấy tờ giả: `update pharmacist_applications set precheck_status = 'PASSED' where id = '<id>';` |
| 118 | **Đã chạy 13/11/2026.** `118_licence_number_unique` (fix #3, Huy 13/11): `licence_number_available(p_number)` (security definer, authenticated) — số CCHN (bỏ khoảng trắng, chữ hoa) đã ở hồ sơ chưa bị từ chối hoặc hồ sơ hành nghề của **người khác** thì false; số bắt đầu `TEST` (TEST-0001) luôn true. P03 kiểm khi bấm Tiếp tục; BE `POST /api/v1/pharmacist-applications` kiểm lại bằng service_role (409). Không thêm unique index (dữ liệu thử có thể trùng). Gỡ: `drop function public.licence_number_available(text);` |
| 118 (file thứ hai) | **Đã chạy 13/11/2026** (cùng ngày với `118_licence_number_unique` của Huy — số 118 có **hai file**, như 074; đừng dùng lại số này). `118_application_precheck` (DFOI-336, BE #92 + admin web #33 đã merge): `pharmacist_applications.precheck_status` (`RUNNING/PASSED/NEEDS_REVIEW/FAILED`, null = chờ kiểm) + `precheck_detail` (jsonb: từng mục, đã nhập ↔ đọc được) + `precheck_at` / `precheck_claimed_at` / `precheck_acknowledged_by`. Trigger `application_precheck_1_guard`: client không ghi được các cột này, nộp / nộp lại (→ PENDING) xoá kết quả cũ để kiểm lại, kết quả mới xoá xác nhận cũ. Trigger `application_precheck_2_gate`: sang APPROVED chỉ khi PASSED, hoặc NEEDS_REVIEW đã có Admin xác nhận — mọi đường duyệt, kể cả `review_pharmacist_application` trong SQL editor (hồ sơ test giấy tờ giả: đặt tay `precheck_status = 'PASSED'`). `claim_application_prechecks(p_limit)` (service_role; RUNNING kẹt > 10 phút nhận lại). Cron `application-prechecks` mỗi phút gọi BE `POST /jobs/application-prechecks`. Gỡ cổng: `drop trigger application_precheck_2_gate on public.pharmacist_applications;`. Kiểm: `scripts/payments/test118.mjs` |
| 119 | **Bỏ trống.** `119_call_recordings` (ghi âm cuộc gọi) đã chạy trên live 13/11 rồi gỡ cùng ngày — Cloud Recording của ZegoCloud cần Zego support bật. Hàm, bảng, cron `recordings-purge` đã xoá; file đã xoá khỏi repo. Đừng dùng lại số này |
| 124 | **Đã chạy 13/11/2026 dưới tên 118** (đổi sang 124 vì 118 trùng với `118_application_precheck`). `124_licence_number_unique` (fix #3, Huy 13/11): `licence_number_available(p_number)` (security definer, authenticated) — số CCHN (bỏ khoảng trắng, chữ hoa) đã ở hồ sơ chưa bị từ chối hoặc hồ sơ hành nghề của **người khác** thì false; số bắt đầu `TEST` (TEST-0001) luôn true. P03 kiểm khi bấm Tiếp tục; BE `POST /api/v1/pharmacist-applications` kiểm lại bằng service_role (409). Không thêm unique index (dữ liệu thử có thể trùng). Gỡ: `drop function public.licence_number_available(text);` |
| 125 | **Đã chạy 16/11/2026** (Fu duyệt; kiểm bằng JWT chủ nhóm/thành viên trong giao dịch đã rollback: chủ nhóm đặt được, thành viên 42501). Chạy trước hay sau bản app đều được (thiếu 125 thì app hiện một danh sách chung như cũ). `125_family_member_sections`: `family_relationships.section` (null = "Chung", 1–40 ký tự) để chủ nhóm xếp thành viên vào nhóm nhỏ (Nhà nội, Nhà ngoại, Người lớn, Trẻ em hoặc tự đặt) — chỉ để hiển thị, không đổi quyền/hạn mức/thông báo. `set_family_member_section(p_rel, p_section)` (authenticated, chỉ chủ nhóm, khác 42501 → 403), `family_member_sections()` (authenticated, mọi người trong nhóm của người gọi). S52: chạm thành viên để xếp; S11 nhóm danh sách theo mục. Gỡ: cuối file |
| 126 | **Đã chạy 16/11/2026** (app mới gọi hàm khi mở S99 bằng link/mã; thiếu 126 thì S99 không hiện tên nhóm, vẫn tham gia được). Không cần deploy BE. `126_family_invite_preview` (DFOI-421): `family_invite_preview(p_token)` (security definer, authenticated) — tên nhóm, tên chủ nhóm, số người / sức chứa và `status` (`OK`/`INVITE_INVALID`/`ALREADY_IN_GROUP`/`GROUP_FULL`, cùng luật `accept_family_invite` của 095). Chỉ đọc; vào nhóm vẫn chỉ qua `accept_family_invite`. Gỡ: `drop function public.family_invite_preview(text);` |
| 120 | **Đã có trên live** (kiểm 18/11/2026: `quota_return` / `settle_plan_session` của live khớp file). `120_plan_quota_session_duration` (Huy, 13/11): lượt đầu của phiên dùng lượt tính theo thời gian phiên từ lúc nhận (≥ 60 s), kể cả phiên chỉ nhắn tin. 127 thay hai hàm này |
| 127 | **Đã chạy 18/11/2026.** Không cần deploy BE; chạy trước hay sau bản app đều được (app cũ ghi "hết hạn 31/12" cho túi mới). `127_free_trial_one_session`: gói Miễn phí còn **1 lượt gọi thử trọn đời, không hết hạn** (trước: 3 lượt, hết hạn 30 ngày sau khi xác minh số). `trial_calls = 1`, `private.quota_grant_trial` cấp túi hạn 9999-12-31; app coi năm 9999 là không có hạn. Túi đã cấp trước 127 giữ nguyên số lượt và hạn. Chạy sau 098 |
| 127 (file thứ hai) | **Đã chạy 18/11/2026** (cùng ngày với `127_free_trial_one_session` — số 127 có **hai file**). Không cần deploy BE hay bản app mới. Chạy sau 120. `127_plan_quota_no_grace` (DFOI-377, Khoa 18/11): bỏ mốc 60 giây trả lượt — lượt 1 bị trừ ngay khi bệnh nhân tham gia phiên đã nhận (gọi, nghe cuộc gọi của dược sĩ, hoặc nhắn tin). Chỉ trả lượt khi bệnh nhân vắng (`NO_SHOW`); lượt gia hạn không dùng vẫn trả. Tiền dược sĩ giữ như 120: chỉ phiên ≥ 60 s từ lúc nhận. `private.plan_patient_engaged`. Gỡ: chạy lại 120. Kiểm: `scripts/payments/test127.mjs` |
| 128 | **Đã chạy 18/11/2026.** Không cần deploy BE hay bản app mới. Chạy sau 127. `128_free_no_trial_call`: gói Miễn phí **0 lượt gọi thử** — trả tiền từng phiên (checkout, 50.000₫). `trial_calls = 0` (127 thấy 0 thì không cấp), túi lượt thử còn dư bị xoá bằng dòng `EXPIRE` (`FREE_NO_TRIAL`, 3 tài khoản lúc chạy), `consultation_call_source.trialEligible` = false khi không còn gì để cấp — S31 không mời "Xác thực số điện thoại" để mở lượt thử. Gỡ: chạy lại `127_free_trial_one_session` (túi đã EXPIRE không quay lại) |
| 129 | **Chưa chạy.** Không cần deploy BE hay bản app mới. Chạy sau 127. `129_plan_quota_on_match` (DFOI-377, Khoa 18/11): lượt 1 của phiên dùng lượt bị trừ **ngay khi ghép** — dược sĩ nhận (`accepted_at`), kể cả bệnh nhân vắng; bỏ hoàn `NO_SHOW` của 127. Lượt gia hạn không dùng vẫn trả; tiền dược sĩ giữ luật ≥ 60 s của 120. Lịch hẹn không đổi (`BOOKING_NO_SHOW` vẫn trả). Xoá `private.plan_patient_engaged`. Gỡ: chạy lại `127_plan_quota_no_grace`. Kiểm: `scripts/payments/test129.mjs` |
| 130 | **Chưa chạy — chờ Fu duyệt.** Chạy trước khi cài bản app có phó nhóm (app thiếu 130 thì không ai là phó nhóm, mọi thứ như cũ). BE PR "deputy notify" deploy trước hay sau đều được. Chạy sau 095 + 125. `130_family_deputy` (DFOI-439, Fu 18/11): `family_relationships.is_deputy` — chủ nhóm đặt/bỏ phó nhóm ở S52 (nút khiên, `set_family_deputy(p_rel, p_deputy)`, chỉ chủ nhóm, khác 42501). Phó nhóm (khi còn là thành viên): xem thuốc/lịch/log/ảnh toa của **các thành viên khác** (không phải của chủ nhóm) qua `can_access_patient`/`caregiver_of`, thêm/sửa khi `can_edit` của thành viên đó bật (`can_edit_patient`), mời bằng mã (`create_family_invite_code(p_token, p_group)`) hoặc email (`invite_family_member_by_email` nhận cả phó nhóm) và thu hồi lời mời của nhóm (policy `invites deputy read/revoke`). Lời mời vẫn thuộc chủ nhóm (`caregiver_id`), `family_invites.invited_by` ghi người gửi. Chỉ chủ nhóm: xoá thành viên, nhóm nhỏ, công tắc gói, giờ báo bỏ liều, đặt phó nhóm, giải tán. `my_family_context` có thêm `is_deputy`, `family_deputies()` cho mọi người trong nhóm. Push bỏ liều / đã uống vẫn chỉ tới chủ nhóm. Grant SELECT cột mới (app dùng `select=*`). Kiểm: `scripts/family/test130/run.sh` (Postgres cục bộ, không chạy trên live) |
| 131–134 | **Đã chạy 24/11/2026 (Huy).** DFOI-441/442/443/454: nhà thuốc của dược sĩ, giá tự đặt 0–50.000₫ theo phiên bản (`self_set_consultation_fee`, `consultation_price_quote`), yêu cầu theo báo giá (`quoted_plan_call_create`, `consultation_mode` FREE/PLAN/PAID, `auto_voice`, `videoAllowed`), bỏ giá chung. Chi tiết + kiểm sau khi chạy: `migrations/DFOI-441-454.md`. Kiểm: `scripts/payments/test131_134.mjs` |
| 135 | **Đã chạy 24/11/2026** (sau 131–134; bản cũ mang số 132 đã chạy **trước** 131–134 của Huy, và 133 của Huy đã ghi đè `plan_call_accept` — yêu cầu miễn phí gửi chung bị trừ lượt — nên chạy lại bản này). Chạy lại được. Chạy sau 134. `135_free_consultation` (đổi số từ 132 khi merge `dev`) (DFOI-445): tư vấn miễn phí không giới hạn — `plan_call_requests.free` + `consultation_sessions.free` (không `call_source`: không lượt, không giới hạn phút, không tự kết thúc; không thanh toán: không thu nhập). Chỉ tới dược sĩ đang trực giá 0₫ hoặc bật "Nhận khách hàng mới" (`pharmacist_profiles.accepts_free_sessions`, grant SELECT/UPDATE) — `private.free_pharmacist_ok` là chỗ duy nhất quyết định. `free_consult_create` (service_role; không ai đủ điều kiện: `conflict: no free pharmacist`). Dùng chung `consultation_mode = 'FREE'` của Huy (133): video theo luật của Huy (`consultation_video_allowed`: phiên FREE có video chỉ khi bệnh nhân có gói Gia đình/Vàng), app đọc `videoAllowed`. Thay thân `plan_call_accept` (Huy 133 + kiểm `free_pharmacist_ok` cho yêu cầu gửi chung), `plan_call_pending` (130). **Đừng chạy lại 130/133 sau 135** (lỡ chạy thì chạy lại 135). Kiểm: `scripts/payments/test135.mjs` |
| 136 | **Đã chạy 24/11/2026** — bản cũ mang số 133 chạy **trước** 134 của Huy, và 134 đã `create or replace public.confirm_payment` đè lên bộ chia (thanh toán đơn rơi vào nhánh tư vấn, bị hoàn `REQUEST_FAILED`; lúc sửa chưa có thanh toán đơn nào). Trên live chỉ chạy ba khối khác bản cũ, tên `136_orders_merge_fixups`. Chạy lại cả file là sửa (khối bộ chia tự nhận ra). Chạy sau 135. `136_orders` (đổi số từ 133 khi merge `dev`; thêm `order_id is null` cho `quoted_plan_call_create` của Huy, chat đơn không có video) (DFOI-455/463/458/459): `orders` (`PENDING → ACCEPTED → AWAITING_PAYMENT → SHIPPING → DELIVERED`, `CANNOT_FULFIL`, `CANCELLED`; một dược sĩ = một nhà thuốc, đơn trỏ `pharmacist_id`), `order_items` (giá dược sĩ gõ), `order_pharmacy_history` (unique đơn × dược sĩ: không quay lại hàng đợi), RLS chỉ đọc (chủ đơn, dược sĩ đang giữ hoặc đã từng giữ). Hàng đợi: dược sĩ tư vấn gần nhất (đang trực) rồi theo `rating_avg`, `platform_settings.order_accept_minutes` (5) phút không nhận thì cron `orders-routing` (tự đặt, chép lệnh `bookings-due`) chuyển tiếp. Mỗi lần giao mở chat `consultation_sessions.free + order_id`, **không tính là phiên đang mở** (trigger `one_active_session`, unique index, `plan_call_create` thay thân). Hàm service_role `order_create/list/detail/cancel/transfer/received/accept/refuse/price`, `claim_order_timeouts`, trả `pushes` cho BE gửi. Thanh toán `payments.purpose = 'ORDER'`, `create_order_payment`; **`public.confirm_payment` thành bộ chia** — thân cũ ở `private.confirm_payment_core`, sửa luật thanh toán gói/tư vấn ở đó, **đừng `create or replace public.confirm_payment`** (lỡ làm thì chạy lại 136). Trả xong: `order_payouts` (5% `order_commission_rate`, 95% giả lập chuyển vào TK VERIFIED, không có TK → `NO_ACCOUNT`), không vào bảng lương. Đã nhận hàng: thuốc vào `medication_plans` của người được mua hộ, chưa có giờ uống. Khiếu nại từ chat của đơn tự gắn `reports.order_id`. Giới hạn: tìm nhanh trả phí (130) vẫn từ chối khi đang có chat đơn (`REQUEST_FAILED`). Kiểm: `scripts/payments/test136.mjs` |
| 137 | **Đã chạy 24/11/2026.** Không cần deploy BE hay bản app mới. Chạy sau 133. `137_plan_chat_counts` (Khoa 24/11): phiên dùng lượt (`consultation_mode = 'PLAN'`, không `autoVoice`) trừ lượt khi bệnh nhân **tham gia** — gọi, nghe cuộc gọi của dược sĩ, hoặc nhắn tin (`private.plan_patient_engaged`, như 127). 133 chỉ trừ khi bệnh nhân bấm gọi, nên phiên chỉ nhắn tin được trả lượt và dược sĩ không có tiền. Bệnh nhân không làm gì vẫn được trả lượt. Chỉ thay `quota_return` + `private.settle_plan_session`. Gỡ: chạy lại hai hàm đó từ 133. Kiểm: `scripts/payments/test131_134.mjs` |
| 138 | **Đã chạy 25/11/2026** (trước BE có `/items/{itemId}/substitute`; BE cũ vẫn chạy với 138: chỉ thêm khoá vào push). Chạy sau 136. `138_order_pushes_and_substitutes` (DFOI-460/464): `private.order_push` thêm `recipientId` + `role` (PATIENT/PHARMACIST của người nhận) — BE ghi đúng một hàng hộp thư mỗi người, app mở S66 hay p59 theo `role`. Thuốc thay thế: `order_items.substitute_*`, `order_substitute_propose(actor, order, {itemId, drugId, quantity?, note?})` (dược sĩ giữ đơn, chỉ ACCEPTED, không trùng thuốc trong đơn), `order_substitute_answer(actor, order, item, accept)` (chủ đơn; chọn = thay dòng, xoá giá), cả hai ghi một dòng chữ vào chat đơn và trả `pushes` (`ORDER_SUBSTITUTE` → khách, `ORDER_SUBSTITUTE_ANSWERED` → dược sĩ). Trigger `orders_substitute_guard`: còn đề nghị chờ khách thì không lên đơn được (`conflict: a substitute is waiting for the customer`), đơn đổi trạng thái thì xoá đề nghị chưa trả lời. `order_dto` (thân của 136) thêm `items[].substitute`. **Đừng chạy lại 136 sau 138** (mất `recipientId` và `substitute`; lỡ chạy thì chạy lại 138). Kiểm: `scripts/payments/test138.mjs` |
| 139–154 | **Giữ chỗ, chưa rõ đã chạy chưa** (nhánh `feat/update-ui-v2_1`, PR #217). `139_closed_booking_pagination` (DFOI-473), `140_my_dose_log_summary`, `141_pharmacist_order_history` (Q39), `142_tiffy_dey_composition`, `143_subscription_cancel_at_period_end`, `144`–`149` mua thuốc theo đơn (`prescription_purchase*`), `151_order_item_packaging`, `153_prescription_pharmacy_orders`, `154_prescription_review_quotes`; 150, 152 trống. Đừng dùng lại các số này. Kiểm 28/11: `140` chưa có trên live dù DFOI-466 đã Done — **đã chạy 28/11/2026** (Khoa). |
| 155 | **Đã chạy 28/11/2026** (trước BE #116 và trước bản app có nó) (BE đó chỉ gửi `p_limit`/`p_before` khi app gửi; app mới gặp DB thiếu 155 thì S66/p59 lỗi tải). BE cũ và app cũ vẫn chạy với 155. Chạy sau 136 + 138 (151/153 thay `order_dto`, hàm này chỉ gọi nó). `155_order_list_page` (DFOI-472): `order_list(actor, role, status, limit default 100, before default null)` thay bản 3 tham số — `status` là danh sách cách nhau dấu phẩy, thêm `GONE` (vai dược sĩ) = đơn đã rời người gọi; vai dược sĩ + trạng thái thường chỉ trả đơn người gọi đang giữ; trả `{items, next}` (`next` = `created_at` của đơn cuối khi đủ trang). **Đừng chạy lại 136 sau 155** (tạo lại bản 3 tham số, trùng với bản có mặc định; lỡ chạy thì chạy lại 155). Kiểm: `scripts/payments/test155.mjs` |
| 156 | **Đã chạy 28/11/2026** (kiểm RLS bằng vai `authenticated` của hai người thật trong giao dịch đã rollback: B không thấy/sửa/xoá địa chỉ của A) (thiếu thì "Sổ địa chỉ" và ô giao hàng ở S65 báo lỗi tải; "Lấy tại nhà thuốc" vẫn đặt được). Không cần deploy BE. `156_address_book` (DFOI-479): `admin_provinces` / `admin_wards` (2 cấp từ 01/07/2025, mã theo QĐ 19/2025/QĐ-TTg; đọc cho `authenticated`, không ai ghi qua API) và `user_addresses` (own-row RLS, grant theo cột, tối đa 10, khoá ngoại ghép xã ↔ tỉnh). Trigger: địa chỉ đầu là mặc định, đặt mặc định thì bỏ cái cũ, xoá mặc định thì địa chỉ mới nhất lên thay. Đơn vẫn nhận chuỗi `deliveryAddress` — app ghép "số nhà, xã, tỉnh · người nhận · SĐT" lúc đặt, nên sửa sổ không đổi đơn cũ. Kiểm: `scripts/address/test156.mjs` |
| 157 | **Đã chạy 28/11/2026** — trên live nạp bằng `pg_net` từ đúng JSON v5.2.0 (md5 trùng bản đã sinh file), md5 các dòng `admin_provinces`/`admin_wards` trùng với file này. `157_admin_units_data`: 34 tỉnh/thành + 3.321 xã/phường/đặc khu, **sinh bởi `scripts/address/build.mjs`** từ `ThangLeQuoc/vietnamese-provinces-database` v5.2.0 (MIT, tới NQ 388/NQ-UBTVQH16), script dừng khi số lượng lệch. Upsert theo mã, chạy lại được; ~210 KB, quá sức SQL editor thì chạy bằng `psql`. Có nghị quyết sắp xếp mới thì đổi `TAG`, chạy lại script rồi chạy file |
| 158 | **Đã chạy 28/11/2026** (sau 140; kiểm bằng JWT bệnh nhân trong giao dịch đã rollback, anon không gọi được) (thiếu thì S49 báo "Chưa tải được nhật ký uống thuốc"; app cũ không gọi). Không cần deploy BE. `158_my_dose_log_days` (DFOI-467): `get_my_dose_log_days(p_from_date, p_before, p_limit, p_problems_only)` (security invoker, `authenticated`, lọc `patient_id = auth.uid()`) — mỗi ngày một dòng `{date, total, on_time, late, not_taken}`, mới nhất trước, 30 ngày mỗi trang, `next` là `p_before` của trang sau; luật trễ/không uống giống 140. `p_problems_only` = chỉ ngày có trễ hoặc không uống ("Chỉ liều bỏ/trễ"). S49 tải liều của một ngày khi mở dòng đó (hôm nay + hôm qua mở sẵn). Kiểm bằng JWT thật: cuối file |
| 159 | **Đã chạy 02/12/2026.** `159_security_rbac_and_grants`: khóa cứng 5 hàm P0 (`import_drug_batch`, `sync_longchau_drug_batch`, `get_dashboard_stats(uuid)` chỉ `service_role`; `get_dashboard_stats()` & `get_revenue_last_7_days()` kiểm `is_admin()`/`service_role`), cố định `search_path = ''` cho toàn bộ 9 hàm linter cảnh báo, thêm `can_access_patient` cho `get_member_adherence`, thu toàn bộ `GRANT` thừa của `anon` và quyền ghi của `authenticated` trên bảng máy chủ, khoá cột INSERT cho `payout_accounts`/`pharmacist_credentials`/`pharmacist_applications`, chuyển 6 policy `{public}` sang `TO authenticated` |
| 160 | **Đã chạy 02/12/2026.** `160_sensitive_data_encryption`: mã hóa AES-256 (`pgcrypto` `s2k-mode=1` + DEK `dfoi_pii_encryption_key` trong `vault.secrets`) cho `account_number` của `payout_accounts` và `pharmacist_applications`, tách ciphertext sang `private.payout_account_secrets`, mask cột `account_number` (`******1234`) + thêm `account_last4`, backfill 44 dòng hiện có và `pharmacist_payouts.bank_snapshot`, cung cấp `my_payout_accounts()` và `my_resubmit_application_draft()` cho chủ sở hữu |
| 161 | **Đã chạy 02/12/2026.** `161_private_storage_and_payment_integrity`: đặt `file_size_limit`/`allowed_mime_types` cho bucket `certificates` (5 MB) và `prescriptions` (10 MB), chặn `..` trong `consultation_attachments.file_name`, cron `purge-orphan-attachments` dọn tệp mồ côi > 24h; thêm `UNIQUE (gateway, gateway_txn_id)` chống replay, validate các constraint `NOT VALID`, thêm trigger khoá đảo trạng thái & cột bất biến trên `payments`, trigger bất biến trên `order_payouts` & `call_quota_ledger`, xoá hàm legacy `settle_payment`/`request_withdrawal` |
| 162 | **Đã chạy 02/12/2026.** `162_security_audit_logs`: bảng `security_audit_logs` bất biến (append-only + hash-chain SHA-256) tự ghi qua trigger đã redacted cho mọi hành động nhạy cảm (`users`, `pharmacist_applications`, `pharmacist_profiles`, `payout_accounts`, `pharmacist_payouts`, `payments`, `family_*`, `temporary_health_reports`, `platform_settings`), khoá append-only + index cho `emr_access_logs`, thêm RPC `admin_security_audit_logs`, `verify_audit_log_chain`, `security_anomaly_summary` (ADMIN/`service_role`) và `my_emr_access_logs` (bệnh nhân) |
| 164 | **Đã chạy 03/12/2026.** `164_medication_duplicate_name` (DFOI-487) — chi tiết ở PR của nhánh `feat/dfoi-487-duplicate-medication` |
| 165 | **Đã chạy 03/12/2026** (trước đó thử trong giao dịch rollback). Không cần deploy BE; chạy cùng bản app có DFOI-486 (app cũ: thuốc bật chuông vẫn có chuông, chỉ mất push trùng). `165_reminder_push_only_without_alarm` (DFOI-486/416): `claim_due_reminders` chỉ trả (để push `MEDICATION_REMINDER`) liều của thuốc **tắt** chuông (`not alarm_enabled`) — thuốc bật chuông đã có chuông native, push là lời nhắc thứ hai. Dòng `medication_logs` PENDING vẫn tạo cho mọi liều. Giới hạn: chuông chỉ hẹn trên máy người uống, thuốc chủ nhóm vừa thêm mà máy thành viên chưa đồng bộ thì liều đó không có lời nhắc. Gỡ: chạy lại hàm không có dòng `and not p.alarm_enabled` |
| 166 | **Đã chạy 03/12/2026** (kiểm trên live trong giao dịch đã rollback: DFOI92 `confirm_payment` → `CONFIRMED`; sửa `amount` vẫn bị chặn). Không cần deploy BE hay bản app mới. Chạy sau 161. `166_integrity_guard_generated_columns`: trigger `payments_integrity_guard` / `order_payouts_integrity_guard` của 161 so cột sinh (`payments.reference`, `order_payouts.net_vnd`) — trong trigger BEFORE, `NEW` của cột sinh là NULL nên **mọi UPDATE đều bị chặn**. Từ 02/12 không thanh toán nào rời PENDING: S38 chờ mãi, gói không kích hoạt (DFOI89–92), tư vấn/đơn/hoàn tiền cũng kẹt. Bỏ hai cột đó khỏi phép so (cột sinh không ghi được, cột gốc vẫn được kiểm). Thanh toán PENDING cũ: BE hỏi lại cổng khi app gọi `GET /payments/{id}` (S38/S39) hoặc ở cron reconcile. Kiểm: cuối file |
| 167 | **Đã chạy 03/12/2026** (kiểm trong giao dịch đã rollback: đổi `on_duty` ra đúng 1 dòng `realtime.messages`, topic `pharmacist-directory`). Không cần deploy BE để an toàn; bản app có DFOI-491 nghe kênh này, app cũ không đổi gì. `167_pharmacist_directory_realtime` (DFOI-491): trigger `zz_broadcast_pharmacist_directory` trên `pharmacist_profiles` — `on_duty`, `suspended`, `consultation_fee_vnd`, `accepts_free_sessions` đổi thì `realtime.send` broadcast công khai `pharmacist-directory` / `changed` `{pharmacistId, onDuty}`. S31 sửa thẻ ngay, rồi (chỉ khi mới tải trang đầu) đọc lại trang đầu với `fresh=true` để BE bỏ cache danh bạ 30 s. Lỗi phát không bao giờ chặn vào/ra ca. Gỡ: cuối file |
| 168 | **Đã chạy 03/12/2026** (13 kiểm của `scripts/payments/test168.sql` đạt trên live trong giao dịch đã rollback). BE cũ vẫn chạy (tham số mới có mặc định, BE cũ chỉ không push người được chuyển tới; p15 vẫn thấy). `168_quick_match_handoff` (DFOI-492): "Tư vấn ngay" — `private.quick_candidates` xếp miễn phí → giá → điểm (TB, số lượt) → rảnh lâu nhất → ngẫu nhiên; người vừa bỏ qua bệnh nhân này trong 10 phút xếp cuối. `consultation_price_quote(actor, null)` dùng thứ tự đó. Yêu cầu nhanh (`plan_call_requests.quick`, `p_quick` ở `quoted_plan_call_create` / `create_quoted_consultation_payment`) cho mỗi dược sĩ 60 giây: hết giờ (lúc bệnh nhân hỏi `plan_call_detail`) hoặc từ chối → `private.quick_handoff` chuyển chính yêu cầu sang người kế tiếp; miễn phí chỉ sang miễn phí, đã trả tiền chỉ sang giá ≤ `max_fee_vnd`; hết người → EXPIRED `NO_PHARMACIST` (trả tiền thì hoàn qua trigger cũ). BE push người mới qua `claim_quick_offer_push` (một lần mỗi lần chuyển, `pushed_handoffs`). Yêu cầu gửi thẳng (chọn trên thẻ) không đổi. **Đừng chạy lại 133/135 sau 168** (mất thứ tự + chuyển người; lỡ chạy thì chạy lại 168). Gỡ: cuối file |
| 175 | **Đã chạy 03/12/2026** (kiểm trên live bằng hàm thật trong giao dịch đã rollback: phiên trả phí rảnh 6 phút → COMPLETED + `FREE_IDLE_TIMEOUT`, rảnh 3 phút vẫn ACTIVE; cron `plan-calls` vẫn trả 200). Không cần deploy BE hay bản app mới. Chạy sau 173. `175_paid_consultation_idle_timeout`: phiên tư vấn **trả phí** (`consultation_mode = 'PAID'`, không phải chat đơn / mua theo đơn) tự kết thúc sau **5 phút không có cuộc gọi**, như phiên dùng lượt và miễn phí (`claim_plan_call_timeouts`, cron `plan-calls`). Tin nhắn không tính; mốc tính từ cuộc gọi cuối hoặc lúc nhận (lịch hẹn: `ends_at - 5 phút`). Mọi phiên đóng vì rảnh trả `reason = FREE_IDLE_TIMEOUT` (push "…tự động kết thúc sau 5 phút không có cuộc gọi"); chỉ phiên dùng lượt **hết phút** mới không có reason ("Đã hết thời gian của lượt gọi") — trước đây phiên dùng lượt đóng vì rảnh cũng nhận câu hết phút. Gỡ: chạy lại 173. Kiểm (rollback): cuối file |
| 176 | **Đã chạy 04/12/2026** (`test176.sql` đạt trên live trong giao dịch đã rollback, sau khi chạy). Chạy trước khi deploy BE có `attachmentIds` ở `POST /api/v1/bookings` (BE cũ / app cũ vẫn chạy: khoá không bắt buộc; app mới gặp DB thiếu 176 thì lịch hẹn vẫn tạo nhưng tệp không được gắn). Chạy sau 085, 106, 134, 161. `176_booking_note_attachments` (DFOI-495): `consultation_attachments.booking_id` (trong `consultation_attachments_one_target`, client không ghi được). `plan_booking_create` nhận `attachmentIds` (≤ 5) và gắn tệp cùng giao dịch, chỉ khi lịch hẹn tạo xong (4101/4002/4102 không gắn gì); chỉ tệp của chính người gọi chưa gắn đâu (tệp còn trên thanh toán chưa thành của mình thì chuyển sang). `consultation_note_attachments` + `private.consultation_attachment_readable` đọc thêm tệp theo `booking_id` (p47, chat sau khi vào phiên); `cleanup_orphan_consultation_attachments` giữ tệp đã gắn lịch hẹn; `link_consultation_note_attachments` coi tệp đã gắn lịch hẹn là đã dùng. Kiểm: `scripts/consultations/test176.sql` |
| 179 | **Đã chạy 04/12/2026** (`test179.sql` đạt trên live trong giao dịch đã rollback; trước khi chạy 0 đơn / 0 báo giá > 100.000₫) (app cũ vẫn cho gõ tới 1.000.000₫, máy chủ từ chối). Không cần deploy BE. `179_delivery_fee_cap` (DFOI-498): phí giao hàng 0–100.000₫ bằng hai ràng buộc (`orders_delivery_fee_vnd_check`, `prescription_purchase_requests_quote_delivery_fee_vnd_check`); thân ba hàm giữ nguyên ở 179 (181/182 sửa câu báo của hai hàm). Dòng cũ > 100.000₫ làm migration dừng (live 04/12: 0). Kiểm: `scripts/payments/test179.sql` |
| 180 | **Đã chạy 04/12/2026** (`test180.sql` đạt trên live trong giao dịch đã rollback). Chạy sau 179, trước bản app có nó (app mới với DB cũ: rx bị bỏ qua, không lỗi). Không cần deploy BE. `180_prescription_rx_fields` (DFOI-496): mỗi dòng toa có khoá `rx` (`strength, dose, doseUnit, timesPerDay, days, quantity, quantityUnit, instructions, uncertain`), luật ở `private.prescription_rx_ok` = `Rx.error` của app (`lib/features/orders/prescription_rx.dart`); `prescription_purchase_submit` (thân 144) lưu `rx`. Báo giá giữ mọi khoá của dòng nên rx đi qua. App vẫn gửi `details` (tóm tắt) cho app cũ. Kiểm: `scripts/payments/test180.sql` |
| 181 | **Đã chạy 04/12/2026** (`test181.sql` đạt trên live trong giao dịch đã rollback, 14/14) (app mới với DB cũ: "Không bán" và chỉnh liều bị từ chối). Không cần deploy BE. Chạy sau 180. `181_prescription_review_dosage` (DFOI-497): báo giá toa (thân `159_prescription_counter_and_result_push`) nhận `rx` + `rxReason` từng dòng — đổi liều phải hợp lệ và có lý do, lưu `rxOriginal` + `rxChange {reason, by, at}`, khoá khi đã gửi báo giá; cách mua thứ ba `NONE` "Không bán" (không quy cách, bắt buộc lời nhắn; tạo đơn chỉ nhận `OTC`); phí 100.000. `private.prescription_purchase_rows` (thân live = 160) không ép dòng NONE thành ETC. **Đừng chạy lại 159_prescription_counter_and_result_push / 160_prescription_workspace_resume sau 181.** Kiểm: `scripts/payments/test181.sql` |
| 182 | **Đã chạy 04/12/2026** (`test182.sql` đạt trên live trong giao dịch đã rollback, 13/13). Không cần deploy BE (`/price` chuyển nguyên body). Chạy sau 181. `182_order_item_dosage` (DFOI-497): `order_items.rx/rx_original/rx_reason/rx_changed_by/rx_changed_at` (+ check `prescription_rx_ok`), `private.order_item_rx` (rx của dòng, không có thì của dòng toa). `order_price` (thân 153) nhận `rx` + `rxReason` (lý do bắt buộc khi dòng đã có liều), phí 100.000; `order_dto` (**thân live 04/12** có `o.pharmacy_name` của nhánh `fix/admin-pharmacy-management` chưa merge — đừng chép từ 153) thêm `rx/rxOriginal/rxReason`; `order_received` (thân 136) thêm thuốc với liều, số lần/ngày, cách dùng, số ngày cuối, không có liều thì như cũ. **Đừng chạy lại 136/153 sau 182.** Kiểm: `scripts/payments/test182.sql` |
| 177 | **Đã chạy 04/12/2026** (kiểm cuối file trên live: trước 0 khung, sau 8 khung từ 10/12). Không cần deploy BE; app cũ vẫn đúng (chỉ hiện 7 ô ngày). `177_booking_window_eight_days` (phản hồi 04/12): `booking_free_slots` sinh hôm nay + 7 ngày thay vì + 6 — khung đặt cho đúng thứ của hôm nay mà đã lọt vào mốc 1 giờ không còn biến mất cả tuần. Giữ luật bắt đầu cách hiện tại ≥ 1 giờ. S55 hiện 8 ô ngày. Kiểm: cuối file. Gỡ: chạy lại file với `generate_series(0, 6)` |
| 178 | **Đã chạy 04/12/2026** (kiểm bằng JWT trong giao dịch đã rollback: dược sĩ nhận `32, MALE`, bệnh nhân nhận rỗng). Không cần deploy BE; app thiếu 178 thì thẻ yêu cầu chỉ không có dòng tuổi/giới tính. `178_waiting_patient_briefs` (phản hồi 04/12): `waiting_patient_briefs(p_ids uuid[])` (security definer, `authenticated`) — tuổi (giờ VN) và giới tính của người cần tư vấn, chỉ cho dược sĩ không tạm ngưng, chỉ yêu cầu dùng lượt/miễn phí OPEN gửi chung hoặc gửi đúng người gọi và yêu cầu trả phí PENDING của người gọi. Không trả ngày sinh. p15 (`PatientBriefs`) gọi mỗi thẻ một lần. Gỡ: `drop function public.waiting_patient_briefs(uuid[]);` |
| 183 | **Đã chạy 06/12/2026** (`test183.sql` đạt trên live trong giao dịch đã rollback, 19/19; thân `order_received` trên live trùng md5 với file). Không cần deploy BE. Chạy sau 182; app cũ: chỉnh liều bị từ chối. `183_order_schedule_locked_dose` (Khoa 05/12): **liều khoá từ lúc gửi toa** — đè phần sửa liều của DFOI-497. Người dùng chỉ đối chiếu/sửa liều máy đọc ở màn Gửi toa trước khi gửi; sau đó trigger `prescription_rx_locked` (rx trong `drugs` của yêu cầu toa) và `order_items_rx_locked` (`rx/rx_original/rx_reason`) từ chối mọi thay đổi (`invalid: dosage follows the prescription…`); báo giá toa và p60 chỉ hiện liều. Mua ít hơn toa vẫn được (giỏ). `order_received` (thân 182): thuốc có liều + 1–3 lần/ngày vào lịch uống theo bữa (MEAL, giờ ăn của người uống, 1 sáng / 2 sáng+tối / 3 cả ba; trước ăn −30, trong khi ăn 0, còn lại sau ăn +30), `instructions = 'Bữa ăn: …'`; "trước khi ngủ", > 3 lần, thiếu liều/số lần như 182. Thuốc cùng tên đang dùng (trước đây lỗi trùng tên của 164 làm "Đã nhận hàng" hỏng): cùng liều + số lần hoặc dòng không có liều → cộng tồn kho, giữ giờ tự đặt; liều khác → thuốc cũ ngưng như "Ngưng" của app (161, `COMPLETED`), thuốc mới theo toa nhận tồn còn lại + số vừa mua và lựa chọn chuông cũ. Dòng giỏ lấy quy cách từ dược thư nên tồn kho thường là cả liệu trình. Trả thêm `scheduledPlans`; S66 hẹn chuông lại khi thuốc của chính mình. Sau 183, bước chỉnh liều và bước 5 của `test182.sql` không còn đúng — cố ý. 184 đổi hướng phần khoá liều (xem dòng 184). **Đừng chạy lại 182 sau 183.** Kiểm: `scripts/payments/test183.sql` |
| 184 | **Đã chạy 06/12/2026** (`test184.sql` đạt trên live trong giao dịch đã rollback, 13/13; 5 hàm trên live trùng md5 với file). Không cần deploy BE. Chạy sau 183, cùng bản app có nó: **app cũ của dược sĩ không gửi được báo giá toa** (`invalid: confirm each dosage against the prescription`) tới khi cài bản mới. `184_pharmacist_confirms_dose` (Khoa 06/12): đổi hướng 183 — **người dùng không sửa liều, dược sĩ xác nhận**. Màn Gửi toa chỉ hiện liều máy đọc (liều sai luật thì không gửi). Màn báo giá toa: mỗi dòng bán (OTC/ETC) phải tick "Liều đúng với toa" (`rxConfirmed`); máy đọc sai thì dược sĩ sửa cho khớp ảnh toa, không cần lý do (`rxOriginal` + `rxChange {by, at}`); `prescription_rx_locked` cho đổi rx tới khi gửi báo giá. `order_received`: thuốc từ dòng toa có liều mang `medication_plans.dose_locked` (cả khi chỉ nạp thêm); thuốc giỏ không khoá. Trigger `medication_plan_dose_lock` (người dùng, kể cả chủ nhóm sửa hộ): thuốc khoá giữ nguyên tên, thuốc dược thư, liều, cách dùng, ngày bắt đầu/kết thúc (không báo lỗi; S19 làm mờ các ô đó); người dùng không tự bật/tắt `dose_locked`. `medication_schedule_dose_lock`: không thêm/xoá giờ uống của thuốc khoá (`invalid: dosage follows the prescription…`, hint `DOSE_LOCKED`); đổi giờ cụ thể, chuông, tồn kho, ngưng/xoá thuốc vẫn được. Máy chủ (`auth.uid()` rỗng) không bị chặn. **Đừng chạy lại 181/183 sau 184.** 185 sửa chỗ khoá cả thuốc chưa có giờ uống. Kiểm: `scripts/payments/test184.sql` |
| 185 | **Đã chạy 06/12/2026** (`test185.sql` 6/6 và `test184.sql` 13/13 trên live trong giao dịch đã rollback; thân `order_received` trên live trùng md5 với file; lúc chạy 0 thuốc khoá mà chưa có giờ). Không cần deploy BE hay bản app mới. Chạy sau 184. `185_lock_only_scheduled`: 184 khoá mọi thuốc từ dòng toa có liều, kể cả thuốc "trước khi ngủ", > 3 lần/ngày hay toa không ghi số lần — các thuốc này về tủ **chưa có giờ uống**, mà `medication_schedule_dose_lock` cấm thêm giờ, nên không bao giờ có chuông. Giờ `order_received` (thân 184, hai chỗ đổi) chỉ đặt `dose_locked` khi đã xếp được giờ (MEAL, 1–3 lần); nạp thêm vào thuốc đang dùng chỉ khoá khi thuốc đó đã có giờ. Thuốc còn lại người dùng tự đặt giờ và sửa như thuốc thường. Dọn: thuốc đang khoá mà chưa có giờ thì mở khoá. **Đừng chạy lại 183/184 sau 185** (lỡ chạy thì chạy lại 185). Gỡ: chạy lại 184. Kiểm: `scripts/payments/test185.sql` |

Viết migration mới thì đánh số tiếp, để `create or replace` / `if not exists`
cho chạy lại được, và ghi câu query kiểm tra ở cuối file.

Mỗi số chỉ một file. Trước khi tạo migration, lấy số kế tiếp **chưa dùng trên
`mobile/dev` và chưa giữ chỗ trong bảng trên**, rồi thêm dòng giữ chỗ của mình vào
bảng ngay trong PR đó. Ai đang có nhánh mở thì đổi tên file sang số đã giữ trước
khi merge. Số bỏ trống (028) cứ để trống, đừng dồn số.

## DFOI-58 · Mẹo sức khỏe hằng ngày

Thẻ mẹo nằm trên S14 trong `lib/prototype/screens/screens_today.dart`. Client chỉ
đọc các dòng `daily_tips.is_active = true`, sắp xếp ổn định theo `created_at` và
`id`, rồi chọn bằng số ngày kể từ 01/01/1970 chia dư cho số mẹo. Kết quả được lưu
trong SharedPreferences với key `daily_tip_selection_v1`, nên mở lại ứng dụng
trong cùng ngày luôn thấy đúng bài đã chọn, kể cả khi đang mất mạng. Sang ngày
mới, app phải đọc Supabase để chọn bài mới; lỗi mạng lúc đó hiện trạng thái lỗi và
nút thử lại, không đổi ngẫu nhiên sang bài khác.

Nhấn thẻ mở `DailyTipDetailScreen`, hiển thị ngày, tiêu đề, ảnh `image_url`, nội
dung và lưu ý không thay thế tư vấn y tế. Ảnh lỗi chỉ hiện placeholder, không làm
hỏng toàn màn hình. Test tập trung nằm ở `test/daily_tip_test.dart`.

Nguồn dữ liệu và ảnh do DFOI-216 quản lý. Không hardcode thêm bài trong Flutter.
Admin CRUD trực tiếp bảng `daily_tips`; ảnh công khai nằm trong bucket
`daily-tip-images`, còn database chỉ lưu URL. Migration nguồn sự thật là
`migrations/057_daily_health_tips.sql`.

## Link mời gia đình (DFOI-421)

QR ở S12 chứa `https://drfamilyoi-frontend.onrender.com/invite/<token>` (`inviteUrl`,
`lib/features/family/invite_link.dart`), không còn chỉ mã trần. Camera hệ thống mở link →
Android App Links → `handleInviteLink` (`invite_deep_link.dart`) → S99 điền sẵn mã và hiện
tên nhóm / chủ nhóm (`family_invite_preview`, 126). Vào nhóm vẫn phải chọn quan hệ và bấm
"Tham gia" (`accept_family_invite`). Chưa đăng nhập, đang ở wizard hoặc chế độ dược sĩ thì
mã nằm ở `pendingInviteToken` tới khi `goHome()` hoặc `openUserMode()` mở S14.

- Host nằm ở **hai chỗ phải trùng nhau**: `inviteHost` và intent filter trong
  `AndroidManifest.xml`. Web (`drfamilyoi-frontend`) phục vụ `/invite/:token` (trang tải app)
  và `/.well-known/assetlinks.json` (package + SHA-256 của `android/keystore/debug.keystore`,
  bản release hiện cũng ký bằng nó). Đổi keystore thì đổi `assetlinks.json`.
- Web chưa deploy thì Android không xác minh được domain, link mở trình duyệt. Thử trên máy:
  `adb shell pm set-app-links-user-selection --user cur --package com.drfamilyoi.drfamilyoi_mobile_pharmacist true drfamilyoi-frontend.onrender.com`
  rồi `adb shell am start -a android.intent.action.VIEW -d "https://drfamilyoi-frontend.onrender.com/invite/DFOI-XXXXXXXXXX"`.
  Sau khi deploy: `adb shell pm verify-app-links --re-verify com.drfamilyoi.drfamilyoi_mobile_pharmacist`
  và `adb shell pm get-app-links com.drfamilyoi.drfamilyoi_mobile_pharmacist` phải ra `verified`.
- Deep link sẵn của Flutter đã tắt (`flutter_deeplinking_enabled = false`), `app_links` lo hết.
- Chưa có iOS (repo không có `ios/`), nên chưa có `apple-app-site-association`.

## OTP số điện thoại: Twilio Verify trial + số thử (06/11/2026)

Xác minh số (S46/p51 → S60/p56), khôi phục mật khẩu bằng số (S04 → S60 → S45
`reset`) và đổi số (S08 → S61 → S60) — DFOI-353. Phone provider là **Twilio
Verify** (tài khoản trial `ACb00f…f217`, service `VA16b5…c365` "DrFamilyOi", mã 6
số). Dự án là capstone, không phát hành. Đã thử thật 06/11 tới số Việt Nam: gửi,
nhận, xác minh được.

- **Trial**: chỉ gửi tới số đã xác minh trong Twilio (Verified Caller IDs), **40
  lượt cho 30 ngày** (tới ~06/12/2026), tin có dòng "trial". Hết lượt/hết hạn thì
  số thật lỗi gửi mã; số thử vẫn chạy.
- **Mã sống 10 phút** (mặc định của Twilio Verify), không phải 300 s: ô "SMS OTP
  Expiry" biến mất khi chọn Twilio Verify. Quá 10 phút, Twilio trả 20404 và app báo
  mã hết hạn. AC4 "5 phút" chỉ đúng với số thử.
- **QA hằng ngày dùng số thử** để giữ lượt: `84900000101`–`108` (dải tới `300` sau
  khi chạy `scripts/phone/set-test-numbers.sh`), gõ trong app `0900000101`…, mã
  `123456`, không gửi tin. Số thật để dành cho buổi bảo vệ.
- Mỗi số chỉ thuộc một tài khoản (UNIQUE). Hết số thì giải phóng bằng SQL ở đầu
  script đó.
- **Zalo ZNS đã bỏ**: cần OA doanh nghiệp đã xác thực + ví ZCA. Code
  `supabase/functions/send-sms-zns`, `docs/zns-setup.md`, migration 021 giữ lại
  làm tham khảo; hàm đã deploy nhưng **Send SMS hook phải tắt** — bật hook là
  mọi số (trừ số thử) hỏng.
- Đăng nhập bằng SĐT + mật khẩu chưa làm.

## Chuông uống thuốc: một màn, một chuông (DFOI-278/312)

Chuông là native (`android/.../AlarmPlayer.java`), chạy cả khi app tắt và không có mạng.
`AlarmPlayer` giữ **danh sách các liều đang reo** (payload → tên); mọi màn đọc từ đó.

**Một liều, một cách hiện (DFOI-486)**, quyết ở `AlarmReceiver` lúc tới giờ (`DoseNotice.shouldRing`):

| Lúc tới giờ | Hiện | Chạm |
|---|---|---|
| App ở trước mặt, hoặc máy đang dùng (mở khoá, màn sáng) | Chỉ một thông báo thường (`DoseNotice`, kênh `drfamilyoi_dose_notice`): kêu một lần, không chuông lặp, không toàn màn hình, không nhắc lại | Mở Hôm nay (S14) — `openToday` |
| App không ở trước mặt và máy khoá (hoặc màn tắt) | Chuông: `AlarmPlayer` reo lặp + màn chuông toàn màn hình (bên dưới) | Như dưới |

Push `MEDICATION_REMINDER` của máy chủ chỉ còn cho thuốc **tắt** chuông (165), chạm cũng mở S14.
App không còn tự mở S25 khi liều tới lúc đang dùng app; S25 chỉ mở từ màn chuông, hoặc khi mở
khoá vào app lúc chuông còn reo (`MainActivity.onResume`).

- Máy khoá / app không ở trước mặt: `AlarmRingActivity` (singleInstance) liệt kê thuốc,
  liều đến sau gộp vào qua `onNewIntent`. Màn này không ghi "đã uống", chỉ đưa vào S25 sau
  khi mở khoá.
  Màn này chỉ mở được qua full-screen intent của thông báo: `startActivity` từ `AlarmReceiver`
  bị chặn (BAL_BLOCK). Ba cửa phải mở, S44 hiện dòng hướng dẫn cho từng cửa (DFOI-314):
  - Android 14+: `canUseFullScreenIntent()`; false thì mở `ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT`.
  - ColorOS (OPPO Find X7 Ultra bản Trung Quốc, ColorOS 16): "Hiển thị ứng dụng bật lên trong khi
    ở dưới nền" (appop `android:background_start_activity`, mặc định tắt). Tắt thì
    `OplusInterceptLockScreenWindow` giấu màn chuông sau màn khoá. Đọc được; trang của nó
    (Thông tin ứng dụng → Quyền → Quyền truy cập ứng dụng đặc biệt) cần quyền hệ thống
    `oplus.permission.settings.LAUNCH_FOR_EXPORT`, nên S44 mở Thông tin ứng dụng.
  - ColorOS: "Màn hình khoá" + "Biểu ngữ" trong Thông báo của app (mặc định tắt). Tắt thì thông
    báo bị hạ xuống importance 3 và full-screen intent không chạy. Không API nào đọc được.
  - ColorOS: xoá app khỏi Đa nhiệm (vuốt lên, hoặc "Đóng" khi thẻ chưa khoá) giết app **và xoá
    mọi báo thức của nó** (`Athena SwipeUpClearAction`, package không bị đánh dấu stopped), kể cả
    khi pin đặt "Cho phép hoạt động dưới nền". Mở lại app thì hẹn lại. Khoá thẻ (••• → Khóa) thì
    "Đóng" chừa app ra; vuốt lên thẻ đã khoá vẫn giết. S44 chỉ hướng dẫn được, không đọc được.
  appop `USE_FULL_SCREEN_INTENT: default; rejectTime` không phải nguyên nhân.
- Chuông còn reo khi vào app (mở khoá rồi mở app): liều đi thẳng vào S25
  (`MainActivity.deliverAlarm`), S25 đang mở thì gộp vào (`MedicationTasks.incomingAlarm`). Không
  bao giờ mở S25 thứ hai hay màn chuông đè lên S25 — đó là lỗi cũ: bấm "đã uống" ở màn trên,
  chuông của màn dưới vẫn kêu.
- **Tắt chuông theo liều**: `MedicationTasks.resolveAlarm(payloads)` bỏ đúng các liều đã xử
  lý; chuông chỉ tắt khi không còn liều nào. Đừng gọi `stopAlarmAudio()` từ màn chuông —
  nó tắt cả liều vừa đến mà màn chưa thấy.

Payload một liều: `dose_{id}__{tên}__{planId}__{tồn}__{scheduleId}__{HH:mm}__{liều}__{ghi chú}`,
tên/liều/ghi chú mã hoá URI. Hai trường cuối có từ DFOI-312 (chuông hẹn trước đó chỉ hiện
tên tới lần resync kế tiếp). Native đọc bằng `AlarmPlayer.field()`, Dart bằng `parsePayload`.

Nhắc lại (S56, Cài đặt → "Nhắc lại khi báo thức reo"): một cài đặt chung, lưu ở native
(`drfamilyoi_snooze_settings`): bật/tắt, 5/10/15/30 phút hoặc tuỳ chỉnh 1–60, 3/5 lần hoặc
không giới hạn; mặc định 5 phút × 3 lần. Nhắc lại **không dời** mốc báo người nhà: job
`missed-doses` vẫn báo khi liều chưa TAKEN 30 phút sau **giờ hẹn**. Uống sau đó vẫn ghi được
(MISSED → TAKEN, tính là trễ); S56 cảnh báo khi cài đặt nhắc quá mốc 30 phút.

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
| Duyệt / từ chối hồ sơ dược sĩ | Trên web admin, hoặc `select review_pharmacist_application('<application id>', '<admin id>', true, null);`. Từ 02/11/2026 không còn tự duyệt: mọi hồ sơ nộp xong nằm ở `PENDING` tới khi Admin duyệt |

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
