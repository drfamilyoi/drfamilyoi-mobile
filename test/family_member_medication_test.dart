import 'dart:convert';

import 'package:drfamilyoi_mobile_pharmacist/features/ai/medication_check.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/family/family_service.dart' show MedicationOwner;
import 'package:drfamilyoi_mobile_pharmacist/features/rx/meal_schedule.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/rx/medication_tasks.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart' show Avatar;
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_profile.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_rx.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/drug_dictionary/drug_dictionary_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const MedicationOwner _member = (
  id: '11111111-2222-3333-4444-555555555555',
  name: 'Bé An',
);
const _memberAvatar = 'https://example.invalid/an.png';
const _memberRelationship = 'Con';

Finder _hint(String text) => find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == text);

Future<void> _pumpS19(
  WidgetTester tester, {
  Map<String, dynamic>? args,
  List<MedicationOwner> owners = const [],
  Future<MedicationCheck?> Function(String, String?)? check,
}) async {
  tester.view.physicalSize = const Size(1080, 4000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    onGenerateRoute: (s) => MaterialPageRoute<void>(
      settings: RouteSettings(name: 's19', arguments: args),
      builder: (_) => S19(
        searchDrugs: (_, _) async => const DrugPage([], 0, 0),
        loadMealTimes: () async => MealTimes.defaults,
        loadOwners: () async => owners,
        check: check,
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

/// Điền đủ để qua luật kiểm của S19 rồi bấm lưu; [check] của test trả null nên không tới bước ghi.
Future<void> _submit(WidgetTester tester, String label) async {
  await tester.enterText(find.byType(TextField).first, 'Siro ho');
  await tester.pump(const Duration(milliseconds: 500));
  await tester.enterText(_hint('VD: 7'), '5');
  await tester.pump();
  await tester.ensureVisible(find.text(label));
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  group('Chuông', () {
    test('chỉ hẹn trên máy người uống', () {
      expect(MedicationTasks.armsHere(null, 'host'), isTrue);
      expect(MedicationTasks.armsHere('host', 'host'), isTrue);
      expect(MedicationTasks.armsHere('member', 'host'), isFalse);
    });
  });

  group('Kiểm an toàn', () {
    test('gửi patientId khi thêm hộ, không gửi khi của chính mình', () async {
      final sent = <Object?>[];
      final api = MedicationCheckApi(
        accessToken: () => 'token',
        client: MockClient((req) async {
          sent.add(jsonDecode(req.body));
          return http.Response('{"risk":"NONE"}', 200);
        }),
      );
      await api.check('Siro', _member.id);
      await api.check('Siro');
      expect(sent, [
        {'name': 'Siro', 'patientId': _member.id},
        {'name': 'Siro'},
      ]);
    });
  });

  group('Tủ thuốc riêng từng người', () {
    late List<Uri> requests;
    var mockTimeline = false;

    setUpAll(() async {
      SharedPreferences.setMockInitialValues({});
      requests = [];
      await Supabase.initialize(
        url: 'https://example.supabase.co',
        publishableKey: 'key',
        httpClient: MockClient((req) async {
          requests.add(req.url);
          final payload = switch (req.url.path) {
            '/auth/v1/token' => jsonEncode({
                'access_token': 'test-token',
                'refresh_token': 'test-refresh-token',
                'expires_in': 3600,
                'token_type': 'bearer',
                'user': {'id': 'owner', 'app_metadata': {}, 'user_metadata': {}},
              }),
            '/rest/v1/medication_plans' when mockTimeline => jsonEncode([
                {
                  'custom_medicine_name': 'Thuốc mẫu',
                  'medication_schedules': [
                    {'id': 'evening', 'reminder_time': '19:30:00', 'medication_logs': []},
                    {
                      'id': 'morning', 'reminder_time': '07:30:00',
                      'medication_logs': [
                        {'id': 'taken-log', 'scheduled_time': '07:30:00', 'status': 'TAKEN'},
                      ],
                    },
                  ],
                },
              ]),
            _ => '[]',
          };
          return http.Response(payload, 200, headers: {'content-type': 'application/json'}, request: req);
        }),
        authOptions: const FlutterAuthClientOptions(
          detectSessionInUri: false,
          localStorage: EmptyLocalStorage(),
        ),
      );
    });

    // RLS cho chủ nhóm đọc thuốc của thành viên: không lọc ở đây thì thuốc của con lẫn vào tủ của bố mẹ.
    test('đọc thuốc của thành viên có lọc đúng patient_id', () async {
      await MedicationTasks.fetchMedications(patientId: _member.id);
      final plans = requests.where((u) => u.path.endsWith('/medication_plans')).single;
      expect(plans.queryParameters['patient_id'], 'eq.${_member.id}');
    });

    test('chưa đăng nhập thì không đọc gì, thay vì đọc mọi thuốc RLS cho thấy', () async {
      requests.clear();
      expect(await MedicationTasks.fetchMedications(), isEmpty);
      expect(await MedicationTasks.fetchRefillStatus(), isEmpty);
      expect(requests.where((u) => u.path.endsWith('/medication_plans')), isEmpty);
    });

    test('RPC rỗng: lịch cá nhân vẫn hiện cữ đã lưu và giữ trạng thái đã uống', () async {
      mockTimeline = true;
      await Supabase.instance.client.auth.signInWithPassword(email: 'test@example.com', password: 'test');
      requests.clear();
      final doses = await MedicationTasks.fetchToday();
      expect(doses.map((dose) => dose.time), ['07:30', '19:30']);
      expect(doses.first.logId, 'taken-log');
      expect(doses.first.isTaken, isTrue);
      expect(doses.last.isTaken, isFalse);
      final plans = requests.singleWhere((u) => u.path.endsWith('/medication_plans'));
      final params = plans.queryParameters;
      expect(params['patient_id'], 'eq.owner');
      expect(params['status'], 'eq.ACTIVE');
      expect(params['start_date'], 'lte.${doses.first.date}');
      expect(params['end_date'], 'gte.${doses.first.date}');
      expect(params['medication_schedules.medication_logs.scheduled_date'], 'eq.${doses.first.date}');

      requests.clear();
      expect(await MedicationTasks.fetchToday(patientId: _member.id), isEmpty);
      expect(requests.where((u) => u.path.endsWith('/medication_plans')), isEmpty);
    });
  });

  group('S19', () {
    testWidgets('không phải chủ nhóm: không có ô "Thuốc của", kiểm cho chính mình', (tester) async {
      final asked = <String?>['chưa gọi'];
      await _pumpS19(tester, check: (_, patient) async {
        asked[0] = patient;
        return null;
      });
      expect(find.text('Thuốc của'), findsNothing);
      await _submit(tester, 'Lưu thuốc');
      expect(asked.single, isNull);
    });

    testWidgets('chủ nhóm chọn thành viên: kiểm an toàn theo đúng người đó', (tester) async {
      final asked = <String?>[];
      await _pumpS19(tester, owners: const [_member], check: (_, patient) async {
        asked.add(patient);
        return null;
      });
      expect(find.text('Thuốc của'), findsOneWidget);
      await tester.tap(find.byKey(const Key('s19-owner')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bé An').last);
      await tester.pumpAndSettle();
      await _submit(tester, 'Lưu thuốc');
      expect(asked, [_member.id]);
    });

    testWidgets('mở từ S13: khoá theo thành viên, không đổi người được', (tester) async {
      final asked = <String?>[];
      await _pumpS19(tester,
          args: {
            'patient_id': _member.id,
            'patient_name': _member.name,
            'patient_avatar_url': _memberAvatar,
            'patient_relationship': _memberRelationship,
          },
          owners: const [_member], check: (_, patient) async {
        asked.add(patient);
        return null;
      });
      final owner = find.byKey(const Key('s19-member-owner'));
      expect(find.descendant(of: owner, matching: find.text(_member.name)), findsOneWidget);
      expect(find.descendant(of: owner, matching: find.text('Con')), findsOneWidget);
      final avatar = find.descendant(of: owner, matching: find.byType(Avatar));
      expect(tester.widget<Avatar>(avatar).url, _memberAvatar);
      expect(find.byKey(const Key('s19-owner')), findsNothing);
      await _submit(tester, 'Lưu thuốc');
      expect(asked, [_member.id]);
    });

    testWidgets('mở từ đơn quét cho chính mình: không hỏi "Thuốc của", kiểm cho chính mình', (tester) async {
      final asked = <String?>['chưa gọi'];
      await _pumpS19(tester,
          args: {'ocr_review': true, 'name': 'Siro ho', 'patient_id': null},
          owners: const [_member], check: (_, patient) async {
        asked[0] = patient;
        return null;
      });
      expect(find.byKey(const Key('s19-owner')), findsNothing);
      expect(find.byKey(const ValueKey('s19-member-owner')), findsNothing);
      await _submit(tester, 'Lưu thuốc');
      expect(asked.single, isNull);
    });
  });

  group('S13', () {
    Future<void> pumpS13(WidgetTester tester, {required List<MedicationOwner> owners, List<Object?>? opened}) async {
      tester.view.physicalSize = const Size(1080, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        onGenerateRoute: (s) {
          if (s.name == 's19') {
            opened?.add(s.arguments);
            return MaterialPageRoute<void>(settings: s, builder: (_) => const Scaffold(body: Text('S19')));
          }
          return MaterialPageRoute<void>(
            settings: RouteSettings(name: 's13', arguments: {
              'id': _member.id,
              'name': _member.name,
              'avatarUrl': _memberAvatar,
              'relationship': _memberRelationship,
            }),
            builder: (_) => S13(
              loadAdherence: (_, _) async => const {},
              loadMeds: (id) async {
                expect(id, _member.id);
                return [
                  {
                    'id': 'p1',
                    'patient_id': id,
                    'name': 'Siro ho',
                    'dosage_per_time': '5 ml',
                    'alarm_times': ['07:00:00', '18:30:00'],
                  },
                ];
              },
              loadOwners: () async => owners,
            ),
          );
        },
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('chủ nhóm thấy thuốc của thành viên, thêm và sửa được', (tester) async {
      final opened = <Object?>[];
      await pumpS13(tester, owners: const [_member], opened: opened);
      expect(find.text('5 ml Siro ho'), findsOneWidget);
      expect(find.text('07:00, 18:30'), findsOneWidget);

      await tester.ensureVisible(find.text('Thêm thuốc cho Bé An'));
      await tester.tap(find.text('Thêm thuốc cho Bé An'));
      await tester.pumpAndSettle();
      expect(opened.single, {
        'patient_id': _member.id,
        'patient_name': _member.name,
        'patient_avatar_url': _memberAvatar,
        'patient_relationship': _memberRelationship,
      });

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      final medicine = find.text('5 ml Siro ho');
      await tester.ensureVisible(medicine);
      await tester.tap(medicine);
      await tester.pumpAndSettle();
      expect(opened.last, containsPair('id', 'p1'));
    });

    testWidgets('không có quyền sửa: chỉ xem, không có nút thêm', (tester) async {
      final opened = <Object?>[];
      await pumpS13(tester, owners: const [], opened: opened);
      expect(find.text('5 ml Siro ho'), findsOneWidget);
      expect(find.textContaining('Thêm thuốc cho'), findsNothing);
      await tester.tap(find.text('5 ml Siro ho'));
      await tester.pumpAndSettle();
      expect(opened, isEmpty);
    });

    test('trackingEnded nhận diện COMPLETED, INACTIVE, tracking_ended_at và hết hạn liệu trình', () {
      final today = DateTime(2026, 12, 6, 10, 30);
      expect(MedicationTasks.trackingEnded({'status': 'COMPLETED'}, now: today), isTrue);
      expect(MedicationTasks.trackingEnded({'status': 'INACTIVE'}, now: today), isTrue);
      expect(
        MedicationTasks.trackingEnded({'status': 'ACTIVE', 'tracking_ended_at': DateTime(2026, 12, 5)}, now: today),
        isTrue,
      );
      expect(
        MedicationTasks.trackingEnded({'status': 'ACTIVE', 'end_date': DateTime(2026, 12, 5)}, now: today),
        isTrue,
      );
      expect(
        MedicationTasks.trackingEnded({'status': 'ACTIVE', 'end_date': DateTime(2026, 12, 6)}, now: today),
        isFalse,
      );
      expect(
        MedicationTasks.trackingEnded(
          {'status': 'ACTIVE', 'long_term': true, 'end_date': DateTime(2025, 1, 1)},
          now: today,
        ),
        isFalse,
      );
    });

    testWidgets('S13 ẩn thuốc hết hạn, COMPLETED, INACTIVE, tracking_ended_at — khớp S18 Đang dùng', (tester) async {
      tester.view.physicalSize = const Size(1080, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final now = DateTime.now();
      final yesterday = DateTime(now.year, now.month, now.day).subtract(const Duration(days: 1));
      final tomorrow = DateTime(now.year, now.month, now.day).add(const Duration(days: 1));
      var adherenceCalls = 0;
      var medsCalls = 0;
      var meds = <Map<String, dynamic>>[
        {
          'id': 'active-1',
          'patient_id': _member.id,
          'status': 'ACTIVE',
          'end_date': tomorrow,
          'name': 'Amlodipine',
          'dosage_per_time': '1 viên',
          'alarm_times': ['08:00:00'],
        },
        {
          'id': 'long-term-1',
          'patient_id': _member.id,
          'status': 'ACTIVE',
          'long_term': true,
          'end_date': DateTime(9999, 12, 31),
          'name': 'Metformin',
          'dosage_per_time': '1 viên',
          'alarm_times': ['19:00:00'],
        },
        {
          'id': 'expired-1',
          'patient_id': _member.id,
          'status': 'ACTIVE',
          'end_date': yesterday,
          'name': 'Thuốc hết liệu trình',
          'dosage_per_time': '1 viên',
          'alarm_times': ['07:00:00'],
        },
        {
          'id': 'completed-1',
          'patient_id': _member.id,
          'status': 'COMPLETED',
          'end_date': tomorrow,
          'name': 'Thuốc đã kết thúc',
          'dosage_per_time': '1 viên',
          'alarm_times': ['09:00:00'],
        },
        {
          'id': 'inactive-1',
          'patient_id': _member.id,
          'status': 'INACTIVE',
          'end_date': tomorrow,
          'name': 'Thuốc đã xoá',
          'dosage_per_time': '1 viên',
          'alarm_times': ['10:00:00'],
        },
        {
          'id': 'ended-at-1',
          'patient_id': _member.id,
          'status': 'ACTIVE',
          'tracking_ended_at': yesterday,
          'end_date': tomorrow,
          'name': 'Thuốc đã dừng theo dõi',
          'dosage_per_time': '1 viên',
          'alarm_times': ['11:00:00'],
        },
      ];

      await tester.pumpWidget(MaterialApp(
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          settings: RouteSettings(name: 's13', arguments: {
            'id': _member.id,
            'name': _member.name,
          }),
          builder: (_) => S13(
            loadAdherence: (_, _) async {
              adherenceCalls++;
              return const {};
            },
            loadMeds: (_) async {
              medsCalls++;
              return meds;
            },
            loadOwners: () async => const [_member],
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('1 viên Amlodipine'), findsOneWidget);
      expect(find.text('1 viên Metformin'), findsOneWidget);
      expect(find.textContaining('Thuốc hết liệu trình'), findsNothing);
      expect(find.textContaining('Thuốc đã kết thúc'), findsNothing);
      expect(find.textContaining('Thuốc đã xoá'), findsNothing);
      expect(find.textContaining('Thuốc đã dừng theo dõi'), findsNothing);

      // Khi mọi thuốc đều đã kết thúc và kéo làm mới: S13 cập nhật sang trạng thái trống.
      meds = [meds[2]];
      await tester.drag(find.byType(RefreshIndicator), const Offset(0, 500));
      await tester.pumpAndSettle();
      expect(adherenceCalls, greaterThanOrEqualTo(2));
      expect(medsCalls, greaterThanOrEqualTo(2));
      expect(find.text('Bé An chưa có thuốc nào.'), findsOneWidget);
    });
  });
}
