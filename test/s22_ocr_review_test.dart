import 'package:drfamilyoi_mobile_pharmacist/features/ai/medication_check.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/rx/meal_schedule.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/rx/medication_draft.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/rx/ocr_service.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart' show scaffoldMessengerKey;
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_rx.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_safety.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

OcrDrug _drug(String name, {String dosage = '1 viên', String instructions = 'Sau ăn', double conf = 0.95, int? days}) =>
    OcrDrug(name: name, dosage: dosage, instructions: instructions, confidence: conf, isLowConfidence: conf < 0.8, durationDays: days);

/// S22 với một S19 giả: ghi lại tham số, rồi pop [s19Result].
Widget _app(Object? s19Result, List<Object?> opened) => MaterialApp(
      onGenerateRoute: (settings) {
        if (settings.name == 's19') {
          opened.add(settings.arguments);
          return MaterialPageRoute<Object?>(
            settings: settings,
            builder: (ctx) => Scaffold(body: TextButton(onPressed: () => Navigator.of(ctx).pop(s19Result), child: const Text('đóng S19'))),
          );
        }
        return MaterialPageRoute<void>(
          settings: RouteSettings(
            name: 's22',
            arguments: OcrResult(
              drugs: [_drug('Paracetamol 500mg', days: 5), _drug('Amoxicillin', dosage: 'Xem ảnh', instructions: 'tăng liều gấp đôi', conf: 0.5)],
              sourceInfo: 'Đơn thuốc',
              rawText: '',
            ),
          ),
          builder: (_) => const S22(),
        );
      },
    );

