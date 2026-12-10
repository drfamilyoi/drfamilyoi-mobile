// DFOI-318: hạn mức tin nhắn trợ lý AI — model, chữ hiển thị, 429, S28, "Giải thích thêm" ở S24.
import 'dart:convert';

import 'package:drfamilyoi_mobile_pharmacist/features/ai/ai_chat_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/ai/ai_chat_controller.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/ai/ai_chat_store.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/ai/ai_quota.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/ai/medication_check.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/customer_tab_activity.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_ai.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_safety.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(Object body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status, headers: {'content-type': 'application/json'});

Map<String, dynamic> _exhausted({String plan = 'FREE', String? upgradeTo = 'FAMILY', String period = 'WEEK',
        String pool = 'FREE', int limit = 5, String? resetsAt = '2026-11-16T07:32:00Z'}) =>
    {
      'error': 'ai quota exhausted',
      'code': 'AI_QUOTA_EXHAUSTED',
      'pool': pool,
      'period': period,
      'limit': limit,
      'resetsAt': resetsAt,
      'plan': plan,
      'upgradeTo': upgradeTo,
    };

class _FakeApi extends AiChatApi {
  _FakeApi(this.handler) : super(accessToken: () => 'tok');
  final Future<AiReply> Function(List<AiTurn> turns) handler;
  final sent = <List<AiTurn>>[];
  @override
  Future<AiReply> send(List<AiTurn> turns, {bool fallback = false}) {
    sent.add(List.of(turns));
    return handler(turns);
  }
}

class _FakeStore extends AiChatStore {
  final created = <String>[];
  final saved = <(String, String, String)>[];
  @override
  Future<List<AiChatSession>> list({int limit = AiChatStore.pageSize, DateTime? before}) async => [];
  @override
  Future<int> count() async => 0;
  @override
  Future<List<AiTurn>> messages(String id) async => [];
  @override
  Future<String> createSession(String title, {String? requestId}) async {
    created.add(title);
    return 's${created.length}';
  }

  @override
  Future<int> saveExchange(String id, String q, AiReply r, {String? exchangeId}) async {
    saved.add((id, q, r.reply));
    return saved.length;
  }
}

class _FakeCheck extends MedicationCheckApi {
  _FakeCheck(this.result) : super(accessToken: () => 'tok');
  final MedicationCheck result;
  @override
  Future<MedicationCheck> check([String? name, String? patientId]) async => result;
}

AiQuotaExhaustedException _quotaError(Map<String, dynamic> body) =>
    AiQuotaExhaustedException(AiQuotaExhausted.fromJson(body)!);

