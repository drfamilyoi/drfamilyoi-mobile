# QA · Chế độ dược sĩ sau sprint 2 (25/09/2026)

Đi tay trên máy Android thật. Không có test tự động nào bắt được các đường dưới
đây: nút back hệ thống, ảnh thật, FCM, và dữ liệu Admin sửa tay trong SQL editor.

Phủ: DFOI-24, DFOI-25, DFOI-194, DFOI-208, DFOI-209. Mỗi ca ghi **Đạt / Không
đạt**; không đạt thì kèm ảnh màn hình và bước làm lại được.

## 0 · Chuẩn bị

1. **Build.** Nhánh `feat/merge-pharmacist` trên remote `mobile`, từ commit
   `686f2d5` trở về sau. Chạy `git branch -vv` trước để chắc đang đứng đúng
   nhánh: tên thư mục không nói lên gì.
   ```bash
   git fetch mobile && git checkout feat/merge-pharmacist && git pull
   flutter build apk --debug --dart-define-from-file=env.json
   adb install -r build/app/outputs/flutter-apk/app-debug.apk
   ```
2. **Quyền.** Mở được SQL editor của project Supabase.
3. **Tài khoản Admin.** Cần một tài khoản ADMIN để gọi các hàm duyệt (xem mục
   "Việc của Admin trong lúc dev" trong `CLAUDE.md`):
   ```sql
   update public.users set role = 'ADMIN' where email = '<email của bạn>';
   select id from public.users where email = '<email của bạn>';   -- ghi lại: <admin id>
   ```
4. **Tài khoản dược sĩ D.** Một email thật (nhận được OTP). Đăng ký như người
   dùng thường. Ở màn hồ sơ bấm "Đăng ký làm dược sĩ" và đi hết p03 → p04 → p44
   (ảnh nào cũng được, **tên chủ tài khoản phải trùng tên trên CCHN**). Hồ sơ tự
   được duyệt ngay (trigger dev của 013), app vào p11.
   ```sql
   select id from public.users where email = '<email của D>';        -- <D id>
   ```
5. Ảnh mẫu trong máy: 1 ảnh JPG nhỏ, 1 file PDF, 1 ảnh lớn hơn 5 MB.

Chữ viết tắt: **S02** màn đăng nhập, **S14** trang chủ người dùng, **p11** Ca
trực, **p07** tab "Tôi" bên dược sĩ.

---

## A · Đăng nhập và trạng thái (DFOI-24)

**A1 · Dược sĩ đã duyệt vào thẳng chế độ dược sĩ**
1. Đăng xuất (p07 → "Cài đặt & thông báo" → "Đăng xuất").
2. Ở S02, đăng nhập bằng email + mật khẩu của D.
   → Vào thẳng **p11**, không dừng ở S14.
3. Vuốt tắt app, mở lại.
   → Vẫn **p11**.

**A2 · Hồ sơ đang chờ duyệt (AC2)**
1. Trong SQL editor đưa D về trạng thái chờ:
   ```sql
   update public.pharmacist_applications set status = 'PENDING', reviewed_at = null
    where user_id = '<D id>';
   update public.users set role = 'PATIENT' where id = '<D id>';
   ```
2. Vuốt tắt app, mở lại.
   → Vào **p05 · Chờ thẩm định** (đổi 28/09 theo góp ý A2), không vào p11.
3. Back → S14. Tab hồ sơ → dòng "Hồ sơ dược sĩ đang chờ duyệt".
   → Mở lại **p05**.
4. Bấm back hệ thống.
   → Về app người dùng, không thoát app.
5. Duyệt lại:
   ```sql
   select public.review_pharmacist_application(
     (select id from public.pharmacist_applications where user_id = '<D id>'),
     '<admin id>', true, null);
   ```
   → Trả về `APPROVED`. Mở lại app → **p11**.

**A3 · Bị tạm ngưng (AC3)**
1. ```sql
   update public.pharmacist_profiles
      set suspended = true, suspension_reason = 'Kiểm tra QA #A3'
    where user_id = '<D id>';
   ```
2. Mở lại app.
   → Vào **p49 · Tài khoản dược sĩ đang bị tạm ngưng**. Dòng dưới tiêu đề là
   **"Kiểm tra QA #A3"**, không phải chữ cứng "Từ 20.08.2026 · do khiếu nại #R-118".
3. Bấm "Xem thu nhập".
   → Mở p29.
