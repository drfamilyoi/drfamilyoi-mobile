# QA · nhánh `feat/payout-vietqr` (26/09/2026)

Trước khi test: chạy **019** và **020** trong SQL editor. Thiếu 019 thì p44/p32
gửi lỗi; thiếu 020 thì ca S1 không đúng.

Cần: một ảnh chụp màn hình "QR nhận tiền của tôi" từ app ngân hàng bất kỳ
(lưu vào thư viện ảnh), một ảnh QR không phải ngân hàng (QR link web), một ảnh
> 5 MB.

## Làm lại hai ca hỏng của DFOI-215

**B2** · p08 → đổi ảnh đại diện → Thư viện → ảnh > 5 MB.
→ Báo **"Ảnh vượt quá 5 MB."**, ảnh không đổi.

**C4** · p09 → tải chứng chỉ → Thư viện → ảnh > 5 MB.
→ Báo **"… vượt quá 5 MB."**, không có dòng mới.

(Chụp bằng máy ảnh thì ảnh vẫn được nén rồi mới tải — đúng ý, không phải lỗi.)

## V · Thông tin nhận tiền (p44 khi đăng ký, p32 khi đổi)

**V1 · Đọc từ ảnh VietQR** · Bấm "Đọc từ ảnh mã VietQR" → chọn ảnh QR ngân hàng.
→ Báo "Đã đọc: <ngân hàng> <số tài khoản>". Ô Ngân hàng và Số tài khoản tự
điền, đúng với app ngân hàng.

**V2 · Ảnh không phải VietQR** · Chọn ảnh QR link web, rồi một ảnh không có QR.
→ Cả hai: "Ảnh này không có mã VietQR chuyển khoản. Nhập tay bên dưới."

**V3 · Nhập tay** · Chạm ô Ngân hàng → gõ `vietcom` (hoặc `ngoai thuong`).
→ Danh sách lọc còn Vietcombank. Chọn, gõ số tài khoản.

**V4 · QR dựng lại** · Khi đủ ngân hàng + số tài khoản + tên, hiện một mã QR.
Quét nó bằng app ngân hàng (máy khác).
→ App ngân hàng hiện **đúng tên chủ tài khoản** và đúng số tài khoản.

**V5 · Số tài khoản sai dạng** · Gõ `12`.
→ Ô báo "Chỉ gồm chữ và số, 4–19 ký tự.", nút gửi không bấm được.

**V6 · Nộp hồ sơ (p44)** · Đi hết wizard, gửi. Rồi SQL:
```sql
select bank_bin, bank_name, account_number, payment_qr_path
  from public.payout_accounts order by created_at desc limit 1;
```
→ `bank_bin` 6 số, `payment_qr_path` **null**. Mở p32: khối "Đang dùng để trả
tiền" có QR nhỏ bên phải.

**V7 · Đề nghị đổi (p32)** · Như D1–D4 của lần trước, nhưng không cần ảnh QR nữa.
→ Giống lần trước.

## Sửa khác

**Y1 · Xoá số năm kinh nghiệm (p08)** · Xoá trống ô, lưu, mở lại p07/p08.
→ Không còn hiện số năm cũ.

**S1 · Lý do tạm ngưng** · Đặt một dược sĩ tạm ngưng:
```sql
update public.pharmacist_profiles
   set suspended = true, suspension_reason = 'Thử QA'
 where user_id = '<id>';
```
Đăng nhập bằng dược sĩ đó.
→ p49 hiện "Thử QA" (như DFOI-24 AC3). Người khác không đọc được cột này:
xem kiểm tra 2 ở cuối `migrations/020_hide_suspension_reason.sql`.

## Kết quả

| Ca | Đạt / Không đạt | Ghi chú |
|---|---|---|
| B2 | | |
| C4 | | |
| V1 | | |
| V2 | | |
| V3 | | |
| V4 | | |
| V5 | | |
| V6 | | |
| V7 | | |
| Y1 | | |
| S1 | | |
