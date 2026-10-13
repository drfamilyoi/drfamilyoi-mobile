# DFOI-236 — patient directory and instant TEXT request

## Current DFOI-240 integration update — 12 October 2026

The pending patient chat seam described below has now been replaced by production TEXT chat
on `codex/dfoi-240-patient-chat` (published commit recorded in the shared ledger). Acceptance/notification dispatch share the
same authorized route;20 chat tests plus69 regressions PASS, and actual mobile repository/store
ACTIVE/COMPLETED local Spring+hosted Supabase tests PASS with exact cleanup verified0.
No migration rerun. [DFOI-240 manifest and evidence](dfoi-240-verification.md) supersedes only
this runbook's pending patient-chat implementation statements. Physical delivery/cold launch,
full directory/request/cancel phone checks, teammate workspace and deployed latency stay PENDING.

12 October 2026, Trần Minh Huy. Mobile branch `codex/dfoi-236-patient-consultation`.
Code ready for publication on this branch; shared IMPLEMENTATION-CONTRACT.md and
IMPLEMENTATION-STATUS.md record the final published commit. Live/device integration PENDING.
Publication explicitly authorized by Huy; no merge, deployment, Jira mutation,
configured app/backend startup or Supabase execution by this task.

## Prerequisites verified locally

- Backend HEAD includes `d686fe2d90fe2a3212484a02504e2de1bd568423` (ancestry check exit 0).
  Backend remains on `codex/dfoi-239-consultation-chat`, untouched.
- Mobile HEAD includes `a6d251061f7a27eb37890ad21f33ad79667e7ceb` (exit 0).
- 063/064/066 are APPLIED predecessor evidence; no new SQL/migration/storage operation
  is needed for this ticket. Do not rerun these migrations. Teammate 065 untouched.
- Pre-existing `pubspec.lock` preserved byte for byte, SHA256
  `B22D4C5821C45F83F010432D47901399FD62193BDA4F9531BA933EF8A3EA0875`.

## Implementation and file manifest

- `lib/features/consultation/consultation_models.dart`: explicit camelCase API DTOs,
  six states, server time and sanitized Vietnamese failures.
- `lib/features/consultation/consultation_repository.dart`: injected HTTP client and
  live account/token provider; published directory/list/detail/create/cancel endpoints,
  keyset pagination, UUID path validation, account fencing, no automatic POST retry.
- `lib/features/consultation/consultation_controller.dart`: selection/Unicode validation,
  full pending/active restoration without a session cap, request transitions/cancel,
  serialized refresh, visible foreground 5-second fallback, reconnect and account clearing.
- `lib/features/consultation/consultation_routing.dart`: typed role/session destinations,
  separate STATE/REQUEST/MESSAGE identities, bounded refresh dedupe and tap queue,
  auth/mode readiness, authorized detail refetch and participant checks before navigation.
- `lib/features/consultation/consultation_runtime.dart`: live Supabase Auth token adapter,
  shared route observer, reconnect stream and teammate handler registry.
- `lib/screens/consultation/consultation_views.dart`: production S31, request form,
  waiting/cancel/status screens and honest pending-chat handoff screen. Existing design tokens
  retained. Off-Duty rows grey/disabled; no sample directory, package expiry or fake chat.
- `lib/prototype/app.dart`: consultation tab and named typed destinations, lifecycle/route wiring;
  old S33 mock chat blocked as a production route.
- `lib/prototype/screens/screens_pharmacist.dart`: S31 forwards to the production view;
  unrelated prototype screens retained.
- `lib/features/auth/push_notification_service.dart`: consultation channels, foreground
  invalidation/local payload, background tap and cold FCM initial-message routing.
- `lib/features/rx/medication_tasks.dart`, `lib/main.dart`: local tap/cold-launch consultation
  payload handling before medication alarm fallback; configured reconnect startup.
