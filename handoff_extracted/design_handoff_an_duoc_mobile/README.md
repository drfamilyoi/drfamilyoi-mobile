# Handoff: An Dược — Medication Adherence & Pharmacist Telehealth (Mobile)

## Overview
An Dược is a Vietnamese-language mobile app for medication adherence and pharmacist
telehealth. It covers the full patient journey: authentication and role onboarding, a
JSON health profile (blood type, allergies, chronic conditions), family/caregiver
linking, a daily medication timeline, prescription digitisation via OCR, AI-driven
drug-conflict and multi-drug interaction warnings, an AI assistant that can create
reminders from speech, pharmacist booking → realtime chat → video call → rating, a drug
dictionary, wallet/payments, vitals charts, PDF report export, offline sync and
cross-device alarms.

This bundle contains **44 screens** across 12 flow groups, covering 29 of the 35
DFOI use cases. Every screen is also included as a **static PNG screenshot** in
`screenshots/` (see *Screenshots* below) so the designs can be reviewed without running
the prototype. Two roles are in scope: **Bệnh nhân (Patient)** and **Người nhà
(Caregiver)** — caregiver is a *mode inside* the patient app, not a separate app.

Out of scope in this bundle (explicitly): DFOI-07, 08, 22, 23, 26, 27 — the Pharmacist
and Admin dashboards, which are web React surfaces.

## About the Design Files
The files in this bundle are **design references created in HTML** — prototypes showing
intended look and behaviour. They are **not production code to copy directly**.

The task is to **recreate these designs in the target codebase's existing environment**
(React Native, Flutter, Jetpack Compose, SwiftUI, etc.) using its established patterns,
navigation library, and component primitives. If no environment exists yet, choose the
framework appropriate to the project (the design is Android-first: 390 × 844 dp,
Material-style gesture nav bar) and implement there.

The HTML uses a small custom streaming component runtime (`.dc.html` files with a
template + logic class). Ignore that runtime entirely — read the markup for structure,
copy, colors, type and spacing; read the logic class only to understand navigation.

## Fidelity
**High fidelity.** Final colors, typography, spacing, copy (Vietnamese), iconography and
interaction targets. Recreate pixel-faithfully using the codebase's own primitives.

Navigation is real; **application state is not** — this is a tap-through prototype.
"Đã uống" (dose taken), wallet balance, toggles and form fields are static presentation.
The implementer owns real state (see *State Management*).

## Design language (read this first — it drives every screen)
An editorial "broadsheet" system, from the project's bound Broadsheet design system:

- **Paper ground, ink text.** Background `#f3f2f2`, text `#201e1d`. No dark surfaces
  except three deliberate full-bleed screens (see below).
- **One serif for everything**, including UI chrome: **Source Serif 4** (300–700, true
  italic). No sans-serif anywhere. Never substitute a system sans.
- **No cards, no rounded containers, no elevation** in normal layout. Hierarchy comes
  from type scale, whitespace and **hairline rules**. Radius is 2px where a fill needs
  an edge at all.
- **Newspaper masthead per screen.** Every screen opens with: status bar → **4px solid
  ink bar** → kicker (uppercase, letterspaced, primary green, 10px) + serif title (23px
  /1.06, weight 600) → **1px ink rule**. That thick–thin pair is the app's signature.
- **Lists are newspaper listings**: rows separated by 1px `#d7d3d3` hairlines, never
  boxes. Row highlight = tinted background bleeding to the screen edges (negative
  horizontal margin equal to the 20px page padding) + a 1px ink bottom rule.
- **Uppercase letterspaced micro-labels** (`letter-spacing: .16–.20em`) as section
  headers, in neutral-700 or the accent.
- **Numerals are tabular** wherever they line up (times, doses, money, vitals).

### Color roles
| Role | Value | Used for |
| --- | --- | --- |
| Primary (green) | `#1a391a` | Every interactive element, primary buttons, active tab, kickers, "good"/adherent states, progress fills, the offline-alarm screen |
| Primary hover | `#2b5527` | Primary button hover |
| Primary tint | `#edf1eb` | Selected rows, info panels, AI-message tint, "safe" matrix cells |
| Primary tint 2 | `#d5dfd1` | Avatar fills |
| Primary mid | `#4a7343`, `#7d9a76`, `#adc0a7` | Chart bars, waveform bars, concentric rings, dark-screen secondary text |
| Accent (red) | `#c01813` | **Drug-safety warnings and money leaving the wallet only.** Never decoration |
| Accent deep | `#9c110d` | Red text on tinted red ground (contrast) |
| Accent deeper | `#740d0a` | Red headline text on `#f9d5d3` |
| Accent tint | `#fdeeed` | Warning strips, allergy tags |
| Accent tint 2 | `#f9d5d3` | "Needs attention" matrix cells, severe allergy tags |
| Ground | `#f3f2f2` | Page |
| Surface | `#eae9e9` | Incoming chat bubbles, quoted speech, image placeholders |
| Neutral 200–300 | `#eae7e7`, `#d7d3d3` | Hover tint, hairline rules, off toggles, unemphasised fills |
| Neutral 400–500 | `#bab6b6`, `#9b9797` | Secondary field underlines, placeholder text, disabled |
| Neutral 600–900 | `#7d7979`, `#605d5d`, `#444141`, `#2d2b2b` | Meta text, labels, body copy |
| Dark screens | `#141312`, `#242220`, `#2f2c2a` | Camera viewport and video call only |

In the HTML these are written as `var(--color-bg | -text | -surface | -neutral-200…900)`
from the Broadsheet stylesheet; the two brand values `#1a391a` / `#c01813` are literals
(they are the user's specified primary and accent, and override Broadsheet's own cyan/
magenta). In the target codebase, define all of them as named tokens.

### Type scale (in-device, 390dp wide)
| Use | Size / line-height / weight | Notes |
| --- | --- | --- |
| Splash wordmark | 56px / .94 / 600, `-.03em` | Screen 01 only |
| Alarm clock figure | 64px / .9 / 600, `-.03em` | Screen 25, tabular |
| Big money / vitals | 34–38px / 1.05 / 600, `-.02em` | Wallet, top-up, BP reading |
| Editorial headline | 29–30px / 1.06 / 600, `-.02em` | Daily tip, alarm drug name |
| Screen title | 23px / 1.06 / 600, `-.012em` | The masthead title on every screen |
| Section heading | 21–24px / 1.15 / 600 | Profile name, sheet titles |
| Stat figure | 25px / 1.2 / 600 | Health-record 2×2 grid |
| List row title | 15–16.5px / 1.2 / 600 | |
| Body / field value | 14–17px / 1.5–1.6 / 400 | **14px is the floor for content** |
| Meta / secondary | 11–12.5px / 1.45–1.55 / 400 | neutral-700 |
| Micro-label (uppercase) | 10–10.5px, `letter-spacing .14–.20em`, 600 | Kickers, section headers, tags |
| Tab bar label | 10.5px uppercase, `.11em`, 600 | |

