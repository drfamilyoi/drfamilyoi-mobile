// DFOI-26 · P11 là một màn, hai trạng thái theo on_duty (BR-59), và nút đổi
// trạng thái lưu thật.
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_api.dart' show ConsultSession;
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/app.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/backend.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/earnings_repo.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/pharmacist_repo.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/design.dart' show DutyBadge;
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/duty.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

PharmProfile _profile({bool onDuty = false, bool suspended = false}) => PharmProfile(
    fullName: 'DS. Lê Thu Hà', licenceNumber: '01-1/HN', onDuty: onDuty, suspended: suspended);

/// Mặc định bật "giảm chuyển động": vòng sóng của badge lặp mãi, không thì
/// pumpAndSettle không bao giờ dừng. Test hiệu ứng tắt nó và tự bơm thời gian.
Future<void> _pump(WidgetTester tester, Widget screen, {bool reduceMotion = true}) async {
  GoogleFonts.config.allowRuntimeFetching = false;
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    builder: (c, child) => MediaQuery(
        data: MediaQuery.of(c).copyWith(disableAnimations: reduceMotion), child: child!),
    onGenerateRoute: (s) => s.name == '/'
        ? MaterialPageRoute(builder: (_) => screen, settings: s)
        : PageRouteBuilder(
            opaque: false, pageBuilder: (c, _, _) => kRoutes[s.name]!(c), settings: s),
  ));
  if (reduceMotion) await tester.pumpAndSettle();
}

ConsultSession _done(DateTime endedAt) => ConsultSession(
    id: '${endedAt.microsecondsSinceEpoch}',
    status: 'COMPLETED',
    topic: 't',
    patientId: 'p',
    pharmacistId: 'ph',
    patientName: 'n',
    pharmacistName: 'ph',
    endedAt: endedAt);

