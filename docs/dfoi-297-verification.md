# DFOI-297 — S31 hub and request sheet

19 October 2026. Trần Minh Huy; parent DFOI-296 AC1–AC6. User authorized
committing/pushing the reviewed mobile implementation in this coding chat.
Publication branch: `feature/dfoi-297-consultation-hub`; integration target `dev`.
Exact published commit is recorded in the shared handoff documents.
No PR, merge, deployment or Jira edit.

## Baseline and manifest

Fetched `origin` and inspected refs. Mobile `origin/dev` remains
`2c8f9926d4a4c1285cfbc0c935f18fe3d434fe8c`, excluding published 300.
Created the requested branch directly from published 300
`6b56a4deaa5ba61cafa20a92c8c64d3fbe03677f`; that commit is the implementation baseline and remains an ancestor.
No duplicate cherry-pick or shared-branch merge. Backend/Admin unchanged.

- `lib/screens/consultation/consultation_hub.dart`: hub, fresh new-action coverage
  gate, independent booking reads, lifecycle/account handling, countdown display,
  app-kit directory, typed recovery draft and bottom sheet.
- `lib/screens/consultation/consultation_views.dart`: exports the new hub; removes
  the old directory/inline form. Existing waiting implementation retained.
- `lib/features/consultation/consultation_controller.dart`: additive per-session
  server clock anchors, injectable elapsed time and separate directory/session
  read errors; successful directory/PENDING/ACTIVE sections survive other failures.
  Selection rejects disposed/foreign-account controllers; `canSubmit` reflects the
  existing busy submission guard. POST validation/payload, uncertain-create guard,
  transitions and five-second pending fallback remain intact.
- `test/dfoi_297_test.dart`: 28 new isolated model/widget/lifecycle/render cases.
- `test/hub_fakes.dart`: deterministic eligibility/booking dependencies.
- `test/consultation_test.dart`: injects these dependencies for old S31 tests;
  adapts the directory regression to open the sheet and checks off-duty booking.
- This report and `docs/dfoi-297-render/*.png`: actual rendered evidence.

Shared IMPLEMENTATION-CONTRACT/STATUS, Project Memory and Workload updated outside
the mobile repository. Historical six-ticket checks are not this feature's proof.

## Hub and navigation contracts

`S31ConsultationDirectory` retains `repository`, `pushes`, `visible`; optional
`bookings`, `eligibility`, `elapsedNow`, `onChat` are isolated-test seams. Production
uses the existing runtime `consultationRepository`, `bookingRepository` and
`consultationEligibilityReader`. No direct subscription/Host reads.

ACTIVE cards precede every PENDING card; no mock-driven limit. Active actions fetch
fresh `detail(id)`, require exact session/patient identity, then use the existing
typed patient `ConsultationDestination` handler (and its deduplication); typed chat
route is the fallback. Changed server states open the existing waiting route.
Pending actions use `consultationRequestRoute` with that exact String session ID.
Existing navigation bypasses Gold upsell, even after coverage ends.

Confirmed bookings are filtered by current patient, `serverNow <= startsAt <=
serverNow + 7 days`, sorted earliest first. Closed/past rows are excluded. The
separate booking error never becomes an empty-success claim or removes sessions/
pharmacists. `Tất cả lịch tư vấn` always opens existing `s51` without arguments;
directory booking keeps `s55` with `BookingPharmacist(id,name)`.

OWN/FAMILY permit new forms; only explicit uncovered goes to `s39` before topic
entry. Unavailable/loading has neutral copy/retry and no uncovered inference.
Each NEW action rereads coverage. Reveal/tab return, resume and account changes
refresh it; the one-second display timer and controller fallback do not read it.
HTTP 404/503/network/malformed classification remains the reviewed 300 reader's
contract. POST 403/4002 and stale-duty 4004 remain authoritative errors.

The hub uses a single always-scrollable ListView/RefreshIndicator, including empty
content. Actual specialties are toggles alongside Đang trực/Tất cả; on-duty sorts
first, ID provides stable ties. No whole-card opacity. Off-duty has booking only;
zero ratings show Mới. Initials Avatar and Phosphor star/shield avoid invented
images/duty times and missing Unicode icon glyphs. Normal text has paired actions;
large text stacks them. Existing `pharmacist-{id}` / `book-{id}` keys remain;
new `message-{id}` and `session-{id}` keys identify their actions/cards.

