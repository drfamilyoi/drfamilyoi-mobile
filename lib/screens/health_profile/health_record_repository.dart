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
        .from('health_profiles')
        .select('id, blood_type, height_cm, weight_kg, medical_data')
        .eq('user_id', _userId)
        .maybeSingle();
    return row == null ? null : HealthRecord.fromDatabaseJson(row);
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
          .select('id, blood_type, height_cm, weight_kg, medical_data')
          .single();
    } else {
      row = await client
          .from('health_profiles')
          .update(payload)
          .eq('id', existingId)
          .eq('user_id', userId)
          .select('id, blood_type, height_cm, weight_kg, medical_data')
          .single();
    }
    return HealthRecord.fromDatabaseJson(row);
  }
}
