import 'package:drfamilyoi_mobile_pharmacist/features/consultation/call/call_models.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_chat_widgets.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_chat_controller.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_models.dart';
import 'package:flutter/material.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/call/call_log_controller.dart';
import 'package:flutter_test/flutter_test.dart';

CallLogEntry entry(String id, DateTime at, {String outcome = 'COMPLETED', String type = 'VIDEO', int s = 0}) =>
    CallLogEntry(callId: id, type: type, startedAt: at, outcome: outcome, connectedSeconds: s, initiatedBy: 'PATIENT');

void main() {
  test('parses the BE log', () {
    final log = CallLog.fromJson({
      'calls': [
        {'callId': 'c1', 'type': 'VOICE', 'startedAt': '2026-11-07T03:00:00Z', 'connectedAt': '2026-11-07T03:00:05Z',
         'endedAt': '2026-11-07T03:05:37Z', 'connectedSeconds': 332, 'initiatedBy': 'PHARMACIST', 'outcome': 'COMPLETED'},
      ],
      'totalConnectedSeconds': 332,
      'count': 1,
    });
    expect(log.calls.single.connectedSeconds, 332);
    expect(log.totalConnectedSeconds, 332);
    expect(log.count, 1);
    expect(log.calls.single.startedAt.isUtc, isFalse); // giờ máy
  });

  test('duration format: mm:ss under an hour, h:mm:ss above', () {
    expect(formatCallDuration(332), '05:32');
    expect(formatCallDuration(0), '00:00');
    expect(formatCallDuration(3725), '1:02:05');
  });

  test('labels', () {
    final t = DateTime(2026, 11, 7, 10);
    expect(callLogLabel(entry('a', t, s: 332)), 'Cuộc gọi video · 05:32');
    expect(callLogLabel(entry('b', t, outcome: 'MISSED', type: 'VOICE')), 'Cuộc gọi thoại nhỡ');
    expect(callLogLabel(entry('c', t, outcome: 'CANCELLED')), 'Cuộc gọi video đã huỷ');
    expect(callLogLabel(entry('d', t, outcome: 'ONGOING', type: 'VOICE')), 'Cuộc gọi thoại · đang diễn ra');
  });

  test('placeCalls puts each call after the last message sent before it', () {
    final m = [DateTime(2026, 1, 1, 10), DateTime(2026, 1, 1, 11), DateTime(2026, 1, 1, 12)];
    final early = entry('early', DateTime(2026, 1, 1, 9));
    final mid = entry('mid', DateTime(2026, 1, 1, 10, 30));
    final late = entry('late', DateTime(2026, 1, 1, 13));
    final p = placeCalls(m, [late, early, mid]);
    expect(p.before.map((e) => e.callId), ['early']);
    expect(p.after[0]!.map((e) => e.callId), ['mid']);
    expect(p.after[2]!.map((e) => e.callId), ['late']);
    expect(p.after[1], isNull);
  });

  test('placeCalls with no messages puts everything before', () {
    final p = placeCalls(const [], [entry('a', DateTime(2026))]);
    expect(p.before.single.callId, 'a');
  });

  testWidgets('the list shows calls between messages', (tester) async {
    final t0 = DateTime(2026, 11, 7, 10);
    ConsultationChatItem msg(String id, DateTime at) => ConsultationChatItem(id, 's', 'u', 'tin $id',
        delivery: ConsultationDelivery.saved,
        message: ConsultationMessage(id: id, sessionId: 's', senderId: 'u', messageType: 'TEXT',
            content: 'tin $id', sequence: id, createdAt: at));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ConsultationMessageList(
          items: [msg('1', t0), msg('2', t0.add(const Duration(minutes: 30)))],
          accountId: 'u',
          canRetry: false,
          onRetry: (_) {},
          now: () => t0,
          calls: [entry('c1', t0.add(const Duration(minutes: 10)), s: 332)],
        ),
      ),
    ));
    expect(find.textContaining('Cuộc gọi video · 05:32'), findsOneWidget);
  });

  test('CallLogController polls only while visible', () async {
    var loads = 0;
    final c = CallLogController(() async {
      loads++;
      return CallLog.empty;
    }, every: const Duration(milliseconds: 20));
    await Future<void>.delayed(const Duration(milliseconds: 70));
    c.setVisible(false);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    final hidden = loads;
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(loads, hidden);
    c.setVisible(true);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(loads, greaterThan(hidden)); // hỏi ngay khi hiện lại
    c.dispose();
  });
}
