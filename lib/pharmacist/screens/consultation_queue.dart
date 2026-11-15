import 'dart:async';
import 'package:flutter/material.dart';
import '../../features/consultation/consultation_attachments.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../features/consultation/consultation_models.dart';
import '../../features/consultation/consultation_queue_controller.dart';
import '../../features/consultation/consultation_queue_navigation.dart';
import '../../features/consultation/consultation_repository.dart';
import '../../features/consultation/consultation_routing.dart';
import '../../features/consultation/consultation_runtime.dart';
import '../data/backend.dart';
import '../design.dart';
import '../data/session.dart';
import 'plan_call_inbox.dart';
import '../../features/consultation/plan_call_api.dart';

/// UC64/P15 production TEXT inbox; voice/video P17 remains separate.
class P15ConsultationQueue extends StatefulWidget {
  final ConsultationQueueRepository? repository;
  final RouteObserver<ModalRoute<dynamic>>? observer;
  final Stream<ConsultationPush>? pushes;
  final Stream<void>? reconnections;
  final Stream<String?>? accounts;
  final Future<bool> Function(ConsultationDestination)? onAccepted;

  /// DFOI-376. Chỉ test truyền vào.
  final PlanCallApi? planCalls;
  const P15ConsultationQueue({
    this.planCalls,
    super.key,
    this.repository,
    this.observer,
    this.pushes,
    this.reconnections,
    this.accounts,
    this.onAccepted,
  });
  @override
  State<P15ConsultationQueue> createState() => _QueueState();
}

