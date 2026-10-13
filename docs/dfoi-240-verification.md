# DFOI-240 — patient consultation TEXT chat verification

> 12 October 2026 follow-up: DFOI-238 queue/pending/accept/reject and pharmacist inbox registration are now locally implemented on codex/dfoi-238-pharmacist-queue. Shared240 foundation reused. 108 isolated checks and3 live queue phases PASS, exact cleanup0. [Current238 evidence and teammate241 route handoff](dfoi-238-verification.md) supersedes below statements that pending methods/inbox are absent. Workspace241, physical delivery/cold launch and deployed latency remain PENDING; DFOI-238 publication authorized by Huy with final hash recorded in shared ledgers; no parent-Done claim.

12 October 2026 · Trần Minh Huy · mobile branch `codex/dfoi-240-patient-chat`.
Publication explicitly authorized by Huy after review; final published commit is recorded in
shared IMPLEMENTATION-CONTRACT.md and IMPLEMENTATION-STATUS.md. No merge, deploy or remote Jira change.
Backend source unchanged on `codex/dfoi-239-consultation-chat`.

## Prerequisites and scope

Verified HEAD ancestry (exit 0): mobile `25796a4b72407a44a959564e48c28f1ce620913b`
and backend `d686fe2d90fe2a3212484a02504e2de1bd568423`.
063/064/066 remain APPLIED predecessor evidence; none edited or rerun. No new SQL,
Storage, schema/function/trigger/RLS/grant/configuration change. Unrelated pubspec.lock
preserved byte for byte: SHA256 `B22D4C5821C45F83F010432D47901399FD62193BDA4F9531BA933EF8A3EA0875`.
Huy scope remains DFOI-47/48/27. Pharmacist workspace241, end/rating244, media, notes,
EMR, complaints, production eligibility51 and scheduling234 remain teammate scope.

## Changed files and actual contracts

- `lib/features/consultation/consultation_models.dart`: explicit message/page/send DTOs;
  sequence/nextAfter/highWater are canonical decimal strings, including values above JS safe integer.
  Reuses Session/Detail/serverNow and sanitized chat failure codes4012/4013/4014.
- `lib/features/consultation/consultation_repository.dart`: HttpConsultationRepository also
  implements ConsultationChatRepository; same client/base URL/live JWT/account fencing/envelope.
  GET `/{session}/messages?after=0&limit=50`, POST same path `{id,content,messageType:TEXT}`.
  No consultation table/RPC access from mobile, extra auth stack or automatic HTTP POST retry.
- `lib/features/consultation/consultation_chat_controller.dart`: reusable role-neutral TEXT store.
  Generate a secure UUIDv4 once per new send. Preserve exact UUID/content/sender/session on retry;
  sending/saved/failed states and GET reconciliation after uncertain send responses. No content trim;
  nonblank/no NUL/<=4000 Unicode codepoints. UUID conflict is not replayable and cannot overwrite text.
  New composition requires authoritative ACTIVE; COMPLETED remains readable/read-only. An existing
  failed UUID can ask the server to reconcile an exact saved replay after completion.
  Only GET nextAfter advances the per-store account/session cursor; POST, highWater and push never do.
  Traverse while hasMore, reject nonadvancing cursors, merge/dedupe UUIDs and sort by bigint sequence.
  Serialized/coalesced GET/send work; open/resume/reconnect/matching-role MESSAGE/STATE refresh;
  visible foreground5second fallback. Hidden/background cancels timer and push/reconnect subscriptions.
  Account changes permanently invalidate the old store, clear drafts/messages/retries/cursor and fence
  late responses, including switching away and back. Dispose/session replacement clears old state.
- `lib/features/consultation/consultation_chat_widgets.dart`: role-neutral TEXT message bubble.
- `lib/features/consultation/consultation_chat_navigation.dart`: shared dispatch + route tracker;
  current patient account/user-mode readiness checks, same authorized session and named route,
  return immediately after dispatch; reuse/reveal existing session route instead of duplicating it.
- `lib/screens/consultation/consultation_chat_view.dart`: production patient chat; history/loading/
  empty/error/retry UI, exact-text composer, read-only completion, lifecycle/RouteAware visibility.
- `lib/screens/consultation/consultation_views.dart`: removes pending chat screen; a registered
  handler refusal cannot fall through to navigation and bypass readiness. Request UI otherwise retained.
- `lib/prototype/app.dart`: real `patient.consultationChat` builder and patient/chat registry handler,
  retryPending after registration, observer registration and handler cleanup on app disposal.
  Acceptance and notification taps use the same dispatcher. Wrong/missing destination cannot send.
