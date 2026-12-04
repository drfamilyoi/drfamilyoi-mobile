import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_models.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_start_notice.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

final now = DateTime.utc(2026, 12, 4, 3, 40);
ConsultationSession s({
  String id = 's1',
  ConsultationStatus status = ConsultationStatus.active,
  DateTime? acceptedAt,
  bool autoVoice = false,
}) => ConsultationSession(
  id: id,
  patientId: 'u1',
  pharmacistId: 'p1',
  patientName: 'Nguyễn Văn A',
  pharmacistName: 'Hoàng Mai',
  topic: 'Liều dùng',
  status: status,
  createdAt: now,
  expiresAt: now,
  acceptedAt: acceptedAt ?? now.subtract(const Duration(seconds: 20)),
  autoVoice: autoVoice,
);

void main() {
  setUp(resetConsultationStartNotices);
  GoogleFonts.config.allowRuntimeFetching = false;

  test('only fresh, active, non-auto-call sessions are announced', () {
    expect(shouldAnnounceStart(s(), now), isTrue);
    expect(shouldAnnounceStart(s(status: ConsultationStatus.completed), now), isFalse);
    expect(shouldAnnounceStart(s(autoVoice: true), now), isFalse);
    expect(shouldAnnounceStart(s(acceptedAt: now.subtract(const Duration(minutes: 4))), now), isFalse);
  });

  testWidgets('patient and pharmacist each see who they are with, once', (t) async {
    late BuildContext ctx;
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) {
      ctx = c;
      return const SizedBox();
    })));
    announceConsultationStart(ctx, s(), asPharmacist: false);
    await t.pumpAndSettle();
    expect(find.text('Bạn đang trong phiên tư vấn'), findsOneWidget);
    expect(find.text('Bạn đang được DS. Hoàng Mai tư vấn.'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('consultation-start-ok')));
    await t.pumpAndSettle();
    expect(shouldAnnounceStart(s(), now), isFalse);

    announceConsultationStart(ctx, s(id: 's2'), asPharmacist: true);
    await t.pumpAndSettle();
    expect(find.text('Bạn đang tư vấn cho BN. Nguyễn Văn A.'), findsOneWidget);
  });
}
