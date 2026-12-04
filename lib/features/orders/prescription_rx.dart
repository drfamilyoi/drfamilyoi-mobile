import 'dart:convert';

import 'package:flutter/material.dart';

import '../../prototype/design.dart';
import '../rx/medication_tasks.dart' show fmtQty, parseQty;
import '../rx/ocr_service.dart' show OcrDrug, ocrScheduleArgs, ocrStrength;

/// DFOI-496: liều ghi trên toa, mỗi trường một ô. Null = toa không ghi hoặc máy không đọc ra;
/// không bao giờ điền giá trị đoán. Cùng dạng với khoá `rx` của một dòng toa (migration 180) và
/// `order_items.rx` (182). Luật phía máy chủ: `private.prescription_rx_ok` — giữ hai bên giống nhau.
class Rx {
  const Rx({
    this.strength,
    this.dose,
    this.doseUnit,
    this.timesPerDay,
    this.days,
    this.quantity,
    this.quantityUnit,
    this.instructions,
    this.uncertain = false,
  });

  final String? strength, doseUnit, quantityUnit, instructions;
  final num? dose, quantity;
  final int? timesPerDay, days;

  /// OCR không chắc: độ tin cậy thấp, Gemini báo tên mờ, hoặc đọc trên máy bằng ML Kit.
  final bool uncertain;

  static const maxDose = 100, maxTimesPerDay = 12, maxDays = 365, maxQuantity = 1000;
  static final _dose = RegExp(r'^(\d+(?:[.,]\d+)?)\s*([^\d\s/]+)?$');

  factory Rx.fromJson(Map<String, dynamic> j) => Rx(
    strength: j['strength'] as String?,
    dose: j['dose'] as num?,
    doseUnit: j['doseUnit'] as String?,
    timesPerDay: (j['timesPerDay'] as num?)?.toInt(),
    days: (j['days'] as num?)?.toInt(),
    quantity: j['quantity'] as num?,
    quantityUnit: j['quantityUnit'] as String?,
    instructions: j['instructions'] as String?,
    uncertain: j['uncertain'] == true,
  );

  static Rx? tryParse(Object? json) =>
      json is Map ? Rx.fromJson(Map<String, dynamic>.from(json)) : null;

  factory Rx.fromOcr(OcrDrug d) {
    String? text(String value, int max) {
      final t = value.trim();
      if (t.isEmpty) return null;
      return t.length <= max ? t : t.substring(0, max);
    }

    final doseMatch = _dose.firstMatch(d.dosage.trim());
    final amount = doseMatch == null ? null : parseQty(doseMatch[1]!);
    final hasDose = amount != null && amount > 0 && amount <= maxDose;
    final times = ocrScheduleArgs(d.instructions)['doses_per_day'];
    final days = d.durationInferred ? null : d.durationDays;
    final quantity = d.quantity;
    final hasQuantity = quantity != null && quantity > 0 && quantity <= maxQuantity;
    return Rx(
      strength: text(ocrStrength(d.name) ?? '', 50),
      dose: hasDose ? amount : null,
      doseUnit: hasDose ? text(doseMatch![2] ?? '', 20) : null,
      timesPerDay: times is int && times >= 1 && times <= maxTimesPerDay ? times : null,
      days: days != null && days >= 1 && days <= maxDays ? days : null,
      quantity: hasQuantity ? quantity : null,
      quantityUnit: hasQuantity ? text(d.quantityUnit, 20) : null,
      instructions: text(d.instructions, 300),
      uncertain: d.isLowConfidence || d.unclear || d.onDevice,
    );
  }

  Map<String, Object> toJson() => {
    'strength': ?strength,
    'dose': ?dose,
    'doseUnit': ?doseUnit,
    'timesPerDay': ?timesPerDay,
    'days': ?days,
    'quantity': ?quantity,
    'quantityUnit': ?quantityUnit,
    'instructions': ?instructions,
    if (uncertain) 'uncertain': true,
  };

  /// Không có trường nào để hiện (cờ [uncertain] không tính).
  bool get isEmpty => facts.isEmpty;

  /// Lỗi đầu tiên, null khi hợp lệ.
  String? get error {
    if (dose case final v? when v <= 0 || v > maxDose) {
      return 'Liều mỗi lần phải lớn hơn 0 và không quá $maxDose.';
    }
    if (timesPerDay case final v? when v < 1 || v > maxTimesPerDay) {
      return 'Số lần mỗi ngày từ 1 đến $maxTimesPerDay.';
    }
    if (days case final v? when v < 1 || v > maxDays) {
      return 'Số ngày dùng từ 1 đến $maxDays.';
    }
    if (quantity case final v? when v <= 0 || v > maxQuantity) {
      return 'Số lượng phải lớn hơn 0 và không quá $maxQuantity.';
    }
    return null;
  }

  /// (nhãn, giá trị) — mỗi trường một hàng, không nối bằng "·".
  List<(String, String)> get facts => [
    if (strength case final v?) ('Hàm lượng', v),
    if (dose case final v?) ('Liều mỗi lần', [fmtQty(v), ?doseUnit].join(' ')),
    if (timesPerDay case final v?) ('Số lần mỗi ngày', '$v lần'),
    if (days case final v?) ('Số ngày dùng', '$v ngày'),
    if (quantity case final v?) ('Số lượng', [fmtQty(v), ?quantityUnit].join(' ')),
    if (instructions case final v?) ('Cách dùng', v),
  ];

  /// Một dòng cho khoá `details` (app cũ chỉ đọc khoá này).
  String get summary => facts.map((f) => '${f.$1}: ${f.$2}').join('. ');

  String get _key => jsonEncode(toJson());

  @override
  bool operator ==(Object other) => other is Rx && other._key == _key;

  @override
  int get hashCode => _key.hashCode;
}

const _rxLabels = ['Hàm lượng', 'Liều mỗi lần', 'Số lần mỗi ngày', 'Số ngày dùng', 'Số lượng', 'Cách dùng'];

/// DFOI-497: các hàng dược sĩ đã đổi, (nhãn, trước, sau); "—" khi một bên trống.
List<(String, String, String)> rxChanges(Rx before, Rx after) {
  final a = {for (final f in before.facts) f.$1: f.$2};
  final b = {for (final f in after.facts) f.$1: f.$2};
  return [
    for (final label in _rxLabels)
      if (a[label] != b[label]) (label, a[label] ?? '—', b[label] ?? '—'),
  ];
}
