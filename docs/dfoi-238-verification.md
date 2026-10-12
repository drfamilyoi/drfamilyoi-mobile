# DFOI-238 — pharmacist instant TEXT request queue

12 October 2026 · Trần Minh Huy · `codex/dfoi-238-pharmacist-queue` · publication authorized by Huy; final published hash is recorded in the shared IMPLEMENTATION-CONTRACT.md / IMPLEMENTATION-STATUS.md and project memory.

## Prerequisites and scope

Mobile HEAD ancestry includes published DFOI-240 `f77a6a67f9527a2845b5579d1319088205dabdaa`,
DFOI-236 `25796a4b72407a44a959564e48c28f1ce620913b` and predecessor migrations/implementations.
Backend ancestry includes DFOI-239 `d686fe2d90fe2a3212484a02504e2de1bd568423`; backend source unchanged.
Applied 063/064/066 were neither changed nor rerun. No migration, Storage, schema, function,
trigger, RLS, grant, persisted configuration, Jira, merge or deployment change. Only the reviewed DFOI-238 mobile files are authorized for commit/push.
Huy owns DFOI-47/48/27 only. Pharmacist workspace/chat241 remains teammate scope.
Unrelated pubspec.lock preserved byte-for-byte, SHA256
`B22D4C5821C45F83F010432D47901399FD62193BDA4F9531BA933EF8A3EA0875`.

## Changed files

- `lib/features/consultation/consultation_models.dart`: explicit PendingRequest/PendingCursor/PendingPage DTOs;
  paired cursor timestamp retained verbatim; Vietnamese4009/4010/4011 messages.
- `lib/features/consultation/consultation_repository.dart`: separate queue interface on the SAME authenticated
  HttpConsultationRepository; GET pending limit20 and paired afterCreatedAt/afterId; POST accept/reject without
  body; existing live JWT/envelope/account fencing/Session/Detail/serverNow reused. Patient/chat interfaces retained.
- `lib/features/consultation/consultation_queue_controller.dart`: own queue, full keyset traversal from page one,
  UUID dedupe and ascending(createdAt,id), nonadvancing cursor guard, server waitingSeconds display data.
  Serialized/coalesced refresh and decisions; no automatic POST retries; lost-response/409 detail reconciliation.
  Successful ACTIVE is retained while chat integration is unavailable. Current On Duty enforced by server4011;
  Off-Duty view/reject allowed.403/401 erase private queue/accepted state. Any failed fetch disables decisions until
  an authorized read succeeds. Account changes permanently invalidate the old controller, clear state/in-flight UI
  and fence late results, including switching away/back. Same-account token refresh keeps identity.
- `lib/features/consultation/consultation_queue_navigation.dart`: typed pharmacist inbox dispatcher and route tracker;
  checks readiness/role/participant/account, dispatches immediately, reveals existing inbox without duplicates.
- `lib/pharmacist/screens/consultation_queue.dart`: production P15 queue with patient/topic/note/server waiting,
  loading/empty/error/manual refresh, accept/reject and disabled in-flight actions. RouteAware/lifecycle observer;
  accepts via typed pharmacist/chat registry, keeps honest unavailable-workspace state and explicit open retry.
  Acceptance can use the successful authoritative result; later open retries refetch detail before dispatch.
- `lib/pharmacist/app.dart`: stateful nested navigator registers production pharmacist/requests handler; retries
  pending notification navigation after registration; cleans up its own handler. P15 and semantic
  pharmacist.consultationRequests both use the queue. Separate nested RouteObserver and route tracker; no reuse
  of the patient's observer. No pharmacist/chat builder/handler or patient/prototype fallback added.
- `lib/pharmacist/screens/duty.dart`: queue entry from both On/Off-Duty consoles; replaces simulated TEXT entry.
  Duty/workspace/statistics/call prototypes remain separate teammate features, not authoritative queue data.
- `test/consultation_queue_test.dart`:18 isolated transport/controller/widget/navigation checks.
- `test/consultation_queue_live_test.dart`: explicitly environment-gated real mobile repository/controller tests;
  default run skips and starts no backend/fixtures. No credentials in source or report.
- `README.md`, this report and `docs/dfoi-240-verification.md`: current238 implementation/teammate handoff evidence.
Shared contract/status/Huy scope and project memory/workload updated outside Git.

## Actual refresh and navigation contracts

