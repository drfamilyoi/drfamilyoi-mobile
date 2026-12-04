// DFOI-457 · p59 hộp đơn thuốc (tab theo trạng thái như p46), chi tiết đơn, p60 lên đơn.
// DFOI-464: "Thay thuốc" trên từng dòng khi đơn đang soạn. Mọi luật ở máy chủ (136/138).
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../../features/consultation/consultation_workspace_navigation.dart'
    show openPharmacistWorkspace, pharmacistWorkspaceRoutes;
import '../../core/ui/paged_list.dart';
import '../../features/orders/order_api.dart';
import '../../features/orders/prescription_purchase.dart';
import '../../features/orders/prescription_rx.dart';
import '../../screens/drug_dictionary/drug_dictionary_repository.dart'
    show DrugEntry;
import '../../features/profile/profile_service.dart' show initials;
import '../../screens/drug_dictionary/drug_dictionary_view.dart'
    show DrugDictionaryView;
import '../data/backend.dart';
import '../design.dart';
import 'prescription_purchase.dart';

typedef OpenOrderChat =
    Future<void> Function(BuildContext context, String sessionId);

Future<void> _openChat(BuildContext context, String sessionId) =>
    openPharmacistWorkspace(
      Navigator.of(context),
      sessionId,
      routes: pharmacistWorkspaceRoutes,
    );

/// Route 'p59': không đối số = danh sách, id đơn = chi tiết (bấm push mở thẳng chi tiết).
class P59OrdersRoute extends StatelessWidget {
  const P59OrdersRoute({super.key, this.prescriptions = false});
  final bool prescriptions;
  @override
  Widget build(BuildContext context) {
    final arg = ModalRoute.of(context)?.settings.arguments;
    if (prescriptions) {
      return P59Orders(
        prescriptions: true,
        highlightedPrescription: arg is String ? arg : null,
      );
    }
    return arg is String ? P59OrderDetail(orderId: arg) : const P59Orders();
  }
}

class P59Orders extends StatefulWidget {
  final PharmacistOrderApi? api;
  final String? me;
  final PrescriptionPurchaseApi prescriptionApi;
  final bool prescriptions;
  final String? highlightedPrescription;
  final Future<void> Function(BuildContext, String?, Widget)?
  openPrescriptionChat;
  const P59Orders({
    super.key,
    this.api,
    this.me,
    this.prescriptionApi = const PrescriptionPurchaseApi(),
    this.prescriptions = false,
    this.highlightedPrescription,
    this.openPrescriptionChat,
  });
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
  late bool _showPrescriptions = widget.prescriptions;
  Future<List<PrescriptionRequest>>? _prescriptions;
  int? _prescriptionPendingCount;
  String? _claiming;

  static const _tabs = [
    'Chờ xác nhận',
    'Đang soạn',
    'Chờ thanh toán',
    'Đang giao',
    'Đã giao',
    'Đã huỷ',
  ];

  /// Tab → `status` của `GET /api/v1/orders` (DFOI-472, lọc ở máy chủ). "Đã huỷ" gồm cả đơn
  /// đã rời mình (bị chuyển, hết giờ, mình từ chối) = `GONE`.
  static const _statuses = [
    'PENDING',
    'ACCEPTED',
    'AWAITING_PAYMENT',
    'SHIPPING',
    'DELIVERED',
    'CANCELLED,CANNOT_FULFIL,GONE',
  ];

