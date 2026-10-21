# DFOI-300 — My consultations, booking coverage and rating return

19 October 2026. Trần Minh Huy; parent DFOI-296. Branch publication authorized
in this coding chat; the exact published commit is recorded in the shared handoff.

## Baseline and boundaries

`feature/dfoi-300-my-consultations` was created from freshly fetched mobile
`origin/dev` = `2c8f9926d4a4c1285cfbc0c935f18fe3d434fe8c`. User subsequently
authorized committing/pushing the scoped mobile branch. No PR, merge, deployment
or Jira edit. Intended integration target: this mobile branch -> `dev`.
Backend/Admin checkouts were not switched or edited.

The pre-existing modified `pubspec.lock` is unchanged byte-for-byte: SHA256
`D3449F422D703BAC1A0A56440D63A28724F304D7C315EAC769DA0F7906E9E853`.
No dependencies upgraded, secret configuration edited, live account/fixture writes,
write-capable live API tests, provider calls, application server or scheduled jobs.
No migration created, reserved or applied; no schema/function/trigger/RLS/grant/
Storage/configuration change. Any future such work remains Huy-manual.

Backend read-only remote ref check: eligibility feature and PR41 head both remain
`d8697a6a22b7cd87422134493f26b63d7b2cae91`; backend `dev` remains `c67f20a`.
Thus 301 is still absent from backend dev. Shared handoff last records PR41 open;
anonymous GitHub PR metadata returned 404, so its current open/closed state could
not be independently confirmed. Its merge/deployment is not claimed. Render's
authenticated eligibility endpoint was not exercised. 404/503/network/invalid
responses are safely represented as unavailable in mobile.

## File manifest

- `lib/features/consultation/consultation_eligibility.dart`: typed injectable reader.
- `lib/features/consultation/consultation_account_scope.dart`: screen account generation/auth listener.
- `lib/features/consultation/consultation_history.dart`: history ordering/dedup and join predicates.
- `lib/features/consultation/consultation_runtime.dart`: shared configured eligibility/workspace instances.
- `lib/features/consultation/consultation_api.dart`: optional live account guard; raw-array parser unchanged.
- `lib/screens/consultation/booking_views.dart`: existing S51/S55 destinations.
- `lib/features/consultation/rating_screen.dart`: existing S35 destination.
- `lib/prototype/screens/screens_profile.dart`: preserve s51 entry; rename and replace its sample counts with neutral description.
- `test/dfoi_300_test.dart`: 23 isolated client/model/widget/navigation/render tests.
- `test/booking_test.dart`: rename tab expectation and inject fake completed-mine API.
- This report and `docs/dfoi-300-render/*.png`: rendered evidence.

Shared IMPLEMENTATION-CONTRACT/STATUS, Project Memory (including index), and
Workload updated separately. No 297 hub, 298 waiting, 299 chat redesign,
pharmacist/admin redesign, booking transitions or chat controller changes.

## Reusable contract for 297

Import `consultation_eligibility.dart`; depend on `ConsultationEligibilityReader.read()`.
Use the runtime `consultationEligibilityReader` from `consultation_runtime.dart`.
The HTTP implementation injects `http.Client`, `Uri baseUrl`, current
`ConsultationIdentity? Function()` and timeout. Runtime reuses the consultation
repository's client/base URL/current identity, including refreshed bearer tokens.
No target user query, direct subscription/Host table reads or cached permission.

The GET parses the ApiResponse `data` envelope and validates all four data keys.
Covered requires OWN/FAMILY, a nonempty package and a valid UTC exclusive `endsAt`.
Uncovered requires explicit false with all three metadata values null. Anything
else, including 503/code4003/null, 404, malformed JSON/date, timeout, no auth or
account change while reading, is `CoverageState.unavailable`, never uncovered.
The screen distinguishes initial/loading (`null`) from these three results and
discards old account generations. Attribution is current OWN/FAMILY; expiry is
the continuous combined union described in the 301 backend verification document.

S55's `ConsultationCoverage.outsideCoverage(slot.start)` warns exactly at/after
the exclusive end. Before it, information stays neutral for both OWN and FAMILY.
Unknown has retry; explicit uncovered links to s39. Server booking authorization
remains authoritative: exact original `BookingSlot.startsAt` string/create payload,
4002 handling and 4101 slot reload remain unchanged. Coverage never grants a session.

Existing routes: `s51` has no arguments; `s55` still takes
`BookingPharmacist(id, name)`. Profile still opens `s51`; successful booking still
replaces the form with `s51`. S55 supports injected `repository`, `eligibility`,
and `accountId` for tests; S51 adds `workspace`, `accountId`, and elapsed time.

## Join, lifecycle and history

