import 'dart:async';

import 'package:drfamilyoi_mobile_pharmacist/features/address/address_book.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart' show ClinicalArt, ClinicalIllustration;
import 'package:drfamilyoi_mobile_pharmacist/screens/address/address_book_views.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

/// Sổ giả theo luật của 156: địa chỉ đầu là mặc định, đặt mặc định thì bỏ cái cũ.
class FakeAddressBook extends AddressBook {
  final items = <UserAddress>[];
  bool failList = false;
  int _n = 0;

  static const provinceList = [AdminUnit('01', 'Thành phố Hà Nội', 'Hà Nội'), AdminUnit('79', 'Thành phố Hồ Chí Minh', 'Hồ Chí Minh')];
  static const wardList = {
    '01': [AdminUnit('00004', 'Phường Ba Đình', 'Ba Đình'), AdminUnit('00070', 'Phường Hoàn Kiếm', 'Hoàn Kiếm')],
    '79': [AdminUnit('26734', 'Phường Sài Gòn', 'Sài Gòn')],
  };

  @override
  Future<List<AdminUnit>> provinces() async => provinceList;
  @override
  Future<List<AdminUnit>> wards(String provinceCode) async => wardList[provinceCode] ?? const [];
  @override
  Future<List<UserAddress>> list() async {
    if (failList) throw Exception('offline');
    return [...items.where((a) => a.isDefault), ...items.reversed.where((a) => !a.isDefault)];
  }

  UserAddress _copy(UserAddress a, {String? id, bool? isDefault}) => UserAddress(
    id: id ?? a.id, label: a.label, recipientName: a.recipientName, recipientPhone: a.recipientPhone,
    provinceCode: a.provinceCode, provinceName: a.provinceName, wardCode: a.wardCode, wardName: a.wardName,
    street: a.street, isDefault: isDefault ?? a.isDefault);

  @override
  Future<UserAddress> save(UserAddress a) async {
    var saved = _copy(a, id: a.id ?? 'a${++_n}', isDefault: a.isDefault || items.isEmpty);
    if (saved.isDefault) {
      for (var i = 0; i < items.length; i++) {
        items[i] = _copy(items[i], isDefault: false);
      }
    }
    final i = items.indexWhere((x) => x.id == saved.id);
    if (i >= 0) {
      items[i] = saved;
    } else {
      items.add(saved);
    }
    return saved;
  }

  @override
  Future<void> setDefault(String id) async {
    for (var i = 0; i < items.length; i++) {
      items[i] = _copy(items[i], isDefault: items[i].id == id);
    }
  }

  @override
  Future<void> delete(String id) async => items.removeWhere((a) => a.id == id);
}

const home = UserAddress(id: 'h', label: 'Nhà', recipientName: 'An', recipientPhone: '0912345678',
    provinceCode: '01', provinceName: 'Thành phố Hà Nội', wardCode: '00004', wardName: 'Phường Ba Đình',
    street: '12 Lê Lợi', isDefault: true);

Future<AddressOwner> _me() async => (name: 'Nguyễn An', phone: '+84912345678', legacyAddress: '5 Trần Phú, Quận Ba Đình');

