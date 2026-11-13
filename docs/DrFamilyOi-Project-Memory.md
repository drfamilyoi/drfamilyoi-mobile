# DrFamilyOi Project Memory — repository continuation

## 12 November 2026 — mobile connection warnings

Huy requested consistent offline controls on each screen. Both the full-page fallback and the compact notice now show **Mất kết nối** and **Thử lại**. The compact button checks connectivity and preserves the open page. The route checks assert both controls for all registered customer and pharmacist routes. The 27 focused tests passed.

Huy checked login on the emulator. Login now has its own in-form connection message and retry. Email and password fields retain input, while email and Google sign-in are disabled during a confirmed disconnect. A test opens the production signed-out route, checks the offline controls, and verifies retry and a later disconnect. All 19 focused startup, route, and connection tests passed.

Huy requested offline states inside each page. PR #155 now covers customer and pharmacist named routes, tabs, and directly opened pages. Pages that need fresh server data open to a retry screen when offline. Previously opened pages keep their content and drafts and explain which actions need a connection. Reviews keep the last loaded results if refresh fails. Missing pharmacist profile, medication history, earnings, and receipt data have retry states.

All registered routes showed their page-level offline state in widget tests. The 44 focused tests passed. The full suite recorded 1,240 passes, two skips, and the same two baseline failures for a booking label and notification icon. Scoped analysis reported one existing deprecated form field. Phone Wi-Fi and mobile-data testing remains pending.

Huy requested a red connection warning strip. The shared banner now uses a dark red background with white text and icons. Both banner tests passed before pushing the color change to PR #155.

PR #155 targets dev. Follow-up after Huy checked the screen distinguishes the shared banner from page-level errors. Pharmacist Reviews and Review History explain connection and gateway failures inside the page and offer retry. Ten focused tests and scoped analysis passed after this follow-up. Custom offline states for every screen remain outside the work verified here.

Branch `feature/mobile-connection-warnings` adds a shared connection banner above the customer and nested pharmacist navigators. The existing internet checker detects lost connectivity and removes the notice on reconnect. Transport failures and gateway errors from the shared HTTP client show a temporary server notice. The pharmacist reviews screen explains load failures and supports retry. The payment WebView has its own main-frame error feedback.

All registered customer and pharmacist routes rendered with the offline banner in widget smoke tests. The 18 focused tests, scoped analysis and Android debug build passed. The broader suite recorded 1,237 passes, two skips and two failures that also reproduced on the starting code. The failures concern the booking label in `dfoi_297_test.dart` and the incoming-call icon in `notification_icon_test.dart`. Physical device network testing remains pending. The local `.gitignore` and dependency lockfile edits were kept outside the feature commit.

## 12 November 2026 — pharmacist review connection errors

On mobile branch `fix-2`, the pharmacist review screen labels its initial loading state and gives a Vietnamese connection message with retry when a request fails to reach the server or times out. The existing 45-second request timeout accommodates backend startup. Six review tests passed, including timeout and recovery through the retry button. Scoped Flutter analysis passed. Device verification remains pending.

## 5 November 2026 — sequential DFOI-368 and DFOI-369 implementation

Huy restricted all authored work to the original backend/frontend/mobile folders. All original dev branches were fast-forward pulled to current origin/dev before continuing; unrelated mobile pubspec.lock and backend untracked scripts preserved. Two early isolated worktrees were removed after transferring their task edits. No further outside-folder writes, no reverted lifecycle restoration, no merge/deploy/Jira changes or shared database writes/startup.

DFOI-368 was implemented, checked and pushed BEFORE starting 369. Verified tips: mobile 18470344529593d9a0ebc0dc0698a6447e46dc79, backend f1872654737c407d91f95058f59294cbaaa123f1 on feature/dfoi-368-my-reviews. P27 completion, server filters, canonical summary and exact own completed-rated read-only history. Executed 20 mobile tests, zero scoped analysis issues, 40 backend tests, SQL/PLpgSQL syntax parsing. Manual SQL092/phone matrix remains pending. Hosted READ ONLY audit found one cached-rating discrepancy and zero invalid ratings; no backfill. Handoff lives on that branch: https://github.com/drfamilyoi/drfamilyoi-mobile/blob/feature/dfoi-368-my-reviews/docs/DFOI-368-handoff.md

