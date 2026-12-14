# Conformance check: DFOI Test Report vs Petties reference format (08/12/2026)

Read-only check. Reference: Drive `1jka6zCCfznBo8xyh_k0YtMAAYO4WkF-u` (Petties Report5 Test Report, 26 sheets). Ours: Sheets `1IGptdxPxcwD4sQFpOHqobug4ldwpWROI8lD6NVQ5kUU` (20 sheets), exported to xlsx and inspected with openpyxl (formulas and cached values). Report 5 doc `1nzN8YxjzCIkvwYu5tUDzcAIBlGjCwAk6wpnidJNnw2E` exported to docx and text-extracted (sections 5.1, 5.3, 5.4 read).

## A. Rules deduced from the reference only

Sheet set and order
- R1. Order is Cover, Test Cases, Test Statistics, then one sheet per module (ref sheet list; modules start at sheet 4).
- R2. Every module in Test Statistics has a sheet of the same name, and every sheet named in Test Cases col D exists (ref Test Cases!D9:D..., Test Statistics!C11:C33).

Cover
- R3. Cover!B2 "TEST REPORT DOCUMENT" (merged B2:F2); A4/B4 Project Name, E4/F4 Creator; A5/B5 Project Code, E5/F5 Issue Date (date cell); A6/B6 Document Code, E6/F6 Version.
- R4. Document code = `<ProjectCode>_v<major.minor>` (Cover!B6 `PVABP_v1.0`).
- R5. Record of change at A9, header row 10: Effective Date | Version | Change Item | `*A,D,M` | Change description | Reference (Cover!A10:F10).
- R6. Version in col B is bare numeric `0.0.1`, `0.1.1`, `1.0.0`, with no "v" prefix, strictly increasing, one row per version (B11:B26).
- R7. Effective Date is a real date, ascending, one entry per sprint/week (A11:A26).
- R8. Col D uses the code letters `A` / `D` / `M` / `A,D,M` (D11:D26).
- R9. Reference col holds people (`Huyen, Tan, Uyen, Triet, Tuan`, F11:F26); Change Item is short (`Create test report`, `Update file excel test report`).

Test Cases sheet
- R10. Title "TEST CASE LIST" (Test Cases!D1); B3/D3 Project Name, B4/D4 Project Code, B5/D5 "Test Environment Setup Description" (merged D3:F3, D4:F4, D5:F5).
- R11. Environment block is a numbered list (1. Server, 2. Database, 3. Web Browser & Client) describing the environment actually used (D5).
- R12. Table header at row 8: No | Function Name | Sheet Name | Description | Pre-Condition (B8:F8).
- R13. "No" is a continuous sequence `1.0, 2.0, ...`; every row has all five fields (B9:F...). (The reference itself has a duplicate `3.0` at B22, so this is an intent rule.)
- R14. Each Sheet Name (col D) is an existing module sheet.

Test Statistics
- R15. B1 "TEST STATISTICS" (merged B1:H1); B3/C3 Project Name, E3/G3 Creator; B4/C4 Project Code, E4/G4 "Reviewer/Approver"; B5/C5 Document Code, E5/G5 Issue Date; B6 Notes (merged C6:H6).
- R16. Header row 10: No | Module code | Passed | Failed | Pending | N/A | Number of test cases (B10:H10).
- R17. One row per module, No as `1.0, 2.0, ...`, Module code equal to the sheet name (B11:C33).
- R18. Per-module cells are formula-driven from the module sheet: Passed/Failed/Pending/N/A from the Round table (row 6-8, B:E), Number of test cases from module!B4 (D11 `=INDIRECT("'"&C11&"'!B6")`, H11 `...!B4`).
- R19. Totals row with SUM over D:H (D36:H36). Label optional.
- R20. Rate rows, labels exact: `Test Execution Rate ` (D38) and `Test Pass Rate ` (D39), value in E, "%" in F.
- R21. Test Execution Rate = `(Passed+Failed)*100/(Total-N/A)` (E38 `=(D36+E36)*100/(H36-G36)`).
- R22. Test Pass Rate = `Passed*100/(Total-N/A)` (E39 `=D36*100/(H36-G36)`).
- R23. No Normal/Abnormal/Boundary percentage block on this sheet (none found; those belong to the Unit Test workbook).
- R24. Statistics takes the round row the sheet is wired to (reference reads row 6 = Round 1; it is not "last round"). Intent: one fixed round, consistently.

