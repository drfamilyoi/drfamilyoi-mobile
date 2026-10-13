// Thu nhập và chi trả của dược sĩ (DFOI-32, DFOI-33). Đọc thẳng Supabase dưới
// RLS — dược sĩ chỉ thấy cuộc gọi và kỳ của chính mình (061/062):
//   call_records              cuộc gọi, thời lượng do BE ghi từ sự kiện máy chủ
//   payable_calls             mỗi phiên tối đa một cuộc tính tiền (kết nối ≥ 60 s)
//   pharmacist_payout_status  các kỳ đã chốt, display_status PENDING/OVERDUE/PAID
// Đơn giá do payout_rate_per_call() quyết; app không tự đặt giá.
import 'backend.dart';

class EarningCall {
  final String id;
  final String sessionId;
  final String type; // VOICE | VIDEO
  final DateTime? connectedAt;
  final DateTime? endedAt;
  final int connectedSeconds;
  final bool payable;
  const EarningCall(this.id, this.sessionId, this.type, this.connectedAt, this.endedAt, this.connectedSeconds, this.payable);
}

class MonthEarnings {
  final DateTime month; // ngày 1, giờ VN
  final int rateVnd;
  final List<EarningCall> calls; // mới nhất trước
  const MonthEarnings(this.month, this.rateVnd, this.calls);

  int get payableCalls => calls.where((c) => c.payable).length;
  int get amountVnd => payableCalls * rateVnd;

  /// Bản không có Supabase (prototype, test dựng màn).
  static MonthEarnings sample(DateTime m) => MonthEarnings(m, 30000, [
        EarningCall('c3', 's3', 'VIDEO', DateTime(m.year, m.month, 12, 9, 41), DateTime(m.year, m.month, 12, 10, 12), 1885, true),
        EarningCall('c2', 's2', 'VOICE', DateTime(m.year, m.month, 9, 15, 2), DateTime(m.year, m.month, 9, 15, 2, 47), 47, false),
        EarningCall('c1', 's1', 'VOICE', DateTime(m.year, m.month, 3, 8, 30), DateTime(m.year, m.month, 3, 8, 48), 1080, true),
      ]);
}

class Payout {
  final String id;
  final DateTime period; // ngày 1 của tháng được trả
  final int payableCalls;
  final int rateVnd;
  final int amountVnd;
  final DateTime dueDate;
  final String status; // PENDING | OVERDUE | PAID
  final DateTime? paidAt;
  const Payout(this.id, this.period, this.payableCalls, this.rateVnd, this.amountVnd, this.dueDate, this.status, this.paidAt);

  factory Payout.fromRow(Map<String, dynamic> r) => Payout(
        '${r['id']}',
        DateTime.parse('${r['period']}'),
        (r['payable_calls'] as num).toInt(),
        (r['rate_vnd'] as num).toInt(),
        (r['amount_vnd'] as num).toInt(),
        DateTime.parse('${r['due_date']}'),
        '${r['display_status']}',
        r['paid_at'] == null ? null : DateTime.parse('${r['paid_at']}').toLocal(),
      );

  static final sample = [
    Payout('po2', DateTime(2026, 9), 14, 30000, 420000, DateTime(2026, 10, 5), 'PENDING', null),
    Payout('po1', DateTime(2026, 8), 11, 30000, 330000, DateTime(2026, 9, 5), 'PAID', DateTime(2026, 9, 4, 10)),
  ];

  /// Nhãn trên pill (payoutPill).
  String get label => switch (status) { 'PAID' => 'Đã trả', 'OVERDUE' => 'Quá hạn', _ => 'Chờ trả' };
}

/// Số liệu cho màn ca trực P11: phiên tính tiền theo ngày giờ VN, và kỳ chi
/// trả còn chưa trả (nếu có).
class DutyNumbers {
  final int rateVnd;

  /// `ended_at` của mọi phiên tính tiền từ ngày 1 của tháng chứa hôm qua — đủ
  /// cho hôm nay, hôm qua và tháng này kể cả khi hôm nay là ngày 1.
  final List<DateTime> payableEnds;

  /// Kỳ quá hạn nếu có, không thì kỳ đang chờ trả mới nhất.
  final Payout? openPayout;
  const DutyNumbers(this.rateVnd, this.payableEnds, this.openPayout);

  int payableOn(DateTime day) => payableEnds.where((t) => vnDay(t) == day).length;
  int payableIn(DateTime month) => payableEnds.where((t) => vnMonth(t) == month).length;

