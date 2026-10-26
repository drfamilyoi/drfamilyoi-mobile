# DrFamilyOi — Thiết kế v2 "Vỉ thuốc"

Bản đề xuất cho prototype thứ hai của app người dùng. Không thay hệ thống
Broadsheet đang chạy (`lib/prototype/design.dart`) ngay: v2 dựng song song để so
sánh, rồi mới quyết định chuyển.

Tài liệu tham khảo: shot *Nutrition App UI – DailyMe* trên Dribbble
(dribbble.com/shots/27201379). Trang này không tải được bằng công cụ, nên v2 chỉ
lấy những gì brief nói rõ — thanh điều hướng nổi, bề mặt bo tròn, cảm giác sạch
— không sao chép bố cục hay màu của shot.

Màu lấy từ **logo DrFamilyOi** (đo trên file logo): xanh rừng `#1A391A` và đỏ
`#BC1C1C`. Hai màu này đã có trong code là `T.green` và `T.red`, nên v2 giữ
nguyên, chỉ đổi cách dùng.

---

## 1. Bài toán

| | |
|---|---|
| Ai dùng | Người lớn trong gia đình Việt lo thuốc cho mình và cho bố mẹ, con nhỏ. Nhiều người trên 50 tuổi, mắt kém, ít quen app. |
| Việc chính | Mở app → biết ngay **cữ thuốc tới là gì, đã uống chưa** → bấm "Đã uống". Mọi thứ khác (gia đình, dược sĩ, AI) phục vụ việc đó. |
| Bản hiện tại | Broadsheet: serif toàn app, nhãn chữ hoa giãn cách, hairline, mã UC hiện trên màn. Đọc như một tờ báo — đẹp, nhưng chậm với người cần biết "giờ uống gì". 6 tab dưới cùng, chữ 10.5px. |

## 2. Hướng thiết kế

**Một hình ảnh trung tâm: vỉ thuốc.** Ai ở Việt Nam cũng từng bóc viên thuốc
khỏi vỉ nhôm. Màn Hôm nay mở bằng một *vỉ* gồm các ô lõm — mỗi ô là một liều
trong ngày, xếp theo cữ Sáng / Trưa / Chiều / Tối. Uống rồi thì ô "bóc" xẹp
xuống, lộ dấu tích. Nhìn một lần là biết còn mấy viên, cữ nào trễ.

Đó là chỗ duy nhất v2 "chơi". Mọi thứ còn lại im lặng: nền bạc ánh xanh như mặt
sau vỉ thuốc, chữ và hành động cùng một màu xanh rừng của logo, khoảng trắng rộng.

**Hai màu logo, hai việc khác nhau.** Xanh rừng là giọng của app: chữ, nút,
thanh điều hướng — nó đủ đậm (12.8:1 trên nền trắng) để làm màu chữ, nên app
không cần thêm màu đen hay chàm nào. Đỏ của logo là trái tim và mũi tên đi lên,
nhưng trong app thuốc, đỏ nghĩa là "có chuyện". Nên đỏ **chỉ dùng cho cảnh báo**:
xung đột, liều bỏ lỡ, lỗi, chấm báo tư vấn. Không có nút đỏ, không có trang trí
đỏ. Một người thấy đỏ trên màn hình là biết phải nhìn.

### Đã sửa gì sau khi tự rà lại

- **Màu nhấn.** Bản nháp đầu dùng xanh lá mạ sáng làm điểm nhấn — đúng kiểu mọi
  app dinh dưỡng/sức khoẻ, không nói gì về thuốc. Đổi sang **màu theo cữ**: mỗi
  buổi trong ngày một màu, nên màu mang thông tin chứ không trang trí.
- **Chữ chàm.** Bản trước dùng chàm `#1D2347` cho chữ và thanh điều hướng, cạnh
  một màu xanh lá thứ hai cho hành động — ba màu đậm tranh nhau, và không màu
  nào là của logo. Gộp lại thành một: xanh rừng của logo làm cả chữ lẫn hành
  động.
- **Đỏ thương hiệu.** Từng định dùng đỏ logo làm điểm nhấn cho tiêu đề/vòng tiến
  độ. Bỏ: đỏ trang trí làm loãng đỏ cảnh báo.
