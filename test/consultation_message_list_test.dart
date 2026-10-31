// DFOI-335 · Danh sách tin: vạch ngày và nút về tin mới nhất.
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_chat_controller.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_chat_widgets.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'consultation_test.dart' as f show session;

const _me = 'me', _them = 'them';
final _now = DateTime(2026, 10, 30, 15);

ConsultationChatItem _msg(int n, String sender, DateTime at) {
  final m = ConsultationMessage(
    id: 'm$n', sessionId: f.session, senderId: sender, messageType: 'TEXT', content: 'Tin $n',
    sequence: '$n', createdAt: at.toUtc(),
  );
  return ConsultationChatItem('m$n', f.session, sender, 'Tin $n', delivery: ConsultationDelivery.saved, message: m);
}

List<ConsultationChatItem> _many(int count) =>
    [for (var i = 1; i <= count; i++) _msg(i, i.isEven ? _me : _them, _now.subtract(Duration(minutes: count - i)))];

Future<void> _show(WidgetTester tester, List<ConsultationChatItem> items) => tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ConsultationMessageList(
          items: items, accountId: _me, canRetry: true, onRetry: (_) {}, now: () => _now,
          top: const Text('Yêu cầu tư vấn'),
        ),
      ),
    ));

Finder get _jump => find.byKey(const ValueKey('chat-jump-latest')).hitTestable();

void main() {
  setUp(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('one divider before the first message of each day; a message still sending belongs to today',
      (tester) async {
    final pending = ConsultationChatItem('local', f.session, _me, 'Đang gửi');
    await _show(tester, [
      _msg(1, _them, DateTime(2026, 10, 27, 9)),
      _msg(2, _me, DateTime(2026, 10, 29, 20)),
      _msg(3, _them, DateTime(2026, 10, 29, 21)),
      _msg(4, _them, DateTime(2026, 10, 30, 8)),
      pending,
    ]);
    expect(find.text('27/10'), findsOneWidget);
    expect(find.text('Hôm qua'), findsOneWidget);
    expect(find.text('Hôm nay'), findsOneWidget);
    expect(find.byType(ConsultationDayDivider), findsNWidgets(3));
  });

  test('a day in another year carries the year', () {
    expect(consultationDateLabel(DateTime(2025, 12, 1), _now), '01/12/2025');
  });

  testWidgets('scrolled up: the arrow appears, counts new messages from the other side and jumps back',
      (tester) async {
    final items = _many(40);
    await _show(tester, items);
    expect(_jump, findsNothing);

    await tester.drag(find.byType(ListView), const Offset(0, 900));
    await tester.pumpAndSettle();
    expect(_jump, findsOneWidget);
    expect(find.byKey(const ValueKey('chat-jump-unseen')), findsNothing);

    await _show(tester, [...items, _msg(41, _them, _now), _msg(42, _them, _now)]);
    await tester.pump();
    expect(find.text('2'), findsOneWidget);

    await tester.tap(_jump);
    await tester.pumpAndSettle();
    expect(tester.widget<ListView>(find.byType(ListView)).controller!.offset, 0);
    expect(_jump, findsNothing);
    expect(find.byKey(const ValueKey('chat-jump-unseen')), findsNothing);
  });

  testWidgets('sending while scrolled up goes back to the newest message', (tester) async {
    final items = _many(40);
    await _show(tester, items);
    await tester.drag(find.byType(ListView), const Offset(0, 900));
    await tester.pumpAndSettle();
    expect(_jump, findsOneWidget);

    await _show(tester, [...items, ConsultationChatItem('local', f.session, _me, 'Mới gửi')]);
    // Tin đang gửi có biểu tượng chạy mãi: không chờ settle.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.widget<ListView>(find.byType(ListView)).controller!.offset, 0);
    expect(_jump, findsNothing);
  });
}
