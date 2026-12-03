// Gói dịch vụ (DFOI-51, UC-51/52). Giá, các kỳ gói và lịch sử thanh toán đọc
// thẳng Supabase dưới RLS (060: mỗi người chỉ thấy của mình). Mở thanh toán và
// hỏi trạng thái đi qua BE — app không bao giờ gửi số tiền, và không coi việc
// quay về app là đã trả: chỉ BE nói PAID.
import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import '../auth/session_guard.dart';

import '../../pharmacist/data/backend.dart';
import '../ai/ai_chat_api.dart' show aiBackendUrl;

/// Kỳ mua gói (DFOI-373): BE nhận `MONTHLY` | `YEARLY`.
enum PlanPeriod {
  monthly('MONTHLY', '1 tháng'),
  yearly('YEARLY', '1 năm');

  final String code, label;
  const PlanPeriod(this.code, this.label);
}

class SubscriptionPackage {
  final String code; // FREE | FAMILY | GOLD
  final String name;
  final int priceVnd; // giá tháng
  final int? yearlyPriceVnd; // 096; null = không bán theo năm
  final int groupCapacity;
  final int? maxGroups; // null = không giới hạn (DFOI-342: không còn dùng)
  final bool includesConsultation;
  final int sort;
  final bool sellable;
  final int monthlyCallQuota, trialCalls, maxCallMinutes, aiDailyLimit; // 096
  final int? aiWeeklyLimit; // 102: set = rolling 7 days (FREE), null = per day with aiDailyLimit

  const SubscriptionPackage({
    required this.code,
    required this.name,
    required this.priceVnd,
    this.yearlyPriceVnd,
    required this.groupCapacity,
    this.maxGroups,
    required this.includesConsultation,
    required this.sort,
    this.sellable = true,
    this.monthlyCallQuota = 0,
    this.trialCalls = 0,
    this.maxCallMinutes = 5,
    this.aiDailyLimit = 5,
    this.aiWeeklyLimit,
  });

  int? priceFor(PlanPeriod period) => period == PlanPeriod.yearly ? yearlyPriceVnd : priceVnd;

  factory SubscriptionPackage.fromRow(Map<String, dynamic> r) {
    int n(String k, int fallback) => (r[k] as num?)?.toInt() ?? fallback;
    return SubscriptionPackage(
      code: '${r['code']}',
      name: '${r['name']}',
      priceVnd: (r['price_vnd'] as num).toInt(),
      yearlyPriceVnd: (r['yearly_price_vnd'] as num?)?.toInt(),
      groupCapacity: (r['group_capacity'] as num).toInt(),
      maxGroups: (r['max_groups'] as num?)?.toInt(),
      includesConsultation: r['includes_consultation'] == true,
      sort: (r['sort'] as num).toInt(),
      sellable: r['sellable'] != false,
      monthlyCallQuota: n('monthly_call_quota', 0),
      trialCalls: n('trial_calls', 0),
      maxCallMinutes: n('max_call_minutes', 5),
      aiDailyLimit: n('ai_daily_limit', 5),
      aiWeeklyLimit: (r['ai_weekly_limit'] as num?)?.toInt(),
    );
  }
}

class Subscription {
  final String package;
  final DateTime startsAt;
  final DateTime endsAt;
  final DateTime? cancelledAt, renewalCancelledAt;
  const Subscription(this.package, this.startsAt, this.endsAt, [this.cancelledAt, this.renewalCancelledAt]);

  factory Subscription.fromRow(Map<String, dynamic> r) => Subscription(
      '${r['package']}',
      DateTime.parse('${r['starts_at']}').toLocal(),
      DateTime.parse('${r['ends_at']}').toLocal(),
      DateTime.tryParse('${r['cancelled_at']}')?.toLocal(),
      DateTime.tryParse('${r['renewal_cancelled_at']}')?.toLocal());

  bool activeAt(DateTime now) => cancelledAt == null && !now.isBefore(startsAt) && now.isBefore(endsAt);
}

