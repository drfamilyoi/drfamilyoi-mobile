// Explicit Spring API DTOs; independent of generated Supabase models.
import 'consultation_attachments.dart' show ConsultationAttachment;

enum ConsultationStatus {
  pending,
  active,
  rejected,
  cancelled,
  expired,
  completed,
}

/// DFOI-339: giá một phiên với dược sĩ này, do dược sĩ đề xuất và Admin duyệt (086).

/// DFOI-394: phiên ghép nhanh (103 `plan_call_accept`) không có chủ đề — bệnh nhân không điền form — nên máy chủ
/// trả `"topic": null`. Đọc `as String` là TypeError và cả màn / cả danh sách báo lỗi tải.
const planTopicFallback = 'Tư vấn theo gói';
String consultationTopic(Object? value) {
  final topic = value is String ? value.trim() : '';
  return topic.isEmpty ? planTopicFallback : topic;
}

class ConsultationFee {
  final int feeVnd;
  final int? priceVersion;
  const ConsultationFee({required this.feeVnd, this.priceVersion});
  factory ConsultationFee.fromJson(Map<String, dynamic> j) => ConsultationFee(
    feeVnd: (j['feeVnd'] as num).toInt(), priceVersion: (j['priceVersion'] as num?)?.toInt());
  static ConsultationFee? maybe(Object? j) => j is Map<String, dynamic> ? ConsultationFee.fromJson(j) : null;
}

class ConsultationPharmacist {
  final String id, name;
  final String? avatarUrl;
  final String? pharmacyName, pharmacyAddress;
  final List<String> specialties;
  final double rating;
  final int ratingCount;
  final int? yearsExperience;
  final bool onDuty;
  final ConsultationFee? fee;
  const ConsultationPharmacist({
    required this.id,
    required this.name,
    this.avatarUrl,
    this.pharmacyName,
    this.pharmacyAddress,
    required this.specialties,
    required this.rating,
    required this.ratingCount,
    required this.onDuty,
    this.yearsExperience,
    this.fee,
  });
  /// DFOI-491: thẻ vừa vào/ra ca theo broadcast Realtime, trước khi đọc lại danh bạ.
  ConsultationPharmacist withDuty(bool onDuty) => ConsultationPharmacist(
        id: id,
        name: name,
        avatarUrl: avatarUrl,
        pharmacyName: pharmacyName,
        pharmacyAddress: pharmacyAddress,
        specialties: specialties,
        rating: rating,
        ratingCount: ratingCount,
        onDuty: onDuty,
        yearsExperience: yearsExperience,
        fee: fee,
      );
  factory ConsultationPharmacist.fromJson(Map<String, dynamic> j) =>
      ConsultationPharmacist(
        id: j['id'] as String,
        name: j['name'] as String,
        avatarUrl: j['avatarUrl'] as String?,
        pharmacyName: j['pharmacyName'] as String?,
        pharmacyAddress: j['pharmacyAddress'] as String?,
        specialties: List<String>.from(j['specialties'] as List),
        rating: (j['rating'] as num).toDouble(),
        ratingCount: j['ratingCount'] as int,
        onDuty: j['onDuty'] as bool,
        yearsExperience: j['yearsExperience'] as int?,
        fee: ConsultationFee.maybe(j['fee']),
      );
}

