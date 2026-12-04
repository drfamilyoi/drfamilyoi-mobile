import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Rect;

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:http/http.dart' as http;
import '../auth/session_guard.dart';

import '../../pharmacist/data/backend.dart';
import '../ai/ai_chat_api.dart' show aiBackendUrl;
import 'drug_suggest.dart' show foldVietnamese;
import 'meal_schedule.dart' show Meal;
import 'ocr_confidence.dart';

class OcrDrug {
  final String name;
  final String dosage;
  final String instructions;
  final double confidence;
  final bool isLowConfidence;
  /// Số ngày ghi trên đơn hoặc tính được từ số viên và liều hằng ngày.
  final int? durationDays;
  final bool durationInferred;

  /// Total amount on the prescription ("9 Viên" → 9), null when not printed. S22 checks it against
  /// dose × times per day × days ([courseCheck]).
  final num? quantity;

  /// Unit of [quantity] as printed ("viên", "gói"); "" when unknown.
  final String quantityUnit;

  /// Gemini said it could not read every letter of the name for sure.
  final bool unclear;

  /// Read on the phone by ML Kit (no diacritics, digit/letter mix-ups), not by Gemini.
  final bool onDevice;

  /// Why [confidence] is not 100% ([scoreOcrDrug]), before the dictionary check on S22.
  final List<String> reasons;

  OcrDrug({
    required this.name,
    required this.dosage,
    required this.instructions,
    required this.confidence,
    required this.isLowConfidence,
    this.durationDays,
    this.durationInferred = false,
    this.quantity,
    this.quantityUnit = '',
    this.unclear = false,
    this.onDevice = false,
    this.reasons = const [],
  });

  num? get tabletsPerDay => _tabletsPerDay(dosage, instructions);

  /// The same row under another name, e.g. the dictionary spelling the user picked on S22.
  OcrDrug withName(String value) => OcrDrug(
        name: value,
        dosage: dosage,
        instructions: instructions,
        confidence: 1, // S22 scores the new name again
        isLowConfidence: false,
        durationDays: durationDays,
        quantity: quantity,
        quantityUnit: quantityUnit,
        durationInferred: durationInferred,
        unclear: false, // the name now comes from the dictionary, not from the photo
        onDevice: onDevice,
      );

  factory OcrDrug.fromJson(Map<String, dynamic> json) {
    return OcrDrug(
      name: json['name'] as String? ?? '',
      dosage: json['dosage'] as String? ?? '',
      instructions: json['instructions'] as String? ?? '',
      confidence: (json['confidence'] as num?)?.toDouble() ?? 1.0,
      isLowConfidence: json['isLowConfidence'] as bool? ?? false,
      durationDays: json['durationDays'] as int?,
      durationInferred: json['durationInferred'] == true,
      quantity: json['quantity'] as num?,
      quantityUnit: json['quantityUnit'] as String? ?? '',
      unclear: json['unclear'] as bool? ?? false,
    );
  }
}

/// Số ngày uống trong một dòng đơn thuốc (DFOI-280): "x 7 ngày", "uống trong 2 tuần",
/// "1 tháng", "Số ngày: 10". Không đọc ra (hoặc ngoài 1–365) thì null, không đoán.
/// "2 lần/ngày", "ngày uống 2 lần" là số lần, không phải số ngày; "21 tháng 10" là ngày tháng.
/// Chấp nhận cả chữ mất dấu ("7 ngay") — ML Kit hay đọc rớt dấu.
int? parseDurationDays(String text) {
  final t = text.toLowerCase();
  final labelled = RegExp(r'số\s*ngày[^\d\n]{0,12}(\d{1,3})').firstMatch(t);
  if (labelled != null) return _inRange(int.parse(labelled.group(1)!));
  final m = RegExp(r'(?<!\d)(\d{1,3})\s*(ngày|ngay|tuần|tuan|tháng|thang)(?!\s*\d)').firstMatch(t);
  if (m == null) return null;
  final n = int.parse(m.group(1)!);
  return _inRange(switch (m.group(2)) {
    'tuần' || 'tuan' => n * 7,
    'tháng' || 'thang' => n * 30,
    _ => n,
  });
}

