import 'dart:convert';

// DFOI-456 · S63 tìm thuốc để mua, S64 chọn cách mua theo phân loại, S65 giỏ thuốc OTC.
// Giỏ từ toa đã có báo giá; giỏ dược thư gửi yêu cầu báo giá.
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../features/ai/medication_check.dart';
import '../../features/family/family_service.dart'
    show hostMembers;
import '../../features/orders/cart.dart';
import '../../features/orders/order_api.dart';
import '../../features/orders/product_images.dart';
import '../../features/orders/prescription_purchase.dart';
import '../../features/address/address_book.dart';
import '../../prototype/design.dart';
import '../../features/subscription/subscription_api.dart' show vnd;
import '../drug_dictionary/drug_dictionary_repository.dart';
import '../drug_dictionary/drug_dictionary_view.dart';
import '../address/address_book_views.dart';
import 'medicine_product_image.dart';
import 'cart_button.dart';
import 'prescription_purchase.dart';

class S63Shop extends StatefulWidget {
  const S63Shop({
    super.key,
    this.repository,
    this.prescriptions = const PrescriptionPurchaseApi(),
  });

  final DrugDictionaryRepository? repository;
  final PrescriptionPurchaseApi prescriptions;

  @override
  State<S63Shop> createState() => _S63ShopState();
}

class _S63ShopState extends State<S63Shop> with SingleTickerProviderStateMixin {
  late final _repository =
      widget.repository ??
      SupabaseDrugDictionaryRepository(productImages: loadProductImages);
  late final _tabs = TabController(length: 2, vsync: this)
    ..addListener(_tabChanged);
  int _selected = 0;
  int _historyVersion = 0;
  bool _openedHistory = false;

  void _tabChanged() {
    if (_selected == _tabs.index) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _selected = _tabs.index;
      _openedHistory = _openedHistory || _selected == 1;
    });
  }

  Future<void> _openPrescription() async {
    final sent = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => PrescriptionComposePage(
          api: widget.prescriptions,
          returnOnSent: true,
        ),
      ),
    );
    if (sent != true || !mounted) return;
    setState(() => _historyVersion++);
    _tabs.animateTo(1);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => DrugDictionaryFrame(
    title: 'Mua thuốc',
    shopCart: const CartButton(key: ValueKey('s63-cart')),
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(T.pageH, 0, T.pageH, 8),
          child: TabBar(
            controller: _tabs,
            labelColor: T.green,
            unselectedLabelColor: T.n700,
            labelStyle: serif(14, weight: FontWeight.w700, height: 1.2),
            indicatorColor: T.green,
            dividerColor: T.n200,
            labelPadding: const EdgeInsets.symmetric(horizontal: 4),
            tabs: [
              Padding(
                key: const ValueKey('shop-search-tab'),
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: const Text('Mua thuốc', textAlign: TextAlign.center),
              ),
              Padding(
                key: const ValueKey('prescription-history'),
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: const Text(
                  'Lịch sử toa thuốc',
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: IndexedStack(
            index: _selected,
            sizing: StackFit.expand,
            children: [
              ExcludeFocus(
                excluding: _selected != 0,
                child: DrugDictionaryView(
                  repository: _repository,
                  detailRoute: 's64',
                  embedded: true,
                  browseIntro: _ShopPrescriptionAction(
                    onOpen: _openPrescription,
                  ),
                ),
              ),
              if (_openedHistory)
                PrescriptionRequestsPage(
                  key: ValueKey(_historyVersion),
                  api: widget.prescriptions,
                  embedded: true,
                )
              else
                const SizedBox.shrink(),
            ],
          ),
        ),
      ],
    ),
  );
}

