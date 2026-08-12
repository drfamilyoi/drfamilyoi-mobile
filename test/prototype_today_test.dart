// ponytail: one check — the screens using bleed() lay out without exceptions.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_today.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_auth.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_rx.dart';

void main() {
  for (final entry in {'S14': const S14(), 'S05': const S05(), 'S18': const S18()}.entries) {
    testWidgets('${entry.key} lays out', (tester) async {
      await tester.pumpWidget(MaterialApp(home: entry.value));
      expect(tester.takeException(), isNull);
    });
  }
}
