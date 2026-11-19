// Confidence of one OCR drug row (S22), computed from signals the app can check instead of a fixed
// number. Before this, every Gemini row showed 95% because the score only dropped when the dose or the
// instructions were missing, so a misread name ("Amlodipi11e" for "Amlodipine") still looked certain.
//
// Signals, each a deduction from 100%:
// - the drug dictionary: the name matches a registered drug, is close to one (likely a misread letter),
//   or is not there at all — the strongest signal, checked on S22 with [lookupOcrName];
// - the name itself: digits inside a word ("11" for "n", "1" for "l", "0" for "O"), odd symbols, a
//   repeated strength ("40 40mg"), a name too short to be a drug;
// - what the AI said: Gemini flags a name it could not read for sure (`unclear`), ML Kit drops diacritics;
// - completeness: no dose, no schedule, no course length.

import 'dart:math' as math;

import '../../screens/drug_dictionary/drug_dictionary_repository.dart';
import 'drug_suggest.dart' show DrugPageSearch, foldVietnamese, cleanDrugText;
import 'ocr_service.dart';

/// Below this the row is red and must be confirmed before it can be ticked.
const ocrLowConfidence = 0.7;

/// Below this (and at or above [ocrLowConfidence]) the row is amber: worth a look.
const ocrMediumConfidence = 0.85;

/// What the drug dictionary said about one OCR name.
class OcrNameLookup {
  /// 0–1 similarity of the closest dictionary name; null when the lookup could not run (offline).
  final double? similarity;

  /// The closest dictionary name when it is close but not equal: the likely correct spelling.
  final String? suggestion;

  const OcrNameLookup(this.similarity, {this.suggestion});
  const OcrNameLookup.failed() : similarity = null, suggestion = null;

  bool get failed => similarity == null;
}

class OcrScore {
  final double value;

  /// Why the score is not 100%, in the order they matter; shown under the badge.
  final List<String> reasons;
  const OcrScore(this.value, this.reasons);

  bool get low => value < ocrLowConfidence;
  bool get medium => !low && value < ocrMediumConfidence;
  int get percent => (value * 100).round();
}

// A digit run between letters, or 1–2 digits glued to the end of a word of 4+ letters: "Amlodipi11e",
// "Esomeprazo1", "Ce0fixime". "B12", "D3", "Q10", "500mg", "Omega 3" stay clean.
final _digitInWord = RegExp(r'[a-zA-ZÀ-ỹ][0-9]+[a-zA-ZÀ-ỹ]|[a-zA-ZÀ-ỹ]{4,}[01]{1,2}(?![0-9a-zA-ZÀ-ỹ])');
final _strengthUnit = RegExp(r'^[0-9]+(?:[.,][0-9]+)?(?:mg|mcg|g|ml|ui|iu|%)$', caseSensitive: false);
final _oddSymbol = RegExp(r'[^0-9a-zA-ZÀ-ỹ\s()+,.%/\-–&\[\]:;]');
final _repeatedNumber = RegExp(
  r'(?<![0-9.,])([0-9]+(?:[.,][0-9]+)?)\s+\1\s*(?:mg|mcg|g|ml|ui|iu)?(?![0-9a-zA-ZÀ-ỹ])',
  caseSensitive: false,
);

/// Words of [name] that look like a letter was read as a digit.
List<String> suspiciousWords(String name) => [
  for (final w in name.split(RegExp(r'[\s()+,/\-–\[\]]+')))
    if (w.isNotEmpty && !_strengthUnit.hasMatch(w) && _digitInWord.hasMatch(w)) w,
];

/// The part of an OCR name to look up: the brand before the brackets, without strength.
/// "YESOM (Esomeprazol 40mg) 40 40mg" → "YESOM"; "L-Cystine Domesco 500mg" → "L-Cystine Domesco".
String ocrLookupName(String name) {
  var n = name;
  final open = n.indexOf('(');
  if (open > 1) n = n.substring(0, open);
  n = n.replaceAll(RegExp(r'\d+(?:[.,]\d+)?\s*(?:mg|mcg|g|ml|ui|iu|%)\b', caseSensitive: false), ' ');
  n = n.replaceAll(RegExp(r'\s+'), ' ').trim();
  return n.length >= 2 ? n : name.trim();
}

/// The generic name in the brackets, if any: "YESOM (Esomeprazol 40mg)" → "Esomeprazol".
String? ocrIngredientName(String name) {
  final m = RegExp(r'\(([^()]+)').firstMatch(name);
  if (m == null) return null;
  final n = ocrLookupName(m.group(1)!);
  return RegExp(r'[a-zA-ZÀ-ỹ]{3,}').hasMatch(n) ? n : null;
}

String _key(String s) => foldVietnamese(s).replaceAll(RegExp(r'[^a-z0-9]'), '');

