// DFOI-311: S16 tổng quan thuốc hôm nay của cả nhóm, S13 tuân thủ thật của một thành viên.
import 'package:drfamilyoi_mobile_pharmacist/features/family/family_service.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/rx/medication_tasks.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart' show Avatar;
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_profile.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_today.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

TodayDose _dose(String time, String name, {String? status, String? takenAt}) => TodayDose(
    scheduleId: 's$time', date: '2026-10-22', time: time, name: name, status: status, takenAt: takenAt);

const _photo = 'https://example.invalid/member.png';

MemberToday _member(String name, List<TodayDose>? doses, {bool locked = false, String? avatarUrl}) =>
    (id: 'id-$name', name: name, relationship: 'Mẹ', locked: locked, doses: doses, avatarUrl: avatarUrl);

// 13:00 giờ Việt Nam.
final _now = DateTime.utc(2026, 10, 22, 6);

final _mixed = [
  _dose('07:00', 'Metformin'), // PENDING quá 30 phút → bỏ liều
  _dose('12:00', 'Insulin', status: 'TAKEN', takenAt: '2026-10-22T05:45:00Z'), // 12:45 → trễ
  _dose('19:00', 'Metformin'), // chưa tới giờ
];

void main() {
  group('memberDaySummary', () {
    test('liều bỏ gần nhất, uống trễ, còn chờ', () {
      expect(memberDaySummary(_member('Lan', _mixed), _now),
          'Mẹ · bỏ Metformin 07:00 · 1 liều uống trễ · 1 liều chờ');
    });

    test('nhiều liều bỏ: nêu liều muộn nhất, đếm phần còn lại', () {
      final doses = [_dose('07:00', 'Metformin'), _dose('12:00', 'Insulin')];
      expect(memberDaySummary(_member('Lan', doses), _now), 'Mẹ · bỏ Insulin 12:00 (+1)');
    });

    test('uống đủ', () {
      final doses = [_dose('07:00', 'Metformin', status: 'TAKEN', takenAt: '2026-10-22T00:10:00Z')];
      expect(memberDaySummary(_member('Lan', doses), _now), 'Mẹ · đã uống đủ');
    });

    test('bị khoá, không tải được, không có liều', () {
      expect(memberDaySummary(_member('Lan', null, locked: true), _now), 'Mẹ · bị khoá do vượt hạn mức gói');
      expect(memberDaySummary(_member('Lan', null), _now), 'Mẹ · chưa tải được lịch hôm nay');
      expect(memberDaySummary(_member('Lan', const []), _now), 'Mẹ · hôm nay không có liều nào');
    });
  });

  testWidgets('S16 liệt kê mọi thành viên, thành viên bị khoá vẫn hiện, chạm mở S13 của đúng người',
      (tester) async {
    final opened = <Object?>[];
    await tester.pumpWidget(MaterialApp(
      home: S16(loadMembers: () async => [_member('Lan', _mixed, avatarUrl: _photo), _member('Hùng', null, locked: true)]),
      onGenerateRoute: (s) {
        opened.add(s.arguments);
        return MaterialPageRoute<void>(settings: s, builder: (_) => const SizedBox());
      },
    ));
    await tester.pumpAndSettle();

    expect(find.text('Lan'), findsOneWidget);
    expect(find.widgetWithText(Avatar, 'H'), findsOneWidget);
    expect(find.byWidgetPredicate((widget) => widget is Avatar && widget.url == _photo), findsOneWidget);
    expect(find.text('1/3'), findsOneWidget);
    expect(find.text('Hùng'), findsOneWidget);
    expect(find.text('Mẹ · bị khoá do vượt hạn mức gói'), findsOneWidget);

    await tester.tap(find.text('Hùng')); // bị khoá: không mở gì
    await tester.pumpAndSettle();
    expect(opened, isEmpty);

    await tester.tap(find.text('Lan'));
    await tester.pumpAndSettle();
    expect(opened, [
      {'id': 'id-Lan', 'name': 'Lan', 'avatarUrl': _photo}
    ]);
  });

  testWidgets('S13 mở cho một thành viên đọc get_member_adherence, đổi kỳ thì tải lại', (tester) async {
    final calls = <(String, int)>[];
    await tester.pumpWidget(MaterialApp(
      onGenerateRoute: (s) => MaterialPageRoute<void>(
        settings: const RouteSettings(arguments: {'id': 'id-Lan', 'name': 'Lan', 'avatarUrl': _photo}),
        builder: (_) => S13(loadAdherence: (id, days) async {
          calls.add((id, days));
          return {
            'on_time': 6, 'late': 1, 'missed': 2, 'skipped': 1,
            'recent_missed': [
              {'drug_name': 'Insulin', 'scheduled_time': '12:00:00', 'scheduled_date': '2026-10-21', 'status': 'MISSED'},
            ],
            'weekly_trend': [100, 80, 50, 70, 60],
          };
        }),
      ),
    ));
    await tester.pumpAndSettle();

    expect(calls, [('id-Lan', 30)]);
    expect(find.byWidgetPredicate((widget) => widget is Avatar && widget.url == _photo), findsOneWidget);
    expect(find.text('Lan'), findsOneWidget);
    expect(find.text('60%'), findsOneWidget); // 6 đúng giờ / 10 liều
    expect(find.text('Insulin · 12:00'), findsOneWidget);
    expect(find.text('Trần Văn Hùng'), findsNothing); // không còn số mẫu

    await tester.tap(find.text('7 NGÀY'));
    await tester.pumpAndSettle();
    expect(calls.last, ('id-Lan', 7));
  });

  test('mốc báo bỏ liều tự nhập: 10–119 phút như check của 080', () {
    expect(parseAlertMinutes(' 45 '), 45);
    expect(parseAlertMinutes('10'), 10);
    expect(parseAlertMinutes('119'), 119);
    for (final bad in ['9', '120', '', 'abc', '30.5', '-15']) {
      expect(parseAlertMinutes(bad), isNull, reason: bad);
    }
    expect(alertMinutePresets.every((m) => parseAlertMinutes('$m') == m), isTrue);
  });
}
