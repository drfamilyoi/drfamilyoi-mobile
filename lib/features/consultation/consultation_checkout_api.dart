// DFOI-308 · Trả trước từng phiên tư vấn. App chỉ gửi dược sĩ, nội dung và cổng; giá do máy chủ chụp
// lúc mở thanh toán (082) và chỉ BE nói PAID. Thanh toán xong, confirm_payment tạo yêu cầu (tức thì) hoặc
// lịch hẹn; không tạo được thì tự hoàn tiền.
import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'consultation_models.dart';
import 'consultation_repository.dart' show ConsultationIdentity;

class ConsultationCheckout {
  final String paymentId, reference, checkoutUrl;
  final int amount;
  final ConsultationFee fee;
  final DateTime? holdExpiresAt; // chỉ lịch hẹn: khung giữ 5 phút
  final String? qrCode; // PayOS: chuỗi VietQR
  const ConsultationCheckout(
      {required this.paymentId,
      required this.reference,
      required this.checkoutUrl,
      required this.amount,
      required this.fee,
      this.holdExpiresAt,
      this.qrCode});
  factory ConsultationCheckout.fromJson(Map<String, dynamic> j) => ConsultationCheckout(
        paymentId: j['paymentId'] as String,
        reference: '${j['reference']}',
        checkoutUrl: '${j['checkoutUrl'] ?? ''}',
        amount: (j['amount'] as num).toInt(),
        fee: ConsultationFee.fromJson(j['fee'] as Map<String, dynamic>),
        holdExpiresAt: j['holdExpiresAt'] is String ? DateTime.parse(j['holdExpiresAt'] as String) : null,
        qrCode: j['qrCode'] is String && (j['qrCode'] as String).isNotEmpty ? j['qrCode'] as String : null,
      );
}

/// `GET /payments/{id}`: PENDING → PAID (sessionId | bookingId | planRequestId) | REFUND_PENDING/REFUNDED (refundReason)
/// | FAILED | CANCELLED. planRequestId (130): tìm nhanh trả phí đã mở yêu cầu, chờ dược sĩ nhận.
class ConsultationPaymentStatus {
  final String status;
  final String? sessionId, bookingId, planRequestId, refundReason;
  const ConsultationPaymentStatus(this.status, {this.sessionId, this.bookingId, this.planRequestId, this.refundReason});
  factory ConsultationPaymentStatus.fromJson(Map<String, dynamic> j) => ConsultationPaymentStatus('${j['status']}',
      sessionId: j['sessionId'] as String?,
      bookingId: j['bookingId'] as String?,
      planRequestId: j['planRequestId'] as String?,
      refundReason: j['refundReason'] as String?);
}

class ConsultationQuote {
  const ConsultationQuote(this.pharmacistId, this.pharmacistName, this.fee);
  final String pharmacistId, pharmacistName;
  final ConsultationFee fee;

  factory ConsultationQuote.fromJson(Map<String, dynamic> json) => ConsultationQuote(
    json['pharmacistId'] as String, json['pharmacistName'] as String, ConsultationFee.fromJson(json),
  );
}

/// Bản sao bảng lý do của BE `PaymentNotices.reason` — sửa một bên thì sửa cả bên kia.
String refundReasonText(String? code) => switch (code) {
      'REJECTED' => 'Dược sĩ đã từ chối yêu cầu.',
      'EXPIRED' => 'Dược sĩ chưa phản hồi kịp.',
      'CANCELLED_BY_PATIENT' => 'Bạn đã huỷ yêu cầu.',
      'BOOKING_CANCELLED' => 'Lịch hẹn đã bị huỷ.',
      'NO_SHOW' => 'Dược sĩ không vào phiên.',
      'PHARMACIST_UNAVAILABLE' => 'Dược sĩ không còn nhận tư vấn.',
      'SLOT_TAKEN' => 'Khung giờ đã có người đặt.',
      'LATE_PAYMENT' => 'Thanh toán đến sau khi yêu cầu đã huỷ.',
      'COMPLAINT' => 'Khiếu nại được chấp nhận.',
      _ => 'Không tạo được yêu cầu.',
    };

