import 'vital_reading.dart';

abstract interface class VitalReadingRepository {
  Future<List<VitalReading>> load({
    VitalMetricType? metricType,
    required DateTime from,
    required DateTime to,
  });

  Future<VitalReading> create(VitalReading reading);

  Future<VitalReading> update(VitalReading reading);

  Future<void> delete(String id);
}