- `lib/features/consultation/consultation_runtime.dart`: registry comment updated; existing events,
  accounts, reconnect and notification/bootstrap infrastructure reused without duplicate FCM listeners.
- `test/consultation_chat_test.dart`:20 isolated repository/controller/widget/navigation tests.
- `test/consultation_chat_live_test.dart`: explicit environment-gated live mobile repository/store test;
  skipped by default. Never starts a configured backend or creates fixtures on an ordinary test run.
- `README.md`, this report and predecessor236 runbook updated. Shared contract/status/Huy scope,
  project memory and workload updated outside Git.

## Isolated verification — PASS

```powershell
flutter test --no-pub test/consultation_chat_test.dart test/consultation_test.dart test/widget_test.dart test/family_invite_push_test.dart test/medication_alarm_test.dart test/sign_out_test.dart test/mode_switch_test.dart test/pharmacist_entry_test.dart
flutter analyze --no-pub lib/features/consultation lib/screens/consultation lib/prototype/app.dart test/consultation_chat_test.dart test/consultation_chat_live_test.dart
git diff --check
```

Final run: **89 tests PASS** (20 new240 +69 predecessor/regression), analyzer no issues.
Includes exact retry/ambiguous GET reconciliation, Unicode/whitespace validation, cursor precision,
full pagination and intervening incoming messages, overlap/coalescing, double-send prevention,
completion/foreign denial, account switching and disposal, pharmacist-neutral store, foreground
polling, covered-route/background/reveal/resume, session replacement, acceptance and notification
navigation, readiness rejection and existing-session route reuse. Existing smoke test catches/logs
an uninitialized AI Supabase assertion; it performs no hosted call. AI implementation unchanged.
Synthetic390x844 chat layout rendered/inspected with readable local font, no overflow; this is
widget layout evidence, not a physical-device screenshot. Temporary preview test removed.

## Authorized live mobile/API/database verification — PASS

Under Huy's ticket5 testing permission, confirmed intended drfamilyoi-db project and reviewed
Auth/profile/approval/token trigger bodies before fixture writes. No fixture device token or
Storage upload. Local real Spring process on18082 used published backend classes, explicit dev
eligibility, FCM disabled and unrelated scheduled report cleanup suppressed only in test launcher.
No persisted configuration change or global expiry sweep.

Final run created3 disposable Auth accounts (patient, approved pharmacist, outsider), logged in
with real JWTs, created/accepted1 synthetic session and made the fixture pharmacist Off Duty.
Seeded52 synthetic messages through the existing restricted chat RPC, then ran the ACTUAL mobile
HTTP repository/controller via Flutter tests against local Spring plus hosted Auth/database:

1. ACTIVE phase PASS:50+2 history paging; cursor52 and52 unique IDs; exact Unicode/whitespace
   send with deliberately discarded successful POST response; GET reconciliation shows1 saved
   UUID, total53/cursor53. Exact POST replay returns duplicate=true; repeated GET stays53.
   Outsider history and store return403/4012 with no records/composer; pharmacist history reads
   the same saved message while Off Duty. No pharmacist workspace implemented.
2. Trusted synthetic SQL changed ONLY that fixture session to COMPLETED (not244 API integration).
   COMPLETED phase PASS:50+3 readable history; composer disabled; exact replay returns saved
   UUID/current COMPLETED; new UUID/content returns409/4013. Cardinality remains53 messages,
   53 message events and counter53 after both replays, proving no duplicate insertion.
3.18 fixture/Auth/API setup+revoke/delete HTTP checks PASS, separately from the2 Flutter live phases
   and scoped SQL assertions. Local timings are not deployed or physical delivery latency.

An earlier run passed ACTIVE but its completed test incorrectly retained the deliberate
response-drop wrapper. Test-only correction disabled that wrapper for completion; fully cleaned
before final rerun. Both runs' exact fixtures were removed, all test sessions globally revoked
before Auth deletion, and the owned backend stopped. Final hosted count verification: test Auth,
users, pharmacist profiles/applications/credentials/payouts/login sessions all0. Original6 sessions
preserved; messages/request events/message events/counters all0. Port18082 no longer listening.
Ignored backend `target/dfoi240-live-evidence.json` and `dfoi240-live-attempt1.json` retain sanitized
local results/fixture IDs only; no passwords, JWTs or provider keys. These files are not published.

The opt-in live test expects disposable session/JWT inputs from a short-lived child environment:
`DFOI240_LIVE=AUTHORIZED_SYNTHETIC_FIXTURES`, `DFOI240_SESSION`, `DFOI240_PATIENT`,
`DFOI240_PATIENT_JWT`, `DFOI240_PHARMACIST`, `DFOI240_PHARMACIST_JWT`, `DFOI240_OUTSIDER`,
`DFOI240_OUTSIDER_JWT`. ACTIVE expects52 seeded messages; completed phase additionally needs
`DFOI240_PHASE=completed` and `DFOI240_REPLAY` for the same patient send UUID. It targets local18082.
Reviewed local harness remains ignored in backend target; future fixture execution requires
applicable authorization, trigger review, exact cleanup and zero-count verification.

