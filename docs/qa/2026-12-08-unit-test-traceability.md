# Unit-test traceability: TC to test (Task 11a)

Date 08/12/2026. Read-only audit of the "DFOI Unit Test" workbook (id `1GRV2oiHtD0GVe9kzPGPNFJgy3uVtaOB6mbTVflMGS5s`) against the tests in `test/` (mobile, branch `test/report5-remediation`) and `src/test/java/com/dfoi/drfamilyoi/` (backend `drfamilyoi-backend-java`, same branch name). Every UTCID column was read from the tab and matched by inputs and expected result.

Verdicts: **BACKED** = a test asserts that scenario. **GAP** = nothing asserts it. **STALE** = the scenario describes behaviour the code no longer has (or an input that cannot exist), the sheet text must be re-specified.
`weak` in the test column = the scenario is asserted, but only partly (message text or literal value not pinned). It still counts as BACKED; the tightening is in the work list.

Path shorthand: mobile files are under `test/`; backend `PCT` = `controller/PharmacistControllerTest`, `LIO` = `controller/LicenceIssuedOnAndNoExpiryTest`, `PST` = `service/PharmacistServiceTest`.

## Summary

| Sheet | Tab | TCs | BACKED | GAP | STALE | weak (in BACKED) |
|---|---|---|---|---|---|---|
| FE-01 register | `AuthService.register` | 17 | 16 | 0 | 1 | 4 |
| FE-03 signInWithGoogle | `AuthService.signInWithGoogle` | 5 | 5 | 0 | 0 | 0 |
| FE-04 resetPassword | `AuthService.resetPassword` | 7 | 4 | 3 | 0 | 0 |
| FE-05 updateProfile | `PersonalProfileController.updateProfile` | 14 | 14 | 0 | 0 | 0 |
| FE-06 saveVitals | `F17_saveVitals` | 3 | 3 | 0 | 0 | 0 |
| FE-17 submitApplication | `F43_submitApplication` | 35 | 19 | 9 | 7 | 4 |
| FE-18 applicationStatus | `F44_applicationStatus` | 4 | 0 | 4 | 0 | 0 |
| FE-19 recordVitalReading | `VitalsTrackingController.recordVitalReading` | 31 | 31 | 0 | 0 | 0 |
| FE-20 selectPeriod | `F49_selectPeriod` | 5 | 5 | 0 | 0 | 5 |
| FE-23 vote | `F77_ctrl_vote` | 7 | 7 | 0 | 0 | 0 |
| FE-24 setReason | `F78_ctrl_setReason` | 5 | 4 | 1 | 0 | 0 |
| FE-25 saveMedicationPlan | `MedicationPlanService.saveMedicationPlan` | 30 | 29 | 0 | 1 | 1 |
| **Mobile total** | | **163** | **137** | **17** | **9** | **14** |
| FE-81 POST pharmacist-applications | `F148_pharmacist_apply` | 42 | 42 | 0 | 0 | 0 |
| FE-100 push delivery | `F169_push_delivery` | 14 | 14 | 0 | 0 | 0 |
| **Backend total** | | **56** | **56** | **0** | **0** | **0** |
| **Grand total** | | **219** | **193** | **17** | **9** | **14** |

Headline: the earlier audit's "about 118 mobile TCs unbacked" was mostly a **citation** problem (the sheet names the wrong file or an old file that never existed). Real tests exist for 137 of 163 mobile TCs. The real gaps are 17 GAP + 9 STALE mobile TCs, concentrated in FE-17/FE-18 (the pharmacist registration service has no test at all), FE-04 (three password boundaries), FE-24 (one) and weak assertions. Backend is fully backed; only the Source lines need correcting (11d).

---

## FE-01 register (`AuthService.register`)

Real tests: `auth_test.dart` groups `normalizePhone` and `validateEmail`, `authErrorText · mất mạng`. The tab covers three functions (normalizePhone 01-08, validateEmail 09-16, authErrorText 17).

| UTCID | type | scenario | test (file :: name) | verdict |
|---|---|---|---|---|
| 01 | N | normalizePhone('0912345678') = +84912345678 | auth_test.dart :: normalizePhone > accepts every shape a Vietnamese user types (loop, input '0912345678') | BACKED |
| 02 | N | '912345678' | same loop, input '912345678' | BACKED |
| 03 | N | '84912345678' | same loop | BACKED |
| 04 | B | '+84912345678' | same loop | BACKED |
| 05 | N | '+84 912 345 678' | same loop | BACKED |
| 06 | N | '0912.345.678' | same loop | BACKED |
| 07 | A | '(84) 912-345-678' | same loop | BACKED |
| 08 | B | '0812345678' = +84812345678 (leading 8 kept) | auth_test.dart :: normalizePhone > does not eat a leading 8 that is part of the number | BACKED |
| 09 | N | validateEmail 'a@b.co' = null | auth_test.dart :: validateEmail > accepts ordinary addresses (loop, 'a@b.co') | BACKED |
| 10 | N | 'ban.lan+rx@drfamilyoi.com' = null | same loop | BACKED |
| 11 | N | 'x@sub.domain.vn' = null | same loop | BACKED |
| 12 | A | '' returns "Email không hợp lệ" | auth_test.dart :: validateEmail > rejects malformed ones (isNotNull only). Code returns **'Vui lòng nhập email.'** for '' (`validateEmail` in auth_service.dart:353) | STALE |
| 13 | A | 'nope' returns "Email không hợp lệ" | same test, 'nope' (weak: isNotNull, text not asserted) | BACKED |
| 14 | B | 'a@b' | same test (weak) | BACKED |
| 15 | A | 'a@@b.co' | same test (weak) | BACKED |
| 16 | A | '@b.co' | same test (weak) | BACKED |
| 17 | N | authErrorText(AuthException('Email already registered')) contains 'đã được đăng ký' | auth_test.dart :: authErrorText · mất mạng > lỗi auth thật vẫn giữ nguyên câu tiếng Việt của nó | BACKED |

BACKED 16 · GAP 0 · STALE 1

## FE-03 signInWithGoogle (`AuthService.signInWithGoogle`)

Function under test is `googleAvatarToAdopt`. Test file `auth_test.dart`, group `Google profile photo`.

