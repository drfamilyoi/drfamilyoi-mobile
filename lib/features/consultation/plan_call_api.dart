// DFOI-376 · Ghép nhanh bằng lượt (migration 103, BE /api/v1/consultations/plan-calls). Chỉ TẠO PHIÊN:
// bệnh nhân gửi yêu cầu, mọi dược sĩ đang trong ca thấy cùng lúc, ai bấm Nhận trước thành dược sĩ của phiên.
// Mọi luật ở máy chủ (thứ tự nguồn lượt, chờ 3 phút, cũ nhất trước, nhận đầu tiên thắng). Từ chối, hết hạn,
// huỷ không bao giờ trừ lượt; lượt chỉ trừ khi có người nhận.
import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'consultation_models.dart' show RequestDeclarations;
import 'consultation_repository.dart' show ConsultationIdentity;

final _planCallPushes = StreamController<({String id, bool accepted})>.broadcast();
Stream<({String id, bool accepted})> get planCallPushEvents => _planCallPushes.stream;
void notifyPlanCallPush(String id, {required bool accepted}) {
  if (id.isNotEmpty) _planCallPushes.add((id: id, accepted: accepted));
}

enum PlanCallStatus { open, accepted, cancelled, expired }

PlanCallStatus _status(Object? v) => switch (v) {
  'ACCEPTED' => PlanCallStatus.accepted,
  'CANCELLED' => PlanCallStatus.cancelled,
  'EXPIRED' => PlanCallStatus.expired,
  _ => PlanCallStatus.open,
};

class PlanCallRequest {
  final String id;
  final PlanCallStatus status;
  final String? sessionId;

  /// Giây còn lại theo đồng hồ máy chủ lúc trả lời (không dùng đồng hồ máy).
  final int remainingSeconds;

  /// (112) Số giây đã chờ theo máy chủ — màn chờ đếm lên từ đây. Máy chủ cũ (chưa 112) không gửi: 0.
  final int waitedSeconds;
  final bool existing;

  /// Lý do đóng: REJECTED (dược sĩ được chọn từ chối), NO_QUOTA, PATIENT, TIMEOUT, ACCEPTED.
  final String? closeReason;

  /// (130) Yêu cầu đã trả phí (tìm nhanh của người hết lượt): huỷ / hết hạn thì hoàn tiền, không nói về lượt.
  final bool paid;
  final bool free, autoVoice;

  /// Số lần chuyển yêu cầu sang dược sĩ khác trong "Tư vấn ngay".
  final bool quick;
  final bool? canTryPaidFallback;
  final int handoffs;
  const PlanCallRequest({
    required this.id,
    required this.status,
    this.sessionId,
    this.remainingSeconds = 0,
    this.waitedSeconds = 0,
    this.existing = false,
    this.closeReason,
    this.paid = false,
    this.free = false,
    this.autoVoice = false,
    this.quick = false,
    this.canTryPaidFallback,
    this.handoffs = 0,
  });
  factory PlanCallRequest.fromJson(Map<String, dynamic> j) => PlanCallRequest(
    id: '${j['id']}',
    status: _status(j['status']),
    sessionId: j['sessionId'] as String?,
    remainingSeconds: (j['remainingSeconds'] as num?)?.toInt() ?? 0,
    waitedSeconds: (j['waitedSeconds'] as num?)?.toInt() ?? 0,
    existing: j['existing'] == true,
    closeReason: j['closeReason'] as String?,
    paid: j['paid'] == true,
    free: j['free'] == true,
    autoVoice: j['autoVoice'] == true,
    quick: j['quick'] == true,
    canTryPaidFallback: j['canTryPaidFallback'] as bool?,
    handoffs: (j['handoffs'] as num?)?.toInt() ?? 0,
  );
}

/// (110) Bảng yêu cầu trước "Gọi dược sĩ ngay" / "Tư vấn miễn phí": chủ đề (1–200), ghi chú (≤ 2000), tệp đã tải lên (≤ 5).
class PlanRequestNote {
  final String topic;
  final String? note;
  final List<String> attachmentIds;
  const PlanRequestNote({required this.topic, this.note, this.attachmentIds = const []});
  Map<String, dynamic> toJson() => {
    'topic': topic.trim(),
    if (note != null && note!.trim().isNotEmpty) 'note': note!.trim(),
    if (attachmentIds.isNotEmpty) 'attachmentIds': attachmentIds,
  };
}

