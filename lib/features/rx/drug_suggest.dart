// Gợi ý tên thuốc cho S19 từ dược thư (search_drug_dictionary, DFOI-50).
//
// Đo trên dữ liệu thật 08/10/2026: RPC mất 70–180 ms và lấy 40 dòng tốn gần bằng 5
// dòng, nhưng 5 dòng đầu thường trùng nhau ("Paracetamol 500 | 500mg" ×5 — cùng tên,
// khác công ty) hoặc bẩn ("--", tên có xuống dòng). Nên: lấy một trang lớn, làm sạch,
// gộp trùng rồi mới cắt 5; gõ thêm chữ mà trang trước đã chứa đủ kết quả thì lọc tại
// chỗ, không gọi mạng.

import '../../screens/drug_dictionary/drug_dictionary_repository.dart';

/// Một gợi ý đã làm sạch. [entry] là dòng xếp hạng cao nhất của nhóm trùng.
class DrugSuggestion {
  final DrugEntry entry;
  final String name;
  final String? ingredient;
  final String? strength;
  final String? dosageForm;

  /// Số biệt dược cùng tên + hàm lượng (khác nơi sản xuất) đã gộp vào dòng này.
  final int variants;

  const DrugSuggestion({
    required this.entry,
    required this.name,
    this.ingredient,
    this.strength,
    this.dosageForm,
    this.variants = 1,
  });

  String get id => entry.id;

  /// "Paracetamol · 500mg · Viên nén"
  String get details => [ingredient, strength, dosageForm].whereType<String>().join(' · ');
}

/// Kết quả một lần gõ. [failed]: không gọi được dược thư (mất mạng) — khác với
/// "không có thuốc nào", S19 nói hai chuyện này khác nhau.
class SuggestResult {
  final List<DrugSuggestion> items;
  final bool failed;
  const SuggestResult(this.items, {this.failed = false});
}

typedef DrugPageSearch = Future<DrugPage> Function(String query, int limit);

class DrugSuggester {
  final DrugPageSearch _search;
  final int pageSize;
  final int maxShown;

  DrugSuggester(this._search, {this.pageSize = 30, this.maxShown = 5});

  String _lastKey = '';
  List<DrugEntry> _lastRows = const [];
  bool _lastComplete = false;

  /// Số lần thật sự gọi dược thư — để test và để biết lọc tại chỗ có ăn không.
  int requests = 0;

  Future<SuggestResult> suggest(String query) async {
    final key = foldVietnamese(query);
    if (key.runes.length < 2) return const SuggestResult([]);

    // Trang trước đã chứa mọi kết quả của một tiền tố ngắn hơn: kết quả của chuỗi dài
    // hơn chắc chắn nằm trong đó.
    if (_lastComplete && _lastKey.isNotEmpty && key.startsWith(_lastKey)) {
      final local = _shape(_lastRows.where((e) => _matches(e, key)));
      // DB khớp mờ (pg_trgm, gõ sai chính tả vẫn ra), lọc tại chỗ thì không: rỗng thì hỏi DB.
      if (local.isNotEmpty) return SuggestResult(local);
    }

    final DrugPage page;
    try {
      requests++;
      page = await _search(query.trim(), pageSize);
    } catch (_) {
      return const SuggestResult([], failed: true);
    }
    _lastKey = key;
    _lastRows = page.entries;
    _lastComplete = page.total <= page.entries.length;
    return SuggestResult(_shape(page.entries));
  }

  /// Mọi từ của truy vấn đều có trong tên, hoạt chất hoặc số đăng ký.
  static bool _matches(DrugEntry e, String key) {
    final hay = foldVietnamese([
      e.name,
      drugText(e.data['hoat_chat_chinh']) ?? '',
      drugText(e.data['so_dang_ky']) ?? '',
    ].join(' '));
    return key.split(' ').every(hay.contains);
  }

  /// Làm sạch, gộp trùng (giữ thứ hạng của RPC), cắt [maxShown].
  ///
  /// Cùng một thuốc được đăng ký nhiều kiểu: "Metformin 850mg · 850mg", "Metformin 850",
  /// "Metformin 850 · 850mg". Khoá gộp là tên bỏ dấu/khoảng trắng/"mg"; hàm lượng chỉ tách
  /// nhóm khi tên không có số ("Panadol" 500 mg khác "Panadol" 250 mg), và dòng không ghi
  /// hàm lượng gộp vào nhóm đầu cùng tên.
  List<DrugSuggestion> _shape(Iterable<DrugEntry> rows) {
    final groups = <List<DrugEntry>>[];
    final byName = <String, List<(String, List<DrugEntry>)>>{};
    for (final e in rows) {
      final name = cleanDrugText(e.name);
      if (name == null) continue;
      final nameKey = _unitless(name);
      final strengthKey = RegExp(r'\d').hasMatch(name) ? '' : _digits(cleanDrugText(e.data['ham_luong']) ?? '');
      final subs = byName.putIfAbsent(nameKey, () => []);
      final hit = subs.where((g) => g.$1 == strengthKey || g.$1.isEmpty || strengthKey.isEmpty).firstOrNull;
      if (hit != null) {
        hit.$2.add(e);
      } else {
        final g = <DrugEntry>[e];
        subs.add((strengthKey, g));
        groups.add(g);
      }
    }
    return groups.take(maxShown).map((g) {
      final best = g.first;
      // Dòng đầu không ghi hàm lượng mà dòng sau có: hiện hàm lượng của dòng có.
      final strength = g.map((e) => cleanDrugText(e.data['ham_luong'])).whereType<String>().firstOrNull;
      return DrugSuggestion(
        entry: best,
        name: cleanDrugText(best.name)!,
        ingredient: g.map((e) => cleanDrugText(e.data['hoat_chat_chinh'])).whereType<String>().firstOrNull,
        strength: strength,
        dosageForm: g.map((e) => cleanDrugText(e.data['dang_bao_che'])).whereType<String>().firstOrNull,
        variants: g.length,
      );
    }).toList();
  }

  static String _unitless(String s) => _compact(s).replaceAll('mg', '');
  static String _digits(String s) => s.replaceAll(RegExp(r'[^0-9]'), '');

  /// "Para - OPC 150 mg" và "Para - OPC 150mg" là một.
  static String _compact(String s) => foldVietnamese(s).replaceAll(RegExp(r'[\s\-–.,]+'), '');
}

/// Chữ hiển thị được: gộp khoảng trắng / xuống dòng; "--", "-", rỗng → null.
String? cleanDrugText(Object? value) {
  if (value is! String) return null;
  final t = value.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (t.isEmpty || RegExp(r'^[-–—.\s]*$').hasMatch(t)) return null;
  return t;
}

const _vnFrom = 'àáạảãâầấậẩẫăằắặẳẵèéẹẻẽêềếệểễìíịỉĩòóọỏõôồốộổỗơờớợởỡùúụủũưừứựửữỳýỵỷỹđ';
const _vnTo = 'aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyyd';

/// Chữ thường, bỏ dấu, gộp khoảng trắng — so khớp như `f_unaccent(lower(...))` ở DB.
String foldVietnamese(String s) {
  final lower = s.toLowerCase();
  final out = StringBuffer();
  for (final r in lower.runes) {
    final c = String.fromCharCode(r);
    final i = _vnFrom.indexOf(c);
    out.write(i >= 0 ? _vnTo[i] : c);
  }
  // Bàn phím gõ dấu rời (a + U+0301): bỏ dấu tổ hợp còn sót.
  return out.toString().replaceAll(RegExp('[̀-ͯ]'), '').replaceAll(RegExp(r'\s+'), ' ').trim();
}
