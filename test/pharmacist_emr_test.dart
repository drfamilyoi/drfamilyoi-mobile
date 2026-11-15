// DFOI-28 · p20/p21 đọc hồ sơ thật của bệnh nhân qua loader được tiêm vào.
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/consult_room.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

Future<void> _pump(WidgetTester tester, Widget screen, {String? sessionId}) async {
  GoogleFonts.config.allowRuntimeFetching = false;
  tester.view.physicalSize = const Size(390, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    onGenerateRoute: (s) => MaterialPageRoute(
        builder: (_) => screen, settings: RouteSettings(name: s.name, arguments: sessionId)),
  ));
  await tester.pumpAndSettle();
}

const _banner = 'Dữ liệu mẫu';

Map<String, dynamic> _emr() => {
      'patient': {
        'id': 'p',
        'full_name': 'Nguyễn Văn An',
        'date_of_birth': '1990-01-02',
        'gender': 'FEMALE',
        'blood_type': 'O+',
        'height_cm': 160,
        'weight_kg': 55.5,
      },
      'allergies': [
        'Penicillin',
        {'name': 'Aspirin', 'severity': 'Nặng'},
      ],
      'chronic_conditions': ['Tăng huyết áp'],
      'vitals': [
        {'metric_type': 'blood_glucose', 'glucose_value': 5.5, 'glucose_context': 'fasting', 'insulin_units': 4,
         'measured_at': '2026-10-09T00:00:00Z'},
        {'metric_type': 'blood_pressure', 'systolic': 130, 'diastolic': 85, 'heart_rate': 72,
         'measured_at': '2026-10-10T00:00:00Z'},
      ],
      'medications': [
        {'name': 'Panadol', 'dosage': '1 viên', 'instructions': 'sau ăn', 'times': ['08:00', '20:00']},
      ],
    };

