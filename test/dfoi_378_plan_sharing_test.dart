import 'package:drfamilyoi_mobile_pharmacist/features/family/plan_sharing.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/family/s62_plan_sharing.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'dart:async';

class FakeSharing implements PlanSharingApi {
  PlanSharing data;
  final sets = <String>[];
  Object? setError, overviewError;
  Completer<void>? gate;
  FakeSharing(this.data);
  @override
  Future<PlanSharing> overview() async {
    if (overviewError != null) throw overviewError!;
    return data;
  }
  @override
  Future<void> set(String memberId, PlanFeature feature, bool enabled) async {
    await gate?.future;
    if (setError != null) throw setError!;
    sets.add('$memberId:${feature.name}:$enabled');
    data = data.withMember(feature == PlanFeature.aiChat
        ? data.members.first.copyWith(aiChat: enabled)
        : data.members.first.copyWith(planCalls: enabled));
  }
}

PlanSharing sample({bool ai = true}) => PlanSharing.fromJson({
      'callsRemaining': 5, 'cycleEndsAt': '2026-12-09T03:00:00Z',
      'aiPool': {'limit': 30, 'remaining': 26},
      'members': [
        {'id': 'm1', 'name': 'Con', 'callsUsed': 1, 'aiToday': 3, 'aiChat': ai, 'planCalls': true},
      ],
    });

void main() {
  test('parses family_plan_overview', () {
    final o = PlanSharing.fromJson({
      'groupId': 'g', 'callsRemaining': 5, 'cycleEndsAt': '2026-12-09T03:00:00Z',
      'aiPool': {'limit': 30, 'used': 4, 'remaining': 26, 'period': 'DAY', 'resetsAt': '2026-11-10T17:00:00Z'},
      'members': [
        {'id': 'm1', 'name': 'Con', 'callsUsed': 1, 'aiToday': 3, 'aiChat': false, 'planCalls': true, 'locked': false},
      ],
    });
    expect(o.callsRemaining, 5);
    expect(o.aiRemaining, 26);
    expect(o.members.single.aiChat, isFalse);
    expect(o.members.single.usageLine, 'Đã dùng 1 lượt gọi tháng này · 3 tin nhắn AI hôm nay');
  });

  test('host on Free has no AI pool', () {
    final o = PlanSharing.fromJson({'groupId': 'g', 'callsRemaining': 0, 'aiPool': null, 'members': []});
    expect(o.aiRemaining, isNull);
  });

  testWidgets('S62 shows group numbers and per-member counts only', (tester) async {
    await tester.pumpWidget(MaterialApp(home: S62PlanSharing(api: FakeSharing(sample()))));
    await tester.pumpAndSettle();
    expect(find.text('Nhóm còn 5 lượt gọi'), findsOneWidget);
    expect(find.textContaining('09/12'), findsOneWidget);
    expect(find.text('Trợ lý AI nhóm còn 26/30 tin hôm nay'), findsOneWidget);
    expect(find.text('Đã dùng 1 lượt gọi tháng này'), findsOneWidget);
    expect(find.text('3 tin nhắn AI hôm nay'), findsOneWidget);
  });

  SwitchListTile sw(WidgetTester t) => t.widget<SwitchListTile>(find.byKey(const ValueKey('switch-m1-aiChat')));

  testWidgets('S62 switch calls set_family_feature and keeps state', (tester) async {
    final api = FakeSharing(sample());
    await tester.pumpWidget(MaterialApp(home: S62PlanSharing(api: api)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('switch-m1-aiChat')));
    await tester.pumpAndSettle();
    expect(api.sets, ['m1:aiChat:false']);
    expect(sw(tester).value, isFalse);
  });

  testWidgets('S62 failed write puts the switch back and says so', (tester) async {
    final api = FakeSharing(sample())
      ..setError = Exception('x')
      ..gate = Completer<void>();
    await tester.pumpWidget(MaterialApp(home: S62PlanSharing(api: api)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('switch-m1-aiChat')));
    await tester.pump();
    expect(sw(tester).value, isFalse);
    expect(sw(tester).onChanged, isNull);
    api.gate!.completeError(Exception('x'));
    await tester.pumpAndSettle();
    expect(sw(tester).value, isTrue);
    expect(find.text('Chưa lưu được. Thử lại.'), findsOneWidget);
  });

  testWidgets('S62 non-host overview says host only', (tester) async {
    final api = FakeSharing(sample())
      ..overviewError = const PostgrestException(message: 'forbidden: host only', code: '42501');
    await tester.pumpWidget(MaterialApp(home: S62PlanSharing(api: api)));
    await tester.pumpAndSettle();
    expect(find.text('Chỉ chủ nhóm xem được trang này.'), findsOneWidget);
  });

  testWidgets('S62 Free host sees upgrade text and disabled switches', (tester) async {
    final free = PlanSharing.fromJson({
      'callsRemaining': 0, 'aiPool': null,
      'members': [
        {'id': 'm1', 'name': 'Con', 'callsUsed': 0, 'aiToday': 0},
      ],
    });
    await tester.pumpWidget(MaterialApp(home: S62PlanSharing(api: FakeSharing(free))));
    await tester.pumpAndSettle();
    expect(find.textContaining('Gói Miễn phí không có lượt gọi'), findsOneWidget);
    expect(sw(tester).onChanged, isNull);
  });
}