/// Tóm tắt các kỳ trả trước khi dừng gia hạn.
class CancelImpact {
  final List<String> packages;
  final DateTime? endsAt;

  const CancelImpact({required this.packages, this.endsAt});

  factory CancelImpact.fromJson(Map<String, dynamic> json) => CancelImpact(
    packages: [for (final item in (json['packages'] as List? ?? const [])) '$item'],
    endsAt: DateTime.tryParse('${json['endsAt']}')?.toLocal(),
  );
}

class SubscriptionPayment {
  final String id;
  final String package;
  final String gateway;
  final int amount;
  final String status; // PENDING | PAID | FAILED | CANCELLED
  final String reference;
  final DateTime createdAt;

  const SubscriptionPayment(this.id, this.package, this.gateway, this.amount, this.status, this.reference, this.createdAt);

  factory SubscriptionPayment.fromRow(Map<String, dynamic> r) => SubscriptionPayment(
        '${r['id']}',
        '${r['package']}',
        '${r['gateway'] ?? ''}',
        (r['amount'] as num).toInt(),
        '${r['status']}',
        '${r['reference'] ?? ''}',
        DateTime.parse('${r['created_at']}').toLocal(),
      );
}

class CheckoutResult {
  final String paymentId;
  final String reference;
  final int amount;
  final String checkoutUrl;
  final String? qrCode; // PayOS: chuỗi VietQR
  const CheckoutResult(this.paymentId, this.reference, this.amount, this.checkoutUrl, this.qrCode);
}

class PaymentState {
  final String status; // PENDING | PAID | FAILED | CANCELLED
  final DateTime? endsAt;
  const PaymentState(this.status, [this.endsAt]);
  bool get settled => status != 'PENDING';
}

class SubscriptionException implements Exception {
  final String message;
  const SubscriptionException(this.message);
  @override
  String toString() => message;
}

class SubscriptionApi {
  static const expired = 'Phiên đăng nhập đã hết. Hãy đăng nhập lại.';
  static const busy = 'Máy chủ đang bận. Thử lại sau ít phút.';
  static const gatewayOff = 'Cổng thanh toán này tạm chưa dùng được. Hãy chọn cổng khác.';
  static const gatewayDown = 'Không mở được cổng thanh toán. Thử lại sau ít phút.';
  static const nothingToCancel = 'Không có gói nào đang hoạt động để huỷ.';
  /// DFOI-385: máy chủ từ chối mua gói thấp hơn gói đang dùng (409).
  static const lowerPlan = 'Bạn đang dùng gói cao hơn. Chỉ gia hạn hoặc nâng cấp được; gói thấp hơn dùng được khi gói hiện tại hết hạn.';
  static const reasonTooLong = 'Lý do tối đa 500 ký tự.';
  // DFOI-398: máy chủ chỉ cho một thanh toán gói đang mở mỗi tài khoản (migration 114).
  static const checkoutOpen = 'Đang có một giao dịch mua gói chưa hoàn tất.';

  final http.Client _client;
  final String _baseUrl;
  final FutureOr<String?> Function() _accessToken;

  /// Render ngủ dậy mất ~30 s.
  final Duration timeout;

  SubscriptionApi({
    http.Client? client,
    String baseUrl = aiBackendUrl,
    FutureOr<String?> Function()? accessToken,
    this.timeout = const Duration(seconds: 45),
  })  : _client = client ?? SessionGuardClient(),
        _baseUrl = baseUrl.trim().replaceAll(RegExp(r'/+$'), ''),
        _accessToken = accessToken ?? (() => Backend.ready ? Backend.auth.currentSession?.accessToken : null);

  /// Bảng gói giống nhau với mọi người và hiếm khi đổi, nên giữ trong bộ nhớ [packagesTtl] (DFOI-491: S31 từng đọc
  /// lại mỗi 5 giây). Giá ở đây chỉ để hiển thị — BE tự tính số tiền khi mở thanh toán.
  static const packagesTtl = Duration(minutes: 10);
  static List<SubscriptionPackage>? _packages;
  static DateTime? _packagesAt;