class PlanCallPendingItem {
  final String? patientAvatarUrl;
  final String id, patientName;
  final int waitingSeconds, remainingSeconds, attachmentCount;

  /// (110) Chủ đề và ghi chú bệnh nhân điền; tệp chỉ mở được sau khi nhận.
  final String? topic, requestNote;
  final bool free, paid;
  final RequestDeclarations declarations;
  const PlanCallPendingItem({
    this.patientAvatarUrl,
    required this.id,
    required this.patientName,
    this.waitingSeconds = 0,
    this.remainingSeconds = 0,
    this.attachmentCount = 0,
    this.topic,
    this.requestNote,
    this.free = false,
    this.paid = false,
    this.declarations = const RequestDeclarations(),
  });
  factory PlanCallPendingItem.fromJson(Map<String, dynamic> j) =>
      PlanCallPendingItem(
        patientAvatarUrl: j['patientAvatarUrl'] as String?,        id: '${j['id']}',
        patientName: '${j['patientName'] ?? 'Người dùng'}',
        waitingSeconds: (j['waitingSeconds'] as num?)?.toInt() ?? 0,
        remainingSeconds: (j['remainingSeconds'] as num?)?.toInt() ?? 0,
        attachmentCount: (j['attachmentCount'] as num?)?.toInt() ?? 0,
        topic: j['topic'] as String?,
        requestNote: j['requestNote'] as String?,
        free: j['free'] == true,
        paid: j['paid'] == true,
        declarations: RequestDeclarations.fromJson(j),
      );
}

/// Kết quả bấm Nhận: thắng ([sessionId]) hoặc bệnh nhân vừa hết lượt ([noQuota]).
class PlanCallAcceptance {
  final String? sessionId;
  final bool noQuota;
  const PlanCallAcceptance({this.sessionId, this.noQuota = false});
}

class PlanCallFailure implements Exception {
  final int status;
  final String error;
  const PlanCallFailure(this.status, [this.error = '']);
  String get message => switch ((status, error)) {
    (0, _) => 'Không kết nối được máy chủ. Kiểm tra mạng và thử lại.',
    (401, _) => 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.',
    (409, 'no plan calls left') =>
      'Bạn đã hết lượt gọi. Hãy chọn dược sĩ trong danh sách để tư vấn trả phí.',
    (409, 'no free pharmacist') =>
      'Hiện chưa có dược sĩ nhận tư vấn miễn phí.',
    (409, 'already taken') => 'Yêu cầu đã có dược sĩ khác nhận.',
    (409, 'request no longer available') =>
      'Yêu cầu không còn khả dụng (đã huỷ hoặc hết thời gian chờ).',
    (409, 'on duty required to accept') =>
      'Bạn cần đang trong ca trực để nhận yêu cầu.',
    (409, 'pharmacist not on duty') =>
      'Dược sĩ vừa rời ca. Hãy chọn dược sĩ khác hoặc bấm "Gọi dược sĩ ngay".',
    // (112/113) Bệnh nhân chỉ một phiên tư vấn một lúc; dược sĩ được nhiều phiên.
    (409, 'you already have an active session') =>
      'Bạn đang có một phiên tư vấn khác. Hãy kết thúc phiên đó trước.',
    (409, 'patient already in another session') =>
      'Người dùng đang trong một phiên tư vấn khác. Yêu cầu vẫn chờ, thử lại sau.',
    (429, _) => 'Bạn vừa huỷ yêu cầu. Vui lòng đợi 30 giây rồi thử lại.',
    (403, _) => 'Bạn không có quyền thực hiện thao tác này.',
    (404, _) => 'Không tìm thấy yêu cầu.',
    _ => 'Có lỗi xảy ra. Vui lòng thử lại.',
  };
  @override
  String toString() => 'PlanCallFailure($status, $error)';
}

