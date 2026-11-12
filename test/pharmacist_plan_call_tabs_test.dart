// Yêu cầu "Gọi dược sĩ ngay" / "Tư vấn miễn phí" hiện trên tab Hàng đợi (p17) và Ca trực (p11) trong vài giây,
// không phải mở p15 hay kéo làm mới.
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/plan_call_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/pharmacist_repo.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/consult_requests.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/consultation_queue.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/duty.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/earnings_repo.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/tab_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'consultation_queue_test.dart' as f;

class _Inbox implements PlanCallApi {
  List<PlanCallPendingItem> items = [];
  int reads = 0;
  @override
  Future<List<PlanCallPendingItem>> pending() async {
    reads++;
    return items;
  }

  @override
  Future<PlanCallRequest> create({String? pharmacistId, PlanRequestNote? note}) => throw UnimplementedError();
  @override
  Future<PlanCallRequest> detail(String id) => throw UnimplementedError();
  @override
  Future<PlanCallRequest> cancel(String id) => throw UnimplementedError();
  @override
  Future<PlanCallAcceptance> accept(String id) => throw UnimplementedError();
  @override
  Future<void> reject(String id) async {}
}

const _lan = PlanCallPendingItem(id: 'r1', patientName: 'Lan', topic: 'Tương tác thuốc');

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  testWidgets('p17: one "Yêu cầu tư vấn (N)" row counts plan requests within 5 s, no separate section', (t) async {
    final api = _Inbox();
    await t.pumpWidget(MaterialApp(home: P17CallQueue(repository: f.FakeQueue()..records = [], planCalls: api)));
    await t.pump();
    expect(find.text('Yêu cầu tư vấn (0)'), findsOneWidget);
    expect(find.textContaining(RegExp('gọi theo gói', caseSensitive: false)), findsNothing);
    api.items = [_lan];
    await t.pump(const Duration(seconds: 5));
    await t.pump();
    expect(find.text('Yêu cầu tư vấn (1)'), findsOneWidget);
    expect(find.text('Tương tác thuốc'), findsNothing); // thẻ nằm ở p15
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('p11: on duty the "Yêu cầu tư vấn" button counts plan requests within 5 s; off duty never polls', (t) async {
    t.view.physicalSize = const Size(390, 1600);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    final api = _Inbox();
    Future<void> open(bool onDuty) => t.pumpWidget(MaterialApp(
          builder: (c, child) =>
              MediaQuery(data: MediaQuery.of(c).copyWith(disableAnimations: true), child: child!),
          home: P11DutyConsole(
            key: ValueKey(onDuty),
            load: () async => PharmProfile(fullName: 'DS Test', licenceNumber: '01', onDuty: onDuty),
            save: (_) async {},
            loadPending: () async => (0, false),
            planCalls: api,
          ),
        ));

    await open(false);
    await t.pump();
    await t.pump(const Duration(seconds: 10));
    expect(api.reads, 0);

    await open(true);
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('XEM YÊU CẦU TƯ VẤN'), findsNothing);
    api.items = [_lan];
    await t.pump(const Duration(seconds: 5));
    await t.pump();
    expect(find.text('XEM YÊU CẦU TƯ VẤN · 1 ĐANG CHỜ...'), findsOneWidget);
    expect(find.textContaining(RegExp('gọi theo gói', caseSensitive: false)), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('p11: duty status and header numbers reload every 5 s (no 30 s wait)', (t) async {
    t.view.physicalSize = const Size(390, 1600);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    var profiles = 0, numbers = 0;
    await t.pumpWidget(MaterialApp(
      builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(disableAnimations: true), child: child!),
      home: PharmacistTabActivity(
        active: true,
        child: P11DutyConsole(
          load: () async {
            profiles++;
            return PharmProfile(fullName: 'DS Test', licenceNumber: '01', onDuty: true);
          },
          save: (_) async {},
          loadNumbers: () async {
            numbers++;
            return const DutyNumbers([], null);
          },
          loadPending: () async => (0, false),
          planCalls: _Inbox(),
        ),
      ),
    ));
    await t.pump();
    final p0 = profiles, n0 = numbers;
    await t.pump(const Duration(seconds: 5));
    await t.pump();
    expect(profiles, greaterThan(p0));
    expect(numbers, greaterThan(n0));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('p15: plan requests sit in the one "Đang chờ" list with the same card, no "Gọi theo gói" section', (t) async {
    final api = _Inbox()..items = [_lan];
    await t.pumpWidget(MaterialApp(home: P15ConsultationQueue(repository: f.FakeQueue()..records = [], planCalls: api)));
    await t.pump();
    await t.pump();
    expect(find.text('ĐANG CHỜ'), findsOneWidget);
    expect(find.textContaining(RegExp('gọi theo gói', caseSensitive: false)), findsNothing);
    expect(find.text('Tương tác thuốc'), findsOneWidget);
    expect(find.text('Không có yêu cầu đang chờ.'), findsNothing);
    api.items = [];
    await t.pump(const Duration(seconds: 5));
    await t.pump();
    expect(find.text('Không có yêu cầu đang chờ.'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
}