  Future<List<SubscriptionPackage>> packages() async {
    final cached = _packages, at = _packagesAt;
    if (cached != null && at != null && DateTime.now().difference(at) < packagesTtl) return cached;
    final rows = await Backend.db.from('subscription_packages').select().order('sort');
    final list = List<SubscriptionPackage>.unmodifiable([for (final r in rows) SubscriptionPackage.fromRow(r)]);
    _packages = list;
    _packagesAt = DateTime.now();
    return list;
  }

  Future<List<Subscription>> subscriptions() async {
    const columns = 'package, starts_at, ends_at, cancelled_at';
    final table = Backend.db.from('subscriptions');
    try {
      final rows = await table.select('$columns, renewal_cancelled_at')
          .order('ends_at', ascending: false).limit(50);
      return [for (final row in rows) Subscription.fromRow(row)];
    } on PostgrestException catch (error) {
      if (error.code != '42703') rethrow;
      final rows = await table.select(columns).order('ends_at', ascending: false).limit(50);
      return [for (final row in rows) Subscription.fromRow(row)];
    }
  }

  /// Thanh toán gói (bỏ các dòng của luồng 30.000₫ cũ, không có `package`).
  /// Plan payments, newest first. [month] (a VN calendar month, as from `vnMonthOf`) limits
  /// them to that month for the "Gói cước" tab of S54; without it, the latest 20 (S39).
  Future<List<SubscriptionPayment>> payments({DateTime? month}) async {
    var query = Backend.db
        .from('payments')
        .select('id, package, gateway, amount, status, reference, created_at')
        .not('package', 'is', null);
    if (month != null) {
      // 00:00 VN on the 1st is 17:00 UTC the day before.
      final start = DateTime.utc(month.year, month.month).subtract(const Duration(hours: 7));
      final end = DateTime.utc(month.year, month.month + 1).subtract(const Duration(hours: 7));
      query = query.gte('created_at', start.toIso8601String()).lt('created_at', end.toIso8601String());
    }
    final rows = await query.order('created_at', ascending: false).limit(month == null ? 20 : 100);
    return [for (final r in rows) SubscriptionPayment.fromRow(r)];
  }

  /// Chỉ gói, kỳ và cổng — số tiền do BE lấy từ `subscription_packages`.
  Future<CheckoutResult> checkout(String package, String gateway, {PlanPeriod period = PlanPeriod.monthly}) async {
    final j = await _send('POST', '/subscriptions/checkout',
        {'package': package, 'gateway': gateway, 'period': period.code}, expect: 201, conflict: checkoutOpen);
    return CheckoutResult('${j['paymentId']}', '${j['reference']}', (j['amount'] as num).toInt(),
        '${j['checkoutUrl'] ?? ''}', j['qrCode'] is String && (j['qrCode'] as String).isNotEmpty ? j['qrCode'] as String : null);
  }

  Future<PaymentState> status(String paymentId) async => _state(await _send('GET', '/payments/$paymentId', null));

  /// DFOI-398: thanh toán gói đang mở của mình (máy này hoặc máy khác), mới nhất trước.
  Future<SubscriptionPayment?> openCheckout() async =>
      (await payments()).where((p) => p.status == 'PENDING').firstOrNull;

  /// Đóng một thanh toán chưa trả. BE hỏi cổng trước: vừa trả xong thì trả về PAID, không huỷ.
  Future<PaymentState> cancelPayment(String paymentId) async =>
      _state(await _send('POST', '/payments/$paymentId/cancel', null));

  static PaymentState _state(Map<String, dynamic> j) {
    final ends = j['endsAt'];
    return PaymentState('${j['status']}', ends is String ? DateTime.parse(ends).toLocal() : null);
  }

  Future<CancelImpact> cancelPreview() async => CancelImpact.fromJson(await _send('GET', '/subscriptions/cancel-preview', null, conflict: nothingToCancel));

