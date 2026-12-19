import 'package:drfamilyoi_mobile_pharmacist/features/family/family_service.dart' show MedicationOwner;
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_rx.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

const MedicationOwner _member = (id: 'm1', name: 'Bé An');

Future<void> _open(
  WidgetTester tester, {
  Future<List<MedicationOwner>> Function()? load,
  ({MedicationOwner? owner})? forOwner,
  bool confirm = true,
}) async {
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (c) => TextButton(
          onPressed: () => showPrescriptionSource(c, loadOwners: load, forOwner: forOwner),
          child: const Text('quét'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('quét'));
  await tester.pumpAndSettle();
  expect(find.text('Xác nhận quét đơn thuốc'), findsOneWidget);
  if (confirm) {
    await tester.tap(find.text('Tiếp tục quét'));
    await tester.pumpAndSettle();
  }
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('huỷ hộp thoại xác nhận thì không tải thành viên hay mở bảng ảnh', (tester) async {
    var loaded = false;
    await _open(tester, confirm: false, load: () async {
      loaded = true;
      return const [_member];
    });
    await tester.tap(find.text('Huỷ'));
    await tester.pumpAndSettle();
    expect(loaded, isFalse);
    expect(find.text('Xác nhận quét đơn thuốc'), findsNothing);
    expect(find.text('Thêm đơn thuốc này cho ai?'), findsNothing);
    expect(find.text('Chụp ảnh đơn thuốc'), findsNothing);
  });

  testWidgets('không có thành viên: mở thẳng bảng chụp/chọn ảnh', (tester) async {
    await _open(tester, load: () async => const []);
    expect(find.text('Thêm đơn thuốc này cho ai?'), findsNothing);
    expect(find.text('Quét đơn thuốc'), findsOneWidget);
    expect(find.text('Chụp ảnh đơn thuốc'), findsOneWidget);
  });

  testWidgets('chủ nhóm: hỏi cho ai trước, chọn thành viên rồi mới tới bảng ảnh', (tester) async {
    await _open(tester, load: () async => const [_member]);
    expect(find.text('Thêm đơn thuốc này cho ai?'), findsOneWidget);
    expect(find.text('Tôi'), findsOneWidget);
    expect(find.text('Chụp ảnh đơn thuốc'), findsNothing);
    await tester.tap(find.text('Bé An'));
    await tester.pumpAndSettle();
    expect(find.text('Thêm đơn thuốc này cho ai?'), findsNothing);
    expect(find.text('Quét đơn thuốc cho Bé An'), findsOneWidget);
    expect(find.text('Chụp ảnh đơn thuốc'), findsOneWidget);
  });

  testWidgets('chọn "Tôi": bảng ảnh như cũ', (tester) async {
    await _open(tester, load: () async => const [_member]);
    await tester.tap(find.text('Tôi'));
    await tester.pumpAndSettle();
    expect(find.text('Quét đơn thuốc'), findsOneWidget);
  });

  testWidgets('đóng bảng chọn người thì không mở bảng ảnh', (tester) async {
    await _open(tester, load: () async => const [_member]);
    await tester.tapAt(const Offset(10, 10)); // barrier
    await tester.pumpAndSettle();
    expect(find.text('Thêm đơn thuốc này cho ai?'), findsNothing);
    expect(find.text('Chụp ảnh đơn thuốc'), findsNothing);
  });

  testWidgets('lỗi tải thành viên: coi như của mình', (tester) async {
    await _open(tester, load: () async => throw Exception('offline'));
    expect(find.text('Thêm đơn thuốc này cho ai?'), findsNothing);
    expect(find.text('Chụp ảnh đơn thuốc'), findsOneWidget);
  });

  testWidgets('đã biết người (S22 chụp lại): không hỏi lại, không tải thành viên', (tester) async {
    var loaded = false;
    await _open(tester, forOwner: (owner: _member), load: () async {
      loaded = true;
      return const [_member];
    });
    expect(loaded, isFalse);
    expect(find.text('Thêm đơn thuốc này cho ai?'), findsNothing);
    expect(find.text('Quét đơn thuốc cho Bé An'), findsOneWidget);
  });
}
