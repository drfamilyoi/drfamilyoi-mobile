// DFOI-309 · Thu nhập dược sĩ trên sổ của 082/083. Mỗi phiên tư vấn đã chốt là một dòng CONSULTATION
// bằng giá bệnh nhân trả; hoàn theo khiếu nại sau khi chốt là REVERSAL âm; Admin điều chỉnh là ADJUSTMENT.
// Từ ngày 05 hằng tháng hệ thống tự chuyển khoản mọi dòng chưa trả của các tháng trước, sau phí nền tảng.
// Mọi tổng ở đây là tổng các dòng (309 AC8); app không tự tính tiền nào khác.
import 'backend.dart';

class Earning {
  final String id, kind; // CONSULTATION | REVERSAL | ADJUSTMENT | PLAN_CALL | KPI_BONUS
  final int amountVnd;
  final DateTime earnedMonth; // ngày 1, giờ VN
  final DateTime createdAt;
  final String? sessionId, paymentId, reason, payoutId;
  const Earning(
      {required this.id,
      required this.kind,
      required this.amountVnd,
      required this.earnedMonth,
      required this.createdAt,
      this.sessionId,
      this.paymentId,
      this.reason,
      this.payoutId});

  factory Earning.fromRow(Map<String, dynamic> r) => Earning(
        id: '${r['id']}',
        kind: '${r['kind']}',
        amountVnd: (r['amount_vnd'] as num).toInt(),
        earnedMonth: _month(r['earned_month']),
        createdAt: DateTime.parse('${r['created_at']}'),
        sessionId: r['session_id'] as String?,
        paymentId: r['payment_id'] as String?,
        reason: r['reason'] as String?,
        payoutId: r['payout_id'] as String?,
      );

  /// Bản không có Supabase (prototype).
  static final sample = [
    Earning(id: 's1', kind: 'CONSULTATION', amountVnd: 60000, earnedMonth: vnMonth(), createdAt: DateTime.now()),
    Earning(id: 's2', kind: 'CONSULTATION', amountVnd: 45000, earnedMonth: vnMonth(), createdAt: DateTime.now()),
  ];
}

class Payout {
  final String id, status; // PENDING_APPROVAL | PROCESSING | PAID | FAILED
  final DateTime period, createdAt;
  final int grossVnd, commissionVnd, netVnd, attempts;
  final double commissionRate;
  final String? failureReason, gatewayRef, bankLast4;
  final DateTime? paidAt;
  const Payout(
      {required this.id,
      required this.period,
      required this.grossVnd,
      required this.commissionRate,
      required this.commissionVnd,
      required this.netVnd,
      required this.status,
      required this.attempts,
      required this.createdAt,
      this.failureReason,
      this.gatewayRef,
      this.bankLast4,
      this.paidAt});

  factory Payout.fromRow(Map<String, dynamic> r) {
    final account = '${(r['bank_snapshot'] as Map?)?['accountNumber'] ?? ''}';
    return Payout(
      id: '${r['id']}',
      period: _month(r['period']),
      grossVnd: (r['gross_vnd'] as num).toInt(),
      commissionRate: (r['commission_rate'] as num).toDouble(),
      commissionVnd: (r['commission_vnd'] as num).toInt(),
      netVnd: (r['net_vnd'] as num).toInt(),
      status: '${r['status']}',
      attempts: (r['attempts'] as num? ?? 0).toInt(),
      createdAt: DateTime.parse('${r['created_at']}'),
      failureReason: r['failure_reason'] as String?,
      gatewayRef: r['gateway_ref'] as String?,
      bankLast4: account.isEmpty ? null : account.substring(account.length < 4 ? 0 : account.length - 4),
      paidAt: r['paid_at'] == null ? null : DateTime.parse('${r['paid_at']}'),
    );
  }
}

/// Dữ liệu của P29.
typedef EarningsSnapshot = ({List<Earning> earnings, List<Payout> payouts, double rate, String? bankLast4});

class NextTransfer {
  final int gross, commission, net;
  final DateTime date;
  const NextTransfer(this.gross, this.commission, this.net, this.date);
}

/// Tổng các dòng ghi vào [month].
int earnedIn(List<Earning> earnings, DateTime month) =>
    earnings.where((e) => e.earnedMonth == month).fold(0, (a, e) => a + e.amountVnd);

