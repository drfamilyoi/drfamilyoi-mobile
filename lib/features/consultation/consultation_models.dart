// Explicit Spring API DTOs; independent of generated Supabase models.
enum ConsultationStatus {
  pending,
  active,
  rejected,
  cancelled,
  expired,
  completed,
}

class ConsultationPharmacist {
  final String id, name;
  final List<String> specialties;
  final double rating;
  final int ratingCount;
  final bool onDuty;
  const ConsultationPharmacist({
    required this.id,
    required this.name,
    required this.specialties,
    required this.rating,
    required this.ratingCount,
    required this.onDuty,
  });
  factory ConsultationPharmacist.fromJson(Map<String, dynamic> j) =>
      ConsultationPharmacist(
        id: j['id'] as String,
        name: j['name'] as String,
        specialties: List<String>.from(j['specialties'] as List),
        rating: (j['rating'] as num).toDouble(),
        ratingCount: j['ratingCount'] as int,
        onDuty: j['onDuty'] as bool,
      );
}

class ConsultationSession {
  final String id, patientId, pharmacistId, patientName, pharmacistName, topic;
  final String? requestNote, endedBy, cancelledBy;
  final ConsultationStatus status;
  final DateTime createdAt, expiresAt;
  final DateTime? acceptedAt, endedAt;
  const ConsultationSession({
    required this.id,
    required this.patientId,
    required this.pharmacistId,
    required this.patientName,
    required this.pharmacistName,
    required this.topic,
    this.requestNote,
    required this.status,
    required this.createdAt,
    required this.expiresAt,
    this.acceptedAt,
    this.endedAt,
    this.endedBy,
    this.cancelledBy,
  });
  factory ConsultationSession.fromJson(Map<String, dynamic> j) =>
      ConsultationSession(
        id: j['id'] as String,
        patientId: j['patientId'] as String,
        pharmacistId: j['pharmacistId'] as String,
        patientName: j['patientName'] as String,
        pharmacistName: j['pharmacistName'] as String,
        topic: j['topic'] as String,
        requestNote: j['requestNote'] as String?,
        status: ConsultationStatus.values.byName(
          (j['status'] as String).toLowerCase(),
        ),
        createdAt: DateTime.parse(j['createdAt'] as String),
        expiresAt: DateTime.parse(j['expiresAt'] as String),
        acceptedAt: j['acceptedAt'] == null
            ? null
            : DateTime.parse(j['acceptedAt'] as String),
        endedAt: j['endedAt'] == null
            ? null
            : DateTime.parse(j['endedAt'] as String),
        endedBy: j['endedBy'] as String?,
        cancelledBy: j['cancelledBy'] as String?,
      );
}

class ConsultationDetail {
  final ConsultationSession session;
  final DateTime serverNow;
  const ConsultationDetail(this.session, this.serverNow);
  factory ConsultationDetail.fromJson(Map<String, dynamic> j) =>
      ConsultationDetail(
        ConsultationSession.fromJson(j['session'] as Map<String, dynamic>),
        DateTime.parse(j['serverNow'] as String),
      );
}

class ConsultationPage<T> {
  final List<T> items;
  final String? nextAfterId;
  final DateTime serverNow;
  const ConsultationPage(this.items, this.nextAfterId, this.serverNow);
}

class ConsultationFailure implements Exception {
  final int status, code;
  final bool uncertain;
  const ConsultationFailure(this.status, this.code, {this.uncertain = false});
  String get message => switch ((status, code)) {
    (401, _) => 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.',
    (_, 4001) =>
      'Kiểm tra chủ đề (tối đa 200 ký tự) và ghi chú (tối đa 2000 ký tự).',
    (_, 4002) =>
      'Bạn chưa có quyền tư vấn từ gói Gold Health hoặc nhóm gia đình.',
    (_, 4003) => 'Chưa kiểm tra được quyền tư vấn. Vui lòng thử lại sau.',
    (_, 4004) =>
      'Dược sĩ vừa ngừng trực hoặc không còn khả dụng. Hãy chọn lại.',
    (_, 4005) => 'Không tìm thấy yêu cầu tư vấn của bạn.',
    (_, 4006) => 'Yêu cầu đã được xử lý. Đang cập nhật trạng thái.',
    (403, _) => 'Tài khoản không có quyền thực hiện thao tác này.',
    _ when uncertain =>
      'Chưa xác nhận được kết quả gửi. Kiểm tra yêu cầu của bạn trước khi gửi lại.',
    _ => 'Không tải được dữ liệu tư vấn. Kiểm tra kết nối và thử lại.',
  };
}