  Future<void> cancel(String? reason) async =>
      _send('POST', '/subscriptions/cancel', {'reason': ?reason}, conflict: nothingToCancel, badRequest: reasonTooLong);

  Future<Map<String, dynamic>> _send(String method, String path, Object? body,
      {int expect = 200, String? conflict, String? badRequest}) async {
    final token = await _accessToken();
    if (token == null || token.isEmpty) throw const SubscriptionException(expired);
    final http.Response res;
    try {
      final uri = Uri.parse('$_baseUrl$path');
      final headers = {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'};
      res = await (method == 'POST'
              ? _client.post(uri, headers: headers, body: jsonEncode(body))
              : _client.get(uri, headers: headers))
          .timeout(timeout);
    } catch (_) {
      throw const SubscriptionException(busy);
    }
    if (res.statusCode == 401) throw const SubscriptionException(expired);
    // DFOI-385: checkout có hai 409 — "lower plan than active" (gói thấp hơn) khác "checkout in progress" (DFOI-398).
    if (res.statusCode == 409 && utf8.decode(res.bodyBytes).contains('lower plan than active')) {
      throw const SubscriptionException(lowerPlan);
    }
    if (res.statusCode == 409 && conflict != null) throw SubscriptionException(conflict);
    if (res.statusCode == 400 && badRequest != null) throw SubscriptionException(badRequest);
    if (res.statusCode == 503) throw const SubscriptionException(gatewayOff);
    if (res.statusCode == 502) throw const SubscriptionException(gatewayDown);
    if (res.statusCode != expect) throw const SubscriptionException(busy);
    // bodyBytes chứ không phải body: không có charset thì `http` đọc latin1.
    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    if (decoded is! Map<String, dynamic>) throw const SubscriptionException(busy);
    return decoded;
  }
}

/// Gói cao nhất đang hiệu lực, hoặc null (đang dùng Miễn phí).
Subscription? activeSubscription(List<Subscription> subs, List<SubscriptionPackage> packages, DateTime now) {
  int rank(String code) => packages.where((p) => p.code == code).map((p) => p.sort).firstOrNull ?? 0;
  Subscription? best;
  for (final s in subs) {
    if (s.activeAt(now) && (best == null || rank(s.package) > rank(best.package))) best = s;
  }
  return best;
}

/// DFOI-398: hạn thật của gói đang dùng. Gia hạn sớm (kể cả hai máy cùng trả) là một kỳ mới xếp sau kỳ hiện tại
/// (activate_subscription, 096), nên hạn của riêng [active] chưa tính phần đã mua trước.
DateTime paidThrough(Subscription active, List<Subscription> subs) {
  var end = active.endsAt;
  for (var grew = true; grew;) {
    grew = false;
    for (final s in subs) {
      if (s.cancelledAt == null && s.package == active.package && !s.startsAt.isAfter(end) && s.endsAt.isAfter(end)) {
        end = s.endsAt;
        grew = true;
      }
    }
  }
  return end;
}

/// Kỳ mới nếu mua [package] bây giờ — như activate_subscription (060): nối tiếp kỳ cùng gói còn hạn.
(DateTime, DateTime) nextPeriod(String package, List<Subscription> subs, DateTime now,
    {PlanPeriod period = PlanPeriod.monthly}) {
  var start = now;
  for (final s in subs) {
    if (s.cancelledAt == null && s.package == package && s.endsAt.isAfter(start)) start = s.endsAt;
  }
  final months = period == PlanPeriod.yearly ? 12 : 1;
  return (start, DateTime(start.year, start.month + months, start.day, start.hour, start.minute));
}

String vnd(int amount) {
  final digits = amount.toString();
  final out = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) out.write('.');
    out.write(digits[i]);
  }
  return '$out₫';
}

String ddmmyyyy(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

String stopRenewalSummary(List<String> packages, DateTime endsAt) =>
    'Các kỳ đã thanh toán của gói ${packages.toSet().join(', ')} vẫn dùng được đến ${ddmmyyyy(endsAt)}.';
