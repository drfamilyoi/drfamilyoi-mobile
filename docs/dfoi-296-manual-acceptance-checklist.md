# DFOI-296 remaining manual checks — 21 October 2026

Use the rebuilt app and updated local backend. The original checklist below is retained for reference; consult the latest confirmed results before repeating checks.

## Latest confirmed results and deferred work

- User confirmed pharmacist review pagination/load-more and consistent ratings/review counts after reopening: PASS.
- User confirmed customer account switching: subscription, chats/history, appointments and unread state belong to the signed-in account. The later stale-data report was explicitly withdrawn as a user mistake; no account-isolation defect or code fix is claimed.
- Complaint submission is visible in admin according to the user. Admin complaint ordering is tracked separately in [DFOI-307](https://hungthinh16072005.atlassian.net/browse/DFOI-307), assigned to Thanh Dat Le in Sprint 5: LILO, oldest first and new complaints at the bottom. Admin status/response testing belongs to Dat and was skipped here.
- Automatic appointment-start notification testing was explicitly deferred by the user. The existing cron/deployment blocker remains unresolved; this is not a delivery PASS.
- Earlier confirmed sheet dismissal/drag animation, logout, login exit, profile core flow, booking loading/recovery and unread/quiet-screen checks remain PASS. Mixed scheduled/instant history variants and the unimplemented pharmacist history list are not newly accepted by these results.

1. **Sheet dismissal:** open Nhắn ngay, enter a question/note, swipe down on the handle, reopen and confirm the draft remains. While a request is sending, dismissal stays blocked. Open a pharmacist profile: Đóng and a downward handle swipe both close it, including while loading; long reviews still scroll.
2. **Unread counts and quiet screens:** from an active chat, send two pharmacist messages while the customer is on Dược sĩ. Mở chat shows2 without an incoming-message banner/sound. Enter chat to clear; leave and send another message to raise it again. Reverse roles on pharmacist Ca trực and Hàng đợi; confirm per-chat counts and no banner/sound there. Other tabs and background should receive normal alerts. End the consultation and confirm unread contribution disappears on both sides. Repeat on Android and iOS where available.
3. **Profile:** tap name and avatar; verify instant skeleton, real public details/experience, rating total and written reviews. Check missing/empty data and load-more if enough reviews exist. Stop the backend, retry/refresh, restart and recover. Confirm another account never inherits cached private state.078/079 presence was confirmed read-only; no new migration is required for these checks.
4. **Booking:** Đặt lịch opens immediately with the matching skeleton. Verify loaded dates/slots, pull refresh and draft preservation. Stop backend to see the clear connection error, restart and retry successfully.
5. **Join window and history:** keep the appointment page open across the allowed join boundary; it should enable without manual reload. Test recovery after a failed boundary read. Each recipient entering clears only their own appointment alert. Check mixed scheduled/instant upcoming/history ordering, no duplicates and correct read-only completed-session navigation. Before-window unavailability already passed.
6. **Complaint:** submit a synthetic test complaint and confirm its success/result; navigation alone was previously confirmed.

7. **Logout confirmation:** on both customer and pharmacist settings/profile, tap Đăng xuất. Hủy, Back and tapping outside keep the account signed in. Confirm Đăng xuất returns to login with no signed-in page reachable by Back. Pending/rejected pharmacist registration uses the same confirmation.

8. **One-time introduction:** finish/skip the slides, then try Back/swipe Back on login: slides must not return. Close and relaunch while signed out: go directly to login. Sign in/out and relaunch again: the introduction stays completed on that phone. Fresh app data should still show the slides once.

9. **Android login exit:** first system Back/swipe shows “Nhấn quay lại lần nữa để thoát ứng dụng.” and stays on login. Second within two seconds exits. Wait longer and Back prompts again. Keyboard Back should dismiss input first; returning from another screen/background starts a new exit window. Introduction must never return.

## Needs reminder deployment/routing first

**Automatic appointment-start notifications:** the last16:01 test failed because Supabase cron targeted the older Render backend and received401. Local backend changes alone do not update that cron target. After deploying the updated endpoint to the configured target (or explicitly arranging a local test target), create a future confirmed appointment, close/background both apps, check both notifications at scheduled start, and tap each to the correct appointment. Repeat a fully terminated launch separately. Minute scheduling/provider latency applies. This remains pending, not a delivery pass.

Existing request/message delivery, core request/chat/end/rating/retry flows, colors, family Gold/Free routing, rebuilt skeletons and pharmacist unread bubbles already have recorded user passes. Live worker/crash races and production timing remain separate engineering checks; teammate-owned voice/video acceptance is outside this text-consultation scope.

## 21 October join-window follow-up

Customer automatic unlock and same-room two-account join verified live. The pharmacist P47 stale-boundary defect was fixed and retested on the running emulator: automatic button appearance and successful entry PASS. Both emulators subsequently passed a90-second backend-unresponsive outage across the boundary: errors appeared, automatic recovery enabled joining without Retry/refresh, and both reached one session. This used JVM pause/resume rather than a full process restart or phone-radio outage; automated retry/resume/account/write-race checks pass. See [join-window verification](dfoi-296-join-window-verification.md).

## Scope correction

Huy excluded the subscription-expiry booking-warning check because it is not the agreed BR/function. It is not an acceptance blocker; no short-expiry fixture is required. This correction does not change eligibility logic or subscription data.