/// Kỳ kế tiếp: mọi dòng chưa trả của các tháng trước [todayVn], trừ phí như 083 (`round`).
NextTransfer nextTransfer(List<Earning> earnings, double rate, DateTime todayVn) {
  final month = DateTime(todayVn.year, todayVn.month);
  final gross = earnings
      .where((e) => e.payoutId == null && e.earnedMonth.isBefore(month))
      .fold(0, (a, e) => a + e.amountVnd);
  // 101: phí nền tảng chỉ trên tiền phiên; cuộc gọi gói và thưởng KPI là tiền thực nhận.
  final commissionable = earnings
      .where((e) => e.payoutId == null && e.earnedMonth.isBefore(month) && e.kind != 'PLAN_CALL' && e.kind != 'KPI_BONUS')
      .fold(0, (a, e) => a + e.amountVnd);
  final commission = (commissionable * rate).round();
  final date = todayVn.day >= 5 ? DateTime(todayVn.year, todayVn.month + 1, 5) : DateTime(todayVn.year, todayVn.month, 5);
  return NextTransfer(gross, commission, gross - commission, date);
}

/// DFOI-380: KPI tháng của chính dược sĩ (101 `pharmacist_kpi_results`, RLS own-row).
class Kpi {
  final DateTime month;
  final int ratingsCount, resolvedChats, bonusVnd;
  final double? ratingAvg;
  final double acceptanceRate, score;
  final bool eligible;
  const Kpi({required this.month, required this.ratingsCount, required this.resolvedChats, required this.bonusVnd,
      this.ratingAvg, required this.acceptanceRate, required this.score, required this.eligible});

  factory Kpi.fromRow(Map<String, dynamic> r) {
    final m = DateTime.parse('${r['month']}');
    return Kpi(
      month: DateTime(m.year, m.month),
      ratingsCount: (r['ratings_count'] as num).toInt(),
      resolvedChats: (r['resolved_chats'] as num).toInt(),
      bonusVnd: (r['bonus_vnd'] as num).toInt(),
      ratingAvg: (r['rating_avg'] as num?)?.toDouble(),
      acceptanceRate: (r['acceptance_rate'] as num).toDouble(),
      score: (r['score'] as num).toDouble(),
      eligible: r['eligible'] == true,
    );
  }
}

/// Số liệu cho màn ca trực P11: các phiên đã chốt gần đây và kỳ chuyển lỗi gần nhất.
class DutyNumbers {
  /// (lúc chốt, số tiền) của mỗi dòng CONSULTATION từ ngày 1 của tháng chứa hôm qua.
  final List<(DateTime, int)> sessions;
  final Payout? failedPayout;
  const DutyNumbers(this.sessions, this.failedPayout);

  int payableOn(DateTime day) => sessions.where((s) => vnDay(s.$1) == day).length;
  int earnedOn(DateTime day) => sessions.where((s) => vnDay(s.$1) == day).fold(0, (a, s) => a + s.$2);
  int earnedIn(DateTime month) => sessions.where((s) => vnMonth(s.$1) == month).fold(0, (a, s) => a + s.$2);

  /// Bản không có Supabase (prototype, test dựng màn): 4 phiên hôm nay, 7 hôm qua.
  static DutyNumbers sample(DateTime today) {
    DateTime at(DateTime d) => DateTime.utc(d.year, d.month, d.day, 3); // 10:00 giờ VN
    final yesterday = DateTime(today.year, today.month, today.day - 1);
    return DutyNumbers([
      for (var i = 0; i < 4; i++) (at(today), 30000),
      for (var i = 0; i < 7; i++) (at(yesterday), 45000),
    ], null);
  }
}

/// Tháng theo giờ Việt Nam (không có giờ mùa hè: luôn UTC+7).
DateTime vnMonth([DateTime? at]) {
  final vn = (at ?? DateTime.now()).toUtc().add(const Duration(hours: 7));
  return DateTime(vn.year, vn.month);
}

/// Ngày theo giờ Việt Nam.
DateTime vnDay([DateTime? at]) {
  final vn = (at ?? DateTime.now()).toUtc().add(const Duration(hours: 7));
  return DateTime(vn.year, vn.month, vn.day);
}

DateTime _month(Object? v) {
  final d = DateTime.parse('$v');
  return DateTime(d.year, d.month);
}

/// Nửa đêm giờ VN dưới dạng UTC ("…T17:00:00.000Z"): không để '+07:00' đi qua query string.
String _vnMidnightIso(DateTime d) =>
    DateTime.utc(d.year, d.month, d.day).subtract(const Duration(hours: 7)).toIso8601String();

class EarningsRepo {
  static bool get _offline => !Backend.ready || Backend.uid == null;

