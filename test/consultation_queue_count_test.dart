import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/consult_requests.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_models.dart';
import 'consultation_queue_test.dart' as f;
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_routing.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/duty.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/earnings_repo.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/pharmacist_repo.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/tab_shell.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  testWidgets(
    'duty count updates on push, polls in five seconds and pauses when covered',
    (tester) async {
      final repo = f.FakeQueue()..records = [];
      final pushes = StreamController<ConsultationPush>.broadcast(sync: true);
      final active = ValueNotifier(true);
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: ValueListenableBuilder<bool>(
              valueListenable: active,
              builder: (_, visible, page) =>
                  PharmacistTabActivity(active: visible, child: page!),
              child: child!,
            ),
          ),
          home: P11DutyConsole(
            pendingRepository: repo,
            pendingPushes: pushes.stream,
            load: () async => const PharmProfile(
              fullName: 'Test',
              licenceNumber: 'TEST',
              onDuty: true,
            ),
            loadNumbers: () async => const DutyNumbers(30000, [], null),
            loadCompleted: () async => [],
            loadRequestedBookings: () async => 0,
            loadPeriods: () async => [],
          ),
        ),
      );
      await tester.pumpAndSettle();
      final button = find.textContaining('XEM YÊU CẦU TƯ VẤN NHẮN TIN');
      expect(button, findsNothing);
      void push(String type) => pushes.add(
        ConsultationPush(type, f.id, f.other, ConsultationRole.pharmacist),
      );
      repo.records = [f.request(f.id)];
      push('CONSULTATION_REQUEST');
      await tester.pumpAndSettle();
      expect(
        find.text('XEM YÊU CẦU TƯ VẤN NHẮN TIN · 1 ĐANG CHỜ...'),
        findsOneWidget,
      );
      repo.records = [];
      push('CONSULTATION_STATE');
      await tester.pumpAndSettle();
      expect(button, findsNothing);
      repo.pages = true;
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(
        find.text('XEM YÊU CẦU TƯ VẤN NHẮN TIN · 2 ĐANG CHỜ...'),
        findsOneWidget,
      );
      navigator.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => const Scaffold()),
      );
      await tester.pumpAndSettle();
      final reads = repo.reads;
      repo.pages = false;
      push('CONSULTATION_REQUEST');
      await tester.pump(const Duration(seconds: 10));
      expect(repo.reads, reads);
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      expect(button, findsNothing);
      active.value = false;
      await tester.pump();
      final hiddenReads = repo.reads;
      repo.records = [f.request(f.id)];
      push('CONSULTATION_REQUEST');
      await tester.pump(const Duration(seconds: 6));
      expect(repo.reads, hiddenReads);
      active.value = true;
      await tester.pumpAndSettle();
      expect(
        find.text('XEM YÊU CẦU TƯ VẤN NHẮN TIN · 1 ĐANG CHỜ...'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
      active.dispose();
      expect(pushes.hasListener, isFalse);
      await pushes.close();
    },
  );

  testWidgets(
    'queue count includes all pages, refreshes and pauses when covered',
    (tester) async {
      final repo = f.FakeQueue()..pages = true;
      final observer = RouteObserver<ModalRoute<dynamic>>();
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          navigatorObservers: [observer],
          home: P17CallQueue(repository: repo, observer: observer),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Yêu cầu tư vấn nhắn tin (2)'), findsOneWidget);
      navigator.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => const Scaffold()),
      );
      await tester.pumpAndSettle();
      final reads = repo.reads;
      repo.pages = false;
      repo.records = [];
      await tester.pump(const Duration(seconds: 10));
      expect(repo.reads, reads);
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      expect(find.text('Yêu cầu tư vấn nhắn tin (0)'), findsOneWidget);
      repo.records = [f.request(f.id)];
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('Yêu cầu tư vấn nhắn tin (1)'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('failed count read does not claim zero pending requests', (
    tester,
  ) async {
    final repo = f.FakeQueue()..failure = const ConsultationFailure(503, 0);
    await tester.pumpWidget(MaterialApp(home: P17CallQueue(repository: repo)));
    await tester.pumpAndSettle();
    expect(find.text('Yêu cầu tư vấn nhắn tin (—)'), findsOneWidget);
    expect(find.text('Yêu cầu tư vấn nhắn tin (0)'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