S51 anchors each booking list's `serverNow` to a monotonic Stopwatch elapsed time,
with an injectable elapsed-time source for deterministic tests. It refreshes at
the next opening (`startsAt - 5 minutes`) or end boundary and on resume/reveal.
Hidden/background/disposed routes stop the boundary timer. No per-second polling,
eligibility polling or chat retry/poll changes. This clock is local to S51, not a
new shared global clock; 297 may reuse the pure join predicates if needed.

Before opening, a confirmed booking shows a disabled outlined button with VN
opening time. An ordinary join requires server `canJoin` plus the time window.
An existing `sessionId` with server `canJoin` preserves authorized resumption
outside that local window. Time alone never enables a session. Join POST remains
the existing endpoint; 409/4104 retains an honest refusal and refreshes booking
authority. In-flight taps are serialized. Returned IDs require authorized detail
with matching ID/patient before using the production typed patient chat handler
and its route deduplication; fallback uses the same typed route, never prototype chat.

History combines closed/past booking rows with `ConsultationApi.mine('COMPLETED')`.
That API remains a **raw array**, whereas authorized detail remains enveloped.
Completed sessions deduplicate by session ID, including bookings still appearing
upcoming; their matched booking metadata is retained. Closed booking duplicates
sharing a session ID are also collapsed. Mixed history sorts descending completed
`endedAt` or booking `startsAt`, then ascending stable ID. Missing completed end
times are explicitly unknown and sort last; no updated timestamp is invented.
Displayed dates follow that basis; matched bookings also show their scheduled date.

The existing 50 completed-session mine limit is visible in history and unchanged.
No claim of exhaustive pagination. Successful sections survive another read failure;
failed sections show retry and are never reported as empty. Closed bookings without
session IDs have no chat action. With IDs, the action fetches detail first; actual
COMPLETED detail opens production read-only chat, actual ACTIVE detail stays ACTIVE,
other states/refusals show an error. No local completion relabel or manufactured chat.
Screen auth listeners/generations and HTTP identity checks reject old-account work.

## Return contract for 299

S35 still accepts the original String UUID route argument. It validates that input,
loads the real authorized workspace session, checks patient identity, and permits
submission only for an unrated COMPLETED session. Missing/invalid IDs, expired auth,
failed loads and non-completed sessions have honest non-submit states; no sample
pharmacist, topic or duration. Complaint still opens `s42` with the same session ID.

Header back/skip pop the actual origin with `false`; successful rating pops with
`true`. Normal system back pops with `null`; origins should refresh on **any**
return and may distinguish true for a saved-rating indication. With no preceding
route, header/system back/skip/success replace S35 with `s51`. No forced Home jump.
Existing patient chat already observes route reveal; 299 should await S35 and
refresh its rating-capable workspace read rather than infer rating from chat DTOs.
No rating backend, complaint authorization or controller state transition changed.

## Verification actually run

Installed Flutter 3.47.4 / Dart 3.13.3; all test HTTP intercepted/fake and fixed time.

```powershell
flutter test --no-pub test/dfoi_300_test.dart test/booking_test.dart --reporter expanded
flutter test --no-pub test/dfoi_300_test.dart test/booking_test.dart test/consultation_test.dart test/consultation_chat_test.dart test/consultation_chat_end_test.dart test/consultation_workspace_test.dart test/consultation_pharmacist_chat_test.dart test/consultation_queue_test.dart test/call_test.dart test/chat_push_test.dart --reporter expanded
flutter analyze --no-pub
dart analyze lib/features/consultation/consultation_eligibility.dart lib/features/consultation/consultation_account_scope.dart lib/features/consultation/consultation_history.dart lib/features/consultation/consultation_runtime.dart lib/features/consultation/consultation_api.dart lib/features/consultation/rating_screen.dart lib/screens/consultation/booking_views.dart test/dfoi_300_test.dart test/booking_test.dart
git diff --check
```

- Final focused run **31/31 PASS** (23 new + 8 existing booking tests); render test executed, not skipped.
- Broader run **140 PASS / 1 pre-existing failure**: `consultation_test.dart`,
  `directory renders real duty and validates the form`, Flutter's ListTile under
  decorated-background assertion. Independently reproduced on a `git archive`
  copy of base `2c8f992` with the same installed dependencies; no checkout switch.
  The directory screen is DFOI-297 scope and unchanged here. No assertion suppressed.
- Scoped analyzer **no issues**. Full Flutter analyzer reports **25 existing
  warnings/info outside the changed consultation files/tests** (generated models,
  unrelated profile/rx/vietqr and migration generator); no analyzer errors.
- Whitespace PASS; preserved lock SHA256 reconfirmed.

Local logs: `build/dfoi-300-focused-final.log`, `build/dfoi-300-regressions-final.log`,
`build/dfoi-300-baseline-regression.log`, `build/dfoi-300-analysis-final.log`,
`build/dfoi-300-full-analysis.log`. Earlier iteration logs include corrected test
harness failures and the S55 day-cell overflow fixed before final verification.

