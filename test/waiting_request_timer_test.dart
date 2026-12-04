import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/patient_brief.dart';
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

  testWidgets('card shows the full name, age and gender up top', (t) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: WaitingRequestCard(
            request: WaitingRequest(
              id: 'r1',
              patientName: 'Nguyễn Thị Minh Khai Phương Thảo',
              topic: 'Liều dùng',
              waitingSeconds: 5,
              brief: Future.value(const PatientBrief(age: 32, gender: 'FEMALE')),
            ),
            detailKey: const ValueKey('d'),
            onDetail: () {},
          ),
        ),
      ),
    ));
    await t.pump();
    expect(find.text('BN. Nguyễn Thị Minh Khai Phương Thảo'), findsOneWidget);
    expect(find.text('32 tuổi, Nữ'), findsOneWidget);
    await t.pumpWidget(const SizedBox()); // stop the 1 s timer
  });
}
