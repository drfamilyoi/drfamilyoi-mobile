# Quét đơn thuốc cho thành viên — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Trước bảng "Chụp ảnh / Chọn ảnh" của luồng quét đơn, chủ nhóm (hoặc phó nhóm) chọn "Thêm đơn thuốc này cho ai?"; thuốc lưu từ đơn vào tủ thuốc + lịch uống của người được chọn.

**Architecture:** `showPrescriptionSource()` (một cửa duy nhất vào S21: S18, tab Hôm nay v2, S22 "Chụp lại") hỏi người trước khi hỏi nguồn ảnh, chỉ khi `loadEditableMembers()` trả về ít nhất một người. Người được chọn (`MedicationOwner?`, null = của mình) đi theo route argument S21 → S22 → S19. S22 dùng nó cho giờ ăn, tủ thuốc (nhận thuốc trùng), kiểm tương tác (`patientId`) và lưu (`saveMedication(patientId:)` — chuông chỉ hẹn trên máy người uống, đã có sẵn). Không cần migration: `member_meal_times` / `member_medical_data` (108) đã có trên live (kiểm 07/12/2026).

**Tech Stack:** Flutter, Supabase, flutter_test.

---

## Spec (đã duyệt — cách A)

1. Mở quét đơn (S18 "Quét đơn", Hôm nay v2 nút camera): nếu người dùng là chủ nhóm/phó nhóm và có ≥ 1 thành viên sửa được (`loadEditableMembers`), hiện bảng **"Thêm đơn thuốc này cho ai?"** gồm "Tôi" + từng thành viên. Chọn xong mới hiện bảng camera/thư viện, tiêu đề "Quét đơn thuốc cho <tên>" (của mình thì "Quét đơn thuốc").
2. Không có thành viên, lỗi mạng, hoặc quá 4 giây: không hỏi, coi như của mình (như S19).
3. Đóng bảng chọn người = huỷ, không mở bảng ảnh.
4. S21 nhận ảnh + người; "Nhập tay" mở S19 cố định người đó.
5. S22 với thành viên: dưới tiêu đề "Xác nhận kết quả" có dòng "Đơn thuốc của <tên>"; giờ ăn, tủ thuốc, kiểm tương tác, lưu cả lô đều theo thành viên; chạm một dòng mở S19 với `patient_id` + `patient_name`.
6. S19 mở từ đơn quét (có khoá `patient_id`, kể cả giá trị null = của mình) **không** hiện ô chọn "Thuốc của". Đây cũng bịt lỗi cũ: chủ nhóm sửa một dòng từ S22 có thể lưu nhầm sang người khác.
7. S22 "Chụp lại đơn khác" giữ nguyên người, không hỏi lại.

## File map

| File | Thay đổi |
|---|---|
| `lib/features/rx/prescription_image_source.dart` | + `choosePrescriptionOwner()` |
| `lib/prototype/screens/screens_rx.dart` | `showPrescriptionSource` hỏi người; typedef `RxScanPhoto` / `RxScanResult`; S21, S22 mang người; S19 `_initOwner` |
| `lib/features/rx/medication_draft.dart` | `OcrDraft.save(t, {patientId})` |
| `test/rx_scan_owner_test.dart` | mới |
| `test/s22_ocr_review_test.dart`, `test/family_member_medication_test.dart` | thêm test |

Lệnh test chạy từ gốc repo: `flutter test <file>`. Analyze: `flutter analyze lib/prototype/screens/screens_rx.dart lib/features/rx`.

---

### Task 1: Bảng "Thêm đơn thuốc này cho ai?" + cửa `showPrescriptionSource`

**Files:**
- Modify: `lib/features/rx/prescription_image_source.dart`
- Modify: `lib/prototype/screens/screens_rx.dart:1802-1818` (`showPrescriptionSource`)
- Test: `test/rx_scan_owner_test.dart` (create)

- [ ] **Step 1: Write the failing test** — create `test/rx_scan_owner_test.dart`:

