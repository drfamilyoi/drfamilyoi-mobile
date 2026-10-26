import 'package:drfamilyoi_mobile_pharmacist/data/models/daily_tips_model.dart';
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
    expect(find.text('Còn 3 / 4 liều'), findsOneWidget);

    await tester.tap(find.text('Uống cả 2 liều ${Slot.of('00:01').label.toLowerCase()}'));
    expect(marked.single.map((d) => d.name), ['Amlodipine', 'Aspirin']);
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
