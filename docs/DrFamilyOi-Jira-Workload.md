# DrFamilyOi Jira Workload — repository continuation

5 November2026: DFOI-368 coding/offline checks done and task branches pushed/verified (mobile1847034/backendf187265). Manual092/database/phone matrix pending, including one rating-cache discrepancy investigation. No Jira transition/reassignment.

DFOI-369 coding/offline checks done independently from current origin/dev, feature/dfoi-369-pharmacist-ranking. 72 Flutter tests,37 backend tests,43 isolated PostgreSQL assertions and scoped analysis pass. Manual093 setup/write-fixture/concurrent-instance/device matrix pending. Huy runs all shared database changes/tests and phone acceptance. No dependency on368 code/092 or deferred173/322/332/333; do not restore lifecycle work. No355 dependency. No merge/deploy/Jira field changes authorized or performed.

Handoff/index: DFOI-369-handoff.md; DFOI-369-SRS-supplement.md; DrFamilyOi-Project-Memory.md. Older Downloads-level memory intentionally untouched under Huy’s latest three-folder-only constraint.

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
# Jira workload — repository continuation

5 November 2026: DFOI-368 coding and scoped offline checks complete; manual 092 setup, rating-cache discrepancy investigation (1 row), database behavior matrix and device acceptance pending. No Jira transition/reassignment. Huy owns manual verification. DFOI-369 has not started; awaits verified 368 pushes. No dependency on deferred lifecycle tickets or DFOI-355. See DFOI-368-handoff.md and DrFamilyOi-Project-Memory.md for evidence.
# Workload — repository continuation

5 November 2026, Trần Minh Huy. Global Downloads workload was read and is unchanged
under the user's stricter repository-only write boundary.

DFOI-342 remains Jira To Do/impeded; no transition, flag, priority or ownership change.
Current scope replaces all Free-two-group/crown rules: one group across host/member
roles, six people including host, immediate member leave, host exact disband only.

Local implementation and isolated checks prepared for AC1–4/6/8. AC5's serialized
acceptance implementation/sequential assertions pass; actual two-session race and
hosted privileges remain pending. AC7 preserves account/subscription/payment records
and removes memberships, but actual remaining-call ownership/spending/no-refund
acceptance is **blocked by DFOI-374**, still To Do. DFOI-373 is also To Do; 095 adds
only the compatible six-seat column/guard, not pricing/plan redesign. 378 permissions
and deferred lifecycle work are out of scope. 206 Done confirms immediate leave.

DoD incomplete until Huy applies reviewed atomic cleanup+095, verifies hosted
invariants and races, deploys matching backend/mobile, performs phone acceptance,
and supplies compatible quota dependencies. See [per-AC status and checklist](DFOI-342-VERIFICATION.md).


6 November 2026 — Huy supplied a freshly run DFOI-342 global preview. Offline validation confirms the same exact keep/remove IDs: keep six groups/all four member links; remove one extra group and one invite; no orphan or residual over-six group. Saved supplied fingerprints and regenerated exact-ID atomic cleanup+095 reproducibly. No shared database operation or cleanup executed. Manual execution and post-verifier remain pending; AC7 quota remains blocked.


6 November 2026 — Huy supplied a SQL result screenshot matching the six reviewed retained group IDs, with people counts 1/1/1/3/3/1 (six hosts plus four member links). Observed final retained-group result only; earlier invariant-count and privilege result sets and explicit transaction completion are not visible. Full cleanup/095 verification is not yet claimed; request all violation counts zero and all unauthorized privilege booleans false before deployment/device acceptance. No agent database execution.


6 November 2026 — At Huy’s request, agent ran post-install structural verification inside explicit REPEATABLE READ READ ONLY (transaction_read_only=on). All six invariant counts are zero and all five unauthorized privilege checks false. Retained six group IDs and four membership IDs match the reviewed preview exactly; the reviewed extra group/invite are absent. Current shared state therefore confirms the reviewed cleanup targets and installed membership/capacity guards structurally. No agent migration/cleanup/data write performed. Receipt: scripts/family/dfoi342_applied_readonly_verification.json. Actual multi-session mutation/race tests, matching backend/mobile deployment and phone acceptance remain pending; AC7 quota remains blocked by374. This supersedes the earlier missing-first-two-result status, not the remaining acceptance gates.


6 November 2026 — Huy authorized live fixtures/API/emulator tests and publication. Completed69 live API/preservation/cleanup assertions (48 before cleanup) and15 emulator observations, including actual concurrent create/join/last-seat races, invite security, immediate leave/access revocation, disband and account switch. All11 dummy Auth identities/profiles and related data/sessions removed; original protected fingerprints unchanged and final read-only DB has50users/6groups/4links, zero conflicts/overcapacity. Emulator signed out; no migration/schema/config/job/deploy changes. Management30s polling resets scroll/confirmation (observed UX follow-up; product code unchanged in this test-only phase). AC7 quota blocked by374; physical provider/push untested. Evidence: docs/DFOI-342-LIVE-QA-2026-11-06.md and mobile scripts/family/dfoi342_live_qa_receipt.json.


6 November 2026 — Publication authorized by Huy completed. Opened ready-for-review PRs into dev: mobile https://github.com/drfamilyoi/drfamilyoi-mobile/pull/126 and backend https://github.com/drfamilyoi/drfamilyoi-backend/pull/66. Published implementation/QA checkpoints mobile210bc4285fe15f97301168f3764803b00f7aeb5b and backendb89bfd34a4f8e89d35a9486519e7e2163e6d5e6e; subsequent documentation checkpoint records these links. Connector returned404, so existing Git credential authentication was used for GitHub REST; no token was logged or persisted. No merge/deploy/Jira transition. All11test identities cleaned, emulator signed out, original unrelated files preserved.69live assertions/15emulator observations; management30s scroll/confirmation reset and374quota dependency disclosed in both PRs.


6 November 2026 — Fixed the DFOI-342 management30s refresh UX issue at Huy’s request. Screen-local cached snapshot/background revalidation preserves mounted scroll and consent for unchanged account/group/member IDs; changed identity/members or failed reads clear consent, account switches discard cache, old results ignored and slow polls coalesced. Mutations disabled while validating/failed; no persistent cache or migration/backend/quota change.27Flutter tests including6new regressions pass, scoped analysis clean, Android build PASS, actual emulator35s wait preserved checkbox bounds and enabled action. One dummy host/QR fixture cleaned and credentials erased; pre-existing protected fingerprints unchanged, emulator signed out. Fix goes to existing mobile PR126. Evidence: docs/DFOI-342-REFRESH-FIX-2026-11-06.md and scripts/family/dfoi342_refresh_qa_receipt.json. Earlier UX limitation superseded;374quota still blocked.
