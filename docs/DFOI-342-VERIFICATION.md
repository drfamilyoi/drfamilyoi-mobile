# DFOI-342 implementation and manual acceptance

Prepared 5 November 2026. Local implementation only; no shared migration, cleanup,
fixture/API/job execution, deployment, publication or Jira transition performed.
Current Jira 342 is To Do; 373 and 374 remain To Do. Preserve its impediment flag.

## Local implementation

Mobile and backend use `feature/dfoi-342-single-family-group`, based respectively on
fresh `origin/dev` 8c0e6b2 and 347d89a. Neither includes unmerged 368/369 implementation.
Admin frontend remains unchanged. Unrelated local edits and untracked 092 remain.

095 introduces an internal occupancy primary key on user_id covering HOST and MEMBER,
with FK synchronization and one host per group. All family DML takes transaction
advisory lock (342,1) at statement entry; RPCs acquire it before row locks. This
deliberately serializes family writes globally, including account and group races,
for the current workload. Increasing throughput later requires a reviewed lock
strategy, not removing guards. Non-READ-COMMITTED DML fails closed to prevent stale
capacity snapshots. Unique constraints remain the last account-occupancy guard.
Old direct writes, helper-created groups, immutable identities, invite updates and
zero-argument disband cannot bypass the invariant. Pending invites reserve no seats.
QRs stay reusable; email tokens stay recipient-bound and one-use. Failed joins do
not consume invites. Expiry is checked against actual wall time after the lock.

`my_family_context` returns the caller's role, exact group, capacity and total people
including host. Mobile refresh rejects account changes and mixed group snapshots;
S11/S12/S52 refresh on resume/account change and every 30 seconds. Failed/loading
membership reads hide create. Full groups disable invites; server errors handle
stale screens. A host only disbands their exact group; a member confirms immediate
leave, including legacy leave-request writes. A generic host inbox notice records
departure. No delivery claim is made for push notices or background timers.

Caregiver access still derives from the existing relationship and group, with no
plan-size/group-count freeze. Removing the link revokes health/medication/RPC/storage
helpers and future missed-dose claims. Backend rechecks each claimed alert's current
membership/token before sending, failing closed on an error. Restrictive inbox RLS
hides old MISSED_DOSE content after departure. FCM delivery cannot be transactionally
recalled after acceptance by the external provider; new notifications contain generic
copy and open the current authorized family screen. Records previously seen on a
device cannot be made unseen. Existing consultation sessions are not terminated.

## Manual setup and cleanup — Huy only

1. Stop application writers and scheduled jobs for a controlled maintenance window;
   take an appropriate backup. Do not run backend startup/jobs as a verification step.
2. Run `scripts/family/dfoi342_preview.sql` with the SQL Editor's privileged read
   context. It explicitly uses READ ONLY. Review complete ID keep/remove sets,
   impacted accounts, conflicts, orphan/mismatch IDs, FK and trigger catalogs, and
   residual over-six groups. It scans globally, ordered by group created_at/id then
   relationship created_at/id, host first. It never matches names or transfers users.
3. The saved `dfoi342_reviewed_preview.json` is an observed preparation snapshot,
   **not an approval or applied-cleanup receipt**. It retains six of seven groups,
   keeps all four member links, removes group `ac7130e3-e74f-4c25-87f1-5c2d71b42610`
   and invite `a25c580d-7f7c-46fb-9f23-75ea235ff879`; no residual over-six group or
   orphan was found. These are exact global algorithm results. No account is removed.
   52 non-family public tables and Auth users are fingerprinted without exporting
   raw records. Writers since preview will correctly make this snapshot stale.
4. Save the newly reviewed JSON into that same existing file, then run offline:
   `python -B scripts/family/dfoi342_prepare_cleanup.py scripts/family/dfoi342_reviewed_preview.json`.
   This prepares `dfoi342_cleanup.sql`; it does not connect or execute anything.
   Review that SQL before Huy runs it. The generator refuses unknown cascade or
   trigger dependencies and refuses any residual over-six group. Such a group needs
   a separately scoped decision; no automatic truncation of its members is allowed.
5. Run the generated cleanup SQL **as one transaction**. It locks public tables,
   recomputes the entire preview, rejects changed fingerprints/catalogs/IDs,
   deletes only reviewed family IDs, checks protected public/Auth fingerprints,
   and installs 095 before COMMIT. Do not run a second standalone 095 afterward.
   If a check fails, ROLLBACK and regenerate/review; never weaken a fingerprint.
   After installation, replay aborts `ALREADY_INSTALLED` before any deletion.
