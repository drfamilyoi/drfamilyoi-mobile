# QA · nhánh `feat/payout-vietqr` (26/09/2026)

019 và 020 đã chạy 27/09/2026 — không cần làm gì trước khi test.

Cần: một ảnh chụp màn hình "QR nhận tiền của tôi" từ app ngân hàng bất kỳ
(lưu vào thư viện ảnh), một ảnh QR không phải ngân hàng (QR link web), một ảnh
> 5 MB.

## B2, C4 · AC4 đổi (27/09): ảnh luôn được nén, không còn lỗi kích thước

Nhóm quyết: mọi ảnh (máy ảnh lẫn thư viện) được nén về JPEG ≤ 2200px trước khi
tải. Người dùng không gặp lỗi "vượt quá 5 MB" với ảnh; 5 MB chỉ còn là trần
phía máy chủ. **Ảnh > 5 MB được nhận là đúng, không phải lỗi.**

**B2** · p08 → đổi ảnh đại diện → Thư viện → ảnh > 5 MB.
→ Đổi ảnh được. Ảnh trong bucket `avatars` < 5 MB.

**C4** · p09 → tải chứng chỉ → Thư viện → ảnh > 5 MB.
→ Tải được, có dòng mới "Chờ duyệt".

**H1 · Ảnh HEIC** (máy nào lưu ảnh dạng HEIC/HEIF — Samsung, Pixel có tuỳ
chọn này). Tải một ảnh HEIC ở p04, p08, p09.
→ Tải được, không báo "định dạng không được hỗ trợ". Tệp trên Storage có đuôi
`.jpg`.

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

**A2 · Hồ sơ chờ duyệt mở app là vào màn chờ** (góp ý A2 của lần trước) ·
Đưa D về chờ duyệt bằng SQL ở bước 1 của A2 (`docs/qa/2026-09-25-sprint2-pharmacist.md`),
rồi vuốt tắt app, mở lại.
→ Vào **p05 · Hồ sơ đang được thẩm định**, không phải S14. Màn nói rõ: vẫn
là User, tính năng dược sĩ mở khi được duyệt, xem lại ở đâu.
→ Bấm **"Dùng DrFamilyOi trong lúc chờ"** (hoặc back hệ thống) → về S14,
không thoát app. Mở lại app → lại p05.
→ Duyệt bằng bước 5 của A2 cũ, mở lại app → **p11**.
Bị từ chối (`status = 'REJECTED'`) thì mở app vẫn vào S14 như cũ.

## Kết quả

| Ca | Đạt / Không đạt | Ghi chú |
|---|---|---|
| B2 | | |
| C4 | | |
| H1 | | |
| V1 | | |
| V2 | | |
| V3 | | |
| V4 | | |
| V5 | | |
| V6 | | |
| V7 | | |
| Y1 | | |
| S1 | | |
| A2 | | |
