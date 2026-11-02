// test/fee_screens_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/pharmacist_repo.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/fee.dart';

FeeChangeRequest req(String status) => FeeChangeRequest(
    id: 'r1', status: status, reason: 'Đã làm ba năm trên nền tảng',
    currentFeeVnd: 50000, requestedFeeVnd: 60000, adminReason: status == 'REJECTED' ? 'Chưa đủ số phiên' : null,
    createdAt: DateTime(2026, 11, 2));

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  testWidgets('P53 previews current → new with percent', (t) async {
    await t.pumpWidget(MaterialApp(home: P53FeeChange(currentFee: () async => 50000, submit: (_, __) async {})));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('fee-new')), '60000');
    await t.pump();
    expect(find.textContaining('50.000'), findsWidgets);
    expect(find.textContaining('+20%'), findsOneWidget);
  });

  testWidgets('P54 shows status and the admin reason', (t) async {
    await t.pumpWidget(MaterialApp(home: P54FeeHistory(load: () async => [req('REJECTED'), req('APPROVED')])));
    await t.pumpAndSettle();
    expect(find.text('TỪ CHỐI'), findsOneWidget);
    expect(find.text('ĐÃ DUYỆT'), findsOneWidget);
    expect(find.textContaining('Chưa đủ số phiên'), findsOneWidget);
  });
}
