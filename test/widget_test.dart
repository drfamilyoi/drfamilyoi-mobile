// ponytail: một check duy nhất — mọi route trong kRoutes phải dựng được một frame.
// Đủ để phát hiện route chết, screen ném exception, hoặc overflow layout.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:drfamilyoi_mobile_pharmacist/prototype/app.dart';

// Key theo route: không có nó, pumpWidget dùng lại Element của MaterialApp cũ
// và Navigator bỏ qua initialRoute mới — vòng lặp sẽ chỉ dựng đúng route đầu tiên.
Widget _app(String route) => MaterialApp(
      key: ValueKey(route),
      initialRoute: route,
      onGenerateRoute: (s) =>
          MaterialPageRoute(builder: kRoutes[s.name]!, settings: s),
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

  // Các màn hình mới có nhánh thứ hai sau một Segmented — pump cả nhánh đó.
  testWidgets('nhánh thứ hai của Segmented dựng được', (tester) async {
    for (final (route, label) in const [
      ('s31', 'ĐẶT LỊCH'), // UC-57 đặt lịch thay vì UC-63 tư vấn ngay
      ('s51', 'ĐÃ XONG'), // UC-74 lịch sử thay vì lịch hẹn sắp tới
      ('s52', 'NHÓM TÔI THAM GIA'), // vai thành viên thay vì chủ nhóm
      ('s13', '90 NGÀY'), // UC-27 đổi khoảng thống kê
    ]) {
      await tester.pumpWidget(_app(route));
      await tester.pump();
      await tester.tap(find.text(label));
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'route $route → $label');
    }
  });
}
