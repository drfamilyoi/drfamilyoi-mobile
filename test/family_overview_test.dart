// DFOI-311: S16 tổng quan thuốc hôm nay của cả nhóm, S13 tuân thủ thật của một thành viên.
import 'package:drfamilyoi_mobile_pharmacist/features/family/family_service.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/rx/medication_tasks.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart' show Avatar;
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_profile.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_today.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype_v2/family.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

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
  testWidgets('thẻ "Hôm nay của cả nhà": bỏ liều, uống đủ, bị khoá, không tải được, không có liều', (tester) async {
    final all = [
      _dose('07:00', 'Insulin', status: 'TAKEN', takenAt: '2026-10-22T00:05:00Z'),
      _dose('12:00', 'Insulin', status: 'TAKEN', takenAt: '2026-10-22T05:05:00Z'),
    ];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: FamilyTodayCard(now: _now, onOpen: (_) {}, members: [
            _member('Lan', _mixed),
            _member('Mai', all),
            _member('Hùng', null, locked: true),
            _member('Bình', null),
            _member('An', const []),
          ]),
        ),
      ),
    ));
    expect(find.text('3 / 5 liều đã uống · 1 liều bỏ lỡ'), findsOneWidget);
    expect(find.text('1 / 3 đã uống · Còn 1 liều'), findsOneWidget);
    expect(find.text('Bỏ lỡ 1 liều'), findsOneWidget);
    expect(find.text('2 / 2 đã uống · Còn 0 liều'), findsOneWidget);
    expect(find.text('Đang tạm khoá · lịch nhắc đang tạm dừng.'), findsOneWidget);
    expect(find.text('Chưa tải được lịch hôm nay.'), findsOneWidget);
    expect(find.text('Hôm nay không có liều nào.'), findsOneWidget);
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

    expect(find.text('Lan · Mẹ'), findsOneWidget);
    expect(find.widgetWithText(Avatar, 'H'), findsOneWidget);
    expect(find.byWidgetPredicate((widget) => widget is Avatar && widget.url == _photo), findsOneWidget);
    expect(find.text('1 / 3 đã uống'), findsOneWidget);
    expect(find.text('Hùng · Mẹ'), findsOneWidget);
    expect(find.text('Đang tạm khoá'), findsOneWidget);

    await tester.tap(find.text('Hùng')); // bị khoá: không mở gì
    await tester.pumpAndSettle();
    expect(opened, isEmpty);

    await tester.tap(find.text('Lan'));
    await tester.pumpAndSettle();
    expect(opened, [
      {'id': 'id-Lan', 'name': 'Lan', 'avatarUrl': _photo, 'relationship': 'Mẹ'}
    ]);
  });

  testWidgets('S13 mở cho một thành viên đọc get_member_adherence, đổi kỳ thì tải lại', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(350, 740);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final calls = <(String, int)>[];
    await tester.pumpWidget(MaterialApp(
      onGenerateRoute: (s) => MaterialPageRoute<void>(
        settings: const RouteSettings(arguments: {'id': 'id-Lan', 'name': 'Lan', 'avatarUrl': _photo, 'relationship': 'Mẹ'}),
        builder: (_) => S13(loadAdherence: (id, days) async {
          calls.add((id, days));
          return {
            'on_time': 6, 'late': 1, 'missed': 2, 'skipped': 1,
            'recent_missed': [
              {'drug_name': 'Insulin', 'scheduled_time': '12:00:00', 'scheduled_date': '2026-10-21', 'status': 'MISSED'},
              {'drug_name': 'Vitamin C 500mg', 'scheduled_time': '08:00:00', 'scheduled_date': '2026-10-21', 'status': 'SKIPPED'},
            ],
            'weekly_trend': [100, 80, 50, 70, 60],
          };
        }),
      ),
    ));
    await tester.pumpAndSettle();

    expect(calls, [('id-Lan', 30)]);
    expect(find.text('Lan'), findsWidgets);
    expect(find.text('60%'), findsOneWidget); // 6 đúng giờ / 10 liều
    final recent = find.byKey(const ValueKey('member-recent-doses'));
    Finder inRecent(String label) => find.descendant(of: recent, matching: find.text(label));
    for (final label in ['21/10', 'Insulin', '12:00', 'Vitamin C 500mg', '08:00', 'Đã bỏ qua']) {
      expect(inRecent(label), findsOneWidget);
    }
    expect(inRecent('Bỏ lỡ'), findsNothing);
    expect(find.descendant(of: recent, matching: find.byIcon(PhosphorIconsRegular.clockCountdown)), findsOneWidget);
    expect(find.descendant(of: recent, matching: find.byIcon(PhosphorIconsRegular.minusCircle)), findsOneWidget);
    await tester.ensureVisible(inRecent('Insulin'));
    await tester.pumpAndSettle();
    final semantics = tester.ensureSemantics();
    try {
      await tester.pump();
      expect(find.bySemanticsLabel('Chưa ghi nhận đã uống'), findsOneWidget);
    } finally {
      semantics.dispose();
    }
    expect(tester.takeException(), isNull);
    expect(find.text('Trần Văn Hùng'), findsNothing); // không còn số mẫu

    await tester.ensureVisible(find.text('7 ngày'));
    await tester.tap(find.text('7 ngày'));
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
