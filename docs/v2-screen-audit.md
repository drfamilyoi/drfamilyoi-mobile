# Kiểm kê màn hình cho thiết kế v2 "Vỉ thuốc"

Ngày 26/10/2026. Đối chiếu ba nguồn:

- **Module trong report**: 8 epic của Jira DFOI (Report 3 SRS chia chức năng theo
  đúng 8 nhóm này), 97 story/task con.
- **Code**: `kRoutes` của `lib/prototype/app.dart` (app người dùng) và
  `lib/pharmacist/app.dart` (chế độ dược sĩ), cộng các màn không có route
  (sheet, màn push trực tiếp).
- **Mockup v2**: 10 ảnh đã có, gồm 8 màn: S14 (bình thường, lỗi, trống), sheet
  Trợ lý, Gia đình (S11 + S16), Thuốc (S18), Thêm thuốc (S19), Xung đột (S23),
  Dược sĩ (S31, trạng thái khoá), Tôi (s07).

Cột **Mockup**: ✅ đã có ảnh, ◐ chỉ có một trạng thái, — chưa có.

---

## 0. Danh sách vẽ thêm

Mọi màn và trạng thái chưa có trong 10 ảnh mockup, gom theo luồng người dùng đi
qua, để vẽ tiếp prototype. Đánh dấu `[x]` khi vẽ xong. Mỗi gạch đầu dòng con là
một trạng thái nên có ảnh riêng. **Ưu tiên**: 1 = vẽ trước (chặn các màn khác
hoặc dùng hằng ngày), 2 = luồng chính còn lại, 3 = ít dùng.

Tổng: **55 màn** ở app người dùng (mục A–G), **6 ảnh cần sửa**, phần chung (H) và
**34 màn** chế độ dược sĩ (mục I, giai đoạn 2).

### Sửa 6 ảnh đã có

- [ ] **S31 Dược sĩ** — vẽ lại toàn bộ: bỏ khoá Gold, danh sách dược sĩ kèm phí và
  bậc (mục 5). Ưu tiên 1.
- [ ] **Tôi** — "Gói Basic" → "Gói Miễn phí"; bỏ banner Gold; thêm dòng *Nhật ký
  uống thuốc*, *Lịch hẹn & tư vấn của tôi*, *Lịch sử tư vấn*.
- [ ] **Gia đình** — thẻ đóng băng nói theo gói Gia đình, không "Basic"; thêm lối
  vào *Quản lý nhóm* và chỗ chọn nhóm (tới 3 nhóm).
- [ ] **Thuốc (S18)** — thêm lối vào: *Kiểm tra tương tác*, *Tra cứu dược thư*,
  *AI giải thích đơn*; trạng thái *Đã ngừng*, *trống*, *lỗi tải*.
- [ ] **Xung đột (S23)** — bỏ chữ "minh hoạ"; thêm biến thể ở mục C.
- [ ] **Sheet Trợ lý** — thêm nút *Lịch sử* và *Cuộc mới* ở đầu sheet.

### A. Đăng nhập & đăng ký

- [ ] **S01 Khởi động** — logo trên nền bạc. Ưu tiên 2.
- [ ] **S48 Giới thiệu app** — 2–3 trang cho khách chưa đăng ký. Ưu tiên 2.
- [ ] **S02 Đăng nhập** — ưu tiên 1
  - mặc định (email + mật khẩu, nút Google, "Đăng ký làm dược sĩ")
  - sai mật khẩu
- [ ] **S05 Đăng ký · email** (bước 1/5) — có thanh tiến độ 5 bước
  - lỗi "email này đã có tài khoản, đăng nhập"
- [ ] **S03 Nhập mã** — 6 ô
  - đang chờ mã, nút gửi lại sau 60 s
  - mã sai / hết hạn
- [ ] **S45 Mật khẩu** (bước 3/5) — vẽ hai biến thể: *tạo mới* và *đổi mật khẩu*
  (có ô mật khẩu hiện tại, lối "Đổi bằng mã email")
- [ ] **S46 Thông tin cá nhân** (bước 4/5)
- [ ] **S47 Điều khoản** (bước 5/5)
- [ ] **S04 Quên mật khẩu**
- [ ] **S06 Cấp quyền** — thông báo, báo thức chính xác, camera, micro; giải thích
  vì sao cần từng quyền

### B. Hôm nay & thuốc

- [ ] **S15 Đã ghi nhận** (sheet sau khi bấm "Đã uống") — ưu tiên 1
  - một liều
  - cả nhóm cùng giờ
  - đang offline: "sẽ tự đồng bộ"
  - nút *Ghi nhầm? Hoàn tác* và *Bỏ qua liều này*
- [ ] **S25 Báo thức** — ưu tiên 1
  - màn khi app đang mở
  - màn khoá máy (native), nhiều thuốc cùng giờ dạng gạch đầu dòng
- [ ] **S19 Sửa thuốc** — biến thể *sửa* của ảnh "Thêm thuốc": nút *Ngừng thuốc* /
  *Xoá*; thêm các trường còn thiếu (mục 3.3): ngày bắt đầu + số ngày / dài hạn,
  tồn kho, nhắc trước, chuông, đơn vị liều ±. Ưu tiên 1.
- [ ] **Chụp đơn thuốc** — khung camera, chọn ảnh có sẵn
- [ ] **S21 AI đang đọc đơn**
- [ ] **S22 Xác nhận kết quả** — danh sách thuốc đọc được, ô nghi ngờ được tô,
  chip *Giải thích đơn này*
- [ ] **S26 Sắp hết thuốc** — hoặc gộp vào chip "Sắp hết" của S18 (chọn một)
- [ ] **S49 Nhật ký uống thuốc** — theo ngày, đúng giờ / trễ / bỏ lỡ / bỏ qua
- [ ] **S43 Đồng bộ offline**
  - dải "Đang offline" trên Hôm nay
  - màn hàng chờ: số thay đổi chưa gửi, *Thử đồng bộ ngay*