- **Thẻ.** Bản nháp xếp mọi khối thành thẻ trắng giống nhau, cùng bo góc, cùng
  bóng xám. Đổi sang phân cấp bằng **tông nền và bán kính**: vỉ thuốc bo lớn,
  danh sách nằm trên một tấm phẳng, không có bóng — chỉ thanh điều hướng nổi
  mới có bóng.
- **Thanh điều hướng.** Từng định cho nó ẩn khi cuộn xuống. Bỏ: người lớn tuổi
  mất thanh điều hướng là mất đường về. Thanh nổi luôn đứng yên.

---

## 3. Token

### Màu

| Tên | Hex | Dùng cho |
|---|---|---|
| Tên | Hex | Có sẵn trong `T` | Dùng cho |
|---|---|---|---|
| `forest` — Xanh logo | `#1A391A` | `T.green` | Chữ chính, nút chính, thanh điều hướng nổi, trạng thái đã uống |
| `forestHover` | `#2B5527` | `T.greenHover` | Nút khi nhấn, chữ trên `forestTint` |
| `forestMid` | `#4A7343` | `T.greenMid` | Cung tiến độ, biểu tượng phụ |
| `forestTint` | `#EDF1EB` | `T.greenTint` | Ô vỉ đã bóc, chip "Đã uống", nền chip chọn |
| `foil` — Giấy bạc | `#EEF1EE` | mới | Nền trang. Bạc ánh xanh, như mặt sau vỉ nhôm dưới logo |
| `shell` — Vỏ viên | `#FFFFFF` | mới | Tấm danh sách, sheet, ô vỉ chưa bóc |
| `alert` — Đỏ logo | `#C01813` | `T.red` | **Chỉ cảnh báo**: xung đột, liều bỏ lỡ, lỗi, chấm báo. Luôn kèm biểu tượng + chữ |
| `alertTint` | `#FDEEED` | `T.redTint` | Nền thẻ cảnh báo |
| `caution` | `#8A5A12` | đổi | Mức CAUTION. `T.amber` cũ (`#B7791F`) chỉ 3.6:1 trên trắng, không đủ làm chữ |
| `cautionTint` | `#FBF1DF` | mới | Nền thẻ CAUTION |
| Neutral | `#56635A` / `#8C978F` / `#C9D1CB` | mới | Chữ phụ / placeholder và trạng thái tắt (3.0:1, không dùng cho chữ cần đọc) / viền ô nhập. Xám ngả xanh cho hợp tông |

**Màu cữ** — chỉ dùng làm nền ô vỉ và chấm nhỏ cạnh giờ uống, không bao giờ làm
màu chữ:

| Cữ | Hex | Gợi ý |
|---|---|---|
| Sáng (05–10h) | `#F2C14E` | Nắng sớm |
| Trưa (10–14h) | `#6FB3E0` | Trời trưa |
| Chiều (14–18h) | `#F2A48A` | Hoàng hôn |
| Tối (18–05h) | `#5E5BC4` | Đêm chàm |

Mốc giờ cữ lấy theo giờ hẹn của liều, giờ VN (giống `get_member_adherence`).

Màu cữ không lấy từ logo, cố ý: chúng là thông tin (buổi nào trong ngày), và
không màu nào gần đỏ cảnh báo hay xanh "đã uống" để khỏi nhầm trạng thái.

Tương phản đã tính (WCAG): `forest` trên `shell` 12.8:1, trên `foil` 11.2:1,
trên `forestTint` 11.2:1; trắng trên `forest` 12.8:1; `forestHover` trên
`forestTint` 7.6:1; chữ phụ `#56635A` trên `foil` 5.5:1; `alert` trên trắng
6.2:1, trên `alertTint` 5.5:1; `caution` trên `cautionTint` 5.3:1. Biểu tượng
trên ô vỉ: `forest` trên Sáng/Trưa/Chiều 7.6 / 5.6 / 6.4:1, riêng ô Tối dùng
**trắng** (5.6:1).

Đỏ trên nền `forest` chỉ 2.1:1 — nên chấm báo đỏ trên thanh điều hướng luôn có
viền trắng 2px.

### Chữ

Một họ chữ: **Be Vietnam Pro** (Google Fonts, `google_fonts` đã có sẵn). Vẽ
riêng cho tiếng Việt: dấu chồng (ặ, ỗ, ữ) không đè lên dòng trên, một điều
Source Serif ở cỡ nhỏ làm không tốt. Số dùng `FontFeature.tabularFigures()` để
cột giờ thẳng hàng.