## Ticket 6 — DFOI-238 reuse and accepted-session handoff

Start from the published240 mobile commit recorded in IMPLEMENTATION-CONTRACT.md and
IMPLEMENTATION-STATUS.md, including236 mobile25796a4 and239 backendd686fe2. Check actual
ancestry/worktree and preserve unrelated pubspec.lock. Same mobile app; pharmacist production
screens under `lib/pharmacist/screens`. Implement only targeted TEXT inbox/accept/reject238;
pharmacist workspace/chat241 belongs to teammates. No migration needed for these published APIs;
063/064/066 are APPLIED and must not be rerun.

### Shared authenticated API and DTO foundation

Reuse `ConsultationIdentity`, `HttpConsultationRepository` and global `consultationRepository`
in `lib/features/consultation`: injected client/baseUrl, live Supabase JWT for EVERY call,
account-fenced responses, ApiResponse envelope, UUID validation and sanitized failures. No second
auth stack, hardcoded bearer or direct consultation-table/RPC calls. Reuse existing
`ConsultationSession`, `ConsultationDetail`, `ConsultationStatus` and serverNow. Chat interfaces,
message DTOs, role-neutral store/widgets are ready for teammate241;238 does not build chat UI.

**Mobile pending/accept/reject methods are NOT implemented by240.** Extend the shared transport
and interface in238, with explicit PendingRequest/PendingCursor DTOs for published237:

- GET `/api/v1/consultations/pending?limit=20`, next page BOTH `afterCreatedAt` AND `afterId`.
  Data `{items,nextCursor,serverNow}`; nextCursor null or `{createdAt,id}`. Preserve the server's
  timestamp precision and ascending(createdAt,id) order. This is NOT236 UUID-only nextAfterId
  paging and NOT239 decimal-string message paging. Restart page one on invalidations.
- PendingRequest `{id,patientId,patientName,topic,requestNote,createdAt,expiresAt,waitingSeconds}`;
  own assigned, unexpired PENDING requests only. No broadcast pool,18second offer or session cap.
- POST `/api/v1/consultations/{id}/accept` or `/reject`, no body;200 existing
  `{session,serverNow}`. Accept returns ACTIVE/acceptedAt; reject REJECTED/endedAt/endedBy.
  Recheck/refetch server state after conflicts; no client-only expiry or fabricated action success.
- Handle400/4001 validation,403/4009 approved non-suspended pharmacist required,
  409/4010 missing/foreign/expired/already-handled request,409/4011 On Duty required for a
  still-PENDING acceptance,502/4008 sanitized persistence failure,401 authentication.
  Add appropriate Vietnamese failure text;240 does not yet add237-specific4009/4010/4011 labels.
  **On Duty acceptance is resolved and enforced by237.** Off-Duty inbox/reject allowed;
  ACTIVE chat has no duty gate. Ignore older238 prompt text saying this policy is unresolved.

### Notification, account and lifecycle reuse

Reuse `consultationRouter.events` and `.accounts`, `consultationReconnections` and existing
Auth/mode readiness in `mode_switch.dart`. Clear queue/action/in-flight state on logout/account
switch; reject late responses and identity changes, including switching away and back. Read live
JWT per operation; ordinary same-account token refresh is not a new queue identity.

Existing bootstrap in main/push_notification_service/medication_tasks already covers FCM
foreground invalidation, local foreground taps, background taps, getInitialMessage and local
cold launch. Do NOT add duplicate FCM listeners or replace medication/family behavior. REQUEST,
STATE and MESSAGE have separate event identities. Filter matching pharmacist role/session/type;
notification data/status/route are hints. Router refetches current authorized detail and checks
persisted participant before dispatch. Cold-start taps wait for resolved auth/mode readiness;
account changes clear bound pending taps. A tap is separate from foreground event deduplication.

Reuse the236/240 RouteAware + WidgetsBindingObserver visibility pattern and serialized/coalesced
refresh approach: open/resume/reconnect/relevant push,5second visible foreground fallback,
stop polling and relevant listeners while hidden/background/disposed, dispose/reset on account
or session changes. The root `consultationRouteObserver` is already attached to the patient
navigator; pharmacist nested navigator needs its OWN observer instance of the same pattern,
rather than attaching the same NavigatorObserver to two navigators. Global reconnect stream
is already started by configured main; importing views/tests must not start live services.

