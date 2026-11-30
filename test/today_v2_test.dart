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
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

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

TodayDose _dose(String name, String time, {String? status, String dosage = '1 viên (Viên nén)'}) => TodayDose(
      scheduleId: name,
      date: _d(DateTime.now()),
      time: time,
      name: name,
      dosage: dosage,
      status: status,
    );

/// Hôm nay lúc [h]:[m], giờ máy — cùng mốc [_dose] dùng.
DateTime _at(int h, int m) {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day, h, m);
}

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
          VoidCallback? onOpenTip,
          TextScaler? textScaler,
          DateTime? now,
          String name = '',
          String? avatarUrl}) =>
      MaterialApp(
        builder: textScaler == null ? null : (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: textScaler),
          child: child!,
        ),
        routes: {'s24': (_) => const Scaffold(body: Text('Chi tiết cảnh báo'))},
        home: TodayV2(
          doses: doses,
          failed: false,
          greeting: 'Chào buổi sáng, Lan',
          name: name,
          avatarUrl: avatarUrl,
          onRetry: () {},
          onMark: (d) async => onMark?.call(d),
          onRefresh: () async {},
          tips: tips ?? DailyTipController(DailyTipService(repository: _NoTips(), cache: _NoCache())),
          onOpenTip: onOpenTip ?? () {},
          check: check,
          vitalsKnown: vitalsKnown,
          vitalToday: vital,
          now: now,
        ),
      );

  testWidgets('góc phải hiện ảnh đại diện thật; chưa có ảnh hoặc tải lỗi thì hiện chữ cái đầu', (tester) async {
    await tester.pumpWidget(today([], name: 'Một'));
    await tester.pump();
    expect(find.text('M'), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is Image && w.image is NetworkImage), findsNothing);

    const url = 'https://example.test/avatars/u/avatar.jpg?v=1';
    await tester.pumpWidget(today([], name: 'Một', avatarUrl: url));
    final photo = find.byWidgetPredicate((w) => w is Image && w.image is NetworkImage);
    expect((tester.widget<Image>(photo).image as NetworkImage).url, url);
    // flutter_test trả 400 cho mọi ảnh mạng: đúng đường tải lỗi.
    await tester.pumpAndSettle();
    expect(find.text('M'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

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

    expect(find.text('Cần uống ngay'), findsOneWidget);
    expect(find.text('Giờ hẹn ${a.time}'), findsOneWidget);
    expect(find.text('Đã uống 1/4 liều hôm nay'), findsOneWidget);
    expect(find.textContaining('tuân thủ'), findsNothing);
    expect(find.textContaining(RegExp(r'Còn \d')), findsNothing);
    expect(find.text('Lịch uống hôm nay'), findsOneWidget);

    await tester.tap(find.text('Uống cả 2'));
    expect(marked.single.map((d) => d.name), ['Amlodipine', 'Aspirin']);

    final pill = find.ancestor(of: find.text('Đã uống'), matching: find.byType(InkWell));
    expect(tester.getSize(pill.first).height, greaterThanOrEqualTo(48));
  });

  testWidgets('agenda groups matching times and separates morning from evening at large text', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(350, 740);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(today([
      _dose('Atorvastatin', '21:00'),
      _dose('Vitamin C', '09:00'),
      _dose('Paracetamol 500mg', '08:00', dosage: '1 gói (Bột)'),
      _dose('Thuốc tên dài cần xem rõ liều dùng', '08:00'),
    ], now: _at(8, 30)));
    await tester.pumpAndSettle();

    final morning = find.byKey(const ValueKey('today-period-sang'));
    final evening = find.byKey(const ValueKey('today-period-toi'));
    Finder inMorning(String text) => find.descendant(of: morning, matching: find.text(text));
    expect(find.descendant(of: morning, matching: find.byIcon(PhosphorIconsRegular.sunHorizon)), findsOneWidget);
    expect(find.descendant(of: evening, matching: find.byIcon(PhosphorIconsRegular.moonStars)), findsOneWidget);
    expect(inMorning('08:00'), findsOneWidget);
    expect(inMorning('1 gói Paracetamol 500mg'), findsOneWidget);
    expect(inMorning('1 viên Vitamin C'), findsOneWidget);
    expect(inMorning('1 gói'), findsNothing);
    expect(inMorning('1 viên Thuốc tên dài cần xem rõ liều dùng'), findsOneWidget);
    expect(tester.getTopLeft(inMorning('08:00')).dy, lessThan(tester.getTopLeft(inMorning('09:00')).dy));
    for (final period in [morning, evening]) {
      final card = tester.widget<Material>(period);
      expect((card.shape! as RoundedRectangleBorder).side, isNot(BorderSide.none));
      expect(card.borderOnForeground, isTrue);
    }
    expect(tester.getTopLeft(evening).dy - tester.getBottomLeft(morning).dy, 10);
    expect(tester.takeException(), isNull);
  });

  testWidgets('buổi đã xong thu gọn một dòng, chạm để mở lại', (tester) async {
    await tester.pumpWidget(today([
      _dose('Metformin', '06:00', status: 'TAKEN'),
      _dose('Vitamin D', '07:00', status: 'TAKEN'),
      _dose('Atorvastatin', '21:00'),
    ]));
    await tester.pump();

    expect(find.text('Sáng'), findsOneWidget);
    expect(find.text('Đã uống đủ 2 liều'), findsOneWidget);
    expect(find.text('1 viên Metformin'), findsNothing);
    expect(find.text('1 viên Atorvastatin'), findsWidgets);
    await tester.ensureVisible(find.text('Đã uống đủ 2 liều'));
    await tester.tap(find.text('Đã uống đủ 2 liều'));
    await tester.pump();
    expect(find.text('1 viên Metformin'), findsOneWidget);
  });

  testWidgets('DFOI-474: buổi chưa tới giờ thu gọn một dòng, buổi tới giờ vẫn mở', (tester) async {
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final marked = <List<TodayDose>>[];
    await tester.pumpWidget(today([
      _dose('Metformin', '08:00'),
      _dose('Amlodipin', '08:00'),
      for (var i = 1; i <= 3; i++) _dose('Tối $i', '20:00'),
      for (var i = 4; i <= 5; i++) _dose('Tối $i', '21:00'),
    ], now: _at(7, 50), onMark: marked.add));
    await tester.pump();

    final evening = find.byKey(const ValueKey('today-period-toi'));
    expect(find.descendant(of: evening, matching: find.text('5 liều · 20:00')), findsOneWidget);
    expect(find.text('1 viên Tối 1'), findsNothing);
    final morning = find.byKey(const ValueKey('today-period-sang'));
    expect(find.descendant(of: morning, matching: find.text('1 viên Metformin')), findsOneWidget);

    await tester.tap(find.text('5 liều · 20:00'));
    await tester.pump();
    expect(find.text('1 viên Tối 1'), findsOneWidget);
    expect(find.text('1 viên Tối 5'), findsOneWidget);

    // Khối "Uống cả N" của buổi hiện tại không đổi.
    await tester.tap(find.text('Uống cả 2'));
    await tester.pump();
    expect(marked.single.map((d) => d.name), ['Metformin', 'Amlodipin']);
  });

  testWidgets('uống hết thì khối đầu nói đã uống đủ', (tester) async {
    await tester.pumpWidget(today([_dose('Metformin', '06:00', status: 'TAKEN')]));
    await tester.pump();
    expect(find.text('Hôm nay bạn đã uống đủ thuốc'), findsOneWidget);
    expect(find.text('Đã uống 1/1 liều hôm nay'), findsOneWidget);
  });

  testWidgets('chưa tới giờ thì khối đầu báo liều tiếp theo', (tester) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final scheduled = DateTime.now().add(const Duration(hours: 3));
    final next = TodayDose(
      scheduleId: 'next',
      date: _d(scheduled),
      time: '${scheduled.hour.toString().padLeft(2, '0')}:${scheduled.minute.toString().padLeft(2, '0')}',
      name: 'Vitamin C',
      dosage: '1 viên',
    );
    await tester.pumpWidget(today([next], textScaler: const TextScaler.linear(1.5)));
    await tester.pump();
    expect(find.text('Liều tiếp theo'), findsOneWidget);
    final reminder = find.byKey(const ValueKey('today-dose-reminder'));
    final art = find.descendant(of: reminder, matching: find.byType(Image));
    expect(tester.widget<Image>(art).image, const AssetImage('assets/images/next_dose_hand.webp'));
    expect(tester.widget<Image>(art).excludeFromSemantics, isTrue);
    final label = find.descendant(of: reminder, matching: find.text('1 viên Vitamin C'));
    expect(tester.getTopRight(label).dx, lessThan(tester.getTopLeft(art).dx));
    expect(tester.takeException(), isNull);
    expect(find.textContaining('${next.time}, còn'), findsOneWidget);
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
    final banner = find.byKey(const ValueKey('today-medication-alert'));
    LinearGradient bannerGradient() =>
        (tester.widget<Ink>(banner).decoration! as BoxDecoration).gradient! as LinearGradient;
    final cautionGradient = bannerGradient();
    expect(cautionGradient.colors.first, T2.cautionTint);

    const high = MedicationConflict(
        type: 'ALLERGY', risk: 'HIGH', drugs: ['Amoxicillin'], about: 'Penicillin', message: 'Dị ứng');
    await tester.pumpWidget(today(doses, check: const MedicationCheck(risk: 'HIGH', conflicts: [caution, high])));
    await tester.pump();
    expect(find.text('Có 1 cảnh báo thuốc mức cao'), findsOneWidget);
    expect(tester.widget<Text>(find.text('Có 1 cảnh báo thuốc mức cao')).style?.color, T2.alert);
    expect(bannerGradient().colors.last, T2.alertTint);
    expect(bannerGradient().colors.first, isNot(cautionGradient.colors.first));
    final image = find.byWidgetPredicate((widget) =>
        widget is Image &&
        widget.image is AssetImage &&
        (widget.image as AssetImage).assetName == 'assets/images/medication_warning_still_life.webp');
    await tester.ensureVisible(image);
    await tester.pumpAndSettle();
    expect(image.hitTestable(), findsOneWidget);
    await tester.tap(image);
    await tester.pumpAndSettle();
    expect(find.text('Chi tiết cảnh báo'), findsOneWidget);
  });

  testWidgets('dòng chỉ số theo dữ liệu thật hôm nay', (tester) async {
    final doses = [_dose('Metformin', '06:00', status: 'TAKEN')];
    await tester.pumpWidget(today(doses));
    await tester.pump();
    expect(find.text('Huyết áp và đường huyết'), findsOneWidget);

    await tester.pumpWidget(today(doses, vitalsKnown: true));
    await tester.pump();
    expect(find.text('Chưa ghi hôm nay'), findsOneWidget);

    final now = DateTime.now();
    await tester.pumpWidget(today(doses,
        vitalsKnown: true,
        vital: VitalReading.bloodPressure(
            systolic: 120, diastolic: 80, heartRate: 72, measuredAt: DateTime(now.year, now.month, now.day, 8, 10))));
    await tester.pump();
    expect(find.text('Đã ghi 120/80 lúc 08:10'), findsOneWidget);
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
