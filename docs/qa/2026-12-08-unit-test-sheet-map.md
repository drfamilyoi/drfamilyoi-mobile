# Unit Test sheet map (target structure, 08/12/2026)

Rule: one sheet = one business function of the SRS (3.2–3.10). A merge moves every UTCID column of the source sheet
into the target sheet; no UTCID is dropped. Sheet name format: `<Function code>_<Class.function>` as Petties.

## Mobile (F01–F90)

| Target sheet (new name) | Source sheets merged in | Test file(s) |
|---|---|---|
| F01_AuthService.register | F01_normalizePhone, F03_validateEmail, F40_PasswordRules | test/auth_test.dart |
| F04_AuthService.signIn | F04_authErrorText | test/auth_test.dart |
| F05_AuthService.signInWithGoogle | F05_googleAvatarToAdopt | test/auth_test.dart |
| F21_PersonalProfile.updateProfile | F09_initials, F10_dmy_isoDate, F11_bmi, **F21_save (orphan, not in Functions/Statistics today)** | test/profile_test.dart |
| F17_HealthRecord.saveVitals | (unchanged) | test/health_record_controller_test.dart |
| F23_FamilyService.loadFamilyContext | old F23_hasHostedGroup (function deleted) | test/family_service_test.dart |
| F24_FamilyService.loadMyFamily | (unchanged, rewritten tests) | test/family_service_test.dart |
| F25_FamilyService.loadJoinedGroup | (unchanged) | test/family_service_test.dart |
| F26_FamilyService.setMemberDeputy | old F26_addFamilyMember (function deleted) | test/family_service_test.dart |
| F27_FamilyService.setMemberSection | old F27_updateFamilyMember (function deleted) | test/family_service_test.dart |
| F28_FamilyService.removeFamilyMember | (unchanged) | test/family_service_test.dart |
| F32_FamilyService.getActiveInvite | (unchanged) | test/family_service_test.dart |
| F33_FamilyService.createInvite | (unchanged) | test/family_service_test.dart |
| F34_FamilyService.revokeInvite | (unchanged) | test/family_service_test.dart |
| F35_FamilyService.acceptInvite | (unchanged) | test/family_service_test.dart |
| F43_PharmacistRepo.submitApplication | F36_normalizeName, F37_payoutNameMatches, F38_isValidLicenceNumber, F41_PickedDoc, and Functions row F39 (duplicate pointer to F03; delete the row) | test/rules_test.dart, test/pharmacist_registration_test.dart |
| F44_PharmacistRepo.applicationStatus | (unchanged) | test/pharmacist_registration_test.dart |
| F46_Vitals.recordVitalReading | F46_validationError, F47_classifyBloodPressure, F48_classifyGlucose | test/vital_reading_test.dart |
| F49_Vitals.selectPeriod | (unchanged) | test/vitals_tracking_controller_test.dart |
| F62.. F78 AI chat (F62, F70, F77, F78) | (unchanged) | test/ai_chat_test.dart, ai_chat_history_test.dart, ai_feedback_test.dart |
| F80_MedicationPlan.saveMedicationPlan | F79_fmtQty_parseQty, F80_Dosage, F85_classifyDose, F88_formFromDosageForm | test/dosage_test.dart, medication_alarm_test.dart, s19_dictionary_test.dart |
| F90_DrugSuggester | (unchanged) | test/s19_dictionary_test.dart |

## Backend (F91–F188)

| Target | Source merged in | Reason |
|---|---|---|
| F103_AiService.metered | F91_ChatMessage_parse, F92_SpendCap | AI chat quota family |
| F104_post_ai_chat | F178_JsonCache | cache sits in front of AI chat reads |
| F145_admin_payments | F146_fee_change | feature retired (migration 090/131–134); 2 tests |
| F148_pharmacist_apply | F149_LicenceRules, F150_pharmacist_helpers | same endpoint |
| F172_auth_gate | F173_EnvPropertySourceLoader | "Authentication & configuration" |
| F120_request_sweep_job, F188_duty_reminder | (unchanged, tests added in Tasks 4–5) | below 5 TCs |

Everything else in F93–F187 stays one sheet per row (already controller/service granularity).

## Counts (Task 6 executed 08/12/2026 on the live workbook)

Safety copy: `DFOI_Unit Test_backup_2026-12-08` (Drive id 15EhYMxWufBi8tNoJM0oB_RM6VmDrSYfw1kcDyWS2pCQ).

State found at the start of Task 6: the mobile merges and the backend merges F91+F92 to F103, F178 to F104, F149+F150 to F148,
F173 to F172 were already in the workbook (tab names are Petties style `Class.function` or `F<nn>_<name>`, not the F-code
names written above; Functions and Statistics already had 118 rows). Task 6 therefore did the remaining work only.

| | Before Task 6 | After Task 6 |
|---|---|---|
| Tabs (incl. Guideline, Cover, Functions, Statistics) | 122 | 121 |
| Function tabs | 118 | 117 |
| Functions / Statistics rows | 118 / 118 | 118 / 118 (Task 7 deletes the F146 row) |
| Sub total TCs | 1,185 | 1,192 |
| Passed / Failed / Untested | 1,145 / 0 / 40 | 1,188 / 0 / 4 |

Tabs that changed (old tab to new tab, TCs total = N/A/B, status):

