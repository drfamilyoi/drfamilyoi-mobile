// S66 · "Đơn thuốc của tôi" (danh sách) và chi tiết đơn (DFOI-459). Một route 's66': không có đối số = danh sách,
// có id đơn = chi tiết. Thanh toán (DFOI-458): chọn cổng → BE mở trang → hỏi GET /payments/{id} tới khi xong.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../core/network/page_connection.dart';
import '../../core/ui/paged_list.dart';
import '../../features/ai/medication_check.dart';
import '../consultation/consultation_views.dart' show openPatientConsultationChat;
import 'order_substitutes.dart';
import 'medicine_product_image.dart';
import '../../features/orders/order_api.dart';
import '../../features/orders/prescription_purchase.dart';
import '../../features/orders/prescription_rx.dart';
import '../../features/orders/product_images.dart';
import '../../features/rx/medication_tasks.dart' show MedicationTasks;
import '../../features/subscription/payment_webview.dart' show showPaymentPage;
import '../../features/subscription/subscription_api.dart' show vnd;
import '../../features/subscription/subscription_screens.dart' show paymentGateways, paymentRadio;
import '../../prototype/design.dart';
import 'prescription_purchase.dart';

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
  final PrescriptionPurchaseApi prescriptions;
  const S66OrderList({
    super.key,
    this.api,
    this.prescriptions = const PrescriptionPurchaseApi(),
  });
  @override
  State<S66OrderList> createState() => _ListState();
}

class _ListState extends State<S66OrderList> {
  late final OrderApi _api = widget.api ?? orderApi;
  List<Order>? _items;
  String? _next;
  bool _failed = false, _loadingMore = false, _failedMore = false;
  int _request = 0;
  int _section = 0;
  int _prescriptionVersion = 0;
  String _filter = 'ALL';
  final _filterScroll = ScrollController();

  static const _filters = [
    ('ALL', 'Tất cả'),
    ('OPEN', 'Đang xử lý'),
    ('PAY', 'Chờ thanh toán'),
    ('SHIP', 'Giao hoặc nhận'),
    ('DONE', 'Đã giao'),
    ('CANCELLED', 'Đã huỷ'),
  ];

  /// Chip → `status` của `GET /api/v1/orders` (DFOI-472: lọc ở máy chủ).
  static String? _statusOf(String filter) => switch (filter) {
    'OPEN' => 'PENDING,ACCEPTED,CANNOT_FULFIL',
    'PAY' => 'AWAITING_PAYMENT',
    'SHIP' => 'SHIPPING,DELIVERY_FAILED',
    'DONE' => 'DELIVERED',
    'CANCELLED' => 'CANCELLED',
    _ => null,
  };

  @override
  void initState() {
    super.initState();
    orderPushes.addListener(_refreshOnOrderUpdate);
    _load();
  }

  @override
  void dispose() {
    orderPushes.removeListener(_refreshOnOrderUpdate);
    _filterScroll.dispose();
    super.dispose();
  }

  void _refreshOnOrderUpdate() {
    if (orderPushes.value != null) unawaited(_load());
  }

  void _select(String filter) {
    if (filter == _filter) return;
    setState(() {
      _filter = filter;
      _items = null;
      _next = null;
      _failed = false;
    });
    _load();
  }

  void _resetFilter() {
    _select('ALL');
    if (_filterScroll.hasClients) _filterScroll.jumpTo(0);
  }