- `lib/mode_switch.dart`: account reset and home/pharmacist readiness; auth stream error handling.
- `test/consultation_test.dart`: 23 injected fake/MockClient tests.
- `test/widget_test.dart`: route smoke coverage retained; obsolete S31 scheduling assertion removed.
- `README.md`, this runbook; shared contract/status/project memory/workload updated outside Git.

## Isolated verification

Run from the mobile repository, without env.json defines or main/app startup:

```powershell
flutter test --no-pub test/consultation_test.dart test/widget_test.dart test/family_invite_push_test.dart test/medication_alarm_test.dart test/sign_out_test.dart test/mode_switch_test.dart test/pharmacist_entry_test.dart
flutter analyze --no-pub lib/features/consultation lib/screens/consultation lib/main.dart lib/mode_switch.dart lib/prototype/app.dart lib/prototype/screens/screens_pharmacist.dart lib/features/auth/push_notification_service.dart lib/features/rx/medication_tasks.dart test/consultation_test.dart test/widget_test.dart
git diff --check
```

Result: **69 tests PASS**, including 23 consultation tests; analyzer **no issues**.
Final account-safe chat-dispatch and pharmacist-approval readiness refinements were checked
with23 consultation tests and25 sign-out/mode/pharmacist-entry tests again: all PASS.
Tests use fake repositories/intercepted HTTP, not real Auth/Supabase/FCM. Existing route
smoke logs an AI uninitialized-Supabase assertion that its controller catches; no hosted call.
Coverage includes live token rotation, account switch in-flight, duty and text validation,
coverage/outage/stale-duty errors, cancellation/conflict refetch, all six request states,
push/open/resume/reconnect, overlap suppression, timer disposal, empty/error UI and typed handoff.
These results do not establish phone receipt, hosted authorization, end-to-end latency or parent acceptance.

## Huy-only live verification order and expected results

All Auth/API/device actions below are manual. GET detail/list may persist logical expiry;
they are not guaranteed read-only database operations. No SQL/storage steps for 236.
Use disposable test accounts and synthetic notes only. Do not save or share JWTs.

1. Use the backend containing the published predecessor APIs. For a local test server,
   follow backend `docs/dfoi-235-manual-verification.md` setup and scheduler precautions.
   Point the phone's `BACKEND_BASE_URL` at that server; Android emulator localhost is
   `http://10.0.2.2:18080` when the reviewed server uses port18080. Deployed predecessor
   availability remains unverified. Production eligibility DFOI-51 is an external dependency;
   only an explicitly configured development profile may allow the predecessor eligibility stub.
2. Huy builds/launches the configured mobile app:
   `flutter run --dart-define-from-file=env.json`. Sign in as a disposable patient.
   Open the Dược sĩ tab. `GET /api/v1/consultations/pharmacists?limit=100` must display
   approved entries with server name/specialties/rating/count/duty. Off-Duty must be grey
   and nonselectable; empty and offline responses must show explicit states and retry.
3. Select On-Duty, enter topic and optional note, submit once. Expected
   `POST /api/v1/consultations` body `{pharmacistId,topic,requestNote}`; 201/CONS_003,
   PENDING session with server `expiresAt` 15 minutes after creation. Request screen
   fetches detail and displays remaining time from serverNow. No forwarding or 18-second timeout.
   Directory/list pagination starts at page one; multiple own PENDING/ACTIVE sessions remain visible.
4. Huy makes selected pharmacist Off Duty before submit: expect409/4004 CONS_009;
   selection cleared, error retained. Actual uncovered account:403/4002 and existing s39
   package link; unavailable provider:503/4003. Neither error creates a successful request.
   No subscription, eligibility or duty feature is implemented by236.
5. Cancel a PENDING request. `POST /api/v1/consultations/{id}/cancel` has no body;
   expected200/CANCELLED. If acceptance or exact-boundary expiry wins,409/4006 followed
   by detail fetch must show current ACTIVE/EXPIRED. Never show local cancellation as success.
