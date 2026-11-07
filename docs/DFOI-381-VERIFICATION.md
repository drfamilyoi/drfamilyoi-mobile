> **Later emulator/live QA,7November2026:** See [actual emulator results](DFOI-381-EMULATOR-QA.md). Mixed/volume/empty content, native preview/share handoff, offline regeneration, range invalidation and outside-Vietnam timezone checks pass. Hosted API byte parity and actual ten-minute expiry pass. **Native QR upload repeatedly times out; AC7 end-to-end remains blocked.** Protected identities and medication-log hashes unchanged. The earlier offline evidence and historical pending-phone checklist below are retained; later covered emulator checks supersede those pending statuses. No physical-phone claim.

# DFOI-381 — implementation and verification

7 November 2026. Local implementation on `feature/dfoi-381-health-report-medications`, based on freshly fetched mobile `origin/dev` `19c8e3c`. Jira was read, not modified. Backend `52d6fe5` and frontend `f71657f` also matched fetched dev. The older branch state in the plan had already been superseded by the requested dev sync.

## Delivered behavior

- One shared period: default 90 Vietnam calendar dates including today; inclusive custom dates. Vitals use equivalent UTC start / next-day-exclusive bounds. Scheduled times, actual doses and generated times print in Vietnam time, independent of device timezone.
- Explicit signed-in owner filters on plans and nested schedule/log joins. All plans, schedules and logs paginate in deterministic order until an empty page, advancing by actual returned count even below requested page size. Joins avoid oversized schedule-ID URLs. Vitals also paginate in the report path.
- Include overlapping treatments and ended/paused treatments with history. Resolve catalogue/custom/fallback names; current dosage/instructions/dates/status, Dài hạn sentinel, medicine references for equal names, every dose and stored/effective status. No logs are synthesized or written.
- Reuse `classifyDose` with the single captured generation timestamp: exactly 30 minutes is on time; strictly later is late; overdue PENDING becomes effective missed. Skipped stays a separate count and enters the denominator. No eligible doses displays Chưa đủ dữ liệu.
- Production generation reloads the captured owner's health record, rather than trusting a passed record after an account switch. Request/account/range changes discard stale results. Every new generation immediately clears old PDF and QR state, including failed regeneration.
- Preview, native sharing and QR receive the same immutable copied byte buffer. QR uploads above 5 MiB fail locally with an explanation while valid complete local PDFs remain shareable. Existing ten-minute QR expiry, warnings and sharing permissions remain.
- PDF tables repeat headings, fragment very long text without dropping characters, and lay out bounded batches at the top level. The default twenty-page guard is replaced by a bound that grows with the complete input. Generation exceptions fail the report instead of publishing partial bytes.

## Acceptance criteria

“Verified” below means automated/offline evidence; phone and hosted QR acceptance remain pending.

| AC | Status | Evidence |
| --- | --- | --- |
| AC1 available medication section/shared period | Implemented; offline verified | Enabled row, common range; range invalidation widget tests |
| AC2 medicine list/summary/full dose detail | Implemented; offline verified | Extracted mixed PDF 8 rows, 57%; vitals/allergy/chronic content retained |
| AC3 late threshold/Vietnam time | Implemented; offline verified | 30m/30m1s tests; pending boundary/frozen counts; printed 08:30:01 |
| AC4 honest empty section | Implemented; offline verified | Empty PDF; separate prescribed/no-log and read-failure tests |
| AC5 Dài hạn | Implemented; offline verified | Model and extracted/rendered PDF; no 9999 date printed |
| AC6 complete multi-page history | Implemented; offline verified | 140 rows/11 pages; 1,203 rows/87 pages; all IDs extracted once, all pages rendered and inspected |
| AC7 shared/QR content parity | Implemented; offline verified; hosted/device pending | Same immutable bytes to all callbacks; ten-minute QR regressions; no live upload executed |
| AC8 medication load failures | Implemented; offline verified | Failed page/integrity/owner errors; production medication-load failure after a successful real PDF removes old shareable state |
| AC9 updated disclaimer | Implemented; offline verified | Extracted and visually checked in all four PDF fixtures |

## Checks actually performed

