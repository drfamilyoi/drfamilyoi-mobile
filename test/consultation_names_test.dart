import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_chat_widgets.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

void main() {
  test('prefixes once and leaves generic or already-prefixed names alone', () {
    expect(pharmacistTitle('Hoàng Mai'), 'DS. Hoàng Mai');
    expect(pharmacistTitle('  Hoàng Mai '), 'DS. Hoàng Mai');
    expect(pharmacistTitle('DS. Hoàng Mai'), 'DS. Hoàng Mai');
    expect(pharmacistTitle('DS Hoàng Mai'), 'DS Hoàng Mai');
    expect(pharmacistTitle('ds. hoàng mai'), 'ds. hoàng mai');
    expect(pharmacistTitle(''), 'Dược sĩ');
    expect(pharmacistTitle('Dược sĩ'), 'Dược sĩ');
    expect(patientTitle('Nguyễn Văn A'), 'BN. Nguyễn Văn A');
    expect(patientTitle('Bệnh nhân'), 'Bệnh nhân');
    expect(patientTitle('Người dùng'), 'Người dùng');
    expect(patientTitle(''), 'Bệnh nhân');
  });

  testWidgets('typing line sits at the start edge even inside a centered column', (t) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await t.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 400,
          child: Column(children: [ConsultationTypingIndicator('DS. Hoàng Mai')]),
        ),
      ),
    ));
    final text = find.text('DS. Hoàng Mai đang nhập…');
    expect(text, findsOneWidget);
    expect(t.getTopLeft(text).dx, lessThanOrEqualTo(16.5));
  });
}
