# DFOI-368 — My Reviews

5 November 2026. Branch `feature/dfoi-368-my-reviews`, based on mobile origin/dev `8c0e6b2`, backend `347d89a`.

Extends P27 and its existing own-review API. Filters execute before paging; summary always covers all valid ratings. Rating and menu entry points return to refreshed profile data. Cards use first names, feedback fallback and safe Vietnamese relative dates. Refresh/filter/account generations reject stale responses, deduplicate sessions, and retain loaded cards on page errors.

The exact reviewed-session endpoint checks the authenticated pharmacist, session ownership, COMPLETED state and existing valid rating in SQL. History has paged text/attachment summaries, call summaries and the own saved note. It never opens the active chat, EMR, note editor or a call room. Existing completion checks continue to reject messaging/calls/note writes server-side. Complaint APIs/permissions are unchanged.

## Manual setup — PENDING

1. Use existing prerequisites through 085 (plus your existing later feature migrations). Do not reapply old 065/backfill or reverted lifecycle migrations. Read the consistency query in `scripts/reviews/verify092.sql` first; investigate any differences before calling header agreement accepted. No backfill is included.
2. Apply `migrations/092_my_reviews.sql` manually in Supabase SQL editor. It is transactional, rerunnable and service-role-only. The original three-argument RPC remains compatible; no overload ambiguity.
3. Run `scripts/reviews/verify092.sql` manually. Use a dedicated synthetic pharmacist with >20 mixed reviews for API/device tests. Do not put credentials or patient details into logs/screenshots.
4. Run the backend ticket branch only after setup; then run the matching mobile branch. No new environment setting is required. Deploy/merge is a separate decision.

Rollback: return mobile/backend to the prior revision first. The additive filtered/history RPCs may remain. To fully remove, restore only the previous three-argument `pharmacist_reviews` definition from 065, then drop `pharmacist_review_history(uuid,uuid,bigint)` and `pharmacist_reviews_filtered(uuid,int,int,int,int)`. Do not run the entire 065 migration.

## Phone checklist — PENDING

- Tap profile rating, duty rating and menu; title is Đánh giá của tôi. Refresh and compare all-review average/count/histogram with profile.
- Exercise all five chips with >20 mixed ratings; summary unchanged, ≤2 includes 1 and 2, newest first with deterministic ties. Scroll through end, pull refresh, change filters quickly.
- Empty account, no matches, first-load error/retry, page error/retry retaining cards, offline reconnect, switch/logout during requests, small screen and large text.
- Open a rated session older than the latest 50. View chat (including >50 messages), calls and note. There must be no messaging, call, EMR or editing action. Another pharmacist/non-pharmacist must receive 403. Direct writes on the completed session must still fail. Existing complaint flow remains available under its own permissions.

## Verification evidence

Hosted read-only consistency result: **1 cached pharmacist rating discrepancy**, **0 invalid ratings**. Investigate manually before accepting profile/summary agreement; no backfill executed.

Executed: read-only inspection of hosted function signatures/definitions and relevant columns using explicit READ ONLY transactions; no writes/startup/fixtures. PostgreSQL and PL/pgSQL syntax parsed offline with pglast. No local PostgreSQL server was available (Docker engine unavailable); syntax parsing is not runtime verification.

Automated results and commit/push evidence are recorded in `DrFamilyOi-Project-Memory.md` and `DrFamilyOi-Jira-Workload.md` in this docs folder. Hosted migration, synthetic SQL/API scenarios and phone acceptance remain pending.

Workspace constraint: Huy now requires all writes in the three original repository folders. Project memory/workload continuation is stored here instead of updating the older Downloads-level files.
