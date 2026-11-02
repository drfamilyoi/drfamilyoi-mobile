import 'package:drfamilyoi_mobile_pharmacist/features/rx/ocr_service.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_rx.dart';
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

  testWidgets('S22 không có nút lưu: không dòng nào có dấu tick tới khi S19 báo đã lưu', (tester) async {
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

  testWidgets('còn thuốc chưa lưu thì Xong hỏi lại trước khi bỏ danh sách', (tester) async {
    final opened = <Object?>[];
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
            settings: RouteSettings(
              arguments: OcrResult(drugs: [_drug('Paracetamol 500mg')], sourceInfo: '', rawText: ''),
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
    await tester.tap(find.text('Rời đi'));
    await tester.pumpAndSettle();
    expect(find.byType(S22), findsNothing);
  });
}

int _ticks(WidgetTester tester) =>
    tester.widgetList<Icon>(find.byType(Icon)).where((w) => w.icon == PhosphorIconsBold.check).length;
