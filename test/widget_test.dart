// One smoke check: every prototype route must build a frame.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:drfamilyoi_mobile_pharmacist/prototype/app.dart';

Widget _app(String route, [Object? arg]) => MaterialApp(
  key: ValueKey('$route/$arg'),
  onGenerateInitialRoutes: (_) => [
    MaterialPageRoute(
      builder: kRoutes[route]!,
      settings: RouteSettings(name: route, arguments: arg),
    ),
  ],
  onGenerateRoute: (settings) =>
      MaterialPageRoute(builder: kRoutes[settings.name]!, settings: settings),
);

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  testWidgets('mọi route của prototype dựng được', (tester) async {
    for (final name in kRoutes.keys) {
      await tester.pumpWidget(_app(name));
      await tester.pump();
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
    // microLabel viết hoa nhãn của LiveField.
    expect(find.text('MẬT KHẨU MỚI'), findsOneWidget);
    expect(find.text('XÁC NHẬN MẬT KHẨU MỚI'), findsOneWidget);
    expect(find.text('Đặt lại & đăng nhập'), findsOneWidget);
    // Ô "mật khẩu hiện tại" là của chế độ đổi mật khẩu (UC-08), không phải reset.
    expect(find.text('MẬT KHẨU HIỆN TẠI'), findsNothing);
  });

  testWidgets('nhánh thứ hai của Segmented dựng được', (tester) async {
    for (final (route, label) in const [
      ('s31', 'ĐẶT LỊCH'),
      ('s51', 'ĐÃ XONG'),
      ('s52', 'NHÓM TÔI THAM GIA'),
      ('s13', '90 NGÀY'),
    ]) {
      await tester.pumpWidget(_app(route));
      await tester.pump();
      await tester.tap(find.text(label));
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'route $route → $label');
    }
  });
}