- [ ] **Mẹo hôm nay** (chi tiết) — ảnh, nội dung, câu "không thay tư vấn y tế"
- [ ] **s40 Chỉ số sức khoẻ**
  - biểu đồ huyết áp / đường huyết, khoảng tham chiếu
  - sheet *Thêm bản ghi* (nhịp tim, đã uống thuốc chưa, insulin)

### C. An toàn thuốc & trợ lý AI

- [ ] **Sheet Trợ lý — các trạng thái còn thiếu** — ưu tiên 1
  - trống: 3–4 câu hỏi gợi ý
  - đang nghe giọng nói (sóng âm, nút dừng)
  - đang soạn câu trả lời
  - lỗi / "máy chủ đang khởi động, thử lại sau 30 giây"
  - hết lượt hôm nay (DFOI-318, chờ chốt hạn mức)
- [ ] **S50 Lịch sử trò chuyện** — danh sách cuộc, xoá cuộc
- [ ] **S30 AI soạn lịch** — xem lịch AI đề xuất trước khi điền vào S19
- [ ] **S27 AI giải thích đơn** — từng thuốc: dùng để làm gì, cách uống, lưu ý
- [ ] **S24 Tương tác đa thuốc** — tóm tắt theo mức (HIGH / CAUTION / thực phẩm),
  chi tiết từng cặp, "Không thấy tương tác" ≠ "An toàn"
- [ ] **S23 Xung đột — biến thể**
  - chỉ có lưu ý thực phẩm (đã lưu, chỉ đọc)
  - "chưa kiểm được": thuốc không tra được / hồ sơ dị ứng quá ngắn / máy chủ bận
- [ ] **S36 Tra cứu dược thư** — ô tìm, kết quả, không thấy
- [ ] **S37 Chi tiết thuốc** — biệt dược, hoạt chất, chuyên luận, chip *Hỏi trợ lý*

### D. Gia đình & hồ sơ

- [ ] **S13 Tuân thủ một thành viên** — tỉ lệ, xu hướng 7/30 ngày, đúng giờ / trễ /
  bỏ lỡ. Ưu tiên 1.
- [ ] **S12 Mời thành viên** — email, link, QR; lời mời đang chờ, thu hồi
- [ ] **S99 Tham gia nhóm** — nhập mã, chấp nhận / từ chối lời mời
- [ ] **S52 Quản lý nhóm**
  - đổi tên nhóm, phút cảnh báo bỏ liều (15/30/60/90/tự nhập)
  - rời nhóm, giải tán nhóm (hộp thoại xác nhận)
  - tạo nhóm mới khi còn suất
- [ ] **s09 Hồ sơ sức khoẻ** — nhóm máu, dị ứng, bệnh nền
- [ ] **S10 Thêm dị ứng / bệnh nền**
- [ ] **s08 Sửa hồ sơ** — ảnh đại diện, tên, SĐT, địa chỉ
- [ ] **Xuất báo cáo PDF** — chọn khoảng thời gian, xem trước, chia sẻ bằng QR

### E. Tư vấn dược sĩ (trả trước từng phiên, mục 5)

- [ ] **S31 Dược sĩ** (vẽ lại) — ưu tiên 1
  - danh sách: phí, bậc, sao, trong ca / ngoài ca
  - lọc "Đang trong ca" không còn ai
- [ ] **Hồ sơ dược sĩ** (sheet) — giới thiệu, kinh nghiệm đã xác minh, đánh giá, phí
- [ ] **Sheet thanh toán phiên** — ưu tiên 1
  - tư vấn ngay: chủ đề, ghi chú, phí "30.000₫ × 2 = 60.000₫", chọn cổng
  - đặt lịch: thêm chọn khung giờ
- [ ] **Chờ cổng xác nhận**
  - đang chờ
  - thất bại: "Chưa trừ tiền, chưa gửi yêu cầu"
- [ ] **Chờ dược sĩ nhận** — ưu tiên 1
  - đang chờ (đếm 15 phút), nút huỷ
  - bị từ chối / hết hạn → *Đang hoàn tiền* → *Đã hoàn tiền*
- [ ] **Chat tư vấn**
  - đang diễn ra (nút gọi thoại / video, kết thúc phiên)
  - đã kết thúc, chỉ đọc
- [ ] **Cuộc gọi**
  - đang gọi đi
  - cuộc gọi đến (Nghe / Từ chối)
  - đang nói: thoại, video (tắt mic, camera, loa ngoài)
- [ ] **S35 Đánh giá** — 1–5 sao, nhận xét, *Xem biên nhận*
- [ ] **S55 Đặt lịch** — chọn ngày trong 7 ngày tới, khung giờ trống
- [ ] **S51 Tư vấn của tôi** — sắp tới / đang diễn ra; nút *Vào phiên* (mở trước 5 phút)
- [ ] **S56 Lịch sử tư vấn** — thẻ kiểu Grab, giá in đậm, giá gạch khi hoàn; tổng tháng
- [ ] **S57 Biên nhận** — bảng phí, thanh toán, hoàn tiền, nút *Xem hoá đơn PDF*
- [ ] **S42 Khiếu nại**
  - gửi: chọn phiên, loại, nội dung
  - theo dõi: mã `KN…`, trạng thái, trả lời của Admin, *Hoàn tiền theo khiếu nại*

### F. Gói & tài khoản

- [ ] **S38 Gói Gia đình** — một thẻ gói (chờ chốt câu hỏi 5.5), chọn cổng, chờ
  thanh toán, QR VietQR
- [ ] **S39 Gói của tôi** — hạn dùng, *Huỷ gói* với màn xem trước ảnh hưởng
  (nhóm đóng băng, thành viên tạm khoá)
