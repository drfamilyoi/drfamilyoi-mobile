import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart' show ToggleRow;
import 'package:drfamilyoi_mobile_pharmacist/features/notifications/inbox.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/notifications/inbox_view.dart';

InboxItem item(String id, String cat, DateTime at, {bool read = false}) => InboxItem(
    id: id, category: cat, type: cat == 'TRANSACTION' ? 'PAYOUT_PAID' : 'BROADCAST', title: 'T$id', body: 'B$id',
    data: const {}, createdAt: at, read: read);

void main() {
  final now = DateTime.now();
  testWidgets('groups, filters and marks all read', (t) async {
    t.view.physicalSize = const Size(360, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    var markedAll = false;
    final items = [item('1', 'GENERAL', now), item('2', 'TRANSACTION', now.subtract(const Duration(days: 1)))];
    await t.pumpWidget(MaterialApp(home: Scaffold(body: NotificationInboxBody(
      load: ({category = InboxCategory.all, after}) async =>
          items.where((i) => category.code == null || i.category == category.code).toList(),
      markAll: () async => markedAll = true,
      markOne: (_) async {},
      open: (_) {},
      now: () => now,
    ))));
    await t.pumpAndSettle();
    expect(find.text('Hôm nay'), findsOneWidget);
    expect(find.text('Hôm qua'), findsOneWidget);
    final transactionFilter = find.widgetWithText(ChoiceChip, 'Giao dịch');
    expect(transactionFilter.hitTestable(), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.tap(transactionFilter);
    await t.pumpAndSettle();
    expect(find.text('T1'), findsNothing);
    expect(find.text('T2'), findsOneWidget);
    await t.tap(find.text('Đánh dấu tất cả đã đọc'));
    await t.pumpAndSettle();
    expect(markedAll, isTrue);
  });

  testWidgets('load error shows retry, never an empty list', (t) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(body: NotificationInboxBody(
      load: ({category = InboxCategory.all, after}) async => throw Exception('offline'),
      markAll: () async {}, markOne: (_) async {}, open: (_) {}, now: DateTime.now))));
    await t.pumpAndSettle();
    expect(find.text('Thử lại'), findsOneWidget);
    expect(find.text('Bạn chưa có thông báo nào.'), findsNothing);
  });

  testWidgets('S44 toggle row: optional switches, locked never calls back', (t) async {
    final got = <bool>[];
    await t.pumpWidget(MaterialApp(home: Scaffold(body: Column(children: [
      ToggleRow(title: 'opt', value: true, onChanged: got.add),
      ToggleRow(title: 'sys', value: true, locked: true, onChanged: got.add),
    ]))));
    await t.tap(find.descendant(of: find.widgetWithText(ToggleRow, 'opt'), matching: find.byType(GestureDetector)));
    await t.tap(find.text('sys'));
    expect(got, [false]);
  });
}
