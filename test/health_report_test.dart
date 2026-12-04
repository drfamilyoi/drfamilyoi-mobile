import 'package:drfamilyoi_mobile_pharmacist/screens/health_report/health_report_medications.dart';
import 'dart:typed_data';

import 'package:drfamilyoi_mobile_pharmacist/screens/health_profile/health_record.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/health_report/health_report_document.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/health_report/health_report_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/health_report/health_report_export_screen.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/vitals_tracking/vital_reading.dart';
import 'package:flutter/material.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart' show T;
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final record = HealthRecord(
    id: 'health-1',
    patientName: 'Nguyễn Thị Lan',
    dateOfBirth: DateTime(1957, 5, 12),
    gender: 'FEMALE',
    bloodType: 'O+',
    heightCm: 158,
    weightKg: 54,
    allergies: [MedicalEntry(name: 'Penicillin', severity: 'Cao')],
    chronicConditions: [MedicalEntry(name: 'Tăng huyết áp')],
  );
  final generatedAt = DateTime.parse('2026-09-17T10:30:00+07:00');

  test('builds a real PDF from the DFOI-37 health record', () async {
    expect(HealthReportDocumentBuilder.patientIdentityLines(record), [
      'Họ và tên: Nguyễn Thị Lan',
      'Giới tính: Nữ',
      'Ngày sinh: 12/05/1957',
    ]);
    final bytes = await const HealthReportDocumentBuilder().build(
      record: record,
      generatedAt: generatedAt,
    );

    expect(bytes.length, greaterThan(1000));
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
  });

  test(
    'PDF vitals rows contain values, units, context, time and flags',
    () async {
      final bp = VitalReading.bloodPressure(
        systolic: 150,
        diastolic: 95,
        heartRate: 88,
        isMedicationTaken: false,
        measuredAt: DateTime.parse('2026-09-17T08:15:00+07:00'),
      );
      final glucose = VitalReading.bloodGlucose(
        value: 8.2,
        context: GlucoseContext.twoHoursAfterMeal,
        insulinUnits: 4.5,
        measuredAt: DateTime.parse('2026-09-16T20:05:00+07:00'),
      );

      expect(HealthReportDocumentBuilder.vitalReportRow(bp), [
        '17/09/2026 08:15',
        '150/95 mmHg',
        'Nhịp tim: 88 nhịp/phút\nĐã dùng thuốc: Chưa',
        'Chỉ số thuộc vùng tăng huyết áp độ 2',
      ]);
      expect(HealthReportDocumentBuilder.vitalReportRow(glucose), [
        '16/09/2026 20:05',
        '8.2 mmol/L',
        'Sau ăn 2 giờ\nInsulin: 4.5 đơn vị',
        'Đường huyết cao hơn ngưỡng tham chiếu',
      ]);
      final bytes = await const HealthReportDocumentBuilder().build(
        record: record,
        generatedAt: generatedAt,
        vitalReadings: [bp, glucose],
        vitalsPeriodStart: DateTime(2026, 7, 1),
      );
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
      expect(bytes.length, greaterThan(1000));
    },
  );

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

    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
    expect(scaffold.backgroundColor, T.ground);

    expect(find.text('Xuất báo cáo PDF'), findsOneWidget);
    expect(
      find.text(
        'Báo cáo gồm hồ sơ sức khỏe và lịch sử huyết áp, đường huyết trong 90 ngày gần nhất.',
      ),
      findsNothing,
    );
    expect(find.byKey(const Key('health-record-section')), findsOneWidget);
    expect(find.byKey(const Key('medication-section')), findsOneWidget);
    expect(find.byKey(const Key('vitals-history-section')), findsOneWidget);
    expect(
      tester.getTopLeft(find.byKey(const Key('health-record-section'))).dy,
      lessThan(
        tester.getTopLeft(find.byKey(const Key('vitals-history-section'))).dy,
      ),
    );
    expect(
      tester.getTopLeft(find.byKey(const Key('vitals-history-section'))).dy,
      lessThan(
        tester.getTopLeft(find.byKey(const Key('medication-section'))).dy,
      ),
    );
    expect(find.textContaining('90 ngày gần nhất'), findsWidgets);
    expect(find.textContaining('liên kết tải xuống tạm thời'), findsNothing);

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

  test('unchecked sections are left out of the PDF', () async {
    final readings = [
      for (var i = 0; i < 60; i++)
        VitalReading.bloodPressure(
          systolic: 120 + i % 30,
          diastolic: 80,
          heartRate: 70,
          isMedicationTaken: true,
          measuredAt: DateTime.parse(
            '2026-09-01T08:00:00+07:00',
          ).add(Duration(hours: i)),
        ),
    ];
    Future<int> size({bool profile = true, bool vitals = true}) async =>
        (await const HealthReportDocumentBuilder().build(
          record: record,
          generatedAt: generatedAt,
          vitalReadings: readings,
          includeProfile: profile,
          includeVitals: vitals,
          includeMedications: false,
        )).length;
    final all = await size();
    expect(await size(vitals: false), lessThan(all));
    expect(await size(profile: false), lessThan(all));
  });

  group('section checkboxes', () {
    Widget screen({
      required void Function() onVitals,
      required void Function() onMedications,
      required void Function() onRecord,
    }) => MaterialApp(
      home: HealthReportExportScreen(
        record: record,
        now: () => generatedAt,
        currentUserId: () => 'owner',
        loadRecord: (_) async {
          onRecord();
          return record;
        },
        loadVitals: (_, _) async {
          onVitals();
          return const [];
        },
        loadMedications: (_, _, _) async {
          onMedications();
          return HealthReportMedications.empty();
        },
      ),
    );

    Finder box(String section) => find.descendant(
      of: find.byKey(Key(section)),
      matching: find.byKey(const Key('report-section-checkbox')),
    );
    IconData? icon(WidgetTester tester, String section) =>
        tester.widget<Icon>(box(section)).icon;

    testWidgets('tapping a row toggles it and unchecked data is not loaded', (
      tester,
    ) async {
      var vitals = 0, meds = 0, records = 0;
      await tester.pumpWidget(
        screen(
          onVitals: () => vitals++,
          onMedications: () => meds++,
          onRecord: () => records++,
        ),
      );
      for (final s in [
        'health-record-section',
        'vitals-history-section',
        'medication-section',
      ]) {
        expect(icon(tester, s), PhosphorIconsFill.checkSquare);
      }
      await tester.tap(find.text('Lịch sử chỉ số sức khỏe'));
      await tester.tap(find.text('Lịch sử dùng thuốc'));
      await tester.pump();
      expect(
        icon(tester, 'vitals-history-section'),
        PhosphorIconsRegular.square,
      );
      expect(icon(tester, 'medication-section'), PhosphorIconsRegular.square);
      expect(
        icon(tester, 'health-record-section'),
        PhosphorIconsFill.checkSquare,
      );

      await tester.tap(find.byKey(const Key('generate-health-report')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('generated-report')), findsOneWidget);
      expect((records, vitals, meds), (1, 0, 0));

      // Đổi lựa chọn sau khi đã tạo: bản PDF cũ không còn đúng nên bị bỏ.
      await tester.tap(find.text('Lịch sử dùng thuốc'));
      await tester.pump();
      expect(icon(tester, 'medication-section'), PhosphorIconsFill.checkSquare);
      expect(find.byKey(const Key('generated-report')), findsNothing);
    });

    testWidgets('nothing checked disables the generate button', (tester) async {
      await tester.pumpWidget(
        screen(onVitals: () {}, onMedications: () {}, onRecord: () {}),
      );
      await tester.tap(find.text('Hồ sơ sức khỏe'));
      await tester.tap(find.text('Lịch sử chỉ số sức khỏe'));
      await tester.tap(find.text('Lịch sử dùng thuốc'));
      await tester.pump();
      expect(find.byKey(const Key('no-section-selected')), findsOneWidget);
      final button = find.ancestor(
        of: find.text('Tạo báo cáo PDF'),
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      );
      expect(tester.widget<ButtonStyleButton>(button).onPressed, isNull);

      await tester.tap(find.text('Hồ sơ sức khỏe'));
      await tester.pump();
      expect(find.byKey(const Key('no-section-selected')), findsNothing);
      expect(tester.widget<ButtonStyleButton>(button).onPressed, isNotNull);
    });

    testWidgets('the range button does not toggle the vitals row', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: HealthReportExportScreen(
            record: record,
            now: () => generatedAt,
            pickVitalsRange: (_, _) async => null,
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('customize-report-vitals-range')));
      await tester.pumpAndSettle();
      expect(
        icon(tester, 'vitals-history-section'),
        PhosphorIconsFill.checkSquare,
      );
    });
  });

  testWidgets('custom report range controls the vitals included in the PDF', (
    tester,
  ) async {
    DateTime? loadedFrom;
    DateTime? loadedTo;
    final selectedStart = DateTime(2026, 8, 1);
    final selectedEnd = DateTime(2026, 8, 31);

    await tester.pumpWidget(
      MaterialApp(
        home: HealthReportExportScreen(
          record: record,
          now: () => generatedAt,
          pickVitalsRange: (initialRange, lastDate) async {
            expect(initialRange.start, DateTime(2026, 6, 20));
            expect(initialRange.end, DateTime(2026, 9, 17));
            expect(lastDate, DateTime(2026, 9, 17));
            return DateTimeRange(start: selectedStart, end: selectedEnd);
          },
          currentUserId: () => 'owner',
          loadRecord: (_) async => record,
          loadMedications: (_, _, _) async => HealthReportMedications.empty(),
          loadVitals: (from, to) async {
            loadedFrom = from;
            loadedTo = to;
            return const [];
          },
        ),
      ),
    );

    final rangeButton = find.byKey(const Key('customize-report-vitals-range'));
    expect(rangeButton, findsOneWidget);
    expect(
      find.descendant(
        of: rangeButton,
        matching: find.byIcon(PhosphorIconsRegular.slidersHorizontal),
      ),
      findsOneWidget,
    );
    await tester.tap(rangeButton);
    await tester.pumpAndSettle();

    expect(
      find.text('Huyết áp và đường huyết\n01/08/2026 – 31/08/2026'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('generate-health-report')));
    await tester.pumpAndSettle();

    expect(loadedFrom, DateTime.parse('2026-08-01T00:00:00+07:00'));
    expect(loadedTo, DateTime.parse('2026-08-31T23:59:59.999999+07:00'));
    expect(find.byKey(const Key('generated-report')), findsOneWidget);
  });

  testWidgets(
    'preview, native share and QR upload reuse one canonical byte array',
    (tester) async {
      final canonical = Uint8List.fromList('%PDF-canonical-vitals'.codeUnits);
      Uint8List? previewBytes;
      Uint8List? shareBytes;
      Uint8List? uploadBytes;
      final current = DateTime.utc(2026, 9, 29, 10);

      await tester.pumpWidget(
        MaterialApp(
          home: HealthReportExportScreen(
            record: record,
            now: () => current,
            buildReport: (_, _) async => canonical,
            previewReport: (bytes) async {
              previewBytes = bytes;
              return true;
            },
            shareReport: (bytes, _) async {
              shareBytes = bytes;
              return true;
            },
            uploadReport: (bytes, _) async {
              uploadBytes = bytes;
              return TemporaryHealthReport(
                downloadUrl: Uri.parse(
                  'https://reports.example/download/token',
                ),
                expiresAt: current.add(const Duration(minutes: 10)),
                expiresInSeconds: 600,
              );
            },
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('generate-health-report')));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, -520));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('preview-health-report')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('share-health-report')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('qr-health-report')));
      await _pumpDialogTransition(tester);

      expect(previewBytes, orderedEquals(canonical));
      expect(shareBytes, same(previewBytes));
      expect(uploadBytes, same(previewBytes));
      expect(() => previewBytes![0] = 0, throwsUnsupportedError);
    },
  );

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
      find.text(
        'Không thể tải đầy đủ dữ liệu hoặc tạo báo cáo. Vui lòng thử lại.',
      ),
      findsOneWidget,
    );
  });

  test('uploads the exact PDF with the current bearer token', () async {
    final staged = Uint8List.fromList('%PDF-staged\n%%EOF'.codeUnits);
    late http.Request captured;
    final client = MockClient((request) async {
      captured = request;
      return http.Response(
        '{"downloadUrl":"https://reports.example/health-reports/download/token",'
        '"expiresAt":"2026-09-29T10:10:00Z","expiresInSeconds":600}',
        201,
        headers: {'content-type': 'application/json'},
      );
    });
    final api = HealthReportApiClient(
      client: client,
      baseUrl: 'https://reports.example',
      accessToken: () => 'signed-user-token',
    );

    final result = await api.upload(staged, 'report.pdf');

    expect(captured.method, 'POST');
    expect(
      captured.url.toString(),
      'https://reports.example/health-reports/temporary',
    );
    expect(captured.headers['authorization'], 'Bearer signed-user-token');
    expect(captured.bodyBytes, containsAllInOrder(staged));
    expect(captured.body, contains('filename="report.pdf"'));
    expect(
      result.downloadUrl.toString(),
      'https://reports.example/health-reports/download/token',
    );
    expect(result.expiresInSeconds, 600);
  });

  test(
    'maps missing sessions and backend failures to Vietnamese messages',
    () async {
      final noSession = HealthReportApiClient(
        client: MockClient((_) async => http.Response('', 500)),
        baseUrl: 'https://reports.example',
        accessToken: () => null,
      );
      await expectLater(
        noSession.upload(Uint8List(1), 'report.pdf'),
        throwsA(
          isA<HealthReportApiException>().having(
            (error) => error.message,
            'message',
            contains('đăng nhập lại'),
          ),
        ),
      );

      final unauthorized = HealthReportApiClient(
        client: MockClient((_) async => http.Response('{}', 401)),
        baseUrl: 'https://reports.example',
        accessToken: () => 'expired-token',
      );
      await expectLater(
        unauthorized.upload(Uint8List(1), 'report.pdf'),
        throwsA(
          isA<HealthReportApiException>().having(
            (error) => error.message,
            'message',
            contains('đăng nhập lại'),
          ),
        ),
      );

      final offline = HealthReportApiClient(
        client: MockClient((_) => throw Exception('offline')),
        baseUrl: 'https://reports.example',
        accessToken: () => 'token',
      );
      await expectLater(
        offline.upload(Uint8List(1), 'report.pdf'),
        throwsA(
          isA<HealthReportApiException>().having(
            (error) => error.message,
            'message',
            contains('Không thể kết nối'),
          ),
        ),
      );
    },
  );

  testWidgets('shows and reuses an unexpired QR for the staged PDF', (
    tester,
  ) async {
    var current = DateTime.utc(2026, 9, 29, 10);
    var uploads = 0;
    final staged = Uint8List.fromList('%PDF-staged'.codeUnits);

    await tester.pumpWidget(
      MaterialApp(
        home: HealthReportExportScreen(
          record: record,
          now: () => current,
          buildReport: (_, _) async => staged,
          uploadReport: (bytes, filename) async {
            uploads++;
            expect(bytes, orderedEquals(staged));
            expect(filename, 'bao-cao-suc-khoe-20260929-1700.pdf');
            return TemporaryHealthReport(
              downloadUrl: Uri.parse(
                'https://reports.example/health-reports/download/temporary-token',
              ),
              expiresAt: current.add(const Duration(minutes: 10)),
              expiresInSeconds: 600,
            );
          },
        ),
      ),
    );
    await _generateAndOpenQr(tester);

    expect(find.byKey(const Key('health-report-qr-image')), findsOneWidget);
    expect(find.byKey(const Key('qr-temporary-link-info')), findsOneWidget);
    expect(find.textContaining('tự động hết hạn sau 10 phút'), findsOneWidget);
    expect(
      find.text(
        'https://reports.example/health-reports/download/temporary-token',
      ),
      findsNothing,
    );
    expect(find.text('Còn hiệu lực 10:00'), findsOneWidget);
    expect(uploads, 1);

    await tester.tap(find.text('Đóng'));
    await _pumpDialogTransition(tester);
    await tester.tap(find.byKey(const Key('qr-health-report')));
    await _pumpDialogTransition(tester);
    expect(uploads, 1);
  });

  testWidgets('expires the QR and regenerates it on demand', (tester) async {
    var current = DateTime.utc(2026, 9, 29, 10);
    var uploads = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: HealthReportExportScreen(
          record: record,
          now: () => current,
          buildReport: (_, _) async => Uint8List.fromList('%PDF-x'.codeUnits),
          uploadReport: (_, _) async {
            uploads++;
            return TemporaryHealthReport(
              downloadUrl: Uri.parse(
                'https://reports.example/health-reports/download/token-$uploads',
              ),
              expiresAt: current.add(const Duration(minutes: 10)),
              expiresInSeconds: 600,
            );
          },
        ),
      ),
    );
    await _generateAndOpenQr(tester);

    current = current.add(const Duration(minutes: 10));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Mã QR đã hết hạn'), findsOneWidget);
    expect(find.byKey(const Key('health-report-qr-image')), findsNothing);

    await tester.tap(find.byKey(const Key('regenerate-qr')));
    await _pumpDialogTransition(tester);
    expect(uploads, 2);
    expect(find.text('Còn hiệu lực 10:00'), findsOneWidget);
  });

  testWidgets('QR failure leaves native sharing available', (tester) async {
    var shared = false;
    await tester.pumpWidget(
      MaterialApp(
        home: HealthReportExportScreen(
          record: record,
          now: () => generatedAt,
          buildReport: (_, _) async => Uint8List.fromList('%PDF-x'.codeUnits),
          uploadReport: (_, _) => throw const HealthReportApiException(
            'Không thể kết nối máy chủ. Bạn vẫn có thể chia sẻ tệp PDF.',
          ),
          shareReport: (_, _) async {
            shared = true;
            return true;
          },
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('generate-health-report')));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -500));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('qr-health-report')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('qr-upload-error')), findsOneWidget);
    await tester.tap(find.byKey(const Key('share-health-report')));
    await tester.pump();
    expect(shared, isTrue);
  });

  testWidgets('disposing the QR screen cancels its countdown timer', (
    tester,
  ) async {
    final current = DateTime.utc(2026, 9, 29, 10);
    await tester.pumpWidget(
      MaterialApp(
        home: HealthReportExportScreen(
          record: record,
          now: () => current,
          buildReport: (_, _) async => Uint8List.fromList('%PDF-x'.codeUnits),
          uploadReport: (_, _) async => TemporaryHealthReport(
            downloadUrl: Uri.parse('https://reports.example/download/token'),
            expiresAt: current.add(const Duration(minutes: 10)),
            expiresInSeconds: 600,
          ),
        ),
      ),
    );
    await _generateAndOpenQr(tester);
    await tester.tap(find.text('Đóng'));
    await _pumpDialogTransition(tester);

    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });
}

Future<void> _generateAndOpenQr(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('generate-health-report')));
  await tester.pumpAndSettle();
  await tester.drag(find.byType(ListView), const Offset(0, -500));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('qr-health-report')));
  await _pumpDialogTransition(tester);
}

Future<void> _pumpDialogTransition(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}
