# Test-report remediation — design (2026-12-08)

Source: `ba_qa_remediation_plan.md` (Part I, QA/Test Lead view) + reviewer comments #9 and #10 of cô Tâm.
Scope: **Unit Test workbook, Test Report workbook, Report 5 (Google Doc)** only. SDD/SRS/UML items of the same
report (#14–#27 except #11) are out of scope and get their own plans.

## Problem

1. `DFOI Unit Test` splits units by tiny helpers (`normalizePhone`, `validateEmail`, `bmi`…) instead of by business
   function, 10 sheets have 1–2 TCs, and `Functions` (137 rows) ≠ `Statistics` (136 rows) ≠ tabs.
2. `DFOI Test Report` and Report 5 disagree (Report 5 still has the 28/11 numbers, a "1,983 of 1,983" sentence that
   contradicts its own table, and no `Pending` / `N/A` columns — comment #9).
3. Metadata is not release-grade (serial `46359`, `v0.0.9`, empty Reviewer/Approver, Flutter `3.44.9`).

## Findings from reading the real code and workbook (not in the report)

| # | Finding | Consequence |
|---|---|---|
| R1 | `Functions!Pre-Condition` is shifted by 1–3 rows from F46 to F90 (e.g. F47 carries F46's test list). | Fix by copying each sheet's own `Source:` line (row 5) back into `Functions`. |
| R2 | `test/family_test.dart` is referenced by 10 family sheets but is **not in the repo and not in git history**. | The family TCs have no code behind them. They must be (re)written, not just re-labelled. |
| R3 | `hasHostedGroup` (F23), `addFamilyMember` (F26), `updateFamilyMember` (F27) no longer exist in `lib/`. | Those sheets are re-pointed to the current functions (`loadFamilyContext`, `setMemberDeputy`, `setMemberSection`). |
| R4 | `F188` (`PharmacistDutyReminderService`) is only on `origin/dev` of the backend; local backend branches are stale. | Backend work starts from a fresh `origin/dev`. |
| R5 | Mobile has ~1,675 `test()` calls in 178 files; the workbook covers ~220 mobile TCs. | Not a defect to fix now (units = business functions, not every widget test); recorded so nobody quotes "all tests" in Report 5. |

## Approach (chosen: A — code → Excel → Report 5)

One source of truth: **tests that run**. Order of work:

1. **Baseline.** `flutter test` + `./mvnw test`; record totals. These replace the `1,154` figure if they differ.
2. **Map.** One table `docs/qa/2026-12-08-unit-test-sheet-map.md`: target sheet → source sheets → test files → TC count.
3. **Write real tests** for every sheet that is thin (< 5 TCs) or whose code has no test file (family). Each new TC
   is green before it is written to the workbook.
4. **Fix the Unit Test workbook** from the map (merge, re-point, renumber UTCIDs, Functions/Statistics/Cover).
5. **Fix the Test Report workbook** (cell fixes, version, Execution/Pass Rate labels).
6. **Rewrite Report 5** from the final workbook totals only.
7. **Cross-check** list: Report 5 totals = `Statistics` sub total = test runner output.

Rejected: editing documents first (would record Passed for tests that do not exist); generating the workbook by
script (too heavy for this deadline).

## Decisions fixed in this design

- D1 Merge helper sheets into their business-function sheet **without losing any UTCID**; nothing is deleted just
  because it is "infrastructure" (`F173` → into `F172`, `F178` → into `F104`, `F91`/`F92` → into `F103`,
  `F146` → into `F145`).
- D2 Dead functions (R3) are re-pointed, not kept: a sheet must name code that exists.
- D3 New baseline version is `1.0.0`, document code `DFOI_Unit Test_v1.0` / `DFOI_Test Report_v1.0`.
- D4 Statistics columns follow Petties: `Passed | Failed | Pending | N/A`, plus
  `Execution Rate = (Passed+Failed)/(Total−N/A)` and `Pass Rate = Passed/(Passed+Failed)`.
- D5 Flutter/Dart wording everywhere: `Flutter 3.41+ (Dart 3.11+)` (matches `pubspec.yaml`), backend `Spring Boot 4.0.7`
  — **verify against `pubspec.yaml` / `pom.xml` before writing** (report claims, unchecked).

## Out of scope

SDD table count (77 vs 88), UML/use-case fixes, #23 reschedule, #25 GPP pharmacies, Report 6/7 text.
The AI-safety numbers (68/68, 159/159) go into Report 5 §5.7 **only after they are re-run**.

## Working memory for this effort

Three memory files (goal, progress, issues & decisions) are updated after every task — see the plan's protocol.
