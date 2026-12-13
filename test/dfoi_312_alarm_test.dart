// DFOI-312 + lỗi chuông chồng màn: một màn S25 cho mọi liều đang reo, chuông chỉ tắt khi
// màn đã xử lý hết các liều của nó.
//
// Lỗi cũ, tái hiện bằng tay (dev trước PR này): hẹn 2–3 thuốc cùng một phút, mở app. Liều
// đầu mở S25, liều sau mở màn chuông native đè lên (hoặc S14 chồng lên S25). Bấm "Tôi đã
// uống" ở màn đang thấy thì stopAlarm() tắt cả chuông, hoặc S25 phía dưới (dispose sau
// cùng) tắt mất chuông của liều vừa đến — một màn mất tiếng, một màn còn treo.
// Test "liều reo sau gộp vào S25 đang mở" dưới đây là bản tự động của bước đó.
import 'dart:convert';
import 'package:drfamilyoi_mobile_pharmacist/features/rx/medication_tasks.dart';
import 'package:drfamilyoi_mobile_pharmacist/mode_switch.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_safety.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _sched = '22222222-2222-2222-2222-22222222222';

String _p(int id, String name, {String dose = '', String note = ''}) => MedicationTasks.payloadForTest(id, name,
    scheduleId: '$_sched$id', time: '19:00', dose: dose, note: note);

