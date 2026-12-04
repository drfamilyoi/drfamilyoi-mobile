import 'package:drfamilyoi_mobile_pharmacist/features/orders/prescription_rx.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/rx/ocr_service.dart';
import 'package:flutter_test/flutter_test.dart';

OcrDrug _ocr({
  String name = 'Amoxicillin 500mg',
  String dosage = '1 viên',
  String instructions = 'Ngày 2 lần, sau ăn',
  int? durationDays = 7,
  bool durationInferred = false,
  num? quantity = 14,
  String quantityUnit = 'viên',
  bool low = false,
  bool unclear = false,
  bool onDevice = false,
}) => OcrDrug(
  name: name,
  dosage: dosage,
  instructions: instructions,
  confidence: low ? 0.5 : 1,
  isLowConfidence: low,
  durationDays: durationDays,
  durationInferred: durationInferred,
  quantity: quantity,
  quantityUnit: quantityUnit,
  unclear: unclear,
  onDevice: onDevice,
);

void main() {
  test('fromOcr fills every field the prescription states', () {
    final rx = Rx.fromOcr(_ocr());
    expect(rx.toJson(), {
      'strength': '500mg',
      'dose': 1,
      'doseUnit': 'viên',
      'timesPerDay': 2,
      'days': 7,
      'quantity': 14,
      'quantityUnit': 'viên',
      'instructions': 'Ngày 2 lần, sau ăn',
    });
    expect(rx.uncertain, isFalse);
  });

  test('fromOcr never guesses: unreadable parts stay empty', () {
    final rx = Rx.fromOcr(_ocr(
      name: 'Thuốc ho',
      dosage: '1/2 viên',
      instructions: 'Uống sáng',
      durationDays: 5,
      durationInferred: true,
      quantity: null,
      quantityUnit: '',
    ));
    expect(rx.strength, isNull);
    expect(rx.dose, isNull);
    expect(rx.doseUnit, isNull);
    expect(rx.timesPerDay, isNull);
    expect(rx.days, isNull);
    expect(rx.quantity, isNull);
    expect(rx.instructions, 'Uống sáng');
  });

  test('low confidence, unclear name or ML Kit marks the line uncertain', () {
    expect(Rx.fromOcr(_ocr(low: true)).uncertain, isTrue);
    expect(Rx.fromOcr(_ocr(unclear: true)).uncertain, isTrue);
    expect(Rx.fromOcr(_ocr(onDevice: true)).uncertain, isTrue);
    expect(Rx.fromOcr(_ocr(low: true)).toJson()['uncertain'], isTrue);
  });

  test('json round trip and equality', () {
    const rx = Rx(dose: 1.5, doseUnit: 'viên', timesPerDay: 3, days: 5, uncertain: true);
    expect(Rx.fromJson(rx.toJson()), rx);
    expect(Rx.tryParse({'days': 5}), const Rx(days: 5));
    expect(Rx.tryParse(null), isNull);
    expect(const Rx(days: 5) == const Rx(days: 6), isFalse);
  });

  test('error mirrors private.prescription_rx_ok', () {
    expect(const Rx(dose: 1, timesPerDay: 2, days: 7, quantity: 14).error, isNull);
    expect(const Rx(dose: 0).error, 'Liều mỗi lần phải lớn hơn 0 và không quá 100.');
    expect(const Rx(dose: -1).error, isNotNull);
    expect(const Rx(timesPerDay: 0).error, 'Số lần mỗi ngày từ 1 đến 12.');
    expect(const Rx(timesPerDay: 13).error, isNotNull);
    expect(const Rx(days: 366).error, 'Số ngày dùng từ 1 đến 365.');
    expect(const Rx(quantity: 1001).error, 'Số lượng phải lớn hơn 0 và không quá 1000.');
  });

  test('facts are labelled rows and summary joins them for old apps', () {
    const rx = Rx(strength: '500mg', dose: 1.5, doseUnit: 'viên', timesPerDay: 2, days: 7, instructions: 'Sau ăn');
    expect(rx.facts, [
      ('Hàm lượng', '500mg'),
      ('Liều mỗi lần', '1,5 viên'),
      ('Số lần mỗi ngày', '2 lần'),
      ('Số ngày dùng', '7 ngày'),
      ('Cách dùng', 'Sau ăn'),
    ]);
    expect(rx.summary, 'Hàm lượng: 500mg. Liều mỗi lần: 1,5 viên. Số lần mỗi ngày: 2 lần. Số ngày dùng: 7 ngày. Cách dùng: Sau ăn');
    expect(const Rx(uncertain: true).isEmpty, isTrue);
  });

  test('rxChanges lists only the changed rows', () {
    expect(
      rxChanges(const Rx(dose: 1, doseUnit: 'viên', days: 7), const Rx(dose: 1, doseUnit: 'viên', days: 5)),
      [('Số ngày dùng', '7 ngày', '5 ngày')],
    );
    expect(rxChanges(const Rx(), const Rx(days: 5)), [('Số ngày dùng', '—', '5 ngày')]);
  });
}
