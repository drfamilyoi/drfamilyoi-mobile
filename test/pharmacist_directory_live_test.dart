// DFOI-491: dược sĩ vào/ra ca → S31 đổi trong vài giây (broadcast Realtime của migration 167).
import 'dart:async';

import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_controller.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_models.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_repository.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/pharmacist_directory_live.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'consultation_test.dart' as fixture;

/// The cached page (BE caches 30 s) still says off duty; only a fresh read sees the change.
class LiveFake extends fixture.FakeConsultations implements FreshDirectoryReader {
  bool liveOnDuty = false;
  int cached = 0, fresh = 0;
  String? next;
  Completer<void>? holdDirectory;

  ConsultationPage<ConsultationPharmacist> _page(bool onDuty) => ConsultationPage(
        [
          ConsultationPharmacist(
            id: 'p1',
            name: 'DS Một',
            specialties: const [],
            rating: 0,
            ratingCount: 0,
            onDuty: onDuty,
          ),
        ],
        null,
        fixture.now,
        nextCursor: next,
        snapshotCursor: 'start',
      );

  @override
  Future<ConsultationPage<ConsultationPharmacist>> directory({String? afterId}) async {
    cached++;
    if (holdDirectory case final hold?) await hold.future;
    return _page(false);
  }

  @override
  Future<ConsultationPage<ConsultationPharmacist>> freshDirectory() async {
    fresh++;
    return _page(liveOnDuty);
  }
}

void main() {
  const newCard = ConsultationPharmacist(
    id: 'p2', name: 'DS Hai', specialties: [], rating: 0, ratingCount: 0, onDuty: true,
  );

  test('the 2-second fallback surfaces a new on-duty card outside the cached page', () {
    fakeAsync((async) {
      final repo = LiveFake();
      var onDuty = <ConsultationPharmacist>[];
      final c = ConsultationController(repo, readOnDuty: () async => onDuty);
      c.setVisible(true);
      async.flushMicrotasks();
      expect(c.pharmacists.single.onDuty, isFalse);
      onDuty = [newCard];
      async.elapse(const Duration(seconds: 2));
      expect(c.pharmacists.first.id, 'p2');
      expect(c.pharmacists.first.onDuty, isTrue);
      expect(repo.cached, 1);
      onDuty = [];
      async.elapse(const Duration(seconds: 2));
      expect(c.pharmacists.single.id, 'p1');
      c.dispose();
    });
  });

  test('a duty broadcast reads the current card immediately', () {
    fakeAsync((async) {
      final changes = StreamController<PharmacistDirectoryChange>.broadcast();
      final repo = LiveFake()..holdDirectory = Completer<void>();
      var onDuty = <ConsultationPharmacist>[];
      final c = ConsultationController(
        repo, directoryChanges: changes.stream, readOnDuty: () async => onDuty,
      );
      c.setVisible(true);
      async.flushMicrotasks();
      onDuty = [newCard];
      changes.add(const PharmacistDirectoryChange('p2', true));
      async.flushMicrotasks();
      expect(c.reading, isTrue);
      expect(c.pharmacists.first.id, 'p2');
      repo.holdDirectory!.complete();
      async.flushMicrotasks();
      c.dispose();
      changes.close();
    });
  });

  test('a duty broadcast flips the card at once, then re-reads page one past the cache', () {
    fakeAsync((async) {
      final repo = LiveFake();
      final changes = StreamController<PharmacistDirectoryChange>.broadcast();
      final c = ConsultationController(repo, directoryChanges: changes.stream);
      c.setVisible(true);
      async.flushMicrotasks();
      expect(c.pharmacists.single.onDuty, isFalse);

      repo.liveOnDuty = true;
      changes.add(const PharmacistDirectoryChange('p1', true));
      async.flushMicrotasks();
      expect(c.pharmacists.single.onDuty, isTrue, reason: 'patched before any read');
      expect(repo.fresh, 0);

      async.elapse(const Duration(seconds: 1));
      expect(repo.fresh, 1);
      expect(c.pharmacists.single.onDuty, isTrue);

      // A normal (cached, stale) read inside the override window does not flip it back.
      c.refresh();
      async.flushMicrotasks();
      expect(repo.cached, 2);
      expect(c.pharmacists.single.onDuty, isTrue);

      c.dispose();
      changes.close();
    });
  });

  test('with more pages loaded the card is patched but the list is not reset', () {
    fakeAsync((async) {
      final repo = LiveFake()..next = 'more';
      final changes = StreamController<PharmacistDirectoryChange>.broadcast();
      final c = ConsultationController(repo, directoryChanges: changes.stream);
      c.setVisible(true);
      async.flushMicrotasks();
      repo.next = 'more2';
      c.loadMorePharmacists();
      async.flushMicrotasks();

      changes.add(const PharmacistDirectoryChange('p1', true));
      async.elapse(const Duration(seconds: 1));
      expect(c.pharmacists.first.onDuty, isTrue);
      expect(repo.fresh, 0);

      c.dispose();
      changes.close();
    });
  });

  test('payload parsing ignores malformed messages', () {
    expect(PharmacistDirectoryChange.tryParse({'pharmacistId': 'x', 'onDuty': true})?.onDuty, isTrue);
    expect(PharmacistDirectoryChange.tryParse({'pharmacistId': 1, 'onDuty': true}), isNull);
    expect(PharmacistDirectoryChange.tryParse({'pharmacistId': 'x'}), isNull);
  });
}
