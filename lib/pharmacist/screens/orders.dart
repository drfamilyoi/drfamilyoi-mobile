// DFOI-457 · p59 hộp đơn thuốc (tab theo trạng thái như p46), chi tiết đơn, p60 lên đơn.
// DFOI-464: "Thay thuốc" trên từng dòng khi đơn đang soạn. Mọi luật ở máy chủ (136/138).
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../features/consultation/consultation_workspace_navigation.dart'
    show openPharmacistWorkspace, pharmacistWorkspaceRoutes;
import '../../core/ui/paged_list.dart';
import '../../features/orders/order_api.dart';
import '../../screens/drug_dictionary/drug_dictionary_repository.dart' show DrugEntry;
import '../../screens/drug_dictionary/drug_dictionary_view.dart' show DrugDictionaryView;
import '../data/backend.dart';
import '../design.dart';

typedef OpenOrderChat = Future<void> Function(BuildContext context, String sessionId);

Future<void> _openChat(BuildContext context, String sessionId) =>
    openPharmacistWorkspace(Navigator.of(context), sessionId, routes: pharmacistWorkspaceRoutes);

/// Route 'p59': không đối số = danh sách, id đơn = chi tiết (bấm push mở thẳng chi tiết).
class P59OrdersRoute extends StatelessWidget {
  const P59OrdersRoute({super.key});
  @override
  Widget build(BuildContext context) {
    final arg = ModalRoute.of(context)?.settings.arguments;
    return arg is String ? P59OrderDetail(orderId: arg) : const P59Orders();
  }
}

class P59Orders extends StatefulWidget {
  final PharmacistOrderApi? api;
  final String? me;
  const P59Orders({super.key, this.api, this.me});
  @override
  State<P59Orders> createState() => _ListState();
}

class _ListState extends State<P59Orders> {
  late final PharmacistOrderApi _api = widget.api ?? orderApi;
  late final String? _me = widget.me ?? Backend.uid;
  List<Order>? _items;
  String? _next;
  bool _failed = false, _loadingMore = false, _failedMore = false;
  int _request = 0;
  int _tab = 0;

  static const _tabs = ['Chờ xác nhận', 'Đang soạn', 'Chờ thanh toán', 'Đang giao', 'Đã giao', 'Đã huỷ'];

  /// Tab → `status` của `GET /api/v1/orders` (DFOI-472, lọc ở máy chủ). "Đã huỷ" gồm cả đơn
  /// đã rời mình (bị chuyển, hết giờ, mình từ chối) = `GONE`.
  static const _statuses = ['PENDING', 'ACCEPTED', 'AWAITING_PAYMENT', 'SHIPPING', 'DELIVERED', 'CANCELLED,CANNOT_FULFIL,GONE'];

  @override
  void initState() {
    super.initState();
    orderPushes.addListener(_onPush);
    _load();
  }

  @override
  void dispose() {
    orderPushes.removeListener(_onPush);
    super.dispose();
  }

  void _onPush() {
    if (orderPushes.value != null) _load();
  }

  void _select(int tab) {
    if (tab == _tab) return;
    setState(() {
      _tab = tab;
      _items = null;
      _next = null;
      _failed = false;
    });
    _load();
  }

  Future<void> _load() async {
    final request = ++_request;
    try {
      final page = await _api.pharmacistOrders(status: _statuses[_tab]);
      if (mounted && request == _request) {
        setState(() {
          _items = page.items;
          _next = page.next;
          _failed = false;
          _failedMore = false;
        });
      }
    } catch (_) {
      if (mounted && request == _request) setState(() => _failed = true);
    }
  }

