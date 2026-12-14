import 'package:drfamilyoi_mobile_pharmacist/features/ai/medication_check.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/family/family_service.dart' show MedicationOwner;
import 'package:drfamilyoi_mobile_pharmacist/features/rx/meal_schedule.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/rx/medication_draft.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/rx/medication_tasks.dart' show DuplicateMedication;
import 'package:drfamilyoi_mobile_pharmacist/features/rx/ocr_service.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart' show T, scaffoldMessengerKey;
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_rx.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_safety.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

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

Color? _pillColor(WidgetTester tester, String label) => tester
    .widget<Material>(find.ancestor(of: find.text(label), matching: find.byType(Material)).first)
    .color;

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

  testWidgets('S19 báo đã lưu (pop plan) thì dòng đó đã lưu; chạm lại mở S19 sửa đúng thuốc đó', (tester) async {
    final opened = <Object?>[];
    await tester.pumpWidget(_app(_plan('p9', 'Paracetamol 500mg', days: 5), opened));
    await tester.ensureVisible(find.text('Paracetamol 500mg'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Paracetamol 500mg'));
    await tester.pumpAndSettle();
    expect((opened.single as Map)['ocr_review'], isTrue); // S19 says "Sửa thuốc"
    await tester.tap(find.text('đóng S19'));
    await tester.pumpAndSettle();
    expect(_ticks(tester), 1);
    await tester.ensureVisible(find.text('Paracetamol 500mg'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Paracetamol 500mg')); // đã lưu: chạm lại là sửa, không thêm thuốc thứ hai
    await tester.pumpAndSettle();
    expect(opened.length, 2);
    expect((opened.last as Map)['id'], 'p9');
  });

  testWidgets('đổi số ngày ở thẻ rồi sửa trong S19: thẻ hiện số ngày đã lưu ở S19, sửa lại được nhiều lần',
      (tester) async {
    final opened = <Object?>[];
    var s19Days = 3; // what the user types inside S19 each time
    await tester.pumpWidget(MaterialApp(
      scaffoldMessengerKey: scaffoldMessengerKey,
      onGenerateRoute: (settings) {
        if (settings.name == 's19') {
          opened.add(settings.arguments);
          final args = settings.arguments as Map<String, dynamic>;
          return MaterialPageRoute<Object?>(
            settings: settings,
            builder: (ctx) => Scaffold(
                body: TextButton(
                    onPressed: () => Navigator.of(ctx).pop(_plan('${args['id'] ?? 'p1'}', 'Paracetamol 500mg', days: s19Days)),
                    child: const Text('lưu S19'))),
          );
        }
        return MaterialPageRoute<void>(
          settings: RouteSettings(
              name: 's22',
              arguments: OcrResult(drugs: [_drug('Paracetamol 500mg', days: 5)], sourceInfo: '', rawText: '')),
          builder: (_) => S22(
            checkAll: (names) async => MedicationCheck(checked: names),
            save: (_, _) async => null,
            loadMeds: () async => const [],
            loadMealTimes: () async => MealTimes.defaults,
          ),
        );
      },
    ));
    await tester.pumpAndSettle();

    // Outside the card: 5 → 10 days.
    await tester.ensureVisible(find.text('5 ngày'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('5 ngày'));
    await tester.pumpAndSettle();
    await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), '10');
    await tester.tap(find.widgetWithText(TextButton, 'Xong'));
    await tester.pumpAndSettle();

    // Inside (S19): starts on 10, the user saves 3.
    await tester.ensureVisible(find.text('Paracetamol 500mg'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Paracetamol 500mg'));
    await tester.pumpAndSettle();
    expect((opened.last as Map)['duration_days'], 10);
    await tester.tap(find.text('lưu S19'));
    await tester.pumpAndSettle();
    expect(find.textContaining('3 ngày'), findsOneWidget);
    expect(find.textContaining('10 ngày'), findsNothing);
    expect(find.text('Đã lưu'), findsOneWidget);
    expect(find.textContaining('Xác nhận & lưu'), findsNothing); // nothing left for the batch

    // Edit again after saving: same plan, S19 starts on what was saved.
    s19Days = 4;
    await tester.ensureVisible(find.text('Paracetamol 500mg'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Paracetamol 500mg'));
    await tester.pumpAndSettle();
    final edit = opened.last as Map<String, dynamic>;
    expect(edit['id'], 'p1');
    expect(edit['duration_days'], 3);
    expect(edit.containsKey('ocr_review'), isFalse);
    await tester.tap(find.text('lưu S19'));
    await tester.pumpAndSettle();
    expect(find.textContaining('4 ngày'), findsOneWidget);
  });

  testWidgets('lưu cả lô xong vẫn sửa được từng thuốc (mở S19 có id, không phải thêm mới)', (tester) async {
    final opened = <Object?>[];
    await tester.pumpWidget(MaterialApp(
      scaffoldMessengerKey: scaffoldMessengerKey,
      onGenerateRoute: (settings) {
        if (settings.name == 's19') {
          opened.add(settings.arguments);
          return MaterialPageRoute<Object?>(settings: settings, builder: (_) => const Scaffold());
        }
        return MaterialPageRoute<void>(
          settings: RouteSettings(
              name: 's22',
              arguments: OcrResult(drugs: [_drug('Paracetamol 500mg', instructions: 'Ngày 2 lần, sau ăn', days: 5)], sourceInfo: '', rawText: '')),
          builder: (_) => S22(
            checkAll: (names) async => MedicationCheck(checked: names),
            save: (d, _) async => 'batch-1',
            loadMeds: () async => const [],
            loadMealTimes: () async => MealTimes.defaults,
          ),
        );
      },
    ));
    await tester.pumpAndSettle();
    await tester.tap(_boxFinder('Paracetamol 500mg'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xác nhận & lưu (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Đã lưu'), findsOneWidget);
    await tester.tap(find.text('Paracetamol 500mg'));
    await tester.pumpAndSettle();
    final args = opened.single as Map<String, dynamic>;
    expect(args['id'], 'batch-1');
    expect(args['duration_days'], 5);
    expect(args['schedule_mode'], 'MEAL');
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
    await tester.tap(_boxFinder('Paracetamol 500mg'));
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

    testWidgets('không tick sẵn dòng nào: chỉ người dùng tick (Fu 18/11)', (tester) async {
      await _batch(tester, four);
      expect(find.text('Đã chọn 0/4'), findsOneWidget);
      expect(find.text('Xác nhận & lưu (0)'), findsOneWidget);
      expect(_pillColor(tester, 'Xác nhận & lưu (0)'), T.n200); // chưa chọn thuốc: nút xám, không bấm được
      expect(_box(tester, 'Augmentin').value, isFalse);
      expect(_box(tester, 'Xyzamol').value, isFalse);
      expect(_box(tester, 'Vitamin C').value, isFalse);
      expect(_box(tester, 'Vitamin C').onChanged, isNotNull);
      expect(find.text('Thiếu số ngày'), findsOneWidget);
      expect(find.textContaining('Kiểm tra lại tên thuốc'), findsOneWidget);
      expect(find.text('Sau ăn sáng'), findsWidgets);
      expect(find.text('Sau ăn tối'), findsWidgets);
      expect(find.text('Sau ăn'), findsNothing);
      expect(find.text('Liều mỗi lần'), findsNWidgets(4));
      expect(find.text('7 ngày'), findsOneWidget);
      expect(find.text('Chọn số ngày'), findsOneWidget); // Vitamin C
    });

    testWidgets('thời hạn tính theo số viên hiện trên thẻ và chờ người dùng chọn', (tester) async {
      final drugs = parsePrescription('1. Thuốc A 5mg SL: 30 viên\nSáng 1 viên, tối 1 viên, sau ăn');
      await _batch(tester, drugs);
      expect(find.text('15 ngày'), findsOneWidget);
      expect(find.text('Tính theo số viên trong đơn'), findsOneWidget);
      expect(_box(tester, 'Thuốc A 5mg').value, isFalse);
      await tester.tap(find.byWidget(_box(tester, 'Thuốc A 5mg')));
      await tester.pumpAndSettle();
      expect(_box(tester, 'Thuốc A 5mg').value, isTrue);
    });

    testWidgets('Chọn tất cả bỏ/chọn mọi dòng đủ, không chọn hộ dòng độ tin cậy thấp', (tester) async {
      await _batch(tester, [aug, hap, low]);
      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      expect(find.text('Đã chọn 2/3'), findsOneWidget);
      expect(_box(tester, 'Xyzamol').value, isFalse);
      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      expect(find.text('Đã chọn 0/3'), findsOneWidget);
    });

    testWidgets('đơn không ghi số ngày: Chọn tất cả hỏi một lần rồi chọn hết', (tester) async {
      final saved = <OcrDraft>[];
      await _batch(tester, [vitC, _drug('Zinc', instructions: 'Ngày 2 lần, sau ăn')], save: (d, _) async => saved.add(d));
      expect(find.text('Đã chọn 0/2'), findsOneWidget);

      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      expect(find.text('Uống mấy ngày?'), findsOneWidget);
      await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), '0');
      await tester.tap(find.widgetWithText(TextButton, 'Xong'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Nhập số ngày từ 1'), findsOneWidget);

      await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), '5');
      await tester.tap(find.widgetWithText(TextButton, 'Xong'));
      await tester.pumpAndSettle();
      expect(find.text('Đã chọn 2/2'), findsOneWidget);

      await tester.tap(find.text('Xác nhận & lưu (2)'));
      await tester.pumpAndSettle();
      expect(saved.map((d) => d.days), [5, 5]);
    });

    testWidgets('chọn Dài hạn thay số ngày: lưu là thuốc dài hạn, không cần nhập số', (tester) async {
      final saved = <OcrDraft>[];
      await _batch(tester, [vitC], save: (d, _) async => saved.add(d));
      await tester.tap(_boxFinder('Vitamin C'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dài hạn'));
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), findsNothing);
      await tester.tap(find.widgetWithText(TextButton, 'Xong'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Dài hạn'), findsOneWidget);

      await tester.tap(find.text('Xác nhận & lưu (1)'));
      await tester.pumpAndSettle();
      expect(saved.single.longTerm, isTrue);
      expect(saved.single.error(MealTimes.defaults), isNull);
      // Lưu hết thì nút lưu biến mất, không để lại một nút (0) bấm không được.
      expect(find.textContaining('Xác nhận & lưu'), findsNothing);
      expect(find.text('Xong'), findsOneWidget);
    });

    testWidgets('tick một dòng thiếu số ngày: huỷ thì không chọn, nhập thì chọn đúng dòng đó', (tester) async {
      await _batch(tester, four, tick: ['Augmentin', 'Hapacol']);
      await tester.tap(_boxFinder('Vitamin C'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Huỷ'));
      await tester.pumpAndSettle();
      expect(find.text('Đã chọn 2/4'), findsOneWidget);

      await tester.tap(_boxFinder('Vitamin C'));
      await tester.pumpAndSettle();
      await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), '10');
      await tester.tap(find.widgetWithText(TextButton, 'Xong'));
      await tester.pumpAndSettle();
      expect(find.text('Đã chọn 3/4'), findsOneWidget);
      expect(_pillColor(tester, 'Xác nhận & lưu (3)'), isNot(T.n200));
      expect(find.textContaining('10 ngày'), findsOneWidget);
    });

    testWidgets('tick từng dòng: 1 Dài hạn + 2 dòng 10 ngày giữ đúng lựa chọn của từng dòng', (tester) async {
      final saved = <OcrDraft>[];
      final rows = [vitC, _drug('Zinc', instructions: 'Ngày 2 lần, sau ăn'), _drug('Omega 3', instructions: 'Ngày 1 lần')];
      await _batch(tester, rows, save: (d, _) async => saved.add(d));
      Future<void> tick(String name, String? days) async {
        await tester.tap(_boxFinder(name));
        await tester.pumpAndSettle();
        if (days == null) {
          await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Dài hạn')));
        } else {
          await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), days);
        }
        await tester.tap(find.widgetWithText(TextButton, 'Xong'));
        await tester.pumpAndSettle();
      }

      await tick('Vitamin C', null);
      await tick('Zinc', '10');
      await tick('Omega 3', '10');
      expect(find.text('Dài hạn'), findsOneWidget);
      expect(find.text('10 ngày'), findsNWidgets(2));
      expect(find.text('Xác nhận & lưu (3)'), findsOneWidget);
      await tester.tap(find.text('Xác nhận & lưu (3)'));
      await tester.pumpAndSettle();
      expect({for (final d in saved) d.name: d.longTerm ? 'LT' : '${d.days}'},
          {'Vitamin C': 'LT', 'Zinc': '10', 'Omega 3': '10'});
    });

    testWidgets('đổi số ngày một dòng (AI đọc 30 thay vì 10) không đụng dòng khác', (tester) async {
      final saved = <OcrDraft>[];
      await _batch(tester, [aug, hap, _drug('Alpha', instructions: 'Ngày 3 lần, sau ăn', days: 30)],
          save: (d, _) async => saved.add(d), tick: ['Augmentin', 'Hapacol', 'Alpha']);
      expect(find.text('Xác nhận & lưu (3)'), findsOneWidget);
      await tester.tap(find.text('30 ngày'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, '30'), findsOneWidget); // opens on the row's current value
      await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), '10');
      await tester.tap(find.widgetWithText(TextButton, 'Xong'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('3 ngày'));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Dài hạn')));
      await tester.tap(find.widgetWithText(TextButton, 'Xong'));
      await tester.pumpAndSettle();
      expect(find.text('Xác nhận & lưu (3)'), findsOneWidget); // changing days keeps the selection
      await tester.tap(find.text('Xác nhận & lưu (3)'));
      await tester.pumpAndSettle();
      expect({for (final d in saved) d.name: d.longTerm ? 'LT' : '${d.days}'},
          {'Augmentin': '7', 'Hapacol': 'LT', 'Alpha': '10'});
    });

    testWidgets('dòng đã lưu không còn ô tick: chọn thêm 2 dòng thì nút đếm đúng 2', (tester) async {
      await _batch(tester, [aug, hap, vitC, _drug('Zinc', instructions: 'Ngày 2 lần, sau ăn')], tick: ['Augmentin', 'Hapacol']);
      await tester.tap(find.text('Xác nhận & lưu (2)'));
      await tester.pumpAndSettle();
      expect(find.byType(Checkbox), findsNWidgets(3)); // "Chọn tất cả" + the two unsaved rows
      await tester.tap(find.byType(Checkbox).first); // Chọn tất cả
      await tester.pumpAndSettle();
      await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), '5');
      await tester.tap(find.widgetWithText(TextButton, 'Xong'));
      await tester.pumpAndSettle();
      expect(find.text('Xác nhận & lưu (2)'), findsOneWidget);
    });

    testWidgets('tick dòng độ tin cậy thấp phải xác nhận một lần', (tester) async {
      await _batch(tester, four, tick: ['Augmentin', 'Hapacol']);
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
      }, save: (d, _) async => saved.add(d), tick: ['Augmentin', 'Hapacol']);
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
      }, save: (d, _) async => saved.add(d.name), tick: ['Augmentin', 'Hapacol']);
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
          ), save: (d, _) async => saved.add(d.name), tick: ['Augmentin', 'Hapacol']);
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
      }, tick: ['Augmentin', 'Hapacol']);
      await tester.tap(find.text('Xác nhận & lưu (2)'));
      await tester.pumpAndSettle();
      expect(saved, ['Augmentin']);
      expect(find.textContaining('Đã lưu 1/2 thuốc. Chưa lưu được: Hapacol'), findsOneWidget);
      expect(find.text('Chưa lưu được'), findsOneWidget);

      await tester.tap(find.text('Xác nhận & lưu (1)'));
      await tester.pumpAndSettle();
      expect(saved, ['Augmentin', 'Hapacol']);
      expect(find.text('Đã lưu'), findsNWidgets(2));
    });

    testWidgets('máy chủ từ chối thuốc trùng tên (MED_017): thuốc khác vẫn lưu, dòng trùng báo lý do', (tester) async {
      final saved = <String>[];
      await _batch(tester, four, save: (d, _) async {
        if (d.name == 'Hapacol') throw const DuplicateMedication('Hapacol');
        saved.add(d.name);
      }, tick: ['Augmentin', 'Hapacol']);
      await tester.tap(find.text('Xác nhận & lưu (2)'));
      await tester.pumpAndSettle();
      expect(saved, ['Augmentin']);
      expect(find.textContaining('Không lưu Hapacol: đã có trong tủ thuốc đang dùng. (MED_017)'), findsOneWidget);
      // Not a network failure: no "retry" status, the row is unticked and says why.
      expect(find.text('Chưa lưu được'), findsNothing);
      expect(_box(tester, 'Hapacol').value, isFalse);
      expect(find.textContaining('đã có trong tủ thuốc đang dùng. Hãy sửa thuốc cũ'), findsWidgets);
    });

    testWidgets('thuốc đang dùng cùng tên: không chọn, chạm để cập nhật thuốc cũ', (tester) async {
      await _batch(tester, four, meds: [
        {'id': 'p1', 'name': 'augmentin', 'long_term': true},
        // Đợt đã uống xong: không tính là đang dùng.
        {'id': 'p2', 'name': 'Hapacol', 'long_term': false, 'start_date': DateTime(2026, 1, 1), 'duration_days': 5},
      ], tick: ['Hapacol']);
      expect(find.text('Đã có trong tủ thuốc'), findsOneWidget);
      expect(_box(tester, 'Augmentin').onChanged, isNull);
      expect(find.text('Đã chọn 1/4'), findsOneWidget);
    });

    testWidgets('chạm thuốc đang dùng: mở chính thuốc đó (có id) với liều, lịch, số ngày của đơn mới', (tester) async {
      final opened = <Object?>[];
      tester.view.physicalSize = const Size(1080, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final old = <String, dynamic>{
        'id': 'p1', 'name': 'Augmentin', 'dosage_per_time': '2 viên', 'long_term': false,
        'start_date': DateTime.now(), 'duration_days': 30, 'stock_quantity': 9,
        'schedule_mode': 'CUSTOM', 'alarm_times': ['07:00', '19:00'], 'alarm_meals': [null, null],
      };
      await tester.pumpWidget(MaterialApp(
        scaffoldMessengerKey: scaffoldMessengerKey,
        onGenerateRoute: (settings) {
          if (settings.name == 's19') {
            opened.add(settings.arguments);
            return MaterialPageRoute<Object?>(
              settings: settings,
              builder: (ctx) => Scaffold(
                  body: TextButton(onPressed: () => Navigator.of(ctx).pop(_plan('p1', 'Augmentin')), child: const Text('đóng S19'))),
            );
          }
          return MaterialPageRoute<void>(
            settings: RouteSettings(
                name: 's22',
                arguments: OcrResult(
                    drugs: [_drug('Augmentin', instructions: 'Ngày 3 lần sáng trưa tối, sau ăn', days: 7)],
                    sourceInfo: '',
                    rawText: '')),
            builder: (_) => S22(
              checkAll: (names) async => MedicationCheck(checked: names),
              save: (_, _) async => null,
              loadMeds: () async => [old],
              loadMealTimes: () async => MealTimes.defaults,
            ),
          );
        },
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Augmentin'));
      await tester.pumpAndSettle();
      final args = opened.single as Map<String, dynamic>;
      expect(args['id'], 'p1'); // cập nhật thuốc cũ, không tạo thuốc thứ hai
      expect(args['stock_quantity'], 9); // tồn kho giữ nguyên
      expect(args['dosage_per_time'], '1 viên');
      expect(args['duration_days'], 7);
      expect(args['start_date'], DateUtils.dateOnly(DateTime.now())); // đơn mới tính từ hôm nay
      expect(args['doses_per_day'], 3);
      expect(args['schedule_mode'], 'MEAL');
      expect(args['alarm_times'], isNull); // giờ cũ (2 cữ) không đè lịch mới
      await tester.tap(find.text('đóng S19'));
      await tester.pumpAndSettle();
      expect(_ticks(tester), 1);
    });

    testWidgets('đơn mới không ghi số ngày, không đọc được lịch: giữ ngày bắt đầu, số ngày và giờ cũ', (tester) async {
      final opened = <Object?>[];
      final start = DateTime(2026, 11, 1);
      final old = <String, dynamic>{
        'id': 'p1', 'name': 'Amlodipin', 'dosage_per_time': '1 viên', 'long_term': true,
        'start_date': start, 'schedule_mode': 'CUSTOM', 'alarm_times': ['08:00'], 'alarm_meals': [null],
      };
      await tester.pumpWidget(MaterialApp(
        onGenerateRoute: (settings) {
          if (settings.name == 's19') {
            opened.add(settings.arguments);
            return MaterialPageRoute<Object?>(settings: settings, builder: (_) => const Scaffold());
          }
          return MaterialPageRoute<void>(
            settings: RouteSettings(
                name: 's22',
                arguments: OcrResult(drugs: [_drug('Amlodipin', dosage: 'Xem ảnh', instructions: '')], sourceInfo: '', rawText: '')),
            builder: (_) => S22(loadMeds: () async => [old], loadMealTimes: () async => MealTimes.defaults),
          );
        },
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Amlodipin'));
      await tester.pumpAndSettle();
      final args = opened.single as Map<String, dynamic>;
      expect(args['id'], 'p1');
      expect(args['start_date'], start);
      expect(args['long_term'], isTrue);
      expect(args['dosage_per_time'], '1 viên');
      expect(args['alarm_times'], ['08:00']);
    });

    testWidgets('S19 single-drug review receives the day count / long-term chosen on S22', (tester) async {
      final opened = <Object?>[];
      tester.view.physicalSize = const Size(1080, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        scaffoldMessengerKey: scaffoldMessengerKey,
        onGenerateRoute: (settings) {
          if (settings.name == 's19') {
            opened.add(settings.arguments);
            return MaterialPageRoute<Object?>(
              settings: settings,
              builder: (ctx) => Scaffold(
                  body: TextButton(onPressed: () => Navigator.of(ctx).pop(_plan('p2', 'Vitamin C', days: 14)), child: const Text('đóng S19'))),
            );
          }
          return MaterialPageRoute<void>(
            settings: RouteSettings(
                name: 's22',
                arguments: OcrResult(drugs: [vitC, _drug('Zinc', instructions: 'Ngày 2 lần, sau ăn')], sourceInfo: '', rawText: '')),
            builder: (_) => S22(
              checkAll: (names) async => MedicationCheck(checked: names),
              save: (_, _) async => null,
              loadMeds: () async => const [],
              loadMealTimes: () async => MealTimes.defaults,
            ),
          );
        },
      ));
      await tester.pumpAndSettle();

      await tester.tap(_boxFinder('Vitamin C'));
      await tester.pumpAndSettle();
      await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), '14');
      await tester.tap(find.widgetWithText(TextButton, 'Xong'));
      await tester.pumpAndSettle();
      await tester.tap(_boxFinder('Zinc'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dài hạn'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Xong'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Vitamin C'));
      await tester.pumpAndSettle();
      expect((opened.last as Map<String, dynamic>)['duration_days'], 14);
      await tester.tap(find.text('đóng S19'));
      await tester.pumpAndSettle();
      // Saved on S19: the row leaves the batch and only Zinc is still pending.
      expect(_ticks(tester), 1);
      expect(find.text('Xác nhận & lưu (1)'), findsOneWidget);

      await tester.tap(find.text('Zinc'));
      await tester.pumpAndSettle();
      final zinc = opened.last as Map<String, dynamic>;
      expect(zinc['long_term'], isTrue);
      expect(zinc.containsKey('duration_days'), isFalse);
    });

    testWidgets('Fu 18/11: tick 2 thẻ thì nút là (2) và lưu đúng 2 thuốc', (tester) async {
      final saved = <String>[];
      await _batch(tester, [aug, hap], save: (d, _) async => saved.add(d.name), tick: ['Augmentin', 'Hapacol']);
      expect(_box(tester, 'Augmentin').value, isTrue);
      expect(_box(tester, 'Hapacol').value, isTrue);
      await tester.tap(find.text('Xác nhận & lưu (2)'));
      await tester.pumpAndSettle();
      expect(saved, ['Augmentin', 'Hapacol']);
      expect(find.textContaining('Xác nhận & lưu'), findsNothing);
    });

    testWidgets('xung đột không khớp tên thuốc nào: Bỏ chọn bỏ cả lô, không mở lại S23 mãi', (tester) async {
      var calls = 0;
      await _batch(tester, [aug, hap], checkAll: (names) async {
        calls++;
        return MedicationCheck(checked: names, conflicts: const [
          MedicationConflict(type: 'INTERACTION', risk: 'HIGH', drugs: ['Warfarin', 'Ibuprofen'], message: '⚠'),
        ]);
      }, tick: ['Augmentin', 'Hapacol']);
      await tester.tap(find.text('Xác nhận & lưu (2)'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Bỏ chọn cả lô'));
      await tester.tap(find.text('Bỏ chọn cả lô'));
      await tester.pumpAndSettle();
      expect(find.text('Đã chọn 0/2'), findsOneWidget);
      expect(find.textContaining('Đã bỏ chọn Augmentin, Hapacol'), findsOneWidget);
      expect(calls, 1);
    });

    testWidgets('bấm ô đang khoá chỉ báo lý do, không mở S19; chạm thẻ vẫn mở', (tester) async {
      await _batch(tester, [aug, _drug('Siro ho', dosage: 'Xem ảnh', days: 3)]);
      final routes = find.byType(S22, skipOffstage: false);
      await tester.tap(_boxFinder('Siro ho'));
      await tester.pumpAndSettle();
      expect(routes, findsOneWidget);
      expect(find.textContaining('Thuốc này thiếu liều'), findsOneWidget);

      await tester.tap(find.text('Siro ho'));
      await tester.pumpAndSettle();
      expect(routes, findsNWidgets(2));
    });
  });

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
}

/// S22 với S23 thật; kiểm, lưu, tủ thuốc là giả.
Future<void> _batch(
  WidgetTester tester,
  List<OcrDrug> drugs, {
  Future<MedicationCheck> Function(List<String>)? checkAll,
  Future<void> Function(OcrDraft, MealTimes)? save,
  List<Map<String, dynamic>> meds = const [],
  List<String> tick = const [], // rows the user ticks first: nothing is ticked for them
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
              save: save ?? (_, _) async => null,
              loadMeds: () async => meds,
              loadMealTimes: () async => MealTimes.defaults,
            ),
          ),
  ));
  await tester.pumpAndSettle();
  for (final name in tick) {
    await tester.tap(_boxFinder(name));
    await tester.pumpAndSettle();
  }
}

Finder _boxFinder(String name) => find.descendant(
    of: find.ancestor(of: find.text(name), matching: find.byType(InkWell)).first, matching: find.byType(Checkbox));

Checkbox _box(WidgetTester tester, String name) => tester.widget<Checkbox>(_boxFinder(name));

/// Rows saved through S19 or the batch show the 'Đã lưu' status.
int _ticks(WidgetTester tester) =>
    find.text('Đã lưu').evaluate().length;

/// What a real S19 pops after saving: the plan with its id.
Map<String, dynamic> _plan(String id, String name, {int? days = 7}) => {
      'id': id,
      'name': name,
      'dosage_per_time': '1 viên',
      'doses_per_day': 2,
      'duration_days': days,
      'long_term': days == null,
      'start_date': DateTime(2026, 11, 18),
      'meal_timing': 'Sau ăn',
      'schedule_mode': 'MEAL',
      'alarm_times': ['07:30', '19:00'],
      'alarm_meals': ['BREAKFAST', 'DINNER'],
      'stock_quantity': 14,
    };
