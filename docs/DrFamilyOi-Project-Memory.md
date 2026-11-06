# DrFamilyOi Project Memory — repository continuation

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