Accessibility floor, stated in the design and to be honoured: **content text ≥ 14px,
micro-labels ≥ 10px, touch targets ≥ 44dp.** The audience includes users 65+.

### Spacing & geometry
- Screen: 390 × 844. Page padding **20px** horizontal; content top padding 14–18px.
- Vertical rhythm between blocks: **12–16px** (`gap`), sections separated by whitespace
  or a hairline, never a card.
- List row padding: **11–13px vertical**, hairline bottom.
- Radius: **2px** on fills and buttons; **50%** on avatars and circular controls only.
- Primary button: full width, 14px padding, 14.5px/600 label, `letter-spacing .04em`.
- Secondary button: transparent, 1px `#201e1d` border, 12px padding, 13.5px/400.
- Toggle: 40 × 22 pill, 18px knob; on = `#1a391a`, off = `#d7d3d3`.
- Gesture nav indicator: 104 × 3, `rgba(32,30,29,.42)`, centred, 8px above bottom edge.
- Icons: **Phosphor duotone** throughout (`ph-duotone ph-*`), 17–24px inline.
- Only elevation in the whole design: the device bezel shadow on the presentation board.

## Screenshots

`screenshots/` holds one PNG per screen at the design size (**390 × 844**, 1×), plus
`screenshots/index.html` — a contact sheet of all 44 with numbers, Vietnamese/English
names and flow group. Open that file first for a visual index; open a single PNG when
implementing one screen.

Filenames are `NN-slug.png`, where `NN` matches the screen number used throughout this
document and the `sNN` id in `Screen.dc.html`:

| # | File | Screen |
| --- | --- | --- |
| 01 | `01-splash.png` | Khởi động · Splash |
| 02 | `02-dang-nhap.png` | Đăng nhập · Sign in |
| 03 | `03-otp.png` | Xác thực OTP |
| 04 | `04-quen-mat-khau.png` | Quên mật khẩu · Password reset |
| 05 | `05-chon-vai-tro.png` | Chọn vai trò · Role select |
| 06 | `06-cap-quyen.png` | Cấp quyền · Permissions |
| 07 | `07-ho-so.png` | Hồ sơ của tôi · Profile |
| 08 | `08-sua-ho-so.png` | Sửa hồ sơ & avatar |
| 09 | `09-ho-so-suc-khoe.png` | Hồ sơ sức khỏe · Health record |
| 10 | `10-them-di-ung.png` | Thêm dị ứng · Add record |
| 11 | `11-gia-dinh.png` | Gia đình · Family list |
| 12 | `12-them-qr.png` | Thêm bằng QR / SĐT |
| 13 | `13-quyen-caregiver.png` | Quyền Caregiver |
| 14 | `14-timeline-hom-nay.png` | Trang chủ · Timeline (Today) |
| 15 | `15-ghi-nhan-da-uong.png` | Ghi nhận đã uống · Dose logged |
| 16 | `16-che-do-nguoi-nha.png` | Chế độ Người nhà · Caregiver mode |
| 17 | `17-meo-hom-nay.png` | Mẹo hôm nay · Daily tip |
| 18 | `18-don-thuoc.png` | Đơn thuốc của tôi · Prescriptions |
| 19 | `19-them-thuoc-thu-cong.png` | Thêm thuốc thủ công |
| 20 | `20-quet-don-thuoc.png` | Quét đơn thuốc · OCR capture |
| 21 | `21-ai-xu-ly.png` | AI đang xử lý · OCR pipeline |
| 22 | `22-xac-nhan-ocr.png` | Xác nhận kết quả OCR |
| 23 | `23-canh-bao-xung-dot.png` | Cảnh báo xung đột · Conflict alert |
| 24 | `24-tuong-tac-da-thuoc.png` | Tương tác đa thuốc · Interactions |
| 25 | `25-bao-thuc-offline.png` | Báo thức offline · Offline alarm |
| 26 | `26-nhac-mua-thuoc.png` | Nhắc mua thêm thuốc · Refill |
| 27 | `27-ai-giai-thich-don.png` | AI giải thích đơn · AI explainer |
| 28 | `28-tro-ly-ai-chat.png` | Trợ lý AI · chat |
| 29 | `29-nhap-bang-giong-noi.png` | Nói bằng giọng nói · Voice input |
| 30 | `30-ai-tao-lich-nhac.png` | AI tạo lịch nhắc · Agent CRUD |
| 31 | `31-gap-duoc-si.png` | Gặp dược sĩ · Book pharmacist |
| 32 | `32-dang-ghep-ca.png` | Đang ghép ca · Matching |
| 33 | `33-chat-real-time.png` | Chat real-time · Live chat |
| 34 | `34-goi-video.png` | Gọi video · Telehealth call |
| 35 | `35-danh-gia.png` | Kết thúc & đánh giá · Rating |
| 36 | `36-tra-cuu-duoc-thu.png` | Tra cứu dược thư · Dictionary |
| 37 | `37-chi-tiet-thuoc.png` | Chi tiết thuốc · Drug detail |
| 38 | `38-nap-tien.png` | Nạp tiền vào ví · Top up |
| 39 | `39-vi-giao-dich.png` | Ví & giao dịch · Wallet |
| 40 | `40-chi-so-theo-doi.png` | Chỉ số theo dõi · Vitals |
| 41 | `41-xuat-bao-cao-pdf.png` | Xuất báo cáo PDF · Report export |
| 42 | `42-gui-khieu-nai.png` | Gửi khiếu nại · Report issue |
| 43 | `43-dong-bo-offline.png` | Đồng bộ offline · Sync queue |
| 44 | `44-cai-dat.png` | Cài đặt · Settings |

**How to use them.** The PNGs are for *review and reference* — layout, hierarchy, copy and
color at a glance. They are DOM captures at 1×, so a few uppercase letterspaced
micro-labels and tight button labels wrap slightly differently than in the live prototype.
**The prototype markup, not the PNG, is the source of truth** for exact type sizes,
spacing and states; measure from `Screen.dc.html` and the token tables in this document.
The screenshots show a single default state per screen (no hover, focus, pressed, empty or
error variants).