class ConsultationSession {
  final String id, patientId, pharmacistId, patientName, pharmacistName, topic;
  final String? pharmacistAvatarUrl, patientAvatarUrl;
  final String? requestNote, endedBy, cancelledBy, prescriptionPurchaseId;
  final ConsultationStatus status;
  final DateTime createdAt, expiresAt;
  final DateTime? acceptedAt, endedAt;
  final bool videoAllowed, autoVoice;
  const ConsultationSession({
    required this.id,
    required this.patientId,
    required this.pharmacistId,
    required this.patientName,
    required this.pharmacistName,
    this.pharmacistAvatarUrl,
    this.patientAvatarUrl,
    required this.topic,
    this.requestNote,
    this.prescriptionPurchaseId,
    required this.status,
    required this.createdAt,
    required this.expiresAt,
    this.acceptedAt,
    this.endedAt,
    this.endedBy,
    this.cancelledBy,
    this.videoAllowed = true,
    this.autoVoice = false,
  });
  factory ConsultationSession.fromJson(Map<String, dynamic> j) =>
      ConsultationSession(
        id: j['id'] as String,
        patientId: j['patientId'] as String,
        pharmacistId: j['pharmacistId'] as String,
        patientName: j['patientName'] as String? ?? 'Bệnh nhân',
        pharmacistName: j['pharmacistName'] as String? ?? 'Dược sĩ',
        pharmacistAvatarUrl: j['pharmacistAvatarUrl'] as String?,
        patientAvatarUrl: j['patientAvatarUrl'] as String?,
        topic: consultationTopic(j['topic']),
        requestNote: j['requestNote'] as String?,
        prescriptionPurchaseId: j['prescriptionPurchaseId'] as String?,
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
        videoAllowed: j['videoAllowed'] != false,
        autoVoice: j['autoVoice'] == true,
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
  final String? nextCursor, snapshotCursor;
  const ConsultationPage(this.items, this.nextAfterId, this.serverNow, {this.nextCursor, this.snapshotCursor});
}

class ConsultationFailure implements Exception {
  final int status, code;
  final bool uncertain;
  final ConsultationFee? updatedFee;
  const ConsultationFailure(this.status, this.code, {this.uncertain = false, this.updatedFee});
  String get message => switch ((status, code)) {
    (401, _) => 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.',
    (_, 4001) =>
      'Kiểm tra chủ đề (tối đa 200 ký tự) và ghi chú (tối đa 2000 ký tự).',
    (_, 4002) =>
      'Bản ứng dụng này đã cũ. Hãy cập nhật để thanh toán và tư vấn.',
    (_, 4003) => 'Chưa kiểm tra được quyền tư vấn. Vui lòng thử lại sau.',
    (_, 4004) =>
      'Dược sĩ vừa ngừng trực hoặc không còn khả dụng. Hãy chọn lại.',
    (_, 4204) => 'Giá tư vấn đã thay đổi. Vui lòng kiểm tra lại.',
    (_, 4205) => 'Phiên tư vấn này miễn phí. Hãy quay lại để gửi yêu cầu.',
    (_, 4206) => 'Bạn còn lượt gói. Hãy quay lại để dùng lượt thay cho thanh toán.',
    (_, 4005) => 'Không tìm thấy yêu cầu tư vấn của bạn.',
    (_, 4006) => 'Yêu cầu đã được xử lý. Đang cập nhật trạng thái.',
    (_, 4009) =>
      'Chỉ dược sĩ đã được duyệt và không bị tạm ngưng mới có quyền xử lý yêu cầu.',
    (_, 4010) => 'Yêu cầu không còn khả dụng. Đang cập nhật danh sách.',
    (_, 4011) =>
      'Bạn cần đang trong ca trực để chấp nhận yêu cầu. Vẫn có thể xem hoặc từ chối.',
    (_, 4012) => 'Không có quyền đọc cuộc tư vấn này.',
    (_, 4013) => 'Cuộc tư vấn không còn nhận tin nhắn mới.',
    (_, 4014) => 'Mã tin nhắn đã được sử dụng. Không thể gửi lại tin này.',
    (_, 4015) => 'Tệp đính kèm không hợp lệ hoặc đã được gửi ở tin khác.',
    (_, 4016) => 'Bạn đang có một yêu cầu hoặc phiên tư vấn khác. Hãy hoàn tất nó trước.',
    (_, 4401) => 'Danh sách đã hết hạn. Kéo xuống để làm mới danh sách.',
    (_, 4402) => 'Danh sách không còn hợp lệ. Kéo xuống để làm mới.',
    (_, 4403) => 'Chưa tạo được danh sách. Vui lòng thử lại sau.',
    (_, 4301) => 'Chưa tải được tệp lên. Kiểm tra kết nối và thử lại.',
    (_, 4302) => 'Chưa đính kèm được tệp vào yêu cầu. Vui lòng thử lại.',
    (_, 4201) => 'Cổng thanh toán này tạm chưa dùng được. Hãy chọn cổng khác.',
    (_, 4202) => 'Không mở được cổng thanh toán. Thử lại sau ít phút.',
    (403, _) => 'Tài khoản không có quyền thực hiện thao tác này.',
    _ when uncertain =>
      'Chưa xác nhận được kết quả gửi. Kiểm tra yêu cầu của bạn trước khi gửi lại.',
    _ => 'Không tải được dữ liệu tư vấn. Kiểm tra kết nối và thử lại.',
  };
}

/// Preserve the server timestamp verbatim when sending the paired keyset cursor.
class ConsultationPendingCursor {
  final String createdAt, id;
  const ConsultationPendingCursor(this.createdAt, this.id);
  factory ConsultationPendingCursor.fromJson(Map<String, dynamic> j) =>
      ConsultationPendingCursor(j['createdAt'] as String, j['id'] as String);
}

/// Thông tin bệnh nhân tự khai khi gửi yêu cầu, để dược sĩ đọc trước khi nhận. Máy chủ
/// chưa gửi các khoá này thì đều null và bản tóm tắt ghi "Chưa khai báo"; hồ sơ đầy đủ
/// (p20/p21) chỉ mở sau khi nhận.
class RequestDeclarations {
  /// Người gửi khi hỏi hộ (khác người cần tư vấn); null = chính người cần tư vấn.
  final String? requesterName;
  final String? allergies, medications, conditions;
  const RequestDeclarations({this.requesterName, this.allergies, this.medications, this.conditions});

  static String? _text(Object? v) {
    final t = switch (v) {
      final List<dynamic> l => l.map((e) => '$e'.trim()).where((e) => e.isNotEmpty).join(', '),
      null => '',
      _ => '$v',
    }.trim();
    return t.isEmpty ? null : t;
  }