- [ ] **S44 Cài đặt** — thông báo, cỡ chữ, quyền ứng dụng, đồng bộ, khiếu nại,
  điều khoản
- [ ] **S53 Tài khoản & bảo mật** — đổi mật khẩu, gỡ Google, xuất dữ liệu, xoá tài
  khoản (hộp thoại xác nhận nhiều bước)

### G. Thông báo đẩy

Một ảnh gom các mẫu thông báo trên màn khoá:

- [ ] nhắc uống thuốc (nhiều thuốc cùng giờ)
- [ ] người nhà bỏ liều
- [ ] lời mời vào nhóm gia đình
- [ ] dược sĩ nhận / từ chối, đã hoàn tiền, có hoá đơn
- [ ] cuộc gọi đến, tin nhắn tư vấn mới
- [ ] gói hết hạn / đã huỷ

### H. Thành phần dùng chung

- [ ] toast xác nhận ("Đã lưu thuốc"), toast lỗi
- [ ] hộp thoại xác nhận việc khó hoàn tác (xoá thuốc, rời nhóm, huỷ gói)
- [ ] dải mất mạng
- [ ] khung chờ tải (skeleton) cho danh sách
- [ ] ô nhập: bình thường, đang gõ, lỗi kèm câu hướng dẫn

### I. Chế độ dược sĩ (giai đoạn 2)

- [ ] **Đăng ký dược sĩ**: p50 email, p51 thông tin, p03 hồ sơ nghề nghiệp, p04 tải
  chứng chỉ, p44 tài khoản nhận tiền, p05 chờ duyệt, p06 đã duyệt
- [ ] **p11 Ca trực** — trong ca / ngoài ca, thống kê nhanh
- [ ] **p15 Yêu cầu tư vấn** — danh sách chờ; **p16** lý do từ chối
- [ ] **p17 Phiên đang dở**
- [ ] **p19 Phòng tư vấn** (chat) + **p20/p21** hồ sơ bệnh nhân + **p24** ghi chú riêng
- [ ] **p22 Cuộc gọi** (dùng chung thiết kế với người dùng)
- [ ] **p27 Đánh giá của tôi**
- [ ] **p29 Thu nhập** (DFOI-309: tháng này, chuyển ngày 5, 30% hoa hồng) ·
  **p30** lịch sử chi trả · **p31** thu nhập theo phiên · **p32** tài khoản nhận tiền
- [ ] **p34 Lịch sử tư vấn** (DFOI-310, phía dược sĩ)
- [ ] **p46 Lịch hẹn** (chờ duyệt / đã xác nhận / đã đóng) · **p47** duyệt yêu cầu ·
  **p48** lịch đã xác nhận
- [ ] **p07 Hồ sơ** · **p08** hồ sơ công khai (phí, bậc) · **p09** chứng chỉ · **p10**
  lịch rảnh
- [ ] **p36 Cài đặt** · **p40** đổi mật khẩu · **p42** dữ liệu & tài khoản · **p43** khiếu nại
- [ ] **p49 Tài khoản tạm ngưng**

---

## 1. App người dùng — theo module

### 1. Authentication & Onboarding (DFOI-10)

| Màn | Code | Jira | Mockup | Việc cho v2 |
|---|---|---|---|---|
| S01 Khởi động | `auth_screens.dart` | DFOI-34 | — | Logo mới trên nền `foil`, bỏ wordmark Broadsheet |
| S48 Giới thiệu app | `screens_auth.dart` | DFOI-34 | — | Màn guest đầu tiên, nên dùng lại hình vỉ thuốc |
| S02 Đăng nhập | `auth_screens.dart` | DFOI-34, 24 | — | Cửa đăng nhập duy nhất cho cả dược sĩ |
| S05 Đăng ký · email (1/5) | `auth_screens.dart` | DFOI-34 | — | Cần chỉ báo 5 bước dùng chung cho S05→S03→S45→S46→S47 |
| S03 Mã OTP | `auth_screens.dart` | DFOI-34, 172 | — | Giữ 6 ô (Pinput khoá cứng) |
| S45 Mật khẩu | `auth_screens.dart` | DFOI-34, 172, 190 | — | Bốn chế độ: tạo, `reset`, `change`, `change-otp` |
| S46 Thông tin cá nhân | `auth_screens.dart` | DFOI-34 | — | |
| S47 Điều khoản | `auth_screens.dart` | DFOI-34 | — | |
| S04 Quên mật khẩu | `auth_screens.dart` | DFOI-172 | — | |
| S06 Cấp quyền | `screens_auth.dart` | — | — | Không có story riêng; mở từ onboarding và Cài đặt |
| s07 Tôi | `PersonalProfileView` | DFOI-36 | ✅ | Xem mục 3.1: mockup bỏ mất 3 lối vào |
| s08 Sửa hồ sơ | `PersonalProfileEditView` | DFOI-36 | — | Ảnh đại diện + 6 cột được ghi |
| S53 Tài khoản & bảo mật | `screens_extra.dart` | DFOI-190, 191, 173 | — | Đổi mật khẩu, gỡ Google, xuất/xoá dữ liệu |

### 2. Family & Health Profile (DFOI-161)

| Màn | Code | Jira | Mockup | Việc cho v2 |
|---|---|---|---|---|
| s11 Gia đình | `S11` | DFOI-38, 204, 205 | ✅ | Gộp với S16 như mockup |
| S16 Hôm nay của cả nhà | `S16` | DFOI-311, 44 | ✅ (gộp) | Push bỏ liều đang mở **S16**; gộp vào tab thì push phải mở tab Gia đình |
| S13 Tuân thủ thành viên | `S13` | DFOI-311 | — | Đích khi chạm thành viên |
| S12 Mời thành viên | `S12` | DFOI-204 | — | Nút `+` của mockup dẫn tới đây |
| S99 Nhập mã mời | `S99` | DFOI-205 | — | |
| S52 Quản lý nhóm | `S52` | DFOI-38, 206, 207, 311 | — | Tạo/rời/giải tán, phút cảnh báo bỏ liều. Mockup **không có lối vào** và không có chỗ chọn nhóm (073: tới 3 nhóm) |
| s09 Hồ sơ sức khoẻ | `HealthProfileView` | DFOI-37 | — | |
| S10 Thêm bản ghi | `S10` | DFOI-37 | — | |
| Xuất báo cáo PDF | `HealthReportExportScreen` | DFOI-59 | — | Dòng "Báo cáo PDF" ở Tôi phải mở màn này, **không phải S41** |