## Screens / Views

Numbering below matches the on-screen labels and the `sNN` ids in `Screen.dc.html`.
Each entry gives: purpose → layout → notable components → navigation out.

### Group A — Xác thực & Onboarding (DFOI-01, 02)

**01 · Khởi động (Splash)** — Session bootstrap.
Full paper, 5px ink bar at top, 34px side padding. Kicker `MEDICATION ADHERENCE ·
TELEHEALTH`; wordmark "AN / DƯỢC" 56px on two lines; 1px rule; 15px promise line (max
250px measure). Footer: spinner icon + "Đang khởi tạo phiên Firebase Auth…", 2px
progress track `#d7d3d3` with 64% green fill, then `v1.0 · Prototype · Chạm để tiếp tục`.
Whole screen is tappable → 02.

**02 · Đăng nhập (Sign in)** — Email/phone login.
Masthead `AUTHENTICATION · DFOI-01` / "Đăng nhập". Segmented control (2-up, 1px ink
border, active half = green fill, uppercase 12.5px). Phone field: label + `+84` prefix +
value on a **1.5px ink underline** (the focused-field treatment); password field on a 1px
`#bab6b6` underline with an eye icon. Row: checkbox "Ghi nhớ đăng nhập" / underlined
"Quên mật khẩu?" → 04. Primary "Tiếp tục" → 03. `hoặc` divider (hairline–label–hairline).
Two outlined social buttons (Google, Zalo) → 05. Footer "Chưa có tài khoản? **Đăng ký
ngay**" → 05.

**03 · Xác thực OTP** — 6-digit phone OTP.
Back arrow → 02. 6 boxes in a grid, 56px tall: filled digits get a 1.5px ink border, the
active box a green border on `#edf1eb`, the empty box a 1px `#d7d3d3` border. Resend
countdown `00:42` (tabular). Primary "Xác thực" → 05. Footer note with shield icon on a
hairline, 11.5px.

**04 · Quên mật khẩu** — Reset link request.
Single field, primary "Gửi liên kết đặt lại" → 03, an `#edf1eb` info panel (15-minute
expiry), outlined "Quay lại đăng nhập" pinned to the bottom.

**05 · Chọn vai trò (Role select)** — DFOI-02. Title wraps to two lines.
Three full-bleed rows (negative 20px margins), hairline-separated: **Bệnh nhân**
(selected: `#edf1eb` fill + 4px green left border + check-circle), **Người nhà ·
Caregiver**, **Dược sĩ** (with a red `Cần duyệt` tag — admin approval, DFOI-22). Each row:
24px duotone icon + 16.5px/600 title + 12.5px description. Note about changing later.
Primary "Tiếp tục" → 06.

**06 · Cấp quyền (Permissions)** — Three permission rows numbered `01/02/03` in 26px/600
green (grey for the off one), each with title, rationale and a toggle: notifications (on),
camera (on), background sync (off). Primary "Bắt đầu dùng An Dược" → 14; ghost "Để sau" → 14.

### Group B — Hồ sơ & Sức khỏe (DFOI-03, 04)

**07 · Hồ sơ của tôi (Profile)** — Tab: *Tôi*.
74px circular avatar (initials on `#d5dfd1`, 1px `#adc0a7`) + name 21px/600 + uppercase
green meta `Bệnh nhân · ID #AD-10482`. Outlined full-width "Chỉnh sửa hồ sơ" → 08.
Section `THÔNG TIN CÁ NHÂN`: four label/value hairline rows. Section `KHÁC`: four
chevron rows → 09, 40, 39, 44.

**08 · Sửa hồ sơ & avatar** — Centred 88px avatar with a 30px green camera badge
(bottom-right, overlapping) and the caption `TẢI LÊN CLOUD STORAGE`. Name on a 1.5px ink
underline, phone and DOB on 1px underlines, gender as a 3-up chip row (selected = green
border + `#edf1eb`). Primary "Lưu thay đổi" → 07.

**09 · Hồ sơ sức khỏe (Health record)** — Trailing masthead label `JSON`.
2×2 stat grid built as a `#d7d3d3` 1px gap over paper cells (no borders): Nhóm máu **O+**
(green), Chiều cao 158cm, Cân nặng 54kg, BMI 21.6 — figures 25px/600 with 12px units.
`TIỀN SỬ DỊ ỨNG` in red with a count, then red tags (Penicillin · Cao; Aspirin · Trung
bình; Tôm cua · Cao — the severe one on `#f9d5d3`). `BỆNH MÃN TÍNH` in green with green
tags. A `LƯU TRỮ` note explains the flexible JSON shape
(`health_profile.allergies[]`, monospace inline) and that it is the source for the RAG
conflict check (DFOI-11). Primary "Thêm bản ghi sức khỏe" → 10.

**10 · Thêm dị ứng (Add record)** — Segmented Dị ứng / Bệnh mãn tính. Search field with a
text cursor bar and live suggestions where the matched prefix is bold (`**Ceph**alexin`,
`**Ceph**triaxone`) plus their drug class; a red hint about picking the exact active
ingredient. Severity as three radio rows (Nhẹ / Trung bình / Cao — selected is
`ph-radio-button` in red, bold, on a 1px ink rule). Primary "Lưu vào hồ sơ" → 09.

### Group C — Gia đình & Caregiver (DFOI-05)

**11 · Gia đình (Family list)** — Tab: *Gia đình*. Trailing `3 người`.
Explainer line, then three member rows: 42px avatar, name, relation + phone, and a status
tag — `CAREGIVER` (green tint), `CHỈ XEM` (neutral), and a pending invite in red
(`#f9d5d3` avatar, "Chờ xác nhận lời mời · 2 ngày"). Outlined "Quản lý quyền Caregiver"
→ 13. A green-tint switch panel "Chuyển sang chế độ Người nhà" → 16. Primary "Thêm
thành viên" → 12.

**12 · Thêm bằng QR / SĐT** — 196px white QR plate (1px ink border, 12px padding; the
pattern is a CSS cross-hatch placeholder with a centred `ph-qr-code` glyph — replace with
a real QR renderer), code `AD-10482` and instruction. `hoặc` divider. Phone field on a
1.5px ink underline. Relation chips (Con trai selected). Primary "Gửi lời mời" → 13.

