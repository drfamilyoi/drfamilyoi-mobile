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