Open/reveal/resume/reconnect/manual action and pharmacist REQUEST/STATE invalidations restart page one.
Visible foreground fallback is5seconds; hidden/background/disposal stops polling and push/reconnect listeners.
Account subscription remains until disposal so hidden screens are invalidated too. Reuses existing global FCM,
local notification/cold-launch bootstrap and account/reconnect streams, with no new provider listeners.
Payload status/route remain hints; shared router refetches authorized detail before inbox/chat navigation.
MESSAGE alone does not invalidate a PENDING inbox; it belongs to ACTIVE chat241.
Client clock never expires/removes a request or changes server state. Waiting text explicitly describes last
server update, and actions always ask the server to recheck duty, ownership, suspension and expiry.
Pagination is a live keyset rather than a snapshot; concurrent transitions are reconciled on next invalidation.

Requests handler key:
`(ConsultationRole.pharmacist, ConsultationDestinationKind.requests)` → nested semantic
`pharmacist.consultationRequests` (P15 alias). Current account and pharmacist-mode readiness required.

Teammate241 owns registry key `(ConsultationRole.pharmacist, ConsultationDestinationKind.chat)` and production
semantic route `pharmacist.consultationChat`. Acceptance uses
`ConsultationDestination(pharmacist, chat, authoritativeDetail)` with the SAME session UUID as notification taps.
241 must check current account/pharmacist mode, reuse/reveal a same-session route, return true immediately after
actual dispatch and false if unavailable, and call consultationRouter.retryPending after registration/readiness.
238 never uses patient.consultationChat, P19 or S33. Until241, accepted state stays in the current account-scoped
queue controller and offers explicit retry; notification taps remain pending in the shared router. This is a
reviewable integration seam, not completed workspace navigation. Active/history restoration belongs to workspace241.

### Exact DFOI-241 integration handoff

1. Start from the published DFOI-238 branch/commit recorded in the shared ledgers, retaining published240/236
   and backend239 predecessors. Add the production workspace under `lib/pharmacist/screens` and its typed builder
   for `pharmacist.consultationChat` in `lib/pharmacist/app.dart`. Do not replace238's requests handler or use P19,
   S33, patient navigator, patient dispatch helper, or a second authentication/backend/notification stack.
2. During pharmacist app setup register a `Future<bool> Function(ConsultationDestination)` in
   `consultationDestinationHandlers[(ConsultationRole.pharmacist, ConsultationDestinationKind.chat)]`.
   Retain a stable handler reference; disposal removes it only if the registry still holds that handler.
   Call `consultationRouter.retryPending()` after registration and mode/navigation readiness. Return false if
   unavailable; true immediately after actual dispatch, never after awaiting the pushed route's pop future.
3. The exact accepted payload is `ConsultationDestination(ConsultationRole.pharmacist,
   ConsultationDestinationKind.chat, detail)`, where `detail` is `ConsultationDetail(session, serverNow)` from
   successful accept or freshly authorized detail. Carry `detail.session.id` unchanged in typed route arguments.
   Notification taps use the same key/payload after the shared router refetches detail; payload route/status hints
   must never authorize or override session state. Track/reveal an existing same-account, same-session production
   chat route to prevent duplicate workspaces, including a chat hidden beneath another route.
4. Before dispatch, require mounted/ready pharmacist mode and its nested navigator, current authenticated identity,
   `currentSession.value.userId == Backend.uid`, pharmacist stage and
   `detail.session.pharmacistId == consultationRepository.accountId == Backend.uid`. Validate pharmacist/chat
   destination and session identity. These checks govern UI readiness; current persisted approval/suspension,
   participant access and session state remain enforced by authenticated server responses. Clear/fence late work
   on logout/account switch, including away/back; same-account token refresh must continue using live JWTs.
5. Reuse `HttpConsultationRepository` / global `consultationRepository`, `ConsultationChatRepository`,
   Session/Detail/Status and explicit message/page/send DTOs; `ConsultationChatController(role: pharmacist)` and
   `ConsultationMessageBubble(own: senderId == current account)` already exist. New sends require authoritative
   ACTIVE; COMPLETED history remains readable/read-only. ACTIVE chat has NO On-Duty gate. Preserve secure UUID
   once/exact UUID-content retries, ambiguous-send GET reconciliation, decimal-string cursors, GET-nextAfter-only
   advancement, full paging/UUID dedupe and no fabricated save. No direct consultation tables or RPC calls.
