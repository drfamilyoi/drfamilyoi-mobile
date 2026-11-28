import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_controller.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_models.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_repository.dart';
import 'consultation_test.dart' as fixture;
import 'hub_fakes.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/consultation/consultation_hub.dart';

class RankedFake extends fixture.FakeConsultations {
  final cursors = <String?>[];
  bool failDirectory = false;
  @override
  Future<ConsultationPage<ConsultationPharmacist>> directory({String? afterId}) async {
    cursors.add(afterId);
    if (failDirectory) throw const ConsultationFailure(410, 4401);
    final p = ConsultationPharmacist(
      id: afterId == 'next' ? 'a' : 'z',
      name: 'DS',
      specialties: [],
      rating: 0,
      ratingCount: 0,
      onDuty: true,
    );
    return ConsultationPage(
      [p],
      null,
      fixture.now,
      nextCursor: afterId == 'next' ? null : 'next',
      snapshotCursor: 'start',
    );
  }
}

void main() {
  testWidgets('customer cards preserve server order and zero-review label', (tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await tester.pumpWidget(
      MaterialApp(
        home: S31ConsultationDirectory(
          repository: RankedFake(),
          bookings: HubBookings(),
          eligibility: HubEligibility(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final first = tester.getTopLeft(find.byKey(const ValueKey('pharmacist-z')));
    final second = tester.getTopLeft(find.byKey(const ValueKey('pharmacist-a')));
    expect(first.dy < second.dy || (first.dy == second.dy && first.dx < second.dx), isTrue);
    expect(find.text('Mới'), findsNWidgets(2));
    await tester.pumpWidget(const SizedBox());
  });
  test('old directory response cannot silently bypass ranked rollout', () async {
    final repo = HttpConsultationRepository(
      baseUrl: Uri.parse('https://test.invalid'),
      identity: () => const ConsultationIdentity(fixture.patient, 'test'),
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'code': 0,
            'data': {'items': [], 'nextAfterId': null, 'serverNow': fixture.now.toIso8601String()},
          }),
          200,
        ),
      ),
    );
    await expectLater(repo.directory(), throwsA(isA<ConsultationFailure>().having((e) => e.code, 'code', 4008)));
  });
  test('directory opts into ranking with opaque cursor; sessions retain UUID afterId', () async {
    final urls = <Uri>[];
    final repo = HttpConsultationRepository(
      baseUrl: Uri.parse('https://test.invalid'),
      identity: () => const ConsultationIdentity(fixture.patient, 'test'),
      client: MockClient((r) async {
        urls.add(r.url);
        return http.Response(
          jsonEncode({
            'code': 0,
            'data': {
              'items': [],
              'nextCursor': 'opaque-next',
              'snapshotCursor': 'start',
              'nextAfterId': fixture.session,
              'serverNow': fixture.now.toIso8601String(),
            },
          }),
          200,
        );
      }),
    );
    final p = await repo.directory(afterId: 'opaque-current');
    expect(urls.single.queryParameters, {'limit': '100', 'ranking': 'ranked-v1', 'cursor': 'opaque-current'});
    expect(p.nextCursor, 'opaque-next');
    expect(p.nextAfterId, isNull);
    await repo.sessions(afterId: fixture.session);
    expect(urls.last.queryParameters, {'limit': '100', 'afterId': fixture.session});
  });
  test('controller drains ranked pages in server order and automatic reads reuse the browse', () async {
    final repo = RankedFake();
    final controller = ConsultationController(repo);
    await controller.refresh();
    expect(controller.pharmacists.map((p) => p.id), ['z', 'a']);
    expect(repo.cursors, [null, 'next']);
    repo.cursors.clear();
    await controller.refresh(refreshDirectory: false);
    expect(repo.cursors, ['start', 'next']);
    repo.cursors.clear();
    await controller.refresh();
    expect(repo.cursors, [null, 'next']);
    controller.dispose();
  });
  test('typed expiry preserves working session data and requires explicit refresh', () async {
    final repo = RankedFake();
    final controller = ConsultationController(repo);
    await controller.refresh();
    repo.failDirectory = true;
    await controller.refresh(refreshDirectory: false);
    expect(controller.directoryError?.code, 4401);
    expect(controller.directoryError?.message, contains('hết hạn'));
    expect(controller.requests.single.id, fixture.session);
    repo.failDirectory = false;
    await controller.refresh();
    expect(controller.directoryError, isNull);
    controller.dispose();
  });
}