6. Through the predecessor237 API, Huy/teammate accepts/rejects another disposable request:
   `POST /api/v1/consultations/{id}/accept` or `/reject`, pharmacist bearer, no body.
   Accept requires current On Duty; reject/inbox work Off Duty. Patient must show
   ACTIVE typed chat handoff or REJECTED/CONS_006. Do not exercise the old P15 prototype
   as proof of server acceptance. Let a third request reach its server15-minute deadline;
   detail must confirm EXPIRED. External expiry-job notification scheduling remains DFOI-234.
7. On a physical phone verify STATE push while waiting, foreground local-notification tap,
   background tap, FCM cold launch and local-notification cold launch. Each relevant push
   refetches authorized state; consultation payloads never open medication S25. Test stale
   ACTIVE push after rejection/completion; current server state wins. Test duplicate event,
   restored auth, signed-out login, logout/account switch and pharmacist mode. Wrong owner/role
   must not navigate into another account's request. Family invite/reminder routes must still work.
8. While PENDING, inspect fetches every5seconds only while the screen/tab is visible.
   Cover with another route, switch tabs, background the app, resume and reconnect after offline.
   Timers stop while hidden; open/resume/reconnect restarts from authoritative data, without
   overlapping calls. A lost create response must NOT automatically resend; check own requests
   and deliberately acknowledge before another create. Record measured deployed latency separately.
9. Cleanup only the exact disposable identities/session/event rows through the reviewed
   predecessor cleanup procedure. Revoke test Auth sessions before deleting test accounts.
   Record sanitized PASS/FAIL and remaining fixture counts, not notes/tokens/health data.

## Integration contract and remaining gates

### Ticket 5 DFOI-240 implementation checklist

1. Start from the published236 mobile commit in the shared ledger; backend remains
   `d686fe2d90fe2a3212484a02504e2de1bd568423`. Preserve unrelated pubspec.lock and the applied
   063/064/066 migration state. Implement patient chat under `lib/screens/consultation`.
2. Reuse `ConsultationIdentity`, `HttpConsultationRepository`'s injected client/base URL/live-token
   provider, account fencing, envelope parsing and sanitized `ConsultationFailure`. Add typed
   chat methods to this foundation or extract its private `_request` into a shared authenticated
   transport. Do not create a second hardcoded auth stack or call consultation tables/RPC directly.
   Chat DTOs are new explicit API types; Session/Detail/Status/serverNow are reused unchanged.
3. Backend239 GET `/api/v1/consultations/{id}/messages?after=0&limit=50` returns
   `{items,nextAfter,hasMore,highWater,session,serverNow}`. Message fields are
   `{id,sessionId,senderId,messageType,content,sequence,createdAt}`. Keep sequence, nextAfter,
   highWater as decimal strings; store cursors per account/session and advance only from GET
   nextAfter. Page while hasMore, dedupe message UUIDs; never advance from a POST sequence or
   push sequence/highWater. Refetch current authorized session; COMPLETED history stays readable.