6. 095 changes only family schema/guards and the two family capacity fields on
   subscription_packages (both become six). It does not implement 373's pricing,
   374's ledger, or 378 permissions. Existing 092, 093 and 094 are reserved by
   unmerged 368/369; 095 does not require or incorporate them. 073, 080 and 089 are
   prerequisites. Current hosted read-only inventory confirms they exist and
   confirms max_group_members/374's ledger are absent.
7. Run `scripts/family/dfoi342_verify.sql`: every violation count zero and every
   unauthorized privilege false. Compare retained IDs with the reviewed snapshot.
   Restore the scheduled jobs/writers only after checks. Deploy backend after SQL
   (it now calls family_alert_target); install the new mobile build after SQL.
   Neither action was executed here. Backend fails closed if the RPC is missing.

Cleanup has no automated notices side effects; communicate a precise generic notice
to each reviewed impacted account manually: "Nhóm gia đình bổ sung đã được gỡ theo
quy tắc một tài khoản, một nhóm. Tài khoản và dữ liệu sức khỏe của bạn được giữ. Mở
Gia đình để xem nhóm hiện tại." Do not include another person's health information.
Ordinary subsequent leave/removal creates a host inbox notice transactionally.

Rollback: a failed transaction changes nothing. After committed cleanup, discarded
group/invite links need the reviewed backup to restore; do not silently re-enroll
people or drop uniqueness while writers run. Subscription/health data is not restored
from guesses. Keep the new clients offline if SQL installation is rolled back.

## Isolated verification performed

- `node scripts/family/test095.mjs`: 54 actual in-memory PostgreSQL assertions;
  migration rerun, server totals, cross-role create/join/legacy/direct-write bypasses,
  host transfer, nonhost operations, QR/email security/retry/capacity, immediate leave,
  access/inbox revocation, seat release, exact disband, account and subscription/payment
  preservation, and invalid isolation mode. Uses an already installed PGlite package
  under build/attention-sql; no package install or database connection is needed.
- `node scripts/family/test342_cleanup.mjs`: 21 PostgreSQL assertions; deterministic
  cycles/timestamp ties/extra hosts, no transfer, cascade scope, changed-preview
  abort, preservation, atomic cleanup+095 and replay abort.
- Flutter focused suite: 21 tests passed across family_single_group, family_overview,
  family_invite_push and customer_tab_cache_refresh. Covers stale responses, loading/
  failures, hidden create, host/member menus, six-seat displays and existing regressions.
- Scoped Dart analysis: no errors/warnings; one pre-existing deprecated `value` use
  on the relationship dropdown. This is not whole-repository analysis.
- Backend focused suite: 70 tests passed across missed-dose (seven), family
  controller, inbox, coverage reader/service and subscription service/lifecycle.
  Includes skipping a departed caregiver, recheck failure and current token selection. Mock HTTP/FCM only; no running backend or shared database was invoked.

PGlite has one session. These results do **not** prove multi-connection race behavior,
hosted RLS/grants, actual migrations/cleanup, push delivery or device acceptance.

## Race/security matrix — manual, never agent-executed here

Use separate PostgreSQL sessions in a disposable user-managed database with reviewed
synthetic accounts, real migrations and no FCM/jobs. Record exact fixture IDs, use
`SET LOCAL ROLE authenticated` and `set_config('request.jwt.claim.sub', '<actor UUID>',true)`
inside transactions; never supply actor identity to a new public privileged RPC.
In session A begin the first operation without committing. Start B's competing
operation; B must wait on (342,1). Commit A, then inspect B and commit/rollback it.
Reverse order and repeat. A rollback must allow B to succeed where appropriate.

| Competing operations | Expected outcome after first commit |
|---|---|
| same account create/create | one group; other ALREADY_IN_GROUP |
| same account create/accept and accept/create | one occupancy across roles |
| same account accepts invites to different groups | exactly one member link; other ALREADY_IN_GROUP |
| 5/6 group, two different invitees accept | exactly one sixth seat; other GROUP_FULL; pending invite untouched |
| revoke/accept, both orders | revoke-first INVITE_INVALID; accept-first valid then revocation ends later use |
| exact disband/accept, both orders | delete-first invalid invite; join-first membership cascades away on disband |
| accept waits past expiry | rejected after lock using clock_timestamp; no link/consumption |
| remove/leave vs join/create | departing user can occupy one new group after deletion commits |
| direct INSERT/UPDATE and legacy default-group helper | same guards or permission failure; no identity/role transfer |
| repeatable-read family DML | FAMILY_REQUIRES_READ_COMMITTED, no mutation |

