import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drfamilyoi_mobile_pharmacist/widgets/modal_sheet_drag_handle.dart';

void main() {
  for (final nativeDrag in [false, true]) {
    testWidgets(
      'sheet follows finger, settles after short drag, then dismisses (native=$nativeDrag)',
      (t) async {
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    enableDrag: nativeDrag,
                    builder: (context) => SizedBox(
                      height: 400,
                      child: Column(
                        children: [
                          ModalSheetDragHandle(
                            color: Colors.grey,
                            onDismiss: () => Navigator.of(context).maybePop(),
                          ),
                          const Text('Sheet content'),
                        ],
                      ),
                    ),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await t.tap(find.text('Open'));
        await t.pumpAndSettle();
        final handle = find.byType(ModalSheetDragHandle);
        final sheet = find.byType(BottomSheet);
        final originalSheet = t.getTopLeft(sheet);
        final originalContent = t.getTopLeft(find.text('Sheet content'));
        var finger = await t.startGesture(t.getCenter(handle));
        await finger.moveBy(const Offset(0, 20));
        await t.pump();
        final dragStart = t.getTopLeft(sheet);
        await finger.moveBy(const Offset(0, 50));
        await t.pump();
        expect(t.getTopLeft(sheet).dy - dragStart.dy, closeTo(50, 1));
        expect(
          t.getTopLeft(find.text('Sheet content')).dy - originalContent.dy,
          closeTo(t.getTopLeft(sheet).dy - originalSheet.dy, 1),
        );
        // Slow release below 25% returns the whole sheet to its original position.
        await t.pump(const Duration(seconds: 1));
        await finger.up();
        await t.pumpAndSettle();
        expect(sheet, findsOneWidget);
        expect(t.getTopLeft(sheet).dy, closeTo(originalSheet.dy, 1));
        finger = await t.startGesture(t.getCenter(handle));
        await finger.moveBy(const Offset(0, 20));
        await t.pump();
        await finger.moveBy(const Offset(0, 150));
        await t.pump();
        expect(t.getTopLeft(sheet).dy, greaterThan(originalSheet.dy + 100));
        await finger.up();
        await t.pumpAndSettle();
        expect(sheet, findsNothing);
        await t.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets('disabled handle neither moves nor dismisses during submission', (
    t,
  ) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                enableDrag: false,
                isDismissible: false,
                builder: (_) => const SizedBox(
                  height: 400,
                  child: ModalSheetDragHandle(
                    color: Colors.grey,
                    onDismiss: null,
                  ),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
    final sheet = find.byType(BottomSheet);
    final origin = t.getTopLeft(sheet);
    final finger = await t.startGesture(
      t.getCenter(find.byType(ModalSheetDragHandle)),
    );
    await finger.moveBy(const Offset(0, 20));
    await t.pump();
    await finger.moveBy(const Offset(0, 200));
    await t.pump();
    expect(t.getTopLeft(sheet), origin);
    await finger.up();
    await t.pumpAndSettle();
    expect(sheet, findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
}