int? _inRange(int days) => days >= 1 && days <= 365 ? days : null;

final _dailyFrequency = RegExp(
    r'\bngay\D{0,10}?(\d+)\s*lan\b|\b(\d+)\s*lan\s*(?:/|mot|moi|trong)?\s*ngay\b');
final _period = RegExp(r'\b(?:sang|trua|chieu|toi(?!\s*da))\b');
const _amountPattern = r'\d+(?:[.,]\d+)?';
final _tabletDose = RegExp('^($_amountPattern)\\s*(?:vien|v)\$');
final _dailyTabletTotal = RegExp(
    '\\bmoi ngay\\s*(?:uong\\s+)?($_amountPattern)\\s*vien\\b|'
    '(?<![\\d/.,])\\b($_amountPattern)\\s*vien\\s*(?:/\\s*|moi\\s+)ngay\\b');
final _periodDose = RegExp('^\\s*[:=]?\\s*($_amountPattern)(?![\\d.,]*\\d|\\s*[/:%])'
    r'(?:\s*(?:vien|v)\b|(?=\s*(?:[;,·)]|(?:truoc|sau) an\b|$)))');
final _quantityLine = RegExp(r'^(?:sl|so luong)\s*[:.]?\s*\d');

int? _frequencyOf(String folded) {
  final frequencies = _dailyFrequency.allMatches(folded)
      .map((m) => int.parse(m[1] ?? m[2]!))
      .toSet();
  return frequencies.length == 1 ? frequencies.single : null;
}

List<num> _periodDoses(String folded) {
  final periods = _period.allMatches(folded).toList();
  final doses = <num>[];
  for (var i = 0; i < periods.length; i++) {
    final end = i + 1 < periods.length ? periods[i + 1].start : folded.length;
    final match = _periodDose.firstMatch(folded.substring(periods[i].end, end));
    if (match != null) doses.add(num.parse(match[1]!.replaceAll(',', '.')));
  }
  return doses;
}

num? _tabletsPerDay(String dosage, String instructions) {
  final t = foldVietnamese(instructions);
  if (RegExp(r'\b(?:khi can|neu|cach ngay|ngay chan|ngay le|luan phien|tuan|giam lieu|tang lieu|toi da)\b').hasMatch(t) ||
      RegExp(r'\d\s*(?:-|–|den)\s*\d').hasMatch(t)) {
    return null;
  }
  final totals = _dailyTabletTotal.allMatches(t)
      .map((m) => num.parse((m[1] ?? m[2]!).replaceAll(',', '.')))
      .toSet();
  if (totals.length > 1 || totals.contains(0)) return null;
  final total = totals.singleOrNull;
  final dose = _tabletDose.firstMatch(foldVietnamese(dosage));
  if (dose == null && dosage.isNotEmpty) return null;
  final amount = dose == null ? null : num.parse(dose[1]!.replaceAll(',', '.'));
  final periods = _period.allMatches(t).map((m) => m[0]!).toSet();
  final doses = _periodDoses(t);
  final frequency = _frequencyOf(t);
  if (frequency == null && _dailyFrequency.hasMatch(t)) return null;
  if (periods.isNotEmpty && frequency != null && frequency != periods.length) return null;
  if (doses.toSet().length > 1 || (amount != null && doses.any((value) => value != amount))) {
    return null;
  }
  final count = frequency ?? (periods.isEmpty ? null : periods.length);
  if (amount == 0 || count == 0) return null;
  final calculated = amount == null || count == null ? null : amount * count;
  if (total != null && calculated != null && (calculated - total).abs() >= 1e-9) return null;
  return total ?? calculated;
}