New checks cover OWN/FAMILY/false/unknown, strict date/body/status handling, 404,
timeout, live token and late account response; exact expiry and join boundaries,
server permission/resumption, 409/4104, in-flight join protection, background/reveal/
resume; raw-array history, ordering/dedup, partial reads, closed no-chat, authorized
COMPLETED versus ACTIVE detail and detail denial; S55 slot-string/4002 and existing
4101 regressions; S35 header/system/skip/success results, missing/invalid ID fallback,
retry, ACTIVE/rated non-submit and old-account response rejection.

## Render evidence

All eleven PNGs in [dfoi-300-render](dfoi-300-render/) were generated by Flutter
RepaintBoundary at **360x640 logical pixels**, exported at 2x, and visually inspected.
S51 also has 1.0x text; all three screens have 1.3x text, scroll/error/empty states.
Compared S51 with the supplied `DFOI-296/04-s51.png`: app-kit serif/green/avatars,
separators, title/tabs and full-width primary/disabled join. Badges move below names
at large text; long Vietnamese names wrap. S55 day cells now scale with font size.
No final test layout/overflow exceptions. Native status bars are outside these renders.

| Evidence | Inspected state |
| --- | --- |
| [S51 normal](dfoi-300-render/s51-upcoming-360x640-1.0.png) | 1.0x text, app-kit enabled/disabled buttons |
| [S51 large text](dfoi-300-render/s51-upcoming-360x640-1.3.png) | 1.3x upcoming and long names |
| [S51 scrolled](dfoi-300-render/s51-upcoming-scroll-360x640-1.3.png) | disabled opening-time button |
| [S51 empty](dfoi-300-render/s51-history-empty-360x640-1.3.png) | honest empty history and limit |
| [S51 partial](dfoi-300-render/s51-history-partial-360x640-1.3.png) | retained completed row and booking retry |
| [S55 form](dfoi-300-render/s55-form-360x640-1.3.png) | long name, scaled day/slot picker |
| [S55 unknown](dfoi-300-render/s55-unavailable-360x640-1.3.png) | neutral unknown/retry |
| [S55 boundary](dfoi-300-render/s55-expiry-warning-360x640-1.3.png) | conditional exclusive-expiry warning |
| [S35 rating](dfoi-300-render/s35-rating-360x640-1.3.png) | authorized synthetic session, stars wrap |
| [S35 scrolled](dfoi-300-render/s35-rating-scroll-360x640-1.3.png) | skip/complaint accessible |
| [S35 invalid](dfoi-300-render/s35-invalid-360x640-1.3.png) | no sample or submit controls |

Render test loads Source Serif 4 regular/500/600/700 from externally prepared
`build/SourceSerif4-<variant>.ttf`, matching the **existing installed google_fonts
6.3.3 metadata hashes**, plus bundled Phosphor assets. Tests make no font downloads;
only the optional render case skips if its prepared fonts are absent. Fonts were
fetched from the existing package's `https://fonts.gstatic.com/s/a/<hash>.ttf`
URLs for this render; no application asset/dependency changed. Use the package's
Source Serif 4 variant hashes to prepare those files before reproducing screenshots.

## Pending manual acceptance

`flutter devices --machine` showed Windows/Edge only; no Android/iOS device/emulator.
Physical device, native text scaling/keyboard, accessibility, push cold-entry,
real account switches and provider/network/deployed clock behavior remain pending.

After authorized backend301 merge/deployment, use approved existing own/family/
uncovered accounts to inspect S55 against the actual endpoint; older deployment
must show unavailable/retry. With separately authorized live booking/rating writes,
verify exact join boundary, server refusals, session resumption, completed read-only
history and return-to-origin after rating. No new live fixtures or writes are
authorized by the older six-ticket permissions. Do not start writable jobs or apply
SQL to run these UI checks. Parent DFOI-296 remains unaccepted until those gates and
the remaining 297 -> 298 -> 299 scope are handled.

## PR79 conflict resolution — 21 October 2026

- Merged current `dev` (`fda7baa`) into the original DFOI-300 feature branch. Preserved the upcoming/history card refactor, authorized join logic and history behavior; carried dev's cancelled-booking warning styling into the history card alongside rejected bookings.
- Added a widget regression for cancelled/rejected warning badges, neutral expired badges and no unintended join. Both focused files (`dfoi_300_test.dart`, `booking_test.dart`) passed: **34 tests**, including the existing narrow/enlarged-text render case. Scoped analysis of the booking view and both test files passed; whitespace and unresolved-conflict checks passed.
- The first optional render attempt lacked the font asset manifest. Reused existing local font files and temporarily declared them for the successful full focused rerun; restored the manifest and generated lockfile afterward. No font, dependency or environment changes are committed.
- This resolves integration with current dev; it does not add the later overhaul follow-ups from PR87 or establish new device/backend acceptance. No migration was executed and no PR was merged into dev.