| Vai | Cỡ / dòng | Đậm | Ghi chú |
|---|---|---|---|
| Giờ cữ lớn | 40 / 44 | 700 | Số giờ tới ở đầu Hôm nay, `letterSpacing -1` |
| Tiêu đề màn | 28 / 34 | 700 | Một tiêu đề mỗi màn, không có nhãn nhỏ phía trên |
| Tiêu đề khối | 20 / 26 | 600 | |
| Tên thuốc | 17 / 24 | 600 | |
| Thân | 16 / 24 | 400 | **Tối thiểu cho mọi nội dung đọc** |
| Phụ | 14 / 20 | 400 | Liều, ghi chú "sau ăn" |
| Nhãn tab đang chọn | 13 / 16 | 600 | |

Bỏ hẳn: chữ hoa giãn cách (`microLabel`), kicker trên tiêu đề, mã UC trên màn.
Mã màn/UC giữ trong tên class và comment để tra ngược (theo `CLAUDE.md`), không
hiện cho người dùng.

Chữ phải theo cỡ chữ hệ thống: không khoá `textScaler`; bố cục chịu được 1.3×.

### Hình khối

| | Bán kính |
|---|---|
| Vỉ thuốc (khối nổi bật duy nhất) | 28 |
| Tấm danh sách, sheet | 20 (sheet chỉ bo hai góc trên) |
| Ô nhập, thẻ cảnh báo | 14 |
| Nút, chip, thanh điều hướng | tròn hẳn (stadium) |

Khoảng cách theo lưới 4: `4 / 8 / 12 / 16 / 24 / 32`. Lề trang 20 (giữ `T.pageH`).

Bóng: **chỉ một**, cho thanh điều hướng nổi — `forest` 22% alpha, blur 24,
dịch y 8. Các khối khác phân tách bằng tông nền (`shell` trên `foil`).

Biểu tượng: tiếp tục `phosphoricons_flutter`, kiểu **Regular** cho trạng thái
thường, **Fill** cho tab đang chọn (thay Duotone đang dùng — Duotone ở 24px nhìn
nhoè trên nền bạc). Nhớ: dùng `PhosphorIcon(...)`, không `Icon(...)`.

---

## 4. Thanh điều hướng nổi — 5 tab

```
                                                     lề 16
   ┌──────────────────────────────────────────────────┐
   │  ( ⌂ Hôm nay )    💊      👥      ⚕•      ☺      │  cao 64
   └──────────────────────────────────────────────────┘
                     cách đáy 12 + safe area
```

| # | Tab | Icon | Màn | Ghi chú |
|---|---|---|---|---|
| 0 | Hôm nay | `house` | S14 | |
| 1 | Thuốc | `pill` | S18 | |
| 2 | Gia đình | `usersThree` | S11 | Lên trước Dược sĩ: dùng hằng ngày, Dược sĩ thì không |
| 3 | Dược sĩ | `firstAidKit` | S31 | Giữ chấm báo của `ConsultationAttentionIcon` |
| 4 | Tôi | `userCircle` | S07 | Lối vào lịch sử trò chuyện AI (S28 list) nằm ở đây |

- Nền `forest`, viên thuốc dài chạy ngang, bóng duy nhất của cả app.
- Tab thường: chỉ icon 24px, trắng 62% alpha.
- Tab đang chọn: một "viên nang" `foil` bên trong thanh, chứa icon Fill `forest`
  **và nhãn chữ**. Viên nang trượt và giãn sang tab mới trong 220 ms
  (`Curves.easeOutCubic`) — đây là chuyển động duy nhất do người dùng bấm ở
  thanh điều hướng, nó cho thấy mình vừa đi đâu.
- Mỗi tab rộng tối thiểu 48×48 vùng chạm, có `Semantics(label: ..., selected:)`
  vì tab không chọn không có chữ.
- Nội dung cuộn phải có `padding.bottom = 64 + 12 + safeArea + 16` để mục cuối
  không bị che.
- Chấm báo tư vấn ở tab Dược sĩ: dùng lại badge "!" của `ConsultationAttentionIcon`,
  thêm viền trắng 1.5px (đỏ trên `forest` chỉ 2.1:1 nếu không có viền).
