import 'package:drfamilyoi_mobile_pharmacist/features/rx/medication_tasks.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_rx.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/drug_dictionary/drug_dictionary_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final _amlodipine = DrugEntry({
  'id': '11111111-1111-1111-1111-111111111111',
  'ten_thuoc': 'Amlodipin Stada 5 mg',
  'hoat_chat_chinh': 'Amlodipin',
  'ham_luong': '5 mg',
  'dang_bao_che': 'Viên nén',
});
final _siro = DrugEntry({
  'id': '22222222-2222-2222-2222-222222222222',
  'ten_thuoc': 'Siro ho Prospan',
  'hoat_chat_chinh': 'Cao lá thường xuân',
  'dang_bao_che': 'Siro',
});

DrugPage _page(List<DrugEntry> e) => DrugPage(e, e.length, e.length);

Widget _s19({Map<String, dynamic>? args, Future<DrugPage> Function(String, int)? search}) => MaterialApp(
      onGenerateRoute: (_) => MaterialPageRoute<void>(
        settings: RouteSettings(name: 's19', arguments: args),
        builder: (_) => S19(searchDrugs: search ?? (_, _) async => _page([_amlodipine, _siro])),
      ),
    );

Future<void> _typeName(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField).first, text);
  await tester.pump(const Duration(milliseconds: 350)); // debounce
  await tester.pump();
}

