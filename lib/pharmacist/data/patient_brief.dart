// 178 · Tuổi, giới tính của người cần tư vấn trên thẻ yêu cầu chờ. Lỗi / chưa chạy 178 / test: không hiện gì.
import 'backend.dart';

class PatientBrief {
  final int? age;
  final String? gender; // MALE | FEMALE | OTHER
  const PatientBrief({this.age, this.gender});

  /// "32 tuổi, Nam" — null khi không biết gì.
  String? get label {
    final g = switch (gender) { 'MALE' => 'Nam', 'FEMALE' => 'Nữ', 'OTHER' => 'Khác', _ => null };
    final parts = [if (age != null) '$age tuổi', ?g];
    return parts.isEmpty ? null : parts.join(', ');
  }
}

class PatientBriefs {
  // ponytail: một lời gọi mỗi yêu cầu, nhớ suốt lần chạy app; gộp thành một lời gọi theo lô nếu hàng chờ dài.
  static final _cache = <String, Future<PatientBrief?>>{};

  static Future<PatientBrief?> of(String requestId) => _cache.putIfAbsent(requestId, () => _read(requestId));

  static Future<PatientBrief?> _read(String id) async {
    if (!Backend.ready) return null;
    try {
      final rows = await Backend.db.rpc('waiting_patient_briefs', params: {'p_ids': [id]}) as List;
      if (rows.isEmpty) return null;
      final r = rows.first as Map<String, dynamic>;
      return PatientBrief(age: (r['age'] as num?)?.toInt(), gender: r['gender'] as String?);
    } catch (_) {
      _cache.remove(id); // thử lại ở lần dựng sau
      return null;
    }
  }
}