```dart
import 'package:drfamilyoi_mobile_pharmacist/features/family/family_service.dart' show MedicationOwner;
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_rx.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

const MedicationOwner _member = (id: 'm1', name: 'Bé An');

Future<void> _open(
  WidgetTester tester, {
  Future<List<MedicationOwner>> Function()? load,
  ({MedicationOwner? owner})? forOwner,
}) async {
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (c) => TextButton(
          onPressed: () => showPrescriptionSource(c, loadOwners: load, forOwner: forOwner),
          child: const Text('quét'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('quét'));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('không có thành viên: mở thẳng bảng chụp/chọn ảnh', (tester) async {
    await _open(tester, load: () async => const []);
    expect(find.text('Thêm đơn thuốc này cho ai?'), findsNothing);
    expect(find.text('Quét đơn thuốc'), findsOneWidget);
    expect(find.text('Chụp ảnh đơn thuốc'), findsOneWidget);
  });

  testWidgets('chủ nhóm: hỏi cho ai trước, chọn thành viên rồi mới tới bảng ảnh', (tester) async {
    await _open(tester, load: () async => const [_member]);
    expect(find.text('Thêm đơn thuốc này cho ai?'), findsOneWidget);
    expect(find.text('Tôi'), findsOneWidget);
    expect(find.text('Chụp ảnh đơn thuốc'), findsNothing);
    await tester.tap(find.text('Bé An'));
    await tester.pumpAndSettle();
    expect(find.text('Thêm đơn thuốc này cho ai?'), findsNothing);
    expect(find.text('Quét đơn thuốc cho Bé An'), findsOneWidget);
    expect(find.text('Chụp ảnh đơn thuốc'), findsOneWidget);
  });

  testWidgets('chọn "Tôi": bảng ảnh như cũ', (tester) async {
    await _open(tester, load: () async => const [_member]);
    await tester.tap(find.text('Tôi'));
    await tester.pumpAndSettle();
    expect(find.text('Quét đơn thuốc'), findsOneWidget);
  });

  testWidgets('đóng bảng chọn người thì không mở bảng ảnh', (tester) async {
    await _open(tester, load: () async => const [_member]);
    await tester.tapAt(const Offset(10, 10)); // barrier
    await tester.pumpAndSettle();
    expect(find.text('Thêm đơn thuốc này cho ai?'), findsNothing);
    expect(find.text('Chụp ảnh đơn thuốc'), findsNothing);
  });

  testWidgets('lỗi tải thành viên: coi như của mình', (tester) async {
    await _open(tester, load: () async => throw Exception('offline'));
    expect(find.text('Thêm đơn thuốc này cho ai?'), findsNothing);
    expect(find.text('Chụp ảnh đơn thuốc'), findsOneWidget);
  });

  testWidgets('đã biết người (S22 chụp lại): không hỏi lại, không tải thành viên', (tester) async {
    var loaded = false;
    await _open(tester, forOwner: (owner: _member), load: () async {
      loaded = true;
      return const [_member];
    });
    expect(loaded, isFalse);
    expect(find.text('Thêm đơn thuốc này cho ai?'), findsNothing);
    expect(find.text('Quét đơn thuốc cho Bé An'), findsOneWidget);
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/rx_scan_owner_test.dart`
Expected: compile error — `showPrescriptionSource` has no named parameter `loadOwners` / `forOwner`.

- [ ] **Step 3: Add `choosePrescriptionOwner`** — in `lib/features/rx/prescription_image_source.dart` add the import and function (keep `choosePrescriptionImageSource` as is):

```dart
import '../family/family_service.dart' show MedicationOwner;
```

```dart
/// "Thêm đơn thuốc này cho ai?" — chủ nhóm / phó nhóm chọn tủ thuốc nhận đơn trước khi chụp.
/// null = đã đóng bảng; `(owner: null)` = của chính mình.
Future<({MedicationOwner? owner})?> choosePrescriptionOwner(
  BuildContext context,
  List<MedicationOwner> members,
) => showModalBottomSheet<({MedicationOwner? owner})>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (sheet) => ClinicalChoiceSheet(
    title: 'Thêm đơn thuốc này cho ai?',
    description: 'Thuốc trong đơn sẽ vào tủ thuốc và lịch uống của người được chọn.',
    children: [
      ClinicalChoiceRow(
        icon: PhosphorIconsRegular.user,
        title: 'Tôi',
        onTap: () => Navigator.pop(sheet, (owner: null)),
      ),
      for (final m in members)
        ClinicalChoiceRow(
          icon: PhosphorIconsRegular.users,
          title: m.name,
          onTap: () => Navigator.pop(sheet, (owner: m)),
        ),
    ],
  ),
);
```

