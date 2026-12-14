// DFOI-310 · Lịch sử tư vấn và biên nhận của cả hai vai, qua ba RPC của 084 (danh tính từ auth.uid(), D15).
// Đọc qua BE `POST /api/v1/history/{rpc}` trước (Redis 30 s, BE docs/redis.md), lỗi hoặc quá 6 s thì gọi thẳng
// Supabase như cũ — BE ngủ không bao giờ chặn màn lịch sử. Mọi số tiền là số đã chụp lúc trả / lúc chốt.
import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../pharmacist/data/backend.dart';

enum MoneyStatus { held, settled, refunding, refunded, refundedComplaint, reversed }

MoneyStatus moneyStatusOf(Object? s) => switch (s) {
      'SETTLED' => MoneyStatus.settled,
      'REFUNDING' => MoneyStatus.refunding,
      'REFUNDED' => MoneyStatus.refunded,
      'REFUNDED_COMPLAINT' => MoneyStatus.refundedComplaint,
      'REVERSED' => MoneyStatus.reversed,
      _ => MoneyStatus.held,
    };

/// Nhãn trạng thái tiền (BR-new-19).
String moneyStatusLabel(MoneyStatus s) => switch (s) {
      MoneyStatus.held => 'Đã thanh toán – chờ tư vấn',
      MoneyStatus.settled => 'Đã thanh toán',
      MoneyStatus.refunding => 'Đang hoàn tiền',
      MoneyStatus.refunded => 'Đã hoàn tiền',
      MoneyStatus.refundedComplaint => 'Hoàn tiền theo khiếu nại',
      MoneyStatus.reversed => 'Hoàn cho bệnh nhân theo khiếu nại',
    };

String gatewayLabel(String g) => switch (g) { 'VNPAY' => 'VNPay', 'MOMO' => 'MoMo', 'PAYOS' => 'PayOS', _ => g };
String channelLabel(String c) => switch (c) { 'VOICE' => 'Gọi thoại', 'VIDEO' => 'Gọi video', _ => 'Nhắn tin' };

/// Tháng theo giờ Việt Nam (luôn UTC+7).
DateTime vnMonthOf(DateTime at) {
  final vn = at.toUtc().add(const Duration(hours: 7));
  return DateTime(vn.year, vn.month);
}

String _two(int n) => n.toString().padLeft(2, '0');
DateTime? _dt(Object? v) => v == null ? null : DateTime.parse('$v');
int _int(Object? v) => (v as num? ?? 0).toInt();

class HistoryItem {
  final String paymentId, counterpartName, gateway;
  final String? counterpartId, avatarUrl, sessionId, bookingId, sessionStatus, bookingStatus;
  final String? refundReason, complaintReference, invoiceId, invoiceReference, payoutId, payoutStatus;
  final DateTime paidAt;
  final DateTime? startedAt, endedAt, refundedAt, payoutPaidAt;
  final int feeVnd, amountPaidVnd;
  final int? durationSeconds;
  final List<String> channels;
  final MoneyStatus money;

  /// DFOI-376 (103): phiên dùng lượt — không có thanh toán, không giá; [units] lượt đã trừ (2 khi gia hạn).
  final bool planCall;
  final int units;

  const HistoryItem({
    required this.paymentId,
    required this.counterpartName,
    required this.gateway,
    required this.paidAt,
    required this.feeVnd,
    required this.amountPaidVnd,
    required this.channels,
    required this.money,
    this.counterpartId,
    this.avatarUrl,
    this.sessionId,
    this.bookingId,
    this.sessionStatus,
    this.bookingStatus,
    this.refundReason,
    this.complaintReference,
    this.invoiceId,
    this.invoiceReference,
    this.payoutId,
    this.payoutStatus,
    this.startedAt,
    this.endedAt,
    this.refundedAt,
    this.payoutPaidAt,
    this.durationSeconds,
    this.planCall = false,
    this.units = 0,
  });

