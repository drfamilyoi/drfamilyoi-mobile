// DFOI-232 · Lịch hẹn: client /api/v1/bookings, S55, S51, p46, p47 và push lịch hẹn.
import 'dart:async';
import 'dart:convert';

import 'package:drfamilyoi_mobile_pharmacist/features/auth/push_notification_service.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/booking_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/call_quota.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_attachments.dart' show NoteAttachmentPicker;
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_checkout_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_models.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_repository.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_routing.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/notifications/inbox_view.dart' show NotificationBell;
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/bookings.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart' show PrimaryButton, scaffoldMessengerKey;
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
        {bool canJoin = false, String? reason, String id = bookingId, String? sessionStatus, DateTime? endsAt}) =>
    Booking(
      id: id,
      role: 'PATIENT',
      patientId: fixtures.patient,
      patientName: 'Nguyễn Thị Lan',
      pharmacistId: fixtures.pharmacist,
      pharmacistName: 'DS Hoàng Mai',
      topic: 'Liều dùng Insulin',
      requestNote: 'Đang dùng Metformin',
      rejectReason: reason,
      sessionId: canJoin ? fixtures.session : null,
      sessionStatus: sessionStatus,
      status: status,
      startsAt: DateTime.parse('2026-10-15T09:00:00+07:00'),
      endsAt: endsAt ?? DateTime.parse('2026-10-15T09:30:00+07:00'),
      createdAt: DateTime.parse('2026-10-14T08:00:00+07:00'),
      expiresAt: DateTime.parse('2026-10-15T08:00:00+07:00'),
      canJoin: canJoin,
    );

BookingSlot slot(String startsAt) => BookingSlot(
      startsAt,
      DateTime.parse(startsAt),
      DateTime.parse(startsAt).add(const Duration(minutes: 30)),
    );

class FakeBookings implements BookingRepository {
  final slotCalls = <String>[];
  final creates = <(String, String, String, String?)>[];
  final lists = <(BookingStatus?, String)>[];
  final joins = <String>[];
  final rejects = <(String, String?)>[];
  int accepts = 0, details = 0;
  ConsultationFailure? createFailure, acceptFailure;
  ConsultationFee? fee;
  Map<String, List<BookingSlot>>? days;
  final created = <String>[];
  Booking current = booking(BookingStatus.requested);
  List<Booking> items = [booking(BookingStatus.requested)];

  @override
  Future<BookingSlots> slots(String pharmacistId) async {
    slotCalls.add(pharmacistId);
    return BookingSlots(30, days ?? {
      '2026-10-14': [slot('2026-10-14T11:00:00+07:00'), slot('2026-10-14T11:30:00+07:00')],
      '2026-10-16': [slot('2026-10-16T09:00:00.000+07:00')],
    }, serverNow, fee);
  }