Module sheets
- R25. Header block: A2/B2 Feature, A3/B3 Test requirement, A4/B4 Number of TCs (`=COUNTIF(A12:A988,"TC*")`), A5:E5 `Testing Round | Passed | Failed | Pending | N/A`, A6:A8 `Round 1/2/3` with B:E `=COUNTIF($F10:$F..,B5)` style formulas (Authentication!A2:E8). Row 9 blank. Legend R2:R5 = Passed/Failed/Pending/N/A (data-validation source).
- R26. Round rows 6, 7, 8 each count their own round column (F, I, L) (ref Authentication!B7 points at F, an error in the ref; intent is I and L, as in EMR sheet `$I10`, `$L10`).
- R27. Test-case table header row 10: Test Case ID | Test Case Description | Test Case Procedure | Expected Results | Pre-conditions | Round 1 | Test date | Tester | Round 2 | Test date | Tester | Round 3 | Test date | Tester | Note (A10:O10).
- R28. Row 11 and later group sub-headers: a text-only row in col A (A11 `Sign Up`) before its cases.
- R29. Test Case ID `TC-NN` (A12 `TC-01`), unique per sheet, in sequence.
- R30. Status vocabulary exactly `Passed / Failed / Pending / N/A`, enforced by data validation `$R$2:$R$5` on F, I, L (and G/J/M).
- R31. Date cells are real dates, format `d/m/yyyy` (G12 number format), Tester is a person name, one tester/date per round status.
- R32. Three rounds, each fully populated.
- R33. Procedure and Expected Results are numbered multi-line steps (C12, D12).

## B. Verification of our workbook

