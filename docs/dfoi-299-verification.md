# DFOI-299 — Patient consultation chat UX verification

19 October 2026, Trần Minh Huy. Local implementation and available isolated verification complete on `feature/dfoi-299-consultation-chat-ux`. DFOI-296 AC9–AC12 and narrow affected-screen AC15. Huy subsequently authorized commit/push and a pull request targeting mobile `dev` in this coding chat. Publication identity is recorded in the shared handoff. No merge, deployment or Jira edit. Parent acceptance remains pending.

## Baseline and manifest

Fetched mobile origin before branching. `origin/dev` remains `2c8f9926d4a4c1285cfbc0c935f18fe3d434fe8c`, excluding published 298. Created the requested feature branch directly from `d3859e7777ab1fcfb29e148e4d8e1ba0b79766ce`; that commit is the preserved implementation baseline. Verified ancestry; published 297 `0da46665cd67831341515e680d70ea12b9a88f4f` and 300 `6b56a4deaa5ba61cafa20a92c8c64d3fbe03677f` remain intact. No reset, merge or cherry-pick.

Changed production files:

- `lib/screens/consultation/consultation_chat_view.dart`: app-kit/Phosphor header/menu/details, beginning request card, date grouping, input listener, completed footer, bounded rating metadata, account/session action guards.
- `lib/features/consultation/consultation_chat_widgets.dart`: role-neutral green/neutral selectable bubbles, local time, accessible delivery icons, failure/retry display; compatible optional `canRetry = true` argument.
- `lib/pharmacist/screens/consult_room.dart`: one line passes existing `chat.canCompose` to shared bubble retry availability. No pharmacist workspace redesign.
- `lib/features/consultation/consultation_actions.dart`: optional current-owner/pre-end guards, exact-ID COMPLETED success validation before success copy. Existing confirmation wording/end endpoint retained; default callers remain compatible.
- `lib/features/consultation/consultation_api.dart`: two call-start failure strings remove diagnostic CONS wording shown by chat. No endpoint, payload, auth or parser change; call screens unchanged.

Tests/artifacts:

- `test/dfoi_299_test.dart`: 35 new isolated helper/widget/action/race tests.
- `test/dfoi_299_render_test.dart`: one executed render test; 18 PNGs in `docs/dfoi-299-render/`.
- `test/consultation_chat_end_test.dart`: existing menu interactions, exact completed-mine fake and composer-removal assertions updated without removing coverage.
- `test/consultation_chat_test.dart`: completed assertion now requires composer/send removal and complaint availability; account clearing preserved.
- `test/call_test.dart`: exact plain call-start failure expectations replace diagnostic-code expectation.
- This report. Shared IMPLEMENTATION-CONTRACT/STATUS and Downloads Project Memory/Workload updated outside the mobile repository.

Pre-existing unrelated `pubspec.lock` is preserved byte-for-byte, SHA256 `D3449F422D703BAC1A0A56440D63A28724F304D7C315EAC769DA0F7906E9E853`. Backend/Admin untouched. No dependencies, primary DTOs, message controller, state machine, send/queue/UUID/cursor/poll/typing behavior, attachments or call engine/screens changed.

## Presentation and route contracts

Header uses only controller-authorized current detail, never the typed destination snapshot as proof of ACTIVE. Loading, invalid/unauthorized destination and failed refresh have honest status copy. Real name/topic truncate within available space; navigation/call/menu controls remain visible at 360dp/1.3x. Initials use the real name, with no invented photo URL. Active-only voice/video/end actions disappear after actual completion. Overflow holds `Thông tin phiên` and actionable `consultation-end`; information is a scrollable sheet containing actual request, name and available server times, without diagnostic IDs.

Existing patient typed `ConsultationDestination` route is unchanged. Waiting still accepts String session IDs and hands off through the existing typed authorized chat handler; S51 completed history reaches this same screen. Existing selected 298/300 tests retain those production entry contracts. No new coverage/subscription gate is applied to existing sessions.

End uses unchanged CONS_007 Vietnamese wording without displaying its code. Dismiss/back does not POST. The view serializes end attempts, checks current controller/account after dialog and API return, and validates exact session/participant before latching server completion. Shared helper checks exact ID/COMPLETED before success copy. A local tap, malformed/ACTIVE end response or push hint cannot mark completion. The pre-end guard and response ownership guard are separate, so a concurrent authoritative completed poll does not discard a successful end's one-time S35 handoff. Existing irreversible `markCompleted`, refresh and stale-ACTIVE protection are retained.

