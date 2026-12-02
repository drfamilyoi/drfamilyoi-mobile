// Tapping a push opens the screen of its type, never the medication alarm S25 by default: a consultation request
// push of the pharmacist opened S25 because its foreground payload was null (PLAN_CALL_REQUEST was missing from a
// hand-written list) and every unknown payload fell through to S25.
import 'package:drfamilyoi_mobile_pharmacist/features/auth/push_notification_service.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_models.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_queue_navigation.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_routing.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/plan_call_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/consultation_queue.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'consultation_queue_test.dart' as f;
import 'consultation_test.dart' as c;

class _Inbox implements PlanCallApi {
  List<PlanCallPendingItem> items = [];
  @override
  Future<List<PlanCallPendingItem>> pending() async => items;
  @override
  Future<PlanCallRequest> create({String? pharmacistId, PlanRequestNote? note, bool free = false}) => throw UnimplementedError();
  @override
  Future<PlanCallRequest> detail(String id) => throw UnimplementedError();
  @override
  Future<PlanCallRequest> cancel(String id) => throw UnimplementedError();
  @override
  Future<PlanCallAcceptance> accept(String id) => throw UnimplementedError();
  @override
  Future<void> reject(String id) async {}
}

const _r1 = PlanCallPendingItem(id: 'r1', patientName: 'Lan', topic: 'Tương tác thuốc');

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  group('foreground tap payload', () {
    test('consultation request pushes are routed by type, never left empty', () {
      // PlanCallService.create: data {type, requestId}.
      expect(foregroundTapPayload({'type': 'PLAN_CALL_REQUEST', 'requestId': 'r1'}), 'PLAN_CALL_REQUEST:r1');
      expect(foregroundTapPayload({'type': 'PLAN_CALL_ACCEPTED', 'requestId': 'r1', 'sessionId': 's1'}),
          'PLAN_CALL_ACCEPTED:s1');
      final paid = foregroundTapPayload(c.push(type: 'CONSULTATION_REQUEST', role: 'PHARMACIST'));
      expect(paid, startsWith(consultationPayloadPrefix));
      expect(foregroundTapPayload({'type': 'CONSULTATION_CANCELLED', 'sessionId': 's1', 'role': 'PHARMACIST'}),
          'CONSULTATION_CANCELLED:s1:PHARMACIST');
    });

    test('broadcast, unknown types and the reminder get their type; only an untyped push stays empty', () {
      expect(foregroundTapPayload({'type': 'BROADCAST', 'broadcast_id': 'b1'}), 'BROADCAST');
      expect(foregroundTapPayload({'type': 'SOMETHING_NEW'}), 'SOMETHING_NEW');
      // DFOI-486: the reminder is routed by type (it opens Today), never to S25.
      expect(foregroundTapPayload({'type': medicationReminderPush, 'log_id': 'l1'}), medicationReminderPush);
      expect(isMedicationTapPayload(foregroundTapPayload({'type': medicationReminderPush})), isFalse);
      expect(foregroundTapPayload({}), isNull);
    });

    test('no typed server push payload counts as a medication tap', () {
      for (final data in [
        {'type': 'PLAN_CALL_REQUEST', 'requestId': 'r1'},
        c.push(type: 'CONSULTATION_REQUEST', role: 'PHARMACIST'),
        {'type': 'BOOKING_REQUESTED', 'bookingId': 'b1'},
        {'type': 'BROADCAST'},
        {'type': 'CONSULTATION_CANCELLED', 'sessionId': 's1', 'role': 'PHARMACIST'},
        {'type': 'PAYOUT_PAID', 'payoutId': 'p1'},
        {'type': 'SOMETHING_NEW'},
      ]) {
        expect(isMedicationTapPayload(foregroundTapPayload(data)), isFalse, reason: '${data['type']}');
      }
      expect(isMedicationTapPayload('dose_12__Paracetamol__plan__10'), isTrue);
      expect(isMedicationTapPayload(null), isTrue);
      expect(isMedicationTapPayload(''), isTrue);
    });
  });

  group('tap routing', () {
    tearDown(() => queueTapTarget.value = null);

    test('unknown types are handled (safe default), medication payloads are not', () {
      expect(openServerPush('SOMETHING_NEW'), isTrue);
      expect(openServerPush('SOMETHING_NEW', fallbackToInbox: false), isTrue);
      expect(openServerPush('CONSULTATION_CANCELLED:s1:PHARMACIST'), isTrue);
      expect(openServerPush(medicationReminderPush), isTrue);
      expect(openServerPush('dose_12__Paracetamol'), isFalse);
      expect(openServerPush(''), isFalse);
      expect(openServerPush(null), isFalse);
    });

    test('a plan-call request tap hands its request id to p15', () {
      expect(openServerPush('PLAN_CALL_REQUEST:r1'), isTrue);
      expect(queueTapTarget.value?.planRequestId, 'r1');
    });

    test('a tapped consultation request this pharmacist can no longer see is reported, not dropped silently',
        () async {
      final repo = c.FakeConsultations()..accountId = c.pharmacist;
      final router = ConsultationRouter(repo);
      final gone = <ConsultationPush>[];
      router.onNavigate = (_) async => true;
      router.onUnavailable = gone.add;
      router.accountChanged(c.pharmacist);
      router.ready(ConsultationRole.pharmacist);
      // Taken / re-assigned: the detail is no longer readable.
      repo.failure = const ConsultationFailure(403, 4003);
      router.receive(c.push(type: 'CONSULTATION_REQUEST', role: 'PHARMACIST'), open: true);
      await c.flush();
      expect(gone.single.type, 'CONSULTATION_REQUEST');
      // A message push of a session that is gone stays silent.
      router.receive({...c.push(type: 'CONSULTATION_MESSAGE', role: 'PHARMACIST'),
        'event_id': '55555555-5555-5555-5555-555555555555'}, open: true);
      await c.flush();
      expect(gone, hasLength(1));
      await router.dispose();
    });
  });

  group('p15 opened from a push tap', () {
    tearDown(() => queueTapTarget.value = null);

    Future<void> open(WidgetTester t, _Inbox api) async {
      await t.pumpWidget(MaterialApp(home: P15ConsultationQueue(repository: f.FakeQueue()..records = [], planCalls: api)));
      await t.pump();
      await t.pump();
    }

    testWidgets('plan request still pending: no message, the card is there', (t) async {
      queueTapTarget.value = const QueueTapTarget.planRequest('r1');
      await open(t, _Inbox()..items = [_r1]);
      expect(find.text(consultationRequestUnavailableMessage), findsNothing);
      expect(find.text('Tương tác thuốc'), findsOneWidget);
      expect(queueTapTarget.value, isNull);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('plan request taken, cancelled or expired: clear message on the consultation page', (t) async {
      queueTapTarget.value = const QueueTapTarget.planRequest('r1');
      await open(t, _Inbox());
      expect(find.text(consultationRequestUnavailableMessage), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('a request known to be gone shows the message, also when p15 is already open', (t) async {
      await open(t, _Inbox());
      expect(find.text(consultationRequestUnavailableMessage), findsNothing);
      queueTapTarget.value = const QueueTapTarget.unavailable();
      await t.pump();
      expect(find.text(consultationRequestUnavailableMessage), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('dispatching a request that is no longer pending marks it unavailable', (t) async {
      final nav = GlobalKey<NavigatorState>();
      await t.pumpWidget(MaterialApp(
        navigatorKey: nav,
        home: const SizedBox(),
        onGenerateRoute: (s) => MaterialPageRoute<void>(settings: s, builder: (_) => const SizedBox()),
      ));
      Future<bool> dispatch(ConsultationStatus status) => dispatchPharmacistConsultationRequests(
            ConsultationDestination(
                ConsultationRole.pharmacist, ConsultationDestinationKind.requests, c.detail(status)),
            repository: f.FakeQueue(),
            ready: () => true,
            navigator: nav.currentState,
          );
      expect(await dispatch(ConsultationStatus.pending), isTrue);
      expect(queueTapTarget.value, isNull);
      expect(await dispatch(ConsultationStatus.expired), isTrue);
      expect(queueTapTarget.value?.unavailable, isTrue);
      await t.pumpWidget(const SizedBox());
    });
  });

  group('order pushes (DFOI-460)', () {
    test('payload carries order id and role', () {
      expect(serverPushPayload({'type': 'ORDER_PRICED', 'orderId': 'o1', 'role': 'PATIENT'}), 'ORDER_PRICED:o1:PATIENT');
      expect(isServerPushPayload('ORDER_NEW:o1:PHARMACIST'), isTrue);
      expect(isMedicationTapPayload('ORDER_NEW:o1:PHARMACIST'), isFalse);
    });

    test('pharmacist types open p59, patient types open S66, both with the order id', () {
      expect(orderPushDestination('ORDER_NEW:o1:PHARMACIST'), (pharmacist: true, route: 'p59', bookingId: 'o1'));
      expect(orderPushDestination('ORDER_PAID:o1:'), (pharmacist: true, route: 'p59', bookingId: 'o1'));
      expect(orderPushDestination('ORDER_PRICED:o1:PATIENT'), (pharmacist: false, route: 's66', bookingId: 'o1'));
      expect(orderPushDestination('ORDER_SUBSTITUTE:o1:PATIENT'), (pharmacist: false, route: 's66', bookingId: 'o1'));
    });

    test('ORDER_CANCELLED goes by role; without one (before 138) by the mode', () {
      expect(orderPushDestination('ORDER_CANCELLED:o1:PHARMACIST'), (pharmacist: true, route: 'p59', bookingId: 'o1'));
      expect(orderPushDestination('ORDER_CANCELLED:o1:PATIENT', pharmacistMode: true),
          (pharmacist: false, route: 's66', bookingId: 'o1'));
      expect(orderPushDestination('ORDER_CANCELLED:o1:', pharmacistMode: true), (pharmacist: true, route: 'p59', bookingId: 'o1'));
      expect(orderPushDestination('BOOKING_CONFIRMED:b1'), isNull);
    });
  });
}