Also exercise malformed, missing, expired, revoked and wrong-recipient tokens;
email replay; reusable QR retry; existing-host and existing-member join; six people
on every plan; many pending invitations at 5/6; nonhost revoke/invite/disband;
relationship/group identity updates even as service_role; anonymous/helper/occupancy
privileges; DB/RPC/storage/medication reads after departure; claim-before-departure
notification recheck; and historical inbox hiding. Confirm own health/reminders remain.

## Phone checklist after manual installation

- Create from no membership: 1/6, then grow to 6/6 including host. Full invitation
  screens show capacity, no actionable issuance. Email/QR/link stale attempts fail.
- Host/member have no second create, crown, group-count upgrade or frozen-plan gate.
  Deep links into another group show the approved error and never leave silently.
- At 5/6 issue several invites; only one acceptance gets the last seat. Retry full,
  expired/revoked and wrong-recipient invitations. Return/resume refreshes state.
- Member confirms immediate leave; host receives generic inbox notice. On another
  device, old caregiver reads/medication edits and stale inbox alerts are denied.
- Host has no leave/transfer; exact disband explains lost shared benefits and data
  preservation. Accounts, own records, subscription and financial facts remain.
- Switch accounts while S11/S12/S52 reads or a confirmation is pending; no previous
  group's data/action persists. Leave/remove/disband during an in-flight refresh;
  return from background and retry after a network error. No false empty/create state.
- With 373/374 actually ready, separately verify host quota survives disband/recreate
  without grant/reset; departing members cannot spend old group balance and used
  calls are not returned. This quota acceptance is blocked today, not passed.

## Per-AC readiness

| AC | Local status | Remaining evidence |
|---|---|---|
| 1 | create implemented/tested | manual SQL + phone |
| 2 | cross-role uniqueness implemented/tested | multi-session race + hosted privileges |
| 3 | join rejection/copy implemented/tested | hosted + deep-link phone |
| 4 | six-person display/full guard implemented/tested | full invitation phone |
| 5 | serialized last seat implemented; sequential SQL test passes | actual two-session race pending |
| 6 | host exact disband/menu implemented/tested | phone confirmation |
| 7 | membership removal and subscription/financial preservation tested | **374 quota blocked**, live entitlements/phone pending |
| 8 | group-count creation/upgrade/freeze removed from active family flows | all-plan phone review |

DoD is not complete: cleanup/migration not applied, multi-session/device acceptance
pending, and AC7's actual quota dependency absent. No Jira flag/status changes.

Supabase changelog index and current [RLS guidance](https://supabase.com/docs/guides/database/postgres/row-level-security)
and [function security guidance](https://supabase.com/docs/guides/database/functions)
were reviewed. No CLI upgrade, hosted schema write or test query that mutates data
was performed.

## Local checkpoint commits

- Mobile SQL/cleanup: `fd4aba584c2e1a8bde53166114f8598aa693224a`.
- Mobile flows/tests: `4f61d00d5cd81425947681e9a84b783a2357113a`.
- Backend delivery guard: `8e26a973381cd55e5f55bece84159168e5e09f1a`.
- A following documentation checkpoint records repository memory/workload and this index.


6 November 2026 — At Huy’s request, agent ran post-install structural verification inside explicit REPEATABLE READ READ ONLY (transaction_read_only=on). All six invariant counts are zero and all five unauthorized privilege checks false. Retained six group IDs and four membership IDs match the reviewed preview exactly; the reviewed extra group/invite are absent. Current shared state therefore confirms the reviewed cleanup targets and installed membership/capacity guards structurally. No agent migration/cleanup/data write performed. Receipt: scripts/family/dfoi342_applied_readonly_verification.json. Actual multi-session mutation/race tests, matching backend/mobile deployment and phone acceptance remain pending; AC7 quota remains blocked by374. This supersedes the earlier missing-first-two-result status, not the remaining acceptance gates.


## 6 November live acceptance update

[Actual live API/emulator results and cleanup](DFOI-342-LIVE-QA-2026-11-06.md) supersede earlier pending live-race/emulator statuses.69 live assertions/15emulator observations passed; all11fixtures removed. AC7 quota remains blocked. Observed30s management scroll/confirmation reset is disclosed for follow-up. No migrations executed in this test-only follow-up.


## Management refresh issue resolved — 6 November follow-up

[Background refresh fix and actual verification](DFOI-342-REFRESH-FIX-2026-11-06.md) supersede the earlier scroll/confirmation-reset limitation.27Flutter tests, clean scoped analysis, debug build and real35s emulator verification passed. Account/group/member changes invalidate stale consent; routine polling preserves context. No migration/quota/backend change.
