# Consultation UX polish (both roles) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix the consultation feedback batch of 04/12/2026 — shared chat polish (typing line, ended-session panel, "Về trang chủ"), pharmacist screens (p15 request cards with age/gender, P34 history with filter + month timeline, P19 history tabs), the booking-slot bug, and the patient flow (card "Gọi ngay"/"Nhắn ngay", named waiting screen, start-of-session popup, chat header exit button, info sheet, request forms, S55 header).

**Architecture:** Flutter only, plus two small additive migrations (177: booking window 8 days, 178: age/gender RPC for waiting requests). Shared pieces go in `lib/features/consultation/` (names helper, typing line, ended panel, start notice) and are used by the patient chat (`lib/screens/consultation/consultation_chat_view.dart`) and the pharmacist chat P19 (`lib/pharmacist/screens/consult_room.dart`). Everything else is a local edit of one screen.

**Tech Stack:** Flutter 3 / Dart, `phosphoricons_flutter`, Supabase (Postgres functions), `flutter_test`.

**Branch:** `feat/consultation-ux-polish` (rebased on `mobile/dev` `10ad8b6` on 04/12; migration 176 is DFOI-495, so this plan uses **177** and **178**). Commit messages in English, author KhoaDVA, **no `Co-Authored-By` trailer** (user rule). Ask before `git push`.

---

## Decisions already made (do not re-open)

- **Booking lead time stays 1 hour** (user, 04/12). The 10:39 → "only 11:40" report is the 1-hour rule working: 10:40/11:00/11:20 start before 11:39.
- **The real booking bug** (pharmacist saves a window, user sees nothing): `dfoi_consultation.booking_free_slots` only generates **7 calendar days** (today … today+6). A window on *today's* weekday that is already inside the 1-hour lead therefore has **no** bookable occurrence at all — next week's same weekday is day 7 and is cut. Reproduced on live 04/12 (Thu 08–12 window, now = Thu 03/12 11:30 → 0 slots) (function body below, no other filter; RLS/grants on `availability_periods` and `pharmacist_profiles.booking_slot_minutes` are fine). Fix: generate 8 days (today … today+7) in 177 and show 8 day cells in S55. Also tell the pharmacist about the 1-hour rule in P10.
- **"Tra dược thư" is removed only in history** (session not ACTIVE). During a live session it stays. *(Confirmed by the user 04/12.)*
- **Patient chat header:** the 3-dot `PopupMenuButton` (`consultation-menu`) is deleted outright. In its place, while the session is ACTIVE, sits the **"Kết thúc phiên" button** — the red exit icon P19 already uses (key `consultation-end`, tap → the existing end-confirmation dialog). Once the session has ended there is nothing to end, so the same corner shows an info icon (key `consultation-info`) opening the redesigned "Thông tin phiên" sheet. *(Confirmed by the user 04/12: "bỏ hẳn button 3 chấm, thay vào đó là button kết thúc phiên".)*
- **Start-of-session popup** shows once per session per app run, on **both** sides, only when the session is ACTIVE, `acceptedAt` is within 3 minutes of the device clock, and the session is **not** `autoVoice` (an auto-call screen opens there instead). *(Confirmed by the user 04/12.)*
- **P34 status filter:** three chips — Tất cả / Đang tư vấn / Đã kết thúc. *(Confirmed by the user 04/12.)*
- **Age and gender on p15 request cards need migration 178** — why, in plain words (the user asked 04/12):
  - The app on the pharmacist's phone can only show what the server sends it. Today a waiting request carries the patient's **name, avatar, topic, note** — no birth date, no gender.
  - Birth date and gender live in `health_profiles`. A pharmacist is **not allowed** to read another person's health profile before accepting (database rules — and that is correct: otherwise any pharmacist could read any user's profile). Even after accepting, the full record only opens through the logged EMR endpoint.
  - So the app cannot fetch age by itself. Migration 178 adds one small database function, `waiting_patient_briefs`, that answers exactly one question: *"for these waiting requests that I, a pharmacist, can already see — how old is each patient, and what gender?"* It returns only a number of years (e.g. `32`) and `MALE`/`FEMALE`/`OTHER`, **never the birth date**, only to pharmacists who are not suspended, and only for requests still waiting (open requests sent to everyone or to this pharmacist, and paid requests sent to this pharmacist).
  - The query inside it was tried read-only on live 04/12 and returns the right values (one request came back `32`, `MALE`; patients without a profile come back empty).
  - If 178 is not run yet, nothing breaks: the card shows the full name, topic and the rest as usual, just without the "32 tuổi, Nam" line. Running 178 later makes the line appear — no new app build needed.
  - The SQL runs only when the user runs it in the SQL editor (Task 12 Step 1); the plan never writes to live.
- **Name prefixes:** pharmacist names show as `DS. <name>`, patient names on pharmacist screens as `BN. <name>`, via one helper that never doubles a prefix.
- **No "a · b · c" strings** in the touched UI: facts are label/value rows; sentences use commas.

## File map

| File | Change |
|---|---|
| `lib/features/consultation/consultation_names.dart` | **Create** — `pharmacistTitle`, `patientTitle` |
| `lib/features/consultation/consultation_chat_widgets.dart` | Add `ConsultationTypingIndicator`, `consultationEndFacts`, `ConsultationFactRow`, `ConsultationEndedPanel` |
| `lib/features/consultation/consultation_start_notice.dart` | **Create** — `shouldAnnounceStart`, `announceConsultationStart` |
| `lib/screens/consultation/consultation_chat_view.dart` | Typing line, ended panel, header buttons, info sheet, start popup |
| `lib/pharmacist/screens/consult_room.dart` | Typing line, ended panel, grey tabs + no "Tra dược thư" in history, start popup |
| `lib/screens/consultation/consultation_hub.dart` | Card buttons, request forms, waiting-view name |
| `lib/screens/consultation/plan_call_waiting_view.dart` | `pharmacistName`, named headline |
| `lib/screens/consultation/consultation_views.dart` | Paid waiting headline names the pharmacist |
| `lib/screens/consultation/booking_views.dart` | S55 header, 8 day cells |
| `lib/pharmacist/screens/profile.dart` | P10 lead-time note |
| `lib/pharmacist/data/patient_brief.dart` | **Create** — RPC read + cache |
| `lib/pharmacist/screens/request_summary.dart` | Card + summary redesign (name, age, gender) |
| `lib/pharmacist/screens/consultation_queue.dart` | Refresh icon, pass brief |
| `lib/pharmacist/screens/plan_call_inbox.dart` | Pass brief |
| `lib/pharmacist/screens/records_settings.dart` | P34 redesign |
| `migrations/177_booking_window_eight_days.sql` | **Create** |
| `migrations/178_waiting_patient_briefs.sql` | **Create** |
| `CLAUDE.md` | Rows 177, 178; S55 "7 ngày" → "8 ngày" |
| tests | listed per task |

Run commands from `D:\Claudecode-android\drfamilyoi-merge-pharmacist` in Git Bash. Single test: `flutter test test/<file>.dart --plain-name "<name>"`. Full: `flutter test`. Lint: `flutter analyze`.

---

### Task 1: Name prefix helper

**Files:**
- Create: `lib/features/consultation/consultation_names.dart`
- Test: `test/consultation_names_test.dart`

- [ ] **Step 1: Write the failing test**

```dart
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_names.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('prefixes once and leaves generic or already-prefixed names alone', () {
    expect(pharmacistTitle('Hoàng Mai'), 'DS. Hoàng Mai');
    expect(pharmacistTitle('  Hoàng Mai '), 'DS. Hoàng Mai');
    expect(pharmacistTitle('DS. Hoàng Mai'), 'DS. Hoàng Mai');
    expect(pharmacistTitle('DS Hoàng Mai'), 'DS Hoàng Mai');
    expect(pharmacistTitle('ds. hoàng mai'), 'ds. hoàng mai');
    expect(pharmacistTitle(''), 'Dược sĩ');
    expect(pharmacistTitle('Dược sĩ'), 'Dược sĩ');
    expect(patientTitle('Nguyễn Văn A'), 'BN. Nguyễn Văn A');
    expect(patientTitle('Bệnh nhân'), 'Bệnh nhân');
    expect(patientTitle('Người dùng'), 'Người dùng');
    expect(patientTitle(''), 'Bệnh nhân');
  });
}
```

- [ ] **Step 2: Run it — expect FAIL** (`Target of URI doesn't exist`)

Run: `flutter test test/consultation_names_test.dart`

- [ ] **Step 3: Implement**

```dart
// Tên hiển thị trong tư vấn: "DS. <tên>" cho dược sĩ, "BN. <tên>" cho người bệnh (phản hồi 04/12/2026).
// Tên đã có tiền tố (kể cả "DS Tên" không chấm) và tên chung chung từ máy chủ giữ nguyên.

const _generic = {'Dược sĩ', 'Bệnh nhân', 'Người dùng'};

String _titled(String prefix, String name, String fallback) {
  final n = name.trim();
  if (n.isEmpty) return fallback;
  if (_generic.contains(n)) return n;
  final lower = n.toLowerCase(), p = prefix.toLowerCase();
  if (lower.startsWith('$p.') || lower.startsWith('$p ')) return n;
  return '$prefix. $n';
}

String pharmacistTitle(String name) => _titled('DS', name, 'Dược sĩ');
String patientTitle(String name) => _titled('BN', name, 'Bệnh nhân');
```

- [ ] **Step 4: Run it — expect PASS**
- [ ] **Step 5: Commit**

```bash
git add lib/features/consultation/consultation_names.dart test/consultation_names_test.dart
git commit -m "feat(consultation): DS./BN. name prefix helper"
```

---

### Task 2: One typing line, always on the other person's side

