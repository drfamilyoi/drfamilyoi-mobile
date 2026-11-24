// DFOI-308: P08 chỉ đọc số năm kinh nghiệm đã xác minh; chưa tải được thì không hiện số của hồ sơ mẫu.
import 'dart:async';

import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/backend.dart' show PharmError;
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/pharmacist_repo.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/profile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

Future<void> _pump(WidgetTester t, Future<PharmProfile> Function() load) async {
  await t.pumpWidget(MaterialApp(home: P08PublicProfile(load: load)));
}

String _years(WidgetTester t) => t.widget<Text>(find.byKey(const ValueKey('p08-years'))).data!;

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  testWidgets('fee has a visible edit action that opens the price dialog', (t) async {
    t.view.physicalSize = const Size(540, 740);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 1.25;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);

    await _pump(t, () async => const PharmProfile(
      fullName: 'DS',
      licenceNumber: '1',
      consultationSetupComplete: true,
      consultationFee: 0,
    ));
    await t.pumpAndSettle();

    expect(find.text('Phí tư vấn'), findsOneWidget);
    expect(t.widget<Text>(find.text('Miễn phí')).style?.fontWeight, FontWeight.w700);
    await t.tap(find.text('Chỉnh sửa'));
    await t.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('Phí mỗi phiên (₫)'), findsOneWidget);
    expect(find.text('Lưu'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('null years -> Chưa xác minh', (t) async {
    await _pump(t, () async => const PharmProfile(fullName: 'DS', licenceNumber: '1'));
    await t.pumpAndSettle();
    expect(_years(t), 'Chưa xác minh');
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('a value -> N năm', (t) async {
    await _pump(t, () async => const PharmProfile(fullName: 'DS', licenceNumber: '1', yearsExperience: 7));
    await t.pumpAndSettle();
    expect(_years(t), '7 năm');
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('loading and a failed load never show sample years', (t) async {
    final c = Completer<PharmProfile>();
    await _pump(t, () => c.future);
    await t.pump();
    expect(_years(t), 'Đang tải…');
    c.completeError(const PharmError('mất mạng'));
    await t.pumpAndSettle();
    expect(_years(t), '—');
    await t.pumpWidget(const SizedBox());
  });
}
