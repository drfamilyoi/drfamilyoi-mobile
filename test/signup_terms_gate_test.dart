// Fu 16/11: sign-up UX fixes.
// - S47: the agreement box is locked until the terms were opened and scrolled to the end.
// - The terms reader only unlocks its confirm button at the end of the page.
// - GoTrue's raw SMS provider error never reaches the screen.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;
import 'package:drfamilyoi_mobile_pharmacist/core/widgets/terms_reader.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/auth/auth_screens.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/auth/auth_service.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart' show T, scaffoldMessengerKey;
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

Widget _app(Widget home) => MaterialApp(scaffoldMessengerKey: scaffoldMessengerKey, home: home);

/// The scroll hint fades out exactly when the end is reached (and the confirm button unlocks).
double _hintOpacity(WidgetTester tester) => tester
    .widget<AnimatedOpacity>(
        find.ancestor(of: find.byKey(const ValueKey('terms-scroll-hint')), matching: find.byType(AnimatedOpacity)))
    .opacity;

Color? _agreeColor(WidgetTester tester) {
  final button = find.descendant(of: find.byKey(const ValueKey('terms-agree')), matching: find.byType(Material));
  return tester.widget<Material>(button.first).color;
}

void main() {
  group('authErrorText · SMS provider', () {
    test('phone_change provider failure reads as Vietnamese, not the raw GoTrue text', () {
      final text = authErrorText(const AuthException(
          'Error sending phone_change OTP to provider: The phone number is unverified. Trial accounts cannot send messages'));
      expect(text, contains('Dịch vụ SMS thử nghiệm chỉ gửi tới số đã được duyệt'));
      expect(text, isNot(contains('provider')));
    });

    test('provider code distinguishes delivery failure from a duplicate phone', () {
      expect(
        authErrorText(const AuthException('upstream failed', code: 'sms_send_failed')),
        'Dịch vụ SMS chưa gửi được mã xác minh. Vui lòng thử lại sau hoặc liên hệ hỗ trợ nếu lỗi vẫn tiếp diễn.',
      );
      expect(
        authErrorText(const AuthException('conflict', code: 'phone_exists')),
        'Số điện thoại này đã được dùng cho một tài khoản khác.',
      );
    });
  });

  group('terms reader', () {
    testWidgets('confirm stays locked until the reader scrolls to the end', (tester) async {
      tester.view.physicalSize = const Size(360, 420);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      bool? result;
      await tester.pumpWidget(_app(Builder(
        builder: (context) => TextButton(
          onPressed: () async => result = await showTermsReader(context,
              title: 'Điều khoản',
              version: userTermsVersion,
              sections: userTermsSections,
              agreeLabel: 'Tôi đã đọc xong',
              requireCheckbox: false),
          child: const Text('open'),
        ),
      )));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('terms-scroll-hint')), findsOneWidget);
      expect(_hintOpacity(tester), 1, reason: 'locked on open');
      // Bring the button on screen without reaching the very end: still locked.
      final scrollable = find.descendant(
          of: find.byKey(const ValueKey('terms-scroll')), matching: find.byType(Scrollable));
      final position = tester.state<ScrollableState>(scrollable).position;
      expect(position.maxScrollExtent, greaterThan(300));
      position.jumpTo(position.maxScrollExtent - 200);
      await tester.pumpAndSettle();
      expect(_hintOpacity(tester), 1, reason: 'still locked 200 px before the end');

      position.jumpTo(position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(_hintOpacity(tester), 0);
      expect(_agreeColor(tester), T.green);
      // Scrolling back up to re-read does not lock it again.
      position.jumpTo(0);
      await tester.pumpAndSettle();
      expect(_hintOpacity(tester), 0);
      position.jumpTo(position.maxScrollExtent);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('terms-agree')));
      await tester.pumpAndSettle();
      expect(result, isTrue);
    });
  });

  group('S47', () {
    testWidgets('agreement box is locked until the terms are read to the end', (tester) async {
      tester.view.physicalSize = const Size(420, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(const S47()));
      await tester.pumpAndSettle();

      // Tapping the locked box does not tick it.
      await tester.tap(find.byKey(const ValueKey('s47-agree')));
      await tester.pumpAndSettle();
      final box = find.descendant(of: find.byKey(const ValueKey('s47-agree')), matching: find.byType(Icon));
      expect(tester.widget<Icon>(box.first).icon, PhosphorIconsRegular.square);
      expect(find.text('Mở điều khoản ở trên và cuộn xuống cuối để bật ô này.'), findsOneWidget);
      expect(find.text('Đọc điều khoản sử dụng'), findsOneWidget);
      // Dismiss the hint snackbar.
      scaffoldMessengerKey.currentState?.removeCurrentSnackBar();
      await tester.pumpAndSettle();

      // Open the terms, close without finishing: still locked.
      await tester.tap(find.byKey(const ValueKey('s47-read-terms')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('terms-close')));
      await tester.pumpAndSettle();
      expect(find.text('Đọc điều khoản sử dụng'), findsOneWidget);

      // Open, scroll to the end, confirm: the box unlocks, and the user ticks it.
      await tester.tap(find.byKey(const ValueKey('s47-read-terms')));
      await tester.pumpAndSettle();
      final scrollable = find.descendant(
          of: find.byKey(const ValueKey('terms-scroll')), matching: find.byType(Scrollable));
      final position = tester.state<ScrollableState>(scrollable).position;
      position.jumpTo(position.maxScrollExtent);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('terms-agree')));
      await tester.pumpAndSettle();
      expect(find.text('Đã đọc hết điều khoản'), findsOneWidget);
      expect(find.text('Mở điều khoản ở trên và cuộn xuống cuối để bật ô này.'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('s47-agree')));
      await tester.pumpAndSettle();
      final agree = find.descendant(of: find.byKey(const ValueKey('s47-agree')), matching: find.byType(Icon));
      expect(tester.widget<Icon>(agree.first).icon, PhosphorIconsFill.checkSquare);
    });
  });
}
