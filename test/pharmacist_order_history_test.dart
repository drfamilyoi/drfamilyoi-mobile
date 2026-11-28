import 'package:drfamilyoi_mobile_pharmacist/pharmacist/app.dart' as pharmacist;
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/order_history_repo.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/history.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/order_history.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

class _Repository implements PharmacyOrderHistoryRepository {
  _Repository(this.pages);

  final List<PharmacyOrderHistoryPage> pages;
  final calls = <(DateTime?, PharmacyOrderHistoryCursor?)>[];

  @override
  Future<PharmacyOrderHistoryPage> page({
    DateTime? month,
    PharmacyOrderHistoryCursor? before,
  }) async {
    calls.add((month, before));
    return pages[before == null ? 0 : 1];
  }

  @override
  Future<PharmacyOrderHistoryEntry?> detail(String orderId) async => [
    for (final page in pages) ...page.items,
  ].firstWhere((entry) => entry.id == orderId);
}

PharmacyOrderHistoryEntry _delivered(String id, int amount) =>
    PharmacyOrderHistoryEntry.fromJson({
      'id': id,
      'code': 'DH$id',
      'customerName': 'Hà',
      'occurredAt': '2026-11-25T03:00:00Z',
      'status': 'DELIVERED',
      'totalVnd': amount,
      'commissionRate': 0.05,
      'commissionVnd': amount ~/ 20,
      'paidOutVnd': amount - amount ~/ 20,
      'payoutStatus': 'PAID',
    });

void main() {
  setUp(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('P28 shows the individual order payouts for the current month', (
    tester,
  ) async {
    final repo = _Repository([
      PharmacyOrderHistoryPage([
        _delivered('000001', 120000),
        _delivered('000002', 240000),
      ]),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: P28ConsultationHistory(
          orderRepository: repo,
          now: () => DateTime.utc(2026, 10, 31, 18),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Đơn thuốc'));
    await tester.pumpAndSettle();

    expect(repo.calls.single, (DateTime(2026, 11), null));
    expect(find.text('Hà · 25/11/2026'), findsAtLeastNWidgets(1));
    final first = find.byKey(const ValueKey('order-history-000001'));
    final second = find.byKey(const ValueKey('order-history-000002'));
    expect(
      find.descendant(of: first, matching: find.text('Tổng đơn')),
      findsOneWidget,
    );
    for (final value in [
      '120.000 đ',
      'Hoa hồng (5%)',
      '6.000 đ',
      '114.000 đ',
    ]) {
      expect(
        find.descendant(of: first, matching: find.text(value)),
        findsOneWidget,
      );
    }
    await tester.scrollUntilVisible(second, 200);
    for (final value in [
      '240.000 đ',
      'Hoa hồng (5%)',
      '12.000 đ',
      '228.000 đ',
    ]) {
      expect(
        find.descendant(of: second, matching: find.text(value)),
        findsOneWidget,
      );
    }
    await tester.scrollUntilVisible(
      find.widgetWithText(ChoiceChip, 'Tất cả'),
      -200,
    );
    await tester.tap(find.widgetWithText(ChoiceChip, 'Tất cả'));
    await tester.pumpAndSettle();
    expect(repo.calls.last, (null, null));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'P52 can page to a refused order and shows transferred and its reason',
    (tester) async {
      const cursor = (id: '000001', occurredAt: '2026-11-25T03:00:00Z');
      final refused = PharmacyOrderHistoryEntry.fromJson({
        'id': '000002',
        'code': 'DH000002',
        'customerName': 'An',
        'occurredAt': '2026-10-25T01:00:00Z',
        'status': 'TRANSFERRED',
        'outcome': 'REFUSED',
        'reason': 'Hết thuốc trong đơn',
      });
      final repo = _Repository([
        PharmacyOrderHistoryPage([_delivered('000001', 120000)], next: cursor),
        PharmacyOrderHistoryPage([refused]),
      ]);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(350, 700);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.5)),
            child: child!,
          ),
          home: PharmacyOrderHistoryScreen(repository: repo),
          onGenerateRoute: (settings) => MaterialPageRoute(
            settings: settings,
            builder: (_) {
              expect(settings.name, 'p52');
              final order = settings.arguments! as PharmacyOrderHistoryArgs;
              return PharmacyOrderEarning(orderId: order.id, repository: repo);
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Tải thêm'), 150);
      await tester.tap(find.text('Tải thêm'));
      await tester.pumpAndSettle();
      expect(repo.calls, [(null, null), (null, cursor)]);

      await tester.scrollUntilVisible(find.text('Đã chuyển'), 180);
      expect(find.text('Dược sĩ đã từ chối đơn'), findsOneWidget);
      expect(find.text('Hết thuốc trong đơn'), findsOneWidget);
      await tester.ensureVisible(find.text('DH000002'));
      await tester.tap(find.text('DH000002'));
      await tester.pumpAndSettle();
      expect(find.text('Chi tiết đơn thuốc'), findsOneWidget);
      expect(find.text('Hết thuốc trong đơn'), findsOneWidget);
      expect(find.text('0 đ'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('P52 opens order history when there is no consultation ID', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        initialRoute: 'p52',
        routes: {
          '/': (_) => const Scaffold(),
          'p52': pharmacist.kRoutes['p52']!,
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Lịch sử đơn thuốc'), findsOneWidget);
  });
}