- [ ] **Step 4: Gate `showPrescriptionSource`** — in `lib/prototype/screens/screens_rx.dart`:

Change the import line 11 to also bring the new function (it is in the same file, so the existing `import '../../features/rx/prescription_image_source.dart';` already covers it). Change line 17 to:

```dart
import '../../features/family/family_service.dart' show MedicationOwner, loadEditableMembers;
```
(unchanged — already imports both.)

Add these typedefs just above `showPrescriptionSource` (after the doc comment block at 1802 is fine; put them before it):

```dart
/// S21's route argument: the picked photo and whose cabinet the prescription is for (null = mine).
typedef RxScanPhoto = ({File photo, MedicationOwner? owner});

/// S22's route argument: what S21 read, and the same owner.
typedef RxScanResult = ({OcrResult result, MedicationOwner? owner});
```

Replace the whole `showPrescriptionSource` function (lines 1802-1818) with:

```dart
/// Bottom sheet: take a photo of the prescription or pick one from the gallery.
/// Shared by S18, the Today tab (v2) and S22 "Chụp lại đơn khác": S21 needs the picked image as its
/// route argument, so no entry point may open S21 directly.
/// A host or deputy is first asked whose prescription it is ([forOwner] skips the question: S22 rescans
/// for the same person). [loadOwners] is for tests; the app reads [loadEditableMembers].
Future<void> showPrescriptionSource(
  BuildContext context, {
  ({MedicationOwner? owner})? forOwner,
  Future<List<MedicationOwner>> Function()? loadOwners,
}) async {
  var chosen = forOwner;
  if (chosen == null) {
    final load = loadOwners ?? (auth.supabaseReady ? loadEditableMembers : null);
    var members = const <MedicationOwner>[];
    try {
      // ponytail: 4 s ceiling — a slow network scans for "Tôi" rather than hang before any sheet shows.
      members = await load?.call().timeout(const Duration(seconds: 4)) ?? const [];
    } catch (_) {} // không đọc được thì quét cho chính mình, như S19
    if (!context.mounted) return;
    chosen = members.isEmpty ? (owner: null) : await choosePrescriptionOwner(context, members);
    if (chosen == null || !context.mounted) return;
  }
  final owner = chosen.owner;
  final source = await choosePrescriptionImageSource(
    context,
    title: owner == null ? 'Quét đơn thuốc' : 'Quét đơn thuốc cho ${owner.name}',
  );
  if (source == null || !context.mounted) return;
  final photo = await _pickPrescriptionPhoto(context, source);
  if (photo == null) return;
  if (!context.mounted) {
    _deletePrescriptionPhoto(photo);
    return;
  }
  go(context, 's21', (photo: photo, owner: owner));
}
```

- [ ] **Step 5: Run test to verify it passes**

Run: `flutter test test/rx_scan_owner_test.dart`
Expected: 6 tests PASS.

(Task 2 makes S21 read the new argument; until then the app path is broken only at runtime — do Task 2 before any manual run.)

---

### Task 2: S21 mang người sang S22 và "Nhập tay"

**Files:**
- Modify: `lib/prototype/screens/screens_rx.dart` — `_S21State` (≈ lines 1992-2042 and the "Nhập tay" button ≈ 2207)

- [ ] **Step 1: Read the argument** — in `_S21State` add a field after `File? _file;`:

```dart
  MedicationOwner? _owner; // null = đơn của chính mình
```

and in `didChangeDependencies` replace

```dart
    final arg = ModalRoute.of(context)?.settings.arguments;
    _file = arg is File ? arg : null;
```

with

