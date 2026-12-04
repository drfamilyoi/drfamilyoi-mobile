// fix #2 · Màn chờ dùng lượt chờ không giới hạn: back không huỷ (hub hỏi tiếp ở nền), chỉ "Huỷ yêu cầu" mới huỷ,
// sau 1 phút có mũi tên chỉ vào "đặt ngay" (huỷ rồi mở đặt lịch), mở lại yêu cầu đang chờ không gửi yêu cầu mới.
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/call_quota.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/plan_call_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/plan_call_cooldown.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/consultation/plan_call_waiting_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'consultation_test.dart' as f show pharmacist;
import 'dfoi_297_test.dart' as hub;
import 'dfoi_376_plan_quick_match_test.dart' as q;

/// Mở màn chờ từ một nút; kết quả pop và id gửi về nền hiện thành chữ.
Future<List<String>> open(WidgetTester t, q.FakePlanCalls api, {String? resume}) async {
  final background = <String>[];
  await t.pumpWidget(MaterialApp(
    home: Builder(
      builder: (c) => Scaffold(
        body: TextButton(
          onPressed: () async {
            final r = await Navigator.of(c).push<String>(MaterialPageRoute(
              builder: (_) => PlanCallWaitingView(
                api: api,
                resumeRequestId: resume,
                onBackground: background.add,
                account: 'u1',
                cooldown: PlanCallCooldown(() => Duration.zero),
              ),
            ));
            if (c.mounted) {
              ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text('result $r')));
            }
          },
          child: const Text('go'),
        ),
      ),
    ),
  ));
  await t.tap(find.text('go'));
  await t.pump();
  await t.pump();
  return background;
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  setUp(() => TestWidgetsFlutterBinding.instance.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true));
  tearDown(() => TestWidgetsFlutterBinding.instance.platformDispatcher.clearAccessibilityFeaturesTestValue());

  testWidgets('back keeps the request waiting: no cancel, id handed to the hub', (t) async {
    final api = q.FakePlanCalls();
    final background = await open(t, api);
    await t.binding.handlePopRoute(); // nút back của Android
    await t.pumpAndSettle();
    expect(api.calls, isNot(contains('cancel')));
    expect(background, ['r1']);
    expect(find.text('result null'), findsOneWidget);
  });

  testWidgets('no 3-minute limit: still waiting after 5 minutes, counting up', (t) async {
    final api = q.FakePlanCalls();
    await open(t, api);
    expect(find.text('00:00'), findsOneWidget);
    await t.pump(const Duration(minutes: 5));
    await t.pump();
    expect(find.text('05:00'), findsOneWidget);
    expect(find.text('Đang tìm dược sĩ rảnh'), findsOneWidget);
    expect(api.calls, isNot(contains('cancel')));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('after 1 minute an arrow points at "đặt ngay"; tapping it cancels and asks to book', (t) async {
    final api = q.FakePlanCalls();
    await open(t, api);
    expect(find.byKey(const ValueKey('plan-wait-book')), findsOneWidget);
    expect(find.text('Bạn đã chờ quá lâu? Hãy bấm vào đây để đặt ngay'), findsOneWidget);
    expect(find.byKey(const ValueKey('plan-wait-hint')), findsNothing);
    await t.pump(const Duration(seconds: 59));
    expect(find.byKey(const ValueKey('plan-wait-hint')), findsNothing);
    await t.pump(const Duration(seconds: 1));
    expect(find.byKey(const ValueKey('plan-wait-hint')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('plan-wait-book')));
    await t.pumpAndSettle();
    expect(api.calls, contains('cancel'));
    expect(find.text('result $planWaitBookInstead'), findsOneWidget);
  });

  testWidgets('reopening a background request polls it instead of sending a new one', (t) async {
    final api = q.FakePlanCalls()..details.add(q.req(PlanCallStatus.accepted, session: 's5'));
    await open(t, api, resume: 'r1');
    expect(api.calls, isNot(contains('create')));
    expect(api.calls, contains('detail'));
    await t.pumpAndSettle();
    expect(find.text('result s5'), findsOneWidget);
  });

  testWidgets('hub: after back the quick-match button reopens the waiting request', (t) async {
    final api = q.FakePlanCalls();
    await q.openHub(t, q.quota(CallSource.groupQuota, group: 3), api);
    await t.ensureVisible(find.byKey(const ValueKey('hub-quick-match')));
    await t.tap(find.byKey(const ValueKey('hub-quick-match')));
    await t.pumpAndSettle();
    await q.fillSheet(t);
    await t.pump();
    await t.pump();
    expect(find.text('Đang tìm dược sĩ rảnh'), findsOneWidget);
    await t.binding.handlePopRoute(); // nút back của Android
    await t.pumpAndSettle();
    expect(api.calls, isNot(contains('cancel')));
    expect(find.text('Đang chờ dược sĩ nhận · Xem'), findsOneWidget);
    // Hub hỏi ở nền mỗi 5 giây (giữ yêu cầu sống).
    final before = api.calls.where((c) => c == 'detail').length;
    await t.pump(const Duration(seconds: 5));
    await t.pump();
    expect(api.calls.where((c) => c == 'detail').length, greaterThan(before));
    // Bấm lại: mở đúng yêu cầu đang chờ, không hỏi chủ đề, không gửi yêu cầu mới.
    await t.ensureVisible(find.byKey(const ValueKey('hub-quick-match')));
    await t.tap(find.byKey(const ValueKey('hub-quick-match')));
    await t.pumpAndSettle();
    expect(find.text('Đang tìm dược sĩ rảnh'), findsOneWidget);
    expect(api.calls.where((c) => c == 'create').length, 1);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('hub: "Tư vấn ngay" during a background quick search asks to cancel it first; yes starts the cooldown', (t) async {
    final clock = q.ManualClock();
    final cooldown = PlanCallCooldown(clock.call);
    final api = q.FakePlanCalls();
    await q.openHub(t, q.quota(CallSource.groupQuota, group: 3), api, cooldown: cooldown,
        quickMatchPharmacistId: '22222222-2222-4222-8222-222222222222');
    // Tìm nhanh rồi bấm back: yêu cầu chờ ở nền.
    await t.ensureVisible(find.byKey(const ValueKey('hub-quick-match')));
    await t.tap(find.byKey(const ValueKey('hub-quick-match')));
    await q.fillSheet(t);
    await t.pump();
    await t.pump();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('Đang chờ dược sĩ nhận · Xem'), findsOneWidget);

    // "Tiếp tục chờ": không huỷ, không mở bảng yêu cầu.
    final message = find.byKey(ValueKey('message-${f.pharmacist}'));
    await t.ensureVisible(message);
    await t.tap(message);
    await t.pumpAndSettle();
    expect(find.text('Huỷ yêu cầu đang chờ?'), findsOneWidget);
    await t.tap(find.text('Tiếp tục chờ'));
    await t.pumpAndSettle();
    expect(api.calls, isNot(contains('cancel')));
    expect(find.text('Đang chờ dược sĩ nhận · Xem'), findsOneWidget);

    // Huỷ yêu cầu, bắt đầu thời gian chờ và khoá nút dược sĩ.
    await t.ensureVisible(message);
    await t.tap(message);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('plan-cancel-background-yes')));
    await t.pumpAndSettle();
    expect(api.calls, contains('cancel'));
    expect(cooldown.remaining(hub.HubRepository().accountId), 30);
    expect(find.byKey(const ValueKey('plan-request-sheet')), findsNothing);
    expect(find.text('Gọi lại sau 30s'), findsOneWidget);
    expect(find.text('Chờ 30s'), findsWidgets);
    clock.t = const Duration(minutes: 1);
    await t.pump(const Duration(seconds: 1));
    expect(
      find.descendant(of: find.byKey(const ValueKey('hub-quick-match')), matching: find.text('Tư vấn ngay')),
      findsOneWidget,
    );
    await t.pumpWidget(const SizedBox());
  });

  for (final (voice, headline, title) in [
    (true, 'Đang gọi DS. Hoàng Mai', 'Gọi dược sĩ'),
    (false, 'Đang chờ DS. Hoàng Mai nhận tin nhắn', 'Nhắn dược sĩ'),
  ]) {
    testWidgets('a request to one pharmacist says "$headline", not "tìm dược sĩ rảnh"', (t) async {
      await t.pumpWidget(MaterialApp(
        home: PlanCallWaitingView(
          api: q.FakePlanCalls(),
          pharmacistId: 'p1',
          pharmacistName: 'Hoàng Mai',
          autoVoice: voice,
          account: 'u1',
          cooldown: PlanCallCooldown(() => Duration.zero),
        ),
      ));
      await t.pump();
      await t.pump();
      expect(find.text(headline), findsOneWidget);
      expect(find.text(title), findsOneWidget);
      expect(find.text('Đang tìm dược sĩ rảnh'), findsNothing);
      await t.pumpWidget(const SizedBox());
    });
  }
}
