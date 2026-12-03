import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/request_summary.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

void main() {
  testWidgets('the card and open summary advance without another queue read', (tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    const request = WaitingRequest(id: 'request', patientName: 'Người dùng', waitingSeconds: 7);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: Builder(builder: (context) => WaitingRequestCard(
        request: request,
        detailKey: const ValueKey('detail'),
        onDetail: () => showWaitingRequestSummary(
          context, request, acceptKey: const ValueKey('accept'), rejectKey: const ValueKey('reject'),
        ),
      ))),
    ));
    expect(find.text('0 phút 7 giây'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('0 phút 8 giây'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('detail')));
    await tester.pumpAndSettle();
    expect(find.text('0 phút 7 giây'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('0 phút 8 giây'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