DFOI-369 independent feature/dfoi-369-pharmacist-ranking from fresh origin/dev mobile8c0e6b2/backend347d89a. Migration093 has no 092 dependency/collision. Single server formula: duty first, 70/30 weighted rating/experience, m5, capped10 years, review-weighted eligible C fallback3, count/actual-years/UUID ties. Persistent15-minute snapshot/opaque actor-bound cursors; three snapshots/actor,10000 candidates (explicit capacity failure), bounded cleanup. Live eligibility and current badges/fees; negotiated checkout remains authoritative. Dedicated RPC/opt-in endpoint leaves request_api, legacy directory, session/pending UUID paging unchanged. Mobile preserves server order, consumes all nextCursor pages, retains snapshot during polling/reconnect/route return, explicit refresh creates a new browse, Mới for no ratings. Reject old unranked response rather than silently falling back.

Executed369: 72 Flutter tests across ranked_directory(5),consultation(23),customer_pharmacist_profile(8),hub/recovery loading,checkout,unread and fee_rules(36 combined); scoped analysis zero issues. Backend Controller13/Repository6/Decision8/Checkout10 =37 tests passed. Actual093 applied twice to isolated PGlite0.5.15 minimal synthetic schema,43 PostgreSQL assertions passed, including independent numerical oracle, multi-page mutation/eligibility/cursor/grants/bounds and database dump/restart. Not simultaneous multi-instance or hosted integration. Manual write verification script syntax parsed, not executed. No app dependency added; offline runtime only in .git/dfoi-sql-runtime.

Manual093 migration/configuration, dedicated hosted fixtures, concurrent multi-instance behavior, full schema compatibility/booking and actual phone acceptance remain PENDING. No Huy-reported new device results. See DFOI-369-handoff.md and DFOI-369-SRS-supplement.md. Admin compatibility inspected; no frontend feature modifications.

## Verified publication — 5 November 2026

DFOI-369 implementation commits pushed and remote tips independently verified: mobile `dba1d19f667a40aaf1ca7e159a0abf8dc96c96a0`, backend `2faa81ff8ed7b676013b212369fe77d6c60f78ed` on `feature/dfoi-369-pharmacist-ranking`. Merge bases remain mobile `8c0e6b2` / backend `347d89a`; neither branch contains DFOI-368. Earlier 368 tips were verified before 369 began. This documentation checkpoint follows the verified implementation push. All coding/offline gates described above passed; manual hosted/device acceptance remains pending.

## 5 November 2026 — Huy applied 092 and 093; hosted read-only checks PASS

Huy reported manually running both migrations. Agent independently inspected hosted Supabase in explicit READ ONLY transactions. All seven function bodies match the local SQL files after whitespace normalization; expected signatures, volatility/security settings and empty search paths match. Five public RPCs are service-role-only, private helpers are not client-executable. All three snapshot tables exist with RLS, expected primary/foreign/unique/check constraints, seven indexes, ranked-v1 default and 15-minute TTL; anon/authenticated have no table access/mutation privileges.

Live read-only review checks: 50 pharmacist/filter combinations, zero summary/count/filter/item-contract mismatches; zero invalid ratings. Fifteen ranking formula input combinations have zero discrepancies. Snapshot tables contain zero snapshots/items/cursors; no snapshot or cleanup RPC was invoked. The pre-existing one-row cached-profile rating discrepancy remains unresolved. Hosted snapshot creation/paging/expiry/concurrency, exact-session device flows and phone acceptance remain pending. No database writes, fixtures, configuration or backend startup performed by agent.

Verification details: DFOI-092-093-Verification-2026-11-05.md. This update is local documentation; earlier published implementation commits are unchanged.


## 5 November 2026 — live QA follow-up (supersedes earlier pending status)

Huy manually applied 092/093/094. Authorized live verification: 66 API assertions and 18 emulator observations passed, including multi-instance/restart/concurrent snapshot tests and exact old review history. Fixed readable review-history dates and decimal rating display (368 mobile145992d); 369 adds matching formatter and migration094 payment-constraint compatibility (Huy applied). Earlier cached-rating warning was a precision false positive; corrected audit has zero mismatches, no real-data backfill. Six dummy accounts and all owned fixtures cleaned; zero residual users/profiles/applications/sessions/payments/calls/snapshots verified. Original backend remains running, isolated QA backend stopped, original mobile env restored, final369 debug APK installed signed out. Real payment/call providers are unavailable in current backend config; provider/physical-phone/push/network-handoff acceptance remains pending. No merge/deploy/Jira changes. Detailed evidence: DFOI-092-093-Verification-2026-11-05.md (mobile), DFOI-368-369-Live-QA-2026-11-05.md (backend). Existing unrelated changes preserved.