  /// Trang đầu của chip đang chọn; kéo làm mới cũng về trang đầu.
  Future<void> _load() async {
    final request = ++_request;
    try {
      final page = await _api.mine(status: _statusOf(_filter));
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
      final page = await _api.mine(status: _statusOf(_filter), before: before);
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

  Future<void> _openShop() async {
    await Navigator.of(context).pushNamed('s63');
    if (!mounted) return;
    setState(() => _prescriptionVersion++);
    await _load();
  }

  Future<void> _openOrder(Order order) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => S66OrderDetail(orderId: order.id, api: _api),
      ),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final shown = items ?? const <Order>[];
    final masthead = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Masthead(
          kicker: '',
          title: 'Đơn thuốc của tôi',
          back: true,
          actions: [
            RoundIconButton(
              PhosphorIconsRegular.shoppingCart,
              key: const ValueKey('s66-shop'),
              tooltip: 'Mua thuốc',
              onTap: _openShop,
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(T.pageH, 0, T.pageH, 8),
          child: Segmented(
            const ['Đơn mua', 'Toa đã gửi'],
            selected: _section,
            onTap: (section) => setState(() => _section = section),
          ),
        ),
        // Chip đang lọc mà rỗng vẫn phải hiện chip để đổi lại.
        if (_section == 0 && (_filter != 'ALL' || items?.isNotEmpty == true))
          _OrderFilters(
            controller: _filterScroll,
            filters: _filters,
            selected: _filter,
            onSelect: _select,
          ),
      ],
    );
    if (_section == 1) {
      return PrescriptionRequestsPage(
        key: ValueKey(_prescriptionVersion),
        api: widget.prescriptions,
        masthead: masthead,
        intro: const _PrescriptionOrdersIntro(),
      );
    }
    return Screen.slivers(
      onRefresh: _load,
      bottomSafeArea: true,
      masthead: masthead,
      slivers: [
        if (items == null && !_failed)
          const SliverToBoxAdapter(
            child: LinearProgressIndicator(
              semanticsLabel: 'Đang tải đơn thuốc',
            ),
          ),
        if (_failed)
          SliverToBoxAdapter(
            child: ConnectionRetry(
              key: const ValueKey('s66-error'),
              retryKey: const ValueKey('s66-retry'),
              message:
                  'Chưa tải được đơn thuốc. Hãy kiểm tra kết nối Internet và thử lại.',
              onRetry: _load,
            ),
          ),
        if (!_failed && items != null && shown.isEmpty)
          SliverToBoxAdapter(
            child: _OrdersEmpty(
              hasOrders: _filter != 'ALL',
              onShop: _openShop,
              onReset: _resetFilter,
            ),
          ),
        PagedSliverList(
          itemCount: shown.length,
          itemBuilder: (_, index) => Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _OrderListCard(
              order: shown[index],
              onTap: () => _openOrder(shown[index]),
            ),
          ),
          footer: shown.isEmpty
              ? null
              : PageContinuation(
                  hasMore: _next != null,
                  loading: _loadingMore,
                  onLoad: _more,
                  endLabel: null,
                  error: _failedMore ? 'Chưa tải được trang tiếp theo.' : null,
                ),
        ),
      ],
    );
  }
}

class _PrescriptionOrdersIntro extends StatelessWidget {
  const _PrescriptionOrdersIntro();

  @override
  Widget build(BuildContext context) => ClinicalSpotlight(
    child: Row(
      children: [
        const ClinicalIllustration(ClinicalArt.receipt, size: 68),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            'Xem phản hồi và báo giá của dược sĩ cho từng toa.',
            style: serif(15, color: T.n800, height: 1.4),
          ),
        ),
      ],
    ),
  );
}

class _OrderFilters extends StatelessWidget {
  const _OrderFilters({
    required this.controller,
    required this.filters,
    required this.selected,
    required this.onSelect,
  });

  final ScrollController controller;
  final List<(String, String)> filters;
  final String selected;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    key: const ValueKey('s66-filters'),
    controller: controller,
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.fromLTRB(T.pageH, 4, T.pageH, 8),
    child: Row(
      children: [
        for (final (index, (id, label)) in filters.indexed) ...[
          if (index > 0) const SizedBox(width: 8),
          FilterChip(
            label: Text(label),
            labelStyle: serif(13, weight: FontWeight.w600, color: selected == id ? T.shell : T.n800),
            showCheckmark: false,
            backgroundColor: T.shell,
            selectedColor: T.green,
            side: BorderSide(color: selected == id ? T.green : T.n300),
            shape: const StadiumBorder(),
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
            selected: selected == id,
            onSelected: (_) => onSelect(id),
          ),
        ],
      ],
    ),
  );
}

class _OrdersEmpty extends StatelessWidget {
  const _OrdersEmpty({
    required this.hasOrders,
    required this.onShop,
    required this.onReset,
  });

