import 'backend.dart';

class PharmacyOrderHistoryEntry {
  const PharmacyOrderHistoryEntry({
    required this.id,
    required this.code,
    required this.occurredAt,
    required this.status,
    this.customerName,
    this.outcome,
    this.reason,
    this.totalVnd,
    this.commissionRate,
    this.commissionVnd,
    this.paidOutVnd,
    this.payoutStatus,
  });

  factory PharmacyOrderHistoryEntry.fromJson(Map<String, Object?> json) =>
      PharmacyOrderHistoryEntry(
        id: json['id'] as String,
        code: json['code'] as String,
        occurredAt: DateTime.parse(json['occurredAt'] as String),
        status: json['status'] as String,
        customerName: json['customerName'] as String?,
        outcome: json['outcome'] as String?,
        reason: json['reason'] as String?,
        totalVnd: (json['totalVnd'] as num?)?.toInt(),
        commissionRate: (json['commissionRate'] as num?)?.toDouble(),
        commissionVnd: (json['commissionVnd'] as num?)?.toInt(),
        paidOutVnd: (json['paidOutVnd'] as num?)?.toInt(),
        payoutStatus: json['payoutStatus'] as String?,
      );

  final String id;
  final String code;
  final DateTime occurredAt;
  final String status;
  final String? customerName;
  final String? outcome;
  final String? reason;
  final int? totalVnd;
  final double? commissionRate;
  final int? commissionVnd;
  final int? paidOutVnd;
  final String? payoutStatus;
}

typedef PharmacyOrderHistoryCursor = ({String id, String occurredAt});

class PharmacyOrderHistoryPage {
  const PharmacyOrderHistoryPage(this.items, {this.next});

  factory PharmacyOrderHistoryPage.fromJson(Map<String, dynamic> json) {
    final next = json['next'] as Map<String, dynamic>?;
    return PharmacyOrderHistoryPage(
      (json['items'] as List<dynamic>)
          .map(
            (item) => PharmacyOrderHistoryEntry.fromJson(
              item as Map<String, dynamic>,
            ),
          )
          .toList(),
      next: next == null
          ? null
          : (
              id: next['id'] as String,
              occurredAt: next['occurredAt'] as String,
            ),
    );
  }

  final List<PharmacyOrderHistoryEntry> items;
  final PharmacyOrderHistoryCursor? next;
}

class PharmacyOrderHistoryRepository {
  const PharmacyOrderHistoryRepository();

  Future<PharmacyOrderHistoryPage> page({
    DateTime? month,
    PharmacyOrderHistoryCursor? before,
  }) => _read({
    if (month != null)
      'p_month': '${month.year}-${month.month.toString().padLeft(2, '0')}-01',
    if (before != null) ...{
      'p_before_at': before.occurredAt,
      'p_before_id': before.id,
    },
  });

  Future<PharmacyOrderHistoryEntry?> detail(String orderId) async {
    final page = await _read({'p_order_id': orderId, 'p_limit': 1});
    return page.items.firstOrNull;
  }

  Future<PharmacyOrderHistoryPage> _read(
    Map<String, dynamic> parameters,
  ) async {
    if (Backend.uid == null) return const PharmacyOrderHistoryPage([]);
    final result = await Backend.db.rpc<Map<String, dynamic>>(
      'get_pharmacist_order_history',
      params: parameters,
    );
    return PharmacyOrderHistoryPage.fromJson(result);
  }
}