| UTCID | type | scenario | test (file :: name) | verdict |
|---|---|---|---|---|
| 01 | N | existing null, Google photo given: adopt photo | auth_test.dart :: Google profile photo > is adopted when the app profile has no avatar (`googleAvatarToAdopt(null, photo)`) | BACKED |
| 02 | B | existing '  ': adopt photo | same test (`'  '`) | BACKED |
| 03 | N | existing custom.jpg, Google photo: null | auth_test.dart :: Google profile photo > never overwrites an avatar selected inside the app | BACKED |
| 04 | A | existing null, photo null: null | auth_test.dart :: Google profile photo > ignores a missing Google photo (`null, null`) | BACKED |
| 05 | B | existing null, photo '  ': null | same test (`null, '  '`) | BACKED |

BACKED 5 · GAP 0 · STALE 0

## FE-04 resetPassword (`AuthService.resetPassword`)

The sheet cites no file. The function is `PasswordRules.of` (lib/pharmacist/data/rules.dart). Tests: `rules_test.dart` group `BR-06 · mật khẩu` (4 tests). `auth_test.dart` `validatePassword` is a different function (8 chars, three rules) and does not back these TCs.

| UTCID | type | scenario | test (file :: name) | verdict |
|---|---|---|---|---|
| 01 | N | 'MatKhauManh12', notReused true: ok true | rules_test.dart :: BR-06 · mật khẩu > đủ 12 ký tự, có hoa/thường/số | BACKED |
| 02 | A | 'MatKhau12': longEnough false | rules_test.dart :: BR-06 · mật khẩu > ngắn hơn 12 thì trượt | BACKED |
| 03 | A | 'MatKhauRatDaiNhung': mixedCase false | rules_test.dart :: BR-06 · mật khẩu > thiếu số thì trượt | BACKED |
| 04 | A | 'MatKhauManh12', notReused false: ok false | rules_test.dart :: BR-06 · mật khẩu > Supabase báo trùng mật khẩu cũ thì không ok | BACKED |
| 05 | B | 'MatKhau1234' (11 chars): longEnough false | none. Test must assert `PasswordRules.of('MatKhau1234').longEnough == false` | GAP |
| 06 | B | 'MatKhau12345' (exactly 12): longEnough true, ok true | none. Test must assert `of('MatKhau12345').longEnough == true` and `.ok == true` | GAP |
| 07 | A | 'matkhaumanh12' (no upper case): mixedCase false | none. Test must assert `of('matkhaumanh12').mixedCase == false` | GAP |

BACKED 4 · GAP 3 · STALE 0

## FE-05 updateProfile (`PersonalProfileController.updateProfile`)

Tab covers the controller (01-02) and helpers in `profile_service.dart` (initials 03-06, dmy/isoDate 07-10, bmi 11-14). The helpers are tested in `profile_test.dart`, which the sheet does not cite.

| UTCID | type | scenario | test (file :: name) | verdict |
|---|---|---|---|---|
| 01 | A | save with blank name '   ': false, 0 update calls, error 'Vui lòng nhập họ và tên.' | personal_profile_test.dart :: PersonalProfileController > rejects a blank name without writing | BACKED |
| 02 | N | save '  Trần Minh Huy  ': trimmed, 1 call, phone and health record unchanged | personal_profile_test.dart :: PersonalProfileController > saves editable fields but leaves phone and health record intact | BACKED |
| 03 | N | initials('Nguyễn Thị Lan') = 'TL' | profile_test.dart :: initials use the last two words of a Vietnamese name | BACKED |
| 04 | N | initials('Anh Khoa Đỗ Văn') = 'ĐV' | same test | BACKED |
| 05 | B | initials('Lan') = 'L' | same test | BACKED |
| 06 | A | initials('  ') = '?' | same test | BACKED |
| 07 | N | dmy(DateTime(1957,5,12)) = '12/05/1957' | profile_test.dart :: dates render Vietnamese order, and null renders as a dash | BACKED |
| 08 | A | dmy(null) = '—' | same test | BACKED |
| 09 | N | isoDate(1957-05-12) = '1957-05-12' | same test | BACKED |
| 10 | A | isoDate(null) = null | same test | BACKED |
| 11 | N | bmi(54,158) ≈ 21.6 | profile_test.dart :: BMI needs both halves and never divides by zero | BACKED |
| 12 | A | bmi(54,null) = null | same test | BACKED |
| 13 | A | bmi(null,158) = null | same test | BACKED |
| 14 | B | bmi(54,0) = null | same test | BACKED |

BACKED 14 · GAP 0 · STALE 0

## FE-06 saveVitals (`F17_saveVitals`)

| UTCID | type | scenario | test (file :: name) | verdict |
|---|---|---|---|---|
| 01 | N | saveVitals('AB+',170,68): true, record AB+, bmi ≈ 23.53 | health_record_controller_test.dart :: controller creates, edits, and removes every health-record field (first saveVitals) | BACKED |
| 02 | B | saveVitals(null,null,null): all null | same test (last saveVitals, asserts bloodType/heightCm/weightKg null) | BACKED |
| 03 | A | repository fails 'Mất kết nối': false, record keeps 'O+', error contains message | health_record_controller_test.dart :: controller exposes repository failures and keeps the last record | BACKED |

BACKED 3 · GAP 0 · STALE 0

## FE-17 submitApplication (`F43_submitApplication`)

The cited `test/pharmacist_registration_test.dart` does not exist. Current code (`PharmacistRepo.submitApplication`, lib/pharmacist/data/pharmacist_repo.dart:233) validates locally, then sends **one multipart POST to `$aiBackendUrl/api/v1/pharmacist-applications`** with `Authorization: Bearer <access_token>`; the backend uploads to `pharmacist-docs/<uid>/` and creates the row. 201 `{applicationId}` returns the id and clears the draft; errors are mapped by `applicationResult` (401/409/413/400/other); a thrown transport error becomes "Không gửi được hồ sơ…". With `Backend.ready == false` it returns `'sample-application'`. The client no longer does Storage uploads or a Supabase INSERT, so 09-11 are STALE. Tests are in `rules_test.dart` (groups `DFOI-23 · nộp hồ sơ`, `BR-14`, `BR-13`, `PickedDoc`).

