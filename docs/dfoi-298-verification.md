# DFOI-298 — Waiting screen states

19 October 2026. Trần Minh Huy; DFOI-296 AC7–AC8. Local implementation and isolated
verification complete on `feature/dfoi-298-consultation-waiting`. Huy subsequently
authorized commit/push in this coding chat. Publication targets the matching mobile
feature branch; later integration target is dev. Exact published commit is recorded
in the shared handoff. No PR, shared-branch merge, deployment or Jira edit. Parent
acceptance remains separate.

## Baseline and file manifest

Fetched origin. `origin/dev` = `2c8f9926d4a4c1285cfbc0c935f18fe3d434fe8c` still
excludes 297. Created this branch directly from published 297
`0da46665cd67831341515e680d70ea12b9a88f4f`; verified it contains published 300
`6b56a4deaa5ba61cafa20a92c8c64d3fbe03677f`. No cherry-picks or resets.

- `lib/screens/consultation/consultation_views.dart`: production waiting rings,
  ticking countdown, visibility/account handling, confirmation and authority races,
  distinct terminal outcomes, original-pharmacist booking, typed chat and recovery.
- `lib/screens/consultation/consultation_recovery.dart`: account-bound shared owner,
  retained drafts, fresh eligibility and current-directory selection; reuses the
  existing 297 request sheet. No duplicate hub/TabShell or second request form.
- `lib/screens/consultation/consultation_hub.dart`: six-line compatible bridge,
  creates a borrowed recovery owner for its existing directory controller and
  forwards that owner, eligibility and elapsed-time seam to waiting.
- `lib/features/consultation/consultation_controller.dart`: successful detail/cancel
  read anchors; exact detail ID/patient validation; permanent invalidation after an
  account-stream change; coalesced read completion and `reconcile()` for actions.
- `test/dfoi_298_test.dart`: 41 isolated clock/controller/widget/navigation/render
  checks. Fake repositories/eligibility, deterministic elapsed time and held reads.
- `test/consultation_test.dart`: existing waiting test now checks `15:00`, scrolls
  to cancel and explicitly confirms before expecting cancellation. Original
  assertions/coverage preserved.
- This report and 13 `docs/dfoi-298-render/*.png` files.

Shared IMPLEMENTATION-CONTRACT/STATUS and Downloads Project Memory/Workload updated.
Backend/Admin unchanged; pre-existing backend Python cache left alone. No dependency
changes. Unrelated modified `pubspec.lock` remains byte-for-byte unchanged: SHA256
`D3449F422D703BAC1A0A56440D63A28724F304D7C315EAC769DA0F7906E9E853`.

## Clock, reads and visibility

`ConsultationController.serverTimeFor(String id)` now also anchors successful,
exact-ID/current-patient detail reads and authoritative cancellation responses at
receipt: `serverNow + (elapsedNow - receiptElapsed)`. Existing per-page directory
session anchors remain intact. `elapsedNow: Duration Function()?` falls back to a
Stopwatch. Waiting forwards its optional seam to the detail controller.

Remaining seconds are `ceil(max(0, expiresAt - anchoredNow) / 1000ms)`. No device
wall clock, hardcoded replacement deadline or 900-second clamp. A local one-second
UI ticker displays the value; it does not call the API on each tick. At zero,
waiting shows `00:00` / `Đang cập nhật trạng thái…` and requests at most one extra
reconciliation while that deadline remains at zero. Positive valid reanchors rearm
that trigger. Zero never assigns EXPIRED or another status. Existing five-second
PENDING fallback, push and reconnect behavior remains the authority.

Hidden routes (including confirmation/selection/sheets), background and disposal
cancel the UI ticker and disable controller polling. Monotonic elapsed time still
accounts for time away. Reveal/resume reads again; failed reads retain last-known
content with error/retry and an explicit stale-information notice. New-action
eligibility is never polled every second. Back alone does not cancel.

Additive controller contracts: `validAccount`, `lastReadSucceeded`, `reading`.
`reconcile() -> Future<void>` requests a read and waits for any coalesced reveal
read to finish before a dependent action. Existing refresh/poll/send payloads and
server transitions are unchanged. Account-stream invalidation is permanent for that
controller, so a later same-ID login cannot revive its old workflow.

## Cancel and chat

`Hủy yêu cầu` uses an app-kit-styled dialog following confirmEndConsultation's
confirm/dismiss pattern. Only explicit confirmation can reach the existing pending
cancel endpoint. The view serializes dialog, reconciliation and cancellation;
refreshes authority after confirmation; then rechecks mounted/account generation,
valid controller, exact session/patient and PENDING before calling `cancel()`.
Failed confirmation reads do not write. Dismiss/system back do not write. Account
changes remove/invalidate the dialog and callbacks; disposal invalidates callbacks.
No end-session endpoint is called.

