import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'vital_reading.dart';
import 'vital_reading_repository.dart';

class SupabaseVitalReadingRepository implements VitalReadingRepository {
  final SupabaseClient client;
  final String Function()? userId;

  const SupabaseVitalReadingRepository(this.client, {this.userId});

  String get _userId {
    final id = userId?.call() ?? client.auth.currentUser?.id;
    if (id == null) {
      throw const VitalReadingRepositoryException.authentication();
    }
    return id;
  }

  @override
  Future<List<VitalReading>> load({
    VitalMetricType? metricType,
    required DateTime from,
    required DateTime to,
  }) async {
    return _guard(() async {
      var query = client
          .from('vital_readings')
          .select(
            'id, metric_type, systolic, diastolic, heart_rate, '
            'is_medication_taken, glucose_value, glucose_context, '
            'insulin_units, measured_at, note',
          )
          .eq('user_id', _userId)
          .gte('measured_at', from.toUtc().toIso8601String())
          .lte('measured_at', to.toUtc().toIso8601String());
      if (metricType != null) {
        query = query.eq('metric_type', metricType.databaseValue);
      }
      final rows = await query.order('measured_at', ascending: false);
      return rows
          .map((row) => VitalReading.fromJson(Map<String, dynamic>.from(row)))
          .toList(growable: false);
    });
  }

  @override
  Future<VitalReading> create(VitalReading reading) async {
    final validation = reading.validationError();
    if (validation != null) {
      throw VitalReadingRepositoryException.validation(validation);
    }
    return _guard(() async {
      final row = await client
          .from('vital_readings')
          .insert(reading.toInsertJson(_userId))
          .select(
            'id, metric_type, systolic, diastolic, heart_rate, '
            'is_medication_taken, glucose_value, glucose_context, '
            'insulin_units, measured_at, note',
          )
          .single();
      return VitalReading.fromJson(row);
    });
  }

  @override
  Future<VitalReading> update(VitalReading reading) async {
    if (reading.id == null) {
      throw const VitalReadingRepositoryException.validation(
        'Không thể cập nhật chỉ số chưa được lưu.',
      );
    }
    final validation = reading.validationError();
    if (validation != null) {
      throw VitalReadingRepositoryException.validation(validation);
    }
    final payload = reading.toInsertJson(_userId)..remove('user_id');
    return _guard(() async {
      final row = await client
          .from('vital_readings')
          .update(payload)
          .eq('id', reading.id!)
          .eq('user_id', _userId)
          .select(
            'id, metric_type, systolic, diastolic, heart_rate, '
            'is_medication_taken, glucose_value, glucose_context, '
            'insulin_units, measured_at, note',
          )
          .single();
      return VitalReading.fromJson(row);
    });
  }

  @override
  Future<void> delete(String id) async {
    await _guard(
      () => client
          .from('vital_readings')
          .delete()
          .eq('id', id)
          .eq('user_id', _userId),
    );
  }

  Future<T> _guard<T>(Future<T> Function() request) async {
    try {
      return await request();
    } on VitalReadingRepositoryException {
      rethrow;
    } on AuthException {
      throw const VitalReadingRepositoryException.authentication();
    } on http.ClientException {
      throw const VitalReadingRepositoryException.connection();
    } on TimeoutException {
      throw const VitalReadingRepositoryException.connection();
    } on PostgrestException catch (exception) {
      final code = exception.code?.toUpperCase();
      if (code == '401' || code == 'PGRST301' || code == 'PGRST302') {
        throw const VitalReadingRepositoryException.authentication();
      }
      if (code == '403' || code == '42501') {
        throw const VitalReadingRepositoryException.authorization();
      }
      if (code == '502' || code == '503' || code == '504') {
        throw const VitalReadingRepositoryException.connection();
      }
      throw const VitalReadingRepositoryException.unknown();
    } catch (_) {
      throw const VitalReadingRepositoryException.unknown();
    }
  }
}
