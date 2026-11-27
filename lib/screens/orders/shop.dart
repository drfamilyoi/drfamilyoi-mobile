// DFOI-456 · S63 tìm thuốc để mua (dược thư, cả OTC lẫn kê đơn), S64 chi tiết + "Thêm vào giỏ", S65 giỏ thuốc.
// Giỏ là yêu cầu, chưa phải thanh toán: dược sĩ báo giá sau (p60). Không có giá ở đây (Review 2).
import 'package:flutter/material.dart';

import '../../features/ai/medication_check.dart';
import '../../features/family/family_service.dart' show loadFamilyContext, loadMyFamily;
import '../../features/orders/cart.dart';
import '../../features/orders/order_api.dart';
import '../../features/profile/profile_service.dart' show loadProfile;
import '../../prototype/design.dart';
import '../drug_dictionary/drug_dictionary_repository.dart' show DrugEntry;
import '../drug_dictionary/drug_dictionary_view.dart';

class S63Shop extends StatelessWidget {
  const S63Shop({super.key});
  @override
  Widget build(BuildContext context) => const Stack(children: [
    DrugDictionaryView(detailRoute: 's64', title: 'Mua thuốc'),
    Positioned(right: 16, bottom: 24, child: CartButton()),
  ]);
}

class S64DrugToBuy extends StatelessWidget {
  const S64DrugToBuy({super.key});
  @override
  Widget build(BuildContext context) {
    final a = ModalRoute.of(context)?.settings.arguments;
    return Stack(children: [
      DrugDetailView(selection: a is DrugSelection ? a : null, action: (e) => AddToCart(entry: e)),
      const Positioned(right: 16, bottom: 24, child: CartButton()),
    ]);
  }
}

class AddToCart extends StatelessWidget {
  final DrugEntry entry;
  const AddToCart({super.key, required this.entry});
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    Text('Giá do nhà thuốc báo sau khi nhận đơn.', style: serif(13, color: T.n700)),
    const SizedBox(height: 8),
    PrimaryButton('Thêm vào giỏ', key: const ValueKey('s64-add'), onTap: () {
      if (cart.add(entry.id, entry.name)) {
        toast('Đã thêm ${entry.name} vào giỏ.');
      } else {
        toast('Giỏ đã đủ ${Cart.maxLines} thuốc.', error: true);
      }
    }),
    const SizedBox(height: 72), // chừa chỗ cho nút giỏ
  ]);
}

class CartButton extends StatelessWidget {
  const CartButton({super.key});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<List<CartLine>>(
    valueListenable: cart,
    builder: (context, lines, _) => lines.isEmpty
        ? const SizedBox.shrink()
        : Material(
            type: MaterialType.transparency,
            child: FloatingActionButton.extended(
              key: const ValueKey('s63-cart'),
              heroTag: 's63-cart',
              backgroundColor: T.green,
              onPressed: () => Navigator.of(context).pushNamed('s65'),
              label: Text('Giỏ thuốc (${lines.length})', style: serif(15, color: T.shell, weight: FontWeight.w600)),
            ),
          ),
  );
}

typedef CartMember = ({String id, String name});

/// Mua hộ chỉ được cho thành viên trong nhóm mình làm chủ (order_create kiểm family_relationships.caregiver_id).
Future<List<CartMember>> _hostMembers() async {
  final group = await loadFamilyContext();
  if (group == null || !group.isHost) return const [];
  return [for (final m in await loadMyFamily()) (id: m.$2.id, name: m.$2.fullName)];
}

class S65Cart extends StatefulWidget {
  final OrderApi? api;
  final Future<MedicationCheck> Function(List<String> names, String? patientId)? check;
  final Future<List<CartMember>> Function()? members;
  final Future<String?> Function()? myAddress;
  const S65Cart({super.key, this.api, this.check, this.members, this.myAddress});
  @override
  State<S65Cart> createState() => _CartState();
}

class _CartState extends State<S65Cart> {
  late final OrderApi _api = widget.api ?? orderApi;
  final _address = TextEditingController();
  final _note = TextEditingController();
  List<CartMember> _members = const [];
  String? _member; // null = tôi
  bool _pickup = false, _busy = false;

  @override
  void initState() {
    super.initState();
    (widget.members ?? _hostMembers)().then((m) {
      if (mounted) setState(() => _members = m);
    }, onError: (_) {});
    (widget.myAddress ?? () async => (await loadProfile()).$1.address)().then((a) {
      if (mounted && _address.text.isEmpty) _address.text = a ?? '';
    }, onError: (_) {});
  }