Cancel responses and subsequent detail reads supply actual state. Acceptance,
expiry/rejection, refusal and timeout do not manufacture CANCELLED. Existing busy
and submitting guards remain in force. A late response for another account/session
cannot become the displayed authority.

Visible ACTIVE detail auto-opens only after a valid completed read. A frame-level
scheduler coalesces multiple reads and takes the latest authorized detail. An
in-flight guard and successful-session marker prevent duplicate opens; one failed
or false handler attempt leaves the explicit `Mở cuộc tư vấn` retry available.
Explicit chat actions reconcile detail first; failed reads cannot use stale ACTIVE
authority. COMPLETED detail opens only on explicit action with its actual status.
Existing typed patient destination handler/route dedup remains in use. When no
handler is registered, fallback is the typed production chat route, never S33.

## Exact recovery, controller and draft contract for 299

Existing `consultationRequestRoute` remains `patient.consultationRequest`, taking
an unchanged **String session ID** in the production route registry/push path.
`consultationChatRoute` remains the typed `ConsultationDestination` route.
`s55` remains `BookingPharmacist(id, name)`; `s51` and S35/rating routes unchanged.

Backward-compatible constructor:

```dart
ConsultationRequestView({
  Key? key,
  required String sessionId,
  ConsultationRepository? repository,
  Stream<ConsultationPush>? pushes,
  Future<bool> Function(ConsultationDestination)? onChat,
  Duration Function()? elapsedNow,                    // additive
  ConsultationEligibilityReader? eligibility,         // additive
  ConsultationRecoveryOwner? recoveryOwner,           // additive
})
```

`ConsultationRecoveryOwner(ConsultationController controller,
{bool ownsController = false})` binds the existing directory controller and its
account. It stores raw `ConsultationRequestDraft`s by **source session ID**;
`seed(session)` uses `.fromSession(session)` only once, `edit(id,draft)` preserves
later raw topic/note including whitespace. Refreshes and pharmacist changes never
replace edits. Invalid accounts clear drafts and cannot retrieve/edit them.

The hub constructs one borrowed owner whenever it creates its current-account
controller. Every waiting entry from that hub forwards the same owner. Recovery
never replaces the controller or resets `uncertainCreate` to reopen a sheet.

Cold/direct String-ID entry creates one owned directory controller and owner
within waiting, using the same repository/runtime account/push/reconnect sources.
It is initialized through read-only directory/session refresh when selecting
recovery. Waiting, the selection page and subsequent waiting routes retain/release
that owner; an owned controller is disposed only when its last workflow route
releases it. Borrowed hub controllers are disposed only by their hub. This is an
in-memory workflow lifetime, not a persisted offline draft/idempotency store.

`ConsultationRecoverySelection({required owner, required source, required
eligibility})` is a narrow pushed selection page, returning
`Future<ConsultationDetail?>` through the navigator. It offers other pharmacists
from the current directory, labels off-duty rows and enables selection only for
current on-duty candidates. It re-reads directory/duty before a sheet opens.
Fresh shared eligibility reads occur on entry/retry, sheet authorization and
original-pharmacist booking: OWN/FAMILY allowed; explicit false -> s39;
unknown/404/503 -> unavailable/retry. Viewing pending/active/completed is ungated.

It calls the unchanged helper:
`showConsultationRequestSheet(context, controller:, pharmacist:, authorize:,
draft:, onDraftChanged:) -> Future<ConsultationDetail?>`.
The existing controller owns payload validation, trimming/null semantics, backend
4002/4004 refusals, single flight and uncertain-create guard. Opening, rebuilding,
dismissing, choosing or refreshing never submits; only the sheet's explicit submit
does. A timed-out create disables further creates across dismissed/reopened
selection routes, retains edits and offers read-only reconciliation/current
pending/active requests. There is no automatic resend, reassignment or implicit
uncertainty acknowledgement. The hub's existing deliberate acknowledgement remains
available when returning to that hub.

Actual success returns the server's NEW session detail; recovery rejects the old
source ID as a new-create result. After selection pops, waiting pushes the exact
returned ID and passes the **same owner** forward. The old outcome remains a valid
back origin; no duplicate TabShell is created. Explicitly opening a reconciled
existing request during uncertainty uses its freshly authorized actual ID instead.
Booking always targets the original session's pharmacist ID/name and never creates
or reassigns a consultation.

299 should preserve these route/owner contracts, the latest authorized ACTIVE
handoff and completed-read-only behavior. Keep 300's rating return/refresh contract.
Do not infer a transition or rating from a push hint or this countdown.

## Verification performed