Today the patient chat shows "Dược sĩ đang nhập…" and P19 "Bệnh nhân đang nhập…" as a bare `Padding(Text)` inside a `Column` whose cross-axis is centered, so the line floats to a different place per screen. Replace both with one widget aligned to the start (where the other person's bubbles are), naming the person.

**Files:**
- Modify: `lib/features/consultation/consultation_chat_widgets.dart` (append)
- Modify: `lib/screens/consultation/consultation_chat_view.dart` (the `if (controller.peerTyping && controller.canCompose)` block, ~line 735)
- Modify: `lib/pharmacist/screens/consult_room.dart` (the `if (chat?.peerTyping == true)` block, ~line 385)
- Test: `test/consultation_names_test.dart` (append a widget test)

- [ ] **Step 1: Write the failing test** — append to `test/consultation_names_test.dart` (add imports at top: `package:flutter/material.dart`, `package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_chat_widgets.dart`, `package:google_fonts/google_fonts.dart`):

```dart
  testWidgets('typing line sits at the start edge even inside a centered column', (t) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await t.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 400,
          child: Column(children: [ConsultationTypingIndicator('DS. Hoàng Mai')]),
        ),
      ),
    ));
    final text = find.text('DS. Hoàng Mai đang nhập…');
    expect(text, findsOneWidget);
    expect(t.getTopLeft(text).dx, lessThanOrEqualTo(16.5));
  });
```

- [ ] **Step 2: Run — expect FAIL** (`ConsultationTypingIndicator` undefined)

- [ ] **Step 3: Implement** — append to `consultation_chat_widgets.dart`:

```dart
/// "<tên> đang nhập…" ở mép trái — cùng phía với tin của người kia — trên mọi màn chat (phản hồi 04/12).
class ConsultationTypingIndicator extends StatelessWidget {
  final String name;
  const ConsultationTypingIndicator(this.name, {super.key});
  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Text(
        '$name đang nhập…',
        key: const ValueKey('consultation-typing'),
        style: serif(14, color: T.n700, italic: true),
      ),
    ),
  );
}
```

In `consultation_chat_view.dart` replace

```dart
              if (controller.peerTyping && controller.canCompose)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                  child: Text(
                    'Dược sĩ đang nhập…',
                    style: serif(14, color: T.n700),
                  ),
                ),
```

with

```dart
              if (controller.peerTyping && controller.canCompose)
                ConsultationTypingIndicator(pharmacistTitle(session?.pharmacistName ?? '')),
```

and add `import '../../features/consultation/consultation_names.dart';`.

In `consult_room.dart` replace

```dart
          if (chat?.peerTyping == true)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Text('Bệnh nhân đang nhập…', style: serif(14, color: T.n700)),
            ),
```

with

```dart
          if (chat?.peerTyping == true) ConsultationTypingIndicator(patientTitle(s?.patientName ?? '')),
```

and add `import '../../features/consultation/consultation_names.dart';`.

- [ ] **Step 4: Run** `flutter test test/consultation_names_test.dart` → PASS. Then `grep -rn "đang nhập…" test` and fix any expectation of the old strings to the new `'<DS./BN. name> đang nhập…'` text.
- [ ] **Step 5: Commit** `git commit -am "feat(chat): one typing line at the peer's side, named"` (add the test file too).

---

### Task 3: Ended-session panel (half screen, both roles, "Về trang chủ")

**Files:**
- Modify: `lib/features/consultation/consultation_chat_widgets.dart` (append)
- Modify: `lib/screens/consultation/consultation_chat_view.dart` (`_completionText`, `_footer`)
- Modify: `lib/pharmacist/screens/consult_room.dart` (composer container in `build`)
- Test: `test/dfoi_299_test.dart`, `test/consultation_pharmacist_chat_test.dart`

- [ ] **Step 1: Write the failing tests**

In `test/dfoi_299_test.dart`, replace the expectation at ~line 584

```dart
        expect(
          find.text('Đã kết thúc lúc ${consultationTime(today)} · Phiên chat 27 phút'),
          findsOneWidget,
        );
```

with

```dart
        expect(find.text('Kết thúc lúc'), findsOneWidget);
        expect(find.text('27 phút'), findsOneWidget);
        expect(find.text('Chỉ đọc'), findsNothing);
```

and add a new test right after that `for (final rated …)` loop:

```dart
  testWidgets('ended panel fills half the screen and "Về trang chủ" returns to the first route', (t) async {
    final r = ChatRepo()
      ..value = detail(
        status: ConsultationStatus.completed,
        start: today.subtract(const Duration(minutes: 5)),
        end: today,
      );
    await t.pumpWidget(app(Builder(
      builder: (c) => TextButton(
        onPressed: () => Navigator.of(c).push(MaterialPageRoute<void>(builder: (_) => view(r, Api()))),
        child: const Text('home'),
      ),
    )));
    await t.tap(find.text('home'));
    await t.pumpAndSettle();
    final panel = key('ended-panel');
    final screen = t.view.physicalSize.height / t.view.devicePixelRatio;
    expect(t.getSize(panel).height, greaterThanOrEqualTo(screen * .5 - 1));
    expect(find.descendant(of: panel, matching: find.textContaining(' · ')), findsNothing);
    // Fixture name already starts with "DS." — it must not become "DS. DS. …".
    expect(find.descendant(of: panel, matching: find.text('DS. Nguyễn Hoàng Minh Phương')), findsOneWidget);
    expect(find.text('DS. DS. Nguyễn Hoàng Minh Phương'), findsNothing);
    await tap(t, key('home'));
    expect(find.text('home'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
```

In `test/consultation_pharmacist_chat_test.dart` lines ~465 and ~481 replace
`expect(find.text('Phiên đã kết thúc. Chỉ xem lại, không nhắn thêm được.'), findsOneWidget);`
with

```dart
      expect(find.byKey(const ValueKey('consultation-ended-panel')), findsOneWidget);
      expect(find.byKey(const ValueKey('consultation-home')), findsOneWidget);
```

- [ ] **Step 2: Run** `flutter test test/dfoi_299_test.dart test/consultation_pharmacist_chat_test.dart` → the edited tests FAIL.

- [ ] **Step 3: Implement shared pieces** — append to `consultation_chat_widgets.dart` (add `import '../profile/profile_service.dart' show initials;`):

```dart
/// Tóm tắt phiên đã kết thúc: nhãn trái, giá trị phải. Không ghép bằng dấu chấm giữa (phản hồi 04/12).
List<(String, String)> consultationEndFacts(DateTime? start, DateTime? end, CallLog log) => [
  ('Kết thúc lúc', end == null ? 'Chưa có giờ kết thúc' : consultationTime(end)),
  (
    'Thời lượng chat',
    start != null && end != null && !end.isBefore(start)
        ? '${end.difference(start).inMinutes} phút'
        : 'Chưa có thời lượng',
  ),
  if (log.count > 0) ('Cuộc gọi', '${log.count} cuộc, ${formatCallDuration(log.totalConnectedSeconds)}'),
];

class ConsultationFactRow extends StatelessWidget {
  final String label, value;
  const ConsultationFactRow(this.label, this.value, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Text(label, style: serif(14, color: T.n700))),
        const SizedBox(width: 12),
        Flexible(
          child: Text(value, textAlign: TextAlign.end, style: serif(14, weight: FontWeight.w600)),
        ),
      ],
    ),
  );
}

/// Phiên đã kết thúc: khung chiếm nửa màn hình dưới danh sách tin, cho cả hai vai.
/// Người kia, các dòng tóm tắt, [actions] (đánh giá / khiếu nại của bệnh nhân) và "Về trang chủ".
class ConsultationEndedPanel extends StatelessWidget {
  final String peerName, peerRole;
  final String? peerAvatarUrl;
  final List<(String, String)> facts;
  final List<Widget> actions;
  final VoidCallback onHome;
  const ConsultationEndedPanel({
    super.key,
    required this.peerName,
    required this.peerRole,
    this.peerAvatarUrl,
    required this.facts,
    this.actions = const [],
    required this.onHome,
  });

  @override
  Widget build(BuildContext context) => Container(
    key: const ValueKey('consultation-ended-panel'),
    height: MediaQuery.sizeOf(context).height * .5,
    decoration: const BoxDecoration(
      color: T.shell,
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      boxShadow: [BoxShadow(color: Color(0x14000000), blurRadius: 12, offset: Offset(0, -2))],
    ),
    child: SafeArea(
      top: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    const PhosphorIcon(PhosphorIconsDuotone.checkCircle, size: 22, color: T.green),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text('Phiên tư vấn đã kết thúc', style: serif(18, weight: FontWeight.w700)),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: T.surface, borderRadius: BorderRadius.circular(14)),
                    child: Row(children: [
                      Avatar(initials(peerName), size: 48, url: peerAvatarUrl),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(peerRole, style: serif(13, color: T.n700)),
                          Text(peerName, style: serif(16, weight: FontWeight.w700, height: 1.3)),
                        ]),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 8),
                  for (final (label, value) in facts) ConsultationFactRow(label, value),
                  if (actions.isNotEmpty) const SizedBox(height: 8),
                  ...actions,
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
            child: OutlinedButton.icon(
              key: const ValueKey('consultation-home'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                shape: const StadiumBorder(),
                foregroundColor: T.ink,
                side: const BorderSide(color: T.n300),
              ),
              onPressed: onHome,
              icon: const PhosphorIcon(PhosphorIconsRegular.house, size: 18),
              label: const Text('Về trang chủ'),
            ),
          ),
        ],
      ),
    ),
  );
}
```

- [ ] **Step 4: Patient chat** — in `consultation_chat_view.dart`:

Delete `String _completionText(ConsultationSession session) {…}` entirely (Task 4 rewrites its only other user, `_info`; until then change the `_info` line `Text(_completionText(session), …)` to
`for (final (l, v) in consultationEndFacts(session.acceptedAt, session.endedAt, _calls?.log ?? CallLog.empty)) ConsultationFactRow(l, v),`).

Replace the whole `Widget _footer(ConsultationSession session) => Container(…);` with:

```dart
  Widget _footer(ConsultationSession session) => ConsultationEndedPanel(
    peerName: pharmacistTitle(session.pharmacistName),
    peerRole: 'Dược sĩ tư vấn',
    peerAvatarUrl: session.pharmacistAvatarUrl,
    facts: consultationEndFacts(session.acceptedAt, session.endedAt, _calls?.log ?? CallLog.empty),
    onHome: () => Navigator.of(context, rootNavigator: true).popUntil((route) => route.isFirst),
    actions: [
      if (_ratingBusy) Text('Đang kiểm tra đánh giá…', style: serif(13)),
      if (!_ratingBusy && _rated == null)
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('Chưa kiểm tra được đánh giá.', style: serif(13)),
            TextButton(
              key: const ValueKey('consultation-rating-retry'),
              onPressed: _refreshRating,
              child: const Text('Thử lại'),
            ),
          ],
        ),
      const SizedBox(height: 8),
      Row(
        children: [
          if (!_ratingBusy && _rated == false) ...[
            Expanded(
              child: FilledButton(
                key: const ValueKey('consultation-rate'),
                style: FilledButton.styleFrom(
                  backgroundColor: T.green,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(48),
                  shape: const StadiumBorder(),
                ),
                onPressed: _rate,
                child: const Text('Đánh giá'),
              ),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: OutlinedButton(
              key: const ValueKey('consultation-complaint'),
              style: OutlinedButton.styleFrom(
                foregroundColor: T.green,
                backgroundColor: T.greenTint,
                side: BorderSide.none,
                minimumSize: const Size.fromHeight(48),
                shape: const StadiumBorder(),
              ),
              onPressed: () {
                if (!_completed || controller.sessionId != session.id) return;
                Navigator.of(context).pushNamed('s42', arguments: session.id);
              },
              child: const Text('Khiếu nại'),
            ),
          ),
        ],
      ),
    ],
  );
```

(`_rate` is the existing method the old button called; check its exact name in the file before pasting — it was `onPressed: _rate`.)

- [ ] **Step 5: Pharmacist P19** — in `consult_room.dart` `build`, wrap the bottom composer: replace the line `          Container(\n            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),` (the composer container right after the typing line) by prefixing it with a conditional so it reads:

```dart
          if (loaded?.status == ConsultationStatus.completed)
            ConsultationEndedPanel(
              peerName: patientTitle(loaded!.patientName),
              peerRole: 'Bệnh nhân',
              peerAvatarUrl: loaded.patientAvatarUrl,
              facts: consultationEndFacts(loaded.acceptedAt, loaded.endedAt, _calls?.log ?? CallLog.empty),
              onHome: () => goTab(context, 'p11'),
            )
          else
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
```

(the existing `Container(...)` stays as the `else` branch; run `dart format lib/pharmacist/screens/consult_room.dart` after). In `_footer(chat)` delete the now-unreachable completed branch so it returns `'Phiên không nhận tin nhắn mới.'` when `current != null`.

- [ ] **Step 6: Run** `flutter test test/dfoi_299_test.dart test/consultation_pharmacist_chat_test.dart test/consultation_chat_end_test.dart` → PASS (Task 4 will touch the menu tests; if `consultation_chat_end_test` fails only on `consultation-menu`, leave it for Task 4).
- [ ] **Step 7: Commit** `git commit -am "feat(chat): half-screen ended panel with home button for both roles"`

---

### Task 4: Patient chat header — exit icon (active), info icon + new info sheet (ended)

**Files:**
- Modify: `lib/screens/consultation/consultation_chat_view.dart` (`_header`, `_info`)
- Modify tests: `test/dfoi_299_test.dart`, `test/dfoi_299_render_test.dart`, `test/consultation_chat_end_test.dart`, `test/role_ui_review_test.dart`

- [ ] **Step 1: Update tests first (they encode the new behaviour)**

`test/dfoi_299_test.dart`:
- line ~188: `Future<void> menu(WidgetTester t) => tap(t, key('menu'));` → **delete**; `finish` becomes
  ```dart
  Future<void> finish(WidgetTester t) => tap(t, key('end'));
  ```
- test `'header menu information uses actual details, …'` (~line 355): replace lines
  ```dart
      expect(key('end'), findsNothing);
      await menu(t);
      expect(key('end'), findsOneWidget);
      await tap(t, find.text('Thông tin phiên'));
      expect(find.text('Thông tin phiên'), findsOneWidget);
      expect(find.text(f.session), findsNothing);
      expect(find.text(topic), findsNWidgets(2));
      expect(api.ends, isEmpty);
      expect(api.reads, isEmpty);
      await tap(t, find.byTooltip('Đóng'));
  ```
  with
  ```dart
      expect(key('end'), findsOneWidget);
      expect(key('info'), findsNothing);
      expect(key('menu'), findsNothing);
      expect(api.ends, isEmpty);
  ```
  (keep the line before it `expect(key('end'), findsNothing);` only if it sits before the page finished loading; if the test fails on it, delete it — the exit icon is visible as soon as the session is ACTIVE.)
- line ~401: `expect(key('menu'), findsNothing);` → `expect(key('end'), findsNothing);`
- test `'double end taps only submit once; …'` (~line 762): replace
  ```dart
      await menu(t);
      expect(t.widget<PopupMenuItem<String>>(key('end')).enabled, isFalse);
      t.state<NavigatorState>(find.byType(Navigator)).pop();
      await t.pumpAndSettle();
  ```
  with
  ```dart
      expect(t.widget<IconButton>(key('end')).onPressed, isNull);
  ```
- test `'an open overflow cannot act on a replacement session'` (~line 988): **delete the whole test** — there is no overflow menu any more to hold a stale action.
- Add a new test for the info sheet of an ended session:
  ```dart
  testWidgets('ended session: info icon opens a complete "Thông tin phiên" sheet', (t) async {
    final r = ChatRepo()
      ..value = detail(
        status: ConsultationStatus.completed,
        start: today.subtract(const Duration(minutes: 12)),
        end: today,
      );
    await t.pumpWidget(app(view(r, Api())));
    await t.pumpAndSettle();
    expect(key('end'), findsNothing);
    await tap(t, key('info'));
    expect(find.text('Thông tin phiên'), findsOneWidget);
    expect(find.text('Dược sĩ tư vấn'), findsWidgets);
    expect(find.text('Bắt đầu lúc'), findsOneWidget);
    expect(find.text('Kết thúc lúc'), findsWidgets);
    expect(find.text('Trạng thái'), findsOneWidget);
    expect(find.text('Đã kết thúc'), findsWidgets);
    expect(find.text('Yêu cầu tư vấn của bạn'), findsWidgets);
    await t.pumpWidget(const SizedBox());
  });
  ```

`test/dfoi_299_render_test.dart` (~line 80): delete
```dart
      await menu(t);
      await shot('active-menu');
      await tap(t, find.text('Thông tin phiên'));
      await shot('information-sheet');
      await t.drag(
        find.byType(SingleChildScrollView).last,
        const Offset(0, -250),
      );
      await t.pumpAndSettle();
      await shot('information-sheet-bottom');
      await tap(t, find.byTooltip('Đóng'));
```
(`finish(t)` right after keeps working with the new helper.) If the file imports `menu` in a `show` clause, drop it from the clause.

`test/consultation_chat_end_test.dart`: delete every `await tester.tap(find.byKey(const ValueKey('consultation-menu')));` together with the `await tester.pumpAndSettle();` directly after it (5 places, lines ~236–294). In the `'an unexpected end failure …'` test replace
```dart
      await tester.tap(find.byKey(const ValueKey('consultation-menu')));
      await tester.pumpAndSettle();
      expect(tester.widget<PopupMenuItem<String>>(find.byKey(const ValueKey('consultation-end'))).enabled, isTrue);
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
```
with
```dart
      expect(tester.widget<IconButton>(find.byKey(const ValueKey('consultation-end'))).onPressed, isNotNull);
```

`test/role_ui_review_test.dart` line ~278: `consultation-menu` → `consultation-end`.

- [ ] **Step 2: Run those four files → FAIL** (no `consultation-info`, `consultation-end` is still a `PopupMenuItem`).

- [ ] **Step 3: Implement the header** — in `_header`, replace the whole block

```dart
          if (session != null && _destinationValid && controller.accountValid) ...[
            const SizedBox(width: 6),
            PopupMenuButton<String>(
              …
            ),
          ],
```

with

```dart
          if (session != null && _destinationValid && controller.accountValid) ...[
            const SizedBox(width: 6),
            if (active)
              IconButton(
                key: const ValueKey('consultation-end'),
                tooltip: 'Kết thúc phiên',
                onPressed: _ending ? null : _end,
                style: IconButton.styleFrom(
                  fixedSize: const Size.square(48),
                  backgroundColor: T.redTint,
                  shape: const CircleBorder(),
                ),
                icon: const ConsultationExitIcon(color: T.red),
              )
            else
              IconButton(
                key: const ValueKey('consultation-info'),
                tooltip: 'Thông tin phiên',
                onPressed: () {
                  if (_current(owner) && owner.current != null) _info(owner.current!.session);
                },
                style: IconButton.styleFrom(
                  fixedSize: const Size.square(48),
                  backgroundColor: T.shell,
                  shape: const CircleBorder(),
                ),
                icon: const Icon(PhosphorIconsRegular.info, size: 22, color: T.ink),
              ),
          ],
```

Also show the name with the prefix: in `_header`, change `final name = session?.pharmacistName ?? 'Cuộc tư vấn';` to
`final name = session == null ? 'Cuộc tư vấn' : pharmacistTitle(session.pharmacistName);`.

- [ ] **Step 4: Implement the info sheet** — replace `_info` with:

```dart
  Future<void> _info(ConsultationSession session) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) {
      final ended = session.status == ConsultationStatus.completed;
      final rating = switch (_rated) {
        true => 'Đã đánh giá',
        false => 'Chưa đánh giá',
        null => 'Chưa kiểm tra được',
      };
      return ClinicalChoiceSheet(
        title: 'Thông tin phiên',
        children: [
          const SizedBox(height: 10),
          Row(children: [
            Avatar(initials(session.pharmacistName), size: 56, url: session.pharmacistAvatarUrl),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Dược sĩ tư vấn', style: serif(13, color: T.n700)),
                Text(pharmacistTitle(session.pharmacistName),
                    style: serif(18, weight: FontWeight.w700, height: 1.3)),
              ]),
            ),
          ]),
          const SizedBox(height: 16),
          microLabel('THỜI GIAN'),
          const SizedBox(height: 4),
          ConsultationFactRow('Trạng thái', ended ? 'Đã kết thúc' : 'Đang tư vấn'),
          ConsultationFactRow(
            'Bắt đầu lúc',
            session.acceptedAt == null ? 'Chưa có' : consultationTime(session.acceptedAt!),
          ),
          if (ended)
            for (final (l, v) in consultationEndFacts(session.acceptedAt, session.endedAt, _calls?.log ?? CallLog.empty))
              ConsultationFactRow(l, v),
          if (ended) ConsultationFactRow('Đánh giá', rating),
          const SizedBox(height: 16),
          microLabel('YÊU CẦU'),
          const SizedBox(height: 6),
          _opening(session),
        ],
      );
    },
  );
```

Add `import '../../features/profile/profile_service.dart' show initials;` if the file does not already import it (check: `grep -n "profile_service" lib/screens/consultation/consultation_chat_view.dart`). `microLabel` comes from `prototype/design.dart` (already imported).

- [ ] **Step 5: Run** `flutter test test/dfoi_299_test.dart test/dfoi_299_render_test.dart test/consultation_chat_end_test.dart test/role_ui_review_test.dart` → PASS.
- [ ] **Step 6: Commit** `git commit -am "feat(chat): patient header uses exit icon like P19, info sheet for ended sessions"`

---

### Task 5: "Bạn đang trong phiên tư vấn với …" popup for both sides

**Files:**
- Create: `lib/features/consultation/consultation_start_notice.dart`
- Modify: `lib/screens/consultation/consultation_chat_view.dart` (`_changed`)
- Modify: `lib/pharmacist/screens/consult_room.dart` (`_changed`)
- Test: `test/consultation_start_notice_test.dart`

- [ ] **Step 1: Write the failing test**

```dart
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_models.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_start_notice.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

final now = DateTime.utc(2026, 12, 4, 3, 40);
ConsultationSession s({
  String id = 's1',
  ConsultationStatus status = ConsultationStatus.active,
  DateTime? acceptedAt,
  bool autoVoice = false,
}) => ConsultationSession(
  id: id,
  patientId: 'u1',
  pharmacistId: 'p1',
  patientName: 'Nguyễn Văn A',
  pharmacistName: 'Hoàng Mai',
  topic: 'Liều dùng',
  status: status,
  createdAt: now,
  expiresAt: now,
  acceptedAt: acceptedAt ?? now.subtract(const Duration(seconds: 20)),
  autoVoice: autoVoice,
);

void main() {
  setUp(resetConsultationStartNotices);
  GoogleFonts.config.allowRuntimeFetching = false;

  test('only fresh, active, non-auto-call sessions are announced', () {
    expect(shouldAnnounceStart(s(), now), isTrue);
    expect(shouldAnnounceStart(s(status: ConsultationStatus.completed), now), isFalse);
    expect(shouldAnnounceStart(s(autoVoice: true), now), isFalse);
    expect(shouldAnnounceStart(s(acceptedAt: now.subtract(const Duration(minutes: 4))), now), isFalse);
  });

  testWidgets('patient and pharmacist each see who they are with, once', (t) async {
    late BuildContext ctx;
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) {
      ctx = c;
      return const SizedBox();
    })));
    announceConsultationStart(ctx, s(), asPharmacist: false);
    await t.pumpAndSettle();
    expect(find.text('Bạn đang trong phiên tư vấn'), findsOneWidget);
    expect(find.text('Bạn đang được DS. Hoàng Mai tư vấn.'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('consultation-start-ok')));
    await t.pumpAndSettle();
    expect(shouldAnnounceStart(s(), now), isFalse);

    announceConsultationStart(ctx, s(id: 's2'), asPharmacist: true);
    await t.pumpAndSettle();
    expect(find.text('Bạn đang tư vấn cho BN. Nguyễn Văn A.'), findsOneWidget);
  });
}
```

- [ ] **Step 2: Run — FAIL** (file missing).

- [ ] **Step 3: Implement** `lib/features/consultation/consultation_start_notice.dart`:

```dart
// Phản hồi 04/12: khi dược sĩ nhận ca, cả hai bên vào phiên và thấy một hộp thoại nói đang tư vấn với ai.
// ponytail: nhớ theo phiên trong bộ nhớ (một lần mỗi lần chạy app) + acceptedAt trong 3 phút; mở lại phiên cũ không hiện.
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../prototype/design.dart';
import 'consultation_models.dart';
import 'consultation_names.dart';

final _announced = <String>{};

@visibleForTesting
void resetConsultationStartNotices() => _announced.clear();

bool shouldAnnounceStart(ConsultationSession s, DateTime now) {
  final at = s.acceptedAt;
  return s.status == ConsultationStatus.active &&
      !s.autoVoice &&
      at != null &&
      now.difference(at).abs() < const Duration(minutes: 3) &&
      !_announced.contains(s.id);
}

Future<void> announceConsultationStart(
  BuildContext context,
  ConsultationSession s, {
  required bool asPharmacist,
}) async {
  if (!_announced.add(s.id)) return;
  final who = asPharmacist
      ? 'Bạn đang tư vấn cho ${patientTitle(s.patientName)}.'
      : 'Bạn đang được ${pharmacistTitle(s.pharmacistName)} tư vấn.';
  final topic = s.topic.trim();
  await showDialog<void>(
    context: context,
    builder: (dialog) => AlertDialog(
      key: const ValueKey('consultation-start-notice'),
      icon: const PhosphorIcon(PhosphorIconsDuotone.chatsCircle, size: 40, color: T.green),
      title: const Text('Bạn đang trong phiên tư vấn', textAlign: TextAlign.center),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(who, textAlign: TextAlign.center, style: serif(16, weight: FontWeight.w600, height: 1.4)),
          if (topic.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('Chủ đề: $topic', textAlign: TextAlign.center, style: serif(14, color: T.n700)),
          ],
        ],
      ),
      actions: [
        FilledButton(
          key: const ValueKey('consultation-start-ok'),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          onPressed: () => Navigator.of(dialog).pop(),
          child: const Text('Bắt đầu'),
        ),
      ],
    ),
  );
}
```

- [ ] **Step 4: Hook the patient chat** — at the end of `_changed()` in `consultation_chat_view.dart` (after the autoVoice block) add:

```dart
    if (session != null && _visible && _foreground && shouldAnnounceStart(session, DateTime.now())) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || ModalRoute.of(context)?.isCurrent == false || !_current(owner)) return;
        unawaited(announceConsultationStart(context, session, asPharmacist: false));
      });
    }
```

(`session` and `owner` are the locals already declared in `_changed`.) Import `../../features/consultation/consultation_start_notice.dart`.

Hook P19 — in `consult_room.dart` `_changed()` before `if (mounted) setState(() {});` add:

```dart
    final session = chat?.current?.session;
    if (session != null && _visible && _foreground && shouldAnnounceStart(session, DateTime.now())) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || ModalRoute.of(context)?.isCurrent == false || _chat != chat) return;
        unawaited(announceConsultationStart(context, session, asPharmacist: true));
      });
    }
```

Import `../../features/consultation/consultation_start_notice.dart`.

(Uses the real clock on purpose: every test fixture's `acceptedAt` is in Oct/Nov 2026, so no existing test gets a dialog.)

- [ ] **Step 5: Run** `flutter test test/consultation_start_notice_test.dart test/dfoi_299_test.dart test/consultation_pharmacist_chat_test.dart` → PASS.
- [ ] **Step 6: Commit** `git commit -am "feat(chat): both sides get a 'you are now consulting with …' popup when a request is accepted"` (add the new files).

---

### Task 6: Pharmacist card — "Gọi ngay" and "Nhắn ngay" instead of "Tư vấn ngay"

`_cardConsult(p, autoVoice:)` already supports both: `autoVoice: true` is the call request ("Gọi dược sĩ" sheet), `false` the chat request.

**Files:**
- Modify: `lib/screens/consultation/consultation_hub.dart` (`_pharmacistActions`, ~line 1692–1790)
- Modify test: `test/consultation_hub_loading_test.dart` (~line 121)
- Test: `test/dfoi_297_test.dart` (append)

- [ ] **Step 1: Tests**

In `consultation_hub_loading_test.dart` change `(message, 'Tư vấn ngay'),` to `(message, 'Nhắn ngay'),`.

Append to `test/dfoi_297_test.dart` (inside `main`, reuse the file's existing hub pump helper — look at the test around line 170 that taps `message-${f.pharmacist}` and copy its setup lines verbatim up to the tap):

```dart
  testWidgets('on-duty card offers "Gọi ngay" and "Nhắn ngay", no "Tư vấn ngay"', (tester) async {
    // <copy the pump/setup lines of the test at ~line 165 here>
    expect(find.byKey(const ValueKey('call-${f.pharmacist}')), findsOneWidget);
    expect(find.byKey(const ValueKey('message-${f.pharmacist}')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('call-${f.pharmacist}')), matching: find.text('Gọi ngay')),
        findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('message-${f.pharmacist}')), matching: find.text('Nhắn ngay')),
        findsOneWidget);
  });
```

- [ ] **Step 2: Run** `flutter test test/dfoi_297_test.dart test/consultation_hub_loading_test.dart` → FAIL.

- [ ] **Step 3: Implement** — replace the whole `_pharmacistActions` method with:

```dart
  /// Dược sĩ đang trực: "Gọi ngay" (yêu cầu gọi) và "Nhắn ngay" (yêu cầu nhắn tin), rồi "Đặt lịch" viền.
  /// Ngoài ca chỉ còn "Đặt lịch" (nút chính). Phản hồi 04/12: tách "Tư vấn ngay" làm hai.
  Widget _pharmacistActions(ConsultationPharmacist p, {bool horizontal = false}) {
    final disabled = controller.submitting || controller.uncertainCreate || _opening;
    final cooldown = consultationRequestCooldown.remaining(currentAccountId, p.id);
    final seconds = _planWait > cooldown ? _planWait : cooldown;
    final instant = !disabled && p.fee != null && seconds == 0;
    const minimumSize = Size(48, 48);
    const buttonPadding = EdgeInsets.symmetric(horizontal: 10, vertical: 8);
    final feeText = switch (p.fee?.feeVnd) {
      null => 'Chưa có giá tư vấn',
      0 => 'Miễn phí',
      final int fee => '${vnd(fee)} / phiên',
    };
    final large = MediaQuery.textScalerOf(context).scale(14) > 14 * 1.3;

    Widget now({required bool voice}) {
      final label = Text(
        seconds > 0 ? 'Chờ ${seconds}s' : voice ? 'Gọi ngay' : 'Nhắn ngay',
        textAlign: TextAlign.center,
      );
      final onPressed = instant ? () => _cardConsult(p, autoVoice: voice) : null;
      final style = FilledButton.styleFrom(minimumSize: minimumSize, padding: buttonPadding);
      final key = ValueKey('${voice ? 'call' : 'message'}-${p.id}');
      final icon = Icon(voice ? PhosphorIconsRegular.phoneCall : PhosphorIconsRegular.chatCircleText, size: 18);
      // Thẻ lưới hẹp: chỉ chữ. Danh sách: kèm icon.
      if (!horizontal || large) {
        return voice
            ? FilledButton(key: key, style: style, onPressed: onPressed, child: label)
            : FilledButton.tonal(key: key, style: style, onPressed: onPressed, child: label);
      }
      return voice
          ? FilledButton.icon(key: key, style: style, onPressed: onPressed, icon: icon, label: label)
          : FilledButton.tonalIcon(key: key, style: style, onPressed: onPressed, icon: icon, label: label);
    }

    final book = OutlinedButton(
      key: ValueKey('book-${p.id}'),
      style: OutlinedButton.styleFrom(
        minimumSize: minimumSize,
        padding: buttonPadding,
        foregroundColor: p.onDuty ? T.n800 : T.green,
        side: BorderSide(color: p.onDuty ? T.n300 : T.green),
      ),
      onPressed: disabled ? null : () => _book(p),
      child: const Text('Đặt lịch'),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (p.onDuty) ...[
          Text(feeText, key: ValueKey('fee-${p.id}'),
              textAlign: horizontal ? TextAlign.start : TextAlign.center,
              style: serif(13, weight: FontWeight.w600)),
          const SizedBox(height: 8),
          if (horizontal && !large)
            Row(children: [
              Expanded(child: now(voice: true)),
              const SizedBox(width: 8),
              Expanded(child: now(voice: false)),
            ])
          else ...[
            now(voice: true),
            const SizedBox(height: 8),
            now(voice: false),
          ],
          const SizedBox(height: 8),
        ],
        book,
        if (p.onDuty && !_hasCalls && cooldown > 0) ...[
          const SizedBox(height: 6),
          Text(
            '${consultationRequestCooldown.notice(currentAccountId, p.id)} Bạn có thể gửi lại trong chốc lát.',
            style: serif(13, color: T.n700),
          ),
        ],
      ],
    );
  }
```

- [ ] **Step 4: Run** `flutter test test/dfoi_297_test.dart test/consultation_hub_loading_test.dart test/consultation_request_cooldown_test.dart test/consultation_checkout_test.dart` → PASS. If `consultation_hub_loading_test` measures `getTopLeft(book).dy - getBottomLeft(message).dy == 8`, it still holds (message is directly above book).
- [ ] **Step 5: Commit** `git commit -am "feat(S31): split 'Tư vấn ngay' into 'Gọi ngay' and 'Nhắn ngay' on pharmacist cards"`

---

### Task 7: Waiting screen names the chosen pharmacist

**Files:**
- Modify: `lib/screens/consultation/plan_call_waiting_view.dart`
- Modify: `lib/screens/consultation/consultation_hub.dart` (`_quickMatch`, `_waitForQuote`)
- Modify: `lib/screens/consultation/consultation_views.dart` (~line 521)
- Test: `test/plan_wait_background_test.dart` (append)

- [ ] **Step 1: Write the failing test** — append to `test/plan_wait_background_test.dart` `main`:

```dart
  for (final (voice, headline, title) in [
    (true, 'Đang gọi DS. Hoàng Mai', 'Gọi dược sĩ'),
    (false, 'Đang chờ DS. Hoàng Mai nhận tin nhắn', 'Nhắn dược sĩ'),
  ]) {
    testWidgets('a request to one pharmacist says "$headline", not "tìm dược sĩ rảnh"', (t) async {
      await t.pumpWidget(MaterialApp(
        home: PlanCallWaitingView(
          api: q.FakePlanCalls(),
          pharmacistId: 'p1',
          pharmacistName: 'Hoàng Mai',
          autoVoice: voice,
          account: 'u1',
          cooldown: PlanCallCooldown(() => Duration.zero),
        ),
      ));
      await t.pump();
      await t.pump();
      expect(find.text(headline), findsOneWidget);
      expect(find.text(title), findsOneWidget);
      expect(find.text('Đang tìm dược sĩ rảnh'), findsNothing);
      await t.pumpWidget(const SizedBox());
    });
  }
```

- [ ] **Step 2: Run** `flutter test test/plan_wait_background_test.dart` → FAIL (`pharmacistName` not a parameter).

- [ ] **Step 3: Implement the view**

Add field + constructor param (after `pharmacistId`):

```dart
  /// Tên dược sĩ được chọn (yêu cầu gửi thẳng). Có tên và không phải "Tư vấn ngay" thì màn nói "Đang gọi DS. …".
  final String? pharmacistName;
```
```dart
    this.pharmacistName,
```

Add getters next to `_quick` (~line 100):

```dart
  bool get _voice => widget.autoVoice || (_request?.autoVoice ?? false);
  String? get _named {
    final n = widget.pharmacistName?.trim();
    return !_quick && widget.pharmacistId != null && n != null && n.isNotEmpty ? pharmacistTitle(n) : null;
  }
```

Masthead title: `title: 'Tìm dược sĩ',` → `title: _named == null ? 'Tìm dược sĩ' : _voice ? 'Gọi dược sĩ' : 'Nhắn dược sĩ',`

In `_Phase.waiting`, replace

```dart
      Text(
        'Đang tìm dược sĩ rảnh',
```
with
```dart
      Text(
        _named == null
            ? 'Đang tìm dược sĩ rảnh'
            : _voice
            ? 'Đang gọi $_named'
            : 'Đang chờ $_named nhận tin nhắn',
        key: const ValueKey('plan-wait-headline'),
```

and the body string's middle branch

```dart
            : widget.pharmacistId != null
            ? 'Đã gửi yêu cầu tới dược sĩ bạn chọn. Dược sĩ nhận là bắt đầu tư vấn.'
```
with
```dart
            : _named != null
            ? (_voice
                  ? 'Yêu cầu gọi đã gửi tới $_named. Dược sĩ nhận là cuộc gọi bắt đầu.'
                  : 'Yêu cầu nhắn tin đã gửi tới $_named. Dược sĩ nhận là hai bên bắt đầu trò chuyện.')
            : widget.pharmacistId != null
            ? 'Đã gửi yêu cầu tới dược sĩ bạn chọn. Dược sĩ nhận là bắt đầu tư vấn.'
```

Import `../../features/consultation/consultation_names.dart`.

- [ ] **Step 4: Pass the name from the hub** — in `consultation_hub.dart`:
- `_quickMatch`, in `PlanCallWaitingView(` add `pharmacistName: name,` after `pharmacistId: id,`.
- `_waitForQuote`, in `PlanCallWaitingView(` add `pharmacistName: quick ? null : name,` after `pharmacistId: id,`.

- [ ] **Step 5: Paid-request waiting screen** — in `consultation_views.dart` replace
```dart
                        : 'Chờ dược sĩ nhận yêu cầu')
```
with
```dart
                        : s.autoVoice
                        ? 'Đang gọi ${pharmacistTitle(s.pharmacistName)}'
                        : 'Đang chờ ${pharmacistTitle(s.pharmacistName)} nhận yêu cầu')
```
and the name line above it `s.pharmacistName,` → `pharmacistTitle(s.pharmacistName),`. Import the names helper. Then `grep -rn "Chờ dược sĩ nhận yêu cầu" test` and update hits to the new text.

- [ ] **Step 6: Run** `flutter test test/plan_wait_background_test.dart test/dfoi_376_plan_quick_match_test.dart test/dfoi_492_quick_handoff_test.dart test/paid_quick_match_test.dart test/dfoi_445_free_consultation_test.dart test/consultation_test.dart` → PASS (quick searches still read "Đang tìm dược sĩ rảnh").
- [ ] **Step 7: Commit** `git commit -am "feat(S31): waiting screen says 'Đang gọi DS. A' / 'Đang chờ DS. A nhận tin nhắn' for a chosen pharmacist"`

---

### Task 8: Call/chat request forms — label above field, one subtitle, no " · ", scrollbar

**Files:**
- Modify: `lib/screens/consultation/consultation_hub.dart` (`_person`, `_requestInput`, `_RequestSheetState`, `_PlanRequestSheetState`, two `quotaLabel:` call sites, button label `'Tiếp tục thanh toán · …'`)
- Test: `test/dfoi_376_plan_quick_match_test.dart` (~line 842 area)

- [ ] **Step 1: Test** — in `dfoi_376_plan_quick_match_test.dart` next to `expect(find.byKey(const ValueKey('plan-sheet-quota')), findsOneWidget);` add:

```dart
      final sheet = find.byKey(const ValueKey('plan-request-sheet'));
      expect(find.descendant(of: sheet, matching: find.textContaining(' · ')), findsNothing);
      final topic = find.byKey(const ValueKey('consultation-topic'));
      expect(t.widget<TextField>(topic).decoration?.labelText, isNull);
      expect(find.descendant(of: sheet, matching: find.text('Chủ đề tư vấn')), findsOneWidget);
      expect(find.descendant(of: sheet, matching: find.byType(Scrollbar)), findsOneWidget);
```

(use the tester variable name of that test — `t` or `tester`.)

- [ ] **Step 2: Run** → FAIL.

- [ ] **Step 3: Implement**

`_person` — drop the badge, add a key for the subtitle, prefix named pharmacists:

```dart
Widget _person(
  String name,
  String subtitle, {
  String? avatarUrl,
  Key? subtitleKey,
}) => Row(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    Avatar(pharmacistInitials(name), size: 44, fill: T.shell, text: T.infoInk, url: avatarUrl),
    const SizedBox(width: 10),
    Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(name, style: serif(18, weight: FontWeight.w600)),
          if (subtitle.isNotEmpty)
            Text(subtitle, key: subtitleKey, style: serif(14, color: T.n700, height: 1.4)),
        ],
      ),
    ),
  ],
);
```

`_RequestSheet` call site: `widget.pharmacist.name,` → `pharmacistTitle(widget.pharmacist.name),`.

`_PlanRequestSheet` call site — replace the whole `_person(…)` call with:

```dart
                        child: _person(
                          widget.pharmacistName == null
                              ? 'Mọi dược sĩ đang trực'
                              : pharmacistTitle(widget.pharmacistName!),
                          [
                            widget.pharmacistName == null
                                ? 'Người nhận đầu tiên sẽ tư vấn cho bạn'
                                : 'Đang trực',
                            ?quota,
                          ].join('. '),
                          avatarUrl: widget.pharmacistAvatarUrl,
                          subtitleKey: quota == null ? null : const ValueKey('plan-sheet-quota'),
                        ),
```

Quota strings (two call sites in `_quickMatch` and `_consultNow`):
- `'Miễn phí · nhắn tin và gọi thoại, không trừ lượt'` → `'Miễn phí, nhắn tin và gọi thoại, không trừ lượt'`
- `'Miễn phí · Không dùng lượt gọi'` → `'Miễn phí, không dùng lượt gọi'`

Button in `_RequestSheet`: `final int fee => 'Tiếp tục thanh toán · ${vnd(fee)}',` → `final int fee => 'Tiếp tục thanh toán ${vnd(fee)}',`.

`_requestInput` — replace whole function:

```dart
Widget _requestInput({
  required String label,
  required String hint,
  required TextEditingController controller,
  required Key key,
  required int limit,
  String? error,
  bool enabled = true,
}) {
  final length = controller.text.trim().runes.length;
  final border = OutlineInputBorder(borderRadius: BorderRadius.circular(T.smallRadius));
  // Nhãn tách khỏi ô nhập (phản hồi 04/12); MergeSemantics để trình đọc màn hình đọc nhãn cùng ô.
  return MergeSemantics(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: serif(14, weight: FontWeight.w600, color: enabled ? T.ink : T.n500)),
        const SizedBox(height: 6),
        TextField(
          key: key,
          controller: controller,
          enabled: enabled,
          minLines: 1,
          maxLines: 4,
          style: serif(15),
          decoration: InputDecoration(
            hintText: hint,
            filled: true,
            fillColor: T.shell,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
            border: border,
            enabledBorder: border.copyWith(borderSide: const BorderSide(color: T.n300)),
            errorText: error,
            errorMaxLines: 3,
            counterText: length == 0 ? '' : '$length/$limit',
          ),
        ),
      ],
    ),
  );
}
```

Scrollbar — in **both** `_RequestSheetState` and `_PlanRequestSheetState`:
- add field `final _scroll = ScrollController();` and `_scroll.dispose();` in `dispose()`;
- wrap the form's `SingleChildScrollView(` (the one inside `Flexible(`) as

```dart
                  Flexible(
                    child: Scrollbar(
                      controller: _scroll,
                      thumbVisibility: true,
                      child: SingleChildScrollView(
                        controller: _scroll,
                        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                        child: …unchanged…,
                      ),
                    ),
                  ),
```

(`thumbVisibility` only paints when the content actually scrolls.) Import the names helper if not yet imported in this file.

- [ ] **Step 4: Run** `flutter test test/dfoi_376_plan_quick_match_test.dart test/dfoi_297_test.dart test/consultation_checkout_test.dart test/dfoi_445_free_consultation_test.dart test/consultation_test.dart` → PASS. Any test that read `decoration.labelText` or found `'Tiếp tục thanh toán · '` gets the new form (`grep -rn "Tiếp tục thanh toán ·\|labelText" test`).
- [ ] **Step 5: Commit** `git commit -am "feat(S31): request forms with labels above fields, one subtitle line and a scrollbar"`

---

### Task 9: S55 header — bigger avatar, "DS." name, no dot-joined subtitle; 8 day cells

**Files:**
- Modify: `lib/screens/consultation/booking_views.dart` (~lines 419–445, `_week`, empty-day text)
- Test: `test/booking_test.dart` (~line 243)

- [ ] **Step 1: Test** — in the test `'S55 shows 7 days, …'` rename to `'S55 shows 8 days, …'`, change the loop to `for (var d = 14; d <= 21; d++)`, and add after it:

```dart
    expect(find.text('DS Hoàng Mai'), findsOneWidget); // already prefixed: kept as is
    final avatar = tester.widget<Avatar>(find.byType(Avatar).first);
    expect(avatar.size, 72);
    expect(find.textContaining(' · '), findsNothing);
```

(import `package:drfamilyoi_mobile_pharmacist/prototype/design.dart' show Avatar;` if not imported.)

- [ ] **Step 2: Run** `flutter test test/booking_test.dart` → FAIL.

- [ ] **Step 3: Implement**

Replace the header `ShellCard(child: Row(children: [Avatar(_initials(target.name), size: 52, …) … ]))` with:

```dart
                ShellCard(
                  child: Row(
                    children: [
                      Avatar(_initials(target.name), size: 72, url: target.avatarUrl),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              pharmacistTitle(target.name),
                              style: serif(19, weight: FontWeight.w700, height: 1.3),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              slots == null ? 'Đang tải khung giờ…' : 'Mỗi lịch hẹn ${slots.slotMinutes} phút',
                              style: serif(14, color: T.n700),
                            ),
                            if (slots != null && (_fee != null || _free))
                              Text(
                                _fee?.feeVnd == 0
                                    ? 'Miễn phí'
                                    : _free
                                    ? 'Dùng lượt gói'
                                    : 'Phí tư vấn: ${vnd(_fee!.feeVnd)}',
                                style: serif(14, color: T.n700),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
```

`_week`: `for (var i = 0; i < 7; i++)` → `for (var i = 0; i < 8; i++)`.

Empty text: `'Dược sĩ chưa có khung giờ trống trong 7 ngày tới.'` → `'Dược sĩ chưa có khung giờ trống trong 8 ngày tới.'` (`grep -rn "7 ngày tới" test` and update the S55 hits only; the hub's "lịch hẹn đã xác nhận trong 7 ngày tới" is a different list — leave it.)

Import the names helper.

- [ ] **Step 4: Run** `flutter test test/booking_test.dart test/booking_loading_test.dart` → PASS.
- [ ] **Step 5: Commit** `git commit -am "feat(S55): larger pharmacist avatar, DS. name, separate fee line, 8-day picker"`

---

### Task 10: Migration 177 — booking window covers today + 7 (keeps the 1-hour lead) + P10 note

**Files:**
- Create: `migrations/177_booking_window_eight_days.sql`
- Modify: `lib/pharmacist/screens/profile.dart` (`_editor`, after the durations `Wrap`)
- Modify: `CLAUDE.md`

- [ ] **Step 1: Write the migration** (body copied from live 04/12/2026; the only change is `generate_series(0, 7)`):

```sql
-- 177 · Khung đặt lịch phủ hôm nay + 7 ngày (phản hồi 04/12/2026). Giữ luật bắt đầu cách hiện tại ≥ 1 giờ.
-- Lỗi: hàm chỉ sinh 7 ngày lịch (hôm nay … +6). Dược sĩ lưu khung cho đúng thứ của hôm nay mà khung đó đã lọt
-- vào 1 giờ tới → không còn khung nào cả tuần (thứ đó tuần sau là ngày thứ 8, bị cắt): "lưu xong người dùng không thấy".
-- Thân hàm lấy từ live 04/12; chỉ đổi generate_series(0, 6) → (0, 7). create/checkout/slots đều đọc hàm này.
begin;

create or replace function dfoi_consultation.booking_free_slots(p_pharmacist uuid, p_now timestamptz)
returns table(starts_at timestamptz, ends_at timestamptz)
language sql stable security definer set search_path = ''
as $$
  with prof as (
    select make_interval(mins => p.booking_slot_minutes) len
      from public.pharmacist_profiles p
      join public.users u on u.id = p.user_id
      join public.pharmacist_applications a on a.id = p.application_id and a.user_id = p.user_id
     where p.user_id = p_pharmacist and u.role = 'PHARMACIST' and u.deleted_at is null
       and p.consultation_setup_completed_at is not null and p.consultation_fee_vnd is not null
       and a.status = 'APPROVED' and not p.suspended
  ), days as (
    select (p_now at time zone 'Asia/Ho_Chi_Minh')::date + i as d from generate_series(0, 7) i
  ), windows as (
    select (days.d + w.starts_at) at time zone 'Asia/Ho_Chi_Minh' as ws,
           (days.d + w.ends_at) at time zone 'Asia/Ho_Chi_Minh' as we
      from days
      join public.availability_periods w on w.user_id = p_pharmacist and w.weekday = extract(isodow from days.d)
  ), slots as (
    select s, s + prof.len as e
      from windows, prof, generate_series(windows.ws, windows.we - prof.len, prof.len) s
  )
  select distinct slots.s, slots.e
    from slots
   where slots.s >= p_now + interval '1 hour'
     and not exists (
       select 1 from public.consultation_bookings b
        where b.pharmacist_id = p_pharmacist
          and b.status in ('REQUESTED','CONFIRMED')
          and dfoi_consultation.booking_status(b, p_now) in ('REQUESTED','CONFIRMED')
          and tstzrange(b.starts_at, b.ends_at) && tstzrange(slots.s, slots.e))
     and not exists (
       select 1 from public.consultation_slot_holds h
        where h.pharmacist_id = p_pharmacist and h.released_at is null and h.expires_at > p_now
          and tstzrange(h.starts_at, h.ends_at) && tstzrange(slots.s, slots.e))
   order by slots.s;
$$;

revoke execute on function dfoi_consultation.booking_free_slots(uuid, timestamptz) from public, anon, authenticated;

commit;

-- Kiểm (chỉ đọc). Dược sĩ chỉ có khung thứ 5 08:00–12:00 (QA - Dược sĩ test 18-11), giả lập 11:30 thứ 5 03/12:
-- trước 177 ra 0 dòng (đã chạy trên live 04/12: 0); sau 177 ra 8 dòng, ngày 10/12 (thứ 5 tuần sau).
--   select count(*), min(starts_at at time zone 'Asia/Ho_Chi_Minh')
--     from dfoi_consultation.booking_free_slots('b1968a62-673e-4d77-acf5-61af1bd0e992', '2026-12-03 11:30+07');
```

- [ ] **Step 2: Before running it, the user decides.** Do **not** run SQL on live yourself. Show the user the "Kiểm" query result **before** (expect `0`) by running only that read-only `select` (it calls the current function), then ask them to run the file in the SQL editor (and save it as a team saved query named `177_booking_window_eight_days`). After they confirm, re-run the select → expect `8`.

- [ ] **Step 3: P10 note** — in `profile.dart` `_editor()`, directly after the durations `Wrap(...)` inside `gap(4, [ const SectionHead('Thời lượng mỗi lượt hẹn'), Wrap(...), ])`, add as the next list element:

```dart
        footnote(
          'Người dùng thấy các khung trong 8 ngày tới và chỉ đặt được khung bắt đầu sau ít nhất 1 giờ kể từ lúc đặt. '
          'Khung của hôm nay trong vòng 1 giờ tới sẽ không hiện.',
        ),
```

(`footnote` is in `lib/pharmacist/design.dart`, already imported.)

- [ ] **Step 4: CLAUDE.md** — add after the `176` row (the last row of the migration table on `dev`):

```
| 177 | **Chưa chạy.** Không cần deploy BE; app cũ vẫn đúng (chỉ hiện 7 ô ngày). `177_booking_window_eight_days` (phản hồi 04/12): `booking_free_slots` sinh hôm nay + 7 ngày thay vì + 6 — khung đặt cho đúng thứ của hôm nay mà đã lọt vào mốc 1 giờ không còn biến mất cả tuần. Giữ luật bắt đầu cách hiện tại ≥ 1 giờ. S55 hiện 8 ô ngày. Kiểm: cuối file. Gỡ: chạy lại file với `generate_series(0, 6)` |
```

and in the `GET /api/v1/bookings/slots…` endpoint row change `chọn khung trong 7 ngày tới` to `chọn khung trong 8 ngày tới (177)`.

- [ ] **Step 5: Run** `flutter test test/pharmacist_booking_boundary_test.dart` and `grep -rn "P10Availability" test -l | xargs flutter test` → PASS.
- [ ] **Step 6: Commit** `git add migrations/177_booking_window_eight_days.sql && git commit -am "fix(booking): slots cover today + 7 days so a same-weekday window is never invisible (177)"`

---

### Task 11: P19 from history — grey patient tabs, no "Tra dược thư"

**Files:**
- Modify: `lib/pharmacist/screens/consult_room.dart` (`_tab`, tab row in `build`)
- Test: `test/consultation_pharmacist_chat_test.dart` (append)

- [ ] **Step 1: Test** — append (reuse the file's `open(tester, …)` helper with a COMPLETED destination; copy the completed-session setup used by the test at ~line 460 that expects the ended panel):

```dart
    testWidgets('history (ended) session: patient tabs are grey and disabled, no "Tra dược thư"', (tester) async {
      // <same setup as the completed test at ~line 460>
      for (final to in ['p20', 'p21']) {
        final tab = find.byKey(ValueKey('p19-shortcut-$to'));
        expect(tester.widget<InkWell>(tab).onTap, isNull);
        expect(
          find.ancestor(of: tab, matching: find.byWidgetPredicate((w) => w is Material && w.color == pharm.T.n200)),
          findsOneWidget,
        );
      }
      expect(find.text('Tra dược thư'), findsNothing);
      expect(find.byKey(const ValueKey('p19-shortcut-p24')), findsOneWidget);
    });
```

- [ ] **Step 2: Run** → FAIL.

- [ ] **Step 3: Implement** — in `_tab`, change `color: T.shell,` to `color: enabled ? T.shell : T.n200,`; icon color `enabled ? T.primary : T.n500`; text color `enabled ? T.ink : T.n500`. Wrap the `Material(...)` in `Semantics(enabled: enabled, child: …)`.

In `build`, replace the tab row children:

```dart
                      _tab('Hồ sơ bệnh nhân', 'p20', showProfileIcon: true, enabled: active && _id != null),
                      _tab('Thuốc đang dùng', 'p21', enabled: active && _id != null),
                      // Lịch sử (phiên đã kết thúc): không tra dược thư (phản hồi 04/12).
                      if (loaded?.status != ConsultationStatus.completed) _tab('Tra dược thư', 'p23'),
                      _tab('Ghi chú', 'p24'),
```

- [ ] **Step 4: Run** `flutter test test/consultation_pharmacist_chat_test.dart test/consultation_workspace_test.dart` → PASS (the active-session test at ~line 345 still finds "Tra dược thư").
- [ ] **Step 5: Commit** `git commit -am "feat(p19): history view greys patient tabs and drops drug lookup"`

---

### Task 12: Migration 178 + p15 request cards (full name, age, gender, refresh icon)

**Files:**
- Create: `migrations/178_waiting_patient_briefs.sql`
- Create: `lib/pharmacist/data/patient_brief.dart`
- Modify: `lib/pharmacist/screens/request_summary.dart`
- Modify: `lib/pharmacist/screens/consultation_queue.dart`
- Modify: `lib/pharmacist/screens/plan_call_inbox.dart`
- Modify: `CLAUDE.md`
- Test: `test/waiting_request_timer_test.dart` (append) — it already pumps `WaitingRequestCard`

- [ ] **Step 1: Migration** (query body verified read-only on live 04/12: returns age 32 / `MALE` for a request whose patient has a profile, nulls otherwise):

```sql
-- 178 · Tuổi và giới tính của người cần tư vấn trên thẻ yêu cầu chờ (p15, phản hồi 04/12/2026).
-- Chỉ dược sĩ (hồ sơ dược sĩ, không tạm ngưng) gọi được; chỉ yêu cầu đang chờ mà dược sĩ đó được thấy:
-- yêu cầu dùng lượt / miễn phí OPEN gửi chung hoặc gửi đúng người gọi, và yêu cầu trả phí PENDING của người gọi.
-- Không trả ngày sinh, chỉ số tuổi (giờ VN). Không cần deploy BE.
begin;

create or replace function public.waiting_patient_briefs(p_ids uuid[])
returns table(request_id uuid, age int, gender text)
language sql stable security definer set search_path = ''
as $$
  with me as (
    select 1 from public.pharmacist_profiles p
     where p.user_id = auth.uid() and not p.suspended
  ), reqs as (
    select q.id, q.patient_id from public.plan_call_requests q
     where q.id = any(p_ids) and q.status = 'OPEN'
       and (q.pharmacist_id is null or q.pharmacist_id = auth.uid())
    union all
    select s.id, s.patient_id from public.consultation_sessions s
     where s.id = any(p_ids) and s.status = 'PENDING' and s.pharmacist_id = auth.uid()
  )
  select r.id,
         case when h.date_of_birth is null then null
              else extract(year from age((now() at time zone 'Asia/Ho_Chi_Minh')::date, h.date_of_birth))::int end,
         upper(h.gender)
    from reqs r
    join me on true
    left join lateral (select hp.date_of_birth, hp.gender from public.health_profiles hp
                        where hp.user_id = r.patient_id order by hp.created_at desc limit 1) h on true
   limit 50;
$$;

revoke all on function public.waiting_patient_briefs(uuid[]) from public, anon;
grant execute on function public.waiting_patient_briefs(uuid[]) to authenticated;

commit;

-- Kiểm: SQL editor không có auth.uid() nên luôn rỗng — kiểm bằng JWT dược sĩ:
--   POST /rest/v1/rpc/waiting_patient_briefs {"p_ids": ["<id yêu cầu đang chờ>"]} → [{request_id, age, gender}]
--   Cùng lời gọi bằng JWT bệnh nhân → [].
-- Gỡ: drop function public.waiting_patient_briefs(uuid[]);
```

As in Task 10, the user runs it (and saves it as a team saved query). The app works without it (the line just stays hidden).

- [ ] **Step 2: Data class + read** — `lib/pharmacist/data/patient_brief.dart`:

```dart
// 178 · Tuổi, giới tính của người cần tư vấn trên thẻ yêu cầu chờ. Lỗi / chưa chạy 178 / test: không hiện gì.
import 'backend.dart';

class PatientBrief {
  final int? age;
  final String? gender; // MALE | FEMALE | OTHER
  const PatientBrief({this.age, this.gender});

  /// "32 tuổi, Nam" — null khi không biết gì.
  String? get label {
    final g = switch (gender) { 'MALE' => 'Nam', 'FEMALE' => 'Nữ', 'OTHER' => 'Khác', _ => null };
    final parts = [if (age != null) '$age tuổi', ?g];
    return parts.isEmpty ? null : parts.join(', ');
  }
}

class PatientBriefs {
  // ponytail: một lời gọi mỗi yêu cầu, nhớ suốt lần chạy app; gộp thành một lời gọi theo lô nếu hàng chờ dài.
  static final _cache = <String, Future<PatientBrief?>>{};

  static Future<PatientBrief?> of(String requestId) => _cache.putIfAbsent(requestId, () => _read(requestId));

  static Future<PatientBrief?> _read(String id) async {
    if (!Backend.ready) return null;
    try {
      final rows = await Backend.db.rpc('waiting_patient_briefs', params: {'p_ids': [id]}) as List;
      if (rows.isEmpty) return null;
      final r = rows.first as Map<String, dynamic>;
      return PatientBrief(age: (r['age'] as num?)?.toInt(), gender: r['gender'] as String?);
    } catch (_) {
      _cache.remove(id); // thử lại ở lần dựng sau
      return null;
    }
  }
}
```

- [ ] **Step 3: Failing test** — append to `test/waiting_request_timer_test.dart` (add imports for `request_summary.dart` if missing and `package:drfamilyoi_mobile_pharmacist/pharmacist/data/patient_brief.dart`):

```dart
  testWidgets('card shows the full name, age and gender up top', (t) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: WaitingRequestCard(
            request: WaitingRequest(
              id: 'r1',
              patientName: 'Nguyễn Thị Minh Khai Phương Thảo',
              topic: 'Liều dùng',
              waitingSeconds: 5,
              brief: Future.value(const PatientBrief(age: 32, gender: 'FEMALE')),
            ),
            detailKey: const ValueKey('d'),
            onDetail: () {},
          ),
        ),
      ),
    ));
    await t.pump();
    expect(find.text('BN. Nguyễn Thị Minh Khai Phương Thảo'), findsOneWidget);
    expect(find.text('32 tuổi, Nữ'), findsOneWidget);
    await t.pumpWidget(const SizedBox()); // stop the 1 s timer
  });
```

Run `flutter test test/waiting_request_timer_test.dart` → FAIL.

- [ ] **Step 4: Implement the card/summary** in `request_summary.dart` (import `'../data/patient_brief.dart'` and `'../../features/consultation/consultation_names.dart'`):

Add to `WaitingRequest`: field `final Future<PatientBrief?>? brief;` and constructor param `this.brief,`.

Add a private widget:

```dart
/// Tên đầy đủ + "32 tuổi, Nam" (178). Không biết tuổi/giới thì chỉ còn tên.
class _Who extends StatelessWidget {
  final WaitingRequest request;
  final double avatar;
  const _Who(this.request, {this.avatar = 44});
  @override
  Widget build(BuildContext context) {
    final r = request;
    final requester = r.declarations.requesterName;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Avatar(_initials(r.patientName), size: avatar, url: r.patientAvatarUrl),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(patientTitle(r.patientName), style: serif(16, weight: FontWeight.w700, height: 1.3)),
              FutureBuilder<PatientBrief?>(
                future: r.brief,
                builder: (_, snap) => switch (snap.data?.label) {
                  final label? => Text(label, style: serif(14, color: T.n700)),
                  null => const SizedBox.shrink(),
                },
              ),
              if (requester != null)
                Text('Hỏi hộ bởi $requester', style: serif(13, color: T.n700)),
            ],
          ),
        ),
      ],
    );
  }
}
```

`WaitingRequestCard.build` — the column becomes:

```dart
        children: [
          _Who(r),
          const SizedBox(height: 12),
          Text(r.topicText, style: serif(16, weight: FontWeight.w700, height: 1.35)),
          const SizedBox(height: 4),
          Text(
            (note?.isNotEmpty ?? false) ? note! : 'Chưa có câu hỏi chi tiết',
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: serif(14, height: 1.5, color: (note?.isNotEmpty ?? false) ? T.n800 : T.n600),
          ),
          const SizedBox(height: 10),
          const Divider(height: 1, color: T.n200),
          const SizedBox(height: 4),
          _Field(
            'Thời gian chờ',
            _WaitingTime(r, serif(13.5, weight: FontWeight.w600, color: T.amber, tabular: true)),
          ),
          if (r.attachmentCount case final count?)
            _Field('Ảnh toa, tệp', Text(_filesText(count)))
          else if (r.attachmentCounter case final counter?)
            counter((count) => _Field('Ảnh toa, tệp', Text(_filesText(count)))),
          if (r.mode case final mode?) _Field('Hình thức', Text(mode)),
          if (r.declarations.allergies case final a?) _Field('Dị ứng', Text(a)),
          const SizedBox(height: 10),
          Btn.outline(
            busy ? 'Đang xử lý…' : 'Xem chi tiết',
            key: detailKey,
            busy: busy,
            onTap: onDetail,
          ),
        ],
```

(The old `_Field('Người cần tư vấn', Text(r.patientName))` row is gone — `_Who` replaces it.)

`_Summary.build` — replace the `_group('Người cần tư vấn', [...])` children with `[ _Who(r, avatar: 48) ]` (the requester line now lives in `_Who`).

- [ ] **Step 5: Pass the brief** — `consultation_queue.dart` `_summary(item)`: add `brief: PatientBriefs.of(item.id),`. `plan_call_inbox.dart` `_summary(item)`: add `brief: PatientBriefs.of(item.id),`. Import `'../data/patient_brief.dart'` in both.

Refresh icon — `consultation_queue.dart`, replace

```dart
                    trailing: LinkBtn(
                      'Làm mới',
                      onTap: controller.accountValid
                          ? () {
                              controller.refresh();
                              _planKey.currentState?.refresh();
                            }
                          : null,
                    ),
```
with
```dart
                    trailing: IconButton(
                      key: const ValueKey('p15-refresh'),
                      tooltip: 'Làm mới',
                      onPressed: controller.accountValid
                          ? () {
                              controller.refresh();
                              _planKey.currentState?.refresh();
                            }
                          : null,
                      icon: const PhosphorIcon(PhosphorIconsRegular.arrowClockwise, size: 20, color: T.primary),
                    ),
```

- [ ] **Step 6: CLAUDE.md** — add after the 177 row:

```
| 178 | **Chưa chạy.** Không cần deploy BE; app thiếu 178 thì thẻ yêu cầu chỉ không có dòng tuổi/giới tính. `178_waiting_patient_briefs` (phản hồi 04/12): `waiting_patient_briefs(p_ids uuid[])` (security definer, `authenticated`) — tuổi (giờ VN) và giới tính của người cần tư vấn, chỉ cho dược sĩ không tạm ngưng, chỉ yêu cầu dùng lượt/miễn phí OPEN gửi chung hoặc gửi đúng người gọi và yêu cầu trả phí PENDING của người gọi. Không trả ngày sinh. p15 (`PatientBriefs`) gọi mỗi thẻ một lần. Gỡ: `drop function public.waiting_patient_briefs(uuid[]);` |
```

- [ ] **Step 7: Run** `flutter test test/waiting_request_timer_test.dart test/consultation_queue_test.dart test/consultation_queue_live_test.dart test/pharmacist_plan_call_tabs_test.dart test/dfoi_445_free_consultation_test.dart` → PASS. `grep -rn "find.text('Làm mới')" test` — `p59_orders_test` is a different screen; `dfoi_297_test:790` expects it absent (still true). Any test that looked for `'Người cần tư vấn'` on the **card** now finds the `BN. …` name instead — update to `find.text('BN. <fixture name>')`.
- [ ] **Step 8: Commit** `git add migrations/178_waiting_patient_briefs.sql lib/pharmacist/data/patient_brief.dart && git commit -am "feat(p15): request cards show full name, age and gender (178), refresh as an icon"`

---

### Task 13: P34 Lịch sử tư vấn — status filter, month timeline, "BN." names

**Files:**
- Modify: `lib/pharmacist/screens/records_settings.dart` (`_P34State`)
- Test: `test/pharmacist_history_test.dart` (append)

- [ ] **Step 1: Failing test** — append to `test/pharmacist_history_test.dart`:

```dart
  testWidgets('P34 filters by status and groups sessions by month on a timeline', (tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    ConsultSession s(String id, String status, DateTime at) => ConsultSession(
      id: id,
      status: status,
      topic: 'Liều dùng',
      patientId: 'u-$id',
      pharmacistId: 'ph',
      patientName: 'Trần Văn $id',
      pharmacistName: 'Dược sĩ',
      acceptedAt: at,
      endedAt: status == 'COMPLETED' ? at.add(const Duration(minutes: 10)) : null,
    );
    await tester.pumpWidget(MaterialApp(
      home: P34ConsultHistory(load: () async => [
        s('A', 'ACTIVE', DateTime(2026, 12, 4, 9)),
        s('B', 'COMPLETED', DateTime(2026, 12, 2, 9)),
        s('C', 'COMPLETED', DateTime(2026, 11, 20, 9)),
      ]),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Tháng 12/2026'), findsOneWidget);
    expect(find.text('Tháng 11/2026'), findsOneWidget);
    expect(find.text('BN. Trần Văn A'), findsOneWidget);
    expect(find.byKey(const ValueKey('p34-timeline-dot-A')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('p34-filter-ACTIVE')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('p34-A')), findsOneWidget);
    expect(find.byKey(const ValueKey('p34-B')), findsNothing);
    expect(find.text('Tháng 11/2026'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('p34-filter-COMPLETED')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('p34-A')), findsNothing);
    expect(find.byKey(const ValueKey('p34-C')), findsOneWidget);
  });
```

Run → FAIL.

- [ ] **Step 2: Implement** — in `records_settings.dart` add `import '../../features/consultation/consultation_names.dart';` and replace the whole `_P34State` class with:

```dart
class _P34State extends State<P34ConsultHistory> {
  late Future<List<ConsultSession>> _future = _read();
  String _filter = 'ALL'; // ALL | ACTIVE | COMPLETED

  static DateTime? _at(ConsultSession s) => (s.endedAt ?? s.acceptedAt)?.toLocal();

  Future<List<ConsultSession>> _read() async {
    final list = await (widget.load?.call() ?? _both());
    return [...list]..sort((a, b) => (_at(b) ?? DateTime(0)).compareTo(_at(a) ?? DateTime(0)));
  }

  /// Phiên đang mở và đã kết thúc (phản hồi 04/12: lọc theo trạng thái).
  static Future<List<ConsultSession>> _both() async {
    final api = ConsultationApi();
    final (active, done) = await (api.mine('ACTIVE'), api.mine('COMPLETED')).wait;
    return [...active, ...done];
  }

  Future<void> _refresh() async {
    final next = _read();
    setState(() => _future = next);
    await next.catchError((_) => const <ConsultSession>[]);
  }

  String _two(int n) => n.toString().padLeft(2, '0');
  String _when(DateTime d) => '${_two(d.day)}/${_two(d.month)}, ${_two(d.hour)}:${_two(d.minute)}';

  Widget _filters() => Wrap(
    spacing: 8,
    runSpacing: 4,
    children: [
      for (final (f, label) in const [('ALL', 'Tất cả'), ('ACTIVE', 'Đang tư vấn'), ('COMPLETED', 'Đã kết thúc')])
        ChoiceChip(
          key: ValueKey('p34-filter-$f'),
          label: Text(label),
          selected: _filter == f,
          selectedColor: T.primary,
          backgroundColor: T.shell,
          showCheckmark: false,
          shape: const StadiumBorder(),
          materialTapTargetSize: MaterialTapTargetSize.padded,
          side: BorderSide(color: _filter == f ? Colors.transparent : T.n200),
          labelStyle: serif(13, weight: FontWeight.w600, color: _filter == f ? T.shell : T.n700),
          onSelected: (on) {
            if (on) setState(() => _filter = f);
          },
        ),
    ],
  );

  /// Một mốc trên dòng thời gian: chấm (xanh = đang tư vấn) + đường nối, rồi thẻ phiên.
  Widget _timelineRow(ConsultSession session, {required bool first, required bool last}) {
    final active = session.active;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 20,
            child: Column(
              children: [
                Container(width: 2, height: 18, color: first ? Colors.transparent : T.n300),
                Container(
                  key: ValueKey('p34-timeline-dot-${session.id}'),
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    color: active ? T.primary : T.n400,
                    shape: BoxShape.circle,
                    border: Border.all(color: T.shell, width: 2),
                  ),
                ),
                Expanded(child: Container(width: 2, color: last ? Colors.transparent : T.n300)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(padding: const EdgeInsets.only(bottom: 10), child: _row(session)),
          ),
        ],
      ),
    );
  }

  Widget _row(ConsultSession session) {
    final name = session.patientName.trim();
    final topic = session.topic.trim();
    final date = _at(session);
    final rating = session.rating;
    return ShellCard(
      key: ValueKey('p34-${session.id}'),
      padding: EdgeInsets.zero,
      radius: 12,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => openPharmacistWorkspace(Navigator.of(context), session.id, routes: pharmacistWorkspaceRoutes),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ExcludeSemantics(child: Avatar(initials(name), url: session.patientAvatarUrl, size: 40)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(patientTitle(name), style: serif(15, weight: FontWeight.w700)),
                    if (topic.isNotEmpty && topic != name) ...[
                      const SizedBox(height: 4),
                      Text(topic, style: serif(14, height: 1.4)),
                    ],
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        session.active
                            ? const Pill('Đang tư vấn', bg: T.tint, fg: T.primary, size: 12)
                            : const Pill.neutral('Đã kết thúc'),
                        if (date != null) Text(_when(date), style: serif(12.5, color: T.n700)),
                        if (rating != null)
                          Text('$rating/5 sao', style: serif(12.5, color: T.n700, weight: FontWeight.w600)),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              const ExcludeSemantics(child: Icon(PhosphorIconsRegular.caretRight, size: 16, color: T.n700)),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _months(List<ConsultSession> items) {
    final groups = <String, List<ConsultSession>>{};
    for (final s in items) {
      final d = _at(s);
      groups.putIfAbsent(d == null ? 'Chưa rõ thời gian' : 'Tháng ${_two(d.month)}/${d.year}', () => []).add(s);
    }
    return [
      for (final MapEntry(key: month, value: rows) in groups.entries) ...[
        Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 8),
          child: Row(children: [
            Expanded(child: Semantics(header: true, child: Text(month, style: serif(15, weight: FontWeight.w700)))),
            Text('${rows.length} phiên', style: serif(13, color: T.n700)),
          ]),
        ),
        for (final (i, s) in rows.indexed) _timelineRow(s, first: i == 0, last: i == rows.length - 1),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) => PScreen(
    bottom: ModalRoute.of(context)?.settings.arguments == ConsultHistoryOrigin.profile
        ? null
        : const PharmTabBar(active: 'p17'),
    onRefresh: _refresh,
    top: PharmTopBar(kicker: '', title: 'Lịch sử tư vấn', back: true, onBack: () => back(context)),
    body: PharmTabContent(
      child: FutureBuilder<List<ConsultSession>>(
        future: _future,
        builder: (context, snap) {
          final all = snap.data;
          if (all == null && snap.connectionState != ConnectionState.done) {
            return const LinearProgressIndicator(color: T.primary);
          }
          if (snap.hasError) {
            return ConnectionRetry(message: 'Chưa tải được lịch sử tư vấn.', onRetry: _refresh);
          }
          final items = [
            for (final s in all ?? const <ConsultSession>[])
              if (_filter == 'ALL' || s.status == _filter) s,
          ];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _filters(),
              if (items.isEmpty) ...[
                const SizedBox(height: 12),
                Panel.neutral(switch (_filter) {
                  'ACTIVE' => 'Không có phiên nào đang tư vấn.',
                  'COMPLETED' => 'Chưa có phiên tư vấn nào đã kết thúc.',
                  _ => 'Chưa có phiên tư vấn nào.',
                }),
              ] else
                ..._months(items),
            ],
          );
        },
      ),
    ),
  );
}
```

Check before running: `grep -n "const Pill(\|Pill.neutral" lib/pharmacist/design.dart` confirms `Pill(text, {bg, fg, size})` and `Pill.neutral(text)`; `Panel.neutral(String, {icon})` is used elsewhere in this file. If `Panel.neutral` is a `const` constructor taking a literal only, drop `const` (it is called with a non-const `switch` here, so no `const`).

- [ ] **Step 3: Run** `flutter test test/pharmacist_history_test.dart` → PASS, including the existing narrow-width spacing test (`p34-b` above `p34-a`, ≥ 8 px gap from the 10 px bottom padding; empty `load` still renders the empty panel).
- [ ] **Step 4: Commit** `git commit -am "feat(p34): status filter, month timeline and BN. names in consultation history"`

---

### Task 14: Whole-suite check, analyzer, docs

- [ ] **Step 1:** `flutter analyze` → no new issues (fix unused imports, e.g. `PopupMenuButton`-only imports in `consultation_chat_view.dart`, the `badge`/`Tag` usage removed from `_person`).
- [ ] **Step 2:** `flutter test` → all green. Fix any remaining hit of: `'consultation-menu'`, `'Tư vấn ngay'` on cards, `' · '` strings in the touched widgets, `'Đang tìm dược sĩ rảnh'` for **named** requests, `'Chỉ đọc'`, `'Phiên đã kết thúc. Chỉ xem lại'`. Do not weaken unrelated assertions.
- [ ] **Step 3:** `grep -rn "consultation-menu\|_completionText\|Chỉ xem lại" lib` → no hits.
- [ ] **Step 4:** Commit any fixes: `git commit -am "test: align consultation tests with the 04/12 UX changes"`.
- [ ] **Step 5:** Tell the user: migrations **177** and **178** must be run by them in the SQL editor and saved as team saved queries (`177_booking_window_eight_days`, `178_waiting_patient_briefs`); ask before `git push` / PR.

---

## Manual QA checklist (on a phone, after 177 + 178 run)

1. Pharmacist at 10:39 sets Thu 10:40–12:00, 20 min → user on S55 sees today 11:40 **and next Thursday** 10:40/11:00/11:20/11:40. Set a window entirely inside the next hour → today shows nothing, next week's same day shows all slots. P10 shows the 1-hour note.
2. User taps **Gọi ngay** on DS. A → form → waiting screen "Đang gọi DS. A"; **Nhắn ngay** → "Đang chờ DS. A nhận tin nhắn". "Tư vấn ngay" (quick match at the top of S31) still says "Đang tìm dược sĩ rảnh".
3. Pharmacist accepts → both phones show "Bạn đang trong phiên tư vấn" with the other's DS./BN. name (not for an auto-call request).
4. Typing on either side → "<DS./BN. tên> đang nhập…" at the left edge on both screens.
5. End the session → both sides get the half-screen panel; patient has Đánh giá / Khiếu nại; both have **Về trang chủ** (patient → S14, pharmacist → p11). No "Chỉ đọc", no "a · b · c".
6. Patient chat header: exit icon while active; ended session (from history) shows ⓘ → full "Thông tin phiên" sheet.
7. P19 opened from P34 on an ended session: "Hồ sơ bệnh nhân" and "Thuốc đang dùng" grey and inert, no "Tra dược thư".
8. p15: each card shows avatar, `BN. <full name>`, "32 tuổi, Nam" (when the profile has them), refresh is an icon.
9. P34: chips Tất cả / Đang tư vấn / Đã kết thúc; month headers with counts; timeline dots.
10. Forms: label above each field, one subtitle line, scrollbar appears when the sheet content is taller than the sheet (large text or keyboard open).