- Viên nang rộng tối đa 136, bốn tab còn lại chia đều phần còn lại (≥ 48).
- Không ẩn khi cuộn. Không có nút giữa.

## 5. Trợ lý AI không còn là một tab

AI là công cụ dùng *khi đang cầm một câu hỏi*, nên v2 đặt nó ngay chỗ câu hỏi
nảy ra:

1. **Ô hỏi ở đầu Hôm nay** — một ô tròn hẳn trên nền `shell`:
   `Hỏi về thuốc của bạn…` kèm nút micro. Chạm vào mở **sheet Trợ lý** (90% chiều
   cao, kéo xuống để đóng) thay cho màn S28 cũ; micro mở thẳng chế độ giọng nói.
   Sheet trượt lên trên thanh điều hướng, không thay tab.
2. **Lối vào theo ngữ cảnh** — mỗi chỗ là một chip `Hỏi trợ lý` mang sẵn câu
   hỏi, nên người dùng không phải gõ lại:
   - Chi tiết thuốc (S18 → chi tiết): "Thuốc này dùng thế nào?"
   - Thẻ xung đột (S14, S23): "Vì sao hai thuốc này xung đột?"
   - Đơn vừa quét (S21/S22): "Giải thích đơn này" (UC-43)
   - Thêm thuốc (S19): "Soạn lịch giúp tôi" → thẻ UC-41 → S30 → S19 điền sẵn,
     luồng DFOI-46 giữ nguyên.
3. **Lịch sử trò chuyện** ở tab Tôi → "Trò chuyện với trợ lý".

Backend không đổi: vẫn `POST /ai/chat`, hội thoại vẫn ở `ai_chat_sessions` /
`ai_chat_messages` (033). Chỉ đổi chỗ mở.

---

## 6. Màn chính

### S14 · Hôm nay

```
  Thứ Hai, 26 tháng 10                      (ảnh đại diện)
  Chào buổi sáng, Phú

  ( Hỏi về thuốc của bạn…                          🎙 )

  ╭──────────────────────────────────────────────────╮
  │  Cữ tới                                          │
  │  11:30                       còn 4 / 7 liều      │
  │                                                  │
  │   Sáng        Trưa         Chiều       Tối       │
  │  [✓] [✓]     [▮] [▮]       [▮]        [▮] [▮]    │  ← vỉ thuốc
  │                                                  │
  │  ( Uống cả 2 liều trưa )                         │
  ╰──────────────────────────────────────────────────╯

  ⚠  Amoxicillin có thể xung đột với dị ứng          ← chỉ khi có
     Penicillin của bạn.          ( Xem ) ( Hỏi trợ lý )

  Trưa · 11:30
  ┌──────────────────────────────────────────────────┐
  │ • Metformin 500 mg                    ( Đã uống )│
  │   1 viên · sau ăn                                │
  │ ──────────────────────────────────────────────── │
  │ • Amlodipine 5 mg                     ( Đã uống )│
  │   1 viên                                         │
  └──────────────────────────────────────────────────┘
  Chiều · 17:00  …

  Ghi chỉ số hôm nay        Huyết áp · đường huyết  ›
  Mẹo hôm nay  [ảnh]  Uống đủ nước khi dùng …       ›

        ( thanh điều hướng nổi )
```

- **Vỉ thuốc**: một hàng ô, chia nhóm theo cữ, nhãn cữ ở trên. Ô 36×44 bo 12.
  - Chưa tới: ô `shell` nổi (viền trong 1px `#C9CDD8`), một vạch màu cữ.
  - Tới giờ: ô tô màu cữ, có viên thuốc nhỏ màu `forest` (ô Tối: trắng).
  - Đã uống: ô xẹp (nền `forestTint`, không viền), dấu tích `forest`.
  - Bỏ lỡ: viền `alert` 1.5px, gạch ngang.
  - Hơn 10 liều/ngày: vỉ thành hai hàng, không cuộn ngang.
  - Chạm một ô nhảy tới liều đó trong danh sách.