/// Lịch uống trong dòng hướng dẫn của đơn, dạng tham số của S19: "ngày 2 lần" / "2 lần/ngày" →
/// `doses_per_day`, "buổi tối" → bữa tối, "sau ăn" → `meal_timing`. Không đọc ra thì bỏ khoá đó
/// cho S19 dùng mặc định. Bữa chỉ dùng khi khớp số lần ("ngày 2 lần, buổi tối" là đơn tự mâu thuẫn).
Map<String, dynamic> ocrScheduleArgs(String instructions) {
  final t = foldVietnamese(instructions);
  final n = _frequencyOf(t);
  final periods = _period.allMatches(t).map((m) => m[0]!).toSet();
  final customTime = periods.contains('chieu');
  final meals = [
    if (RegExp(r'\bsang\b').hasMatch(t)) Meal.breakfast,
    if (RegExp(r'\btrua\b').hasMatch(t)) Meal.lunch,
    if (RegExp(r'\btoi\b(?!\s*da)').hasMatch(t)) Meal.dinner, // "tối đa 4 viên" không phải bữa tối
  ];
  final timing = RegExp(r'truoc (khi )?(an|bua)').hasMatch(t)
      ? 'Trước ăn'
      : RegExp(r'sau (khi )?(an|bua)').hasMatch(t)
          ? 'Sau ăn'
          : RegExp(r'trong (khi )?(an|bua)').hasMatch(t)
              ? 'Trong khi ăn'
              : RegExp(r'di ngu').hasMatch(t)
                  ? 'Trước khi ngủ'
                  : null;
  return {
    if (n != null && n >= 1) 'doses_per_day': n
    else if (customTime) 'doses_per_day': periods.length,
    if (customTime) 'schedule_mode': 'CUSTOM'
    else if (meals.isNotEmpty && (n == null || n == meals.length)) ...{
      'schedule_mode': 'MEAL',
      'alarm_meals': [for (final meal in meals) meal.code],
    },
    'meal_timing': ?timing,
  };
}

class OcrResult {
  final List<OcrDrug> drugs;
  final String sourceInfo;
  final String rawText;

  OcrResult({
    required this.drugs,
    required this.sourceInfo,
    required this.rawText,
  });
}

// Hàm lượng ngay sau số: "500mg", "5 mg", "100UI/ml", "0,5%". Không có chữ/số liền sau đơn vị,
// nên giờ "10g30" không phải hàm lượng. "viên" là số lượng, không phải hàm lượng.
final _strength = RegExp(r'\d+(?:[.,]\d+)?\s*(?:mg|mcg|µg|ml|g|ui|iu|%)(?![a-zà-ỹ\d])');

/// DFOI-496: hàm lượng ghi trong tên thuốc ("Amoxicillin 500mg" → "500mg"), null khi không có.
String? ocrStrength(String name) => _strength.firstMatch(name.toLowerCase())?[0];
// Sau số thứ tự, những chữ này mở đầu dòng hướng dẫn hoặc số lượng ("2 lần…", "20 Viên Uống"),
// không phải tên thuốc. Có cả chữ mất dấu (ML Kit hay đọc rớt dấu).
final _notDrugStart = RegExp(
    r'^(?:sáng|sang|trưa|trua|chiều|chieu|tối|toi|ngày|ngay|uống|uong|mỗi|moi|lần|lan|sau|trước|truoc|khi|ngậm|tiêm|bôi|nhỏ|xịt|tái khám'
    r'|viên|vien|hộp|hop|chai|lọ|lo|gói|goi|ống|ong|tuýp|vỉ)(?=[\s,.:;/]|$)');
// Dòng hướng dẫn đi kèm thuốc phía trên.
final _instructionWord = RegExp(r'uống|uong|sáng|sang|trưa|trua|chiều|chieu|tối|toi|lần|ngày|ngay|ăn|viên|vien|gói|giọt|ngủ');
// Hết phần thuốc: lời dặn, địa chỉ, chẩn đoán, chữ ký… không gắn vào thuốc phía trên.
final _sectionEnd = RegExp(r'lời dặn|loi dan|địa chỉ|dia chi|liên hệ|chẩn đoán|tái khám|bác sĩ|bac si|^\*');
// Số thứ tự "1." "2)" — hoặc "2 " khi OCR mất dấu chấm — rồi tới chữ.
final _numbered = RegExp(r'^\s*\d{1,2}\s*(?:[.)]\s*|\s+)(?=[^\d\s])');
final _bullet = RegExp(r'^\s*(?:\d{1,2}\s*[.)]\s*|\d{1,2}\s+(?=[^\d\s])|[-•*]\s*)');
// Số lượng ở cuối dòng thuốc: "x 30 viên", "SL: 60 viên", "20 Viên Uống", "2 Hộp", "1 Chai".
final _quantity = RegExp(
    r'(?:\s+(?:x|sl|số lượng)\s*[:.]?\s*\d.*|\s+\d+\s*(?:viên|vien|hộp|hop|chai|lọ|gói|goi|ống|ong|tuýp|vỉ)(?![a-zà-ỹ]).*)$',
    caseSensitive: false);
