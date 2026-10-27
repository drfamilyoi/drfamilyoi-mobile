# Meal-Time Default Schedule Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** New medications get reminder times generated from the user's own Vietnamese meal times. A per-drug toggle switches to custom times, and changing meal times moves every meal-based schedule but leaves custom ones alone.

**Architecture:** Meal times live on `health_profiles` (own-row RLS already in place). A plan stores `schedule_mode` (`MEAL`/`CUSTOM`) and the offset from the meal; each schedule row stores which meal it follows. Dart derives slot times when S19 saves. One `set_meal_times` RPC saves the meal times and re-times every meal-based schedule of the caller in a single transaction, and the app then re-arms alarms with the existing `MedicationTasks.resyncAlarms()`.

**Tech Stack:** Flutter (Dart), Supabase Postgres (migration run by hand in the SQL editor), `flutter_test`.

**Spec:** No separate spec document. The requirement is the review-meeting ticket (06/10/2026, section 3, related to DFOI-40), quoted in Global Constraints.

## Global Constraints

- Ticket requirement, verbatim: "Encourage auto-generating reminder times from the user's Vietnamese meal times (breakfast / lunch / dinner). The system must still allow a separate custom schedule for drugs with special timing requirements."
- AC1: the user sets meal times once. Defaults are **07:00 / 11:30 / 18:30**.
- AC2: new schedules default to meal-based slots (before/after meal) derived from those times.
- AC3: a per-drug toggle switches to custom times (e.g. every 8h, bedtime, fasting).
- AC4: changing meal times updates all meal-based schedules, never custom ones.
- Offset from the meal, decided here: `Trước ăn` = −30 min, `Trong khi ăn` = 0, `Sau ăn` = +30 min. `Trước khi ngủ` and `Không phụ thuộc bữa ăn` have no meal offset, so they are custom only.
- Valid meal times, decided here: each between 01:00 and 23:00, ordered breakfast < lunch < dinner, each gap ≥ 90 minutes. That way meal ± 30 never wraps past midnight and slots never swap order.
- Work on a new branch from `origin/dev` in its own worktree (superpowers:using-git-worktrees). The main checkout has unrelated uncommitted work.
- Migration number **081**. 080 is the last one on `dev`, and no remote branch has 081. Add a row to the CLAUDE.md migration table in the same PR.
- New screen number **S57** (`'s57'`); S56 is the last route in `lib/prototype/app.dart`.
- UI copy is Vietnamese, code and comments follow the surrounding files, and icons use `PhosphorIcon(...)`, never `Icon(...)`.
- Never write `users.*` columns (CLAUDE.md "Ba thứ không được làm" #1). Meal times go to `health_profiles`.

## Review Focus

1. **Meal times change after today's slot already rang or was taken.** Expected: no second reminder log and no false missed-dose alert today. The RPC moves today's log for that slot to the new time instead of letting the reminders cron create a second one. Test: SQL scenario step in Task 1.
2. **Meal times that would collide or wrap** (lunch 08:00 after breakfast 07:30, breakfast 00:15). Expected: rejected with a clear message, both in S57 and by the RPC. Tests: Task 2 `validateMealTimes`, Task 1 scenario `invalid:` call.
3. **A custom plan, or a plan switched from MEAL to CUSTOM.** Expected: untouched by a meal-time change, and its logs are kept when switching. Tests: Task 1 scenario (custom plan unchanged), Task 3 `updateMedication` keeps rows by minute.
4. **A user with no `health_profiles` row** (only 15 of 36 users have one). Expected: S19 uses the defaults, and saving meal times creates the row. Tests: Task 2 `MealTimes.fromRow(null)`, Task 1 scenario upsert.
5. **AI (S30) or OCR prefill with explicit `alarm_times`.** Expected: the form opens in custom mode with those exact times, not overwritten by meal slots. Test: Task 4 widget test.

---

### Task 1: Migration 081 — meal times, plan mode, `set_meal_times`

**Files:**
- Create: `migrations/081_meal_time_schedules.sql`
- Modify: `CLAUDE.md` (migration table: add the 081 row after 080)

**Interfaces:**
- Produces (DB):
  - `health_profiles.breakfast_time`, `lunch_time`, `dinner_time`: `time not null`, defaults `'07:00'`, `'11:30'`, `'18:30'`.
  - `medication_plans.schedule_mode`: `text not null default 'CUSTOM'`, check `in ('MEAL','CUSTOM')`. Existing plans stay CUSTOM, so nothing moves silently.
  - `medication_plans.meal_offset_minutes`: `integer null`, check `between -60 and 60`.
  - `medication_schedules.meal`: `text null`, check `in ('BREAKFAST','LUNCH','DINNER')`.
  - `public.set_meal_times(p_breakfast time, p_lunch time, p_dinner time) returns integer`: the number of schedule rows re-timed. `security invoker`, `set search_path = ''`, execute granted to `authenticated` only.

- [ ] **Step 1: Write the migration file.** Header comment in the style of `migrations/080_group_missed_dose_minutes.sql`, wrapped in `begin; … commit;`, rerunnable (`add column if not exists`, constraints added in a `do $$ … if not exists (select 1 from pg_constraint …)` block, `create or replace function`). `health_profiles` already has table-level UPDATE for `authenticated`, so it needs no new grant. `set_meal_times` body:

```sql
-- 1. validate: each in [01:00, 23:00]; p_lunch - p_breakfast >= 90 min; p_dinner - p_lunch >= 90 min
--    else raise exception 'invalid: meal times must be ordered with 90 minutes between them'
-- 2. insert into public.health_profiles (user_id, breakfast_time, lunch_time, dinner_time)
--    values (auth.uid(), …) on conflict (user_id) do update set … ;
-- 3. with t as (
--      select s.id, s.reminder_time as old_time,
--             (case s.meal when 'BREAKFAST' then p_breakfast when 'LUNCH' then p_lunch else p_dinner end)
--               + make_interval(mins => p.meal_offset_minutes) as new_time
--        from public.medication_schedules s join public.medication_plans p on p.id = s.plan_id
--       where p.patient_id = auth.uid() and p.status = 'ACTIVE' and p.schedule_mode = 'MEAL'
--         and s.meal is not null and p.meal_offset_minutes is not null),
--    moved as (update public.medication_schedules s set reminder_time = t.new_time
--               from t where s.id = t.id and t.old_time <> t.new_time returning s.id),
--    logs as (update public.medication_logs l set scheduled_time = t.new_time
--               from t where l.schedule_id = t.id and t.old_time <> t.new_time
--                and l.scheduled_date = (now() at time zone 'Asia/Ho_Chi_Minh')::date
--                and l.scheduled_time = t.old_time
--                and not exists (select 1 from public.medication_logs x
--                                 where x.schedule_id = t.id and x.scheduled_date = l.scheduled_date
--                                   and x.scheduled_time = t.new_time))
--    select count(*) from moved;
```

  End the file with check queries: column defaults present, `has_function_privilege('authenticated','public.set_meal_times(time,time,time)','EXECUTE')` = true, `anon` = false.

- [ ] **Step 2: Dry-run on live inside a transaction that rolls back.** Paste the file body with `commit;` replaced by a scenario, then `rollback;`. The scenario impersonates one test user (`select set_config('request.jwt.claims', json_build_object('sub','<uid>','role','authenticated')::text, true); set local role authenticated;`). The user has one ACTIVE MEAL plan (offset +30, BREAKFAST and DINNER rows), one ACTIVE CUSTOM plan at 08:00, one INACTIVE MEAL plan, and a TAKEN log for today at the old breakfast slot. Then call `set_meal_times('06:30','11:30','19:00')`.
  Expected:
  - returns `2`
  - MEAL rows become 07:00 and 19:30
  - the CUSTOM row stays 08:00
  - the INACTIVE plan is unchanged
  - today's TAKEN log now has `scheduled_time = 07:00`
  - a `health_profiles` row exists for the user
  - `set_meal_times('07:30','08:00','18:30')` raises `invalid:`

- [ ] **Step 3: Run the migration on live only after the user approves** (live DB change). Then run the check queries at the end of the file and paste the output. Expected: defaults `07:00/11:30/18:30`, `authenticated` can execute, `anon` cannot.

- [ ] **Step 4: Add the CLAUDE.md row** for 081, in the style of the 080 row: what it adds, "Chạy trước khi cài bản app có nó (S19/S57 đọc cột mới)", "Chạy sau 080", and the run date.

- [ ] **Step 5: Commit**

```bash
git add migrations/081_meal_time_schedules.sql CLAUDE.md
git commit -m "feat(db): meal times, meal-based plan mode, set_meal_times (081)"
```

### Task 2: Meal schedule model and service

**Files:**
- Create: `lib/features/rx/meal_schedule.dart`
- Test: `test/meal_schedule_test.dart`

**Interfaces:**
- Produces:
  - `enum Meal { breakfast, lunch, dinner }` with `String get code` (`'BREAKFAST'`, `'LUNCH'`, `'DINNER'`), `String get label` (`'Sáng'`, `'Trưa'`, `'Tối'`), and `static Meal? fromCode(String? code)`.
  - `class MealTimes { final String breakfast, lunch, dinner; const MealTimes(this.breakfast, this.lunch, this.dinner); }` (`'HH:mm'`, equality by value so tests can compare). It has `static const defaults = MealTimes('07:00','11:30','18:30')`, `factory MealTimes.fromRow(Map<String, dynamic>? row)` (null row or null fields → defaults; trims `'07:00:00'` to `'07:00'`), and `String of(Meal m)`.
  - `int? mealOffsetFor(String mealTiming)`: `'Trước ăn'` → −30, `'Trong khi ăn'` → 0, `'Sau ăn'` → 30, anything else → null.
  - `List<Meal> defaultMeals(int dosesPerDay)`: 1 → `[breakfast]`, 2 → `[breakfast, dinner]`, 3 or more → all three.
  - `String mealSlotTime(Meal meal, MealTimes times, int offset)`: `'HH:mm'`.
  - `String? validateMealTimes(MealTimes t)`: null when valid. Otherwise the exact copy `'Giờ ăn phải trong khoảng 01:00–23:00.'` or `'Giờ ăn phải theo thứ tự sáng → trưa → tối, cách nhau ít nhất 1 tiếng 30 phút.'`.
  - `Future<MealTimes> loadMealTimes()`: selects `breakfast_time, lunch_time, dinner_time` from `health_profiles` for the current user with `.maybeSingle()`, then `MealTimes.fromRow`.
  - `Future<int> saveMealTimes(MealTimes t)`: calls `rpc('set_meal_times', params: {'p_breakfast': …, 'p_lunch': …, 'p_dinner': …})` and returns the count.

- [ ] **Step 1: Write the failing tests** in `test/meal_schedule_test.dart`:

```dart
expect(MealTimes.fromRow(null).breakfast, '07:00');
expect(MealTimes.fromRow({'breakfast_time': '06:45:00', 'lunch_time': null, 'dinner_time': '19:00:00'}).lunch, '11:30');
expect(mealSlotTime(Meal.breakfast, MealTimes.defaults, 30), '07:30');
expect(mealSlotTime(Meal.dinner, MealTimes.defaults, -30), '18:00');
expect(mealOffsetFor('Trước khi ngủ'), isNull);
expect(defaultMeals(2), [Meal.breakfast, Meal.dinner]);
expect(validateMealTimes(const MealTimes('07:30', '08:00', '18:30')), contains('theo thứ tự'));
expect(validateMealTimes(const MealTimes('00:30', '11:30', '18:30')), contains('01:00–23:00'));
expect(validateMealTimes(MealTimes.defaults), isNull);
expect(Meal.fromCode('LUNCH'), Meal.lunch);
```

- [ ] **Step 2: Run them and confirm they fail.** Run: `flutter test test/meal_schedule_test.dart`. Expected: compile error, `meal_schedule.dart` not found.

- [ ] **Step 3: Implement `lib/features/rx/meal_schedule.dart`** with the signatures above. Put the I/O functions at the bottom, using `Supabase.instance.client` the way `family_service.dart` does.

- [ ] **Step 4: Run the tests and confirm they pass.** Run: `flutter test test/meal_schedule_test.dart`. Expected: `All tests passed!`

- [ ] **Step 5: Commit**

```bash
git add lib/features/rx/meal_schedule.dart test/meal_schedule_test.dart
git commit -m "feat(rx): meal times model, slot derivation and validation"
```

### Task 3: Persist the mode and meal per slot in `MedicationTasks`

**Files:**
- Modify: `lib/features/rx/medication_tasks.dart` (`saveMedication`, `updateMedication`, `_insertSlots`, `fetchMedications`)
- Test: `test/medication_alarm_test.dart` (only if a pure helper is extracted; otherwise covered by Task 4)

**Interfaces:**
- Consumes: `Meal` from Task 2.
- Produces:
  - `saveMedication(…, {String scheduleMode = 'CUSTOM', int? mealOffsetMinutes, List<Meal?>? slotMeals})` and the same three named parameters on `updateMedication`. `slotMeals` is index-aligned with `alarmTimes`.
  - `_insertSlots(String planId, List<String> times, [List<Meal?>? meals])` writes `meal: meals?[i]?.code`.
  - `fetchMedications()` adds `'schedule_mode'` (String) and `'alarm_meals'` (`List<String?>`, aligned with `'alarm_times'`) to each map; the nested select becomes `medication_schedules(reminder_time, meal)`.

- [ ] **Step 1: Write `schedule_mode` and `meal_offset_minutes`** in both the insert and update maps. In CUSTOM mode, write `meal_offset_minutes: null`.

- [ ] **Step 2: Store the meal on each slot.** Pass `slotMeals` through `_insertSlots`. In `updateMedication`, kept rows are still matched by minute, as today, so logs survive a mode switch. For a kept row whose `meal` differs from the wanted one, issue `update({'meal': …}).eq('id', …)`. Switching to CUSTOM sets `meal` to null on kept rows.

- [ ] **Step 3: Return the mode and meals from `fetchMedications`.** Sort `alarm_meals` together with `alarm_times` so the two lists stay aligned.

- [ ] **Step 4: Analyze.** Run: `flutter analyze lib/features/rx/medication_tasks.dart`. Expected: `No issues found!`

- [ ] **Step 5: Commit**

```bash
git add lib/features/rx/medication_tasks.dart
git commit -m "feat(rx): save schedule mode and meal per slot"
```

### Task 4: S19 — meal-based mode by default, custom toggle

**Files:**
- Modify: `lib/prototype/screens/screens_rx.dart` (`S19`, `_S19State`, the `SỐ LẦN MỖI NGÀY` / `GIỜ UỐNG` / `BỮA ĂN` sections)
- Test: `test/s19_form_test.dart`

**Interfaces:**
- Consumes: Task 2 (`MealTimes`, `Meal`, `mealOffsetFor`, `defaultMeals`, `mealSlotTime`, `loadMealTimes`) and Task 3 (`scheduleMode`, `mealOffsetMinutes`, `slotMeals`, plus `fetchMedications` keys `schedule_mode`, `alarm_meals`).
- Produces: `const S19({super.key, this.searchDrugs, this.loadMealTimes})`, where `final Future<MealTimes> Function()? loadMealTimes` is a test seam like `searchDrugs`; the app uses `loadMealTimes()` from Task 2.

Behaviour:
- **New plan with no `alarm_times` arg:** opens in **Theo bữa ăn** mode with `defaultMeals(doses)` and offset `mealOffsetFor(_selectedMeal)`.
- **Prefill args with `alarm_times`, or an edit arg with `schedule_mode != 'MEAL'`:** opens in **Giờ tự chọn** mode, with exactly today's UI.
- **Top control:** `Segmented(['Theo bữa ăn', 'Giờ tự chọn'])` above `SỐ LẦN MỖI NGÀY`.
- **Meal mode:**
  - Replaces the count row and the time rows with three toggle chips `Sáng`/`Trưa`/`Tối` (at least one stays selected).
  - Under the chips, one read-only line per selected meal: `'07:30 · sau bữa sáng'`, `'07:00 · trước bữa sáng'` or `'07:00 · trong bữa sáng'`.
  - A link line `'Giờ ăn của bạn: 07:00 · 11:30 · 18:30 — Đổi'` opens `'s57'`; when it returns, the meal times reload.
  - The `BỮA ĂN` dropdown keeps all five options. Picking `Trước khi ngủ` or `Không phụ thuộc bữa ăn` switches to custom mode and shows a toast `'Lịch này cần giờ tự chọn'`.
- **Save:** meal mode sends `alarmTimes` = the derived times sorted ascending, `slotMeals` aligned to them, `scheduleMode: 'MEAL'`, `mealOffsetMinutes`, and `dosesPerDay` = the number of selected meals.

- [ ] **Step 1: Write the failing widget tests** in `test/s19_form_test.dart`. Use a new `_s19(args, {MealTimes? meals})` helper that passes `loadMealTimes: () async => meals ?? MealTimes.defaults`.

```dart
testWidgets('thêm mới: mặc định theo bữa ăn, 2 lần = sau bữa sáng và tối', …
  expect(find.text('07:30 · sau bữa sáng'), findsOneWidget);
  expect(find.text('19:00 · sau bữa tối'), findsOneWidget);
testWidgets('đổi "Trước ăn" thì giờ lùi 30 phút trước bữa', …
  expect(find.text('06:30 · trước bữa sáng'), findsOneWidget);
testWidgets('chọn "Trước khi ngủ" chuyển sang giờ tự chọn', …
  expect(find.text('SỐ LẦN MỖI NGÀY'), findsOneWidget);
testWidgets('trợ lý AI gửi giờ sẵn: mở ở giờ tự chọn, giữ nguyên giờ', … args {'alarm_times': ['06:00', '22:00'], 'meal_timing': 'Sau ăn'}
  expect(find.text('06:00'), findsOneWidget); expect(find.text('22:00'), findsOneWidget);
testWidgets('sửa thuốc theo bữa: chip đúng bữa đã lưu', … args {'id': 'p1', 'schedule_mode': 'MEAL', 'alarm_times': ['07:30', '12:00'], 'alarm_meals': ['BREAKFAST', 'LUNCH'], 'meal_timing': 'Sau ăn'}
  expect(find.text('12:00 · sau bữa trưa'), findsOneWidget);
testWidgets('giờ ăn riêng của người dùng được dùng', … meals: MealTimes('06:00', '11:00', '17:30')
  expect(find.text('06:30 · sau bữa sáng'), findsOneWidget);
```

- [ ] **Step 2: Run them and confirm they fail.** Run: `flutter test test/s19_form_test.dart`. Expected: the new tests fail; the existing `resizeTimes` and `DFOI-280` tests still pass.

- [ ] **Step 3: Implement it in `_S19State`.** Add state fields `bool _mealMode`, `Set<Meal> _meals`, `MealTimes _mealTimes = MealTimes.defaults`. Load the meal times once in `initState`. Decide the starting mode in the existing `if (!_initialized)` block, using the rules above.

- [ ] **Step 4: Run the tests and confirm they pass.** Run: `flutter test test/s19_form_test.dart test/s19_dictionary_test.dart test/ai_schedule_test.dart`. Expected: `All tests passed!`

- [ ] **Step 5: Commit**

```bash
git add lib/prototype/screens/screens_rx.dart test/s19_form_test.dart
git commit -m "feat(s19): meal-based reminder times by default, custom toggle"
```

### Task 5: S57 "Giờ ăn" and the entry from the profile screen

**Files:**
- Modify: `lib/prototype/screens/screens_rx.dart` (add `S57` after `S19`)
- Modify: `lib/prototype/app.dart` (route `'s57': (_) => const S57()`)
- Modify: `lib/prototype/screens/screens_profile.dart` (`S07`, `SỨC KHỎE` section: add a `HairlineRow(title: 'Giờ ăn', subtitle: '<b> · <l> · <d> — lịch theo bữa tự đổi theo', chevron: true, onTap: () => go(context, 's57'))`)
- Test: `test/s57_meal_times_test.dart`

**Interfaces:**
- Consumes: Task 2 (`MealTimes`, `validateMealTimes`, `loadMealTimes`, `saveMealTimes`) and `MedicationTasks.resyncAlarms()`.
- Produces: `const S57({super.key, this.load, this.save})`, test seams with `Future<MealTimes> Function()? load` and `Future<int> Function(MealTimes)? save`.

Behaviour:
- **Layout:** `Masthead(kicker: 'GIỜ ĂN', title: 'Giờ ăn của bạn', back: true)`, then three rows (Sáng / Trưa / Tối), each opening `showTimePicker`.
- **Validation:** an invalid combination shows the `validateMealTimes` message in red under the rows, and **Lưu** is disabled.
- **Save:** calls `save`, then `MedicationTasks.resyncAlarms()` (skipped when a test seam is injected), shows the toast `'Đã cập nhật giờ ăn · <n> lịch đổi theo'`, then pops `true`.
- **Network error:** toast `'Chưa lưu được — kiểm tra kết nối mạng rồi thử lại.'` with `error: true`; the screen stays open.

- [ ] **Step 1: Write the failing widget tests** in `test/s57_meal_times_test.dart`:

```dart
testWidgets('mở ra hiện giờ đang lưu', … load: () async => const MealTimes('06:30', '11:00', '18:00')
  expect(find.text('06:30'), findsOneWidget);
testWidgets('giờ sai thứ tự: báo lỗi, không cho lưu', … load returns MealTimes('07:30', '08:00', '18:30')
  expect(find.textContaining('theo thứ tự'), findsOneWidget);
  await tester.tap(find.text('Lưu')); expect(saved, isEmpty);
testWidgets('lưu gọi save với giờ đang hiện', …
  await tester.tap(find.text('Lưu')); await tester.pumpAndSettle();
  expect(saved.single.dinner, '18:30');
```

- [ ] **Step 2: Run them and confirm they fail.** Run: `flutter test test/s57_meal_times_test.dart`. Expected: compile error, `S57` not defined.

- [ ] **Step 3: Implement `S57`, the route and the S07 row.** The S07 subtitle reads its times through `loadMealTimes()` inside S07's existing profile load. If that load fails, show the defaults.

- [ ] **Step 4: Run the tests and analyze.** Run: `flutter test test/s57_meal_times_test.dart test/meal_schedule_test.dart test/s19_form_test.dart` and then `flutter analyze`. Expected: tests pass; analyze shows no new issues compared with `origin/dev`.

- [ ] **Step 5: Commit**

```bash
git add lib/prototype/screens/screens_rx.dart lib/prototype/app.dart lib/prototype/screens/screens_profile.dart test/s57_meal_times_test.dart
git commit -m "feat(s57): set meal times once; meal-based schedules follow"
```

### Task 6: End-to-end check on a device

**Files:** none. This is verification only.

- [ ] **Step 1: Confirm 081 is on live** (Task 1 Step 3). The app must not be installed before then: S19 and S57 read the new columns.
- [ ] **Step 2: On a phone, add a medication with the defaults.** Expected: S19 shows `07:30 · sau bữa sáng` and `19:00 · sau bữa tối`; after saving, S18 lists 07:30 and 19:00.
- [ ] **Step 3: Add a second medication in Giờ tự chọn mode at 22:00 (`Trước khi ngủ`).**
- [ ] **Step 4: In S57, change dinner to 19:30.** Expected: the toast says 1 schedule changed; the first drug's evening slot is now 20:00; the 22:00 drug is unchanged; `listAlarms` (or the next ring) fires at 20:00, not 19:00.
- [ ] **Step 5: Record the result in the PR description**, including anything that did not behave as expected.
