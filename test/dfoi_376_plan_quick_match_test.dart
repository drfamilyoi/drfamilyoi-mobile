// DFOI-376: ghép nhanh bằng lượt — nút trên hub, màn chờ 3 phút, hộp "Gọi theo gói" của p15, lịch sử "Trừ 1 lượt".
import 'dart:async';
import 'dart:convert';

import 'package:drfamilyoi_mobile_pharmacist/features/consultation/call_quota.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_checkout_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_eligibility.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_repository.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/plan_call_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/plan_call_cooldown.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/payments/consultation_history_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/subscription/subscription_api.dart'
    show vnd;
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/plan_call_inbox.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/consultation/consultation_hub.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/consultation/plan_call_waiting_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'consultation_hub_loading_test.dart' show Plans;
import 'consultation_test.dart' as f show pharmacist;
import 'dfoi_297_test.dart' as hub;
import 'dfoi_375_trial_calls_test.dart' show Trials;
import 'hub_fakes.dart';

PlanCallRequest req(
  PlanCallStatus s, {
  int left = 180,
  String? session,
  String? reason,
}) => PlanCallRequest(
  id: 'r1',
  status: s,
  remainingSeconds: left,
  sessionId: session,
  closeReason: reason,
);

class _NoTrial implements TrialOfferReader {
  @override
  Future<TrialOffer> read() async => throw StateError('quota down');
}

class FakePlanCalls implements PlanCallApi {
  PlanCallRequest created = req(PlanCallStatus.open);
  PlanCallFailure? createError;
  final details = <PlanCallRequest>[];
  PlanCallRequest cancelled = req(PlanCallStatus.cancelled);
  List<PlanCallPendingItem> items = [];
  Completer<List<PlanCallPendingItem>>? pendingRead;
  Completer<void>? rejectWrite;
  Object acceptResult = const PlanCallAcceptance(sessionId: 's1');
  final calls = <String>[];
  String? lastPharmacistId;
  PlanRequestNote? lastNote;
  bool lastFree = false;

  @override
  Future<PlanCallRequest> create({String? pharmacistId, PlanRequestNote? note, bool free = false}) async {
    calls.add('create');
    lastPharmacistId = pharmacistId;
    lastNote = note;
    lastFree = free;
    if (createError != null) throw createError!;
    return created;
  }

  @override
  Future<PlanCallRequest> detail(String id) async {
    calls.add('detail');
    return details.isEmpty ? created : details.removeAt(0);
  }

  @override
  Future<PlanCallRequest> cancel(String id) async {
    calls.add('cancel');
    return cancelled;
  }

  @override
  Future<List<PlanCallPendingItem>> pending() async {
    calls.add('pending');
    if (pendingRead case final read?) return read.future;
    return items;
  }

  @override
  Future<PlanCallAcceptance> accept(String id) async {
    calls.add('accept $id');
    final r = acceptResult;
    if (r is PlanCallFailure) throw r;
    return r as PlanCallAcceptance;
  }

  @override
  Future<void> reject(String id) async {
    calls.add('reject $id');
    await rejectWrite?.future;
  }
}