  @override
  Future<Booking> create(String pharmacistId, String startsAt, String topic, String? note) async {
    creates.add((pharmacistId, startsAt, topic, note));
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
    expect(bookingError(const ConsultationFailure(409, 4101)), 'Khung giờ này vừa có người đặt. Chọn khung khác.');
    expect(bookingTime(DateTime.parse('2026-10-15T02:00:00Z')), '09:00 15/10/2026');
  });

  testWidgets('S55 shows 7 days, dims days without slots and validates the topic before paying', (tester) async {
    final repo = FakeBookings()..fee = const ConsultationFee(feeVnd: 60000);
    await tester.pumpWidget(app('s55', const BookingPharmacist(fixtures.pharmacist, 'DS Hoàng Mai'),
        S55BookingForm(repository: repo, eligibility: HubEligibility())));
    await tester.pumpAndSettle();
    expect(repo.slotCalls, [fixtures.pharmacist]);
    for (var d = 14; d <= 20; d++) {
      expect(find.byKey(ValueKey('day-2026-10-$d')), findsOneWidget);
    }
    // 15/10 không có khung: mờ và không bấm được.
    final dim = tester.widget<Opacity>(
        find.descendant(of: find.byKey(const ValueKey('day-2026-10-15')), matching: find.byType(Opacity)));
    expect(dim.opacity, lessThan(1));
    expect(find.text('11:00'), findsOneWidget);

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
          quota: () async => CallQuota.fromJson({'source': 'TRIAL', 'trialRemaining': 2}),
        )));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('slot-2026-10-14T11:00:00+07:00')));
    await tester.enterText(find.byType(TextField).first, 'Insulin');
    await tester.pump();
    const label = 'Đặt lịch · Miễn phí (trừ 1 lượt)';
    expect(find.text(label), findsOneWidget);
    expect(find.textContaining('Miễn phí (trừ 1 lượt)'), findsNWidgets(2)); // dòng thông tin + nút
    expect(find.byType(NoteAttachmentPicker), findsNothing);
    expect(find.byKey(const ValueKey('s55-plan-hint')), findsNothing);
    await tester.ensureVisible(find.text(label));
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
    expect(repo.creates.single, (fixtures.pharmacist, '2026-10-14T11:00:00+07:00', 'Insulin', null));
    expect(find.text('Đã gửi yêu cầu đặt lịch · trừ 1 lượt'), findsOneWidget);
    expect(find.text('route s51 null'), findsOneWidget);
    expect(find.byType(ConsultationPaymentView), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('S55 4002 drops to paid and stays paid even if the re-read still says TRIAL', (tester) async {
    final repo = FakeBookings()
      ..fee = const ConsultationFee(feeVnd: 45000)
      ..createFailure = const ConsultationFailure(403, 4002);
    await tester.pumpWidget(app('s55', const BookingPharmacist(fixtures.pharmacist, 'DS Hoàng Mai'),
        S55BookingForm(
          repository: repo,
          eligibility: HubEligibility(),
          checkout: _bookingCheckout(booked: false),
          quota: () async => CallQuota.fromJson({'source': 'TRIAL', 'trialRemaining': 2}),
        )));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('slot-2026-10-14T11:00:00+07:00')));
    await tester.enterText(find.byType(TextField).first, 'Insulin');
    await tester.pump();
    const free = 'Đặt lịch · Miễn phí (trừ 1 lượt)';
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
          quota: () async => CallQuota.fromJson({'source': 'TRIAL', 'trialRemaining': 2}),
        )));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('slot-2026-10-14T11:00:00+07:00')));
    await tester.enterText(find.byType(TextField).first, 'Insulin');
    await tester.pump();
    await tester.ensureVisible(find.text('Đặt lịch · Miễn phí (trừ 1 lượt)'));
    await tester.tap(find.text('Đặt lịch · Miễn phí (trừ 1 lượt)'));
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

  testWidgets('p46 tabs and sort toggle map to status and sort queries', (tester) async {
    final repo = FakeBookings();
    await tester.pumpWidget(app('p46', null, P46Appointments(repository: repo)));
    await tester.pumpAndSettle();
    expect(repo.lists, [(BookingStatus.requested, 'startsAt')]);
    expect(find.text('1 chờ duyệt'), findsOneWidget);
    expect(find.text('Nguyễn Thị Lan · Liều dùng Insulin'), findsOneWidget);

    repo.lists.clear();
    await tester.tap(find.text('Đã xác nhận'));
    await tester.pumpAndSettle();
    expect(repo.lists, [(BookingStatus.confirmed, 'startsAt'), (BookingStatus.requested, 'startsAt')]);

    repo.lists.clear();
    await tester.tap(find.text('Theo giờ gửi'));
    await tester.pumpAndSettle();
    expect(repo.lists.first, (BookingStatus.confirmed, 'createdAt'));

    repo.lists.clear();
    await tester.tap(find.text('Đã đóng'));
    await tester.pumpAndSettle();
    // Đã đóng: mọi trạng thái rồi lọc REJECTED/EXPIRED/CANCELLED ở máy.
    expect(repo.lists.first, (null, 'createdAt'));
    expect(find.text('Chưa có lịch hẹn đã đóng.'), findsOneWidget);
    expect(find.byType(NotificationBell), findsOneWidget);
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

  test('bookingFinished: completed session, or past the end with no live session', () {
    final now = serverNow;
    expect(bookingFinished(booking(BookingStatus.confirmed), now), isFalse); // ends 15/10
    expect(bookingFinished(booking(BookingStatus.confirmed, canJoin: true, sessionStatus: 'COMPLETED'), now), isTrue);
    final past = DateTime.parse('2026-10-14T09:30:00+07:00');
    expect(bookingFinished(booking(BookingStatus.confirmed, endsAt: past), now), isTrue);
    expect(bookingFinished(booking(BookingStatus.confirmed, canJoin: true, sessionStatus: 'ACTIVE', endsAt: past), now),
        isFalse);
    expect(bookingFinished(booking(BookingStatus.rejected, endsAt: past), now), isFalse);
    expect(Booking.fromJson({
      'id': bookingId, 'role': 'PHARMACIST', 'patientId': fixtures.patient, 'pharmacistId': fixtures.pharmacist,
      'topic': 'x', 'status': 'CONFIRMED', 'startsAt': '2026-10-15T02:00:00Z', 'endsAt': '2026-10-15T02:30:00Z',
      'createdAt': '2026-10-14T01:00:00Z', 'expiresAt': '2026-10-15T01:00:00Z', 'sessionStatus': 'COMPLETED',
    }).sessionStatus, 'COMPLETED');
  });

  testWidgets('p46: finished confirmed bookings leave "Đã xác nhận" and show in "Đã đóng"', (tester) async {
    final repo = FakeBookings()
      ..items = [
        booking(BookingStatus.confirmed, id: 'b-up'),
        booking(BookingStatus.confirmed, id: 'b-done', canJoin: true, sessionStatus: 'COMPLETED'),
        booking(BookingStatus.confirmed, id: 'b-past', endsAt: DateTime.parse('2026-10-14T09:30:00+07:00')),
      ];
    await tester.pumpWidget(app('p46', null, P46Appointments(repository: repo)));
    await tester.pumpAndSettle();
    const row = 'Nguyễn Thị Lan · Liều dùng Insulin';

    await tester.tap(find.text('Đã xác nhận'));
    await tester.pumpAndSettle();
    expect(find.text(row), findsOneWidget); // only b-up

    await tester.tap(find.text('Đã đóng'));
    await tester.pumpAndSettle();
    expect(find.text(row), findsNWidgets(2));
    expect(find.text('Đã hoàn thành'), findsOneWidget);
    expect(find.text('Đã qua giờ hẹn'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('S55 lays free slots out 4 per row with the hour centred in the pill', (tester) async {
    final repo = FakeBookings()
      ..fee = const ConsultationFee(feeVnd: 60000)
      ..days = {
        '2026-10-14': [
          for (final h in ['11:00', '11:30', '12:00', '12:30', '13:00']) slot('2026-10-14T$h:00+07:00'),
        ],
      };
    await tester.pumpWidget(app('s55', const BookingPharmacist(fixtures.pharmacist, 'DS Hoàng Mai'),
        S55BookingForm(repository: repo, eligibility: HubEligibility())));
    await tester.pumpAndSettle();
    Rect pill(String h) => tester.getRect(find.byKey(ValueKey('slot-2026-10-14T$h:00+07:00')));
    final first = pill('11:00');
    for (final h in ['11:30', '12:00', '12:30']) {
      expect(pill(h).top, first.top, reason: '$h shares the first row');
    }
    expect(pill('13:00').top, greaterThan(first.top), reason: 'the 5th slot wraps');
    expect((tester.getCenter(find.text('11:00')).dx - first.center.dx).abs(), lessThan(1));
    await tester.pumpWidget(const SizedBox());
  });
}