// Liều mỗi lần: "1 viên", "1/2 viên", "10 ml", "1v x 2 lần". "I Viên" là "1 Viên" đọc nhầm.
final _perTime = RegExp(r'(\d+(?:[.,/]\d+)?|[il])\s*(viên|vien|v|gói|goi|ống|ong|giọt|giot|ml|ui)(?![a-zà-ỹ])');
const _unitAccents = {'vien': 'viên', 'v': 'viên', 'goi': 'gói', 'ong': 'ống', 'giot': 'giọt', 'ui': 'UI'};
// Token có chữ số lẫn chữ hay bị đọc nhầm thành chữ số: "S0" → "50", "1O" → "10", "I5" → "15".
final _digitLike = RegExp(r'(?<![A-Za-zÀ-ỹ])(?=[0-9SOIl]*\d)[0-9SOIl]{2,4}(?![A-Za-zÀ-ỹ])');
String _fixDigits(String s) => s.replaceAllMapped(_digitLike, (m) => m[0]!
    .replaceAll('S', '5').replaceAll('O', '0').replaceAll('I', '1').replaceAll('l', '1'));

/// Chữ ML Kit theo đúng hàng của toa: ML Kit trả theo khối/cột, nên bảng hai cột ("20 Viên Uống",
/// "10 ngày" ở cột phải) bị tách khỏi dòng thuốc. Gom các dòng có tâm gần nhau theo chiều dọc
/// thành một hàng, trong hàng xếp trái → phải.
String joinRows(List<({String text, Rect box})> lines) {
  if (lines.isEmpty) return '';
  final sorted = [...lines]..sort((a, b) => a.box.center.dy.compareTo(b.box.center.dy));
  final heights = [for (final l in sorted) l.box.height]..sort();
  final tolerance = heights[heights.length ~/ 2] * 0.6;
  final rows = <List<({String text, Rect box})>>[];
  for (final l in sorted) {
    if (rows.isNotEmpty && (l.box.center.dy - rows.last.first.box.center.dy).abs() <= tolerance) {
      rows.last.add(l);
    } else {
      rows.add([l]);
    }
  }
  return [
    for (final row in rows) ([...row]..sort((a, b) => a.box.left.compareTo(b.box.left))).map((l) => l.text).join(' '),
  ].join('\n');
}

/// Bữa ăn của S19 ([S19.mealOptions]) đọc từ dòng hướng dẫn; không thấy thì null, không đoán.
String? mealTimingOf(String text) {
  final t = text.toLowerCase();
  if (RegExp(r'trước (khi )?ngủ|truoc (khi )?ngu').hasMatch(t)) return 'Trước khi ngủ';
  if (RegExp(r'sau (khi )?ăn|sau (khi )?an\b').hasMatch(t)) return 'Sau ăn';
  if (RegExp(r'trước (khi )?ăn|truoc (khi )?an\b').hasMatch(t)) return 'Trước ăn';
  if (RegExp(r'trong (khi )?ăn|trong bữa').hasMatch(t)) return 'Trong khi ăn';
  return null;
}

