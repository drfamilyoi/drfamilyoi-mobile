import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/earnings_repo.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/earnings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

Future<void> _pump(WidgetTester tester, Widget screen, {Object? arg}) async {
  GoogleFonts.config.allowRuntimeFetching = false;
  await tester.pumpWidget(MaterialApp(
    onGenerateRoute: (s) => MaterialPageRoute(
        settings: RouteSettings(name: s.name, arguments: s.name == '/' ? arg : s.arguments),
        builder: (_) => s.name == '/' ? screen : const Scaffold()),
  ));
  await tester.pumpAndSettle();
}

void main() {
  test('kỳ đọc từ view: trạng thái hiển thị và số tiền là của dòng chi trả', () {
    final p = Payout.fromRow({
      'id': 'po', 'period': '2026-09-01', 'payable_calls': 14, 'rate_vnd': 30000, 'amount_vnd': 420000,
      'due_date': '2026-10-05', 'display_status': 'OVERDUE', 'paid_at': null,
    });
    expect((p.label, p.amountVnd, p.dueDate), ('Quá hạn', 420000, DateTime(2026, 10, 5)));
  });

  test('tháng tính theo giờ Việt Nam', () {
    // 17:30 UTC ngày 31/10 đã là 00:30 ngày 01/11 ở Việt Nam.
    expect(vnMonth(DateTime.utc(2026, 10, 31, 17, 30)), DateTime(2026, 11));
    expect(vnMonth(DateTime.utc(2026, 10, 31, 16, 59)), DateTime(2026, 10));
  });

  test('chỉ cuộc được tính mới ra tiền', () {
    final m = MonthEarnings.sample(DateTime(2026, 10));
    expect((m.payableCalls, m.amountVnd), (2, 60000));
  });

  testWidgets('P29: tạm tính tháng này, đơn giá 30.000 đ mỗi phiên', (tester) async {
    await _pump(tester, const P29Earnings());
    expect(find.textContaining('30.000 đ'), findsWidgets);
    expect(find.text('Tạm tính'), findsOneWidget);
    expect(find.text('60.000 đ'), findsWidgets);
    expect(find.textContaining('500'), findsNothing, reason: 'không còn tính theo phút');
  });

  testWidgets('P30: chưa có kỳ nào thì báo đúng câu của AC2', (tester) async {
    await _pump(tester, P30PayoutHistory(load: () async => const []));
    expect(find.text('Bạn chưa có lịch sử thanh toán nào.'), findsOneWidget);
  });

  testWidgets('P30: lọc theo trạng thái, quá hạn tô đỏ', (tester) async {
    final rows = [
      Payout('a', DateTime(2026, 9), 14, 30000, 420000, DateTime(2026, 10, 5), 'OVERDUE', null),
      Payout('b', DateTime(2026, 8), 11, 30000, 330000, DateTime(2026, 9, 5), 'PAID', DateTime(2026, 9, 4)),
    ];
    await _pump(tester, P30PayoutHistory(load: () async => rows));
    expect(find.text('Tháng 09.2026'), findsOneWidget);
    expect(find.text('Tháng 08.2026'), findsOneWidget);
    await tester.tap(find.text('Đã trả').first);
    await tester.pumpAndSettle();
    expect(find.text('Tháng 09.2026'), findsNothing);
    expect(find.text('Tháng 08.2026'), findsOneWidget);
  });

  testWidgets('P31: cuộc dưới 1 phút không tính tiền và nói vì sao', (tester) async {
    const call = EarningCall('c', 's', 'VOICE', null, null, 47, false);
    await _pump(tester, const P31CallRecord(), arg: (call, 30000));
    expect(find.text('KHÔNG TÍNH TIỀN'), findsOneWidget); // microLabel viết hoa
    expect(find.text('Cuộc gọi kết nối dưới 1 phút nên không tính tiền.'), findsOneWidget);
  });

  testWidgets('P33: kỳ đã chốt dùng số của dòng chi trả', (tester) async {
    final payout = Payout('a', DateTime(2026, 9), 14, 25000, 350000, DateTime(2026, 10, 5), 'PENDING', null);
    await _pump(tester, const P33PayoutPeriod(), arg: payout);
    expect(find.text('Kỳ tháng 09.2026'), findsOneWidget);
    expect(find.text('14 phiên'), findsOneWidget);
    expect(find.text('25.000 đ / phiên'), findsOneWidget, reason: 'đơn giá lúc chốt, không phải giá hiện tại');
    expect(find.text('350.000 đ'), findsOneWidget);
  });
}