4. POST the same messages path with `{id:clientUUID,content,messageType:TEXT}`; response
   `{message,duplicate,session,serverNow}`. Require ACTIVE for new sends; no On-Duty gate.
   Content is nonblank, no NUL and<=4000 Unicode codepoints, preserved exactly (do not apply the
   request form's trim). Retain the same UUID, exact text, sender and session for lost-response
   retry. Distinguish this idempotent239 replay from non-idempotent235 request creation. UUID
   conflict409/4014 never overwrites; inactive409/4013 disables new sends and refreshes state.
   Exact replay after completion may return a saved message without reactivating the session.
   Other published errors:401 auth,400/4001 validation,403/4007 unavailable account,
   403/4012 missing/foreign chat,502/4008 persistence failure. Do not expose raw upstream bodies.
5. Replace `kRoutes[consultationChatRoute]`'s pending builder in `lib/prototype/app.dart`
   with production chat accepting `ConsultationDestination`. Register
   `consultationDestinationHandlers[(ConsultationRole.patient, ConsultationDestinationKind.chat)]`
   during app setup. Both `ConsultationRequestView._chat` (automatic ACTIVE handoff/button) and
   notification navigation call this registry. Dispatch to the same named production route,
   preserve the fetched session UUID, check current patient account/role and user-mode readiness,
   avoid duplicate routes for the same session, and return true immediately after dispatch.
   Do not await route pop in the handler. Call `consultationRouter.retryPending()` after
   registration. Keep pharmacist handlers an external238/241 seam; never route to P19 or S33 mocks.
6. Reuse `consultationRouter.events` for matching session/role MESSAGE and STATE invalidation,
   `consultationRouter.accounts` to clear messages/drafts/retry identities/cursors on logout or
   account switch, `consultationReconnections` for reconnect refresh, and
   `consultationRouteObserver` plus WidgetsBindingObserver for visibility/open/resume handling.
   The existing request controller/private lifecycle mixin is a pattern, not a chat controller:
  240 must implement message paging/send reconciliation and the visible5second fallback.
   Serialize/coalesce refreshes, stop timers/subscriptions when hidden/background/disposed,
   and never update/navigation from a late previous-account response.
7. Existing notification bootstrap already creates consultation_requests/consultation_messages
   channels and handles FCM foreground, background tap, getInitialMessage, local tap and local
   cold launch before medication fallback. Reuse it; do not add duplicate FCM listeners or
   subscriptions. Payload status/route are untrusted hints. Router refetches detail and participant;
   event type+UUID dedupe is distinct from chat message UUID reconciliation. Chat previews follow
   published239 payload rules; never treat provider acceptance as phone delivery.
8. Add injected API/widget/controller tests for paging, exact UUID retries, completed read-only
   behavior, auth/account changes, lifecycle and both accepted-request/notification navigation
   into the real chat. Then Huy verifies directory/request/cancel and accepted-to-chat on phone,
   foreground/background/cold launch/reconnect and actual latency. These remain PENDING now;
   existing69 isolated tests do not establish end-to-end parent47 AC5 completion.

- Patient named request route: `patient.consultationRequest`, arguments = session UUID string.
- Chat route: `patient.consultationChat`, arguments = `ConsultationDestination` containing
  role/kind and fetched `ConsultationDetail`. Current builder explicitly says chat is awaiting
  integration and has no message composer/fake messages.
- DFOI-240 replaces the pending chat builder and registers
  `consultationDestinationHandlers[(ConsultationRole.patient, ConsultationDestinationKind.chat)]`.
  DFOI-238/teammate241 register pharmacist `requests`/`chat` handlers with their nested navigator;
  return false until their production destination is available. Then call
  `consultationRouter.retryPending()`. Handlers must return after dispatch, not after route pop;
  preserve current account/role authorization and session identity.
- Teammates consume `consultationRouter.events` for relevant foreground invalidation;
  handlers refetch current state rather than trusting push status or route_id. MESSAGE identities
  stay separate from STATE; later240 uses239 string cursors and GET nextAfter only.
- Pending: real240 chat navigation/DFOI-47 AC5, pharmacist238/241 integration, actual phone
  delivery/lifecycle paths, DFOI-51 production eligibility, DFOI-234 durable scheduling,
  deployed API/configuration/latency and deferred239 concurrency. Parent47 not Done.
- FCM+5second fetch remains the approved transport; no claim of CR-04 <1second compliance.

References checked for lifecycle/auth APIs:
[Firebase message handling](https://firebase.google.com/docs/cloud-messaging/flutter/receive-messages),
[Flutter RouteAware](https://api.flutter.dev/flutter/widgets/RouteAware-class.html),
[Supabase auth events](https://supabase.com/docs/reference/dart/auth-onauthstatechange).
Supabase changelog index scanned; no new database/package/schema feature introduced.
