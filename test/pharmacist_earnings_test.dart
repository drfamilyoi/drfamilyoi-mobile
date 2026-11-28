import 'package:drfamilyoi_mobile_pharmacist/features/auth/push_notification_service.dart';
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

Earning _e(String id, int vnd, DateTime month, {String kind = 'CONSULTATION', String? payout, DateTime? at}) => Earning(
    id: id, kind: kind, amountVnd: vnd, earnedMonth: month, createdAt: at ?? month.add(const Duration(days: 3)), payoutId: payout);

Payout _p({String status = 'PAID', int attempts = 1, String? reason}) => Payout(
    id: 'po1', period: DateTime(2026, 9), grossVnd: 105000, commissionRate: 0.3, commissionVnd: 31500, netVnd: 73500,
    status: status, attempts: attempts, failureReason: reason, gatewayRef: status == 'PAID' ? 'SBPO-po1' : null,
    bankLast4: '6789', paidAt: status == 'PAID' ? DateTime(2026, 10, 5, 9) : null, createdAt: DateTime(2026, 10, 5, 9));

void main() {
  final sep = DateTime(2026, 9), oct = DateTime(2026, 10);
  final ledger = [_e('a', 60000, sep), _e('b', 45000, sep), _e('c', 90000, oct)];

  test('tháng theo giờ Việt Nam', () {
    expect(vnMonth(DateTime.utc(2026, 9, 30, 16, 30)), DateTime(2026, 9)); // 23:30 VN
    expect(vnMonth(DateTime.utc(2026, 9, 30, 17, 30)), DateTime(2026, 10)); // 00:30 VN
  });

  test('earned_month đọc ra tháng, không lệch múi giờ', () {
    final e = Earning.fromRow({'id': 'x', 'kind': 'CONSULTATION', 'amount_vnd': 60000, 'earned_month': '2026-09-01',
        'created_at': '2026-09-30T16:30:00Z', 'payout_id': null});
    expect(e.earnedMonth, DateTime(2026, 9));
  });

  test('kỳ chuyển kế tiếp: tháng trước, 30%, ngày 05', () {
    final before = nextTransfer(ledger, 0.3, DateTime(2026, 10, 3));
    expect((before.gross, before.commission, before.net, before.date), (105000, 31500, 73500, DateTime(2026, 10, 5)));
    expect(nextTransfer(ledger, 0.3, DateTime(2026, 10, 6)).date, DateTime(2026, 11, 5));
    final withReversal = [...ledger, _e('r', -60000, sep, kind: 'REVERSAL')];
    expect(nextTransfer(withReversal, 0.3, DateTime(2026, 10, 3)).gross, 45000);
    final paid = [for (final e in ledger) e.earnedMonth == sep ? _e(e.id, e.amountVnd, sep, payout: 'po1') : e];
    expect(nextTransfer(paid, 0.3, DateTime(2026, 10, 6)).gross, 0);
    expect(earnedIn(ledger, oct), 90000);
  });

  testWidgets('P29: thu nhập tháng, kỳ kế tiếp sau phí, TK đã che', (tester) async {
    await _pump(tester, P29Earnings(
        now: () => DateTime.utc(2026, 10, 3, 3),
        load: () async => (earnings: ledger, payouts: <Payout>[], rate: 0.3, bankLast4: '6789')));
    expect(find.textContaining('73.500', findRichText: true), findsWidgets);
    expect(find.textContaining('phí nền tảng trên tiền phiên'), findsOneWidget);
    expect(find.textContaining('Dự kiến lập kỳ ngày 05/10'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Lịch sử từng phiên')).dy,
      lessThan(tester.getTopLeft(find.text('Chi trả')).dy),
    );
    expect(find.textContaining('•••• 6789'), findsOneWidget);
    expect(find.textContaining('90.000', findRichText: true), findsWidgets); // tháng 10
  });

  testWidgets('P29: chưa có TK xác minh thì thu nhập được giữ', (tester) async {
    await _pump(tester, P29Earnings(
        now: () => DateTime.utc(2026, 10, 3, 3),
        load: () async => (earnings: ledger, payouts: <Payout>[], rate: 0.3, bankLast4: null)));
    expect(find.textContaining('được giữ tới khi có'), findsOneWidget);
  });

  testWidgets('P29: xem thêm giao dịch và mở lịch sử chi trả trên màn hình hẹp', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    addTearDown(tester.view.reset);
    final entries = [
      ...ledger.take(2),
      for (var day = 1; day <= 6; day++)
        _e('oct-$day', day == 1 ? -12000 : 40000, oct,
            kind: day == 1 ? 'REVERSAL' : 'CONSULTATION',
            at: DateTime.utc(2026, 10, day, 3)),
    ];
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.5)),
        child: child!,
      ),
      routes: {'p30': (_) => const Scaffold(body: Text('Lịch sử chi trả'))},
      home: P29Earnings(
        now: () => DateTime.utc(2026, 10, 15),
        load: () async => (earnings: entries, payouts: [_p(status: 'PENDING_APPROVAL')],
            rate: 0.3, bankLast4: '6789'),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Tháng 09/2026 · Chờ duyệt'), findsOneWidget);
    expect(find.text('Hoàn tiền khiếu nại'), findsNothing);
    final more = find.text('Xem thêm ghi nhận');
    await tester.scrollUntilVisible(more, 180);
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(find.text('Hoàn tiền khiếu nại'), findsOneWidget);
    expect(more, findsNothing);

    final payouts = find.text('Lịch sử chuyển khoản');
    await tester.ensureVisible(payouts);
    await tester.pumpAndSettle();
    await tester.tap(payouts);
    await tester.pumpAndSettle();
    expect(find.text('Lịch sử chi trả'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('P30: kỳ lỗi còn lượt thử', (tester) async {
    await _pump(tester, P30PayoutHistory(
        load: () async => [_p(status: 'FAILED', attempts: 1, reason: 'sandbox transfer configured to fail')]));
    expect(find.textContaining('Lỗi — sandbox transfer configured to fail · sẽ thử lại'), findsOneWidget);
  });

  testWidgets('P33: tổng các dòng bằng gross của kỳ', (tester) async {
    await _pump(tester, P33PayoutPeriod(
        load: (_) async => (_p(), [_e('a', 60000, sep, payout: 'po1'), _e('b', 45000, sep, payout: 'po1')])), arg: 'po1');
    expect(find.text('105.000 đ'), findsWidgets);
    expect(find.text('73.500 đ'), findsWidgets);
  });

  test('push kỳ chuyển khoản mở P33 của đúng kỳ', () {
    expect(serverPushPayload({'type': 'PAYOUT_PAID', 'payoutId': 'po1'}), 'PAYOUT_PAID:po1');
    expect(isServerPushPayload('PAYOUT_FAILED:po1'), isTrue);
    expect(payoutPushDestination('PAYOUT_PAID:po1'), (pharmacist: true, route: 'p33', bookingId: 'po1'));
  });

  test('next transfer: commission only on session money', () {
    final m = DateTime(2026, 11);
    Earning e(String kind, int amt) => Earning(id: '$kind$amt', kind: kind, amountVnd: amt, earnedMonth: m, createdAt: m);
    final next = nextTransfer([e('CONSULTATION', 100000), e('PLAN_CALL', 40000), e('KPI_BONUS', 50000)], 0.3, DateTime(2026, 12, 2));
    expect([next.gross, next.commission, next.net], [190000, 30000, 160000]);
  });
}
