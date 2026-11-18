import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/drug_dictionary/drug_dictionary_repository.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/drug_dictionary/drug_dictionary_view.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/drug_dictionary/user_drug_screens.dart';

Map<String, dynamic> row(String id, {int total = 2}) => {
  'id': id,
  'ten_thuoc': 'Panadol $id',
  'total_count': total,
  'hoat_chat_chinh': 'Paracetamol',
  'ham_luong': '500 mg',
  'dang_bao_che': 'Viên nén',
  'dong_goi': 'Hộp 10 vỉ x 10 viên',
  'cong_ty_san_xuat': 'DAV manufacturer',
  'so_dang_ky': 'VD-$id',
  'monographs': <dynamic>[],
};

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  Future<void> open(WidgetTester tester, DictionaryRpc rpc) async {
    await tester.pumpWidget(
      MaterialApp(
        home: DrugDictionaryView(
          repository: SupabaseDrugDictionaryRepository(rpc: rpc),
          detailRoute: 's37',
        ),
        routes: {'s37': (_) => const S37()},
      ),
    );
  }

  Future<void> search(WidgetTester tester) async {
    await tester.enterText(find.byType(TextField), 'Pa');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'initial, minimum input, debounce, loading and multiple results',
    (tester) async {
      final pending = Completer<dynamic>();
      var calls = 0;
      await open(tester, (_, _) {
        calls++;
        return pending.future;
      });
      expect(find.text(drugDisclaimer), findsNothing);
      await tester.tap(find.byTooltip('Thông tin y khoa'));
      await tester.pumpAndSettle();
      expect(find.text(drugDisclaimer), findsOneWidget);
      await tester.tap(find.text('Đóng'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'P');
      await tester.pump(const Duration(milliseconds: 500));
      expect(calls, 0);
      await tester.enterText(find.byType(TextField), 'Pa');
      await tester.pump(const Duration(milliseconds: 299));
      expect(calls, 0);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1));
      expect(calls, 1);
      pending.complete([row('1'), row('2')]);
      await tester.pumpAndSettle();
      expect(find.text('Panadol 1'), findsOneWidget);
      expect(find.text('Panadol 2'), findsOneWidget);
      expect(find.text('Đường dùng: Chưa xác định'), findsWidgets);
      expect(find.text('Số đăng ký: VD-1'), findsOneWidget);
      expect(find.text('Quy cách đóng gói: Hộp 10 vỉ x 10 viên'), findsWidgets);
    },
  );

  testWidgets('no results', (tester) async {
    await open(tester, (_, _) async => []);
    await search(tester);
    expect(
      find.text('Không tìm thấy thuốc phù hợp. Hãy thử từ khóa khác.'),
      findsOneWidget,
    );
  });

  testWidgets('withdrawn and expired medicines are hidden from results', (
    tester,
  ) async {
    await open(
      tester,
      (_, _) async => [
        {...row('withdrawn', total: 3), 'is_da_rut_so_dang_ky': true},
        {...row('expired', total: 3), 'is_het_han': true},
        row('available', total: 3),
      ],
    );
    await search(tester);
    expect(find.text('Panadol withdrawn'), findsNothing);
    expect(find.text('Panadol expired'), findsNothing);
    expect(find.text('Panadol available'), findsOneWidget);
  });

  testWidgets('offline message and working retry', (tester) async {
    var fail = true;
    await open(tester, (_, _) async {
      if (fail) throw const SocketException('private raw host');
      return [row('1', total: 1)];
    });
    await search(tester);
    expect(find.text(drugConnectionMessage), findsOneWidget);
    expect(find.textContaining('private raw host'), findsNothing);
    fail = false;
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(find.text('Panadol 1'), findsOneWidget);
  });

  testWidgets(
    'selection opens correct S37 id and hides missing sections and source links',
    (tester) async {
      final pending = Completer<dynamic>();
      await open(tester, (name, params) async {
        if (name == 'search_drug_dictionary_with_packaging') {
          return [row('1'), row('2')];
        }
        expect(params, {'p_id': '2'});
        return pending.future;
      });
      await search(tester);
      await tester.ensureVisible(find.text('Panadol 2'));
      await tester.tap(find.text('Panadol 2'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      pending.complete({...row('2'), 'indications': 'Has indication'});
      await tester.pumpAndSettle();
      expect(find.text('Panadol 2'), findsOneWidget);
      expect(find.textContaining('Chưa có dữ liệu cho mục này'), findsNothing);
      expect(find.text('Thận trọng'), findsNothing);
      expect(find.text('Has indication'), findsOneWidget);
      expect(find.text('Nguồn'), findsOneWidget);
      expect(
        find.text('Quy cách đóng gói: Hộp 10 vỉ x 10 viên'),
        findsOneWidget,
      );
      expect(find.text(drugDisclaimer), findsNothing);
      await tester.tap(find.byTooltip('Thông tin y khoa'));
      await tester.pumpAndSettle();
      expect(find.text(drugDisclaimer), findsOneWidget);
      await tester.tap(find.text('Đóng'));
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.byType(DrugDetailView))).pop();
      await tester.pumpAndSettle();
      expect(find.text('Panadol 1'), findsOneWidget);
    },
  );

  testWidgets('service connection error retries product fetch', (tester) async {
    var fail = true;
    final repository = SupabaseDrugDictionaryRepository(
      rpc: (_, params) async {
        expect(params['p_id'], '1');
        if (fail) {
          throw const PostgrestException(
            message: 'raw server secret',
            code: '503',
          );
        }
        return row('1');
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: DrugDetailView(selection: DrugSelection('1', repository)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(drugServerMessage), findsOneWidget);
    expect(find.textContaining('secret'), findsNothing);
    fail = false;
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(find.text('Panadol 1'), findsOneWidget);
  });

  testWidgets('detail connection loss shows message and retry recovers', (
    tester,
  ) async {
    final pending = Completer<dynamic>();
    var calls = 0;
    final repository = SupabaseDrugDictionaryRepository(
      rpc: (_, _) {
        calls++;
        return calls == 1 ? pending.future : Future.value(row('1'));
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: DrugDetailView(selection: DrugSelection('1', repository)),
      ),
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    pending.completeError(const SocketException('raw private host'));
    await tester.pumpAndSettle();
    expect(find.text(drugConnectionMessage), findsOneWidget);
    expect(find.textContaining('raw private host'), findsNothing);
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(find.text('Panadol 1'), findsOneWidget);
    expect(find.text(drugConnectionMessage), findsNothing);
  });

  testWidgets(
    'connection loss during pagination preserves results and offset',
    (tester) async {
      var fail = true;
      final offsets = <int>[];
      await open(tester, (_, params) async {
        final offset = params['p_offset'] as int;
        offsets.add(offset);
        if (offset == 0) return [row('1', total: 2)];
        if (fail) throw const SocketException('private host');
        return [row('2', total: 2)];
      });
      await search(tester);
      await tester.ensureVisible(find.text('Tải thêm'));
      await tester.tap(find.text('Tải thêm'));
      await tester.pumpAndSettle();
      expect(find.text('Panadol 1'), findsOneWidget);
      expect(find.text(drugConnectionMessage), findsOneWidget);
      fail = false;
      await tester.ensureVisible(find.text('Thử lại'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Thử lại').hitTestable());
      await tester.pumpAndSettle();
      expect(offsets, [0, 1, 1]);
      expect(find.text('Panadol 1'), findsOneWidget);
      expect(find.text('Panadol 2'), findsOneWidget);
      expect(find.text(drugConnectionMessage), findsNothing);
    },
  );

  testWidgets('pagination loading keeps results and excludes duplicate ids', (
    tester,
  ) async {
    final next = Completer<dynamic>();
    await open(tester, (_, params) async {
      if (params['p_offset'] == 0) return [row('1', total: 3)];
      expect(params['p_offset'], 1);
      return next.future;
    });
    await search(tester);
    await tester.ensureVisible(find.text('Tải thêm'));
    await tester.tap(find.text('Tải thêm'));
    await tester.pump();
    expect(find.text('Panadol 1'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    next.complete([row('1', total: 3), row('2', total: 3)]);
    await tester.pumpAndSettle();
    expect(find.text('Panadol 1'), findsOneWidget);
    expect(find.text('Panadol 2'), findsOneWidget);
  });
}