**13 · Quyền Caregiver** — Member header (46px avatar + confirmed date) over a 1px ink
rule. Four permission rows with title + rationale + toggle: view today's schedule (on),
receive cross-alerts via FCM after 30 min (on), edit prescriptions (**off** — the
deliberate default), view health record and vitals (on). Red warning panel about
sensitive data. Primary "Xác nhận quyền" → 11.

### Group D — Hôm nay & Theo dõi (DFOI-06, 13, 31)

**14 · Trang chủ · Timeline (Today)** — the app's home. Tab: *Hôm nay*.
Masthead kicker is the date (`HÔM NAY · THỨ BA 04.08`), title "Chào bà Lan", trailing
`6/8 LIỀU`.
1. **Red conflict strip** (`#fdeeed`, 4px `#c01813` left border): kicker `CONFLICT ALERT ·
   DFOI-11`, one-sentence explanation, arrow → 23.
2. `TIMELINE HÔM NAY` label + "75% tuân thủ" + a 3px progress track with green fill.
3. **Dose rows**: 46px tabular time gutter, drug name 15px/600, dose + instruction meta,
   and a right-hand state — green check + "Đã uống" (07:00 ×2), `Chưa đến` in neutral-500
   (19:00, 21:00). The **due dose** (12:00 Insulin Mixtard) is the full-bleed highlight
   row: `#edf1eb`, green tabular time, 1px ink bottom rule, and a small green **"Đã uống"**
   button → 15.
4. Footer teaser above a 1px ink rule: `DAILY TIP · DFOI-31` + headline → 17.

**15 · Ghi nhận đã uống (Dose logged)** — A **bottom sheet over a `rgba(32,30,29,.45)`
scrim**: 4px green top border, 46px grab handle, 56px green check-circle, kicker `DOSE
LOGGED · DFOI-06`, 24px centred confirmation, then four hairline rows (liều, giờ theo
lịch, ghi nhận lúc **12:04 · đúng giờ**, đồng bộ "Đã lưu offline · chờ sync"), a note that
the caregiver sees this within seconds (DFOI-13). Primary "Xong" → 14; red underlined
"Bỏ qua liều này" → 14.

