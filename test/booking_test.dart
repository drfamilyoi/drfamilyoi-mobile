// DFOI-232 · Lịch hẹn: client /api/v1/bookings, S55, S51, p46, p47 và push lịch hẹn.
import 'dart:async';
import 'dart:convert';

import 'package:drfamilyoi_mobile_pharmacist/features/auth/push_notification_service.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/booking_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/booking_outcome.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/call_quota.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_attachments.dart' show NoteAttachmentPicker;
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_checkout_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_models.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_repository.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_routing.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/bookings.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart' show Avatar, PrimaryButton, scaffoldMessengerKey;
import 'package:drfamilyoi_mobile_pharmacist/screens/consultation/booking_views.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/consultation/consultation_payment_view.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/consultation/consultation_views.dart'
    show consultationChatRoute;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'consultation_test.dart' as fixtures;
import 'hub_fakes.dart' show HubEligibility;

const bookingId = '55555555-5555-5555-5555-555555555555';
// 10:00 ngày 14/10 giờ VN.
final serverNow = DateTime.parse('2026-10-14T03:00:00Z');

Booking booking(BookingStatus status,
        {bool canJoin = false,
        String? reason,
        String id = bookingId,
        String role = 'PATIENT',
        bool canCancel = false,
        bool canReschedule = false,
        BookingProposal? proposal,
        String? paymentStatus,
        int? paymentAmountVnd,
        String? credit,
        bool? closed,
        bool missed = false,
        String? cancelledBy}) =>
    Booking(
      id: id,
      role: role,
      patientId: fixtures.patient,
      patientName: 'Nguyễn Thị Lan',
      pharmacistId: fixtures.pharmacist,
      pharmacistName: 'DS Hoàng Mai',
      topic: 'Liều dùng Insulin',
      requestNote: 'Đang dùng Metformin',
      rejectReason: reason,
      sessionId: canJoin ? fixtures.session : null,
      status: status,
      startsAt: DateTime.parse('2026-10-15T09:00:00+07:00'),
      endsAt: DateTime.parse('2026-10-15T09:30:00+07:00'),
      createdAt: DateTime.parse('2026-10-14T08:00:00+07:00'),
      expiresAt: DateTime.parse('2026-10-15T08:00:00+07:00'),
      canJoin: canJoin,
      canCancel: canCancel,
      canReschedule: canReschedule,
      proposal: proposal,
      paymentStatus: paymentStatus,
      paymentAmountVnd: paymentAmountVnd,
      credit: credit,
      closed: closed,
      missed: missed,
      cancelledBy: cancelledBy,
    );

Map<String, dynamic> bookingJson([Map<String, dynamic> extra = const {}]) => {
      'id': bookingId, 'role': 'PATIENT', 'patientId': fixtures.patient, 'patientName': 'Lan',
      'pharmacistId': fixtures.pharmacist, 'pharmacistName': 'Mai', 'topic': 'Insulin', 'status': 'CONFIRMED',
      'startsAt': '2026-10-15T02:00:00Z', 'endsAt': '2026-10-15T02:30:00Z', 'createdAt': '2026-10-14T01:00:00Z',
      'expiresAt': '2026-10-15T01:00:00Z', 'canJoin': false, ...extra,
    };

BookingSlot slot(String startsAt) => BookingSlot(
      startsAt,
      DateTime.parse(startsAt),
      DateTime.parse(startsAt).add(const Duration(minutes: 30)),
    );

class FakeBookings implements BookingRepository {
  final cancels = <(String, String?)>[];
  final reschedules = <(String, String)>[];
  final answers = <(String, String, bool)>[];
  final withdraws = <(String, String)>[];

  @override
  Future<Booking> cancel(String id, {String? reason}) async {
    cancels.add((id, reason));
    return current = booking(BookingStatus.cancelled, reason: reason, role: current.role);
  }

  @override
  Future<Booking> reschedule(String id, String startsAt) async {
    reschedules.add((id, startsAt));
    return current;
  }

  @override
  Future<Booking> answerChange(String id, {required String proposalId, required bool accept}) async {
    answers.add((id, proposalId, accept));
    return current;
  }

  @override
  Future<Booking> withdrawChange(String id, {required String proposalId}) async {
    withdraws.add((id, proposalId));
    return current;
  }

  final slotCalls = <String>[];
  final creates = <(String, String, String, String?)>[];
  final lists = <(BookingStatus?, String)>[];
  final joins = <String>[];
  final rejects = <(String, String?)>[];
  int accepts = 0, details = 0;
  ConsultationFailure? createFailure, acceptFailure;
  ConsultationFee? fee;
  final created = <String>[];
  final createdFiles = <List<String>>[];
  Booking current = booking(BookingStatus.requested);
  List<Booking> items = [booking(BookingStatus.requested)];

  @override
  Future<BookingSlots> slots(String pharmacistId) async {
    slotCalls.add(pharmacistId);
    return BookingSlots(30, {
      '2026-10-14': [slot('2026-10-14T11:00:00+07:00'), slot('2026-10-14T11:30:00+07:00')],
      '2026-10-16': [slot('2026-10-16T09:00:00.000+07:00')],
    }, serverNow, fee);
  }

  @override
  Future<Booking> create(String pharmacistId, String startsAt, String topic, String? note,
      {List<String> attachmentIds = const []}) async {
    creates.add((pharmacistId, startsAt, topic, note));
    createdFiles.add(attachmentIds);
    created.add(startsAt);
    final failure = createFailure;
    createFailure = null;
    if (failure != null) throw failure;
    return booking(BookingStatus.requested);
  }

