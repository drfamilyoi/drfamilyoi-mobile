// DFOI-355/359: kiểm duyệt chuyên môn khiếu nại. BE của Dat: /api/v1/clinical-reviews (JSON phẳng, snake_case).
// Dược sĩ kiểm duyệt chỉ thấy mã ca và trích đoạn đã chọn — không thấy danh tính bệnh nhân.

const findingLabels = {
  'APPROPRIATE': 'Phù hợp',
  'MINOR_ISSUE': 'Có sai sót nhỏ',
  'INAPPROPRIATE': 'Không phù hợp',
  'UNSAFE': 'Không an toàn',
  'INSUFFICIENT_EVIDENCE': 'Chưa đủ bằng chứng',
};

const reviewTabs = [('unclaimed', 'Chưa nhận'), ('mine', 'Của tôi'), ('assessed', 'Đã đánh giá')];

String priorityLabel(String p) => switch (p) { 'URGENT' => 'Khẩn', 'HIGH' => 'Ưu tiên cao', _ => 'Thường' };

DateTime? _t(Object? v) => v is String ? DateTime.parse(v).toLocal() : null;

class ReviewItem {
  final String id, reference, topic, reason, status, priority;
  final String? assessmentStatus, finding;
  final DateTime? createdAt;
  const ReviewItem({required this.id, required this.reference, required this.topic, required this.reason,
      required this.status, required this.priority, this.assessmentStatus, this.finding, this.createdAt});

  factory ReviewItem.fromJson(Map<String, dynamic> j) => ReviewItem(
        id: '${j['id']}',
        reference: '${j['reference'] ?? ''}',
        topic: '${j['topic'] ?? ''}',
        reason: '${j['reason'] ?? ''}',
        status: '${j['status'] ?? ''}',
        priority: '${j['priority'] ?? 'NORMAL'}',
        assessmentStatus: j['assessment_status'] as String?,
        finding: j['finding'] as String?,
        createdAt: _t(j['created_at']),
      );
}

class ReviewQueuePage {
  final List<ReviewItem> items;
  final int page, totalPages;
  const ReviewQueuePage(this.items, this.page, this.totalPages);
  bool get hasMore => page < totalPages;

  factory ReviewQueuePage.fromJson(Map<String, dynamic> j) => ReviewQueuePage(
        [for (final x in (j['data'] as List? ?? const [])) ReviewItem.fromJson(Map<String, dynamic>.from(x as Map))],
        (j['page'] as num?)?.toInt() ?? 1,
        (j['total_pages'] as num?)?.toInt() ?? 1,
      );
}

/// Một trích đoạn tin nhắn người khiếu nại đã chọn — chỉ là trích đoạn, không phải toàn bộ cuộc trò chuyện.
class ReviewExcerpt {
  final String text, role;
  final DateTime? at;
  const ReviewExcerpt(this.text, this.role, this.at);

  factory ReviewExcerpt.fromJson(Map<String, dynamic> j) => ReviewExcerpt(
        '${j['content'] ?? j['text'] ?? ''}',
        '${j['sender_role'] ?? j['senderRole'] ?? j['role'] ?? j['from'] ?? ''}',
        _t(j['created_at'] ?? j['createdAt']),
      );
}

class ReviewCase {
  final String id, reference, topic, reason, status, priority;
  final DateTime? createdAt;
  final List<ReviewExcerpt> excerpts;
  final Map<String, dynamic>? sessionSummary;
  final String? assessmentStatus, finding, rationale, requestInfoNotes;
  final DateTime? lockedAt;
  final bool claimedByMe, canClaim, canAssess;
  const ReviewCase({required this.id, required this.reference, required this.topic, required this.reason,
      required this.status, required this.priority, this.createdAt, this.excerpts = const [], this.sessionSummary,
      this.assessmentStatus, this.finding, this.rationale, this.requestInfoNotes, this.lockedAt,
      this.claimedByMe = false, this.canClaim = false, this.canAssess = false});

  bool get readOnly => !canAssess;

  factory ReviewCase.fromJson(Map<String, dynamic> j) {
    final a = j['assessment'] is Map ? Map<String, dynamic>.from(j['assessment'] as Map) : null;
    return ReviewCase(
      id: '${j['id']}',
      reference: '${j['reference'] ?? ''}',
      topic: '${j['topic'] ?? ''}',
      reason: '${j['reason'] ?? ''}',
      status: '${j['status'] ?? ''}',
      priority: '${j['priority'] ?? 'NORMAL'}',
      createdAt: _t(j['created_at']),
      excerpts: [
        for (final x in (j['attachments'] as List? ?? const []))
          if (x is Map) ReviewExcerpt.fromJson(Map<String, dynamic>.from(x)),
      ],
      sessionSummary: j['session_summary'] is Map ? Map<String, dynamic>.from(j['session_summary'] as Map) : null,
      assessmentStatus: a?['status'] as String?,
      finding: a?['finding'] as String?,
      rationale: a?['rationale'] as String?,
      requestInfoNotes: a?['request_info_notes'] as String?,
      lockedAt: _t(a?['locked_at']),
      claimedByMe: j['is_claimed_by_me'] == true,
      canClaim: j['can_claim'] == true,
      canAssess: j['can_assess'] == true,
    );
  }
}
