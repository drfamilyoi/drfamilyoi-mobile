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

  test('N: selectPeriod loads the literal range start per period (FE-20/01-05)', () async {
    final literal = {
      VitalPeriod.day: DateTime(2026, 9, 30),
      VitalPeriod.week: DateTime(2026, 9, 24),
      VitalPeriod.month: DateTime(2025, 10, 1),
      VitalPeriod.quarter: DateTime(2026, 7, 1),
    };
    for (final entry in literal.entries) {
      final repository = RecordingVitalRepository();
      final controller = VitalsTrackingController(repository, now: () => now);
      await controller.selectPeriod(entry.key);
      if (repository.calls.isEmpty) await controller.load();
      expect(repository.calls.last.from, entry.value, reason: '${entry.key}');
      expect(repository.calls.last.to, now, reason: '${entry.key}');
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

  test('connection load error is safe and retry succeeds', () async {
    final repository = RecordingVitalRepository(
      error: const VitalReadingRepositoryException.connection(),
    );
    final controller = VitalsTrackingController(repository, now: () => now);
    await controller.load();
    expect(controller.loading, isFalse);
    expect(controller.error, vitalConnectionErrorMessage);

    repository.error = null;
    await controller.load();
    expect(controller.error, isNull);
    expect(controller.loading, isFalse);
  });

  test('create, update and delete failures never report success', () async {
    final repository = RecordingVitalRepository();
    final controller = VitalsTrackingController(repository, now: () => now);
    final reading = VitalReading.bloodPressure(
      id: 'bp-1',
      systolic: 125,
      diastolic: 80,
      heartRate: 70,
      measuredAt: now,
    );
    await controller.load();
    repository.error = const VitalReadingRepositoryException.connection();

    expect(await controller.save(reading), isFalse);
    expect(repository.created, isEmpty);
    expect(controller.error, vitalConnectionErrorMessage);
    expect(await controller.update(reading), isFalse);
    expect(repository.updated, isEmpty);
    expect(controller.error, vitalConnectionErrorMessage);
    expect(await controller.remove(reading), isFalse);
    expect(repository.deleted, isEmpty);
    expect(controller.error, vitalConnectionErrorMessage);
  });

  test('authentication and authorization failures remain distinct', () async {
    final repository = RecordingVitalRepository(
      error: const VitalReadingRepositoryException.authentication(),
    );
    final controller = VitalsTrackingController(repository, now: () => now);

    await controller.load();
    expect(controller.error, vitalAuthenticationErrorMessage);
    repository.error = const VitalReadingRepositoryException.authorization();
    await controller.load();
    expect(controller.error, vitalAuthorizationErrorMessage);
  });

  test('unknown repository details are never exposed', () async {
    final controller = VitalsTrackingController(
      RecordingVitalRepository(
        error: StateError(
          'PostgrestException: relation missing at https://secret.example',
        ),
      ),
      now: () => now,
    );

    await controller.load();
    expect(controller.error, vitalUnknownErrorMessage);
    expect(controller.error, isNot(contains('Postgrest')));
    expect(controller.error, isNot(contains('https://')));
  });
}

class RangeCall {
  final VitalMetricType? metric;
  final DateTime from;
  final DateTime to;
  const RangeCall(this.metric, this.from, this.to);
}

class RecordingVitalRepository implements VitalReadingRepository {
  Object? error;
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