## 5 November 2026 — PRs opened into dev

Huy authorized PR creation for both tickets. Created separate ready-for-review PRs: mobile DFOI-368 https://github.com/drfamilyoi/drfamilyoi-mobile/pull/124 and DFOI-369 https://github.com/drfamilyoi/drfamilyoi-mobile/pull/125; backend DFOI-368 https://github.com/drfamilyoi/drfamilyoi-backend/pull/64 and DFOI-369 https://github.com/drfamilyoi/drfamilyoi-backend/pull/65. All target dev; no merge or deployment performed. Feature-to-feature merge simulation found only the two shared project documentation files conflict; application code merges cleanly. Combine both documentation histories when merging the second ticket and run combined checks. Provider payments/calls are outside these tickets acceptance scope. Existing unrelated working changes preserved.
## 5 November 2026 — DFOI-368

Implemented on feature/dfoi-368-my-reviews in the original mobile/backend folders after all three original dev branches were fast-forward pulled. Two temporary worktrees created before Huy’s folder restriction were removed; early edits transferred. No further outside-folder writes. Unrelated mobile pubspec.lock and backend scripts preserved and excluded from task commits. Admin inspected, no feature changes.

P27 server-filtered reviews, unfiltered summary, infinite scroll/refresh/error states, generation/account fences, accessible profile/duty/menu entry and exact completed-own-rated consultation read-only history. SQL 092 is manual-only, service-role-only; complaints unchanged. Handoff: DFOI-368-handoff.md.

Executed: 20 Flutter tests across my_reviews, consultation_workspace, pharmacist_routes and pharmacist_pull_refresh; scoped Flutter analysis zero issues. Backend Workspace (19), Controller (11), Chat (10) tests passed: 40 total. SQL and PL/pgSQL parsed with pglast. No Docker PostgreSQL runtime available. Hosted READ ONLY inspection found 1 rating-cache discrepancy and 0 invalid ratings. No DB writes, startup, fixtures, merge, deploy or Jira mutations. Database/device acceptance pending, including discrepancy investigation and the full manual matrix. Separate 369 must begin only after 368 push tips verified.
# Project memory — repository continuation

## 5 November 2026 — DFOI-342

User's strict three-original-repository restriction supersedes the workspace rule
to write global Downloads notes. Those global notes were read but left unchanged;
this continuation keeps task artifacts in the existing mobile/docs directory.

- Branch `feature/dfoi-342-single-family-group`, base origin/dev `8c0e6b2`.
  Backend same branch, base `347d89a`; Admin unchanged. Unmerged 368/369 excluded.
- Source checkpoints: mobile schema/cleanup `fd4aba584c2e1a8bde53166114f8598aa693224a`,
  mobile UI `4f61d00d5cd81425947681e9a84b783a2357113a`, backend notification guard
  `8e26a973381cd55e5f55bece84159168e5e09f1a`.
- Prepared 095: cross-role occupancy primary key, six people including host,
  serialized family writers, secure invite acceptance, direct-write/helper guards,
  immediate leave, exact disband, access/inbox/notification revocation. Minimal 373
  field compatibility only. No subscription/ledger reset/refund/cancellation.
- Actual checks: 54 isolated PostgreSQL assertions, 21 cleanup assertions, 21 Flutter
  tests and 70 backend tests pass; scoped analysis no errors/warnings, one existing
  dropdown deprecation. No genuine multi-session race result is claimed.
- Shared operations were explicit READ ONLY. Preview of seven groups/four links
  retains six groups/all links, proposes one group/one invite removal. All accounts,
  Auth identities and 52 protected public tables fingerprinted. Cleanup SQL prepared
  but **not executed**. No max_group_members or quota tables exist on inspected DB.
- Manual gates: regenerate/review preview with stopped writers; run atomic cleanup
  plus095; read-only verifier; two-session races; backend deployment/mobile install;
  phone checks. AC7 quota remains blocked by374. Jira flag/workflow unchanged.
- Unrelated env.json.example/pubspec.lock, untracked092, original plan/prompt and
  backend untracked scripts preserved; no new directories/worktrees/clones, pushes,
  merges, database/provider writes or runtime startup/jobs performed.

Documentation index:

- [Implementation and manual verification](DFOI-342-VERIFICATION.md)
- [Requirements supplement](DFOI-342-SRS-SUPPLEMENT.md)
- [Approved plan](DFOI-342-IMPLEMENTATION-PLAN.md) (pre-existing untracked document)
- [Workload continuation](DrFamilyOi-Jira-Workload.md)


6 November 2026 — Huy supplied a freshly run DFOI-342 global preview. Offline validation confirms the same exact keep/remove IDs: keep six groups/all four member links; remove one extra group and one invite; no orphan or residual over-six group. Saved supplied fingerprints and regenerated exact-ID atomic cleanup+095 reproducibly. No shared database operation or cleanup executed. Manual execution and post-verifier remain pending; AC7 quota remains blocked.


6 November 2026 — Huy supplied a SQL result screenshot matching the six reviewed retained group IDs, with people counts 1/1/1/3/3/1 (six hosts plus four member links). Observed final retained-group result only; earlier invariant-count and privilege result sets and explicit transaction completion are not visible. Full cleanup/095 verification is not yet claimed; request all violation counts zero and all unauthorized privilege booleans false before deployment/device acceptance. No agent database execution.


6 November 2026 — At Huy’s request, agent ran post-install structural verification inside explicit REPEATABLE READ READ ONLY (transaction_read_only=on). All six invariant counts are zero and all five unauthorized privilege checks false. Retained six group IDs and four membership IDs match the reviewed preview exactly; the reviewed extra group/invite are absent. Current shared state therefore confirms the reviewed cleanup targets and installed membership/capacity guards structurally. No agent migration/cleanup/data write performed. Receipt: scripts/family/dfoi342_applied_readonly_verification.json. Actual multi-session mutation/race tests, matching backend/mobile deployment and phone acceptance remain pending; AC7 quota remains blocked by374. This supersedes the earlier missing-first-two-result status, not the remaining acceptance gates.


6 November 2026 — Huy authorized live fixtures/API/emulator tests and publication. Completed69 live API/preservation/cleanup assertions (48 before cleanup) and15 emulator observations, including actual concurrent create/join/last-seat races, invite security, immediate leave/access revocation, disband and account switch. All11 dummy Auth identities/profiles and related data/sessions removed; original protected fingerprints unchanged and final read-only DB has50users/6groups/4links, zero conflicts/overcapacity. Emulator signed out; no migration/schema/config/job/deploy changes. Management30s polling resets scroll/confirmation (observed UX follow-up; product code unchanged in this test-only phase). AC7 quota blocked by374; physical provider/push untested. Evidence: docs/DFOI-342-LIVE-QA-2026-11-06.md and mobile scripts/family/dfoi342_live_qa_receipt.json.


6 November 2026 — Publication authorized by Huy completed. Opened ready-for-review PRs into dev: mobile https://github.com/drfamilyoi/drfamilyoi-mobile/pull/126 and backend https://github.com/drfamilyoi/drfamilyoi-backend/pull/66. Published implementation/QA checkpoints mobile210bc4285fe15f97301168f3764803b00f7aeb5b and backendb89bfd34a4f8e89d35a9486519e7e2163e6d5e6e; subsequent documentation checkpoint records these links. Connector returned404, so existing Git credential authentication was used for GitHub REST; no token was logged or persisted. No merge/deploy/Jira transition. All11test identities cleaned, emulator signed out, original unrelated files preserved.69live assertions/15emulator observations; management30s scroll/confirmation reset and374quota dependency disclosed in both PRs.


6 November 2026 — Fixed the DFOI-342 management30s refresh UX issue at Huy’s request. Screen-local cached snapshot/background revalidation preserves mounted scroll and consent for unchanged account/group/member IDs; changed identity/members or failed reads clear consent, account switches discard cache, old results ignored and slow polls coalesced. Mutations disabled while validating/failed; no persistent cache or migration/backend/quota change.27Flutter tests including6new regressions pass, scoped analysis clean, Android build PASS, actual emulator35s wait preserved checkbox bounds and enabled action. One dummy host/QR fixture cleaned and credentials erased; pre-existing protected fingerprints unchanged, emulator signed out. Fix goes to existing mobile PR126. Evidence: docs/DFOI-342-REFRESH-FIX-2026-11-06.md and scripts/family/dfoi342_refresh_qa_receipt.json. Earlier UX limitation superseded;374quota still blocked.
