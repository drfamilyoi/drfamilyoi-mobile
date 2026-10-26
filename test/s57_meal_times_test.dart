// S57 · Giờ ăn của bạn (081): đặt một lần, lịch theo bữa ăn dời theo.
import 'package:drfamilyoi_mobile_pharmacist/features/rx/meal_schedule.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_profile.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_rx.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _s57(MealTimes initial, List<MealTimes> saved, {Future<int> Function(MealTimes)? save}) => MaterialApp(
      scaffoldMessengerKey: scaffoldMessengerKey,
      home: S57(
        load: () async => initial,
        save: save ??
            (t) async {
              saved.add(t);
              return 2;
            },
      ),
    );

void main() {
  testWidgets('mở ra hiện giờ đang lưu', (tester) async {
    await tester.pumpWidget(_s57(const MealTimes('06:30', '11:00', '18:00'), []));
    await tester.pump();
    expect(find.text('06:30'), findsOneWidget);
    expect(find.text('11:00'), findsOneWidget);
    expect(find.text('18:00'), findsOneWidget);
  });

  testWidgets('giờ sai thứ tự: báo lỗi, không cho lưu', (tester) async {
    final saved = <MealTimes>[];
    await tester.pumpWidget(_s57(const MealTimes('07:30', '08:00', '18:30'), saved));
    await tester.pump();
    expect(find.textContaining('theo thứ tự'), findsOneWidget);
    await tester.tap(find.text('Lưu'));
    await tester.pump();
    expect(saved, isEmpty);
  });

  testWidgets('lưu gọi save với giờ đang hiện, báo số lịch đổi theo', (tester) async {
    final saved = <MealTimes>[];
    await tester.pumpWidget(_s57(MealTimes.defaults, saved));
    await tester.pump();
    await tester.tap(find.text('Lưu'));
    await tester.pumpAndSettle();
    expect(saved.single, MealTimes.defaults);
    expect(find.text('Đã cập nhật giờ ăn · 2 lịch đổi theo'), findsOneWidget);
  });

  testWidgets('S07 có dòng "Giờ ăn" với giờ hiện tại, chạm mở S57', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: const S07(),
      onGenerateRoute: (s) => MaterialPageRoute<void>(
          settings: s, builder: (_) => s.name == 's57' ? const Text('S57 mở') : const SizedBox()),
    ));
    await tester.pump();
    final row = find.text('Giờ ăn');
    await tester.scrollUntilVisible(row, 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('07:00 · 11:30 · 18:30 — lịch theo bữa tự đổi theo'), findsOneWidget);
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.text('S57 mở'), findsOneWidget);
  });

  testWidgets('mất mạng: báo lỗi, màn vẫn mở', (tester) async {
    await tester.pumpWidget(_s57(MealTimes.defaults, [], save: (_) async => throw Exception('offline')));
    await tester.pump();
    await tester.tap(find.text('Lưu'));
    await tester.pumpAndSettle();
    expect(find.text('Chưa lưu được — kiểm tra kết nối mạng rồi thử lại.'), findsOneWidget);
    expect(find.text('Giờ ăn của bạn'), findsOneWidget);
  });
}