| Old tab | New tab | TCs | N / A / B | Status |
|---|---|---|---|---|
| F23_hasHostedGroup | F23_FamilyService.loadFamilyContext | 5 | 2 / 1 / 2 | 5 P |
| F24_loadMyFamily | F24_loadMyFamily | 9 (8 + shared signed-out guard) | 3 / 2 / 4 | 9 P |
| F25_loadJoinedGroup | F25_loadJoinedGroup | 9 (8 + shared signed-out guard) | 3 / 3 / 3 | 9 P |
| F26_addFamilyMember | F26_FamilyService.setMemberDeputy | 5 | 2 / 1 / 2 | 5 P |
| F27_updateFamilyMember | F27_FamilyService.setMemberSection | 5 | 2 / 1 / 2 | 5 P |
| F28_removeFamilyMember | F28_removeFamilyMember | 5 | 1 / 2 / 2 | 5 P |
| F32_getActiveInvite | F32_getActiveInvite | 5 | 1 / 2 / 2 | 5 P |
| F33_createInvite | F33_createInvite | 5 | 1 / 2 / 2 | 5 P |
| F34_revokeInvite | F34_revokeInvite | 5 | 1 / 2 / 2 | 5 P |
| F35_acceptInvite | F35_acceptInvite | 5 | 1 / 2 / 2 | 5 P |
| F120_request_sweep_job | F120_request_sweep_job | 6 | 2 / 2 / 2 | 6 P |
| F188_duty_reminder | F188_duty_reminder | 5 | 1 / 2 / 2 | 5 P |
| F145_admin_payments + F146_fee_change (deleted) | F145_admin_payments | 13 | 6 / 6 / 1 | 9 P, 4 Untested (the four F146 additional scenarios have no test behind them) |

Tabs already merged before Task 6 and verified (row 7 totals = number of UTCID columns, no change made):
AuthService.register 17, AuthService.signIn 4, AuthService.signInWithGoogle 5, PersonalProfileController.updateProfile 14,
F43_submitApplication 35, VitalsTrackingController.recordVitalReading 31, MedicationPlanService.saveMedicationPlan 30,
F103_AiService_metered 8, F104_post_ai_chat 17, F148_pharmacist_apply 42, F172_auth_gate 7. All Passed, 0 Failed.

Open points handed to Task 7: header cells C2 and L2 of every tab are formulas into Functions (for example
`=Functions!E7`); Functions rows 7, 10, 11 still name hasHostedGroup, addFamilyMember, updateFamilyMember and must become
loadFamilyContext, setMemberDeputy, setMemberSection. The Functions row for F146 (FE-80) and its Statistics row must be removed.
The Statistics numbers for the changed tabs above must be refreshed (they are values or formulas, check first).

## Final counts (Task 7 executed 08/12/2026, live workbook as baseline)

Safety copy: `DFOI_Unit Test_backup_task7_2026-12-08` (Drive id 1H_6CJ8y0nQZU02wIyu5gD6gshZZQQEsYgK-lkqRrsS0).

| | Value |
|---|---|
| Tabs (incl. Guideline, Cover, Functions, Statistics) | 121 |
| Function tabs | 117 |
| COUNTA Functions rows (F11:F127) | 117 |
| COUNTA Statistics rows (B12:B128) | 117 |
| Sub total Passed / Failed / Untested | 1,188 / 0 / 4 (all 4 in F145) |
| Sub total N / A / B | 442 / 443 / 307 |
| Sub total Total TCs | 1,192 |
| Issue Date (Cover and Statistics) | 12/8/2026 |
| Document Code / Version | DFOI_Unit Test_v1.0 / 1.0.0 (Cover record row v1.0.0 added) |

## Counts after Task 11d (traceability pass, 08/12/2026)

Backups: Unit Test `17mWrulWEQnWmyMSCvvvRtofYjF5pKYQwiH4C7xKTXuk`, Test Report `1kyXdCIyQp-Kuuqga7Qd00mXtqhBltRlxLbFnDQJ3SJ4`, Report 5 `16bLvy9HK3WsaqHyiHCKCiSDA8EzLxkE1GmAdUsVnAW8`.

| | Value |
|---|---|
| Function tabs = Functions rows = Statistics rows | 117 / 117 / 117 |
| Sub total Passed / Failed / Untested | 1,188 / 0 / 4 (all 4 in F145) |
| Sub total N / A / B | 442 / 443 / 307 (sum 1,192) |
| Sub total Total TCs | 1,192 |
| Test Execution Rate = (Passed+Failed)/Total | 99.66 % |
| Test Pass Rate = Passed/(Passed+Failed) | 100.00 % |
| Tabs with a "Test (traceability)" row (12 mobile + F148 + F169) | F43 row 117, F44 row 29, Vitals row 123, F49 row 33, F77 row 36, F78 row 31, MedicationPlanService row 92, F148 row 101, F169 row 46 (plus the tabs done earlier) |
| Functions!H re-cited | rows 11, 14, 15, 27, 28, 29, 30, 33, 34, 35, 91, 110 |
| Mobile tests added in this effort | 57 family + 23 pharmacist / rules / feedback / vitals / dosage = 80; backend +8 (F120, F188) = 88 |
| Backend `./mvnw test` | 960 / 960 |
