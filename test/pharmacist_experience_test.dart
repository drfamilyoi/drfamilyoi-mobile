import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_models.dart';
import 'dfoi_297_test.dart' as hub;
import 'consultation_test.dart' as f;

class ExperienceDirectory extends hub.HubRepository {
  final int? years;
  ExperienceDirectory(this.years);
  @override
  Future<ConsultationPage<ConsultationPharmacist>> directory({
    String? afterId,
  }) async => ConsultationPage(
    [
      ConsultationPharmacist(
        id: f.pharmacist,
        name: 'DS Test',
        specialties: ['Dược lâm sàng'],
        rating: 4.5,
        ratingCount: 2,
        onDuty: true,
        yearsExperience: years,
      ),
    ],
    null,
    f.now,
  );
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  test(
    'directory parses known/zero/missing experience without inventing years',
    () {
      final payload = <String, dynamic>{
        'id': f.pharmacist,
        'name': 'DS Test',
        'specialties': <String>[],
        'rating': 4.5,
        'ratingCount': 2,
        'onDuty': true,
      };
      expect(ConsultationPharmacist.fromJson(payload).yearsExperience, isNull);
      payload['yearsExperience'] = 6;
      expect(ConsultationPharmacist.fromJson(payload).yearsExperience, 6);
      payload['yearsExperience'] = 0;
      expect(ConsultationPharmacist.fromJson(payload).yearsExperience, 0);
      payload['yearsExperience'] = null;
      expect(ConsultationPharmacist.fromJson(payload).yearsExperience, isNull);
    },
  );
  for (final (years, label) in <(int?, String)>[
    (6, '6 năm kinh nghiệm'),
    (0, 'Dưới 1 năm kinh nghiệm'),
    (null, 'Chưa cập nhật kinh nghiệm'),
  ]) {
    testWidgets('pharmacist card displays $label alongside specialty/rating', (
      t,
    ) async {
      t.view.physicalSize = const Size(360, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await hub.start(t, ExperienceDirectory(years));
      final card = find.byKey(const ValueKey('pharmacist-${f.pharmacist}'));
      await t.ensureVisible(card);
      expect(
        find.descendant(of: card, matching: find.text(label)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: card, matching: find.text('4.5 · 2 đánh giá')),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
      await hub.stop(t);
    });
  }
}