| UTCID | type | scenario | test (file :: name) | verdict |
|---|---|---|---|---|
| 01 | N | offline (Backend.ready false), full draft: returns 'sample-application', no HTTP | rules_test.dart :: DFOI-23 · nộp hồ sơ > hồ sơ đầy đủ và khớp tên thì qua (weak: `completes`, return value not asserted) | BACKED |
| 02 | A | holder 'NGUYEN VAN A': PharmError '…không trùng tên trên chứng chỉ…' | rules_test.dart :: DFOI-23 · nộp hồ sơ > BR-14 · sai tên chủ tài khoản thì chặn, không tải tệp nào lên | BACKED |
| 03 | A | portrait null: 'Hồ sơ còn thiếu thông tin bắt buộc.' | rules_test.dart :: DFOI-23 · nộp hồ sơ > thiếu ảnh chân dung thì chặn (weak: only `isA<PharmError>`) | BACKED |
| 04 | A | termsAccepted false: 'Hồ sơ còn thiếu…' | rules_test.dart :: DFOI-23 · nộp hồ sơ > chưa tick điều khoản thì chặn (weak: type only) | BACKED |
| 05 | B | certificate 6 MB: '…vượt quá 5 MB.' | rules_test.dart :: DFOI-23 · nộp hồ sơ > tệp quá 5 MB thì chặn (message contains '5 MB') | BACKED |
| 06 | A | certificateName ' ': 'Hồ sơ còn thiếu…' | none. Test must set `certificateName = ' '` and expect PharmError 'Hồ sơ còn thiếu thông tin bắt buộc.' | GAP |
| 07 | A | portrait 'chan-dung.heic' (8 bytes): 'chan-dung.heic có định dạng không được hỗ trợ…' | none (BR-13 tests check `.unsupported`, not `submitApplication`). Test must expect that PharmError message from submitApplication | GAP |
| 08 | A | Backend.ready true, no session: 'Phiên đăng nhập đã hết hạn.' | none (needs `Backend.ready = true` + signed-out client). Test must expect that PharmError | GAP |
| 09 | N | signed in, 5 uploads under `<uid>/` then INSERT 200, draft cleared | **Scenario no longer exists.** Now: one multipart POST /api/v1/pharmacist-applications (Bearer), 201 `{applicationId:'app-1'}` returns 'app-1' and `draft.clear()`. Pieces covered separately by rules_test.dart :: DFOI-384 form multipart… and :: DFOI-384 phản hồi của BE… (201 → 'a1'); the end-to-end call with the injected `client` and the draft cleared is untested | STALE |
| 10 | A | INSERT 409 {23505}: '…đang chờ thẩm định.', draft kept | **Scenario replaced.** Now BE 409 → 'Tài khoản này đã có hồ sơ dược sĩ đang xử lý.' (`applicationResult`, asserted in rules_test.dart :: DFOI-384 phản hồi của BE…, but via `applicationResult`, not `submitApplication`; draft-kept not asserted) | STALE |
| 11 | A | Storage upload 403 RLS: 'Không có quyền tải tệp này lên.', no insert | **Scenario no longer exists** (no client Storage upload). Now: transport failure or timeout gives 'Không gửi được hồ sơ. Kiểm tra kết nối rồi thử lại.' with the draft kept; untested | STALE |
| 12 | N | normalizeName('Đỗ Văn Anh Khoa') = 'DO VAN ANH KHOA' | rules_test.dart :: BR-14 · tên chủ tài khoản phải trùng CCHN > đ không bị nuốt thành rỗng | BACKED |
| 13 | N | normalizeName('Dr. Nguyễn Thị Ánh') = 'NGUYEN THI ANH' | none (title strip is only exercised for 'DS.' through payoutNameMatches). Test must assert the 'Dr.' result | GAP |
| 14 | A | normalizeName('Lê  Văn-Tám') = 'LE VAN TAM' | none. Test must assert double space and hyphen collapse | GAP |
| 15 | B | normalizeName('Dsa Minh') = 'DSA MINH' (not a title) | none. Test must assert the prefix 'dsa' is not stripped | GAP |
| 16 | N | payoutNameMatches 'TRAN MINH KHOA' vs 'Trần Minh Khoa': true | rules_test.dart :: BR-14 > khớp khi ngân hàng in không dấu | BACKED |
| 17 | N | vs 'DS. Trần Minh Khoa': true | rules_test.dart :: BR-14 > khớp khi chứng chỉ có học hàm DS. | BACKED |
| 18 | B | '  tran   minh  khoa ' vs 'Trần Minh Khoa': true | rules_test.dart :: BR-14 > khớp khi thừa khoảng trắng | BACKED |
| 19 | A | 'NGUYEN VAN A' vs 'Trần Minh Khoa': false | rules_test.dart :: BR-14 > chặn khi khác người | BACKED |
| 20 | A | 'TRAN KHOA': false | rules_test.dart :: BR-14 > chặn khi thiếu tên đệm | BACKED |
| 21 | B | '' vs '': false | rules_test.dart :: BR-14 > chặn khi chuỗi rỗng (first expect) | BACKED |
| 22 | B | '   ' vs 'Trần Minh Khoa': false | rules_test.dart :: BR-14 > chặn khi chuỗi rỗng (second expect) | BACKED |
| 23 | N | isValidLicenceNumber('04-1198/HCM-CCHN') = true | **Stale rule.** Since DFOI-384 the pattern is `\d{1,6}/(CCHN-D-(SYT\|BYT)-X{1,4}\|X{2,4}-CCHND)`; this value is now **false** (listed in rules_test.dart's bad list). Re-spec with a current valid number, e.g. '257/CCHN-D-SYT-TV', backed by rules_test.dart :: số CCHN thật (DFOI-384…) | STALE |
| 24 | N | '04-1198/HCM' = true | **Stale rule**, now false. Re-spec (e.g. '16/HNA-CCHND', in the ok list) | STALE |
| 25 | B | ' 04 - 1198 / HCM-CCHN ' = true | **Stale rule**, now false. Re-spec (e.g. '12/CCHN- D- SYT- BG', in the ok list) | STALE |
| 26 | A | 'linh tinh' = false | rules_test.dart :: số CCHN thật (DFOI-384…) (bad list) | BACKED |
| 27 | B | '4-1198/HCM' (1-digit prefix) = false | **Stale boundary** (old format). Re-spec to a current boundary, e.g. 7-digit '1234567/CCHN-D-SYT-TV' (in the bad list) | STALE |
| 28 | A | '' = false | rules_test.dart :: số CCHN thật (DFOI-384…) (bad list, `''`) | BACKED |
| 29 | N | PickedDoc cchn.jpg / a.JPEG / b.png / c.webp / d.pdf (8 B): unsupported false | rules_test.dart :: BR-13 · định dạng tệp được chấp nhận > jpg, png, webp, pdf đều qua | BACKED |
| 30 | A | cchn.heic / a.docx / b.zip: unsupported true | rules_test.dart :: BR-13 > định dạng khác bị chặn | BACKED |
| 31 | B | 'khong-co-duoi': unsupported false (no extension passes) | rules_test.dart :: BR-13 > tên không có đuôi được cho qua, không chặn ảnh máy ảnh | BACKED |
| 32 | B | 'a.jpg' exactly 5 MB: tooLarge false | none. Test must assert `PickedDoc('a.jpg', Uint8List(5*1024*1024)).tooLarge == false` | GAP |
| 33 | B | 'a.jpg' 5 MB + 1: tooLarge true | rules_test.dart :: DFOI-25 AC3 · ảnh đại diện > chặn ảnh quá 5 MB (weak: `avatarProblem` not null, `tooLarge` not asserted directly) | BACKED |
| 34 | N | 'a.jpg' 1024 B: contentType 'image/jpeg' | none for a plain 'a.jpg'. Test must assert `.contentType == 'image/jpeg'` | GAP |
| 35 | N | a.PNG / a.pdf / a.webp (512 KB, 2.5 MB): contentType png/pdf/webp, sizeLabel '512 KB' / '2.5 MB' | none (PickedDoc content-sniff tests use other names; `sizeLabel` is not asserted anywhere). Test must assert both | GAP |

BACKED 19 · GAP 9 · STALE 7

## FE-18 applicationStatus (`F44_applicationStatus`)

The cited `test/pharmacist_registration_test.dart` does not exist and no test calls `PharmacistRepo.applicationStatus()`. (`pharmacist_screens_test.dart:261` and `mode_switch_test.dart` only use the `ApplicationStatus` type or a fake endpoint.) The code still behaves as the sheet describes (`pharmacist_repo.dart:363`), so none is STALE.

| UTCID | type | scenario | test (file :: name) | verdict |
|---|---|---|---|---|
| 01 | A | Backend.ready false: `ApplicationStatus.sample`, status PENDING, isPending | none. Test must assert `applicationStatus()` offline returns PENDING / isPending | GAP |
| 02 | N | signed in, `[]`: status 'NONE', not pending/approved/rejected; request filter `user_id=eq.<uid>` | none. Test (MockClient) must assert NONE and the `user_id=eq.<uid>` query | GAP |
| 03 | N | REJECTED, reason 'Ảnh CCHN bị mờ', created 24/09, reviewed 25/09 | none. Test must assert isRejected, reason, submittedAt, reviewedAt | GAP |
| 04 | N | APPROVED, reviewed_at null | none. Test must assert isApproved and reviewedAt null | GAP |

BACKED 0 · GAP 4 · STALE 0

## FE-19 recordVitalReading (`VitalsTrackingController.recordVitalReading`)

Tab covers `VitalReading.validationError` (01-14), `classifyBloodPressure` (15-21) and `classifyGlucose` (22-31). All are asserted in `vital_reading_test.dart` (7 tests; the sheet cites 5). The controller's own `recordVitalReading` delegation is not what these inputs exercise; they target `validationError`.

| UTCID | type | scenario | test (file :: name) | verdict |
|---|---|---|---|---|
| 01 | N | BP 128/82, HR 72, note '  Buổi sáng  ', now: null | vital_reading_test.dart :: blood pressure maps to Supabase JSON and validates its shape | BACKED |
| 02 | N | BP 160/95: null (out of reference, still valid) | vital_reading_test.dart :: rejects impossible values but not out-of-reference values (6th expect) | BACKED |
| 03 | B | BP 30/15, HR 15: null | same test (3rd expect) | BACKED |
| 04 | A | BP 400/5: 'Tâm thu phải trong khoảng 20–300 mmHg…' | same test (1st expect) | BACKED |
| 05 | A | BP 70/80 (systolic ≤ diastolic): non-null | same test (5th expect) | BACKED |
| 06 | B | HR 14, measuredAt now − 2 h: 'Nhịp tim phải trong khoảng 15–300 nhịp/phút.' | vital_reading_test.dart :: validates heart rate and rejects any future measurement time (1st expect) | BACKED |
| 07 | N | now − 30 days 4 h: null | same test (2nd expect) | BACKED |
| 08 | B | now + 1 s: 'Thời điểm đo không thể ở trong tương lai.' | same test (3rd expect) | BACKED |
| 09 | N | glucose 8.2 after meal, insulin 4.5, from JSON: null | vital_reading_test.dart :: blood glucose parses numeric JSON and requires context | BACKED |
| 10 | B | glucose 5.4, context null: error contains 'bối cảnh' | same test (2nd expect) | BACKED |
| 11 | N | glucose 6.4 fasting, insulin 7.5: null | vital_reading_test.dart :: blood glucose maps and validates an optional insulin dose | BACKED |
| 12 | A | insulin 1000.01: 'Liều insulin phải trong khoảng 0,01–1.000 đơn vị.' | same test (2nd expect) | BACKED |
| 13 | A | glucose 0.9: 'Đường huyết phải trong khoảng 1,0–60,0 mmol/L.' | rejects impossible values… (2nd expect) | BACKED |
| 14 | B | glucose 50 random: null | rejects impossible values… (4th expect) | BACKED |
| 15 | B | classifyBloodPressure(89,70) = low | vital_reading_test.dart :: blood pressure thresholds cover every warning category | BACKED |
| 16 | B | (119,79) = withinReference | same test | BACKED |
| 17 | B | (120,79) = bloodPressureElevated | same test | BACKED |
| 18 | B | (129,80) = bloodPressureStage1 | same test | BACKED |
| 19 | B | (139,89) = bloodPressureStage1 | same test | BACKED |
| 20 | B | (140,89) = bloodPressureStage2 | same test | BACKED |
| 21 | B | (180,100) = urgentHigh | same test | BACKED |
| 22 | B | classifyGlucose(3.8, fasting) = low | vital_reading_test.dart :: glucose thresholds cover fasting and other measurement contexts | BACKED |
| 23 | B | (2.9, fasting) = urgentLow | same test | BACKED |
| 24 | B | (5.5, fasting) = withinReference | same test | BACKED |
| 25 | B | (5.6, fasting) = glucoseElevated | same test | BACKED |
| 26 | B | (6.9, fasting) = glucoseElevated | same test | BACKED |
| 27 | B | (7.0, fasting) = glucoseHigh | same test | BACKED |
| 28 | B | (7.8, twoHoursAfterMeal) = glucoseHigh | same test | BACKED |
| 29 | B | (11.0, random) = withinReference | same test | BACKED |
| 30 | B | (11.1, random) = glucoseHigh | same test | BACKED |
| 31 | B | (33.3, random) = urgentHigh | same test | BACKED |

BACKED 31 · GAP 0 · STALE 0

## FE-20 selectPeriod (`F49_selectPeriod`)

`vitals_tracking_controller_test.dart` asserts `repository.calls.last.from == period.start(now)` (the expectation is computed by the function under test, so the literal dates of the sheet are not pinned). The sheet's literals match the current code (`month` = `DateTime(now.year, now.month - 11)`, `quarter` = `now.month - 2`, day/week = rolling start).

| UTCID | type | scenario | test (file :: name) | verdict |
|---|---|---|---|---|
| 01 | N | day (already selected): from 30/09/2026 00:00, to now | vitals_tracking_controller_test.dart :: day, week, month and quarter use the expected range (weak: no literal date) | BACKED |
| 02 | N | week: from 24/09/2026 | same test (weak) | BACKED |
| 03 | N | month: from 01/10/2025 | same test (weak) | BACKED |
| 04 | N | quarter: from 01/07/2026 | same test (weak) | BACKED |
| 05 | N | custom range active, select month: hasCustomRange false, from 01/10/2025 | vitals_tracking_controller_test.dart :: custom range loads the exact selected date and time (weak: compares with `month.start(now)`) | BACKED |

BACKED 5 · GAP 0 · STALE 0

## FE-23 vote (`F77_ctrl_vote`)

All in `ai_feedback_test.dart` group `controller`.

| UTCID | type | scenario | test (file :: name) | verdict |
|---|---|---|---|---|
| 01 | N | vote up, no previous: feedback up, store (101, up) | vote up, down, down again; down to up clears reason (1st vote) | BACKED |
| 02 | N | vote down, previous up, stale turn resolved by id | same test (2nd vote on stale `t`) | BACKED |
| 03 | N | vote up, previous down+WRONG: reason and note cleared | same test (4th vote) | BACKED |
| 04 | B | vote up, previous up: removed, store (101, null) | same test (5th vote, final calls list) | BACKED |
| 05 | A | answer has no id: nothing sent | ai_feedback_test.dart :: vote without id does nothing | BACKED |
| 06 | A | store throws: previous 'up' restored, rethrown | ai_feedback_test.dart :: store error restores previous state and rethrows | BACKED |
| 07 | B | second tap while first is saving: ignored | ai_feedback_test.dart :: second vote while the first is in flight is ignored | BACKED |

BACKED 7 · GAP 0 · STALE 0

## FE-24 setReason (`F78_ctrl_setReason`)

| UTCID | type | scenario | test (file :: name) | verdict |
|---|---|---|---|---|
| 01 | N | down, WRONG, '  sai rồi  ': reason WRONG, note 'sai rồi' | ai_feedback_test.dart :: vote up, down, down again; down to up clears reason (setReason step) | BACKED |
| 02 | A | no vote, WRONG: ignored, no store call | ai_feedback_test.dart :: setReason ignored unless down; note cut to 500, empty is null (first call) | BACKED |
| 03 | A | up, WRONG: ignored | same test (after `vote(up)`, calls stay at 1) | BACKED |
| 04 | B | down, OTHER, note 'a': note = 'a' | none. The test uses 600 chars and expects 500; a short note kept unchanged is not asserted. Test must assert `setReason(t,'OTHER',note:'a')` stores 'a' | GAP |
| 05 | B | down, OTHER, note '   ': note null | same test as 02 (last expect) | BACKED |

BACKED 4 · GAP 1 · STALE 0

## FE-25 saveMedicationPlan (`MedicationPlanService.saveMedicationPlan`)

Tab actually covers `fmtQty` (01-07), `Dosage.parse` (08-13), `classifyDose` (14-21) and `formFromDosageForm` (22-30). The sheet cites only `dosage_test.dart`; classifyDose is in `medication_alarm_test.dart`, formFromDosageForm in `s19_dictionary_test.dart`. Note the sheet writes returns with a dot ('0.5'); the code returns a decimal comma ('0,5').

| UTCID | type | scenario | test (file :: name) | verdict |
|---|---|---|---|---|
| 01 | N | fmtQty(2) = '2' | dosage_test.dart :: fmtQty / parseQty > số nguyên không có phần lẻ, số lẻ dùng dấu phẩy | BACKED |
| 02 | B | fmtQty(2.0) = '2' | same test | BACKED |
| 03 | N | fmtQty(0.5) = '0,5' | same test | BACKED |
| 04 | N | fmtQty(1.25) = '1,25' | same test | BACKED |
| 05 | N | fmtQty(1.50) = '1,5' | dosage_test.dart :: Dosage > encode đọc lại ra đúng giá trị (indirect: `Dosage(1.5,…).encode()` = '1,5 viên (Viên nén)'; `fmtQty(1.5)` not called directly) | BACKED |
| 06 | B | fmtQty(0.50) = '0,5' | same as 03 (identical double 0.5) | BACKED |
| 07 | A | fmtQty(null) | **Input cannot exist**: `fmtQty(num v)` is non-nullable. The nearest null behaviour is `parseQty('abc') == null` (dosage_test.dart :: nhận cả dấu phẩy lẫn dấu chấm). Re-spec the TC to parseQty | STALE |
| 08 | N | Dosage.parse('2 viên (Viên nén)'): 2, 'viên', 'Viên nén' | dosage_test.dart :: Dosage > bản cũ "2 viên (Viên nén)" | BACKED |
| 09 | B | '0,5 viên (Viên nén)': amount 0.5 | dosage_test.dart :: Dosage > nửa viên và đơn vị khác viên | BACKED |
| 10 | N | '10 UI (Thuốc tiêm)': 10, 'UI' | same test | BACKED |
| 11 | N | '5 ml (Siro / Dung dịch)': unit 'ml' | same test | BACKED |
| 12 | A | '1 viên' (no form): form 'Viên nén' | dosage_test.dart :: Dosage > trợ lý AI gửi "1 viên" không kèm dạng… | BACKED |
| 13 | A | '5 (Siro / Dung dịch)' (no unit): unit 'ml' | same test | BACKED |
| 14 | N | classifyDose TAKEN, taken 00:29 UTC (scheduled 07:00 VN): onTime | medication_alarm_test.dart :: classifyDose > uống trong 30 phút → đúng giờ, so theo giờ Việt Nam | BACKED |
| 15 | N | TAKEN, taken 07:30+07:00: onTime | same test | BACKED |
| 16 | B | TAKEN, taken 00:31 UTC: late | medication_alarm_test.dart :: classifyDose > uống sau 30 phút → trễ | BACKED |
| 17 | B | 'taken' lowercase, 01:00 UTC: late | medication_alarm_test.dart :: classifyDose > chữ thường cũ vẫn đọc đúng | BACKED |
| 18 | A | 'missed' lowercase: missed | same test | BACKED |
| 19 | A | SKIPPED: skipped | medication_alarm_test.dart :: classifyDose > SKIPPED là bỏ qua | BACKED |
| 20 | N | PENDING, now 00:20 UTC: upcoming | medication_alarm_test.dart :: classifyDose > PENDING: chưa quá 30 phút là chờ… | BACKED |
| 21 | N | PENDING, now 00:31 UTC: missed | same test | BACKED |
| 22 | N | formFromDosageForm('Viên nén bao phim') = 'Viên nén' | s19_dictionary_test.dart :: formFromDosageForm > các dạng bào chế phổ biến trong dược thư | BACKED |
| 23 | N | 'Viên nang cứng' = 'Viên nang' | same test | BACKED |
| 24 | N | 'Dung dịch tiêm' / 'Bột pha tiêm' = 'Thuốc tiêm' | same test | BACKED |
| 25 | N | 'Siro' / 'Sirô' / 'Dung dịch uống' = 'Siro / Dung dịch' | same test | BACKED |
| 26 | N | 'Thuốc bột uống' / 'Thuốc cốm' = 'Gói bột' | same test | BACKED |
| 27 | N | 'Dung dịch nhỏ mắt' / 'Kem bôi da' = 'Thuốc bôi / nhỏ giọt' | same test | BACKED |
| 28 | A | null = null | s19_dictionary_test.dart :: formFromDosageForm > không rõ thì không đoán | BACKED |
| 29 | A | '--' = null | same test | BACKED |
| 30 | B | 'Nguyên liệu làm thuốc' = null | same test | BACKED |

BACKED 29 · GAP 0 · STALE 1

## FE-81 POST /api/v1/pharmacist-applications (backend, `F148_pharmacist_apply`)

The 28 "uncited" TCs are backed by `LicenceIssuedOnAndNoExpiryTest` (licence regex parameterized tests) and `PharmacistServiceTest` (helpers). The Source line must be re-cited (11d).

| UTCID | type | scenario | test (file :: name) | verdict |
|---|---|---|---|---|
| 01 | A | no token: 401 | PCT :: applicationNeedsAToken | BACKED |
| 02 | A | many bad forms (missing cert name, licence '1198', 6.5 years, fee 49.000, bad/missing issue date, no terms, BIN 97043, account '12', holder differs, no logo): 400 each, Supabase untouched | PCT :: applicationRefusesBadFormsBeforeTouchingSupabase | BACKED |
| 03 | A | wrong licence numbers: 400 | PCT :: applicationRefusesWrongLicenceNumbersBeforeTouchingSupabase | BACKED |
| 04 | B | both CCHN formats with spaces, lower case: accepted, stored normalised | PCT :: applicationAcceptsBothLicenceFormatsWithSpacesAndLowerCase | BACKED |
| 05 | A | client sends licenceYear: ignored, derived | PCT :: applicationIgnoresALicenceYearSentByTheClient | BACKED |
| 06 | A | application already active: 409, nothing uploaded | PCT :: applicationIsRefused409BeforeAnyUploadWhenOneIsActive | BACKED |
| 07 | N | valid form: files under pharmacist-docs/<uid>/, PENDING row | PCT :: applicationUploadsEveryFileUnderTheApplicantThenFilesThePendingRow | BACKED |
| 08 | N | resubmit after changes requested: same application updated, old files removed | PCT :: resubmittingAfterChangesRequestedUpdatesThatApplicationAndDropsOldFiles | BACKED |
| 09 | A | unique index conflict on insert: uploads removed, 409 | PCT :: aRaceLostToTheUniqueIndexRemovesTheUploadsAndAnswers409 | BACKED |
| 10 | B | issue date '' / '   ' / '20-05-2019' / '1989-12-31' / tomorrow: 400 with each message | LIO :: submitApplicationRejectsInvalidLicenceIssuedOn (also PST :: licenceIssuedOnMustBeAPastDateFrom1990) | BACKED |
| 11 | N | valid issue date + client year: issued_on and derived year stored | LIO :: submitApplicationStoresIssuedOnAndDerivedYearAndIgnoresClientLicenceYear | BACKED |
| 12 | B | issued 6 years ago, 10 years experience: 400 '…(tối đa 6 năm).' | LIO :: yearsExperienceBeyondIssueDateIsRejected | BACKED |
| 13 | A | licence number used by another account: 409 | LIO :: licenceNumberTakenByAnotherAccountIs409 | BACKED |
| 14 | B | licence 'TEST-…': no duplicate check, files uploaded | LIO :: testLicenceNumberSkipsDuplicateCheck | BACKED |
| 15 | N | '257/CCHN-D-SYT-TV' valid, normalised | LIO :: cchnRegexAcceptsAndNormalizesValidFormats (row 1) | BACKED |
| 16 | N | '0897/CCHN-D-SYT-HB' | same, row 2 | BACKED |
| 17 | N | '12/CCHN-D-BYT-HN' | same, row 3 | BACKED |
| 18 | N | '16/HNA-CCHND' | same, row 4 | BACKED |
| 19 | N | '1234/ĐNA-CCHND' | same, row 5 | BACKED |
| 20 | B | ' 257 / cchn-d-syt-tv ' | same, row 6 | BACKED |
| 21 | B | ' 0897 / cchn-d-syt-hb ' | same, row 7 | BACKED |
| 22 | B | ' 16 / hna - cchnd ' | same, row 8 | BACKED |
| 23 | B | '99/đna-cchnd' = '99/ĐNA-CCHND' | same, row 9 | BACKED |
| 24 | B | '' invalid | LIO :: cchnRegexRejectsInvalidFormats (`""`) | BACKED |
| 25 | B | '   ' invalid | same (`"   "`) | BACKED |
| 26 | A | '1198' | same | BACKED |
| 27 | A | '04-1198/HCM-CCHN' | same | BACKED |
| 28 | A | '1234567/CCHN-D-SYT-TV' | same | BACKED |
| 29 | A | '257/CCHN-D-SGD-TV' | same | BACKED |
| 30 | A | '257/CCHN-D-SYT-ABCDE' | same | BACKED |
| 31 | A | '16/H-CCHND' | same | BACKED |
| 32 | A | '16/ABCDE-CCHND' | same | BACKED |
| 33 | A | '16/HNA-CCHN' | same | BACKED |
| 34 | N | BR-14: 'TRAN MINH KHOA' vs 'Trần Minh Khoa' / 'DS. …' / ' tran minh khoa ': match | PST :: br14MatchesTheAppsCases | BACKED |
| 35 | B | name in decomposed Unicode: match | PST :: br14AcceptsDecomposedUnicode | BACKED |
| 36 | N | valid licence numbers | PST :: licenceNumberAcceptsBothCchnFormats | BACKED |
| 37 | A | invalid: '1198', '04-1198/HCM-CCHN', '1234567/CCHN-D-SYT-TV' | PST :: licenceNumberRefusesOtherShapes | BACKED |
| 38 | B | normalised: ' 257 / cchn-d-syt-tv ', '16/đna-cchnd' | PST :: licenceNumberIsStoredWithoutSpacesInUpperCase | BACKED |
| 39 | B | dates '2019-05-20', today, ' 1990-01-01 ' kept; limits | PST :: licenceIssuedOnMustBeAPastDateFrom1990 | BACKED |
| 40 | N | JPEG / PNG / WEBP / PDF magic bytes; GIF, empty, null | PST :: filesAreRecognisedByContentNotName | BACKED |
| 41 | A | 'application not found' / 'already reviewed': 404 / 409 | PST :: reviewErrorsMapToTheRightStatus | BACKED |
| 42 | N | portrait extension png / jpeg / jpg / jpg; avatar URL; only own-bucket photo kept | PST :: approvedPortraitGoesToTheAppsAvatarKey | BACKED |

BACKED 42 · GAP 0 · STALE 0 (minor: the sheet says "5 files"; the test uploads 6 when an extra certificate is attached, 5 otherwise. Both asserted in the cited tests.)

## FE-100 push delivery (backend, `F169_push_delivery`)

`FcmMessageTest` does not exist. The data-only/channel assertions live in `jobs/NotificationTest` and `jobs/ReminderJobTest`. All paths under `jobs/`.

| UTCID | type | scenario | test (file :: name) | verdict |
|---|---|---|---|---|
| 01 | A | isUnregistered: UNREGISTERED true; 404, other detail, not JSON, null false | FcmClientErrorTest :: onlyExplicitUnregisteredMeansDeadToken | BACKED |
| 02 | B | Retry-After '120' / 'bad' / null / '-1' / HTTP date; 'fcm send failed (HTTP 503)' | FcmClientErrorTest :: retryAfterIsSafeAndFailuresAreSanitized | BACKED |
| 03 | N | Firebase UNREGISTERED detail: dead token | FcmDecisionFailureTest :: explicitFirebaseUnregisteredDetailIsDead | BACKED |
| 04 | A | 400 INVALID_ARGUMENT / 404 / untrusted detail: not dead | FcmDecisionFailureTest :: genericPayloadOrProjectFailureDoesNotEndDecisionRetry | BACKED |
| 05 | A | null / 'not json' / {}: not dead | FcmDecisionFailureTest :: unknownResponseRemainsRetryable | BACKED |
| 06 | N | data-only CALL_ENDED: no 'notification' key, data, priority HIGH, token | NotificationTest :: dataOnlyHasNoTrayNotification | BACKED |
| 07 | B | offer push, deadline 30 s, sent 5 s later: android HIGH ttl '25s', apns-expiration | NotificationTest :: offerDeliveryExpiresOnBothPlatforms | BACKED |
| 08 | N | Inbox.record(user, …, data): row with user id and data | InboxTest :: recordsWithUserIdAndData | BACKED |
| 09 | A | Inbox.record with null user, server error: no exception | InboxTest :: neverThrows | BACKED |
| 10 | B | ephemeral / data-only push: not recorded | InboxTest :: ephemeralAndDataOnlyAreNotRecorded | BACKED |
| 11 | N | JobRun returns 3 | JobRunTest :: returnsTheResult (also returnsTheJobsResult) | BACKED |
| 12 | A | job throws: same exception rethrown | JobRunTest :: rethrowsTheSameFailure (also rethrowsTheJobsFailureUnchanged) | BACKED |
| 13 | N | MEDICATION_REMINDER with data: all data values String, android priority HIGH, channel_id medication_reminders | ReminderJobTest :: messageKeepsEveryDataValueAStringAndTargetsTheChannel | BACKED |
| 14 | B | PEM with literal '\n' newlines: parsePkcs8 returns same key | ReminderJobTest :: privateKeyParsesWithNewlinesFlattenedByAnEnvVar | BACKED |

BACKED 14 · GAP 0 · STALE 0

---

## Citation fixes for 11d (Source / test-requirement lines)

- FE-01: fine (auth_test.dart). Re-spec UTCID12 to 'Vui lòng nhập email.'.
- FE-04: cite `test/rules_test.dart` group `BR-06 · mật khẩu` (plus the new tests of 11b); remove the claim of "not reused (reported by Supabase)" being unit-tested beyond `notReused:false`.
- FE-05: add `test/profile_test.dart` (initials, dmy, isoDate, bmi).
- FE-17: replace `pharmacist_registration_test.dart` with `rules_test.dart` groups (`DFOI-23 · nộp hồ sơ`, `BR-14`, `BR-13`, `DFOI-25 AC3`, the licence test inside the rules group) and the new `pharmacist_registration_service_test.dart`; rewrite 09-11 for the multipart backend call; rewrite 23-25 and 27 for the current licence format.
- FE-18: cite the new `pharmacist_registration_service_test.dart`.
- FE-19: the file has 7 tests, not 5.
- FE-25: add `medication_alarm_test.dart` (classifyDose) and `s19_dictionary_test.dart` (formFromDosageForm); use decimal comma in the Return rows; re-spec 07 to parseQty.
- FE-81: cite `PharmacistControllerTest`, `LicenceIssuedOnAndNoExpiryTest` (licence regex, dates, duplicate, years) and `PharmacistServiceTest` (helpers).
- FE-100: replace `FcmMessageTest` with `NotificationTest` (2) and `ReminderJobTest` (`messageKeepsEveryDataValueAStringAndTargetsTheChannel`, `privateKeyParsesWithNewlinesFlattenedByAnEnvVar`).

## Work list for 11b / 11c

### 11b (mobile) , about 22 new tests plus 3 tightenings

1. `test/rules_test.dart` (extend), 11 new tests + tighten 3:
   - group `BR-06 · mật khẩu`, 3 tests: `PasswordRules.of('MatKhau1234').longEnough == false` (FE-04/05); `of('MatKhau12345')` has `longEnough == true` and `ok == true` (06); `of('matkhaumanh12').mixedCase == false` (07).
   - group `BR-14`/normalizeName, 3 tests: `normalizeName('Dr. Nguyễn Thị Ánh') == 'NGUYEN THI ANH'` (FE-17/13); `normalizeName('Lê  Văn-Tám') == 'LE VAN TAM'` (14); `normalizeName('Dsa Minh') == 'DSA MINH'` (15).
   - group `PickedDoc`, 3 tests: `PickedDoc('a.jpg', 5 MiB).tooLarge == false` (32); `PickedDoc('a.jpg', 1024 B).contentType == 'image/jpeg'` (34); `a.PNG`/`a.pdf`/`a.webp` give `image/png`/`application/pdf`/`image/webp` and `sizeLabel` '512 KB' / '2.5 MB' (35).
   - group `DFOI-23 · nộp hồ sơ`, 2 new tests: `certificateName = ' '` makes `submitApplication` throw 'Hồ sơ còn thiếu thông tin bắt buộc.' (06); portrait `PickedDoc('chan-dung.heic', 8 bytes)` makes it throw 'chan-dung.heic có định dạng không được hỗ trợ…' (07).
   - tighten (no new test): `hồ sơ đầy đủ và khớp tên thì qua` must `expect(..., completion('sample-application'))` (01); `thiếu ảnh chân dung thì chặn` and `chưa tick điều khoản thì chặn` must assert the message 'Hồ sơ còn thiếu thông tin bắt buộc.' (03, 04); also assert `PickedDoc('a.jpg', 5 MiB + 1).tooLarge == true` (33).
2. `test/pharmacist_registration_service_test.dart` (**new**, MockClient harness as in `test/family_service_test.dart` / `mode_switch_test.dart`), 8 tests:
   - `submitApplication` with `Backend.ready = true` and no session throws 'Phiên đăng nhập đã hết hạn.' (FE-17/08);
   - with a session and an injected `client` returning 201 `{applicationId:'app-1'}`: returns 'app-1', request is POST multipart to `/api/v1/pharmacist-applications` with `Authorization: Bearer <token>`, and `ApplicationDraft.current` is cleared (09, replaces the Storage scenario);
   - 409 `{error}` throws 'Tài khoản này đã có hồ sơ dược sĩ đang xử lý.' and the draft is kept (10);
   - client throws (network) gives 'Không gửi được hồ sơ. Kiểm tra kết nối rồi thử lại.' and the draft is kept (11);
   - `applicationStatus()` offline returns PENDING / isPending (FE-18/01);
   - `[]` returns status 'NONE' and the request query has `user_id=eq.<uid>` (02);
   - REJECTED row returns isRejected, reason 'Ảnh CCHN bị mờ', submittedAt 24/09 03:00Z, reviewedAt 25/09 08:30Z (03);
   - APPROVED row with `reviewed_at` null returns isApproved, reviewedAt null (04).
3. `test/ai_feedback_test.dart` (extend), 1 test: after `vote(t,'down')`, `setReason(t,'OTHER', note:'a')` stores note 'a' (FE-24/04).
4. `test/auth_test.dart` (extend), 1 tightening: `validateEmail('')` equals 'Vui lòng nhập email.' and `'nope'`, `'a@b'`, `'a@@b.co'`, `'@b.co'` equal 'Email không hợp lệ.' (FE-01/12-16).
5. `test/vitals_tracking_controller_test.dart` (extend), 1 test: with now = 30/09/2026 12:00, `selectPeriod` day/week/month/quarter loads `from` = 30/09/2026 00:00, 24/09/2026, 01/10/2025, 01/07/2026 (literals, FE-20/01-05).
6. `test/dosage_test.dart` (extend), 1 optional test: `fmtQty(1.5) == '1,5'` and `fmtQty(0.50) == '0,5'` directly (FE-25/05-06).

STALE items needing sheet re-spec only (11d, no new test beyond the lists above): FE-01/12, FE-17/23-25 and 27 (use current licence examples already tested), FE-25/07 (parseQty).

### 11c (backend)

No new tests needed: FE-81 (42/42) and FE-100 (14/14) are backed. Only the Source lines change (11d). Optional hardening, not required for traceability: none identified.