class _QueueState extends State<P15ConsultationQueue>
    with WidgetsBindingObserver, RouteAware {
  late final controller = ConsultationQueueController(
    widget.repository ?? consultationRepository,
    pushes: widget.pushes ?? consultationRouter.events,
    reconnections: widget.reconnections ?? consultationReconnections,
    accounts: widget.accounts ?? consultationRouter.accounts,
  );
  ModalRoute<dynamic>? _route;
  bool _visible = true, _foreground = true;
  final _planKey = GlobalKey<PlanCallInboxState>();
  int _planCount = 0;
  final _opening = <String>{};
  final _navigationMessages = <String, String>{};

  /// Set when the consultation request push the pharmacist tapped points at a request that is gone.
  String? _tapNotice;
  void _visibility() => controller.setVisible(_visible && _foreground);

  /// Consumes [queueTapTarget] (set by a push tap). A plan-call request id is checked against the pending list;
  /// a network failure shows nothing rather than a wrong "gone".
  Future<void> _consumeTapTarget() async {
    final target = queueTapTarget.value;
    if (target == null || !mounted) return;
    queueTapTarget.value = null;
    if (target.unavailable) {
      setState(() => _tapNotice = consultationRequestUnavailableMessage);
      return;
    }
    try {
      final pending = await (widget.planCalls ?? planCallApi).pending();
      if (!mounted) return;
      final open = pending.any((i) => i.id == target.planRequestId);
      setState(() => _tapNotice = open ? null : consultationRequestUnavailableMessage);
    } catch (_) {}
  }

  @override
  void initState() {
    super.initState();
    queueTapTarget.addListener(_consumeTapTarget);
    WidgetsBinding.instance.addPostFrameCallback((_) => _consumeTapTarget());
    _foreground =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != _route && route != null) {
      widget.observer?.unsubscribe(this);
      _route = route;
      _visible = route.isCurrent;
      widget.observer?.subscribe(this, route);
    }
    _visibility();
  }

  @override
  void didPush() {
    _visible = true;
    _visibility();
  }

  @override
  void didPopNext() {
    _visible = true;
    _visibility();
    consultationRouter.retryPending();
  }

  @override
  void didPushNext() {
    _visible = false;
    _visibility();
  }

  @override
  void didPop() {
    _visible = false;
    _visibility();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _visibility();
    if (_foreground) consultationRouter.retryPending();
  }

  Future<void> _open(ConsultationDetail detail, {bool refetch = true}) async {
    final id = detail.session.id;
    if (!controller.accountValid || !_opening.add(id)) return;
    try {
      // Recheck on retry: completion/participant/account always comes from server.
      final current = refetch ? await controller.repository.detail(id) : detail;
      if (!mounted ||
          !controller.accountValid ||
          current.session.pharmacistId != controller.repository.accountId ||
          (current.session.status != ConsultationStatus.active &&
              current.session.status != ConsultationStatus.completed)) {
        return;
      }
      final destination = ConsultationDestination(
        ConsultationRole.pharmacist,
        ConsultationDestinationKind.chat,
        current,
      );
      final handler =
          widget.onAccepted ??
          consultationDestinationHandlers[(destination.role, destination.kind)];
      if (widget.onAccepted == null &&
          (!Backend.ready ||
              Backend.uid != current.session.pharmacistId ||
              currentSession.value.userId != Backend.uid ||
              !currentSession.value.stage.isPharmacist)) {
        return;
      }
      final opened = handler != null && await handler(destination);
      if (opened) {
        _navigationMessages.remove(id);
      } else {
        _navigationMessages[id] = 'Màn hình tư vấn dược sĩ chưa sẵn sàng.';
      }
    } catch (_) {
      _navigationMessages[id] =
          'Chưa mở được phiên. Kiểm tra kết nối và thử lại.';
    } finally {
      _opening.remove(id);
      if (mounted) setState(() {});
    }
  }

  Future<void> _openPlanSession(String sessionId) async {
    try {
      await _open(await controller.repository.detail(sessionId), refetch: false);
    } catch (_) {
      _navigationMessages[sessionId] =
          'Chưa mở được phiên. Kiểm tra kết nối và thử lại.';
      if (mounted) setState(() {});
    }
  }

  Future<void> _decide(String id, bool accept) async {
    final detail = await controller.decide(id, accept: accept);
    if (mounted && detail?.session.status == ConsultationStatus.active) {
      await _open(detail!, refetch: false);
    }
  }

  @override
  void dispose() {
    queueTapTarget.removeListener(_consumeTapTarget);
    widget.observer?.unsubscribe(this);
    WidgetsBinding.instance.removeObserver(this);
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    builder: (context, _) => Scaffold(
      backgroundColor: T.ground,
      body: Column(
        children: [
          PharmTopBar(
            kicker: '',
            title: 'Yêu cầu tư vấn',
            back: true,
            onBack: () => back(context),
            trailing: controller.items.isEmpty
                ? null
                : '${controller.items.length} đang chờ',
          ),
          // Không hiện thanh tải: màn tự hỏi lại mỗi 5 giây, thanh chạy liên tục chỉ gây nhiễu.
          Expanded(
            child: RefreshIndicator(
              color: T.primary,
              onRefresh: () => Future.wait([
                controller.refresh(),
                if (_planKey.currentState != null) _planKey.currentState!.refresh(),
              ]),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                  T.pageH,
                  16,
                  T.pageH,
                  16 + MediaQuery.paddingOf(context).bottom,
                ),
                children: [
                  if (_tapNotice != null) ...[
                    Panel.alert(_tapNotice!),
                    const SizedBox(height: 14),
                  ],
                  // p15 chỉ là danh sách yêu cầu. Ca đang tư vấn nằm ở Hàng đợi / Ca trực ("Phiên đang mở").
                  for (final detail in controller.accepted.values)
                    _accepted(detail),
                  // DFOI-376: yêu cầu ghép nhanh bằng lượt, phát cho mọi dược sĩ đang trực.
                  SectionHead(
                    'Đang chờ',
                    trailing: LinkBtn(
                      'Làm mới',
                      onTap: controller.accountValid
                          ? () {
                              controller.refresh();
                              _planKey.currentState?.refresh();
                            }
                          : null,
                    ),
                  ),
                  Text(
                    'Yêu cầu cũ nhất trước. Cần đang trong ca trực để chấp nhận; ngoài ca vẫn có thể xem và từ chối.',
                    style: serif(14, height: 1.5, color: T.n700),
                  ),
                  const SizedBox(height: 14),
                  if (controller.error != null) ...[
                    Panel.alert(controller.error!.message),
                    const SizedBox(height: 14),
                  ],
                  // fix #2: yêu cầu dùng lượt ("Gọi dược sĩ ngay" / "Tư vấn miễn phí") chung một danh sách, cùng
                  // kiểu thẻ — không còn mục "Gọi theo gói" riêng như màn cũ.
                  PlanCallInbox(
                    key: _planKey,
                    api: widget.planCalls ?? planCallApi,
                    active: _visible && _foreground && controller.accountValid,
                    onAccepted: _openPlanSession,
                    onCount: (n) {
                      if (mounted && n != _planCount) setState(() => _planCount = n);
                    },
                  ),
                  if (!controller.loading &&
                      controller.items.isEmpty &&
                      _planCount == 0 &&
                      controller.error == null)
                    const Panel.neutral(
                      'Không có yêu cầu đang chờ.',
                      icon: PhosphorIconsDuotone.tray,
                    ),
                  for (final item in controller.items) _request(item),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _accepted(ConsultationDetail detail) {
    final s = detail.session;
    final message =
        _navigationMessages[s.id] ??
        (widget.onAccepted == null &&
                consultationDestinationHandlers[(
                      ConsultationRole.pharmacist,
                      ConsultationDestinationKind.chat,
                    )] ==
                    null
            ? 'Màn hình tư vấn dược sĩ chưa sẵn sàng.'
            : null);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: T.greenTint, borderRadius: BorderRadius.circular(20)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Đã chấp nhận · ${s.patientName}',
            style: serif(17, weight: FontWeight.w600),
          ),
          const SizedBox(height: 2),
          Text(s.topic, style: serif(15, color: T.n800)),
          const SizedBox(height: 2),
          Text('Phiên đã được lưu.', style: serif(14, color: T.n700)),
          if (message != null) ...[
            const SizedBox(height: 8),
            Text(message, style: serif(14, color: T.red)),
          ],
          const SizedBox(height: 12),
          Btn(
            'Mở phiên đã chấp nhận',
            onTap: controller.accountValid ? () => _open(detail) : null,
          ),
        ],
      ),
    );
  }

  Widget _request(ConsultationPendingRequest item) {
    final acting = controller.actingId == item.id;
    return Container(
      key: ValueKey(item.id),
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(color: T.shell, borderRadius: BorderRadius.circular(20)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Avatar(_initials(item.patientName), size: 44, url: item.patientAvatarUrl),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        item.patientName,
                        style: serif(17, weight: FontWeight.w600, height: 1.3),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: T.amberTint,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        'Chờ ${item.waitingSeconds ~/ 60} phút ${item.waitingSeconds % 60} giây',
                        style: serif(13, weight: FontWeight.w600, color: T.amber, tabular: true),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  item.topic,
                  style: serif(16, weight: FontWeight.w600, height: 1.4),
                ),
                if (item.requestNote != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    item.requestNote!,
                    style: serif(14, height: 1.5, color: T.n700),
                  ),
                ],
                NoteAttachments(sessionId: item.id),
                const SizedBox(height: 8),
                Text('Hết hạn sau 15 phút theo thời gian máy chủ.',
                    style: serif(13, color: T.n700)),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Btn.outline(
                        'Từ chối',
                        key: ValueKey('reject-${item.id}'),
                        pad: 13,
                        size: 15,
                        onTap: controller.canAct
                            ? () => _decide(item.id, false)
                            : null,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Btn(
                        acting ? 'Đang xử lý…' : 'Chấp nhận',
                        key: ValueKey('accept-${item.id}'),
                        pad: 13,
                        size: 15,
                        busy: acting,
                        onTap: controller.canAct
                            ? () => _decide(item.id, true)
                            : null,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
  if (parts.isEmpty) return '?';
  final first = parts.length > 1 ? parts.first[0] : '';
  return (first + parts.last[0]).toUpperCase();
}
