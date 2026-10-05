import 'dart:convert';

import 'package:drfamilyoi_mobile_pharmacist/features/ai/ai_chat_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/ai/medication_check.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart' show scaffoldMessengerKey;
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_safety.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(Object body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status, headers: {'content-type': 'application/json'});

/// Đúng hình BE trả cho Augmentin khi đang dùng Warfarin và dị ứng Penicillin.
final _conflictJson = {
  'risk': 'HIGH',
  'conflicts': [
    {
      'type': 'ALLERGY',
      'risk': 'HIGH',
      'drugs': ['Amoxicilin'],
      'about': 'Penicillin',
      'evidence': 'Kháng sinh nhóm beta-lactam, aminopenicilin',
      'message': '⚠ Hồ sơ của bạn ghi dị ứng Penicillin; chuyên luận Amoxicilin có nhắc tới Penicillin. Hãy hỏi dược sĩ trước khi dùng.',
    },
    {
      'type': 'INTERACTION',
      'risk': 'CAUTION',
      'drugs': ['Amoxicilin', 'Warfarin'],
      'about': null,
      'evidence': 'Dùng cùng warfarin có thể làm tăng INR.',
      'message': '⚠ Chuyên luận Amoxicilin và Warfarin có nhắc tương tác với nhau. Hãy hỏi dược sĩ trước khi dùng chung.',
    },
  ],
  'checked': ['Augmentin', 'Warfarin', 'Xyzamol'],
  'unverified': ['Xyzamol'],
  'ingredients': {
    'Augmentin': ['Amoxicilin', 'Acid clavulanic'],
    'Warfarin': ['Warfarin'],
    'Xyzamol': [],
  },
};

class _FakeCheck extends MedicationCheckApi {
  _FakeCheck(this.handler) : super(accessToken: () => 'tok');
  final Future<MedicationCheck> Function(String? name) handler;
  final asked = <String?>[];
  @override
  Future<MedicationCheck> check([String? name]) {
    asked.add(name);
    return handler(name);
  }
}

class _FakeChat extends AiChatApi {
  _FakeChat(this.reply) : super(accessToken: () => 'tok');
  final AiReply reply;
  final sent = <List<AiTurn>>[];
  @override
  Future<AiReply> send(List<AiTurn> turns) async {
    sent.add(turns);
    return reply;
  }
}

/// Một nút gọi checkBeforeSaving; [result] giữ câu trả lời.
class _SaveButton extends StatelessWidget {
  const _SaveButton(this.api, this.result);
  final MedicationCheckApi api;
  final List<bool> result;
  @override
  Widget build(BuildContext context) => Scaffold(
        body: TextButton(
          onPressed: () async => result.add(await checkBeforeSaving(context, 'Augmentin', api: api)),
          child: const Text('Lưu'),
        ),
      );
}

