import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_runtime.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/app.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype_v2/design.dart' show FloatingTabBar;
import 'package:drfamilyoi_mobile_pharmacist/prototype/customer_tab_activity.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_rx.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_profile.dart';
import 'package:drfamilyoi_mobile_pharmacist/data/models/family_relationships_model.dart';
import 'package:drfamilyoi_mobile_pharmacist/data/models/users_model.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/family/family_service.dart';

class CustomerProbe extends StatefulWidget {
  final int index;
  final Map<int, int> created, reads;
  const CustomerProbe(this.index, this.created, this.reads, {super.key});
  @override
  State<CustomerProbe> createState() => _CustomerProbeState();
}

class _CustomerProbeState extends State<CustomerProbe>
    with CustomerTabRefresh<CustomerProbe> {
  final input = TextEditingController();
  @override
  void initState() {
    super.initState();
    widget.created.update(widget.index, (v) => v + 1, ifAbsent: () => 1);
  }

  @override
  Future<void> refreshTab() async {
    widget.reads.update(widget.index, (v) => v + 1, ifAbsent: () => 1);
  }

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Screen(
    onRefresh: refreshPage,
    masthead: Masthead(kicker: 'Test', title: 'Page ${widget.index}'),
    body: Column(
      children: [
        TextField(key: ValueKey('input-${widget.index}'), controller: input),
        for (var i = 0; i < 60; i++) Text('row-${widget.index}-$i'),
      ],
    ),
  );
}

Future<void> start(WidgetTester tester, Widget page) async {
  await tester.pumpWidget(
    MaterialApp(home: page, navigatorObservers: [consultationRouteObserver]),
  );
  await tester.pumpAndSettle();
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  testWidgets('Hôm nay → Tôi nhảy thẳng, không dựng các tab ở giữa', (tester) async {
    final created = <int, int>{}, reads = <int, int>{};
    await start(
      tester,
      TabShell(0, pages: [for (var i = 0; i < 6; i++) CustomerProbe(i, created, reads)]),
    );
    await tester.tap(find.bySemanticsLabel('Tôi'));
    await tester.pumpAndSettle();
    expect(find.text('Page 5'), findsOneWidget);
    expect(created.keys.toSet(), {0, 5});
  });

  testWidgets(
    'distant customer tabs retain draft/scroll and clear on account changes',
    (tester) async {
      final created = <int, int>{}, reads = <int, int>{};
      final accounts = StreamController<String?>.broadcast();
      addTearDown(accounts.close);
      await start(
        tester,
        TabShell(
          0,
          accounts: accounts.stream,
          pages: [
            for (var i = 0; i < 6; i++)
              CustomerProbe(i, created, reads, key: ValueKey('probe-$i')),
          ],
        ),
      );
      accounts.add('first');
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('input-0')),
        'private draft',
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      final scroll = find
          .descendant(
            of: find.byKey(const ValueKey('probe-0')),
            matching: find.byType(Scrollable),
          )
          .first;
      tester.state<ScrollableState>(scroll).position.jumpTo(200);
      await tester.pump();
      final initialCreated = created[0];
      await tester.tap(find.bySemanticsLabel('Tôi'));
      await tester.pumpAndSettle();
      final hiddenReads = reads[0];
      await tester.pump(const Duration(seconds: 31));
      expect(reads[0], hiddenReads);
      await tester.tap(find.bySemanticsLabel('Hôm nay'));
      await tester.pumpAndSettle();
      expect(created[0], initialCreated);
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('input-0')))
            .controller!
            .text,
        'private draft',
      );
      expect(tester.state<ScrollableState>(scroll).position.pixels, 200);
      accounts.add('second');
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('input-0')))
            .controller!
            .text,
        isEmpty,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'customer header, blank body and bottom bar all support refresh',
    (tester) async {
      final created = <int, int>{}, reads = <int, int>{};
      await start(
        tester,
        TabShell(
          0,
          pages: [for (var i = 0; i < 6; i++) CustomerProbe(i, created, reads)],
        ),
      );
      for (final target in [
        find.text('Page 0'),
        find.byType(SingleChildScrollView).first,
        find.byType(FloatingTabBar),
      ]) {
        final before = reads[0] ?? 0;
        await tester.drag(target, const Offset(0, 500));
        await tester.pumpAndSettle();
        expect(reads[0], before + 1);
      }
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'medication refresh keeps cached rows while waiting and updates afterward',
    (tester) async {
      Completer<List<Map<String, dynamic>>>? held;
      await start(
        tester,
        S18(
          load: () async => held == null
              ? [
                  {'name': 'Cached medicine'},
                ]
              : held.future,
        ),
      );
      held = Completer<List<Map<String, dynamic>>>();
      final refresh = tester
          .widget<RefreshIndicator>(find.byType(RefreshIndicator))
          .onRefresh();
      await tester.pump();
      expect(find.text('Cached medicine'), findsOneWidget);
      held.complete([
        {'name': 'Updated medicine'},
      ]);
      await refresh;
      await tester.pumpAndSettle();
      expect(find.text('Updated medicine'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'family refresh keeps its cached empty state and loads changed membership',
    (tester) async {
      Completer<List<dynamic>>? held;
      final members = <(FamilyRelationshipsModel, UsersModel)>[];
      await start(
        tester,
        S11(
          load: () async =>
              held == null ? [members, null, null, <FamilyGroup>[]] : held.future,
        ),
      );
      expect(find.text('Bạn chưa ở nhóm gia đình nào.'), findsOneWidget);
      held = Completer<List<dynamic>>();
      final refresh = tester
          .widget<RefreshIndicator>(find.byType(RefreshIndicator))
          .onRefresh();
      await tester.pump();
      expect(find.text('Bạn chưa ở nhóm gia đình nào.'), findsOneWidget);
      held.complete([
        members, null, null,
        [const FamilyGroup('one', 'Gia đình của tôi', false, 7, 1),
         const FamilyGroup('two', 'Nhóm thứ hai', true, 5, 1)],
      ]);
      await refresh;
      await tester.pumpAndSettle();
      expect(find.text('Bạn chưa ở nhóm gia đình nào.'), findsNothing);
      expect(find.text('Gia đình của tôi'), findsWidgets);
      expect(find.text('Nhóm thứ hai'), findsOneWidget);
      await tester.tap(find.text('Nhóm thứ hai'));
      await tester.pumpAndSettle();
      expect(selectedGroupId, 'two');
      held = Completer<List<dynamic>>();
      final nextRefresh = tester
          .widget<RefreshIndicator>(find.byType(RefreshIndicator)).onRefresh();
      await tester.pump();
      expect(find.text('Nhóm thứ hai'), findsWidgets);
      held.complete([members, null, null, <FamilyGroup>[]]);
      await nextRefresh;
      await tester.pumpAndSettle();
      expect(selectedGroupId, isNull);
      expect(find.text('Bạn chưa ở nhóm gia đình nào.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
