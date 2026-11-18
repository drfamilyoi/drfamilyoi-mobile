import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

void main() {
  testWidgets(
    'confirmation wraps at large text size and reports a deliberate choice',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 520);
      addTearDown(tester.view.reset);
      bool? result;
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.65)),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  result = await showClinicalConfirmation(
                    context,
                    const ClinicalConfirmation(
                      title: 'Hủy yêu cầu tư vấn?',
                      message:
                          'Sau khi hủy, dược sĩ sẽ không thể tiếp nhận yêu cầu đang chờ của bạn.',
                      cancelLabel: 'Tiếp tục chờ',
                      confirmLabel: 'Hủy yêu cầu',
                      destructive: true,
                    ),
                  );
                },
                child: const Text('Mở xác nhận'),
              ),
            ),
          ),
        ),
      );
      final open = find.text('Mở xác nhận');
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Tiếp tục chờ'));
      await tester.pumpAndSettle();
      expect(result, isFalse);
      await tester.tap(open);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hủy yêu cầu'));
      await tester.pumpAndSettle();
      expect(result, isTrue);
    },
  );

  testWidgets('choice sheet can close without selecting a source', (
    tester,
  ) async {
    String? result;
    var completed = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showModalBottomSheet<String>(
                  context: context,
                  isScrollControlled: true,
                  builder: (sheet) => ClinicalChoiceSheet(
                    title: 'Đính kèm tệp',
                    children: [
                      ClinicalChoiceRow(
                        icon: PhosphorIconsRegular.camera,
                        title: 'Chụp ảnh',
                        onTap: () => Navigator.pop(sheet, 'camera'),
                      ),
                    ],
                  ),
                );
                completed = true;
              },
              child: const Text('Chọn nguồn'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Chọn nguồn'));
    await tester.pumpAndSettle();
    expect(find.text('Chụp ảnh'), findsOneWidget);
    await tester.tap(find.byTooltip('Đóng'));
    await tester.pumpAndSettle();
    expect(completed, isTrue);
    expect(result, isNull);
  });
}
