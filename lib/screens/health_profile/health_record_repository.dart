import 'package:supabase_flutter/supabase_flutter.dart';

import 'health_record.dart';

abstract interface class HealthRecordRepository {
  Future<HealthRecord?> load();

  Future<HealthRecord> save(HealthRecord record);
}

class SupabaseHealthRecordRepository implements HealthRecordRepository {
  final SupabaseClient client;

  const SupabaseHealthRecordRepository(this.client);

  String get _userId {
    final id = client.auth.currentUser?.id;
    if (id == null) {
      throw const AuthException('Vui lòng đăng nhập để xem hồ sơ sức khỏe.');
    }
    return id;
  }

  @override
  Future<HealthRecord?> load() async {
    final row = await client
        .from('users')
        .select(
          'full_name, health_profiles('
          'id, date_of_birth, gender, blood_type, height_cm, weight_kg, medical_data)',
        )
        .eq('id', _userId)
        .single();
    final profiles = (row['health_profiles'] as List?) ?? const [];
    if (profiles.isEmpty) return null;
    final profile = Map<String, dynamic>.from(profiles.first as Map)
      ..['patient_name'] = row['full_name'];
    return HealthRecord.fromDatabaseJson(profile);
  }

  @override
  Future<HealthRecord> save(HealthRecord record) async {
    final userId = _userId;
    final payload = record.toUpsertJson(userId);
    final existing = record.id == null
        ? await client
              .from('health_profiles')
              .select('id')
              .eq('user_id', userId)
              .maybeSingle()
        : null;
    final existingId = record.id ?? existing?['id'] as String?;

    final Map<String, dynamic> row;
    if (existingId == null) {
      row = await client
          .from('health_profiles')
          .insert(payload)
          .select(
            'id, date_of_birth, gender, blood_type, height_cm, weight_kg, medical_data',
          )
          .single();
    } else {
      row = await client
          .from('health_profiles')
          .update(payload)
          .eq('id', existingId)
          .eq('user_id', userId)
          .select(
            'id, date_of_birth, gender, blood_type, height_cm, weight_kg, medical_data',
          )
          .single();
    }
    return HealthRecord.fromDatabaseJson(
      Map<String, dynamic>.from(row)..['patient_name'] = record.patientName,
    );
  }
}