```dart
    final arg = ModalRoute.of(context)?.settings.arguments;
    if (arg is RxScanPhoto) {
      _file = arg.photo;
      _owner = arg.owner;
    } else {
      _file = arg is File ? arg : null;
    }
```

- [ ] **Step 2: Pass it on** — in `_processOcr` replace `go(context, 's22', result);` with:

```dart
      go(context, 's22', (result: result, owner: _owner));
```

and replace the "Nhập tay" `onPressed: () => goReplace(context, 's19'),` with:

```dart
                          // patient_id present (even null = mine): S19 does not ask "Thuốc của" again.
                          onPressed: () => goReplace(context, 's19', <String, dynamic>{
                            'patient_id': _owner?.id,
                            'patient_name': ?_owner?.name,
                          }),
```

- [ ] **Step 3: Analyze**

Run: `flutter analyze lib/prototype/screens/screens_rx.dart`
Expected: no new issues in the S21 region.

---

### Task 3: S19 — khoá `patient_id` có mặt thì không hỏi "Thuốc của"

**Files:**
- Modify: `lib/prototype/screens/screens_rx.dart:807-819` (`_initOwner`)
- Test: `test/family_member_medication_test.dart` (group `'S19'`, after the test ending at line 222)

- [ ] **Step 1: Write the failing test** — add inside `group('S19', () { ... })`, after the test `'mở từ S13: khoá theo thành viên, không đổi người được'`:

```dart
    testWidgets('mở từ đơn quét cho chính mình: không hỏi "Thuốc của", kiểm cho chính mình', (tester) async {
      final asked = <String?>['chưa gọi'];
      await _pumpS19(tester,
          args: {'ocr_review': true, 'name': 'Siro ho', 'patient_id': null},
          owners: const [_member], check: (_, patient) async {
        asked[0] = patient;
        return null;
      });
      expect(find.byKey(const Key('s19-owner')), findsNothing);
      expect(find.byKey(const ValueKey('s19-member-owner')), findsNothing);
      await _submit(tester, 'Lưu thuốc');
      expect(asked.single, isNull);
    });
```

Note: `_submit` types 'Siro ho' into the first TextField and taps the label; with `ocr_review: true` the save button label may differ. Before running, check the S19 save-button label for `ocr_review` (search `ocrReview ?` near the bottom of S19's build, ≈ line 1700-1795) and use that label instead of `'Lưu thuốc'` if different.

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/family_member_medication_test.dart --plain-name "đơn quét cho chính mình"`
Expected: FAIL — `s19-owner` dropdown found (S19 still loads owners).

- [ ] **Step 3: Implement** — in `_initOwner` change

```dart
    } else if (map['id'] == null) {
      _loadOwners();
    }
```

to

```dart
    } else if (map['id'] == null && !map.containsKey('patient_id')) {
      // patient_id given (S21/S22 for "Tôi"): the person was chosen before the scan, never asked again.
      _loadOwners();
    }
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `flutter test test/family_member_medication_test.dart`
Expected: all PASS (the new test plus the three existing S19 tests).

---

### Task 4: S22 làm việc theo người được chọn

**Files:**
- Modify: `lib/features/rx/medication_draft.dart:195-216` (`OcrDraft.save`)
- Modify: `lib/prototype/screens/screens_rx.dart` — `_S22State`
- Test: `test/s22_ocr_review_test.dart`

- [ ] **Step 1: Write the failing tests** — append inside `main()` of `test/s22_ocr_review_test.dart`, and add the import `import 'package:drfamilyoi_mobile_pharmacist/features/family/family_service.dart' show MedicationOwner;` at the top:

```dart
  Future<List<Object?>> pumpForOwner(WidgetTester tester, MedicationOwner? owner) async {
    final opened = <Object?>[];
    final result = OcrResult(drugs: [_drug('Paracetamol 500mg', days: 5)], sourceInfo: '', rawText: '');
    await tester.pumpWidget(MaterialApp(
      onGenerateRoute: (settings) {
        if (settings.name == 's19') {
          opened.add(settings.arguments);
          return MaterialPageRoute<Object?>(settings: settings, builder: (_) => const Scaffold());
        }
        return MaterialPageRoute<void>(
          settings: RouteSettings(name: 's22', arguments: (result: result, owner: owner)),
          builder: (_) => S22(loadMeds: () async => const [], loadMealTimes: () async => MealTimes.defaults),
        );
      },
    ));
    await tester.pumpAndSettle();
    return opened;
  }

  testWidgets('đơn quét cho thành viên: ghi rõ của ai, S19 mở theo đúng người đó', (tester) async {
    const MedicationOwner member = (id: 'm1', name: 'Bé An');
    final opened = await pumpForOwner(tester, member);
    expect(find.text('Đơn thuốc của Bé An'), findsOneWidget);
    await tester.ensureVisible(find.text('Paracetamol 500mg'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Paracetamol 500mg'));
    await tester.pumpAndSettle();
    final args = opened.single as Map<String, dynamic>;
    expect(args['patient_id'], 'm1');
    expect(args['patient_name'], 'Bé An');
  });

  testWidgets('đơn của chính mình: không có dòng "Đơn thuốc của", S19 không hỏi người', (tester) async {
    final opened = await pumpForOwner(tester, null);
    expect(find.textContaining('Đơn thuốc của'), findsNothing);
    await tester.ensureVisible(find.text('Paracetamol 500mg'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Paracetamol 500mg'));
    await tester.pumpAndSettle();
    final args = opened.single as Map<String, dynamic>;
    expect(args.containsKey('patient_id'), isTrue);
    expect(args['patient_id'], isNull);
  });
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `flutter test test/s22_ocr_review_test.dart --plain-name "Đơn thuốc của"`
Then: `flutter test test/s22_ocr_review_test.dart --plain-name "đơn của chính mình"`
Expected: FAIL — `type '({MedicationOwner? owner, OcrResult result})' is not a subtype of type 'OcrResult?'` (cast in `didChangeDependencies`).

- [ ] **Step 3: `OcrDraft.save` takes a patient** — in `lib/features/rx/medication_draft.dart` change the signature and the call:

```dart
  /// Lưu như S19 lưu thuốc mới theo bữa: báo thức sớm tắt, chuông offline bật, số còn lại đủ cả liệu trình.
  /// Returns the saved plan ([asPlan]) so S22 can reopen it on S19 for editing.
  /// [patientId]: thành viên khi chủ nhóm quét đơn hộ; null = của chính mình. Chuông chỉ hẹn trên máy người uống.
  Future<Map<String, dynamic>> save(MealTimes t, {String? patientId}) async {
```

and add `patientId: patientId,` as the last argument of the `MedicationTasks.saveMedication(` call (after `stockQuantity: ...`).

- [ ] **Step 4: S22 state** — in `_S22State` (`lib/prototype/screens/screens_rx.dart`):

4a. Add fields next to `MealTimes _mealTimes = MealTimes.defaults;` (≈ line 2411):

```dart
  OcrResult? _result;
  MedicationOwner? _owner; // null = đơn của chính mình

  /// S19 opened from here always knows whose drug it is: key present, even null = mine (no "Thuốc của" picker).
  Map<String, dynamic> get _ownerArgs => {'patient_id': _owner?.id, 'patient_name': ?_owner?.name};

  /// The cabinet this prescription goes into.
  Future<List<Map<String, dynamic>>> Function()? get _medsLoad =>
      widget.loadMeds ??
      (auth.supabaseReady ? () => MedicationTasks.fetchMedications(patientId: _owner?.id) : null);
```

4b. In `didChangeDependencies` (≈ line 2436) replace

```dart
    final result = ModalRoute.of(context)?.settings.arguments as OcrResult?;
```

with

```dart
    final arg = ModalRoute.of(context)?.settings.arguments;
    if (arg is RxScanResult) _owner = arg.owner;
    final result = _result = arg is RxScanResult ? arg.result : arg as OcrResult?;
```

4c. In `_loadContext` (≈ line 2477) replace the two `final ...Load = ...` lines with:

```dart
    final owner = _owner?.id;
    final mealLoad = widget.loadMealTimes ?? (auth.supabaseReady ? () => loadMealTimes(patientId: owner) : null);
    final medsLoad = _medsLoad;
```

4d. In `_review` (≈ line 2528) change the `arguments:` expression to spread the owner into both branches:

```dart
    final saved = await Navigator.of(context).pushNamed('s19',
        arguments: <String, dynamic>{
          ...(existing != null
              ? _renewal(existing, i)
              : <String, dynamic>{
                  'ocr_review': true,
                  'name': d.name,
                  if (dosage.isNotEmpty && dosage != 'Xem ảnh') 'dosage_per_time': dosage,
                  ...ocrScheduleArgs(d.instructions),
                  if (_drafts[i].days != null) 'duration_days': _drafts[i].days,
                  if (_drafts[i].longTerm) 'long_term': true,
                  // The prescription's total ("9 viên") is the stock, not a course-worth computed by S19.
                  if (_drafts[i].quantity != null && !_drafts[i].longTerm) 'stock_quantity': _drafts[i].quantity,
                }),
          ..._ownerArgs,
        });
```

4e. In `_editSaved` (≈ line 2562) replace

```dart
    final load = widget.loadMeds ?? (auth.supabaseReady ? MedicationTasks.fetchMedications : null);
```

with `final load = _medsLoad;` and the push with:

```dart
    final result = await Navigator.of(context).pushNamed('s19', arguments: {...plan, ..._ownerArgs});
```

4f. In `_saveSelected`:
- replace `check = await (widget.checkAll ?? MedicationCheckApi().checkAll)(names);` with

```dart
        check = await (widget.checkAll ?? (List<String> n) => MedicationCheckApi().checkAll(n, patientId: _owner?.id))(names);
```

- replace `plans[i] = await _drafts[i].save(_mealTimes);` with

```dart
            plans[i] = await _drafts[i].save(_mealTimes, patientId: _owner?.id);
```

4g. In `build` (≈ line 3066) replace

```dart
    final result = ModalRoute.of(context)?.settings.arguments as OcrResult?;
```

with `final result = _result;`.

4h. Header: replace the title `Expanded` (≈ lines 3103-3108)

```dart
                    Expanded(
                      child: Text(
                        'Xác nhận kết quả',
                        style: serif(24, weight: FontWeight.w700),
                      ),
                    ),
```

with

```dart
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Xác nhận kết quả',
                            style: serif(24, weight: FontWeight.w700),
                          ),
                          if (_owner case final owner?)
                            Text(
                              'Đơn thuốc của ${owner.name}',
                              key: const ValueKey('s22-owner'),
                              style: serif(15, color: T.n700, height: 1.35),
                            ),
                        ],
                      ),
                    ),