| # | Rule | Verdict | Evidence | Suggested fix |
|---|---|---|---|---|
| R1 | Sheet order | PASS | Cover, Test Cases, Test Statistics, Authentication ... Admin Management | none |
| R2 | Names match | PASS | 17 module sheets = Statistics C11:C27 = Test Cases col D set (17 distinct) | none |
| R3 | Cover fields | PASS | Cover!B2, A4 `Project Name`, B4 `Dr.FamilyOi - ...`, F4 `ThinhPH`, B5 `DFOI`, F5 2026-09-19, E6 `Version`, F6 `1.0.0` (ref leaves F6 blank) | none |
| R4 | Document code | PARTIAL | Cover!B6 `DFOI_Test Report_v1.0` (ref `PVABP_v1.0`); Statistics!C5 also `DFOI_Test Report_v1.0` hard-typed (not linked) | Use `DFOI_v1.0` on Cover!B6 and link Test Statistics!C5 to Cover!B6 (ref keeps `<code>_test-report_v1.0` on Statistics, so either style is defensible, but both sheets must agree) |
| R5 | Record-of-change header | PASS | Cover!A10:F10 identical | none |
| R6 | Version format | FAIL | Cover!B11:B29 `v0.0.1 ... v1.0.0` with "v"; `v1.0.0` repeated at B27, B28, B29; `v0.2.5` (B25) and `v0.3.1` (B26) have same date | Drop "v"; give each row a unique ascending version (e.g. 1.0.0, 1.0.1, 1.0.2) or merge B27:B29 into one row |
| R7 | Dates ascending | PARTIAL | A11:A29 ascend, but A25:A29 are five rows on 2026-12-08 and A21:A23 three on 27/11 | Collapse same-day rows |
| R8 | A/D/M codes | PARTIAL | D25:D26 `A, M, D` (space, order differs), D19 `M`; ref `A,D,M` | Use `A,D,M` without spaces |
| R9 | Reference/Change Item | PARTIAL | Cover!F11:F24 are file paths/branches (e.g. `Report5_Unit Test.xlsx; test/*.dart in repo ...`), F25:F26 people; E11:E29 are 150-600 char paragraphs (E27/E28 long) | Put the team names in F as in ref; shorten E to one sentence |
| R10 | Test Cases title and meta | PARTIAL | Title at Test Cases!B1 (merged B1:F1), ref title at D1; B3/D3, B4/D4, B5/D5 merges identical | Move/keep title; cosmetic |
| R11 | Environment block | FAIL (content stale) | Test Cases!D5 numbered 1-6 (good), but item 2 says "migrations 001-016 applied (005 and 014 skipped)" (project is at ~187), item 6 says "14 widget tests", and nothing about BE Render / Gemini / Twilio / admin web although 17 modules include them. Cover!E28 repeats that env reads "Flutter 3.50" | Rewrite D5 with Server (Render Spring Boot, Supabase), Database, Client (Android, Flutter 3.50, admin web), Tools; drop migration range and the "14 widget tests" line |
| R12 | List header | PASS | Test Cases!B8:F8 `No, Function Name, Sheet Name, Description, Pre-Condition` | none |
| R13 | No continuous, fields filled | FAIL | `No` jumps 1.0 -> 6.0 (B9 -> B10); B60 empty on the row `Delete vitals history`; last row No 133.0 with 129 rows | Renumber 1..N; fill B60 |
| R14 | Sheet Name valid | PASS | all 129 rows point to one of 17 existing sheets (counts: Consultation 17, Family Group 15, Admin 15, ...) | none |
| R15 | Statistics header | PASS | Test Statistics!B1, B3:G5 (`Reviewer/Approver` G4 `All Members`), B6 Notes (merged C6:H6, filled) | none |
| R16 | Table header | PASS | B10:H10 identical (ours `Number of test cases`, ref has double space) | none |
| R17 | Module rows | PASS | B11:C27 `1.0 ... 17.0`, names = sheet names (ref has numbering slip at B22 `3.0`; ours clean) | none |
| R18 | Formula-driven | PARTIAL | D11:G27 are formulas but nested: `=IF(COUNTIF(L...)>0, M!B8, IF(COUNTIF(I...)>0, M!B7, M!B6))`, ranges hard-coded per sheet (`$L$12:$L$997` for Pharmacist Registration, `$L$12:$L$1004`); H11:H27 `=Sheet!B4` OK. Works (cached 858/0/0/1 = 859) but not the plain link the ref uses | Simplify to `=INDIRECT("'"&C11&"'!B8")` (Round 3) as in ref pattern |
| R19 | Totals | PASS | Row 28: C28 `Sub total`, D28:H28 `=SUM(D11:D27)`; values 858 / 0 / 0 / 1 / 859 | none |
| R20 | Rate labels | PARTIAL | C30 `Test Execution Rate`, C31 `Test Pass Rate` (no trailing space; label in col C not D; value E, "%" F: same layout otherwise) | acceptable; optional shift to D |
| R21 | Execution formula | PASS | E30 `=(D28+E28)*100/(H28-G28)` = 100 | none |
| R22 | Pass formula | FAIL | E31 `=IF((D28+E28)=0,0,D28*100/(D28+E28))`; ref is `D*100/(H-G)` (Passed over Total-N/A) | See note below: change E31 to `=D28*100/(H28-G28)`, or keep and state the deviation in Notes (C6 already states it) |
| R23 | No N/A/B percentage block | PASS | none on Test Statistics | none |
| R24 | Fixed round | PARTIAL | Each module takes "latest round with results" via nested IF (D11); ref wires one row. Result equals Round 3 today | Fix to Round 3 explicitly |
| R25 | Header block (all 17 sheets, rows 1-10) | PARTIAL | A2/B2, A3, A4, A5:E5, A6:A8, legend R2:R5 present in all 17. B3 Test requirement filled (ref blank; fine). B4 `Number of TCs` is a typed number (59, 53, 32, 61, 129, 32, 98) on Authentication, Pharmacist Registration, Pharmacist Work, Family Group, Consultation, Medicine Orders, Admin Management and a formula on the other 10. Personal Profile!B2/Pharmacist Work!B2 `Pharmacist Work - Cong viec cua duoc si` has extra suffix. Counter ranges stop at differing rows (`$F$12:$F$1000`, `$F$12:$F$989`, `$F$11:$F$956` in AI Schedule) | Replace typed B4 with `=COUNTIF($A$12:$A$1000,"TC-*")`; keep B2 equal to sheet name |
| R26 | Round rows count own column | PASS | rows 6/7/8 use `$F`, `$I`, `$L` on all 17 sheets (ref has copy errors, ours correct); cached counts equal recount for all 51 round rows | none |
| R27 | Table header row 10 | PASS | A10:O10 identical on all 17 sheets | none |
| R28 | Group sub-headers | PASS | A11 section rows, 1 to 17 per sheet (e.g. Consultation 17, Family Group 15) | none |
| R29 | ID format and order | PARTIAL | Prefixed IDs `TC-AUTH-01`, `TC-CON-01` (ref `TC-01`, so a justified extension); unique on all sheets. Out of sequence: Consultation (`..32 -> 127`, `129 -> 33`, `43 -> 130`) and Admin Management (`21 -> 95`, `97 -> 22`, `34 -> 98`) with ID numbers up to 130/98 | Renumber Consultation to 01-129 and Admin to 01-98, or accept and note; ID range gap makes Test Cases col "TC-CON-01..126" label wrong |
| R30 | Status vocabulary + validation | PARTIAL | All 2,577 status cells (859 x 3) are in {Passed, Failed, Pending, N/A}; validation `$R$2:$R$5` covers all cells except Medication Management (99/324) and Pharmacist Registration (142/159); several sheets' validation only on Tester | Extend validation to F12:F1000, I, L on those sheets |
| R31 | Dates and tester | FAIL | Format is `mm-dd-yy` in every sheet (ref `d/m/yyyy`), e.g. Authentication!G12. Misaligned data: Authentication!H65 = `Passed`, AI Schedule!G30:H33 = `Passed` (text in date and tester), Medication Management!H62 = `Failed`, Health Record!J17:K30 blank (13 rows with R2 Passed but no date/tester), Vitals Tracking!M58:M59 blank. Tester mostly `ThinhPH` (single tester everywhere, e.g. Consultation 387/387) | Set date format `d/m/yyyy`; repair the 8 misaligned cells and 15 blanks; assign real testers per round |
| R32 | Three rounds populated | PASS | Round counts by sheet match Report: R1 802/55/1/1, R2 808/50/0/1, R3 858/0/0/1 (recomputed) | none |
| R33 | Numbered steps | not individually scanned | sampled rows on Authentication/AI Chatbot use numbered steps | spot-check |

