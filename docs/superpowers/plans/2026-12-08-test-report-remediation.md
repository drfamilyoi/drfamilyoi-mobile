# Test-Report Remediation Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make `DFOI Unit Test`, `DFOI Test Report` and Report 5 Petties-compliant and mutually consistent, every number backed by a test that really ran.

**Architecture:** Approach A — code → Excel → Report 5. Real tests first (mobile + backend), then the two workbooks are fixed from a sheet map, then Report 5 is rewritten from the final workbook totals only. Spec: `docs/superpowers/specs/2026-12-08-test-report-remediation-design.md`.

**Tech Stack:** Flutter (`flutter_test`, `http/testing.dart` MockClient, `supabase_flutter`), Spring Boot 4 / JUnit 5 / Mockito (repo `D:\Claudecode-android\drfamilyoi-backend-java`), Google Sheets/Docs MCP tools.

**Artifacts (ids):**
- Unit Test workbook `1GRV2oiHtD0GVe9kzPGPNFJgy3uVtaOB6mbTVflMGS5s`
- Test Report workbook `1IGptdxPxcwD4sQFpOHqobug4ldwpWROI8lD6NVQ5kUU`
- Report 5 doc `1nzN8YxjzCIkvwYu5tUDzcAIBlGjCwAk6wpnidJNnw2E`
- Reference (read-only): Petties Unit Test `1LLVfBRuSXey-9lgGWjA9f2YzbVOxgcCN`, Petties Test Report `1jka6zCCfznBo8xyh_k0YtMAAYO4WkF-u`
- Mobile repo `D:\Claudecode-android\drfamilyoi-merge-pharmacist`; Backend repo `D:\Claudecode-android\drfamilyoi-backend-java`

---

## Working-memory protocol (applies to EVERY task)

