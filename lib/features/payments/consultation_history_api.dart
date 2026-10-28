// DFOI-310 · Lịch sử tư vấn và biên nhận của cả hai vai, đọc thẳng Supabase qua ba RPC của 084 (danh tính
// từ auth.uid(), D15). Mọi số tiền là số đã chụp lúc trả / lúc chốt; app không tính lại.
import 'package:supabase_flutter/supabase_flutter.dart';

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

/// Hạng của 082 (`consultation_price_tiers`): 0 / 3 / 5 / 10 năm.
String tierYears(int tier) => switch (tier) { 2 => '3–5 năm', 3 => '5–10 năm', 4 => 'Từ 10 năm', _ => 'Dưới 3 năm' };

/// 2.0 → "2", 1.5 → "1.5".
String timesText(double m) => m == m.roundToDouble() ? '${m.toInt()}' : '$m';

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
  final int tier, feeVnd, amountPaidVnd;
  final int? durationSeconds;
  final double multiplier;
  final List<String> channels;
  final MoneyStatus money;

  const HistoryItem({
    required this.paymentId,
    required this.counterpartName,
    required this.gateway,
    required this.paidAt,
    required this.tier,
    required this.feeVnd,
    required this.amountPaidVnd,
    required this.multiplier,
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
  });

  factory HistoryItem.fromJson(Map<String, dynamic> j) {
    final c = Map<String, dynamic>.from(j['counterpart'] as Map? ?? const {});
    return HistoryItem(
      paymentId: '${j['paymentId']}',
      counterpartId: c['id'] as String?,
      counterpartName: '${c['name'] ?? ''}',
      avatarUrl: c['avatarUrl'] as String?,
      gateway: '${j['gateway'] ?? ''}',
      paidAt: DateTime.parse('${j['paidAt']}'),
      tier: _int(j['tier']),
      multiplier: (j['multiplier'] as num? ?? 1).toDouble(),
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
    );
  }

  /// Đã hoặc đang hoàn cho bệnh nhân.
  bool get refunded =>
      money == MoneyStatus.refunding || money == MoneyStatus.refunded || money == MoneyStatus.refundedComplaint;

  /// Giá bị gạch: tiền đã về lại bệnh nhân.
  bool get struck => money == MoneyStatus.refunded || money == MoneyStatus.refundedComplaint;

  String get patientChip => switch (money) {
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
  final bool done;
  const HistoryRefund(this.at, this.destination, this.reason, this.complaintReference, this.done);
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
              r['complaintReference'] as String?, r['done'] == true),
      commissionRate: (b['commissionRate'] as num?)?.toDouble(),
      commissionVnd: (b['commissionVnd'] as num?)?.toInt(),
      netVnd: (b['netVnd'] as num?)?.toInt(),
      invoice: j['invoice'] == null ? null : Map<String, dynamic>.from(j['invoice'] as Map),
      canRate: j['canRate'] == true,
    );
  }
}

String _day(DateTime d) => '${d.year}-${_two(d.month)}-01';

/// Ba RPC của 084. [role] là `PATIENT` hoặc `PHARMACIST`.
class HistoryApi {
  final SupabaseClient? _client;
  HistoryApi([this._client]);
  SupabaseClient get _db => _client ?? Supabase.instance.client;

  Future<HistoryPage> list(String role, {String filter = 'ALL', DateTime? month, String? before, int limit = 20}) async {
    final j = await _db.rpc('consultation_history', params: {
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
    final j = await _db.rpc('consultation_history_item', params: {'p_payment': paymentId});
    return j == null ? null : HistoryDetail.fromJson(Map<String, dynamic>.from(j as Map));
  }

  Future<HistoryTotals> totals(String role, DateTime month) async {
    final j = await _db.rpc('consultation_history_totals', params: {'p_role': role, 'p_month': _day(month)});
    return HistoryTotals.fromJson(Map<String, dynamic>.from(j as Map));
  }
}