  factory RequestDeclarations.fromJson(Map<String, dynamic> j) => RequestDeclarations(
        requesterName: _text(j['requesterName']),
        allergies: _text(j['allergies']),
        medications: _text(j['currentMedications'] ?? j['medications']),
        conditions: _text(j['conditions'] ?? j['medicalConditions']),
      );
}

class ConsultationPendingRequest {
  final String? patientAvatarUrl;
  final String id, patientId, patientName, topic;
  final String? requestNote;
  final DateTime createdAt, expiresAt;
  final int waitingSeconds;
  final RequestDeclarations declarations;
  const ConsultationPendingRequest({
    this.patientAvatarUrl,
    required this.id,
    required this.patientId,
    required this.patientName,
    required this.topic,
    this.requestNote,
    required this.createdAt,
    required this.expiresAt,
    required this.waitingSeconds,
    this.declarations = const RequestDeclarations(),
  });
  factory ConsultationPendingRequest.fromJson(Map<String, dynamic> j) =>
      ConsultationPendingRequest(
        patientAvatarUrl: j['patientAvatarUrl'] as String?,        id: j['id'] as String,
        patientId: j['patientId'] as String,
        patientName: j['patientName'] as String,
        topic: consultationTopic(j['topic']),
        requestNote: j['requestNote'] as String?,
        createdAt: DateTime.parse(j['createdAt'] as String),
        expiresAt: DateTime.parse(j['expiresAt'] as String),
        waitingSeconds: j['waitingSeconds'] as int,
        declarations: RequestDeclarations.fromJson(j),
      );
}

class ConsultationPendingPage {
  final List<ConsultationPendingRequest> items;
  final ConsultationPendingCursor? nextCursor;
  final DateTime serverNow;
  const ConsultationPendingPage(this.items, this.nextCursor, this.serverNow);
  factory ConsultationPendingPage.fromJson(Map<String, dynamic> j) =>
      ConsultationPendingPage(
        (j['items'] as List)
            .map(
              (e) => ConsultationPendingRequest.fromJson(
                e as Map<String, dynamic>,
              ),
            )
            .toList(),
        j['nextCursor'] == null
            ? null
            : ConsultationPendingCursor.fromJson(
                j['nextCursor'] as Map<String, dynamic>,
              ),
        DateTime.parse(j['serverNow'] as String),
      );
}

/// Decimal strings deliberately retain the published bigint cursor precision.
String consultationSequence(dynamic value) {
  if (value is! String ||
      !RegExp(r'^(0|[1-9][0-9]*)$').hasMatch(value) ||
      BigInt.parse(value) > BigInt.parse('9223372036854775807')) {
    throw const ConsultationFailure(502, 4008);
  }
  return value;
}

class ConsultationMessage {
  final String id, sessionId, senderId, messageType, content, sequence;
  final DateTime createdAt;
  final List<ConsultationAttachment> attachments; // DFOI-335: chỉ tin ATTACHMENT
  const ConsultationMessage({
    this.attachments = const [],
    required this.id,
    required this.sessionId,
    required this.senderId,
    required this.messageType,
    required this.content,
    required this.sequence,
    required this.createdAt,
  });
  factory ConsultationMessage.fromJson(Map<String, dynamic> j) =>
      ConsultationMessage(
        id: j['id'] as String,
        sessionId: j['sessionId'] as String,
        senderId: j['senderId'] as String,
        messageType: j['messageType'] as String,
        content: j['content'] as String,
        sequence: consultationSequence(j['sequence']),
        createdAt: DateTime.parse(j['createdAt'] as String),
        attachments: ConsultationAttachment.list(j['attachments']),
      );
}

class ConsultationMessagePage {
  final List<ConsultationMessage> items;
  final String nextAfter, highWater;
  final bool hasMore;
  final ConsultationDetail detail;
  const ConsultationMessagePage(
    this.items,
    this.nextAfter,
    this.hasMore,
    this.highWater,
    this.detail,
  );
  factory ConsultationMessagePage.fromJson(Map<String, dynamic> j) =>
      ConsultationMessagePage(
        (j['items'] as List)
            .map((e) => ConsultationMessage.fromJson(e as Map<String, dynamic>))
            .toList(),
        consultationSequence(j['nextAfter']),
        j['hasMore'] as bool,
        consultationSequence(j['highWater']),
        ConsultationDetail.fromJson(j),
      );
}

class ConsultationSendResult {
  final ConsultationMessage message;
  final bool duplicate;
  final ConsultationDetail detail;
  const ConsultationSendResult(this.message, this.duplicate, this.detail);
  factory ConsultationSendResult.fromJson(Map<String, dynamic> j) =>
      ConsultationSendResult(
        ConsultationMessage.fromJson(j['message'] as Map<String, dynamic>),
        j['duplicate'] as bool,
        ConsultationDetail.fromJson(j),
      );
}
