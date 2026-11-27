// S66 · "Đơn thuốc của tôi" (danh sách) và chi tiết đơn (DFOI-459). Một route 's66': không có đối số = danh sách,
// có id đơn = chi tiết. Thanh toán (DFOI-458): chọn cổng → BE mở trang → hỏi GET /payments/{id} tới khi xong.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/network/page_connection.dart';
import '../../features/ai/medication_check.dart';
import '../../features/consultation/consultation_routing.dart';
import '../../features/consultation/consultation_runtime.dart' show consultationRepository;
import '../consultation/consultation_chat_view.dart' show PatientConsultationChatView;
import '../consultation/consultation_views.dart' show consultationChatRoute;
import 'order_substitutes.dart';
import '../../features/orders/order_api.dart';
import '../../features/subscription/payment_webview.dart' show showPaymentPage;
import '../../features/subscription/subscription_api.dart' show vnd;
import '../../features/subscription/subscription_screens.dart' show paymentGateways, paymentRadio;
import '../../prototype/design.dart';

class S66Orders extends StatelessWidget {
  const S66Orders({super.key});
  @override
  Widget build(BuildContext context) {
    final arg = ModalRoute.of(context)?.settings.arguments;
    return arg is String ? S66OrderDetail(orderId: arg) : const S66OrderList();
  }
}

class S66OrderList extends StatefulWidget {
  final OrderApi? api;
  const S66OrderList({super.key, this.api});
  @override
  State<S66OrderList> createState() => _ListState();
}

class _ListState extends State<S66OrderList> {
  late final OrderApi _api = widget.api ?? orderApi;
  List<Order>? _items;
  bool _failed = false;
  String _filter = 'ALL';

  static const _filters = [
    ('ALL', 'Tất cả'),
    ('OPEN', 'Đang xử lý'),
    ('PAY', 'Chờ thanh toán'),
    ('SHIP', 'Đang giao'),
    ('DONE', 'Đã giao'),
    ('CANCELLED', 'Đã huỷ'),
  ];

  bool _match(Order o) => switch (_filter) {
    'OPEN' => o.status == OrderStatus.pending || o.status == OrderStatus.accepted || o.status == OrderStatus.cannotFulfil,
    'PAY' => o.status == OrderStatus.awaitingPayment,
    'SHIP' => o.status == OrderStatus.shipping,
    'DONE' => o.status == OrderStatus.delivered,
    'CANCELLED' => o.status == OrderStatus.cancelled,
    _ => true,
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final items = await _api.mine();
      if (mounted) {
        setState(() {
          _items = items;
          _failed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final shown = (_items ?? const <Order>[]).where(_match).toList();
    return Screen(
      onRefresh: _load,
      masthead: const Masthead(kicker: '', title: 'Đơn thuốc của tôi', back: true),
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        PrimaryButton('Mua thuốc', key: const ValueKey('s66-shop'), onTap: () => Navigator.of(context).pushNamed('s63')),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (f, label) in _filters)
            Chip2(label, selected: _filter == f, onTap: () => setState(() => _filter = f)),
        ]),
        const SizedBox(height: 12),
        if (_items == null && !_failed) const LinearProgressIndicator(),
        if (_failed)
          ConnectionRetry(
            key: const ValueKey('s66-error'),
            retryKey: const ValueKey('s66-retry'),
            message: 'Chưa tải được đơn thuốc. Hãy kiểm tra kết nối Internet và thử lại.',
            onRetry: _load,
          ),
        if (_items != null && shown.isEmpty)
          Panel(
            key: const ValueKey('s66-empty'),
            bg: T.shell,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_filter == 'ALL' ? 'Chưa có đơn thuốc nào.' : 'Không có đơn nào ở mục này.',
                  style: serif(15, weight: FontWeight.w600)),
              if (_filter == 'ALL') ...[
                const SizedBox(height: 4),
                Text('Chọn thuốc ở cửa hàng, nhà thuốc sẽ lên đơn cho bạn.', style: serif(14, color: T.n700)),
                const SizedBox(height: 8),
                GhostButton('Tới cửa hàng', onTap: () => Navigator.of(context).pushNamed('s63')),
              ],
            ]),
          ),
        for (final o in shown)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: ShellCard(
              padding: EdgeInsets.zero,
              child: InkWell(
                key: ValueKey('s66-order-${o.id}'),
                borderRadius: BorderRadius.circular(20), // = ShellCard radius; T.cardRadius after #217
                onTap: () async {
                  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => S66OrderDetail(orderId: o.id, api: _api)));
                  _load();
                },
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(o.code, style: serif(15, weight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text('${DateFormat('dd/MM/yyyy HH:mm').format(o.createdAt)} · ${o.items.length} thuốc'
                        '${o.forMemberName == null ? '' : ' · cho ${o.forMemberName}'}',
                        style: serif(12.5, color: T.n700)),
                    const SizedBox(height: 4),
                    Text(o.statusLabel, style: serif(13, color: T.green, weight: FontWeight.w600)),
                  ]),
                ),
                if (o.totalVnd != null) Text(vnd(o.totalVnd!), style: serif(15, weight: FontWeight.w600)),
                  ]),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

