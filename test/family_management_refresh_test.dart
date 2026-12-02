import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:drfamilyoi_mobile_pharmacist/data/models/family_relationships_model.dart';
import 'package:drfamilyoi_mobile_pharmacist/data/models/users_model.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/family/family_service.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_extra.dart';

List<dynamic> family({String id = 'g', String name = 'Current family', String memberPrefix = 'm', int alert = 30}) {
  final members = List.generate(5, (i) {
    final rel = FamilyRelationshipsModel(id: '$memberPrefix-$i', caregiverId: 'host', patientId: 'p-$i', relationship: 'Người thân');
    memberGroup[rel] = id;
    return (rel, UsersModel(id: 'p-$i', email: '$i@test', fullName: 'Member $i'));
  });
  return [members, null, null, [FamilyGroup(id, name, false, 6, 6)], alert];
}

SecondaryButton disband(WidgetTester t) => t.widget<SecondaryButton>(find.widgetWithText(SecondaryButton, 'Giải tán nhóm'));
ScrollPosition position(WidgetTester t) => t.state<ScrollableState>(find.byType(Scrollable).first).position;

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  // Fu 18/11: the 5 s poll used to switch every action off while it read, so taps were lost.
  testWidgets('5s polling keeps content, offset and actions; slow reads coalesce', (t) async {
    final held = Completer<List<dynamic>>(); var reads = 0;
    await t.pumpWidget(MaterialApp(home: S52(load: () => ++reads == 1 ? Future.value(family()) : held.future)));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Giải tán nhóm'));
    final before = position(t); final offset = before.pixels;
    expect(offset, greaterThan(0));
    expect(disband(t).onTap, isNotNull);
    await t.pump(const Duration(seconds: 5)); await t.pump();
    expect(reads, 2);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(identical(position(t), before), isTrue);
    expect(position(t).pixels, closeTo(offset, 0.1));
    expect(disband(t).onTap, isNotNull); // A background read does not lock the screen.
    await t.pump(const Duration(seconds: 5));
    expect(reads, 2);
    held.complete(family(alert: 60));
    await t.pumpAndSettle();
    expect(identical(position(t), before), isTrue);
    expect(position(t).pixels, closeTo(offset, 0.1));
    expect(disband(t).onTap, isNotNull);
    expect(find.text('Sau 60 phút'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('no danger-zone heading or checkbox; disband asks in a popup', (t) async {
    await t.pumpWidget(MaterialApp(home: S52(load: () async => family())));
    await t.pumpAndSettle();
    expect(find.textContaining('VÙNG NGUY HIỂM'), findsNothing);
    expect(find.text('Tôi hiểu và muốn giải tán nhóm'), findsNothing);
    // Cảnh báo giải tán chỉ còn trong hộp xác nhận, không hiện ở cuối trang.
    expect(find.textContaining('gỡ toàn bộ thành viên'), findsNothing);
    expect(find.byKey(const ValueKey('family-host-crown')), findsOneWidget);
    await t.ensureVisible(find.text('Giải tán nhóm'));
    await t.tap(find.text('Giải tán nhóm'));
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('Giải tán nhóm "Current family"?'), findsOneWidget);
    expect(find.byKey(const ValueKey('disband-confirm')), findsOneWidget);
    expect(find.textContaining('gỡ toàn bộ thành viên'), findsOneWidget);
    await t.tap(find.text('Hủy'));
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Current family'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('quay lại trả về trang Gia đình đã mở cài đặt nhóm', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).pushNamed('s52'),
          child: const Text('Quản lý nhóm'),
        ),
      )),
      routes: {'s52': (_) => S52(load: () async => family())},
    ));
    await tester.tap(find.text('Quản lý nhóm'));
    await tester.pumpAndSettle();
    expect(find.text('Nhóm gia đình'), findsOneWidget);
    await tester.tap(find.byTooltip('Quay lại'));
    await tester.pumpAndSettle();
    expect(find.text('Quản lý nhóm'), findsOneWidget);
  });

  testWidgets('new group replaces the old one and its scroll context', (t) async {
    var reads = 0;
    await t.pumpWidget(MaterialApp(home: S52(load: () async => ++reads == 1 ? family() : family(id: 'other', name: 'Other family'))));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Giải tán nhóm'));
    final before = position(t);
    await t.pump(const Duration(seconds: 5)); await t.pumpAndSettle();
    expect(find.text('Other family'), findsOneWidget);
    expect(find.text('Current family'), findsNothing);
    expect(identical(position(t), before), isFalse);
    expect(position(t).pixels, 0);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('background failure retains content and scroll but disables destructive actions until retry', (t) async {
    var reads = 0;
    await t.pumpWidget(MaterialApp(home: S52(load: () async {
      if (++reads == 2) throw Exception('offline');
      return family();
    })));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Giải tán nhóm'));
    final before = position(t); final offset = before.pixels;
    await t.pump(const Duration(seconds: 5)); await t.pumpAndSettle();
    expect(find.text('Current family'), findsOneWidget);
    expect(identical(position(t), before), isTrue);
    expect(position(t).pixels, closeTo(offset, 0.1));
    expect(disband(t).onTap, isNull);
    final retry = t.widget<SecondaryButton>(find.widgetWithText(SecondaryButton, 'Thử lại'));
    retry.onTap!(); await t.pumpAndSettle();
    expect(reads, 3);
    expect(disband(t).onTap, isNotNull);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('account change clears cached group immediately and ignores late previous-account reads', (t) async {
    var account = 'A'; var reads = 0;
    final old = Completer<List<dynamic>>(); final next = Completer<List<dynamic>>();
    Future<List<dynamic>> load() => ++reads == 1 ? Future.value(family()) : (account == 'A' ? old.future : next.future);
    Widget page() => MaterialApp(home: S52(key: const ValueKey('screen'), load: load, accountId: () => account));
    await t.pumpWidget(page()); await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 5)); await t.pump();
    account = 'B'; await t.pumpWidget(page()); await t.pump();
    expect(find.text('Current family'), findsNothing);
    expect(find.text('Giải tán nhóm'), findsNothing);
    next.complete([<(FamilyRelationshipsModel, UsersModel)>[], null, null, <FamilyGroup>[], null]);
    await t.pumpAndSettle();
    old.complete(family()); await t.pumpAndSettle();
    expect(find.text('Bạn chưa tham gia nhóm nào.'), findsOneWidget);
    expect(find.text('Current family'), findsNothing);
    expect(find.text('Giải tán nhóm'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('initial error is retryable and never displays a cached group', (t) async {
    var reads = 0;
    await t.pumpWidget(MaterialApp(home: S52(load: () async {
      if (++reads == 1) throw Exception('offline');
      return family();
    })));
    await t.pumpAndSettle();
    expect(find.text('Current family'), findsNothing);
    t.widget<SecondaryButton>(find.widgetWithText(SecondaryButton, 'Thử lại')).onTap!();
    await t.pumpAndSettle();
    expect(find.text('Current family'), findsOneWidget);
    expect(disband(t).onTap, isNotNull);
    await t.pumpWidget(const SizedBox());
  });
}
