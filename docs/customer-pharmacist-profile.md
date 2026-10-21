# Customer pharmacist profile

20 October2026. Implementation ready for review; migration079 and rebuilt-device acceptance pending.

## Product and business rules

Tapping either a pharmacist name or avatar in the customer directory opens a90%-height profile sheet immediately. Data loads after opening with a matching avatar/name/stats/bio/detail/review skeleton. Pull refresh uses the same skeleton; errors have a retry action. Review pages load20 entries at a time and retain previous entries if a later page fails.

Checked supplied Reports1/2/3, especially Report3 section3.6.6 and BR36. They define completed-session-only rating/comment submission and rating-average/count aggregation. The use-case actors describe pharmacist review access, but there is no explicit rule prohibiting a customer review view. Huy explicitly requested checking BRs then showing both stars/comments if not prohibited. This implementation adds customer-facing access; it does not reinterpret the existing pharmacist-only reviews endpoint as public.

Profile fields: name, avatar, bio, specialties, years experience, workplace, languages, current duty state and approved status. Reputation includes average/count,1-5-star distribution and newest-first anonymous-author written reviews/dates. Missing bio/workplace/languages and no-review states are explicit. No fabricated details or ratings.

## Data boundary

Dedicated GET `/api/v1/consultations/pharmacists/{id}?offset=0` uses a verified JWT actor and dedicated service-only `consultation_profile_api` RPC. SQL allows live customer-role accounts and approved/non-suspended/non-deleted pharmacists, including off-duty pharmacists. Completed sessions with valid ratings only. Explicit backend DTOs and SQL projections omit patient identities, session IDs, consultation topics/notes/chat, phone/email, banking, credential documents and suspension reasons. Written feedback is shown as submitted, with its author identity withheld; content is not automatically redacted or rewritten.

The existing private pharmacist review/history endpoints and all write operations are unchanged. Profile reads do not require Gold coverage and do not start/book a consultation. Account switches clear loaded profile data and stale async responses are ignored.

## Manual activation

Workspace AGENTS.md requires migrations to remain Huy-manual; the agent has not applied079 live. Run `migrations/079_customer_pharmacist_profile.sql` in Supabase SQL Editor after the existing consultation schema is installed. It adds only the dedicated read RPC and service-only grant, preserving existing data/functions. Restart local backend with the new endpoint and rebuild mobile. Render is not required for local profile testing. Existing078 remains the separate directory-experience update.

## Verification

47 mobile profile/hub/loading tests PASS,19 backend controller/repository tests PASS and28 offline exact079 SQL assertions PASS. Five-file scoped analyzer and whitespace checks clean. Offline verification covers repeat application, role/account refusal, approved/suspended/off-duty target states, valid completed reviews only,20+2 pagination, average/histogram/empty state and grants. Public JSON sentinel checks confirm no selected private fixture fields/IDs are returned. Mobile covers both entry taps, immediate skeleton, HTTP auth/path, retry, pagination failure/recovery, empty reviews, stale-account/closed-sheet fencing and360px/1.3scale renders reviewed visually.

Device checks still required: name/avatar taps, real profile/avatar and reviews, close/scroll/pull refresh, offline/retry, multiple review pages, and account switching. No live writes/fixture changes, push, deployment or PR update performed for this feature.

Publication verification:172 scoped mobile tests,46 backend tests and96 offline SQL assertions PASS;19-file scoped Dart analysis and staged whitespace/credential-pattern checks clean. These scoped results include overlapping earlier checks and are not a full-repository test claim.

## 21 October follow-up

The profile uses a green Đóng text action. Both the profile and instant-request sheets have a 40px handle drag target; dragging down dismisses an idle sheet. Request submission blocks dismissal, and reopening an idle request restores its draft. A read-only live check confirmed078/079 installed; the agent did not apply schema changes. Latest follow-up regression:73 focused mobile tests PASS, including handle dismissal, busy-write guard, stale profile responses, customer unread bubble and foreground message suppression. Final phone checks remain pending.

### Finger-following sheet drag

The shared handle drives the actual modal route animation, moving the sheet background and content together with the finger. Releasing after25% of sheet height, or a downward fling of600px/s, dismisses through the existing guarded callback; shorter/cancelled drags ease back. Request submission disables movement/dismissal. The user confirmed the preceding swipe-close behavior; this interactive motion still needs rebuilt-phone acceptance.44 focused gesture/request/profile tests PASS, including one-to-one movement, settle-back and blocked movement.
