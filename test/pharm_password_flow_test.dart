// Đổi mật khẩu bằng mã email khi đang ở chế độ dược sĩ: p40 → p38 → p39 → về
// lại màn đã mở p40, vẫn đăng nhập. Chạy không Supabase (`Backend.ready` sai):
// các lời gọi Auth trả về ngay, nên chỉ còn điều hướng và hiển thị để kiểm.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/session.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/account.dart';

const _byEmail = 'Không nhớ mật khẩu hiện tại? Xác minh bằng mã qua email';

/// Navigator lồng thu nhỏ: '/' đứng thay p36 (màn đã mở p40), còn lại là màn
/// thật của luồng mật khẩu.
Future<void> _pump(WidgetTester tester) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(routes: {
    '/': (_) => const Scaffold(body: Text('p36 cài đặt')),
    'p38': (_) => const P38Otp(),
    'p39': (_) => const P39NewPassword(),
    'p40': (_) => const P40ChangePassword(),
  }));
  tester.state<NavigatorState>(find.byType(Navigator)).pushNamed('p40');
  await tester.pumpAndSettle();
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  setUp(() {
    currentSession.value = PharmSession.sample;
    pharmSignupFlow = false;
  });

  testWidgets('p40 → mã email → p39 → lưu thì về lại màn đã mở p40',
      (tester) async {
    await _pump(tester);

    await tester.tap(find.text(_byEmail));
    await tester.pumpAndSettle();
    // Mã gửi tới email của phiên, không phải email tự gõ.
    expect(find.textContaining(PharmSession.sample.email, findRichText: true),
        findsOneWidget);
    expect(find.text('Gửi lại sau 60s'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '123456');
    await tester.pumpAndSettle();
    expect(find.text('Đặt mật khẩu mới'), findsOneWidget);

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'ThuocMoi2026x');
    await tester.enterText(fields.at(1), 'ThuocMoi2026x');
    await tester.pump();
    await tester.tap(find.text('Lưu mật khẩu mới'));
    await tester.pumpAndSettle();

    expect(find.text('p36 cài đặt'), findsOneWidget);
    expect(find.text('Đã lưu mật khẩu mới.'), findsOneWidget);
    expect(tester.state<NavigatorState>(find.byType(Navigator)).canPop(),
        isFalse,
        reason: 'p40/p38/p39 không còn trên ngăn xếp để back lùi vào');
  });

  testWidgets('back ở p39 (không phải wizard đăng ký) về p40, không về p38',
      (tester) async {
    // p38 đã bị goReplace bằng p39 khi mã xác thực xong (mã dùng một lần),
    // nên back ở p39 phải lùi thẳng qua p40 — không còn p38 để lùi vào.
    await _pump(tester);

    await tester.tap(find.text(_byEmail));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '123456');
    await tester.pumpAndSettle();
    expect(find.text('Đặt mật khẩu mới'), findsOneWidget);

    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();

    expect(find.text(_byEmail), findsOneWidget, reason: 'về p40, không p38');
  });

  testWidgets('p38 cho gửi lại mã sau 60s, không sớm hơn', (tester) async {
    await _pump(tester);
    await tester.tap(find.text(_byEmail));
    await tester.pumpAndSettle();

    await tester.pump(const Duration(seconds: 59));
    expect(find.text('Gửi lại sau 1s'), findsOneWidget);
    expect(find.text('Gửi lại'), findsNothing);

    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Gửi lại'), findsOneWidget);
  });

  testWidgets('leavePasswordFlow dừng ở màn đầu nếu dưới p40 không còn gì',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      initialRoute: 'p40',
      onGenerateRoute: (s) => MaterialPageRoute(
          settings: s,
          builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => leavePasswordFlow(context),
                  child: Text('route ${s.name}'),
                ),
              )),
    ));
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    nav.pushNamed('p38');
    await tester.pumpAndSettle();
    nav.pushNamed('p39');
    await tester.pumpAndSettle();

    await tester.tap(find.text('route p39'));
    await tester.pumpAndSettle();

    expect(find.text('route p40'), findsOneWidget);
    expect(nav.canPop(), isFalse);
  });
}