- **Khoảnh khắc chuyển động duy nhất của app**: bấm "Đã uống" → ô tương ứng trên
  vỉ "bóc": co 0.85 rồi xẹp, màu chuyển sang `forestTint`, dấu tích vẽ nét
  (300 ms tổng), kèm `HapticFeedback.lightImpact`. Tôn trọng
  `MediaQuery.disableAnimations`: khi tắt thì đổi trạng thái tức thì.
- "Uống cả N" giữ chức năng cũ, thành nút chính trong vỉ khi cữ hiện tại có
  từ 2 liều chưa uống.
- Trạng thái trống: "Hôm nay không có liều nào." + nút `Thêm thuốc`.
- Lỗi tải: "Chưa tải được lịch hôm nay. Kiểm tra mạng rồi thử lại." + nút
  `Thử lại`.
- Mẹo hôm nay (DFOI-58): giữ logic chọn bài, chỉ đổi thành một dòng có ảnh nhỏ
  bo 14; chạm mở `DailyTipDetailScreen`.

### S18 · Thuốc

- Tiêu đề "Thuốc" + nút tròn `+` (mở S19) ở góc phải tiêu đề — không có FAB, FAB
  sẽ đè lên thanh điều hướng.
- Bộ lọc dạng chip: `Đang dùng` · `Sắp hết` · `Đã ngừng`.
- Mỗi thuốc một dòng trên tấm `shell`: chấm các cữ của thuốc đó (màu cữ), tên,
  liều, và thanh tồn kho mảnh khi `stock_quantity` thấp (UC-40) kèm chữ
  "Còn 4 viên".
- Quét đơn (S21) là hàng đầu tiên của danh sách: "Quét đơn thuốc".

### S19 · Thêm thuốc

- Sheet toàn màn, các trường xếp một cột, ô nhập bo 14, nhãn nằm trên ô (không
  placeholder thay nhãn).
- Chọn cữ bằng 4 chip màu cữ có giờ mặc định, chỉnh giờ chi tiết bên dưới.
- Nút `Lưu thuốc` cố định ở đáy sheet. Luồng `checkBeforeSaving` → S23 giữ
  nguyên; trạng thái máy chủ bận hiện toast "Đã lưu. Chưa kiểm tra được xung
  đột — sẽ kiểm lại sau."

### S23 · Xung đột

- Đầu màn nền `alertTint`, biểu tượng cảnh báo, tiêu đề nói thẳng: "Hai thuốc
  này có thể tương tác".
- Mỗi cặp một khối: mức (HIGH = `alert`, CAUTION = `caution`), câu trích dẫn,
  nguồn; cặp tuyển chọn chưa duyệt ghi "Chưa được dược sĩ duyệt".
- Lưu ý thực phẩm (`foods`) là một nhóm riêng tông trung tính, không đỏ.
- Hành động: `Hỏi dược sĩ` (chính), `Hỏi trợ lý`, `Vẫn lưu`.

### S11 / S16 · Gia đình

- Đầu tab: hàng ảnh đại diện tròn của từng thành viên, mỗi ảnh có **vòng tiến
  độ** liều hôm nay (cung `forestMid`, phần bỏ lỡ `alert`). Chạm mở S13.
- Bên dưới: "Hôm nay của cả nhà" (S16) — danh sách liều gộp theo thành viên, mỗi
  thành viên một vỉ thu nhỏ (ô 16px).
- Thành viên bị tạm khoá (`locked`, 073) mờ 50% kèm chữ "Đang tạm khoá", không
  chỉ mờ.
- Nhóm đóng băng hiện một dải thông tin, có nút `Xem gói`.

### S31 · Dược sĩ

- Thẻ dược sĩ: ảnh, tên, sao trung bình, chip "Đang trong ca" (`forest`) hoặc
  "Ngoài ca" (neutral). Hai nút: `Tư vấn ngay` (chỉ khi trong ca) và `Đặt lịch`.
- Phí từng phiên và bậc kinh nghiệm trên mỗi thẻ ("60.000₫ / phiên · 5–10 năm").
  Mọi người dùng đều tư vấn được; không còn lời nhắc nâng lên Gold (DFOI-308, chốt
  26/10). Nút mở sheet thanh toán, rồi mới gửi yêu cầu — chi tiết ở
  [docs/v2-screen-audit.md](docs/v2-screen-audit.md) mục 5.
- Chấm báo trên tab giữ hành vi `ConsultationAttentionIcon`.

### S07 · Tôi