```

4i. "Chụp lại đơn khác" (≈ line 3125): replace `await showPrescriptionSource(context);` with

```dart
                            await showPrescriptionSource(context, forOwner: (owner: _owner));
```

- [ ] **Step 5: Run the S22 tests**

Run: `flutter test test/s22_ocr_review_test.dart test/ocr_confidence_test.dart`
Expected: all PASS, including the two new tests. If an older test asserted the exact S19 argument map, it now also has `patient_id` — update that assertion to ignore `patient_id`/`patient_name`, do not remove the key.

---

### Task 5: Verify and commit

- [ ] **Step 1: Analyze**

Run: `flutter analyze lib test`
Expected: no new errors or warnings compared with `mobile/dev` (pre-existing infos are fine).

- [ ] **Step 2: Full test suite**

Run: `flutter test`
Expected: same failures as on `mobile/dev` before this branch (17 known pre-existing failures, see memory `rx-buy-for-member-187`), no new ones. Compare by test name.

- [ ] **Step 3: Commit** (English message, author KhoaDVA, **no Co-Authored-By trailer**)

```bash
git add lib/features/rx/prescription_image_source.dart lib/features/rx/medication_draft.dart lib/prototype/screens/screens_rx.dart test/rx_scan_owner_test.dart test/s22_ocr_review_test.dart test/family_member_medication_test.dart docs/superpowers/plans/2026-12-07-rx-scan-for-member.md
git commit -m "feat(rx): ask whose prescription it is before scanning; save it to that member's schedule"
```
