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
  Future<AiReply> send(List<AiTurn> turns, {bool fallback = false}) async => reply;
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
      'long_term': false,
    });
    // Trợ lý không nói số ngày: không có khoá, S19 để trống ô (DFOI-280).
    final noDays = s19Args({..._create}..remove('duration_days'));
    expect(noDays.containsKey('duration_days'), isFalse);
    expect(noDays.containsKey('long_term'), isFalse);
  });

  testWidgets('S28: thẻ UC-41 thật → S30 hiện lịch, câu đã nói → mở S19 điền sẵn', (tester) async {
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

    await tester.tap(find.text('Xem & xác nhận lịch'));
    await tester.pumpAndSettle();
    expect(find.text('"Nhắc mình uống Metformin 8h sáng và tối"'), findsOneWidget);
    expect(find.text('Lịch mới'), findsOneWidget);
    expect(find.text('Buổi Sáng'), findsOneWidget); // mỗi giờ nhắc một thẻ cữ
    expect(find.text('08:00'), findsOneWidget);
    expect(find.text('20:00'), findsOneWidget);
    expect(find.text('schedule create Metformin 08:00, 20:00'), findsNothing); // nhật ký gỡ lỗi không hiện cho người dùng

    await tester.ensureVisible(find.text('Mở form để lưu'));
    await tester.tap(find.text('Mở form để lưu'));
    await tester.pumpAndSettle();
    expect(find.text('S19'), findsOneWidget);
    expect((s19Args0 as Map)['doses_per_day'], 2);
    expect((s19Args0 as Map).containsKey('op'), isFalse);
  });

  /// Mở S30 với [schedule]; S18/S19 giả ghi lại route args.
  Future<List<Object?>> openS30(WidgetTester tester, Map<String, dynamic> schedule, S30 screen) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    final opened = <Object?>[];
    Widget stub(String name) => Builder(builder: (c) {
          opened.add(name);
          opened.add(ModalRoute.of(c)!.settings.arguments);
          return Scaffold(body: Text(name));
        });
    await tester.pumpWidget(MaterialApp(
      routes: {'s18': (_) => stub('S18'), 's19': (_) => stub('S19')},
      home: Builder(
        builder: (c) => TextButton(
          onPressed: () => Navigator.of(c).push(MaterialPageRoute(
            builder: (_) => screen,
            settings: RouteSettings(arguments: {'schedule': schedule}),
          )),
          child: const Text('mở'),
        ),
      ),
    ));
    await tester.tap(find.text('mở'));
    await tester.pumpAndSettle();
    return opened;
  }

  testWidgets('S30 sửa: trộn phần trợ lý sửa vào lịch đang có, giữ tên lịch, mở S19 ở chế độ sửa', (tester) async {
    final opened = await openS30(
      tester,
      {'op': 'update', 'id': 'p-1', 'name': 'metformin', 'alarm_times': ['07:30']},
      S30(fetchPlans: () async => [
            {'id': 'p-1', 'name': 'Metformin 500mg', 'form': 'Viên nén', 'dosage_per_time': '1 viên', 'doses_per_day': 2,
             'alarm_times': ['08:00', '20:00'], 'duration_days': 30, 'meal_timing': 'Sau ăn'},
          ]),
    );
    expect(find.textContaining('kiểm dị ứng và tương tác'), findsOneWidget);
    await tester.ensureVisible(find.text('Mở form để lưu'));
    await tester.tap(find.text('Mở form để lưu'));
    await tester.pumpAndSettle();
    expect(opened.first, 'S19');
    final args = opened[1] as Map;
    expect(args['id'], 'p-1');
    expect(args['name'], 'Metformin 500mg'); // tên của lịch, không phải tên trợ lý nghe được
    expect(args['alarm_times'], ['07:30']);
    expect(args['doses_per_day'], 1);
    expect(args['meal_timing'], 'Sau ăn'); // phần trợ lý không đụng tới giữ nguyên
    expect(args['duration_days'], 30);
  });

  testWidgets('S30 sửa: lịch không còn hoặc tải lỗi thì báo, không mở S19', (tester) async {
    final opened = await openS30(
      tester,
      {'op': 'update', 'id': 'p-1', 'name': 'Metformin', 'alarm_times': ['07:30']},
      S30(fetchPlans: () async => throw Exception('offline')),
    );
    await tester.ensureVisible(find.text('Mở form để lưu'));
    await tester.tap(find.text('Mở form để lưu'));
    await tester.pumpAndSettle();
    expect(opened, isEmpty);
  });

  testWidgets('S30 xoá: hỏi lại, gọi xoá đúng lịch, về S18', (tester) async {
    final deleted = <String>[];
    final opened = await openS30(
      tester,
      {'op': 'delete', 'id': 'p-1', 'name': 'Metformin'},
      S30(deletePlan: (id) async => deleted.add(id)),
    );
    expect(find.text('Xoá lịch'), findsOneWidget);
    await tester.ensureVisible(find.text('Xoá lịch này'));
    await tester.tap(find.text('Xoá lịch này'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Huỷ'));
    await tester.pumpAndSettle();
    expect(deleted, isEmpty);

    await tester.tap(find.text('Xoá lịch này'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xoá'));
    await tester.pumpAndSettle();
    expect(deleted, ['p-1']);
    expect(opened.first, 'S18');
  });
}
