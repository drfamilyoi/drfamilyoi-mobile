// S57 · Giờ ăn của bạn (081): đặt một lần, lịch theo bữa ăn dời theo.
import 'package:drfamilyoi_mobile_pharmacist/features/rx/meal_schedule.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart';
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

  testWidgets('203: giờ ăn không còn chỗ cho cữ uống thì báo lỗi và cho chỉnh lại', (tester) async {
    await tester.pumpWidget(_s57(MealTimes.defaults, [], save: (_) async => throw const MealTimeConflict()));
    await tester.pump();
    await tester.tap(find.text('Lưu'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Không thể xếp giờ uống'), findsOneWidget);
    expect(find.text('Giờ ăn của bạn'), findsOneWidget);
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