Memory dir: `C:\Users\acer\.claude\projects\D--Claudecode-android-drfamilyoi-mobile-pharmacist\memory\`

After **each task** (before the next one starts):
1. `test-remediation-progress.md` — set the task's status (`todo` → `in progress` → `done`), add one log line: date, commit hash, the numbers produced.
2. `test-remediation-issues.md` — append a row for every surprise: `problem → decided fix → date`. Never delete rows.
3. `test-remediation-goal.md` — change only if scope or done-criteria changed; always refresh its "Updated:" line.
4. This plan file — tick the finished checkboxes.

Commit rules (user memory): English messages, author KhoaDVA, **no** `Co-Authored-By` trailer, commit freely, **ask before any `git push`**.

---

## File structure

| File | Repo | Responsibility |
|---|---|---|
| `docs/qa/2026-12-08-unit-test-sheet-map.md` | mobile | Target sheet → source sheets → test file → TC count (Task 2); the only input of Tasks 6–7 |
| `test/family_service_test.dart` | mobile | New. Real tests behind the family sheets (F23–F35) |
| `src/test/java/com/dfoi/drfamilyoi/controller/ConsultationJobControllerTest.java` | backend | Modify: F120, 2 → 6 tests |
| `src/test/java/com/dfoi/drfamilyoi/service/PharmacistDutyReminderServiceTest.java` | backend | Modify (exists on `origin/dev`): F188, 1 → 5 tests |
| Unit Test / Test Report workbooks, Report 5 | Google | Edited through the Sheets/Docs MCP tools |

---

### Task 0: Branches and memory protocol

**Files:** none (git only)

- [x] **Step 1: Mobile branch for docs + tests**

```bash
cd /d/Claudecode-android/drfamilyoi-merge-pharmacist
git fetch mobile
git switch -c test/report5-remediation mobile/dev
```
Expected: `Switched to a new branch 'test/report5-remediation'`. (The spec/plan commit lives on `docs/test-report-remediation`; cherry-pick it: `git cherry-pick docs/test-report-remediation`.)

- [x] **Step 2: Backend branch from the real `dev`**

```bash
cd /d/Claudecode-android/drfamilyoi-backend-java
git fetch origin
git switch -c test/report5-remediation origin/dev
git ls-files src/test | grep -c "Test.java"
```
Expected: a count near 91 (workbook says 91 test classes) and `PharmacistDutyReminderServiceTest.java` present: `git ls-files | grep DutyReminderServiceTest`.

- [x] **Step 3: Update memory** (protocol above): Task 0 done; note the backend test-class count in the log.

---

### Task 1: Baseline — what actually runs

**Files:** none (writes numbers into memory + the map in Task 2)

- [x] **Step 1: Mobile**

```bash
cd /d/Claudecode-android/drfamilyoi-merge-pharmacist
flutter test --reporter expanded 2>&1 | tail -n 5
```
Expected last line: `+<N>: All tests passed!` or `+<N> -<M>: Some tests failed.` Record N and M.
Note: the workbook counts **unit functions' TCs**, not this total (finding R5). Record it only as a reference.

- [x] **Step 2: Backend**

```bash
cd /d/Claudecode-android/drfamilyoi-backend-java
./mvnw -q test 2>&1 | tail -n 15
grep -h "Tests run:" target/surefire-reports/*.txt | awk -F'[:,]' '{r+=$2; f+=$4; e+=$6; s+=$8} END {print "run="r" failed="f" errors="e" skipped="s}'
```
Expected: `run=935 failed=0 errors=0 skipped=0` (workbook v0.0.9 claims 935/935). If different, **the new number wins**; log the difference in the issues file.

- [x] **Step 3: Verify the report's version claims (decision D3)**

```bash
grep -n "^  sdk:\|flutter:" /d/Claudecode-android/drfamilyoi-merge-pharmacist/pubspec.yaml | head -3
grep -n "<version>" /d/Claudecode-android/drfamilyoi-backend-java/pom.xml | head -3
flutter --version | head -1
```
Write the verified strings (e.g. `Flutter 3.41+ (Dart 3.11+)`, `Spring Boot 4.0.x`) into the progress file. Use them in Tasks 7–9.

- [x] **Step 4: Update memory** and commit nothing.

---

### Task 2: Sheet map (the single input for the workbook edits)

**Files:**
- Create: `docs/qa/2026-12-08-unit-test-sheet-map.md`

- [x] **Step 1: Write the map** with exactly this content (extend the TC counts after Tasks 3–5):

````markdown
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
````

- [ ] **Step 2: Commit**

```bash
cd /d/Claudecode-android/drfamilyoi-merge-pharmacist
git add docs/qa/2026-12-08-unit-test-sheet-map.md
git commit -m "docs(qa): sheet map for the unit-test workbook restructure"
```
- [ ] **Step 3: Update memory.**

---

### Task 3: Mobile — the family tests that never existed (F23–F35)

**Files:**
- Create: `test/family_service_test.dart`

The harness copies the pattern of `test/family_member_medication_test.dart` (`Supabase.initialize` with a `MockClient`, then `signInWithPassword`). `maybeSingle()/single()` send `Accept: application/vnd.pgrst.object+json`; the `rows` helper answers both shapes.

- [x] **Step 1: Write the harness + F34 tests (failing first is not possible — the service already exists; the "red" step is a deliberate mutation check in Step 4)**

```dart
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/family/family_service.dart';

http.Response _json(Object? body, {int status = 200}) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

/// PostgREST answers an object when the client asks for one (.single/.maybeSingle), else an array.
http.Response _rows(http.Request r, List<Map<String, dynamic>> data) {
  final single = (r.headers['Accept'] ?? '').contains('vnd.pgrst.object');
  if (!single) return _json(data);
  if (data.length == 1) return _json(data.first);
  return _json({'code': 'PGRST116', 'message': 'JSON object requested, multiple (or no) rows returned',
    'details': 'The result contains ${data.length} rows', 'hint': null}, status: 406);
}

late List<http.Request> sent;
http.Response Function(http.Request) rest = (r) => _json([]);

const _hostCtx = {'id': 'g1', 'name': 'Nhà A', 'host_id': 'host-1', 'role': 'HOST', 'capacity': 6, 'member_count': 2};

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      publishableKey: 'key',
      httpClient: MockClient((req) async {
        if (req.url.path == '/auth/v1/token') {
          return _json({'access_token': 'tok', 'refresh_token': 'ref', 'expires_in': 3600, 'token_type': 'bearer',
            'user': {'id': 'host-1', 'app_metadata': {}, 'user_metadata': {}}});
        }
        if (req.url.path == '/auth/v1/logout') return http.Response('', 204);
        sent.add(req);
        return rest(req);
      }),
      authOptions: const FlutterAuthClientOptions(detectSessionInUri: false, localStorage: EmptyLocalStorage()),
    );
    await Supabase.instance.client.auth.signInWithPassword(email: 'h@test', password: 'x');
  });
  setUp(() { sent = []; rest = (r) => _json([]); resetFamilyContext(); });

  group('F34 revokeInvite', () {
    test('N: revokes a pending invite with a soft update, never a DELETE', () async {
      rest = (r) => _rows(r, [{'id': 'inv-1'}]);
      await revokeInvite('inv-1');
      final r = sent.single;
      expect(r.method, 'PATCH');
      expect(r.url.queryParameters['id'], 'eq.inv-1');
      expect(r.url.queryParameters['status'], 'eq.pending');
      expect(jsonDecode(r.body), {'status': 'revoked'});
    });
    test('A: nothing matched (used / expired / not yours) → INVITE_INVALID', () async {
      rest = (r) => _rows(r, []);
      expect(() => revokeInvite('inv-used'),
          throwsA(isA<PostgrestException>().having((e) => e.message, 'message', 'INVITE_INVALID')));
    });
    test('A: RLS refusal propagates as PostgrestException', () async {
      rest = (r) => _json({'code': '42501', 'message': 'permission denied'}, status: 403);
      expect(() => revokeInvite('inv-1'), throwsA(isA<PostgrestException>()));
    });
    test('B: empty id still filters on status=pending and throws', () async {
      rest = (r) => _rows(r, []);
      await expectLater(revokeInvite(''), throwsA(isA<PostgrestException>()));
      expect(sent.single.url.queryParameters['status'], 'eq.pending');
    });
    test('B: id with PostgREST operators is sent as a literal eq filter', () async {
      rest = (r) => _rows(r, []);
      await expectLater(revokeInvite('a,b)'), throwsA(isA<PostgrestException>()));
      expect(sent.single.url.queryParameters['id'], 'eq.a,b)');
    });
  });
}
```

- [x] **Step 2: Run**

Run: `flutter test test/family_service_test.dart`
Expected: 5 passed. If the "A: nothing matched" test fails because the library throws `PGRST116` instead of returning null from `maybeSingle()`, change the helper's no-row branch to `http.Response('', 200)` with body `null` for the object case — the goal is only that `revokeInvite` sees "no row". Record which shape worked in the issues file.

- [x] **Step 3: Add F33 `createInvite`, F32 `getActiveInvite`, F35 `acceptInvite`, F28 `removeFamilyMember`** inside `main()` (same file):

```dart
  const _inviteRow = {'id': 'inv-9', 'caregiver_id': 'host-1', 'token': 'DFOI-ABCDEFGHIJ', 'status': 'pending',
    'expires_at': '2099-01-01T00:00:00Z', 'created_at': '2026-12-08T00:00:00Z'};

  group('F33 createInvite', () {
    test('N: host inserts a 24h DFOI-token invite for the group', () async {
      rest = (r) => r.url.path.endsWith('/rpc/my_family_context') ? _json(_hostCtx) : _rows(r, [_inviteRow]);
      final inv = await createInvite();
      final ins = sent.singleWhere((r) => r.url.path.endsWith('/family_invites'));
      final body = jsonDecode(ins.body) as Map<String, dynamic>;
      expect(body['group_id'], 'g1');
      expect(body['caregiver_id'], 'host-1');
      expect(RegExp(r'^DFOI-[A-Z0-9]{10}$').hasMatch(body['token'] as String), isTrue);
      final hours = DateTime.parse(body['expires_at'] as String).difference(DateTime.now().toUtc()).inHours;
      expect(hours, inInclusiveRange(23, 24));
      expect(inv.token, 'DFOI-ABCDEFGHIJ');
    });
    test('A: not a host nor deputy → inviteForbiddenText', () async {
      rest = (r) => _json({..._hostCtx, 'role': 'MEMBER'});
      expect(createInvite, throwsA(isA<Exception>().having((e) => '$e', 'msg', contains(inviteForbiddenText))));
    });
    test('A: no group at all → inviteForbiddenText', () async {
      rest = (r) => _json(null);
      expect(createInvite, throwsA(isA<Exception>()));
    });
    test('B: group already at capacity (6/6) → GROUP_FULL and nothing inserted', () async {
      rest = (r) => _json({..._hostCtx, 'member_count': 6});
      await expectLater(createInvite(), throwsA(isA<PostgrestException>().having((e) => e.message, 'm', 'GROUP_FULL')));
      expect(sent.where((r) => r.url.path.endsWith('/family_invites')), isEmpty);
    });
    test('B: deputy uses the create_family_invite_code RPC, not a table insert', () async {
      rest = (r) => r.url.path.endsWith('/rpc/my_family_context')
          ? _json({..._hostCtx, 'role': 'MEMBER', 'is_deputy': true})
          : _json(_inviteRow);
      await createInvite();
      expect(sent.any((r) => r.url.path.endsWith('/rpc/create_family_invite_code')), isTrue);
      expect(sent.any((r) => r.url.path.endsWith('/family_invites')), isFalse);
    });
  });

  group('F32 getActiveInvite', () {
    test('N: newest pending, unexpired, code/QR invite of the group', () async {
      rest = (r) => _rows(r, [_inviteRow]);
      final inv = await getActiveInvite(groupId: 'g1');
      final q = sent.single.url.queryParameters;
      expect(q['status'], 'eq.pending');
      expect(q['invitee_id'], 'is.null');
      expect(q['group_id'], 'eq.g1');
      expect(q['expires_at'], startsWith('gt.'));
      expect(q['order'], 'created_at.desc');
      expect(inv!.id, 'inv-9');
    });
    test('A: nothing active → null', () async {
      rest = (r) => _rows(r, []);
      expect(await getActiveInvite(groupId: 'g1'), isNull);
    });
    test('B: without a group id falls back to the caller as caregiver', () async {
      rest = (r) => _rows(r, []);
      await getActiveInvite();
      expect(sent.single.url.queryParameters['caregiver_id'], 'eq.host-1');
    });
  });

  group('F35 acceptInvite', () {
    test('N: calls accept_family_invite with the token and a trimmed relationship', () async {
      rest = (r) => _json(null);
      await acceptInvite('DFOI-ABCDEFGHIJ', '  Con  ');
      final r = sent.single;
      expect(r.url.path, endsWith('/rpc/accept_family_invite'));
      expect(jsonDecode(r.body), {'invite_token': 'DFOI-ABCDEFGHIJ', 'patient_relationship': 'Con'});
    });
    test('A: ALREADY_IN_GROUP from the server surfaces as PostgrestException', () async {
      rest = (r) => _json({'code': 'P0001', 'message': 'ALREADY_IN_GROUP'}, status: 400);
      expect(() => acceptInvite('t', 'Con'),
          throwsA(isA<PostgrestException>().having((e) => e.message, 'm', 'ALREADY_IN_GROUP')));
    });
    test('A: INVITE_INVALID (revoked / expired token)', () async {
      rest = (r) => _json({'code': 'P0001', 'message': 'INVITE_INVALID'}, status: 400);
      expect(() => acceptInvite('t', 'Con'), throwsA(isA<PostgrestException>()));
    });
    test('B: blank relationship is sent as an empty string, not null', () async {
      rest = (r) => _json(null);
      await acceptInvite('t', '   ');
      expect((jsonDecode(sent.single.body) as Map)['patient_relationship'], '');
    });
    test('B: a successful join announces a membership change', () async {
      rest = (r) => _json(null);
      var changes = 0;
      final sub = familyChanges.listen((_) => changes++);
      await acceptInvite('t', 'Con');
      await sub.cancel();
      expect(changes, 1);
    });
  });

  group('F28 removeFamilyMember', () {
    test('N: deletes the row and reports a membership change', () async {
      rest = (r) => _json([{'id': 'rel-1'}]);
      var changes = 0;
      final sub = familyChanges.listen((_) => changes++);
      await removeFamilyMember('rel-1');
      await sub.cancel();
      expect(sent.single.method, 'DELETE');
      expect(sent.single.url.queryParameters['id'], 'eq.rel-1');
      expect(changes, 1);
    });
    test('A: RLS deleted nothing → Exception, no change event', () async {
      rest = (r) => _json([]);
      var changes = 0;
      final sub = familyChanges.listen((_) => changes++);
      await expectLater(removeFamilyMember('rel-x'), throwsException);
      await sub.cancel();
      expect(changes, 0);
    });
    test('A: server error propagates', () async {
      rest = (r) => _json({'code': '42501', 'message': 'denied'}, status: 403);
      expect(() => removeFamilyMember('rel-1'), throwsA(isA<PostgrestException>()));
    });
    test('B: leaving a group (requestLeaveFamilyMember) is the same delete', () async {
      rest = (r) => _json([{'id': 'rel-1'}]);
      await requestLeaveFamilyMember('rel-1');
      expect(sent.single.method, 'DELETE');
    });
    test('B: empty id is still filtered, never an unscoped delete', () async {
      rest = (r) => _json([]);
      await expectLater(removeFamilyMember(''), throwsException);
      expect(sent.single.url.queryParameters.containsKey('id'), isTrue);
    });
  });
```

- [x] **Step 4: Add the re-pointed sheets F23 `loadFamilyContext`, F26 `setMemberDeputy`, F27 `setMemberSection`, F24 `loadMyFamily`, F25 `loadJoinedGroup`**:

```dart
  group('F23 loadFamilyContext', () {
    test('N: host context', () async {
      rest = (r) => _json(_hostCtx);
      final c = (await loadFamilyContext())!;
      expect([c.id, c.isHost, c.canManage, c.full, c.capacity, c.memberCount], ['g1', true, true, false, 6, 2]);
    });
    test('N: deputy can manage but is not host', () async {
      rest = (r) => _json({..._hostCtx, 'role': 'MEMBER', 'is_deputy': true});
      final c = (await loadFamilyContext())!;
      expect([c.isHost, c.isDeputy, c.canManage], [false, true, true]);
    });
    test('A: no group → null', () async {
      rest = (r) => _json(null);
      expect(await loadFamilyContext(), isNull);
    });
    test('B: 6 of 6 is full, 5 of 6 is not', () async {
      rest = (r) => _json({..._hostCtx, 'member_count': 6});
      expect((await loadFamilyContext())!.full, isTrue);
      rest = (r) => _json({..._hostCtx, 'member_count': 5});
      expect((await loadFamilyContext())!.full, isFalse);
    });
    test('B: is_deputy is ignored for a HOST row', () async {
      rest = (r) => _json({..._hostCtx, 'is_deputy': true});
      expect((await loadFamilyContext())!.isDeputy, isFalse);
    });
  });

  group('F26 setMemberDeputy', () {
    test('N: promote sends p_rel and p_deputy=true', () async {
      await setMemberDeputy('rel-1', true);
      expect(jsonDecode(sent.single.body), {'p_rel': 'rel-1', 'p_deputy': true});
      expect(sent.single.url.path, endsWith('/rpc/set_family_deputy'));
    });
    test('N: demote sends p_deputy=false', () async {
      await setMemberDeputy('rel-1', false);
      expect((jsonDecode(sent.single.body) as Map)['p_deputy'], false);
    });
    test('A: non-host is refused (403) and surfaces', () async {
      rest = (r) => _json({'code': '42501', 'message': 'forbidden'}, status: 403);
      expect(() => setMemberDeputy('rel-1', true), throwsA(isA<PostgrestException>()));
    });
    test('B: success emits one familyChanges event', () async {
      var n = 0;
      final sub = familyChanges.listen((_) => n++);
      await setMemberDeputy('rel-1', true);
      await sub.cancel();
      expect(n, 1);
    });
    test('B: failure emits no event', () async {
      rest = (r) => _json({'code': '42501', 'message': 'x'}, status: 403);
      var n = 0;
      final sub = familyChanges.listen((_) => n++);
      await expectLater(setMemberDeputy('rel-1', true), throwsA(isA<PostgrestException>()));
      await sub.cancel();
      expect(n, 0);
    });
  });

  group('F27 setMemberSection', () {
    test('N: trims the section', () async {
      await setMemberSection('rel-1', '  Nhà nội ');
      expect(jsonDecode(sent.single.body), {'p_rel': 'rel-1', 'p_section': 'Nhà nội'});
    });
    test('N: null clears the section as an empty string', () async {
      await setMemberSection('rel-1', null);
      expect((jsonDecode(sent.single.body) as Map)['p_section'], '');
    });
    test('A: non-host refused', () async {
      rest = (r) => _json({'code': '42501', 'message': 'forbidden'}, status: 403);
      expect(() => setMemberSection('rel-1', 'Trẻ em'), throwsA(isA<PostgrestException>()));
    });
    test('B: loadMemberSections ignores blank sections and returns {} on error', () async {
      rest = (r) => _json([{'rel_id': 'a', 'section': ' Nhà nội '}, {'rel_id': 'b', 'section': '  '}, {'rel_id': 'c', 'section': null}]);
      expect(await loadMemberSections(), {'a': 'Nhà nội'});
      rest = (r) => _json({'message': 'boom'}, status: 500);
      expect(await loadMemberSections(), isEmpty);
    });
    test('B: groupBySection puts unsectioned members last under "Chung"', () {
      final g = groupBySection<String>(['x', 'y', 'z'], (m) => m == 'y' ? 'Nhà nội' : null);
      expect(g.map((e) => e.$1).toList(), ['Nhà nội', memberSectionDefault]);
    });
  });
```
Then `loadMyFamily` (F24) and `loadJoinedGroup` (F25): `rest` returns `my_family_context` as `_hostCtx`, `get_family_group_members` as `[{'rel_id':'r1','caregiver_id':'host-1','patient_id':'p1','relationship':'Con','can_edit':true,'created_at':'2026-12-01T00:00:00Z','locked':false,'group_id':'g1','patient_email':'p@t','patient_full_name':'Bé An','patient_avatar_url':null}]`, `family_deputies` and `family_member_sections` as `[]`; assert: one `(rel, user)` pair with `user.fullName == 'Bé An'`, `memberLocked[rel] == false`, `memberGroup[rel] == 'g1'`; empty RPC list → `[]`; `locked: true` → `memberLocked[rel] == true`; signed-out guard (`auth.signOut()` in a final `group`) → `loadMyFamily()` returns `[]` and `loadJoinedGroup()` returns `null`; `loadJoinedGroup` returns `null` when the context role is `HOST`.
Write them as full `test(...)` bodies in the same style (≥ 5 per group) — each assertion above is derived from the code at `lib/features/family/family_service.dart:256-290` and `334-388`.

- [x] **Step 5: Mutation check (proves the tests can fail)**

Temporarily change `'status': 'revoked'` to `'status': 'cancelled'` in `revokeInvite`; run `flutter test test/family_service_test.dart --plain-name "F34"`. Expected: the N test and the soft-update test FAIL. Revert with `git checkout lib/features/family/family_service.dart`.

- [x] **Step 6: Full run + commit**

```bash
flutter test test/family_service_test.dart && flutter test 2>&1 | tail -n 2
git add test/family_service_test.dart
git commit -m "test(family): real tests behind the family unit-test sheets (F23-F35)"
```
Expected: all green. Record in the map: TC counts per family group (N/A/B split per test prefix).

- [x] **Step 7: Update memory.**

---

### Task 4: Backend — F120 `ConsultationJobController` (2 → 6)

**Files:**
- Modify: `D:\Claudecode-android\drfamilyoi-backend-java\src\test\java\com\dfoi\drfamilyoi\controller\ConsultationJobControllerTest.java`

- [x] **Step 1: Add four tests** before the final `}` of the class:

```java
    @Test void secretIsCaseSensitive() {
        var notifications = mock(ConsultationNotificationService.class);
        var c = new ConsultationJobController(new JobsProperties("local-test-secret",15,""),notifications);
        assertEquals(401,c.sweep("LOCAL-TEST-SECRET").getStatusCode().value());
        verifyNoInteractions(notifications);
    }
    @Test void secretWithTrailingSpaceIsRefused() {
        var notifications = mock(ConsultationNotificationService.class);
        var c = new ConsultationJobController(new JobsProperties("local-test-secret",15,""),notifications);
        assertEquals(401,c.sweep("local-test-secret ").getStatusCode().value());
        assertEquals(401,c.sweep(" ").getStatusCode().value());
        verifyNoInteractions(notifications);
    }
    @Test void unsetConfigRefusesEvenAMatchingEmptyHeader() {
        var notifications = mock(ConsultationNotificationService.class);
        var c = new ConsultationJobController(new JobsProperties("",15,""),notifications);
        assertEquals(401,c.sweep("").getStatusCode().value());
        assertEquals(401,c.sweep(null).getStatusCode().value());
        verifyNoInteractions(notifications);
    }
    @Test void validSecretRunsExactlyOneSweepPerCall() {
        var notifications = mock(ConsultationNotificationService.class);
        when(notifications.sweep()).thenReturn(Map.of("expired",0,"delivered",0));
        var c = new ConsultationJobController(new JobsProperties("local-test-secret",15,""),notifications);
        assertEquals(200,c.sweep("local-test-secret").getStatusCode().value());
        assertEquals(200,c.sweep("local-test-secret").getStatusCode().value());
        verify(notifications,times(2)).sweep();
    }
```

- [x] **Step 2: Run**

Run: `./mvnw -q test -Dtest=ConsultationJobControllerTest`
Expected: `Tests run: 6, Failures: 0`.

- [x] **Step 3: Mutation check** — in `ConsultationJobController` temporarily compare with `equalsIgnoreCase`; `secretIsCaseSensitive` must fail; revert (`git checkout src/main`).

- [x] **Step 4: Commit** `git add src/test && git commit -m "test(jobs): cover secret handling and repeat calls of the consultation sweep job"`; update memory.

---

### Task 5: Backend — F188 `PharmacistDutyReminderService` (1 → 5)

**Files:**
- Modify: `src/test/java/com/dfoi/drfamilyoi/service/PharmacistDutyReminderServiceTest.java` (exists on `origin/dev`)

- [x] **Step 1: Add four tests** (imports already present; add `import static org.mockito.Mockito.never;` and `import static org.mockito.Mockito.verifyNoInteractions;`):

```java
    private static tools.jackson.databind.JsonNode rows(String json) {
        return JsonMapper.builder().build().readTree(json);
    }

    @Test
    void noClaimedRemindersSendsNothing() {
        ConsultationRpc rpc = mock(ConsultationRpc.class);
        FcmClient fcm = mock(FcmClient.class);
        when(rpc.call("claim_pharmacist_duty_reminders", Map.of())).thenReturn(rows("[]"));
        assertEquals(0, new PharmacistDutyReminderService(rpc, fcm).run());
        verifyNoInteractions(fcm);
    }

    @Test
    void aRefusedPushIsNotCounted() {
        ConsultationRpc rpc = mock(ConsultationRpc.class);
        FcmClient fcm = mock(FcmClient.class);
        when(rpc.call("claim_pharmacist_duty_reminders", Map.of())).thenReturn(rows(
                "[{\"recipientId\":\"ph\",\"token\":\"t\",\"expiresAt\":\"%s\"}]".formatted(Instant.now().plusSeconds(240))));
        when(fcm.send(any(Notification.class), eq(false))).thenReturn(false);
        assertEquals(0, new PharmacistDutyReminderService(rpc, fcm).run());
    }

    @Test
    void aMalformedRowDoesNotStopTheOthers() {
        ConsultationRpc rpc = mock(ConsultationRpc.class);
        FcmClient fcm = mock(FcmClient.class);
        when(rpc.call("claim_pharmacist_duty_reminders", Map.of())).thenReturn(rows(
                "[{\"recipientId\":\"bad\",\"token\":\"x\",\"expiresAt\":\"not-a-date\"},"
              + "{\"recipientId\":\"ok\",\"token\":\"y\",\"expiresAt\":\"%s\"}]".formatted(Instant.now().plusSeconds(240))));
        when(fcm.send(any(Notification.class), eq(false))).thenReturn(true);
        assertEquals(1, new PharmacistDutyReminderService(rpc, fcm).run());
    }

    @Test
    void aReminderThatExpiresRightNowIsSkipped() {
        ConsultationRpc rpc = mock(ConsultationRpc.class);
        FcmClient fcm = mock(FcmClient.class);
        when(rpc.call("claim_pharmacist_duty_reminders", Map.of())).thenReturn(rows(
                "[{\"recipientId\":\"ph\",\"token\":\"t\",\"expiresAt\":\"%s\"}]".formatted(Instant.now())));
        assertEquals(0, new PharmacistDutyReminderService(rpc, fcm).run());
        verify(fcm, never()).send(any(Notification.class), eq(false));
    }
```

- [x] **Step 2: Run** `./mvnw -q test -Dtest=PharmacistDutyReminderServiceTest` — Expected `Tests run: 5, Failures: 0`.
- [x] **Step 3: Mutation check** — in the service change `!Instant.now().isBefore(expiresAt)` to `false`; `aReminderThatExpiresRightNowIsSkipped` and the original test must fail; revert.
- [x] **Step 4: Full backend run + commit**

```bash
./mvnw -q test; grep -h "Tests run:" target/surefire-reports/*.txt | awk -F'[:,]' '{r+=$2; f+=$4} END {print "run="r" failed="f}'
git add src/test && git commit -m "test(duty-reminder): cover empty claim, refused push, malformed row and boundary expiry"
```
Expected: `run=<baseline+7> failed=0` (+3 from Task 5, +4 from Task 4). Record the new backend total.
- [x] **Step 5: Update memory.** Recompute the unit TC total: `1,154 + (F34 +4) + family adds + 4 + 4` — use the **runner/sheet counts**, not this formula, in the map.

---

### Task 6: Unit Test workbook — merge and re-point sheets

**Tools:** `mcp__claude_ai_Google_Sheets__get_values / update_values / get_spreadsheet / update_spreadsheet / insert_dimension`

Sheet layout (verified on `F34_revokeInvite`): rows 2–7 are the header block (`C2` function code, `L2` function name, `C4` LOC, `A5/E5` test requirement + `Source:`, row 6 labels `Passed/Failed/Untested/N-A-B`, row 7 their values — **formulas, keep them**); the TC matrix starts at column `F`: one column per UTCID with row 9 = `UTCID01…`, rows 10–17 conditions/returns/requests (mark `O`), row 18 type `N/A/B`, row 19 `P`/`F`, row 20 date, row 21 defect id.

- [x] **Step 1: Export a safety copy.** In Drive, `Make a copy` of the workbook named `DFOI_Unit Test_backup_2026-12-08`. Do not proceed without it.
- [x] **Step 2: For each row of the Task 2 map with a merge** (do one target at a time):
  1. `get_values` the target sheet `A1:Z25` and every source sheet `A1:Z25`.
  2. Append each source UTCID column to the right of the target's last column; renumber the `UTCID` header continuously (`UTCID06`, `UTCID07` …); where the source row labels differ (precondition text), copy the source label rows into new rows **below** the target's block rather than overwriting.
  3. Update the target header: `C2` code, `L2` name, `A5` text (keep the `Source:` line, list every merged test file).
  4. Check row 7 formulas count the new columns (`get_values` with `valueRenderOption` formulas not available → compare row 7 numbers to a manual count of `P` and `N/A/B` cells); if a formula range stops at the old last column, extend it with `update_values` using `USER_ENTERED`.
  5. Delete the source sheet (`update_spreadsheet` `deleteSheet`) only after the counts match.
- [x] **Step 3: Re-point F23, F26, F27** (R3): rename the tab, rewrite `C2/L2/A5`, and replace the TC columns with the tests written in Task 3 (same N/A/B split as the Dart `test(...)` prefixes).
- [x] **Step 4: Handle the orphan `F21_save`:** it is merged into `F21_PersonalProfile.updateProfile` (map) — its inner code `F24` is a typo, use `F21`.
- [x] **Step 5: Verify** `get_spreadsheet` → tab count equals the map's final count; update the counts table in the map file; commit it.
- [x] **Step 6: Update memory.**

---

### Task 7: Unit Test workbook — Functions, Statistics, Cover

- [ ] **Step 1: `Functions`.** Rewrite rows 11→end so each row = one tab: columns `Requirement Name` (SRS 3.2.x name), `Class Name`, `Function Name`, `Function Code`, `Sheet Name`, `Description`, `Pre-Condition`. Delete the duplicate row `#23 (F39)`.
- [ ] **Step 2: Fix the Pre-Condition shift (R1)** for every mobile row: `Pre-Condition := text after "Source:" in that tab's A5/E5`. For backend rows keep the existing `drfamilyoi-backend · <Class>Test (<n> tests)` text and update `<n>` for F120 (6), F188 (5), F103 (merged counts).
- [ ] **Step 3: `Statistics`.** One row per tab; per row `Passed / Failed / Untested / N / A / B` must come from the tab's row 7. Replace the hard-coded numbers by formulas referencing each tab:

```
Statistics!C12 = ='F01_AuthService.register'!A7      (Passed)
Statistics!D12 = ='F01_AuthService.register'!C7      (Failed)
```
(extend to the Untested and N/A/B cells found in Step 6.1). Add the Petties columns `Pending` (= Untested) and keep `N`, `A`, `B`. Sub total row: `=SUM(C12:C<last>)` for every column; add two rows:

```
Test Execution Rate = (Passed+Failed)/(Total-N/A)    -> =(C<sub>+D<sub>)/(C<sub>+D<sub>+E<sub>)
Test Pass Rate      = Passed/(Passed+Failed)         -> =C<sub>/(C<sub>+D<sub>)
```
- [ ] **Step 4: Integrity check.** `COUNTA(Functions!F11:F<last>)`, `COUNTA(Statistics!B12:B<last>)` and the tab count (minus `Guideline, Cover, Functions, Statistics`) must be three equal numbers. Write them into the map's counts table.
- [ ] **Step 5: `Cover`.** `A21` (the `46359` serial — verify by reading `A19:A22` first) → `12/3/2026` (D2); add a new row `Version 1.0.0 / <finish date> / M / "Release baseline: sheets re-grouped by business function, family tests rewritten, metadata fixed"`; set `Document Code` = `DFOI_Unit Test_v1.0`, `Version` = `1.0.0`, `Reviewer/Approver` = `All Members`; same code string in `Statistics!B6`.
- [ ] **Step 6: Environment text.** `Functions!E7`: replace `Flutter 3.44.9 (stable)` by the string verified in Task 1 Step 3; refresh "Results taken from `flutter test`" date and the backend line with the Task 5 totals.
- [ ] **Step 7: Update memory** (numbers: tabs, sub total, rates).

**Revision 08/12 (live workbook is the baseline).** The workbook was already restructured by the team (121 tabs, `FE-01_register` codes, Statistics rows already formulas into each tab's row 7). Task 7 therefore only did: deleted the F146 row in Functions and Statistics and renumbered `No` / `FE-nn` codes (117 rows each); renamed F23/F26/F27 rows to loadFamilyContext / setMemberDeputy / setMemberSection; rewrote the Pre-Condition column of every mobile row (and F103/F120/F145/F148/F186/F188) from each tab's `Source:` line; refreshed `Functions!E7` (Flutter 3.50 / Dart 3.14, backend 960/960, mobile family_service_test 57/57); Statistics notes + Issue Date 12/8/2026; Cover Issue Date and a new v1.0.0 record row. Not added: rate rows (the workbook has its own Test coverage block). Result: Passed 1188 / Failed 0 / Untested 4 / Total 1192; three integrity numbers 117 / 117 / 117.

---

### Task 8: Test Report workbook

- [x] **Step 1: Safety copy** `DFOI_Test Report_backup_2026-12-08`.
- [x] **Step 2: Cell fixes** (read each cell first, then `update_values`):
  - `Family Group!B2` → `Family Group` (currently a pasted paragraph).
  - `Subscription & Payment!B3` → remove `MoMo` from "through VNPay, MoMo or PayOS (VietQR)"; read the tab's TCs and list any MoMo-specific case in the issues file (decide with the user: mark `N/A`).
  - `Test Statistics!C30:C31` labels → `Test Execution Rate`, `Test Pass Rate`.
  - `Test Cases!D5` Flutter string → the Task 1 verified string.
  - `Cover` + `Test Statistics!R5–R6, R30–R31`: version `1.0.0`, code `DFOI_Test Report_v1.0`, Reviewer/Approver `All Members`.
- [x] **Step 3: Totals.** Read `R6:R8` of the 17 module tabs; compute per round `Passed / Failed / Pending / N/A`, Execution Rate, Pass Rate. Expected (report, to be confirmed): R1 803/55/1/0 · R2 809/50/0/0 · R3 859/0/0/0. **If the real sums differ, the real sums win** — log it.
- [x] **Step 4: Update memory.**

---

### Task 9: Report 5 (Google Doc)

Tools: `mcp__claude_ai_Google_Docs__read_doc`, `update_doc`.

- [x] **Step 1: Read the whole doc** and list every number and every `Flutter` / `Spring Boot` / `SEP490_SP26` occurrence.
- [x] **Step 2: Rewrite** (numbers only from Tasks 7–8):
  - **II.5.1 / II.5.3** table columns: `Total | Passed | Failed | Pending | N/A | Execution Rate | Pass Rate` (one row per module + total). Delete the "1,983 of 1,983" sentence and the "failures are concentrated in five modules" sentence; write one sentence generated from the final table.
  - **II.5.4** three-round table (from Task 8 Step 3) for all 17 modules.
  - **II.5.5** rename to `Key Defects Found & Resolved Across Test Rounds`; for each of the 7 defects add root cause + fix + the round it passed (read the Failed rows of the Test Report workbook, do not invent).
  - **II.5.7 AI & RAG Safety Evaluation** (new): include `SafetyRulesTest` and the AI benchmark **only with numbers re-run now** (Step 3).
  - **Record of Changes**, **II.2.3**, **II.5.2**: framework strings from Task 1 Step 3.
  - **II.4**: file names `SE_24_SEP490_FA26_DrFamilyOi_Report5_Unit Test.xlsx` and `…_Test Report.xlsx`.
- [x] **Step 3: Re-run the AI numbers**

```bash
cd /d/Claudecode-android/drfamilyoi-backend-java
./mvnw -q test -Dtest=SafetyRulesTest
grep -h "Tests run:" target/surefire-reports/*SafetyRulesTest.txt
```
Expected: `Tests run: 68` (14+16+22+16). The 159-run benchmark is `scripts/ai/demo-eval.mjs` in the mobile repo (needs a live backend + Gemini key) — if it cannot run, write the section with the SafetyRules result only and say the benchmark was not re-run.
- [x] **Step 4: Update memory.**

---

### Task 10: Final cross-check

- [ ] **Step 1:** Fill this table (read each number from its source, do not copy from memory):

| Quantity | Runner | Unit workbook `Statistics` | Report 5 |
|---|---|---|---|
| Backend TCs | Task 5 Step 4 | sum of backend rows | §5.1 |
| Mobile unit TCs | map | sum of mobile rows | §5.1 |
| Total unit TCs | | sub total | |
| System TCs R3 | | Test Report `R6:R8` | §5.4 |

All three columns of each row must be equal. Any mismatch: fix the **source of truth first** (runner → workbook → doc), never the doc alone.
- [ ] **Step 2:** `flutter test` and `./mvnw -q test` both green; `git status` clean on both branches.
- [ ] **Step 3:** Update the three memory files; set the goal file's "Updated" line and mark done-criteria met/unmet.
- [ ] **Step 4:** Ask the user before pushing either branch or opening PRs.

---

## Self-review (against the spec)

- Spec problem 1 (granularity, thin sheets, integrity) → Tasks 2, 3, 4, 5, 6, 7. Problem 2 (Report 5 vs workbook) → Tasks 8, 9, 10. Problem 3 (metadata) → Tasks 7, 8.
- Findings R1 → Task 7 Step 2; R2/R3 → Tasks 3, 6; R4 → Task 0; R5 → map note + Task 9 wording; decisions D1–D5 → Tasks 2, 6, 7, 1.
- Known soft spots (not placeholders, but dependent on running code): the `maybeSingle` no-row shape (Task 3 Step 2 gives the fallback), `F24/F25` bodies are specified by assertions and data, not full code, because they restate the same pattern five times; sheet formulas in rows 6–7 must be inspected before editing (Task 6).

---

## Revision 08/12 (after the Task 10 traceability audit) — Task 11: close the traceability gap

Audit result: about 118 mobile + 30 backend "Passed" TCs have no 1:1 test behind them (`test/pharmacist_registration_test.dart` never existed; several sheets cite only one group of a larger file). User decision: **close the gap properly** — match, then write real tests, then mark whatever is still unbacked as Pending. Order matters: one editor per artifact, workbook and Report 5 are touched only in 11d.

- [x] **11a (read-only, sonnet): TC → test matching.** Create `docs/qa/2026-12-08-unit-test-traceability.md`: for every mobile sheet FE-01…FE-26 and backend FE-81 / FE-100 one table `UTCID | scenario (from the tab) | test (file :: full test name) | verdict BACKED / GAP / STALE`. A test counts only if it asserts that scenario's input and expected result; one test may back several UTCIDs only if it truly asserts each. STALE = the scenario describes behaviour the code no longer has (e.g. FE-17 Storage-upload + INSERT, now a multipart backend call). Per-sheet summary counts. Commit the file.
- [x] **11b (mobile tests, sonnet):** for every GAP/STALE mobile TC write a real test in the file named in the traceability doc (new files allowed: `test/pharmacist_registration_service_test.dart` for FE-17/FE-18 using the MockClient harness of `test/family_service_test.dart`); each test green and mutation-checked. Definite gaps first: FE-04, FE-17, FE-18.
- [ ] **11c (backend tests, haiku→sonnet if blocked):** FE-81 (42 TCs vs 14 cited tests — `LicenceIssuedOnAndNoExpiryTest` has 29 tests, re-cite first) and FE-100 (`FcmMessageTest` does not exist: re-cite to the real FCM tests or write 2).
- [x] **11d (workbook + doc, sonnet):** update every touched tab's UTCID descriptions/Source lines from the traceability doc; TCs that still have no test become `Untested` (shown as Pending in Report 5); rebuild Statistics; relabel the Unit Test coverage block `Test Execution Rate` / `Test Pass Rate` (formulas: (Passed+Failed)/(Total−Untested) and Passed/(Passed+Failed)); then refresh every number in Report 5 §5.1/5.2 and the Cover rows of both workbooks.
- [x] **11e:** rerun `flutter test` (cited files + full suite) and `./mvnw test`; fill the Task 10 cross-check table; update memory; ask the user before any push.

---

## Revision 08/12 afternoon — Task 12: conform to the Petties reference templates

Source: `docs/qa/2026-12-08-petties-conformance-unit-test.md` (36 checks: 19 PASS / 11 PARTIAL / 6 FAIL) and `docs/qa/2026-12-08-petties-conformance-test-report.md` (33 rules: 16 / 11 / 5). Rule: where the BA report and Petties disagree, **Petties wins**. User chose all four groups. One editor per artifact; fresh backup before each.

- [x] **12a Unit Test workbook (sonnet):** rates back to Petties ("Test coverage" = (P+F)*100/Total, "Test successful coverage" = P*100/Total); Cover clean-up (bare versions, one 1.0.0 row, remove empty history rows v0.1.5/v0.2.1–v0.2.4, same document code everywhere); one date format d/m/yyyy for Executed Date; stale text (F145 "F146" source, F43 refs to F36/F37); then rename all 117 function tabs + `Functions!D/E` + tab `C2` to the Petties FE-nn scheme. Done 08/12: backup `DFOI_Unit Test_backup_task12_2026-12-08`; tabs `FE-nn_<name>` (illegal "/" -> "-"), Functions!E bare `FE-nn`, D `=E&"_"&"<name>"`, tab C2 bare via Functions!E, L2 plain name; both rates 99.66%; sub total 1188/0/4/1192.
- [x] **12b Test Report workbook (sonnet, parallel with 12a):** Pass Rate = P*100/(Total−N/A); Cover clean-up (bare versions, one 1.0.0 row, fix E28 to 802/808/858, A,D,M legend, same document code); dates d/m/yyyy; Test Cases "No" renumbered + B60; B4 = COUNTIF on the 7 typed sheets; move misplaced status words (Authentication!H65, AI Schedule!G30:H33, Medication Management!H62); refresh Test Cases!D5 environment; list (do not invent) missing R2/R3 dates.
- [x] **12c Report 5 (sonnet, after 12a+12b):** rate definitions and values = Petties (unit 99.66% / 99.66%; system R1 Pass 93.47%, R2 94.17%, R3 100%; overall per the same formulas), column names matching the workbooks, function codes FE-nn. Done 08/12: backup `Report5_backup_task12_2026-12-08` (1LZc2j9_BaBJ0SzjLyS13MKnWFU2-bLFzfmW0-srbwPo); Pass cells unit 99.66%, backend 99.57%, overall 99.80%, R1 93.47%; F-codes → FE-nn.
- [ ] **12d verify:** re-run both conformance checks read-only; update memory; ask before push.