void main() {
  setUp(() => GoogleFonts.config.allowRuntimeFetching = false);

  test('search folds Vietnamese: "hoan kiem" finds Phường Hoàn Kiếm', () {
    final r = searchUnits(FakeAddressBook.wardList['01']!, 'hoan kiem');
    expect(r.single.code, '00070');
    expect(searchUnits(FakeAddressBook.wardList['01']!, '  ').length, 2);
  });

  test('localPhone: E.164 and spaces to 0xxxxxxxxx; anything else is null', () {
    expect(localPhone('+84912345678'), '0912345678');
    expect(localPhone('0912 345 678'), '0912345678');
    expect(localPhone('912345678'), '0912345678');
    expect(localPhone('12345'), isNull);
    expect(localPhone(null), isNull);
  });

  test('deliveryText is the order snapshot: street, ward, province · recipient · phone', () {
    expect(home.deliveryText, '12 Lê Lợi, Phường Ba Đình, Thành phố Hà Nội · An · 0912345678');
  });

  testWidgets('empty book offers the old free-text address as a draft; province → ward → save', (t) async {
    final book = FakeAddressBook();
    await t.pumpWidget(MaterialApp(home: S67AddressBook(book: book, owner: _me)));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('s67-empty')), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) => widget is ClinicalIllustration && widget.art == ClinicalArt.address,
      ),
      findsOneWidget,
    );
    await t.tap(find.byKey(const ValueKey('s67-legacy-copy')));
    await t.pumpAndSettle();
    // Nháp chỉ điền số nhà/đường; người nhận lấy từ hồ sơ; tỉnh/xã phải chọn lại.
    expect(find.text('5 Trần Phú, Quận Ba Đình'), findsOneWidget);
    expect(find.text('Nguyễn An'), findsOneWidget);
    expect(find.text('0912345678'), findsOneWidget);
    await t.ensureVisible(find.byKey(const ValueKey('s67-save')));
    await t.tap(find.byKey(const ValueKey('s67-save')));
    await t.pumpAndSettle();
    expect(find.text('Chọn tỉnh/thành.'), findsOneWidget);
    await t.ensureVisible(find.byKey(const ValueKey('s67-province')));
    await t.tap(find.byKey(const ValueKey('s67-province')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('province-search')), 'ha noi');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('province-01')));
    await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(const ValueKey('s67-ward')));
    await t.tap(find.byKey(const ValueKey('s67-ward')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('ward-00004')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('s67-street')), '5 Trần Phú');
    await t.ensureVisible(find.byKey(const ValueKey('s67-save')));
    await t.tap(find.byKey(const ValueKey('s67-save')));
    await t.pumpAndSettle();
    final saved = book.items.single;
    expect((saved.provinceCode, saved.wardCode, saved.street, saved.isDefault), ('01', '00004', '5 Trần Phú', true));
    expect(find.text('5 Trần Phú, Phường Ba Đình, Thành phố Hà Nội'), findsOneWidget);
  });

  testWidgets('a delayed account phone does not overwrite a recipient phone edited by the user', (t) async {
    final owner = Completer<AddressOwner>();
    await t.pumpWidget(MaterialApp(home: AddressFormScreen(
      book: FakeAddressBook(),
      owner: () => owner.future,
    )));
    final phone = find.byKey(const ValueKey('s67-phone'));
    await t.enterText(phone, '0987654321');
    owner.complete(await _me());
    await t.pumpAndSettle();
    expect(t.widget<TextField>(phone).controller!.text, '0987654321');
  });

  testWidgets('changing province clears the ward', (t) async {
    final book = FakeAddressBook()..items.add(home);
    await t.pumpWidget(MaterialApp(home: AddressFormScreen(initial: home, book: book, owner: _me)));
    await t.pumpAndSettle();
    expect(find.text('Phường Ba Đình'), findsOneWidget);
    await t.ensureVisible(find.byKey(const ValueKey('s67-province')));
    await t.tap(find.byKey(const ValueKey('s67-province')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('province-79')));
    await t.pumpAndSettle();
    expect(find.text('Phường Ba Đình'), findsNothing);
    await t.ensureVisible(find.byKey(const ValueKey('s67-save')));
    await t.tap(find.byKey(const ValueKey('s67-save')));
    await t.pumpAndSettle();
    expect(find.text('Chọn xã/phường.'), findsOneWidget);
  });

  testWidgets('set default and delete from the menu', (t) async {
    final book = FakeAddressBook();
    await book.save(home);
    await book.save(const UserAddress(label: 'Cơ quan', recipientName: 'An', recipientPhone: '0912345678',
        provinceCode: '79', provinceName: 'Thành phố Hồ Chí Minh', wardCode: '26734', wardName: 'Phường Sài Gòn',
        street: '1 Lê Duẩn'));
    await t.pumpWidget(MaterialApp(home: S67AddressBook(book: book, owner: _me)));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('s67-menu-a1')));
    await t.pumpAndSettle();
    await t.tap(find.text('Đặt làm mặc định'));
    await t.pumpAndSettle();
    expect(book.items.firstWhere((a) => a.isDefault).label, 'Cơ quan');
    await t.tap(find.byKey(const ValueKey('s67-menu-h')));
    await t.pumpAndSettle();
    await t.tap(find.text('Xoá'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('s67-delete-confirm')));
    await t.pumpAndSettle();
    expect(book.items.map((a) => a.label), ['Cơ quan']);
  });

  testWidgets('pick mode returns the tapped address', (t) async {
    t.view.physicalSize = const Size(320, 650);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final book = FakeAddressBook()..items.add(home);
    UserAddress? picked;
    await t.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.5)),
        child: child!,
      ),
      home: Builder(builder: (c) => TextButton(
      onPressed: () async => picked = await Navigator.of(c).push<UserAddress>(
          MaterialPageRoute(builder: (_) => S67AddressBook(pick: true, book: book, owner: _me))),
      child: const Text('open'),
    ))));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(find.text('Chọn địa chỉ giao hàng'), findsOneWidget);
    expect(find.byKey(const ValueKey('s67-add')).hitTestable(), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('s67-address-h')));
    await t.pumpAndSettle();
    expect(picked?.id, 'h');
  });
}