/// Tách chữ OCR của một toa thuốc thành từng thuốc. Dòng thuốc là dòng đánh số hoặc có hàm lượng,
/// và không mở đầu bằng hướng dẫn/số lượng; tối đa hai dòng hướng dẫn ngay dưới thuộc về thuốc đó.
/// Kết quả chỉ là bản nháp: S22 bắt người dùng mở từng thuốc ở S19 để sửa trước khi lưu.
List<OcrDrug> parsePrescription(String text) {
  final lines = [for (final l in text.split('\n')) if (l.trim().isNotEmpty) l.trim()];
  bool isDrug(String l) {
    final lower = l.replaceFirst(_bullet, '').toLowerCase();
    if (_notDrugStart.hasMatch(lower) || _sectionEnd.hasMatch(lower)) return false;
    return _numbered.hasMatch(l) || _strength.hasMatch(lower);
  }

  final drugs = <OcrDrug>[];
  for (var i = 0; i < lines.length; i++) {
    if (!isDrug(lines[i])) continue;
    final notes = <String>[];
    for (var j = i + 1; j < lines.length && notes.length < 2 && !isDrug(lines[j]); j++) {
      final lower = lines[j].toLowerCase();
      if (_sectionEnd.hasMatch(lower)) break;
      if (_instructionWord.hasMatch(lower)) notes.add(lines[j]);
    }
    final row = lines[i].replaceFirst(_bullet, '');
    final quantityText = _quantity.firstMatch(row)?[0] ??
        notes.where((line) => _quantityLine.hasMatch(foldVietnamese(line))).firstOrNull ?? '';
    final qty = parseQuantity(quantityText);
    final quantity = qty != null && const {'', 'vien'}.contains(foldVietnamese(qty.unit)) ? qty.amount : null;
    final instructions = notes.where((line) => !_quantityLine.hasMatch(foldVietnamese(line))).join(' · ');
    final name = _fixDigits(row.replaceFirst(_quantity, '').trim());
    // Tổng mỗi ngày đứng riêng không phải liều mỗi lần.
    final folded = foldVietnamese(instructions);
    final doseText = _dailyTabletTotal.hasMatch(folded)
        ? folded.replaceAll(_dailyTabletTotal, '')
        : instructions.toLowerCase();
    final per = _perTime.firstMatch(doseText);
    final amount = per == null ? null : (per[1] == 'i' || per[1] == 'l' ? '1' : per[1]);
    final periodDoses = quantity != null && per == null
        ? _periodDoses(folded)
        : const <num>[];
    final uniformDose = periodDoses.toSet().singleOrNull;
    final dosage = per != null
        ? '$amount ${_unitAccents[per[2]] ?? per[2]}'
        : uniformDose != null && periodDoses.length == _period.allMatches(folded).length
            ? '$uniformDose viên'
            : '';
    final duration = parseDurationDays('${lines[i]}\n${notes.join('\n')}');
    final daily = quantity == null || duration != null ? null : _tabletsPerDay(dosage, instructions);
    final ratio = quantity == null || daily == null ? null : quantity / daily;
    final inferred = ratio != null && ratio.isFinite && (ratio - ratio.round()).abs() < 1e-9
        ? _inRange(ratio.round())
        : null;
    drugs.add(_draft(name, dosage, instructions, duration ?? inferred, durationInferred: inferred != null,
        quantity: qty?.amount, quantityUnit: qty?.unit ?? '', onDevice: true));
  }
  // Không thấy dòng thuốc nào thì trả rỗng: S21 hiện màn dự phòng (DFOI-313), không bịa một "thuốc".
  return drugs;
}

/// Vì sao không đọc được toa (DFOI-313): S21 hiện một câu riêng cho từng loại, kèm mã.
enum OcrFailure implements Exception {
  unreadable('Không đọc được chữ nào trên ảnh — ảnh có thể bị mờ, loá, quá tối hoặc bị cắt. (OCR_001)'),
  noDrugs('Đọc được chữ nhưng không thấy dòng thuốc nào — ảnh có thể không phải đơn thuốc, '
      'hoặc mẫu đơn này chưa được hỗ trợ. (OCR_002)'),
  service('Chưa xử lý được ảnh lúc này: lỗi đọc ảnh hoặc mất mạng. (OCR_003)');

  final String message;
  const OcrFailure(this.message);
}