### 3. Medication Management (DFOI-162)

| Màn | Code | Jira | Mockup | Việc cho v2 |
|---|---|---|---|---|
| S14 Hôm nay | `S14` + `prototype_v2/today.dart` | DFOI-39, 319 | ✅ | Đã dựng. Còn theo mockup: đưa cữ tới lên đầu (DFOI-319), ảnh đại diện, dòng "Đã uống 2 liều sáng", bỏ thẻ xung đột giả |
| S15 Ghi nhận đã uống | `showS15` (sheet) | DFOI-39 | — | Hoàn tác, bỏ qua liều |
| S18 Thuốc | `S18` | DFOI-40, 320 | ✅ | Mockup bỏ mất 6 lối vào — xem 3.2 |
| S19 Thêm / sửa thuốc | `S19` | DFOI-40, 279, 280, 281 | ◐ | Mockup chỉ có "Thêm"; thiếu chế độ **sửa/ngừng** (S18 mở S19 kèm thuốc) và thiếu trường — xem 3.3 |
| Chụp đơn (camera) | trong S18 | DFOI-41 | — | |
| S21 AI đang xử lý | `S21` | DFOI-41 | — | |
| S22 Xác nhận OCR | `S22` | DFOI-41 | — | |
| S25 Báo thức | `S25` + `AlarmRingActivity.java` | DFOI-43, 312 | — | Hai nơi vẽ: màn Flutter và layout native khi app đã tắt |
| S26 Nhắc mua thêm | `S26` | DFOI-61 | — | Chip "Sắp hết" ở S18 có thể thay được |
| S49 Nhật ký uống thuốc | `S49` | DFOI-39 | — | Mất lối vào (S18, Tôi) |
| S43 Đồng bộ offline | `S43` | DFOI-53 | — | **Đang là dữ liệu giả** ("Samsung A54") |

### 4. AI Drug Safety & Health Assistant (DFOI-163)

| Màn | Code | Jira | Mockup | Việc cho v2 |
|---|---|---|---|---|
| Sheet Trợ lý | `S28` trong `showAssistant` | DFOI-45, 46, 223 | ◐ | Thiếu nhiều trạng thái — xem 3.4 |
| S50 Lịch sử trò chuyện | `S50` | DFOI-222 | — | Chỉ mở được từ đầu S28 |
| S29 Nói với trợ lý | `S29` | DFOI-45 | — | Có route nhưng **không chỗ nào mở**; giọng nói đang nằm trong S28 |
| S30 AI tạo lịch | `S30` | DFOI-46 | — | Thẻ "Xem lịch" của mockup dẫn tới đây |
| S27 AI giải thích đơn | `S27` | DFOI-57 | — | Mất lối vào ở S18 |
| S23 Xung đột | `S23` | DFOI-42 | ✅ | Bỏ chữ "minh hoạ"; hiện `unverified`, `uncheckedProfile`, nguồn tờ HDSD |
| S24 Tương tác đa thuốc | `S24` | DFOI-60, 287 | — | Mất lối vào ở S18 |
| Mẹo hôm nay (chi tiết) | `DailyTipDetailScreen` | DFOI-58 | — | |
| s40 Chỉ số sức khoẻ | `VitalsTrackingView` | DFOI-62 | — | Jira xếp vào module 4, code để ở Tôi/Hôm nay |

### 5. Consultation (DFOI-164)

| Màn | Code | Jira | Mockup | Việc cho v2 |
|---|---|---|---|---|
| S31 Dược sĩ | `S31ConsultationDirectory` | DFOI-47, 296, 308 | ◐ | Mockup hiện tại (khoá Gold, DFOI-302) **bỏ** theo DFOI-308. Vẽ lại: danh sách dược sĩ kèm phí và bậc kinh nghiệm cho mọi người dùng — xem mục 5 |
| Hồ sơ dược sĩ (sheet) | `CustomerPharmacistProfile` | DFOI-47 | — | |
| Gửi yêu cầu (sheet) | `_RequestSheet` | DFOI-297 | — | |
| Chờ dược sĩ nhận | `ConsultationRequestView` | DFOI-298 | — | Hết hạn 15 phút, huỷ |
| Khôi phục phiên | `ConsultationRecoverySelection` | DFOI-296 | — | |
| Chat tư vấn | `PatientConsultationChatView` | DFOI-48, 299 | — | Nút gọi, phiên đã xong chỉ đọc |
| Gọi thoại/video | `CallScreen`, `IncomingCallScreen` | DFOI-56, 303, 317 | — | Dùng chung với dược sĩ; DFOI-317 (loa ngoài) chưa làm |
| S35 Đánh giá | `S35` | DFOI-49 | — | |
| S55 Đặt lịch | `S55BookingForm` | DFOI-232 | — | |
| S51 Tư vấn của tôi | `S51Bookings` | DFOI-232, 300 | — | Mockup Tôi bỏ mất lối vào |

### 6. Payment & Transaction (DFOI-165)