  static Future<List<Earning>> earnings() async {
    if (_offline) return Earning.sample;
    final rows = await Backend.db
        .from('pharmacist_earnings')
        .select('id, kind, amount_vnd, earned_month, session_id, payment_id, reason, payout_id, created_at')
        .eq('pharmacist_id', Backend.uid!)
        .order('created_at', ascending: false)
        .limit(500);
    return [for (final r in rows) Earning.fromRow(r)];
  }

  static Future<List<Payout>> payouts() async {
    if (_offline) return const [];
    final rows = await Backend.db
        .from('pharmacist_payouts')
        .select('id, period, gross_vnd, commission_rate, commission_vnd, net_vnd, status, attempts, failure_reason, '
            'gateway_ref, bank_snapshot, paid_at, created_at')
        .eq('pharmacist_id', Backend.uid!)
        .order('period', ascending: false);
    return [for (final r in rows) Payout.fromRow(r)];
  }

  static Future<double> commissionRate() async {
    if (_offline) return 0.3;
    final r = await Backend.db.from('platform_settings').select('commission_rate').maybeSingle();
    return (r?['commission_rate'] as num?)?.toDouble() ?? 0.3;
  }

  /// Giá chung một phiên tư vấn trả tiền (`platform_settings.consultation_price_vnd`, 106).
  /// Chỉ để hiển thị: app không tính tiền.
  static Future<int> consultationPriceVnd() async {
    if (_offline) return 50000;
    final r = await Backend.db.from('platform_settings').select('consultation_price_vnd').maybeSingle();
    return (r?['consultation_price_vnd'] as num?)?.toInt() ?? 50000;
  }

  /// 4 số cuối của TK đã xác minh mới nhất, hoặc null.
  static Future<String?> verifiedLast4() async {
    if (_offline) return '6789';
    final rows = await Backend.db
        .from('payout_accounts')
        .select('account_number')
        .eq('user_id', Backend.uid!)
        .eq('status', 'VERIFIED')
        .order('verified_at', ascending: false)
        .limit(1);
    if (rows.isEmpty) return null;
    final n = '${rows.first['account_number']}';
    return n.substring(n.length < 4 ? 0 : n.length - 4);
  }

  static Future<EarningsSnapshot> snapshot() async {
    final (e, p, r, b) = await (earnings(), payouts(), commissionRate(), verifiedLast4()).wait;
    return (earnings: e, payouts: p, rate: r, bankLast4: b);
  }

  static Future<Kpi?> kpi() async {
    if (_offline) return null;
    final row = await Backend.db
        .from('pharmacist_kpi_results')
        .select('month, ratings_count, rating_avg, acceptance_rate, resolved_chats, eligible, score, bonus_vnd')
        .eq('pharmacist_id', Backend.uid!)
        .order('month', ascending: false)
        .limit(1)
        .maybeSingle();
    return row == null ? null : Kpi.fromRow(row);
  }

  /// Một kỳ và đúng các dòng nó đã trả.
  static Future<(Payout, List<Earning>)> payoutDetail(String id) async {
    final row = await Backend.db
        .from('pharmacist_payouts')
        .select('id, period, gross_vnd, commission_rate, commission_vnd, net_vnd, status, attempts, failure_reason, '
            'gateway_ref, bank_snapshot, paid_at, created_at')
        .eq('id', id)
        .single();
    final rows = await Backend.db
        .from('pharmacist_earnings')
        .select('id, kind, amount_vnd, earned_month, session_id, payment_id, reason, payout_id, created_at')
        .eq('payout_id', id)
        .order('created_at');
    return (Payout.fromRow(row), [for (final r in rows) Earning.fromRow(r)]);
  }

  /// Số liệu cho P11 (xem [DutyNumbers]).
  static Future<DutyNumbers> duty() async {
    final today = vnDay();
    if (_offline) return DutyNumbers.sample(today);
    final yesterday = DateTime(today.year, today.month, today.day - 1);
    final (rows, all) = await (
      Backend.db
          .from('pharmacist_earnings')
          .select('amount_vnd, created_at')
          .eq('pharmacist_id', Backend.uid!)
          .eq('kind', 'CONSULTATION')
          .gte('created_at', _vnMidnightIso(DateTime(yesterday.year, yesterday.month))),
      payouts(),
    ).wait;
    return DutyNumbers([
      for (final r in rows) (DateTime.parse('${r['created_at']}'), (r['amount_vnd'] as num).toInt()),
    ], all.where((p) => p.status == 'FAILED').firstOrNull);
  }
}
