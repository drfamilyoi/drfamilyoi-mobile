// Đăng ký dược sĩ — phần giao diện của đợt sửa 02/12/2026: dấu * bắt buộc, màn Nhà thuốc (tỉnh/xã, số GPP,
// SĐT, logo là ảnh), giới hạn 5 MB, p41 mới và pháo hoa ở p06.
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:drfamilyoi_mobile_pharmacist/features/address/address_book.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/pharmacist_repo.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/picker.dart' show DocTooLargeException;
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/rules.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/fireworks.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/account.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/registration.dart';

class _FakeBook extends AddressBook {
  @override
  Future<List<AdminUnit>> provinces() async =>
      const [AdminUnit('48', 'Thành phố Đà Nẵng', 'Đà Nẵng'), AdminUnit('79', 'Thành phố Hồ Chí Minh', 'Hồ Chí Minh')];

  @override
  Future<List<AdminUnit>> wards(String provinceCode) async =>
      const [AdminUnit('20194', 'Phường Hải Châu', 'Hải Châu'), AdminUnit('20200', 'Phường Thanh Khê', 'Thanh Khê')];
}

// JPEG thật tối thiểu không cần: chỉ cần mấy byte đầu để PickedDoc nhận ra là jpg.
PickedDoc _jpg(String name, int bytes) {
  final data = Uint8List(bytes);
  data.setAll(0, [0xFF, 0xD8, 0xFF]);
  return PickedDoc(name, data);
}