void main() {
  group('formFromDosageForm', () {
    test('các dạng bào chế phổ biến trong dược thư', () {
      expect(formFromDosageForm('Viên nén bao phim'), 'Viên nén');
      expect(formFromDosageForm('Viên nang cứng'), 'Viên nang');
      expect(formFromDosageForm('Dung dịch tiêm'), 'Thuốc tiêm');
      expect(formFromDosageForm('Bột pha tiêm'), 'Thuốc tiêm');
      expect(formFromDosageForm('Siro'), 'Siro / Dung dịch');
      expect(formFromDosageForm('Sirô'), 'Siro / Dung dịch');
      expect(formFromDosageForm('Dung dịch uống'), 'Siro / Dung dịch');
      expect(formFromDosageForm('Thuốc bột uống'), 'Gói bột');
      expect(formFromDosageForm('Thuốc cốm'), 'Gói bột');
      expect(formFromDosageForm('Dung dịch nhỏ mắt'), 'Thuốc bôi / nhỏ giọt');
      expect(formFromDosageForm('Kem bôi da'), 'Thuốc bôi / nhỏ giọt');
    });
    test('không rõ thì không đoán', () {
      expect(formFromDosageForm(null), isNull);
      expect(formFromDosageForm('--'), isNull);
      expect(formFromDosageForm('Nguyên liệu làm thuốc'), isNull);
    });
  });

  test('tên chọn từ dược thư giữ hàm lượng ngắn', () {
    expect(S19Times.pickedName('Amlobest', '5mg'), 'Amlobest 5mg');
    expect(S19Times.pickedName('Amlo-Denk 10', '10mg Amlodipine'), 'Amlo-Denk 10');
    expect(S19Times.pickedName('Siro ho Prospan', null), 'Siro ho Prospan');
    expect(S19Times.pickedName('Augmentin', '500mg amoxicilin + 125mg clavulanat'), 'Augmentin');
  });

  group('S19 tra dược thư', () {
    testWidgets('gõ tên → gợi ý; chọn → gắn dược thư và đổi dạng thuốc', (tester) async {
      await tester.pumpWidget(_s19());
      await _typeName(tester, 'pros');
      expect(find.text('Siro ho Prospan'), findsOneWidget);
      await tester.tap(find.text('Siro ho Prospan'));
      await tester.pump();
      expect(find.textContaining('Trong dược thư'), findsOneWidget);
      expect(find.text('Siro / Dung dịch'), findsOneWidget);
      expect(find.text('Hiện có (ml)'), findsOneWidget);
      expect(find.text('Amlodipin Stada 5 mg'), findsNothing);
    });

    testWidgets('sửa tên sau khi chọn → bỏ liên kết', (tester) async {
      await tester.pumpWidget(_s19());
      await _typeName(tester, 'amlo');
      await tester.tap(find.text('Amlodipin Stada 5 mg'));
      await tester.pump();
      expect(find.textContaining('Trong dược thư'), findsOneWidget);
      await _typeName(tester, 'Amlodipin Stada 5 mg x');
      expect(find.textContaining('Trong dược thư'), findsNothing);
    });

    testWidgets('mất mạng → nói là chưa tra được, vẫn nhập tay được', (tester) async {
      await tester.pumpWidget(_s19(search: (_, _) async => throw Exception('offline')));
      await _typeName(tester, 'thuốc nam');
      expect(find.textContaining('Chưa tra được dược thư'), findsOneWidget);
    });

    testWidgets('không có kết quả → nói là không thấy', (tester) async {
      await tester.pumpWidget(_s19(search: (_, _) async => _page([])));
      await _typeName(tester, 'thuốc nam');
      expect(find.textContaining('Không thấy trong dược thư'), findsOneWidget);
    });

    testWidgets('mở thuốc đã liên kết không tự tra lại tên của nó', (tester) async {
      var calls = 0;
      await tester.pumpWidget(_s19(
        args: {'id': 'p1', 'name': 'Amlodipin Stada 5 mg', 'commercial_drug_id': _amlodipine.id, 'alarm_times': ['08:00']},
        search: (_, _) async {
          calls++;
          return _page([_amlodipine]);
        },
      ));
      await tester.pump(const Duration(milliseconds: 400));
      expect(calls, 0);
      expect(find.text('Đã liên kết dược thư'), findsOneWidget);
    });
  });

  group('S19 số lần / giờ uống', () {
    // Thêm mới mặc định theo bữa ăn (081): giờ tự chọn nằm ở "Giờ tự chọn".
    Future<void> custom(WidgetTester tester) async {
      await tester.ensureVisible(find.text('Giờ tự chọn'));
      await tester.tap(find.text('Giờ tự chọn'));
      await tester.pump();
    }

    testWidgets('thêm giờ bằng bộ chọn, rồi bỏ riêng giờ vừa thêm', (tester) async {
      await tester.pumpWidget(_s19());
      await tester.pump();
      await custom(tester);
      // Sang giờ tự chọn giữ giờ theo bữa đang thấy (07:30, 19:00).
      final add = find.text('Thêm giờ khác');
      await tester.ensureVisible(add);
      await tester.tap(add);
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.byWidgetPredicate((w) => w is Tooltip && (w.message ?? '').startsWith('Bỏ lần uống')), findsNWidgets(3));
      final drop = find.byTooltip('Bỏ lần uống 09:00');
      await tester.ensureVisible(drop);
      await tester.tap(drop);
      await tester.pump();
      expect(find.byTooltip('Bỏ lần uống 09:00'), findsNothing);
      expect(find.byTooltip('Bỏ lần uống 07:30'), findsOneWidget);
    });

    testWidgets('một lần/ngày thì không có nút ×', (tester) async {
      await tester.pumpWidget(_s19(args: {'name': 'X', 'alarm_times': ['08:00']}));
      await tester.pump();
      await custom(tester);
      expect(find.byWidgetPredicate((w) => w is Tooltip && (w.message ?? '').startsWith('Bỏ lần uống')), findsNothing);
    });

    testWidgets('"Trước khi ngủ" mà có cữ sáng → nhắc kiểm tra lại', (tester) async {
      await tester.pumpWidget(_s19(args: {'name': 'X', 'meal_timing': 'Trước khi ngủ', 'alarm_times': ['08:00', '21:00']}));
      await tester.pump();
      expect(find.textContaining('lần uống lúc 08:00'), findsOneWidget);
    });
  });
}
