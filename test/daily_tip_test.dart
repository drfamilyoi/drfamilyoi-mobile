import 'dart:io';

import 'package:drfamilyoi_mobile_pharmacist/data/models/daily_tips_model.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/daily_tips/daily_tip_card.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/daily_tips/daily_tip_repository.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/daily_tips/daily_tip_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const tipA = DailyTipsModel(
  id: '00000000-0000-0000-0000-000000000001',
  title: 'Mẹo A',
  content: 'Nội dung A',
  isActive: true,
);
const tipB = DailyTipsModel(
  id: '00000000-0000-0000-0000-000000000002',
  title: 'Mẹo B',
  content: 'Nội dung B',
  isActive: true,
);

class MemoryTipCache implements DailyTipCache {
  CachedDailyTip? value;

  @override
  Future<CachedDailyTip?> read() async => value;

  @override
  Future<void> write(CachedDailyTip selection) async => value = selection;
}

class FakeTipRepository implements DailyTipRepository {
  FakeTipRepository(this.tips, {this.failure});

  List<DailyTipsModel> tips;
  Object? failure;
  int calls = 0;

  @override
  Future<List<DailyTipsModel>> fetchActiveTips() async {
    calls++;
    if (failure != null) throw failure!;
    return tips;
  }
}

DailyTipService serviceFor({
  required FakeTipRepository repository,
  required MemoryTipCache cache,
  required DateTime Function() clock,
}) => DailyTipService(repository: repository, cache: cache, clock: clock);

void main() {
  test('quiet refresh retains the successful daily tip without a loading flash', () async {
    final controller = DailyTipController(DailyTipService(
      repository: FakeTipRepository([tipA]), cache: MemoryTipCache(),
      clock: () => DateTime(2026,10,19),
    ));
    await controller.load();
    final states = <DailyTipStatus>[];
    controller.addListener(() => states.add(controller.status));
    await controller.load(quiet: true);
    expect(states, [DailyTipStatus.success]);
    expect(controller.tip, tipA);
    controller.dispose();
  });
  group('DailyTipService', () {
    test('keeps the exact same tip for the same local date', () async {
      final cache = MemoryTipCache();
      final firstRepository = FakeTipRepository([tipA, tipB]);
      DateTime clock() => DateTime(2026, 10, 6, 8);

      final first = await serviceFor(
        repository: firstRepository,
        cache: cache,
        clock: clock,
      ).resolveToday();
      final reopenedRepository = FakeTipRepository([tipB]);
      final reopened = await serviceFor(
        repository: reopenedRepository,
        cache: cache,
        clock: clock,
      ).resolveToday();

      expect(reopened?.id, first?.id);
      expect(reopenedRepository.calls, 0);
    });

    test('selects again after the local date changes', () async {
      var now = DateTime(2026, 10, 6, 23, 59);
      final repository = FakeTipRepository([tipA, tipB]);
      final service = serviceFor(
        repository: repository,
        cache: MemoryTipCache(),
        clock: () => now,
      );

      final first = await service.resolveToday();
      now = DateTime(2026, 10, 7);
      final second = await service.resolveToday();

      expect(first?.id, isNot(second?.id));
      expect(repository.calls, 2);
    });

    test('uses a same-day cached tip while offline', () async {
      final cache = MemoryTipCache()
        ..value = const CachedDailyTip(dateKey: '2026-10-06', tip: tipA);
      final repository = FakeTipRepository(
        [],
        failure: const SocketException('offline'),
      );
      final result = await serviceFor(
        repository: repository,
        cache: cache,
        clock: () => DateTime(2026, 10, 6, 12),
      ).resolveToday();

      expect(result?.id, tipA.id);
      expect(repository.calls, 0);
    });

    test('returns null when there are no active tips', () async {
      final result = await serviceFor(
        repository: FakeTipRepository([]),
        cache: MemoryTipCache(),
        clock: () => DateTime(2026, 10, 6),
      ).resolveToday();
      expect(result, isNull);
    });
  });

  testWidgets('card exposes loading, content, empty, error, and retry states', (
    tester,
  ) async {
    final repository = FakeTipRepository([tipA]);
    final cache = MemoryTipCache();
    final controller = DailyTipController(
      serviceFor(
        repository: repository,
        cache: cache,
        clock: () => DateTime(2026, 10, 6),
      ),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DailyTipCard(controller: controller, onOpen: () {}),
        ),
      ),
    );
    expect(find.byKey(const Key('daily-tip-loading')), findsOneWidget);

    await controller.load();
    await tester.pump();
    expect(find.text(tipA.title), findsOneWidget);

    cache.value = null;
    repository.tips = [];
    await controller.load();
    await tester.pump();
    expect(find.byKey(const Key('daily-tip-empty')), findsOneWidget);

    cache.value = null;
    repository.failure = const SocketException('offline');
    await controller.load();
    await tester.pump();
    expect(find.byKey(const Key('daily-tip-error')), findsOneWidget);

    repository
      ..failure = null
      ..tips = [tipB];
    await tester.tap(find.byKey(const Key('daily-tip-retry')));
    await tester.pumpAndSettle();
    expect(find.text(tipB.title), findsOneWidget);
  });
}
