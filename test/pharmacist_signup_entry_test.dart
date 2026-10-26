// Đăng ký dược sĩ dùng wizard của riêng nó (p50 → p41), còn đăng nhập thì chỉ
// có một cổng: S02.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:drfamilyoi_mobile_pharmacist/mode_switch.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/app.dart'
    show PharmacistApp;
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/signup.dart'
    show P50SignupEmail;
import 'package:drfamilyoi_mobile_pharmacist/prototype/app.dart';

Widget _app() => MaterialApp(
      navigatorKey: rootNavigatorKey,
      navigatorObservers: [rootRouteObserver],
      initialRoute: 's02',
      onGenerateRoute: (s) =>
          MaterialPageRoute(builder: kRoutes[s.name]!, settings: s),
    );

/// Các màn p* có animation không dừng, nên không dùng được pumpAndSettle.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.tap(target);
  await _settle(tester);
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    pharmacistModePending = false;
  });

  testWidgets('đăng ký làm dược sĩ mở wizard p50 của dược sĩ', (tester) async {
    await tester.pumpWidget(_app());
    await _settle(tester);

    await _tap(tester, find.text('Bạn là dược sĩ? Đăng ký làm dược sĩ', findRichText: true));

    expect(find.byType(PharmacistApp), findsOneWidget);
    expect(find.byType(P50SignupEmail), findsOneWidget);
  });

  testWidgets('"Đã có tài khoản? Đăng nhập" ở p50 về S02, hẹn mở lại chế độ dược sĩ',
      (tester) async {
    await tester.pumpWidget(_app());
    await _settle(tester);
    await _tap(tester, find.text('Bạn là dược sĩ? Đăng ký làm dược sĩ', findRichText: true));

    await _tap(tester, find.text('Đã có tài khoản? Đăng nhập'));
    // Route bị xoá chỉ rời cây sau khi S02 mới đẩy lên chạy xong transition.
    await _settle(tester);

    expect(find.byType(PharmacistApp), findsNothing,
        reason: 'không còn màn đăng nhập riêng p02 cho dược sĩ');
    expect(rootRouteObserver.top?.settings.name, 's02');
    expect(rootNavigatorKey.currentState!.canPop(), isFalse);
    expect(pharmacistModePending, isTrue,
        reason: 'đăng nhập xong thì goHome() đưa thẳng vào chế độ dược sĩ');
  });

  testWidgets('"Đăng ký ngay" là đăng ký thường, xoá hẹn dược sĩ',
      (tester) async {
    pharmacistModePending = true;
    await tester.pumpWidget(_app());
    await _settle(tester);

    await _tap(tester, find.text('Chưa có tài khoản? Đăng ký ngay', findRichText: true));

    expect(rootRouteObserver.top?.settings.name, 's05');
    expect(pharmacistModePending, isFalse);
  });
}