void main() {
  testWidgets('p20 hiện hồ sơ thật, cả hai dạng dị ứng, không có banner mẫu', (tester) async {
    String? asked;
    await _pump(tester, P20PatientRecord(loadEmr: (id) async { asked = id; return _emr(); }), sessionId: 's1');
    expect(asked, 's1');
    expect(find.text('Nguyễn Văn An'), findsOneWidget);
    expect(find.textContaining('Nữ'), findsOneWidget);
    expect(find.textContaining('160 cm'), findsOneWidget);
    expect(find.text('Penicillin'), findsOneWidget);
    expect(find.text('Aspirin · Nặng'), findsOneWidget);
    expect(find.text('Tăng huyết áp'), findsOneWidget);
    expect(find.text('130/85 mmHg'), findsOneWidget);
    expect(find.textContaining('Nhịp tim 72 bpm'), findsOneWidget);
    expect(find.text('5.5 mmol/L'), findsOneWidget);
    expect(find.textContaining('Lúc đói'), findsOneWidget);
    expect(find.textContaining('Insulin 4 đơn vị'), findsOneWidget);
    expect(find.textContaining(_banner), findsNothing);
    expect(find.textContaining('Nguyễn Thị Lan'), findsNothing);
  });

  testWidgets('p20 dữ liệu rỗng: mỗi mục có trạng thái trống', (tester) async {
    await _pump(
        tester,
        P20PatientRecord(
            loadEmr: (_) async => {'patient': {'full_name': 'Bare'}, 'allergies': null, 'chronic_conditions': [], 'vitals': []}),
        sessionId: 's1');
    expect(find.text('Bare'), findsOneWidget);
    expect(find.text('Chưa có dữ liệu'), findsNWidgets(4)); // thông tin cá nhân, dị ứng, bệnh nền, chỉ số
  });

  testWidgets('p20 403: hết quyền xem, không có dữ liệu', (tester) async {
    await _pump(
        tester,
        P20PatientRecord(loadEmr: (_) async => throw const ConsultationException(403, ConsultationApi.emrEnded)),
        sessionId: 's1');
    expect(find.text('Phiên đã kết thúc — không còn quyền xem hồ sơ.'), findsOneWidget);
    expect(find.text('Thử lại'), findsNothing);
  });

  testWidgets('p20 404: lỗi cuối, không có nút thử lại', (tester) async {
    await _pump(tester, P20PatientRecord(loadEmr: (_) async => throw const ConsultationException(404, 'Không thấy phiên')),
        sessionId: 's1');
    expect(find.text('Không thấy phiên'), findsOneWidget);
    expect(find.text('Thử lại'), findsNothing);
  });

  testWidgets('p20 giới tính OTHER là Khác; nhãn trùng chỉ hiện một lần', (tester) async {
    final e = _emr();
    (e['patient'] as Map)['gender'] = 'OTHER';
    e['chronic_conditions'] = ['Tăng huyết áp', 'Gan', 'Gan'];
    await _pump(tester, P20PatientRecord(loadEmr: (_) async => e), sessionId: 's1');
    expect(find.textContaining('Khác'), findsOneWidget);
    expect(find.text('Tăng huyết áp'), findsOneWidget);
    expect(find.text('Gan'), findsOneWidget);
  });

  testWidgets('p20 lỗi mạng: có nút thử lại', (tester) async {
    var calls = 0;
    await _pump(
        tester,
        P20PatientRecord(loadEmr: (_) async {
          if (calls++ == 0) throw const ConsultationException(0, ConsultationApi.busy);
          return _emr();
        }),
        sessionId: 's1');
    expect(find.text(ConsultationApi.busy), findsOneWidget);
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(find.text('Nguyễn Văn An'), findsOneWidget);
  });

  testWidgets('p20 không có id phiên: dữ liệu mẫu như cũ, không gọi loader', (tester) async {
    await _pump(tester, P20PatientRecord(loadEmr: (_) async => throw StateError('không được gọi')));
    expect(find.text('Nguyễn Thị Lan'), findsOneWidget);
    expect(find.textContaining(_banner), findsNothing);
  });

  testWidgets('p21 hiện thuốc thật', (tester) async {
    await _pump(tester, P21CurrentMeds(loadEmr: (_) async => _emr()), sessionId: 's1');
    expect(find.text('Panadol'), findsOneWidget);
    expect(find.text('1 viên · 08:00, 20:00'), findsOneWidget);
    expect(find.text('sau ăn'), findsOneWidget);
    expect(find.textContaining(_banner), findsNothing);
    expect(find.text('Amlodipin 5 mg'), findsNothing);
  });

  testWidgets('p21 rỗng và 403', (tester) async {
    await _pump(tester, P21CurrentMeds(loadEmr: (_) async => {'medications': []}), sessionId: 's1');
    expect(find.text('Chưa có dữ liệu'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await _pump(tester, P21CurrentMeds(loadEmr: (_) async => throw const ConsultationException(403, ConsultationApi.emrEnded)),
        sessionId: 's1');
    expect(find.text('Phiên đã kết thúc — không còn quyền xem hồ sơ.'), findsOneWidget);
  });

  testWidgets('p21 không có id phiên: dữ liệu mẫu', (tester) async {
    await _pump(tester, P21CurrentMeds(loadEmr: (_) async => throw StateError('không được gọi')));
    expect(find.text('Amlodipin 5 mg'), findsOneWidget);
  });

  testWidgets('p22 mở p20 kèm id phiên của cuộc gọi', (tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    Object? got;
    await tester.pumpWidget(MaterialApp(
      onGenerateRoute: (s) => MaterialPageRoute(
          builder: (_) => s.name == 'p20' ? Text('p20-opened') : const P22VideoCall(),
          settings: RouteSettings(name: s.name, arguments: s.name == 'p20' ? (got = s.arguments) : 's9')),
    ));
    await tester.pump();
    await tester.tap(find.byWidgetPredicate((w) => w is PhosphorIcon && w.icon == PhosphorIconsDuotone.firstAidKit));
    await tester.pumpAndSettle();
    expect(find.text('p20-opened'), findsOneWidget);
    expect(got, 's9');
  });
}
