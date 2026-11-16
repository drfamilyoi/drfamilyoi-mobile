import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart';

void main() {
  setUpAll(() { GoogleFonts.config.allowRuntimeFetching = false; });

  Future<double> toastBottom(WidgetTester t) async {
    await t.pumpWidget(MaterialApp(scaffoldMessengerKey: scaffoldMessengerKey, home: const Scaffold()));
    toast('Lỗi', error: true);
    await t.pump();
    final gap = t.widget<SnackBar>(find.byType(SnackBar)).margin!.resolve(TextDirection.ltr).bottom;
    await t.pumpWidget(const SizedBox());
    return gap;
  }

  testWidgets('toast floats above the tab bar only while the bar is on screen', (t) async {
    final shell = Object();
    setTabBarShowing(shell, true);
    expect(await toastBottom(t), snackBarBottomGap);
    setTabBarShowing(shell, false);
    expect(await toastBottom(t), lessThan(snackBarBottomGap));
  });
}