4. Quay lại p49, bấm "Gửi phản hồi cho Admin".
   → Mở p43.
5. Đặt `suspension_reason = null`, mở lại app.
   → Dòng lý do là **"Admin chưa ghi lý do"**.
6. **Dọn lại:**
   `update public.pharmacist_profiles set suspended = false, suspension_reason = null where user_id = '<D id>';`

**A4 · FCM token (AC4)**
1. Đăng xuất rồi đăng nhập lại bằng D. Nếu máy hỏi quyền thông báo thì cho phép.
2. `select fcm_token from public.users where id = '<D id>';`
   → Khác `null`.

**A5 · Đăng xuất**
1. p07 → "Cài đặt & thông báo" → "Đăng xuất".
   → Về **S02**.
2. Nếu D dùng Google: bấm "Tiếp tục với Google".
   → Hiện **bộ chọn tài khoản**, không tự đăng nhập lại.

**A6 · Nút back hệ thống (DFOI-209)**
1. Từ p11: tab "Tôi" → "Chứng chỉ & giấy phép" (p09). Bấm back.
   → Về p07.
2. Ở màn đầu tiên của chế độ dược sĩ, bấm back.
   → App đóng. Không văng ra app người dùng và không trắng màn.

---

## B · Hồ sơ nghề nghiệp (DFOI-25)

**B1 · Sửa nơi làm việc, số năm kinh nghiệm (AC2)**
1. Tab "Tôi" (p07) → "Chỉnh sửa hồ sơ công khai" (p08).
2. "Nơi làm việc" = `Nhà thuốc QA · Q.1`, "Số năm kinh nghiệm" = `7` → "Lưu thay đổi".
   → Toast "Đã lưu hồ sơ công khai.", về p07. p07 hiện **7 năm** và nơi làm
   việc mới.
3. Vào lại p08, nhập `81` → Lưu.
   → Báo **"Số năm kinh nghiệm phải từ 0 đến 80."**, không lưu.
4. Nhập `abc` → Lưu.
   → Báo cùng câu đó.
5. Kiểm tra DB:
   `select workplace, years_experience from public.pharmacist_profiles where user_id = '<D id>';`
   → Khớp bước 2.

**B2 · Ảnh đại diện (AC3)**
1. p08 → chạm vào ảnh đại diện → chọn ảnh JPG.
   → Toast **"Đã đổi ảnh đại diện."**; ảnh hiện ở p08.
2. Về p07.
   → Cùng ảnh đó.
3. Chạm ảnh → chọn file PDF.
   → Báo **"Ảnh đại diện chỉ nhận JPG, PNG hoặc WEBP."**, ảnh không đổi.
4. Chạm ảnh → chọn ảnh lớn hơn 5 MB.
   → Báo **"Ảnh vượt quá 5 MB."**
5. `select avatar_url from public.users where id = '<D id>';`
   → URL dạng `…/avatars/<D id>/avatar.jpg?v=…`.

**Đã biết, không cần báo:** xoá trống ô "Số năm kinh nghiệm" rồi lưu thì giá
trị cũ vẫn giữ nguyên.

---

## C · Chứng chỉ (DFOI-194)

**C1 · Tải CME có hạn (AC1, AC2, AC3)**
1. p07 → "Chứng chỉ & giấy phép" (p09) → "Tải chứng chỉ mới".
   → Hiện bảng chọn 3 loại: **CME**, **Chứng chỉ hành nghề (gia hạn)**, **Giấy tờ khác**.
2. Chọn CME → bộ chọn ngày "Hiệu lực đến": chọn ngày **khoảng 30 ngày tới** →
   chọn ảnh JPG.
   → Toast "Đã tải lên. Admin sẽ xác minh trước khi hiển thị." Dòng mới có pill
   **"Chờ duyệt"**.
3. Thứ tự danh sách: **CCHN** trước, rồi **CME**, rồi CCCD, rồi Khác. (Sau A2
   có thể có 2 dòng CCHN: lần duyệt lại chép CCHN thêm một lần. Bình thường
   trong dev, không cần báo.)
4. DB:
   ```sql
   select kind, expires_on, verified from public.pharmacist_credentials
    where user_id = '<D id>' order by created_at desc limit 1;
   ```
   → `CME`, đúng ngày đã chọn, `false`.

