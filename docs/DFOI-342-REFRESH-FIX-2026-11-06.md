# Family management background refresh fix — 6 November 2026

Resolved the scroll/confirmation reset observed during DFOI-342 live QA. S52 keeps
its last successful in-memory snapshot mounted while polling in the background.
The scrollable is keyed by account, group and role; routine refresh does not replace
it with a loading page. Confirmation survives unchanged account/group/member IDs.
Changing those IDs or a failed revalidation clears consent. Account changes discard
the previous snapshot immediately; late older requests are ignored. Slow routine
reads are coalesced, while membership/account events can supersede an in-flight read.

Cached data never grants authority. Mutating controls are disabled while refreshing
or after an error; an error displays retry while retaining context. Successful retry
requires a new confirmation. Existing exact-ID RPC/RLS authorization remains in place.
The cache is screen-local memory, not a persistent copy, and polling remains enabled.
No migration, backend runtime change or subscription/quota change is involved.

Validation actually completed:

- Six new widget regressions: real30s polling preserves scrollable identity/offset and
  consent, slow reads coalesce, changed group resets view/consent, replaced member IDs
  require fresh consent, failure/retry keeps context with actions disabled, account
  switch discards old context and ignores late results, and initial-read retry.
  These scenarios are grouped into six tests; total family regression suite27passes.
- Scoped Dart analysis: no issues. Android debug build succeeds (existing Flutter/
  Kotlin migration warnings remain unrelated).
- Installed the matching debug build on the running emulator. With one disposable
  host and QR invitation, scrolled to confirmation, checked it, waited35seconds across
  actual polling, and verified identical checkbox bounds [100,2082][991,2135] before/
  after and the disband action still enabled. No disband was triggered by that check.
- Signed out and removed the exact dummy account/group/invite, devices, notifications
  and all associated test rows; cleanup checks pass and credentials were erased.
  Pre-existing users/health/medications/subscriptions/payments fingerprint unchanged.
  Updated app remains installed and signed out; existing backend remains running.

Machine receipt: `scripts/family/dfoi342_refresh_qa_receipt.json`.
This supersedes the earlier documented management-refresh UX limitation in PR126.
The DFOI-374 quota dependency and physical-device/provider limitations remain.
