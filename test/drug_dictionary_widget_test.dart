import 'dart:async';
import 'dart:io';
import 'package:drfamilyoi_mobile_pharmacist/features/orders/cart.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/orders/prescription_purchase.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/orders/medicine_product_image.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/orders/shop.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/drug_dictionary/drug_dictionary_repository.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/drug_dictionary/drug_dictionary_view.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/drug_dictionary/user_drug_screens.dart';
import 'address_book_test.dart' show FakeAddressBook;

Map<String, dynamic> row(String id, {int total = 2}) => {
  'id': id,
  'ten_thuoc': 'Panadol $id',
  'total_count': total,
  'hoat_chat_chinh': 'Paracetamol',
  'ham_luong': '500 mg',
  'dang_bao_che': 'Viên nén',
  'phan_loai_thuoc_enum': 2,
  'dong_goi': 'Hộp 10 vỉ x 10 viên',
  'cong_ty_san_xuat': 'DAV manufacturer',
  'so_dang_ky': 'VD-$id',
  'monographs': <dynamic>[],
};

class _ShopHistoryApi extends PrescriptionPurchaseApi {
  int loads = 0;

  @override
  Future<List<PrescriptionRequest>> list({required bool queue}) async {
    loads++;
    return [
      PrescriptionRequest(
        id: 'rx-shop',
        createdAt: DateTime(2026, 12, 2),
        status: 'WAITING',
      ),
    ];
  }
}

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

  testWidgets('buy by prescription opens the upload screen directly', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: S63Shop(repository: SupabaseDrugDictionaryRepository(rpc: (_, _) async => [])),
    ));

    await tester.tap(find.text('Mua thuốc theo toa'));
    await tester.pumpAndSettle();

    expect(find.text('Gửi toa thuốc'), findsOneWidget);
    expect(find.text('Chụp ảnh toa thuốc'), findsOneWidget);
    expect(find.text('Chọn từ thư viện'), findsOneWidget);
    expect(find.text('Tìm nhà thuốc'), findsNothing);
  });

  testWidgets('shop tabs preserve search and show prescription statuses', (tester) async {
    final api = _ShopHistoryApi();
    await tester.pumpWidget(MaterialApp(
      home: S63Shop(
        repository: SupabaseDrugDictionaryRepository(rpc: (_, _) async => [row('1', total: 1)]),
        prescriptions: api,
      ),
    ));
    await search(tester);
    expect(api.loads, 0);
    await tester.tap(find.byKey(const ValueKey('prescription-history')));
    await tester.pumpAndSettle();
    expect(find.text('Lịch sử toa thuốc'), findsOneWidget);
    expect(find.text('Chờ dược sĩ').hitTestable(), findsOneWidget);
    expect(find.byType(TextField).hitTestable(), findsNothing);
    expect(find.byKey(const ValueKey('s63-cart')).hitTestable(), findsOneWidget);
    expect(api.loads, 1);

    await tester.tap(find.byKey(const ValueKey('shop-search-tab')));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField).hitTestable()).controller?.text, 'Pa');
    expect(find.text('Panadol 1').hitTestable(), findsOneWidget);
  });

  testWidgets('shop prioritizes search and swaps prescription shortcuts for results', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.5)),
        child: child!,
      ),
      home: S63Shop(repository: SupabaseDrugDictionaryRepository(
        rpc: (_, _) async => [row('1', total: 1)],
      )),
    ));
    final searchBox = find.byType(TextField);
    final purchase = find.byKey(const ValueKey('prescription-purchase'));
    final illustration = find.byKey(const ValueKey('shop-medication-illustration'));
    expect(tester.getTopLeft(searchBox).dy, lessThan(tester.getTopLeft(purchase).dy));
    expect(illustration.hitTestable(), findsOneWidget);
    expect(tester.getRect(purchase).contains(tester.getCenter(illustration)), isTrue);
    expect(find.text('Lịch sử toa thuốc'), findsOneWidget);
    expect(find.text('Tìm thuốc bạn cần'), findsNothing);
    await search(tester);
    expect(find.text('Panadol 1'), findsOneWidget);
    expect(purchase, findsNothing);
    expect(illustration, findsNothing);
    expect(find.byKey(const ValueKey('s63-cart')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final classification in [1, null]) {
    testWidgets('catalog classification $classification cannot enter the cart', (tester) async {
      final drug = {...row('1'), 'phan_loai_thuoc_enum': classification};
      final repository = SupabaseDrugDictionaryRepository(
        rpc: (name, _) async => name.contains('search') ? [drug] : drug,
      );
      cart.clear();
      addTearDown(cart.clear);
      await tester.pumpWidget(MaterialApp(
        home: S63Shop(repository: repository),
        routes: {'s64': (_) => const S64DrugToBuy()},
      ));

      await search(tester);
      await tester.tap(find.text('Panadol 1'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('s64-add')), findsNothing);
      expect(find.text('Mua thuốc theo toa').hitTestable(), findsOneWidget);
      expect(find.text('Tìm nhà thuốc').hitTestable(), findsOneWidget);
      expect(cart.value, isEmpty);
    });
  }

  testWidgets('purchase flow carries catalog images into the cart', (tester) async {
    const url = 'https://example.invalid/panadol.webp';
    final batches = <List<String>>[];
    final repository = SupabaseDrugDictionaryRepository(
      rpc: (name, _) async => name.contains('search')
          ? [row('1'), row('2')]
          : {...row('1'), 'indications': 'Nội dung chỉ định của thuốc.'},
      productImages: (ids) async {
        batches.add(ids.toList());
        return {'1': url};
      },
    );
    cart.clear();
    addTearDown(cart.clear);
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.5)),
        child: child!,
      ),
      home: S63Shop(repository: repository),
      routes: {
        's64': (_) => const S64DrugToBuy(),
        's65': (_) => S65Cart(members: () async => [], addresses: FakeAddressBook()),
      },
    ));
    await search(tester);
    final image = find.byType(MedicineProductImage);
    expect(tester.widgetList<MedicineProductImage>(image).map((w) => w.url), [url, null]);
    expect(tester.widgetList<MedicineProductImage>(image).map((w) => w.size), [104, 104]);
    expect(find.text('Hộp 10 vỉ x 10 viên'), findsNWidgets(2));
    expect(find.text('Số đăng ký: VD-1'), findsNothing);
    expect(batches, [['1', '2']]);
    await tester.tap(find.text('Panadol 1'));
    await tester.pumpAndSettle();
    expect(tester.widget<MedicineProductImage>(image).url, url);
    expect(tester.widget<MedicineProductImage>(image).size, greaterThan(200));
    expect(find.text('Panadol 1'), findsOneWidget);
    final add = find.byKey(const ValueKey('s64-add'));
    expect(add.hitTestable(), findsOneWidget);

    final indications = find.text('Chỉ định');
    await tester.scrollUntilVisible(indications.hitTestable(), 160);
    final indicationText = find.text('Nội dung chỉ định của thuốc.');
    expect(indicationText, findsNothing);
    await tester.tap(indications);
    await tester.pumpAndSettle();
    expect(indicationText, findsOneWidget);
    expect(add.hitTestable(), findsOneWidget);
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(cart.value.single.imageUrl, url);

    await tester.tap(find.byKey(const ValueKey('s63-cart')));
    await tester.pumpAndSettle();
    expect(tester.widget<MedicineProductImage>(image).url, url);
    expect(tester.takeException(), isNull);
    final plus = find.byKey(const ValueKey('s65-plus-1'));
    await tester.ensureVisible(plus);
    await tester.pumpAndSettle();
    await tester.tap(plus);
    await tester.pumpAndSettle();
    expect(cart.value.single.quantity, 2);
    expect(cart.value.single.imageUrl, url);
  });

  testWidgets('combination medicine separates product directions from ingredient references', (tester) async {
    final tiffy = {
      ...row('1', total: 1),
      'ten_thuoc': 'Tiffy Dey',
      'hoat_chat_chinh': 'Paracetamol; Chlorpheniramin maleat; Phenylephrin HCl',
      'ham_luong': '500 mg; 2 mg; 10 mg',
      'so_dang_ky': 'VD-19229-13',
      'indications': 'Chỉ định riêng ghi trong hồ sơ sản phẩm.',
      'monographs': [
        {
          'active_ingredient_name': 'Paracetamol',
          'indications': 'Chỉ định riêng của Paracetamol.',
          'dosage_instructions': 'Dữ liệu liều của Paracetamol.',
        },
      ],
    };
    final repository = SupabaseDrugDictionaryRepository(
      rpc: (name, _) async => name.contains('search') ? [tiffy] : tiffy,
    );
    await tester.pumpWidget(MaterialApp(
      home: S63Shop(repository: repository),
      routes: {'s64': (_) => const S64DrugToBuy()},
    ));
    await tester.enterText(find.byType(TextField), 'Tiffy');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tiffy Dey'));
    await tester.pumpAndSettle();

    expect(find.text(tiffy['hoat_chat_chinh']! as String), findsOneWidget);
    final product = find.text('Chỉ định');
    await tester.scrollUntilVisible(product.hitTestable(), 160);
    await tester.tap(product);
    await tester.pumpAndSettle();
    expect(find.text('Chỉ định riêng ghi trong hồ sơ sản phẩm.'), findsOneWidget);
    expect(find.text('Chỉ định riêng của Paracetamol.'), findsNothing);
    expect(find.textContaining('Chưa có dữ liệu liều dùng riêng'), findsOneWidget);
    expect(find.text('Liều dùng'), findsNothing);

    final reference = find.text('Liều tham khảo theo hoạt chất');
    await tester.scrollUntilVisible(reference.hitTestable(), 120, scrollable: find.byType(Scrollable).first);
    expect(find.text('Thông tin theo hoạt chất'), findsOneWidget);
    expect(find.text('Dữ liệu liều của Paracetamol.'), findsNothing);
    await tester.tap(reference);
    await tester.pumpAndSettle();
    expect(find.text('Paracetamol'), findsOneWidget);
    expect(find.text('Dữ liệu liều của Paracetamol.'), findsOneWidget);
  });

  testWidgets('normal drug lookup uses its existing icon even with an image URL', (tester) async {
    await open(tester, (_, _) async => [
      {...row('1', total: 1), 'image_url': 'https://example.invalid/panadol.webp'},
    ]);
    await search(tester);
    expect(find.text('Panadol 1'), findsOneWidget);
    expect(find.byType(MedicineProductImage), findsNothing);
  });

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
      expect(find.text('Paracetamol'), findsNWidgets(2));
      expect(find.text('Số đăng ký: VD-1'), findsOneWidget);
      expect(find.text('Viên nén'), findsNWidgets(2));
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
      expect(
        find.text('Quy cách đóng gói: Hộp 10 vỉ x 10 viên'),
        findsOneWidget,
      );
      expect(find.text('Panadol 2'), findsOneWidget);
      expect(find.textContaining('Chưa có dữ liệu cho mục này'), findsNothing);
      expect(find.text('Thận trọng'), findsNothing);
      await tester.tap(find.text('Chỉ định'));
      await tester.pumpAndSettle();
      expect(find.text('Has indication'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Nguồn').hitTestable(), 120, scrollable: find.byType(Scrollable).first);
      expect(find.text('Nguồn'), findsOneWidget);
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