  final bool hasOrders;
  final VoidCallback onShop;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) => ShellCard(
    key: const ValueKey('s66-empty'),
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
    child: Column(
      children: [
        if (!hasOrders) ...[
          const ExcludeSemantics(child: ClinicalIllustration(ClinicalArt.receipt, size: 96)),
          const SizedBox(height: 12),
        ],
        Text(
          hasOrders ? 'Không có đơn ở trạng thái này' : 'Bạn chưa có đơn thuốc',
          textAlign: TextAlign.center,
          style: serif(18, weight: FontWeight.w700),
        ),
        if (hasOrders)
          TextButton(onPressed: onReset, child: const Text('Xem tất cả đơn'))
        else ...[
          const SizedBox(height: 8),
          Text(
            'Chọn thuốc và gửi yêu cầu để nhà thuốc báo giá.',
            textAlign: TextAlign.center,
            style: serif(14, color: T.n700, height: 1.45),
          ),
          const SizedBox(height: 14),
          PrimaryButton('Mua thuốc', onTap: onShop),
        ],
      ],
    ),
  );
}

class _OrderListCard extends StatelessWidget {
  const _OrderListCard({required this.order, required this.onTap});

  final Order order;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (background, ink) = switch (order.status) {
      OrderStatus.awaitingPayment => (T.amberTint, T.amber),
      OrderStatus.shipping => (T.infoTint, T.infoInk),
      OrderStatus.delivered => (T.greenTint, T.greenHover),
      OrderStatus.deliveryFailed || OrderStatus.cannotFulfil => (T.redTint, T.redDeep),
      _ => (T.surface, T.n800),
    };
    final names = order.items
        .map((item) => item.name.trim())
        .where((name) => name.isNotEmpty);
    final firstName = names.firstOrNull;
    final remaining = order.items.length - 1;
    final member = order.forMemberName?.trim();
    final total = order.totalVnd;
    return ShellCard(
      padding: EdgeInsets.zero,
      child: InkWell(
        key: ValueKey('s66-order-${order.id}'),
        borderRadius: BorderRadius.circular(T.cardRadius),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 10,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(order.code, style: serif(16, weight: FontWeight.w700)),
                        Tag(order.statusLabel, bg: background, fg: ink),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  const ExcludeSemantics(
                    child: Icon(PhosphorIconsRegular.caretRight, size: 18, color: T.n600),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                DateFormat('dd/MM/yyyy  HH:mm').format(order.createdAt),
                style: serif(13, color: T.n700),
              ),
              if (order.prescriptionId != null) ...[
                const SizedBox(height: 4),
                Text(
                  'Mua theo toa',
                  style: serif(13, color: T.greenHover, weight: FontWeight.w600),
                ),
              ],
              if (firstName != null) ...[
                const SizedBox(height: 10),
                Text(firstName, style: serif(15, weight: FontWeight.w600, height: 1.4)),
                if (remaining > 0)
                  Text('Thêm $remaining loại thuốc', style: serif(13, color: T.n700)),
              ],
              if (member != null && member.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text('Mua cho $member', style: serif(13, color: T.n700)),
              ],
              if (total != null) ...[
                const SizedBox(height: 10),
                const Divider(height: 1, color: T.n200),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: Text('Tổng đơn', style: serif(13, color: T.n700))),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        vnd(total),
                        textAlign: TextAlign.end,
                        style: serif(16, weight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Toast sau "Đã nhận hàng" (183: thuốc có liều + số lần/ngày vào lịch uống ngay).
String receivedToast(Order o) {
  if (o.skippedMember) {
    return 'Đã nhận hàng. Bạn không còn quyền quản lý thuốc của ${o.forMemberName ?? 'người này'} '
        'nên thuốc chưa được thêm vào lịch của họ.';
  }
  final who = o.forMemberName == null ? '' : ' của ${o.forMemberName}';
  final added = o.addedPlans, scheduled = o.scheduledPlans;
  if (added == null || scheduled == null) return 'Đã thêm thuốc vào danh sách thuốc$who.';
  final missing = added - scheduled;
  return missing <= 0
      ? 'Đã thêm thuốc vào lịch uống$who.'
      : 'Đã thêm thuốc vào lịch uống$who. $missing thuốc chưa có giờ uống: mở thuốc để đặt giờ.';
}

class S66OrderDetail extends StatefulWidget {
  final String orderId;
  final OrderApi? api;
  final Future<MedicationCheck> Function(List<String> names, String? patientId)? check;
  final LoadProductImages? productImages;

  /// Hẹn chuông cho thuốc vừa vào lịch. Chuông chỉ hẹn trên máy người uống (165): thuốc mua hộ
  /// thành viên được máy họ hẹn lúc mở app.
  final Future<void> Function() resyncAlarms;

  const S66OrderDetail({super.key, required this.orderId, this.api, this.check, this.productImages,
      this.resyncAlarms = MedicationTasks.resyncAlarms});
  @override
  State<S66OrderDetail> createState() => _DetailState();
}

class _DetailState extends State<S66OrderDetail> with WidgetsBindingObserver {
  static const _itemInset = 12.0;
  static final _timestamp = DateFormat('HH:mm dd/MM/yyyy');

  late final OrderApi _api = widget.api ?? orderApi;
  Order? _order;
  final _live = ValueNotifier<Order?>(null);
  Map<String, String> _images = const {};
  bool _busy = false, _failed = false, _checkingPayment = false;
  String? _pendingPaymentId;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    orderPushes.addListener(_onPush);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    orderPushes.removeListener(_onPush);
    _poll?.cancel();
    _live.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _pendingPaymentId != null) {
      _checkPendingPayment();
    }
  }

  void _onPush() {
    if (orderPushes.value == widget.orderId) _load();
  }


  Future<void> _load() async {
    try {
      final o = await _api.detail(widget.orderId);
      if (mounted) _showOrder(o);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _showOrder(Order order) {
    setState(() {
      _order = order;
      _failed = false;
    });
    _live.value = order;
    unawaited(_readImages(order));
  }

  Future<void> _readImages(Order order) async {
    final ids = <String>{
      for (final item in order.items) ...[
        ?item.drugId,
        ?item.substitute?.drugId,
      ],
    };
    if (ids.isEmpty) return;
    try {
      final result = await (widget.productImages ?? loadProductImages)(ids);
      if (mounted && identical(_order, order)) {
        setState(() => _images = {..._images, ...result});
      }
    } catch (_) {
      // Order details and actions remain usable without the optional images.
    }
  }

  Future<void> _run(Future<Order> Function() action, {String Function(Order)? done}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final o = await action();
      if (!mounted) return;
      _showOrder(o);
      if (done != null) toast(done(o));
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
        done: (_) => accept ? 'Đã chọn ${s.name}. Nhà thuốc sẽ báo giá.' : 'Đã báo nhà thuốc.');
  }

  Future<void> _openChat(Order o) async {
    try {
      await openPatientConsultationChat(
        context,
        o.sessionId!,
        banner: ValueListenableBuilder<Order?>(
          valueListenable: _live,
          builder: (_, live, _) => live == null || !live.hasPendingSubstitute
              ? const SizedBox.shrink()
              : Padding(padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: OrderSubstituteCards(order: live, busy: _busy, onAnswer: _answer, images: _images)),
        ),
      );
      if (mounted) _load();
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
    if (ok == true) await _run(() => _api.cancel(widget.orderId), done: (_) => 'Đã huỷ đơn.');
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
    if (_busy || _pendingPaymentId != null) return;
    setState(() => _busy = true);
    var pollingStarted = false;
    try {
      final c = await _api.checkout(widget.orderId, chosen);
      if (!mounted) return;
      _pendingPaymentId = c.paymentId;
      await showPaymentPage(context, c.url);
      if (!mounted) return;
      // Keep payment button locked while polling GET /payments/{id} so user cannot double-pay
      // if they close the WebView before the gateway webhook settles.
      pollingStarted = true;
      _poll?.cancel();
      var tries = 0;
      _poll = Timer.periodic(const Duration(seconds: 3), (_) async {
        tries++;
        await _checkPendingPayment(maxReached: tries >= 40);
      });
      await _checkPendingPayment();
    } on OrderFailure catch (e) {
      _pendingPaymentId = null;
      toast(e.message, error: true);
    } finally {
      if (mounted && !pollingStarted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _checkPendingPayment({bool maxReached = false}) async {
    final paymentId = _pendingPaymentId;
    if (paymentId == null || _checkingPayment) return;
    _checkingPayment = true;
    try {
      final s = await _api.paymentStatus(paymentId).catchError((_) => 'PENDING');
      if (s != 'PENDING' || maxReached) {
        _poll?.cancel();
        _pendingPaymentId = null;
        await _load();
        if (mounted) {
          setState(() => _busy = false);
          if (s == 'PAID') {
            toast('Đã thanh toán. Nhà thuốc sẽ giao hàng cho bạn.');
          } else if (s == 'FAILED' || s == 'CANCELLED') {
            toast('Thanh toán chưa thành công.', error: true);
          } else if (maxReached) {
            toast('Đang chờ xác nhận từ cổng thanh toán. Kéo để làm mới sau ít phút.');
          }
        }
      }
    } finally {
      _checkingPayment = false;
    }
  }

  Widget _row(String label, String value, {bool strong = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(children: [
      Expanded(
        flex: 2,
        child: Text(
          label,
          style: serif(14, color: T.n700, weight: strong ? FontWeight.w600 : FontWeight.w400),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        flex: 3,
        child: Text(
          value,
          textAlign: TextAlign.end,
          style: serif(strong ? 16 : 14, weight: strong ? FontWeight.w700 : FontWeight.w500),
        ),
      ),
    ]),
  );

  Widget _orderItem(OrderItem item) {
    final unitPrice = item.unitPriceVnd;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          MedicineProductImage(url: _images[item.drugId], size: 64),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.name, style: serif(15, weight: FontWeight.w600, height: 1.35)),
                const SizedBox(height: 5),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Expanded(
                      flex: 2,
                      child: Text('Số lượng ${item.quantity}', style: serif(13, color: T.n700)),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 3,
                      child: Text(
                        unitPrice == null ? 'Chưa báo giá' : vnd(unitPrice * item.quantity),
                        textAlign: TextAlign.end,
                        style: serif(
                          14,
                          weight: FontWeight.w600,
                          color: unitPrice == null ? T.n700 : T.ink,
                        ),
                      ),
                    ),
                  ],
                ),
                if (item.packaging case final packaging? when packaging.trim().isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(packaging, style: serif(13, color: T.n700)),
                ],
                // DFOI-497 AC5: khách thấy liều và phần dược sĩ chỉnh trước khi thanh toán.
                if (item.rx case final rx? when !rx.isEmpty) ...[
                  const SizedBox(height: 6),
                  RxFacts(rx, original: item.rxOriginal, reason: item.rxReason, flagUncertain: false),
                ],
                if (!item.available) ...[
                  const SizedBox(height: 4),
                  Text('Không bán', style: serif(13, color: T.red)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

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
              if (o.deliveryIssueReason case final reason?) _row('Sự cố giao nhận', reason),
              if (o.deliveryResolutionNote case final note?) _row('Cập nhật từ hỗ trợ', note),
              if (o.deliveryRefundStatus case final status?)
                _row('Hoàn tiền', switch (status) {
                  'REFUNDED' => o.deliveryRefundSimulated ? 'Đã ghi nhận hoàn tiền mô phỏng' : 'Đã hoàn tiền',
                  _ => 'Đang xử lý',
                }),
              _row('Thời gian đặt', _timestamp.format(o.createdAt)),
              if (o.paidAt case final paid?)
                _row('Thanh toán lúc', _timestamp.format(paid))
              else if (o.status == OrderStatus.awaitingPayment && o.pricedAt != null)
                _row('Báo giá lúc', _timestamp.format(o.pricedAt!)),
              if (o.deliveredAt case final delivered?)
                _row('Nhận hàng lúc', _timestamp.format(delivered)),
              if ((o.pharmacyName ?? o.pharmacistName) case final String pharmacy
                  when pharmacy.trim().isNotEmpty)
                _row('Nhà thuốc', pharmacy.trim()),
              if (o.forMemberName case final String member when member.trim().isNotEmpty)
                _row('Mua cho', member.trim()),
              _row(
                'Hình thức nhận',
                switch ((o.pickup, o.deliveryAddress?.trim())) {
                  (true, _) => 'Lấy tại nhà thuốc',
                  (false, final String address) when address.isNotEmpty => 'Giao tới $address',
                  _ => 'Giao tận nơi',
                },
              ),
              if (o.note case final String note when note.trim().isNotEmpty)
                _row('Ghi chú đơn', note.trim()),
              const Divider(height: 24),
              if (o.items.isNotEmpty)
                ShellCard(
                  padding: const EdgeInsets.symmetric(horizontal: _itemInset, vertical: 2),
                  child: Column(
                    children: [
                      for (final (index, item) in o.items.indexed) ...[
                        if (index > 0) const Divider(height: 1),
                        _orderItem(item),
                      ],
                    ],
                  ),
                ),
              if (o.hasPendingSubstitute) ...[
                const SizedBox(height: 12),
                OrderSubstituteCards(order: o, busy: _busy, onAnswer: _answer, images: _images),
              ],
              if (o.totalVnd != null) ...[
                const Divider(height: 24),
                Padding(
                  // Match the item card's padding and its one-pixel border.
                  padding: const EdgeInsets.symmetric(horizontal: _itemInset + 1),
                  child: Column(
                    children: [
                      if (!o.pickup) _row('Phí giao hàng', vnd(o.deliveryFeeVnd)),
                      _row('Tổng cộng', vnd(o.totalVnd!), strong: true),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 20),
              ..._actions(o),
            ]),
    );
  }

  Future<void> _reportDelivery(Order order, OrderDeliveryReporting api) async {
    var reason = '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Báo sự cố giao nhận'),
        content: TextField(
          maxLength: 500,
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'Mô tả sự cố'),
          onChanged: (text) => reason = text.trim(),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Đóng')),
          TextButton(onPressed: () { if (reason.isNotEmpty) Navigator.pop(context, true); }, child: const Text('Gửi báo cáo')),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await _run(() => api.reportDeliveryIssue(order.id, reason), done: (_) => 'Đã gửi sự cố cho bộ phận hỗ trợ.');
    }
  }

  List<Widget> _actions(Order o) {
    final a = orderActions(o);
    final api = _api;
    return [
      if (o.sessionId != null && o.status != OrderStatus.cancelled && o.status != OrderStatus.delivered)
        GhostButton('Nhắn nhà thuốc', key: const ValueKey('s66-chat'), onTap: () => _openChat(o)),
      if (a.contains(OrderAction.pay))
        PrimaryButton(
          _pendingPaymentId != null
              ? 'Đang xác nhận thanh toán…'
              : 'Thanh toán ${vnd(o.totalVnd ?? 0)}',
          key: const ValueKey('s66-pay'),
          onTap: (_busy || _pendingPaymentId != null) ? null : _pay,
        ),
      if (a.contains(OrderAction.received))
        PrimaryButton('Đã nhận hàng', key: const ValueKey('s66-received'),
            onTap: _busy ? null : () => _run(() async {
                  final done = await _api.received(o.id);
                  if (done.forMemberId == null) unawaited(widget.resyncAlarms());
                  return done;
                }, done: receivedToast)),
      if (o.status == OrderStatus.shipping && api is OrderDeliveryReporting)
        GhostButton('Báo sự cố giao nhận',
            onTap: _busy ? null : () => _reportDelivery(o, api as OrderDeliveryReporting)),
      if (a.contains(OrderAction.transfer))
        PrimaryButton('Chuyển nhà thuốc khác', key: const ValueKey('s66-transfer'),
            onTap: _busy ? null : () => _run(() => _api.transfer(o.id))),
      if (a.contains(OrderAction.complain)) ...[
        if (a.contains(OrderAction.received)) const SizedBox(height: 8),
        _OrderComplaintButton(
          key: const ValueKey('s66-complain'),
          onTap: () => Navigator.of(context).pushNamed('s42', arguments: o.sessionId),
        ),
      ],
      if (a.contains(OrderAction.cancel))
        GhostButton('Huỷ đơn', key: const ValueKey('s66-cancel'), onTap: _busy ? null : _cancel),
    ];
  }
}


class _OrderComplaintButton extends StatelessWidget {
  const _OrderComplaintButton({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.transparent,
    borderRadius: BorderRadius.circular(T.smallRadius),
    clipBehavior: Clip.antiAlias,
    child: Ink(
      decoration: const BoxDecoration(
        gradient: LinearGradient(colors: [T.ink, T.tealInk]),
      ),
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const ExcludeSemantics(child: Icon(PhosphorIconsRegular.flag, color: T.shell, size: 19)),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'Gửi khiếu nại',
                      textAlign: TextAlign.center,
                      style: serif(15, weight: FontWeight.w700, color: T.shell),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
