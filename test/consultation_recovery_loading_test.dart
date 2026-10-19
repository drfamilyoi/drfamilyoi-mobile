import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_controller.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_eligibility.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_models.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/consultation/consultation_recovery.dart';
import 'consultation_test.dart' as f;
import 'dfoi_297_test.dart' as h;
import 'hub_fakes.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  testWidgets(
    'recovery reload is in title row and refresh works from blank body and header',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repo = h.HubRepository();
      final controller = ConsultationController(repo);
      final owner = ConsultationRecoveryOwner(controller, ownsController: true);
      await tester.pumpWidget(
        MaterialApp(
          home: ConsultationRecoverySelection(
            owner: owner,
            source: f.detail(ConsultationStatus.expired).session,
            eligibility: HubEligibility(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Tải lại danh sách'), findsOneWidget);
      final titleRow = find.ancestor(
        of: find.text('Chọn dược sĩ khác'),
        matching: find.byType(Row),
      );
      expect(
        find.descendant(of: titleRow, matching: find.text('Tải lại danh sách')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      for (final target in [
        find.byType(SingleChildScrollView),
        find.text('Chọn dược sĩ khác'),
      ]) {
        final before = repo.sessionReads;
        repo.holdDirectory = Completer<void>();
        await tester.drag(target, const Offset(0, 400));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();
        expect(
          find.byKey(const ValueKey('recovery-list-loading')),
          findsOneWidget,
        );
        expect(repo.sessionReads, greaterThan(before));
        repo.holdDirectory!.complete();
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('recovery-list-loading')),
          findsNothing,
        );
      }
      expect(repo.creates, 0);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'cached recovery shows skeleton through eligibility and directory, then fades in',
    (tester) async {
      final repo = h.HubRepository();
      final controller = ConsultationController(repo);
      await controller.refresh();
      expect(controller.loading, isFalse);
      repo.holdDirectory = Completer<void>();
      final eligibility = HubEligibility()
        ..held = Completer<ConsultationCoverage>();
      final owner = ConsultationRecoveryOwner(controller, ownsController: true);
      await tester.pumpWidget(
        MaterialApp(
          home: ConsultationRecoverySelection(
            owner: owner,
            source: f.detail(ConsultationStatus.expired).session,
            eligibility: eligibility,
          ),
        ),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey('recovery-list-loading')),
        findsOneWidget,
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Thử lại quyền tư vấn'), findsNothing);
      eligibility.held!.complete(eligibility.value);
      await tester.pump();
      expect(
        find.byKey(const ValueKey('recovery-list-loading')),
        findsOneWidget,
      );
      repo.holdDirectory!.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.byKey(const ValueKey('recovery-list-content')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('recovery-list-loading')),
        findsOneWidget,
        reason: 'skeleton fades out rather than disappearing abruptly',
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('recovery-list-loading')), findsNothing);
      expect(find.text('Off Duty'), findsOneWidget);
      expect(repo.creates, 0);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'recovery loading ends on failure and retry uses skeleton again',
    (tester) async {
      final repo = h.HubRepository()
        ..directoryFailure = const ConsultationFailure(0, 0);
      final controller = ConsultationController(repo);
      final owner = ConsultationRecoveryOwner(controller, ownsController: true);
      await tester.pumpWidget(
        MaterialApp(
          home: ConsultationRecoverySelection(
            owner: owner,
            source: f.detail(ConsultationStatus.expired).session,
            eligibility: HubEligibility(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('recovery-list-loading')), findsNothing);
      expect(find.text('Chưa tải được danh sách dược sĩ.'), findsOneWidget);
      repo.directoryFailure = null;
      repo.holdDirectory = Completer<void>();
      await tester.tap(find.text('Tải lại danh sách'));
      await tester.pump();
      expect(
        find.byKey(const ValueKey('recovery-list-loading')),
        findsOneWidget,
      );
      repo.holdDirectory!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Chưa tải được danh sách dược sĩ.'), findsNothing);
      expect(find.text('Off Duty'), findsOneWidget);
      expect(repo.creates, 0);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
