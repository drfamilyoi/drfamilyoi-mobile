# Unit Test workbook: conformance with the Petties reference (08/12/2026)

Reference: Drive `1LLVfBRuSXey-9lgGWjA9f2YzbVOxgcCN` ("Petties_Unit Test", .xlsx, 136 sheets; read in full with openpyxl, formulas included).
Ours: Google Sheets "DFOI Unit Test" `1GRV2oiHtD0GVe9kzPGPNFJgy3uVtaOB6mbTVflMGS5s` (121 sheets = 4 + 117 functions). Read-only check.
Sampled function tabs: AuthService.register, F23_FamilyService.loadFamilyContext, F34_revokeInvite, F43_submitApplication, VitalsTrackingController.recordVitalReading, F104_post_ai_chat, F145_admin_payments, F188_duty_reminder. Cover, Functions, Statistics and the Guideline were read fully. Per-function totals for all 117 functions came from Statistics!A12:I128.

## (A) Rules deduced from the reference

Cell references in this section are Petties cells.

1. Sheet order is Guideline, Cover, Functions, Statistics, then one sheet per function.
2. The Guideline sheet holds the standard template text (A1 "Guideline to make and understand Unit Test Case", sections 1, 2.1, 2.2, 2.3).
3. Cover has B2 "UNIT TEST DOCUMENT". A4/A5/A6 are Project Name, Project Code, Document Code, with values in B. E4/E5/E6 are Creator, Issue Date, Version, with values in F.
4. Document Code is `<ProjectCode>_v1.0` (Cover!B6 "PVABP_v1.0").
5. Version is plain semver with no "v" prefix (Cover!F6 "1.0.0", B11 "0.0.1" ... B26 "1.0.0").
6. Issue Date is a real date (Cover!F5).
7. Record of change header is A10:F10: Effective Date, Version, Change Item, `*A,D,M`, Change description, Reference. Row 11 is "A", later rows are "A,D,M".
8. Every Record of change row is complete and the versions rise monotonically (A11:F26, 16 rows, no blanks).
9. Change description is one short line (E12 "Update test report follow the sprint"). Reference is the team names (F11 "Huyen, Tan, Uyen, Triet, Tuan").
10. The Functions sheet has a header block: A4/E4 Project Name, A5/E5 Project Code, A6/E6 "Normal number of Test cases/KLOC " (numeric, 131), A7/E7 Test Environment Setup Description (frameworks, DB, execution).
11. The Functions table header is row 10, A:H: No, Requirement Name, Class Name, Function Name, Function Code(Optional), Sheet Name, Description, Pre-Condition.
12. Rows are numbered 1..N. Requirement Name is the feature name, one row per feature function, and Class Name is a single class (C11 "AuthController").
13. Function Code (col E) is the bare `FE-nn` (E11 "FE-01"). Function Name (col D) is the formula `=E11&"_"&B11`. Sheet Name (col F) equals the tab name exactly.
14. Each function sheet's tab name is the Sheet Name in Functions!F, and the numbering is one scheme (FE-nn for code and order).
15. Statistics header: A2 "UNIT TEST REPORT". A4/A5/A6 are Project Name, Project Code, Document Code. D4/D5/D6 are Creator, Reviewer/Approver, Issue Date (values in F). A7 "Notes".
16. Statistics table header is row 11: No, Function code, Passed, Failed, Untested, N, A, B, Total Test Cases. Each row pulls the function sheet's row 7 (A7, C7, F7, L7, M7, N7, O7) via INDIRECT.
17. Sub total (B148) sums every column (`=SUM(C10:C147)` ...).
18. Rate rows below Sub total are labelled exactly "Test coverage" (D150 `=(C148+D148)*100/I148`), "Test successful coverage" (D151 `=C148*100/I148`), "Normal case", "Abnormal case", "Boundary case" (`=F148*100/I148` etc.), each with "%" in col E. The Guideline A8 names the same two terms.
19. Function sheet header block:
    - A2 Function Code (C2 "FE-07", bare code) and F2 Function Name (L2 human name).
    - A3 Created By (C3) and F3 Executed By (O3).
    - A4 Lines of code (C4) and F4 Lack of test cases (L4 `=IF(Functions!E6<>"N/A",SUM(C4*Functions!E6/1000,-O7),"N/A")`).
    - A5 Test requirement.
    - Row 6 labels: Passed, Failed, Untested, N/A/B, Total Test Cases.
    - Row 7 values: `=COUNTIF(F33:HQ33,"P")`, `"F"`, `=SUM(O7,-A7,-C7)`, COUNTIF of row 32 for N/A/B, `=COUNTA(E9:HT9)`. Ranges are deliberately wide (to column HQ).
