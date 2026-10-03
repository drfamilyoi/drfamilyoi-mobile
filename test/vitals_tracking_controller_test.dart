import 'package:drfamilyoi_mobile_pharmacist/screens/vitals_tracking/vital_reading.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/vitals_tracking/vital_reading_repository.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/vitals_tracking/vitals_tracking_controller.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 9, 30, 12);

  test('day, week, month and quarter use the expected range', () async {
    final repository = RecordingVitalRepository();
    final controller = VitalsTrackingController(repository, now: () => now);

    for (final period in VitalPeriod.values) {
      await controller.selectPeriod(period);
      if (controller.period == period && repository.calls.isEmpty) {
        await controller.load();
      }
      final call = repository.calls.last;
      expect(call.from, period.start(now));
      expect(call.to, now);
    }
  });

  test(
    'metric switch, save refresh and delete refresh the repository',
    () async {
      final repository = RecordingVitalRepository();
      final controller = VitalsTrackingController(repository, now: () => now);
      await controller.load();
      await controller.selectMetric(VitalMetricType.bloodGlucose);
      expect(repository.calls.last.metric, VitalMetricType.bloodGlucose);

      final glucose = VitalReading.bloodGlucose(
        id: 'g1',
        value: 5.5,
        context: GlucoseContext.fasting,
        measuredAt: now,
      );
      expect(await controller.save(glucose), isTrue);
      expect(repository.created, [glucose]);
      expect(await controller.update(glucose), isTrue);
      expect(repository.updated, [glucose]);
      expect(await controller.remove(glucose), isTrue);
      expect(repository.deleted, ['g1']);
      expect(repository.calls.length, greaterThanOrEqualTo(4));
    },
  );

  test('custom range loads the exact selected date and time', () async {
    final repository = RecordingVitalRepository();
    final controller = VitalsTrackingController(repository, now: () => now);
    final from = DateTime(2026, 8, 12, 7, 35);
    final to = DateTime(2026, 9, 21, 18, 10);

    expect(await controller.selectCustomRange(from, to), isTrue);
    expect(controller.hasCustomRange, isTrue);
    expect(repository.calls.last.from, from);
    expect(repository.calls.last.to, to);
    await controller.selectPeriod(VitalPeriod.month);
    expect(controller.hasCustomRange, isFalse);
    expect(repository.calls.last.from, VitalPeriod.month.start(now));
  });

  test('repository errors become retryable controller errors', () async {
    final controller = VitalsTrackingController(
      RecordingVitalRepository(error: StateError('Mất kết nối')),
      now: () => now,
    );
    await controller.load();
    expect(controller.loading, isFalse);
    expect(controller.error, contains('Mất kết nối'));
  });
}

class RangeCall {
  final VitalMetricType? metric;
  final DateTime from;
  final DateTime to;
  const RangeCall(this.metric, this.from, this.to);
}

class RecordingVitalRepository implements VitalReadingRepository {
  final Object? error;
  final calls = <RangeCall>[];
  final created = <VitalReading>[];
  final updated = <VitalReading>[];
  final deleted = <String>[];

  RecordingVitalRepository({this.error});

  @override
  Future<VitalReading> create(VitalReading reading) async {
    if (error != null) throw error!;
    created.add(reading);
    return reading;
  }

  @override
  Future<void> delete(String id) async {
    if (error != null) throw error!;
    deleted.add(id);
  }

  @override
  Future<VitalReading> update(VitalReading reading) async {
    if (error != null) throw error!;
    updated.add(reading);
    return reading;
  }

  @override
  Future<List<VitalReading>> load({
    VitalMetricType? metricType,
    required DateTime from,
    required DateTime to,
  }) async {
    if (error != null) throw error!;
    calls.add(RangeCall(metricType, from, to));
    return created
        .where((reading) => reading.metricType == metricType)
        .toList();
  }
}