Note on R22: with N/A excluded and Pending = 0 the two definitions are equal in Round 3 (100 %) but differ in Rounds 1 and 2 (Report 5 5.4 Round 1 Pass Rate 93.58 % = 802/857; ref formula gives 93.47 % = 802/858). If conformance to the reference is required, change the formula in the workbook and in Report 5 section 5.1/5.4 together.

Per-module header (rows 1-10) summary for all 17 tabs: structure PASS on 17/17; B4 typed number on 7/17; legend R2:R5 on 17/17; frozen at A11 on 17/17. The six deep-checked tabs (Subscription & Payment, Family Group, AI Chatbot, Consultation, Medication Management, Admin Management) are all PASS on R25-R28 and R32; defects are only those in R25 (typed B4 on Family Group, Consultation, Admin), R29 (Consultation, Admin ID order), R30 (Medication Management validation) and R31 (Medication Management!H62, dates format).

### Cross-sheet and cover consistency
- Cover!E28 states "R1 803 Passed / R2 809 / R3 859 of 859", but the workbook gives 802 / 808 / 858 (N/A TC-SUB-22 is not Passed). FAIL: correct to 802 / 808 / 858 and add "1 N/A".
- Cover!E11:E24 refer to old counts (66, 111 test cases) and stale 'Pending' states: history rows are fine to keep, but E29 is the only row recording TC-SUB-22 N/A.
- Test Statistics!G3 Creator `ThinhPH` equals Cover!F4: PASS. Cover has no Reviewer field in the ref either: PASS.

## C. Report 5 (sections 5.1, 5.3, 5.4)