  /// Bản không có Supabase (prototype, test dựng màn): 4 phiên hôm nay, 7 hôm qua.
  static DutyNumbers sample(DateTime today) {
    DateTime at(DateTime d) => DateTime.utc(d.year, d.month, d.day, 3); // 10:00 giờ VN
    final yesterday = DateTime(today.year, today.month, today.day - 1);
    return DutyNumbers(30000, [
      for (var i = 0; i < 4; i++) at(today),
      for (var i = 0; i < 7; i++) at(yesterday),
      if (today.day > 2) for (var i = 0; i < 20; i++) at(DateTime(today.year, today.month)),
    ], Payout.sample.first);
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

/// Nửa đêm giờ VN dưới dạng UTC ("…T17:00:00.000Z"): không để '+07:00' đi qua query string.
String _vnMidnightIso(DateTime d) =>
    DateTime.utc(d.year, d.month, d.day).subtract(const Duration(hours: 7)).toIso8601String();

String _date(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class EarningsRepo {
  /// Cuộc gọi của [month] (mặc định tháng này) và cuộc nào được tính tiền.
  static Future<MonthEarnings> month([DateTime? month]) async {
    final m = month ?? vnMonth();
    if (!Backend.ready || Backend.uid == null) return MonthEarnings.sample(m);
    final from = _vnMidnightIso(m), to = _vnMidnightIso(DateTime(m.year, m.month + 1));
    final uid = Backend.uid!;
    final rate = (await Backend.db.rpc('payout_rate_per_call') as num).toInt();
    final calls = await Backend.db
        .from('call_records')
        .select('id, session_id, type, connected_at, ended_at, connected_seconds')
        .eq('pharmacist_id', uid)
        .gte('ended_at', from)
        .lt('ended_at', to)
        .order('ended_at', ascending: false);
    final payable = await Backend.db
        .from('payable_calls')
        .select('call_id')
        .eq('pharmacist_id', uid)
        .gte('ended_at', from)
        .lt('ended_at', to);
    final paid = {for (final r in payable) '${r['call_id']}'};
    DateTime? at(Object? v) => v == null ? null : DateTime.parse('$v').toLocal();
    return MonthEarnings(m, rate, [
      for (final c in calls)
        EarningCall('${c['id']}', '${c['session_id']}', '${c['type']}', at(c['connected_at']), at(c['ended_at']),
            (c['connected_seconds'] as num? ?? 0).toInt(), paid.contains('${c['id']}')),
    ]);
  }

  /// Số cuộc tính tiền mỗi tháng, [months] tháng gần nhất kể cả tháng này (biểu đồ P29).
  static Future<Map<DateTime, int>> monthlyCalls({int months = 6}) async {
    final now = vnMonth();
    final first = DateTime(now.year, now.month - months + 1);
    final out = {for (var i = 0; i < months; i++) DateTime(first.year, first.month + i): 0};
    if (!Backend.ready || Backend.uid == null) {
      return {for (final (i, k) in out.keys.indexed) k: [9, 12, 15, 13, 18, 7][i % 6]};
    }
    final rows = await Backend.db
        .from('pharmacist_month_earnings')
        .select('month, payable_calls')
        .eq('pharmacist_id', Backend.uid!)
        .gte('month', _date(first));
    for (final r in rows) {
      final d = DateTime.parse('${r['month']}');
      out[DateTime(d.year, d.month)] = (r['payable_calls'] as num).toInt();
    }
    return out;
  }

  /// Số liệu cho P11 (xem [DutyNumbers]).
  static Future<DutyNumbers> duty() async {
    final today = vnDay();
    if (!Backend.ready || Backend.uid == null) return DutyNumbers.sample(today);
    final yesterday = DateTime(today.year, today.month, today.day - 1);
    final from = _vnMidnightIso(DateTime(yesterday.year, yesterday.month));
    final (rate, rows, all) = await (
      Backend.db.rpc('payout_rate_per_call'),
      Backend.db
          .from('payable_calls')
          .select('ended_at')
          .eq('pharmacist_id', Backend.uid!)
          .gte('ended_at', from),
      payouts(),
    ).wait;
    final unpaid = all.where((p) => p.status != 'PAID');
    return DutyNumbers(
      (rate as num).toInt(),
      [for (final r in rows) DateTime.parse('${r['ended_at']}')],
      unpaid.where((p) => p.status == 'OVERDUE').firstOrNull ?? unpaid.firstOrNull,
    );
  }

  /// Các kỳ đã chốt, mới nhất trước.
  static Future<List<Payout>> payouts() async {
    if (!Backend.ready || Backend.uid == null) return Payout.sample;
    final rows = await Backend.db
        .from('pharmacist_payout_status')
        .select('id, period, payable_calls, rate_vnd, amount_vnd, due_date, display_status, paid_at')
        .eq('pharmacist_id', Backend.uid!)
        .order('period', ascending: false);
    return [for (final r in rows) Payout.fromRow(r)];
  }
}
