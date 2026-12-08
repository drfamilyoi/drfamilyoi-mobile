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

## Counts (fill in after Tasks 3–5 and the baseline)
| | Before | After |
|---|---|---|
| Functions rows | 137 | |
| Tabs | 137 | |
| Statistics rows | 136 | |
| Sub total TCs | 1,154 | |
