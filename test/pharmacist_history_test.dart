import 'dart:async';

import 'package:drfamilyoi_mobile_pharmacist/features/payments/consultation_history_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/earnings_repo.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/design.dart' show PharmTabBar;
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/earnings.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/history.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/records_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'consultation_history_test.dart' show FakeHistoryApi, historyJson;

class _DelayedOctoberHistory extends FakeHistoryApi {
  final october = Completer<HistoryPage>();

  _DelayedOctoberHistory() : super([historyJson('september', 'REVERSED')]);

  @override
  Future<HistoryPage> list(String role,
      {String filter = 'ALL', DateTime? month, String? before, int limit = 20}) {
    if (month?.month == 10) return october.future;
    return super.list(role, filter: filter, month: month, before: before, limit: limit);
  }
}

Future<void> _pump(WidgetTester tester, Widget w) async {
  GoogleFonts.config.allowRuntimeFetching = false;
  await tester.pumpWidget(MaterialApp(home: w, onGenerateRoute: (s) => MaterialPageRoute(builder: (_) => const Scaffold())));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('P34 hides navigation from profile and keeps it from the queue', (tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    for (final origin in ConsultHistoryOrigin.values) {
      await tester.pumpWidget(MaterialApp(
        key: ValueKey(origin),
        initialRoute: 'p34',
        onGenerateRoute: (_) => null,
        onGenerateInitialRoutes: (_) => [
          MaterialPageRoute<void>(
            settings: RouteSettings(name: 'p34', arguments: origin),
            builder: (_) => P34ConsultHistory(load: () async => []),
          ),
        ],
      ));
      await tester.pumpAndSettle();
      final bottomBar = find.byType(PharmTabBar);
      if (origin == ConsultHistoryOrigin.profile) {
        expect(bottomBar, findsNothing);
      } else {
        expect(tester.widget<PharmTabBar>(bottomBar).active, 'p17');
      }
    }
  });

  const totals = {'earnedVnd': 120000, 'commissionRate': 0.3, 'commissionVnd': 36000, 'netVnd': 84000};

  testWidgets('P28: số tháng từ totals, phiên bị đảo hiện âm', (tester) async {
    await _pump(tester, P28ConsultationHistory(
        now: () => DateTime.utc(2026, 10, 20),
        api: FakeHistoryApi([historyJson('p1', 'SETTLED'), historyJson('p4', 'REVERSED')], totalsJson: totals)));
    expect(find.text('120.000 đ'), findsOneWidget);
    expect(find.text('36.000 đ'), findsOneWidget);
    expect(find.text('84.000 đ'), findsOneWidget);
    expect(find.text('Đã đảo theo khiếu nại'), findsOneWidget);
    expect(find.text('−60.000 đ'), findsOneWidget);
  });

  testWidgets('P28 keeps the selected month on a narrow screen with large text', (tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 740);
    addTearDown(tester.view.reset);
    final api = _DelayedOctoberHistory();
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.5)),
        child: child!,
      ),
      home: P28ConsultationHistory(api: api, now: () => DateTime.utc(2026, 10, 20)),
    ));

    await tester.tap(find.byTooltip('Tháng trước'));
    await tester.pumpAndSettle();
    expect(find.text('Tháng 09/2026'), findsOneWidget);

    api.october.complete(HistoryPage.fromJson({'items': [historyJson('october', 'SETTLED')]}));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const ValueKey('earning-september')), 160);
    expect(find.byKey(const ValueKey('earning-october')), findsNothing);

    final refundFilter = find.widgetWithText(ChoiceChip, 'Hoàn tiền');
    await tester.ensureVisible(refundFilter);
    await tester.pumpAndSettle();
    await tester.tap(refundFilter);
    await tester.pumpAndSettle();
    expect(api.calls.last, 'PHARMACIST:REFUNDED:');
    expect(tester.takeException(), isNull);
  });

  testWidgets('P52: phí 60.000 → phí nền tảng 18.000, thực nhận 42.000 (từ hoá đơn)', (tester) async {
    final j = {
      ...historyJson('p1', 'SETTLED'),
      'role': 'PHARMACIST',
      'breakdown': {'baseFeeVnd': 30000, 'multiplier': 2.0, 'feeVnd': 60000, 'finalPaidVnd': 60000,
        'paid': {'at': '2026-10-14T03:00:00Z', 'gateway': 'VNPAY'},
        'commissionRate': 0.3, 'commissionVnd': 18000, 'netVnd': 42000},
      'invoice': null, 'canRate': false,
    };
    await _pump(tester, P52ConsultationEarning(paymentId: 'p1', api: FakeHistoryApi(const [], detail: j)));
    expect(find.text('60.000 đ'), findsOneWidget);
    expect(find.text('−18.000 đ'), findsOneWidget);
    expect(find.text('42.000 đ'), findsOneWidget);
  });

  testWidgets('P29 có đường vào P28', (tester) async {
    await _pump(tester, P29Earnings(
        now: () => DateTime.utc(2026, 10, 3, 3),
        load: () async => (earnings: <Earning>[], payouts: <Payout>[], rate: 0.3, bankLast4: '6789')));
    expect(find.text('Lịch sử từng phiên'), findsOneWidget);
  });
}
