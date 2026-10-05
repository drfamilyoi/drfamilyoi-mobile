import 'package:drfamilyoi_mobile_pharmacist/features/ai/ai_chat_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/ai/ai_chat_controller.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_ai.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

class _FakeApi extends AiChatApi {
  _FakeApi(this.reply) : super(accessToken: () => 'tok');
  final AiReply reply;
  @override
  Future<AiReply> send(List<AiTurn> turns) async => reply;
}

const _create = {
  'op': 'create',
  'name': 'Metformin',
  'dosage_per_time': '1 viên',
  'alarm_times': ['08:00', '20:00'],
  'duration_days': 30,
  'meal_timing': 'Sau ăn',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('AiReply đọc schedule và trace của BE', () {
    final r = AiReply.fromJson({
      'reply': 'Mình đã soạn sẵn lịch.',
      'schedule': _create,
      'trace': ['find_drugs ["Metformin"] → Metformin', 'schedule create Metformin 08:00, 20:00'],
    });
    expect(r.schedule?['alarm_times'], ['08:00', '20:00']);
    expect(r.trace.last, 'schedule create Metformin 08:00, 20:00');
    expect(AiReply.fromJson({'reply': 'x'}).schedule, isNull);
  });

  test('tóm tắt thẻ và route args cho S19', () {
    expect(scheduleSummary(_create), 'Lịch mới: Metformin · 08:00, 20:00 · 1 viên · 30 ngày · Sau ăn');
    expect(scheduleSummary({'op': 'delete', 'id': 'p-1', 'name': 'Metformin'}), 'Xoá lịch: Metformin');
    expect(s19Args(_create), {
      'name': 'Metformin',
      'dosage_per_time': '1 viên',
      'alarm_times': ['08:00', '20:00'],
      'duration_days': 30,
      'meal_timing': 'Sau ăn',
      'doses_per_day': 2,
    });
  });

  testWidgets('S28: thẻ UC-41 thật → S30 hiện lịch, câu đã nói, nhật ký → mở S19 điền sẵn', (tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    Object? s19Args0;
    final chat = AiChatController(
      api: _FakeApi(const AiReply(
        reply: 'Mình đã soạn sẵn lịch, bạn mở form để kiểm tra rồi bấm lưu nhé.',
        schedule: _create,
        trace: ['schedule create Metformin 08:00, 20:00'],
      )),
    );
    await tester.pumpWidget(MaterialApp(
      routes: {
        's30': (_) => const S30(),
        's19': (c) {
          s19Args0 = ModalRoute.of(c)!.settings.arguments;
          return const Scaffold(body: Text('S19'));
        },
      },
      home: S28(chat: chat),
    ));
    // Thẻ giả cũ đã bỏ: chưa hỏi gì thì không có thẻ nào.
    expect(find.byKey(const Key('s28-schedule')), findsNothing);

    await tester.enterText(find.byType(TextField), 'Nhắc mình uống Metformin 8h sáng và tối');
    await tester.pump(); // có chữ thì nút mic mới đổi thành nút gửi
    await tester.tap(find.byKey(const Key('s28-send')));
    await tester.pumpAndSettle();
    expect(find.text('Lịch mới: Metformin · 08:00, 20:00 · 1 viên · 30 ngày · Sau ăn'), findsOneWidget);

    await tester.tap(find.text('Xem & xác nhận →'));
    await tester.pumpAndSettle();
    expect(find.text('"Nhắc mình uống Metformin 8h sáng và tối"'), findsOneWidget);
    expect(find.text('Tạo lịch mới'), findsOneWidget);
    expect(find.text('08:00, 20:00'), findsOneWidget);
    expect(find.text('schedule create Metformin 08:00, 20:00'), findsOneWidget);

    await tester.ensureVisible(find.text('Mở form để lưu'));
    await tester.tap(find.text('Mở form để lưu'));
    await tester.pumpAndSettle();
    expect(find.text('S19'), findsOneWidget);
    expect((s19Args0 as Map)['doses_per_day'], 2);
    expect((s19Args0 as Map).containsKey('op'), isFalse);
  });

  testWidgets('S30: sửa / xoá chưa lưu gì, đưa về danh sách thuốc', (tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await tester.pumpWidget(MaterialApp(
      routes: {'s18': (_) => const Scaffold(body: Text('S18'))},
      home: Builder(
        builder: (c) => TextButton(
          onPressed: () => Navigator.of(c).push(MaterialPageRoute(
            builder: (_) => const S30(),
            settings: const RouteSettings(arguments: {
              'schedule': {'op': 'delete', 'id': 'p-1', 'name': 'Metformin'},
            }),
          )),
          child: const Text('mở'),
        ),
      ),
    ));
    await tester.tap(find.text('mở'));
    await tester.pumpAndSettle();
    expect(find.text('Xoá lịch'), findsOneWidget);
    expect(find.textContaining('chọn lịch Metformin để xoá'), findsOneWidget);
    await tester.ensureVisible(find.text('Mở danh sách thuốc'));
    await tester.tap(find.text('Mở danh sách thuốc'));
    await tester.pumpAndSettle();
    expect(find.text('S18'), findsOneWidget);
  });
}
