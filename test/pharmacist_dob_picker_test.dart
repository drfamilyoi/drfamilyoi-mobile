// P51: ô "Ngày sinh" là TextField readOnly nằm trong GestureDetector. TextField
// nuốt cú chạm nên trước đây bánh xe chọn ngày không bao giờ mở.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/signup.dart';

void main() {
  testWidgets('chạm ô Ngày sinh ở P51 mở bánh xe và điền ngày đã chọn', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: P51SignupProfile()));
    await tester.pumpAndSettle();

    // AbsorbPointer nhận cú chạm thay cho ô, nên tap() cảnh báo trượt — cố ý.
    await tester.tap(find.text('dd/mm/yyyy'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text('Chọn ngày sinh'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('date-wheel-done')));
    await tester.pumpAndSettle();
    expect(find.text('Chọn ngày sinh'), findsNothing);
    expect(find.textContaining(RegExp(r'^\d{2}/\d{2}/\d{4}$')), findsOneWidget);
  });
}
