import 'package:drfamilyoi_mobile_pharmacist/data/models/daily_tips_model.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/ai/medication_check.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_attention.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/rx/medication_tasks.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype_v2/design.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype_v2/today.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/daily_tips/daily_tip_repository.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/daily_tips/daily_tip_service.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/vitals_tracking/vital_reading.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'daily_tip_test.dart' show FakeTipRepository, tipA;

class _NoTips implements DailyTipRepository {
  @override
  Future<List<DailyTipsModel>> fetchActiveTips() async => [];
}

class _NoCache implements DailyTipCache {
  @override
  Future<CachedDailyTip?> read() async => null;
  @override
  Future<void> write(CachedDailyTip selection) async {}
}

String _d(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

TodayDose _dose(String name, String time, {String? status}) => TodayDose(
      scheduleId: name,
      date: _d(DateTime.now()),
      time: time,
      name: name,
      dosage: '1 viên (Viên nén)',
      status: status,
    );

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  test('cữ theo giờ hẹn: 05–10 sáng, 10–14 trưa, 14–18 chiều, còn lại tối', () {
    expect(Slot.of('05:00'), Slot.sang);
    expect(Slot.of('09:59'), Slot.sang);
    expect(Slot.of('10:00'), Slot.trua);
    expect(Slot.of('14:30'), Slot.chieu);
    expect(Slot.of('18:00'), Slot.toi);
    expect(Slot.of('02:00'), Slot.toi);
  });

  /// Liều cách bây giờ [offset], cùng ngày (test bỏ qua những giờ không đủ chỗ).
  TodayDose rel(String name, Duration offset, {String? status}) {
    final t = DateTime.now().add(offset);
    return _dose(name, '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}',
        status: status);
  }

  Widget today(List<TodayDose>? doses,
          {void Function(List<TodayDose>)? onMark,
          MedicationCheck? check,
          bool vitalsKnown = false,
          VitalReading? vital,
          DailyTipController? tips,
          VoidCallback? onOpenTip}) =>
      MaterialApp(
        home: TodayV2(
          doses: doses,
          failed: false,
          greeting: 'Chào buổi sáng, Lan',
          onRetry: () {},
          onMark: (d) async => onMark?.call(d),
          onRefresh: () async {},
          tips: tips ?? DailyTipController(DailyTipService(repository: _NoTips(), cache: _NoCache())),
          onOpenTip: onOpenTip ?? () {},
          check: check,
          vitalsKnown: vitalsKnown,
          vitalToday: vital,
        ),
      );

  testWidgets('daily tip uses a full-width cover and tapping the image opens the article', (tester) async {
    final controller = DailyTipController(
      DailyTipService(repository: FakeTipRepository([tipA]), cache: _NoCache()),
    );
    addTearDown(controller.dispose);
    await controller.load();
    var opened = false;
    await tester.pumpWidget(today([], tips: controller, onOpenTip: () => opened = true));
    await tester.pumpAndSettle();
    final card = find.byKey(const Key('daily-tip-card'));
    final cover = find.descendant(of: card, matching: find.byType(Image));
    await tester.ensureVisible(cover);
    await tester.pumpAndSettle();
    final size = tester.getSize(cover);
    expect(size.width, greaterThan(200));
    expect(size.width / size.height, closeTo(16 / 9, 0.01));
    expect((tester.widget<Image>(cover).image as AssetImage).assetName, 'assets/images/daily_tip_cover.jpg');
    await tester.tapAt(tester.getCenter(cover));
    expect(opened, isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('DFOI-319: khối đầu là liều cần uống ngay, một con số tiến độ, nút ≥ 48', (tester) async {
    final hour = DateTime.now().hour;
    if (hour < 1 || hour >= 23) return;
    final marked = <List<TodayDose>>[];
    final a = rel('Amlodipine', const Duration(minutes: -5));
    await tester.pumpWidget(today([
      _dose('Metformin', '00:00', status: 'TAKEN'),
      a,
      rel('Aspirin', const Duration(minutes: -5)),
      _dose('Insulin', '23:59'),
    ], onMark: marked.add));
    await tester.pump();

    expect(find.text('Cần uống ngay · ${a.time}'), findsOneWidget);
    expect(find.text('Đã uống 1/4 liều hôm nay'), findsOneWidget);
    expect(find.textContaining('tuân thủ'), findsNothing);
    expect(find.textContaining(RegExp(r'Còn \d')), findsNothing);
    expect(find.text('Lịch uống hôm nay'), findsOneWidget);

    await tester.tap(find.text('Uống cả 2'));
    expect(marked.single.map((d) => d.name), ['Amlodipine', 'Aspirin']);

    final pill = find.ancestor(of: find.text('Đã uống'), matching: find.byType(InkWell));
    expect(tester.getSize(pill.first).height, greaterThanOrEqualTo(48));
  });

  testWidgets('buổi đã xong thu gọn một dòng, chạm để mở lại', (tester) async {
    await tester.pumpWidget(today([
      _dose('Metformin', '06:00', status: 'TAKEN'),
      _dose('Vitamin D', '07:00', status: 'TAKEN'),
      _dose('Atorvastatin', '21:00'),
    ]));
    await tester.pump();

    expect(find.text('Sáng · đã uống đủ 2 liều'), findsOneWidget);
    expect(find.text('Metformin'), findsNothing);
    expect(find.text('Atorvastatin'), findsWidgets);
    await tester.ensureVisible(find.text('Sáng · đã uống đủ 2 liều'));
    await tester.tap(find.text('Sáng · đã uống đủ 2 liều'));
    await tester.pump();
    expect(find.text('Metformin'), findsOneWidget);
  });

  testWidgets('uống hết thì khối đầu nói đã uống đủ', (tester) async {
    await tester.pumpWidget(today([_dose('Metformin', '06:00', status: 'TAKEN')]));
    await tester.pump();
    expect(find.text('Hôm nay bạn đã uống đủ thuốc'), findsOneWidget);
    expect(find.text('Đã uống 1/1 liều hôm nay'), findsOneWidget);
  });

  testWidgets('chưa tới giờ thì khối đầu báo liều tiếp theo', (tester) async {
    if (DateTime.now().hour >= 20) return;
    final next = rel('Vitamin C', const Duration(hours: 3));
    await tester.pumpWidget(today([next]));
    await tester.pump();
    expect(find.textContaining('Liều tiếp theo: ${next.time}, còn'), findsOneWidget);
    expect(find.text('Ghi đã uống'), findsNothing);
  });

  testWidgets('cảnh báo thuốc chỉ hiện khi kiểm thấy, đỏ chỉ khi mức cao', (tester) async {
    final doses = [_dose('Metformin', '06:00', status: 'TAKEN')];
    await tester.pumpWidget(today(doses));
    await tester.pump();
    expect(find.textContaining('Amoxicillin'), findsNothing);
    expect(find.textContaining('lưu ý về thuốc'), findsNothing);

    await tester.pumpWidget(today(doses, check: const MedicationCheck()));
    await tester.pump();
    expect(find.textContaining('lưu ý về thuốc'), findsNothing);

    const caution = MedicationConflict(
        type: 'INTERACTION', risk: 'CAUTION', drugs: ['Warfarin', 'Aspirin'], message: 'Tăng nguy cơ chảy máu');
    await tester.pumpWidget(today(doses, check: const MedicationCheck(risk: 'CAUTION', conflicts: [caution])));
    await tester.pump();
    expect(find.text('Có 1 lưu ý về thuốc'), findsOneWidget);
    expect(tester.widget<Text>(find.text('Có 1 lưu ý về thuốc')).style?.color, T2.caution);

    const high = MedicationConflict(
        type: 'ALLERGY', risk: 'HIGH', drugs: ['Amoxicillin'], about: 'Penicillin', message: 'Dị ứng');
    await tester.pumpWidget(today(doses, check: const MedicationCheck(risk: 'HIGH', conflicts: [caution, high])));
    await tester.pump();
    expect(find.text('Có 1 cảnh báo thuốc mức cao'), findsOneWidget);
    expect(tester.widget<Text>(find.text('Có 1 cảnh báo thuốc mức cao')).style?.color, T2.alert);
  });

  testWidgets('dòng chỉ số theo dữ liệu thật hôm nay', (tester) async {
    final doses = [_dose('Metformin', '06:00', status: 'TAKEN')];
    await tester.pumpWidget(today(doses));
    await tester.pump();
    expect(find.text('Huyết áp · đường huyết'), findsOneWidget);

    await tester.pumpWidget(today(doses, vitalsKnown: true));
    await tester.pump();
    expect(find.text('Chưa ghi hôm nay'), findsOneWidget);

    final now = DateTime.now();
    await tester.pumpWidget(today(doses,
        vitalsKnown: true,
        vital: VitalReading.bloodPressure(
            systolic: 120, diastolic: 80, heartRate: 72, measuredAt: DateTime(now.year, now.month, now.day, 8, 10))));
    await tester.pump();
    expect(find.text('Đã ghi lúc 08:10 · 120/80'), findsOneWidget);
  });

  testWidgets('chưa có thuốc: hai nút thật, thêm thuốc và chụp đơn', (tester) async {
    await tester.pumpWidget(today(const []));
    await tester.pump();
    expect(find.text('Thêm thuốc'), findsOneWidget);
    expect(find.text('Chụp đơn thuốc'), findsOneWidget);
    expect(find.ancestor(of: find.text('Chụp đơn thuốc'), matching: find.byType(InkWell)), findsOneWidget);
  });

  testWidgets('chụp đơn thuốc mở lựa chọn camera hoặc ảnh có sẵn, không mở thẳng S21', (tester) async {
    await tester.pumpWidget(today(const []));
    await tester.pump();
    await tester.ensureVisible(find.text('Chụp đơn thuốc'));
    await tester.tap(find.text('Chụp đơn thuốc'));
    await tester.pumpAndSettle();
    expect(find.text('Chụp ảnh đơn thuốc'), findsOneWidget);
    expect(find.text('Chọn ảnh có sẵn trong máy'), findsOneWidget);
  });

  testWidgets('thanh nổi: 5 tab, chỉ tab đang chọn có chữ', (tester) async {
    int? tapped;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        bottomNavigationBar: FloatingTabBar(
          active: 0,
          onTap: (i) => tapped = i,
          attention: ConsultationAttentionController(
            accountId: () => null,
            read: () async => ConsultationAttentionSnapshot(
              appointmentDue: false,
              pharmacistMessage: false,
              serverNow: DateTime(2026),
            ),
          ),
        ),
      ),
    ));
    expect(find.text('Hôm nay'), findsOneWidget);
    expect(find.text('Gia đình'), findsNothing);
    await tester.tap(find.bySemanticsLabel('Gia đình'));
    expect(tapped, 2);
  });
}