20. UTCID header is on row 9 from F ("UTCID01"...). Rows are:
    - A10 "Condition" with B "Precondition" and input sub-headers.
    - One "O" per test case in the column of its UTCID.
    - A27 "Confirm" with B "Return" (HTTP code or return value).
21. Result block rows are: "Type (N/A/B)" (row 32), "Passed / Failed" (33), "Executed Date" (34), "Defect ID" (35). Nothing sits below Defect ID.
22. Executed Date is a real date, one consistent format (F34 2026-04-05).
23. Each function sheet has exactly one Condition/Confirm block.
24. Normal / Abnormal / Boundary appear in every function where it makes sense. Reference reality: 29 of 132 sheets have fewer than 5 TCs, and 45 of 132 lack at least one of N/A/B, so the reference does not enforce a minimum.
25. Untested = Total - Passed - Failed. Untested cases have no executed date.

## (B) Verification (ours vs reference)

| # | Rule | Verdict | Evidence | Suggested fix |
|---|---|---|---|---|
| 1 | Sheet order (A1) | PASS | Guideline, Cover, Functions, Statistics, then AuthService.register ... F188_duty_reminder | none |
| 2 | Guideline text (A2) | PASS | Guideline!A1:A48 is the template text, verbatim | none |
| 3 | Cover layout (A3) | PASS | Cover!B2 "UNIT TEST DOCUMENT"; A4:A6 and E4:E6 have the same labels; F4 ThinhPH | none |
| 4 | Document Code (A4) | PARTIAL | Cover!B6 "DFOI_Unit Test_v1.0" vs `PVABP_v1.0`. Statistics!B6 gives the same value. | Cosmetic. Use "DFOI_v1.0", or keep it (the Statistics B6 in the reference is `<code>_Test Report_v1.0`, so descriptive words are tolerated). |
| 5 | Version format (A5) | PARTIAL | Cover!F6 "1.0.0" is OK, but Record of change column B is "v0.0.1" ... "v0.3.1" (B11:B29) | Strip the "v" in column B. |
| 6 | Issue Date (A6) | PASS | Cover!F5 is a numeric date, 46364 = 08/12/2026 | none |
| 7 | Record header and A/D/M (A7) | PASS | Cover!A10:F10 identical; first row "A", later "M". M is legitimate, since the template allows A,D,M. | none |
| 8 | Record rows complete and unique (A8) | FAIL | Rows v0.1.5 (11/17), v0.2.1, v0.2.2, v0.2.3 (11/27) and v0.2.4 (12/4) carry only date and version. v0.1.5 has no Change Item, A/D/M or description. v0.2.1–0.2.3 and v0.2.4 have Change Item and "M" but empty description and reference. Version "v1.0.0" is used twice (the final two rows, both 12/8/2026). | Fill the five empty rows (or delete them). Make the second v1.0.0 row v1.0.1, or merge the two rows. |
| 9 | Change description style (A9) | PARTIAL | Descriptions are 300–900-character paragraphs (e.g. v0.1.3, v1.0.0). Reference column holds repo and branch paths, not people. | Shorten to one or two lines. Move the detail to docs/qa. Reference may name the authors as Petties does. Low priority. |
| 10 | Functions header block (A10) | PASS | Functions!E4 Dr.FamilyOi, E5 DFOI, E6 "Normal number of Test cases/KLOC " = 100, E7 environment | none |
| 11 | KLOC + environment (A10) | PASS | E6 numeric 100. E7 lists framework, DB/no-Supabase, mocks, and the 960/960 result. Longer than Petties but on the same topic. | none |
| 12 | Table header (A11) | PASS | Functions!A10:H10 identical labels | none |
| 13 | Numbering, requirement names (A12) | PASS | A11 "1" ... A127 "117". B has Report 3 requirement ids ("3.2.1 Register"), which is stronger than Petties' plain names. | none |
| 14 | Function Code / Function Name columns (A13) | PARTIAL | Ours: D11 "register" (static), E11 "FE-01_register" (code and name merged). Reference: E="FE-01", D=`=E&"_"&B` (D is the combined name, E the bare code). The columns are effectively swapped and there is no formula. | Make E bare "FE-01" and D `=E11&"_"&D?` The cleanest option is E="FE-01", D = `=E11&"_"&<function>`. The function name needs its own place, so put it in B or keep it in D with a different label. A reviewer will compare E. Minimum fix: E = bare FE-nn. |
| 15 | One class, one function per row (A12) | PARTIAL | Functions!C for FE-100 "FcmClient, Notification, Inbox, JobRun"; C for FE-90 "UserManagementController, UserManagementService"; D for FE-97 lists four endpoints; FE-81, FE-17 and FE-25 hold 30–42 TCs, some of them helper functions. Petties is also controller-level, so this is tolerated but visible. | Optional. Split or rename the multi-class rows. Low priority. |
| 16 | Sheet Name links (A13) | PASS | Functions!F11 `=HYPERLINK("#gid=397112322","AuthService.register")` points to the real tab | none |
| 17 | One naming and numbering scheme (A14) | FAIL | Two schemes in parallel. Tab F43_submitApplication has code FE-17 (Statistics row 17); tab F145_admin_payments has code FE-79; tab F188_duty_reminder has FE-117. Mobile tabs mix "AuthService.register" and "F17_saveVitals". The F-number is the old function number and the FE number is the new row. A reviewer opening tab F188 finds the title "FE-117". | Rename the tabs to `FE-nn_<name>` (or just `<name>`), then update Functions!F and the hyperlinks. Statistics is formula-linked, so it does not break. Highest-value cosmetic fix. |
| 18 | Statistics header (A15) | PASS | Statistics!A2 "UNIT TEST REPORT", Creator ThinhPH, Reviewer/Approver "All Members", Issue Date 12/8/2026, Notes in A7 | none |
| 19 | Statistics table (A16) | PASS | Statistics!A11:I11 identical headers. I12 `=AuthService.register!O7` etc. (direct references instead of INDIRECT, same cells). | none |
| 20 | Sub total (A17) | PASS | Statistics sub total: 1188 / 0 / 4 / 442 / 443 / 307 / 1192. N+A+B = 1192 and P+F+U = 1192, so it reconciles. | none |
| 21 | Rate row labels (A18) | FAIL | Statistics rows after Sub total are "Test Execution Rate" and "Test Pass Rate". The Petties Unit Test file calls them "Test coverage" and "Test successful coverage" (Statistics!B150/B151). The Guideline!A8 in our own workbook still says "Test coverage, Test successful coverage". So the relabelling of 08/12 diverges from both the reference and our own Guideline. The rows "Normal case", "Abnormal case", "Boundary case" match. | Revert the labels to "Test coverage" and "Test successful coverage" (or relabel both the Guideline text and this sheet consistently, but matching Petties is safer). |
| 22 | Rate formula (A18) | FAIL | Ours: Test Pass Rate = 100.00 (= Passed / (Passed+Failed)). Reference "Test successful coverage" = `C148*100/I148` = Passed / Total, which for our data is 1188/1192 = 99.66 %. Test Execution Rate 99.66 equals the reference "Test coverage" value `(P+F)*100/I`. So "Test coverage" matches in value but "Test successful coverage" does not (100.00 vs 99.66). | Use `=C*100/I` for the second rate. Then both rates read 99.66 % and 4 Untested explain the gap. |
| 23 | N/A/B percentages (A18) | PASS | 442/1192 = 37.08, 443/1192 = 37.16, 307/1192 = 25.76; sum 100 | none |
| 24 | Function header block (A19) | PASS | AuthService.register!A2:O7: Function Code, Function Name, Created By, Executed By, Lines of code, Lack of test cases, Test requirement, Passed/Failed/Untested/N/A/B/Total. Same positions (C, L, O). | none |
| 25 | Function Code cell is bare (A19) | PARTIAL | AuthService.register!C2 "FE-01_register" vs Petties C2 "FE-07"; F43_submitApplication!C2 "FE-17_submitApplication"; F145_admin_payments!C2 "FE-79_Admin payments, call quota ledger, pricing" (long); L2 holds the name. The name is therefore stated twice. | Make C2 the bare code ("FE-17"), consistent with fix 14. |
| 26 | Lack-of-test-cases formula (A19) | PASS | F34_revokeInvite!L4 `=IF(Functions!E6<>"N/A",SUM(C4*Functions!E6/1000,- O7),"N/A")`. Values are mostly negative (e.g. -16.1 at AuthService.register, with 9 LOC and 17 TCs), meaning the norm is exceeded. Positive in F145 (2.8). | none (the reference sheets are the same formula) |
| 27 | Counter ranges (A19) | PARTIAL | F34_revokeInvite!A7 `=COUNTIF(F20:J20,"P")`, L7 `=COUNTIF(F19:J19,"N")`, O7 `=COUNTA(F9:J9)`: exact width. Petties uses F33:HQ33, E32:HQ32, E9:HT9. Result is correct today but adding a UTCID column outside F:J is silently ignored. | Widen to F:HQ as in the reference. Low priority. |
| 28 | UTCID grid and O marks (A20) | PASS | Row 9 UTCID01.. from column F; "Condition / Precondition", "Confirm / Return" blocks; "O" marks per column (e.g. F23 and F188). | none |
| 29 | Result rows (A21) | PASS | AuthService.register rows: Type(N : Normal, A : Abnormal, B : Boundary), Passed/Failed, Executed Date, Defect ID. The label in B is longer than Petties' "Type (N/A/B)" but is the older template wording. | none |
| 30 | Executed Date consistent (A22) | FAIL | Mixed formats and types. AuthService.register: UTCID01–08 show "9/19/2026" and UTCID09–17 show text "2026-09-19". F145_admin_payments: "16/11/26" and "27/11/26". F23, F188: "08/12/26". Mobile sheets use m/d/yyyy, backend sheets dd/mm/yy. | Convert every cell to a real date and apply one format (dd/mm/yyyy, as Petties' ISO-like uniform dates). |
| 31 | Nothing below Defect ID (A21) | PARTIAL | Our extra row "Test (traceability)" sits directly under Defect ID on every sheet (e.g. AuthService.register row 37 holds test names). It is outside every formula range (P/F counted in row 33, types in row 32), so counts are unaffected and the layout of the reference rows is intact. It does add a non-template row. | Accept, because it is the evidence for each Passed case. If a strict match is wanted, move the content to docs/qa/2026-12-08-unit-test-traceability.md (already exists) and delete the row. |
| 32 | Number of TCs per function (A24) | PARTIAL | 12 of 117 functions have fewer than 5 TCs: FE-02 (4), FE-06 (3), FE-18 (4), FE-33 (3), FE-42 (3), FE-43 (4), FE-62 (4), FE-70 (3), FE-87 (3), FE-90 (3), FE-99 (4), FE-114 (4). Petties has 29 of 132, so we are better, but a reviewer may still ask. Lack of test cases is positive for none of these except where the LOC is high. | Optional: add 1–2 TCs to each, or add an explanation in Test requirement (the Guideline A14 asks for one when the norm is not met). |
| 33 | N/A/B coverage per function (A24) | PARTIAL | 17 of 117 functions lack at least one type. B = 0: FE-02, FE-18, FE-20 (also A = 0), FE-42, FE-43, FE-45, FE-55, FE-62, FE-65 (also N = 0, only 10 A), FE-67, FE-72, FE-78, FE-84, FE-90, FE-97. A = 0: FE-70, FE-87. Petties lacks types in 45 of 132. | Optional: add a boundary case to the B = 0 functions where a boundary exists. FE-65 (10 abnormal, 0 normal, fail-closed) is justified but should say so. |
| 34 | One Condition/Confirm block per sheet (A23) | PARTIAL | Sheets stack several blocks with "Source: Fnn_helper" separators: F43_submitApplication holds submitApplication plus "Source: F36_normalizeName", "Source: F37_payoutNameMatches" and further helpers; AuthService.register holds "Source: F03_validateEmail" and "Source: F04_authErrorText". Section label "Return" is sometimes "Expected" or "Exception (PharmError)". Petties has one block with Return. | Acceptable as grouping; at least rename the labels to "Return" and drop the F-numbers from the separators (see rule 35). |
| 35 | No stale references | FAIL | F145_admin_payments contains "Source: F146_fee_change - Input" / "- Expected" (F146 was retired and merged into F145). The Input/Expected labels also replace Precondition/Return. F43 refers to "F36_normalizeName" and "F37_payoutNameMatches" although no function F36/F37 exists in Functions. | Replace the separators with plain sub-headings ("Retired fee-change routes", "normalizeName") and use the standard row labels. |
| 36 | Untested handling (A25) | PASS | F145_admin_payments: Untested = 4, Passed 9, Total 13, P/F row has 9 entries, no date for the 4. Untested formula `=O7-SUM(A7,C7)` equals the reference. | none |

Totals: 36 rules checked. PASS 19, PARTIAL 11, FAIL 6.

Note on the traceability row: harmless to the layout and to every formula; keep it, or move it as in rule 31.

## (C) Prioritised fix list

Must fix (a reviewer comparing with Petties will see these first):
1. Statistics rate labels and formula. Statistics!B146/B147 (the two rows above "Normal case") should read "Test coverage" and "Test successful coverage". Test successful coverage = `Passed*100/Total` (99.66 %, not 100.00). Also reconcile with Guideline!A8, which uses the reference terms.
2. Cover Record of change. Fill or remove the five empty rows (v0.1.5, v0.2.1, v0.2.2, v0.2.3, v0.2.4). Remove the duplicate v1.0.0. Drop the "v" prefix in column B.
3. Executed Date: make every cell a real date in one format. Worst: AuthService.register!F34:V34 (mix of date and text), F145_admin_payments row 34, and the backend sheets in dd/mm/yy against the mobile sheets in m/d/yyyy.
4. Tab names against function codes. Tabs F43_..., F145_..., F188_... against FE-17, FE-79, FE-117 (Statistics!B, Functions!E, sheet C2). Use one scheme. Make Functions!E and each sheet's C2 the bare `FE-nn`.
5. Stale content in F145_admin_payments ("Source: F146_fee_change", "Input"/"Expected" labels) and F43_submitApplication ("F36_...", "F37_..." helper numbers).

Nice to have:
6. Functions!D/E: make E bare "FE-nn" and D `=E&"_"&name` as in the reference.
7. Widen the counter ranges (F:J to F:HQ, row 9 to HT) on every sheet.
8. Shorten Change description and make Reference the authors.
9. Add a TC or an explanation for the 12 functions under 5 TCs and a boundary case for the B = 0 functions (17 functions).
10. Split multi-class rows (FE-100, FE-90, FE-97) in Functions if time allows.
11. Decide whether to keep the "Test (traceability)" row (harmless).

## Could not read
Nothing blocked. Limits: Executed Date values were read for the 8 sampled sheets only. The 17 functions lacking a type and the 12 short functions come from the Statistics table (formula-linked to each sheet's row 7), not from opening every tab. The reference's Statistics E/F..I array formulas were read as INDIRECT per-row pulls from row 7.

## C. Re-verification 08/12 (after Task 12a)

Read-only re-check of the live "DFOI Unit Test" workbook `1GRV2oiHtD0GVe9kzPGPNFJgy3uVtaOB6mbTVflMGS5s` (121 tabs: Guideline, Cover, Functions, Statistics, FE-01 ... FE-117). Read in full: Cover A1:F40, Functions A1:H130 (values and formulas for D11:F127), Statistics A1:I140 (values and formulas). Function tabs opened: FE-01, FE-05, FE-07, FE-17, FE-19 (top half), FE-25 (header), FE-38, FE-79, FE-86, FE-117 (10 tabs, formulas read on FE-07, date cell types on FE-01, FE-79, FE-117).

Sheet-wide checks:
- Statistics sub total (row 131) = 1,188 / 0 / 4 / 442 / 443 / 307 / 1,192. N+A+B = 1,192 and P+F+U = 1,192. Matches the expected figures.
- No #REF! / #ERROR! / #N/A in Statistics A1:I140 or Functions A1:H130 (every returned value is text or a number).
- Functions!F11:F127: 117 `=HYPERLINK("#gid=...","<tab>")` formulas. The label equals the real tab title and the gid exists in the sheet list on every row spot-checked (FE-01, 05, 06, 22, 35, 41, 45, 52, 70, 79, 95, 100, 110, 117). All 117 tab titles in the workbook are `FE-nn_<function>`.
- Statistics!F6 is a real date (46364) shown as 08/12/2026; Statistics!B6 and Cover!B6 both show `DFOI_v1.0`.

| # | Rule | Before | Now | Evidence |
|---|---|---|---|---|
| 1 | Sheet order | PASS | PASS | Guideline, Cover, Functions, Statistics, then the FE tabs |
| 2 | Guideline text | PASS | PASS | not changed |
| 3 | Cover layout | PASS | PASS | Cover!B2, A4:A6, E4:E6 intact |
| 4 | Document Code | PARTIAL | PASS | Cover!B6 `DFOI_v1.0`, Statistics!B6 same |
| 5 | Version format | PARTIAL | PASS | Cover!B11:B (0.0.1 ... 0.3.1, 1.0.0), F6 `1.0.0`, no "v" |
| 6 | Issue Date | PASS | PASS | Cover!F5 numeric, `dd/mm/yyyy` |
| 7 | Record header and A/D/M | PASS | PASS | A10:F10 unchanged |
| 8 | Record rows complete, unique | FAIL | PASS | Empty rows (0.1.5, 0.2.1-0.2.4) gone; every row has item, A/M, description, reference; one 1.0.0 row; versions rise 0.0.1 > ... > 0.1.4 > 0.2.5 > 0.3.1 > 1.0.0 |
| 9 | Change description style | PARTIAL | PARTIAL | Cover!E11:E (v0.1.2, v0.1.3, v1.0.0) are still 300-900-character paragraphs; Reference column holds repo/branch paths, not people |
| 10 | Functions header block | PASS | PASS | Functions!E4:E7 |
| 11 | KLOC + environment | PASS | PASS | E6 100, E7 text updated to 960/960 |
| 12 | Table header | PASS | PASS | Functions!A10:H10 |
| 13 | Numbering, requirement names | PASS | PASS | A11:A127 = 1..117, B has Report 3 ids |
| 14 | Function Code / Function Name | PARTIAL | PASS | E11 `FE-01` (bare); D11 `=E11&"_"&"register"`; same on all 117 rows (formula checked D11:F127) |
| 15 | One class, one function per row | PARTIAL | PARTIAL | Functions!C110 "FcmClient, Notification, Inbox, JobRun", C100 two classes, D107 lists four endpoints; unchanged |
| 16 | Sheet Name links | PASS | PASS | F11:F127 HYPERLINK to the existing gid, label = tab title |
| 17 | One naming and numbering scheme | FAIL | PARTIAL | Tabs are now `FE-nn_<name>`, Functions!E, tab C2 (`=Functions!E17`) and Statistics all agree. Left over: physical tab order does not follow the numbering (FE-06 sits before FE-05; FE-04 sits after FE-16) |
| 18 | Statistics header | PASS | PASS | Statistics!A2, A4:F6 |
| 19 | Statistics table | PASS | PASS | Statistics!A11:I11; B12 `=Functions!D11` shows `FE-01_register` (full name, not the bare code); C12:I12 direct refs to `'FE-01_register'!A7 ... O7` |
| 20 | Sub total | PASS | PASS | Row 131 `=SUM(C12:C128)` ...; 1,188 / 0 / 4 / 442 / 443 / 307 / 1,192 |
| 21 | Rate row labels | FAIL | PASS | Statistics!B133 "Test coverage", B134 "Test successful coverage", then Normal / Abnormal / Boundary case, each with "%" |
| 22 | Rate formula | FAIL | PASS | D133 `=(C131+D131)*100/I131`, D134 `=C131*100/I131`; both 99.66 |
| 23 | N/A/B percentages | PASS | PASS | 37.08 / 37.16 / 25.76 |
| 24 | Function header block | PASS | PASS | FE-07 A2:O7: C2 `=Functions!E17`, L2 `=MID(Functions!D17,LEN(C2)+2,200)`, L4 formula intact |
| 25 | Function Code cell is bare | PARTIAL | PASS | C2 = `FE-01`, `FE-05`, `FE-07`, `FE-17`, `FE-19`, `FE-25`, `FE-38`, `FE-79`, `FE-86`, `FE-117` on the ten sampled tabs; the name is only in L2 |
| 26 | Lack-of-test-cases formula | PASS | PASS | FE-07!L4 same formula |
| 27 | Counter ranges | PARTIAL | PARTIAL | FE-07!A7 `=COUNTIF(F20:J20,"P")`, L7 `=COUNTIF(F19:J19,"N")`, O7 `=COUNTA(F9:J9)`: exact width, not F:HQ. Correct today |
| 28 | UTCID grid and O marks | PASS | PASS | Seen on all ten tabs |
| 29 | Result rows | PASS | PASS | Type / Passed-Failed / Executed Date / Defect ID on all ten tabs |
| 30 | Executed Date consistent | FAIL | PASS | FE-01!F48:G48, FE-79!F47:G47 and FE-117!F21:G21 are numeric dates with pattern `dd/mm/yyyy`; FE-01 now 19/09/2026 for all 17 cases (was mixed date/text); FE-07, FE-38, FE-86, FE-117 all `dd/mm/yyyy`. Untested cases in FE-79 have no date |
| 31 | Nothing below Defect ID | PARTIAL | PARTIAL | FE-01 row 50 still has "Test (traceability)". FE-07, FE-117, FE-38, FE-86, FE-79 end at Defect ID. The row is inconsistent across sheets and Statistics!B7 and the Cover v1.0.0 text still say it exists on every sheet |
| 32 | Number of TCs per function | PARTIAL | PARTIAL | Same 12 functions under 5 TCs (Statistics!I13, I17, I29, I44, I53, I54, I73, I81, I98, I101, I110, I125) |
| 33 | N/A/B coverage per function | PARTIAL | PARTIAL | Same 17: B = 0 in FE-02, 18, 20, 42, 43, 45, 55, 62, 65, 67, 72, 78, 84, 90, 97; A = 0 in FE-20, 70, 87; N = 0 in FE-65 |
| 34 | One Condition/Confirm block per sheet | PARTIAL | PARTIAL | FE-01 and FE-17 still stack blocks with separators `Source: validateEmail`, `Source: normalizeName`, `Source: payoutNameMatches`, `Source: PickedDoc`; the Fnn_ prefix is gone. FE-79 has two extra separators. Return/Expected labels vary ("Expected" on FE-38, FE-86) |
| 35 | No stale references | FAIL | PARTIAL | `Source: F146_fee_change` and `F36_`, `F37_` are gone. Still in FE-79: separator rows `Source: ... retired fee-change routes (ex F146) - Precondition / - Return` (FE-79!A34, A41) and "(ex F146)" in FE-79!C5 |
| 36 | Untested handling | PASS | PASS | FE-79: Untested 4, Passed 9, Total 13, nine dates |

### Counts

| | PASS | PARTIAL | FAIL |
|---|---|---|---|
| Before (section B) | 19 | 11 | 6 |
| Now | 27 | 9 | 0 |

Moved to PASS: 4, 5, 8, 14, 21, 22, 25, 30. FAIL to PARTIAL: 17, 35. Nothing regressed.

### Still not PASS (sheet!cell, must-fix?)

1. Rule 31, FE-01_register!row 50 (and the same row on other mobile tabs not sampled): "Test (traceability)" row stays on some sheets only. Statistics!B7 and Cover!E (v1.0.0) describe it as present on every sheet. Should-fix, not blocking: either delete the row everywhere or make the two descriptions accurate. Not a must-fix.
2. Rule 35, FE-79 (`...pricing`)!A34, A41, C5: "ex F146" in the separator text and Test requirement. Cosmetic, should-fix (rename to "retired fee-change routes").
3. Rule 17, tab order: FE-06_HealthRecordController.saveVitals is placed before FE-05_updateProfile, and FE-04_resetPassword after FE-16_acceptInvite. Names, codes and links are consistent, so this is cosmetic. Optional (drag the two tabs).
4. Rule 9, Cover!E11:F (long paragraphs, repo paths in Reference). Optional.
5. Rule 27, counter ranges F:J instead of F:HQ on every tab. Optional.
6. Rule 34, helper blocks with `Source: <helper>` on FE-01, FE-17, FE-79 and mixed Return/Expected labels. Optional.
7. Rule 15, multi-class rows FE-97, FE-100, FE-90. Optional.
8. Rules 32/33, 12 functions under 5 TCs and 17 missing a type. The reference has 29 and 45, so it is tolerated. Optional.

Minor observations (not in the rule list): Cover!A11:A (Record effective dates) still use `M/D/YYYY` while Cover!F5 uses `dd/mm/yyyy`; Statistics!B12:B128 show the full name (`FE-01_register`) from Functions!D rather than the bare code; older Record descriptions (v0.1.1-v0.1.4) still cite the retired `F116-F188` numbering. None is a must-fix.

Verdict: no FAIL left and no must-fix; remaining items are cosmetic. Only the traceability-row description (item 1) is worth a one-line fix before hand-in.
