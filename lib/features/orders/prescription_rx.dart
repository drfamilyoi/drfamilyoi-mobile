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

/// Ô nhập cho một [Rx]; [value] đọc lại, [error] nói ô nào sai.
class RxControllers {
  RxControllers(Rx rx)
    : uncertain = rx.uncertain,
      strength = TextEditingController(text: rx.strength ?? ''),
      dose = TextEditingController(text: rx.dose == null ? '' : fmtQty(rx.dose!)),
      doseUnit = TextEditingController(text: rx.doseUnit ?? ''),
      timesPerDay = TextEditingController(text: rx.timesPerDay?.toString() ?? ''),
      days = TextEditingController(text: rx.days?.toString() ?? ''),
      quantity = TextEditingController(text: rx.quantity == null ? '' : fmtQty(rx.quantity!)),
      quantityUnit = TextEditingController(text: rx.quantityUnit ?? ''),
      instructions = TextEditingController(text: rx.instructions ?? '');

  final bool uncertain;
  final TextEditingController strength, dose, doseUnit, timesPerDay, days, quantity, quantityUnit, instructions;

  List<TextEditingController> get _all =>
      [strength, dose, doseUnit, timesPerDay, days, quantity, quantityUnit, instructions];

  late final Listenable listenable = Listenable.merge(_all);

  static String? _text(TextEditingController c) {
    final t = c.text.trim();
    return t.isEmpty ? null : t;
  }

  Rx get value => Rx(
    strength: _text(strength),
    dose: parseQty(dose.text),
    doseUnit: _text(doseUnit),
    timesPerDay: int.tryParse(timesPerDay.text.trim()),
    days: int.tryParse(days.text.trim()),
    quantity: parseQty(quantity.text),
    quantityUnit: _text(quantityUnit),
    instructions: _text(instructions),
    uncertain: uncertain,
  );

  String? get error {
    for (final (c, label) in [(dose, 'liều mỗi lần'), (quantity, 'số lượng')]) {
      if (c.text.trim().isNotEmpty && parseQty(c.text) == null) return 'Nhập số cho $label.';
    }
    for (final (c, label) in [(timesPerDay, 'số lần mỗi ngày'), (days, 'số ngày dùng')]) {
      if (c.text.trim().isNotEmpty && int.tryParse(c.text.trim()) == null) {
        return 'Nhập số nguyên cho $label.';
      }
    }
    return value.error;
  }

  void dispose() {
    for (final c in _all) {
      c.dispose();
    }
  }
}

/// Các ô của [RxControllers], khoá `<keyPrefix>-strength|dose|dose-unit|times|days|quantity|quantity-unit|instructions|error`.
class RxFieldsEditor extends StatelessWidget {
  const RxFieldsEditor({super.key, required this.rx, required this.keyPrefix, this.enabled = true});

  final RxControllers rx;
  final String keyPrefix;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    Widget field(TextEditingController c, String name, String label,
            {int max = 20, TextInputType? keyboard, int lines = 1}) =>
        TextField(
          key: ValueKey('$keyPrefix-$name'),
          controller: c,
          enabled: enabled,
          maxLength: max,
          minLines: 1,
          maxLines: lines,
          keyboardType: keyboard,
          decoration: InputDecoration(labelText: label, counterText: ''),
        );
    Widget pair(Widget a, Widget b) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [Expanded(flex: 3, child: a), const SizedBox(width: 12), Expanded(flex: 2, child: b)],
    );
    const decimal = TextInputType.numberWithOptions(decimal: true);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        field(rx.strength, 'strength', 'Hàm lượng', max: 50),
        const SizedBox(height: 12),
        pair(field(rx.dose, 'dose', 'Liều mỗi lần', max: 8, keyboard: decimal),
            field(rx.doseUnit, 'dose-unit', 'Đơn vị')),
        const SizedBox(height: 12),
        pair(field(rx.timesPerDay, 'times', 'Số lần mỗi ngày', max: 2, keyboard: TextInputType.number),
            field(rx.days, 'days', 'Số ngày', max: 3, keyboard: TextInputType.number)),
        const SizedBox(height: 12),
        pair(field(rx.quantity, 'quantity', 'Số lượng', max: 8, keyboard: decimal),
            field(rx.quantityUnit, 'quantity-unit', 'Đơn vị')),
        const SizedBox(height: 12),
        field(rx.instructions, 'instructions', 'Cách dùng', max: 300, lines: 4),
        ListenableBuilder(
          listenable: rx.listenable,
          builder: (_, _) => switch (rx.error) {
            final e? => Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(e, key: ValueKey('$keyPrefix-error'), style: serif(13, color: T.red)),
            ),
            null => const SizedBox.shrink(),
          },
        ),
      ],
    );
  }
}

/// Liều của một dòng, mỗi trường một hàng có nhãn. [original] khác null = dược sĩ đã chỉnh (DFOI-497).
class RxFacts extends StatelessWidget {
  const RxFacts(this.rx, {super.key, this.original, this.reason, this.flagUncertain = true});

  final Rx rx;
  final Rx? original;
  final String? reason;

  /// Hiện cờ "máy đọc chưa chắc"; tắt sau khi dược sĩ đã xem toa.
  final bool flagUncertain;

  @override
  Widget build(BuildContext context) {
    final before = original;
    final note = reason?.trim();
    final firstDose = before != null && before.isEmpty;
    final changes = before == null || firstDose ? const <(String, String, String)>[] : rxChanges(before, rx);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (flagUncertain && rx.uncertain)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.warning_amber_rounded, size: 18, color: T.amber),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Máy đọc chưa chắc chắn. Đối chiếu với ảnh toa.',
                    key: const ValueKey('rx-uncertain'),
                    style: serif(13, color: T.amber),
                  ),
                ),
              ],
            ),
          ),
        for (final (label, value) in rx.facts)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 2, child: Text(label, style: serif(13, color: T.n700))),
                const SizedBox(width: 8),
                Expanded(flex: 3, child: Text(value, style: serif(14, weight: FontWeight.w600))),
              ],
            ),
          ),
        if (firstDose || changes.isNotEmpty)
          Container(
            key: const ValueKey('rx-changes'),
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: T.amberTint, borderRadius: BorderRadius.circular(8)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 184: dược sĩ sửa cho khớp toa không kèm lý do; trước 184 là "chỉnh liều" kèm lý do.
                Text(firstDose ? 'Dược sĩ ghi liều dùng' : note == null || note.isEmpty ? 'Dược sĩ đã sửa theo toa' : 'Dược sĩ đã chỉnh liều',
                    style: serif(14, weight: FontWeight.w700, color: T.amber)),
                for (final (label, from, to) in changes)
                  Text('$label: $from → $to', style: serif(13, color: T.ink)),
                if (note != null && note.isNotEmpty)
                  Text(firstDose ? 'Ghi chú: $note' : 'Lý do: $note', style: serif(13, color: T.ink)),
              ],
            ),
          ),
      ],
    );
  }
}
