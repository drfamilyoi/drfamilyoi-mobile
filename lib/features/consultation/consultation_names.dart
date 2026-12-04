// Tên hiển thị trong tư vấn: "DS. <tên>" cho dược sĩ, "BN. <tên>" cho người bệnh (phản hồi 04/12/2026).
// Tên đã có tiền tố (kể cả "DS Tên" không chấm) và tên chung chung từ máy chủ giữ nguyên.

const _generic = {'Dược sĩ', 'Bệnh nhân', 'Người dùng'};

String _titled(String prefix, String name, String fallback) {
  final n = name.trim();
  if (n.isEmpty) return fallback;
  if (_generic.contains(n)) return n;
  final lower = n.toLowerCase(), p = prefix.toLowerCase();
  if (lower.startsWith('$p.') || lower.startsWith('$p ')) return n;
  return '$prefix. $n';
}

String pharmacistTitle(String name) => _titled('DS', name, 'Dược sĩ');
String patientTitle(String name) => _titled('BN', name, 'Bệnh nhân');