  Future<void> _more() async {
    final before = _next;
    if (before == null || _loadingMore) return;
    final request = _request;
    setState(() => _loadingMore = true);
    try {
      final page = await _api.pharmacistOrders(status: _statuses[_tab], before: before);
      if (mounted && request == _request) {
        setState(() {
          _items = [...?_items, ...page.items];
          _next = page.next;
          _failedMore = false;
        });
      }
    } catch (_) {
      if (mounted && request == _request) setState(() => _failedMore = true);
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final shown = _items ?? const <Order>[];
    return PScreen(
      onRefresh: _load,
      top: const PharmTopBar(kicker: 'Đơn thuốc', title: 'Đơn thuốc', back: true),
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (i, label) in _tabs.indexed)
            Chip2(label, selected: _tab == i, onTap: () => _select(i)),
        ]),
        const SizedBox(height: 12),
        if (_items == null && !_failed) const LinearProgressIndicator(),
        if (_failed) ...[const ErrorNote('Chưa tải được đơn thuốc.'), LinkBtn('Thử lại', onTap: _load)],
        if (_items != null && shown.isEmpty) Text('Không có đơn nào.', style: serif(14, color: T.n700)),
        for (final o in shown)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: ShellCard(
              padding: EdgeInsets.zero,
              child: InkWell(
                key: ValueKey('p59-order-${o.id}'),
                borderRadius: BorderRadius.circular(20), // = ShellCard radius; T.cardRadius after #217
                onTap: () async {
                  await Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => P59OrderDetail(orderId: o.id, api: _api, me: _me)));
                  _load();
                },
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(o.code, style: serif(15, weight: FontWeight.w600)),
                    Text('${DateFormat('dd/MM HH:mm').format(o.createdAt)} · ${o.userName ?? 'Khách'} · ${o.items.length} thuốc'
                        ' · ${o.pickup ? 'Lấy tại nhà thuốc' : 'Giao tận nơi'}', style: serif(13, color: T.n700)),
                    Text(o.pharmacistId == _me ? o.statusLabel : 'Đã chuyển đi', style: serif(13, color: T.green)),
                  ]),
                ),
              ),
            ),
          ),
        if (shown.isNotEmpty)
          PageContinuation(
            hasMore: _next != null,
            loading: _loadingMore,
            onLoad: _more,
            endLabel: null,
            error: _failedMore ? 'Chưa tải được trang tiếp theo.' : null,
          ),
      ]),
    );
  }
}

class P59OrderDetail extends StatefulWidget {
  final String orderId;
  final PharmacistOrderApi? api;
  final String? me;
  final OpenOrderChat? openChat;
  const P59OrderDetail({super.key, required this.orderId, this.api, this.me, this.openChat});
  @override
  State<P59OrderDetail> createState() => _DetailState();
}

class _DetailState extends State<P59OrderDetail> {
  late final PharmacistOrderApi _api = widget.api ?? orderApi;
  late final String? _me = widget.me ?? Backend.uid;
  Order? _order;
  bool _busy = false, _failed = false;

  @override
  void initState() {
    super.initState();
    orderPushes.addListener(_onPush);
    _load();
  }

  @override
  void dispose() {
    orderPushes.removeListener(_onPush);
    super.dispose();
  }

  void _onPush() {
    if (orderPushes.value == widget.orderId) _load();
  }