/// 1 − edit distance / longer length, on the folded, letters-and-digits-only key.
double nameSimilarity(String a, String b) {
  final x = _key(a), y = _key(b);
  if (x.isEmpty || y.isEmpty) return 0;
  if (x == y) return 1;
  var prev = List<int>.generate(y.length + 1, (j) => j);
  for (var i = 1; i <= x.length; i++) {
    final cur = List<int>.filled(y.length + 1, 0)..[0] = i;
    for (var j = 1; j <= y.length; j++) {
      cur[j] = math.min(math.min(cur[j - 1] + 1, prev[j] + 1), prev[j - 1] + (x[i - 1] == y[j - 1] ? 0 : 1));
    }
    prev = cur;
  }
  return 1 - prev[y.length] / math.max(x.length, y.length);
}

/// Best similarity of [query] to a dictionary row: its name (strength removed) or, for the generic
/// name, its active ingredient. A long registered name that starts with the query counts as a match
/// ("Growcell" in "Growcell 500 Vitamin C").
double _rowSimilarity(String query, DrugEntry e, {bool ingredient = false}) {
  final candidates = [
    if (!ingredient) cleanDrugText(e.name),
    if (ingredient) cleanDrugText(e.data['hoat_chat_chinh']),
  ].whereType<String>();
  var best = 0.0;
  final q = _key(query);
  for (final c in candidates) {
    final name = ocrLookupName(c);
    best = math.max(best, nameSimilarity(query, name));
    final k = _key(name);
    if (q.length >= 4 && (k.startsWith(q) || q.startsWith(k) && k.length >= 4)) best = math.max(best, 0.95);
  }
  return best;
}

/// Looks the OCR name up in the drug dictionary (the brand, then the generic name in brackets).
/// Never throws: offline or a failed call is [OcrNameLookup.failed].
Future<OcrNameLookup> lookupOcrName(String name, DrugPageSearch search) async {
  final brand = ocrLookupName(name);
  final generic = ocrIngredientName(name);
  try {
    var best = 0.0;
    String? closest;
    Future<void> scan(String q, {bool ingredient = false}) async {
      if (_key(q).length < 3) return;
      final page = await search(q, 10);
      for (final e in page.entries) {
        final s = _rowSimilarity(q, e, ingredient: ingredient);
        if (s > best) {
          best = s;
          closest = ingredient ? null : cleanDrugText(e.name);
        }
      }
    }

    await scan(brand);
    if (best < 0.92 && generic != null) await scan(generic, ingredient: true);
    final suggestion = best >= 0.6 && best < 0.92 && closest != null ? ocrLookupName(closest!) : null;
    return OcrNameLookup(best, suggestion: suggestion);
  } catch (_) {
    return const OcrNameLookup.failed();
  }
}

/// Score of one OCR row. [lookup] null = not looked up yet (parse time): no dictionary deduction.
OcrScore scoreOcrDrug(OcrDrug d, {OcrNameLookup? lookup}) {
  var score = 1.0;
  final reasons = <String>[];
  void deduct(double by, String why) {
    score -= by;
    reasons.add(why);
  }

  if (lookup != null) {
    final s = lookup.similarity;
    if (s == null) {
      deduct(0.1, 'Chưa đối chiếu được với dược thư (mất mạng?)');
    } else if (s >= 0.92) {
      // Registered name: nothing to add.
    } else if (s >= 0.6) {
      deduct(
        s >= 0.8 ? 0.25 : 0.35,
        lookup.suggestion == null
            ? 'Tên gần giống một thuốc trong dược thư'
            : 'Tên gần giống "${lookup.suggestion}" trong dược thư',
      );
    } else {
      deduct(0.4, 'Không thấy tên này trong dược thư');
    }
  }

  final name = d.name.trim();
  final odd = suspiciousWords(name);
  if (odd.isNotEmpty) deduct(0.3, 'Chữ số lẫn trong tên (${odd.join(', ')}) — có thể đọc nhầm n ↔ 11, l ↔ 1, O ↔ 0');
  if (RegExp(r'[a-zA-ZÀ-ỹ]').allMatches(name).length < 3) deduct(0.3, 'Tên quá ngắn');
  if (_oddSymbol.hasMatch(name)) deduct(0.1, 'Tên có ký tự lạ');
  if (_repeatedNumber.hasMatch(name)) deduct(0.1, 'Hàm lượng bị lặp ("${_repeatedNumber.firstMatch(name)![0]}")');
  if (d.unclear) deduct(0.2, 'AI báo tên trên ảnh khó đọc');
  if (d.onDevice) deduct(0.1, 'Đọc trên máy (ML Kit) — dễ rớt dấu, đọc nhầm số');

  final dose = d.dosage.trim();
  if (dose.isEmpty || dose == 'Xem ảnh') deduct(0.2, 'Không đọc được liều mỗi lần');
  final schedule = ocrScheduleArgs(d.instructions);
  if (!schedule.containsKey('doses_per_day') && !schedule.containsKey('alarm_meals')) {
    deduct(0.1, 'Không đọc được số lần uống mỗi ngày');
  }
  if (d.durationDays == null && d.quantity == null) deduct(0.05, 'Đơn không ghi số ngày hay số lượng');

  return OcrScore(score.clamp(0.05, 0.99).toDouble(), reasons);
}
