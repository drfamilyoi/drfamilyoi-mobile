import 'package:drfamilyoi_mobile_pharmacist/screens/health_profile/health_record.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/health_profile/health_record_repository.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/vitals_tracking/vital_reading.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/vitals_tracking/vital_reading_repository.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/vitals_tracking/vitals_tracking_controller.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/vitals_tracking/vitals_tracking_view.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart' show T, PrimaryButton;
import 'package:intl/intl.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _selectReadingAction(
  WidgetTester tester,
  String readingId,
  String action,
) async {
  final menu = find.byKey(Key('vital-actions-$readingId'));
  await tester.scrollUntilVisible(menu, 180);
  await tester.ensureVisible(menu);
  await tester.pumpAndSettle();
  await tester.tap(menu);
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(Key('$action-vital-$readingId')));
  await tester.pumpAndSettle();
}

void main() {
  final now = DateTime(2026, 9, 30, 10);

  testWidgets('groups readings by day and keeps the warning, details and note readable', (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = MemoryVitalRepository([
      VitalReading.bloodPressure(
        id: 'urgent', systolic: 300, diastolic: 200, heartRate: 195,
        isMedicationTaken: false, measuredAt: now, note: 'Đo sau khi nghỉ.',
      ),
      VitalReading.bloodPressure(
        id: 'same-day', systolic: 112, diastolic: 72, heartRate: 70,
        measuredAt: now.subtract(const Duration(hours: 2)),
      ),
    ]);
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.5)),
        child: child!,
      ),
      home: VitalsTrackingView(repository: repo, now: () => now),
    ));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const Key('vital-actions-urgent')), 180);
    final card = find.byKey(const Key('vital-reading-urgent'));
    for (final text in [
      '300/200 mmHg',
      '195 nhịp/phút',
      'Đã dùng thuốc',
      'Chưa',
      'Cao nghiêm trọng',
      'Cần được đánh giá y tế khẩn cấp.',
      'Đo sau khi nghỉ.',
    ]) {
      expect(find.descendant(of: card, matching: find.text(text)), findsOneWidget);
    }
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Text &&
            widget.data == '30/09/2026' &&
            widget.key != const Key('vitals-chart-period'),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('add-vital-reading')).hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('180 readings show a ten-row preview and a second history page', (tester) async {
    final repo = PagedMemoryVitals([
      for (var i = 0; i < 180; i++)
        VitalReading.bloodPressure(
          id: 'record-$i', systolic: 120, diastolic: 80, heartRate: 70,
          measuredAt: now.subtract(Duration(minutes: i * 3)),
        ),
    ]);
    await tester.pumpWidget(MaterialApp(
      home: VitalsTrackingView(repository: repo, now: () => now),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('export-health-report-from-vitals')).hitTestable(), findsOneWidget);
    expect(find.byKey(const Key('add-vital-reading')).hitTestable(), findsOneWidget);
    final all = find.byKey(const Key('vitals-view-all'));
    await tester.scrollUntilVisible(all, 450, scrollable: find.byType(Scrollable).first);
    expect(find.byKey(const Key('vital-reading-record-10')), findsNothing);
    await tester.tap(all);
    await tester.pumpAndSettle();
    expect(repo.cursors, [null]);
    final position = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    position.jumpTo(position.maxScrollExtent - 200);
    await tester.pumpAndSettle();
    expect(repo.cursors, [null, 'record-23']);
  });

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
        'Chỉ số thuộc vùng tăng huyết áp độ 2',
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
    expect(find.byKey(const Key('vital-reading-g1')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('vital-reading-g1')),
        matching: find.text('8.2 mmol/L'),
      ),
      findsOneWidget,
    );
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
    expect(scaffold.backgroundColor, T.ground);
    final appBar = tester.widget<AppBar>(find.byType(AppBar).first);
    expect(appBar.centerTitle, isFalse);
    final export = find.byKey(const Key('export-health-report-from-vitals'));
    await tester.scrollUntilVisible(export, 180);
    await tester.ensureVisible(export);
    await tester.pumpAndSettle();
    await tester.tap(export);
    await tester.pumpAndSettle();

    expect(find.text('Xuất báo cáo PDF'), findsOneWidget);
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
    expect(
      find.descendant(
        of: find.byKey(const Key('vital-reading-created-1')),
        matching: find.text('5.5 mmol/L'),
      ),
      findsOneWidget,
    );
    expect(find.text('6.5 đơn vị'), findsOneWidget);
    expect(repository.values.single.insulinUnits, 6.5);
    await _selectReadingAction(tester, 'created-1', 'delete');
    expect(find.text('Xóa chỉ số này?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('confirm-delete-vital')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('vital-reading-created-1')), findsNothing);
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
          .widget<PrimaryButton>(find.byKey(const Key('save-vital-reading')))
          .onTap,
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
          .widget<PrimaryButton>(find.byKey(const Key('save-vital-reading')))
          .onTap,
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
    expect(tester.widget<PrimaryButton>(saveButton).onTap, isNull);
    await tester.enterText(find.byKey(const Key('systolic-field')), '120');
    await tester.enterText(find.byKey(const Key('diastolic-field')), '80');
    await tester.pump();
    expect(tester.widget<PrimaryButton>(saveButton).onTap, isNull);
    await tester.enterText(find.byKey(const Key('heart-rate-field')), '72');
    await tester.pump();

    expect(tester.widget<PrimaryButton>(saveButton).onTap, isNotNull);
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
    expect(tester.widget<PrimaryButton>(saveButton).onTap, isNull);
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
    expect(tester.widget<PrimaryButton>(saveButton).onTap, isNull);
    await tester.enterText(
      find.byKey(const Key('insulin-units-field')),
      '1000.01',
    );
    await tester.pump();
    expect(
      find.text('Liều insulin phải từ 0,01 đến 1.000 đơn vị.'),
      findsOneWidget,
    );
    expect(tester.widget<PrimaryButton>(saveButton).onTap, isNull);
    await tester.enterText(find.byKey(const Key('glucose-field')), '5.5');
    await tester.enterText(find.byKey(const Key('insulin-units-field')), '4.5');
    await tester.pump();
    expect(tester.widget<PrimaryButton>(saveButton).onTap, isNotNull);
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
    await _selectReadingAction(tester, 'bp-edit', 'edit');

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
        matching: find.byIcon(PhosphorIconsRegular.slidersHorizontal),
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

    expect(repository.lastFrom, VitalPeriod.quarter.rollingStart(now));
    expect(repository.lastTo, now);

    // Không có dữ liệu vẫn giữ khung: khoảng thời gian và nút bỏ khoảng.
    final empty = find.byKey(const Key('vitals-chart-empty'));
    expect(empty, findsOneWidget);
    expect(
      find.descendant(
        of: empty,
        matching: find.text(
          '${DateFormat('dd/MM/yyyy').format(VitalPeriod.quarter.rollingStart(now))}'
          ' – ${DateFormat('dd/MM/yyyy').format(now)}',
        ),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('clear-custom-range')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('clear-custom-range')), findsNothing);
    expect(repository.lastFrom, VitalPeriod.day.start(now));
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
      error: const VitalReadingRepositoryException.connection(),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: VitalsTrackingView(repository: repository, now: () => now),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('vitals-error')), findsOneWidget);
    expect(find.text(vitalConnectionErrorMessage), findsOneWidget);
    expect(find.text('Thử lại'), findsOneWidget);

    repository.error = null;
    await tester.ensureVisible(find.text('Thử lại'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('vitals-error')), findsNothing);
    expect(find.byKey(const Key('vitals-chart-empty')), findsOneWidget);
  });

  testWidgets('failed create preserves form values and can be retried', (
    tester,
  ) async {
    final repository = MemoryVitalRepository([]);
    await tester.pumpWidget(
      MaterialApp(
        home: VitalsTrackingView(repository: repository, now: () => now),
      ),
    );
    await tester.pumpAndSettle();
    repository.error = const VitalReadingRepositoryException.connection();

    await tester.tap(find.byKey(const Key('add-vital-reading')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('systolic-field')), '110');
    await tester.enterText(find.byKey(const Key('diastolic-field')), '70');
    await tester.enterText(find.byKey(const Key('heart-rate-field')), '72');
    await tester.ensureVisible(find.byKey(const Key('save-vital-reading')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<PrimaryButton>(find.byKey(const Key('save-vital-reading')))
          .onTap,
      isNotNull,
    );
    await tester.tap(find.byKey(const Key('save-vital-reading')));
    await tester.pumpAndSettle();

    expect(find.text(vitalConnectionErrorMessage), findsWidgets);
    expect(repository.values, isEmpty);
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('systolic-field')))
          .controller!
          .text,
      '110',
    );
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('diastolic-field')))
          .controller!
          .text,
      '70',
    );
    expect(find.text('Đã lưu chỉ số sức khỏe.'), findsNothing);

    repository.error = null;
    await tester.ensureVisible(find.byKey(const Key('save-vital-reading')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save-vital-reading')));
    await tester.pumpAndSettle();
    expect(repository.values, hasLength(1));
    expect(find.text('Đã lưu chỉ số sức khỏe.'), findsOneWidget);
  });

  testWidgets('failed delete keeps the reading and allows retry', (
    tester,
  ) async {
    final reading = VitalReading.bloodPressure(
      id: 'bp-delete',
      systolic: 110,
      diastolic: 70,
      heartRate: 72,
      measuredAt: now,
    );
    final repository = MemoryVitalRepository([reading]);
    await tester.pumpWidget(
      MaterialApp(
        home: VitalsTrackingView(repository: repository, now: () => now),
      ),
    );
    await tester.pumpAndSettle();
    repository.error = const VitalReadingRepositoryException.connection();

    await tester.drag(
      find.byKey(const Key('vitals-scroll')),
      const Offset(0, -500),
    );
    await tester.pumpAndSettle();
    await _selectReadingAction(tester, 'bp-delete', 'delete');
    await tester.tap(find.byKey(const Key('confirm-delete-vital')));
    await tester.pumpAndSettle();

    expect(find.text(vitalConnectionErrorMessage), findsOneWidget);
    expect(repository.values, contains(reading));
    expect(find.byKey(const Key('vital-reading-bp-delete')), findsOneWidget);

    repository.error = null;
    await _selectReadingAction(tester, 'bp-delete', 'delete');
    await tester.tap(find.byKey(const Key('confirm-delete-vital')));
    await tester.pumpAndSettle();
    expect(repository.values, isEmpty);
    expect(find.byKey(const Key('vital-reading-bp-delete')), findsNothing);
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
    for (final key in ['week', 'month', 'quarter']) {
      await tester.tap(find.byKey(Key('period-$key')));
      await tester.pumpAndSettle();
    }
    expect(repository.loads, greaterThanOrEqualTo(4));
  });

  testWidgets('month tab groups each month and tapping a dot shows it', (
    tester,
  ) async {
    final repository = MemoryVitalRepository([
      VitalReading.bloodPressure(
        id: 'bp1',
        systolic: 162,
        diastolic: 101,
        heartRate: 90,
        isMedicationTaken: false,
        measuredAt: DateTime(2026, 2, 10, 8),
      ),
      VitalReading.bloodPressure(
        id: 'bp2',
        systolic: 130,
        diastolic: 85,
        heartRate: 80,
        measuredAt: DateTime(2026, 2, 20, 8),
      ),
      VitalReading.bloodPressure(
        id: 'bp3',
        systolic: 118,
        diastolic: 76,
        heartRate: 70,
        measuredAt: now.subtract(const Duration(hours: 1)),
      ),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: VitalsTrackingView(repository: repository, now: () => now),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('period-month')));
    await tester.pumpAndSettle();

    final summary = find.byKey(const Key('vitals-chart-summary'));
    expect(
      find.descendant(of: summary, matching: find.text('10/2025 – 09/2026')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: summary,
        matching: find.text('118–162 mmHg', findRichText: true),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: summary, matching: find.text('3 lần đo')),
      findsOneWidget,
    );

    // 12 tháng từ 10/2025, tâm mỗi tháng ở số nguyên, trục tung 34px bên phải.
    await tester.ensureVisible(find.byType(LineChart));
    await tester.pumpAndSettle();
    final chart = tester.getRect(find.byType(LineChart));
    const february = 4;
    await tester.tapAt(
      Offset(
        chart.left + (chart.width - 34) * (february + 0.5) / 12,
        chart.top + 40,
      ),
    );
    await tester.pumpAndSettle();

    final selection = find.byKey(const Key('vitals-chart-selection'));
    expect(selection, findsOneWidget);
    expect(
      find.descendant(of: selection, matching: find.text('Tháng 2/2026')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: selection,
        matching: find.text('130–162 mmHg', findRichText: true),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: selection, matching: find.text('2 lần đo')),
      findsOneWidget,
    );

    final close = find.byKey(const Key('vitals-chart-selection-close'));
    await tester.ensureVisible(close);
    await tester.pumpAndSettle();
    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(selection, findsNothing);
    expect(summary, findsOneWidget);
  });

  testWidgets('week tab labels each weekday and groups readings by day', (
    tester,
  ) async {
    // now = Thứ tư 30/09/2026, tuần chạy từ Thứ năm 24/09.
    final repository = MemoryVitalRepository([
      VitalReading.bloodPressure(
        id: 'mon-am',
        systolic: 120,
        diastolic: 80,
        heartRate: 70,
        measuredAt: DateTime(2026, 9, 28, 7),
      ),
      VitalReading.bloodPressure(
        id: 'mon-pm',
        systolic: 140,
        diastolic: 90,
        heartRate: 80,
        measuredAt: DateTime(2026, 9, 28, 20),
      ),
      VitalReading.bloodPressure(
        id: 'wed',
        systolic: 118,
        diastolic: 76,
        heartRate: 70,
        measuredAt: now.subtract(const Duration(hours: 1)),
      ),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: VitalsTrackingView(repository: repository, now: () => now),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('period-week')));
    await tester.pumpAndSettle();

    for (final day in ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN']) {
      expect(find.text(day), findsOneWidget);
    }
    expect(find.text('24/09'), findsOneWidget);
    expect(find.text('30/09'), findsOneWidget);

    // 7 ngày, tâm mỗi ngày ở số nguyên, trục tung 34px bên phải.
    await tester.ensureVisible(find.byType(LineChart));
    await tester.pumpAndSettle();
    final chart = tester.getRect(find.byType(LineChart));
    const monday = 4;
    await tester.tapAt(
      Offset(
        chart.left + (chart.width - 34) * (monday + 0.5) / 7,
        chart.top + 40,
      ),
    );
    await tester.pumpAndSettle();

    final selection = find.byKey(const Key('vitals-chart-selection'));
    expect(
      find.descendant(
        of: selection,
        matching: find.text('Thứ hai, 28/09/2026'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: selection,
        matching: find.text('120–140 mmHg', findRichText: true),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: selection, matching: find.text('2 lần đo')),
      findsOneWidget,
    );
  });

  testWidgets('month tab labels the chart axis with odd months', (
    tester,
  ) async {
    final repository = MemoryVitalRepository([
      VitalReading.bloodPressure(
        id: 'bp1',
        systolic: 130,
        diastolic: 85,
        heartRate: 75,
        measuredAt: DateTime(2026, 2, 10, 8),
      ),
      VitalReading.bloodPressure(
        id: 'bp2',
        systolic: 125,
        diastolic: 80,
        heartRate: 72,
        measuredAt: now.subtract(const Duration(hours: 1)),
      ),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: VitalsTrackingView(repository: repository, now: () => now),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('period-month')));
    await tester.pumpAndSettle();

    for (final month in [1, 3, 5, 7, 9, 11]) {
      expect(find.text('Tháng $month'), findsOneWidget);
    }
    expect(find.text('2026'), findsOneWidget);
    for (final month in [2, 4, 6, 8, 10, 12]) {
      expect(find.text('Tháng $month'), findsNothing);
    }

    await tester.tap(find.byKey(const Key('period-quarter')));
    await tester.pumpAndSettle();
    for (final month in [7, 8, 9]) {
      expect(find.text('Tháng $month'), findsOneWidget);
    }
    expect(find.text('Tháng 6'), findsNothing);
  });
}

class MemoryVitalRepository implements VitalReadingRepository {
  final List<VitalReading> values;
  Object? error;
  int loads = 0;
  int next = 1;
  DateTime? lastFrom;
  DateTime? lastTo;
  MemoryVitalRepository(this.values, {this.error});

  @override
  Future<VitalReading> create(VitalReading reading) async {
    if (error != null) throw error!;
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
  Future<void> delete(String id) async {
    if (error != null) throw error!;
    values.removeWhere((reading) => reading.id == id);
  }

  @override
  Future<VitalReading> update(VitalReading reading) async {
    if (error != null) throw error!;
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

class PagedMemoryVitals extends MemoryVitalRepository implements VitalReadingPageSource {
  PagedMemoryVitals(super.values);

  final cursors = <String?>[];

  @override
  Future<VitalReadingPage> loadPage({
    required VitalMetricType metricType,
    required DateTime from,
    required DateTime to,
    VitalReading? after,
  }) async {
    cursors.add(after?.id);
    final all = await load(metricType: metricType, from: from, to: to);
    final start = after == null ? 0 : all.indexWhere((row) => row.id == after.id) + 1;
    final items = all.skip(start).take(24).toList();
    return (items: items, next: start + items.length < all.length ? items.last : null);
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