| Màn | Code | Jira | Mockup | Việc cho v2 |
|---|---|---|---|---|
| S38 Mua / gia hạn gói | `subscription_screens.dart` | DFOI-51, 308 | — | Chỉ còn gói Gia đình (bỏ thẻ Gold). Màn chờ thanh toán dùng lại cho thanh toán phiên |
| S39 Gói của tôi / huỷ | `subscription_screens.dart` | DFOI-295, 233, 308 | — | Bỏ phần "lịch hẹn bị huỷ khi hết Gold" |
| Thanh toán phiên tư vấn | chưa có | DFOI-308 | — | **Màn mới** — xem mục 5 |
| Lịch sử tư vấn kèm giá | chưa có | DFOI-310 | — | **Màn mới** — xem mục 5 |

### 7. Admin & System Management (DFOI-166)

Web admin, không có màn mobile.

### 8. Feedback & Extras (DFOI-167)

| Màn | Code | Jira | Mockup | Việc cho v2 |
|---|---|---|---|---|
| S36 Tra cứu dược thư | `DrugDictionaryView` | DFOI-50 | — | Mất lối vào ở S18 |
| S37 Chi tiết thuốc | `DrugDetailView` | DFOI-50 | — | Nơi đặt chip "Hỏi trợ lý" theo DESIGN.md |
| S42 Khiếu nại | `S42` | DFOI-55 | — | Mở từ Cài đặt và S35 |
| S44 Cài đặt | `S44` | — | — | **Toggle và dòng gói đang là chữ cố định** ("Gold Health · còn 18 ngày") |

---

## 2. Chế độ dược sĩ (`lib/pharmacist/`) — giai đoạn 2

Đã có thanh 5 tab (`p11`, `p17`, `p46`, `p29`, `p07`). Theo DESIGN.md mục 10, v2
chỉ đổi token cho phần này sau khi app người dùng xong.

| Nhóm | Route | Jira |
|---|---|---|
| Đăng ký dược sĩ | p50, p51, p03, p04, p05, p06, p44 | DFOI-23, 194, 208 |
| Mật khẩu & tài khoản | p37, p38, p39, p40, p41, p42 | DFOI-172, 190, 173 |
| Hồ sơ nghề nghiệp | p07, p08, p09, p10 | DFOI-25, 194, 192 |
| Ca trực | p11 (= p12), p13, p14, p45 | DFOI-26 |
| Yêu cầu tư vấn | p15, p16, p17, p18 | DFOI-27 |
| Phòng tư vấn | p19, p20, p21, p22, p23, p24, p25, p26 | DFOI-28, 29, 30, 56 |
| Đánh giá | p27 | DFOI-31 |
| Thu nhập & nhận tiền | p29, p30, p31, p32, p33 | DFOI-32, 33, 208 |
| Lịch hẹn | p46, p47, p48 | DFOI-232 |
| Khác | p34 lịch sử, p35 dược thư, p36 cài đặt, p43 khiếu nại, p49 tạm ngưng | DFOI-196, 195 |

---

## 3. Thiếu sót

### 3.1 Tab Tôi (mockup) thiếu lối vào

So với `PersonalProfileView` đang chạy, mockup bỏ:

- **Nhật ký uống thuốc** (S49)
- **Lịch hẹn & lịch sử tư vấn** (S51)
- **Chỉ số sức khoẻ** (s40) — chấp nhận được vì đã có ở Hôm nay

Và cần chỉnh: "Báo cáo PDF" mở `HealthReportExportScreen` (DFOI-59), không mở
S41 (S41 là bản tĩnh cũ).

### 3.2 Tab Thuốc (mockup) mất 6 lối vào

S18 hiện có các dòng công cụ mà mockup không còn chỗ nào mở:

| Dòng ở S18 hiện tại | Tới | Đề xuất cho v2 |
|---|---|---|
| Tương tác đa thuốc | S24 | Thẻ "Kiểm tra tương tác" ngay dưới danh sách thuốc đang dùng |
| AI giải thích đơn | S27 | Chip ở S22 (sau khi quét) và ở chi tiết thuốc |
| Nhật ký uống thuốc | S49 | Tab Tôi, và liên kết từ S14 ("Xem nhật ký") |
| Nhắc mua thêm | S26 | Chip "Sắp hết" của mockup |
| Tra cứu dược thư | S36 | Nút tìm ở góc tiêu đề Thuốc, cạnh `+` |
| Thử chuông báo thức | S25 | Cài đặt |

### 3.3 Thêm thuốc (mockup) thiếu trường

So với S19 và các migration đã chạy/sắp chạy:

- **Chế độ sửa**: tiêu đề "Sửa thuốc", nút ngừng/xoá.
- **Ngày bắt đầu và số ngày dùng** (DFOI-280), thuốc dài hạn.
- **Tồn kho** `stock_quantity` (059) — nguồn của "Còn 4 viên" ở S18.
- **Nhắc trước** `remind_before` và **chuông** `alarm_enabled` (059).
- **Đơn vị liều** (viên/gói/ml/UI) và bước ±, tối đa 10 (DFOI-281).
- Mốc giờ theo **bữa ăn** (DFOI-279, đang làm): mockup đặt mặc định
  07:00 / 11:30 / 17:00 / 20:00 — cần khớp với giờ bữa ăn của DFOI-279.
- Lối vào **quét đơn** ở đầu form.

### 3.4 Phần chat với AI còn thiếu

Mockup sheet Trợ lý mới có một trạng thái (đang trả lời, kèm thẻ lịch). Thiếu:

| Thiếu | Hiện ở đâu trong code | Jira |
|---|---|---|
| Nút **lịch sử** và **cuộc mới** ở đầu sheet | actions của Masthead S28 | DFOI-222 |
| Màn **lịch sử** S50 | `S50` | DFOI-222 |
| Trạng thái **đang nghe** giọng nói | S28 (inline); S29 không ai mở | DFOI-45 |
| Trạng thái **trống** (gợi ý câu hỏi) và **lỗi / máy chủ đang ngủ** (Render ~30 s) | S28 | DFOI-45 |
| **Hết lượt chat theo gói** | chưa có | DFOI-318 (To Do) |
| Đã chấm 👍/👎 | S28 | DFOI-223 |
| Thẻ lịch → S30 → S19 điền sẵn | S28, S30 | DFOI-46 |
| Lối vào theo ngữ cảnh: S18 (chi tiết thuốc), S23, S22, S19 | mockup có ở S18, S19, S23, S14 | — |
| Lối vào từ tab Tôi "Trò chuyện với trợ lý" | mockup có, **code chưa có** | DFOI-222 |

### 3.5 Mâu thuẫn với nghiệp vụ

- **Tên gói.** Mockup ghi "Gói Basic". Bảng `subscription_packages` (060) không
  có Basic; gói miễn phí là "Miễn phí", hai gói trả phí là `FAMILY`, `GOLD`.
- **Giới hạn thành viên.** Mockup Gia đình nói gói hiện tại "chưa bao gồm thành
  viên bổ sung". Theo 073, gói Miễn phí vẫn cho nhóm 5 người. Thành viên bị khoá
  chỉ khi vượt `group_capacity` của gói chủ nhóm.
- **DFOI-308** bỏ gói Gold Health, chuyển sang trả trước từng phiên. Mockup S31
  và Tôi đều dựa trên "nâng lên Gold". **Đã chốt 26/10: đi theo DFOI-308** — xem
  mục 5.
