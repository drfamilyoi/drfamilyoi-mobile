import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_rx.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _s19(Map<String, dynamic>? args) => MaterialApp(
      onGenerateRoute: (_) => MaterialPageRoute<void>(
        settings: RouteSettings(name: 's19', arguments: args),
        builder: (_) => const S19(),
      ),
    );

void main() {
  group('resizeTimes', () {
    List<String> resize(List<String> t, int n) => S19Times.resize(t, n);

    test('tăng số lần giữ giờ đã chỉnh tay', () {
      expect(resize(['07:30', '19:45'], 3), ['07:30', '14:00', '19:45']);
    });

    test('giảm số lần bỏ giờ muộn nhất, giữ giờ đã chỉnh', () {
      expect(resize(['06:15', '13:10', '21:40'], 2), ['06:15', '13:10']);
    });

    test('giờ mặc định đã có hết thì lấy giờ tròn còn trống', () {
      expect(resize(['08:00', '20:00'], 3), ['08:00', '14:00', '20:00']);
      expect(resize([], 2), ['08:00', '20:00']);
      expect(resize(['08:00', '14:00', '20:00'], 3), ['08:00', '14:00', '20:00']);
      final six = resize(['06:00', '09:00', '12:00', '15:00', '18:00'], 6);
      expect(six.toSet().length, 6);
    });
  });

  testWidgets('số ngày ngoài danh sách (10 ngày từ trợ lý AI) hiện đúng 10', (tester) async {
    await tester.pumpWidget(_s19({'name': 'Augmentin', 'duration_days': 10, 'alarm_times': ['08:00', '20:00']}));
    await tester.pump();
    expect(find.text('10 ngày'), findsOneWidget);
    expect(find.text('30 ngày'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sửa thuốc: nút là "Ngừng thuốc này", câu dưới nói nhật ký được giữ', (tester) async {
    await tester.pumpWidget(_s19({'id': 'x', 'name': 'Augmentin', 'duration_days': 30, 'alarm_times': ['08:00']}));
    await tester.pump();
    await tester.scrollUntilVisible(find.text('Ngừng thuốc này'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Ngừng thuốc này'), findsOneWidget);
    expect(find.textContaining('không xoá nhật ký'), findsOneWidget);
    expect(find.textContaining('Xoá lịch nhắc'), findsNothing);
  });
}
