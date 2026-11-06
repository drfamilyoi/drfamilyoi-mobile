# OTP qua Zalo ZNS — việc ngoài code

> **Bỏ dùng từ 06/11/2026.** ZNS chỉ mở cho OA doanh nghiệp đã xác thực, và tạo
> template cần ví ZCA có tiền; không có chế độ development cho OA cá nhân.
> Capstone dùng số thử của Supabase: `scripts/phone/set-test-numbers.sh` và mục
> "OTP số điện thoại" trong `CLAUDE.md`. Giữ file này làm tham khảo nếu sau này
> có pháp nhân.

Code đã có: `supabase/functions/send-sms-zns/` (Send SMS Hook của Supabase Auth
→ ZNS) và `migrations/021_zalo_oa_tokens.sql`. Supabase Auth vẫn sinh mã, đếm
hết hạn, giới hạn gửi lại; hook chỉ thay kênh gửi từ SMS sang Zalo.

Chưa có: màn đăng nhập bằng số điện thoại. Xem mục "Sau khi chạy được" ở cuối.

## 1. Zalo Official Account (vài ngày — làm trước)

1. Tạo OA tại <https://oa.zalo.me>. ZNS chỉ mở cho **OA đã xác thực** (OA doanh
   nghiệp, cần giấy phép kinh doanh). Không có pháp nhân thì dừng ở chế độ
   development (bước 5) — đủ cho demo capstone, chỉ gửi được tới số của quản
   trị viên OA.
2. Tạo app tại <https://developers.zalo.me>, liên kết với OA. Ghi lại **App ID**
   và **Secret Key** (Thiết lập → Thông tin ứng dụng).
3. Trong app: bật sản phẩm **Official Account API** và **ZNS**, cấp quyền gửi ZNS.

## 2. Template OTP (Zalo duyệt 1–2 ngày làm việc)

Trên ZCA (<https://account.zalo.cloud>) → ZNS → Tạo template:

- Loại **OTP** (xác thực), nội dung kiểu:
  `Mã xác thực DrFamilyOi của bạn là <otp>. Mã có hiệu lực 5 phút, không chia sẻ cho người khác.`
- Tham số `<otp>`: kiểu **OTP**, độ dài 6. Đặt tên khác `otp` thì set
  `ZNS_OTP_PARAM` ở bước 3.
- Duyệt xong ghi lại **Template ID**.
- ZNS tính phí mỗi tin (nạp tiền vào ZCA). Chế độ development thì miễn phí.

## 3. Secret cho Edge Function

Cần [Supabase CLI](https://supabase.com/docs/guides/cli) (`npm i -g supabase`),
`supabase login`, `supabase link --project-ref <ref>`.

```sh
supabase secrets set \
  ZALO_APP_ID=<app id> \
  ZALO_APP_SECRET=<secret key> \
  ZNS_OTP_TEMPLATE_ID=<template id> \
  ZNS_MODE=development
supabase functions deploy send-sms-zns --no-verify-jwt
```

`--no-verify-jwt` là cố ý: Auth gọi hook bằng chữ ký webhook, không phải JWT —
hàm tự kiểm chữ ký. `SEND_SMS_HOOK_SECRET` set ở bước 6, sau khi dashboard sinh
ra nó. Bỏ `ZNS_MODE` khi OA đã xác thực và muốn gửi cho mọi người.

## 4. Token OA đầu tiên

Refresh token OA chỉ cấp bằng tay một lần; sau đó hàm tự làm mới.

1. Chạy `migrations/021_zalo_oa_tokens.sql` trong SQL editor.
2. Lấy refresh token: <https://developers.zalo.me/tools/explorer> → chọn app →
   loại **OA Access Token** → Lấy access token → copy **Refresh Token**.
3. SQL editor:

```sql
insert into public.zalo_oa_tokens (id, refresh_token, expires_at)
values (1, '<refresh token>', now())
on conflict (id) do update
  set refresh_token = excluded.refresh_token, expires_at = now();
```

`expires_at = now()` ép lần gửi đầu tiên làm mới ngay, và từ đó tự quay vòng.

**Nếu log báo `làm mới token Zalo hỏng`**: refresh token đã dùng rồi hoặc quá 3
tháng không ai gửi OTP. Lặp lại bước 4.2–4.3.

## 5. Chế độ development

Khi `ZNS_MODE=development`, ZNS chỉ gửi tới số điện thoại của **quản trị viên
OA** (đã liên kết Zalo), không tính phí. Thêm số của cả nhóm làm quản trị viên
OA để cùng thử được.

## 6. Bật phone auth + hook

Dashboard Supabase:

1. **Authentication → Sign In / Providers → Phone**: bật. Không cần chọn nhà
   cung cấp SMS nào khi đã có hook; SMS OTP length giữ **6** (template khoá 6).
2. **Authentication → Hooks → Send SMS hook**: bật, loại **HTTPS**, URL
   `https://<ref>.supabase.co/functions/v1/send-sms-zns`. Bấm
   **Generate secret**, copy (dạng `v1,whsec_…`), rồi:

```sh
supabase secrets set SEND_SMS_HOOK_SECRET='v1,whsec_...'
```

## 7. Thử

```sh
curl -X POST 'https://<ref>.supabase.co/auth/v1/otp' \
  -H 'apikey: <sb_publishable_...>' -H 'Content-Type: application/json' \
  -d '{"phone": "+849xxxxxxxx"}'
```

Số là số của quản trị viên OA (bước 5). Zalo nhận được mã là xong. Không
nhận: **Edge Functions → send-sms-zns → Logs** in nguyên lỗi ZNS (mã lỗi âm là
của Zalo, tra ở trang lỗi ZNS).

## Sau khi chạy được — phần app, chưa làm

- **Đăng nhập bằng SĐT** ở S02: `signInWithOtp(phone: normalizePhone(...))` rồi
  `verifyOTP(type: OtpType.sms)`. `normalizePhone()` có sẵn ở
  `features/auth/auth_service.dart`.
- Đăng nhập bằng SĐT chỉ vào được tài khoản **đã gắn** số đó. Gắn số cho tài
  khoản email có sẵn: `updateUser(UserAttributes(phone: ...))` rồi
  `verifyOTP(type: OtpType.phoneChange)` — đúng chỗ `TODO(OTP)` ở
  `personal_profile_views.dart` đang chờ.
- `users.phone` là UNIQUE, còn `auth.users.phone` là bản Supabase xác thực. Khi
  gắn số thì ghi cả hai, hoặc thêm trigger chép `auth.users.phone` sang.
