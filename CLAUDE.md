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

## Quên mật khẩu cần một bước trên dashboard

S03/S04 chờ mã 6 số, mà template mặc định của Supabase chỉ có magic link — mail
gửi đi sẽ không kèm mã nào. Dán `docs/email-recovery.html` vào Authentication →
Emails → Templates → Reset Password → Source.

Dashboard không mở được ô Source cho tới khi cấu hình SMTP riêng (Project
Settings → Authentication → SMTP Settings). Sender email phải trùng đúng địa chỉ
đã verify bên nhà cung cấp, sai là mail rơi im lặng, dashboard không báo gì.

## Thứ tự đăng ký: OTP trước, mật khẩu sau

5 bước: email (S05) → OTP (S03) → mật khẩu (S45) → hồ sơ (S46) → điều khoản
(S47). `auth.users` sinh ra ở bước OTP, không phải ở bước cuối — đổi lại là
không bao giờ tồn tại tài khoản gắn với một email chưa chứng minh được quyền sở
hữu. `createAccount()` giờ chỉ `updateUser` + ghi `users.full_name`, không còn
`signUp()`.

Hệ quả cần biết:

- Bỏ dở giữa chừng để lại một auth user chưa có mật khẩu. Quay lại S05 với cùng
  email sẽ nhận OTP mới và đi tiếp từ chỗ đó — Supabase trả về đúng user cũ.
- Phân biệt "đã đăng ký xong" bằng `users.full_name` có giá trị
  (`hasCompletedSignUp()`). Gõ email đã có tài khoản vào S05 là đăng nhập, S03
  đẩy thẳng về S14 chứ không cho đặt lại mật khẩu.
- **Chưa chạy được trên dashboard hiện tại.** `signInWithOtp()` cần template
  "Confirm signup" *và* "Magic Link" có `{{ .Token }}`, mà cả hai vẫn đang là
  magic link mặc định. Màn S03 sẽ chờ một mã không bao giờ tới cho tới khi phần
  SMTP + template được dựng xong.

### Đăng ký email rồi đăng nhập Google cùng địa chỉ

Supabase tự liên kết hai identity vào cùng một `auth.users` khi email của
provider đã verified — Google luôn verified, và luồng trên đảm bảo email của ta
cũng vậy. Không có code liên kết nào ở client, và cũng không nên có.

Chỗ nguy hiểm duy nhất là liên kết vào một email **chưa** verified: ai đó đăng ký
trước bằng email người khác rồi chờ chủ thật đăng nhập Google là chiếm được tài
khoản. Luồng OTP-trước đóng đúng lỗ đó. Giữ nguyên hai thứ: **Confirm email bật**
trong dashboard, và không bao giờ tạo user bằng `signUp()` mà bỏ qua xác thực.

## Gọi Supabase hay gọi BE server?

Mặc định là **gọi thẳng Supabase**. Client giữ `sb_publishable_...`, đó là định
danh chứ không phải mật khẩu, và RLS mới là lớp bảo vệ. Đừng dựng proxy cho
những thứ client tự làm được.

BE server chỉ ôm những gì client không thể giữ: key của nhà cung cấp, URL webhook
công khai, và việc phải chạy khi app đã đóng.

```
https://node-ts-be-server.onrender.com
```

| Endpoint | Dùng khi |
|---|---|
| `GET /me` | Kiểm tra nhanh cả chuỗi auth có chạy không |
| `POST /ai/chat` | Trợ lý AI (S28) — giữ key Gemini |
| `POST /payments` | Mở một khoản thanh toán cho phiên tư vấn |
| `ALL /payments/webhook/:gateway` | MoMo / VNPay gọi vào, không phải client |
| `POST /withdrawals` | Dược sĩ rút tiền |
| `POST /pharmacist/apply` | Nộp hồ sơ dược sĩ (S54) |
| `POST /pharmacist/applications/:id/review` | Admin duyệt |
| `POST /jobs/reminders` | Cron gọi, không phải client |

Gọi kèm access token của user: `Authorization: Bearer <access_token>`. Repo BE ở
`github.com/drfamilyoi/node-ts-be-server`, `CLAUDE.md` trong đó ghi chi tiết.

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

Viết migration mới thì đánh số tiếp, để `create or replace` / `if not exists`
cho chạy lại được, và ghi câu query kiểm tra ở cuối file.

## Git

Repo này có hai remote, và nhánh `main` của chúng đúng là hai lịch sử không
liên quan nhau. Nhánh `user-app` thì **không**:

- `mobile` → `drfamilyoi-mobile`, nhánh `user-app` — **chỗ làm việc**, nơi PR
  của cả nhóm merge vào
- `origin` → `drfamilyoi-mobile-pharmacist`, nhánh `user-app` — cùng lịch sử,
  nhưng đứng yên từ `8821904`; coi như bản sao cũ

Trước 2026-09-16 file này ghi ngược lại (origin là chỗ làm việc). Kiểm chứng
bằng `git merge-base HEAD mobile/user-app` chứ đừng tin trí nhớ: ra một commit
có thật nghĩa là hai nhánh cùng gốc và merge được.

Nhánh local vẫn đang track `origin/user-app`, nên `git push` trơ sẽ đẩy nhầm
chỗ. Push có ghi rõ remote: `git push mobile user-app`.

`mobile/user-app` đã bị force-push ít nhất một lần (`8bf23c2...d33b4fb`). Fetch
trước khi làm gì, và đừng rebase nhánh chung.

## Cấu trúc

```
lib/prototype/   55 màn tap-through, bám theo danh sách 100 use case
lib/features/    phần đã nối thật (auth, profile)
lib/data/models/ model sinh từ schema
migrations/      SQL, chạy tay trong Supabase
docs/            backend-boundary.md — bảng phân chia từng bảng
```

Màn prototype đặt tên theo số (S07, S28, S54…) và use case (UC-15, UC-43…). Nối
một màn vào dữ liệu thật thì giữ nguyên số đó để còn tra ngược.