6. Reuse `consultationRouter.events` (matching pharmacist/session MESSAGE/STATE), `.accounts`,
   `consultationReconnections`, auth/mode readiness in `mode_switch.dart` and existing main/push/local-notification
   bootstrap. No extra FCM listeners. Use the pharmacist app's OWN nested RouteObserver for RouteAware screens;
   never attach the patient `consultationRouteObserver` to both navigators. Use open/reveal/resume/reconnect/
   relevant-push refresh, serialized/coalesced fetching and5second visible foreground fallback; stop polling and
   relevant subscriptions when covered/background/disposed. Account subscription must still clear hidden state.
7. Until the production handler exists,238 keeps accepted detail in its current account-scoped controller and an
   explicit open retry; this is not a durable ACTIVE/history list. Shared pending notification taps await readiness.
   Workspace241 owns ACTIVE/history restoration after queue disposal/reopen. Confirm successful accept and later
   notification tap converge on the SAME authorized UUID/workspace before claiming integration complete.

Remaining241 checks: actual typed accept/tap dispatch and route reuse; patient240/pharmacist241 persisted two-sided
TEXT with Off-Duty ACTIVE sends; foreign/suspended/stale/account-switched denial; pagination/retry/completed history;
open/cover/reveal/background/resume/reconnect; foreground/local/background/terminated cold-launch taps; preservation
of family/medication routes; physical push absence/permission failure/fallback and measured deployed latency.
Actual244 completion/races, production51 eligibility and external234 scheduled expiry/monitoring remain separate
teammate gates. This handoff documents expectations only;241 implementation/physical delivery are not verified.

## Publication finalization

Huy authorized review, credential/test-token/private-data scans and publication of DFOI-238 only.
The final commit contains the12 mobile files in the manifest above; `pubspec.lock` remains excluded and unchanged.
The shared ledgers/project records hold the immutable published commit hash and remote verification after push.
Huy's six-ticket implementation sequence235/237/239/236/240/238 is complete and published once that push succeeds;
this statement does not mark parent47/48/27 acceptance complete. Prior three live phases and verified cleanup are
retained evidence; no live Supabase/Auth/API/provider checks or fixture runs are repeated during finalization.

## Isolated verification — PASS

Final suite: **108 PASS** (18 new238 +90 predecessor/regression), opt-in live test **1 skipped** by default.

```powershell
flutter test --no-pub test/consultation_queue_test.dart test/consultation_queue_live_test.dart test/consultation_chat_test.dart test/consultation_test.dart test/widget_test.dart test/family_invite_push_test.dart test/medication_alarm_test.dart test/sign_out_test.dart test/mode_switch_test.dart test/pharmacist_entry_test.dart test/pharmacist_routes_test.dart
flutter analyze --no-pub lib/features/consultation lib/pharmacist/app.dart lib/pharmacist/screens/consultation_queue.dart test/consultation_queue_test.dart test/consultation_queue_live_test.dart
git diff --check
```

Analyzer no issues. Includes exact microsecond cursor/live-token/bodyless decisions, complete paging/restart/order,
nonadvancing cursor, double-accept/competing reject, Off-Duty rejection and4011 refusal, cancellation/expiry/rejection409,
ambiguous accept reconciliation,403 erasure, account away/back fencing, overlapping push/reconnect coalescing,
visible5second polling, route cover/reveal/background/resume, listener/timer/disposal cleanup, typed role/account
navigation, same inbox reuse and unavailable241 state without patient/mock routing. Existing smoke test logs its
caught uninitialized AI Supabase assertion; no hosted AI call. AI code unchanged.
Synthetic390x844 queue layout rendered and visually inspected with a readable local font, no overflow;
not a physical-device screenshot. Temporary preview test removed; ignored build preview only.

## Authorized actual mobile/API/hosted verification — PASS

Confirmed intended drfamilyoi-db; reviewed Auth/user/application/profile trigger bodies before fixtures.
Local real Spring on18083 used published backend classes and isolated test launcher: explicit development
eligibility, FCM disabled and unrelated scheduled report cleanup suppressed ONLY in that process.
No real device tokens, Storage or global expiry sweep. Three disposable Auth accounts (patient, approved
pharmacist, outsider) used real JWTs. Seeded22 PENDING requests at a tied microsecond timestamp plus1 already
expired request using scoped synthetic SQL, rather than pretending seeding proves patient creation/push delivery.