void main() {
  testWidgets('ca tạm dừng cho tới khi thiết bị xác nhận', (tester) async {
    var state = PharmacistDutyState.confirm;
    final actions = <String>[];
    await _pump(tester, P11DutyConsole(
      load: () async => _profile(onDuty: true),
      duty: (action) async {
        if (action != 'STATUS') {
          actions.add(action);
          state = PharmacistDutyState.on;
        }
        return state;
      },
    ));
    expect(find.textContaining('Yêu cầu mới đang tạm dừng'), findsOneWidget);
    expect(find.text('Vào ca'), findsNothing);
    await tester.tap(find.text('Tôi vẫn đang trực'));
    await tester.pumpAndSettle();
    expect(actions, ['CONFIRM']);
    expect(find.text('Đang trong ca'), findsOneWidget);
  });

  testWidgets('máy thứ hai cần chủ động chuyển ca', (tester) async {
    var state = PharmacistDutyState.otherDevice;
    final actions = <String>[];
    await _pump(tester, P11DutyConsole(
      load: () async => _profile(onDuty: true),
      duty: (action) async {
        if (action != 'STATUS') {
          actions.add(action);
          state = PharmacistDutyState.on;
        }
        return state;
      },
    ));
    expect(find.text('Tôi vẫn đang trực'), findsNothing);
    await tester.tap(find.text('Chuyển ca sang máy này'));
    await tester.pumpAndSettle();
    expect(actions, ['TAKEOVER']);
    expect(find.text('Đang trong ca'), findsOneWidget);
  });

  testWidgets('ngoài ca trong dữ liệu thì màn đỏ, có tên thật', (tester) async {
    await _pump(tester, P11DutyConsole(load: () async => _profile(), save: (_) async {}));
    expect(find.text('Ngoài ca'), findsOneWidget);
    expect(find.text('DS. Lê Thu Hà'), findsOneWidget);
    expect(find.text('Vào ca'), findsOneWidget);
  });

  testWidgets('Vào ca: một chạm, lưu true, màn đổi xanh', (tester) async {
    final saved = <bool>[];
    await _pump(tester,
        P11DutyConsole(load: () async => _profile(), save: (v) async => saved.add(v)));
    await tester.tap(find.text('Vào ca'));
    await tester.pumpAndSettle();
    expect(saved, [true]);
    expect(find.text('Đang trong ca'), findsOneWidget);
  });

  testWidgets('lưu hỏng thì trả về trạng thái cũ và báo lỗi', (tester) async {
    await _pump(
        tester,
        P11DutyConsole(
            load: () async => _profile(),
            save: (_) async => throw const PharmError('Mất kết nối tới máy chủ.')));
    await tester.tap(find.text('Vào ca'));
    await tester.pumpAndSettle();
    expect(find.text('Ngoài ca'), findsOneWidget);
    expect(find.text('Mất kết nối tới máy chủ.'), findsOneWidget);
  });

  testWidgets('chỉ một điều khiển: dòng trạng thái ở header không bấm được', (tester) async {
    final saved = <bool>[];
    await _pump(tester,
        P11DutyConsole(load: () async => _profile(onDuty: true), save: (v) async => saved.add(v)));
    expect(find.byType(DutyBadge), findsNothing);
    await tester.tap(find.text('Đang trong ca'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text('Trạng thái trực'), findsNothing);
    expect(saved, isEmpty);
    expect(find.text('Ra ca'), findsOneWidget);
  });

  testWidgets('đang tạm ngưng thì không đổi được trạng thái (BR-12)', (tester) async {
    final saved = <bool>[];
    await _pump(
        tester,
        P11DutyConsole(
            load: () async => _profile(suspended: true), save: (v) async => saved.add(v)));
    await tester.tap(find.text('Vào ca'));
    await tester.pumpAndSettle();
    expect(saved, isEmpty);
    expect(find.text('Ngoài ca'), findsOneWidget);
  });

  test('phiên tính tiền đếm theo ngày giờ Việt Nam', () {
    final n = DutyNumbers([(DateTime.utc(2026, 10, 10, 17, 30), 60000), (DateTime.utc(2026, 9, 30, 9), 30000)], null);
    expect(n.payableOn(DateTime(2026, 10, 11)), 1);
    expect(n.earnedOn(DateTime(2026, 10, 11)), 60000);
    expect(n.payableOn(DateTime(2026, 10, 10)), 0);
    expect(n.earnedIn(DateTime(2026, 9)), 30000);
  });

  DateTime at(DateTime vnDate) => DateTime.utc(vnDate.year, vnDate.month, vnDate.day, 3);

  testWidgets('đầu màn: số phiên, thu nhập hôm nay và tạm tính tháng từ dữ liệu', (tester) async {
    final today = vnDay();
    final failed = Payout(id: 'po', period: DateTime(2026, 9), grossVnd: 105000, commissionRate: 0.3, commissionVnd: 31500, netVnd: 73500, status: 'FAILED', attempts: 1, createdAt: DateTime(2026, 10, 5));
    await _pump(
        tester,
        P11DutyConsole(
            load: () async => _profile(onDuty: true),
            save: (_) async {},
            loadNumbers: () async => DutyNumbers([(at(today), 30000), (at(today), 30000)], failed)));
    expect(find.text('2 phiên', findRichText: true), findsOneWidget);
    expect(find.text('60.000 đ', findRichText: true), findsNWidgets(2), reason: 'hôm nay và cả tháng');
    expect(find.textContaining('120.000'), findsNothing, reason: 'không còn số cứng');
    expect(find.text('Kỳ T09 · 73.500 đ · chuyển lỗi, hệ thống thử lại', findRichText: true), findsOneWidget);
  });

  testWidgets('không có kỳ chờ trả thì không có dòng chi trả', (tester) async {
    await _pump(
        tester,
        P11DutyConsole(
            load: () async => _profile(onDuty: true),
            save: (_) async {},
            loadNumbers: () async => const DutyNumbers([], null)));
    expect(find.textContaining('Kỳ T', findRichText: true), findsNothing);
    expect(find.text('0 phiên', findRichText: true), findsOneWidget);
  });

  testWidgets('số liệu tải hỏng: hiện "—", nút trực vẫn dùng được', (tester) async {
    final saved = <bool>[];
    await _pump(
        tester,
        P11DutyConsole(
            load: () async => _profile(),
            save: (v) async => saved.add(v),
            loadNumbers: () async => throw Exception('offline')));
    expect(find.text('—', findRichText: true), findsWidgets);
    await tester.tap(find.text('Vào ca'));
    await tester.pumpAndSettle();
    expect(saved, [true]);
  });

  testWidgets('hiệu ứng: số đếm dần lên tới đúng giá trị, chấm trong ca có vòng sóng',
      (tester) async {
    final today = vnDay();
    await _pump(
        tester,
        reduceMotion: false,
        P11DutyConsole(
            load: () async => _profile(onDuty: true),
            save: (_) async {},
            loadNumbers: () async => DutyNumbers([for (var i = 0; i < 7; i++) (at(today), 30000)], null)));
    await tester.pump(); // dữ liệu về
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('210.000 đ', findRichText: true), findsNothing, reason: 'đang đếm');
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('7 phiên', findRichText: true), findsOneWidget);
    expect(find.text('210.000 đ', findRichText: true), findsNWidgets(2));
    expect(tester.hasRunningAnimations, isTrue, reason: 'vòng sóng lặp mãi');
  });

  testWidgets('giảm chuyển động: số hiện ngay, vòng sóng đứng yên', (tester) async {
    await _pump(
        tester,
        P11DutyConsole(
            load: () async => _profile(onDuty: true),
            save: (_) async {},
            loadNumbers: () async => DutyNumbers([(at(vnDay()), 30000)], null)));
    expect(find.text('30.000 đ', findRichText: true), findsNWidgets(2));
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('nút "Ra ca" ở chân màn mở sheet p13, chọn xong mới lưu', (tester) async {
    final saved = <bool>[];
    await _pump(tester,
        P11DutyConsole(load: () async => _profile(onDuty: true), save: (v) async => saved.add(v)));
    await tester.tap(find.text('Ra ca'));
    await tester.pumpAndSettle();
    expect(find.text('Trạng thái trực'), findsOneWidget);
    expect(find.text('Phiên đang mở vẫn cần bạn trả lời.'), findsOneWidget);
    expect(saved, isEmpty);
    await tester.tap(find.text('Ngoài ca'));
    await tester.pumpAndSettle();
    expect(saved, [false]);
    expect(find.text('Vào ca'), findsOneWidget, reason: 'cùng chỗ, đổi thành nút vào ca');
  });

  testWidgets('ô tra thuốc mở p35, bàn phím bật sẵn', (tester) async {
    await _pump(tester, P11DutyConsole(load: () async => _profile(onDuty: true), save: (_) async {}));
    await tester.tap(find.text('Tra thuốc'));
    await tester.pumpAndSettle();
    final field = tester.widget<EditableText>(find.byType(EditableText));
    expect(field.focusNode.hasFocus, isTrue);
  });

  testWidgets('status bar: đầu màn sáng (v2) nên icon tối, cả khi sang dược thư rồi quay lại',
      (tester) async {
    // Vùng status bar như máy thật; mặc định của test là 0 px và StatusBar
    // cao 0 thì Flutter không dò thấy nó.
    tester.view.padding = const FakeViewPadding(top: 48);
    await _pump(tester, P11DutyConsole(load: () async => _profile(onDuty: true), save: (_) async {}));
    expect(SystemChrome.latestStyle?.statusBarIconBrightness, Brightness.dark);
    await tester.tap(find.text('Tra thuốc'));
    await tester.pumpAndSettle();
    expect(SystemChrome.latestStyle?.statusBarIconBrightness, Brightness.dark);
    Navigator.of(tester.element(find.byType(EditableText))).pop();
    await tester.pumpAndSettle();
    expect(SystemChrome.latestStyle?.statusBarIconBrightness, Brightness.dark);
  });

  testWidgets('chạm hàng số liệu mở thống kê p14', (tester) async {
    await _pump(tester, P11DutyConsole(load: () async => _profile(onDuty: true), save: (_) async {}));
    await tester.tap(find.text('Phiên đã tính phí'));
    await tester.pumpAndSettle();
    expect(find.text('Thống kê của tôi'), findsOneWidget);
  });

  testWidgets('tải hỏng thì có nút thử lại', (tester) async {
    var calls = 0;
    await _pump(
        tester,
        P11DutyConsole(
            load: () async {
              if (calls++ == 0) throw const PharmError('x');
              return _profile(onDuty: true);
            },
            save: (_) async {}));
    expect(find.text('Chưa tải được trạng thái trực.'), findsOneWidget);
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(find.text('Đang trong ca'), findsOneWidget);
  });

  testWidgets('trong ca: không còn bệnh nhân mẫu, đếm yêu cầu chờ và ca xong hôm nay', (tester) async {
    await _pump(
        tester,
        P11DutyConsole(
            load: () async => _profile(onDuty: true),
            save: (_) async {},
            loadNumbers: () async => const DutyNumbers([], null),
            loadPending: () async => (3, true),
            loadCompleted: () async => [
                  for (final e in [
                    DateTime.now().toUtc().subtract(const Duration(minutes: 1)),
                    DateTime.now().toUtc().subtract(const Duration(minutes: 2)),
                  ])
                    _done(e),
                ],
            loadRequestedBookings: () async => 2));
    expect(find.textContaining('Nguyễn Thị Lan'), findsNothing);
    expect(find.textContaining('CME'), findsNothing);
    expect(find.text('3+ yêu cầu đang chờ'), findsOneWidget);
    expect(find.text('Đã kết thúc hôm nay: 2 phiên tư vấn'), findsOneWidget);
    expect(find.text('2 lịch hẹn chờ duyệt', findRichText: true), findsOneWidget);
    expect(find.text('Việc cần làm'), findsOneWidget);
  });

  testWidgets('trong ca: số tải hỏng thì "—", không có lịch chờ thì ẩn dòng', (tester) async {
    await _pump(
        tester,
        P11DutyConsole(
            load: () async => _profile(onDuty: true),
            save: (_) async {},
            loadNumbers: () async => const DutyNumbers([], null),
            loadPending: () async => throw Exception('x'),
            loadCompleted: () async => throw Exception('x'),
            loadRequestedBookings: () async => throw Exception('x')));
    expect(find.textContaining('yêu cầu đang chờ'), findsNothing);
    expect(find.text('Đã kết thúc hôm nay: — phiên tư vấn'), findsOneWidget);
    expect(find.textContaining('chờ duyệt', findRichText: true), findsNothing);
  });

  testWidgets('ngoài ca: khung giờ hôm nay lấy từ dữ liệu', (tester) async {
    final wd = vnDay().weekday;
    await _pump(
        tester,
        P11DutyConsole(
            load: () async => _profile(),
            save: (_) async {},
            loadNumbers: () async => const DutyNumbers([], null),
            loadPeriods: () async => [
                  Period(weekday: wd, startsAt: '08:00', endsAt: '12:00'),
                  Period(weekday: wd, startsAt: '14:00', endsAt: '18:00'),
                  Period(weekday: wd % 7 + 1, startsAt: '20:00', endsAt: '21:00'),
                ]));
    expect(find.text('Khung giờ hôm nay: 08:00 — 12:00, 14:00 — 18:00'), findsOneWidget);
  });

  testWidgets('ngoài ca: hôm nay không có khung giờ', (tester) async {
    final wd = vnDay().weekday;
    await _pump(
        tester,
        P11DutyConsole(
            load: () async => _profile(),
            save: (_) async {},
            loadNumbers: () async => const DutyNumbers([], null),
            loadPeriods: () async =>
                [Period(weekday: wd % 7 + 1, startsAt: '20:00', endsAt: '21:00')]));
    expect(find.text('Hôm nay không có khung giờ nhận lịch hẹn'), findsOneWidget);
  });

  testWidgets('đếm ca kết thúc hôm nay theo ngày Việt Nam, biên 00:00 giờ VN', (tester) async {
    final startUtc = DateTime.utc(vnDay().year, vnDay().month, vnDay().day).subtract(const Duration(hours: 7));
    await _pump(
        tester,
        P11DutyConsole(
            load: () async => _profile(onDuty: true),
            save: (_) async {},
            loadNumbers: () async => const DutyNumbers([], null),
            loadPending: () async => (2, false),
            loadCompleted: () async => [
                  _done(startUtc.add(const Duration(minutes: 30))), // 00:30 VN hôm nay
                  _done(startUtc.subtract(const Duration(minutes: 30))), // 23:30 VN hôm qua
                  _done(startUtc.subtract(const Duration(hours: 31))),
                ]));
    expect(find.text('Đã kết thúc hôm nay: 1 phiên tư vấn'), findsOneWidget);
    expect(find.text('2 yêu cầu đang chờ'), findsOneWidget);
  });

  testWidgets('không có việc cần làm thì ẩn tiêu đề "Việc cần làm"', (tester) async {
    await _pump(
        tester,
        P11DutyConsole(
            load: () async => _profile(onDuty: true),
            save: (_) async {},
            loadNumbers: () async => const DutyNumbers([], null),
            loadRequestedBookings: () async => 0));
    expect(find.text('Việc cần làm'), findsNothing);
  });
}
