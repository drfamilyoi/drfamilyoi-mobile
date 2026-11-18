import 'package:drfamilyoi_mobile_pharmacist/features/ai/medication_check.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/rx/featured_medication.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> med(String name, {bool longTerm = false, int doses = 1}) =>
    {'name': name, 'long_term': longTerm, 'doses_per_day': doses};

MedicationConflict conflict(String risk, List<String> drugs) =>
    MedicationConflict(type: 'INTERACTION', risk: risk, drugs: drugs, message: 'x');

void main() {
  test('no medicines → null', () => expect(featuredMedication(const [], null), isNull));

  test('a HIGH interaction beats a long-term medicine listed first', () {
    final f = featuredMedication(
      [med('Metformin', longTerm: true), med('Aspirin'), med('Warfarin')],
      MedicationCheck(conflicts: [conflict('HIGH', ['Warfarin', 'aspirin ']), conflict('CAUTION', ['Warfarin'])]),
    )!;
    expect(f.med['name'], 'Warfarin'); // 3 points vs Aspirin's 2
    expect(f.warned, isTrue);
  });

  test('no warnings: long-term first, then more doses a day, then list order', () {
    expect(featuredMedication([med('Vitamin C'), med('Amlodipine', longTerm: true)], null)!.med['name'], 'Amlodipine');
    expect(featuredMedication([med('A'), med('B', doses: 3)], const MedicationCheck())!.med['name'], 'B');
    final f = featuredMedication([med('A'), med('B')], null)!;
    expect(f.med['name'], 'A');
    expect(f.warned, isFalse);
  });

  test('food notes do not count', () {
    final f = featuredMedication(
      [med('Metformin'), med('Warfarin')],
      MedicationCheck(foods: [MedicationConflict(type: 'FOOD', risk: 'CAUTION', drugs: ['Warfarin'], message: 'K')]),
    )!;
    expect(f.med['name'], 'Metformin');
  });
}
