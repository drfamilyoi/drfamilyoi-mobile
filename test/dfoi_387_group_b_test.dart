import 'package:drfamilyoi_mobile_pharmacist/features/rx/medication_tasks.dart';
import 'package:flutter_test/flutter_test.dart';

// DFOI-387 Group B regression bugs (S2): BUG-4 (dose taken early still rings) and
// BUG-5 (editing a time deleted that time's dose history).
void main() {
  group('alarmsToShift (BUG-4)', () {
    const day = 24 * 60 * 60 * 1000;
    final doseAt = DateTime(2026, 11, 10, 20, 0);
    final now = DateTime(2026, 11, 10, 9, 0);
    final end = DateTime(2026, 12, 31, 23, 59).millisecondsSinceEpoch;
    String payload(String scheduleId, String time) =>
        MedicationTasks.payloadForTest(1, 'Amlodipin', planId: 'p', scheduleId: scheduleId, time: time);
    Map alarm(int id, String scheduleId, DateTime at, {String time = '20:00'}) =>
        {'id': id, 'payload': payload(scheduleId, time), 'trigger_at': at.millisecondsSinceEpoch, 'end_at': end};

    test('taken early: the dose alarm and its 5-min-before alarm move to tomorrow', () {
      final armed = [
        alarm(1, 's1', doseAt),
        alarm(2, 's1', doseAt.subtract(const Duration(minutes: 5))),
        alarm(3, 's2', doseAt), // another dose at the same time: untouched
        alarm(4, 's1', DateTime(2026, 11, 10, 8, 0), time: '08:00'), // already rang today (fired re-arm is tomorrow anyway)
      ];
      final out = MedicationTasks.alarmsToShift(armed, scheduleId: 's1', doseAt: doseAt, now: now, forward: true);
      expect(out.map((a) => a.id), [1, 2]);
      expect(out.first.triggerAt, doseAt.millisecondsSinceEpoch + day);
    });

    test('alarm already moved to tomorrow (rang, or taken twice) is not moved again', () {
      final armed = [alarm(1, 's1', doseAt.add(const Duration(days: 1)))];
      expect(MedicationTasks.alarmsToShift(armed, scheduleId: 's1', doseAt: doseAt, now: now, forward: true), isEmpty);
    });

    test('undo before the dose time brings the alarm back to today', () {
      final armed = [alarm(1, 's1', doseAt.add(const Duration(days: 1)))];
      final out = MedicationTasks.alarmsToShift(armed, scheduleId: 's1', doseAt: doseAt, now: now, forward: false);
      expect(out.single.triggerAt, doseAt.millisecondsSinceEpoch);
    });

    test('undo after the dose time leaves tomorrow\'s alarm alone', () {
      final armed = [alarm(1, 's1', doseAt.add(const Duration(days: 1)))];
      final late = DateTime(2026, 11, 10, 21, 0);
      expect(MedicationTasks.alarmsToShift(armed, scheduleId: 's1', doseAt: doseAt, now: late, forward: false), isEmpty);
    });

    test('no schedule id (test alarm, alarm from before DFOI-312): nothing moves', () {
      final armed = [alarm(1, '', doseAt)];
      expect(MedicationTasks.alarmsToShift(armed, scheduleId: '', doseAt: doseAt, now: now, forward: true), isEmpty);
    });
  });

  group('planScheduleEdit (BUG-5)', () {
    test('changing one time moves that row in place, nothing deleted', () {
      final p = MedicationTasks.planScheduleEdit(
          [(id: 'a', minute: 8 * 60), (id: 'b', minute: 20 * 60)], [8 * 60, 21 * 60]);
      expect(p.keep, ['a']);
      expect(p.move.single, (id: 'b', from: 20 * 60, to: 21 * 60));
      expect(p.remove, isEmpty);
      expect(p.add, isEmpty);
    });

    test('same times in another order keep every row', () {
      final p = MedicationTasks.planScheduleEdit(
          [(id: 'a', minute: 8 * 60), (id: 'b', minute: 20 * 60)], [20 * 60, 8 * 60]);
      expect(p.keep, ['a', 'b']);
      expect(p.move, isEmpty);
    });

    test('moves pair earliest old with earliest new time', () {
      final p = MedicationTasks.planScheduleEdit(
          [(id: 'b', minute: 20 * 60), (id: 'a', minute: 8 * 60)], [9 * 60, 21 * 60]);
      expect(p.move, [(id: 'a', from: 8 * 60, to: 9 * 60), (id: 'b', from: 20 * 60, to: 21 * 60)]);
    });

    test('fewer times: extra rows are removed; more times: new ones are added', () {
      final fewer = MedicationTasks.planScheduleEdit(
          [(id: 'a', minute: 8 * 60), (id: 'b', minute: 12 * 60), (id: 'c', minute: 20 * 60)], [8 * 60, 18 * 60]);
      expect(fewer.keep, ['a']);
      expect(fewer.move.single, (id: 'b', from: 12 * 60, to: 18 * 60));
      expect(fewer.remove, ['c']);

      final more = MedicationTasks.planScheduleEdit([(id: 'a', minute: 8 * 60)], [8 * 60, 12 * 60, 20 * 60]);
      expect(more.keep, ['a']);
      expect(more.add, [12 * 60, 20 * 60]);
    });

    test('a duplicated old row is reused, not kept twice', () {
      final p = MedicationTasks.planScheduleEdit(
          [(id: 'a', minute: 8 * 60), (id: 'a2', minute: 8 * 60)], [8 * 60, 20 * 60]);
      expect(p.keep, ['a']);
      expect(p.move.single, (id: 'a2', from: 8 * 60, to: 20 * 60));
    });
  });
}
