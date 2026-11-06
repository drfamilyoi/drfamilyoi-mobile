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

const confirmLabel = 'Tôi hiểu và muốn giải tán nhóm';
SecondaryButton disband(WidgetTester t) => t.widget<SecondaryButton>(find.widgetWithText(SecondaryButton, 'Giải tán nhóm'));
ScrollPosition position(WidgetTester t) => t.state<ScrollableState>(find.byType(Scrollable).first).position;
Future<void> confirm(WidgetTester t) async {
  await t.ensureVisible(find.text(confirmLabel));
  await t.tap(find.text(confirmLabel));
  await t.pump();
  expect(disband(t).onTap, isNotNull);
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('30s polling preserves mounted content, offset and consent; slow reads coalesce', (t) async {
    final held = Completer<List<dynamic>>(); var reads = 0;
    await t.pumpWidget(MaterialApp(home: S52(load: () => ++reads == 1 ? Future.value(family()) : held.future)));
    await t.pumpAndSettle();
    await confirm(t);
    final before = position(t); final offset = before.pixels;
    expect(offset, greaterThan(0));
    await t.pump(const Duration(seconds: 30)); await t.pump();
    expect(reads, 2);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(identical(position(t), before), isTrue);
    expect(position(t).pixels, closeTo(offset, 0.1));
    expect(disband(t).onTap, isNull); // Revalidation does not allow a stale action.
    await t.pump(const Duration(seconds: 30));
    expect(reads, 2);
    held.complete(family(alert: 60));
    await t.pumpAndSettle();
    expect(identical(position(t), before), isTrue);
    expect(position(t).pixels, closeTo(offset, 0.1));
    expect(disband(t).onTap, isNotNull); // Consent survived unchanged people/group.
    expect(find.text('Sau 60 phút'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('new group clears consent and old group scroll context', (t) async {
    var reads = 0;
    await t.pumpWidget(MaterialApp(home: S52(load: () async => ++reads == 1 ? family() : family(id: 'other', name: 'Other family'))));
    await t.pumpAndSettle(); await confirm(t);
    final before = position(t);
    await t.pump(const Duration(seconds: 30)); await t.pumpAndSettle();
    expect(find.text('Other family'), findsOneWidget);
    expect(find.text('Current family'), findsNothing);
    expect(disband(t).onTap, isNull);
    expect(identical(position(t), before), isFalse);
    expect(position(t).pixels, 0);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('same-group membership replacement requires fresh consent', (t) async {
    var reads = 0;
    await t.pumpWidget(MaterialApp(home: S52(load: () async => ++reads == 1 ? family() : family(memberPrefix: 'replacement'))));
    await t.pumpAndSettle(); await confirm(t);
    final before = position(t); final offset = before.pixels;
    await t.pump(const Duration(seconds: 30)); await t.pumpAndSettle();
    expect(identical(position(t), before), isTrue);
    expect(position(t).pixels, closeTo(offset, 0.1));
    expect(disband(t).onTap, isNull);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('background failure retains content and scroll but disables destructive actions until retry', (t) async {
    var reads = 0;
    await t.pumpWidget(MaterialApp(home: S52(load: () async {
      if (++reads == 2) throw Exception('offline');
      return family();
    })));
    await t.pumpAndSettle(); await confirm(t);
    final before = position(t); final offset = before.pixels;
    await t.pump(const Duration(seconds: 30)); await t.pumpAndSettle();
    expect(find.text('Current family'), findsOneWidget);
    expect(identical(position(t), before), isTrue);
    expect(position(t).pixels, closeTo(offset, 0.1));
    expect(disband(t).onTap, isNull);
    final retry = t.widget<SecondaryButton>(find.widgetWithText(SecondaryButton, 'Thử lại'));
    retry.onTap!(); await t.pumpAndSettle();
    expect(reads, 3);
    expect(disband(t).onTap, isNull); // Failed validation cleared earlier consent.
    await t.ensureVisible(find.text(confirmLabel)); await t.tap(find.text(confirmLabel)); await t.pump();
    expect(disband(t).onTap, isNotNull);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('account change clears cached group immediately and ignores late previous-account reads', (t) async {
    var account = 'A'; var reads = 0;
    final old = Completer<List<dynamic>>(); final next = Completer<List<dynamic>>();
    Future<List<dynamic>> load() => ++reads == 1 ? Future.value(family()) : (account == 'A' ? old.future : next.future);
    Widget page() => MaterialApp(home: S52(key: const ValueKey('screen'), load: load, accountId: () => account));
    await t.pumpWidget(page()); await t.pumpAndSettle(); await confirm(t);
    await t.pump(const Duration(seconds: 30)); await t.pump();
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
    expect(disband(t).onTap, isNull);
    await t.pumpWidget(const SizedBox());
  });
}
