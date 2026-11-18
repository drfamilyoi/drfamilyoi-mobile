import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart';

void main() {
  setUpAll(() { GoogleFonts.config.allowRuntimeFetching = false; });

  // Distance from the screen bottom to the snackbar's bottom edge.
  Future<double> gap(WidgetTester t, {required bool tabShell, bool raw = false}) async {
    Widget scaffold(BuildContext c) => const Scaffold(body: SizedBox.expand());
    await t.pumpWidget(MaterialApp(
      theme: appTheme(),
      scaffoldMessengerKey: scaffoldMessengerKey,
      home: Builder(builder: (c) => tabShell ? tabBarSnackBars(c, scaffold(c)) : scaffold(c)),
    ));
    if (raw) {
      scaffoldMessengerKey.currentState!.showSnackBar(const SnackBar(content: Text('Lỗi')));
    } else {
      toast('Lỗi', error: true);
    }
    await t.pumpAndSettle();
    final screen = t.view.physicalSize.height / t.view.devicePixelRatio;
    final bottom = t.getBottomLeft(find.byType(Material).last).dy;
    final result = screen - bottom;
    scaffoldMessengerKey.currentState!.clearSnackBars();
    await t.pumpWidget(const SizedBox());
    return result;
  }

  testWidgets('toast floats above the tab bar on TabShell, low elsewhere', (t) async {
    expect(await gap(t, tabShell: true), snackBarBottomGap);
    expect(await gap(t, tabShell: false), lessThan(snackBarBottomGap));
  });

  testWidgets('a plain showSnackBar also clears the tab bar (Fu 18/11)', (t) async {
    expect(await gap(t, tabShell: true, raw: true), snackBarBottomGap);
  });
}
