import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
// ponytail: một file cho các màn dược sĩ có logic hiển thị riêng — dựng màn
// trong khung 390×844 như pharmacist_routes_test, rồi hỏi đúng một điều.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/backend.dart' show PharmError;
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/app.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/pharmacist_repo.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/session.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/design.dart' show Btn;
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/account.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/bookings.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/payout_fields.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/profile.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/records_settings.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/registration.dart';

Future<void> _pump(WidgetTester tester, Widget screen) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: screen));
  await tester.pump();
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  tearDown(() => currentSession.value = PharmSession.sample);

  group('Tiện ích Hồ sơ dược sĩ', () {
    testWidgets(
      'p43 theo dõi khiếu nại trước, giữ nội dung khi thu gọn biểu mẫu',
      (tester) async {
        await _pump(tester, const P43Complaints());
        await tester.pumpAndSettle();
        expect(find.text('KN000084'), findsOneWidget);
        expect(find.byType(TextFormField), findsNothing);

        await tester.tap(find.text('Tạo khiếu nại'));
        await tester.pumpAndSettle();
        final submit = find.text('Gửi khiếu nại');
        await tester.ensureVisible(submit);
        await tester.tap(submit);
        await tester.pumpAndSettle();
        expect(find.text('Chọn chủ đề khiếu nại.'), findsOneWidget);
        expect(find.text('Nhập mô tả ít nhất 20 ký tự.'), findsOneWidget);

        final topic = find.text('Chọn chủ đề');
        await tester.ensureVisible(topic);
        await tester.tap(topic);
        await tester.pumpAndSettle();
        await tester.tap(find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('Thanh toán'),
        ));
        await tester.pumpAndSettle();
        expect(find.text('Mã giao dịch (nếu có)'), findsOneWidget);

        const description = 'Cần hỗ trợ kiểm tra lịch hẹn của tôi.';
        await tester.enterText(find.byType(TextFormField).first, description);
        for (final button in ['Đóng biểu mẫu', 'Tạo khiếu nại']) {
          final target = find.text(button);
          await tester.ensureVisible(target);
          await tester.tap(target);
          await tester.pumpAndSettle();
        }
        expect(find.text(description), findsOneWidget);
      },
    );

    testWidgets(
      'p32 VietQR phóng to và chỉ hiện biểu mẫu khi chọn đổi tài khoản',
      (tester) async {
        tester.view.physicalSize = const Size(360, 740);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(1.5)),
              child: child!,
            ),
            home: const P32PayoutInfo(),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Admin xác minh'), findsNothing);
        expect(tester.widget<VietQrImage>(find.byType(VietQrImage)).size, 96);
        expect(find.byType(PayoutFields), findsNothing);

        await tester.tap(find.text('Phóng to VietQR'));
        await tester.pumpAndSettle();
        expect(
          tester.widget<VietQrImage>(find.byType(VietQrImage)).size,
          greaterThan(96),
        );
        final shrink = find.text('Thu nhỏ VietQR');
        await tester.ensureVisible(shrink);
        await tester.tap(shrink);
        await tester.pumpAndSettle();
        final change = find.text('Đổi tài khoản nhận tiền');
        await tester.ensureVisible(change);
        await tester.tap(change);
        await tester.pumpAndSettle();
        expect(find.byType(PayoutFields), findsOneWidget);
        final bank = find.text('Chọn ngân hàng');
        await tester.ensureVisible(bank);
        await tester.tap(bank);
        await tester.pumpAndSettle();
        final search = find.widgetWithText(TextField, 'Tìm ngân hàng');
        tester.view.viewInsets = const FakeViewPadding(bottom: 320);
        await tester.enterText(search, 'khongton tai');
        await tester.pumpAndSettle();
        expect(find.text('Không tìm thấy ngân hàng. Hãy thử tên khác.'), findsOneWidget);
        await tester.enterText(search, '970436');
        await tester.pumpAndSettle();
        final match = find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('Vietcombank'),
        );
        await tester.ensureVisible(match);
        await tester.tap(match);
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        expect(find.descendant(
          of: find.byType(PayoutFields),
          matching: find.text('Vietcombank'),
        ), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'p09 mở bộ chọn giấy tờ và hiển thị cảnh báo CME đúng ngữ cảnh',
      (tester) async {
        await _pump(tester, const P09Credentials());
        await tester.pumpAndSettle();
        expect(find.text('Sắp hết hiệu lực'), findsOneWidget);
        expect(find.text('Storage'), findsNothing);

        await tester.tap(find.text('Tải giấy tờ lên'));
        await tester.pumpAndSettle();
        expect(find.text('Chọn loại giấy tờ'), findsOneWidget);
        await tester.tap(find.text('Chứng chỉ hành nghề').last);
        await tester.pumpAndSettle();
        expect(find.byType(DatePickerDialog), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(find.byType(Dialog), findsNothing);
      },
    );

    testWidgets(
      'p10 chặn khung giờ trùng và xác nhận trước khi bỏ bản chỉnh sửa',
      (tester) async {
        await _pump(tester, const P10Availability());
        await tester.pumpAndSettle();
        final save = find.widgetWithText(Btn, 'Lưu khung giờ');
        expect(tester.widget<Btn>(save).enabled, isFalse);

        Future<void> addOn(String day) async {
          final weekday = find.text(day);
          await tester.ensureVisible(weekday);
          await tester.tap(weekday);
          await tester.pumpAndSettle();
          final add = find.text('Thêm khung giờ');
          await tester.ensureVisible(add);
          await tester.tap(add);
          await tester.pumpAndSettle();
          await tester.tap(find.text('Áp dụng'));
          await tester.pumpAndSettle();
        }

        await addOn('T2');
        expect(find.text('Trùng với khung 08:00 — 12:00.'), findsOneWidget);
        expect(tester.widget<Btn>(save).enabled, isFalse);
        await tester.tap(find.text('Hủy'));
        await tester.pumpAndSettle();
        await addOn('CN');
        expect(find.text('08:00 — 12:00'), findsOneWidget);
        expect(tester.widget<Btn>(save).enabled, isTrue);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Bỏ thay đổi khung giờ?'), findsOneWidget);
        await tester.tap(find.text('Chỉnh tiếp'));
        await tester.pumpAndSettle();
        expect(tester.widget<Btn>(save).enabled, isTrue);
      },
    );
  });

  testWidgets('p13 opens a Vietnamese modal and returns the selected duty status', (tester) async {
    tester.view.physicalSize = const Size(640, 360);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.5)),
        child: child!,
      ),
      home: PharmacistApp(initialRoute: 'p10', navigatorKey: navigator),
    ));
    await tester.pumpAndSettle();
    final result = navigator.currentState!.pushNamed('p13', arguments: false);
    await tester.pumpAndSettle();
    final title = find.text('Trạng thái trực');
    expect(title, findsOneWidget);
    expect(MaterialLocalizations.of(tester.element(title)).cancelButtonLabel, 'Huỷ');
    expect(find.ancestor(of: title, matching: find.byType(BottomSheet)), findsOneWidget);
    final onDuty = find.text('Trong ca');
    await tester.ensureVisible(onDuty);
    await tester.tap(onDuty);
    await tester.pumpAndSettle();
    expect(await result, isTrue);
    expect(find.text('Khung giờ nhận đặt lịch'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('DFOI-24 AC3 · p49', () {
    testWidgets('hiện lý do Admin ghi khi tạm ngưng', (tester) async {
      currentSession.value = const PharmSession(
          stage: PharmStage.suspended, reason: 'Khiếu nại #R-7 đang xử lý');
      await _pump(tester, const P49Suspended());
      expect(find.text('Khiếu nại #R-7 đang xử lý'), findsOneWidget);
      expect(find.textContaining('#R-118'), findsNothing);
    });

    testWidgets('không có lý do thì nói rõ là chưa có', (tester) async {
      currentSession.value =
          const PharmSession(stage: PharmStage.suspended);
      await _pump(tester, const P49Suspended());
      expect(find.text('Admin chưa ghi lý do'), findsOneWidget);
    });

    testWidgets('DFOI-420: tải lý do lỗi thì báo lỗi + Thử lại, không nói "chưa ghi lý do"', (tester) async {
      var calls = 0;
      await _pump(tester, P49Suspended(load: () async {
        if (++calls == 1) throw const PharmError('Mất mạng');
        return 'Khiếu nại #R-9';
      }));
      expect(find.text('Admin chưa ghi lý do'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('p49-retry')));
      await tester.pump(); // future mới: đang tải
      await tester.pump(); // future xong
      expect(find.text('Khiếu nại #R-9'), findsOneWidget);
    });
  });

  group('DFOI-420 · p05/p06', () {
    testWidgets('p05 tải lỗi lần đầu thì không hiện các bước mẫu', (tester) async {
      var calls = 0;
      await _pump(tester, P05PendingReview(load: () async {
        if (++calls == 1) throw const PharmError('Mất mạng');
        return const ApplicationStatus(status: 'PENDING');
      }));
      expect(find.text('Mất mạng'), findsOneWidget);
      expect(find.text('Nhận hồ sơ'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('p05-retry')));
      await tester.pump();
      expect(find.text('Nhận hồ sơ'), findsOneWidget);
      expect(find.text('Quản trị viên đang xem xét hồ sơ của bạn.'), findsOneWidget);
      expect(find.text('Bạn sẽ nhận thông báo khi có kết quả.'), findsOneWidget);
      expect(find.textContaining('Admin'), findsNothing);
    });

    // Tràn 2 px của DFOI-420 không tái hiện được bằng font test (bản cũ cũng qua) — kiểm trên máy thật.
    testWidgets('p06 hiện giá chung 50.000, không còn 30.000', (tester) async {
      tester.view.physicalSize = const Size(412, 915); // Pixel 8
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MaterialApp(home: P06Approved()));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.textContaining('30.000', findRichText: true), findsNothing);
      expect(find.textContaining('50.000', findRichText: true), findsOneWidget);
    });
  });

  testWidgets('P04 keeps required progress and optional files clear at large text', (tester) async {
    final draft = ApplicationDraft.current;
    draft.clear();
    addTearDown(draft.clear);
    tester.view.physicalSize = const Size(350, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    draft
      ..certificate = PickedDoc('chung-chi.jpg', Uint8List(2000))
      ..idFront = PickedDoc('mat-truoc.jpg', Uint8List(1500))
      ..idBack = PickedDoc('mat-sau.jpg', Uint8List(1500))
      ..termsAccepted = true;
    final opened = <String>[];
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.5)),
        child: child!,
      ),
      home: P04DocumentUpload(
        pickDocument: (context, title, _) async {
          opened.add(title);
          return PickedDoc(title == 'Ảnh chân dung' ? 'chan-dung.jpg' : 'bo-sung.jpg', Uint8List(1500));
        },
      ),
      routes: {'p44': (_) => const Scaffold(body: Text('Thông tin nhận tiền'))},
    ));
    await tester.pumpAndSettle();

    final next = find.widgetWithText(Btn, 'Tiếp tục');
    expect(tester.widget<Btn>(next).enabled, isFalse);
    expect(find.text('Đã chọn 3/4 ảnh'), findsOneWidget);
    final portrait = find.byKey(const ValueKey('doc-Ảnh chân dung'));
    await tester.ensureVisible(portrait);
    await tester.tap(portrait);
    await tester.pumpAndSettle();
    // Ảnh là nội dung chính, không hiện tên tệp.
    expect(find.text('chan-dung.jpg'), findsNothing);
    expect(find.descendant(of: portrait, matching: find.byType(Image)), findsOneWidget);
    expect(find.text('Đã chọn 4/4 ảnh'), findsOneWidget);
    expect(tester.widget<Btn>(next).enabled, isTrue);
    // CCCD có lớp xám che, chân dung thì không.
    expect(find.byKey(const ValueKey('doc-mask')), findsNWidgets(2));
    expect(find.descendant(of: portrait, matching: find.byKey(const ValueKey('doc-mask'))), findsNothing);

    await tester.ensureVisible(portrait);
    await tester.tap(portrait);
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    final replace = find.widgetWithText(Btn, 'Thay ảnh');
    await tester.ensureVisible(replace);
    await tester.tap(replace);
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsNothing);

    final addExtra = find.text('Thêm ảnh chứng chỉ');
    await tester.ensureVisible(addExtra);
    await tester.tap(addExtra);
    await tester.pumpAndSettle();
    expect(draft.extraCertificates.single.name, 'bo-sung.jpg');
    expect(find.text('bo-sung.jpg'), findsNothing);
    final remove = find.byTooltip('Bỏ ảnh chứng chỉ 1');
    await tester.ensureVisible(remove);
    await tester.tap(remove);
    await tester.pumpAndSettle();
    expect(draft.extraCertificates, isEmpty);
    expect(opened, ['Ảnh chân dung', 'Ảnh chân dung', 'Chứng chỉ chuyên môn']);
    expect(tester.takeException(), isNull);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.text('Thông tin nhận tiền'), findsOneWidget);
  });

  group('DFOI-384 · p03', () {
    tearDown(ApplicationDraft.current.clear);

    testWidgets('Nơi cấp và Ngày cấp CCHN tách riêng; chưa chọn ngày thì chưa đi tiếp được', (tester) async {
      ApplicationDraft.current.clear();
      await _pump(tester, const P03ApplicationInfo());
      expect(find.text('Nơi cấp'), findsOneWidget);
      expect(find.text('Ngày cấp CCHN'), findsOneWidget);
      expect(find.textContaining('NĂM CẤP'), findsNothing);
      expect(find.text('Chuyên môn'), findsNothing);

      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'Trần Minh Khoa');
      await tester.enterText(fields.at(1), '257/CCHN-D-SYT-TV');
      await tester.enterText(fields.at(2), 'Sở Y tế Trà Vinh');
      await tester.pump();
      expect(find.text('Định dạng chưa đúng, ví dụ 257/CCHN-D-SYT-ĐNA'), findsNothing);
      expect(ApplicationDraft.current.step1Complete, isFalse);

      await tester.tap(find.byKey(const Key('licence-issued-on')));
      await tester.pumpAndSettle();
      expect(find.byType(CupertinoDatePicker), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('date-wheel-done')));
      await tester.pumpAndSettle();
      expect(ApplicationDraft.current.licenceIssuedOn, isNotNull);
      expect(ApplicationDraft.current.licenceIssuedOn!.isAfter(DateTime.now()), isFalse);
      // Không chọn chuyên môn vẫn đi tiếp được.
      expect(tester.widget<Btn>(find.widgetWithText(Btn, 'Tiếp tục · Nhà thuốc')).enabled, isTrue);
    });

    testWidgets('số kiểu cũ 04-1198/HCM-CCHN báo sai định dạng', (tester) async {
      ApplicationDraft.current.clear();
      await _pump(tester, const P03ApplicationInfo());
      await tester.enterText(find.byType(TextField).at(1), '04-1198/HCM-CCHN');
      await tester.pump();
      expect(find.text('Định dạng chưa đúng, ví dụ 257/CCHN-D-SYT-ĐNA'), findsOneWidget);
    });
  });
}