  factory HistoryItem.fromJson(Map<String, dynamic> j) {
    final c = Map<String, dynamic>.from(j['counterpart'] as Map? ?? const {});
    return HistoryItem(
      paymentId: '${j['paymentId'] ?? ''}',
      counterpartId: c['id'] as String?,
      counterpartName: '${c['name'] ?? ''}',
      avatarUrl: c['avatarUrl'] as String?,
      gateway: '${j['gateway'] ?? ''}',
      paidAt: DateTime.parse('${j['paidAt']}'),
      feeVnd: _int(j['feeVnd']),
      amountPaidVnd: _int(j['amountPaidVnd']),
      channels: [for (final c in j['channels'] as List? ?? const []) '$c'],
      startedAt: _dt(j['startedAt']),
      endedAt: _dt(j['endedAt']),
      durationSeconds: (j['durationSeconds'] as num?)?.toInt(),
      sessionId: j['sessionId'] as String?,
      bookingId: j['bookingId'] as String?,
      sessionStatus: j['sessionStatus'] as String?,
      bookingStatus: j['bookingStatus'] as String?,
      money: moneyStatusOf(j['moneyStatus']),
      refundReason: j['refundReason'] as String?,
      refundedAt: _dt(j['refundedAt']),
      complaintReference: j['complaintReference'] as String?,
      invoiceId: j['invoiceId'] as String?,
      invoiceReference: j['invoiceReference'] as String?,
      payoutId: j['payoutId'] as String?,
      payoutStatus: j['payoutStatus'] as String?,
      payoutPaidAt: _dt(j['payoutPaidAt']),
      planCall: j['planCall'] == true,
      units: _int(j['units']),
    );
  }

  /// Đã hoặc đang hoàn cho bệnh nhân.
  bool get refunded =>
      money == MoneyStatus.refunding || money == MoneyStatus.refunded || money == MoneyStatus.refundedComplaint;

  /// Giá bị gạch: tiền đã về lại bệnh nhân.
  bool get struck => money == MoneyStatus.refunded || money == MoneyStatus.refundedComplaint;

  /// "Trừ 1 lượt" thay cho giá (DFOI-376 AC9).
  String get planLabel => 'Trừ $units lượt';

  String get patientChip => planCall
      ? (sessionStatus == 'ACTIVE' ? 'Đang diễn ra' : 'Hoàn thành')
      : switch (money) {
        MoneyStatus.settled => 'Hoàn thành',
        MoneyStatus.held => sessionStatus == 'ACTIVE' ? 'Đang diễn ra' : 'Chờ dược sĩ',
        _ => moneyStatusLabel(money),
      };

  String get pharmacistChip {
    switch (money) {
      case MoneyStatus.settled:
        final at = payoutPaidAt?.toUtc().add(const Duration(hours: 7));
        return payoutStatus == 'PAID' && at != null ? 'Đã chuyển ${_two(at.day)}/${_two(at.month)}' : 'Đã ghi nhận';
      case MoneyStatus.reversed:
        return 'Đã đảo theo khiếu nại';
      case MoneyStatus.held:
        return sessionStatus == 'ACTIVE' ? 'Đang diễn ra' : 'Chờ bắt đầu';
      default:
        return 'Hoàn cho bệnh nhân';
    }
  }
}

class HistoryPage {
  final List<HistoryItem> items;
  final String? nextBefore;
  const HistoryPage(this.items, this.nextBefore);
  factory HistoryPage.fromJson(Map<String, dynamic> j) => HistoryPage(
      [for (final i in j['items'] as List? ?? const []) HistoryItem.fromJson(Map<String, dynamic>.from(i as Map))],
      j['nextBefore'] as String?);
}

class HistoryTotals {
  final int spentVnd, refundedVnd, earnedVnd, commissionVnd, netVnd;
  final double commissionRate;
  const HistoryTotals(
      {this.spentVnd = 0,
      this.refundedVnd = 0,
      this.earnedVnd = 0,
      this.commissionVnd = 0,
      this.netVnd = 0,
      this.commissionRate = 0.3});
  factory HistoryTotals.fromJson(Map<String, dynamic> j) => HistoryTotals(
        spentVnd: _int(j['spentVnd']),
        refundedVnd: _int(j['refundedVnd']),
        earnedVnd: _int(j['earnedVnd']),
        commissionVnd: _int(j['commissionVnd']),
        netVnd: _int(j['netVnd']),
        commissionRate: (j['commissionRate'] as num? ?? 0.3).toDouble(),
      );
}

class HistoryRefund {
  final DateTime? at;
  final String destination;
  final String? reason, complaintReference;
  final bool done, simulated;
  const HistoryRefund(this.at, this.destination, this.reason, this.complaintReference, this.done, {this.simulated = false});
}

class HistoryDetail {
  final HistoryItem item;
  final String role;
  final int baseFeeVnd, finalPaidVnd;
  final String? paidRef;
  final HistoryRefund? refund;
  final double? commissionRate;
  final int? commissionVnd, netVnd;
  final Map<String, dynamic>? invoice;
  final bool canRate;
  const HistoryDetail(
      {required this.item,
      required this.role,
      required this.baseFeeVnd,
      required this.finalPaidVnd,
      required this.canRate,
      this.paidRef,
      this.refund,
      this.commissionRate,
      this.commissionVnd,
      this.netVnd,
      this.invoice});