- Đầu: ảnh, tên, gói hiện tại.
- Nhóm dòng: Hồ sơ sức khoẻ · Trò chuyện với trợ lý · Lịch sử tư vấn (S56) · Gói & thanh toán ·
  Báo cáo PDF · Cài đặt · Trở thành dược sĩ · Đăng xuất.
- Đăng xuất vẫn gọi `signOutEverywhere()` và không tự điều hướng.

### Sheet Trợ lý (thay S28)

- Bong bóng người dùng: `forest`, chữ trắng, bo 20 trừ góc dưới phải.
- Bong bóng trợ lý: không nền — chữ thẳng trên `shell` để đọc dài dễ hơn,
  kèm 👍/👎 (034) nhỏ ở cuối.
- Thẻ lịch UC-41 nằm trong luồng chat, nút `Xem lịch` → S30.
- Dưới cùng mỗi câu trả lời về thuốc: "Thông tin tham khảo, không thay lời
  khuyên của bác sĩ hay dược sĩ."

---

## 7. Viết chữ trên màn

- Câu thường, động từ rõ: `Đã uống`, `Lưu thuốc`, `Đặt lịch`. Nút nào thì toast
  đó: bấm `Lưu thuốc` → "Đã lưu thuốc".
- Gọi theo người dùng hiểu: "Cữ trưa", "Còn 4 viên" — không "PENDING", không
  "stock".
- Lỗi nói chuyện gì xảy ra và làm gì tiếp, không xin lỗi.
- "Không thấy xung đột" không bao giờ viết thành "An toàn".

## 8. Chất lượng tối thiểu

- Vùng chạm ≥ 48×48. Chữ đọc ≥ 16px. Chịu được cỡ chữ hệ thống 1.3×.
- Không có thông tin nào chỉ nói bằng màu (cữ có nhãn chữ, trạng thái có biểu
  tượng).
- Mọi icon-only có `Semantics` / `tooltip`.
- `disableAnimations` tắt hiệu ứng bóc vỉ và trượt viên nang.
- Chỉ chế độ sáng ở v2. Token đặt tên theo vai trò để thêm chế độ tối sau.

---

## 9. Dựng trong Flutter

Dựng song song, không đụng 40-odd màn đang chạy:

| | |
|---|---|
| Token + primitive | `lib/prototype_v2/design.dart` — class `T2` (màu, cữ, bán kính), `vn(...)` thay `serif(...)`, `Slot` (cữ), `PillButton`. Màu nào đã có trong `T` (`green`, `greenHover`, `greenMid`, `greenTint`, `red`, `redTint`) thì trỏ thẳng vào `T`, không khai báo lại |
| Thanh điều hướng | `FloatingTabBar` trong cùng file, cùng chữ ký `active` / `onTap` / `attention` với `BottomTabBar` để `TabShell` dùng lại |
| Vỉ thuốc | `BlisterStrip` — nhận đúng danh sách liều S14 đang dùng, không thêm truy vấn |
| Sheet Trợ lý | Bọc nội dung S28 hiện tại trong `showModalBottomSheet(isScrollControlled: true)` |
| Bật v2 | `--dart-define=UI=v2`, đọc một chỗ ở gốc app. Mặc định vẫn là Broadsheet |

Khi chuyển sang 5 tab, chỉ số `TabShell` trong `kRoutes` (`lib/prototype/app.dart`)
đổi theo bảng ở mục 4: `s14 → 0`, `s18 → 1`, `s11 → 2`, `s31 → 3`, `s07 → 4`.
`s28` không còn là tab: route mở sheet Trợ lý (giữ route key để push và deep
link cũ vẫn tới được).

Thứ tự làm: token → `FloatingTabBar` → S14 + `BlisterStrip` → sheet Trợ lý →
các tab còn lại.

Danh sách đầy đủ các màn cần vẽ lại, map theo 8 module Jira, và các thiếu sót của
bộ mockup: [docs/v2-screen-audit.md](docs/v2-screen-audit.md).

## 10. Chưa nằm trong v2

- Chế độ dược sĩ (`lib/pharmacist/`) giữ thiết kế hiện tại; dùng chung token khi
  app người dùng đã chuyển xong.
- Các màn đăng ký S01–S05, S45–S48: chỉ đổi token, không đổi bố cục.
- Chế độ tối.
