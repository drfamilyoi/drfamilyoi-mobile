// DFOI-361 · hộp thư thông báo, dùng chung cho app người dùng và chế độ dược sĩ.
// Hàng do máy chủ ghi (089); app chỉ đọc (RLS) và đánh dấu đã đọc.
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../pharmacist/data/session.dart' show currentSession, PharmStageX;

DateTime _vn(DateTime t) => t.toUtc().add(const Duration(hours: 7));

/// Tiêu đề nhóm theo ngày lịch giờ VN (bản tham chiếu của ticket).
String groupLabel(DateTime createdAt, DateTime now) {
  final n = _vn(now), c = _vn(createdAt);
  final today = DateTime(n.year, n.month, n.day);
  final d = DateTime(c.year, c.month, c.day);
  final days = today.difference(d).inDays;
  if (days <= 0) return 'Hôm nay';
  if (days == 1) return 'Hôm qua';
  if (days < 30) return '$days ngày trước';
  final sixMonthsAgo = DateTime(today.year, today.month - 6, today.day);
  if (d.isBefore(sixMonthsAgo)) return 'Cũ hơn';
  var months = (today.year - d.year) * 12 + (today.month - d.month);
  if (today.day < d.day) months -= 1;
  return '${months < 1 ? 1 : months} tháng trước';
}

const _weekdays = ['Thứ Hai', 'Thứ Ba', 'Thứ Tư', 'Thứ Năm', 'Thứ Sáu', 'Thứ Bảy', 'Chủ Nhật'];
String _pad2(int v) => v.toString().padLeft(2, '0');

/// Nhãn giờ của từng mục: theo thời gian đã trôi (khác tiêu đề nhóm, cố ý).
String timeLabel(DateTime createdAt, DateTime now) {
  final e = now.difference(createdAt);
  if (e.inMinutes < 1) return 'Vừa xong';
  if (e.inMinutes < 60) return '${e.inMinutes} phút trước';
  if (e.inHours < 24) return '${e.inHours} giờ trước';
  final c = _vn(createdAt), n = _vn(now);
  final day = '${_weekdays[c.weekday - 1]}, ${_pad2(c.day)}/${_pad2(c.month)}';
  return c.year == n.year ? day : '$day/${c.year}';
}

String? badgeText(int unread) => unread <= 0 ? null : (unread > 99 ? '99+' : '$unread');

enum InboxCategory { all, general, promotion, transaction }

extension InboxCategoryX on InboxCategory {
  String get label => const ['Tất cả', 'Chung', 'Khuyến mãi', 'Giao dịch'][index];
  String? get code => const [null, 'GENERAL', 'PROMOTION', 'TRANSACTION'][index];
}

class InboxItem {
  final String id, category, type, title, body;
  final Map<String, dynamic> data;
  final DateTime createdAt;
  final bool read;
  const InboxItem({required this.id, required this.category, required this.type, required this.title,
      required this.body, required this.data, required this.createdAt, required this.read});
  factory InboxItem.fromRow(Map<String, dynamic> r) => InboxItem(
        id: r['id'] as String,
        category: r['category'] as String,
        type: r['type'] as String,
        title: r['title'] as String,
        body: r['body'] as String,
        data: Map<String, dynamic>.from(r['data'] as Map? ?? const {}),
        createdAt: DateTime.parse(r['created_at'] as String),
        read: r['read_at'] != null,
      );
  InboxItem markedRead() => InboxItem(id: id, category: category, type: type, title: title, body: body,
      data: data, createdAt: createdAt, read: true);
}

/// Số chưa đọc cho chuông; làm mới khi mở app, khi app trở lại, khi có push lúc đang mở.
final ValueNotifier<int> unreadCount = ValueNotifier(0);

/// Loại chỉ gửi cho người dùng thuốc / người mua. Tài khoản dược sĩ còn các dòng này từ trước khi được duyệt
/// (DFOI-414). Loại tới cả hai bên (BOOKING_CANCELLED, INVOICE_ISSUED…) lọc theo `role` trong data.
const patientOnlyNotificationTypes = [
  'MEDICATION_REMINDER', 'MISSED_DOSE', 'DOSE_TAKEN', //
  'FAMILY_INVITE', 'FAMILY_MEMBER_LEFT',
  'SUBSCRIPTION_ACTIVATED', 'SUBSCRIPTION_EXPIRED', 'SUBSCRIPTION_CANCELLED',
  'CONSULTATION_PAID', 'CONSULTATION_PAYMENT_EXPIRED',
  'BOOKING_CONFIRMED', 'BOOKING_REJECTED', 'BOOKING_EXPIRED', 'PLAN_CALL_ACCEPTED',
  'ORDER_ACCEPTED', 'ORDER_PRICED', 'ORDER_CANNOT_FULFIL', 'ORDER_UNASSIGNED', 'ORDER_SUBSTITUTE',
  'PRESCRIPTION_PURCHASE_REVIEWED',
];

PostgrestFilterBuilder<T> _forPharmacist<T>(PostgrestFilterBuilder<T> q) => q
    .not('type', 'in', patientOnlyNotificationTypes)
    .or('data->>role.is.null,data->>role.neq.PATIENT')
    .or('data->>recipient_role.is.null,data->>recipient_role.neq.PATIENT');

class InboxRepo {
  InboxRepo._();
  static SupabaseClient get _db => Supabase.instance.client;
  static const pageSize = 20;

  /// Tài khoản dược sĩ (đã duyệt / tạm ngưng) luôn ở chế độ dược sĩ: hộp thư và chuông chỉ tính vai đó.
  static bool get _pharmacist {
    final session = currentSession.value;
    return session.stage.isPharmacist && session.userId == _db.auth.currentUser?.id;
  }

  /// Một trang hộp thư. Mới nhất trước, con trỏ = (created_at, id) của mục cuối trang trước.
  @visibleForTesting
  static PostgrestTransformBuilder<PostgrestList> query(SupabaseClient db,
      {InboxCategory category = InboxCategory.all, InboxItem? after, required bool pharmacist}) {
    var q = db.from('notifications').select('id, category, type, title, body, data, created_at, read_at');
    if (category.code != null) q = q.eq('category', category.code!);
    if (pharmacist) q = _forPharmacist(q);
    if (after != null) {
      final at = after.createdAt.toUtc().toIso8601String();
      q = q.or('created_at.lt.$at,and(created_at.eq.$at,id.lt.${after.id})');
    }
    return q.order('created_at', ascending: false).order('id', ascending: false).limit(pageSize);
  }

  static Future<List<InboxItem>> page({InboxCategory category = InboxCategory.all, InboxItem? after}) async {
    final rows = await query(_db, category: category, after: after, pharmacist: _pharmacist);
    return [for (final r in rows) InboxItem.fromRow(r)];
  }

  static Future<void> refreshUnread() async {
    try {
      if (_db.auth.currentUser == null) return;
      var q = _db.from('notifications').select('id').isFilter('read_at', null);
      if (_pharmacist) q = _forPharmacist(q);
      final res = await q.count(CountOption.exact);
      unreadCount.value = res.count;
    } catch (_) {/* chuông giữ số cũ khi mất mạng */}
  }

  static Future<void> markRead(String id) async {
    await _db.rpc('mark_notifications_read', params: {'p_ids': [id]});
    await refreshUnread();
  }

  static Future<void> markAllRead() async {
    await _db.rpc('mark_notifications_read', params: {'p_ids': null});
    unreadCount.value = 0;
  }
}