Voice/video reuse `placeCall`, existing permission flow, workspace API and `CallScreen` navigation. Permissions are checked again against the captured current account/session before start. Late call results cannot open a replacement session/account; an already-created stale call is passed to existing endCall cleanup. Isolated tests exercise refusal and late callbacks without starting a provider engine. Existing call tests cover the screen/engine with fakes.

`consultation-rate` opens `s35` with the exact String session ID; complaint opens existing `s42` with that same ID. No complaint implementation or fake success. S35 is awaited; true/false/null all refresh metadata. Opening, skipping or backing out never permanently marks a session rated. End-triggered S35 remains once per confirmed action, without refresh/push auto-opening it again.

## Rating reads and timestamps

Default workspace reads/actions now use shared `consultationWorkspaceApi`, preserving injected `widget.api`. It shares current-account auth, client and base URL with the consultation runtime. Rating reads call existing `ConsultationApi.session(id)`: bounded `mine(COMPLETED)` then `mine(ACTIVE)`, at most the existing 50 per status. Exact ID, current patient, pharmacist and COMPLETED status must match before `rating == null` means unrated. Old sessions missing from that bounded API remain unknown; no endpoint or DTO expansion.

Metadata loads on authoritative completed entry/transition, visible route return/resume and explicit retry. It does not reload per keystroke, message or five-second poll. An in-flight read normally coalesces; explicit route/resume refresh can supersede it using request generation so an earlier result cannot overwrite newer metadata. Session replacement and controller account invalidation reject stale callbacks. Loading/unknown show explanatory copy; complaint/history remain available. Rated hides rating; confirmed unrated shows it.

Completed composer/send are entirely removed. Footer uses only server `endedAt` and `acceptedAt`: local `HH:mm` plus floor whole minutes. Missing end time or missing/reversed duration have explicit unknown copy; no device-now duration or sample value. Access explanation switches to ended wording.

Request card is a single terminal builder row at index `items.length`, before the earliest message under `reverse: true`; empty thread uses a top-aligned non-reversed list containing that same card. Topic/note are real server values. It is informational and grants no consent/access or fetches records.

Controller `items` remain in server-sequence order. Each displayed saved item compares its local calendar day with the preceding chronological item's real timestamp; a separator is placed above the first item of every contiguous displayed date run. This handles reverse indexes, pagination, reconciliation and timestamps that disagree with sequence without sorting them. Labels use calendar fields: Hôm nay, Hôm qua (calendar day minus one), otherwise dd/MM. Optional `displayNow` permits deterministic tests. Pending/failed local items without a server message omit time/date entirely; no server timestamp is fabricated. Actual message timestamps use local HH:mm.

Own saved/sending bubbles are solid green; peer bubbles neutral; failures have a red outline and plain explanation. Clock means sending. Accessible single check means server persistence only, never delivered/read. Uncertain failures say unconfirmed, not definitely lost. Retry invokes existing `controller.retry(item.id)` with exact UUID/content. Conflict 4014 and closed 4013 have no retry; `canCompose` also hides retries after completion/account invalidation. Shared pharmacist bubbles retain their reverse list/keyboard/controller behavior.

Send uses existing `canSend && input.text.trim().isNotEmpty`, also requiring valid patient destination. A text-controller listener rebuilds on typing/whitespace/clear/restored draft; onChanged still calls unchanged `setDraft`. Disabled background/foreground differ visibly. No global busy guard: another message can be queued while a send/read is held, preserving raw content and independent UUIDs.

## Acceptance evidence

| Requirement | Isolated evidence |
| --- | --- |
| AC9 | actual header/initials, overflow/info, calls/permissions/exact API ID, end dismiss/confirm/refusal/malformed response/single-flight, late account/session/menu callbacks |
| AC10 | local calendar/year/midnight boundaries, paged reverse geometry/sequence runs, selectable long Vietnamese/URL render, clock/check semantics, exact UUID/content retry, 4013/4014 and completed retry removal, pharmacist shared bubble regression |
| AC11 | empty/whitespace/typed/cleared/restored draft, disabled colors, multiline/raw send, plain invalid-input copy/raw-text retention, second send while first is held |
| AC12 | composer removal, actual/fallback end times/floored duration, rated/unrated/unknown/loading/failed/mismatched metadata, superseded reads, S35 true/false/null, exact complaint ID, end/poll race and one-time rating route |
| Narrow AC15 | source review of delivered hub/waiting/S51/S55/S35 user copy found no remaining visible UC/CONS labels; those files retained. Chat persistence prose replaced with icons, technical NUL validation displayed in plain Vietnamese, call-start failures now plain. Existing call-screen diagnostics outside this ticket remain outside redesign scope. |