class S66OrderDetail extends StatefulWidget {
  final String orderId;
  final OrderApi? api;
  final Future<MedicationCheck> Function(List<String> names, String? patientId)? check;
  const S66OrderDetail({super.key, required this.orderId, this.api, this.check});
  @override
  State<S66OrderDetail> createState() => _DetailState();
}

class _DetailState extends State<S66OrderDetail> {
  late final OrderApi _api = widget.api ?? orderApi;
  Order? _order;
  final _live = ValueNotifier<Order?>(null);
  bool _busy = false, _failed = false;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _load();
    orderPushes.addListener(_onPush);
  }

  @override
  void dispose() {
    orderPushes.removeListener(_onPush);
    _poll?.cancel();
    _live.dispose();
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
          _live.value = o;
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
      _live.value = o;
      if (done != null) toast(done);
    } on OrderFailure catch (e) {
      toast(e.message, error: true);
      _load();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// A3a: chọn thuốc thay thế → kiểm tương tác lại cho đúng người dùng thuốc, rồi mới gửi.
  Future<void> _answer(OrderItem line, bool accept) async {
    final o = _order;
    final s = line.substitute;
    if (o == null || s == null || _busy) return;
    if (accept) {
      MedicationCheck? r;
      try {
        r = await (widget.check ?? (n, p) => MedicationCheckApi().checkAll(n, patientId: p))([s.name], o.forMemberId);
      } catch (_) {
        toast('Chưa kiểm tra được tương tác thuốc.', error: true);
      }
      if (r != null && r.conflicts.isNotEmpty && mounted) {
        final go = await showModalBottomSheet<bool>(
          context: context,
          builder: (c) => Padding(
            padding: const EdgeInsets.all(20),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('${s.name} có thể có tương tác', style: serif(18, weight: FontWeight.w600)),
              for (final x in r!.conflicts) Text('• ${x.message}', style: serif(14)),
              const SizedBox(height: 16),
              PrimaryButton('Vẫn chọn', key: const ValueKey('sub-accept-anyway'), onTap: () => Navigator.of(c).pop(true)),
              GhostButton('Quay lại', onTap: () => Navigator.of(c).pop(false)),
            ]),
          ),
        );
        if (go != true) return;
      }
    }
    await _run(() => _api.answerSubstitute(o.id, line.id, accept),
        done: accept ? 'Đã chọn ${s.name}. Nhà thuốc sẽ báo giá.' : 'Đã báo nhà thuốc.');
  }

  Future<void> _openChat(Order o) async {
    try {
      final d = await consultationRepository.detail(o.sessionId!);
      if (!mounted) return;
      final dest = ConsultationDestination(ConsultationRole.patient, ConsultationDestinationKind.chat, d);
      await Navigator.of(context).push(MaterialPageRoute(
        settings: RouteSettings(name: consultationChatRoute, arguments: dest),
        builder: (_) => PatientConsultationChatView(
          destination: dest,
          banner: ValueListenableBuilder<Order?>(
            valueListenable: _live,
            builder: (_, live, _) => live == null || !live.hasPendingSubstitute
                ? const SizedBox.shrink()
                : Padding(padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: OrderSubstituteCards(order: live, busy: _busy, onAnswer: _answer)),
          ),
        ),
      ));
      _load();
    } catch (_) {
      toast('Chưa mở được trò chuyện với nhà thuốc.', error: true);
    }
  }

  Future<void> _cancel() async {
    final ok = await showModalBottomSheet<bool>(
      context: context,
      builder: (c) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Huỷ đơn ${_order!.code}?', style: serif(18, weight: FontWeight.w600)),
          const SizedBox(height: 8),
          Text('Nhà thuốc sẽ được báo. Bạn có thể đặt lại sau.', style: serif(14, color: T.n700)),
          const SizedBox(height: 16),
          PrimaryButton('Huỷ đơn', key: const ValueKey('s66-cancel-confirm'), color: T.red,
              onTap: () => Navigator.of(c).pop(true)),
          const SizedBox(height: 8),
          GhostButton('Không', onTap: () => Navigator.of(c).pop(false)),
        ]),
      ),
    );
    if (ok == true) await _run(() => _api.cancel(widget.orderId), done: 'Đã huỷ đơn.');
  }

  Future<void> _pay() async {
    var gateway = paymentGateways.first.$1;
    final chosen = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => Padding(
          padding: const EdgeInsets.all(20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Thanh toán ${vnd(_order!.totalVnd ?? 0)}', style: serif(18, weight: FontWeight.w600)),
            const SizedBox(height: 12),
            for (final (code, name, sub) in paymentGateways)
              paymentRadio(name, sub, on: gateway == code, tap: () => set(() => gateway = code)),
            const SizedBox(height: 12),
            PrimaryButton('Tiếp tục', key: const ValueKey('s66-pay-go'), onTap: () => Navigator.of(c).pop(gateway)),
          ]),
        ),
      ),
    );
    if (chosen == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final c = await _api.checkout(widget.orderId, chosen);
      if (!mounted) return;
      await showPaymentPage(context, c.url);
      // Trang cổng quay về chưa phải là đã trả: chỉ GET /payments/{id} nói PAID (BE tự hỏi cổng sau 10 s).
      _poll?.cancel();
      var tries = 0;
      _poll = Timer.periodic(const Duration(seconds: 3), (t) async {
        tries++;
        final s = await _api.paymentStatus(c.paymentId).catchError((_) => 'PENDING');
        if (s != 'PENDING' || tries >= 40) {
          t.cancel();
          await _load();
          if (mounted && s == 'PAID') toast('Đã thanh toán. Nhà thuốc sẽ giao hàng cho bạn.');
          if (mounted && (s == 'FAILED' || s == 'CANCELLED')) toast('Thanh toán chưa thành công.', error: true);
        }
      });
    } on OrderFailure catch (e) {
      toast(e.message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _row(String label, String value, {bool strong = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(children: [
      Expanded(child: Text(label, style: serif(14, color: T.n700))),
      Text(value, style: serif(14, weight: strong ? FontWeight.w700 : FontWeight.w500)),
    ]),
  );

  @override
  Widget build(BuildContext context) {
    final o = _order;
    return Screen(
      onRefresh: _load,
      masthead: Masthead(kicker: '', title: o?.code ?? 'Chi tiết đơn', back: true),
      body: o == null
          ? (_failed
              ? ConnectionRetry(
                  key: const ValueKey('s66-detail-error'),
                  retryKey: const ValueKey('s66-detail-retry'),
                  message: 'Chưa tải được đơn. Hãy kiểm tra kết nối Internet và thử lại.',
                  onRetry: _load,
                )
              : const LinearProgressIndicator())
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(o.statusLabel, key: const ValueKey('s66-status'),
                  style: serif(20, weight: FontWeight.w600, color: T.green)),
              if (o.cancelReason != null && o.cancelReason != 'NO_PHARMACY' && o.status != OrderStatus.delivered)
                Padding(padding: const EdgeInsets.only(top: 4),
                    child: Text(o.cancelReason!, style: serif(13.5, color: T.n700))),
              const SizedBox(height: 12),
              _row('Nhà thuốc', o.pharmacyName ?? o.pharmacistName ?? '—'),
              if (o.forMemberName != null) _row('Mua cho', o.forMemberName!),
              _row('Nhận hàng', o.pickup ? 'Lấy tại nhà thuốc' : 'Giao tới ${o.deliveryAddress ?? ''}'),
              const Divider(height: 24),
              for (final i in o.items)
                _row('${i.name} × ${i.quantity}${i.available ? '' : ' (không bán)'}',
                    i.unitPriceVnd == null ? '—' : vnd(i.unitPriceVnd! * i.quantity)),
              if (o.hasPendingSubstitute) ...[
                const SizedBox(height: 12),
                OrderSubstituteCards(order: o, busy: _busy, onAnswer: _answer),
              ],
              if (o.totalVnd != null) ...[
                const Divider(height: 24),
                if (!o.pickup) _row('Phí giao hàng', vnd(o.deliveryFeeVnd)),
                _row('Tổng cộng', vnd(o.totalVnd!), strong: true),
              ],
              const SizedBox(height: 20),
              ..._actions(o),
            ]),
    );
  }

  List<Widget> _actions(Order o) {
    final a = orderActions(o);
    return [
      if (o.sessionId != null && o.status != OrderStatus.cancelled && o.status != OrderStatus.delivered)
        GhostButton('Nhắn nhà thuốc', key: const ValueKey('s66-chat'), onTap: () => _openChat(o)),
      if (a.contains(OrderAction.pay))
        PrimaryButton('Thanh toán ${vnd(o.totalVnd ?? 0)}', key: const ValueKey('s66-pay'), onTap: _busy ? null : _pay),
      if (a.contains(OrderAction.received))
        PrimaryButton('Đã nhận hàng', key: const ValueKey('s66-received'),
            onTap: _busy ? null : () => _run(() => _api.received(o.id),
                done: 'Đã thêm thuốc vào danh sách thuốc${o.forMemberName == null ? '' : ' của ${o.forMemberName}'}.')),
      if (a.contains(OrderAction.transfer))
        PrimaryButton('Chuyển nhà thuốc khác', key: const ValueKey('s66-transfer'),
            onTap: _busy ? null : () => _run(() => _api.transfer(o.id))),
      if (a.contains(OrderAction.complain))
        GhostButton('Khiếu nại', key: const ValueKey('s66-complain'),
            onTap: () => Navigator.of(context).pushNamed('s42', arguments: o.sessionId)),
      if (a.contains(OrderAction.cancel))
        GhostButton('Huỷ đơn', key: const ValueKey('s66-cancel'), onTap: _busy ? null : _cancel),
    ];
  }
}
