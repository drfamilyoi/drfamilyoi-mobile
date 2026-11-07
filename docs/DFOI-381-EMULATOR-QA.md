# DFOI-381 — emulator and live QA, 7 November 2026

Agent-run checks, approximately 13:05–13:23 Vietnam time. Huy explicitly requested the running emulator and existing dummy accounts be used to test the complete phone checklist, with Supabase as needed. This authorizes the normal test logins/app flows and temporary-report uploads exercised here; it does not authorize fixture resets, schema changes or destructive account work.

## Result

**Medication-report behavior passes the exercised emulator checks. Native QR upload fails with a timeout and remains unresolved.** Direct hosted API upload/download and real ten-minute expiry pass, so the native QR workflow must not be marked accepted yet. No application code was changed in this QA session.

Installed the configured debug APK from implementation commit `7811adc` onto `emulator-5554` (`sdk_gphone64_x86_64`) with an in-place update preserving app data. Used the protected mixed, volume and empty patient accounts. The pharmacist identity was checked read-only and not signed into.

| Checklist / AC | Observed result | Evidence |
| --- | --- | --- |
| Enabled section/shared picker, AC1 | PASS | Default 10 August–7 November 2026; custom 1–7 November and 29 August–7 November shown identically for vitals and medications |
| Mixed content/summary, AC2 | PASS | Actual device-generated/shared PDF: 2 paused treatments, 8 selected recorded doses, 3 on-time + 1 late + 2 missed + 1 skipped + 1 upcoming; 57%; 3 pages |
| Boundary/timezone, AC3 | PASS | Scheduled 1 November 12:00/taken12:30 is on-time; 2 November08:00/taken08:30:01 is late; overdue stored PENDING is effective missed without rewriting source status |
| Empty account, AC4 | PASS | One-page device PDF, explicit no-medication message, no dose rows or fabricated percentage; correct empty identity, no mixed/volume content |
| Long-term sentinel, AC5 | PASS | Dài hạn and Tạm dừng visible in actual mixed preview/PDF, not9999 |
| Complete long history, AC6 | PASS | Device volume PDF has all140 rows exactly once,35 each on-time/late/missed/skipped,50%,13 pages with repeated headings |
| Native preview/share handoff, AC7 part | PASS | Android print preview and native share sheet opened for all3 accounts; actual PDF attachment bytes pulled from app share cache and inspected. No message sent to an external recipient |
| Hosted API parity/expiry, AC7 part | PASS | Independent own-account API sessions uploaded the exact mixed/volume native-share files, both201 in~0.83s; unauthenticated downloads200 and byte-identical; no-store response. Mixed link later404 after its ten-minute expiry |
| Native QR upload/opener, AC7 remaining | FAIL / BLOCKED | Three mixed attempts, including after successful direct API diagnostic, and one empty attempt after reconnecting network: timeout message; QR dialog never opens. Native scanner/opener/countdown cannot be accepted from this run |
| Failed regeneration, AC8 | PASS | After success, disabled emulator Wi-Fi/mobile data and regenerated: old PDF actions disappeared during loading and remained absent after the error. Reconnected and regenerated successfully |
| Range/account/disposal state | PASS for exercised UI paths | Changing volume start29→30August cleared old PDF/share actions and updated both period labels. Left during an offline in-flight generation, switched volume→empty; no late report returned or foreign identity appeared. Exact concurrent auth-stream and QR-response races remain covered by prior isolated widget tests, not claimed as simultaneous UI login here |
| Updated disclaimer, AC9 | PASS | Medication-inclusive disclaimer present in all actual exported PDFs |

## Device timezone check

Temporarily disabled Android automatic timezone and selected `America/Los_Angeles`. Device local date/time was **6 November2026,22:15 PST**, while the report default still ended **7 November2026** and generated time was **7 November2026,13:14 Vietnam**. Regenerated the mixed PDF after the timezone change; actual taken times remained08:00/12:30/08:30:01 Vietnam. Volume and empty reports were also generated while the device was outside Vietnam. Restored original `Asia/Bangkok`, automatic timezone1, Wi-Fi1/mobile data1 at the end. Did not change the device instant/clock.

## Hosted temporary-report checks

The native app showed “Máy chủ phản hồi quá lâu. Vui lòng thử lại.” after the existing timeout. Local preview/share remained available; after the empty QR failure the native share sheet still opened with the correct empty PDF attachment.

To separate hosted service behavior from the native path, independently signed into the exact mixed and volume QA identities via Supabase password auth; uploaded their already-generated native-share PDFs to the existing temporary-report endpoint. Both returned201, `expiresInSeconds=600`; downloaded each without an auth header and compared exact bytes. Independent API auth sessions were signed out with **scope=local**, preserving the emulator session until its normal UI logout.

- Mixed PDF SHA-256: `5ba7540d4b3a9adda1948ec6c6994c6dbd56807bc9f7bae214932d349acca96f` (29,165bytes,3pages/8rows).
- Volume PDF SHA-256: `5a77c4d13d3da55181980ad2090dc4c1fbe9731cdd3cb9b94c3f324b8d011cba` (52,127bytes,13pages/140rows).
- Mixed API link expiry: **13:21:57.385833 Vietnam,7November2026**. Verified200 before expiry and404 after13:22:20. No regeneration of the same owner's temporary report occurred between the successful direct upload and expiry check.

Direct API success does **not** establish that a QR was generated/scanned successfully in the emulator. Root cause of the native timeout is not established; do not label it a cold-start, backend, network or app defect without further diagnosis. No timeout/expiry/size limit was changed to force a pass. No backend startup, migration, configuration change or deployment was run.

## Artifact and data protection

Read-only Supabase checks used explicit `BEGIN TRANSACTION READ ONLY`. All four registry UUIDs and roles remain. Patient source counts remain mixed2plans/9logs, empty0/0, volume1/140. Medication-log row hashes match the earlier in-session snapshot exactly: mixed`0cb5b31623c904343292b439e05ab197`, volume`4015d56a9f1cc19d479fc483e093e2c2`; empty/pharmacist have empty-log hashes. Seeded plans remain paused/alarms off. No fixture reset, treatment edit, medication-log write/materialization, account cleanup, password change or pharmacist-duty action was performed.

Read credentials only from the existing ignored/ACL-restricted backend manifest, in memory. No password or auth token was printed, committed or copied to a second manifest. Temporary download URLs remain only in ignored `build/` and are not copied into this note.

Actual native-share PDFs, screenshots, extracted text, all-page Poppler PNGs and contact sheets remain in existing ignored `build/dfoi381-live-*`. Four actual exports (mixed, mixed regenerated under LosAngeles, volume, empty) have3/3/13/1pages and8/8/140/0rows: all20pages rendered/visually inspected, all sequence IDs/footers/headers reconciled, no clipping, overlap or broken Vietnamese glyphs observed. Evidence: `build/dfoi381-live-pdf-evidence.json` and `build/dfoi381-live-fixture-evidence.json`.

The earlier isolated5MiB oversize and>1,000-row/>20-page tests remain valid automated evidence; no persistent account was enlarged to reproduce those cases on device. No real recipient send or successful camera QR scan occurred. No new Huy-reported physical-phone result exists. This run supplies **agent-run Android emulator** evidence, not physical-phone acceptance.

Emulator left signed out with original timezone/network settings restored. No push, PR, merge, Jira update or deployment. Remaining acceptance blocker: native QR upload timeout and subsequent QR opener/countdown flow.