class ConsultationCheckoutApi {
  final http.Client client;
  final Uri baseUrl;
  final ConsultationIdentity? Function() identity;
  ConsultationCheckoutApi({required this.client, required this.baseUrl, required this.identity});

  /// [startsAt] = chuỗi `startsAt` nguyên văn của `/slots` (lịch hẹn); null = yêu cầu tức thì.
  /// [pharmacistId] null (130) = tìm nhanh trả phí: trả xong, mọi dược sĩ đang trực thấy yêu cầu.
  Future<ConsultationCheckout> checkout(
      {String? pharmacistId, required String topic, String? note, String? startsAt, required String gateway,
      int? priceVersion, bool autoVoice = false, String? attemptId, bool quick = false,
      String? previousQuickSearchId}) async {
    final j = await _send('POST', '/api/v1/consultations/checkout', {
      'pharmacistId': ?pharmacistId,
      'topic': topic.trim(),
      'requestNote': note == null || note.trim().isEmpty ? null : note.trim(),
      'startsAt': startsAt,
      'gateway': gateway,
      'priceVersion': ?priceVersion,
      'attemptId': ?attemptId,
      if (autoVoice) 'autoVoice': true,
      // DFOI-492 (168): "Tư vấn ngay" — không ai nhận trong 60 giây thì chuyển sang dược sĩ giá ≤ số đã trả.
      if (quick) 'quick': true,
      'previousQuickSearchId': ?previousQuickSearchId,
    });
    if (j['code'] != 0) throw ConsultationFailure(500, (j['code'] as num?)?.toInt() ?? 0);
    return ConsultationCheckout.fromJson(j['data'] as Map<String, dynamic>);
  }

  Future<ConsultationQuote> quote({String? pharmacistId}) async {
    final json = await _send('GET', '/api/v1/consultations/quote', null,
      query: {'pharmacistId': ?pharmacistId});
    return ConsultationQuote.fromJson(json['data'] as Map<String, dynamic>);
  }

  Future<ConsultationQuote> paidFallbackQuote({String? previousQuickSearchId}) async {
    final json = await _send('GET', '/api/v1/consultations/quote', null,
        query: {'paidOnly': 'true', 'previousQuickSearchId': ?previousQuickSearchId});
    final quote = ConsultationQuote.fromJson(json['data'] as Map<String, dynamic>);
    if (quote.fee.feeVnd <= 0) throw const ConsultationFailure(409, 4004);
    return quote;
  }

  Future<ConsultationPaymentStatus> status(String paymentId) async =>
      ConsultationPaymentStatus.fromJson(await _send('GET', '/payments/$paymentId', null));

  /// `POST /payments/{id}/cancel`: the server asks the gateway first. Already paid → same answer as [status]
  /// (PAID + bookingId/sessionId); otherwise CANCELLED and the slot hold is released (082 `fail_payment`).
  /// A success that still lands later is refunded as LATE_PAYMENT.
  Future<ConsultationPaymentStatus> cancel(String paymentId) async =>
      ConsultationPaymentStatus.fromJson(await _send('POST', '/payments/$paymentId/cancel', null));

  Future<Map<String, dynamic>> _send(String method, String path, Map<String, dynamic>? body,
      {Map<String, String>? query}) async {
    final actor = identity();
    if (actor == null) throw const ConsultationFailure(401, 0);
    final http.Response res;
    try {
      final uri = baseUrl.resolve(path).replace(queryParameters: query);
      final headers = {'Authorization': 'Bearer ${actor.accessToken}', 'Content-Type': 'application/json'};
      // Render ngủ dậy mất ~30 s.
      res = await (method == 'POST'
              ? client.post(uri, headers: headers, body: jsonEncode(body))
              : client.get(uri, headers: headers))
          .timeout(const Duration(seconds: 45));
    } catch (_) {
      throw const ConsultationFailure(0, 0);
    }
    if (res.statusCode == 401) throw const ConsultationFailure(401, 0);
    Map<String, dynamic>? j;
    try {
      j = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {}
    if (res.statusCode < 200 || res.statusCode >= 300 || j == null) {
      final code = (j?['code'] as num?)?.toInt() ?? 0;
      throw ConsultationFailure(res.statusCode, code,
          updatedFee: code == 4204 ? ConsultationFee.maybe(j?['data']) : null);
    }
    return j;
  }
}