Final selected suite: **210 passed, zero failures/skips**: the full 169-test
297/300/consultation/booking/patient+pharmacist chat/end/workspace/queue/call/push
baseline plus 41 new 298 checks. Includes countdown/reanchor/zero, hidden/background
reads, cancellation dismiss/single-flight/server races/failure/disposal/account,
all outcomes/original booking, cold and hub owner reuse, raw edits/current duty,
OWN/FAMILY/false/unknown retries, uncertainty across routes, exact NEW ID, actual
production String-ID builder, late reads, push dedup and false/failed chat retry.

```powershell
flutter test --no-pub test/dfoi_298_test.dart test/dfoi_297_test.dart test/consultation_test.dart test/dfoi_300_test.dart test/booking_test.dart test/consultation_chat_test.dart test/consultation_chat_end_test.dart test/consultation_workspace_test.dart test/consultation_pharmacist_chat_test.dart test/consultation_queue_test.dart test/call_test.dart test/chat_push_test.dart --reporter expanded
dart analyze lib/features/consultation/consultation_controller.dart lib/screens/consultation/consultation_views.dart lib/screens/consultation/consultation_recovery.dart lib/screens/consultation/consultation_hub.dart test/dfoi_298_test.dart test/consultation_test.dart
flutter analyze --no-pub
git diff --check
```

Scoped Dart analysis: **no issues**. Full Flutter analysis: same **25 existing
warning/info**, outside scoped files; no errors. Whitespace PASS. Logs in build:
`dfoi-298-final.log`, `dfoi-298-dart-analysis-final.log`,
`dfoi-298-full-analysis.log`, `dfoi-298-devices.json`. Earlier iteration logs retain
corrected code/harness failures; the interrupted Flutter scoped-wrapper log is not
the clean analyzer result. Tests use fakes/intercepted HTTP; no real Auth,
Supabase/FCM/provider/API writes, fixture cleanup, server or scheduler was started.

## Render inspection

Thirteen actual Flutter RepaintBoundary PNGs at **360x640 logical pixels, 1.3x
text**, exported 2x, compared with supplied `02-waiting.png` and S32's ring styling.
Long Vietnamese name/topic/note wrap and scroll. Actions remain reachable; no
layout/overflow exceptions. Fonts are the already-prepared build SourceSerif4
regular/500/600/700 files and bundled Phosphor; no font/dependency download here.
The render test fails if those prepared fonts are missing; it does not silently
skip. It includes explicit assertions that the zero render really shows 00:00 and
updating. The harness uses the app's serif/green theme for all dialog/button text.

- [Pending](dfoi-298-render/pending-360x640-1.3.png), [pending context/actions](dfoi-298-render/pending-actions-360x640-1.3.png)
- [Zero/updating](dfoi-298-render/zero-updating-360x640-1.3.png), [cancel confirmation](dfoi-298-render/cancel-dialog-360x640-1.3.png)
- [Rejected](dfoi-298-render/rejected-360x640-1.3.png), [rejected actions](dfoi-298-render/rejected-actions-360x640-1.3.png)
- [Expired](dfoi-298-render/expired-360x640-1.3.png), [expired actions](dfoi-298-render/expired-actions-360x640-1.3.png)
- [Cancelled](dfoi-298-render/cancelled-360x640-1.3.png), [cancelled actions](dfoi-298-render/cancelled-actions-360x640-1.3.png)
- [Recovery selection](dfoi-298-render/recovery-360x640-1.3.png), [prefilled editable sheet](dfoi-298-render/recovery-sheet-360x640-1.3.png), [server refusal/error](dfoi-298-render/recovery-error-360x640-1.3.png)

## Manual/device limits and migration status

No migration needed, created, reserved or applied. No schema/function/trigger/RLS/
grant/Storage/configuration changes. Any future such change remains Huy-manual,
with latest migration/reservation recheck before assigning its next prefix.
No 299 redesign, 300 destination rewrite, backend/Admin or payload/state-machine
change. Huy authorized feature-branch commit/push after implementation verification; no
PR, merge, deployment or Jira change was requested.

Device inventory contains Windows/Edge only. Pending: native Android keyboard,
back/accessibility/text scaling, persistent-tab integration, real account changes,
foreground/background/cold push delivery/routing and deployed network/clock behavior.
Screenshots and fake push tests do not establish physical delivery or rollout.
Backend 301 deployed eligibility availability/latency remains unverified here.

After authorized rollout, manually inspect waiting/resume with approved existing
accounts; test OWN/FAMILY/explicit-false/unavailable recovery and original booking.
With separately authorized mutation testing, check pending cancel versus acceptance,
expiry and refusal, retained edits/current duty, timeout reconciliation without
duplicate POST, new-ID routing and device notifications. Old dummy-account
permissions do not authorize new 298 live writes or write-capable startup/jobs.
Sequence stays **301 -> 300 -> 297 -> 298 -> 299**, then parent296 acceptance.