void main() {
  group('MedicationCheckApi', () {
    test('gửi tên kèm token, đọc đủ trường', () async {
      late http.Request sent;
      final api = MedicationCheckApi(
        client: MockClient((req) async {
          sent = req;
          return _json(_conflictJson);
        }),
        baseUrl: 'https://be.test/',
        accessToken: () => 'tok',
      );
      final c = await api.check('Augmentin');
      expect(sent.url.toString(), 'https://be.test/ai/medication-check');
      expect(sent.headers['Authorization'], 'Bearer tok');
      expect(jsonDecode(sent.body), {'name': 'Augmentin'});
      expect(c.risk, 'HIGH');
      expect(c.conflicts.map((x) => x.type), ['ALLERGY', 'INTERACTION']);
      expect(c.conflicts.last.evidence, 'Dùng cùng warfarin có thể làm tăng INR.');
      expect(c.unverified, ['Xyzamol']);
    });

    test('không tên thì body rỗng (S24 kiểm các thuốc đang dùng)', () async {
      late http.Request sent;
      final api = MedicationCheckApi(
          client: MockClient((req) async {
            sent = req;
            return _json({'risk': 'NONE', 'conflicts': [], 'checked': [], 'unverified': [], 'ingredients': {}});
          }),
          accessToken: () => 'tok');
      await api.check();
      expect(jsonDecode(sent.body), <String, dynamic>{});
    });

    test('401 → hết phiên; lỗi khác, JSON hỏng → bận; không phiên thì không gọi mạng', () async {
      Future<Object> fails(http.Response res) async {
        try {
          await MedicationCheckApi(client: MockClient((_) async => res), accessToken: () => 'tok').check('x');
          return 'no error';
        } on AiChatException catch (e) {
          return e.message;
        }
      }

      expect(await fails(_json({}, 401)), AiChatApi.expired);
      expect(await fails(_json({}, 502)), checkBusy);
      expect(await fails(http.Response('<html>', 200)), checkBusy);
      var called = false;
      final none = MedicationCheckApi(
          client: MockClient((_) async {
            called = true;
            return _json({});
          }),
          accessToken: () => null);
      await expectLater(none.check('x'), throwsA(isA<AiChatException>()));
      expect(called, isFalse);
    });

    test('uncheckedProfile được đọc; thiếu thì rỗng; label ghép tên thuốc với hoạt chất', () {
      final c = MedicationCheck.fromJson({..._conflictJson, 'uncheckedProfile': ['Gan', 'Sữa']});
      expect(c.uncheckedProfile, ['Gan', 'Sữa']);
      expect(MedicationCheck.fromJson(_conflictJson).uncheckedProfile, isEmpty);
      expect(c.label('Amoxicilin'), 'Augmentin (Amoxicilin)');
      expect(c.label('Warfarin'), 'Warfarin');
      expect(c.label('Lạ'), 'Lạ');
      expect(uncheckedNote(['Gan']), contains('Chưa kiểm được với: Gan'));
    });

    test('MedicationConflict.fromJson không ném khi trường sai kiểu', () {
      final c = MedicationConflict.fromJson({'type': 'ALLERGY', 'about': 5, 'evidence': 1, 'message': []});
      expect(c.about, isNull);
      expect(c.evidence, '');
      expect(c.message, '');
    });

    test('ô ma trận: tương tác giữa hoạt chất ánh xạ về đúng thuốc trong lịch', () {
      final c = MedicationCheck.fromJson(_conflictJson);
      expect(c.interactionBetween('Augmentin', 'Warfarin')?.drugs, ['Amoxicilin', 'Warfarin']);
      expect(c.interactionBetween('Warfarin', 'Augmentin'), isNotNull);
      expect(c.interactionBetween('Warfarin', 'Xyzamol'), isNull);
    });
  });

  group('checkBeforeSaving', () {
    Future<List<bool>> run(WidgetTester tester, _FakeCheck api, {String? tapOnS23}) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      final result = <bool>[];
      await tester.pumpWidget(MaterialApp(
        scaffoldMessengerKey: scaffoldMessengerKey,
        routes: {'s23': (_) => const S23()},
        home: _SaveButton(api, result),
      ));
      await tester.tap(find.text('Lưu'));
      await tester.pumpAndSettle();
      if (tapOnS23 != null) {
        await tester.ensureVisible(find.text(tapOnS23));
        await tester.tap(find.text(tapOnS23));
        await tester.pumpAndSettle();
      }
      return result;
    }

    testWidgets('không xung đột thì lưu luôn, không mở S23', (tester) async {
      final api = _FakeCheck((_) async => const MedicationCheck(checked: ['Augmentin']));
      expect(await run(tester, api), [true]);
      expect(find.byType(S23), findsNothing);
      expect(api.asked, ['Augmentin']);
    });

    testWidgets('có xung đột: S23 hiện cả hai cảnh báo kèm câu chuyên luận; "Vẫn lưu" = lưu', (tester) async {
      final api = _FakeCheck((_) async => MedicationCheck.fromJson({..._conflictJson, 'uncheckedProfile': ['Gan']}));
      GoogleFonts.config.allowRuntimeFetching = false;
      final result = <bool>[];
      await tester.pumpWidget(MaterialApp(routes: {'s23': (_) => const S23()}, home: _SaveButton(api, result)));
      await tester.tap(find.text('Lưu'));
      await tester.pumpAndSettle();
      expect(find.text('Xung đột với tiền sử dị ứng'), findsOneWidget);
      expect(find.text('MỨC ĐỘ CAO'), findsOneWidget); // Tag viết hoa
      expect(find.text('Dị ứng Penicillin'), findsOneWidget);
      expect(find.text('Augmentin (Amoxicilin)'), findsNWidgets(2)); // vế thuốc của cả hai xung đột
      expect(find.textContaining('Chưa kiểm được với: Gan'), findsOneWidget);
      expect(find.text('Chuyên luận ghi: “Dùng cùng warfarin có thể làm tăng INR.”'), findsOneWidget);
      expect(find.text('Chưa đối chiếu được với dữ liệu thuốc: Xyzamol.'), findsOneWidget);
      await tester.ensureVisible(find.text('Vẫn lưu'));
      await tester.tap(find.text('Vẫn lưu'));
      await tester.pumpAndSettle();
      expect(result, [true]);
    });

    testWidgets('có xung đột, bấm "Huỷ" = không lưu', (tester) async {
      final api = _FakeCheck((_) async => MedicationCheck.fromJson(_conflictJson));
      expect(await run(tester, api, tapOnS23: 'Huỷ'), [false]);
    });

    testWidgets('máy chủ bận vẫn cho lưu', (tester) async {
      final api = _FakeCheck((_) async => throw const AiChatException(AiChatApi.busy));
      expect(await run(tester, api), [true]);
      expect(find.byType(S23), findsNothing);
      expect(find.text(notCheckedNote), findsOneWidget);
    });

    testWidgets('không xung đột nhưng thuốc mới chưa tra được: lưu, kèm toast', (tester) async {
      final api = _FakeCheck((_) async => const MedicationCheck(checked: ['Augmentin'], unverified: ['Augmentin']));
      expect(await run(tester, api), [true]);
      expect(find.textContaining('Chưa đối chiếu được Augmentin'), findsOneWidget);
    });

    testWidgets('không xung đột nhưng hồ sơ có mục quá ngắn: lưu, kèm toast', (tester) async {
      final api = _FakeCheck((_) async => const MedicationCheck(checked: ['Augmentin'], uncheckedProfile: ['Gan']));
      expect(await run(tester, api), [true]);
      expect(find.textContaining('Chưa kiểm được với: Gan'), findsOneWidget);
    });

    testWidgets('kiểm sạch thì không toast', (tester) async {
      final api = _FakeCheck((_) async => const MedicationCheck(checked: ['Augmentin']));
      expect(await run(tester, api), [true]);
      expect(find.byType(SnackBar), findsNothing);
    });
  });

  group('S23 không có kết quả', () {
    testWidgets('không hỏi "Vẫn lưu", dẫn sang ma trận', (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      await tester.pumpWidget(const MaterialApp(home: S23()));
      await tester.pumpAndSettle();
      expect(find.text('Chưa có kết quả kiểm tra.'), findsOneWidget);
      expect(find.text('Vẫn lưu'), findsNothing);
      expect(find.text('VÌ SAO'), findsNothing);
      expect(find.text('Xem tương tác đa thuốc'), findsOneWidget);
      expect(find.text('Hỏi dược sĩ ngay'), findsOneWidget);
    });
  });

  group('S24', () {
    testWidgets('ma trận đủ thuốc, chi tiết xung đột; lỗi thì có nút thử lại', (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      var fail = true;
      final api = _FakeCheck((_) async {
        if (fail) throw const AiChatException(AiChatApi.busy);
        return MedicationCheck.fromJson({..._conflictJson, 'uncheckedProfile': ['Gan']});
      });
      await tester.pumpWidget(MaterialApp(home: S24(api: api)));
      await tester.pumpAndSettle();
      expect(find.text(AiChatApi.busy), findsOneWidget);

      fail = false;
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(api.asked, [null, null]); // không kèm tên: chỉ các thuốc đang dùng
      expect(find.text('3 THUỐC'), findsOneWidget);
      expect(find.text('AUG'), findsOneWidget); // chỉ nhãn cột; hàng ghi tên đầy đủ
      expect(find.text('Augmentin'), findsOneWidget);
      expect(find.textContaining('Chưa kiểm được với: Gan'), findsOneWidget);
      expect(find.text('Chuyên luận ghi: “Dùng cùng warfarin có thể làm tăng INR.”'), findsOneWidget);
    });

    testWidgets('không có thuốc nào trong lịch thì nói vậy', (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      await tester.pumpWidget(MaterialApp(home: S24(api: _FakeCheck((_) async => const MedicationCheck()))));
      await tester.pumpAndSettle();
      expect(find.textContaining('Chưa có thuốc nào trong lịch'), findsOneWidget);
    });

    // Kiểm trên dữ liệu thật 05/10: chỉ 8/25 cặp tương tác kinh điển được bắt, vì phần
    // tương tác của nhiều chuyên luận trống hoặc rất ngắn. "Không thấy" không được đọc
    // thành "an toàn".
    testWidgets('không thấy xung đột thì nói rõ là chưa đủ để kết luận an toàn', (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      await tester.pumpWidget(MaterialApp(
          home: S24(
              api: _FakeCheck((_) async => const MedicationCheck(
                    checked: ['Warfarin', 'Augmentin'],
                    ingredients: {
                      'Warfarin': ['Warfarin'],
                      'Augmentin': ['Amoxicilin'],
                    },
                  )))));
      await tester.pumpAndSettle();
      expect(find.textContaining('chưa đủ để kết luận là an toàn'), findsOneWidget);
      expect(find.text('Không thấy trong dữ liệu'), findsOneWidget);
      expect(find.text('Không thấy tương tác'), findsNothing);
    });
  });

  group('S27', () {
    testWidgets('gửi đúng câu giải thích, hiện câu trả lời, nguồn và lời miễn trừ', (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      final api = _FakeChat(const AiReply(
        reply: '**Metformin**: hạ đường huyết. Uống 1 viên lúc 08:00 và 20:00, sau ăn.',
        citations: [AiCitation('monograph', 'm-metf', 'Chuyên luận Metformin')],
      ));
      await tester.pumpWidget(MaterialApp(home: S27(api: api)));
      await tester.pumpAndSettle();
      expect(api.sent.single.single.text, explainQuestion);
      expect(find.textContaining('hạ đường huyết', findRichText: true), findsOneWidget);
      expect(find.text('Chuyên luận Metformin'), findsOneWidget);
      expect(find.textContaining('không thay thế tư vấn'), findsOneWidget);
    });
  });
}