| Check | Verdict | Evidence |
|---|---|---|
| System-test totals equal workbook | PASS | 5.1 `System test, Round 3 (17 modules) 859 / 858 / 0 / 0 / 1`; 5.3 Sub total `859 / 858 / 0 / 0 / 1`; workbook Test Statistics!D28:H28 = 858 / 0 / 0 / 1 / 859 |
| Per-module rows equal workbook | PASS | 5.3 rows 1-17 equal Test Statistics!D11:H27 (e.g. Consultation 129/129, Subscription 55/54/0/0/1) |
| 5.4 round counts equal workbook | PASS | totals 802/55/1/1, 808/50/0/1, 858/0/0/1 equal recount; 17 module rows equal each sheet's rows 6-8 |
| Column names | PARTIAL | 5.3 headers `Execution Rate`, `Pass Rate` vs workbook `Test Execution Rate`, `Test Pass Rate`; 5.1 text says the workbook calls Pending "Untested" but the workbook column is `Pending` (Test Statistics!F10) | rename headers and drop the "Untested" sentence |
| Rate definitions | PARTIAL | 5.1 Pass Rate = Passed/(Passed+Failed), same as our workbook, different from reference (R22); 5.4 uses the same |
| Rate arithmetic | PASS | R1 Exec 99.88 % = 857/858, Pass 93.58 % = 802/857; R2 100/94.17 % = 808/858 |
| 5.1 Overall row | PASS (arithmetic) | 2,051 = 1,192 + 859; unit rates not verified against the Unit Test workbook (out of scope) |
| Note in 5.3 (TC-SUB-22 N/A) | PASS | matches Subscription & Payment R3 N/A = 1 |

## D. Prioritised fix list

Must-fix
1. Cover!B27:B29 duplicate `v1.0.0`; strip "v" from B11:B29; unique ascending versions, one row per release (R6, R7).
2. Cover!E28 round totals wrong (803/809/859 vs 802/808/858) (cross-check).
3. Test Statistics!E31 Pass Rate formula differs from reference definition (R22); decide and update Report 5 5.1/5.4 identically, or note the deliberate deviation.
4. Date format `mm-dd-yy` -> `d/m/yyyy` on every module sheet (G, J, M) (R31).
5. Misaligned cells: Authentication!H65, AI Schedule!G30:H33, Medication Management!H62; blank date/tester Health Record!J17:K30 and Vitals Tracking!M58:M59 (R31).
6. Test Cases!B9:B138 `No` renumber, fill B60 (R13).
7. Test Cases!D5 environment text stale (migrations 001-016, "14 widget tests") (R11).
8. Typed `Number of TCs` in B4 of 7 sheets -> COUNTIF formula (R25).

Nice-to-have
9. Cover!D25:D26 `A,D,M` spelling, F column = team names, shorter E text (R8, R9).
10. Document code unify Cover!B6 and Test Statistics!C5 (link) (R4).
11. Simplify Test Statistics D11:G27 to fixed Round 3 INDIRECT pattern (R18, R24).
12. Renumber Consultation / Admin test-case IDs in sequence (R29).
13. Extend status data validation to Medication Management and Pharmacist Registration (R30).
14. Report 5 headers `Test Execution Rate` / `Test Pass Rate`; remove the "Untested" sentence (Section C).
15. Test Cases title cell B1 vs D1 (R10).