## Clock and account contracts

`ConsultationController.serverTimeFor(String id)` returns the last successful
session-page `serverNow` plus monotonic elapsed duration since receipt. Each page
anchors its own rows, so later pagination cannot reset earlier page timestamps.
`elapsedNow: Duration Function()` can replace Stopwatch for deterministic tests;
the hub forwards it and uses it for its booking anchor as well. This is read
metadata; it neither changes session state nor fetches detail each second.

A visible/foreground hub ticks the countdown locally once per second. At zero it
requests one additional controller refresh per expired displayed ID, shows
`Đang cập nhật trạng thái…` and retains server PENDING until a server response says
otherwise. Existing five-second fallback still reconciles PENDING. A later valid
anchor with positive remaining time rearms the zero trigger. Hidden routes/tabs,
background and disposal stop the display timer and existing polling visibility.
Reveal/resume refresh/reanchor; no local EXPIRED or device-wall-clock inference.

The existing account-generation mixin guards coverage, booking and navigation
responses. Account changes replace/dispose the old screen controller, clear
drafts/anchors and reject old callbacks. The sheet also observes account changes,
clears/closes, and checks identity on editing/submission. Tests cover late reads,
late active detail and changed-account draft handling. Real Auth/push lifecycle
and same-account logout/login on device still require acceptance below.

## Exact recovery contract for DFOI-298

Import `screens/consultation/consultation_views.dart` (re-exports the hub), or
`consultation_hub.dart` directly.

```dart
final draft = ConsultationRequestDraft.fromSession(detail.session);
final created = await showConsultationRequestSheet(
  context,
  controller: accountScopedDirectoryController,
  pharmacist: currentOnDutyPharmacist,
  authorize: recheckNewRequestEligibility,
  draft: retainedDraft ?? draft,
  onDraftChanged: (value) => retainedDraft = value,
);
```

`ConsultationRequestDraft({String topic = '', String note = ''})` retains raw text;
`fromSession` copies `topic` and `requestNote ?? ''`. `onDraftChanged` emits edits,
including chip selections, so the caller can retain them across dismissal/outcome.
The hub retains drafts by pharmacist and clears them on account change.

The helper requires an initialized, current-account directory controller, a real
on-duty pharmacist and a caller-owned `Future<bool> Function()` authorization
callback. That callback must freshly use the shared eligibility reader, route
explicit uncovered to s39 and return false for unknown/stale account state. The
hub already does this. The helper checks single-flight/uncertain guards, awaits
authorization, selects that pharmacist with controller guards and opens the sheet.
298 must retain the same account-scoped uncertain-create protection; never create
a fresh controller just to bypass an unresolved timed-out POST. Close the old
waiting controller/route only as appropriate for 298's own outcome UX.

Opening, rebuilding, dismissing or selecting a chip never POSTs. Return is
`Future<ConsultationDetail?>`: null for dismissal/refusal; a successful create
returns the server detail. Caller owns subsequent exact-session waiting navigation.
The hub already opens `consultationRequestRoute` with `created.session.id`.

Topic/note keys remain `consultation-topic` / `consultation-note`. Counters and
field validation use trimmed `.runes.length` (1–200 topic, <=2000 note); no UTF-16
or grapheme limit replaces it. Raw edits go to the unchanged repository, which
trims payload strings and emits null for blank notes. Busy submit locks fields,
chips, close/system back and duplicate taps. Sheet drag/barrier dismissal is
disabled; explicit Đóng/system back works while idle. Keyboard insets and a
scrolling body keep fields and submit reachable.

Stale duty/coverage refuses honestly and retains edits. Uncertain create blocks
resubmission even after close/reopen. Only hub `Tùy chọn gửi yêu cầu khác` plus the
explicit confirmation dialog calls `acknowledgeUncertainCreate`; refresh/reveal/
rebuild never clears that guard. No 298 waiting redesign is implemented here.

## Verification actually performed

Final isolated suite: **169 passed, zero failures/skips**. Includes 28 new 297
cases, reviewed 300 tests and consultation/booking/patient+pharmacist chat/end/
workspace/queue/call/push navigation regressions. The formerly failing old directory
test now passes through app-kit cards and the new sheet; no assertions suppressed
or coverage deleted. Existing HTTP tests verify exact trimmed/null payloads and
Unicode limits; new sheet checks raw forwarding, field errors/counters, successful
server-ID navigation, busy locking, stale duty/coverage and uncertain protection.

