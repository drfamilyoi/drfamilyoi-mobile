import 'dart:convert';
import 'package:drfamilyoi_mobile_pharmacist/features/ai/medication_check.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/rx/meal_schedule.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/rx/medication_tasks.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_rx.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Widget _s19(Map<String, dynamic>? args) => MaterialApp(
      onGenerateRoute: (_) => MaterialPageRoute<void>(
        settings: RouteSettings(name: 's19', arguments: args),
        builder: (_) => const S19(),
      ),
    );

void main() {
  testWidgets('S19 gửi giờ gốc dù lịch đổi sau khi mở biểu mẫu', (tester) async {
    final requests = <http.Request>[];
    MedicationTasks.testClient = SupabaseClient('https://example.test', 'key',
      authOptions: const AuthClientOptions(autoRefreshToken: false), httpClient: MockClient((r) async {
      requests.add(r);
      return http.Response(jsonEncode({'code': '23514', 'message': 'MEDICATION_SCHEDULE_CHANGED'}), 400,
          headers: {'content-type': 'application/json'}, request: r);
    }));
    addTearDown(() => MedicationTasks.testClient = null);
    final slots = {'slot': '08:00:00'};
    await tester.pumpWidget(MaterialApp(
      onGenerateRoute: (_) => MaterialPageRoute<void>(
        settings: RouteSettings(name: 's19', arguments: {
          'id': 'p1', 'name': 'A', 'duration_days': 7, 'stock_quantity': 10,
          'alarm_times': ['08:00'], 'schedule_slots': slots,
        }),
        builder: (_) => S19(check: (_, _) async => const MedicationCheck()),
      ),
    ));
    await tester.pumpAndSettle();
    slots['slot'] = '09:00:00';
    await tester.tap(find.text('Lưu thay đổi'));
    await tester.pumpAndSettle();
    expect(requests.single.url.path, '/rest/v1/rpc/save_medication_schedule');
    expect(jsonDecode(requests.single.body)['p_previous_slots'], {'slot': '08:00:00'});
    expect(find.byType(S19), findsOneWidget);
  });

  testWidgets('203: đổi giờ ăn trong S19 giữ giờ gốc đã dời và lựa chọn trước ăn chưa lưu', (tester) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final requests = <http.Request>[];
    MedicationTasks.testClient = SupabaseClient('https://example.test', 'key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((r) async {
          requests.add(r);
          return http.Response(jsonEncode({'code': '23514', 'message': 'MEDICATION_SCHEDULE_CHANGED'}), 400,
              headers: {'content-type': 'application/json'}, request: r);
        }));
    addTearDown(() => MedicationTasks.testClient = null);
    await tester.pumpWidget(MaterialApp(
      scaffoldMessengerKey: scaffoldMessengerKey,
      onGenerateRoute: (settings) {
        if (settings.name == 's57') {
          return MaterialPageRoute<MealTimeChange>(
            builder: (context) => Scaffold(body: TextButton(
              onPressed: () => Navigator.of(context).pop((
                from: MealTimes.defaults,
                to: const MealTimes('06:00', '11:30', '18:30'),
              )),
              child: const Text('Dời bữa sáng'),
            )),
          );
        }
        return MaterialPageRoute<void>(
          settings: RouteSettings(name: 's19', arguments: {
            'id': 'p1', 'name': 'A', 'duration_days': 7, 'stock_quantity': 10,
            'dose_locked': true, 'schedule_mode': 'MEAL', 'meal_timing': 'Sau ăn',
            'alarm_times': ['08:15', '19:00'], 'alarm_meals': ['BREAKFAST', 'DINNER'],
            'schedule_slots': {'evening': '19:00:00', 'morning': '08:15:00'},
          }),
          builder: (_) => S19(loadMealTimes: () async => MealTimes.defaults, check: (_, _) async => const MedicationCheck()),
        );
      },
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byKey(const ValueKey('s19-rx-meal-timing')), matching: find.text('Trước ăn')));
    await tester.pumpAndSettle();
    expect(find.text('06:30 · trước bữa sáng'), findsOneWidget);
    await tester.tap(find.textContaining('Giờ ăn của bạn:'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dời bữa sáng'));
    await tester.pumpAndSettle();
    expect(find.text('05:30 · trước bữa sáng'), findsOneWidget);
    await tester.tap(find.text('Lưu thay đổi'));
    await tester.pumpAndSettle();
    final data = jsonDecode(requests.single.body);
    expect(data['p_previous_slots'], {'morning': '07:15:00', 'evening': '19:00:00'});
    expect(data['p_slots'], [
      {'id': 'morning', 'time': '05:30', 'meal': 'BREAKFAST'},
      {'id': 'evening', 'time': '18:00', 'meal': 'DINNER'},
    ]);
    expect(find.textContaining('Lịch uống đã thay đổi'), findsOneWidget);
  });

  testWidgets('203: không chọn trước bữa sáng khi 04:00 đã là đầu khung', (tester) async {
    await tester.pumpWidget(MaterialApp(
      scaffoldMessengerKey: scaffoldMessengerKey,
      onGenerateRoute: (_) => MaterialPageRoute<void>(
        settings: RouteSettings(name: 's19', arguments: {
          'id': 'p1', 'name': 'A', 'duration_days': 7, 'dose_locked': true,
          'schedule_mode': 'MEAL', 'meal_timing': 'Sau ăn',
          'alarm_times': ['04:30'], 'alarm_meals': ['BREAKFAST'],
        }),
        builder: (_) => S19(loadMealTimes: () async => const MealTimes('04:00', '11:30', '18:30')),
      ),
    ));
    await tester.pumpAndSettle();
    final before = find.descendant(of: find.byKey(const ValueKey('s19-rx-meal-timing')), matching: find.text('Trước ăn'));
    await tester.ensureVisible(before);
    await tester.pumpAndSettle();
    await tester.tap(before);
    await tester.pumpAndSettle();
    expect(find.textContaining('Cữ sáng phải trước giờ ăn 04:00'), findsOneWidget);
    expect(find.text('04:30 · sau bữa sáng'), findsOneWidget);
  });

  group('resizeTimes', () {
    List<String> resize(List<String> t, int n) => S19Times.resize(t, n);

    test('tăng số lần giữ giờ đã chỉnh tay', () {
      expect(resize(['07:30', '19:45'], 3), ['07:30', '14:00', '19:45']);
    });

    test('giảm số lần bỏ giờ muộn nhất, giữ giờ đã chỉnh', () {
      expect(resize(['06:15', '13:10', '21:40'], 2), ['06:15', '13:10']);
    });

    test('giờ mặc định đã có hết thì lấy giờ tròn còn trống', () {
      expect(resize(['08:00', '20:00'], 3), ['08:00', '14:00', '20:00']);
      expect(resize([], 2), ['08:00', '20:00']);
      expect(resize(['08:00', '14:00', '20:00'], 3), ['08:00', '14:00', '20:00']);
      final six = resize(['06:00', '09:00', '12:00', '15:00', '18:00'], 6);
      expect(six.toSet().length, 6);
    });
  });

  testWidgets('sửa thuốc cũ với số lần/ngày mới mà không kèm giờ: đủ giờ cho mọi cữ', (tester) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_s19({'id': 'p1', 'name': 'Augmentin', 'doses_per_day': 3, 'duration_days': 7}));
    await tester.pump();
    for (final t in ['08:00', '14:00', '20:00']) {
      expect(find.text(t), findsWidgets, reason: t);
    }
  });

  testWidgets('184: thuốc theo toa đã xác nhận — liều, số lần, số ngày chỉ xem; giờ vẫn đổi được', (tester) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_s19({
      'id': 'p1', 'name': 'Amoxicillin', 'dosage_per_time': '1', 'form': 'Viên nén', 'duration_days': 7,
      'schedule_mode': 'CUSTOM', 'alarm_times': ['07:30', '19:00'], 'dose_locked': true,
    }));
    await tester.pump();
    expect(find.byKey(const ValueKey('s19-dose-locked')), findsOneWidget);
    expect(find.byTooltip('Sửa tên thuốc'), findsNothing);
    expect(find.text('Thêm giờ khác'), findsNothing);
    expect(find.byTooltip('Bỏ lần uống 07:30'), findsNothing);
    expect(find.byType(IgnorePointer).evaluate().any((e) => (e.widget as IgnorePointer).ignoring), isTrue);
    // Chạm vào giờ vẫn mở bộ chọn giờ.
    await tester.tap(find.text('07:30'));
    await tester.pumpAndSettle();
    expect(find.byType(TimePickerDialog), findsOneWidget);
  });

  testWidgets('202: thuốc theo toa theo bữa — giữ số buổi, chọn trước/sau ăn, giờ từng buổi đổi được', (tester) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_s19({
      'id': 'p1', 'name': 'Augmentin', 'dosage_per_time': '1', 'form': 'Viên nén', 'duration_days': 7,
      'meal_timing': 'Sau ăn', 'schedule_mode': 'MEAL', 'dose_locked': true,
      'alarm_times': ['07:45', '12:00', '19:00'], 'alarm_meals': ['BREAKFAST', 'LUNCH', 'DINNER'],
    }));
    await tester.pump();
    expect(find.text('Giờ tự chọn'), findsNothing);
    // Giờ đã lưu của buổi sáng giữ nguyên, không tính lại từ giờ ăn.
    expect(find.text('07:45 · sau bữa sáng'), findsOneWidget);
    await tester.tap(find.descendant(of: find.byKey(const ValueKey('s19-rx-meal-timing')), matching: find.text('Trước ăn')));
    await tester.pump();
    expect(find.text('06:45 · trước bữa sáng'), findsOneWidget);
    expect(find.text('11:00 · trước bữa trưa'), findsOneWidget);
    await tester.tap(find.text('18:00 · trước bữa tối'));
    await tester.pumpAndSettle();
    expect(find.byType(TimePickerDialog), findsOneWidget);
  });

  testWidgets('184: thuốc tự thêm không bị khoá', (tester) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_s19({
      'id': 'p1', 'name': 'Amoxicillin', 'schedule_mode': 'CUSTOM', 'alarm_times': ['07:30', '19:00'],
    }));
    await tester.pump();
    expect(find.byKey(const ValueKey('s19-dose-locked')), findsNothing);
    expect(find.byTooltip('Sửa tên thuốc'), findsOneWidget);
    expect(find.text('Thêm giờ khác'), findsOneWidget);
  });

  testWidgets('201/202: thuốc từ đơn quét — thông tin khoá, giờ từng buổi và trước/sau ăn vẫn đổi được', (tester) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_s19({
      'id': 'p1',
      'from_cabinet': true,
      'name': 'Amoxicillin 500mg',
      'dosage_per_time': '1 viên',
      'form': 'Viên nén',
      'duration_days': 7,
      'schedule_mode': 'MEAL',
      'alarm_times': ['07:30', '19:00'],
      'alarm_meals': ['BREAKFAST', 'DINNER'],
      'stock_quantity': 14,
      'prescription_locked': true,
    }));
    await tester.pump();
    expect(find.text('Chi tiết thuốc'), findsOneWidget);
    expect(find.byKey(const ValueKey('s19-prescription-locked')), findsOneWidget);
    expect(
      find.text(
        'Thuốc được xác nhận từ đơn thuốc đã quét nên không thể chỉnh sửa thông tin thuốc. '
        'Bạn vẫn chọn được uống trước hay sau ăn, giờ của từng buổi và chuông báo thức.',
      ),
      findsOneWidget,
    );
    expect(find.text('Amoxicillin 500mg'), findsOneWidget);
    expect(find.text('Theo đơn quét'), findsOneWidget);
    expect(find.text('Chuông báo thức'), findsOneWidget);
    expect(find.text('Lưu'), findsOneWidget);
    expect(find.text('Lưu thay đổi'), findsNothing);
    expect(find.text('Giờ tự chọn'), findsNothing);
    expect(find.byTooltip('Sửa tên thuốc'), findsNothing);
    expect(find.text('Thêm giờ khác'), findsNothing);
    expect(find.byKey(const ValueKey('s19-tracking-actions')), findsOneWidget);

    // 202: trước ăn dời cả hai buổi 1 tiếng; chạm một buổi mở bộ chọn giờ.
    await tester.tap(find.descendant(of: find.byKey(const ValueKey('s19-rx-meal-timing')), matching: find.text('Trước ăn')));
    await tester.pump();
    expect(find.text('06:30 · trước bữa sáng'), findsOneWidget);
    expect(find.text('18:00 · trước bữa tối'), findsOneWidget);
    await tester.tap(find.text('06:30 · trước bữa sáng'));
    await tester.pumpAndSettle();
    expect(find.byType(TimePickerDialog), findsOneWidget);
  });

  testWidgets('201: thuốc từ đơn cho phép bật/tắt báo thức và lưu lại', (tester) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    String? savedId;
    bool? savedOfflineAlarm;
    bool? savedRemindBefore;
    Object? poppedResult;

    await tester.pumpWidget(MaterialApp(
      scaffoldMessengerKey: scaffoldMessengerKey,
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            poppedResult = await Navigator.of(context).pushNamed(
              's19',
              arguments: {
                'id': 'p1',
                'from_cabinet': true,
                'name': 'Amoxicillin 500mg',
                'dosage_per_time': '1 viên',
                'form': 'Viên nén',
                'duration_days': 7,
                'schedule_mode': 'MEAL',
                'alarm_times': ['07:30', '19:00'],
                'alarm_meals': ['BREAKFAST', 'DINNER'],
                'stock_quantity': 14,
                'offline_alarm': true,
                'remind_before': false,
                'prescription_locked': true,
              },
            );
          },
          child: const Text('Mở thuốc'),
        ),
      ),
      routes: {
        's19': (_) => S19(
          savePrescriptionAlarm: ({
            required String id,
            required bool offlineAlarm,
            required bool remindBefore,
          }) async {
            savedId = id;
            savedOfflineAlarm = offlineAlarm;
            savedRemindBefore = remindBefore;
          },
        ),
      },
    ));

    await tester.tap(find.text('Mở thuốc'));
    await tester.pumpAndSettle();

    // Bật báo thức sớm 5 phút.
    await tester.tap(find.text('Báo thức sớm 5 phút'));
    await tester.pump();
    // Tắt rồi bật lại chuông báo thức để kiểm tra ẩn/hiện tuỳ chọn báo sớm.
    await tester.tap(find.text('Chuông báo thức'));
    await tester.pump();
    expect(find.text('Báo thức sớm 5 phút'), findsNothing);

    await tester.tap(find.text('Lưu'));
    await tester.pumpAndSettle();

    expect(savedId, 'p1');
    expect(savedOfflineAlarm, isFalse);
    expect(savedRemindBefore, isTrue);
    expect(poppedResult, isA<Map<String, dynamic>>());
    expect((poppedResult as Map<String, dynamic>)['offline_alarm'], isFalse);
    expect((poppedResult as Map<String, dynamic>)['remind_before'], isTrue);
  });

  group('số ngày uống (DFOI-280)', () {
    String dmy(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
    // Ô số ngày là ô duy nhất có hậu tố "ngày"; ô "Hiện có" gợi ý cùng con số (liều × lần × ngày).
    Finder durationField() => find.widgetWithText(TextFormField, 'ngày');
    Finder durationShows(String s) => find.descendant(of: durationField(), matching: find.text(s));

    testWidgets('trợ lý AI / OCR gửi 10 ngày: ô điền sẵn 10, ngày cuối tính cả hôm nay', (tester) async {
      await tester.pumpWidget(_s19({'name': 'Augmentin', 'duration_days': 10, 'alarm_times': ['08:00', '20:00']}));
      await tester.pump();
      expect(durationShows('10'), findsOneWidget);
      final end = DateUtils.dateOnly(DateTime.now()).add(const Duration(days: 9));
      expect(find.text('Uống tới hết ngày ${dmy(end)}.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('thêm mới không có số ngày: ô trống, không mặc định 30', (tester) async {
      await tester.pumpWidget(_s19({'name': 'Augmentin', 'alarm_times': ['08:00']}));
      await tester.pump();
      expect(durationField(), findsOneWidget);
      expect(durationShows('30'), findsNothing);
      expect(find.textContaining('Nhập số ngày theo đơn'), findsOneWidget);
    });

    testWidgets('gõ số tự do; ngoài 1–365 thì báo đỏ', (tester) async {
      await tester.pumpWidget(_s19({'name': 'Augmentin', 'alarm_times': ['08:00']}));
      await tester.pump();
      await tester.enterText(durationField(), '12');
      await tester.pump();
      final end = DateUtils.dateOnly(DateTime.now()).add(const Duration(days: 11));
      expect(find.text('Uống tới hết ngày ${dmy(end)}.'), findsOneWidget);

      await tester.enterText(durationField(), '400');
      await tester.pump();
      expect(find.text('Số ngày uống từ 1 đến 365.'), findsOneWidget);
      await tester.enterText(durationField(), '0');
      await tester.pump();
      expect(find.text('Số ngày uống từ 1 đến 365.'), findsOneWidget);
      // Chỉ nhận chữ số, tối đa 3.
      await tester.enterText(durationField(), '7,5x');
      await tester.pump();
      expect(durationShows('75'), findsOneWidget);
    });

    testWidgets('Dài hạn: ô thành "Không giới hạn"; bỏ chọn thì số cũ còn nguyên', (tester) async {
      await tester.pumpWidget(_s19({'name': 'Amlodipine', 'duration_days': 14, 'alarm_times': ['08:00']}));
      await tester.pump();
      // Nút chọn "Theo bữa ăn / Giờ tự chọn" (081) đẩy ô này xuống dưới mép màn 800×600.
      await tester.ensureVisible(find.text('Dài hạn'));
      await tester.tap(find.text('Dài hạn'));
      await tester.pump();
      expect(find.text('Không giới hạn'), findsOneWidget);
      expect(find.textContaining('Không có ngày kết thúc'), findsOneWidget);
      expect(durationShows('14'), findsNothing);

      await tester.ensureVisible(find.text('Dài hạn'));
      await tester.tap(find.text('Dài hạn'));
      await tester.pump();
      expect(find.text('Không giới hạn'), findsNothing);
      expect(durationShows('14'), findsOneWidget);
    });

    testWidgets('lưu khi chưa có số ngày (không Dài hạn) thì báo, không lưu', (tester) async {
      await tester.pumpWidget(MaterialApp(
        scaffoldMessengerKey: scaffoldMessengerKey,
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          settings: const RouteSettings(name: 's19', arguments: {'name': 'Augmentin', 'alarm_times': ['08:00']}),
          builder: (_) => const S19(),
        ),
      ));
      await tester.pump();
      expect(find.text('Lưu thuốc').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Lưu thuốc'));
      await tester.pump();
      expect(find.text('Nhập số ngày uống từ 1 đến 365, hoặc chọn Dài hạn'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });
  });

  group('lịch theo bữa ăn (081)', () {
    const addTime = 'Thêm giờ khác';
    Widget s19(Map<String, dynamic> args, {MealTimes meals = MealTimes.defaults}) => MaterialApp(
          scaffoldMessengerKey: scaffoldMessengerKey,
          onGenerateRoute: (_) => MaterialPageRoute<void>(
            settings: RouteSettings(name: 's19', arguments: args),
            builder: (_) => S19(loadMealTimes: () async => meals),
          ),
        );

    test('giờ cữ theo bữa sắp theo giờ, bữa đi cặp', () {
      final s = S19Times.mealSlots({Meal.dinner, Meal.breakfast}, MealTimes.defaults, 30);
      expect(s.times, ['07:30', '19:00']);
      expect(s.meals, [Meal.breakfast, Meal.dinner]);
    });

    testWidgets('thêm mới: mặc định theo bữa ăn, 2 lần = sau bữa sáng và tối', (tester) async {
      await tester.pumpWidget(s19({'name': 'Metformin'}));
      await tester.pump();
      expect(find.text('07:30 · sau bữa sáng'), findsOneWidget);
      expect(find.text('19:00 · sau bữa tối'), findsOneWidget);
      expect(find.text(addTime), findsNothing);
      expect(find.text('Giờ ăn của bạn: 07:00 · 11:30 · 18:30 — Đổi'), findsOneWidget);
    });

    testWidgets('"Trước ăn" thì giờ lùi 30 phút trước bữa', (tester) async {
      await tester.pumpWidget(s19({'name': 'Metformin', 'meal_timing': 'Trước ăn'}));
      await tester.pump();
      expect(find.text('06:30 · trước bữa sáng'), findsOneWidget);
      expect(find.text('18:00 · trước bữa tối'), findsOneWidget);
    });

    testWidgets('chọn thêm bữa trưa; bữa cuối cùng không bỏ được', (tester) async {
      await tester.pumpWidget(s19({'name': 'Metformin'}));
      await tester.pump();
      await tester.ensureVisible(find.text('Trưa'));
      await tester.tap(find.text('Trưa'));
      await tester.pump();
      expect(find.text('12:00 · sau bữa trưa'), findsOneWidget);
      await tester.tap(find.text('Sáng'));
      await tester.tap(find.text('Tối'));
      await tester.pump();
      await tester.tap(find.text('Trưa'));
      await tester.pump();
      expect(find.text('12:00 · sau bữa trưa'), findsOneWidget);
    });

    testWidgets('chọn "Trước khi ngủ" chuyển sang giờ tự chọn', (tester) async {
      await tester.pumpWidget(s19({'name': 'Metformin'}));
      await tester.pump();
      await tester.ensureVisible(find.text('Sau ăn'));
      await tester.tap(find.text('Sau ăn'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Trước khi ngủ').last);
      await tester.pumpAndSettle();
      expect(find.text(addTime), findsOneWidget);
      expect(find.textContaining('· sau bữa'), findsNothing);
    });

    testWidgets('bấm "Giờ tự chọn" hiện lại số lần và giờ uống', (tester) async {
      await tester.pumpWidget(s19({'name': 'Metformin'}));
      await tester.pump();
      await tester.ensureVisible(find.text('Giờ tự chọn'));
      await tester.tap(find.text('Giờ tự chọn'));
      await tester.pump();
      expect(find.text(addTime), findsOneWidget);
    });

    testWidgets('trợ lý AI gửi giờ sẵn: mở ở giờ tự chọn, giữ nguyên giờ', (tester) async {
      await tester.pumpWidget(s19({'name': 'Metformin', 'alarm_times': ['06:00', '22:00'], 'meal_timing': 'Sau ăn'}));
      await tester.pump();
      expect(find.byTooltip('Bỏ lần uống 06:00'), findsOneWidget);
      expect(find.byTooltip('Bỏ lần uống 22:00'), findsOneWidget);
      expect(find.textContaining('· sau bữa'), findsNothing);
    });

    testWidgets('sửa thuốc theo bữa: đúng bữa đã lưu', (tester) async {
      await tester.pumpWidget(s19({
        'id': 'p1',
        'name': 'Metformin',
        'duration_days': 7,
        'schedule_mode': 'MEAL',
        'alarm_times': ['07:30:00', '12:00:00'],
        'alarm_meals': ['BREAKFAST', 'LUNCH'],
        'meal_timing': 'Sau ăn',
      }));
      await tester.pump();
      expect(find.text('07:30 · sau bữa sáng'), findsOneWidget);
      expect(find.text('12:00 · sau bữa trưa'), findsOneWidget);
      expect(find.textContaining('sau bữa tối'), findsNothing);
    });

    testWidgets('giờ ăn riêng của người dùng được dùng', (tester) async {
      await tester.pumpWidget(s19({'name': 'Metformin'}, meals: const MealTimes('06:00', '11:00', '17:30')));
      await tester.pump();
      expect(find.text('06:30 · sau bữa sáng'), findsOneWidget);
      expect(find.text('18:00 · sau bữa tối'), findsOneWidget);
    });
  });

  testWidgets('sửa từ tủ thuốc: hiện giờ một lần, giữ nút lưu khi mở liệu trình', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var checks = 0;
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) => TextButton(
        onPressed: () => Navigator.of(context).pushNamed('s19', arguments: {
          'id': 'p1', 'name': 'Growcell (Vitamin C 500mg)', 'duration_days': 7,
          'alarm_times': ['07:30'], 'stock_quantity': 6,
        }), child: const Text('Mở thuốc'),
      )),
      routes: {'s19': (_) => S19(check: (_, _) async { checks++; return null; })},
    ));
    await tester.tap(find.text('Mở thuốc'));
    await tester.pumpAndSettle();
    expect(find.text('07:30'), findsOneWidget);
    expect(find.text('Tên thuốc'), findsNothing);
    await tester.tap(find.byTooltip('Sửa tên thuốc'));
    await tester.pump();
    expect(find.text('Tên thuốc'), findsOneWidget);
    final save = find.text('Lưu thay đổi');
    final initial = tester.getCenter(save);
    final course = find.text('Thời gian dùng');
    await tester.ensureVisible(course);
    await tester.tap(course);
    await tester.pump();
    expect(find.text('Số ngày uống'), findsOneWidget);
    expect(tester.getCenter(save), initial);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(checks, 1);
    await tester.tap(find.byTooltip('Đóng'));
    await tester.pumpAndSettle();
    expect(find.text('Mở thuốc'), findsOneWidget);
  });

  testWidgets('sửa thuốc: không còn nút "Ngừng thuốc này" (Fu, 18/11/2026)', (tester) async {
    await tester.pumpWidget(_s19({'id': 'x', 'name': 'Augmentin', 'duration_days': 30, 'alarm_times': ['08:00']}));
    await tester.pump();
    await tester.scrollUntilVisible(find.text('Lưu thay đổi'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Lưu thay đổi'), findsOneWidget);
    expect(find.text('Ngừng thuốc này'), findsNothing);
    expect(find.textContaining('Xoá lịch nhắc'), findsNothing);
  });

  testWidgets('tiêu đề: thuốc đã lưu và thuốc đọc từ đơn (S22) là "Sửa thuốc", thêm tay là "Thêm thuốc"', (tester) async {
    await tester.pumpWidget(_s19({'name': 'Paracetamol', 'ocr_review': true, 'duration_days': 5}));
    await tester.pump();
    expect(find.text('Sửa thuốc'), findsOneWidget);
    expect(find.text('Thêm thuốc'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_s19({'id': 'p1', 'name': 'Paracetamol', 'duration_days': 5}));
    await tester.pump();
    expect(find.text('Sửa thuốc'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_s19(null));
    await tester.pump();
    expect(find.text('Thêm thuốc'), findsOneWidget);
  });
}