/// Mở màn chờ từ một nút; kết quả pop hiện thành chữ để kiểm.
Future<void> openWaiting(WidgetTester t, FakePlanCalls api) async {
  await t.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (c) => Scaffold(
          body: Column(
            children: [
              TextButton(
                onPressed: () async {
                  final r = await Navigator.of(c).push<String>(
                    MaterialPageRoute(
                      builder: (_) => PlanCallWaitingView(api: api),
                    ),
                  );
                  if (c.mounted) {
                    ScaffoldMessenger.of(
                      c,
                    ).showSnackBar(SnackBar(content: Text('result $r')));
                  }
                },
                child: const Text('go'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  await t.tap(find.text('go'));
  await t.pump();
  await t.pump();
}

TrialOffer quota(
  CallSource s, {
  int group = 0,
  int trial = 0,
  bool allowed = true,
}) => TrialOffer(
  phoneVerified: true,
  quota: CallQuota(
    source: s,
    groupRemaining: group,
    trialRemaining: trial,
    memberAllowed: allowed,
  ),
);

Future<void> openHub(
  WidgetTester t,
  TrialOffer offer,
  FakePlanCalls api, {
  TrialOfferReader? reader,
  PlanCallCooldown? cooldown,
  bool visible = true,
  String quickMatchPharmacistId = f.pharmacist,
  int Function()? quoteFee,
}) async {
  // The v2 pharmacist card is taller; give the hub room so the action row is on screen.
  t.view.physicalSize = const Size(800, 1600);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(
      home: S31ConsultationDirectory(
        visible: visible,
        repository: hub.HubRepository(),
        subscriptions: Plans('FAMILY'),
        bookings: HubBookings(),
        eligibility: HubEligibility()
          ..value = const ConsultationCoverage.uncovered(),
        trialOffers: reader ?? Trials(offer),
        planCalls: api,
        checkout: ConsultationCheckoutApi(
          baseUrl: Uri.parse('https://test.invalid'),
          identity: () => const ConsultationIdentity('u1', 'test'),
          client: MockClient((request) async => http.Response(jsonEncode({
            'code': 0,
            'data': {
              'pharmacistId': request.url.queryParameters['pharmacistId'] ?? quickMatchPharmacistId,
              'pharmacistName': 'DS Hoàng Mai',
              'feeVnd': quoteFee?.call() ?? 45000,
              'priceVersion': 1,
            },
          }), 200, headers: {'content-type': 'application/json; charset=utf-8'})),
        ),
        // Mỗi test một đồng hồ riêng: đồng hồ chung chạy thật sẽ khoá nút của test sau.
        planCooldown: cooldown ?? PlanCallCooldown(() => Duration.zero),
      ),
    ),
  );
  await t.pumpAndSettle();
}

/// (110) Điền bảng yêu cầu dùng lượt rồi bấm "Gửi yêu cầu".
Future<void> fillSheet(WidgetTester t, {String topic = 'Liều dùng', String? note}) async {
  await t.pumpAndSettle();
  expect(find.byKey(const ValueKey('plan-request-sheet')), findsOneWidget);
  await t.enterText(find.byKey(const ValueKey('consultation-topic')), topic);
  if (note != null) await t.enterText(find.byKey(const ValueKey('consultation-note')), note);
  await t.pump();
  await t.ensureVisible(find.byKey(const ValueKey('plan-sheet-submit')));
  await t.tap(find.byKey(const ValueKey('plan-sheet-submit')));
  await t.pump();
  await t.pump();
  await t.pump();
}

/// Đồng hồ tay cho chống bấm liên tục.
class ManualClock {
  Duration t = Duration.zero;
  Duration call() => t;
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  // Nhịp tim của màn chờ và mũi tên "đặt ngay" lặp mãi; "giảm chuyển động" cho chúng đứng yên để pumpAndSettle dừng.
  setUp(() => TestWidgetsFlutterBinding.instance.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true));
  tearDown(() => TestWidgetsFlutterBinding.instance.platformDispatcher.clearAccessibilityFeaturesTestValue());

  group('hub', () {
    testWidgets('AC1: còn lượt nhóm → "Còn 3 lượt" và "Gọi dược sĩ ngay"', (
      t,
    ) async {
      await openHub(t, quota(CallSource.groupQuota, group: 3), FakePlanCalls());
      expect(find.text('Còn 3 lượt gọi'), findsOneWidget);
      expect(find.byKey(const ValueKey('hub-quick-match')), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('lượt thử: có nút, số lượt nằm ở dòng lượt thử', (t) async {
      await openHub(t, quota(CallSource.trial, trial: 2), FakePlanCalls());
      expect(find.byKey(const ValueKey('hub-quick-match')), findsOneWidget);
      expect(find.text('Còn 0 lượt gọi'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('AC7: hết lượt → không có nút, chỉ danh sách trả phí', (
      t,
    ) async {
      await openHub(t, quota(CallSource.none), FakePlanCalls());
      expect(find.byKey(const ValueKey('hub-quick-match')), findsOneWidget);
      expect(find.byKey(const ValueKey('hub-loaded')), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('AC7: chủ nhóm tắt quyền → báo rõ, không có nút', (t) async {
      await openHub(
        t,
        quota(CallSource.none, group: 4, allowed: false),
        FakePlanCalls(),
      );
      expect(find.byKey(const ValueKey('hub-quick-match')), findsOneWidget);
      expect(
        find.text('Chủ nhóm đã tắt quyền dùng lượt của bạn'),
        findsOneWidget,
      );
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('with a call left the card is free and calls that pharmacist', (
      t,
    ) async {
      final api = FakePlanCalls();
      await openHub(t, quota(CallSource.groupQuota, group: 2), api);
      expect(find.text('Còn 2 lượt gọi'), findsOneWidget);
      expect(find.textContaining('/ phiên'), findsWidgets);
      await t.ensureVisible(find.byKey(const ValueKey('message-${f.pharmacist}')));
      await t.tap(find.byKey(const ValueKey('message-${f.pharmacist}')));
      await t.pumpAndSettle();
      expect(find.text('Tư vấn với dược sĩ'), findsOneWidget);
      await fillSheet(t, topic: 'Tác dụng phụ', note: 'Buồn nôn sau khi uống');
      expect(api.lastPharmacistId, f.pharmacist);
      expect([api.lastNote?.topic, api.lastNote?.note], ['Tác dụng phụ', 'Buồn nôn sau khi uống']);
      expect(api.calls, contains('create'));
      await t.ensureVisible(find.byKey(const ValueKey('plan-wait-cancel')));
      await t.tap(find.byKey(const ValueKey('plan-wait-cancel')));
      await t.pumpAndSettle();
      await t.pumpWidget(const SizedBox());
    });

    testWidgets(
      'with no calls left the card shows the price and opens the paid sheet',
      (t) async {
        await openHub(t, quota(CallSource.none), FakePlanCalls());
        expect(find.text('${vnd(45000)} / phiên'), findsWidgets);
        expect(
          find.byKey(const ValueKey('message-${f.pharmacist}')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('free-${f.pharmacist}')),
          findsNothing,
        );
        await t.ensureVisible(
          find.byKey(const ValueKey('message-${f.pharmacist}')),
        );
        await t.tap(find.byKey(const ValueKey('message-${f.pharmacist}')));
        await t.pump();
        await t.pump(const Duration(milliseconds: 350));
        expect(
          find.byKey(const ValueKey('request-sheet-drag-handle')),
          findsOneWidget,
        );
        await t.pumpWidget(const SizedBox());
      },
    );

    testWidgets('quota read failing shows the price, not "Miễn phí"', (
      t,
    ) async {
      await openHub(
        t,
        quota(CallSource.none),
        FakePlanCalls(),
        reader: _NoTrial(),
      );
      expect(find.text('${vnd(45000)} / phiên'), findsWidgets);
      expect(
        find.byKey(const ValueKey('message-${f.pharmacist}')),
        findsOneWidget,
      );
      expect(find.textContaining('Miễn phí'), findsNothing);
      expect(find.byKey(const ValueKey('free-${f.pharmacist}')), findsNothing);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('bấm "Gọi dược sĩ ngay" mở màn chờ; huỷ quay về hub', (
      t,
    ) async {
      final api = FakePlanCalls();
      await openHub(t, quota(CallSource.groupQuota, group: 3), api);
      await t.ensureVisible(find.byKey(const ValueKey('hub-quick-match')));
      await t.tap(find.byKey(const ValueKey('hub-quick-match')));
      await fillSheet(t);
      expect(find.text('Đang tìm dược sĩ rảnh'), findsOneWidget);
      expect([api.lastPharmacistId, api.lastNote?.topic], [f.pharmacist, 'Liều dùng']);
      await t.ensureVisible(find.byKey(const ValueKey('plan-wait-cancel')));
      await t.tap(find.byKey(const ValueKey('plan-wait-cancel')));
      await t.pumpAndSettle();
      expect(api.calls, containsAll(['create', 'cancel']));
      expect(find.byKey(const ValueKey('hub-quick-match')), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });
  });

  group('màn chờ', () {
    testWidgets(
      'AC2: gửi → đếm lên từ 00:00; có dược sĩ nhận → đóng màn, trả sessionId',
      (t) async {
        final api = FakePlanCalls()
          ..details.add(req(PlanCallStatus.accepted, session: 's9'));
        await openWaiting(t, api);
        expect(find.text('00:00'), findsOneWidget);
        await t.pump(const Duration(seconds: 1));
        expect(find.text('00:01'), findsOneWidget);
        await t.pump(const Duration(seconds: 3)); // lần hỏi lại → ACCEPTED
        await t.pumpAndSettle();
        expect(find.text('result s9'), findsOneWidget);
      },
    );

    testWidgets(
      '112: máy chủ đóng yêu cầu (app ngừng hỏi) → "Hiện chưa có dược sĩ rảnh", không trừ lượt',
      (t) async {
        final api = FakePlanCalls()
          ..created = req(PlanCallStatus.open, left: 2);
        api.details.addAll([
          req(PlanCallStatus.open, left: 0),
          req(PlanCallStatus.expired, left: 0),
        ]);
        await openWaiting(t, api);
        await t.pump(const Duration(seconds: 3)); // hỏi lần 1 → còn chờ
        await t.pump(const Duration(seconds: 3)); // hỏi lần 2 → đã đóng
        await t.pump();
        expect(find.text('Hiện chưa có dược sĩ rảnh'), findsOneWidget);
        expect(find.textContaining('chưa bị trừ lượt'), findsOneWidget);
        // dừng hỏi lại sau khi đã đóng
        final n = api.calls.length;
        await t.pump(const Duration(seconds: 10));
        expect(api.calls.length, n);
        await t.tap(find.byKey(const ValueKey('plan-wait-back')));
        await t.pumpAndSettle();
        expect(find.text('result null'), findsOneWidget);
      },
    );

    testWidgets('AC8: huỷ khi chờ → gọi cancel, đóng màn không phiên', (
      t,
    ) async {
      final api = FakePlanCalls();
      await openWaiting(t, api);
      await t.ensureVisible(find.byKey(const ValueKey('plan-wait-cancel')));
      await t.tap(find.byKey(const ValueKey('plan-wait-cancel')));
      await t.pumpAndSettle();
      expect(api.calls, contains('cancel'));
      expect(find.text('result null'), findsOneWidget);
    });

    testWidgets('huỷ đúng lúc có người nhận → vào phiên thay vì bỏ', (t) async {
      final api = FakePlanCalls()
        ..cancelled = req(PlanCallStatus.accepted, session: 's7');
      await openWaiting(t, api);
      await t.ensureVisible(find.byKey(const ValueKey('plan-wait-cancel')));
      await t.tap(find.byKey(const ValueKey('plan-wait-cancel')));
      await t.pumpAndSettle();
      expect(find.text('result s7'), findsOneWidget);
    });

    testWidgets('waiting view sends the chosen pharmacist', (tester) async {
      final api = FakePlanCalls();
      await tester.pumpWidget(
        MaterialApp(
          home: PlanCallWaitingView(api: api, pharmacistId: 'ph-1'),
        ),
      );
      await tester.pump();
      expect(api.lastPharmacistId, 'ph-1');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a declined targeted request says so and offers no retry', (
      t,
    ) async {
      final api = FakePlanCalls()
        ..details.add(req(PlanCallStatus.cancelled, reason: 'REJECTED'));
      await t.pumpWidget(
        MaterialApp(
          home: PlanCallWaitingView(api: api, pharmacistId: 'ph-1'),
        ),
      );
      await t.pump();
      await t.pump(const Duration(seconds: 3));
      await t.pump();
      expect(find.text('Dược sĩ đã từ chối'), findsOneWidget);
      expect(find.byKey(const ValueKey('plan-wait-retry')), findsNothing);
      expect(find.text('Thử lại'), findsNothing);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('a targeted request shows the targeted waiting text', (
      t,
    ) async {
      await t.pumpWidget(
        MaterialApp(
          home: PlanCallWaitingView(api: FakePlanCalls(), pharmacistId: 'ph-1'),
        ),
      );
      await t.pump();
      expect(
        find.text(
          'Đã gửi yêu cầu tới dược sĩ bạn chọn. Dược sĩ nhận là bắt đầu tư vấn.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Mọi dược sĩ đang trực'), findsNothing);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('pharmacist not on duty at create: no retry', (t) async {
      final api = FakePlanCalls()
        ..createError = const PlanCallFailure(409, 'pharmacist not on duty');
      await t.pumpWidget(
        MaterialApp(
          home: PlanCallWaitingView(api: api, pharmacistId: 'ph-1'),
        ),
      );
      await t.pump();
      await t.pump();
      expect(find.text('Chưa gửi được yêu cầu'), findsOneWidget);
      expect(find.byKey(const ValueKey('plan-wait-retry')), findsNothing);
      expect(find.byKey(const ValueKey('plan-wait-back')), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });

    test('pharmacist not on duty has its own message', () {
      expect(
        const PlanCallFailure(409, 'pharmacist not on duty').message,
        'Dược sĩ vừa rời ca. Hãy chọn dược sĩ khác hoặc bấm "Gọi dược sĩ ngay".',
      );
    });

    testWidgets('hết lượt lúc gửi → báo, có nút thử lại', (t) async {
      final api = FakePlanCalls()
        ..createError = const PlanCallFailure(409, 'no plan calls left');
      await openWaiting(t, api);
      await t.pump();
      expect(find.text('Chưa gửi được yêu cầu'), findsOneWidget);
      expect(find.textContaining('hết lượt gọi'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('plan-wait-back')));
      await t.pumpAndSettle();
    });
  });

  group('p15 · Gọi theo gói', () {
    Future<List<String>> pump(WidgetTester t, FakePlanCalls api) async {
      final opened = <String>[];
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: PlanCallInbox(
                api: api,
                active: true,
                onAccepted: (s) async => opened.add(s),
              ),
            ),
          ),
        ),
      );
      await t.pump();
      return opened;
    }

    const a = PlanCallPendingItem(
      id: 'a',
      patientName: 'Lan',
      waitingSeconds: 70,
    );
    const b = PlanCallPendingItem(
      id: 'b',
      patientName: 'Minh',
      waitingSeconds: 10,
    );

    testWidgets(
      'AC10: giữ đúng thứ tự máy chủ (cũ nhất trước), không còn nhãn "Gọi theo gói" (chung danh sách)',
      (t) async {
        await pump(t, FakePlanCalls()..items = [a, b]);
        final ya = t.getTopLeft(find.byKey(const ValueKey('plan-a'))).dy;
        final yb = t.getTopLeft(find.byKey(const ValueKey('plan-b'))).dy;
        expect(ya < yb, isTrue);
        expect(find.text('Gọi theo gói'), findsNothing);
        expect(find.text('1 phút 10 giây'), findsOneWidget);
        await t.pumpWidget(const SizedBox());
      },
    );

    testWidgets('nhận thắng → mở phiên', (t) async {
      final api = FakePlanCalls()..items = [a];
      final opened = await pump(t, api);
      api.items = [];
      await t.tap(find.byKey(const ValueKey('plan-detail-a')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('plan-accept-a')));
      await t.pump();
      await t.pump();
      expect(opened, ['s1']);
      expect(api.calls, contains('accept a'));
      await t.pumpWidget(const SizedBox());
    });

    testWidgets(
      'AC5: người khác nhận trước → "đã có dược sĩ khác nhận", không mở phiên',
      (t) async {
        final api = FakePlanCalls()
          ..items = [a]
          ..acceptResult = const PlanCallFailure(409, 'already taken');
        final opened = await pump(t, api);
        api.items = [];
        await t.tap(find.byKey(const ValueKey('plan-detail-a')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('plan-accept-a')));
        await t.pump();
        await t.pump();
        expect(opened, isEmpty);
        expect(find.text('Yêu cầu đã có dược sĩ khác nhận.'), findsOneWidget);
        await t.pumpWidget(const SizedBox());
      },
    );

    testWidgets('AC3: từ chối chỉ ẩn khỏi danh sách của mình', (t) async {
      final api = FakePlanCalls()..items = [a, b];
      await pump(t, api);
      await t.tap(find.byKey(const ValueKey('plan-detail-a')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('plan-reject-a')));
      await t.pump();
      expect(find.byKey(const ValueKey('plan-a')), findsNothing);
      expect(find.byKey(const ValueKey('plan-b')), findsOneWidget);
      expect(api.calls, contains('reject a'));
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('a slow poll cannot restore a declined request', (t) async {
      final api = FakePlanCalls()..items = [a, b];
      await pump(t, api);
      await t.tap(find.byKey(const ValueKey('plan-detail-a')));
      await t.pumpAndSettle();

      final stale = api.pendingRead = Completer<List<PlanCallPendingItem>>();
      await t.pump(const Duration(seconds: 5));
      expect(api.calls.where((call) => call == 'pending'), hasLength(2));

      final rejection = api.rejectWrite = Completer<void>();
      await t.tap(find.byKey(const ValueKey('plan-reject-a')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('plan-a')), findsNothing);

      rejection.complete();
      await t.pump();
      api.pendingRead = null;
      stale.complete([a, b]);
      await t.pump();
      expect(find.byKey(const ValueKey('plan-a')), findsNothing);
      expect(find.byKey(const ValueKey('plan-b')), findsOneWidget);

      api.items = [b];
      await t.pump(const Duration(seconds: 5));
      await t.pump();
      expect(find.byKey(const ValueKey('plan-a')), findsNothing);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('không có yêu cầu thì không chiếm chỗ', (t) async {
      await pump(t, FakePlanCalls());
      expect(find.byKey(const ValueKey('plan-inbox')), findsNothing);
      await t.pumpWidget(const SizedBox());
    });
  });

  group('HttpPlanCallApi', () {
    HttpPlanCallApi api(MockClient c) => HttpPlanCallApi(
      client: c,
      baseUrl: Uri.parse('https://be.test'),
      identity: () => const ConsultationIdentity('u1', 'tok'),
    );
    http.Response json(Object body, [int status = 200]) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      status,
      headers: {'content-type': 'application/json'},
    );

    test('create/accept đọc đúng dạng của BE, gửi token', () async {
      final seen = <String>[];
      final c = MockClient((r) async {
        seen.add('${r.method} ${r.url.path} ${r.headers['Authorization']}');
        return r.url.path.endsWith('/accept')
            ? json({'accepted': true, 'sessionId': 's1'})
            : json({
                'id': 'r1',
                'status': 'OPEN',
                'remainingSeconds': 180,
                'existing': false,
              });
      });
      final r = await api(c).create();
      expect(
        [r.id, r.status, r.remainingSeconds],
        ['r1', PlanCallStatus.open, 180],
      );
      expect((await api(c).accept('r1')).sessionId, 's1');
      expect(seen.first, 'POST /api/v1/consultations/plan-calls Bearer tok');
    });

    test('create sends {} or the chosen pharmacist', () async {
      final bodies = <String>[];
      final c = MockClient((r) async {
        bodies.add(r.body);
        return json({'id': 'r1', 'status': 'OPEN', 'remainingSeconds': 180});
      });
      await api(c).create();
      await api(c).create(pharmacistId: 'ph-1');
      expect(bodies, ['{}', '{"pharmacistId":"ph-1"}']);
    });

    test('409 already taken → thông báo tiếng Việt', () async {
      final c = MockClient((_) async => json({'error': 'already taken'}, 409));
      await expectLater(
        api(c).accept('r1'),
        throwsA(
          isA<PlanCallFailure>().having(
            (e) => e.message,
            'message',
            'Yêu cầu đã có dược sĩ khác nhận.',
          ),
        ),
      );
    });

    test('accepted = false → noQuota', () async {
      final c = MockClient(
        (_) async => json({'accepted': false, 'reason': 'NO_QUOTA'}),
      );
      expect((await api(c).accept('r1')).noQuota, isTrue);
    });
  });

  group('lịch sử', () {
    test('AC9: phiên dùng lượt → "Trừ 1 lượt", không giá', () {
      final i = HistoryItem.fromJson({
        'planCall': true,
        'paymentId': null,
        'paidAt': '2026-11-09T03:00:00Z',
        'units': 1,
        'counterpart': {'id': 'p', 'name': 'DS An'},
        'feeVnd': null,
        'channels': [],
        'sessionId': 's1',
        'sessionStatus': 'COMPLETED',
        'moneyStatus': 'PLAN',
      });
      expect(i.planCall, isTrue);
      expect(i.planLabel, 'Trừ 1 lượt');
      expect(i.patientChip, 'Hoàn thành');
      expect(i.paymentId, '');
    });
  });

  group('chống bấm liên tục 30 giây sau khi huỷ', () {
    test('PlanCallCooldown: khoá 30 giây theo tài khoản, rồi mở', () {
      final clock = ManualClock();
      final c = PlanCallCooldown(clock.call);
      c.start('u1');
      expect(c.remaining('u1'), 30);
      expect(c.remaining('u2'), 0);
      clock.t = const Duration(seconds: 29, milliseconds: 100);
      expect(c.remaining('u1'), 1);
      clock.t = const Duration(seconds: 30);
      expect(c.remaining('u1'), 0);
      c.start(null); // chưa đăng nhập: không làm gì
      expect(c.remaining(null), 0);
    });

    testWidgets('gửi yêu cầu không khởi động đồng hồ; hết giờ thì "Thử lại" mở ngay', (t) async {
      final cooldown = PlanCallCooldown(() => Duration.zero);
      final api = FakePlanCalls()..created = req(PlanCallStatus.open, left: 1);
      api.details.add(req(PlanCallStatus.expired, left: 0));
      await t.pumpWidget(MaterialApp(home: PlanCallWaitingView(api: api, account: 'u1', cooldown: cooldown)));
      await t.pump();
      expect(cooldown.remaining('u1'), 0, reason: 'đồng hồ bắt đầu khi huỷ, không phải khi gửi');
      await t.pump(const Duration(seconds: 3)); // hỏi lại → EXPIRED
      await t.pump();
      expect(find.text('Hiện chưa có dược sĩ rảnh'), findsOneWidget);
      expect(find.text('Thử lại'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('plan-wait-retry')));
      await t.pump();
      expect(api.calls.where((c) => c == 'create').length, 2);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('huỷ khi đang chờ → khoá 30 giây từ lúc huỷ', (t) async {
      final clock = ManualClock();
      final cooldown = PlanCallCooldown(clock.call);
      final api = FakePlanCalls();
      await t.pumpWidget(MaterialApp(home: PlanCallWaitingView(api: api, account: 'u1', cooldown: cooldown)));
      await t.pump();
      clock.t = const Duration(seconds: 40); // chờ 40 s rồi mới huỷ
      await t.ensureVisible(find.byKey(const ValueKey('plan-wait-cancel')));
      await t.tap(find.byKey(const ValueKey('plan-wait-cancel')));
      await t.pump();
      expect(cooldown.remaining('u1'), 30);
      clock.t = const Duration(seconds: 69);
      expect(cooldown.remaining('u1'), 1);
      clock.t = const Duration(seconds: 70);
      expect(cooldown.remaining('u1'), 0);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('huỷ đúng lúc có dược sĩ nhận → không khoá', (t) async {
      final cooldown = PlanCallCooldown(() => Duration.zero);
      final api = FakePlanCalls()..cancelled = req(PlanCallStatus.accepted, session: 's7');
      await t.pumpWidget(MaterialApp(home: PlanCallWaitingView(api: api, account: 'u1', cooldown: cooldown)));
      await t.pump();
      await t.ensureVisible(find.byKey(const ValueKey('plan-wait-cancel')));
      await t.tap(find.byKey(const ValueKey('plan-wait-cancel')));
      await t.pump();
      expect(cooldown.remaining('u1'), 0);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('máy chủ trả 429 → báo đợi 30 giây và khoá "Thử lại"', (t) async {
      final cooldown = PlanCallCooldown(() => Duration.zero);
      final api = FakePlanCalls()..createError = const PlanCallFailure(429, 'too many requests');
      await t.pumpWidget(MaterialApp(home: PlanCallWaitingView(api: api, account: 'u1', cooldown: cooldown)));
      await t.pump();
      expect(find.textContaining('đợi 30 giây'), findsOneWidget);
      expect(find.text('Thử lại sau 30s'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('hub: đếm ngược chạy đều từng giây kể cả khi hub tưởng mình bị che', (t) async {
      final clock = ManualClock();
      final cooldown = PlanCallCooldown(clock.call);
      final api = FakePlanCalls(), offer = quota(CallSource.groupQuota, group: 3);
      await openHub(t, offer, api, cooldown: cooldown);
      cooldown.start(hub.HubRepository().accountId);
      // visible: false = không có đồng hồ 1 giây của hub, như lúc vừa quay về từ màn chờ (lỗi số đứng 56 → 24).
      await openHub(t, offer, api, cooldown: cooldown, visible: false);
      for (final left in [29, 28, 27, 26, 25, 24]) {
        clock.t += const Duration(seconds: 1);
        await t.pump(const Duration(seconds: 1));
        expect(find.text('Gọi lại sau ${left}s'), findsOneWidget);
      }
      clock.t = const Duration(seconds: 30);
      await t.pump(const Duration(seconds: 1));
      expect(
        find.descendant(of: find.byKey(const ValueKey('hub-quick-match')), matching: find.text('Tư vấn ngay')),
        findsOneWidget,
      );
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('hub: đang khoá thì nút ghi "Gọi lại sau Ns" và không mở màn chờ', (t) async {
      final clock = ManualClock();
      final cooldown = PlanCallCooldown(clock.call);
      final api = FakePlanCalls();
      await openHub(t, quota(CallSource.groupQuota, group: 3), api, cooldown: cooldown);
      final account = hub.HubRepository().accountId;
      cooldown.start(account);
      clock.t = const Duration(seconds: 5);
      await t.pump(const Duration(seconds: 1));
      expect(find.text('Gọi lại sau 25s'), findsOneWidget);
      await t.ensureVisible(find.byKey(const ValueKey('hub-quick-match')));
      await t.tap(find.byKey(const ValueKey('hub-quick-match')));
      await t.pump();
      expect(api.calls, isNot(contains('create')));
      clock.t = const Duration(seconds: 30);
      await t.pump(const Duration(seconds: 1));
      expect(
        find.descendant(of: find.byKey(const ValueKey('hub-quick-match')), matching: find.text('Tư vấn ngay')),
        findsOneWidget,
      );
      await t.pumpWidget(const SizedBox());
    });
  });

  group('bảng yêu cầu dùng lượt (110)', () {
    testWidgets('chưa gõ chủ đề thì "Gửi yêu cầu" không gửi; đóng bảng thì không gửi gì', (t) async {
      final api = FakePlanCalls();
      await openHub(t, quota(CallSource.groupQuota, group: 3), api);
      await t.ensureVisible(find.byKey(const ValueKey('hub-quick-match')));
      await t.tap(find.byKey(const ValueKey('hub-quick-match')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('plan-request-sheet')), findsOneWidget);
      expect(find.byKey(const ValueKey('plan-sheet-quota')), findsOneWidget);
      final sheet = find.byKey(const ValueKey('plan-request-sheet'));
      final person = find.ancestor(of: find.byKey(const ValueKey('plan-sheet-quota')), matching: find.byType(Row));
      expect(find.descendant(of: person, matching: find.textContaining(' · ')), findsNothing);
      expect(
        find.descendant(of: find.byKey(const ValueKey('plan-sheet-submit')), matching: find.textContaining(' · ')),
        findsNothing,
      );
      final topic = find.byKey(const ValueKey('consultation-topic'));
      expect(t.widget<TextField>(topic).decoration?.labelText, isNull);
      expect(find.descendant(of: sheet, matching: find.text('Chủ đề tư vấn')), findsOneWidget);
      expect(find.descendant(of: sheet, matching: find.byType(Scrollbar)), findsOneWidget);
      await t.ensureVisible(find.byKey(const ValueKey('plan-sheet-submit')));
      await t.tap(find.byKey(const ValueKey('plan-sheet-submit')));
      await t.pump();
      expect(find.byKey(const ValueKey('plan-request-sheet')), findsOneWidget, reason: 'còn ở bảng');
      Navigator.of(t.element(find.byKey(const ValueKey('plan-request-sheet')))).pop();
      await t.pumpAndSettle();
      expect(api.calls, isNot(contains('create')));
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('nút gửi và đóng vẫn dễ bấm khi bàn phím mở', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(375, 667);
      addTearDown(t.view.reset);

      var closed = false;
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                final result = await showPlanRequestSheet(
                  context,
                  account: null,
                  pharmacistName: 'DS Hoàng Mai',
                  quotaLabel: 'Còn 4 lượt',
                );
                closed = result == null;
              },
              child: const Text('Mở tư vấn'),
            ),
          ),
        ),
      ));
      await t.tap(find.text('Mở tư vấn'));
      await t.pumpAndSettle();
      final note = find.byKey(const ValueKey('consultation-note'));
      await t.ensureVisible(note);
      await t.enterText(note, 'Thuốc đang dùng');
      t.view.viewInsets = const FakeViewPadding(bottom: 270);
      await t.pumpAndSettle();

      expect(find.byKey(const ValueKey('plan-sheet-submit')).hitTestable(), findsOneWidget);
      final close = find.byTooltip('Đóng bảng tư vấn');
      expect(close.hitTestable(), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.tap(close);
      await t.pumpAndSettle();
      expect(closed, isTrue);
    });

    testWidgets('chip chủ đề điền vào ô; chủ đề quá 200 ký tự bị chặn', (t) async {
      final api = FakePlanCalls();
      await openHub(t, quota(CallSource.groupQuota, group: 3), api);
      await t.ensureVisible(find.byKey(const ValueKey('hub-quick-match')));
      await t.tap(find.byKey(const ValueKey('hub-quick-match')));
      await t.pumpAndSettle();
      await t.tap(find.text('Đơn thuốc'));
      await t.pump();
      expect(find.widgetWithText(TextField, 'Đơn thuốc'), findsOneWidget);
      await t.enterText(find.byKey(const ValueKey('consultation-topic')), List.filled(201, 'x').join());
      await t.pump();
      await t.ensureVisible(find.byKey(const ValueKey('plan-sheet-submit')));
      await t.tap(find.byKey(const ValueKey('plan-sheet-submit')));
      await t.pump();
      expect(find.text('Nhập chủ đề từ 1–200 ký tự.'), findsOneWidget);
      expect(api.calls, isNot(contains('create')));
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('màn chờ gửi đúng chủ đề / ghi chú; "Thử lại" gửi lại y nguyên', (t) async {
      const note = PlanRequestNote(topic: 'Liều dùng', note: 'Trẻ 6 tuổi', attachmentIds: ['a1', 'a2']);
      final api = FakePlanCalls()..created = req(PlanCallStatus.open, left: 1);
      api.details.add(req(PlanCallStatus.expired, left: 0));
      await t.pumpWidget(MaterialApp(home: PlanCallWaitingView(api: api, note: note)));
      await t.pump();
      expect(api.lastNote, same(note));
      await t.pump(const Duration(seconds: 3));
      await t.pump();
      api.lastNote = null;
      await t.tap(find.byKey(const ValueKey('plan-wait-retry')));
      await t.pump();
      expect(api.lastNote, same(note));
      await t.pumpWidget(const SizedBox());
    });

    test('HttpPlanCallApi gửi topic, note, attachmentIds', () async {
      Map<String, dynamic>? body;
      final c = MockClient((r) async {
        body = jsonDecode(r.body) as Map<String, dynamic>;
        return http.Response.bytes(utf8.encode(jsonEncode({'id': 'r1', 'status': 'OPEN'})), 200);
      });
      final api = HttpPlanCallApi(client: c, baseUrl: Uri.parse('https://be.test'),
          identity: () => const ConsultationIdentity('u1', 'tok'));
      await api.create(pharmacistId: 'ph1',
          note: const PlanRequestNote(topic: ' Đơn thuốc ', note: '  ', attachmentIds: ['f1']));
      expect(body, {'pharmacistId': 'ph1', 'topic': 'Đơn thuốc', 'attachmentIds': ['f1']});
    });

    testWidgets('p15: thẻ hiện chủ đề, ghi chú, số tệp (xem sau khi nhận)', (t) async {
      final api = FakePlanCalls()
        ..items = [const PlanCallPendingItem(id: 'a', patientName: 'Lan', topic: 'Tương tác thuốc',
            requestNote: 'Đang uống Warfarin', attachmentCount: 2)];
      await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
          child: PlanCallInbox(api: api, active: true, onAccepted: (_) async {})))));
      await t.pump();
      expect(find.text('Tương tác thuốc'), findsOneWidget);
      expect(find.text('Đang uống Warfarin'), findsOneWidget);
      expect(find.text('Có, 2 tệp'), findsOneWidget);
      expect(PlanCallPendingItem.fromJson({'id': 'x', 'topic': 'A', 'attachmentCount': 1}).topic, 'A');
      // Thẻ không nhận ca; chỉ "Nhận tư vấn" trong bản tóm tắt mới nhận.
      expect(find.byKey(const ValueKey('plan-accept-a')), findsNothing);
      await t.tap(find.byKey(const ValueKey('plan-detail-a')));
      await t.pumpAndSettle();
      expect(find.text('Tóm tắt yêu cầu'), findsOneWidget);
      expect(find.text('Chưa khai báo'), findsNWidgets(3));
      expect(find.byKey(const ValueKey('plan-accept-a')), findsOneWidget);
      expect(api.calls, isNot(contains('accept a')));
      await t.pumpWidget(const SizedBox());
    });

    test('bản tóm tắt đọc người hỏi hộ, dị ứng, thuốc, bệnh nền khi máy chủ gửi', () {
      final item = PlanCallPendingItem.fromJson({
        'id': 'x',
        'requesterName': 'Minh',
        'allergies': ['Penicillin', ' '],
        'currentMedications': 'Warfarin 5mg',
        'conditions': '',
      });
      expect(item.declarations.requesterName, 'Minh');
      expect(item.declarations.allergies, 'Penicillin');
      expect(item.declarations.medications, 'Warfarin 5mg');
      expect(item.declarations.conditions, isNull);
    });

    test('dòng lượt thử ẩn với người có gói (trialEligible = false)', () {
      final q = CallQuota.fromJson({'source': 'GROUP_QUOTA', 'trialRemaining': 3, 'groupRemaining': 6, 'trialEligible': false});
      expect(TrialOffer(phoneVerified: true, quota: q).view, TrialView.hidden);
      expect(TrialOffer(phoneVerified: false, quota: q).view, TrialView.hidden, reason: 'không mời xác minh số');
      final old = CallQuota.fromJson({'source': 'TRIAL', 'trialRemaining': 3}); // máy chủ trước 110
      expect(TrialOffer(phoneVerified: true, quota: old).view, TrialView.available);
    });
  });
}