  // DFOI-488: a push that lands while the app is in the background never reaches onMessage; reload
  // the inbox when the pharmacist comes back.
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    orderPushes.addListener(_onPush);
    prescriptionPurchasePushes.addListener(_onPrescriptionPush);
    _life = AppLifecycleListener(onResume: _loadPrescriptions);
    _loadPrescriptions();
    _load();
  }

  @override
  void dispose() {
    orderPushes.removeListener(_onPush);
    prescriptionPurchasePushes.removeListener(_onPrescriptionPush);
    _life.dispose();
    super.dispose();
  }

  void _onPush() {
    if (orderPushes.value != null) _load();
  }

  void _onPrescriptionPush() {
    if (prescriptionPurchasePushes.value != null) {
      _loadPrescriptions();
    }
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

  Future<void> _loadPrescriptions() async {
    final inbox = widget.prescriptionApi.inbox();
    late final Future<List<PrescriptionRequest>> request;
    request = inbox.then((inbox) {
      if (mounted && identical(_prescriptions, request)) {
        setState(() => _prescriptionPendingCount = inbox.pendingCount);
      }
      return inbox.items;
    });
    setState(() {
      _prescriptions = request;
    });
    try {
      await request;
    } catch (error) {
      if (mounted && identical(_prescriptions, request)) {
        setState(() => _prescriptionPendingCount = null);
      }
      assert(() {
        debugPrint(
          '[prescription inbox] ${error is PostgrestException ? error.code : error.runtimeType}',
        );
        return true;
      }());
    }
  }

  Future<void> _refresh() async {
    await Future.wait([_loadPrescriptions(), if (!_showPrescriptions) _load()]);
  }

  Widget _inboxTab(String label, bool prescriptions) {
    final selected = _showPrescriptions == prescriptions;
    final count = prescriptions ? _prescriptionPendingCount ?? 0 : 0;
    return Semantics(
      selected: selected,
      child: TextButton(
        style: TextButton.styleFrom(
          backgroundColor: selected ? T.shell : Colors.transparent,
          foregroundColor: selected ? T.primary : T.n700,
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.all(8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
        onPressed: () => _selectInbox(prescriptions),
        child: Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 6,
          runSpacing: 4,
          children: [
            Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            if (count > 0)
              Semantics(
                label: '$count toa chờ tiếp nhận',
                excludeSemantics: true,
                child: Badge(
                  backgroundColor: T.redDeep,
                  label: Text(count > 99 ? '99+' : '$count'),
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _selectInbox(bool showPrescriptions) {
    if (_showPrescriptions == showPrescriptions) return;
    setState(() => _showPrescriptions = showPrescriptions);
    if (showPrescriptions) _loadPrescriptions();
  }

  Future<void> _previewPrescription(PrescriptionRequest request) async {
    final name = request.patientName ?? 'Người gửi toa';
    final count = request.drugCount ?? request.lines.length;
    final open = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: T.shell,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(T.pageH, 0, T.pageH, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Chi tiết toa thuốc',
                style: serif(22, weight: FontWeight.w700),
              ),
              const SizedBox(height: 16),
              Text(name, style: serif(17, weight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(
                'Gửi lúc ${DateFormat('HH:mm · dd/MM/yyyy').format(request.createdAt)}',
                style: serif(14, color: T.n700),
              ),
              const SizedBox(height: 14),
              ShellCard(
                color: T.ground,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      count > 0
                          ? '$count dòng thuốc trong toa'
                          : 'Ảnh toa thuốc',
                      style: serif(14, weight: FontWeight.w600),
                    ),
                    if (request.needsClaim) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Ảnh toa gốc và danh sách thuốc sẽ mở sau khi bạn nhận tư vấn.',
                        style: serif(14, color: T.n700, height: 1.4),
                      ),
                    ] else
                      for (final line in request.lines)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            line.productName ?? line.name,
                            style: serif(14),
                          ),
                        ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Btn(
                request.needsClaim ? 'Nhận tư vấn' : 'Mở phiên tư vấn',
                onTap: () => Navigator.pop(sheetContext, true),
              ),
            ],
          ),
        ),
      ),
    );
    if (open == true && mounted) await _openPrescription(request);
  }

  Future<void> _openPrescription(PrescriptionRequest request) async {
    if (_claiming != null) return;
    if (request.needsClaim) {
      setState(() => _claiming = request.id);
      try {
        request = await widget.prescriptionApi.claimAndOpen(request.id);
      } on PrescriptionClaimed {
        if (mounted) {
          notify(context, 'Đã nhận toa. Mở mục Đang xử lý để tiếp tục.');
          await _loadPrescriptions();
        }
        return;
      } catch (_) {
        if (mounted) {
          notify(
            context,
            'Chưa xác nhận được trạng thái toa. Vui lòng kiểm tra lại hàng đợi.',
            bad: true,
          );
          await _loadPrescriptions();
        }
        return;
      } finally {
        if (mounted) setState(() => _claiming = null);
      }
    }
    if (!mounted || !_showPrescriptions) return;
    final prescription = PrescriptionReviewDetail(
      request: request,
      api: widget.prescriptionApi,
    );
    final open = widget.openPrescriptionChat;
    if (open == null) {
      await openPharmacistWorkspace(
        Navigator.of(context),
        request.sessionId,
        routes: pharmacistWorkspaceRoutes,
        prescription: prescription,
      );
    } else {
      await open(context, request.sessionId, prescription);
    }
    if (mounted) await _loadPrescriptions();
  }

  String _missingColumn(String message) {
    final column = RegExp(
      r'column ([a-z_][a-z0-9_.]*) does not exist',
    ).firstMatch(message)?.group(1);
    return column == null ? '' : ' · $column';
  }

  Widget _prescriptionInbox() => FutureBuilder(
    future: _prescriptions,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) {
        return const SliverToBoxAdapter(child: LinearProgressIndicator());
      }
      if (snapshot.hasError) {
        return SliverToBoxAdapter(
          child: Column(
            children: [
              ErrorNote(prescriptionInboxError(snapshot.error)),
              if (kDebugMode)
                if (snapshot.error case PostgrestException(
                  :final code?,
                  :final message,
                ))
                  Text(
                    'Mã lỗi: $code${_missingColumn(message)}',
                    style: serif(12, color: T.n700),
                  ),
              LinkBtn('Thử lại', onTap: _loadPrescriptions),
            ],
          ),
        );
      }
      final requests = snapshot.data ?? const [];
      if (requests.isEmpty) {
        return SliverToBoxAdapter(
          child: ShellCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.highlightedPrescription == null
                      ? 'Chưa có toa cần tư vấn.'
                      : 'Toa trong thông báo không còn chờ bạn tiếp nhận.',
                  style: serif(16, weight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                Text(
                  'Toa mới chỉ hiện khi bạn ở trạng thái Trong ca. Toa do chính bạn gửi hoặc đã được dược sĩ khác nhận sẽ không hiện ở đây.',
                  style: serif(14, color: T.n700),
                ),
                const SizedBox(height: 8),
                LinkBtn('Làm mới', onTap: _loadPrescriptions),
              ],
            ),
          ),
        );
      }
      final highlightedId = widget.highlightedPrescription;
      final grouped = <String, List<PrescriptionRequest>>{
        'WAITING': [],
        'REVIEWING': [],
        'REVIEWED': [],
      };
      for (final request in requests) {
        final status = request.needsClaim ? 'WAITING' : request.status;
        final group = grouped[status];
        if (group == null) continue;
        if (request.id == highlightedId) {
          group.insert(0, request);
        } else {
          group.add(request);
        }
      }
      final targetVisible = requests.any(
        (request) => request.id == highlightedId,
      );
      final groups = grouped.entries
          .where((entry) => entry.value.isNotEmpty)
          .toList();
      if (targetVisible) {
        final groupIndex = groups.indexWhere(
          (entry) => entry.value.first.id == highlightedId,
        );
        if (groupIndex > 0) groups.insert(0, groups.removeAt(groupIndex));
      }
      return SliverMainAxisGroup(
        slivers: [
          if (highlightedId != null && !targetVisible)
            const SliverToBoxAdapter(
              child: Panel.neutral(
                'Toa trong thông báo không còn chờ bạn tiếp nhận.',
              ),
            ),
          for (final group in groups) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 10),
                child: Text(switch (group.key) {
                  'REVIEWED' => 'Đã phản hồi',
                  'REVIEWING' => 'Đang xử lý',
                  _ => 'Chờ tiếp nhận',
                }, style: serif(15, weight: FontWeight.w700)),
              ),
            ),
            SliverList.builder(
              itemCount: group.value.length,
              itemBuilder: (context, index) {
                final request = group.value[index];
                final name = request.patientName ?? 'Người gửi toa';
                final count = request.drugCount ?? request.lines.length;
                return _OrderInboxCard(
                  key: ValueKey('p59-prescription-${request.id}'),
                  title: name,
                  subtitle: DateFormat(
                    'dd/MM/yyyy HH:mm',
                  ).format(request.createdAt),
                  detail: count == 0
                      ? 'Ảnh toa thuốc'
                      : '$count dòng thuốc trong toa',
                  status: null,
                  avatar: initials(name),
                  action: 'Xem chi tiết',
                  highlighted: request.id == highlightedId,
                  loading: _claiming == request.id,
                  onTap: _claiming != null
                      ? null
                      : () => _previewPrescription(request),
                );
              },
            ),
          ],
        ],
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final shown = _items ?? const <Order>[];
    return PScreen(
      onRefresh: _refresh,
      top: const PharmTopBar(
        kicker: 'Đơn thuốc',
        title: 'Đơn thuốc',
        back: true,
      ),
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: T.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: T.n200),
              ),
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Row(
                  children: [
                    for (final (label, prescriptions) in const [
                      ('Đơn mua thuốc', false),
                      ('Toa cần tư vấn', true),
                    ])
                      Expanded(child: _inboxTab(label, prescriptions)),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (_showPrescriptions)
          _prescriptionInbox()
        else ...[
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: PopupMenuButton<int>(
                    tooltip: 'Lọc theo trạng thái',
                    initialValue: _tab,
                    onSelected: _select,
                    itemBuilder: (_) => [
                      for (final (i, label) in _tabs.indexed)
                        CheckedPopupMenuItem(
                          value: i,
                          checked: i == _tab,
                          child: Text(label),
                        ),
                    ],
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: T.shell,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: T.n200),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 15,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.filter_list,
                              size: 18,
                              color: T.n700,
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                _tabs[_tab],
                                style: serif(14, weight: FontWeight.w600),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.expand_more,
                              size: 18,
                              color: T.n700,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                if (_items == null && !_failed) const LinearProgressIndicator(),
                if (_failed) ...[
                  const ErrorNote('Chưa tải được đơn thuốc.'),
                  LinkBtn('Thử lại', onTap: _load),
                ],
                if (_items != null && shown.isEmpty)
                  const Panel.neutral(
                    'Không có đơn nào ở trạng thái này.',
                    icon: Icons.inventory_2_outlined,
                  ),
              ],
            ),
          ),
          SliverList.builder(
            itemCount: shown.length,
            itemBuilder: (context, index) {
              final order = shown[index];
              return _OrderInboxCard(
                key: ValueKey('p59-order-${order.id}'),
                title: order.code,
                subtitle:
                    '${DateFormat('dd/MM HH:mm').format(order.createdAt)} · ${order.userName ?? 'Khách'} · ${order.items.length} thuốc'
                    ' · ${order.pickup ? 'Lấy tại nhà thuốc' : 'Giao tận nơi'}',
                status: order.pharmacistId == _me
                    ? order.statusLabel
                    : 'Đã chuyển đi',
                onTap: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) =>
                          P59OrderDetail(orderId: order.id, api: _api, me: _me),
                    ),
                  );
                  if (mounted) await _load();
                },
              );
            },
          ),
          if (shown.isNotEmpty)
            SliverToBoxAdapter(
              child: PageContinuation(
                hasMore: _next != null,
                loading: _loadingMore,
                onLoad: _more,
                endLabel: null,
                error: _failedMore ? 'Chưa tải được trang tiếp theo.' : null,
              ),
            ),
        ],
      ],
    );
  }
}

