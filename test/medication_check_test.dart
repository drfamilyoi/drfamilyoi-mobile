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
  Future<MedicationCheck> check([String? name, String? patientId]) {
    asked.add(name);
    return handler(name);
  }
}

class _FakeChat extends AiChatApi {
  _FakeChat(this.reply) : super(accessToken: () => 'tok');
  final AiReply reply;
  final sent = <List<AiTurn>>[];
  @override
  Future<AiReply> send(List<AiTurn> turns, {bool fallback = false}) async {
    sent.add(turns);
    return reply;
  }
}

/// Một nút gọi checkBeforeSaving; [result] giữ "có lưu tiếp không" (khác null).
class _SaveButton extends StatelessWidget {
  const _SaveButton(this.api, this.result);
  final MedicationCheckApi api;
  final List<bool> result;
  @override
  Widget build(BuildContext context) => Scaffold(
        body: TextButton(
          onPressed: () async => result.add(await checkBeforeSaving(context, 'Augmentin', api: api) != null),
          child: const Text('Lưu'),
        ),
      );
}

/// Cặp tuyển chọn (044) và lưu ý thực phẩm, đúng hình BE trả khi lưu Warfarin đang dùng Aspirin.
final _curatedJson = {
  'risk': 'HIGH',
  'conflicts': [
    {
      'type': 'INTERACTION',
      'risk': 'HIGH',
      'drugs': ['Warfarin', 'Aspirin'],
      'about': null,
      'evidence': '',
      'message': '⚠ Warfarin + Aspirin: Dùng chung làm tăng rõ nguy cơ chảy máu. Hỏi bác sĩ.',
      'source': 'Tờ HDSD Coumadin (warfarin), FDA',
    },
  ],
  'checked': ['Warfarin', 'Aspirin'],
  'unverified': [],
  'ingredients': {
    'Warfarin': ['Warfarin'],
    'Aspirin': ['Aspirin'],
  },
  'uncheckedProfile': [],
  'foods': [
    {
      'type': 'FOOD',
      'risk': 'CAUTION',
      'drugs': ['Warfarin'],
      'about': 'giau_vitamin_k',
      'evidence': '',
      'message': '⚠ Đang dùng Warfarin: Rau lá xanh giàu vitamin K làm giảm tác dụng chống đông. Ăn đều mỗi ngày.',
      'source': 'Tờ HDSD Coumadin (warfarin), FDA — Hướng dẫn cho người bệnh',
    },
  ],
};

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

    test('S22 gửi cả lô bằng names (DFOI-343)', () async {
      late http.Request sent;
      final api = MedicationCheckApi(
          client: MockClient((req) async {
            sent = req;
            return _json({'risk': 'NONE', 'conflicts': [], 'checked': [], 'unverified': [], 'ingredients': {}});
          }),
          accessToken: () => 'tok');
      await api.checkAll(['Hapacol', 'Augmentin']);
      expect(jsonDecode(sent.body), {'names': ['Hapacol', 'Augmentin']});
    });
  });

  group('MedicationCheck.involves', () {
    final check = MedicationCheck.fromJson({
      'risk': 'HIGH',
      'conflicts': [],
      'checked': ['Hapacol', 'Augmentin', 'Panadol'],
      'ingredients': {
        'Hapacol': ['Paracetamol'],
        'Augmentin': ['Amoxicilin'],
        'Panadol': ['Paracetamol'],
      },
    });
    MedicationConflict c(String type, List<String> drugs) =>
        MedicationConflict(type: type, risk: 'CAUTION', drugs: drugs, message: '');

    test('theo hoạt chất của thuốc, hoặc theo tên biệt dược (dị ứng thành phần)', () {
      expect(check.involves(c('DUPLICATE', ['Paracetamol']), 'Hapacol'), isTrue);
      expect(check.involves(c('DUPLICATE', ['Paracetamol']), 'Augmentin'), isFalse);
      expect(check.involves(c('ALLERGY', ['Augmentin 625mg']), 'Augmentin'), isTrue);
      expect(check.involves(c('INTERACTION', ['Amoxicilin', 'Warfarin']), 'Augmentin'), isTrue);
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

    test('cặp tuyển chọn có nguồn, lưu ý thực phẩm đọc riêng; BE cũ không có thì rỗng', () {
      final c = MedicationCheck.fromJson(_curatedJson);
      expect(c.conflicts.single.source, 'Tờ HDSD Coumadin (warfarin), FDA');
      expect(c.foods.single.type, 'FOOD');
      expect(c.foods.single.about, 'giau_vitamin_k');
      final old = MedicationCheck.fromJson(_conflictJson);
      expect(old.foods, isEmpty);
      expect(old.conflicts.first.source, '');
    });

    test('sau khi lưu chỉ mở lại S23 khi còn lưu ý thực phẩm chưa hiện', () {
      final foodsOnly = MedicationCheck.fromJson({..._curatedJson, 'risk': 'NONE', 'conflicts': []});
      expect(notesAfterSave(foodsOnly)?.check, same(foodsOnly));
      expect(notesAfterSave(MedicationCheck.fromJson(_curatedJson)), isNull, reason: 'S23 trước khi lưu đã hiện');
      expect(notesAfterSave(const MedicationCheck(checked: ['Augmentin'])), isNull);
    });
  });

  group('groupConflicts (DFOI-287)', () {
    MedicationConflict c(String type, String risk, List<String> drugs, {String? about, String evidence = '', String source = ''}) =>
        MedicationConflict(type: type, risk: risk, drugs: drugs, about: about, evidence: evidence, message: '$type $risk', source: source);

    test('A–B, B–A và cặp tuyển chọn của cùng hai thuốc gộp làm một, giữ mức nặng nhất và mọi nguồn', () {
      final g = groupConflicts([
        c('INTERACTION', 'CAUTION', ['Warfarin', 'Aspirin'], evidence: 'Câu trong chuyên luận Warfarin'),
        c('INTERACTION', 'CAUTION', ['aspirin', 'warfarin'], evidence: 'Câu trong chuyên luận Aspirin'),
        c('INTERACTION', 'HIGH', ['Aspirin', 'Warfarin'], source: 'Tờ HDSD Warfarin'),
        c('INTERACTION', 'CAUTION', ['Warfarin', 'Aspirin'], evidence: 'Câu trong chuyên luận Warfarin'),
      ]);
      expect(g, hasLength(1));
      expect(g.single.risk, 'HIGH');
      expect(g.single.first.message, 'INTERACTION HIGH');
      expect(g.single.evidence, ['Câu trong chuyên luận Warfarin', 'Câu trong chuyên luận Aspirin']);
      expect(g.single.sources, ['Tờ HDSD Warfarin']);
    });

    test('khác dị ứng hoặc khác cặp thì không gộp; nặng trước, rồi dị ứng → bệnh nền → tương tác', () {
      final g = groupConflicts([
        c('INTERACTION', 'CAUTION', ['A', 'B']),
        c('CONDITION', 'CAUTION', ['A'], about: 'Suy thận'),
        c('ALLERGY', 'HIGH', ['A'], about: 'Penicillin'),
        c('ALLERGY', 'HIGH', ['A'], about: 'penicillin '),
        c('ALLERGY', 'CAUTION', ['A'], about: 'Sulfa'),
        c('INTERACTION', 'HIGH', ['A', 'C']),
        c('INTERACTION', 'CAUTION', ['D', 'E']),
      ]);
      expect([for (final x in g) '${x.first.type}/${x.risk}/${x.first.about ?? x.first.drugs.join('+')}'], [
        'ALLERGY/HIGH/Penicillin',
        'INTERACTION/HIGH/A+C',
        'ALLERGY/CAUTION/Sulfa',
        'CONDITION/CAUTION/Suy thận',
        'INTERACTION/CAUTION/A+B',
        'INTERACTION/CAUTION/D+E', // hoà thì giữ thứ tự gặp
      ]);
    });

    test('rỗng thì rỗng', () => expect(groupConflicts(const []), isEmpty));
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
      expect(find.text('Thuốc này xung đột với tiền sử dị ứng'), findsOneWidget);
      expect(find.text('Mức cao'), findsWidgets);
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
      expect(await run(tester, api, tapOnS23: 'Huỷ, không lưu'), [false]);
    });

    // DFOI-226: S19 toast "Đã lưu" ngay sau khi kiểm, mà toast sau xoá toast trước — nên điều
    // chưa kiểm được phải nằm trong chính toast sau khi lưu ([toastSaved]), không toast riêng.
    Future<void> saveThenToast(WidgetTester tester, _FakeCheck api) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      await tester.pumpWidget(MaterialApp(
        scaffoldMessengerKey: scaffoldMessengerKey,
        routes: {'s23': (_) => const S23()},
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                final check = await checkBeforeSaving(context, 'Augmentin', api: api);
                if (check != null) toastSaved(check, 'Augmentin');
              },
              child: const Text('Lưu'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('Lưu'));
      await tester.pumpAndSettle();
    }

    testWidgets('máy chủ bận vẫn cho lưu, và toast sau khi lưu nói là chưa kiểm', (tester) async {
      final api = _FakeCheck((_) async => throw const AiChatException(AiChatApi.busy));
      await saveThenToast(tester, api);
      expect(find.byType(S23), findsNothing);
      expect(find.text(notCheckedNote), findsOneWidget);
    });

    testWidgets('không xung đột nhưng thuốc mới chưa tra được: lưu, toast nói rõ', (tester) async {
      final api = _FakeCheck((_) async => const MedicationCheck(checked: ['Augmentin'], unverified: ['Augmentin']));
      await saveThenToast(tester, api);
      expect(find.textContaining('Đã lưu lịch nhắc thuốc. Chưa đối chiếu được Augmentin'), findsOneWidget);
    });

    testWidgets('không xung đột nhưng hồ sơ có mục quá ngắn: lưu, toast nói rõ', (tester) async {
      final api = _FakeCheck((_) async => const MedicationCheck(checked: ['Augmentin'], uncheckedProfile: ['Gan']));
      await saveThenToast(tester, api);
      expect(find.textContaining('Chưa kiểm được với: Gan'), findsOneWidget);
    });

    testWidgets('kiểm sạch: toast "Đã lưu" thường', (tester) async {
      final api = _FakeCheck((_) async => const MedicationCheck(checked: ['Augmentin']));
      await saveThenToast(tester, api);
      expect(find.text('Đã lưu lịch nhắc thuốc'), findsOneWidget);
    });

    testWidgets('có xung đột, "Vẫn lưu": S23 đã nói hết, toast "Đã lưu" thường', (tester) async {
      final api = _FakeCheck((_) async => MedicationCheck.fromJson(_conflictJson));
      await saveThenToast(tester, api);
      await tester.ensureVisible(find.text('Vẫn lưu'));
      await tester.tap(find.text('Vẫn lưu'));
      await tester.pumpAndSettle();
      expect(find.text('Đã lưu lịch nhắc thuốc'), findsOneWidget);
    });

    testWidgets('cặp tuyển chọn: S23 hiện nguồn thay câu chuyên luận, kèm lưu ý thực phẩm', (tester) async {
      final api = _FakeCheck((_) async => MedicationCheck.fromJson(_curatedJson));
      await run(tester, api);
      expect(find.text('Mức cao'), findsWidgets);
      expect(find.text('Nguồn: Tờ HDSD Coumadin (warfarin), FDA'), findsOneWidget);
      expect(find.textContaining('Chuyên luận ghi'), findsNothing);
      expect(find.text('Lưu ý thực phẩm'), findsOneWidget);
      expect(find.textContaining('Đang dùng Warfarin: Rau lá xanh'), findsOneWidget);
      expect(find.text('Vẫn lưu'), findsOneWidget);
    });

    testWidgets('kiểm sạch thì không toast', (tester) async {
      final api = _FakeCheck((_) async => const MedicationCheck(checked: ['Augmentin']));
      expect(await run(tester, api), [true]);
      expect(find.byType(SnackBar), findsNothing);
    });
  });

  group('S23 sau khi lưu', () {
    testWidgets('chỉ lưu ý thực phẩm, không hỏi lưu; "Xong" về màn đã mở S19', (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      final check = MedicationCheck.fromJson({..._curatedJson, 'risk': 'NONE', 'conflicts': []});
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).pushNamed('s23', arguments: SavedWithNotes(check)),
            child: const Text('mở'),
          ),
        ),
        onGenerateRoute: (s) => s.name == 's23' ? MaterialPageRoute(builder: (_) => const S23(), settings: s) : null,
      ));
      await tester.tap(find.text('mở'));
      await tester.pumpAndSettle();
      expect(find.text('Đã lưu lịch nhắc Warfarin.'), findsOneWidget);
      expect(find.textContaining('Đang dùng Warfarin: Rau lá xanh'), findsOneWidget);
      expect(find.text('Nguồn: Tờ HDSD Coumadin (warfarin), FDA — Hướng dẫn cho người bệnh'), findsOneWidget);
      expect(find.text('Vẫn lưu'), findsNothing);
      expect(find.text('VÌ SAO'), findsNothing);
      await tester.ensureVisible(find.text('Xong'));
      await tester.tap(find.text('Xong'));
      await tester.pumpAndSettle();
      expect(find.text('mở'), findsOneWidget); // về màn đã mở, không thêm S18
      expect(find.text('Đã lưu lịch nhắc Warfarin.'), findsNothing);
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
      expect(find.text('Hỏi dược sĩ'), findsOneWidget);
    });
  });

  group('S24', () {
    testWidgets('tóm tắt theo mức độ, chi tiết theo nhóm; lỗi thì có nút thử lại', (tester) async {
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
      expect(find.text('3 thuốc'), findsOneWidget);
      expect(find.text('AUG'), findsNothing); // không còn ma trận
      expect(find.text('1 mức cao'), findsOneWidget);
      expect(find.text('1 cần lưu ý'), findsOneWidget);
      expect(find.text('Danh sách thuốc'), findsNothing);
      expect(find.text('Augmentin'), findsNothing);
      expect(find.text('Xyzamol'), findsNothing);
      expect(find.text('Chưa đối chiếu được 1 thuốc.'), findsOneWidget);
      expect(find.textContaining('Chưa kiểm được với: Gan'), findsOneWidget);
      final evidence = find.text('Chuyên luận ghi: “Dùng cùng warfarin có thể làm tăng INR.”');
      expect(evidence, findsNothing);
      final sources = find.text('Căn cứ và nguồn').last;
      await tester.ensureVisible(sources);
      await tester.tap(sources);
      await tester.pumpAndSettle();
      expect(evidence, findsOneWidget);
    });

    testWidgets('cảnh báo trùng (A–B và B–A) chỉ hiện một lần', (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      final dup = Map<String, dynamic>.from(_conflictJson);
      final pair = (_conflictJson['conflicts'] as List)[1] as Map<String, dynamic>;
      dup['conflicts'] = [
        ...(_conflictJson['conflicts'] as List),
        {...pair, 'drugs': ['Warfarin', 'Amoxicilin'], 'evidence': 'Câu thứ hai.'},
      ];
      await tester.pumpWidget(MaterialApp(home: S24(api: _FakeCheck((_) async => MedicationCheck.fromJson(dup)))));
      await tester.pumpAndSettle();
      expect(find.text(pair['message'].toString().replaceFirst('⚠ ', '')), findsOneWidget);
      final sources = find.text('Căn cứ và nguồn').last;
      await tester.ensureVisible(sources);
      await tester.tap(sources);
      await tester.pumpAndSettle();
      expect(find.text('Chuyên luận ghi: “Câu thứ hai.”'), findsOneWidget);
      expect(find.text('1 mức cao'), findsOneWidget);
      expect(find.text('1 cần lưu ý'), findsOneWidget);
    });

    testWidgets('S24 shows food notes and keeps sources expandable at large text', (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(350, 740);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final result = MedicationCheck.fromJson(_curatedJson);
      await tester.pumpWidget(MaterialApp(home: S24(api: _FakeCheck((_) async => result))));
      await tester.pumpAndSettle();

      expect(find.text('Mức cao'), findsOneWidget);
      expect(find.text('Lưu ý thực phẩm'), findsOneWidget);
      final source = find.text('Nguồn: Tờ HDSD Coumadin (warfarin), FDA');
      expect(source, findsNothing);
      final disclosure = find.text('Căn cứ và nguồn');
      await tester.ensureVisible(disclosure);
      await tester.tap(disclosure);
      await tester.pumpAndSettle();
      expect(source, findsOneWidget);
      expect(find.text('Chưa được dược sĩ duyệt'), findsOneWidget);
      expect(tester.takeException(), isNull);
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
    testWidgets('không xung đột nhưng có thuốc chưa kiểm thì nói rõ, giới hạn ở thuốc đã kiểm', (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      await tester.pumpWidget(MaterialApp(
          home: S24(
              api: _FakeCheck((_) async => const MedicationCheck(
                    checked: ['Warfarin', 'Xyzamol'],
                    unverified: ['Xyzamol'],
                    ingredients: {'Warfarin': ['Warfarin']},
                  )))));
      await tester.pumpAndSettle();
      expect(find.text('Danh sách thuốc'), findsNothing);
      expect(find.text('Xyzamol'), findsNothing);
      expect(find.text('Chưa đối chiếu được 1 thuốc.'), findsOneWidget);
      expect(find.textContaining('của các thuốc đã kiểm'), findsOneWidget);
    });

    testWidgets('mọi thuốc đều chưa kiểm thì không nói "không thấy tương tác"', (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      await tester.pumpWidget(MaterialApp(
          home: S24(
              api: _FakeCheck((_) async => const MedicationCheck(
                    checked: ['Xyzamol', 'Abcmol'],
                    unverified: ['Xyzamol', 'Abcmol'],
                  )))));
      await tester.pumpAndSettle();
      expect(find.textContaining('Chưa kiểm được thuốc nào'), findsOneWidget);
      expect(find.textContaining('Không thấy tương tác'), findsNothing);
      expect(find.text('Xyzamol'), findsNothing);
      expect(find.text('Abcmol'), findsNothing);
    });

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
