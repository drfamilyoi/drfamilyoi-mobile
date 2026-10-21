# Appointment join-window verification — 21 October 2026

## Live result

Used the two existing logged-in Android emulators with their configured backend, plus scoped Supabase fixtures. No schema/configuration/deployment changes or backend restart.

Initial08:37 confirmed test appointment: both roles blocked before08:32. Customer My Consultations stayed open across the boundary and automatically enabled Vào phiên (observed by08:32:26ICT). Customer entered08:32:36.876. Pharmacist P47 stayed stale; reopening exposed the button and pharmacist entered08:34:00.834. Supabase verified exactly one ACTIVE session, matching participants and separate entry receipts. This isolated a client-side P47 refresh defect.

After loading the fix into the running pharmacist emulator, a second08:50 confirmed appointment opened at08:45. P47 was opened before the boundary and left untouched; Vào phiên appeared automatically (observed by08:45:17ICT). Tapping it opened the correct room; Supabase verified ACTIVE status, matching participants and pharmacist entry receipt08:45:29.996. Automatic pharmacist unlock and join PASS on this emulator.

Both appointments were directly prepared CONFIRMED fixtures; this run does not establish booking submission/acceptance, exact sub-second latency, or appointment-start push delivery. Fixtures and generated sessions/dependencies were removed with exact account/topic/ID guards. Nine dependent categories verified zero after each run; original test accounts retained. No messages, calls, clinical content, payments or complaints were created.

## Fix

P47 uses serverNow plus monotonic elapsed time to schedule permission reads at join start and appointment end, and request expiry where applicable. Failed reads or stale permission within the open window retry after two seconds; a manual retry is available. Reads pause while covered/backgrounded and refresh on reveal/resume. Cached details remain visible during quiet reads.

Account generation fencing discards old responses/navigation after an account change. Reads coalesce; starting a write invalidates any pre-write GET so an older response cannot undo accept/reject/join state. Existing action errors remain visible after reconciliation.

## Checks

19 scoped tests PASS across pharmacist_booking_boundary_test.dart, booking_test.dart and booking_loading_test.dart. Covers automatic boundary, failed-read recovery, covered-page and lifecycle pause/resume, prior-account response refusal, old-GET/write ordering, existing accept/reject and customer booking-loading behavior. Scoped analysis and whitespace checks clean.

The subsequent backend-unresponsive boundary run below passed on both emulators. Production reminder dispatch/taps after the configured job target is deployed and broader mixed history variants remain pending. Pharmacist real completed-chat history remains a separate unimplemented prototype gap.


## Backend-unresponsive join-boundary recovery — live PASS

A third directly prepared confirmed fixture ran09:02–09:32ICT, join08:57. Customer appointment list and pharmacist P47 loaded beforehand and stayed on their original pages. Only the local backend JVM was paused from08:56:40.000 to08:58:10.000ICT by a bounded helper with automatic finally-resume. This simulates an unresponsive backend/HTTP timeout; it is not a full JVM restart or device network-radio test. Supabase and the local tunnel were left running, with no configuration changes.

Local health timed out at08:57:02. Both pages showed connection errors while preserving their appointment detail and unavailable join state. Supabase independently reported canJoin=true for both accounts during the outage, isolating transport failure from booking permissions.

After automatic process restoration, local and configured health both returned200. Pharmacist error cleared and Vào phiên appeared without Retry/refresh/reopening (observed by08:58:30); customer recovered the same way before its08:58:55 entry. Customer entered08:58:55.218 and pharmacist08:59:25.246. Supabase verified exactly one ACTIVE session with matching accounts and both entry receipts. Both recovered pages were joined only after recovery was observed.

Removed only the exact temporary booking/session/dependencies; nine cleanup categories verified zero, original two accounts retained. No test messages/calls/payments/complaints. The backend was verified healthy after restoration. No runtime code change or additional automated-suite claim for this manual verification.