abstract class PlanCallApi {
  /// [pharmacistId] null: mọi dược sĩ trong ca (376); có: chỉ dược sĩ đó (106).
  /// [free] (132, DFOI-445): tư vấn miễn phí — chỉ dược sĩ 0₫ / "Nhận khách hàng mới", không có [pharmacistId].
  Future<PlanCallRequest> create({String? pharmacistId, PlanRequestNote? note, bool free = false});
  Future<PlanCallRequest> detail(String id);
  Future<PlanCallRequest> cancel(String id);
  Future<List<PlanCallPendingItem>> pending();
  Future<PlanCallAcceptance> accept(String id);
  Future<void> reject(String id);
}

class HttpPlanCallApi implements PlanCallApi {
  final http.Client client;
  final Uri baseUrl;
  final ConsultationIdentity? Function() identity;
  HttpPlanCallApi({
    required this.client,
    required this.baseUrl,
    required this.identity,
  });

  static const _base = '/api/v1/consultations/plan-calls';

  @override
  Future<PlanCallRequest> create({String? pharmacistId, PlanRequestNote? note, bool free = false}) async {
    final body = <String, dynamic>{
      'pharmacistId': ?pharmacistId,
      if (free) 'free': true,
      ...?note?.toJson(),
    };
    return PlanCallRequest.fromJson(await _send('POST', _base, body.isEmpty ? null : body));
  }

  Future<PlanCallRequest> createQuoted({
    required String pharmacistId,
    required int priceVersion,
    required bool autoVoice,
    required PlanRequestNote note,
    bool quick = false,
    String? previousQuickSearchId,
  }) async => PlanCallRequest.fromJson(await _send('POST', _base, {
    'pharmacistId': pharmacistId,
    'priceVersion': priceVersion,
    'autoVoice': autoVoice,
    if (quick) 'quick': true,
    'previousQuickSearchId': ?previousQuickSearchId,
    ...note.toJson(),
  }));
  @override
  Future<PlanCallRequest> detail(String id) async =>
      PlanCallRequest.fromJson(await _send('GET', '$_base/$id'));
  @override
  Future<PlanCallRequest> cancel(String id) async =>
      PlanCallRequest.fromJson(await _send('POST', '$_base/$id/cancel'));
  @override
  Future<List<PlanCallPendingItem>> pending() async {
    final j = await _send('GET', '$_base/pending');
    return [
      for (final i in (j['items'] as List? ?? const []))
        PlanCallPendingItem.fromJson(Map<String, dynamic>.from(i as Map)),
    ];
  }

  @override
  Future<PlanCallAcceptance> accept(String id) async {
    final j = await _send('POST', '$_base/$id/accept');
    return j['accepted'] == true
        ? PlanCallAcceptance(sessionId: j['sessionId'] as String?)
        : const PlanCallAcceptance(noQuota: true);
  }

  @override
  Future<void> reject(String id) async {
    await _send('POST', '$_base/$id/reject');
  }

  Future<Map<String, dynamic>> _send(
    String method,
    String path, [
    Map<String, Object?>? body,
  ]) async {
    final actor = identity();
    if (actor == null) throw const PlanCallFailure(401);
    final http.Response res;
    try {
      final uri = baseUrl.resolve(path);
      final headers = {
        'Authorization': 'Bearer ${actor.accessToken}',
        'Content-Type': 'application/json',
      };
      // Render ngủ dậy mất ~30 s.
      res =
          await (method == 'POST'
                  ? client.post(
                      uri,
                      headers: headers,
                      body: jsonEncode(body ?? const <String, Object?>{}),
                    )
                  : client.get(uri, headers: headers))
              .timeout(const Duration(seconds: 45));
    } catch (_) {
      throw const PlanCallFailure(0);
    }
    Map<String, dynamic>? j;
    try {
      j = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {}
    if (res.statusCode < 200 || res.statusCode >= 300 || j == null) {
      throw PlanCallFailure(res.statusCode, '${j?['error'] ?? ''}');
    }
    return j;
  }
}