  @override
  Future<BookingList> list({BookingStatus? status, String sort = 'startsAt'}) async {
    lists.add((status, sort));
    return BookingList([...items.where((b) => status == null || b.status == status)], serverNow);
  }

  @override
  Future<(Booking, DateTime)> detail(String id) async {
    details++;
    return (current, serverNow);
  }

  @override
  Future<Booking> accept(String id) async {
    accepts++;
    if (acceptFailure != null) throw acceptFailure!;
    return current = booking(BookingStatus.confirmed);
  }

  @override
  Future<Booking> reject(String id, {String? reason}) async {
    rejects.add((id, reason));
    return current = booking(BookingStatus.rejected, reason: reason);
  }

  @override
  Future<String> join(String id) async {
    joins.add(id);
    return fixtures.session;
  }
}

class PagedClosedBookings extends FakeBookings implements ClosedBookingPageSource {
  final cursors = <String?>[];

  @override
  Future<BookingList> closedPage({required String sort, String? cursor}) async {
    cursors.add(cursor);
    return cursor == null
        ? BookingList([booking(BookingStatus.rejected, id: 'first')], serverNow, nextCursor: 'first')
        : BookingList([booking(BookingStatus.expired, id: 'second')], serverNow);
  }
}

/// Mở [screen] làm route đầu tiên với [args]; route khác hiện tên và tham số của nó.
Widget app(String name, Object? args, Widget screen) => MaterialApp(
      scaffoldMessengerKey: scaffoldMessengerKey,
      initialRoute: name,
      onGenerateRoute: (s) => MaterialPageRoute(
        settings: s.name == name ? RouteSettings(name: name, arguments: args) : s,
        builder: (_) => s.name == name
            ? screen
            : Scaffold(
                body: Text(
                    'route ${s.name} ${s.arguments is ConsultationDestination ? (s.arguments as ConsultationDestination).detail.session.id : s.arguments}')),
      ),
    );

http.Response json(Object body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status, headers: {'content-type': 'application/json'});


// DFOI-308: S55 trả trước. Checkout giả: [booked] trả PAID kèm lịch hẹn, ngược lại 409/4101.
ConsultationCheckoutApi _bookingCheckout({required bool booked}) => ConsultationCheckoutApi(
      client: MockClient((req) async {
        if (req.url.path == '/api/v1/consultations/checkout') {
          if (!booked) return json({'code': 4101, 'message': 'taken', 'data': null}, 409);
          return json({
            'code': 0,
            'message': 'OK',
            'data': {
              'paymentId': 'pay-1', 'reference': 'DFOI9', 'amount': 60000,
              'fee': {'tier': 3, 'multiplier': 2.0, 'feeVnd': 60000},
              'holdExpiresAt': null, 'gateway': 'VNPAY', 'checkoutUrl': '', 'qrCode': null,
            },
          }, 201);
        }
        return json({'paymentId': 'pay-1', 'status': 'PAID', 'bookingId': bookingId});
      }),
      baseUrl: Uri.parse('https://be.test/'),
      identity: () => const ConsultationIdentity(fixtures.patient, 'tok'),
    );

Future<FakeBookings> _pumpPaying(WidgetTester tester, {required bool booked}) async {
  final repo = FakeBookings()..fee = const ConsultationFee(feeVnd: 60000);
  await tester.pumpWidget(app('s55', const BookingPharmacist(fixtures.pharmacist, 'DS Hoàng Mai'),
      S55BookingForm(repository: repo, eligibility: HubEligibility(), checkout: _bookingCheckout(booked: booked))));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('slot-2026-10-14T11:00:00+07:00')));
  await tester.enterText(find.byType(TextField).first, 'Insulin');
  await tester.pump();
  await tester.ensureVisible(find.text('Thanh toán 60.000₫'));
  await tester.tap(find.text('Thanh toán 60.000₫'));
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.text('Thanh toán 60.000₫'));
  await tester.pump();
  await tester.tap(find.text('Thanh toán 60.000₫'));
  await tester.pump();
  await tester.pump();
  return repo;
}