## E. Counts and limits
- Rules deduced: 33 (R1-R33). Tally: PASS 16, PARTIAL 11, FAIL 5 (R6, R11, R13, R22, R31), not fully scanned 1 (R33).
- Report 5 checks: 5 PASS, 2 PARTIAL.
- Limits: reference rules are inferred from one workbook that has its own copy errors (Statistics reads Round 1 row 6; some sheets' counter formulas point at column F for all rounds; duplicate No 3.0), so R13, R24, R26 are intent rules. Procedure/Expected text quality (R33) was only sampled. Unit Test workbook figures in Report 5 5.1 were not verified. The Google Sheets was inspected via its xlsx export, so cached values reflect the export time.

## D. Re-verification 08/12 (after Tasks 12b/12c)

Read-only. Live workbook `1IGptdxPxcwD4sQFpOHqobug4ldwpWROI8lD6NVQ5kUU` exported to xlsx and read with openpyxl (formulas and cached values); Report 5 `1nzN8YxjzCIkvwYu5tUDzcAIBlGjCwAk6wpnidJNnw2E` exported to docx and text-extracted (5.1, 5.3, 5.4 read in full); comments read from the Docs API JSON. Round counts, status vocabulary, data-validation coverage and ID sequences were recomputed from the sheets.

### D1. Rule table (before in section B, now)

| # | Rule | Before | Now | Evidence now |
|---|---|---|---|---|
| R1 | Sheet order | PASS | PASS | Cover, Test Cases, Test Statistics, 17 modules |
| R2 | Names match | PASS | PASS | no unknown sheet name in Test Cases col D |
| R3 | Cover fields | PASS | PASS | B2, A4:F6 as before; F5 date `d/m/yyyy`; F6 `1.0.0` |
| R4 | Document code | PARTIAL | PASS | Cover!B6 `DFOI_v1.0`; Test Statistics!C5 `=Cover!B6` |
| R5 | Record-of-change header | PASS | PASS | Cover!A10:F10 |
| R6 | Version format | FAIL | PASS | B11:B27 bare `0.0.1 ... 0.3.1, 1.0.0`, strictly ascending, a single `1.0.0` row (B27) |
| R7 | Dates ascending, one per sprint | PARTIAL | PARTIAL | ascending and real dates; still 3 rows on 27/11 (A21:A23) and 3 on 08/12 (A25:A27) |
| R8 | A/D/M codes | PARTIAL | PASS | D25:D26 `A,D,M`; D27 `M` |
| R9 | Reference = people, short change item | PARTIAL | PARTIAL | F25:F26 people; F11:F24 and F27 still file/branch paths; E11:E27 are long paragraphs |
| R10 | Test Cases title/meta | PARTIAL | PARTIAL | title still at B1 (ref D1); D3 `=Cover!B4`, D4 `=Cover!B5` fine |
| R11 | Environment block | FAIL | PASS | Test Cases!D5 has 7 numbered items (Client, Backend, Database "migrations up to 187", Mail, Build, Tools, Automated rows); no "001-016" or "14 widget tests" |
| R12 | List header | PASS | PASS | B8:F8 |
| R13 | No continuous, fields filled | FAIL | PASS | B9:B138 = 1.0 ... 130.0 in sequence, 130 rows, no empty field |
| R14 | Sheet Name valid | PASS | PASS | all 130 rows point to existing sheets |
| R15 | Statistics header | PASS | PASS | B1, C3:G5 (C5 now linked), Notes C6 |
| R16 | Table header | PASS | PASS | B10:H10 |
| R17 | Module rows | PASS | PASS | 1.0 ... 17.0 = sheet names |
| R18 | Formula-driven from module sheet | PARTIAL | PARTIAL | D11:G27 still nested `IF(COUNTIF(L..)...)` with per-sheet hard-coded ranges (`$L$12:$L$997`, `$L$12:$L$1004`, `$L$12:$L$990`); H11:H27 `=Sheet!B4` fine; values correct |
| R19 | Totals row | PASS | PASS | row 28 `SUM`: 858 / 0 / 0 / 1 / 859 |
| R20 | Rate labels | PARTIAL | PARTIAL | `Test Execution Rate`, `Test Pass Rate` in C30/C31 (ref D, trailing space); values E, "%" F |
| R21 | Execution formula | PASS | PASS | E30 `=(D28+E28)*100/(H28-G28)` = 100 |
| R22 | Pass formula | FAIL | PASS | E31 `=IF((H28-G28)=0,0,D28*100/(H28-G28))` = 100, same definition as the reference |
| R23 | No N/A/B block | PASS | PASS | none on Test Statistics |
| R24 | One fixed round | PARTIAL | PARTIAL | still "latest round with results" per module (nested IF); equals Round 3 today |
| R25 | Module header block | PARTIAL | PARTIAL | B4 is now a `COUNTIF(...,"TC-*")` formula on all 17 sheets (was typed on 7); but ranges differ (`$A$12:$A$1000`, `$A$12:$A$989`, `$A$11:$A$956` AI Schedule, `$A$12:$A$995`) and Pharmacist Work!B2 is not equal to the sheet name |
| R26 | Round rows count own column | PASS | PASS | rows 6/7/8 use F/I/L; recomputed totals R1 802/55/1/1, R2 808/50/0/1, R3 858/0/0/1 equal Cover!E27, Test Statistics and Report 5 5.4 |
| R27 | Header row 10 | PASS | PASS | |
| R28 | Group sub-headers | PASS | PASS | |
| R29 | ID format and order | PARTIAL | PARTIAL | unique and in sequence on 15 sheets; Consultation (129 IDs, numbers up to 130; jumps 32->127, 129->33, 43->130) and Admin Management (98 IDs; jumps 21->95, 97->22, 34->98) still out of order |
| R30 | Status vocabulary + validation | PARTIAL | PASS | 2,577 status cells all in {Passed, Failed, Pending, N/A}; every test-case row's F/I/L is covered by a `$R$2:$R$5` validation on all 17 sheets (recomputed: 0 uncovered) |
| R31 | Dates and tester | FAIL | PARTIAL | format `d/m/yyyy` everywhere; no status text left in date/tester columns (scan found none; Authentication!H65, AI Schedule!G30:H33, Medication Management!H62 are clean of status words). Still 21 result cells with missing tester or date: Authentication TC-AUTH-45 (R1 tester), Medication Management TC-MED-46 (R1 tester), Health Record TC-HR-05..17 (13 rows, R2 date and tester), Vitals Tracking TC-VIT-43/44 (R3 date), AI Schedule TC-AIS-17..20 (R1 date and tester). Tester is `ThinhPH` on 15 sheets, `PhuLM` only in 33 Medication cells |
| R32 | Three rounds populated | PASS | PASS | counts above |
| R33 | Numbered steps | not scanned | not scanned | sampled only (TC-SUB-10, TC-SUB-25 read fine) |

Tally before: PASS 16, PARTIAL 11, FAIL 5, not scanned 1.
Tally now: **PASS 23, PARTIAL 9, FAIL 0, not scanned 1** (33 rules).

### D2. Specific checks asked for
- Pass Rate = P*100/(Total-N/A): workbook E31 yes. Report 5: R1 93.47% (802/858), R2 94.17%, R3 100%; unit 99.66% (1188/1192); overall 99.80% (2046/2050). All arithmetic verified. PASS.
- Cover: bare versions, one 1.0.0 row, E27 round totals 802/808/858 with 55 / 50 / 0 Failed, 1 Pending in R1, 1 N/A, document code `DFOI_v1.0`, dates `d/m/yyyy`. PASS. Test Statistics!C5 = Cover!B6: confirmed.
- Test Cases No 1-130 continuous; B4 COUNTIF on all 17 module tabs; misplaced statuses cleared; D5 refreshed: confirmed (see R11, R13, R25, R31).
- TC-SUB-22 N/A (all three rounds N/A, note in O35); TC-SUB-10 and TC-SUB-25 mention VNPay / VietQR(PayOS) only, no MoMo: confirmed.
- Test Statistics sub total: 858 / 0 / 0 / 1 / 859 (D28:H28 cached values). Confirmed.
- Report 5: 5.1 Round 3 row `859 / 858 / 0 / 0 / 1` = workbook; 5.3 rows 1-17 and Sub total `859 / 858 / 0 / 0 / 1` = Test Statistics D11:H27 (Consultation 129, Subscription 55/54/0/0/1, Admin 98 ...); 5.4 per-module rows and Total `802/55/1/1`, `808/50/0/1`, `858/0/0/1` = recount of each sheet's rows 6-8. PASS. Unit rows 5.1: 256 + 936 = 1,192; 256 + 932 = 1,188; 4 Pending; case-type table 442 + 443 + 307 = 1,192.
- Report 5 minor leftovers: 5.3 headers read `Execution Rate` / `Pass Rate` (workbook `Test Execution Rate` / `Test Pass Rate`); 5.1 still contains the sentence "The workbook calls Pending cases Untested." although the workbook column is `Pending` (Test Statistics!F10 and every module tab). PARTIAL.

### D3. Comment [a] in 5.1
Only one comment exists in the doc (status OPEN, author phú lương Minh, created 2026-12-08T02:51Z, anchor `kix.yeqq7naa8trl`). Text, verbatim: **"không khớp số test cases ở table và conclusion"** (the test-case numbers in the table and the conclusion do not match). Its quoted anchor is the OLD 5.1 content: table Unit 1,136 / 1,135 / 1 / 0, System 847 / 830 / 6 / 11, Overall 1,983 / 1,965 / 7 / 11, and the conclusion "Overall, 1,983 of 1,983 test cases passed. Ten of the 17 modules passed every test case; ..." (the old sentence said 1,983 passed although the table said 1,965 passed and 7 failed).

Today's 5.1 (compared count by count):
- Table: Unit 1,192 / 1,188 / 0 / 4 / 0; Mobile 256 / 256; Backend 936 / 932 / 0 / 4; System 859 / 858 / 0 / 0 / 1; Overall 2,051 / 2,046 / 0 / 4 / 1.
- Conclusion: "Overall, 2,046 of 2,051 test cases passed, none failed, 1 is N/A (TC-SUB-22) and 4 are Pending; all 4 Pending are unit cases in FE-79". 2,046 / 2,051 / 0 / 1 / 4 all equal the Overall row; 1,192 + 859 = 2,051 and 1,188 + 858 = 2,046.
- 5.2 sentence "1,192 unit test cases ... 1,188 passed ... 4 Pending, all in FE-79" equals the Unit row.

Verdict: the mismatch is **no longer true**; table and conclusion agree on every count. The comment is stale but still OPEN and its anchored text no longer exists in that form, so it can be resolved. Also removed: the old "Ten of the 17 modules..." sentence.

### D4. "MoMo" in the Test Report workbook (every cell of every tab, case-insensitive)
- Cover!E20 (history row v0.1.5, 17/11): "VNPay / MoMo / PayOS" in the description of the original Subscription sheet. Historical record, expected to stay.
- Cover!E27 (v1.0.0): "MoMo removed from 'Subscription & Payment' ..." explanation of the change. Expected.
- Test Cases!F114 (pre-condition of the Subscription function): "(the app offers no MoMo option; TC-SUB-22 is N/A)". Expected.
- Subscription & Payment!B35, C35, D35: the TC-SUB-22 case itself (title, procedure, expected result with MoMo) kept deliberately, status N/A in all three rounds.
- Subscription & Payment!O34 (note of the neighbouring TC-SUB-21): names an automated test in which the word MoMo appears (a test-name fragment such as `isPaymentReturn...`); and O35: "N/A: MoMo is not offered in the app".
- Nothing in TC-SUB-10 / TC-SUB-25. Report 5 mentions MoMo only in the change-log line and in the 5.3 note.

### D5. Remaining items
- R7 PARTIAL: Cover has several same-day rows (27/11 x3, 08/12 x3).
- R9 PARTIAL: Cover!F11:F24, F27 are file/branch paths; E11:E27 long paragraphs.
- R10 PARTIAL: Test Cases title at B1, ref at D1 (cosmetic).
- R18 / R24 PARTIAL: Test Statistics uses nested latest-round IF with hard-coded ranges, not a plain Round 3 INDIRECT.
- R20 PARTIAL: rate labels in col C without trailing space (ref col D).
- R25 PARTIAL: B4 COUNTIF ranges differ per sheet (AI Schedule starts at row 11); Pharmacist Work!B2 differs from the sheet name.
- R29 PARTIAL: Consultation and Admin Management test-case IDs out of numeric order (Consultation reaches 130 with 129 cases).
- R31 PARTIAL: 21 result cells without tester or date (Authentication 1, Medication Management 1, Health Record 13, Vitals Tracking 2, AI Schedule 4); almost every row has the single tester ThinhPH.
- R33 not individually scanned.
- Report 5: 5.3 column names (`Execution Rate`/`Pass Rate` vs `Test ...`), stale sentence "The workbook calls Pending cases Untested.", comment [a] still open.
