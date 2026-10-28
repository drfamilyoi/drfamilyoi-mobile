import 'package:drfamilyoi_mobile_pharmacist/data/models/daily_tips_model.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/ai/medication_check.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_attention.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/rx/medication_tasks.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype_v2/design.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype_v2/today.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/daily_tips/daily_tip_repository.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/daily_tips/daily_tip_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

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

  testWidgets('vỉ thuốc: mỗi liều một ô, ô tới giờ ghi được cả nhóm', (tester) async {
    final marked = <List<TodayDose>>[];
    await tester.pumpWidget(MaterialApp(
      home: TodayV2(
        doses: [
          _dose('Metformin', '00:00', status: 'TAKEN'),
          _dose('Amlodipine', '00:01'),
          _dose('Aspirin', '00:01'),
          _dose('Insulin', '23:59'),
        ],
        failed: false,
        greeting: 'Chào Lan',
        onRetry: () {},
        onMark: (d) async => marked.add(d),
        onRefresh: () async {},
        tips: DailyTipController(DailyTipService(repository: _NoTips(), cache: _NoCache())),
        onOpenTip: () {},
      ),
    ));
    await tester.pump();

    expect(find.byType(BlisterCell), findsNWidgets(4));
    expect(find.bySemanticsLabel(RegExp('Metformin lúc 00:00, đã uống')), findsOneWidget);
    expect(find.text('Đã uống 1/4 liều hôm nay'), findsOneWidget);

    await tester.tap(find.text('Uống cả 2 liều ${Slot.of('00:01').label.toLowerCase()}'));
    expect(marked.single.map((d) => d.name), ['Amlodipine', 'Aspirin']);
  });

  group('DFOI-319', () {
    // 08:20 hôm nay, cố định để "tới giờ / sắp tới" không phụ thuộc lúc chạy test.
    final now = DateTime(2026, 10, 28, 8, 20);
    TodayDose dose(String name, String time, {String? status}) => TodayDose(
          scheduleId: name,
          date: _d(now),
          time: time,
          name: name,
          dosage: '1 viên (Viên nén)',
          status: status,
        );
    Widget today(List<TodayDose> doses,
            {List<MedicationConflict> conflicts = const [], List<List<TodayDose>>? marked}) =>
        MaterialApp(
          home: TodayV2(
            doses: doses,
            failed: false,
            greeting: 'Chào Lan',
            onRetry: () {},
            onMark: (d) async => marked?.add(d),
            onRefresh: () async {},
            tips: DailyTipController(DailyTipService(repository: _NoTips(), cache: _NoCache())),
            onOpenTip: () {},
            conflicts: conflicts,
            clock: () => now,
          ),
        );

    testWidgets('không có xung đột thật thì không có thẻ cảnh báo nào', (tester) async {
      await tester.pumpWidget(today([dose('Metformin', '08:00')]));
      await tester.pump();
      expect(find.textContaining('Amoxicillin'), findsNothing);
      expect(find.byKey(const Key('today-conflict')), findsNothing);
    });

    testWidgets('xung đột thật: hiện đúng câu của máy chủ, nghiêm trọng thì đỏ', (tester) async {
      const high = MedicationConflict(
          type: 'INTERACTION', risk: 'HIGH', drugs: ['Warfarin', 'Aspirin'], message: 'Warfarin + Aspirin: tăng nguy cơ chảy máu.');
      await tester.pumpWidget(today([dose('Warfarin', '08:00')], conflicts: [high]));
      await tester.pump();
      expect(find.text('Warfarin + Aspirin: tăng nguy cơ chảy máu.'), findsOneWidget);
      final box = tester.widget<Container>(find.byKey(const Key('today-conflict')));
      expect((box.decoration! as BoxDecoration).color, T2.alertTint);
    });

    testWidgets('xung đột mức lưu ý thì màu hổ phách, nhiều xung đột thì đếm phần còn lại', (tester) async {
      const caution = MedicationConflict(type: 'CONDITION', risk: 'CAUTION', drugs: ['Ibuprofen'], message: 'Ibuprofen: thận trọng với bệnh dạ dày.');
      await tester.pumpWidget(today([dose('Ibuprofen', '08:00')], conflicts: [caution, caution]));
      await tester.pump();
      expect(find.text('Ibuprofen: thận trọng với bệnh dạ dày.'), findsOneWidget);
      expect(find.text('và 1 lưu ý khác'), findsOneWidget);
      final box = tester.widget<Container>(find.byKey(const Key('today-conflict')));
      expect((box.decoration! as BoxDecoration).color, T2.cautionTint);
    });

    testWidgets('một liều tới giờ: khối đầu có nút lớn ghi đúng liều đó', (tester) async {
      final marked = <List<TodayDose>>[];
      await tester.pumpWidget(today([dose('Metformin', '08:00'), dose('Insulin', '19:00')], marked: marked));
      await tester.pump();
      await tester.tap(find.text('Đã uống Metformin'));
      expect(marked.single.map((d) => d.name), ['Metformin']);
    });

    testWidgets('chưa tới giờ liều nào: báo liều tiếp theo và còn bao lâu', (tester) async {
      await tester.pumpWidget(today([dose('Metformin', '08:00', status: 'TAKEN'), dose('Insulin', '12:00')]));
      await tester.pump();
      expect(find.text('Liều tiếp theo'), findsOneWidget);
      expect(find.text('12:00'), findsWidgets);
      expect(find.text('còn 3 giờ 40 phút'), findsOneWidget);
    });

    testWidgets('liều tiếp theo là giờ sớm nhất, không theo thứ tự tải về', (tester) async {
      await tester.pumpWidget(today([dose('Insulin', '19:00'), dose('Vitamin C', '12:00')]));
      await tester.pump();
      expect(find.text('còn 3 giờ 40 phút'), findsOneWidget);
    });

    testWidgets('uống đủ cả ngày: báo đã uống đủ', (tester) async {
      await tester.pumpWidget(today([dose('Metformin', '08:00', status: 'TAKEN')]));
      await tester.pump();
      expect(find.text('Hôm nay bạn đã uống đủ thuốc'), findsOneWidget);
    });

    testWidgets('chỉ một con số tiến độ trên màn', (tester) async {
      await tester.pumpWidget(today([
        dose('Metformin', '07:00', status: 'TAKEN'),
        dose('Aspirin', '08:00'),
        dose('Insulin', '19:00'),
      ]));
      await tester.pump();
      expect(find.text('Đã uống 1/3 liều hôm nay'), findsOneWidget);
      expect(find.textContaining(RegExp(r'Còn \d')), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
    });

    testWidgets('lịch chia theo buổi; buổi đã xong gọn một dòng, chạm để mở', (tester) async {
      await tester.pumpWidget(today([
        dose('Metformin', '06:30', status: 'TAKEN'),
        dose('Vitamin C', '07:30', status: 'TAKEN'),
        dose('Insulin', '19:00'),
      ]));
      await tester.pump();
      expect(find.text('Sáng · đã uống đủ 2 liều'), findsOneWidget);
      expect(find.text('Tối'), findsNWidgets(2)); // nhãn trên vỉ + tiêu đề buổi
      expect(find.textContaining('Tối · '), findsNothing); // không còn nhóm theo từng giờ
      expect(find.text('19:00 · 1 viên'), findsOneWidget); // giờ hẹn nằm ở dòng phụ
      expect(find.text('Vitamin C'), findsNothing); // dòng của buổi đã xong đang gọn

      await tester.tap(find.text('Sáng · đã uống đủ 2 liều'));
      await tester.pump();
      expect(find.text('Vitamin C'), findsOneWidget);
    });

    testWidgets('nút "Đã uống" trên từng dòng cao ít nhất 48dp', (tester) async {
      await tester.pumpWidget(today([dose('Metformin', '08:00'), dose('Aspirin', '08:10')]));
      await tester.pump();
      final pill = find.ancestor(of: find.text('Đã uống').first, matching: find.byType(InkWell)).first;
      expect(tester.getSize(pill).height, greaterThanOrEqualTo(48));
    });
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