Final command (all executed, zero failures/skips):

```powershell
flutter test --no-pub test/dfoi_299_test.dart test/dfoi_299_render_test.dart test/dfoi_298_test.dart test/dfoi_297_test.dart test/consultation_test.dart test/dfoi_300_test.dart test/booking_test.dart test/consultation_chat_test.dart test/consultation_chat_end_test.dart test/consultation_workspace_test.dart test/consultation_pharmacist_chat_test.dart test/consultation_queue_test.dart test/call_test.dart test/chat_push_test.dart --reporter expanded
```

**246 PASS = required 210-test baseline + 36 new tests.** Scoped Dart analysis across all five changed production files and five changed/new test files: **no issues**. Full `flutter analyze --no-pub`: **25 existing unrelated warning/info**, no errors or scoped findings. `git diff --check` PASS. `flutter devices --machine`: Windows and Edge only, no phone/emulator.

Logs: `build/dfoi-299-final-tests.log`, `build/dfoi-299-analysis-final.log`, `build/dfoi-299-full-analysis-final.log`, `build/dfoi-299-devices.json`. Earlier iteration logs include corrected harness timing/font/semantics failures and are not the final result. Tests use fake repositories/APIs or intercepted HTTP. No real Supabase/Auth/FCM/call/provider operations, fixture writes/cleanup, write-capable API checks, backend startup or scheduler/jobs.

## Render inspection

All 18 actual Flutter RepaintBoundary PNGs are **360x640 logical pixels, 1.3x text**, exported at 2x and visually inspected against supplied `DFOI-296/03-chat.png`. No final overflow/layout exceptions; footer button rectangles are also asserted within the viewport. Long messages/sheets scroll; truncation in header is intentional. The keyboard case simulates a 260dp inset; it does not establish native keyboard behavior.

- `active-empty-composer.png`, `active-menu.png`: long header, calls/menu and disabled input.
- `information-sheet.png`, `information-sheet-bottom.png`, `end-confirmation.png`: real details, close/dismiss and confirmation controls.
- `opening-and-midnight.png`, `empty-thread.png`: beginning request card, optional-note copy, access explanation and chronological date grouping.
- `whitespace-composer.png`, `typed-composer.png`, `keyboard-and-scroll.png`: disabled/enabled colors and multiline/scroll/inset behavior.
- `sending-clock.png`, `retryable-failure.png`, `conflict-no-retry.png`: pending without invented time, uncertain retry and conflict with no retry.
- `completed-unrated.png`, `completed-rated.png`, `completed-unknown.png`, `completed-loading.png`: actual 27-minute footer, read-only history and reachable rating/retry/complaint controls.
- `pharmacist-shared-bubbles.png`: own/peer/saved/sending/failure presentation with role-neutral defaults.

Render loads pre-existing prepared `build/SourceSerif4-{regular,500,600,700}.ttf` plus bundled Phosphor font; a test-only asset manifest supplies those local files to Google Fonts. No runtime font download or app asset/dependency change. Missing prepared fonts fail this test explicitly; it is never skipped.

## Manual and integration handoff

No migration needed, created, reserved or applied. No schema/function/trigger/RLS/grant/Storage/configuration changes. Such future operations remain Huy-manual; older ticket permissions do not authorize 299 live fixture writes.

Remaining manual acceptance, using approved existing accounts and separately authorized live writes where needed:

1. Deploy/integrate reviewed backend 301 separately and verify actual eligibility/rollout; this chat UI alone does not establish it.
2. On real Android/iOS, open via accepted waiting, S51 completed history, foreground/background/cold notification entry; verify account/role authorization, native back, font scaling, accessibility and keyboard/scroll.
3. Exercise actual two-sided text/history/typing/push reconciliation and network recovery; check actual local time/date boundaries and unchanged UUID retries without assuming timeout means lost persistence.
4. With authorized actual end/rating/complaint/call actions, verify confirmed completion, once-only S35, all return paths and rated metadata, complaint origin/exact session, voice/video permissions/provider lifecycle and account switching during callbacks.
5. Verify missing/older bounded rating lookup remains unknown with retry; no claim of exhaustive history/rating discovery.

Authorized publication target is mobile `feature/dfoi-299-consultation-chat-ux -> dev` only. Retain 298/297/300 ancestry; do not duplicate cherry-picks or normalize the unrelated lock. The PR includes the published 300/297/298 prerequisites because current mobile dev excludes them. Sequence 301 -> 300 -> 297 -> 298 -> 299 implementation is locally covered; full DFOI-296 device/deployed/parent acceptance remains outstanding.
