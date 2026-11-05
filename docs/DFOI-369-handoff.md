> Current status: Huy applied 092/093/094; live API/emulator/snapshot verification passed and fixtures were cleaned. The earlier cached-rating warning was a false positive. See DFOI-092-093-Verification-2026-11-05.md for the superseding acceptance record and remaining provider/physical-phone limits. Older pending statements below describe the original handoff.

# DFOI-369 — ranked pharmacist directory

5 November 2026. Independent branch `feature/dfoi-369-pharmacist-ranking` from freshly fetched origin/dev: mobile `8c0e6b2`, backend `347d89a`. DFOI-368 was already pushed and remote tips verified before this ticket began: mobile `1847034`, backend `f187265`. No 368 code or migration is included here; 093 deliberately avoids its unmerged 092 number.

## Manual setup order — PENDING

1. Confirm existing consultation schema through 085 and negotiated-fee prerequisites 086/090. The live schema was inspected READ ONLY; years_experience and canonical ratings already exist. Do not apply reverted lifecycle migrations or rerun historical backfills. Investigate the one existing cached-profile rating discrepancy found in the 368 audit; no automatic backfill is included.
2. Apply **only** `migrations/093_ranked_directory.sql` manually. It is transactional and rerunnable. It creates private, RLS-protected snapshot/ordinal/cursor tables and service-role-only ranked/cleanup RPCs. No change to request_api or shared UUID/session/pending parsing is required. It does not depend on 092.
3. Run `scripts/consultations/verify093-manual.sql` manually after filling and confirming dedicated synthetic actor/pharmacist UUIDs. This is a WRITE test with rollback, not read-only inspection. Never substitute real users. The included grant check is read-only. Create needed synthetic mixed-review fixtures manually first.
4. Configure periodic bounded cleanup manually if desired: `select public.cleanup_directory_snapshots(100);` every five minutes through your existing trusted database scheduler. The function clamps batches to 100 and deletes only expired snapshots with cascaded minimal metadata. Every new snapshot also cleans up to 20 expired snapshots and enforces the three-per-actor bound. Repeat bounded batches if a legacy backlog remains. No scheduler/configuration has been installed by the agent.
5. Run/deploy the matching backend **after** 093, then release the matching mobile. Merge/deployment remains a separate authorized action. No new secret/env setting. New clients fail clearly if ranking support is absent; old clients retain legacy directory behavior.

Rollback: return mobile/backend first. Stop any manually configured cleanup schedule. Revoke/drop `public.consultation_ranked_directory_api(text,uuid,jsonb)` and `public.cleanup_directory_snapshots(int)`, then drop `dfoi_consultation.directory_cursors`, `directory_snapshot_items`, `directory_snapshots`, and helpers `directory_eligible()` / `directory_score(numeric,bigint,numeric,int)`. These contain only browse metadata. Do not touch consultation, fee, request, notification or call objects.

## Executed offline checks

- `node scripts/consultations/test093.mjs`: 43 embedded PostgreSQL assertions on a minimal synthetic schema. Actual migration applied twice. Formula with null/negative/zero/10/>10 years and v=0/1/200; independent order oracle; weighted C and fallback; on-duty/count/actual-years/UUID ties; four pages; mutable inputs with frozen order; eligibility removal; refreshed restored eligibility; actor/query/version/malformed/expired cursors; per-actor bound; bounded cleanup; grants; database dump/restart cursor reuse. This is isolated local PostgreSQL, not hosted Supabase or simultaneous multi-instance concurrency.
- Reproduce offline runtime installation inside the repository: `npm install --prefix .git/dfoi-sql-runtime --no-save --package-lock=false @electric-sql/pglite@0.5.15`, then the node command above. No application dependency added.
- Flutter and backend final automated counts are in the local documentation continuation files. SQL/manual script grammar parsed. No shared database writes, snapshots, fixtures, startup, jobs or cleanup executed.

## Phone/live matrix — PENDING

- At least two pages: on-duty priority, weighted ranking, all ties; preserve server order through filters. Zero reviews Mới, actual known experience, unknown experience honest, negotiated fee intact.
- During browsing change fixture ratings/duty/experience: order stable; current badges/fees may change. Background polling, route return and reconnection must not rerank. Pull refresh must rerank.
- Suspend/delete/unapprove one fixture: it disappears from old snapshot; pagination skips the hole without repeats or missed unchanged IDs. Newly eligible fixture appears after refresh.
- Wrong account, malformed cursor, wrong page size/version, expiry at 15 minutes: refuse safely; expiry offers one explicit refresh path. Verify bounds and cleanup/grants on hosted PostgreSQL and two backend instances; dump/restart offline testing is not multi-instance acceptance.
- Directory failure/expiry must not hide active/pending consultations or break their UUID cursors. Continue requests/payment with current availability/fees; rejected/off-duty pharmacist cannot be booked from old snapshot membership. Existing negotiated-fee and multi-device call flows must pass on actual phones.
- No Huy-reported new manual results exist for these tickets yet. No Jira transition/reassignment, merge or deployment performed.

Requirements source and exact engineering bounds: `DFOI-369-SRS-supplement.md`.
