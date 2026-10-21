# PR87 integration — 21 October 2026

Merged resolved PR79 head `991eca8` (which contains dev `fda7baa`) into the overhaul. No PR is merged into dev by this operation.

- Notifications retain BOOKING_DUE recipient payloads and foreground quiet-screen behavior alongside BOOKING_CANCELLED role routing and subscription activated/expired/cancelled events.
- Pharmacist booking detail retains boundary/retry/account fencing and displays cancellation reasons as well as rejection reasons.
- Earnings retain cached successful content during failed refreshes.
- Family initial load, retry and refresh use dev's real multi-group list; cached display, selection and empty-state reset are preserved. Updated tests replace the obsolete boolean fixture with real group-list data.
- The booking-view conflict already resolved in PR79 merges automatically, retaining cancelled-booking history styling.

## Verification

- 80 tests passed across booking routing/loading/boundary, pharmacist pull refresh/earnings, customer cached tabs, quiet text/unread, attention and subscription flows.
- 52 additional tests passed across DFOI-300 destinations and call behavior, including the existing render case. These are separate focused runs, not a full-repository suite.
- Added/extended checks cover cancellation reason/no join, cached earnings after failed refresh, multiple family groups/selection, cached refresh and removal to an empty group list.
- Six-file scoped analysis passed. The broader analysis including legacy screens_profile.dart reports its existing unnecessary cast, async-context info and deprecated form-value info; no new analyzer errors. Whitespace and unresolved-conflict checks passed.
- No dependency/environment edits, migration execution, production deployment or new physical-device acceptance.

## Migration integration note

Dev contains `074_call_end_notice.sql`; the overhaul contains the distinct `074_consultation_attention.sql`. Both are preserved as existing files. Their duplicate numeric prefix requires migration ordering/naming review before a later deployment. This conflict resolution does not rename already-applied migrations or execute SQL.
