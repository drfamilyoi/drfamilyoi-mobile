# DFOI-296 fixes — 19 October 2026

Branch: `fix/dfoi-296`, created from mobile `1182aedd687b9b71f22a339b6bcfab9757694b82`. Verification below was completed before publication. This branch builds on the consultation prerequisite changes in PR #82.

## Changes

- **F1 stale hub:** when the hub-owned waiting/chat navigation returns, restore current-route visibility and refresh authoritative session lists under the original account ticket. This supplements RouteObserver callbacks; it does not invent ACTIVE state from a notification or alter backend eligibility/status semantics. Existing controller read coalescing remains in place.
- **F2 obsolete field errors:** clear an existing topic/note error when edited text satisfies that field's bounds, including topic-chip edits. Invalid input still blocks submission, draft behavior retained.
- **F3 bottom overlap:** protect BottomTabBar with bottom SafeArea, top-align tab icons and center wrapping labels. Add an opt-in bottom safe area to shared Screen and enable it only for the standalone S55 booking form; other Screen callers retain their existing behavior.

Production manifest:
- lib/screens/consultation/consultation_hub.dart
- lib/screens/consultation/booking_views.dart
- lib/prototype/design.dart

Regression tests: test/dfoi_296_fixes_test.dart (6 cases).
- Accepted request → chat → Back → hub with observer callbacks.
- Same route-return contract with no reveal observer, preserving a stale prior list snapshot until return.
- Empty/chip and over-limit/corrected topic/note validation.
- Gesture-inset tab layout at normal and 1.3x text.
- Standalone booking-style screen submit reachability with bottom inset.

The ordinary observer navigation case also passed before the fix; it alone did not reproduce the original multi-screen runtime failure. The added callback-gap case guards explicit route completion independently of observer delivery. Exact original callback ordering is not claimed as proven.

## Verification

**252 isolated consultation tests PASS**, no skips/failures: previous 246 baseline plus 6 regression cases. Scoped analysis of all three production files and the regression test: no issues. git diff --check PASS.

```
flutter test --no-pub test/dfoi_296_fixes_test.dart test/dfoi_299_test.dart test/dfoi_299_render_test.dart test/dfoi_298_test.dart test/dfoi_297_test.dart test/consultation_test.dart test/dfoi_300_test.dart test/booking_test.dart test/consultation_chat_test.dart test/consultation_chat_end_test.dart test/consultation_workspace_test.dart test/consultation_pharmacist_chat_test.dart test/consultation_queue_test.dart test/call_test.dart test/chat_push_test.dart --reporter expanded
flutter analyze lib/screens/consultation/consultation_hub.dart lib/screens/consultation/booking_views.dart lib/prototype/design.dart test/dfoi_296_fixes_test.dart
```

Android debug APK build PASS. Existing Gradle/Kotlin/native-access warnings did not prevent the build; no dependency upgrades were made.

### Actual emulator retest

Rebuilt this working tree and installed that APK on both running Pixel8 emulators. Original forwarded backend was unavailable and localhost:8080 was stopped. Started the existing LiveConsultationBackend test launcher on 8080, which suppresses unrelated scheduled report cleanup. Compiled test-only BACKEND_BASE_URL=http://127.0.0.1:8080 and used adb reverse on both emulators. **Saved env.json was not modified.**

Two new disposable Auth users supplied patient/pharmacist roles. Seeded only their synthetic health/application/profile, zero-value payment and Gold subscription. No payment gateway call or Storage upload.

Actual UI checks:
1. Empty topic gives an error; selecting Tương tác thuốc removes it immediately.
2. Patient submits; pharmacist accepts through real queue; patient auto-enters chat.
3. Patient backs through the accepted request route to the hub: **ĐANG TƯ VẤN / Mở chat**, with no tab switching.
4. At 1.3x text, tab labels remain above the gesture area, icons aligned.
5. S55 booking form scrolls to its full submit button and explanatory text above the gesture area. No new booking was submitted in this retest; fixture pharmacist had no availability.
6. Expired only the synthetic subscription while ACTIVE; hub keeps ACTIVE and the exact existing chat reopens without a new-subscription gate.
7. Patient completes through confirmation, skips rating, returns through read-only chat to hub: active card removed without changing tabs.

Local screenshots/evidence:
C:/Users/LEGION/Downloads/DrFamilyOi-Consultation-Handoffs/DFOI-296/fix-2026-10-19

- 01-valid-chip-no-error.png
- 02-active-hub-after-chat-return.png
- 03-active-hub-large-text-safe-bottom.png
- 04-booking-large-text-safe-bottom.png
- 05-active-hub-after-coverage-expiry.png
- 06-existing-chat-uncovered.png
- 07-hub-after-completion.png
- 08-patient-signed-out.png / 09-pharmacist-signed-out.png

## Cleanup and boundaries

Both users signed out through UI; both Auth accounts deleted. Guarded fixture-only cleanup verified **25 categories all zero**, including sessions/messages/outbox/counters, users/profiles/applications/subscriptions/payment and Auth sessions/refresh tokens. Synthetic consultation 5cbe1b4a-23ee-438a-9a28-312372b696c1 completed through UI before removal. No migration/schema/RLS/grant/configuration change.

Restored emulator font scale to original 1.0. Stopped only backend PID26600 launched for this run. Emulators retain the localhost test APK and adb reverse mapping; restarting a local backend on8080 allows further manual testing, or rebuild with the saved env.json to restore the tunnel build. User's saved configuration and unrelated env.json.example/pubspec.lock modifications are preserved; lock SHA256 D3449F422D703BAC1A0A56440D63A28724F304D7C315EAC769DA0F7906E9E853.

These three findings are fixed and passed affected local checks. This does **not** establish physical-phone/iOS, message-specific push/cold launch, calls/provider, concurrent database races or deployed latency. No Jira status change, merge or deployment.
