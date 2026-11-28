// Sổ địa chỉ (DFOI-479, migrations 156/157): danh mục hành chính 2 cấp từ 01/07/2025
// (admin_provinces / admin_wards, đọc công khai) và user_addresses (own-row RLS).
// Gọi thẳng Supabase; trigger của 156 lo mặc định và giới hạn 10 địa chỉ.
import 'package:supabase_flutter/supabase_flutter.dart';

import '../rx/drug_suggest.dart' show foldVietnamese;

class AdminUnit {
  final String code;
  final String name; // 'Phường Ba Đình'
  final String shortName; // 'Ba Đình'
  const AdminUnit(this.code, this.name, this.shortName);

  factory AdminUnit.fromJson(Map<String, dynamic> j) =>
      AdminUnit(j['code'] as String, j['name'] as String, j['short_name'] as String);
}

/// Gõ không dấu vẫn ra: "ba dinh" khớp "Phường Ba Đình".
List<AdminUnit> searchUnits(List<AdminUnit> units, String query) {
  final q = foldVietnamese(query.trim());
  if (q.isEmpty) return units;
  return [for (final u in units) if (foldVietnamese(u.name).contains(q)) u];
}

class UserAddress {
  final String? id; // null = chưa lưu
  final String label;
  final String recipientName;
  final String recipientPhone; // 0xxxxxxxxx
  final String provinceCode, provinceName;
  final String wardCode, wardName;
  final String street;
  final bool isDefault;

  const UserAddress({
    this.id,
    required this.label,
    required this.recipientName,
    required this.recipientPhone,
    required this.provinceCode,
    required this.provinceName,
    required this.wardCode,
    required this.wardName,
    required this.street,
    this.isDefault = false,
  });

  factory UserAddress.fromJson(Map<String, dynamic> j) => UserAddress(
    id: j['id'] as String,
    label: j['label'] as String,
    recipientName: j['recipient_name'] as String,
    recipientPhone: j['recipient_phone'] as String,
    provinceCode: j['province_code'] as String,
    provinceName: (j['admin_provinces'] as Map?)?['name'] as String? ?? '',
    wardCode: j['ward_code'] as String,
    wardName: (j['admin_wards'] as Map?)?['name'] as String? ?? '',
    street: j['street'] as String,
    isDefault: j['is_default'] as bool? ?? false,
  );

  Map<String, Object?> toRow() => {
    'label': label.trim(),
    'recipient_name': recipientName.trim(),
    'recipient_phone': recipientPhone,
    'province_code': provinceCode,
    'ward_code': wardCode,
    'street': street.trim(),
    'is_default': isDefault,
  };

  /// "12 Lê Lợi, Phường Sài Gòn, Thành phố Hồ Chí Minh".
  String get line => '${street.trim()}, $wardName, $provinceName';

  /// Bản chụp gửi kèm đơn (`deliveryAddress` của `POST /api/v1/orders`, ≤ 500 ký tự): sửa sổ sau đó
  /// không đổi đơn cũ.
  String get deliveryText => '$line · ${recipientName.trim()} · $recipientPhone';
}

/// "+84912345678" / "0912 345 678" → "0912345678"; không phải số di động VN 10 số thì null.
String? localPhone(String? raw) {
  if (raw == null) return null;
  var d = raw.replaceAll(RegExp(r'[^0-9]'), '');
  if (d.startsWith('84') && d.length == 11) d = '0${d.substring(2)}';
  if (d.length == 9) d = '0$d';
  return RegExp(r'^0[0-9]{9}$').hasMatch(d) ? d : null;
}

class AddressBook {
  final SupabaseClient? _client;
  AddressBook({SupabaseClient? client}) : _client = client;
  SupabaseClient get _db => _client ?? Supabase.instance.client;

  static const max = 10;
  static const _select = '*, admin_provinces(name), admin_wards(name)';

  // ponytail: danh mục chỉ cache trong bộ nhớ (một lần mỗi lần mở app); lưu xuống máy nếu cần dùng offline.
  List<AdminUnit>? _provinces;
  final _wards = <String, List<AdminUnit>>{};

  Future<List<AdminUnit>> provinces() async => _provinces ??= [
    for (final r in await _db.from('admin_provinces').select('code, name, short_name').order('code'))
      AdminUnit.fromJson(r),
  ];

  Future<List<AdminUnit>> wards(String provinceCode) async => _wards[provinceCode] ??= [
    for (final r in await _db
        .from('admin_wards')
        .select('code, name, short_name')
        .eq('province_code', provinceCode)
        .order('short_name'))
      AdminUnit.fromJson(r),
  ];

  /// Mặc định trước, rồi mới nhất trước.
  Future<List<UserAddress>> list() async => [
    for (final r in await _db
        .from('user_addresses')
        .select(_select)
        .order('is_default', ascending: false)
        .order('created_at', ascending: false))
      UserAddress.fromJson(r),
  ];

  Future<UserAddress> save(UserAddress a) async {
    final row = a.id == null
        ? await _db.from('user_addresses').insert(a.toRow()).select(_select).single()
        : await _db.from('user_addresses').update(a.toRow()).eq('id', a.id!).select(_select).single();
    return UserAddress.fromJson(row);
  }

  Future<void> setDefault(String id) => _db.from('user_addresses').update({'is_default': true}).eq('id', id);

  Future<void> delete(String id) => _db.from('user_addresses').delete().eq('id', id);
}

final addressBook = AddressBook();
