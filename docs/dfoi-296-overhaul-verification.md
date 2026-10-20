# DFOI-296 consultation overhaul — verification, 20 October 2026

This supplements the [initial fix verification](dfoi-296-fix-verification.md) and covers the subsequent mobile fixes and UX additions. The initial verification remains historical evidence, not a claim that every later revision received the same device/build checks.

## Changes included

- Restore authoritative patient hub status after accepted-request/chat navigation returns, including when route-observer callbacks are absent. Clear obsolete topic/note validation errors as input becomes valid. Protect bottom navigation and booking submission from Android gesture-area overlap.
- Disable pharmacist message sending for empty/whitespace-only input. Refine rating skip/complaint actions: larger labels, one row, wider complaint area, right alignment and no underline. Preserve read-only completion/rating state and existing complaint navigation.
- Open the request sheet immediately, with form-shaped skeletons and an avatar spinner during authorization/reconciliation, retry feedback, and a 280ms eased transition that respects reduced motion. Align Close with the form heading. Clear a successfully submitted draft before opening waiting; retain unfinished/failed drafts.
- Add a shared 30-second same-account/same-pharmacist cooldown after successful cancellation or observed rejection. Repeated reads of the same rejection do not restart the timer. Keep the countdown and requested Vietnamese warning. Other pharmacists and booking remain available. This is in-memory UX protection, resets on process restart and is not server-enforced rate limiting.
- Add authenticated, paginated pending counts to Hàng đợi and Ca trực. Remove the redundant blue queue link. Show the duty shortcut only for a known positive pending count, with red quantity and Đang chờ… copy. Duty count uses the queue controller's notification/reconnect updates and five-second fallback instead of waiting for the general page refresh.
- Retain visited pharmacist/customer tabs, drafts, filters and scroll position. Quietly refresh visible cached data on reveal/resume and scheduled refresh; stop hidden/background/covered work and reject obsolete account results. Customer AI refresh reloads history without submitting a prompt or discarding unsent input; daily-tip caching retains its existing policy.
- Add full-page pull-to-refresh, including app-controlled header, blank-body and bottom-bar regions. Refresh the active tab and share in-flight work. Add animated pharmacist PageView swipes matching customer navigation, retain one stationary bottom bar and remove navigation-text underlines.
- Start independent consultation directory/pending/active reads concurrently and skip overlapping poll ticks. Consultation GET/eligibility reads use a 12-second per-request timeout; POST remains 40 seconds, with uncertain-write protection and no automatic replay. This is not a total screen deadline or a deployed-latency guarantee; booking/legacy transports are unchanged.
- Add recovery-list row skeletons/spinner and the same smooth transition. Keep the reload action right of Chọn dược sĩ khác; support pull-to-refresh without duplicate loads. Preserve question/notes, account ownership and explicit submission when selecting another on-duty pharmacist.
- Restyle the patient Dược sĩ hub to the supplied reference: compact Gold coverage/remaining-days/details strip, active consultation card with start time and chat action, calendar appointment/history row, real on-duty count, rounded pharmacist cards with status dots/badges, ratings/newcomer text and message/calendar icons. Adapt long names/large text without changing shared bottom navigation.

- Add a layout-matching first-load skeleton to the patient Dược sĩ hub (subscription strip, appointment summary, filters and pharmacist cards), with a top-center green spinner and a reduced-motion-aware 280ms crossfade. Cached successful content stays visible during refresh. Match the recovery selector's top-center spinner; request-form loading remains unchanged as requested.
- Color the actual membership badge GOLD gold, FAMILY brown and FREE grey using existing subscription catalog/period reads independently of consultation eligibility. Unknown/error states never masquerade as Free; retain the last successful membership during refresh failures and discard obsolete account/read results. Bound display-only plan reads to 12 seconds without changing access rules or granting FAMILY Gold consultation rights.

The branch also includes the consultation prerequisites from PR #82: DFOI-300 history/booking/rating destinations, DFOI-297 hub/request form, DFOI-298 waiting/recovery and DFOI-299 patient chat UX. Those prerequisites remain subject to their own verification notes.

## Automated verification