**16 · Chế độ Người nhà (Caregiver mode)** — DFOI-06/13. Tab: *Hôm nay*.
Segmented role switch (left half "Tôi là bệnh nhân" → 14, right half active "Người nhà").
Patient selector row (44px avatar, "Bà Nguyễn Thị Lan", "Mẹ · 68 tuổi · ĐTĐ type 2, THA",
caret) over a 1px ink rule. **Red push-notification strip** (`PUSH FCM · 12:34`, "Mẹ chưa
uống Insulin Mixtard — trễ 34 phút") → 25. `TUÂN THỦ 7 NGÀY`: seven bars, 74px band —
green for adherent days, **`#c01813` for the missed day (T4)**, `#7d9a76` + green bold
label for today. `LIỀU HÔM NAY`: three hairline rows with states (Đã uống / **Bỏ liều** in
red / Chưa đến). Outlined "Gọi nhắc mẹ" → 33.

**17 · Mẹo hôm nay (Daily tip)** — DFOI-31. A newspaper article: date + topic label, 29px
editorial headline, a **150px halftone-screened image placeholder** (the Broadsheet
`.halftone` dot screen — swap for a real photo), two 14.5px/1.6 body paragraphs with a
true-italic emphasis, a source/disclaimer line above a hairline. Primary "Hỏi trợ lý AI về
thuốc này" → 28.

### Group E — Đơn thuốc & OCR (DFOI-09, 10)

**18 · Đơn thuốc của tôi (Prescriptions)** — Tab: *Thuốc*. Trailing `2 đơn`.
Two large action tiles side by side: **Quét đơn thuốc** (green fill, scan icon, `OCR ·
DFOI-10`) → 20, and **Thêm thủ công** (outlined, green plus icon) → 19. `ĐANG DÙNG`:
two prescription blocks (title + source, drug count / red alert count, a 12px drug list,
and tags) → 27 and → 23. `CÔNG CỤ`: three chevron rows → 24, 26, 36.

**19 · Thêm thuốc thủ công** — Drug name on a 1.5px ink underline with a search icon;
form/dose two-up; **doses-per-day stepper** (34px −/+ squares, the + filled green, 24px
tabular count); reminder-time chips (07:00, 19:00 selected green; a dashed "+ giờ" chip);
days and meal two-up; a hairline-bracketed toggle row "Nhắc trước 10 phút / Báo thức chạy
offline". Primary "Lưu lịch nhắc" → 18.

**20 · Quét đơn thuốc (OCR capture)** — **Dark screen** (`#141312`). Light status bar,
close × → 18, centred kicker `OCR CAPTURE · DFOI-10` + title, flash icon. Viewport
`#242220` with a faint scan-line texture, a 1px translucent frame inset, four 34px white
**corner brackets**, and a 2px `#c01813` scan line with a glow. Hint copy over it. Two
option chips (green outline / translucent). Shutter row: 44px gallery square, **74px white
shutter** with a 5px translucent ring and a green camera glyph → 21, 44px flip icon.
Light gesture indicator.

**21 · AI đang xử lý (OCR pipeline)** — Back on paper. 172px captured-image placeholder
(inset ruled-paper texture + a green scan line + `ẢNH ĐÃ CHỤP` corner label). 3px progress
track at 72%. Five pipeline rows: two done (green check + duration), one **running**
(spinner, bold, 1px ink rule, "đang chạy"), two pending at 50% opacity. Note that the
original image is retained. Primary "Xem kết quả" → 22.

**22 · Xác nhận kết quả OCR (OCR review)** — Trailing `94% KHỚP`. Red banner "2 dòng có độ
tin cậy thấp". Five extracted drug rows: name + parsed schedule + a **confidence tag**
(99/98/96% green tint, 88% neutral). The low-confidence row (**71%**) is the full-bleed
red highlight: `#fdeeed`, 1px `#c01813` bottom rule, a pencil glyph after the name, and
"Liều đọc được: '10 UI' — cần xác nhận". Source/prescriber footer above a 1px ink rule.
Primary "Lưu & kiểm tra an toàn" → 23; underlined "Sửa thủ công từng dòng" → 19.

### Group F — An toàn thuốc & Báo thức (DFOI-11, 12, 30, 33, 34)

**23 · Cảnh báo xung đột (Conflict alert)** — DFOI-11. **The masthead switches to red**:
the 4px top bar and the 1px rule under the title are `#c01813`, and the kicker is
`CONFLICT ALERT · RAG AI · DFOI-11`. Title "Xung đột với tiền sử dị ứng".
Conflict panel (`#fdeeed`, 4px red left border): a solid-red `MỨC ĐỘ CAO` tag + "Không nên
dùng", then **Amoxicillin 500mg ⟷ Dị ứng Penicillin** at 16px/600 in `#740d0a` with a
双-arrow glyph between. `AI GIẢI THÍCH`: two 14.5px/1.6 paragraphs (beta-lactam ring,
5–10% cross-reactivity, alternatives). `TRÍCH DẪN NGUỒN` between hairlines: monograph page
plus the matched profile field in red. Primary green "Hỏi dược sĩ ngay" → 31; two-up
outlined "Xem tương tác khác" → 24 and red-outlined "Vẫn lưu đơn" → 18. Closing 11px
disclaimer.
*Open product question flagged in the design: should this alert **block** saving?*

**24 · Tương tác đa thuốc (Interactions)** — DFOI-33. Trailing `5 THUỐC`.
A **5×5 matrix**: 74px row-label column + five columns of 3-letter codes; cells are 26px
blocks — `#eae7e7` on the diagonal, `#edf1eb` safe, `#f9d5d3` needs-attention. A legend
with 11px swatches. Then two interaction detail blocks over a 1px ink rule, each with a
`TRUNG BÌNH` tag and a plain-language consequence + action. Primary "Nhờ dược sĩ xem lại
đơn" → 31.

**25 · Báo thức offline (Offline alarm)** — DFOI-12. **Full-bleed `#1a391a` screen**, text
`#f3f2f2`. Status bar shows airplane mode. Kicker `OFFLINE ALARM · DFOI-12` in
`#adc0a7`; **64px tabular clock 19:00**; a translucent 1px rule; then "Đã đến giờ uống
thuốc" (15px `#adc0a7`) over the drug name at 30px/600 and the dose in `#d5dfd1`; two
outlined status chips (`KHÔNG CÓ MẠNG`, `LOCAL NOTIFICATION`). Bottom: a **17px-padded
white button** "Tôi đã uống" → 15, an outlined "Nhắc lại sau 10 phút" → 14, and a note
that the caregiver is alerted after 30 minutes. Light gesture indicator.
Must fire from a local/OS-scheduled notification with **no network**.

**26 · Nhắc mua thêm thuốc (Refill)** — DFOI-34. Four drug rows, each: name + days
remaining (red `Còn 3 ngày` / `#9c110d` 6 days / green 18 and 21), a 4px stock bar (fill
color matches the urgency, track `#f9d5d3` when critical else `#eae7e7`), and a "N viên ·
dose/day" line. A hairline-bracketed toggle "Nhắc trước khi hết / 3 ngày trước". Primary
"Tìm nhà thuốc gần đây" → 36; outlined "Cập nhật số viên còn lại".

**27 · AI giải thích đơn (AI explainer)** — DFOI-30. Green-tint AI banner naming the source
prescription. Three drug blocks, hairline-separated: name 16px/600 + a green class tag,
then bold-labelled lines **Để làm gì** / **Cách dùng** / **Lưu ý** (the last in `#9c110d`).
Disclaimer above a 1px ink rule. Two-up: green "Hỏi thêm AI" → 28, outlined "Xuất PDF cho
mẹ" → 41.

### Group G — Trợ lý AI (DFOI-14, 15)

**28 · Trợ lý AI · chat** — Tab: *Trợ lý*. Trailing model label.
Chat column, 11px gaps. Incoming bubbles: `#eae9e9`, 82–88% max width, a `TRỢ LÝ`
micro-label, 14px/1.5 text, radius 2px. Outgoing: `#1a391a` on `#f3f2f2` text, right
aligned. One AI answer carries a red caution sentence and two **suggested-action chips**
(green outline → 31, neutral outline → 40). The last AI turn is a **green-tint agent card**
with a 3px green left border, kicker `AGENT ACTION · DFOI-15`, and a drafted reminder →
30. Composer above a 1px ink rule: placeholder field + a 42px circular green **mic**
button → 29.

**29 · Nói bằng giọng nói (Voice input)** — Twelve 6px waveform bars (heights 26–104px)
in four green ramp steps; kicker `SPEECH TO TEXT · TIẾNG VIỆT`; the live transcript as a
**21px/600 quoted sentence**; a reassurance line. Controls: 52px outlined cancel, **74px
`#c01813` stop** → 30, 52px outlined keyboard → 28.

**30 · AI tạo lịch nhắc (Agent CRUD)** — DFOI-15. A `#eae9e9` "Bạn đã nói" quote block.
Then the **extracted-fields panel**: a 1px ink border with a solid green header strip `AI
ĐÃ TRÍCH XUẤT`, and five label/value rows inside (thuốc, liều, giờ 20:00 tabular, tần
suất, and `Hành động — CREATE reminder` in green). A green-tint safety panel (no conflict
with allergies or the 5 current drugs; 2-hour spacing advice). `NHẬT KÝ AGENT`: four
monospace 10.5px log lines. Primary "Xác nhận thêm lịch" → 18; outlined "Sửa chi tiết" → 19.

### Group H — Tư vấn dược sĩ (DFOI-16, 17, 18, 29)

**31 · Gặp dược sĩ (Book pharmacist)** — Segmented Tư vấn ngay / Đặt lịch sau. `CHỦ ĐỀ`
chips (the red "Xung đột dị ứng" preselected because the user arrived from 23).
`4 DƯỢC SĨ ĐANG TRỰC` over a 1px ink rule: pharmacist rows with 44px avatar, name + a 7px
green online dot, specialty/experience, a green rating line (★ 4.9 · 312 ca · trả lời ~2
phút), and right-aligned price + "/15 phút". A busy pharmacist is at 55% opacity with a
grey dot. Wallet balance row above the primary "Yêu cầu tư vấn · 50.000₫" → 32.

**32 · Đang ghép ca (Matching)** — A 180px target of **three concentric 1px rings**
(`#adc0a7`, `#7d9a76`, `#4a7343`) around a 66px green circle with a first-aid glyph.
Kicker `ĐANG GHÉP CA`, 22px status line, tabular elapsed `00:12`. Three checklist rows:
funds held, prescription + allergy profile attached, waiting for acceptance (spinner).
Primary "Vào phòng chat" → 33; red underlined "Huỷ yêu cầu & hoàn tiền" → 31.

**33 · Chat real-time (Live chat)** — DFOI-17. **Custom masthead**: back → 31, 34px
avatar, name + a green online dot and "Đang trực · còn 11:42", and a 34px green **video
button** → 34, over the 1px ink rule.
Messages: a centred date/time label, `#eae9e9` incoming, green outgoing, an **outlined
attachment bubble** (file glyph + `don-thuoc-02-08.pdf` + size), a bolded drug
recommendation, and a **green-tint pharmacist note card** ("Dược sĩ ghi chú vào hồ sơ")
with a 3px left border. A "đang nhập…" line. Composer: paperclip + field + a
red-outlined uppercase **"Kết thúc"** → 35.

**34 · Gọi video (Telehealth call)** — DFOI-29. **Dark full-bleed**: `#242220` with
scan-line texture and a centred `VIDEO DƯỢC SĨ · 720P` placeholder label. Overlay header:
kicker `TELEHEALTH · DFOI-29`, pharmacist name 17px/600, tabular `04:32 · kết nối tốt`,
and a **96 × 128 self-view** tile (1px translucent border). Bottom: a translucent note
strip with a `#7d9a76` left border, then controls — two 52px translucent circles (mic,
cam), a **66px `#c01813` end-call** → 35, a 52px chat → 33, a 52px more.

**35 · Kết thúc & đánh giá (Rating)** — DFOI-18. Four summary hairline rows (dược sĩ,
thời lượng, **chi phí 50.000₫ · đã trừ từ ví**, ghi chú vào hồ sơ). `BẠN ĐÁNH GIÁ PHIÊN
NÀY`: five 33px Phosphor stars, four filled green, one `#bab6b6`, with "4/5 · Hữu ích".
`ĐIỀU GÌ TỐT?` chips (two selected green). A 66px comment box with placeholder. Primary
"Gửi đánh giá" → 14; small red underlined "Có vấn đề? Gửi khiếu nại" → 42.

### Group I — Dược thư (DFOI-19)

**36 · Tra cứu dược thư (Dictionary)** — A boxed search row (1px ink border, 11px padding,
green glyph). `TÌM GẦN ĐÂY` chips on `#eae9e9`. `NHÓM THUỐC PHỔ BIẾN` over a 1px ink
rule: four rows with a 34px `#edf1eb` icon tile, class name, examples + monograph count,
and a green arrow → 37. Footer note that content is ingested from the admin-uploaded
national formulary PDF (DFOI-23) and vector-indexed for search and RAG.

**37 · Chi tiết thuốc (Drug detail)** — Trailing `500MG`. Three tags: two green class tags
and a **red `BẠN DỊ ỨNG NHÓM NÀY`** — the personalised warning. Italic generic name.
Sections over a 1px ink rule: `CHỈ ĐỊNH`, `LIỀU DÙNG NGƯỜI LỚN`, then a red
`CHỐNG CHỈ ĐỊNH` panel (`#fdeeed`, 4px red left border) that names the user's own record,
then `TƯƠNG TÁC ĐÁNG CHÚ Ý` as two hairline rows with red/neutral consequences. Two-up:
green "Hỏi dược sĩ" → 31, outlined "Thêm vào lịch" → 19. Centred source/date line.

### Group J — Ví & Thanh toán (DFOI-20, 21)

**38 · Nạp tiền vào ví (Top up)** — Balance block over a 1px ink rule (34px/600 with a
19px ₫). Amount chips 3-up (200.000₫ selected green) plus the value echoed on a 1.5px ink
underline. `PHƯƠNG THỨC`: three radio rows (MoMo selected, masked account; VNPay QR; card).
A summary block (nạp / phí 0₫ / **số dư sau nạp** bold above a hairline). Primary
"Nạp 200.000₫" → 39, plus a note that wallet funds are used as consultation deposits and
refunded if unmatched.

**39 · Ví & giao dịch (Wallet)** — DFOI-20/21. Header: balance 34px/600 left, "Đang tạm
giữ 50.000₫" right, over a 1px ink rule. Two-up green "Nạp tiền" → 38 / outlined "Rút
tiền". `GIAO DỊCH GẦN ĐÂY`: four hairline rows, each with description + timestamp/status
and a signed amount — **green `+` for money in, `#c01813` `−` for money out**. Footer
note: pharmacist wallet and payout requests (DFOI-21) share this infrastructure but live in
the pharmacist app and the admin web console (DFOI-27).

### Group K — Chỉ số & Báo cáo (DFOI-32, 36)

**40 · Chỉ số theo dõi (Vitals)** — DFOI-36. Segmented Huyết áp / Đường huyết.
Latest reading **138/86** at 38px/600 with a 20px neutral slash, "Hơi cao · mạch 78" in
`#9c110d`, and a right-aligned 7-day average. Chart between hairlines: an SVG with three
`#d7d3d3` gridlines, a **2.5px `#1a391a` systolic polyline** and a **2px dashed
`#c01813` diastolic polyline**, eight day labels, and a swatch legend. `LỊCH SỬ GHI`:
three hairline rows. Two-up green "Thêm chỉ số" / outlined "Xuất báo cáo" → 41.

**41 · Xuất báo cáo PDF (Report export)** — DFOI-32. Range chips 3-up (30 ngày selected).
`NỘI DUNG ĐƯA VÀO BÁO CÁO`: five checkbox rows (four checked green, one unchecked
neutral). Over a 1px ink rule: an 88px white **QR plate** beside "Kèm mã QR xác thực" and
the rationale (doctors scan to open the authoritative online copy — tamper-proofing).
Primary "Tạo PDF (4 trang)", then a **generated-file row** (outlined, red PDF glyph,
filename + size + timestamp, green share glyph).

### Group L — Hỗ trợ, Sync & Cài đặt (DFOI-24, 25, 28, 13)

**42 · Gửi khiếu nại (Report issue)** — DFOI-28. Category chips (Chất lượng tư vấn
selected). "Liên quan tới" as a select row on a 1px ink underline with a caret. A 118px
textarea with placeholder. Attachment row: a 64px dashed-border add tile + a 64px
`#eae9e9` thumbnail placeholder. Over a hairline, `KHIẾU NẠI TRƯỚC ĐÓ` with one resolved
ticket. Primary "Gửi khiếu nại" → 44 + a 24-hour SLA note.

**43 · Đồng bộ offline (Sync queue)** — DFOI-24/25. Red status panel (cloud-slash glyph):
"Đang ngoại tuyến — 3 thay đổi đang chờ đẩy lên máy chủ". `HÀNG ĐỢI GHI`: four rows with a
red clock glyph (or a green check for the synced one at 60% opacity), the human action, and
the **entity/operation in meta** (`dose_log · tạo offline`, `vital_record`,
`reminder · 19:00 → 19:30`). Over a 1px ink rule, `THIẾT BỊ CỦA BẠN`: this Android device
(red "Chờ sync") and a web session (green "Mới nhất 12:58"), plus a note explaining
**silent FCM** cross-device alarm dismissal (DFOI-25). Primary "Thử đồng bộ ngay" → 14 and a
last-sync line stating **last-write-wins** conflict resolution.

**44 · Cài đặt (Settings)** — DFOI-13/26. Tab: *Tôi*.
`THÔNG BÁO`: four toggle rows with rationale — medication alarms (on, runs offline),
cross-alerts to family via FCM after 30 min (on), multi-device alarms via silent FCM (on),
daily tips (off). `ỨNG DỤNG`: language (Tiếng Việt · EN), text size (Lớn), sync & offline
data with a red "3 chờ" badge → 43, complaints → 42, permissions & security. Red-outlined
**"Đăng xuất"** → 02, and a version line noting account banning (DFOI-26) is an admin web
function.

## Interactions & Behavior

**Navigation model.** A single stack with a persistent 5-tab bar on the four tab roots
(14 Hôm nay, 18 Thuốc, 28 Trợ lý, 11 Gia đình, 07/44 Tôi). Every other screen is pushed
with a back arrow in the masthead. Screens 15 (bottom sheet), 25 (full-screen alarm), 20
and 34 (dark camera/call) are **modal, outside the tab shell**.

Complete edge list (from → to), for wiring routes:
- 01 → 02 (tap anywhere) · 02 → 03, 04, 05 · 03 → 05 (back 02) · 04 → 03, 02
- 05 → 06 · 06 → 14 (both buttons)
- 07 → 08, 09, 40, 39, 44 · 08 → 07 · 09 → 10 (back 07) · 10 → 09
- 11 → 12, 13, 16 · 12 → 13 (back 11) · 13 → 11
- 14 → 23 (alert strip), 15 (dose button), 17 (tip) · 15 → 14 (both)
- 16 → 14 (role switch), 25 (push strip), 33 (call) · 17 → 28 (back 14)
- 18 → 19, 20, 23, 24, 26, 27, 36 · 19 → 18 · 20 → 21 (shutter), 18 (close)
- 21 → 22 · 22 → 23, 19 (back 20) · 23 → 31, 24, 18 (back 22)
- 24 → 31 (back 18) · 25 → 15, 14 · 26 → 36, 18 (back 18) · 27 → 28, 41 (back 18)
- 28 → 29 (mic), 30 (agent card), 31, 40 (chips) · 29 → 30 (stop), 28 (cancel, keyboard)
- 30 → 18, 19 (back 28) · 31 → 32 (back 14) · 32 → 33, 31
- 33 → 34, 35, 31 · 34 → 35, 33 · 35 → 14, 42
- 36 → 37 (all four class rows), back 18 · 37 → 31, 19 (back 36)
- 38 → 39 (back 39) · 39 → 38 (back 07) · 40 → 41 (back 07) · 41 (back 40)
- 42 → 44 (back 44) · 43 → 14 (back 44) · 44 → 43, 42, 02 (logout), back 07

**States to implement.**
- *Hover* (desktop/web parity only): primary button → `#2b5527`; outlined and ghost rows
  → `#eae7e7` tint; wall/thumbnail borders → green.
- *Focus*: 2px `#1a391a` outline, 2px offset. Never the browser/OS default ring.
- *Pressed*: one step past base (`#2b5527` on green; `#fdeeed` tint for red-outlined).
- *Disabled*: 45% opacity (used for the busy pharmacist and pending pipeline steps).
- *Loading*: 21 is the reference — a determinate progress track plus a per-step checklist
  with a spinner on the running step; 32 is the indeterminate variant (pulsing rings +
  elapsed counter).
- *Empty*: not designed. Needed for family with no members, no prescriptions, no vitals,
  no transactions — follow the same "label + one-line explanation + primary action"
  structure.
- *Error*: not designed beyond the OCR low-confidence and offline cases. Needed for OTP
  failure, payment decline, matching timeout, sync conflict.

**Animation** (none is scripted in the prototype — these are the intents):
- Screen push/pop: platform default. Keep it; the design has no custom choreography.
- Bottom sheet 15: slide up with the scrim fading in, ~220ms ease-out.
- Alarm 25: no animation; it must appear instantly from a notification.
- Waveform 29: bars animate to live mic amplitude.
- Rings 32: slow outward pulse, ~2s loop, staggered per ring.
- Progress 21: advances with real pipeline events, not a fake timer.

**Form validation** (not implemented in the prototype; required):
- Phone: Vietnamese format, `+84` normalised. OTP: 6 digits, resend after 60s, expire 15m.
- Allergy entry (10): the active ingredient **must** resolve to a formulary entry —
  free text breaks the RAG conflict check.
- Manual drug entry (19): at least one reminder time; days ≥ 1; dose > 0.
- Top-up (38): amount within min/max; method selected.
- Complaint (42): category + description ≥ 20 characters.

**Responsive.** Designed at one width (390dp). Content is vertical-flow and tolerates
taller devices; the only fixed-height blocks are the QR plates, chart, matrix and image
placeholders. Support OS text scaling up to ~130% (the design already promises a "Lớn"
text-size setting) — no line of copy may truncate at that scale.

## State Management

Client state per screen: current tab, navigation stack, role mode (patient | caregiver),
selected patient (caregiver mode), segmented-control selections, chip selections, toggle
values, form drafts, chat draft, call state.

Persistent/domain state:
- `user` (profile, avatar URL, role)
- `health_profile` — flexible JSON: `{ blood_type, height_cm, weight_kg, allergies: [{ agent, ingredient_id, severity }], chronic_conditions: [] }`
- `family_members` — `[{ user_id, relation, status, permissions: { view_schedule, cross_alerts, edit_prescriptions, view_health } }]`
- `prescriptions` → `medications` → `reminders` (time, dose, meal, lead-time)
- `dose_logs` — `{ reminder_id, scheduled_at, logged_at, status: taken | skipped | missed }`
- `conflicts` / `interactions` — server-derived, with citation refs
- `consultations` — `{ pharmacist_id, state: requested | matched | active | ended, deposit, rating }`
- `wallet` — balance, held amount, `transactions[]`
- `vitals` — `{ type: bp | glucose, values, measured_at }`
- `sync_queue` — pending offline writes with entity + operation, **last-write-wins**
- `reports`, `complaints`

Data/platform requirements implied by the design: Firebase Auth (email/phone + OTP), cloud
storage for avatars and prescription images, OCR + LLM extraction, a vector-indexed
formulary for search and RAG citations, FCM (visible cross-alerts + **silent** for
cross-device alarm dismissal), OS-level local notifications that fire with **no network**,
a realtime channel for chat, WebRTC for calls, a payment gateway (MoMo / VNPay / card),
and server-side PDF generation with a verification QR.

## Design Tokens

**Colors** — see the *Color roles* table above for the full set with usage. Brand:
primary `#1a391a`, primary-hover `#2b5527`, primary tints `#edf1eb` / `#d5dfd1`,
primary mids `#4a7343` / `#7d9a76` / `#adc0a7`; accent `#c01813`, accent-deep
`#9c110d` / `#740d0a`, accent tints `#fdeeed` / `#f9d5d3`. Ground `#f3f2f2`,
text `#201e1d`, surface `#eae9e9`, neutrals `#eae7e7` `#d7d3d3` `#bab6b6`
`#9b9797` `#7d7979` `#605d5d` `#444141` `#2d2b2b`. Dark surfaces `#141312`
`#242220` `#2f2c2a`. Scrim `rgba(32,30,29,.45)`; gesture indicator
`rgba(32,30,29,.42)` (light `rgba(243,242,242,.4)`).

**Spacing** — 5 / 10 / 15 / 20 / 30 / 40 (Broadsheet's 1.25×-density scale). In practice:
page padding 20, block gaps 12–16, row padding 11–13, chip padding 6–8 × 9–12.

**Typography** — Source Serif 4 only, weights 400/600 (+ true italic). Full scale in the
*Type scale* table. Micro-labels: uppercase, `letter-spacing .14–.20em`, weight 600.
Tabular numerals on all times, doses, money and vitals.

**Radius** — 2px (fills, buttons, tags, tiles), 12px pill for toggles, 50% circles.

**Shadows** — none inside the app. Board-level device bezel only:
`0 12px 32px rgba(45,43,43,.22)`.

**Rules/borders** — 1px `#d7d3d3` hairline (list separators), 1px `#201e1d` (section
close, masthead underline), 4px `#201e1d` (masthead top bar; `#c01813` on screen 23),
3px / 5px / 7px `#201e1d` (board-level furniture), 4px left border on alert panels,
1.5px `#201e1d` underline = focused field, 1px `#bab6b6` underline = idle field.

## Assets

- **Font**: Source Serif 4 — Google Fonts (`ital,opsz,wght@0,8..60,300..700;1,…`).
  Bundle it in the app; do not fall back to a system serif.
- **Icons**: Phosphor Icons, **duotone** weight (`@phosphor-icons/web` in the prototype;
  use the native/React package in the app). Icons used: cell-signal-full, wifi-high,
  battery-high/medium, airplane-tilt, arrow-left/right, arrows-left-right,
  arrows-clockwise, x, check-circle, check-square, square, circle, radio-button,
  circle-notch, clock-countdown, warning, warning-octagon, shield-check, info, eye,
  google-logo, chat-circle-dots, chat-circle-text, camera, images, scan, lightning,
  qr-code, calendar-blank, magnifying-glass, pencil-simple, plus, plus-circle, pill,
  list-checks, sparkle, users-three, user, user-circle, first-aid-kit, heartbeat, drop,
  thermometer, file-text, file-pdf, share-network, paperclip, microphone, stop-circle,
  keyboard, video-camera, phone-x, dots-three, dots-three-vertical, caret-down,
  star / star-fill, cloud-slash, bell-ringing.
- **Images**: none real. Two labelled placeholders — the daily-tip photograph (screen 17,
  carrying the Broadsheet `.halftone` newsprint dot screen) and the captured prescription
  (screen 21) — plus the dark camera/video viewports and two CSS cross-hatch QR plates
  (screens 12 and 41). **Supply real photography and a real QR renderer.**
- **Design system**: Broadsheet (`_ds/broadsheet-…/styles.css` + `_ds_bundle.js`) supplies
  the neutral ramps, type tokens and the `.halftone` treatment. The green/red brand pair
  overrides Broadsheet's own cyan/magenta accents.
- All names, doses, prices, ratings, timestamps and clinical text are **sample data** for
  layout review — not verified medical content.

## Files

| File | What it is |
| --- | --- |
| `An Duoc Mobile Prototype.dc.html` | The presentation board: design notes and use-case coverage, the live tap-through Android frame with a screen index, the flow map (12 groups A–L), the wall of all 44 screens, next steps and open questions. **Start here.** |
| `screenshots/index.html` | Contact sheet of all 44 screenshots with numbers, names and flow groups. |
| `screenshots/NN-slug.png` | One 390 × 844 PNG per screen (44 files). Review reference; the markup is the source of truth. |
| `Screen.dc.html` | **All 44 screen designs.** Each is one `<sc-if value="{{ show.sNN }}">` block containing a 390 × 844 root. This is the file to read for markup, copy, colors and spacing. |
| `TopBar.dc.html` | The shared masthead: status bar, 4px ink bar, kicker + title, optional back button and trailing label, 1px closing rule. Props: `kicker`, `title`, `back`, `onBack`, `trailing`. |
| `TabBar.dc.html` | The 5-tab bottom bar + gesture indicator. Props: `active` (`home|med|ai|family|me`), `nav`. |
| `_ds/broadsheet-…/styles.css` | Design tokens (color ramps, type, spacing, radius, shadow) and the `.halftone` / `.cmyk` print treatments. |
| `_ds/broadsheet-…/_ds_bundle.js` | The design system's compiled bundle (components + inlined separation filters). |
| `support.js` | The prototype's streaming runtime. **Ignore — not part of the design.** |

To read a single screen: open `Screen.dc.html` and search for `show.s23` (etc.); the
block that follows is that screen's complete markup. The mapping from number to id is
`01 → s01` … `44 → s44`.