const _gold = {
  'plan': 'GOLD', 'upgradeTo': null, 'isHost': false, 'aiBlockedByHost': false, 'group': null,
  'own': {'pool': 'OWN', 'limit': 30, 'used': 27, 'remaining': 3, 'period': 'DAY', 'resetsAt': '2026-11-09T17:00:00Z'},
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('chữ hiển thị (AC2)', () {
    List<String> lines(Map<String, dynamic> j) => aiQuotaLines(AiQuota.fromJson(j)!);

    test('gói trả phí: còn x/30 trong 24 giờ, đặt lại đúng mốc cửa sổ', () {
      expect(lines(_gold), ['Còn 3/30 tin nhắn trong 24 giờ · đặt lại 00:00, 10/11']);
    });

    test('Miễn phí: tuần này, giờ đặt lại theo giờ VN', () {
      expect(lines({
        'plan': 'FREE', 'upgradeTo': 'FAMILY',
        'own': {'pool': 'FREE', 'limit': 5, 'used': 3, 'remaining': 2, 'period': 'WEEK', 'resetsAt': '2026-11-16T07:32:00Z'},
      }), ['Còn 2/5 tin nhắn trong 7 ngày · đặt lại 14:32, 16/11']);
    });

    test('Miễn phí chưa gửi tin nào: 5/5, đặt lại 7 ngày sau tin đầu', () {
      expect(lines({
        'plan': 'FREE',
        'own': {'pool': 'FREE', 'limit': 5, 'used': 0, 'remaining': 5, 'period': 'WEEK', 'resetsAt': null},
      }), ['Còn 5/5 tin nhắn trong 7 ngày · đặt lại 7 ngày sau tin nhắn đầu tiên']);
    });

    test('chủ nhóm: một dòng, dùng chung cả nhóm', () {
      expect(lines({
        'plan': 'GOLD', 'isHost': true, 'own': null,
        'group': {'pool': 'GROUP', 'limit': 30, 'used': 8, 'remaining': 22, 'period': 'DAY', 'hostPlan': 'GOLD'},
      }), ['Còn 22/30 tin nhắn trong 24 giờ · dùng chung cả nhóm · đặt lại 24 giờ sau tin nhắn đầu tiên']);
    });

    test('AC17: thành viên có gói riêng và túi nhóm: hai dòng', () {
      expect(lines({
        'plan': 'FAMILY', 'upgradeTo': 'GOLD',
        'own': {'pool': 'OWN', 'limit': 15, 'used': 15, 'remaining': 0, 'period': 'DAY'},
        'group': {'pool': 'GROUP', 'limit': 30, 'used': 8, 'remaining': 22, 'period': 'DAY'},
      }), ['Gói của bạn: còn 0/15 tin nhắn trong 24 giờ · đặt lại 24 giờ sau tin nhắn đầu tiên', 'Nhóm còn 22/30 tin nhắn trong 24 giờ']);
    });

    test('AC18: thành viên Miễn phí chỉ thấy túi nhóm', () {
      expect(lines({
        'plan': 'FREE', 'own': null,
        'group': {'pool': 'GROUP', 'limit': 15, 'used': 1, 'remaining': 14, 'period': 'DAY'},
      }), ['Nhóm còn 14/15 tin nhắn trong 24 giờ · đặt lại 24 giờ sau tin nhắn đầu tiên']);
    });

    test('AC20: chủ nhóm tắt AI thì nói rõ', () {
      expect(lines({
        'plan': 'FREE', 'aiBlockedByHost': true,
        'own': {'pool': 'FREE', 'limit': 5, 'used': 0, 'remaining': 5, 'period': 'WEEK'},
      }).last, 'Chủ nhóm đã tắt trợ lý AI dùng chung cho bạn.');
    });

    test('không đọc được (null, sai dạng) → không có model', () {
      expect(AiQuota.fromJson(null), isNull);
      expect(AiQuota.fromJson('x'), isNull);
    });
  });

  group('aiRichText', () {
    String plain(TextSpan s) => s.toPlainText();
    List<String> bold(TextSpan s) => [
          for (final c in s.children!.cast<TextSpan>())
            if (c.style?.fontWeight == FontWeight.w600) c.text!
        ];

    test('tiêu đề ### thành chữ đậm, không còn dấu #', () {
      final s = aiRichText('### 1. Vì sao?\nVì cả hai.\n## **Nguy cơ** ##\n- chảy máu');
      expect(plain(s), '1. Vì sao?\nVì cả hai.\nNguy cơ\n• chảy máu');
      expect(bold(s), ['1. Vì sao?', 'Nguy cơ']);
    });

    test('dấu # giữa câu giữ nguyên', () {
      expect(plain(aiRichText('Liều #2 uống sau ăn')), 'Liều #2 uống sau ăn');
    });
  });

  group('hộp thoại hết lượt (AC3–AC5)', () {
    test('Miễn phí: nút "Nâng cấp", giờ đặt lại của cửa sổ 7 ngày', () {
      final e = AiQuotaExhausted.fromJson(_exhausted())!;
      expect(aiUpgradeLabel(e), 'Nâng cấp');
      expect(aiLimitMessage(e), contains('14:32, 16/11'));
      expect(aiLimitMessage(e), contains('Kiểm tra tương tác thuốc vẫn dùng bình thường'));
    });

    test('Gia đình: "Nâng cấp lên Sức khỏe là Vàng", lượt mới đúng mốc 24 giờ', () {
      final e = AiQuotaExhausted.fromJson(
          _exhausted(plan: 'FAMILY', upgradeTo: 'GOLD', period: 'DAY', pool: 'GROUP', limit: 30))!;
      expect(aiUpgradeLabel(e), 'Nâng cấp lên Sức khỏe là Vàng');
      expect(aiLimitMessage(e), contains('hết 30 tin nhắn của nhóm trong 24 giờ này'));
      expect(aiLimitMessage(e), contains('Lượt mới có lúc 14:32, 16/11'));
    });

    test('Vàng: không có nút nâng cấp', () {
      expect(aiUpgradeLabel(AiQuotaExhausted.fromJson(_exhausted(plan: 'GOLD', upgradeTo: null, period: 'DAY'))!),
          isNull);
    });

    test('429 không có code (cap theo giờ) không phải hết lượt', () {
      expect(AiQuotaExhausted.fromJson({'error': 'too many requests'}), isNull);
    });
  });

  group('AiChatApi 429', () {
    AiChatApi api(http.Response res) =>
        AiChatApi(client: MockClient((_) async => res), baseUrl: 'https://be.test', accessToken: () => 'tok');

    test('AI_QUOTA_EXHAUSTED → AiQuotaExhaustedException kèm giờ đặt lại và gói', () async {
      await expectLater(
        api(_json(_exhausted(), 429)).send(const [AiTurn.user('hi')]),
        throwsA(isA<AiQuotaExhaustedException>()
            .having((e) => e.quota.plan, 'plan', 'FREE')
            .having((e) => e.quota.upgradeTo, 'upgradeTo', 'FAMILY')
            .having((e) => e.quota.resetsAt, 'resetsAt', DateTime.utc(2026, 11, 16, 7, 32))),
      );
    });

    test('429 của giới hạn theo giờ vẫn là câu "hỏi khá nhiều"', () async {
      await expectLater(
        api(_json({'error': 'too many requests'}, 429)).send(const [AiTurn.user('hi')]),
        throwsA(isA<AiChatException>()
            .having((e) => e is AiQuotaExhaustedException, 'quota', false)
            .having((e) => e.message, 'message', AiChatApi.tooMany)),
      );
    });
  });

  group('AiChatController', () {
    test('đọc lại hạn mức sau mỗi lần gửi', () async {
      var reads = 0;
      final chat = AiChatController(
          api: _FakeApi((_) async => const AiReply(reply: 'ok')),
          store: _FakeStore(),
          quota: () async => AiQuota.fromJson({..._gold, 'n': ++reads}));
      await chat.send('hỏi');
      await Future<void>.delayed(Duration.zero);
      expect(reads, 1);
      expect(chat.quota!.own!.remaining, 3);
    });

    test('hết lượt: lượt gửi có lỗi, hộp thoại được báo đúng một lần', () async {
      final chat = AiChatController(
          api: _FakeApi((_) async => throw _quotaError(_exhausted())), store: _FakeStore(), quota: () async => null);
      await chat.send('hỏi');
      expect(chat.turns.last.error, contains('Bạn đã dùng hết 5 tin nhắn'));
      expect(chat.takeExhausted()?.plan, 'FREE');
      expect(chat.takeExhausted(), isNull);
    });

    test('Giải thích thêm: vào lịch sử như phiên mới, không đụng hội thoại đang mở', () async {
      final store = _FakeStore();
      final chat = AiChatController(
          api: _FakeApi((_) async => const AiReply(reply: 'vì...')), store: store, quota: () async => null);
      await chat.send('câu đang hỏi');
      await chat.saving;
      final before = chat.turns.length;
      final r = await chat.explain(explainPairQuestion('Warfarin', 'Aspirin'));
      await chat.saving;
      expect(r.reply, 'vì...');
      expect(chat.turns.length, before);
      expect(store.created, ['câu đang hỏi', explainPairQuestion('Warfarin', 'Aspirin')]);
      expect(store.saved.last, ('s2', explainPairQuestion('Warfarin', 'Aspirin'), 'vì...'));
    });
  });

  group('màn hình', () {
    setUp(() => GoogleFonts.config.allowRuntimeFetching = false);

    testWidgets('S28 mở chi tiết hạn mức theo yêu cầu', (tester) async {
      final chat = AiChatController(
          api: _FakeApi((_) async => const AiReply(reply: 'ok')),
          store: _FakeStore(),
          quota: () async => AiQuota.fromJson(_gold));
      await tester.pumpWidget(MaterialApp(home: S28(chat: chat)));
      await tester.pump();
      expect(find.textContaining('Còn 3/30'), findsNothing);
      await tester.tap(find.byTooltip('Hạn mức trò chuyện'));
      await tester.pumpAndSettle();
      expect(find.text('Còn 3/30 tin nhắn trong 24 giờ · đặt lại 00:00, 10/11'), findsOneWidget);
    });

    testWidgets('S28 đọc lại hạn mức khi quay lại tab (vd. vừa vào nhóm / mua gói)', (tester) async {
      var reads = 0;
      final chat = AiChatController(
          api: _FakeApi((_) async => const AiReply(reply: 'ok')),
          store: _FakeStore(),
          quota: () async => AiQuota.fromJson(++reads == 1
              ? _gold
              : {
                  'plan': 'GOLD', 'isHost': true, 'own': null,
                  'group': {'pool': 'GROUP', 'limit': 30, 'used': 30, 'remaining': 0, 'period': 'DAY'},
                }));
      Widget tab(bool active) =>
          MaterialApp(home: CustomerTabActivity(active: active, child: S28(chat: chat)));
      await tester.pumpWidget(tab(true));
      await tester.pump();
      await tester.tap(find.byTooltip('Hạn mức trò chuyện'));
      await tester.pumpAndSettle();
      expect(find.text('Còn 3/30 tin nhắn trong 24 giờ · đặt lại 00:00, 10/11'), findsOneWidget);
      await tester.tap(find.text('Đóng'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(tab(false));
      await tester.pumpWidget(tab(true));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Hạn mức trò chuyện'));
      await tester.pumpAndSettle();
      expect(find.text('Còn 0/30 tin nhắn trong 24 giờ · dùng chung cả nhóm · đặt lại 24 giờ sau tin nhắn đầu tiên'), findsOneWidget);
    });

    testWidgets('S28: 429 hết lượt → hộp thoại có nút nâng cấp (Miễn phí)', (tester) async {
      final chat = AiChatController(
          api: _FakeApi((_) async => throw _quotaError(_exhausted())), store: _FakeStore(), quota: () async => null);
      await tester.pumpWidget(MaterialApp(home: S28(chat: chat)));
      await tester.enterText(find.byType(TextField), 'hỏi');
      await chat.send('hỏi');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ai-limit-dialog')), findsOneWidget);
      expect(find.text('Nâng cấp'), findsOneWidget);
    });

    testWidgets('S28: gói Vàng hết lượt → không có nút nâng cấp', (tester) async {
      final chat = AiChatController(
          api: _FakeApi((_) async => throw _quotaError(_exhausted(plan: 'GOLD', upgradeTo: null, period: 'DAY'))),
          store: _FakeStore(),
          quota: () async => null);
      await tester.pumpWidget(MaterialApp(home: S28(chat: chat)));
      await chat.send('hỏi');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ai-limit-dialog')), findsOneWidget);
      expect(find.byKey(const Key('ai-limit-upgrade')), findsNothing);
    });

    const pair = MedicationCheck(
      risk: 'HIGH',
      checked: ['Warfarin', 'Aspirin'],
      conflicts: [
        MedicationConflict(
            type: 'INTERACTION', risk: 'HIGH', drugs: ['Warfarin', 'Aspirin'], message: '⚠ Tăng nguy cơ chảy máu'),
      ],
    );

    testWidgets('AC14: S24 "Giải thích thêm" → câu trả lời trong sheet, tính 1 tin', (tester) async {
      final api = _FakeApi((_) async => const AiReply(reply: 'Hai thuốc cùng làm loãng máu.'));
      final chat = AiChatController(api: api, store: _FakeStore(), quota: () async => null);
      await tester.pumpWidget(MaterialApp(home: S24(api: _FakeCheck(pair), chat: chat)));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Giải thích thêm'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Giải thích thêm'));
      await tester.pumpAndSettle();
      expect(find.text('Hai thuốc cùng làm loãng máu.'), findsOneWidget);
      expect(api.sent.single.single.text, explainPairQuestion('Warfarin', 'Aspirin'));
    });

    testWidgets('Giải thích thêm lỗi: không báo "đã lưu", Thử lại hỏi lại được', (tester) async {
      var calls = 0;
      final api = _FakeApi((_) async {
        if (++calls == 1) throw const AiChatException(AiChatApi.busy);
        return const AiReply(reply: 'Lần hai trả lời được.');
      });
      final chat = AiChatController(api: api, store: _FakeStore(), quota: () async => null);
      await tester.pumpWidget(MaterialApp(home: S24(api: _FakeCheck(pair), chat: chat)));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Giải thích thêm'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Giải thích thêm'));
      await tester.pumpAndSettle();
      expect(find.text(AiChatApi.busy), findsOneWidget);
      expect(find.textContaining('đã được lưu vào lịch sử'), findsNothing);
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(find.text('Lần hai trả lời được.'), findsOneWidget);
      expect(find.textContaining('đã được lưu vào lịch sử'), findsOneWidget);
      expect(calls, 2);
    });

    testWidgets('AC15: hết lượt → hộp thoại hết lượt, kết quả tương tác vẫn còn', (tester) async {
      final chat = AiChatController(
          api: _FakeApi((_) async => throw _quotaError(_exhausted(plan: 'FAMILY', upgradeTo: 'GOLD', period: 'DAY'))),
          store: _FakeStore(),
          quota: () async => null);
      await tester.pumpWidget(MaterialApp(home: S24(api: _FakeCheck(pair), chat: chat)));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Giải thích thêm'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Giải thích thêm'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ai-limit-dialog')), findsOneWidget);
      expect(find.text('Nâng cấp lên Sức khỏe là Vàng'), findsOneWidget);
      expect(find.byKey(const Key('explain-sheet')), findsNothing);
      expect(find.text('Tăng nguy cơ chảy máu'), findsOneWidget);
    });
  });
}