### Exact accepted-session navigation contract and teammate boundary

- Shared typed destination is
  `ConsultationDestination(ConsultationRole.pharmacist, ConsultationDestinationKind.chat, detail)`.
  `detail` is the successful accept result or freshly fetched authorized detail; carry the SAME
  session UUID and recheck current account against session.pharmacistId/current pharmacist mode.
-238 registers the production pharmacist inbox handler in
  `consultationDestinationHandlers[(ConsultationRole.pharmacist, ConsultationDestinationKind.requests)]`
  using its nested navigator. Return true immediately after actual dispatch, not after route pop;
  return false when auth/mode/navigation or production destination is unavailable. Call
  `consultationRouter.retryPending()` after registration/readiness.
- Teammate241 registers `(ConsultationRole.pharmacist, ConsultationDestinationKind.chat)` for
  semantic route `pharmacist.consultationChat`/its typed production workspace.238 acceptance and
  notification navigation must use that SAME registry/session contract and avoid duplicate routes.
  Do not send pharmacists to `patient.consultationChat`, patient dispatch helper, P19/S33 mocks,
  or implement the workspace/chat simply to consume the seam. While241 is unavailable, retain the
  accepted session as authoritative, show an honest integration-pending state and leave chat
  dispatch false/pending; do not claim workspace navigation or parent27 complete.
- Current patient counterpart is implemented: `patient.consultationChat` accepts a typed patient/chat
  destination, registered by app setup. Acceptance and notification taps share
  `dispatchPatientConsultationChat`, which checks patient account/user-mode readiness, returns
  immediately and reveals an existing same-session route. That function is PATIENT-ONLY;
  reuse its contract/pattern, not its navigator or role gate, for the pharmacist seam.
- Later241 can reuse `ConsultationChatRepository`, `ConsultationChatController(role: pharmacist)`
  and `ConsultationMessageBubble(own: sender == current account)` without changing API semantics.
  Preserve exact UUID/content retries, GET-nextAfter-only decimal cursors, message UUID dedupe,
  completed readable history and no duty gate for ACTIVE sends.241 remains outside238 scope.

Keep physical-device delivery/foreground/background/cold launch, actual238/241 two-sided
integration and deployed latency PENDING until verified. Actual244 ending/races, production51,
external234 and deferred239 concurrency also remain separate gates. Prior89 isolated tests and
240 live fixture tests do not establish full parent47/48/27 acceptance. No automatic merge,
deployment or Jira change; future scoped tests follow Huy's ticket6 authorization and exact cleanup.

## Remaining device/deployment/teammate gates — PENDING

No migration/Storage/API schema step is required for240; do NOT rerun063/064/066.
For physical-device checks, use configured predecessor backend and disposable accounts:

1. Open patient request, accept through237/238. Expected: actual authorized chat route for the SAME
   UUID; history opens, TEXT persists after reopen. Live create/accept fixture evidence exists;
   full configured directory/request/cancel phone flow remains pending236 evidence.
2. Teammate241 sends from its production pharmacist chat. Expected patient foreground immediate
   MESSAGE refetch; if push missing/token absent,5second visible fallback. Measure actual send-to-view
   time on deployed backend; do not infer Jira<=5s/SRS<1s compliance from a timer.
3. Check foreground local tap, background FCM tap, terminated getInitialMessage and local cold launch
   after auth/mode readiness; same session, no duplicate chat, no medication fallback. Preserve
   family invites/medication reminders. Duplicate/stale STATE/MESSAGE events refetch current state.
4. Cover chat, switch app/background, disconnect/reconnect and resume. Expected timers/listeners stop
   while hidden; authoritative fetch on reveal/resume/reconnect. Logout/account switch must clear
   visible text/drafts/retries and reject foreign/stale taps. Test permission denial/token absence.
5. Teammate244 completes the actual session. Expected readable full history and disabled composer;
   no end/rating/EMR/reactivation feature from240. Actual send/end integration/races remain pending.
6. Clean/revoke only the exact device fixtures and verify zero remaining test records.

No physical Android device/token available in this run; dummy accounts do not prove phone delivery.
Pharmacist238/teammate241, actual244 integration, production51 eligibility, external234 schedule,
deferred239 concurrency and deployed configuration/latency remain PENDING. Parent47/48/27 and Jira
are not claimed Done. Approved FCM+5second fetching remains a documented CR-04 deviation.

References checked: [Flutter RouteAware](https://api.flutter.dev/flutter/widgets/RouteAware-class.html),
[Supabase auth events](https://supabase.com/docs/reference/dart/auth-onauthstatechange),
[Supabase changelog](https://supabase.com/changelog). No new Supabase library/schema feature introduced.
