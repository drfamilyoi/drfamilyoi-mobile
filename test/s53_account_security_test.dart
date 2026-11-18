// S53 · Tài khoản & bảo mật hiện thông tin thật của người đăng nhập, không còn dữ liệu mẫu
// (số +84 912 345 678, "lan.nguyen@gmail.com", "Samsung Galaxy A54", "iPad của Hùng").
import 'package:drfamilyoi_mobile_pharmacist/features/account/account_security.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_extra.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

UserIdentity identity(String provider, {String? email}) => UserIdentity(
      id: provider,
      userId: 'u',
      identityData: {if (email != null) 'email': email},
      identityId: '$provider-id',
      provider: provider,
      createdAt: null,
      lastSignInAt: null,
      updatedAt: null,
    );

Future<void> open(WidgetTester t, AccountSecurity data) async {
  await t.pumpWidget(MaterialApp(home: S53(load: () async => data)));
  await t.pumpAndSettle();
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('hiện email, số điện thoại và Google của chính tài khoản', (t) async {
    await open(
        t,
        AccountSecurity(
          phone: '84900000105',
          email: 'khang@test.vn',
          identities: [identity('email'), identity('google', email: 'khang@gmail.com')],
        ));
    expect(find.text('khang@test.vn'), findsOneWidget);
    expect(find.text('0900 000 105 · đã xác thực'), findsOneWidget);
    expect(find.text('khang@gmail.com'), findsOneWidget);
    for (final fake in ['+84 912 345 678 · đã xác thực', 'lan.nguyen@gmail.com', 'Samsung Galaxy A54', 'iPad của Hùng', 'Lần đổi gần nhất: 12/06/2026']) {
      expect(find.text(fake), findsNothing, reason: fake);
    }
  });

  testWidgets('chưa có số và chưa liên kết Google thì nói đúng như vậy', (t) async {
    await open(t, const AccountSecurity(email: 'a@test.vn'));
    expect(find.text('Chưa có số điện thoại'), findsOneWidget);
    expect(find.text('Chưa liên kết'), findsOneWidget);
    expect(find.text('Gỡ liên kết'), findsNothing);
  });

  testWidgets('đang có yêu cầu xoá thì hiện ngày xoá và nút huỷ', (t) async {
    await open(
        t,
        AccountSecurity(
          email: 'a@test.vn',
          deleteRequestId: 'r1',
          deleteEffectiveAt: DateTime(2026, 12, 18, 12),
        ));
    expect(find.textContaining('18/12/2026'), findsOneWidget);
    expect(find.text('Huỷ yêu cầu xoá tài khoản'), findsOneWidget);
    expect(find.text('Gửi yêu cầu xoá tài khoản'), findsNothing);
  });

  test('displayPhone đổi số E.164 Việt Nam sang dạng nội địa', () {
    expect(displayPhone('84900000105'), '0900 000 105');
    expect(displayPhone('+84 912345678'), '0912 345 678');
    expect(displayPhone('12345'), '12345');
  });
}