Three ACTUAL Flutter repository/controller phases passed:

1. Off Duty:22 own requests traverse20+2 pages in tied-timestamp UUID order, patient/note/server waiting data
   preserved. Accept409/4011 leaves22; reject saves REJECTED and queue21. Outsider pending403/4009.
2. On Duty: acceptance saves ACTIVE for SAME participant/session; repeated simultaneous controller action sends
   only one accepted operation. Queue20. Actual patient cancel races the stale displayed request; accept409/4010
   removes it to19. Repeat accept409/4010; expired accept409/4010 and authoritative EXPIRED detail.
3. Suspended: actual pending403/4009, empty queue and disabled decisions.

17 fixture/Auth/setup/duty/suspension/revoke/delete HTTP checks passed separately from3 live Flutter phases.
Private SQL verified19 PENDING/1ACTIVE/1REJECTED/1CANCELLED/1EXPIRED, timestamp mismatch0 and5 expected logical
state events: patient ACTIVE/REJECTED, pharmacist CANCELLED and two expiry recipients. First3 NO_DEVICE; expiry
on conflict remains undrained, as the existing contract specifies. No physical FCM delivery claim.
These are sequential mobile/API transition checks, not a new two-connection backend race/load test.

Exact23 session fixtures and their events removed; all3 Auth sessions globally revoked BEFORE account deletion.
Hosted final counts: fixture Auth/auth.sessions/users/profiles/applications/credentials/payouts all0; original
6 consultation sessions preserved, request events/messages/message events0. No login_sessions public table exists
on inspected schema; actual Auth sessions were verified0. Backend stopped;18083 no longer listening.
Sanitized ignored backend target/dfoi238-live-evidence.json records results/fixture IDs only, no JWT/password/keys.
No cleanup failure. Live tokens only lived in memory/short-lived child test environment.

Opt-in test requires `DFOI238_LIVE=AUTHORIZED_SYNTHETIC_FIXTURES`, `DFOI238_PHASE=off-duty|on-duty|suspended`,
`DFOI238_PATIENT`, `DFOI238_PHARMACIST`, `DFOI238_OUTSIDER`, respective `_JWT` fields,
`DFOI238_SESSIONS` (22 oldest-first IDs) and `DFOI238_EXPIRED`. Port18083 is local only.
Reviewed fixture harness is ignored backend target/dfoi238-live-check.py; future runs require applicable
scoped authorization, trigger review, exact cleanup/revocation and final zero counts.

## Manual SQL/Storage/API steps and remaining gates — PENDING

No SQL migration, Storage or API-schema step required for238. **Do not rerun063/064/066.**
No physical Android device was connected (Flutter found only Windows/Edge).

- Teammate241 registers real pharmacist/chat route. Accept and tap ACTIVE/MESSAGE notification for same UUID:
  expect production workspace, immediate true dispatch and same-session route reuse. Patient240 should receive
  real pharmacist messages. Do not mark workspace integration complete using a fake handler.
- On disposable physical accounts, test queue On/Off Duty, rejection, patient cancellation, expiry, suspension,
  permission/token absence, network failure, open/reveal/resume/reconnect and logout/account switch.
  Expect authoritative states, no duplicate decisions, no old-account data and5second visible fallback only.
- Test foreground local tap, background FCM tap, terminated getInitialMessage and local cold launch after auth/mode
  resolution; current authorized session wins stale payloads. Preserve medication/family notification behavior.
- Measure deployed backend and actual request/action/push-to-view latency. Local timings and a5second timer do not
  establish Jira<=5s/SRS<1s compliance. FCM/polling CR-04 deviation remains documented.
- Clean/revoke exact physical fixtures and verify zero counts. Migration/schema/configuration remains Huy-only.

241 two-sided integration, physical delivery/cold-launch and deployed latency/configuration stay PENDING.
Actual244 ending/races, deferred239 concurrency, production51 eligibility and durable234 scheduling remain
separate teammate/external gates. Parent47/48/27 and Jira are NOT claimed Done.

Reference rechecked: [Supabase sign-out scopes](https://supabase.com/docs/reference/dart/auth-signout) and
[Supabase changelog](https://supabase.com/changelog). Existing auth integration reused; no package changes.
