import 'package:drfamilyoi_mobile_pharmacist/screens/vitals_tracking/vital_reading.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/vitals_tracking/vital_reading_repository.dart';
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
        measuredAt: now.subtract(const Duration(hours: 1)),
      ),
      VitalReading.bloodPressure(
        id: 'bp2',
        systolic: 125,
        diastolic: 80,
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
    await tester.drag(
      find.byKey(const Key('vitals-scroll')),
      const Offset(0, -520),
    );
    await tester.pumpAndSettle();
    expect(find.text('Cao hơn khoảng tham chiếu'), findsOneWidget);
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
    await tester.enterText(find.byKey(const Key('glucose-field')), '5.6');
    await tester.tap(find.byKey(const Key('save-vital-reading')));
    await tester.pumpAndSettle();

    await tester.drag(
      find.byKey(const Key('vitals-scroll')),
      const Offset(0, -520),
    );
    await tester.pumpAndSettle();
    expect(find.text('5.6 mmol/L'), findsOneWidget);
    await tester.tap(find.byKey(const Key('delete-vital-created-1')));
    await tester.pumpAndSettle();
    expect(find.text('Xóa chỉ số này?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('confirm-delete-vital')));
    await tester.pumpAndSettle();
    expect(find.text('5.6 mmol/L'), findsNothing);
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
    final repository = MemoryVitalRepository([]);
    await tester.pumpWidget(
      MaterialApp(
        home: VitalsTrackingView(repository: repository, now: () => now),
      ),
    );
    await tester.pumpAndSettle();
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
  MemoryVitalRepository(this.values, {this.error});

  @override
  Future<VitalReading> create(VitalReading reading) async {
    final created = reading.metricType == VitalMetricType.bloodPressure
        ? VitalReading.bloodPressure(
            id: 'created-${next++}',
            systolic: reading.systolic!,
            diastolic: reading.diastolic!,
            measuredAt: reading.measuredAt,
            note: reading.note,
          )
        : VitalReading.bloodGlucose(
            id: 'created-${next++}',
            value: reading.glucoseValue!,
            context: reading.glucoseContext!,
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
  Future<List<VitalReading>> load({
    VitalMetricType? metricType,
    required DateTime from,
    required DateTime to,
  }) async {
    loads++;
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