```powershell
flutter test --no-pub test/dfoi_297_test.dart test/consultation_test.dart test/dfoi_300_test.dart test/booking_test.dart test/consultation_chat_test.dart test/consultation_chat_end_test.dart test/consultation_workspace_test.dart test/consultation_pharmacist_chat_test.dart test/consultation_queue_test.dart test/call_test.dart test/chat_push_test.dart
flutter analyze --no-pub lib/features/consultation/consultation_controller.dart lib/screens/consultation/consultation_views.dart lib/screens/consultation/consultation_hub.dart test/dfoi_297_test.dart test/hub_fakes.dart test/consultation_test.dart
git diff --check
```

Scoped analysis **no issues**. Full analysis: the same 25 existing warning/info
outside these files, zero analyzer errors. Logs: `build/dfoi-297-regressions-final.log`,
`build/dfoi-297-analysis-final.log`, `build/dfoi-297-full-analysis.log`. Earlier
iteration logs contain corrected harness/scroll/timing assumptions. No live-test
files, application server, scheduler, Supabase/FCM/provider calls or fixture writes
were executed. All HTTP clients/providers in the selected checks use isolated fakes.

## Render evidence

Eleven Flutter RepaintBoundary PNGs at **360x640 logical pixels**, exported 2x,
compared with the supplied `01-s31-hub.png` and visually inspected. Real long
Vietnamese names wrap; active/pending cards remain multiple and scrollable. The
fixed masthead, serif/green app kit, initials, chips, full-contrast cards and fields
follow the reference. Large text intentionally stacks actions instead of clipping.
No final layout/overflow exceptions; missing Unicode star was replaced by Phosphor.

- [Hub normal](dfoi-297-render/hub-360x640-1.0.png)
- [Hub large text](dfoi-297-render/hub-360x640-1.3.png)
- [Directory normal](dfoi-297-render/directory-360x640-1.0.png)
- [Directory large text](dfoi-297-render/directory-360x640-1.3.png)
- [Sheet normal](dfoi-297-render/sheet-360x640-1.0.png)
- [Sheet large text](dfoi-297-render/sheet-360x640-1.3.png)
- [Sheet scrolled above simulated 260dp keyboard](dfoi-297-render/sheet-keyboard-360x640-1.3.png)
- [Sheet stale-duty error and disabled submit](dfoi-297-render/sheet-error-360x640-1.3.png)
- [Empty](dfoi-297-render/hub-empty-360x640-1.3.png)
- [Partial/unknown](dfoi-297-render/hub-partial-360x640-1.3.png)
- [Loading](dfoi-297-render/hub-loading-360x640-1.3.png)

The render test loads already-prepared SourceSerif4 regular/500/600/700 files in
`build/` (same assets used for 300), plus bundled Phosphor. It does not download
fonts or skip silently when absent. Keyboard area is simulated by viewInsets;
native status bars, six-tab shell and native keyboard are outside these renders.

## Boundaries and pending manual acceptance

No migration needed/created/reserved/applied; no schema/function/trigger/RLS/grant/
Storage/configuration changes. Any newly required change remains Huy-manual and
must recheck latest migrations/reservations before choosing a number. No dependency
upgrade. Unrelated `pubspec.lock` unchanged byte-for-byte, SHA256
`D3449F422D703BAC1A0A56440D63A28724F304D7C315EAC769DA0F7906E9E853`.
No backend/Admin/299 chat/298 waiting/300 destination rewrite.

`flutter devices --machine` still lists Windows/Edge only, no Android emulator or
phone. Pending: native keyboard/back/drag/accessibility/text scaling, persistent-tab
integration, real Auth switches, push cold entry and provider/network/clock behavior.
Backend301 is published at `d8697a6a22b7cd87422134493f26b63d7b2cae91`;
its deployed endpoint availability is **not established** by these isolated tests.

After authorized 301 rollout, use approved existing own/family/uncovered accounts
to verify GET states and return/resume refresh on the real app. Existing active
resumption must still work after coverage ends. With separately authorized mutation
tests, verify stale-duty and coverage denials, one successful request and waiting
server ID, booking routing, timeout reconciliation and real push/countdown. Do not
reuse old dummy-account permission or start writable jobs for this acceptance.
Sequence remains **301 -> 300 -> 297 -> 298 -> 299**; parent296 acceptance pending.
