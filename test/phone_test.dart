import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/auth/auth_screens.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/auth/auth_service.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/app.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  test('normalises to E.164', () {
    expect(normalizePhone('0912 345 678'), '+84912345678');
    expect(normalizePhone('+84 912 345 678'), '+84912345678');
  });
  test('validates Vietnamese mobile numbers', () {
    expect(validatePhone(''), 'Vui lòng nhập số điện thoại.');
    expect(validatePhone('0123'), 'Số điện thoại không hợp lệ.');
    expect(validatePhone('0912345678'), isNull);
    expect(validatePhone('0312345678'), isNull);
    expect(validatePhone('0212345678'), 'Số điện thoại không hợp lệ.');
  });
  test('masks all but the last three digits', () {
    expect(maskPhone('+84912345678'), '+84 ••• ••• 678');
  });
  test('S60 route arg round-trips', () {
    expect(parsePhoneArg('change:+84912345678'), (purpose: PhonePurpose.change, phone: '+84912345678'));
    expect(parsePhoneArg('recovery:+84912345678').purpose, PhonePurpose.recovery);
    expect(parsePhoneArg('register:+84912345678').purpose, PhonePurpose.register);
  });
  testWidgets('S46 with an invalid phone shows error and does not navigate', (tester) async {
    signUpDraft.clear();
    await tester.pumpWidget(
      MaterialApp(
        initialRoute: 's46',
        onGenerateRoute: (s) =>
            MaterialPageRoute(builder: kRoutes[s.name]!, settings: s),
      ),
    );
    await tester.pump();

    await tester.enterText(find.byType(TextField).at(0), 'Nguyễn Thị Lan');
    await tester.enterText(find.byType(TextField).at(1), '0123');
    await tester.ensureVisible(find.text('Tiếp tục (Bước cuối)'));
    await tester.tap(find.text('Tiếp tục (Bước cuối)'));
    await tester.pump();

    expect(find.text('Số điện thoại không hợp lệ.'), findsOneWidget);
    expect(find.byType(S46), findsOneWidget);
  });
}
