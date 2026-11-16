import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/family/invite_deep_link.dart';

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  setUp(() => pendingInviteToken = null);

  test('a link the app cannot show yet is kept for goHome', () {
    // Tests have no Supabase: Backend.ready is false, like a cold start before S01.
    handleInviteLink(Uri.parse('https://drfamilyoi-frontend.onrender.com/invite/DFOI-ABCDE12345'));
    expect(pendingInviteToken, 'DFOI-ABCDE12345');
  });

  test('links that are not invites are ignored', () {
    handleInviteLink(Uri.parse('https://drfamilyoi-frontend.onrender.com/dashboard'));
    expect(pendingInviteToken, isNull);
  });

  testWidgets('a second link replaces the open invite screen, no duplicate', (t) async {
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: Text('S14'))));
    final nav = t.state<NavigatorState>(find.byType(Navigator));
    Widget page(String token) => Scaffold(body: Text('invite $token'));

    showInvite(nav, 'DFOI-AAAAAAAAAA', page: page);
    await t.pumpAndSettle();
    showInvite(nav, 'DFOI-BBBBBBBBBB', page: page);
    await t.pumpAndSettle();

    expect(find.text('invite DFOI-BBBBBBBBBB'), findsOneWidget);
    expect(find.text('invite DFOI-AAAAAAAAAA', skipOffstage: false), findsNothing);
    nav.pop();
    await t.pumpAndSettle();
    expect(find.text('S14'), findsOneWidget);
  });
}