Future<void> _pump(WidgetTester tester, Widget screen, {Map<String, WidgetBuilder> routes = const {}}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: screen, routes: routes));
  await tester.pump();
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  tearDown(ApplicationDraft.current.clear);

  group('luật số GPP / SĐT nhà thuốc', () {
    test('số GPP', () {
      for (final ok in ['1234/GPP', '56/HCM-GPP', '512/ĐNA-GPP', 'gpp-0123', '01-0123/GPP-SYT', ' 12 / GPP ', 'TEST-1']) {
        expect(isValidGppNumber(ok), isTrue, reason: ok);
      }
      for (final bad in ['', 'GPP', '1234', 'abc', '12/GP', '/1234/GPP', '12//GPP', '12_GPP#']) {
        expect(isValidGppNumber(bad), isFalse, reason: bad);
      }
    });

    test('SĐT nhà thuốc: di động 10 số hoặc cố định 11 số', () {
      for (final ok in ['0905123456', '0236 3812 345', '+84905123456', '84 905 123 456', '028.3822.1234']) {
        expect(isValidPharmacyPhone(ok), isTrue, reason: ok);
      }
      for (final bad in ['', '12345', '0105123456', '090512345', '02363812']) {
        expect(isValidPharmacyPhone(bad), isFalse, reason: bad);
      }
    });

    test('ảnh quá 5 MB bị chặn với câu rõ ràng', () {
      expect(_jpg('a.jpg', 5 * 1024 * 1024).imageProblem, isNull);
      expect(_jpg('a.jpg', 5 * 1024 * 1024 + 1).imageProblem, contains('5 MB'));
    });

    test('địa chỉ ghép từ đường, xã, tỉnh và tách lại được', () {
      final d = ApplicationDraft.current
        ..pharmacyStreet = '12 Nguyễn Văn Linh'
        ..pharmacyWard = const AdminUnit('1', 'Phường Hải Châu', 'Hải Châu')
        ..pharmacyProvince = const AdminUnit('48', 'Thành phố Đà Nẵng', 'Đà Nẵng')
        ..composePharmacyAddress();
      expect(d.pharmacyAddress, '12 Nguyễn Văn Linh, Phường Hải Châu, Thành phố Đà Nẵng');
      d.splitPharmacyAddress('Kiệt 5, 12 Nguyễn Văn Linh, Phường Hải Châu, Thành phố Đà Nẵng');
      expect(d.pharmacyStreet, 'Kiệt 5, 12 Nguyễn Văn Linh');
      expect(d.pharmacyWard!.name, 'Phường Hải Châu');
      expect(d.pharmacyProvince!.code, '');
    });
  });

  testWidgets('Nhà thuốc: mọi ô có *, báo lỗi từng ô, chọn tỉnh/xã, logo hiện ảnh không hiện tên tệp',
      (tester) async {
    PickedDoc? nextLogo;
    await _pump(
      tester,
      PharmacyApplicationStep(book: _FakeBook(), pickLogo: (_) async => nextLogo),
      routes: {'p04': (_) => const Scaffold(body: Text('Màn giấy tờ'))},
    );
    for (final label in ['Tên nhà thuốc', 'Tỉnh/thành phố', 'Xã/phường/đặc khu', 'Số nhà, tên đường',
        'Số điện thoại', 'Số GPP', 'Logo nhà thuốc']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.text(' *'), findsNWidgets(7));

    // Bấm Tiếp tục khi trống: báo từng ô.
    await tester.tap(find.text('Tiếp tục · Tải giấy tờ'));
    await tester.pump();
    expect(find.text('Nhập tên nhà thuốc.'), findsOneWidget);
    expect(find.text('Chọn tỉnh/thành phố.'), findsOneWidget);
    expect(find.text('Chọn xã/phường.'), findsOneWidget);
    expect(find.text('Nhập số giấy chứng nhận GPP.'), findsOneWidget);
    expect(find.text('Cần tải logo nhà thuốc.'), findsOneWidget);

    await tester.enterText(find.descendant(of: find.byKey(const ValueKey('pharmacy-name')), matching: find.byType(TextField)),
        'Nhà thuốc An Dược');
    await tester.enterText(find.descendant(of: find.byKey(const ValueKey('pharmacy-street')), matching: find.byType(TextField)),
        '12 Nguyễn Văn Linh');
    await tester.enterText(find.descendant(of: find.byKey(const ValueKey('pharmacy-phone')), matching: find.byType(TextField)),
        '0236 3812 345');
    final gpp = find.descendant(of: find.byKey(const ValueKey('pharmacy-gpp')), matching: find.byType(TextField));
    await tester.enterText(gpp, 'abc');
    await tester.pump();
    expect(find.text('Định dạng chưa đúng, ví dụ 1234/HCM-GPP hoặc 56/GPP'), findsOneWidget);
    await tester.enterText(gpp, '512/ĐNA-GPP');
    await tester.pump();
    expect(find.text('Định dạng chưa đúng, ví dụ 1234/HCM-GPP hoặc 56/GPP'), findsNothing);

    // Xã khoá tới khi chọn tỉnh.
    expect(find.text('Chọn tỉnh/thành phố trước'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('pharmacy-province')));
    await tester.tap(find.byKey(const ValueKey('pharmacy-province')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pharmacy-province-48')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('pharmacy-ward')));
    await tester.tap(find.byKey(const ValueKey('pharmacy-ward')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pharmacy-ward-20194')));
    await tester.pumpAndSettle();
    expect(ApplicationDraft.current.pharmacyAddress, '12 Nguyễn Văn Linh, Phường Hải Châu, Thành phố Đà Nẵng');

    // Logo quá 5 MB bị chặn; ảnh hợp lệ hiện ảnh, không hiện tên tệp.
    final logo = find.byKey(const ValueKey('pharmacy-logo'));
    nextLogo = _jpg('logo-to.jpg', 5 * 1024 * 1024 + 10);
    await tester.ensureVisible(logo);
    await tester.tap(logo);
    await tester.pump();
    expect(find.textContaining('vượt quá giới hạn 5 MB'), findsOneWidget);
    expect(ApplicationDraft.current.pharmacyLogo, isNull);
    nextLogo = _jpg('logo.jpg', 2048);
    await tester.tap(logo);
    await tester.pump();
    expect(find.text('logo.jpg'), findsNothing);
    expect(find.descendant(of: logo, matching: find.byType(Image)), findsOneWidget);

    // Đợi SnackBar "Kiểm tra lại…" của lần bấm đầu tự tắt — nó nổi đè lên nút.
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tiếp tục · Tải giấy tờ'));
    await tester.pumpAndSettle();
    expect(find.text('Màn giấy tờ'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('P04 chặn tệp gốc quá 5 MB ngay lúc chọn', (tester) async {
    await _pump(tester, P04DocumentUpload(pickDocument: (_, _, _) async => throw const DocTooLargeException('cchn.jpg', 7 * 1024 * 1024)));
    await tester.tap(find.byKey(const ValueKey('doc-Chứng chỉ hành nghề (CCHN)')));
    await tester.pump();
    expect(ApplicationDraft.current.certificate, isNull);
    expect(find.text('Ảnh 7.0 MB vượt quá giới hạn 5 MB. Vui lòng chọn ảnh nhỏ hơn.'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('P04 vẫn chặn ảnh đã đọc mà quá 5 MB (bộ chọn khác)', (tester) async {
    await _pump(tester, P04DocumentUpload(pickDocument: (_, _, _) async => _jpg('cchn.jpg', 6 * 1024 * 1024)));
    await tester.tap(find.byKey(const ValueKey('doc-Chứng chỉ hành nghề (CCHN)')));
    await tester.pump();
    expect(ApplicationDraft.current.certificate, isNull);
    expect(find.textContaining('vượt quá giới hạn 5 MB'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('P04 hiện thanh tiến độ trên ô đang tải, xong thì hiện ảnh', (tester) async {
    final done = Completer<PickedDoc?>();
    late void Function(double) report;
    await _pump(tester, P04DocumentUpload(pickDocument: (_, _, onProgress) {
      report = onProgress;
      return done.future;
    }));
    final tile = find.byKey(const ValueKey('doc-Chứng chỉ hành nghề (CCHN)'));
    await tester.tap(tile);
    await tester.pump();
    expect(find.byKey(const ValueKey('doc-progress')), findsNothing); // chưa đọc byte nào (đang chọn ảnh)
    report(.45);
    await tester.pump();
    expect(find.descendant(of: tile, matching: find.byKey(const ValueKey('doc-progress'))), findsOneWidget);
    expect(find.text('Đang tải ảnh 45%'), findsOneWidget);
    expect(tester.widget<LinearProgressIndicator>(
            find.descendant(of: tile, matching: find.byType(LinearProgressIndicator))).value, .45);
    report(1);
    done.complete(_jpg('cchn.jpg', 2048));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('doc-progress')), findsNothing);
    expect(ApplicationDraft.current.certificate, isNotNull);
    expect(find.descendant(of: tile, matching: find.byType(Image)), findsOneWidget);
  });

  testWidgets('P04 không còn điều khoản; chưa đồng ý thì Tiếp tục mở P41 như một bước riêng', (tester) async {
    ApplicationDraft.current
      ..certificate = _jpg('a.jpg', 100)
      ..idFront = _jpg('b.jpg', 100)
      ..idBack = _jpg('c.jpg', 100)
      ..portrait = _jpg('d.jpg', 100);
    Object? arg;
    await _pump(tester, const P04DocumentUpload(), routes: {
      'p41': (c) {
        arg = ModalRoute.of(c)!.settings.arguments;
        return const Scaffold(body: Text('Màn điều khoản'));
      },
      'p44': (_) => const Scaffold(body: Text('Màn nhận tiền')),
    });
    expect(find.textContaining('điều khoản'), findsNothing);
    await tester.tap(find.text('Tiếp tục'));
    await tester.pumpAndSettle();
    expect(find.text('Màn điều khoản'), findsOneWidget);
    expect(arg, P41Terms.application);
  });

  testWidgets('p41 liệt kê đủ điều khoản kèm tóm tắt, không còn chữ Admin', (tester) async {
    await _pump(tester, const P41Terms());
    expect(find.text('Cam kết hành nghề'), findsOneWidget);
    for (final (title, _) in pharmacistTermsSections) {
      expect(find.text(title), findsOneWidget);
    }
    expect(find.textContaining('Admin'), findsNothing);
    expect(find.byKey(const ValueKey('p41-read-terms')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('p06 có logo, pháo hoa chạy một lượt rồi dừng', (tester) async {
    await _pump(tester, const P06Approved());
    expect(find.byType(Fireworks), findsOneWidget);
    expect(find.text('Chúc mừng!'), findsOneWidget);
    expect(find.bySemanticsLabel('DrFamilyOi'), findsWidgets);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