/// Total quantity at the end of a drug line: "x 30 viên" → 30 viên, "SL: 9" → 9, "20 Viên Uống" → 20 viên.
/// "2 Hộp" is a quantity too, but not in doses: S22 only checks the course when the unit is the dose's.
({num amount, String unit})? parseQuantity(String text) {
  final m = RegExp(r'(\d+(?:[.,]\d+)?)\s*(viên|vien|hộp|hop|chai|lọ|gói|goi|ống|ong|tuýp|vỉ)?', caseSensitive: false)
      .firstMatch(text);
  if (m == null) return null;
  final n = num.tryParse(m[1]!.replaceAll(',', '.'));
  if (n == null || n <= 0 || n > 1000) return null;
  final unit = (m[2] ?? '').toLowerCase();
  return (amount: n, unit: _unitAccents[unit] ?? const {'hop': 'hộp', 'lo': 'lọ'}[unit] ?? unit);
}

/// A draft row with a computed confidence ([scoreOcrDrug]): the dictionary check comes later, on S22.
OcrDrug _draft(String name, String dosage, String instructions, int? durationDays,
    {num? quantity, String quantityUnit = '', bool unclear = false, bool onDevice = false,
    bool durationInferred = false}) {
  final raw = OcrDrug(
    name: name,
    dosage: dosage,
    instructions: instructions,
    confidence: 1,
    isLowConfidence: false,
    durationDays: durationDays,
    quantity: quantity,
    quantityUnit: quantityUnit,
    unclear: unclear,
    onDevice: onDevice,
  );
  final score = scoreOcrDrug(raw);
  return OcrDrug(
    name: name,
    dosage: dosage,
    instructions: instructions,
    confidence: score.value,
    isLowConfidence: score.low,
    durationDays: durationDays,
    durationInferred: durationInferred,
    quantity: quantity,
    quantityUnit: quantityUnit,
    unclear: unclear,
    onDevice: onDevice,
    reasons: score.reasons,
  );
}

/// Đọc chữ ngay trên máy bằng ML Kit (không gửi ảnh đi đâu), rồi [parsePrescription].
Future<OcrResult> _onDevice(File imageFile) async {
  final textRecognizer = TextRecognizer(script: TextRecognitionScript.latin);
  try {
    final recognized = await textRecognizer.processImage(InputImage.fromFile(imageFile));
    final text = joinRows([
      for (final block in recognized.blocks)
        for (final line in block.lines) (text: line.text, box: line.boundingBox),
    ]);
    return OcrResult(drugs: parsePrescription(text), sourceInfo: 'Đọc chữ trên máy (ML Kit)', rawText: text);
  } finally {
    await textRecognizer.close();
  }
}

/// DFOI-41: Gemini trên BE (`POST /ai/prescription-ocr`, BE giữ key) đọc ảnh trước — ML Kit
/// rớt dấu tiếng Việt và đọc nhầm số ("S0", "I Viên"). Lỗi gì, mất mạng hay chưa đăng nhập thì
/// đọc trên máy bằng ML Kit. Kết quả nào cũng chỉ là bản nháp: S22 mở từng thuốc ở S19 để duyệt.
class OcrService {
  final http.Client _client;
  final String _baseUrl;
  final FutureOr<String?> Function() _accessToken;
  final Future<OcrResult> Function(File) _fallback;

  /// Render ngủ dậy mất ~30 s.
  final Duration timeout;

  OcrService({
    http.Client? client,
    String baseUrl = aiBackendUrl,
    FutureOr<String?> Function()? accessToken,
    Future<OcrResult> Function(File)? onDevice,
    this.timeout = const Duration(seconds: 45),
  })  : _client = client ?? SessionGuardClient(),
        _baseUrl = baseUrl.trim().replaceAll(RegExp(r'/+$'), ''),
        _accessToken = accessToken ??
            (() => Backend.ready ? Backend.auth.currentSession?.accessToken : null),
        _fallback = onDevice ?? _onDevice;

