import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drfamilyoi_mobile_pharmacist/features/rx/medication_tasks.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/health_profile/health_record.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/vitals_tracking/vital_reading.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/health_report/health_report_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/health_report/health_report_document.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/health_report/health_report_export_screen.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/health_report/health_report_medications.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final fixedNow = DateTime.parse('2026-11-07T12:00:00+07:00');
final period = HealthReportPeriod.latest(fixedNow);
const owner = 'owner-381';
const record = HealthRecord(
  patientName: 'Nguyễn Thị Lan · Tổng hợp sức khỏe',
  bloodType: 'O+',
);

Map<String, dynamic> plan({
  String id = 'p1',
  String? name = 'Thuốc thử nghiệm',
  String start = '2026-01-01',
  String end = '9999-12-31',
}) => {
  'id': id,
  'patient_id': owner,
  'custom_medicine_name': name,
  'dosage': '1 viên sau ăn',
  'instructions': 'Uống sau ăn.\nTheo hướng dẫn bác sĩ.',
  'start_date': start,
  'end_date': end,
  'status': 'PAUSED',
  'commercial_drugs': null,
};
Map<String, dynamic> log(
  int id, {
  String status = 'TAKEN',
  String date = '2026-11-01',
  String time = '08:00:00',
  String? taken = '2026-11-01T01:00:00Z',
  String schedule = 's1',
}) => {
  'id': id.toString().padLeft(6, '0'),
  'schedule_id': schedule,
  'scheduled_date': date,
  'scheduled_time': time,
  'status': status,
  'taken_at': taken,
};
Future<HealthReportMedications> loadData({
  List<Map<String, dynamic>>? plans,
  List<Map<String, dynamic>>? schedules,
  List<Map<String, dynamic>>? logs,
  int cap = 37,
  List<Uri>? requests,
}) async {
  final tables = {
    'medication_plans': plans ?? [plan()],
    'medication_schedules':
        schedules ??
        [
          {'id': 's1', 'plan_id': 'p1'},
        ],
    'medication_logs': logs ?? <Map<String, dynamic>>[],
  };
  final transport = MockClient((request) async {
    requests?.add(request.url);
    expect(request.method, 'GET'); // Export must never materialize logs.
    final table = request.url.pathSegments.last;
    final q = request.url.queryParameters;
    final ownership = table == 'medication_plans'
        ? 'patient_id'
        : table == 'medication_schedules'
        ? 'medication_plans.patient_id'
        : 'medication_schedules.medication_plans.patient_id';
    expect(q[ownership], 'eq.$owner');
    expect(q['order'], contains('id'));
    if (table == 'medication_logs') {
      expect(request.url.queryParametersAll['scheduled_date'], [
        'gte.2026-08-10',
        'lte.2026-11-07',
      ]);
      expect(q['select'], contains('!inner'));
    }
    final offset = int.parse(q['offset'] ?? '0');
    final size = int.parse(q['limit'] ?? '500');
    final rows = tables[table]!
        .skip(offset)
        .take(size < cap ? size : cap)
        .toList();
    return http.Response(
      jsonEncode(rows),
      200,
      request: request,
      headers: {'content-type': 'application/json'},
    );
  });
  final client = SupabaseClient(
    'https://offline.invalid',
    'synthetic-public-key',
    httpClient: transport,
  );
  try {
    return await HealthReportMedicationRepository(
      client,
    ).load(ownerId: owner, period: period, generatedAt: fixedNow);
  } finally {
    await client.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('90 Vietnam dates and UTC bounds ignore the device calendar', () {
    final p = HealthReportPeriod.latest(DateTime.parse('2026-11-06T18:00:00Z'));
    expect(p.end, DateTime.utc(2026, 11, 7));
    expect(p.start, DateTime.utc(2026, 8, 10));
    expect(p.from, DateTime.parse('2026-08-09T17:00:00Z'));
    expect(p.until, DateTime.parse('2026-11-07T17:00:00Z'));
    expect(p.contains('2026-08-10'), isTrue);
    expect(p.contains('2026-11-07'), isTrue);
    expect(p.contains('2026-08-09'), isFalse);
    expect(p.contains('2026-11-08'), isFalse);
    expect(
      reportTime(DateTime.parse('2026-11-01T01:30:01Z')),
      '01/11/2026 08:30:01',
    );
  });

  test('removed empty plans stay out of the report, and old doses remain', () async {
    final data = await loadData(
      plans: [
        {...plan(), 'status': 'INACTIVE'},
        {...plan(id: 'p2'), 'status': 'INACTIVE'},
      ],
      schedules: [
        {'id': 's1', 'plan_id': 'p1'},
        {'id': 's2', 'plan_id': 'p2'},
      ],
      logs: [log(1, schedule: 's2')],
    );
    expect(data.medicines.map((medicine) => medicine.id), ['p2']);
    expect(data.doses.single.planId, 'p2');
  });

  test(
    'frozen mixed reference: 30m boundary, skipped denominator, overdue pending',
    () async {
      final data = await loadData(
        logs: [
          log(1),
          log(2, taken: '2026-11-01T01:30:00Z'),
          log(3, taken: '2026-11-01T01:30:01Z'),
          log(4, status: 'MISSED', taken: null),
          log(5, status: 'SKIPPED', taken: null),
          log(6, status: 'PENDING', taken: null),
          log(
            7,
            status: 'PENDING',
            date: '2026-11-07',
            time: '23:55:00',
            taken: null,
          ),
          log(8),
          log(9, date: '2026-07-30'),
        ],
      );
      expect(data.doses.length, 8);
      expect(data.count(DoseOutcome.onTime), 3);
      expect(data.count(DoseOutcome.late), 1);
      expect(data.count(DoseOutcome.missed), 2);
      expect(data.count(DoseOutcome.skipped), 1);
      expect(data.count(DoseOutcome.upcoming), 1);
      expect(data.adherence, '57%');
      expect(data.medicines.single.endLabel, 'Dài hạn');
      expect(data.medicines.single.statusLabel, 'Tạm dừng');
      expect(
        data.doses.firstWhere((d) => d.id == '000006').storedStatus,
        'PENDING',
      );
    },
  );

  test(
    'exactly 30m pending remains upcoming; malformed taken time is visible',
    () async {
      final data = await loadData(
        logs: [
          log(
            1,
            date: '2026-11-07',
            time: '11:30:00',
            status: 'PENDING',
            taken: null,
          ),
          log(
            2,
            date: '2026-11-07',
            time: '11:29:00',
            status: 'PENDING',
            taken: null,
          ),
          log(3, taken: 'bad timestamp'),
        ],
      );
      expect(data.doses.first.takenAt, isNull);
      expect(data.doses.first.outcome, DoseOutcome.onTime);
      expect(data.count(DoseOutcome.upcoming), 1);
      expect(data.count(DoseOutcome.missed), 1);
      final future = await loadData(
        logs: [
          log(
            1,
            status: 'PENDING',
            date: '2026-11-07',
            time: '23:55:00',
            taken: null,
          ),
        ],
      );
      expect(future.adherence, 'Chưa đủ dữ liệu');
    },
  );

  test(
    'overlap, ended history, no logs, catalogue and removed-name fallbacks',
    () async {
      final data = await loadData(
        plans: [
          plan()..['commercial_drugs'] = {'ten_thuoc': 'Tên danh mục'},
          plan(id: 'p2', name: null, end: '2026-02-01'),
          plan(id: 'p3', end: '2026-02-01'),
          plan(id: 'p4', start: '2026-11-08'),
        ],
        schedules: [
          {'id': 's1', 'plan_id': 'p2'},
        ],
        logs: [log(1)],
      );
      expect(data.medicines.map((m) => m.id), unorderedEquals(['p1', 'p2']));
      expect(data.medicines.any((m) => m.name == 'Tên danh mục'), isTrue);
      expect(data.medicines.any((m) => m.name.contains('không rõ')), isTrue);
      final noLogs = await loadData();
      expect(noLogs.medicines.length, 1);
      expect(noLogs.doses, isEmpty);
      expect(noLogs.adherence, 'Chưa đủ dữ liệu');
      final empty = await loadData(plans: [], schedules: []);
      expect(empty.medicines, isEmpty);
    },
  );

  test(
    'all owned plans/schedules/logs beyond 1000 and server cap; stable ties',
    () async {
      final requests = <Uri>[];
      final data = await loadData(
        plans: [for (var i = 0; i < 1003; i++) plan(id: 'p$i')],
        schedules: [
          for (var i = 0; i < 1003; i++) {'id': 's$i', 'plan_id': 'p$i'},
        ],
        logs: [for (var i = 0; i < 1203; i++) log(i, schedule: 's${i % 1003}')],
        requests: requests,
      );
      expect(data.medicines.length, 1003);
      expect(data.doses.length, 1203);
      expect(data.doses.map((d) => d.id).toSet().length, 1203);
      expect(data.doses.first.id, '000000');
      expect(data.doses.last.id, '001202');
      expect(requests.length, greaterThan(80));
      expect(
        requests.every((r) => r.toString().length < 1000),
        isTrue,
      ); // joins, no enormous IN URLs
    },
  );

  test(
    'foreign/incomplete data and failed pages fail instead of honest-empty',
    () async {
      await expectLater(
        loadData(plans: [plan()..['patient_id'] = 'foreign']),
        throwsStateError,
      );
      await expectLater(
        loadData(schedules: [], logs: [log(1)]),
        throwsFormatException,
      );
      await expectLater(
        loadData(logs: [log(1)..['status'] = 'unknown']),
        throwsFormatException,
      );
      await expectLater(
        loadReportPages('x', (_, offset, _) async {
          if (offset > 0) throw StateError('page failed');
          return [
            {'id': 'one'},
          ];
        }),
        throwsStateError,
      );
      await expectLater(
        loadReportPages(
          'x',
          (_, _, _) async => [
            {'id': 'duplicate'},
          ],
        ),
        throwsStateError,
      );
    },
  );

  test('QR oversize is rejected before authentication/network', () async {
    var calls = 0;
    final api = HealthReportApiClient(
      baseUrl: 'https://offline.invalid',
      accessToken: () {
        calls++;
        return 'unused';
      },
    );
    await expectLater(
      api.upload(Uint8List(healthReportQrMaxBytes + 1), 'full.pdf'),
      throwsA(
        isA<HealthReportApiException>().having(
          (e) => e.message,
          'message',
          contains('5 MiB'),
        ),
      ),
    );
    expect(calls, 0);
    api.close();
  });

  testWidgets(
    'production build loads medication, clears successful PDF on failed regeneration',
    (tester) async {
      final medicationData = await tester.runAsync(
        () => loadData(logs: [log(1)]),
      );
      var fail = false;
      var loads = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: HealthReportExportScreen(
            record: record,
            currentUserId: () => owner,
            now: () => fixedNow,
            loadRecord: (_) async => record,
            loadVitals: (_, _) async => [],
            loadMedications: (user, range, at) async {
              loads++;
              expect(user, owner);
              expect(range.start, period.start);
              expect(at, fixedNow);
              if (fail) throw StateError('network');
              return medicationData!;
            },
          ),
        ),
      );
      expect(find.text('Sắp có'), findsNothing);
      await tester.tap(find.byKey(const Key('generate-health-report')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('generated-report')), findsOneWidget);
      fail = true;
      await tester.tap(find.byKey(const Key('generate-health-report')));
      await tester.pumpAndSettle();
      expect(loads, 2);
      expect(find.byKey(const Key('report-error')), findsOneWidget);
      expect(find.byKey(const Key('generated-report')), findsNothing);
      expect(find.byKey(const Key('share-health-report')), findsNothing);
    },
  );

  testWidgets(
    'account switch discards in-flight medication and does not use passed record',
    (tester) async {
      String? user = owner;
      final changes = StreamController<String?>();
      final pending = Completer<HealthReportMedications>();
      var loadedRecord = false;
      await tester.pumpWidget(
        MaterialApp(
          home: HealthReportExportScreen(
            record: const HealthRecord(patientName: 'STALE'),
            currentUserId: () => user,
            accountChanges: changes.stream,
            now: () => fixedNow,
            loadRecord: (id) async {
              loadedRecord = true;
              expect(id, owner);
              return record;
            },
            loadVitals: (_, _) async => [],
            loadMedications: (_, _, _) => pending.future,
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('generate-health-report')));
      await tester.pump();
      expect(loadedRecord, isTrue);
      user = 'second-owner';
      changes.add(user);
      await tester.pump();
      pending.complete(HealthReportMedications.empty());
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('generated-report')), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await tester.runAsync(changes.close);
    },
  );

  testWidgets('disposed generation ignores late completion', (tester) async {
    final pending = Completer<Uint8List>();
    await tester.pumpWidget(
      MaterialApp(
        home: HealthReportExportScreen(
          record: record,
          buildReport: (_, _) => pending.future,
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('generate-health-report')));
    await tester.pump();
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    pending.complete(Uint8List.fromList([1, 2, 3]));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'oversize complete local PDF still previews/shares; no QR upload',
    (tester) async {
      var uploads = 0;
      Uint8List? preview, share;
      await tester.pumpWidget(
        MaterialApp(
          home: HealthReportExportScreen(
            record: record,
            buildReport: (_, _) async => Uint8List(healthReportQrMaxBytes + 1),
            previewReport: (b) async {
              preview = b;
              return true;
            },
            shareReport: (b, _) async {
              share = b;
              return true;
            },
            uploadReport: (_, _) async {
              uploads++;
              throw StateError('must not upload');
            },
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('generate-health-report')));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, -600));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('preview-health-report')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('qr-health-report')));
      await tester.pumpAndSettle();
      expect(find.text(healthReportOversizeMessage), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('share-health-report')));
      await tester.tap(find.byKey(const Key('share-health-report')));
      await tester.pump();
      expect(share, same(preview));
      expect(uploads, 0);
    },
  );

  testWidgets(
    'range change invalidates an old successful PDF and late QR response',
    (tester) async {
      final upload = Completer<TemporaryHealthReport>();
      await tester.pumpWidget(
        MaterialApp(
          home: HealthReportExportScreen(
            record: record,
            now: () => fixedNow,
            buildReport: (_, _) async => Uint8List.fromList([1, 2, 3]),
            pickVitalsRange: (_, _) async => DateTimeRange(
              start: DateTime(2026, 11, 1),
              end: DateTime(2026, 11, 7),
            ),
            uploadReport: (_, _) => upload.future,
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('generate-health-report')));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, -600));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('qr-health-report')));
      await tester.pump();
      await tester.ensureVisible(
        find.byKey(const Key('customize-report-vitals-range')),
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('customize-report-vitals-range')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('generated-report')), findsNothing);
      upload.complete(
        TemporaryHealthReport(
          downloadUrl: Uri.parse('https://offline.invalid/old'),
          expiresAt: fixedNow.add(const Duration(minutes: 10)),
          expiresInSeconds: 600,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('health-report-qr-image')), findsNothing);
      expect(find.byKey(const Key('share-health-report')), findsNothing);
    },
  );

  testWidgets('new request after account change wins over old completion', (
    tester,
  ) async {
    String? user = owner;
    final changes = StreamController<String?>();
    final first = Completer<Uint8List>();
    var calls = 0;
    Uint8List? shared;
    await tester.pumpWidget(
      MaterialApp(
        home: HealthReportExportScreen(
          record: record,
          currentUserId: () => user,
          accountChanges: changes.stream,
          buildReport: (_, _) {
            calls++;
            return calls == 1
                ? first.future
                : Future.value(Uint8List.fromList([2]));
          },
          shareReport: (b, _) async {
            shared = b;
            return true;
          },
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('generate-health-report')));
    await tester.pump();
    user = 'second';
    changes.add(user);
    await tester.pump();
    await tester.tap(find.byKey(const Key('generate-health-report')));
    await tester.pumpAndSettle();
    first.complete(Uint8List.fromList([1]));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('share-health-report')));
    await tester.pump();
    expect(shared, orderedEquals([2]));
    user = null;
    changes.add(null);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('generated-report')), findsNothing);
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.runAsync(changes.close);
  });

  test(
    'real PDF fixtures: empty, mixed, 140 rows and >20 pages with long Vietnamese text',
    () async {
      final mixed = await loadData(
        logs: [
          log(1),
          log(2, taken: '2026-11-01T01:30:00Z'),
          log(3, taken: '2026-11-01T01:30:01Z'),
          log(4, status: 'MISSED', taken: null),
          log(5, status: 'SKIPPED', taken: null),
          log(6, status: 'PENDING', taken: null),
          log(
            7,
            status: 'PENDING',
            date: '2026-11-07',
            time: '23:55:00',
            taken: null,
          ),
          log(8),
        ],
      );
      final volume = await loadData(
        logs: [
          for (var i = 0; i < 140; i++)
            log(
              i,
              status: ['TAKEN', 'TAKEN', 'MISSED', 'SKIPPED'][i % 4],
              taken: i % 4 == 1
                  ? '2026-11-01T01:30:01Z'
                  : '2026-11-01T01:00:00Z',
            ),
        ],
      );
      expect(volume.adherence, '50%');
      final longPlan = plan()
        ..['custom_medicine_name'] =
            'Thuốc tiếng Việt rất dài bảo vệ sức khỏe người bệnh ${'ViệtNam' * 30}'
        ..['instructions'] =
            '${'Uống sau ăn, kiểm tra hướng dẫn; không tự ý đổi liều.\n\n' * 120}KẾT THÚC HƯỚNG DẪN';
      final stress = await loadData(
        plans: [
          longPlan,
          plan(id: 'p2'),
        ],
        schedules: [
          {'id': 's1', 'plan_id': 'p1'},
          {'id': 's2', 'plan_id': 'p2'},
        ],
        logs: [
          for (var i = 0; i < 1203; i++) log(i, schedule: i == 0 ? 's1' : 's2'),
        ],
      );
      final pagination = HealthReportMedications(
        medicines: [
          ReportMedicine.fromJson(
            plan(name: 'QA Thuốc mẫu dài hạn — giả lập')
              ..['instructions'] =
                  'DỮ LIỆU QA GIẢ — không dùng để điều trị.\nKiểm tra tiếng Việt và xuống dòng.',
          ),
          ReportMedicine.fromJson(
            plan(
                id: 'p2',
                name: 'QA Thuốc mẫu ngắn hạn — giả lập',
                end: '2026-11-07',
              )
              ..['instructions'] =
                  'DỮ LIỆU QA GIẢ — không dùng để điều trị.\nKiểm tra tiếng Việt và xuống dòng.',
          ),
        ],
        doses: mixed.doses,
      );
      final fixtures = {
        'empty': HealthReportMedications.empty(),
        'mixed': mixed,
        'volume': volume,
        'stress': stress,
        'pagination': pagination,
      };
      for (final fixture in fixtures.entries) {
        final bytes = await const HealthReportDocumentBuilder().build(
          record: fixture.key == 'mixed'
              ? record.copyWith(
                  allergies: const [
                    MedicalEntry(name: 'Penicillin', severity: 'Cao'),
                  ],
                  chronicConditions: const [
                    MedicalEntry(name: 'Tăng huyết áp'),
                  ],
                )
              : record,
          vitalReadings: fixture.key == 'mixed'
              ? [
                  VitalReading.bloodPressure(
                    systolic: 150,
                    diastolic: 95,
                    heartRate: 88,
                    measuredAt: DateTime.parse('2026-11-01T01:15:00Z'),
                  ),
                  VitalReading.bloodGlucose(
                    value: 8.2,
                    context: GlucoseContext.twoHoursAfterMeal,
                    measuredAt: DateTime.parse('2026-11-01T02:00:00Z'),
                  ),
                ]
              : [],
          generatedAt: fixedNow,
          vitalsPeriodStart: period.start,
          vitalsPeriodEnd: period.end,
          medications: fixture.value,
        );
        expect(bytes.length, greaterThan(1000));
        if (const bool.fromEnvironment('DFOI381_ARTIFACTS')) {
          await File('build/dfoi381-${fixture.key}.pdf').writeAsBytes(bytes);
        }
      }
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