class _OrderInboxCard extends StatelessWidget {
  const _OrderInboxCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.status,
    required this.onTap,
    this.detail,
    this.avatar,
    this.action,
    this.highlighted = false,
    this.loading = false,
  });

  final String title, subtitle;
  final String? status, detail, avatar, action;
  final bool highlighted, loading;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Material(
      color: highlighted ? T.tint : T.shell,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: highlighted ? T.primary : T.n200),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (avatar case final value?) ...[
                ExcludeSemantics(child: Avatar(value, size: 38)),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: serif(16, weight: FontWeight.w700, height: 1.35),
                    ),
                    const SizedBox(height: 4),
                    Text(subtitle, style: serif(13, color: T.n700)),
                    if (detail case final value?) ...[
                      const SizedBox(height: 4),
                      Text(value, style: serif(13, color: T.n700)),
                    ],
                    if (status case final value?) ...[
                      const SizedBox(height: 4),
                      Text(value, style: serif(13, color: T.green)),
                    ],
                    if (action case final label?) ...[
                      const SizedBox(height: 8),
                      Text(
                        label,
                        style: serif(
                          14,
                          weight: FontWeight.w700,
                          color: T.primary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (loading)
                const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                const Icon(Icons.chevron_right, size: 20, color: T.n700),
            ],
          ),
        ),
      ),
    ),
  );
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
    final form = GlobalKey<FormState>();
    var reason = '';
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Form(
          key: form,
          child: TextFormField(
            key: const ValueKey('p59-reason'),
            maxLength: 500,
            autofocus: true,
            onChanged: (value) => reason = value.trim(),
            validator: (_) => reason.isEmpty ? 'Nhập lý do.' : null,
            decoration: const InputDecoration(labelText: 'Lý do'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Thôi'),
          ),
          TextButton(
            key: const ValueKey('p59-reason-ok'),
            onPressed: () {
              if (form.currentState!.validate()) {
                Navigator.pop(dialogContext, reason);
              }
            },
            child: const Text('Xác nhận'),
          ),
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
    final form = GlobalKey<FormState>();
    var quantity = line.quantity.toString();
    var note = '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Đề nghị ${picked.name}'),
        scrollable: true,
        content: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                initialValue: quantity,
                onChanged: (value) => quantity = value.trim(),
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Số lượng'),
                validator: (value) {
                  final amount = int.tryParse(value?.trim() ?? '');
                  return amount == null || amount < 1 || amount > 1000
                      ? 'Nhập số lượng từ 1 đến 1.000.'
                      : null;
                },
              ),
              TextFormField(
                onChanged: (value) => note = value.trim(),
                maxLength: 300,
                decoration: const InputDecoration(
                  labelText: 'Ghi chú cho khách',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Thôi'),
          ),
          TextButton(
            onPressed: () {
              if (form.currentState!.validate()) {
                Navigator.pop(dialogContext, true);
              }
            },
            child: const Text('Gửi đề nghị'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _run(
      () => _api.proposeSubstitute(
        o.id,
        line.id,
        drugId: picked.id,
        quantity: int.parse(quantity),
        note: note.isEmpty ? null : note,
      ),
      done: 'Đã gửi đề nghị cho khách.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final order = _order;
    final actions = order == null
        ? const <PharmacistOrderAction>{}
        : pharmacistOrderActions(order, _me);
    return PScreen(
      onRefresh: _load,
      top: PharmTopBar(
        kicker: 'Đơn thuốc',
        title: order?.code ?? 'Chi tiết đơn',
        back: true,
      ),
      footer: order == null ? null : _primaryAction(order, actions),
      body: order == null
          ? (_failed
                ? Column(
                    children: [
                      const ErrorNote('Chưa tải được đơn.'),
                      LinkBtn('Thử lại', onTap: _load),
                    ],
                  )
                : const LinearProgressIndicator())
          : _body(order, actions),
    );
  }

  Widget? _primaryAction(Order order, Set<PharmacistOrderAction> actions) {
    if (actions.contains(PharmacistOrderAction.accept)) {
      return Btn(
        'Nhận đơn',
        key: const ValueKey('p59-accept'),
        busy: _busy,
        onTap: () => _accept(order),
      );
    }
    if (!actions.contains(PharmacistOrderAction.price)) return null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (order.hasPendingSubstitute)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'Chờ khách trả lời đề nghị thay thuốc rồi mới lên đơn.',
              style: serif(13, color: T.n700),
            ),
          ),
        Btn(
          'Lên đơn',
          key: const ValueKey('p59-price'),
          busy: _busy,
          enabled: !order.hasPendingSubstitute,
          onTap: () async {
            final priced = await Navigator.of(context).push<Order>(
              MaterialPageRoute(
                builder: (_) => P60PriceOrder(order: order, api: _api),
              ),
            );
            if (priced != null && mounted) setState(() => _order = priced);
          },
        ),
      ],
    );
  }

  Widget _section(String title, List<Widget> children) => Card(
    margin: EdgeInsets.zero,
    elevation: 0,
    color: T.shell,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: const BorderSide(color: T.line),
    ),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: serif(16, weight: FontWeight.w700)),
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    ),
  );

  Widget _field(String label, String value) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: serif(13, color: T.n700)),
      const SizedBox(height: 2),
      Text(value, style: serif(15, weight: FontWeight.w500, height: 1.35)),
    ],
  );

  Widget _medicine(Order order, OrderItem item, bool canSubstitute) {
    final price = item.unitPriceVnd;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(item.name, style: serif(16, weight: FontWeight.w600, height: 1.3)),
        const SizedBox(height: 4),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                item.available ? 'Số lượng ${item.quantity}' : 'Không bán',
                style: serif(14, color: T.n700),
              ),
            ),
            if (item.available && price != null) ...[
              const SizedBox(width: 12),
              Flexible(
                child: Text(
                  vnd(price * item.quantity),
                  textAlign: TextAlign.end,
                  style: serif(15, weight: FontWeight.w600, tabular: true),
                ),
              ),
            ],
          ],
        ),
        if (item.packaging case final packaging? when packaging.trim().isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(packaging, style: serif(13, color: T.n700, height: 1.35)),
        ],
        if (item.substitute case final replacement?) ...[
          const SizedBox(height: 8),
          Text(
            'Chờ khách xác nhận thay bằng ${replacement.name} × ${replacement.quantity}',
            style: serif(13, color: T.n700),
          ),
        ] else if (canSubstitute)
          TextButton(
            key: ValueKey('p59-sub-${item.id}'),
            onPressed: _busy ? null : () => _substitute(order, item),
            style: TextButton.styleFrom(
              foregroundColor: T.primary,
              padding: const EdgeInsets.symmetric(horizontal: 4),
            ),
            child: const Text('Thay thuốc'),
          ),
      ],
    );
  }

  Widget _body(Order order, Set<PharmacistOrderAction> actions) {
    final canRefuse = actions.contains(PharmacistOrderAction.refuse);
    final canCancel = actions.contains(PharmacistOrderAction.cancel);
    final assigned = order.pharmacistId == _me;
    final pending = order.status == OrderStatus.pending;
    final statusColor = !assigned
        ? T.n700
        : switch (order.status) {
            OrderStatus.pending => T.amber,
            OrderStatus.cancelled || OrderStatus.cannotFulfil => T.red,
            _ => T.primary,
          };
    final address = order.deliveryAddress?.trim();
    final customer = order.userName ?? order.forMemberName;
    final currency = order.totalVnd;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          assigned ? order.statusLabel : 'Đơn đã chuyển sang nhà thuốc khác',
          key: const ValueKey('p59-status'),
          style: serif(23, weight: FontWeight.w700, color: statusColor),
        ),
        const SizedBox(height: 4),
        Text(
          'Đặt lúc ${DateFormat('HH:mm, dd/MM/yyyy').format(order.createdAt.toLocal())}',
          style: serif(14, color: T.n700, tabular: true),
        ),
        if (order.cancelReason case final reason?
            when reason.trim().isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(reason, style: serif(14, color: T.n700)),
        ],
        const SizedBox(height: 16),
        _section('Thông tin nhận thuốc', [
          if (customer != null) ...[
            _field('Khách hàng', customer),
            const SizedBox(height: 12),
          ],
          if (order.forMemberName case final member?
              when member != customer) ...[
            _field('Người dùng thuốc', member),
            const SizedBox(height: 12),
          ],
          _field(
            'Nhận hàng',
            order.pickup ? 'Lấy tại nhà thuốc' : 'Giao tận nơi',
          ),
          if (!order.pickup && address != null && address.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(address, style: serif(14, color: T.n700, height: 1.4)),
          ],
          if (order.note case final note? when note.trim().isNotEmpty) ...[
            const SizedBox(height: 12),
            _field('Ghi chú', note),
          ],
          if (actions.contains(PharmacistOrderAction.chat)) ...[
            const SizedBox(height: 12),
            Btn.outline(
              'Nhắn khách',
              key: const ValueKey('p59-chat'),
              icon: Icons.chat_bubble_outline_rounded,
              onTap: () =>
                  (widget.openChat ?? _openChat)(context, order.sessionId!),
            ),
          ],
        ]),
        const SizedBox(height: 12),
        _section('Thuốc trong đơn', [
          if (order.items.isEmpty)
            Text('Đơn chưa có thuốc.', style: serif(14, color: T.n700)),
          for (var index = 0; index < order.items.length; index++) ...[
            if (index > 0) const Divider(height: 22, color: T.line),
            _medicine(
              order,
              order.items[index],
              actions.contains(PharmacistOrderAction.substitute),
            ),
          ],
          if (currency != null) ...[
            const Divider(height: 24, color: T.line),
            _field('Tổng cộng', vnd(currency)),
          ],
        ]),
        if (order.history.length > 1) ...[
          const SizedBox(height: 12),
          _section('Lịch sử chuyển đơn', [
            for (var index = 0; index < order.history.length; index++) ...[
              if (index > 0) const Divider(height: 22, color: T.line),
              _field(
                order.history[index].pharmacistName,
                order.history[index].outcome ?? 'Đang giữ',
              ),
            ],
          ]),
        ],
        if (canRefuse || canCancel) ...[
          const SizedBox(height: 16),
          if (canRefuse)
            Btn.outline(
              pending || order.prescriptionId != null ? 'Không xử lý được' : 'Chuyển nhà thuốc khác',
              key: const ValueKey('p59-refuse'),
              onTap: _busy
                  ? null
                  : () async {
                      final reason = await _reason(
                        'Vì sao nhà thuốc không xử lý được đơn?',
                      );
                      if (reason != null && mounted) {
                        await _run(
                          () => _api.refuse(order.id, reason),
                          done:
                              'Đã báo khách. Khách sẽ chọn nhà thuốc khác hoặc huỷ.',
                        );
                      }
                    },
            ),
          if (canRefuse && canCancel) const SizedBox(height: 8),
          if (canCancel)
            TextButton(
              key: const ValueKey('p59-cancel'),
              style: TextButton.styleFrom(foregroundColor: T.red),
              onPressed: _busy
                  ? null
                  : () async {
                      final reason = await _reason('Huỷ đơn ${order.code}');
                      if (reason != null && mounted) {
                        await _run(
                          () => _api.cancelWithReason(order.id, reason),
                          done: 'Đã huỷ đơn.',
                        );
                      }
                    },
              child: const Text('Huỷ đơn'),
            ),
        ],
      ],
    );
  }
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
  late final _packaging = {
    for (final line in widget.order.items)
      if (line.prescriptionLine != null)
        line.id: TextEditingController(text: line.packaging ?? ''),
  };
  final _form = GlobalKey<FormState>();
  final _fee = TextEditingController(text: '0');
  // DFOI-497: liều từng dòng, sửa được tới khi khách thanh toán (order_price chỉ chạy ở ACCEPTED).
  late final _rx = {for (final i in widget.order.items) i.id: RxControllers(i.rx ?? const Rx())};
  late final _rxReasons = {for (final i in widget.order.items) i.id: TextEditingController()};
  final _rxOpen = <String>{};

  bool _rxChanged(OrderItem item) => _rx[item.id]!.value != (item.rx ?? const Rx());
  bool _busy = false;

  @override
  void dispose() {
    for (final c in _price.values) {
      c.dispose();
    }
    for (final controller in _packaging.values) {
      controller.dispose();
    }
    for (final c in _rx.values) {
      c.dispose();
    }
    for (final c in _rxReasons.values) {
      c.dispose();
    }
    _fee.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    final rxProblem = [
      for (final item in widget.order.items)
        if (_rxOpen.contains(item.id)) _rx[item.id]!.error,
    ].nonNulls.firstOrNull;
    if (rxProblem != null) {
      notify(context, rxProblem, bad: true);
      return;
    }
    final api = _api;
    final packaging = {
      for (final entry in _packaging.entries)
        if (_sells[entry.key]!) entry.key: entry.value.text.trim(),
    };
    final lines = [
      for (final item in widget.order.items)
        (
          id: item.id,
          available: _sells[item.id]!,
          unitPriceVnd: _sells[item.id]! ? int.tryParse(_price[item.id]!.text.trim()) : null,
          rx: _rxChanged(item) ? _rx[item.id]!.value : null,
          rxReason: _rxChanged(item) ? _rxReasons[item.id]!.text.trim() : null,
        ),
    ];
    final fee = widget.order.pickup ? 0 : int.parse(_fee.text.trim());
    setState(() => _busy = true);
    try {
      final o = api is PrescriptionOrderPricing && _packaging.isNotEmpty
          ? await (api as PrescriptionOrderPricing).pricePrescription(widget.order.id, lines, fee, packaging)
          : await api.price(widget.order.id, lines, fee);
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
    body: Form(
      key: _form,
      autovalidateMode: AutovalidateMode.onUserInteractionIfError,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final i in widget.order.items) ...[
            ToggleRow(
              i.name,
              value: _sells[i.id]!,
              onChanged: (v) => setState(() => _sells[i.id] = v),
            ),
            Text(
              'Khách đặt ${i.quantity}',
              style: serif(14, weight: FontWeight.w600),
            ),
            if (i.packaging case final packaging?
                when i.prescriptionLine == null && packaging.trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(packaging, style: serif(14, color: T.n700)),
              ),
            if (_sells[i.id]!) ...[
              if (_packaging[i.id] case final controller?) ...[
                const SizedBox(height: 8),
                TextFormField(
                  key: ValueKey('p60-packaging-${i.id}'),
                  controller: controller,
                  maxLength: 250,
                  validator: (value) => (value ?? '').trim().isEmpty
                      ? 'Nhập quy cách bán.'
                      : null,
                  decoration: const InputDecoration(
                    labelText: 'Quy cách bán',
                    hintText: 'Ví dụ: Hộp 10 vỉ',
                  ),
                ),
              ],
              const SizedBox(height: 8),
              TextFormField(
                key: ValueKey('p60-price-${i.id}'),
                controller: _price[i.id],
                validator: (value) {
                  final price = int.tryParse(value?.trim() ?? '');
                  return price == null || price < 1 || price > 100000000
                      ? 'Nhập đơn giá từ 1 đến 100.000.000 ₫.'
                      : null;
                },
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'Đơn giá (₫)',
                  helperText: i.packaging?.trim().isNotEmpty == true
                      ? 'Giá cho một đơn vị theo quy cách trên'
                      : 'Giá cho một đơn vị',
                  helperMaxLines: 3,
                ),
              ),
              const SizedBox(height: 8),
              _dosage(i),
            ],
            const SizedBox(height: 12),
          ],
          if (!widget.order.pickup)
            TextFormField(
              key: const ValueKey('p60-fee'),
              controller: _fee,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Phí giao hàng (₫)'),
              validator: deliveryFeeError,
            ),
          const SizedBox(height: 20),
          Btn(
            'Gửi giá cho khách',
            key: const ValueKey('p60-submit'),
            busy: _busy,
            onTap: _submit,
          ),
          const SizedBox(height: 6),
          footnote(
            'Khách thanh toán qua DrFamilyOi; nhà thuốc nhận 95% sau khi khách trả (5% phí nền tảng).',
          ),
        ],
      ),
    ),
  );

  Widget _dosage(OrderItem i) {
    final current = i.rx;
    final hasDose = current != null && !current.isEmpty;
    if (!_rxOpen.contains(i.id)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // `current != null` again: Dart does not promote through the `hasDose` boolean.
          if (current != null && hasDose)
            RxFacts(current, original: i.rxOriginal, reason: i.rxReason, flagUncertain: false),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: ValueKey('p60-rx-edit-${i.id}'),
              onPressed: _busy ? null : () => setState(() => _rxOpen.add(i.id)),
              icon: const Icon(Icons.edit_outlined),
              label: Text(hasDose ? 'Chỉnh liều' : 'Thêm liều dùng'),
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (i.prescriptionLine != null) ...[
          Text(
            'Thuốc theo toa: liều phải khớp với toa gốc. Toa sai hoặc không rõ thì tắt bán dòng này và nhắn khách.',
            style: serif(13, color: T.n700),
          ),
          const SizedBox(height: 8),
        ],
        RxFieldsEditor(rx: _rx[i.id]!, keyPrefix: 'p60-rx-${i.id}', enabled: !_busy),
        const SizedBox(height: 8),
        TextFormField(
          key: ValueKey('p60-rx-reason-${i.id}'),
          controller: _rxReasons[i.id],
          maxLength: 300,
          validator: (value) => hasDose && _rxChanged(i) && (value ?? '').trim().isEmpty
              ? 'Nhập lý do chỉnh liều.'
              : null,
          decoration: InputDecoration(
            labelText: hasDose ? 'Lý do chỉnh liều' : 'Ghi chú cho khách (không bắt buộc)',
          ),
        ),
      ],
    );
  }
}
