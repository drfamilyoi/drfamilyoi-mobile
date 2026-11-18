import 'package:drfamilyoi_mobile_pharmacist/screens/health_profile/health_profile_view.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/health_profile/health_record.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/health_profile/health_record_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

void main() {
  testWidgets(
    'prototype health screen edits vitals and adds/deletes an allergy',
    (tester) async {
      final repository = MemoryHealthRecordRepository(
        const HealthRecord(
          id: 'health-1',
          bloodType: 'O+',
          heightCm: 158,
          weightKg: 54,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(home: HealthProfileView(repository: repository)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Hồ sơ sức khỏe'), findsOneWidget);
      expect(find.text('SỨC KHỎE · DFOI-37'), findsNothing);
      expect(find.text('JSON'), findsNothing);
      expect(find.textContaining('JSON linh hoạt'), findsNothing);
      expect(find.text('O+', findRichText: true), findsOneWidget);
      expect(find.text('21.6', findRichText: true), findsOneWidget);
      expect(find.text('Bình thường'), findsOneWidget);
      expect(find.byKey(const Key('bmi-status')), findsNothing);
      expect(find.byKey(const Key('bmi-reference-note')), findsNothing);
      expect(find.byKey(const Key('bmi-range-bar')), findsOneWidget);
      expect(find.byKey(const Key('bmi-range-marker')), findsOneWidget);
      expect(find.byKey(const Key('bmi-range-status')), findsOneWidget);

      await tester.tap(find.byKey(const Key('edit-vitals')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('blood-type-field')));
      await tester.pumpAndSettle();

      for (final type in const [
        'A+',
        'A-',
        'B+',
        'B-',
        'AB+',
        'AB-',
        'O+',
        'O-',
      ]) {
        expect(find.text(type), findsWidgets);
      }

      await tester.tap(find.text('A+').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('save-vitals')));
      await tester.pumpAndSettle();

      expect(find.text('A+', findRichText: true), findsOneWidget);
      expect(repository.current!.bloodType, 'A+');

      ScaffoldMessenger.of(
        tester.element(find.byType(HealthProfileView)),
      ).hideCurrentSnackBar();
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.byKey(const Key('add-record')), 180);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('add-record')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('entry-name-field')),
        'Penicillin',
      );
      await tester.tap(find.byKey(const Key('save-entry')));
      await tester.pumpAndSettle();

      expect(find.text('Penicillin'), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('allergy-0')), matching: find.text('Cao')), findsOneWidget);
      expect(repository.current!.allergies.single.name, 'Penicillin');

      final chip = find.byKey(const Key('allergy-0'));
      await tester.ensureVisible(chip);
      await tester.tap(
        find.descendant(of: chip, matching: find.byIcon(PhosphorIconsRegular.x)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm-delete')));
      await tester.pumpAndSettle();

      expect(repository.current!.allergies, isEmpty);
      expect(find.text('Chưa có ghi nhận dị ứng.'), findsOneWidget);
    },
  );

  testWidgets('load failure displays a retryable error state', (tester) async {
    final repository = MemoryHealthRecordRepository(null)
      ..failure = StateError('Mất kết nối');

    await tester.pumpWidget(
      MaterialApp(home: HealthProfileView(repository: repository)),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Mất kết nối'), findsOneWidget);
    expect(find.byKey(const Key('retry-load')), findsOneWidget);
  });

  testWidgets('opens report export from the health record screen', (
    tester,
  ) async {
    final repository = MemoryHealthRecordRepository(
      const HealthRecord(id: 'health-1', bloodType: 'AB+'),
    );

    await tester.pumpWidget(
      MaterialApp(home: HealthProfileView(repository: repository)),
    );
    await tester.pumpAndSettle();

    final export = find.byKey(const Key('export-health-report'));
    await tester.scrollUntilVisible(export, 180);
    await tester.ensureVisible(export);
    await tester.pumpAndSettle();
    await tester.tap(export);
    await tester.pumpAndSettle();

    expect(find.text('Xuất báo cáo PDF'), findsOneWidget);
    expect(find.byKey(const Key('health-record-section')), findsOneWidget);
  });
}

class MemoryHealthRecordRepository implements HealthRecordRepository {
  HealthRecord? current;
  Object? failure;

  MemoryHealthRecordRepository(this.current);

  @override
  Future<HealthRecord?> load() async {
    if (failure != null) throw failure!;
    return current;
  }

  @override
  Future<HealthRecord> save(HealthRecord record) async {
    if (failure != null) throw failure!;
    current = record.copyWith(id: record.id ?? 'health-1');
    return current!;
  }
}