- **Chữ minh hoạ.** S31 ("Nhân vật hư cấu…"), S23 ("Cặp minh hoạ", "dữ liệu
  minh hoạ"), sheet Trợ lý ("Lịch minh hoạ") không được lên bản app; màn thật đọc
  dữ liệu từ API.
- **S14.** DFOI-319 yêu cầu bỏ dữ liệu giả và đưa liều tới lên đầu. Mockup vẫn
  giữ thẻ xung đột Amoxicillin cố định (bản đã dựng cũng vậy).

### 3.6 Màn còn dữ liệu giả

S43 (thiết bị, hàng chờ), S44 (toggle, dòng gói), S41 (báo cáo tĩnh), thẻ xung
đột ở S14. DFOI-53 đã Done nhưng S43 không đọc hàng chờ thật.

### 3.7 Code chết — không vẽ lại

| Class | Lý do |
|---|---|
| `S07`, `S08`, `S09`, `S40` | Route đã trỏ sang `PersonalProfileView`, `PersonalProfileEditView`, `HealthProfileView`, `VitalsTrackingView` |
| `S54` | Không có route; dòng mở nó nằm trong `S07` (đã chết). Thay bằng wizard p50 |
| `S29` | Có route, không chỗ nào mở |
| `S32` (hàng đợi), `S34` (gọi video tĩnh), route `s33` | Đã thay bằng `ConsultationRequestView`, `CallScreen`, `PatientConsultationChatView` |
| `S41` | Thay bằng `HealthReportExportScreen` |

### 3.8 Map module / Jira chưa khớp

- **DFOI-311** (S16 + cảnh báo bỏ liều cho chủ nhóm, đã Done, có sơ đồ SDD
  `3.3.7-cross-member-medication-overview`) **không thuộc epic nào**. Nên gắn
  vào *3. Medication Management* (hoặc *2. Family*).
- **DFOI-62 Vitals** nằm ở *4. AI*, nhưng không có phần AI nào; tự nhiên hơn ở
  *2. Family & Health Profile*.
- **DFOI-58 Mẹo hằng ngày** ở *4. AI*, cũng không dùng AI.
- Sơ đồ SDD đánh số theo tác nhân (3.2.x dược sĩ, 3.3.x người dùng), còn Jira
  chia theo 8 module chức năng — mỗi sơ đồ nên ghi kèm mã DFOI để tra ngược.
- Story chưa có màn nào trên mobile: DFOI-310 (lịch sử tư vấn kèm giá),
  DFOI-318 (giới hạn chat AI), DFOI-317 (loa ngoài), DFOI-54 (đồng bộ báo thức
  web–mobile), DFOI-308.
- Màn chưa có story riêng: S06 Cấp quyền, S44 Cài đặt, S49 Nhật ký uống thuốc
  (đang ghép vào DFOI-39).

---

## 4. Thứ tự đề xuất

1. ~~Chốt mục 3.5~~ — đã chốt theo DFOI-308 (mục 5). Vẽ lại S31, S55, S38, S39
   và màn thanh toán phiên trước, vì chúng thay mockup S31 hiện tại.
2. Hoàn thiện bốn tab đã có mockup: S18 (thêm 6 lối vào), S19 (thêm/sửa đủ
   trường), Gia đình (lối vào S52, chọn nhóm), Tôi (S49, S51, trợ lý).
3. Bộ màn AI: sheet đủ trạng thái, S50, S30, S27, S24.
4. Luồng tư vấn có gói: danh sách, yêu cầu, chờ, chat, gọi, đánh giá, đặt lịch.
5. Onboarding và đăng ký 5 bước.
6. Xoá code chết ở 3.7.
7. Chế độ dược sĩ: đổi token.

---

## 5. Quyết định 26/10: trả trước từng phiên, bỏ gói Gold (DFOI-308)

Nguồn: DFOI-308 (trả trước, hoàn tiền, hoá đơn), DFOI-309 (thu nhập và chuyển
khoản tự động cho dược sĩ), DFOI-310 (lịch sử tư vấn kèm giá). Cả ba đang To Do
trong Sprint 6.

Tóm tắt nghiệp vụ mới, đủ để vẽ màn:

- Mọi người dùng (kể cả gói Miễn phí) đều tư vấn được. Gói không còn quyết định
  quyền tư vấn.
- **Thanh toán trước** qua VNPay / MoMo / PayOS (sandbox), rồi yêu cầu mới tới
  dược sĩ. Thanh toán bỏ dở hoặc lỗi thì không tạo gì.
- **Phí mỗi phiên** (chat, thoại hay video cùng giá, không tính theo phút) =
  30.000₫ × hệ số theo kinh nghiệm đã được Admin xác minh:

  | Kinh nghiệm | Hệ số | Phí |
  |---|---|---|
  | dưới 3 năm | ×1.0 | 30.000₫ |
  | 3 – dưới 5 năm | ×1.5 | 45.000₫ |
  | 5 – dưới 10 năm | ×2.0 | 60.000₫ |
  | từ 10 năm | ×3.0 | 90.000₫ |

- **Hoàn tiền tự động, toàn bộ** về đúng phương thức đã trả khi phiên chưa bắt
  đầu: dược sĩ từ chối, hết hạn 15 phút, người dùng huỷ trước khi được nhận, lịch
  hẹn bị huỷ, dược sĩ không vào, dược sĩ bị tạm ngưng, hoặc trả tiền xong mà
  không tạo được yêu cầu. Trạng thái "Đang hoàn tiền" → "Đã hoàn tiền".
- Phiên đã diễn ra và kết thúc bình thường **không** tự hoàn. Muốn lấy lại tiền
  phải khiếu nại (S42) và Admin chấp nhận.
- Phiên kết thúc → hoá đơn `HD000001` cho cả hai bên, xuất PDF.
- Gói Gia đình vẫn bán (mở nhóm, thêm thành viên). Gold bị ẩn ngay, gói Gold đang
  chạy kết thúc, không hoàn tiền.
- Dược sĩ nhận 70% phí mỗi phiên, chuyển khoản tự động ngày 5 hằng tháng vào tài
  khoản đã xác minh. Không có ví cho bất kỳ ai.
- App không bao giờ gửi số tiền lên máy chủ (giữ nguyên quy tắc 2 của CLAUDE.md).

### 5.1 Màn mới

| Màn | Jira | Nội dung |
|---|---|---|
| **Thanh toán phiên tư vấn** (sheet sau khi chọn dược sĩ / chọn khung giờ) | DFOI-308 | Dược sĩ, chủ đề, khung giờ (nếu đặt lịch), phí kèm cách tính "30.000₫ × 2 = 60.000₫", chọn cổng, nút **"Thanh toán 60.000₫"**. Một câu nói rõ: "Hoàn tiền tự động nếu phiên không diễn ra." |
| **Chờ xác nhận thanh toán** | DFOI-308 | Dùng lại màn chờ của S38 (hỏi `GET /payments/{id}`); xong thì chuyển thẳng sang màn chờ dược sĩ hoặc S51. Thất bại / huỷ: "Chưa trừ tiền, chưa gửi yêu cầu" |
| **S56 Lịch sử tư vấn** (kiểu Grab) | DFOI-310 | Mỗi thẻ: dược sĩ, bậc, ngày giờ, kênh, thời lượng, **giá in đậm bên phải**, chip trạng thái tiền. Hoàn tiền thì giá bị gạch + chip "Đã hoàn tiền". Đầu màn: đã chi / đã hoàn trong tháng. Lọc Tất cả / Hoàn thành / Đã hoàn tiền, chọn tháng |
| **S57 Chi tiết phiên (biên nhận)** | DFOI-308, 310 | Tóm tắt phiên, bảng phí, thanh toán (thời gian, cổng, mã giao dịch), hoàn tiền (nếu có), số cuối cùng. Nút: Xem hoá đơn (PDF `HD…`, "biên nhận nội bộ, không phải hoá đơn VAT"), Đánh giá, Báo cáo sự cố (S42), Đặt lại |

S56, S57 là số đề xuất; S54 còn class chết nên không dùng lại. Thanh toán phiên
là sheet trong S31 / S55, không cần số riêng.

### 5.2 Màn người dùng phải sửa

| Màn | Code | Bỏ | Thêm / đổi |
|---|---|---|---|
| S31 Dược sĩ | `consultation_hub.dart` | Dải `_coverageStrip` (Gold Health / Gold gia đình), lời nhắc nâng cấp của DFOI-302, xử lý lỗi `4002` (dòng 1426, 1830). **Mockup S31 hiện tại bỏ hẳn** | Phí + bậc trên mỗi thẻ dược sĩ; "Tư vấn ngay" mở sheet thanh toán |
| Sheet gửi yêu cầu | `_RequestSheet` | | Thành bước 1 của thanh toán (chủ đề, ghi chú) rồi tới phí |
| Hồ sơ dược sĩ (sheet) | `pharmacist_profile_sheet.dart` | | Phí, bậc, số năm kinh nghiệm **đã xác minh** |
| Chờ dược sĩ nhận | `ConsultationRequestView` | | Bị từ chối / hết hạn / huỷ: "Đang hoàn tiền 60.000₫ về MoMo" → "Đã hoàn tiền". Nút huỷ nói rõ là được hoàn tiền |
| S55 Đặt lịch | `booking_views.dart` | `Tag('Gold')` (dòng 279), lỗi `4002` (dòng 312) | Phí trên khung đã chọn, thanh toán trước khi gửi |
| S51 Tư vấn của tôi | `S51Bookings` | | Trạng thái tiền trên từng lịch hẹn; lối vào S56 |
| S35 Đánh giá | `rating_screen.dart` | | Liên kết "Xem biên nhận" (S57) |
| S42 Khiếu nại | `complaint_screen.dart` | | Trạng thái "Hoàn tiền theo khiếu nại" khi Admin chấp nhận |
| S38 Mua gói | `subscription_screens.dart` | Thẻ Gold, mặc định `'GOLD'` (dòng 328), tiêu đề "Gói Gold Health" (dòng 413) | Chỉ còn gói Gia đình |
| S39 Gói của tôi | `subscription_screens.dart` | "Mua gói Gia đình hoặc Gold Health…" (dòng 207), cảnh báo lịch hẹn bị huỷ khi Gold hết hạn (dòng 469–500) | Huỷ gói không còn đụng tới lịch hẹn |
| S52 Nhóm | `screens_profile.dart` | "cần gói Gia đình hoặc Gold" (dòng 942) | "cần gói Gia đình" |
| S44 Cài đặt | `screens_misc.dart` | "Gold Health · còn 18 ngày" (dòng 162) | Gói thật từ `subscriptions` |
| Tôi (mockup) | `PersonalProfileView` | Banner "Khám phá gói Gold…", chữ "Gói Basic" | "Gói Miễn phí" / "Gói Gia đình"; dòng **Lịch sử tư vấn** (S56) |
| Gia đình (mockup) | `S11` | "Gói Basic…" ở thẻ đóng băng | Nói theo gói Gia đình |
| Thông báo đẩy | `push_notification_service.dart` | `BOOKING_CANCELLED` do hết Gold (job DFOI-233) | `PAYMENT_REFUNDED` → màn chờ / S51; `INVOICE_ISSUED` → S57 |
| Thông điệp lỗi | `consultation_models.dart` | Mã `4002` "chưa có quyền tư vấn từ gói Gold Health…" (dòng 112) | Lỗi thanh toán, khung giờ vừa có người đặt |
| Prototype cũ | `screens_pharmacist.dart` (S32, S34) | "Thuộc gói Gold Health", "phiên Gold Health" | Code chết, xoá cùng mục 3.7 |

### 5.3 Màn dược sĩ phải sửa

| Màn | Code | Đổi |
|---|---|---|
| p29 Thu nhập | `earnings.dart` | Từ 30.000₫ mỗi cuộc gọi ≥ 60 s sang **phí từng phiên**: tháng này, sẽ chuyển ngày 5 (gộp, 30% hoa hồng, thực nhận), tài khoản nhận (che bớt số) |
| p30 Lịch sử chi trả | `earnings.dart` | Gộp / hoa hồng / thực nhận, trạng thái `PROCESSING / PAID / FAILED` + lý do, mã giao dịch |
| p31 Bản ghi cuộc gọi | `earnings.dart` | Thành thu nhập theo phiên (`CONSULTATION`, `REVERSAL` khi khiếu nại được chấp nhận) |
| p33 Kỳ chi trả | `earnings.dart` | Bỏ "hạn ngày 5 / quá hạn" kiểu Admin chuyển tay |
| p34 Lịch sử tư vấn | `records_settings.dart` | Phía dược sĩ của DFOI-310: tiền kiếm được mỗi phiên |
| p32 Thông tin nhận tiền | `records_settings.dart` | Chưa có tài khoản đã xác minh thì không chuyển, tiền dồn sang tháng sau |
| p08 Hồ sơ công khai | `profile.dart` dòng 402 | Bỏ "Tư vấn nằm trong gói Gold Health của bệnh nhân — bạn không đặt phí riêng"; hiện phí và bậc |
| p07, p09 Hồ sơ / chứng chỉ | `profile.dart` | Số năm kinh nghiệm **khoá sau khi duyệt**, đổi qua yêu cầu Admin duyệt |
| p11, p13 Ca trực | `duty.dart` dòng 835 | "Bệnh nhân Gold gọi…" → "Bệnh nhân đã thanh toán…" |
| p10 Lịch rảnh | `profile.dart` dòng 152 | Bỏ "Bệnh nhân Gold" |
| p48 Lịch hẹn đã xác nhận | `bookings.dart` dòng 805 | Bỏ câu tự huỷ khi Gold hết hạn; thêm: dược sĩ không vào thì bệnh nhân được hoàn tiền |
| p06 Đã duyệt | `registration.dart` dòng 576 | Bỏ "bệnh nhân Gold" |

### 5.4 Việc ngoài mobile mà app phải chờ

- **Migration** mới (số kế tiếp chưa dùng trên `mobile/dev`, giữ chỗ trong bảng
  của CLAUDE.md): `payments.purpose`, trạng thái `SETTLED / REFUND_PENDING /
  REFUNDED`, `consultation_pricing`, `consultation_invoices`,
  `pharmacist_earnings`; thay `consultation_covered()` ở 068 (tạo / vào lịch hẹn)
  và 073 (job hết hạn).
- **BE**: `POST /api/v1/consultations/checkout`, `refund()` cho từng cổng,
  `GET /api/v1/invoices[/{id}]`, `GET /api/v1/consultations/history[/{id}]`, phí
  trong danh sách dược sĩ / hồ sơ / khung giờ; checkout gói chỉ còn `FAMILY`.
- **CLAUDE.md** sửa khi BE lên: các dòng 403/4002 của tư vấn tức thì và đặt
  lịch, job `/jobs/subscriptions/expiry` (không còn huỷ lịch hẹn vì Gold), mục
  "Không tính tiền ở client" (phí theo phiên, chia 70/30 thay cho 30.000₫ mỗi
  cuộc gọi).
- **Report**: SRS 3.5 / 3.6, danh sách BR, phụ lục mã lỗi 5.3; DFOI-302 thành
  lỗi thời.

### 5.5 Câu hỏi còn mở

- **DFOI-318** (giới hạn chat AI theo gói) được viết khi còn Gold. Giờ chỉ còn
  Miễn phí và Gia đình — cần định lại hạn mức.
- Gói Gia đình còn lý do để mua ngoài số nhóm / số thành viên không? Nếu không,
  S38 chỉ còn một thẻ, nên đổi thành "Mở rộng nhóm gia đình".
- Chủ nhóm có trả phí tư vấn hộ thành viên không? DFOI-310 cho người trả xem lịch
  sử và chủ nhóm không thấy lịch sử của thành viên — tức là hiện tại mỗi người tự
  trả.