void main() {
  testWidgets('chạm một thuốc mở S19 điền sẵn, thêm mới (không có id), lọc dữ liệu lạ', (tester) async {
    final opened = <Object?>[];
    await tester.pumpWidget(_app(false, opened));
    expect(find.text('Paracetamol 500mg'), findsOneWidget);
    await tester.dragUntilVisible(find.text('Amoxicillin'), find.byType(ListView), const Offset(0, -100));
    expect(find.text('Amoxicillin'), findsOneWidget);

    await tester.pumpAndSettle();

    await tester.tap(find.text('Amoxicillin'));
    await tester.pumpAndSettle();
    final args = opened.single as Map<String, dynamic>;
    expect(args['name'], 'Amoxicillin');
    expect(args.containsKey('id'), isFalse);
    expect(args.containsKey('dosage_per_time'), isFalse); // 'Xem ảnh'
    expect(args.containsKey('meal_timing'), isFalse); // không phải lựa chọn của S19
    expect(args.containsKey('duration_days'), isFalse); // đơn không ghi số ngày: S19 để trống
  });

  testWidgets('S19 thoát không lưu thì dòng đó chưa có dấu tick', (tester) async {
    final opened = <Object?>[];
    await tester.pumpWidget(_app(null, opened));
    expect(find.text('Lưu & kiểm tra an toàn'), findsNothing);
    expect(find.text('Xong'), findsOneWidget);

    await tester.ensureVisible(find.text('Paracetamol 500mg'));

    await tester.pumpAndSettle();

    await tester.tap(find.text('Paracetamol 500mg'));
    await tester.pumpAndSettle();
    final args = opened.single as Map<String, dynamic>;
    expect(args['dosage_per_time'], '1 viên');
    expect(args['meal_timing'], 'Sau ăn');
    expect(args['duration_days'], 5); // DFOI-280: số ngày OCR đọc được điền sẵn
    await tester.tap(find.text('đóng S19')); // S19 thoát không lưu
    await tester.pumpAndSettle();
    expect(_ticks(tester), 0);
  });

  testWidgets('S19 báo đã lưu (pop true) thì dòng đó có dấu tick', (tester) async {
    final opened = <Object?>[];
    await tester.pumpWidget(_app(true, opened));
    await tester.ensureVisible(find.text('Paracetamol 500mg'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Paracetamol 500mg'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('đóng S19'));
    await tester.pumpAndSettle();
    expect(_ticks(tester), 1);
    await tester.ensureVisible(find.text('Paracetamol 500mg'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Paracetamol 500mg')); // đã lưu: chạm lại không mở S19
    await tester.pumpAndSettle();
    expect(opened.length, 1);
    expect(find.text('đóng S19'), findsNothing);
  });

  testWidgets('còn thuốc đã chọn chưa lưu thì Xong hỏi lại trước khi bỏ danh sách', (tester) async {
    final opened = <Object?>[];
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
            settings: RouteSettings(
              arguments: OcrResult(
                  drugs: [_drug('Paracetamol 500mg', instructions: 'Ngày 2 lần, sau ăn', days: 5)],
                  sourceInfo: '',
                  rawText: ''),
            ),
            builder: (_) => const S22(),
          )),
          child: const Text('mở S22'),
        ),
      ),
      onGenerateRoute: (settings) {
        opened.add(settings.arguments);
        return null;
      },
    ));
    await tester.tap(find.text('mở S22'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Xong'));
    await tester.pumpAndSettle();
    expect(find.text('Còn 1 thuốc chưa lưu'), findsOneWidget);
    await tester.tap(find.text('Ở lại'));
    await tester.pumpAndSettle();
    expect(find.byType(S22), findsOneWidget);

    await tester.tap(find.text('Xong'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bỏ'));
    await tester.pumpAndSettle();
    expect(find.byType(S22), findsNothing);
  });

  group('DFOI-343: chọn và lưu cả đơn', () {
    final aug = _drug('Augmentin', instructions: 'Ngày 2 lần, sau ăn', days: 7);
    final hap = _drug('Hapacol', instructions: 'Ngày 3 lần, sau ăn', days: 3);
    final low = _drug('Xyzamol', instructions: 'Ngày 1 lần, sau ăn', days: 5, conf: 0.6);
    final vitC = _drug('Vitamin C', instructions: 'Ngày 1 lần'); // đơn không ghi số ngày
    final four = [aug, hap, low, vitC];

    testWidgets('tick sẵn dòng đủ và chắc; dòng thấp không tick; dòng thiếu khoá ô', (tester) async {
      await _batch(tester, four);
      expect(find.text('Đã chọn 2/4'), findsOneWidget);
      expect(find.text('Xác nhận & lưu (2)'), findsOneWidget);
      expect(_box(tester, 'Augmentin').value, isTrue);
      expect(_box(tester, 'Xyzamol').value, isFalse);
      expect(_box(tester, 'Vitamin C').onChanged, isNull);
      expect(find.text('Thiếu số ngày – chạm để bổ sung'), findsOneWidget);
      expect(find.textContaining('Kiểm tra lại tên thuốc'), findsOneWidget);
      expect(find.text('1 viên · Sáng – Tối, sau ăn · 7 ngày'), findsOneWidget);
    });

    testWidgets('Chọn tất cả bỏ/chọn mọi dòng đủ, không chọn hộ dòng độ tin cậy thấp', (tester) async {
      await _batch(tester, four);
      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      expect(find.text('Đã chọn 0/4'), findsOneWidget);
      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      expect(find.text('Đã chọn 2/4'), findsOneWidget);
    });

    testWidgets('tick dòng độ tin cậy thấp phải xác nhận một lần', (tester) async {
      await _batch(tester, four);
      await tester.tap(_boxFinder('Xyzamol'));
      await tester.pumpAndSettle();
      expect(find.text('Tôi đã kiểm tra tên thuốc này'), findsOneWidget);
      await tester.tap(find.text('Tôi đã kiểm tra tên thuốc này'));
      await tester.pumpAndSettle();
      expect(find.text('Đã chọn 3/4'), findsOneWidget);
    });

    testWidgets('một lần bấm lưu đúng các thuốc đã chọn, mỗi thuốc với lịch theo bữa', (tester) async {
      final asked = <List<String>>[];
      final saved = <OcrDraft>[];
      await _batch(tester, four, checkAll: (names) async {
        asked.add(names);
        return MedicationCheck(checked: names);
      }, save: (d, _) async => saved.add(d));
      await tester.tap(find.text('Xác nhận & lưu (2)'));
      await tester.pumpAndSettle();
      expect(asked, [
        ['Augmentin', 'Hapacol'],
      ]);
      expect(saved.map((d) => d.name), ['Augmentin', 'Hapacol']);
      expect(saved.first.slots(MealTimes.defaults).times, ['07:30', '19:00']);
      expect(saved.last.meals, Meal.values);
      expect(find.text('Đã lưu 2 thuốc'), findsOneWidget);
      expect(find.text('Đã lưu'), findsNWidgets(2));
      expect(find.text('Xác nhận & lưu (0)'), findsOneWidget);
    });

    testWidgets('có xung đột thì không lưu thuốc nào; bỏ chọn thuốc xung đột rồi lưu phần còn lại', (tester) async {
      var calls = 0;
      final saved = <String>[];
      await _batch(tester, four, checkAll: (names) async {
        if (calls++ > 0) return MedicationCheck(checked: names);
        return MedicationCheck(
          risk: 'CAUTION',
          checked: [...names, 'Panadol'],
          ingredients: const {
            'Augmentin': ['Amoxicilin'],
            'Hapacol': ['Paracetamol'],
            'Panadol': ['Paracetamol'],
          },
          conflicts: const [
            MedicationConflict(
                type: 'DUPLICATE',
                risk: 'CAUTION',
                drugs: ['Paracetamol'],
                evidence: 'Hapacol, Panadol',
                message: '⚠ Hapacol, Panadol cùng chứa Paracetamol'),
          ],
        );
      }, save: (d, _) async => saved.add(d.name));
      await tester.tap(find.text('Xác nhận & lưu (2)'));
      await tester.pumpAndSettle();
      expect(find.text('Chưa lưu thuốc nào'), findsOneWidget);
      expect(find.text('Thuốc dính xung đột: Hapacol.'), findsOneWidget);
      expect(find.text('Vẫn lưu cả lô'), findsOneWidget); // chỉ CAUTION
      expect(saved, isEmpty);

      await tester.ensureVisible(find.text('Bỏ chọn thuốc xung đột'));
      await tester.tap(find.text('Bỏ chọn thuốc xung đột'));
      await tester.pumpAndSettle();
      expect(saved, isEmpty);
      expect(find.text('Đã chọn 1/4'), findsOneWidget);
      expect(_box(tester, 'Hapacol').value, isFalse);

      await tester.tap(find.text('Xác nhận & lưu (1)'));
      await tester.pumpAndSettle();
      expect(calls, 2);
      expect(saved, ['Augmentin']);
    });

    testWidgets('xung đột HIGH không có "Vẫn lưu cả lô"; quay lại giữ nguyên lựa chọn', (tester) async {
      final saved = <String>[];
      await _batch(tester, four, checkAll: (names) async => MedicationCheck(
            risk: 'HIGH',
            checked: names,
            ingredients: const {
              'Augmentin': ['Amoxicilin'],
            },
            conflicts: const [
              MedicationConflict(
                  type: 'ALLERGY', risk: 'HIGH', drugs: ['Amoxicilin'], about: 'Penicillin', message: '⚠ dị ứng'),
            ],
          ), save: (d, _) async => saved.add(d.name));
      await tester.tap(find.text('Xác nhận & lưu (2)'));
      await tester.pumpAndSettle();
      expect(find.text('Vẫn lưu cả lô'), findsNothing);
      await tester.ensureVisible(find.text('Quay lại chỉnh sửa'));
      await tester.tap(find.text('Quay lại chỉnh sửa'));
      await tester.pumpAndSettle();
      expect(saved, isEmpty);
      expect(find.text('Đã chọn 2/4'), findsOneWidget);
    });

    testWidgets('lỗi mạng giữa chừng: báo thuốc nào đã lưu, thử lại không lưu trùng', (tester) async {
      final saved = <String>[];
      var hapacolTries = 0;
      await _batch(tester, four, save: (d, _) async {
        if (d.name == 'Hapacol' && hapacolTries++ == 0) throw Exception('mất mạng');
        saved.add(d.name);
      });
      await tester.tap(find.text('Xác nhận & lưu (2)'));
      await tester.pumpAndSettle();
      expect(saved, ['Augmentin']);
      expect(find.textContaining('Đã lưu 1/2 thuốc. Chưa lưu được: Hapacol'), findsOneWidget);
      expect(find.text('Chưa lưu được – bấm lưu để thử lại'), findsOneWidget);

      await tester.tap(find.text('Xác nhận & lưu (1)'));
      await tester.pumpAndSettle();
      expect(saved, ['Augmentin', 'Hapacol']);
      expect(find.text('Đã lưu'), findsNWidgets(2));
    });

    testWidgets('thuốc đang dùng cùng tên: không chọn, chạm để cập nhật thuốc cũ', (tester) async {
      await _batch(tester, four, meds: [
        {'id': 'p1', 'name': 'augmentin', 'long_term': true},
        // Đợt đã uống xong: không tính là đang dùng.
        {'id': 'p2', 'name': 'Hapacol', 'long_term': false, 'start_date': DateTime(2026, 1, 1), 'duration_days': 5},
      ]);
      expect(find.text('Đã có trong tủ thuốc – chạm để cập nhật'), findsOneWidget);
      expect(_box(tester, 'Augmentin').onChanged, isNull);
      expect(find.text('Đã chọn 1/4'), findsOneWidget);
    });
  });
}

/// S22 với S23 thật; kiểm, lưu, tủ thuốc là giả.
Future<void> _batch(
  WidgetTester tester,
  List<OcrDrug> drugs, {
  Future<MedicationCheck> Function(List<String>)? checkAll,
  Future<void> Function(OcrDraft, MealTimes)? save,
  List<Map<String, dynamic>> meds = const [],
}) async {
  tester.view.physicalSize = const Size(1080, 4000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    scaffoldMessengerKey: scaffoldMessengerKey,
    onGenerateRoute: (settings) => settings.name == 's23'
        ? MaterialPageRoute<Object?>(settings: settings, builder: (_) => const S23())
        : MaterialPageRoute<void>(
            settings: RouteSettings(name: 's22', arguments: OcrResult(drugs: drugs, sourceInfo: '', rawText: '')),
            builder: (_) => S22(
              checkAll: checkAll ?? (names) async => MedicationCheck(checked: names),
              save: save ?? (_, _) async {},
              loadMeds: () async => meds,
              loadMealTimes: () async => MealTimes.defaults,
            ),
          ),
  ));
  await tester.pumpAndSettle();
}

Finder _boxFinder(String name) => find.descendant(
    of: find.ancestor(of: find.text(name), matching: find.byType(InkWell)).first, matching: find.byType(Checkbox));

Checkbox _box(WidgetTester tester, String name) => tester.widget<Checkbox>(_boxFinder(name));

int _ticks(WidgetTester tester) =>
    tester.widgetList<Icon>(find.byType(Icon)).where((w) => w.icon == PhosphorIconsBold.check).length;