  factory HistoryDetail.fromJson(Map<String, dynamic> j) {
    final b = Map<String, dynamic>.from(j['breakdown'] as Map? ?? const {});
    final paid = Map<String, dynamic>.from(b['paid'] as Map? ?? const {});
    final r = b['refund'] as Map?;
    return HistoryDetail(
      item: HistoryItem.fromJson(j),
      role: '${j['role']}',
      baseFeeVnd: _int(b['baseFeeVnd']),
      finalPaidVnd: _int(b['finalPaidVnd']),
      paidRef: paid['gatewayRef'] as String?,
      refund: r == null
          ? null
          : HistoryRefund(_dt(r['at']), '${r['destination'] ?? ''}', r['reason'] as String?,
              r['complaintReference'] as String?, r['done'] == true,
              simulated: (r['gatewayRef'] as String?)?.startsWith('SBRF-') == true),
      commissionRate: (b['commissionRate'] as num?)?.toDouble(),
      commissionVnd: (b['commissionVnd'] as num?)?.toInt(),
      netVnd: (b['netVnd'] as num?)?.toInt(),
      invoice: j['invoice'] == null ? null : Map<String, dynamic>.from(j['invoice'] as Map),
      canRate: j['canRate'] == true,
    );
  }
}

String _day(DateTime d) => '${d.year}-${_two(d.month)}-01';

/// Gọi một RPC lịch sử qua BE (có cache). Ném lỗi khi không được — [HistoryApi] lùi về RPC trực tiếp.
typedef HistoryCall = Future<Object?> Function(String rpc, Map<String, dynamic> params);

const _beBase = String.fromEnvironment('BACKEND_BASE_URL', defaultValue: 'https://drfamilyoi-backend.onrender.com');

// ponytail: http.Client thường, không SessionGuardClient — đường này chỉ là đường tắt; lỗi ở đây không được bật
// banner "mất kết nối máy chủ". Phiên bị thu hồi vẫn bắt được ở đường Supabase ngay sau.
Future<Object?> _viaBackend(String rpc, Map<String, dynamic> params) async {
  final token = Backend.ready ? Backend.auth.currentSession?.accessToken : null;
  if (token == null) throw StateError('no session');
  final res = await http.post(Uri.parse('$_beBase/api/v1/history/$rpc'),
      headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'}, body: jsonEncode(params));
  if (res.statusCode != 200) throw StateError('history ${res.statusCode}');
  return jsonDecode(utf8.decode(res.bodyBytes));
}

/// Ba RPC của 084. [role] là `PATIENT` hoặc `PHARMACIST`.
class HistoryApi {
  final SupabaseClient? _client;
  final HistoryCall? _cached;

  /// Không truyền gì: BE trước, Supabase sau. Truyền [_client] mà không [_cached]: chỉ Supabase (test).
  HistoryApi([this._client, this._cached]);
  SupabaseClient get _db => _client ?? Supabase.instance.client;

  Future<Object?> _rpc(String fn, Map<String, dynamic> params) async {
    final cached = _cached ?? (_client == null ? _viaBackend : null);
    if (cached != null) {
      try {
        return await cached(fn, params).timeout(const Duration(seconds: 6));
      } catch (_) {
        // Rơi xuống RPC trực tiếp.
      }
    }
    return _db.rpc(fn, params: params);
  }

  Future<HistoryPage> list(String role, {String filter = 'ALL', DateTime? month, String? before, int limit = 20}) async {
    final j = await _rpc('consultation_history', {
      'p_role': role,
      'p_filter': filter,
      'p_month': month == null ? null : _day(month),
      'p_before': before,
      'p_limit': limit,
    });
    return HistoryPage.fromJson(Map<String, dynamic>.from(j as Map));
  }

  /// null: không phải của người gọi (hoặc không có).
  Future<HistoryDetail?> item(String paymentId) async {
    final j = await _rpc('consultation_history_item', {'p_payment': paymentId});
    return j == null ? null : HistoryDetail.fromJson(Map<String, dynamic>.from(j as Map));
  }

  Future<HistoryTotals> totals(String role, DateTime month) async {
    final j = await _rpc('consultation_history_totals', {'p_role': role, 'p_month': _day(month)});
    return HistoryTotals.fromJson(Map<String, dynamic>.from(j as Map));
  }
}
