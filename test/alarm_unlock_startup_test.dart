// Lỗi nhóm trưởng báo 10/11: chuông reo lúc máy khoá và app đã tắt, bấm "Mở khoá để xác nhận
// đã uống", mở khoá xong thì không có chỗ xác nhận. App khởi động ở S01, S25 mở ngay khi
// Dart sẵn sàng, rồi S01 gọi goHome → pushNamedAndRemoveUntil('s14') xoá S25, và dispose của
// S25 tắt luôn chuông. Test này là bản tự động của bước đó.
import 'package:drfamilyoi_mobile_pharmacist/features/rx/medication_tasks.dart';
import 'package:drfamilyoi_mobile_pharmacist/mode_switch.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_safety.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late List<MethodCall> calls;
  late String ringing; // native: các liều còn reo

  final dose = MedicationTasks.payloadForTest(1, 'Metformin 500mg',
      planId: '11111111-1111-1111-1111-111111111111',
      scheduleId: '22222222-2222-2222-2222-222222222222',
      time: '19:00',
      dose: '1 viên');

  Future<void> pumpApp(WidgetTester tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});
    calls = [];
    ringing = dose;
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('drfamilyoi/alarm_audio'),
        (call) async {
      calls.add(call);
      switch (call.method) {
        case 'resolveAlarm':
          ringing = '';
          return '';
        case 'getPendingAlarm':
          return ringing.isEmpty ? null : {'drug_name': 'Metformin 500mg', 'payload': ringing};
        case 'getSnooze':
          return {'enabled': true, 'minutes': 5, 'repeat': 3, 'can_snooze': true};
      }
      return null;
    });
    await tester.pumpWidget(MaterialApp(
      navigatorKey: rootNavigatorKey,
      navigatorObservers: [MedicationTasks.s25Keeper],
      initialRoute: 's01',
      onGenerateRoute: (s) => MaterialPageRoute<void>(
          settings: s,
          builder: (_) => switch (s.name) {
                's25' => const S25(),
                's14' => const Scaffold(body: Text('S14')),
                _ => const Scaffold(body: Text('S01')),
              }),
    ));
    addTearDown(() {
      MedicationTasks.isS25Open = false;
      MedicationTasks.s25Instance = null;
    });
  }

  testWidgets('S01 → S14 lúc khởi động không xoá S25 và không tắt chuông', (tester) async {
    await pumpApp(tester);
    // Mở từ màn chuông khi app đã tắt: S25 mở trên S01.
    MedicationTasks.openS25Screen('Metformin 500mg', dose);
    await tester.pumpAndSettle();
    expect(find.byType(S25), findsOneWidget);

    // S01 xong: goHome thay mọi route bằng S14.
    rootNavigatorKey.currentState!.pushNamedAndRemoveUntil('s14', (_) => false);
    await tester.pumpAndSettle();

    expect(calls.where((c) => c.method == 'resolveAlarm'), isEmpty, reason: 'chuông phải còn reo');
    expect(find.byType(S25), findsOneWidget, reason: 'S25 mở lại trên S14 để xác nhận đã uống');
    expect(find.text('Metformin 500mg'), findsOneWidget);
    expect(MedicationTasks.isS25Open, isTrue);

    // Back khỏi S25 vẫn tắt chuông như trước, và về đúng S14.
    rootNavigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(calls.where((c) => c.method == 'resolveAlarm'), hasLength(1));
    expect(find.text('S14'), findsOneWidget);
    expect(MedicationTasks.isS25Open, isFalse);
  });

  testWidgets('chuông đã tắt thì không mở lại S25', (tester) async {
    await pumpApp(tester);
    MedicationTasks.openS25Screen('Metformin 500mg', dose);
    await tester.pumpAndSettle();
    ringing = ''; // đã xử lý ở chỗ khác (nút trên thông báo)
    rootNavigatorKey.currentState!.pushNamedAndRemoveUntil('s14', (_) => false);
    await tester.pumpAndSettle();
    expect(find.byType(S25), findsNothing);
    expect(find.text('S14'), findsOneWidget);
  });
}
