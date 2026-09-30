import 'package:drfamilyoi_mobile_pharmacist/screens/health_profile/health_record.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/health_profile/health_record_repository.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/vitals_tracking/vital_reading.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/vitals_tracking/vital_reading_repository.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/vitals_tracking/vitals_tracking_controller.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/vitals_tracking/vitals_tracking_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 9, 30, 10);

  testWidgets('shows line chart, switches metric and displays warnings', (
    tester,
  ) async {
    final repository = MemoryVitalRepository([
      VitalReading.bloodPressure(
        id: 'bp1',
        systolic: 150,
        diastolic: 95,
        heartRate: 88,
        measuredAt: now.subtract(const Duration(hours: 1)),
      ),
      VitalReading.bloodPressure(
        id: 'bp2',
        systolic: 125,
        diastolic: 80,
        heartRate: 72,
        measuredAt: now.subtract(const Duration(days: 1)),
      ),
      VitalReading.bloodGlucose(
        id: 'g1',
        value: 8.2,
        context: GlucoseContext.fasting,
        measuredAt: now,
      ),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: VitalsTrackingView(repository: repository, now: () => now),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('vitals-line-chart')), findsOneWidget);
    expect(find.byKey(const Key('vitals-safety-note')), findsNothing);
    await tester.drag(
      find.byKey(const Key('vitals-scroll')),
      const Offset(0, -520),
    );
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Chỉ số thuộc vùng tăng huyết áp độ 2. Nên liên hệ bác sĩ hoặc cơ sở y tế để được tư vấn.',
      ),
      findsOneWidget,
    );
    await tester.drag(
      find.byKey(const Key('vitals-scroll')),
      const Offset(0, 520),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Đường huyết').first);
    await tester.pumpAndSettle();
    await tester.drag(
      find.byKey(const Key('vitals-scroll')),
      const Offset(0, -520),
    );
    await tester.pumpAndSettle();
    expect(find.text('8.2 mmol/L'), findsOneWidget);
    expect(find.textContaining('Lúc đói'), findsOneWidget);
  });

  testWidgets('uses health-profile paper and opens report export', (
    tester,
  ) async {
    final repository = MemoryVitalRepository([]);
    final healthRepository = MemoryHealthRecordRepository(
      const HealthRecord(id: 'health-1', bloodType: 'O+'),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: VitalsTrackingView(
          repository: repository,
          healthRecordRepository: healthRepository,
          now: () => now,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
    expect(scaffold.backgroundColor, const Color(0xFFF7F3EA));
    final appBar = tester.widget<AppBar>(find.byType(AppBar).first);
    expect(appBar.centerTitle, isFalse);
    final export = find.byKey(const Key('export-health-report-from-vitals'));
    await tester.scrollUntilVisible(export, 180);
    await tester.tap(export);
    await tester.pumpAndSettle();

    expect(find.text('Xuất báo cáo sức khỏe'), findsOneWidget);
    expect(healthRepository.loads, 1);
  });

  testWidgets('saves a glucose reading and confirms deletion', (tester) async {
    final repository = MemoryVitalRepository([]);
    await tester.pumpWidget(
      MaterialApp(
        home: VitalsTrackingView(repository: repository, now: () => now),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Đường huyết').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add-vital-reading')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('vitals-safety-note')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('glucose-field')), '5.5');
    await tester.enterText(find.byKey(const Key('insulin-units-field')), '6.5');
    await tester.pump();
    await tester.tap(find.byKey(const Key('save-vital-reading')));
    await tester.pumpAndSettle();

    await tester.drag(
      find.byKey(const Key('vitals-scroll')),
      const Offset(0, -520),
    );
    await tester.pumpAndSettle();
    expect(find.text('5.5 mmol/L'), findsOneWidget);
    expect(find.textContaining('Insulin: 6.5 đơn vị'), findsOneWidget);
    expect(repository.values.single.insulinUnits, 6.5);
    await tester.tap(find.byKey(const Key('delete-vital-created-1')));
    await tester.pumpAndSettle();
    expect(find.text('Xóa chỉ số này?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('confirm-delete-vital')));
    await tester.pumpAndSettle();
    expect(find.text('5.5 mmol/L'), findsNothing);
  });

  testWidgets('saves an out-of-reference reading and recommends a doctor', (
    tester,
  ) async {
    final repository = MemoryVitalRepository([]);
    await tester.pumpWidget(
      MaterialApp(
        home: VitalsTrackingView(repository: repository, now: () => now),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add-vital-reading')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('systolic-field')), '150');
    await tester.enterText(find.byKey(const Key('diastolic-field')), '95');
    await tester.enterText(find.byKey(const Key('heart-rate-field')), '88');
    await tester.tap(find.byKey(const Key('medication-taken-field')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Đã dùng thuốc').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('save-vital-reading')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save-vital-reading')));
    await tester.pumpAndSettle();

    expect(find.text('Chỉ số cần lưu ý'), findsOneWidget);
    expect(
      find.textContaining('Nên liên hệ bác sĩ hoặc cơ sở y tế để được tư vấn.'),
      findsOneWidget,
    );
    expect(repository.values, hasLength(1));
    expect(repository.values.single.heartRate, 88);
    expect(repository.values.single.isMedicationTaken, isTrue);
    await tester.tap(find.byKey(const Key('dismiss-vital-warning')));
    await tester.pumpAndSettle();
  });

  testWidgets('warns when fasting glucose is in the elevated range', (
    tester,
  ) async {
    final repository = MemoryVitalRepository([]);
    await tester.pumpWidget(
      MaterialApp(
        home: VitalsTrackingView(repository: repository, now: () => now),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Đường huyết').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add-vital-reading')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('glucose-field')), '5.6');
    await tester.pump();
    await tester.tap(find.byKey(const Key('save-vital-reading')));
    await tester.pumpAndSettle();

    expect(find.text('Chỉ số cần lưu ý'), findsOneWidget);
    expect(
      find.textContaining('Đường huyết lúc đói ở mức cần lưu ý.'),
      findsOneWidget,
    );
    expect(repository.values, hasLength(1));
  });

  testWidgets('rejects blood-pressure values outside supported input ranges', (
    tester,
  ) async {
    final repository = MemoryVitalRepository([]);
    await tester.pumpWidget(
      MaterialApp(
        home: VitalsTrackingView(repository: repository, now: () => now),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add-vital-reading')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('save-vital-reading')))
          .onPressed,
      isNull,
    );
    for (final key in ['systolic-field', 'diastolic-field']) {
      final decorator = tester.widget<InputDecorator>(
        find.descendant(
          of: find.byKey(Key(key)),
          matching: find.byType(InputDecorator),
        ),
      );
      expect(decorator.decoration.suffixText, 'mmHg');
      expect(
        decorator.decoration.floatingLabelBehavior,
        FloatingLabelBehavior.always,
      );
    }
    expect(
      tester.getSize(find.byKey(const Key('systolic-field'))).width,
      greaterThan(250),
    );
    await tester.enterText(find.byKey(const Key('systolic-field')), '400');
    await tester.pump();
    expect(find.text('Tâm thu phải từ 20 đến 300 mmHg.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('diastolic-field')), '5');
    await tester.pump();
    expect(find.text('Tâm trương phải từ 15 đến 250 mmHg.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('heart-rate-field')), '301');
    await tester.pump();

    expect(find.text('Nhịp tim phải từ 15 đến 300 nhịp/phút.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('systolic-field')), '70');
    await tester.enterText(find.byKey(const Key('diastolic-field')), '80');
    await tester.pump();
    expect(find.text('Tâm trương phải nhỏ hơn tâm thu.'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('save-vital-reading')))
          .onPressed,
      isNull,
    );
    expect(repository.values, isEmpty);
  });

  testWidgets('enables save only when blood-pressure fields are valid', (
    tester,
  ) async {
    final repository = MemoryVitalRepository([]);
    await tester.pumpWidget(
      MaterialApp(
        home: VitalsTrackingView(repository: repository, now: () => now),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add-vital-reading')));
    await tester.pumpAndSettle();

    final saveButton = find.byKey(const Key('save-vital-reading'));
    expect(tester.widget<FilledButton>(saveButton).onPressed, isNull);
    await tester.enterText(find.byKey(const Key('systolic-field')), '120');
    await tester.enterText(find.byKey(const Key('diastolic-field')), '80');
    await tester.pump();
    expect(tester.widget<FilledButton>(saveButton).onPressed, isNull);
    await tester.enterText(find.byKey(const Key('heart-rate-field')), '72');
    await tester.pump();

    expect(tester.widget<FilledButton>(saveButton).onPressed, isNotNull);
  });

  testWidgets('rejects glucose values outside the supported input range', (
    tester,
  ) async {
    final repository = MemoryVitalRepository([]);
    await tester.pumpWidget(
      MaterialApp(
        home: VitalsTrackingView(repository: repository, now: () => now),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Đường huyết').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add-vital-reading')));
    await tester.pumpAndSettle();
    final saveButton = find.byKey(const Key('save-vital-reading'));
    expect(tester.widget<FilledButton>(saveButton).onPressed, isNull);
    final glucoseDecorator = tester.widget<InputDecorator>(
      find.descendant(
        of: find.byKey(const Key('glucose-field')),
        matching: find.byType(InputDecorator),
      ),
    );
    expect(glucoseDecorator.decoration.suffixText, 'mmol/L');
    expect(
      glucoseDecorator.decoration.floatingLabelBehavior,
      FloatingLabelBehavior.always,
    );
    await tester.enterText(find.byKey(const Key('glucose-field')), '0.9');
    await tester.pump();

    expect(
      find.text('Đường huyết phải từ 1,0 đến 60,0 mmol/L.'),
      findsOneWidget,
    );
    expect(tester.widget<FilledButton>(saveButton).onPressed, isNull);
    await tester.enterText(
      find.byKey(const Key('insulin-units-field')),
      '1000.01',
    );
    await tester.pump();
    expect(
      find.text('Liều insulin phải từ 0,01 đến 1.000 đơn vị.'),
      findsOneWidget,
    );
    expect(tester.widget<FilledButton>(saveButton).onPressed, isNull);
    await tester.enterText(find.byKey(const Key('glucose-field')), '5.5');
    await tester.enterText(find.byKey(const Key('insulin-units-field')), '4.5');
    await tester.pump();
    expect(tester.widget<FilledButton>(saveButton).onPressed, isNotNull);
    expect(repository.values, isEmpty);
  });

  testWidgets('offers separate controls for measurement date and time', (
    tester,
  ) async {
    final repository = MemoryVitalRepository([]);
    await tester.pumpWidget(
      MaterialApp(
        home: VitalsTrackingView(repository: repository, now: () => now),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add-vital-reading')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('measured-date-field')), findsOneWidget);
    expect(find.byKey(const Key('measured-time-field')), findsOneWidget);
    expect(find.text('10:00'), findsOneWidget);
    await tester.tap(find.byKey(const Key('measured-time-field')));
    await tester.pumpAndSettle();

    expect(find.byType(TimePickerDialog), findsOneWidget);
  });

  testWidgets('edits a saved reading from measurement history', (tester) async {
    final repository = MemoryVitalRepository([
      VitalReading.bloodPressure(
        id: 'bp-edit',
        systolic: 118,
        diastolic: 78,
        heartRate: 72,
        measuredAt: now.subtract(const Duration(hours: 2)),
      ),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: VitalsTrackingView(repository: repository, now: () => now),
      ),
    );
    await tester.pumpAndSettle();
    final edit = find.byKey(const Key('edit-vital-bp-edit'));
    await tester.scrollUntilVisible(edit, 180);
    await tester.tap(edit);
    await tester.pumpAndSettle();

    expect(find.text('Sửa huyết áp'), findsOneWidget);
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('systolic-field')))
          .controller!
          .text,
      '118',
    );
    await tester.enterText(find.byKey(const Key('systolic-field')), '119');
    await tester.ensureVisible(find.byKey(const Key('save-vital-reading')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('save-vital-reading')));
    await tester.pumpAndSettle();

    expect(repository.values.single.systolic, 119);
    expect(find.text('Đã cập nhật chỉ số sức khỏe.'), findsOneWidget);
  });

  testWidgets('applies a custom graph date and time range', (tester) async {
    final repository = MemoryVitalRepository([]);
    await tester.pumpWidget(
      MaterialApp(
        home: VitalsTrackingView(repository: repository, now: () => now),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const Key('period-custom')),
        matching: find.byIcon(Icons.tune),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('period-custom')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('custom-from-date')), findsOneWidget);
    expect(find.byKey(const Key('custom-from-time')), findsOneWidget);
    expect(find.byKey(const Key('custom-to-date')), findsOneWidget);
    expect(find.byKey(const Key('custom-to-time')), findsOneWidget);
    await tester.tap(find.byKey(const Key('apply-custom-range')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('custom-range-summary')), findsOneWidget);
    expect(repository.lastFrom, VitalPeriod.quarter.start(now));
    expect(repository.lastTo, now);
  });

  testWidgets('accepts extreme glucose and shows urgent medical warning', (
    tester,
  ) async {
    final repository = MemoryVitalRepository([]);
    await tester.pumpWidget(
      MaterialApp(
        home: VitalsTrackingView(repository: repository, now: () => now),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Đường huyết').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add-vital-reading')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('glucose-field')), '50');
    await tester.pump();
    await tester.tap(find.byKey(const Key('save-vital-reading')));
    await tester.pumpAndSettle();

    expect(find.text('Chỉ số có thể cần xử trí khẩn cấp'), findsOneWidget);
    expect(find.textContaining('hãy đến cơ sở y tế gần nhất'), findsOneWidget);
    expect(repository.values, hasLength(1));
  });

  testWidgets('accepts severe blood pressure and shows symptom guidance', (
    tester,
  ) async {
    final repository = MemoryVitalRepository([]);
    await tester.pumpWidget(
      MaterialApp(
        home: VitalsTrackingView(repository: repository, now: () => now),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add-vital-reading')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('systolic-field')), '190');
    await tester.enterText(find.byKey(const Key('diastolic-field')), '125');
    await tester.enterText(find.byKey(const Key('heart-rate-field')), '100');
    await tester.ensureVisible(find.byKey(const Key('save-vital-reading')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save-vital-reading')));
    await tester.pumpAndSettle();

    expect(find.text('Chỉ số có thể cần xử trí khẩn cấp'), findsOneWidget);
    expect(find.textContaining('Nếu có đau ngực, khó thở'), findsOneWidget);
    expect(repository.values, hasLength(1));
  });

  testWidgets('shows empty, error and retry states', (tester) async {
    final repository = MemoryVitalRepository(
      [],
      error: StateError('Mất kết nối'),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: VitalsTrackingView(repository: repository, now: () => now),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('vitals-error')), findsOneWidget);
    expect(find.text('Thử lại'), findsOneWidget);
  });

  testWidgets('period controls request each chart range', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repository = MemoryVitalRepository([]);
    await tester.pumpWidget(
      MaterialApp(
        home: VitalsTrackingView(repository: repository, now: () => now),
      ),
    );
    await tester.pumpAndSettle();
    final controlCenters = [
      for (final key in ['day', 'week', 'month', 'quarter', 'custom'])
        tester.getCenter(find.byKey(Key('period-$key'))).dy,
    ];
    expect(controlCenters.toSet(), hasLength(1));
    for (final key in ['day', 'month', 'quarter']) {
      await tester.tap(find.byKey(Key('period-$key')));
      await tester.pumpAndSettle();
    }
    expect(repository.loads, greaterThanOrEqualTo(4));
  });
}

class MemoryVitalRepository implements VitalReadingRepository {
  final List<VitalReading> values;
  final Object? error;
  int loads = 0;
  int next = 1;
  DateTime? lastFrom;
  DateTime? lastTo;
  MemoryVitalRepository(this.values, {this.error});

  @override
  Future<VitalReading> create(VitalReading reading) async {
    final created = reading.metricType == VitalMetricType.bloodPressure
        ? VitalReading.bloodPressure(
            id: 'created-${next++}',
            systolic: reading.systolic!,
            diastolic: reading.diastolic!,
            heartRate: reading.heartRate!,
            isMedicationTaken: reading.isMedicationTaken,
            measuredAt: reading.measuredAt,
            note: reading.note,
          )
        : VitalReading.bloodGlucose(
            id: 'created-${next++}',
            value: reading.glucoseValue!,
            context: reading.glucoseContext!,
            insulinUnits: reading.insulinUnits,
            measuredAt: reading.measuredAt,
            note: reading.note,
          );
    values.add(created);
    return created;
  }

  @override
  Future<void> delete(String id) async =>
      values.removeWhere((reading) => reading.id == id);

  @override
  Future<VitalReading> update(VitalReading reading) async {
    final index = values.indexWhere((value) => value.id == reading.id);
    if (index < 0) throw StateError('Không tìm thấy chỉ số.');
    values[index] = reading;
    return reading;
  }

  @override
  Future<List<VitalReading>> load({
    VitalMetricType? metricType,
    required DateTime from,
    required DateTime to,
  }) async {
    loads++;
    lastFrom = from;
    lastTo = to;
    if (error != null) throw error!;
    return values
        .where(
          (reading) =>
              reading.metricType == metricType &&
              !reading.measuredAt.isBefore(from) &&
              !reading.measuredAt.isAfter(to),
        )
        .toList()
      ..sort((a, b) => b.measuredAt.compareTo(a.measuredAt));
  }
}

class MemoryHealthRecordRepository implements HealthRecordRepository {
  final HealthRecord? value;
  int loads = 0;

  MemoryHealthRecordRepository(this.value);

  @override
  Future<HealthRecord?> load() async {
    loads++;
    return value;
  }

  @override
  Future<HealthRecord> save(HealthRecord record) async => record;
}