  Future<void> _load() async {
    try {
      final o = await _api.detail(widget.orderId);
      if (mounted) {
        setState(() {
          _order = o;
          _failed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _run(Future<Order> Function() action, {String? done}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final o = await action();
      if (!mounted) return;
      setState(() => _order = o);
      if (done != null) notify(context, done);
    } on OrderFailure catch (e) {
      if (mounted) notify(context, e.message, bad: true);
      _load();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// AC3: lý do bắt buộc; bấm "Xác nhận" khi trống thì không đóng.
  Future<String?> _reason(String title) {
    final c = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(title),
        content: TextField(key: const ValueKey('p59-reason'), controller: c, maxLength: 500, autofocus: true,
            decoration: const InputDecoration(hintText: 'Lý do (bắt buộc)')),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(), child: const Text('Thôi')),
          TextButton(key: const ValueKey('p59-reason-ok'),
              onPressed: () {
                if (c.text.trim().isNotEmpty) Navigator.of(d).pop(c.text.trim());
              },
              child: const Text('Xác nhận')),
        ],
      ),
    );
  }

  Future<void> _accept(Order o) async {
    await _run(() => _api.accept(o.id), done: 'Đã nhận đơn. Nhắn khách trong chat của đơn.');
    final s = _order?.sessionId;
    if (mounted && s != null && _order?.status == OrderStatus.accepted) await (widget.openChat ?? _openChat)(context, s);
  }

  Future<void> _substitute(Order o, OrderItem line) async {
    final picked = await Navigator.of(context).push<DrugEntry>(MaterialPageRoute(
      builder: (c) => DrugDictionaryView(title: 'Thuốc thay cho ${line.name}', onPick: (e) => Navigator.of(c).pop(e)),
    ));
    if (picked == null || !mounted) return;
    final qty = TextEditingController(text: '${line.quantity}');
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('Đề nghị ${picked.name}'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: qty, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Số lượng')),
          TextField(controller: note, maxLength: 300, decoration: const InputDecoration(labelText: 'Ghi chú cho khách')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Thôi')),
          TextButton(onPressed: () => Navigator.of(d).pop(true), child: const Text('Gửi đề nghị')),
        ],
      ),
    );
    if (ok != true) return;
    await _run(() => _api.proposeSubstitute(o.id, line.id, drugId: picked.id,
        quantity: int.tryParse(qty.text.trim()) ?? line.quantity,
        note: note.text.trim().isEmpty ? null : note.text.trim()),
        done: 'Đã gửi đề nghị cho khách.');
  }

  @override
  Widget build(BuildContext context) {
    final o = _order;
    return PScreen(
      onRefresh: _load,
      top: PharmTopBar(kicker: 'Đơn thuốc', title: o?.code ?? 'Chi tiết đơn', back: true),
      body: o == null
          ? (_failed ? Column(children: [const ErrorNote('Chưa tải được đơn.'), LinkBtn('Thử lại', onTap: _load)]) : const LinearProgressIndicator())
          : _body(o, pharmacistOrderActions(o, _me)),
    );
  }

  Widget _row(String k, String v) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(children: [
      Expanded(child: Text(k, style: serif(14, color: T.n700))),
      Flexible(child: Text(v, style: serif(14), textAlign: TextAlign.right)),
    ]),
  );

  Widget _body(Order o, Set<PharmacistOrderAction> a) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    Text(o.pharmacistId == _me ? o.statusLabel : 'Đơn đã chuyển sang nhà thuốc khác',
        key: const ValueKey('p59-status'), style: serif(20, weight: FontWeight.w600, color: T.green)),
    const SizedBox(height: 8),
    _row('Khách', o.userName ?? '—'),
    if (o.forMemberName != null) _row('Người dùng thuốc', o.forMemberName!),
    _row('Nhận hàng', o.pickup ? 'Lấy tại nhà thuốc' : 'Giao tới ${o.deliveryAddress ?? ''}'),
    if (o.note != null) _row('Ghi chú', o.note!),
    const Divider(height: 24),
    for (final i in o.items) ...[
      _row('${i.name} × ${i.quantity}${i.available ? '' : ' (không bán)'}', i.unitPriceVnd == null ? '—' : vnd(i.unitPriceVnd! * i.quantity)),
      if (i.substitute case final s?)
        Text('Đang chờ khách: thay bằng ${s.name} × ${s.quantity}', style: serif(13, color: T.amber)),
      if (a.contains(PharmacistOrderAction.substitute) && i.substitute == null)
        Align(alignment: Alignment.centerLeft,
            child: LinkBtn('Thay thuốc', key: ValueKey('p59-sub-${i.id}'), onTap: _busy ? null : () => _substitute(o, i))),
    ],
    if (o.totalVnd != null) ...[const Divider(height: 24), _row('Tổng cộng', vnd(o.totalVnd!))],
    const SizedBox(height: 20),
    if (a.contains(PharmacistOrderAction.accept))
      Btn('Nhận đơn', key: const ValueKey('p59-accept'), busy: _busy, onTap: () => _accept(o)),
    if (a.contains(PharmacistOrderAction.price)) ...[
      Btn('Lên đơn', key: const ValueKey('p59-price'), enabled: !o.hasPendingSubstitute, onTap: () async {
        final r = await Navigator.of(context).push<Order>(MaterialPageRoute(builder: (_) => P60PriceOrder(order: o, api: _api)));
        if (r != null && mounted) setState(() => _order = r);
      }),
      if (o.hasPendingSubstitute)
        Text('Chờ khách trả lời đề nghị thay thuốc rồi mới lên đơn được.', style: serif(13, color: T.n700)),
    ],
    if (a.contains(PharmacistOrderAction.chat))
      Btn.outline('Nhắn khách', key: const ValueKey('p59-chat'), onTap: () => (widget.openChat ?? _openChat)(context, o.sessionId!)),
    if (a.contains(PharmacistOrderAction.refuse))
      Btn.outline(o.status == OrderStatus.pending ? 'Không xử lý được' : 'Chuyển nhà thuốc khác', key: const ValueKey('p59-refuse'),
          onTap: _busy ? null : () async {
            final r = await _reason('Vì sao nhà thuốc không xử lý được đơn?');
            if (r != null) await _run(() => _api.refuse(o.id, r), done: 'Đã báo khách. Khách sẽ chọn nhà thuốc khác hoặc huỷ.');
          }),
    if (a.contains(PharmacistOrderAction.cancel))
      Btn.outline('Huỷ đơn', key: const ValueKey('p59-cancel'), color: T.red, onTap: _busy ? null : () async {
        final r = await _reason('Huỷ đơn ${o.code}');
        if (r != null) await _run(() => _api.cancelWithReason(o.id, r), done: 'Đã huỷ đơn.');
      }),
    if (o.history.length > 1) ...[
      const SectionHead('Đơn đã qua'),
      for (final h in o.history) _row(h.pharmacistName, h.outcome ?? 'Đang giữ'),
    ],
  ]);
}

