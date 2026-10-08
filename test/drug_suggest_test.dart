import 'package:drfamilyoi_mobile_pharmacist/features/rx/drug_suggest.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/drug_dictionary/drug_dictionary_repository.dart';
import 'package:flutter_test/flutter_test.dart';

var _n = 0;
DrugEntry _d(String name, {String? strength, String? ingredient, String? form}) => DrugEntry({
      'id': 'id-${_n++}',
      'ten_thuoc': name,
      'ham_luong': strength,
      'hoat_chat_chinh': ingredient,
      'dang_bao_che': form,
    });

void main() {
  group('foldVietnamese', () {
    test('bỏ dấu, chữ thường, gộp khoảng trắng', () {
      expect(foldVietnamese('  Thuốc   Cốm  Đường '), 'thuoc com duong');
      expect(foldVietnamese('Sirô ỮỰỲ'), 'siro uuy');
    });
    test('dấu gõ rời (tổ hợp) cũng bỏ được', () {
      expect(foldVietnamese('Thuốc'), 'thuoc');
    });
  });

  group('cleanDrugText', () {
    test('rác thành null, xuống dòng thành khoảng trắng', () {
      expect(cleanDrugText('--'), isNull);
      expect(cleanDrugText('  '), isNull);
      expect(cleanDrugText(null), isNull);
      expect(cleanDrugText('Para - OPC \n150 mg'), 'Para - OPC 150 mg');
    });
  });

  group('DrugSuggester', () {
    test('gộp trùng tên + hàm lượng, giữ thứ hạng, đếm nơi sản xuất', () async {
      final rows = [
        for (var i = 0; i < 5; i++) _d('Paracetamol 500', strength: '500mg', ingredient: 'Paracetamol'),
        _d('Paracetamol 650', strength: '650mg'),
        _d('Para - OPC \n150 mg', strength: '150mg'),
        _d('Para - OPC 150mg', strength: '150 mg'),
      ];
      final s = DrugSuggester((_, _) async => DrugPage(rows, rows.length, rows.length));
      final r = await s.suggest('para');
      expect(r.items.map((e) => e.name), ['Paracetamol 500', 'Paracetamol 650', 'Para - OPC 150 mg']);
      expect(r.items.first.variants, 5);
      expect(r.items.first.details, 'Paracetamol · 500mg');
      expect(r.items[2].variants, 2);
    });

    test('gộp các kiểu ghi cùng một thuốc (dữ liệu thật)', () async {
      final rows = [
        _d('Metformin 850mg', strength: '850mg'),
        _d('Metformin 850'),
        _d('Metformin 850', strength: '850mg'),
        _d('Metformin 500mg'),
        _d('Paracetamol 500', strength: '500mg'),
        _d('Paracetamol 500 mg', strength: '500mg'),
        _d('Paracetamol 500 caplet', strength: '500 mg'),
        _d('Panadol', strength: '500mg'),
        _d('Panadol', strength: '250mg'),
        _d('Panadol cảm cúm'),
        _d('Panadol Cảm cúm', strength: '500mg, 25mg, 5mg'),
      ];
      final s = DrugSuggester((_, _) async => DrugPage(rows, rows.length, rows.length), maxShown: 10);
      final r = await s.suggest('xx');
      expect(r.items.map((e) => '${e.name}|${e.strength}|${e.variants}'), [
        'Metformin 850mg|850mg|3',
        'Metformin 500mg|null|1',
        'Paracetamol 500|500mg|2',
        'Paracetamol 500 caplet|500 mg|1',
        'Panadol|500mg|1',
        'Panadol|250mg|1',
        'Panadol cảm cúm|500mg, 25mg, 5mg|2',
      ]);
    });

    test('bỏ dòng tên rác; "--" không hiện trong chi tiết', () async {
      final rows = [_d('--'), _d('Pabemin', strength: '--', form: 'Viên nén')];
      final s = DrugSuggester((_, _) async => DrugPage(rows, 2, 2));
      final r = await s.suggest('pa');
      expect(r.items.single.name, 'Pabemin');
      expect(r.items.single.details, 'Viên nén');
    });

    test('gõ thêm chữ khi trang trước đã đủ → lọc tại chỗ, không gọi mạng', () async {
      final rows = [_d('Amlodipin 5mg', ingredient: 'Amlodipin'), _d('Amlobest', ingredient: 'Amlodipine'), _d('Amoxicilin')];
      var calls = 0;
      final s = DrugSuggester((_, _) async {
        calls++;
        return DrugPage(rows, rows.length, rows.length);
      });
      await s.suggest('am');
      final r = await s.suggest('amlod');
      expect(calls, 1);
      expect(r.items.map((e) => e.name), ['Amlodipin 5mg', 'Amlobest']); // Amlobest khớp qua hoạt chất
      final r2 = await s.suggest('Amlodípin 5');
      expect(calls, 1);
      expect(r2.items.single.name, 'Amlodipin 5mg');
    });

    test('lọc tại chỗ ra rỗng (gõ sai chính tả) → vẫn hỏi DB', () async {
      var calls = 0;
      final s = DrugSuggester((q, _) async {
        calls++;
        final rows = calls == 1 ? [_d('Amlodipin')] : [_d('Amlodipin')]; // DB khớp mờ "amlodpin"
        return DrugPage(rows, 1, 1);
      });
      await s.suggest('am');
      final r = await s.suggest('amlodpin');
      expect(calls, 2);
      expect(r.items.single.name, 'Amlodipin');
    });

    test('trang trước chưa đủ (còn kết quả phía sau) → gọi mạng lại', () async {
      var calls = 0;
      final s = DrugSuggester((_, limit) async {
        calls++;
        return DrugPage([_d('Metformin')], 500, 1);
      });
      await s.suggest('me');
      await s.suggest('met');
      expect(calls, 2);
    });

    test('lỗi mạng → failed, không phải "không có thuốc"', () async {
      final s = DrugSuggester((_, _) async => throw Exception('offline'));
      final r = await s.suggest('para');
      expect(r.failed, isTrue);
      expect(r.items, isEmpty);
    });

    test('dưới 2 ký tự không gọi', () async {
      var calls = 0;
      final s = DrugSuggester((_, _) async {
        calls++;
        return const DrugPage([], 0, 0);
      });
      await s.suggest(' p ');
      expect(calls, 0);
    });
  });
}
