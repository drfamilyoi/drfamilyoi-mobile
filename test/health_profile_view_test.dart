import 'package:drfamilyoi_mobile_pharmacist/screens/health_profile/health_profile_view.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/health_profile/health_record.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/health_profile/health_record_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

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
        find.descendant(of: chip, matching: find.byTooltip('Xóa Penicillin')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm-delete')));
      await tester.pumpAndSettle();

      expect(repository.current!.allergies, isEmpty);
      expect(find.text('Chưa có ghi nhận dị ứng.'), findsOneWidget);
    },
  );

  testWidgets('allergy and chronic drafts stay separate and save together', (tester) async {
    final repo = MemoryHealthRecordRepository(const HealthRecord(id: 'health-1'));
    await tester.pumpWidget(MaterialApp(home: HealthProfileView(repository: repo)));
    await tester.pumpAndSettle();
    final add = find.byKey(const Key('add-record'));
    await tester.scrollUntilVisible(add, 180);
    await tester.tap(add);
    await tester.pumpAndSettle();

    final field = find.byKey(const Key('entry-name-field'));
    String draft() => tester.widget<TextFormField>(field).controller!.text;
    await tester.enterText(field, 'Penicillin');
    await tester.tap(find.text('Bệnh mãn tính').last);
    await tester.pumpAndSettle();
    expect(draft(), isEmpty);
    await tester.enterText(field, 'Tăng huyết áp');
    await tester.tap(find.text('Dị ứng'));
    await tester.pumpAndSettle();
    expect(draft(), 'Penicillin');
    await tester.tap(find.text('Bệnh mãn tính').last);
    await tester.pumpAndSettle();
    expect(draft(), 'Tăng huyết áp');

    final save = find.byKey(const Key('save-entry'));
    await tester.ensureVisible(save);
    repo.failure = StateError('Mất kết nối');
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(draft(), 'Tăng huyết áp');
    expect(repo.saveCount, 0);
    expect(repo.current!.allergies, isEmpty);

    repo.failure = null;
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(repo.saveCount, 1);
    expect(repo.current!.allergies.single.name, 'Penicillin');
    expect(repo.current!.chronicConditions.single.name, 'Tăng huyết áp');
    expect(repo.current!.chronicConditions.single.severity, isNull);
  });

  testWidgets('the legacy add-record entry point opens the shared editor', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: HealthProfileView(
        repository: MemoryHealthRecordRepository(const HealthRecord(id: 'health-1')),
        openEntryOnLoad: true,
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('entry-name-field')), findsOneWidget);
    expect(find.text('Dị ứng'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('allergy severity stays inline and rows fit enlarged text', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 812);
    addTearDown(tester.view.reset);

    const longName = 'Hoạt chất có tên dài cần hiển thị đầy đủ trong hồ sơ';
    final repository = MemoryHealthRecordRepository(
      const HealthRecord(
        id: 'health-1',
        allergies: [
          MedicalEntry(name: 'Penicillin', severity: 'Cao'),
          MedicalEntry(name: longName, severity: 'Trung bình'),
        ],
      ),
    );
    Future<void> showProfile(TextScaler scaler) async {
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: scaler,
              disableAnimations: true,
            ),
            child: child!,
          ),
          home: HealthProfileView(
            key: ValueKey((tester.view.physicalSize, scaler.scale(1))),
            repository: repository,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await showProfile(TextScaler.noScaling);
    final name = find.text('Penicillin');
    final severity = find.text('Cao');
    await tester.ensureVisible(name);
    expect(tester.getCenter(severity).dy, closeTo(tester.getCenter(name).dy, 1));
    expect(tester.getTopLeft(severity).dx - tester.getTopRight(name).dx, inInclusiveRange(8, 24));

    for (final size in [const Size(375, 812), const Size(812, 375)]) {
      tester.view.physicalSize = size;
      await showProfile(const TextScaler.linear(2));
      final delete = find.byTooltip('Xóa $longName');
      await tester.scrollUntilVisible(delete, 160);
      await tester.pumpAndSettle();

      expect(find.text(longName), findsOneWidget);
      expect(find.text('Trung bình'), findsOneWidget);
      expect(tester.getSize(delete).shortestSide, greaterThanOrEqualTo(48));
      expect(tester.takeException(), isNull);
    }
  });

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
  int saveCount = 0;

  MemoryHealthRecordRepository(this.current);

  @override
  Future<HealthRecord?> load() async {
    if (failure != null) throw failure!;
    return current;
  }

  @override
  Future<HealthRecord> save(HealthRecord record) async {
    if (failure != null) throw failure!;
    saveCount++;
    current = record.copyWith(id: record.id ?? 'health-1');
    return current!;
  }
}
