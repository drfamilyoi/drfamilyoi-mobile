import 'package:drfamilyoi_mobile_pharmacist/features/ai/medication_check.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/rx/meal_schedule.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/rx/medication_draft.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/rx/ocr_confidence.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/rx/ocr_service.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart' show scaffoldMessengerKey;
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_rx.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/drug_dictionary/drug_dictionary_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

OcrDrug _drug(
  String name, {
  String dosage = '1 viên',
  String instructions = 'Ngày 2 lần: sáng 1 viên, tối 1 viên, sau ăn',
  int? days,
  num? quantity,
  bool unclear = false,
}) => OcrDrug(
  name: name,
  dosage: dosage,
  instructions: instructions,
  confidence: 1,
  isLowConfidence: false,
  durationDays: days,
  quantity: quantity,
  quantityUnit: quantity == null ? '' : 'viên',
  unclear: unclear,
);

DrugEntry _entry(String name, {String ingredient = ''}) =>
    DrugEntry({'id': name, 'ten_thuoc': name, 'hoat_chat_chinh': ingredient});

void main() {
  group('suspicious names', () {
    test('a letter read as a digit is caught; strengths and vitamin names are not', () {
      expect(suspiciousWords('Amlodipi11e 5mg'), ['Amlodipi11e']);
      expect(suspiciousWords('Esomeprazo1 40mg'), ['Esomeprazo1']);
      expect(suspiciousWords('Ce0fixime'), ['Ce0fixime']);
      expect(suspiciousWords('Vitamin B12 Coenzyme Q10 Omega 3 Esomeprazol 40mg D3'), isEmpty);
      expect(suspiciousWords('SUCRATE GEL (Sucralfate 1g (goi))'), isEmpty);
    });

    test('lookup name is the brand without the brackets and the strength', () {
      expect(ocrLookupName('YESOM (Esomeprazol 40mg) 40 40mg'), 'YESOM');
      expect(ocrLookupName('L-Cystine Domesco 500mg'), 'L-Cystine Domesco');
      expect(ocrIngredientName('YESOM (Esomeprazol 40mg) 40 40mg'), 'Esomeprazol');
      expect(ocrIngredientName('Farzincol'), isNull);
    });

    test('similarity: folded, letters and digits only', () {
      expect(nameSimilarity('Growcell', 'GROWCELL'), 1);
      expect(nameSimilarity('Amlodipi11e', 'Amlodipine'), closeTo(0.82, 0.01));
      expect(nameSimilarity('Paracetamol', 'Ibuprofen'), lessThan(0.4));
    });
  });

  group('score', () {
    test('a clean, registered, complete row is high; it is not a fixed 95%', () {
      final s = scoreOcrDrug(_drug('Esomeprazol 40mg', days: 10), lookup: const OcrNameLookup(1));
      expect(s.percent, 99);
      expect(s.reasons, isEmpty);
      expect(s.low, isFalse);
    });

    test('"n" read as "11": digits in the name and only close to a dictionary name → red, with the fix', () {
      final s = scoreOcrDrug(
        _drug('Amlodipi11e 5mg', days: 10),
        lookup: const OcrNameLookup(0.82, suggestion: 'Amlodipine'),
      );
      expect(s.low, isTrue);
      expect(s.reasons.first, contains('Amlodipine'));
      expect(s.reasons.join(), contains('n ↔ 11'));
    });

    test('not in the dictionary, Gemini unsure, repeated strength, ML Kit: each costs points', () {
      final base = scoreOcrDrug(_drug('Farzincol 10mg', days: 10), lookup: const OcrNameLookup(1)).value;
      expect(
        scoreOcrDrug(_drug('Farzincol 10mg', days: 10), lookup: const OcrNameLookup(0.3)).value,
        lessThan(base - 0.3),
      );
      expect(
        scoreOcrDrug(_drug('Farzincol 10mg', days: 10, unclear: true), lookup: const OcrNameLookup(1)).value,
        lessThan(base),
      );
      final repeated = scoreOcrDrug(
        _drug('YESOM (Esomeprazol 40mg) 40 40mg', days: 10),
        lookup: const OcrNameLookup(1),
      );
      expect(repeated.reasons.single, contains('40 40mg'));
      // Offline: a small deduction, said out loud.
      final offline = scoreOcrDrug(_drug('Farzincol 10mg', days: 10), lookup: const OcrNameLookup.failed());
      expect(offline.reasons.single, contains('dược thư'));
    });

    test('Gemini path: unclear + quantity come through, score computed', () {
      final r = parsePrescription('1. Amlodipi11e 5mg x 30 viên\nNgày 1 lần sáng 1 viên');
      expect(r.single.quantity, 30);
      expect(r.single.quantityUnit, 'viên');
      expect(r.single.onDevice, isTrue);
      expect(r.single.confidence, lessThan(ocrLowConfidence)); // digits in the name + ML Kit
    });

    test('dictionary lookup proposes the registered spelling', () async {
      final asked = <String>[];
      final r = await lookupOcrName('Amlodipi11e 5mg', (q, limit) async {
        asked.add(q);
        return DrugPage([_entry('Amlodipine 5mg'), _entry('Amlor 5mg')], 2, 2);
      });
      expect(asked, ['Amlodipi11e']);
      expect(r.similarity, closeTo(0.82, 0.01));
      expect(r.suggestion, 'Amlodipine');

      final exact = await lookupOcrName(
        'Grovicell (Vitamin C 500mg)',
        (q, limit) async => DrugPage([_entry('Grovicell 500')], 1, 1),
      );
      expect(exact.similarity, greaterThanOrEqualTo(0.92));
      expect(exact.suggestion, isNull);

      final offline = await lookupOcrName('Grovicell', (q, limit) async => throw Exception('offline'));
      expect(offline.failed, isTrue);
    });
  });

  group('course check (Fu 18/11: 9 viên, 2 viên/ngày)', () {
    test('9 viên at 1 viên × 2 lần: 4 full days, 1 left; 5 days is 1 short, 4 days 1 over', () {
      const open = CourseCheck(quantity: 9, perDose: 1, dosesPerDay: 2);
      expect(open.fullDays, 4);
      expect(open.leftover, 1);
      expect(open.message, contains('đủ 4 ngày, dư 1 viên'));
      expect(open.message, contains('ngày 5 chỉ đủ 1/2 cữ'));

      const short = CourseCheck(quantity: 9, perDose: 1, dosesPerDay: 2, days: 5);
      expect(short.balance, -1);
      expect(short.message, startsWith('Thiếu 1 viên'));
      expect(short.message, contains('từ ngày 5'));

      const over = CourseCheck(quantity: 9, perDose: 1, dosesPerDay: 2, days: 4);
      expect(over.balance, 1);
      expect(over.message, startsWith('Dư 1 viên'));

      expect(const CourseCheck(quantity: 10, perDose: 1, dosesPerDay: 2, days: 5).message, isNull);
      expect(const CourseCheck(quantity: 3, perDose: 0.5, dosesPerDay: 2, days: 3).message, isNull);
    });

    test('draft: exact quantity fills the day count; a remainder is not guessed; stock = quantity', () {
      final exact = OcrDraft.of(_drug('Paracetamol 500mg', quantity: 10));
      expect(exact.days, 5);
      expect(exact.daysFromQuantity, isTrue);
      expect(exact.course?.message, isNull);
      expect(exact.asPlan('p1', MealTimes.defaults)['stock_quantity'], 10);

      final odd = OcrDraft.of(_drug('Paracetamol 500mg', quantity: 9));
      expect(odd.days, isNull);
      expect(odd.course?.fullDays, 4);
      expect(odd.withDays(5).course?.balance, -1);
      expect(odd.withDays(5).asPlan('p1', MealTimes.defaults)['stock_quantity'], 9);
      expect(odd.withDays(5).error(MealTimes.defaults), isNull); // short stock is a warning, not a block

      // "2 hộp" is not in doses: nothing to compare.
      final boxes = OcrDraft.of(
        OcrDrug(
          name: 'X',
          dosage: '1 viên',
          instructions: 'Ngày 2 lần',
          confidence: 1,
          isLowConfidence: false,
          quantity: 2,
          quantityUnit: 'hộp',
        ),
      );
      expect(boxes.quantity, isNull);
      expect(boxes.course, isNull);
    });

    test('ML Kit quantity at the end of the line', () {
      expect(parseQuantity(' x 30 viên')?.amount, 30);
      expect(parseQuantity(' SL: 9')?.amount, 9);
      expect(parseQuantity(' 20 Viên Uống')?.unit, 'viên');
      expect(parseQuantity(' 2 Hộp')?.unit, 'hộp');
      expect(parseQuantity(''), isNull);
    });
  });

  group('S22', () {
    Widget app(List<OcrDrug> drugs, {Future<OcrNameLookup> Function(String)? lookup, Object? s19Result}) => MaterialApp(
      scaffoldMessengerKey: scaffoldMessengerKey,
      onGenerateRoute: (settings) {
        if (settings.name == 's19') {
          return MaterialPageRoute<Object?>(
            settings: settings,
            builder: (ctx) => Scaffold(
              body: TextButton(onPressed: () => Navigator.of(ctx).pop(s19Result), child: const Text('lưu S19')),
            ),
          );
        }
        return MaterialPageRoute<void>(
          settings: RouteSettings(
            name: 's22',
            arguments: OcrResult(drugs: drugs, sourceInfo: '', rawText: ''),
          ),
          builder: (_) => S22(
            checkAll: (names) async => MedicationCheck(checked: names),
            save: (_, _) async => 'p',
            loadMeds: () async => const [],
            loadMealTimes: () async => MealTimes.defaults,
            lookupName: lookup,
          ),
        );
      },
    );

    testWidgets('a row saved in batch counts as saved, with the ticked look, and cannot be opened on S19', (tester) async {
      await tester.pumpWidget(
        app(
          [_drug('Paracetamol 500mg', dosage: ''), _drug('Vitamin C 500mg', days: 5)],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Đã chọn 0/2'), findsOneWidget);
      await tester.tap(find.text('Paracetamol 500mg')); // cannot open S19 to edit
      await tester.pumpAndSettle();
      expect(find.text('lưu S19'), findsNothing);

      await tester.dragUntilVisible(find.text('Vitamin C 500mg'), find.byType(ListView), const Offset(0, -100));
      await tester.pumpAndSettle();
      await tester.tap(find.byWidgetPredicate((w) => w is Checkbox && w.semanticLabel == 'Chọn Vitamin C 500mg'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xác nhận & lưu (1)'));
      await tester.pumpAndSettle();
      await tester.dragUntilVisible(find.text('Đã lưu 1 · Đã chọn 0/1'), find.byType(ListView), const Offset(0, 100));
      expect(find.text('Đã lưu 1 · Đã chọn 0/1'), findsOneWidget);
      expect(find.text('Đã lưu 1/2'), findsOneWidget);
      await tester.dragUntilVisible(find.byIcon(PhosphorIconsFill.checkSquare), find.byType(ListView), const Offset(0, -100));
      expect(find.byIcon(PhosphorIconsFill.checkSquare), findsOneWidget); // looks like a ticked box
    });

    testWidgets('score follows the dictionary: misread name goes red and cannot be edited', (tester) async {
      await tester.pumpWidget(
        app([
          _drug('Amlodipi11e 5mg', days: 10),
        ], lookup: (_) async => const OcrNameLookup(0.82, suggestion: 'Amlodipine')),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Kiểm tra lại tên thuốc'), findsOneWidget);
      expect(find.text('95%'), findsNothing);
      expect(find.text('Dùng tên "Amlodipine"'), findsNothing);
      expect(find.text('Amlodipi11e 5mg'), findsOneWidget);
    });

    testWidgets('9 viên for a 5-day course at 2 a day: the card says 1 viên short', (tester) async {
      await tester.pumpWidget(
        app([_drug('Paracetamol 500mg', days: 5, quantity: 9)], lookup: (_) async => const OcrNameLookup(1)),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Thiếu 1 viên'), findsOneWidget);
    });
  });
}
