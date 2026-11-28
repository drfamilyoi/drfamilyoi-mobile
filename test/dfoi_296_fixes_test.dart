import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_models.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_checkout_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_runtime.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype_v2/design.dart' show FloatingTabBar;
import 'package:drfamilyoi_mobile_pharmacist/screens/consultation/consultation_views.dart';
import 'consultation_test.dart' as f;
import 'dfoi_297_test.dart' as hub;
import 'hub_fakes.dart';

class NavigationRepo extends hub.HubRepository {
  @override
  Future<ConsultationDetail> create(
    String id,
    String topic,
    String? note,
  ) async {
    final result = await super.create(id, topic, note);
    own = [result.session];
    return result;
  }
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  for (final observerAvailable in [true, false]) {
    testWidgets(
      'accepted chat return reconciles hub (observer: $observerAvailable)',
      (tester) async {
        final repo = NavigationRepo();
        final nav = GlobalKey<NavigatorState>();
        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: nav,
            navigatorObservers: observerAvailable
                ? [consultationRouteObserver]
                : [],
            home: S31ConsultationDirectory(
              repository: repo,
              eligibility: HubEligibility(),
              bookings: HubBookings(),
              checkout: paidCheckout(f.session),
              quotes: (id) async => ConsultationQuote(
                id ?? f.pharmacist,
                'DS Hoàng Mai',
                const ConsultationFee(feeVnd: 45000, priceVersion: 1),
              ),
            ),
            onGenerateRoute: (settings) => MaterialPageRoute<void>(
              settings: settings,
              builder: (_) => const Scaffold(body: Text('accepted chat')),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await hub.openSheet(tester);
        await tester.enterText(
          find.byKey(const ValueKey('consultation-topic')),
          'Topic',
        );
        await hub.tap(tester, find.text('Tiếp tục thanh toán · 45.000₫'));
        await payThrough(tester);
        expect(find.byType(ConsultationRequestView), findsOneWidget);
        repo.value = f.detail(ConsultationStatus.active);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        expect(find.text('accepted chat'), findsOneWidget);
        // The prior list response can still contain the pending snapshot. A route
        // return must read authority without relying on another poll/tab change.
        repo.own = [repo.value.session];
        nav.currentState!.pop();
        await tester.pumpAndSettle();
        nav.currentState!.pop();
        await tester.pumpAndSettle();
        final card = find.byKey(const ValueKey('session-${f.session}'));
        await tester.scrollUntilVisible(
          card.hitTestable(),
          -160,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Đang tư vấn'), findsOneWidget);
        expect(find.text('Đang chờ dược sĩ'), findsNothing);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets('valid chip or typed input clears obsolete field errors', (
    tester,
  ) async {
    final repo = hub.HubRepository();
    await hub.start(tester, repo);
    await hub.openSheet(tester);
    // Chưa có chủ đề: nút mờ, không có lỗi nào.
    expect(tester
            .widget<PrimaryButton>(
              find.ancestor(of: find.text('Tiếp tục thanh toán · 45.000₫'), matching: find.byType(PrimaryButton)),
            )
            .onTap, isNull);
    await hub.tap(tester, find.text('Tiếp tục thanh toán · 45.000₫'));
    expect(find.text('Nhập chủ đề từ 1–200 ký tự.'), findsNothing);
    await hub.tap(tester, find.text('Tương tác thuốc'));
    expect(tester
            .widget<PrimaryButton>(
              find.ancestor(of: find.text('Tiếp tục thanh toán · 45.000₫'), matching: find.byType(PrimaryButton)),
            )
            .onTap, isNotNull);
    await tester.enterText(
      find.byKey(const ValueKey('consultation-topic')),
      'x' * 201,
    );
    await tester.enterText(
      find.byKey(const ValueKey('consultation-note')),
      'x' * 2001,
    );
    await hub.tap(tester, find.text('Tiếp tục thanh toán · 45.000₫'));
    expect(repo.creates, 0);
    expect(find.text('Nhập chủ đề từ 1–200 ký tự.'), findsOneWidget);
    expect(find.text('Ghi chú tối đa 2000 ký tự.'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('consultation-topic')),
      'Valid topic',
    );
    await tester.pumpAndSettle();
    expect(find.text('Nhập chủ đề từ 1–200 ký tự.'), findsNothing);
    expect(find.text('Ghi chú tối đa 2000 ký tự.'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('consultation-note')),
      'Valid note',
    );
    await tester.pumpAndSettle();
    expect(find.text('Ghi chú tối đa 2000 ký tự.'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  for (final scale in [1.0, 1.3]) {
    testWidgets('bottom tabs respect gesture inset at text scale $scale', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var tapped = -1;
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: const Size(360, 640),
              padding: const EdgeInsets.only(bottom: 24),
              viewPadding: const EdgeInsets.only(bottom: 24),
              textScaler: TextScaler.linear(scale),
            ),
            child: Scaffold(
              body: Column(
                children: [
                  const Expanded(child: SizedBox()),
                  FloatingTabBar(active: 3, onTap: (i) => tapped = i),
                ],
              ),
            ),
          ),
        ),
      );
      for (final label in ['Hôm nay', 'Thuốc', 'Gia đình', 'Dược sĩ', 'Tôi']) {
        final finder = find.bySemanticsLabel(label);
        expect(tester.getBottomRight(finder).dy, lessThanOrEqualTo(616));
        expect(tester.getTopLeft(finder).dx, greaterThanOrEqualTo(0));
        expect(tester.getBottomRight(finder).dx, lessThanOrEqualTo(360));
      }
      await tester.tap(find.bySemanticsLabel('Gia đình'));
      expect(tapped, 2);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'standalone booking-style screen keeps submit above gesture inset',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(padding: EdgeInsets.only(bottom: 24)),
            child: Screen(
              bottomSafeArea: true,
              masthead: const SizedBox(height: 60),
              body: Column(
                children: [
                  const SizedBox(height: 1200),
                  PrimaryButton('Gửi yêu cầu đặt lịch', onTap: () {}),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.scrollUntilVisible(find.text('Gửi yêu cầu đặt lịch'), 200);
      await tester.pumpAndSettle();
      final button = find.widgetWithText(PrimaryButton, 'Gửi yêu cầu đặt lịch');
      expect(
        tester.getBottomRight(button).dy,
        lessThanOrEqualTo(
          tester.view.physicalSize.height / tester.view.devicePixelRatio - 24,
        ),
      );
      expect(tester.takeException(), isNull);
    },
  );
}