**C2 · Admin xác minh (AC5)**
1. ```sql
   select public.verify_credential(
     (select id from public.pharmacist_credentials
       where user_id = '<D id>' and not verified order by created_at desc limit 1),
     '<admin id>');
   ```
2. Quay lại p09 (thoát ra vào lại).
   → Dòng đó chuyển sang **"Sắp hết"** (vì còn ≤ 60 ngày), có dòng "Hết hiệu
   lực sau … ngày".
3. Chạy lại đúng câu ở bước 1.
   → Lỗi **`credential not found or already verified`**.

**C3 · Giấy tờ khác, không hạn**
1. "Tải chứng chỉ mới" → "Giấy tờ khác".
   → **Không** hỏi ngày, đi thẳng tới chọn tệp.
2. Chọn CME, ở bộ chọn ngày bấm **Huỷ**.
   → Vẫn tải lên được, không có hạn.

**C4 · Tệp sai (AC4)**
1. Tải một ảnh lớn hơn 5 MB.
   → Báo "… vượt quá 5 MB.", không có dòng mới.

---

## D · Đổi tài khoản nhận tiền (DFOI-208)

**D1 · Tên không khớp CCHN (AC2)**
1. p07 → "Thông tin nhận thanh toán" (p32).
2. Nhập ngân hàng, số tài khoản, **tên chủ tài khoản khác tên trên CCHN**,
   chọn ảnh QR.
   → Ô tên báo **"Không trùng tên trên chứng chỉ hành nghề."**, nút "Gửi Admin
   xác minh" không bấm được.

**D2 · Gửi đề nghị (AC1)**
1. Sửa tên cho khớp (không dấu cũng được, ví dụ `TRAN MINH KHOA`), thấy dấu
   tích xanh ở ô tên → tích ô xác nhận → "Gửi Admin xác minh".
   → Hiện khối **"Đang chờ Admin xác minh"**. Khối "Đang dùng để trả tiền" giữ
   tài khoản cũ. Form gửi mới biến mất.

**D3 · Admin từ chối (AC4)**
1. ```sql
   select public.review_payout_change(
     (select id from public.payout_accounts
       where user_id = '<D id>' and status = 'PENDING'),
     '<admin id>', false, 'QR mờ, chụp lại giúp');
   ```
   → `REJECTED`.
2. Mở lại p32.
   → Khung đỏ: **"Đề nghị đổi sang <ngân hàng> ••••xxxx bị từ chối: QR mờ, chụp
   lại giúp. Tài khoản đang dùng giữ nguyên…"**. Khối "Đang dùng để trả tiền"
   vẫn là tài khoản cũ. Form gửi mới hiện lại.
3. Từ chối không kèm lý do:
   `select public.review_payout_change('<id bất kỳ đang PENDING>', '<admin id>', false, null);`
   → Lỗi **`reason required`**.

**D4 · Admin duyệt (AC3)**
1. Ở p32 gửi lại một đề nghị mới.
   → Khung đỏ biến mất, hiện "Đang chờ Admin xác minh".
2. ```sql
   select public.review_payout_change(
     (select id from public.payout_accounts
       where user_id = '<D id>' and status = 'PENDING'),
     '<admin id>', true, null);
   ```
   → `VERIFIED`.
3. Mở lại p32.
   → "Đang dùng để trả tiền" là **tài khoản mới**; không còn khối chờ, không
   còn khung đỏ.
4. Gọi lại đúng câu ở bước 2.
   → Lỗi **`payout change not found`** (không còn bản PENDING nào).

---

## E · Quyền của hàm Admin

1. Gọi `select public.verify_credential('<id bất kỳ>', '<D id>');`, tức
   `p_admin` là một dược sĩ, không phải Admin.
   → Lỗi **`not an admin`**.
2. Đăng nhập app bằng D và thử gọi RPC từ client (nếu biết cách, ví dụ bằng
   curl với access token của D tới `/rest/v1/rpc/verify_credential`).
   → Bị từ chối (`permission denied for function`). Chỉ `service_role` gọi được.

---

## Kết quả

| Ca | Đạt / Không đạt | Ghi chú |
|---|---|---|
| A1 | | |
| A2 | | |
| A3 | | |
| A4 | | |
| A5 | | |
| A6 | | |
| B1 | | |
| B2 | | |
| C1 | | |
| C2 | | |
| C3 | | |
| C4 | | |
| D1 | | |
| D2 | | |
| D3 | | |
| D4 | | |
| E | | |