- `flutter test --no-pub --dart-define=DFOI381_ARTIFACTS=true test/health_report_test.dart test/health_report_medications_test.dart --reporter expanded`: **26 passed**. New tests exercise the real repository through an isolated mocked HTTP transport (including ownership filters/GET-only requests), the production screen loading/build path, and real PDF rendering. Injectable buildReport hooks are used only for focused state/share race tests, not visual evidence.
- `flutter test --no-pub test/vital_reading_test.dart test/vital_reading_repository_test.dart test/vitals_tracking_view_test.dart test/vitals_tracking_controller_test.dart test/medication_check_test.dart test/medication_alarm_test.dart test/health_record_test.dart test/health_record_controller_test.dart --reporter expanded`: **95 passed**.
- Scoped `flutter analyze --no-pub lib/screens/health_report test/health_report_test.dart test/health_report_medications_test.dart`: **no issues**.
- `flutter build apk --debug --no-pub --dart-define-from-file=env.json`: **passed**. APK: `build/app/outputs/flutter-apk/app-debug.apk`. Existing Android/Kotlin plugin migration warnings remain; no build failure. No device install/startup was executed.
- Bundled Python ran `test/health_report_pdf_verify.py`: exact sequential dose counts, repeated headings on dose pages, every page footer, summary/time/sentinel/disclaimer, 120 complete long-instruction repetitions and final text marker all passed. Poppler rendered **all 101 pages**; inspected all contact sheets and full-resolution representative pages, including long text, combined health/vitals/medications, boundary statuses and page transitions. No missing rows, clipping, overlaps or broken Vietnamese glyphs observed.
- PDF fixtures are isolated synthetic data, **not exports from the persistent live QA accounts**. `build/dfoi381-{empty,mixed,volume,stress}.pdf` have 1/2/11/87 pages and 0/8/140/1,203 dose rows. Evidence JSON, extracted text, page PNGs, contact sheets and command logs remain in existing ignored `build/`. Regenerate with the artifact test flag, then run the verifier using the bundled Python (pypdf/Pillow) and Poppler on PATH.
- Timezone independence is verified using explicit UTC/offset instants; changing a physical phone timezone remains a device check.

An early stress run exposed repeated-page layout failure with nested tables. Tables now span at the top level and are batched without capping data. The final stress PDF passes extraction and all-page rendering. Earlier test-harness failures (mock response metadata, immutable-buffer assertions and Vietnam filenames) were corrected; the final reported runs pass.

## SRS 3.9.1 traceability

Read the supplied Report 3 SRS, section 3.9.1 Export Health Report. Its HealthRecord + MedicationHistory[] + VitalsHistory[] requirement is now covered by the existing on-device builder plus the owned medication repository. The report uses current prescription fields, not an immutable historical prescription snapshot. Approved Jira/Huy decisions supersede the SRS's older embedded-QR/server-generation assumptions: retain on-device generation and upload the exact generated bytes only when QR sharing is requested. No clinical interpretation, family export, interaction advice or new subscription feature is introduced.

Fresh patient-history source (`screens_extra.dart`, skipped included as missed for adherence) and `classifyDose` were inspected. Installed Supabase Flutter remains v2; no SDK upgrade. Reviewed official range documentation at https://supabase.com/docs/reference/dart/range and changelog; inclusive range paging is tested against the installed SDK.

## Huy's phone checks — pending

Use the existing protected accounts from `backend/docs/PERMANENT-QA-ACCOUNTS.md`; obtain passwords privately from the existing ignored manifest. Do not reseed/reset/unpause treatments or create new fixtures. All four registry identities, including the unrelated pharmacist, remain protected. No live database reads/writes, login, RPC, upload, cleanup, migration, startup/job or Jira transition was performed for this implementation.

1. Install the configured debug APK. With `dfoi.qa.healthreport.mixed@example.com`, open health profile → export; choose **1–7 November 2026**. Confirm both sections use the same period; inspect paused treatments, Dài hạn, exactly +30m versus +30m1s, skipped and current pending classification. The deterministic 57% reference is for 7 November 2026 12:00 Vietnam and the isolated reference counts; do not expect a moving clock/live job state to remain frozen.
2. With `dfoi.qa.healthreport.volume@example.com`, select **29 August–7 November 2026** to cover its 70 historical days. Check all 140 live recorded rows, wrapping and page headings. Compare preview and recipient-shared PDF. Huy can then exercise live QR upload/download and expiry after ten minutes; agent did not execute that write.
3. With `dfoi.qa.healthreport.empty@example.com`, verify the explicit empty medication section and no fabricated adherence percentage.
4. Generate successfully, then go offline and regenerate: old share/QR actions must disappear and an error/retry must show. Change the range and switch/log out accounts while loading or uploading; no previous report or late QR result should reappear.
5. Set the phone timezone outside Vietnam and confirm scheduled/taken/generated report times stay Vietnam time. Test native preview, recipient file display, QR opener and expiry. Oversize handling is already isolated-tested; do not modify persistent fixtures just to exceed 5 MiB.

No new Huy-reported phone result exists in this implementation session. Phone rendering, live owned-data query compatibility, live QR upload/download/expiry and real-device races remain acceptance work for Huy. Live mutations require new scope if agent execution is requested. No push, PR, merge, deployment or Jira workflow change is authorized/performed.