- Initial fix: 252 consultation tests passed, scoped analysis/whitespace checks passed and Android debug APK built. Two-emulator real-backend navigation/validation/safe-area/coverage-expiry retest passed, as documented in the initial report. Its disposable fixtures were cleaned.
- During followups: recorded passing targeted runs cover request/sheet/recovery (74), tab caching/customer refresh (146 distinct cases across recorded runs), consultation loading/transport/controller checks (117 plus the added concurrent-read case and 21 chat cases), additional regression coverage (110), rejection cooldown/waiting/queue (67), recovery loading (43), duty counts/tab/pull/queue (63) and recovery header/refresh (48). These runs overlap; their counts must not be added into a unique-test total.
- Latest publication check: **97 tests passed**, zero failures/skips, across `dfoi_297_test`, `dfoi_296_fixes_test`, `consultation_test`, `consultation_request_cooldown_test`, `pharmacist_tab_cache_test`, `pharmacist_pull_refresh_test`, `customer_tab_cache_refresh_test`, `consultation_queue_count_test`, `consultation_recovery_loading_test` and `consultation_hub_loading_test`.
- Latest hub/recovery source and hub-loading test analysis: no issues. Five additional tests cover skeleton transition/cached refresh, GOLD/FAMILY/FREE colors, unchanged access rules, unknown-plan loading and failed-refresh cache preservation. Whitespace check passed. Normal/1.3x text renders were inspected; generated render churn was excluded. Updated a legacy filter selector to distinguish the filter's Tất cả from the new history action with the same label.
- The initial agent-run Android build predates the hub visual changes; the user subsequently rebuilt the app and manually confirmed the latest hub, skeleton loading and membership colors work. No full-repository clean analyzer claim: previously identified legacy profile/medication findings remain outside this scope. Credential-dependent live suites are not included in the latest 97-test run.

## Manual results confirmed

- Confirmed-booking join and two-way chat; empty/whitespace send guard.
- End consultation, read-only conversation and end of consultation-scoped health-record access; rating/skip and persisted rating visibility. Complaint navigation/back checked; complaint submission not separately confirmed.
- Validation clears on valid input; new successful requests do not reuse the prior submitted draft; request loading recovered and behaved normally after the transport/controller fix.
- Cancel confirmation and 30-second cooldown; pharmacist rejection reaches the patient, rejection cooldown works and terminal request disappears from the relevant hub/queue/counts.
- Expiry screen and removal on both sides. Only exact synthetic request timestamps were aged to leave 30 seconds for testing; the global **15-minute expiry rule never changed**.
- Expired-request recovery to another on-duty pharmacist retains question/notes; explicit resubmission appears once on the destination pharmacist phone.
- User confirmed background notification delivery and that tapping the notification opens the app. These checks PASS. This is related backend verification, not a Firebase fix contained in this mobile PR.

- Manual hub/skeleton/color testing PASS: the user rebuilt the app and confirmed these changes work, explicitly noting the skeleton works well. All three GOLD/FAMILY/FREE colors and the subscription purchase screen's matching current plan were explicitly confirmed. This confirms the tested build/setup; other physical devices/iOS remain outside that evidence.

- Coverage manual PASS: user confirmed a family-shared Gold patient can open the request form and a Free patient is directed to the plan screen.

## Pending / limitations

- Live voice/video calls are not passed. The local backend lacks ZEGO_APP_ID/ZEGO_SERVER_SECRET and returns calling-disabled feedback. User delegated provider/device testing to a teammate; microphone/camera, media quality, acceptance/rejection/hang-up and native/background behavior remain unverified end-to-end.
- Notification delivery and tap-to-open are confirmed. Opening the exact associated request/chat and launching from a fully terminated process were not separately confirmed. Physical Android devices and iOS acceptance remain pending; emulator observations are not physical-device evidence.
- Server-enforced cooldown/anti-abuse, concurrent database races, production deployment/latency and a complete final Jira acceptance review were not verified. No broad DFOI-296 completion claim.
- No migration, schema/RLS change, deployment or merge is included. The seven retained consultation dummy accounts (including all three test pharmacists) and their related data were removed after identity/session guards; 23 cleanup categories verified zero. The three replacement customer color-check accounts (GOLD/FAMILY/FREE) were also removed after the user confirmed all three badge colors and the subscription purchase screen showed the correct current plan. Their Auth identities/sessions/tokens, public users, subscriptions and payments were verified absent; no credentials are committed. Two synthetic zero-value payment records fund seven-day test plan periods, with no payment-provider call or charge.

## Related backend work and merge dependencies

- Background Firebase delivery was blocked by loading literal `.env` JSON/PEM through Java-properties escaping; values themselves were valid. Backend `feature/notification-fix` commit `d46aab0` adds the literal environment loader, registration/config, sanitized diagnostics and tests. Followup `9c0d4f0` replaces invalid generated DTO constructors. Neither backend change is part of this mobile diff.
- Backend evidence: 20 notification/config tests passed; the recorded full suite passed 419/422 with three pre-existing admin-review test failures reproduced on the baseline. Constructor followup passed 34 targeted tests plus startup/health HTTP 200. No production deployment claimed.
- At review time, mobile PR #82 remains open/unmerged. PR #87 is conflicted with current `dev` in `lib/pharmacist/screens/earnings.dart`, `lib/prototype/screens/screens_profile.dart` and `lib/screens/consultation/booking_views.dart`. No merge or conflict resolution was performed as part of this documentation/publication task.
- Working branch: `overhaul-fix-dfoi-296`. The old remote `fix/dfoi-296` is retained at the same published commit so existing PR #87 remains open; its head cannot be retargeted to a different branch through a normal PR edit.