/// p60 "Lên đơn": mỗi dòng có bán (kèm đơn giá) hay không; phí giao chỉ khi giao tận nơi. Máy chủ tính tổng.
class P60PriceOrder extends StatefulWidget {
  final Order order;
  final PharmacistOrderApi? api;
  const P60PriceOrder({super.key, required this.order, this.api});
  @override
  State<P60PriceOrder> createState() => _PriceState();
}

class _PriceState extends State<P60PriceOrder> {
  late final PharmacistOrderApi _api = widget.api ?? orderApi;
  late final _price = {for (final i in widget.order.items) i.id: TextEditingController(text: i.unitPriceVnd?.toString() ?? '')};
  late final _sells = {for (final i in widget.order.items) i.id: i.available};
  final _fee = TextEditingController(text: '0');
  bool _busy = false;

  @override
  void dispose() {
    for (final c in _price.values) {
      c.dispose();
    }
    _fee.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _busy = true);
    try {
      final o = await _api.price(widget.order.id, [
        for (final i in widget.order.items)
          (id: i.id, available: _sells[i.id]!, unitPriceVnd: _sells[i.id]! ? int.tryParse(_price[i.id]!.text.trim()) : null),
      ], widget.order.pickup ? 0 : int.tryParse(_fee.text.trim()) ?? 0);
      if (mounted) Navigator.of(context).pop(o);
    } on OrderFailure catch (e) {
      if (mounted) notify(context, e.message, bad: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PScreen(
    top: PharmTopBar(kicker: 'Lên đơn', title: widget.order.code, back: true),
    body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final i in widget.order.items) ...[
        ToggleRow('${i.name} × ${i.quantity}', value: _sells[i.id]!, onChanged: (v) => setState(() => _sells[i.id] = v)),
        if (_sells[i.id]!)
          TextField(key: ValueKey('p60-price-${i.id}'), controller: _price[i.id], keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Đơn giá (₫ / đơn vị)')),
        const SizedBox(height: 12),
      ],
      if (!widget.order.pickup)
        TextField(key: const ValueKey('p60-fee'), controller: _fee, keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Phí giao hàng (₫)')),
      const SizedBox(height: 20),
      Btn('Gửi giá cho khách', key: const ValueKey('p60-submit'), busy: _busy, onTap: _submit),
      const SizedBox(height: 6),
      footnote('Khách thanh toán qua DrFamilyOi; nhà thuốc nhận 95% sau khi khách trả (5% phí nền tảng).'),
    ]),
  );
}