class _ShopPrescriptionAction extends StatelessWidget {
  const _ShopPrescriptionAction({required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => ClinicalSpotlight(
    padding: EdgeInsets.zero,
    child: Material(
      type: MaterialType.transparency,
      child: InkWell(
        key: const ValueKey('prescription-purchase'),
        borderRadius: BorderRadius.circular(T.dialogRadius),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Mua thuốc theo toa',
                      style: serif(17, weight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Gửi ảnh toa để dược sĩ kiểm tra và báo giá.',
                      style: serif(14, color: T.n700, height: 1.45),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              const ClinicalIllustration(
                ClinicalArt.medication,
                key: ValueKey('shop-medication-illustration'),
                size: 76,
              ),
              const SizedBox(width: 8),
              const Icon(
                PhosphorIconsRegular.caretRight,
                color: T.green,
                size: 18,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class S64DrugToBuy extends StatelessWidget {
  const S64DrugToBuy({super.key});

  @override
  Widget build(BuildContext context) {
    final args = ModalRoute.of(context)?.settings.arguments;
    return DrugDetailView(
      selection: args is DrugSelection ? args : null,
      shopCart: const CartButton(key: ValueKey('s63-cart')),
      action: (entry) => _AddToCart(entry: entry),
    );
  }
}

class _AddToCart extends StatelessWidget {
  const _AddToCart({required this.entry});

  final DrugEntry entry;

  @override
  Widget build(BuildContext context) {
    final canOrder =
        entry.active && entry.saleClass == DrugSaleClass.overTheCounter;
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: T.shell,
        border: Border(top: BorderSide(color: T.n200)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(T.pageH, 10, T.pageH, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (canOrder) ...[
              Text(
                'Nhà thuốc báo giá sau khi nhận yêu cầu.',
                style: serif(13, color: T.n700),
              ),
              const SizedBox(height: 8),
              PrimaryButton(
                'Thêm vào giỏ',
                key: const ValueKey('s64-add'),
                onTap: () {
                  if (!cart.acceptsSource(null)) {
                    toast('Hãy gửi đơn từ toa hoặc dọn giỏ trước khi thêm thuốc khác.', error: true);
                    return;
                  }
                  if (cart.add(
                    entry.id,
                    entry.name,
                    imageUrl: entry.productImageUrl,
                    packaging: drugText(entry.data['dong_goi']),
                    dosageForm: drugText(entry.data['dang_bao_che']),
                  )) {
                    toast('Đã thêm ${entry.name} vào giỏ.');
                  } else {
                    final atLimit =
                        cart.quantityOf(entry.id) >= Cart.maxQuantity;
                    toast(
                      atLimit
                          ? 'Mỗi loại thuốc có thể thêm tối đa ${Cart.maxQuantity} đơn vị.'
                          : 'Giỏ đã đủ ${Cart.maxLines} loại thuốc.',
                      error: true,
                    );
                  }
                },
              ),
            ] else if (entry.active) ...[
              Text(
                entry.saleClass == DrugSaleClass.prescription
                    ? 'Thuốc kê đơn được mua tại nhà thuốc.'
                    : 'Chưa rõ phân loại. Dược sĩ có thể kiểm tra toa giúp bạn.',
                style: serif(13, color: T.n700),
              ),
              const SizedBox(height: 8),
              const _PrescriptionPurchaseButton(),
              const SizedBox(height: 6),
              const FindPharmacyButton(),
            ] else
              Text(
                'Thuốc hiện không thể đặt mua.',
                style: serif(13, color: T.n700),
              ),
          ],
        ),
      ),
    );
  }
}

class _PrescriptionPurchaseButton extends StatelessWidget {
  const _PrescriptionPurchaseButton();

  @override
  Widget build(BuildContext context) {
    void open() => Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => const PrescriptionComposePage(),
    ));
    const label = 'Mua thuốc theo toa';
    const key = ValueKey('prescription-purchase');
    const icon = Icons.receipt_long_outlined;
    return PrimaryButton(label, key: key, icon: icon, onTap: open);
  }
}

typedef CartMember = ({String id, String name});


class S65Cart extends StatefulWidget {
  final OrderApi? api;
  final Future<MedicationCheck> Function(List<String> names, String? patientId)? check;
  final Future<List<CartMember>> Function()? members;
  /// Sổ địa chỉ (DFOI-479); test truyền bản giả.
  final AddressBook? addresses;
  const S65Cart({super.key, this.api, this.check, this.members, this.addresses});
  @override
  State<S65Cart> createState() => _CartState();
}

class _CartState extends State<S65Cart> {
  late final OrderApi _api = widget.api ?? orderApi;
  late final AddressBook _book = widget.addresses ?? addressBook;
  /// Địa chỉ giao đã chọn (mặc định của sổ lúc mở). null + [_addressFailed] = chưa tải được sổ.
  UserAddress? _address;
  bool _addressLoaded = false, _addressFailed = false;
  final _note = TextEditingController();
  List<CartMember> _members = const [];
  String? _member; // null = tôi
  bool _pickup = false, _confirming = false;
  String? _progress;
  bool get _busy => _progress != null || _confirming;

  /// 187: giỏ từ toa thuộc đúng người của toa (máy chủ cũng ép); giỏ thường theo chip đang chọn.
  String? get _forMember => switch (cart.value.firstOrNull) {
    CartLine(prescriptionId: _?, :final forMemberId) => forMemberId,
    _ => _member,
  };

  @override
  void initState() {
    super.initState();
    (widget.members ?? hostMembers)().then((m) {
      if (mounted) setState(() => _members = m);
    }, onError: (_) {});
    _loadAddress();
  }

  Future<void> _loadAddress() async {
    if (_addressFailed) setState(() => _addressFailed = false);
    try {
      final all = await _book.list();
      if (mounted) setState(() { _address ??= all.firstOrNull; _addressLoaded = true; });
    } catch (_) {
      if (mounted) setState(() => _addressFailed = true);
    }
  }

  /// Sổ trống thì mở thẳng form thêm; có thì mở sổ ở chế độ chọn. Thêm xong là đã chọn.
  Future<void> _chooseAddress() async {
    final nav = Navigator.of(context);
    final UserAddress? picked;
    if (_addressLoaded && _address == null) {
      picked = await nav.push<UserAddress>(MaterialPageRoute(
          builder: (_) => AddressFormScreen(book: _book, makeDefault: true)));
    } else {
      picked = await nav.push<UserAddress>(MaterialPageRoute(
          builder: (_) => S67AddressBook(pick: true, selectedId: _address?.id, book: _book)));
    }
    if (picked != null && mounted) setState(() { _address = picked; _addressLoaded = true; });
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<bool> _confirmRemove(CartLine line) async {
    if (_busy) return false;
    final confirmed = await showClinicalConfirmation(
      context,
      ClinicalConfirmation(
        title: 'Xoá thuốc khỏi giỏ?',
        message: line.name,
        confirmLabel: 'Xoá thuốc',
        cancelLabel: 'Giữ lại',
        destructive: true,
        confirmKey: const ValueKey('s65-confirm-remove'),
      ),
    );
    return confirmed == true && mounted && !_busy;
  }

  Future<MedicationCheck> _check(List<String> names) =>
      (widget.check ?? (n, p) => MedicationCheckApi().checkAll(n, patientId: p))(names, _forMember);

  /// AC2: cảnh báo như S23; người dùng quyết định.
  Future<bool> _confirm(MedicationCheck r, {required bool quoted}) async =>
      await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        builder: (c) => Padding(
          padding: const EdgeInsets.all(20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Có thể có tương tác', style: serif(18, weight: FontWeight.w600)),
            const SizedBox(height: 8),
            for (final x in r.conflicts) Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text('• ${x.message}', style: serif(14, color: x.risk == 'HIGH' ? T.red : T.n700)),
            ),
            const SizedBox(height: 8),
            Text(
              quoted
                  ? 'Xem lại các thuốc trong giỏ trước khi đặt mua.'
                  : 'Bạn có thể bỏ thuốc khỏi giỏ, hoặc vẫn gửi để dược sĩ tư vấn thêm.',
              style: serif(13.5, color: T.n700),
            ),
            const SizedBox(height: 16),
            PrimaryButton(quoted ? 'Tiếp tục đặt mua' : 'Vẫn gửi', key: const ValueKey('s65-send-anyway'), onTap: () => Navigator.of(c).pop(true)),
            const SizedBox(height: 8),
            GhostButton('Sửa giỏ', key: const ValueKey('s65-edit-cart'), onTap: () => Navigator.of(c).pop(false)),
          ]),
        ),
      ) ==
      true;

  int? _quotedSubtotal(List<CartLine> lines) {
    if (lines.isEmpty ||
        lines.any((line) => line.unitPriceVnd == null || line.quoteDeliveryFeeVnd == null)) {
      return null;
    }
    return lines.fold<int>(
      0, (sum, line) => sum + line.unitPriceVnd! * line.quantity,
    );
  }

  Future<void> _send() async {
    final lines = cart.value;
    if (lines.isEmpty || _busy) return;
    final address = _address?.deliveryText;
    if (!_pickup && address == null) {
      toast('Chọn địa chỉ giao hàng.', error: true);
      if (!_addressFailed) _chooseAddress();
      return;
    }
    final prescriptionId = lines.first.prescriptionId;
    final quoted = _quotedSubtotal(lines) != null;
    final draft = OrderDraft(
      pickup: _pickup,
      forMemberId: _forMember,
      deliveryAddress: _pickup ? null : address,
      note: _note.text.trim().isEmpty ? null : _note.text.trim(),
      prescriptionId: prescriptionId,
      lines: [
        if (prescriptionId == null)
          for (final line in lines) (drugId: line.drugId, quantity: line.quantity),
      ],
      prescriptionLines: [
        if (prescriptionId != null)
          for (final line in lines) (index: line.prescriptionLine!, quantity: line.quantity),
      ],
    );
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _progress = 'Đang kiểm tra tương tác thuốc');
    try {
      MedicationCheck? result;
      try {
        result = await _check([for (final line in lines) line.name]);
      } catch (_) {
        if (mounted) toast('Chưa kiểm tra được tương tác thuốc. Đơn vẫn gửi được.', error: true);
      }
      if (!mounted) return;
      if (result != null && result.conflicts.isNotEmpty) {
        setState(() {
          _progress = null;
          _confirming = true;
        });
        if (!await _confirm(result, quoted: quoted) || !mounted) return;
      }
      setState(() {
        _confirming = false;
        _progress = quoted ? 'Đang chuẩn bị thanh toán' : 'Đang gửi đơn cho dược sĩ';
      });
      final requestId = cart.submissionId(jsonEncode(draft.toJson()));
      final o = await _api.create(OrderDraft(
        pickup: draft.pickup,
        lines: draft.lines,
        forMemberId: draft.forMemberId,
        deliveryAddress: draft.deliveryAddress,
        note: draft.note,
        prescriptionId: draft.prescriptionId,
        prescriptionLines: draft.prescriptionLines,
        requestId: requestId,
      ));
      cart.clear();
      if (!mounted) return;
      if (o.status != OrderStatus.awaitingPayment) {
        toast(o.status == OrderStatus.cannotFulfil
            ? 'Chưa có nhà thuốc nào đang trực. Đơn chờ ở "Đơn thuốc của tôi".'
            : 'Đã gửi đơn cho dược sĩ. Chưa thanh toán gì cả.');
      }
      Navigator.of(context).pushReplacementNamed('s66', arguments: o.id);
    } on OrderFailure catch (e) {
      if (mounted) toast(e.message, error: true);
    } finally {
      if (mounted) {
        setState(() {
          _progress = null;
          _confirming = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<List<CartLine>>(
    valueListenable: cart,
    builder: (context, lines, _) {
      final subtotal = _quotedSubtotal(lines);
      final quoted = subtotal != null;
      final deliveryFee = quoted && !_pickup ? lines.first.quoteDeliveryFeeVnd! : 0;
      return PopScope(
        canPop: !_busy,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Screen(
              bottomSafeArea: true,
              masthead: const Masthead(kicker: '', title: 'Giỏ thuốc', back: true),
              footer: lines.isEmpty
                  ? null
                  : DecoratedBox(
                      decoration: const BoxDecoration(
                        color: T.shell,
                        border: Border(top: BorderSide(color: T.n200)),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(T.pageH, 10, T.pageH, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (quoted)
                              Row(
                                children: [
                                  Expanded(child: Text('Tổng thanh toán', style: serif(14, color: T.n700))),
                                  const SizedBox(width: 8),
                                  Flexible(child: Text(
                                    vnd(subtotal + deliveryFee),
                                    textAlign: TextAlign.end,
                                    style: serif(16, weight: FontWeight.w700),
                                  )),
                                ],
                              )
                            else
                              Text(
                                'Nhà thuốc sẽ xác nhận và báo giá trước khi bạn thanh toán.',
                                style: serif(13, color: T.n700),
                              ),
                            const SizedBox(height: 8),
                            PrimaryButton(
                              quoted ? 'Tiếp tục thanh toán' : 'Gửi cho dược sĩ',
                              key: const ValueKey('s65-send'),
                              onTap: _busy ? null : _send,
                            ),
                          ],
                        ),
                      ),
                    ),
              body: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ClinicalSpotlight(
                    tint: T.infoTint,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            lines.isEmpty ? 'Giỏ thuốc đang trống' : '${lines.length} loại thuốc',
                            style: serif(17, weight: FontWeight.w700, height: 1.35),
                          ),
                        ),
                        const SizedBox(width: 10),
                        const ClinicalIllustration(ClinicalArt.medication, size: 68),
                      ],
                    ),
                  ),
                  if (lines.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    if (lines.first.prescriptionId != null && !quoted) ...[
                      Text(
                        'Nhà thuốc đã tư vấn toa sẽ xác nhận quy cách và báo giá.',
                        style: serif(14, color: T.n700, height: 1.4),
                      ),
                      const SizedBox(height: 12),
                    ],
                    for (final line in lines)
                      Padding(
                        key: ValueKey(line.drugId),
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Dismissible(
                          key: ValueKey('s65-swipe-${line.drugId}'),
                          direction: _busy
                              ? DismissDirection.none
                              : DismissDirection.endToStart,
                          confirmDismiss: (_) => _confirmRemove(line),
                          onDismissed: (_) => cart.remove(line.drugId),
                          background: DecoratedBox(
                            decoration: BoxDecoration(
                              color: T.redTint,
                              borderRadius: BorderRadius.circular(T.cardRadius),
                            ),
                            child: const Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: Padding(
                                padding: EdgeInsetsDirectional.only(end: 20),
                                child: Icon(
                                  PhosphorIconsRegular.trash,
                                  color: T.red,
                                ),
                              ),
                            ),
                          ),
                          child: _CartProduct(
                            line: line,
                            enabled: !_busy,
                            onRemove: () async {
                              if (await _confirmRemove(line))
                                cart.remove(line.drugId);
                            },
                          ),
                        ),
                      ),
                    const SectionLabel('Người dùng thuốc'),
                    ShellCard(
                      child: lines.firstOrNull?.prescriptionId != null
                          ? Text('Theo toa: ${lines.first.forMemberName ?? 'Tôi'}',
                              key: const ValueKey('s65-rx-member'), style: serif(15, weight: FontWeight.w600))
                          : Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                Chip2('Tôi', selected: _member == null, onTap: () => setState(() => _member = null)),
                                for (final member in _members)
                                  Chip2(member.name, selected: _member == member.id, onTap: () => setState(() => _member = member.id)),
                              ],
                            ),
                    ),
                    const SectionLabel('Nhận thuốc'),
                    ShellCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Wrap(spacing: 8, runSpacing: 8, children: [
                            Chip2('Giao tận nơi', selected: !_pickup, onTap: () => setState(() => _pickup = false)),
                            Chip2('Lấy tại nhà thuốc', selected: _pickup, onTap: () => setState(() => _pickup = true)),
                          ]),
                          if (quoted) ...[
                            const SizedBox(height: 10),
                            Text('Phí giao hàng: ${vnd(deliveryFee)}', style: serif(14, color: T.n700)),
                          ],
                          if (!_pickup) ...[
                            const SizedBox(height: 12),
                            _DeliveryAddress(
                              address: _address,
                              loading: !_addressLoaded && !_addressFailed,
                              failed: _addressFailed,
                              onTap: _busy ? null : (_addressFailed ? _loadAddress : _chooseAddress),
                            ),
                          ],
                          const SizedBox(height: 8),
                          TextField(
                            key: const ValueKey('s65-note'),
                            controller: _note,
                            minLines: 2,
                            maxLines: 4,
                            maxLength: 1000,
                            decoration: const InputDecoration(labelText: 'Ghi chú cho nhà thuốc (không bắt buộc)', alignLabelWithHint: true),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (_progress case final String progress)
              BlockSemantics(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    const ModalBarrier(key: ValueKey('s65-progress-barrier'), dismissible: false, color: Colors.black38),
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 320),
                          child: ShellCard(
                            child: Semantics(
                              container: true,
                              liveRegion: true,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const CircularProgressIndicator(color: T.green),
                                  const SizedBox(height: 16),
                                  Text(progress, textAlign: TextAlign.center, style: serif(16, weight: FontWeight.w700)),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      );
    },
  );
}

class _CartProduct extends StatelessWidget {
  const _CartProduct({
    required this.line,
    required this.enabled,
    required this.onRemove,
  });

  final CartLine line;
  final bool enabled;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => ShellCard(
    padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MedicineProductImage(url: line.imageUrl, size: 68),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(line.name, style: serif(16, weight: FontWeight.w700, height: 1.35)),
                  if (line.packaging case final String packaging)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(packaging, style: serif(14, color: T.n700)),
                    ),
                  if (line.unitPriceVnd case final price?) ...[
                    const SizedBox(height: 4),
                    Text(vnd(price), style: serif(14, weight: FontWeight.w700)),
                  ],
                  if (line.dosageForm case final String form)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(form, style: serif(13, color: T.n700)),
                    ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Xoá ${line.name} khỏi giỏ',
              onPressed: enabled ? onRemove : null,
              icon: const Icon(
                PhosphorIconsRegular.trash,
                color: T.n700,
                size: 19,
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        const Divider(height: 1, color: T.n200),
        Row(
          children: [
            Expanded(child: Text('Số lượng', style: serif(14, color: T.n700))),
            IconButton(
              key: ValueKey('s65-minus-${line.drugId}'),
              onPressed: enabled
                  ? () => cart.setQuantity(line.drugId, line.quantity - 1)
                  : null,
              tooltip: line.quantity == 1
                  ? 'Bỏ thuốc khỏi giỏ'
                  : 'Giảm số lượng',
              icon: const Icon(PhosphorIconsRegular.minus, size: 18),
            ),
            Text('${line.quantity}', style: serif(15, weight: FontWeight.w700)),
            IconButton(
              key: ValueKey('s65-plus-${line.drugId}'),
              onPressed: !enabled || line.quantity >= Cart.maxQuantity
                  ? null
                  : () => cart.setQuantity(line.drugId, line.quantity + 1),
              tooltip: line.quantity >= Cart.maxQuantity
                  ? 'Đã đạt tối đa ${Cart.maxQuantity} đơn vị'
                  : 'Tăng số lượng',
              icon: const Icon(PhosphorIconsRegular.plus, size: 18),
            ),
          ],
        ),
      ],
    ),
  );
}

/// "Giao tận nơi" (DFOI-479): địa chỉ đã chọn trong sổ, chạm để đổi hoặc thêm.
class _DeliveryAddress extends StatelessWidget {
  final UserAddress? address;
  final bool loading, failed;
  final VoidCallback? onTap;
  const _DeliveryAddress({required this.address, required this.loading, required this.failed, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final a = address;
    return InkWell(
      key: const ValueKey('s65-address'),
      borderRadius: BorderRadius.circular(12),
      onTap: loading ? null : onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          const Icon(PhosphorIconsRegular.mapPin, size: 22, color: T.green),
          const SizedBox(width: 10),
          Expanded(
            child: loading
                ? const LinearProgressIndicator(semanticsLabel: 'Đang tải sổ địa chỉ')
                : failed
                    ? Text('Chưa tải được sổ địa chỉ. Chạm để thử lại.', style: serif(14, color: T.red))
                    : a == null
                        ? Text('Thêm địa chỉ giao hàng', style: serif(15, weight: FontWeight.w600, color: T.green))
                        : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(a.label, style: serif(15, weight: FontWeight.w600)),
                            Text(a.line, style: serif(14, height: 1.4)),
                            Text('${a.recipientName} · ${a.recipientPhone}', style: serif(13.5, color: T.n700)),
                          ]),
          ),
          if (!loading && !failed) const Icon(PhosphorIconsRegular.caretRight, size: 20, color: T.n700),
        ]),
      ),
    );
  }
}
