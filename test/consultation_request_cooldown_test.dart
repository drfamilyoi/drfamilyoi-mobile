import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_request_cooldown.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_controller.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'consultation_test.dart' as f;
import 'dfoi_297_test.dart' as hub;

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  testWidgets(
    'confirmed rejection reuses cooldown and shows rejection warning',
    (tester) async {
      const account = '66666666-6666-4666-8666-666666666666';
      final repo = hub.HubRepository()
        ..accountId = account
        ..value = f.detail(ConsultationStatus.rejected, owner: account);
      final controller = ConsultationController(repo, sessionId: f.session);
      await controller.refresh();
      expect(consultationRequestCooldown.remaining(account, f.pharmacist), 30);
      controller.dispose();
      await hub.start(tester, repo);
      expect(
        find.textContaining('Dược sĩ vừa từ chối yêu cầu của bạn.'),
        findsOneWidget,
      );
      final action = find.byKey(const ValueKey('message-${f.pharmacist}'));
      expect(tester.widget<FilledButton>(action).onPressed, isNull);
      expect(find.descendant(of: action, matching: find.textContaining('Chờ ')), findsOneWidget);
      expect(find.byKey(const ValueKey('consultation-topic')), findsNothing);
      expect(repo.creates, 0);
      await hub.stop(tester);
    },
  );

  test(
    'rejection expires once, does not restart on reread, and isolates pharmacist/account',
    () {
      var elapsed = Duration.zero;
      final cooldown = ConsultationRequestCooldown(() => elapsed);
      cooldown.rejected('patient', 'pharmacist', 'request-1');
      expect(cooldown.remaining('patient', 'pharmacist'), 30);
      expect(cooldown.remaining('patient', 'other'), 0);
      expect(cooldown.remaining('other', 'pharmacist'), 0);
      elapsed = const Duration(seconds: 20);
      cooldown.rejected('patient', 'pharmacist', 'request-1');
      expect(cooldown.remaining('patient', 'pharmacist'), 10);
      elapsed = const Duration(seconds: 30);
      cooldown.rejected('patient', 'pharmacist', 'request-1');
      expect(cooldown.remaining('patient', 'pharmacist'), 0);
      cooldown.rejected('patient', 'pharmacist', 'request-2');
      expect(cooldown.remaining('patient', 'pharmacist'), 30);
      cooldown.cancelled('patient', 'pharmacist');
      expect(cooldown.notice('patient', 'pharmacist'), contains('vừa hủy'));
    },
  );
  testWidgets('confirmed cancellation shows cooldown and blocks a new sheet', (
    tester,
  ) async {
    final repo = hub.HubRepository();
    final controller = ConsultationController(repo, sessionId: f.session);
    await controller.refresh();
    await controller.cancel();
    expect(repo.cancels, 1);
    controller.dispose();
    await hub.start(tester, repo);
    expect(
      find.textContaining('Bạn có thể gửi lại trong chốc lát.'),
      findsOneWidget,
    );
    final action = find.byKey(const ValueKey('message-${f.pharmacist}'));
    expect(tester.widget<FilledButton>(action).onPressed, isNull);
    expect(find.descendant(of: action, matching: find.textContaining('Chờ ')), findsOneWidget);
    expect(find.byKey(const ValueKey('consultation-topic')), findsNothing);
    expect(repo.creates, 0);
    await hub.stop(tester);
  });
  test('cancel cooldown expires at 30 seconds and rounds countdown upward', () {
    var elapsed = Duration.zero;
    final cooldown = ConsultationRequestCooldown(() => elapsed);
    cooldown.cancelled('patient', 'pharmacist');
    expect(cooldown.remaining('patient', 'pharmacist'), 30);
    elapsed = const Duration(milliseconds: 29999);
    expect(cooldown.remaining('patient', 'pharmacist'), 1);
    elapsed = const Duration(seconds: 30);
    expect(cooldown.remaining('patient', 'pharmacist'), 0);
    elapsed = const Duration(seconds: 60);
    expect(cooldown.remaining('patient', 'pharmacist'), 0);
  });

  test('cancel cooldown is isolated by account and pharmacist', () {
    final cooldown = ConsultationRequestCooldown(() => Duration.zero);
    cooldown.cancelled('patient', 'pharmacist');
    expect(cooldown.remaining('patient', 'other-pharmacist'), 0);
    expect(cooldown.remaining('other-patient', 'pharmacist'), 0);
    expect(cooldown.remaining(null, 'pharmacist'), 0);
    expect(cooldown.remaining('patient', 'pharmacist'), 30);
  });
}
