// One smoke check: every prototype route must build a frame.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:internet_connection_checker/internet_connection_checker.dart';

import 'package:drfamilyoi_mobile_pharmacist/core/network/connection_banner.dart';
import 'package:drfamilyoi_mobile_pharmacist/core/network/mobile_offline_pages.dart';
import 'package:drfamilyoi_mobile_pharmacist/core/network/page_connection.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/auth/resend_cooldown.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/app.dart';

Widget _app(String route, [Object? arg, TransitionBuilder? builder]) => MaterialApp(
  key: ValueKey('$route/$arg'),
  builder: builder,
  onGenerateInitialRoutes: (_) => [
    MaterialPageRoute(
      builder: builder == null ? kRoutes[route]! : (context) {
        final page = kRoutes[route]!(context);
        return page is TabShell ? page : customerConnectionPage(route, page);
      },
      settings: RouteSettings(name: route, arguments: arg),
    ),
  ],
  onGenerateRoute: (settings) =>
      MaterialPageRoute(builder: kRoutes[settings.name]!, settings: settings),
);

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  testWidgets('mọi route của prototype dựng được khi mất mạng', (tester) async {
    for (final name in kRoutes.keys) {
      await tester.pumpWidget(_app(name, null, (_, child) => ConnectionBanner(
        statusChanges: const Stream.empty(),
        checkStatus: () async => InternetConnectionStatus.disconnected,
        serverFailures: const Stream.empty(),
        child: child!,
      )));
      await tester.pump();
      expect(find.byIcon(Icons.wifi_off), findsWidgets, reason: 'route $name');
      expect(find.text('Mất kết nối'), findsWidgets, reason: 'offline message for $name');
      final offlineCards = find.byType(ConnectionRetry);
      expect(offlineCards, findsWidgets, reason: 'offline content for $name');
      expect(
        find.descendant(of: offlineCards, matching: find.text('Thử lại')),
        findsWidgets,
        reason: 'retry inside the shared offline card for $name',
      );
      expect(tester.takeException(), isNull, reason: 'route $name');
    }
  });

  // S45 là một màn ba chế độ; "đặt lại mật khẩu" chỉ hiện ra khi route arg là
  // 'reset'. Không có check này thì việc nó biến mất chỉ lộ ra khi có người
  // thật đi hết luồng quên-mật-khẩu.
  testWidgets('S45 ở chế độ reset có đúng hai ô mật khẩu mới', (tester) async {
    await tester.pumpWidget(_app('s45', 'reset'));
    await tester.pump();
    expect(find.text('Đặt lại mật khẩu'), findsOneWidget);
    expect(find.text('Mật khẩu mới'), findsOneWidget);
    expect(find.text('Xác nhận lại mật khẩu'), findsOneWidget);
    expect(find.text('Đặt lại & đăng nhập'), findsOneWidget);
    // Ô "mật khẩu hiện tại" là của chế độ đổi mật khẩu (UC-08), không phải reset.
    expect(find.text('Mật khẩu hiện tại'), findsNothing);
  });

  const byEmail = 'Không nhớ mật khẩu hiện tại? Xác minh bằng mã qua email';

  testWidgets('S45 đổi mật khẩu có lối xác minh bằng mã email', (tester) async {
    await tester.pumpWidget(_app('s45', 'change'));
    await tester.pump();
    expect(find.text('Mật khẩu hiện tại'), findsOneWidget);
    expect(find.text(byEmail), findsOneWidget);
  });

  testWidgets('S45 change-otp không hỏi mật khẩu hiện tại', (tester) async {
    // Mã email ở S03 đã đứng thay mật khẩu cũ.
    await tester.pumpWidget(_app('s45', 'change-otp'));
    await tester.pump();
    expect(find.text('Đổi mật khẩu'), findsWidgets);
    expect(find.text('Mật khẩu mới'), findsOneWidget);
    expect(find.text('Mật khẩu hiện tại'), findsNothing);
    expect(find.text(byEmail), findsNothing);
  });

  testWidgets('S03 mở từ đổi mật khẩu đếm ngược gửi lại 60s', (tester) async {
    await tester.pumpWidget(_app('s03', 'change:lan@drfamilyoi.com'));
    await tester.pump();
    expect(find.text('Đổi mật khẩu'), findsOneWidget);
    expect(find.text('Gửi lại mã sau 60 giây'), findsOneWidget);
    await tester.pump(const Duration(seconds: 60));
    expect(find.text('Gửi lại mã'), findsOneWidget);
  });

  testWidgets('mã trước còn hiệu lực: S03 đếm nốt số giây Supabase báo',
      (tester) async {
    // Người gọi (link ở S45/p40) đặt trước khi mở màn nhập mã.
    ResendCooldown.startNextAt(42);
    await tester.pumpWidget(_app('s03', 'change:lan@drfamilyoi.com'));
    await tester.pump();
    expect(find.text('Gửi lại mã sau 42 giây'), findsOneWidget);

    // Chỉ dùng một lần: lần mở kế tiếp lại đếm đủ 60s.
    await tester.pumpWidget(_app('s03', 'recovery:lan@drfamilyoi.com'));
    await tester.pump();
    expect(find.text('Gửi lại mã sau 60 giây'), findsOneWidget);
  });

  testWidgets('S03 đổi mật khẩu: nhập mã xong S45 thay chỗ S03', (tester) async {
    // Back ở S45 'change-otp' không được lùi về ô mã đã dùng.
    await tester.pumpWidget(_app('s03', 'change:lan@drfamilyoi.com'));
    await tester.pump();
    await tester.enterText(find.byType(EditableText), '123456');
    await tester.pumpAndSettle();

    expect(find.text('Mật khẩu mới'), findsOneWidget);
    expect(find.text('Mật khẩu hiện tại'), findsNothing);
    expect(tester.state<NavigatorState>(find.byType(Navigator)).canPop(),
        isFalse);
  });

  testWidgets('nhánh thứ hai của Segmented dựng được', (tester) async {
    for (final (route, label) in const [
      ('s51', 'Lịch sử'),
      ('s52', 'Nhóm tôi tham gia'),
      ('s13', '90 ngày'),
    ]) {
      await tester.pumpWidget(_app(route));
      await tester.pump();
      await tester.tap(find.text(label));
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'route $route → $label');
    }
  });
}
