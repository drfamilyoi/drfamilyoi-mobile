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
