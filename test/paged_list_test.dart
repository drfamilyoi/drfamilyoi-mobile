import 'dart:async';

import 'package:drfamilyoi_mobile_pharmacist/core/ui/paged_list.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/design.dart' as pharm;
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart';
import 'package:drfamilyoi_mobile_pharmacist/widgets/page_refresh_gesture.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('builds rows lazily and prefetches once near the end', (
    tester,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final built = <int>{};
    final request = Completer<void>();
    var calls = 0;
    var hasMore = true;
    String? error;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 320,
            child: StatefulBuilder(
              builder: (_, setState) => CustomScrollView(
                controller: scroll,
                slivers: [
                  PagedSliverList(
                    itemCount: PagedSliverList.pageSize,
                    itemBuilder: (_, index) {
                      built.add(index);
                      return SizedBox(height: 64, child: Text('Row $index'));
                    },
                    footer: PageContinuation(
                      hasMore: hasMore,
                      loading: false,
                      error: error,
                      onLoad: () async {
                        if (++calls == 1) {
                          await request.future;
                          setState(() => error = 'Tải trang lỗi');
                        } else {
                          setState(() {
                            error = null;
                            hasMore = false;
                          });
                        }
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    expect(built.length, lessThan(PagedSliverList.pageSize));
    expect(find.text('Row 23'), findsNothing);
    scroll.jumpTo(scroll.position.maxScrollExtent - 280);
    await tester.pump();
    expect(calls, 0);
    scroll.jumpTo(scroll.position.maxScrollExtent - 200);
    await tester.pump();
    expect(calls, 1);
    scroll.jumpTo(scroll.position.maxScrollExtent);
    await tester.pump();
    expect(calls, 1);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    request.complete();
    await tester.pumpAndSettle();
    expect(find.text('Tải trang lỗi'), findsOneWidget);
    scroll.jumpTo(scroll.position.maxScrollExtent - 80);
    await tester.pump();
    scroll.jumpTo(scroll.position.maxScrollExtent);
    await tester.pump();
    expect(calls, 1, reason: 'An error needs an explicit retry');
    await tester.ensureVisible(find.text('Thử lại'));
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.text('Đã tải hết danh sách.'), findsOneWidget);
  });

  for (final pharmacist in [false, true]) {
    testWidgets(
      'sliver screen preserves its refresh slot (pharmacist: $pharmacist)',
      (tester) async {
        final slot = PageRefreshSlot();
        var refreshes = 0;
        Future<void> refresh() async {
          refreshes++;
        }

        const slivers = [SliverToBoxAdapter(child: SizedBox(height: 80))];
        await tester.pumpWidget(
          MaterialApp(
            home: PageRefreshTarget(
              slot: slot,
              child: pharmacist
                  ? pharm.PScreen(slivers: slivers, onRefresh: refresh)
                  : Screen.slivers(
                      masthead: const SizedBox.shrink(),
                      slivers: slivers,
                      onRefresh: refresh,
                    ),
            ),
          ),
        );
        expect(slot.current, isNotNull);
        await tester.drag(find.byType(CustomScrollView), const Offset(0, 350));
        await tester.pumpAndSettle();
        expect(refreshes, 1);
        await tester.pumpWidget(const SizedBox.shrink());
        expect(slot.current, isNull);
      },
    );
  }
}