  /// Có ít nhất một thuốc thì trả về (S22 đánh dấu dòng thiếu liều). Không thì ném [OcrFailure].
  Future<OcrResult> analyzePrescription(File imageFile) async {
    var answered = false;
    try {
      final result = await _fromBackend(imageFile);
      if (result.drugs.isNotEmpty) return _addLocalDurations(result, imageFile);
      // Gemini đọc được ảnh mà không thấy thuốc: tin nó. ML Kit chỉ còn để biết ảnh có chữ không.
      answered = true;
    } catch (_) {}
    final OcrResult local;
    try {
      local = await _fallback(imageFile);
    } catch (_) {
      throw OcrFailure.service;
    }
    if (!answered && local.drugs.isNotEmpty) return local;
    if (local.rawText.trim().isEmpty) throw OcrFailure.unreadable;
    // Có chữ mà không ra thuốc (hoá đơn, mặt người có chữ trên áo…): không phải đơn thuốc, kể cả khi
    // máy chủ không trả lời — báo lỗi máy chủ ở đây chỉ làm người dùng hiểu sai.
    throw OcrFailure.noDrugs;
  }

  /// The server supplies the dose and instructions, while ML Kit can also read the quantity column.
  Future<OcrResult> _addLocalDurations(OcrResult result, File imageFile) async {
    if (!result.drugs.any((d) => d.durationDays == null && d.quantity == null && d.tabletsPerDay != null)) {
      return result;
    }
    final OcrResult local;
    try {
      local = await _fallback(imageFile).timeout(timeout);
    } catch (_) {
      return result;
    }
    String key(OcrDrug d) => foldVietnamese(d.name)
        .replaceAllMapped(RegExp(r'(\d),(\d)'), (m) => '${m[1]}.${m[2]}')
        .replaceAll(RegExp(r'[^a-z0-9.%/+]+'), '');
    OcrDrug merge(OcrDrug drug) {
      if (drug.durationDays != null || drug.quantity != null) return drug;
      final matches = local.drugs.where((d) => key(d) == key(drug)).toList();
      if (matches.length != 1) return drug;
      final match = matches.single;
      final daily = drug.tabletsPerDay;
      if (daily == null || !match.durationInferred || daily != match.tabletsPerDay) {
        return drug;
      }
      return _draft(drug.name, drug.dosage, drug.instructions, match.durationDays, durationInferred: true,
          quantity: match.quantity, quantityUnit: match.quantityUnit, unclear: drug.unclear);
    }
    return OcrResult(
      drugs: result.drugs.map(merge).toList(),
      sourceInfo: result.sourceInfo,
      rawText: result.rawText,
    );
  }

  Future<OcrResult> _fromBackend(File imageFile) async {
    final token = await _accessToken();
    if (token == null || token.isEmpty) throw StateError('no session');
    final request = http.MultipartRequest('POST', Uri.parse('$_baseUrl/ai/prescription-ocr'))
      ..headers['Authorization'] = 'Bearer $token'
      ..files.add(await http.MultipartFile.fromPath('image', imageFile.path));
    final res = await _client.send(request).then(http.Response.fromStream).timeout(timeout);
    if (res.statusCode != 200) throw http.ClientException('HTTP ${res.statusCode}');
    // bodyBytes chứ không phải body: không có charset thì `http` đọc latin1.
    final body = utf8.decode(res.bodyBytes);
    final drugs = [
      for (final d in (jsonDecode(body) as Map<String, dynamic>)['drugs'] as List)
        if (d is Map<String, dynamic> && d['name'] is String && (d['name'] as String).trim().isNotEmpty) _fromGemini(d),
    ];
    return OcrResult(drugs: drugs, sourceInfo: '', rawText: body);
  }

  static OcrDrug _fromGemini(Map<String, dynamic> d) {
    String text(String key) => d[key] is String ? (d[key] as String).trim() : '';
    final name = text('name');
    final strength = text('strength');
    final qty = d['quantity'] is num && (d['quantity'] as num) > 0 ? d['quantity'] as num : null;
    return _draft(
      strength.isEmpty || name.contains(strength) ? name : '$name $strength',
      text('perTime'),
      text('instructions'),
      d['durationDays'] is int ? d['durationDays'] as int : null,
      quantity: qty == null ? null : (qty == qty.roundToDouble() ? qty.toInt() : qty),
      quantityUnit: qty == null ? '' : text('quantityUnit').toLowerCase(),
      unclear: d['unclear'] == true,
    );
  }
}
