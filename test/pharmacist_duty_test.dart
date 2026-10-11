// DFOI-26 · P11 là một màn, hai trạng thái theo on_duty (BR-59), và nút đổi
// trạng thái lưu thật.
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/app.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/backend.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/pharmacist_repo.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/duty.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

PharmProfile _profile({bool onDuty = false, bool suspended = false}) => PharmProfile(
    fullName: 'DS. Lê Thu Hà', licenceNumber: '01-1/HN', onDuty: onDuty, suspended: suspended);

Future<void> _pump(WidgetTester tester, Widget screen) async {
  GoogleFonts.config.allowRuntimeFetching = false;
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    onGenerateRoute: (s) => s.name == '/'
        ? MaterialPageRoute(builder: (_) => screen, settings: s)
        : PageRouteBuilder(
            opaque: false, pageBuilder: (c, _, _) => kRoutes[s.name]!(c), settings: s),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('ngoài ca trong dữ liệu thì màn đỏ, có tên thật', (tester) async {
    await _pump(tester, P11DutyConsole(load: () async => _profile(), save: (_) async {}));
    expect(find.text('NGOÀI CA'), findsOneWidget);
    expect(find.text('DS. Lê Thu Hà'), findsOneWidget);
    expect(find.text('Vào ca'), findsOneWidget);
  });

  testWidgets('Vào ca: một chạm, lưu true, màn đổi xanh', (tester) async {
    final saved = <bool>[];
    await _pump(tester,
        P11DutyConsole(load: () async => _profile(), save: (v) async => saved.add(v)));
    await tester.tap(find.text('Vào ca'));
    await tester.pumpAndSettle();
    expect(saved, [true]);
    expect(find.text('TRONG CA'), findsOneWidget);
  });

  testWidgets('lưu hỏng thì trả về trạng thái cũ và báo lỗi', (tester) async {
    await _pump(
        tester,
        P11DutyConsole(
            load: () async => _profile(),
            save: (_) async => throw const PharmError('Mất kết nối tới máy chủ.')));
    await tester.tap(find.text('Vào ca'));
    await tester.pumpAndSettle();
    expect(find.text('NGOÀI CA'), findsOneWidget);
    expect(find.text('Mất kết nối tới máy chủ.'), findsOneWidget);
  });

  testWidgets('ra ca qua sheet p13: sheet đánh dấu đúng trạng thái, chọn xong mới lưu',
      (tester) async {
    final saved = <bool>[];
    await _pump(tester,
        P11DutyConsole(load: () async => _profile(onDuty: true), save: (v) async => saved.add(v)));
    await tester.tap(find.text('TRONG CA'));
    await tester.pumpAndSettle();
    expect(find.text('Trạng thái trực của bạn'), findsOneWidget);
    expect(find.textContaining('Ra ngoài ca không đóng'), findsOneWidget);
    expect(saved, isEmpty);
    await tester.tap(find.text('Ngoài ca'));
    await tester.pumpAndSettle();
    expect(saved, [false]);
    expect(find.text('NGOÀI CA'), findsOneWidget);
  });

  testWidgets('đang tạm ngưng thì không đổi được trạng thái (BR-12)', (tester) async {
    final saved = <bool>[];
    await _pump(
        tester,
        P11DutyConsole(
            load: () async => _profile(suspended: true), save: (v) async => saved.add(v)));
    await tester.tap(find.text('Vào ca'));
    await tester.tap(find.text('NGOÀI CA'));
    await tester.pumpAndSettle();
    expect(saved, isEmpty);
    expect(find.text('Trạng thái trực của bạn'), findsNothing);
  });

  testWidgets('tải hỏng thì có nút thử lại', (tester) async {
    var calls = 0;
    await _pump(
        tester,
        P11DutyConsole(
            load: () async {
              if (calls++ == 0) throw const PharmError('x');
              return _profile(onDuty: true);
            },
            save: (_) async {}));
    expect(find.text('Chưa tải được trạng thái trực.'), findsOneWidget);
    await tester.tap(find.text('THỬ LẠI'));
    await tester.pumpAndSettle();
    expect(find.text('TRONG CA'), findsOneWidget);
  });
}