void main() {
  group('payload một liều (DFOI-312)', () {
    test('liều và ghi chú bữa ăn đi cùng chuông, tên có dấu và ký tự đặc biệt', () {
      final d = MedicationTasks.parsePayload(
          _p(1, 'Atorvastatin 20mg (Lipitor) – viên nén bao phim', dose: '½ viên', note: 'Sau ăn'));
      expect(d.name, 'Atorvastatin 20mg (Lipitor) – viên nén bao phim');
      expect(d.dose, '½ viên');
      expect(d.note, 'Sau ăn');
      expect(d.time, '19:00');
    });

    test('chuông hẹn trước bản này: chỉ tên, không bao giờ "null"', () {
      final d = MedicationTasks.alarmDoses('dose_42__Metformin__plan-x__30__s__08:00').single;
      expect(d.name, 'Metformin');
      expect(d.meta, '');
    });

    test('thiếu liều thì chỉ còn ghi chú, thiếu cả hai thì rỗng', () {
      expect(MedicationTasks.alarmDoses(_p(1, 'A', note: 'Sau ăn')).single.meta, 'sau ăn');
      expect(MedicationTasks.alarmDoses(_p(1, 'A', dose: '1 viên')).single.meta, '1 viên');
      expect(MedicationTasks.alarmDoses(_p(1, 'A')).single.meta, '');
    });
  });

  group('chuông gộp nhiều liều', () {
    test('thứ tự theo tên, không theo thứ tự reo; liều trùng bỏ', () {
      final merged = [_p(3, 'metformin'), _p(1, 'Amlodipine'), _p(2, 'Atorvastatin'), _p(1, 'Amlodipine')].join('\n');
      expect(MedicationTasks.alarmDoses(merged).map((d) => d.name), ['Amlodipine', 'Atorvastatin', 'metformin']);
    });

    test('tiêu đề: cùng ghi chú thì nêu ghi chú, khác thì chỉ đếm', () {
      final same = MedicationTasks.alarmDoses([_p(1, 'A', note: 'Sau ăn'), _p(2, 'B', note: 'Sau ăn')].join('\n'));
      expect(alarmHeadline(same), 'Sau ăn · 2 thuốc');
      final mixed = MedicationTasks.alarmDoses([_p(1, 'A', note: 'Sau ăn'), _p(2, 'B', note: 'Trước ăn')].join('\n'));
      expect(alarmHeadline(mixed), '2 thuốc');
    });
  });

  group('một S25, một chuông', () {
    late List<MethodCall> calls;
    late String stillRinging; // resolveAlarm trả về: liều reo đến mà S25 chưa thấy

    Future<void> pumpApp(WidgetTester tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      SharedPreferences.setMockInitialValues({});
      MedicationTasks.resetDoseQueue();
      calls = [];
      stillRinging = '';
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('drfamilyoi/alarm_audio'),
          (call) async {
        calls.add(call);
        switch (call.method) {
          case 'resolveAlarm':
            return stillRinging;
          case 'getSnooze':
            return {'enabled': true, 'minutes': 10, 'repeat': 3, 'can_snooze': true};
          case 'snoozeAlarm':
            return true;
        }
        return null;
      });
      await tester.pumpWidget(MaterialApp(
        navigatorKey: rootNavigatorKey,
        onGenerateRoute: (s) {
          return MaterialPageRoute<void>(
              settings: s, builder: (_) => s.name == 's25' ? const S25() : const Scaffold(body: Text('home')));
        },
      ));
      addTearDown(() => MedicationTasks.isS25Open = false);
    }

    Iterable<String> resolved() =>
        calls.where((c) => c.method == 'resolveAlarm').map((c) => (c.arguments as Map)['payload'] as String);

    for (final reason in ['STALE', 'UNAVAILABLE']) {
      testWidgets('S25 $reason không dời chuông, xếp hàng hay báo đã uống', (tester) async {
        await pumpApp(tester);
        final before = MedicationTasks.doseRefresh.value;
        final writes = <String>[];
        MedicationTasks.testClient = SupabaseClient('https://example.test', 'key',
          authOptions: const AuthClientOptions(autoRefreshToken: false), httpClient: MockClient((r) async {
          writes.add(r.url.path);
          return http.Response(jsonEncode({'applied': false, 'reason': reason}), 200,
              headers: {'content-type': 'application/json'}, request: r);
        }));
        addTearDown(() => MedicationTasks.testClient = null);
        MedicationTasks.openS25Screen('A', _p(1, 'A'));
        await tester.pumpAndSettle();
        await tester.tap(reason == 'STALE' ? find.text('Tôi đã uống') : find.bySemanticsLabel('Đánh dấu đã uống A'));
        await tester.pumpAndSettle();
        expect(writes, ['/rest/v1/rpc/record_medication_dose']);
        expect(MedicationTasks.doseRefresh.value, before + 1);
        expect(find.text(DoseNotApplied(reason).message), findsOneWidget);
        expect(find.text('Đóng chuông'), findsOneWidget);
        expect(find.bySemanticsLabel('Đã uống A'), findsNothing);
        expect(resolved(), isEmpty);
        expect(calls.where((c) => c.method == 'listAlarms' || c.method == 'scheduleAlarm'), isEmpty);
        expect((await SharedPreferences.getInstance()).getStringList('offline_rx_actions') ?? [], isEmpty);
        await tester.tap(find.text('Đóng chuông'));
        await tester.pumpAndSettle();
        expect(resolved().single, _p(1, 'A'));
        expect(find.byType(S25), findsNothing);
      });
    }

    testWidgets('Uống tất cả chỉ đánh dấu các liều được chấp nhận', (tester) async {
      await pumpApp(tester);
      final a = _p(1, 'A');
      final b = _p(2, 'B');
      MedicationTasks.testClient = SupabaseClient('https://example.test', 'key',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
          httpClient: MockClient((r) async {
            final ok = jsonDecode(r.body)['p_schedule'] == MedicationTasks.parsePayload(b).scheduleId;
            return http.Response(jsonEncode({'applied': ok, if (!ok) 'reason': 'STALE'}), 200,
                headers: {'content-type': 'application/json'}, request: r);
          }));
      addTearDown(() => MedicationTasks.testClient = null);
      MedicationTasks.openS25Screen('A', [a, b].join('\n'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tôi đã uống tất cả'));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Đã uống B'), findsOneWidget);
      expect(find.bySemanticsLabel('Chưa cập nhật được A'), findsOneWidget);
      expect(resolved(), isEmpty);
      await tester.tap(find.text('Đóng chuông'));
      await tester.pumpAndSettle();
      expect(resolved().single.split('\n'), unorderedEquals([a, b]));
    });

    testWidgets('Chuông cũ không tự chọn một cữ khi thuốc có nhiều giờ uống', (tester) async {
      await pumpApp(tester);
      final requests = <String>[];
      MedicationTasks.testClient = SupabaseClient('https://example.test', 'key',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
          httpClient: MockClient((r) async {
            requests.add(r.url.path);
            return http.Response(jsonEncode([
              {'id': '${_sched}1', 'reminder_time': '08:00:00'},
              {'id': '${_sched}2', 'reminder_time': '18:00:00'},
            ]), 200, headers: {'content-type': 'application/json'}, request: r);
          }));
      addTearDown(() => MedicationTasks.testClient = null);
      MedicationTasks.openS25Screen('A', 'dose_9__A__${_sched}0__10');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tôi đã uống'));
      await tester.pumpAndSettle();
      expect(requests, ['/rest/v1/medication_schedules']);
      expect(find.text('Không còn sửa được liều này.'), findsOneWidget);
      expect(resolved(), isEmpty);
      await tester.tap(find.text('Đóng chuông'));
      await tester.pumpAndSettle();
    });

    testWidgets('liều reo sau gộp vào S25 đang mở; chuông chỉ tắt khi đánh dấu thuốc cuối', (tester) async {
      await pumpApp(tester);
      final a = _p(1, 'Metformin 500mg', dose: '1 viên', note: 'Sau ăn');
      final b = _p(2, 'Amlodipine 5mg', dose: '1 viên');
      MedicationTasks.openS25Screen('Metformin 500mg', a);
      await tester.pumpAndSettle();
      MedicationTasks.openS25Screen('Amlodipine 5mg', b); // reo sau, cùng cữ
      await tester.pumpAndSettle();
      expect(find.byType(S25), findsOneWidget, reason: 'không mở S25 thứ hai');
      expect(find.text('Metformin 500mg'), findsOneWidget);
      expect(find.text('Amlodipine 5mg'), findsOneWidget);
      expect(find.text('2 thuốc'), findsOneWidget);
      expect(find.text('Nhắc lại sau 10 phút'), findsOneWidget);
      expect(find.text('Tôi đã uống tất cả'), findsOneWidget);
      expect(find.textContaining('null'), findsNothing);

      await tester.tap(find.bySemanticsLabel('Đánh dấu đã uống Metformin 500mg'));
      await tester.pumpAndSettle();
      expect(resolved(), isEmpty, reason: 'còn Amlodipine: chuông phải kêu tiếp');
      expect(calls.where((c) => c.method == 'stopAlarm'), isEmpty);

      await tester.tap(find.bySemanticsLabel('Đánh dấu đã uống Amlodipine 5mg'));
      await tester.pumpAndSettle();
      expect(resolved().single.split('\n'), unorderedEquals([a, b]));
      expect(find.byType(S25), findsNothing);
    });

    testWidgets('liều reo đúng lúc bấm thuốc cuối: S25 ở lại và hiện thêm liều đó', (tester) async {
      await pumpApp(tester);
      final a = _p(1, 'Metformin 500mg');
      final c = _p(3, 'Atorvastatin 20mg');
      MedicationTasks.openS25Screen('Metformin 500mg', a);
      await tester.pumpAndSettle();
      stillRinging = c;
      await tester.tap(find.text('Tôi đã uống'));
      await tester.pumpAndSettle();
      expect(find.byType(S25), findsOneWidget);
      expect(find.text('Atorvastatin 20mg'), findsOneWidget);
    });

    testWidgets('nhắc lại: chỉ các thuốc chưa xử lý được hẹn lại', (tester) async {
      await pumpApp(tester);
      final a = _p(1, 'A');
      final b = _p(2, 'B');
      MedicationTasks.openS25Screen('A', [a, b].join('\n'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Đánh dấu đã uống A'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nhắc lại sau 10 phút'));
      await tester.pumpAndSettle();
      expect((calls.lastWhere((c) => c.method == 'snoozeAlarm').arguments as Map)['payload'], b);
      expect(resolved().last, a);
      expect(find.byType(S25), findsNothing);
    });

    testWidgets('màn hẹp với chữ lớn vẫn giữ hai nút xử lý chuông trong tầm chạm', (tester) async {
      await pumpApp(tester);
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final payload = _p(1, 'Atorvastatin 20mg – viên nén bao phim', dose: '½ viên', note: 'Sau ăn');
      MedicationTasks.openS25Screen('Atorvastatin', payload);
      await tester.pumpAndSettle();
      expect(find.text('Tôi đã uống').hitTestable(), findsOneWidget);
      expect(find.text('Nhắc lại sau 10 phút').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('tên dài xuống dòng, dấu chấm vẫn thẳng cột', (tester) async {
      await pumpApp(tester);
      const long = 'Atorvastatin 20mg (Lipitor) – viên nén bao phim, uống với nhiều nước';
      MedicationTasks.openS25Screen('x', [_p(1, long, dose: '½ viên'), _p(2, 'B', dose: '1 viên')].join('\n'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('B'), 160);
      final name = tester.getRect(find.text(long));
      final short = tester.getRect(find.text('B'));
      expect(name.height, greaterThan(short.height * 1.5), reason: 'tên dài phải xuống dòng');
      expect(name.left, short.left);
      final bullets = find.byKey(const ValueKey('alarm-dot'));
      expect(tester.getTopLeft(bullets.at(0)).dx, tester.getTopLeft(bullets.at(1)).dx);
      expect(tester.takeException(), isNull);
    });
  });
}