  @override
  void dispose() {
    _address.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<MedicationCheck> _check(List<String> names) =>
      (widget.check ?? (n, p) => MedicationCheckApi().checkAll(n, patientId: p))(names, _member);

  /// AC2: cảnh báo như S23; người dùng quyết định.
  Future<bool> _confirm(MedicationCheck r) async =>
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
            Text('Bạn có thể bỏ thuốc khỏi giỏ, hoặc vẫn gửi để dược sĩ tư vấn thêm.', style: serif(13.5, color: T.n700)),
            const SizedBox(height: 16),
            PrimaryButton('Vẫn gửi', key: const ValueKey('s65-send-anyway'), onTap: () => Navigator.of(c).pop(true)),
            const SizedBox(height: 8),
            GhostButton('Sửa giỏ', key: const ValueKey('s65-edit-cart'), onTap: () => Navigator.of(c).pop(false)),
          ]),
        ),
      ) ==
      true;

  Future<void> _send() async {
    final lines = cart.value;
    if (lines.isEmpty || _busy) return;
    final address = _address.text.trim();
    if (!_pickup && address.isEmpty) {
      toast('Nhập địa chỉ giao hàng.', error: true);
      return;
    }
    setState(() => _busy = true);
    try {
      MedicationCheck? r;
      try {
        r = await _check([for (final l in lines) l.name]);
      } catch (_) {
        toast('Chưa kiểm tra được tương tác thuốc. Đơn vẫn gửi được.', error: true);
      }
      if (r != null && r.conflicts.isNotEmpty && !await _confirm(r)) return;
      final o = await _api.create(OrderDraft(
        pickup: _pickup,
        forMemberId: _member,
        deliveryAddress: _pickup ? null : address,
        note: _note.text.trim().isEmpty ? null : _note.text.trim(),
        lines: [for (final l in lines) (drugId: l.drugId, quantity: l.quantity)],
      ));
      cart.clear();
      if (!mounted) return;
      toast(o.status == OrderStatus.cannotFulfil
          ? 'Chưa có nhà thuốc nào đang trực. Đơn chờ ở "Đơn thuốc của tôi".'
          : 'Đã gửi đơn cho dược sĩ. Chưa thanh toán gì cả.');
      Navigator.of(context).pushReplacementNamed('s66', arguments: o.id);
    } on OrderFailure catch (e) {
      toast(e.message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<List<CartLine>>(
    valueListenable: cart,
    builder: (context, lines, _) => Screen(
      masthead: const Masthead(kicker: 'MUA THUỐC', title: 'Giỏ thuốc', back: true),
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (lines.isEmpty) Text('Giỏ đang trống.', style: serif(14, color: T.n700)),
        for (final l in lines)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              Expanded(child: Text(l.name, style: serif(15))),
              TextButton(key: ValueKey('s65-minus-${l.drugId}'), onPressed: () => cart.setQuantity(l.drugId, l.quantity - 1),
                  child: const Text('−')),
              Text('${l.quantity}', style: serif(15, weight: FontWeight.w600)),
              TextButton(key: ValueKey('s65-plus-${l.drugId}'), onPressed: () => cart.setQuantity(l.drugId, l.quantity + 1),
                  child: const Text('+')),
            ]),
          ),
        const Divider(height: 24),
        Text('Ai sẽ dùng thuốc?', style: serif(14, weight: FontWeight.w600)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          Chip2('Tôi', selected: _member == null, onTap: () => setState(() => _member = null)),
          for (final m in _members) Chip2(m.name, selected: _member == m.id, onTap: () => setState(() => _member = m.id)),
        ]),
        const SizedBox(height: 16),
        Wrap(spacing: 8, children: [
          Chip2('Giao tận nơi', selected: !_pickup, onTap: () => setState(() => _pickup = false)),
          Chip2('Lấy tại nhà thuốc', selected: _pickup, onTap: () => setState(() => _pickup = true)),
        ]),
        if (!_pickup)
          TextField(key: const ValueKey('s65-address'), controller: _address, maxLength: 500,
              decoration: const InputDecoration(labelText: 'Địa chỉ giao hàng')),
        TextField(controller: _note, maxLength: 1000, decoration: const InputDecoration(labelText: 'Ghi chú cho nhà thuốc')),
        const SizedBox(height: 12),
        PrimaryButton('Gửi cho dược sĩ', key: const ValueKey('s65-send'), onTap: lines.isEmpty || _busy ? null : _send),
        const SizedBox(height: 6),
        Text('Dược sĩ xác nhận thuốc và báo giá trước, bạn chỉ thanh toán sau đó.', style: serif(12.5, color: T.n700)),
      ]),
    ),
  );
}
