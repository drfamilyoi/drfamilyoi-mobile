import 'dart:typed_data';

import 'package:drfamilyoi_mobile_pharmacist/screens/health_profile/health_record.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/health_report/health_report_document.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/health_report/health_report_export_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const record = HealthRecord(
    id: 'health-1',
    bloodType: 'O+',
    heightCm: 158,
    weightKg: 54,
    allergies: [MedicalEntry(name: 'Penicillin', severity: 'Cao')],
    chronicConditions: [MedicalEntry(name: 'Tăng huyết áp')],
  );
  final generatedAt = DateTime(2026, 9, 17, 10, 30);

  test('builds a real PDF from the DFOI-37 health record', () async {
    final bytes = await const HealthReportDocumentBuilder().build(
      record: record,
      generatedAt: generatedAt,
    );

    expect(bytes.length, greaterThan(1000));
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
  });

  testWidgets('generates, previews, and shares the staged report', (
    tester,
  ) async {
    var previewed = false;
    var shared = false;
    String? sharedFilename;

    await tester.pumpWidget(
      MaterialApp(
        home: HealthReportExportScreen(
          record: record,
          now: () => generatedAt,
          buildReport: (_, _) async =>
              Uint8List.fromList('%PDF-test'.codeUnits),
          previewReport: (_) async {
            previewed = true;
            return true;
          },
          shareReport: (_, filename) async {
            shared = true;
            sharedFilename = filename;
            return true;
          },
        ),
      ),
    );

    expect(find.text('Xuất báo cáo sức khỏe'), findsOneWidget);
    expect(find.byKey(const Key('health-record-section')), findsOneWidget);
    expect(find.byKey(const Key('medication-section')), findsOneWidget);
    expect(find.byKey(const Key('vitals-history-section')), findsOneWidget);
    expect(find.textContaining('chưa kèm mã QR xác thực'), findsOneWidget);

    await tester.tap(find.byKey(const Key('generate-health-report')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('generated-report')), findsOneWidget);
    expect(find.text('bao-cao-suc-khoe-20260917-1030.pdf'), findsOneWidget);

    await tester.drag(find.byType(ListView), const Offset(0, -420));
    await tester.pumpAndSettle();
    final preview = find.byKey(const Key('preview-health-report'));
    await tester.tap(preview);
    await tester.pump();
    final share = find.byKey(const Key('share-health-report'));
    await tester.tap(share);
    await tester.pump();

    expect(previewed, isTrue);
    expect(shared, isTrue);
    expect(sharedFilename, 'bao-cao-suc-khoe-20260917-1030.pdf');
  });

  testWidgets('shows a stable error when PDF generation fails', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: HealthReportExportScreen(
          record: record,
          buildReport: (_, _) => Future.error(StateError('PDF failed')),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('generate-health-report')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('report-error')), findsOneWidget);
    expect(
      find.text('Không thể tạo báo cáo. Vui lòng thử lại.'),
      findsOneWidget,
    );
  });
}