void main() {
  testWidgets('p46 Confirmed hides visits that are over; Closed shows them as missed', (tester) async {
    final repo = FakeBookings()
      ..items = [
        booking(BookingStatus.confirmed, id: 'live'),
        booking(BookingStatus.confirmed, id: 'over', closed: true, missed: true),
      ];
    await tester.pumpWidget(app('p46', null, P46Appointments(repository: repo)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Đã xác nhận'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('booking-live')), findsOneWidget);
    expect(find.byKey(const ValueKey('booking-over')), findsNothing);
    await tester.tap(find.text('Đã đóng'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('booking-over')), findsOneWidget);
    expect(find.text('Không ai vào phiên'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('p47 cancels a confirmed booking only with a reason', (tester) async {
    final repo = FakeBookings()
      ..current = booking(BookingStatus.confirmed, canCancel: true, canReschedule: true, role: 'PHARMACIST');
    await tester.pumpWidget(app('p47', bookingId, P47BookingRequest(repository: repo)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Huỷ lịch hẹn'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Bệnh nhân được hoàn đủ'), findsOneWidget);
    final confirm = find.byKey(const ValueKey('cancel-confirm'));
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await tester.enterText(find.byKey(const ValueKey('cancel-reason')), 'Ốm');
    await tester.pump();
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(repo.cancels, [(bookingId, 'Ốm')]);
    expect(find.text('Lý do huỷ: Ốm'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('p47 offers another time from its own free slots', (tester) async {
    final repo = FakeBookings()..current = booking(BookingStatus.requested, canReschedule: true, role: 'PHARMACIST');
    await tester.pumpWidget(app('p47', bookingId, P47BookingRequest(repository: repo)));
    await tester.pumpAndSettle();
    expect(find.text('Xác nhận'), findsOneWidget);
    await tester.tap(find.text('Đề nghị giờ khác'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('change-slot-2026-10-14T11:00:00+07:00')));
    await tester.pumpAndSettle();
    expect(repo.reschedules, [(bookingId, '2026-10-14T11:00:00+07:00')]);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('p47 answers a patient proposal', (tester) async {
    final proposal = BookingProposal(
        id: 'p1', proposedBy: 'PATIENT',
        startsAt: DateTime.parse('2026-10-16T09:00:00+07:00'),
        endsAt: DateTime.parse('2026-10-16T09:30:00+07:00'),
        expiresAt: DateTime.parse('2026-10-15T08:00:00+07:00'));
    final repo = FakeBookings()
      ..current = booking(BookingStatus.confirmed, canCancel: true, canReschedule: true, role: 'PHARMACIST',
          proposal: proposal);
    await tester.pumpWidget(app('p47', bookingId, P47BookingRequest(repository: repo)));
    await tester.pumpAndSettle();
    expect(find.textContaining('Bệnh nhân đề nghị chuyển sang 09:00 16/10/2026'), findsOneWidget);
    expect(find.text('Đề nghị giờ khác'), findsNothing);
    await tester.tap(find.text('Giữ giờ cũ'));
    await tester.pumpAndSettle();
    expect(repo.answers, [(bookingId, proposal.id, false)]);
    await tester.pumpWidget(const SizedBox());
  });

  Widget s51(FakeBookings repo) => app('s51', null, S51Bookings(repository: repo,
      consultations: fixtures.FakeConsultations()..value = fixtures.detail(ConsultationStatus.active),
      workspace: ConsultationApi(client: MockClient((_) async => json([])), accessToken: () => 'tok')));

  testWidgets('S51 cancels a paid booking after saying what comes back', (tester) async {
    final repo = FakeBookings()
      ..items = [booking(BookingStatus.confirmed, canCancel: true, canReschedule: true,
          paymentStatus: 'PAID', paymentAmountVnd: 60000)];
    await tester.pumpWidget(s51(repo));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Huỷ lịch'));
    await tester.pumpAndSettle();
    expect(find.textContaining('hoàn đủ 60.000₫'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('cancel-confirm')));
    await tester.pumpAndSettle();
    expect(repo.cancels, [(bookingId, '')]);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('S51 moves an unanswered request to another free slot and shows the deadline', (tester) async {
    final repo = FakeBookings()..items = [booking(BookingStatus.requested, canCancel: true, canReschedule: true)];
    await tester.pumpWidget(s51(repo));
    await tester.pumpAndSettle();
    expect(find.textContaining('Dược sĩ trả lời trước 08:00 15/10/2026'), findsOneWidget);
    expect(find.text('Rút yêu cầu'), findsOneWidget);
    await tester.tap(find.text('Đổi giờ'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('change-slot-2026-10-14T11:00:00+07:00')));
    await tester.pumpAndSettle();
    expect(repo.slotCalls, [fixtures.pharmacist]);
    expect(repo.reschedules, [(bookingId, '2026-10-14T11:00:00+07:00')]);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('S51 shows a pharmacist proposal next to the current time and accepts it', (tester) async {
    final proposal = BookingProposal(
        id: 'p1', proposedBy: 'PHARMACIST',
        startsAt: DateTime.parse('2026-10-16T09:00:00+07:00'),
        endsAt: DateTime.parse('2026-10-16T09:30:00+07:00'),
        expiresAt: DateTime.parse('2026-10-15T08:00:00+07:00'));
    final repo = FakeBookings()
      ..items = [booking(BookingStatus.confirmed, canCancel: true, canReschedule: true, proposal: proposal)];
    await tester.pumpWidget(s51(repo));
    await tester.pumpAndSettle();
    expect(find.text('Đang đề nghị đổi giờ'), findsOneWidget);
    expect(find.textContaining('Dược sĩ đề nghị chuyển sang 09:00 16/10/2026'), findsOneWidget);
    expect(find.text('Đổi giờ'), findsNothing);
    await tester.tap(find.text('Đồng ý giờ mới'));
    await tester.pumpAndSettle();
    expect(repo.answers, [(bookingId, proposal.id, true)]);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('S51 history: pharmacist cancel shows who, the refund and a rebook button', (tester) async {
    final repo = FakeBookings()
      ..items = [booking(BookingStatus.cancelled, reason: 'Ốm', cancelledBy: 'PHARMACIST',
          paymentStatus: 'REFUND_PENDING', paymentAmountVnd: 60000)];
    await tester.pumpWidget(s51(repo));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lịch sử'));
    await tester.pump();
    expect(find.textContaining('Dược sĩ đã huỷ'), findsOneWidget);
    expect(find.textContaining('Đang hoàn 60.000₫'), findsOneWidget);
    expect(find.text('Lý do: Ốm'), findsOneWidget);
    await tester.tap(find.text('Đặt lịch khác'));
    await tester.pumpAndSettle();
    expect(find.textContaining('route s55'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  test('change pushes route by role like BOOKING_CANCELLED', () {
    expect(bookingChangePushes, {'BOOKING_CHANGE_PROPOSED', 'BOOKING_CHANGE_ACCEPTED', 'BOOKING_CHANGE_DECLINED'});
    for (final type in bookingChangePushes) {
      final ph = serverPushPayload({'type': type, 'bookingId': bookingId, 'role': 'PHARMACIST'});
      final pa = serverPushPayload({'type': type, 'bookingId': bookingId, 'role': 'PATIENT'});
      expect(ph, '$type:$bookingId:PHARMACIST');
      expect(isServerPushPayload(ph) && isServerPushPayload(pa), isTrue);
      expect(bookingPushDestination(ph), (pharmacist: true, route: 'p47', bookingId: bookingId));
      expect(bookingPushDestination(pa, pharmacistMode: true), (pharmacist: false, route: 's51', bookingId: null));
    }
  });

  test('Booking reads change, outcome and closed fields; old payloads default safely', () {
    final b = Booking.fromJson(bookingJson({
      'missed': true, 'closed': true, 'canCancel': false, 'canReschedule': false,
      'payment': {'status': 'REFUND_PENDING', 'amountVnd': 60000}, 'credit': null,
      'proposal': {
        'id': 'p1', 'startsAt': '2026-10-16T02:00:00Z', 'endsAt': '2026-10-16T02:30:00Z',
        'expiresAt': '2026-10-15T01:00:00Z', 'proposedBy': 'PATIENT',
      },
    }));
    expect((b.missed, b.closed, b.paymentStatus, b.paymentAmountVnd, b.proposal!.proposedBy),
        (true, true, 'REFUND_PENDING', 60000, 'PATIENT'));
    expect(bookingLabel(b), 'Không ai vào phiên');
    expect(bookingMoneyOutcome(b), 'Đang hoàn 60.000₫ về phương thức thanh toán ban đầu.');
    final old = Booking.fromJson(bookingJson({'status': 'REJECTED'}));
    expect((old.closed, old.canCancel, old.proposal, old.missed), (true, false, null, false));
  });

  test('cancel consequence says what the person cancelling gets back', () {
    expect(bookingCancelConsequence(booking(BookingStatus.confirmed, paymentStatus: 'PAID', paymentAmountVnd: 60000)),
        contains('hoàn đủ 60.000₫'));
    expect(bookingCancelConsequence(booking(BookingStatus.confirmed, credit: 'HELD')), contains('trả lại ngay'));
    expect(bookingCancelConsequence(booking(BookingStatus.confirmed)), contains('không tính phí'));
    expect(bookingCancelConsequence(booking(BookingStatus.confirmed, role: 'PHARMACIST')), startsWith('Bệnh nhân'));
  });

  test('change calls hit the booking change endpoints with minimal bodies', () async {
    final sent = <http.Request>[];
    final repo = HttpBookingRepository(
      client: MockClient((req) async {
        sent.add(req);
        return json({'code': 0, 'message': 'OK', 'data': {'booking': bookingJson()}});
      }),
      baseUrl: Uri.parse('https://be.test'),
      identity: () => const ConsultationIdentity(fixtures.patient, 'tok'),
    );
    await repo.cancel(bookingId, reason: '  ');
    await repo.reschedule(bookingId, '2026-10-16T09:00:00+07:00');
    await repo.answerChange(bookingId, proposalId: 'p1', accept: false);
    await repo.withdrawChange(bookingId, proposalId: 'p2');
    expect([for (final r in sent) r.url.path], [
      '/api/v1/bookings/$bookingId/cancel',
      '/api/v1/bookings/$bookingId/reschedule',
      '/api/v1/bookings/$bookingId/reschedule/answer',
      '/api/v1/bookings/$bookingId/reschedule/withdraw',
    ]);
    expect([for (final r in sent) jsonDecode(r.body)], [
      {'reason': null},
      {'startsAt': '2026-10-16T09:00:00+07:00'},
      {'proposalId': 'p1', 'accept': false},
      {'proposalId': 'p2'},
    ]);
  });

  testWidgets('short closed list can fetch its next page using Tải thêm', (tester) async {
    final repo = PagedClosedBookings();
    await tester.pumpWidget(app('p46', null, P46Appointments(repository: repo)));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Khung giờ nhận đặt lịch').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Đã đóng'));
    await tester.pumpAndSettle();
    expect(repo.cursors, [null]);
    expect(find.byKey(const ValueKey('booking-first')), findsOneWidget);
    expect(find.byKey(const ValueKey('booking-second')), findsNothing);
    await tester.ensureVisible(find.text('Tải thêm'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tải thêm'));
    await tester.pumpAndSettle();
    expect(repo.cursors, [null, 'first']);
    expect(find.byKey(const ValueKey('booking-second')), findsOneWidget);
  });
  test('client sends the exact startsAt, maps the envelope and surfaces booking codes', () async {
    final seen = <String>[];
    final repo = HttpBookingRepository(
      client: MockClient((r) async {
        seen.add('${r.method} ${r.url.path}?${r.url.query} ${r.body}');
        expect(r.headers['Authorization'], 'Bearer tok');
        if (r.method == 'POST') return json({'code': 4101, 'message': 'taken', 'data': null}, 409);
        return json({
          'code': 0,
          'message': 'OK',
          'data': {'items': [], 'serverNow': '2026-10-14T10:00:00+07:00'},
        });
      }),
      baseUrl: Uri.parse('https://be.test/'),
      identity: () => const ConsultationIdentity(fixtures.patient, 'tok'),
    );
    final list = await repo.list(status: BookingStatus.confirmed, sort: 'createdAt');
    expect(list.items, isEmpty);
    await expectLater(
      repo.create(fixtures.pharmacist, '2026-10-16T09:00:00.000+07:00', ' Insulin ', ''),
      throwsA(isA<ConsultationFailure>().having((e) => e.code, 'code', 4101)),
    );
    expect(seen[0], 'GET /api/v1/bookings?status=CONFIRMED&sort=createdAt ');
    expect(jsonDecode(seen[1].split(' ').skip(2).join(' ')), {
      'pharmacistId': fixtures.pharmacist,
      'startsAt': '2026-10-16T09:00:00.000+07:00',
      'topic': 'Insulin',
      'requestNote': null,
    });
    // DFOI-495: tệp ghi chú đi cùng yêu cầu đặt lịch (lượt / 0₫).
    await expectLater(
      repo.createQuoted(fixtures.pharmacist, '2026-10-16T09:00:00.000+07:00', 'Insulin', null,
          priceVersion: 3, attachmentIds: ['f1', 'f2']),
      throwsA(isA<ConsultationFailure>()),
    );
    expect(jsonDecode(seen[2].split(' ').skip(2).join(' ')), {
      'pharmacistId': fixtures.pharmacist,
      'startsAt': '2026-10-16T09:00:00.000+07:00',
      'topic': 'Insulin',
      'requestNote': null,
      'priceVersion': 3,
      'attachmentIds': ['f1', 'f2'],
    });
    expect(bookingError(const ConsultationFailure(409, 4101)), 'Khung giờ này vừa có người đặt. Chọn khung khác.');
    expect(bookingTime(DateTime.parse('2026-10-15T02:00:00Z')), '09:00 15/10/2026');
  });

  testWidgets('S55 shows 8 days, dims days without slots and validates the topic before paying', (tester) async {
    final repo = FakeBookings()..fee = const ConsultationFee(feeVnd: 60000);
    await tester.pumpWidget(app('s55', const BookingPharmacist(fixtures.pharmacist, 'DS Hoàng Mai'),
        S55BookingForm(repository: repo, eligibility: HubEligibility())));
    await tester.pumpAndSettle();
    expect(repo.slotCalls, [fixtures.pharmacist]);
    for (var d = 14; d <= 21; d++) {
      expect(find.byKey(ValueKey('day-2026-10-$d')), findsOneWidget);
    }
    expect(find.text('DS Hoàng Mai'), findsOneWidget); // already prefixed: kept as is
    final avatar = tester.widget<Avatar>(find.byType(Avatar).first);
    expect(avatar.size, 72);
    expect(find.textContaining(' · '), findsNothing);
    // 15/10 không có khung: mờ và không bấm được.
    final dim = tester.widget<Opacity>(
        find.descendant(of: find.byKey(const ValueKey('day-2026-10-15')), matching: find.byType(Opacity)));
    expect(dim.opacity, lessThan(1));
    expect(find.text('11:00'), findsOneWidget);
    final slot = find.byKey(const ValueKey('slot-2026-10-14T11:00:00+07:00'));
    final label = find.text('11:00');
    expect(tester.getSize(slot).height, greaterThanOrEqualTo(48));
    expect(tester.getCenter(label).dx, closeTo(tester.getCenter(slot).dx, 0.1));
    expect(tester.getCenter(label).dy, closeTo(tester.getCenter(slot).dy, 0.1));

    await tester.tap(find.byKey(const ValueKey('day-2026-10-16')));
    await tester.pump();
    expect(find.text('11:00'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('slot-2026-10-16T09:00:00.000+07:00')));
    await tester.pump();

    // Chủ đề bắt buộc: chưa gõ thì nút mờ, gõ vào thì sáng.
    await tester.ensureVisible(find.text('Thanh toán 60.000₫'));
    expect(tester
            .widget<PrimaryButton>(
              find.ancestor(of: find.text('Thanh toán 60.000₫'), matching: find.byType(PrimaryButton)),
            )
            .onTap, isNull);
    await tester.tap(find.text('Thanh toán 60.000₫'));
    await tester.pump();
    expect(repo.creates, isEmpty);
    expect(find.text('Nhập chủ đề bạn muốn hỏi.'), findsNothing);
    await tester.enterText(find.byType(TextField).first, 'Insulin');
    await tester.pump();
    expect(tester
            .widget<PrimaryButton>(
              find.ancestor(of: find.text('Thanh toán 60.000₫'), matching: find.byType(PrimaryButton)),
            )
            .onTap, isNotNull);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('S55 with a call left books for free without checkout', (tester) async {
    final repo = FakeBookings()..fee = const ConsultationFee(feeVnd: 45000);
    await tester.pumpWidget(app('s55', const BookingPharmacist(fixtures.pharmacist, 'DS Hoàng Mai'),
        S55BookingForm(
          repository: repo,
          eligibility: HubEligibility(),
          quota: () async => CallQuota.fromJson({'source': 'GROUP_QUOTA', 'groupRemaining': 2}),
        )));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('slot-2026-10-14T11:00:00+07:00')));
    await tester.enterText(find.byType(TextField).first, 'Insulin');
    await tester.pump();
    const label = 'Đặt lịch · Dùng lượt gói';
    expect(find.text(label), findsOneWidget);
    expect(find.textContaining('Dùng lượt gói'), findsNWidgets(2)); // dòng thông tin + nút
    expect(find.byType(NoteAttachmentPicker), findsOneWidget); // DFOI-495: lịch bằng lượt cũng gửi kèm tệp
    expect(find.byKey(const ValueKey('s55-plan-hint')), findsNothing);
    await tester.ensureVisible(find.text(label));
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
    expect(repo.creates.single, (fixtures.pharmacist, '2026-10-14T11:00:00+07:00', 'Insulin', null));
    expect(repo.createdFiles.single, isEmpty);
    expect(find.text('Đã gửi yêu cầu đặt lịch · giữ 1 lượt'), findsOneWidget);
    expect(find.text('route s51 null'), findsOneWidget);
    expect(find.byType(ConsultationPaymentView), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('S55 4002 drops to paid and stays paid even if the re-read still says GROUP_QUOTA', (tester) async {
    final repo = FakeBookings()
      ..fee = const ConsultationFee(feeVnd: 45000)
      ..createFailure = const ConsultationFailure(403, 4002);
    await tester.pumpWidget(app('s55', const BookingPharmacist(fixtures.pharmacist, 'DS Hoàng Mai'),
        S55BookingForm(
          repository: repo,
          eligibility: HubEligibility(),
          checkout: _bookingCheckout(booked: false),
          quota: () async => CallQuota.fromJson({'source': 'GROUP_QUOTA', 'groupRemaining': 2}),
        )));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('slot-2026-10-14T11:00:00+07:00')));
    await tester.enterText(find.byType(TextField).first, 'Insulin');
    await tester.pump();
    const free = 'Đặt lịch · Dùng lượt gói';
    await tester.ensureVisible(find.text(free));
    await tester.tap(find.text(free));
    await tester.pumpAndSettle();
    expect(find.text('Bạn đã hết lượt gọi. Bấm lại để thanh toán.'), findsOneWidget);
    expect(find.text('Thanh toán 45.000₫'), findsOneWidget);
    expect(find.textContaining('Miễn phí'), findsNothing);
    expect(find.byType(NoteAttachmentPicker), findsOneWidget);
    expect(find.text('Thử lại'), findsNothing);
    await tester.ensureVisible(find.text('Thanh toán 45.000₫'));
    await tester.tap(find.text('Thanh toán 45.000₫'));
    await tester.pumpAndSettle();
    expect(find.byType(ConsultationPaymentView), findsOneWidget);
    expect(repo.creates, hasLength(1));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('S55 free create timing out says to check the bookings list', (tester) async {
    final repo = FakeBookings()
      ..fee = const ConsultationFee(feeVnd: 45000)
      ..createFailure = const ConsultationFailure(0, 0);
    await tester.pumpWidget(app('s55', const BookingPharmacist(fixtures.pharmacist, 'DS Hoàng Mai'),
        S55BookingForm(
          repository: repo,
          eligibility: HubEligibility(),
          quota: () async => CallQuota.fromJson({'source': 'GROUP_QUOTA', 'groupRemaining': 2}),
        )));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('slot-2026-10-14T11:00:00+07:00')));
    await tester.enterText(find.byType(TextField).first, 'Insulin');
    await tester.pump();
    await tester.ensureVisible(find.text('Đặt lịch · Dùng lượt gói'));
    await tester.tap(find.text('Đặt lịch · Dùng lượt gói'));
    await tester.pumpAndSettle();
    expect(find.text('Không rõ yêu cầu đã gửi được chưa. Kiểm tra Lịch hẹn của tôi trước khi đặt lại.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('S55 quota read failing shows the paid label and the picker', (tester) async {
    final repo = FakeBookings()..fee = const ConsultationFee(feeVnd: 45000);
    await tester.pumpWidget(app('s55', const BookingPharmacist(fixtures.pharmacist, 'DS Hoàng Mai'),
        S55BookingForm(
          repository: repo,
          eligibility: HubEligibility(),
          quota: () async => throw StateError('down'),
        )));
    await tester.pumpAndSettle();
    expect(find.text('Thanh toán 45.000₫'), findsOneWidget);
    expect(find.byType(NoteAttachmentPicker), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('S55 before the quota settles the button is disabled and no picker shows', (tester) async {
    final repo = FakeBookings()..fee = const ConsultationFee(feeVnd: 45000);
    final never = Completer<CallQuota>();
    await tester.pumpWidget(app('s55', const BookingPharmacist(fixtures.pharmacist, 'DS Hoàng Mai'),
        S55BookingForm(repository: repo, eligibility: HubEligibility(), quota: () => never.future)));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Insulin');
    await tester.pump();
    expect(find.byType(NoteAttachmentPicker), findsNothing);
    expect(find.text('Đang tải…'), findsOneWidget);
    expect(tester.widget<PrimaryButton>(find.ancestor(of: find.text('Đang tải…'), matching: find.byType(PrimaryButton))).onTap, isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('S55 with no calls shows the price', (tester) async {
    final repo = FakeBookings()..fee = const ConsultationFee(feeVnd: 45000);
    await tester.pumpWidget(app('s55', const BookingPharmacist(fixtures.pharmacist, 'DS Hoàng Mai'),
        S55BookingForm(
          repository: repo,
          eligibility: HubEligibility(),
          quota: () async => CallQuota.fromJson({'source': 'NONE'}),
        )));
    await tester.pumpAndSettle();
    expect(find.textContaining('Thanh toán'), findsOneWidget);
    expect(find.textContaining('Miễn phí'), findsNothing);
    expect(find.byKey(const ValueKey('s55-plan-hint')), findsOneWidget);
  });

  testWidgets('S55 without a price disables the button and never opens the pay screen', (tester) async {
    final repo = FakeBookings();
    await tester.pumpWidget(app('s55', const BookingPharmacist(fixtures.pharmacist, 'DS Hoàng Mai'),
        S55BookingForm(repository: repo, eligibility: HubEligibility())));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('slot-2026-10-14T11:00:00+07:00')));
    await tester.enterText(find.byType(TextField).first, 'Insulin');
    await tester.ensureVisible(find.text('Dược sĩ chưa có giá'));
    await tester.tap(find.text('Dược sĩ chưa có giá'));
    await tester.pumpAndSettle();
    expect(find.byType(ConsultationPaymentView), findsNothing);
    expect(repo.created, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('S55 after a PAID checkout with a booking toasts and routes to S51', (tester) async {
    final repo = await _pumpPaying(tester, booked: true);
    await tester.pump(const Duration(seconds: 3)); // nhịp hỏi trạng thái đầu tiên
    await tester.pumpAndSettle();
    expect(find.text('route s51 null'), findsOneWidget);
    expect(find.text('Đã thanh toán và gửi yêu cầu đặt lịch'), findsOneWidget);
    expect(repo.created, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('S55 checkout 409/4101: "Chọn khung giờ khác" reloads the slots', (tester) async {
    final repo = await _pumpPaying(tester, booked: false);
    await tester.pumpAndSettle();
    expect(repo.slotCalls, hasLength(1));
    await tester.ensureVisible(find.text('Chọn khung giờ khác'));
    await tester.tap(find.text('Chọn khung giờ khác'));
    await tester.pumpAndSettle();
    expect(repo.slotCalls, hasLength(2));
    expect(find.byType(ConsultationPaymentView), findsNothing);
    expect(repo.created, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('S51 offers "Vào phiên" only when canJoin, joins and opens the patient chat', (tester) async {
    final repo = FakeBookings()
      ..items = [
        booking(BookingStatus.confirmed, canJoin: true),
        booking(BookingStatus.requested, id: '66666666-6666-6666-6666-666666666666'),
        booking(BookingStatus.rejected, reason: 'Trùng lịch', id: '77777777-7777-7777-7777-777777777777'),
      ];
    final consultations = fixtures.FakeConsultations()
      ..value = fixtures.detail(ConsultationStatus.active);
    await tester.pumpWidget(app('s51', null, S51Bookings(repository: repo, consultations: consultations,
      workspace: ConsultationApi(client: MockClient((_) async => json([])), accessToken: () => 'tok'))));
    await tester.pumpAndSettle();
    expect(find.text('Vào phiên'), findsOneWidget);
    expect(find.text('Đã xác nhận'), findsOneWidget);
    expect(find.text('Chờ xác nhận'), findsOneWidget);
    expect(find.text('Bị từ chối'), findsNothing);

    await tester.tap(find.text('Lịch sử'));
    await tester.pump();
    expect(find.text('Bị từ chối'), findsOneWidget);
    expect(find.text('Lý do: Trùng lịch'), findsOneWidget);
    expect(find.text('Vào phiên'), findsNothing);

    await tester.tap(find.text('Sắp tới'));
    await tester.pump();
    await tester.tap(find.text('Vào phiên'));
    await tester.pumpAndSettle();
    expect(repo.joins, [bookingId]);
    expect(find.text('route $consultationChatRoute ${fixtures.session}'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('S51 history opens for the customer and retains their own completed session', (tester) async {
    final consultations = fixtures.FakeConsultations()
      ..value = fixtures.detail(ConsultationStatus.completed);
    final completed = {
      'id': fixtures.session,
      'patientId': fixtures.patient,
      'pharmacistName': 'Dược sĩ lịch sử',
      'status': 'COMPLETED',
      'topic': 'Tư vấn cũ',
      'acceptedAt': '2026-10-13T20:30:00Z',
    };
    await tester.pumpWidget(app('s51', null, S51Bookings(
      showHistory: true,
      repository: FakeBookings()..items = [],
      consultations: consultations,
      workspace: ConsultationApi(
        client: MockClient((_) async => json([
          completed,
          {...completed, 'patientId': 'other', 'pharmacistName': 'Phiên khác'},
        ])),
        accessToken: () => 'tok',
      ),
    )));
    await tester.pumpAndSettle();
    expect(find.text('Lịch sử tư vấn'), findsOneWidget);
    expect(find.text('Dược sĩ lịch sử'), findsOneWidget);
    expect(find.text('Phiên khác'), findsNothing);
    await tester.tap(find.text('Xem phiên tư vấn'));
    await tester.pumpAndSettle();
    expect(find.text('route $consultationChatRoute ${fixtures.session}'), findsOneWidget);
  });

  testWidgets('p46 tabs and sort toggle map to status and sort queries', (tester) async {
    final repo = FakeBookings();
    await tester.pumpWidget(app('p46', null, P46Appointments(repository: repo)));
    await tester.pumpAndSettle();
    expect(repo.lists, [(BookingStatus.requested, 'startsAt')]);
    expect(find.text('1 chờ duyệt'), findsOneWidget);
    expect(find.text('Nguyễn Thị Lan'), findsOneWidget);
    expect(find.text('Liều dùng Insulin'), findsOneWidget);

    repo.lists.clear();
    await tester.tap(find.text('Đã xác nhận'));
    await tester.pumpAndSettle();
    expect(repo.lists, [(BookingStatus.confirmed, 'startsAt'), (BookingStatus.requested, 'startsAt')]);

    repo.lists.clear();
    await tester.tap(find.byTooltip('Sắp xếp lịch hẹn'));
    await tester.pumpAndSettle();
    final sortOptions = tester.widgetList<CheckedPopupMenuItem<String>>(
      find.byType(CheckedPopupMenuItem<String>),
    );
    expect(sortOptions.singleWhere((item) => item.checked).value, 'startsAt');
    await tester.tap(find.byWidget(sortOptions.singleWhere((item) => item.value == 'createdAt')));
    await tester.pumpAndSettle();
    expect(repo.lists.first, (BookingStatus.confirmed, 'createdAt'));

    repo.lists.clear();
    await tester.tap(find.text('Đã đóng'));
    await tester.pumpAndSettle();
    // Đã đóng: mọi trạng thái rồi lọc REJECTED/EXPIRED/CANCELLED ở máy.
    expect(repo.lists.first, (null, 'createdAt'));
    expect(find.text('Chưa có lịch hẹn đã đóng.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('p47 accepts a request and reloads it', (tester) async {
    final repo = FakeBookings();
    await tester.pumpWidget(app('p47', bookingId, P47BookingRequest(repository: repo)));
    await tester.pumpAndSettle();
    expect(find.text('Liều dùng Insulin'), findsOneWidget);
    expect(find.text('Xác nhận'), findsOneWidget);
    await tester.tap(find.text('Xác nhận'));
    await tester.pumpAndSettle();
    expect(repo.accepts, 1);
    expect(repo.details, 2);
    expect(find.text('Xác nhận'), findsNothing);
    expect(find.text('Đã xác nhận'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('p47 rejects with a reason; 4103 reloads with the processed message', (tester) async {
    final repo = FakeBookings();
    await tester.pumpWidget(app('p47', bookingId, P47BookingRequest(repository: repo)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Từ chối'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('reject-reason')), 'Trùng lịch');
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Từ chối')));
    await tester.pumpAndSettle();
    expect(repo.rejects, [(bookingId, 'Trùng lịch')]);
    expect(repo.details, 2);
    expect(find.text('Lý do từ chối: Trùng lịch'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());

    final stale = FakeBookings()..acceptFailure = const ConsultationFailure(409, 4103);
    await tester.pumpWidget(app('p47', bookingId, P47BookingRequest(repository: stale)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xác nhận'));
    await tester.pumpAndSettle();
    expect(stale.details, 2);
    expect(find.text('Yêu cầu này đã hết hạn hoặc đã được xử lý.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  test('booking pushes open p47 for the pharmacist and S51 for the patient', () {
    final requested = serverPushPayload({'type': bookingRequestedPush, 'bookingId': bookingId});
    expect(requested, '$bookingRequestedPush:$bookingId');
    expect(isServerPushPayload(requested), isTrue);
    expect(bookingPushDestination(requested), (pharmacist: true, route: 'p47', bookingId: bookingId));
    expect(bookingPushDestination(bookingRequestedPush), (pharmacist: true, route: 'p46', bookingId: null));
    for (final type in ['BOOKING_CONFIRMED', 'BOOKING_REJECTED', 'BOOKING_EXPIRED']) {
      final payload = serverPushPayload({'type': type, 'bookingId': bookingId});
      expect(isServerPushPayload(payload), isTrue);
      expect(bookingPushDestination(payload), (pharmacist: false, route: 's51', bookingId: null));
    }
    expect(bookingPushDestination(familyInvitePush), isNull);
    expect(bookingPushDestination('dose_12'), isNull);
    expect(serverPushPayload({'type': familyInvitePush}), familyInvitePush);
  });

  test('BOOKING_CANCELLED opens p47 in pharmacist mode and S51 otherwise', () {
    final payload = serverPushPayload({'type': bookingCancelledPush, 'bookingId': bookingId});
    expect(isServerPushPayload(payload), isTrue);
    expect(bookingPushDestination(payload, pharmacistMode: true), (pharmacist: true, route: 'p47', bookingId: bookingId));
    expect(bookingPushDestination(payload), (pharmacist: false, route: 's51', bookingId: null));
    for (final type in subscriptionPushes) {
      expect(isServerPushPayload(serverPushPayload({'type': type})), isTrue);
    }
  });

  test('BOOKING_CANCELLED routes by role when present, by pharmacistMode otherwise', () {
    final pharmacist = serverPushPayload({'type': bookingCancelledPush, 'bookingId': bookingId, 'role': 'PHARMACIST'});
    final patient = serverPushPayload({'type': bookingCancelledPush, 'bookingId': bookingId, 'role': 'PATIENT'});
    expect(pharmacist, '$bookingCancelledPush:$bookingId:PHARMACIST');
    expect(isServerPushPayload(pharmacist) && isServerPushPayload(patient), isTrue);
    for (final mode in [false, true]) {
      expect(bookingPushDestination(pharmacist, pharmacistMode: mode), (pharmacist: true, route: 'p47', bookingId: bookingId));
      expect(bookingPushDestination(patient, pharmacistMode: mode), (pharmacist: false, route: 's51', bookingId: null));
    }
    final old = serverPushPayload({'type': bookingCancelledPush, 'bookingId': bookingId});
    expect(old, '$bookingCancelledPush:$bookingId');
    expect(bookingPushDestination(old, pharmacistMode: true), (pharmacist: true, route: 'p47', bookingId: bookingId));
    expect(bookingPushDestination(old), (pharmacist: false, route: 's51', bookingId: null));
    expect(bookingPushDestination(bookingCancelledPush, pharmacistMode: true), (pharmacist: true, route: 'p46', bookingId: null));
    expect(bookingPushDestination('$bookingCancelledPush::PHARMACIST'), (pharmacist: true, route: 'p46', bookingId: null));
  });
}
