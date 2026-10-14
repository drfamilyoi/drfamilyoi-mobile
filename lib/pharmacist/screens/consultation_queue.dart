import 'dart:async';
import 'package:flutter/material.dart';
import '../../features/consultation/consultation_models.dart';
import '../../features/consultation/consultation_queue_controller.dart';
import '../../features/consultation/consultation_repository.dart';
import '../../features/consultation/consultation_routing.dart';
import '../../features/consultation/consultation_runtime.dart';
import '../data/backend.dart';
import '../data/session.dart';
import 'consult_room.dart' show ActiveConsultations;

/// UC64/P15 production TEXT inbox; voice/video P17 remains separate.
class P15ConsultationQueue extends StatefulWidget {
  final ConsultationQueueRepository? repository;
  final RouteObserver<ModalRoute<dynamic>>? observer;
  final Stream<ConsultationPush>? pushes;
  final Stream<void>? reconnections;
  final Stream<String?>? accounts;
  final Future<bool> Function(ConsultationDestination)? onAccepted;
  const P15ConsultationQueue({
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
  final _opening = <String>{};
  final _navigationMessages = <String, String>{};
  void _visibility() => controller.setVisible(_visible && _foreground);
  @override
  void initState() {
    super.initState();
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

  Future<void> _decide(String id, bool accept) async {
    final detail = await controller.decide(id, accept: accept);
    if (mounted && detail?.session.status == ConsultationStatus.active) {
      await _open(detail!, refetch: false);
    }
  }

  @override
  void dispose() {
    widget.observer?.unsubscribe(this);
    WidgetsBinding.instance.removeObserver(this);
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    builder: (context, _) => Scaffold(
      appBar: AppBar(
        title: const Text('Yêu cầu tư vấn nhắn tin'),
        actions: [
          IconButton(
            tooltip: 'Làm mới',
            onPressed: controller.accountValid ? controller.refresh : null,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: controller.refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            // Ca đã nhận vẫn vào lại được sau khi rời p19 hoặc rời màn này.
            const ActiveConsultations(),
            const Text(
              'Yêu cầu cũ nhất trước. Cần đang trong ca trực để chấp nhận; ngoài ca vẫn có thể xem và từ chối.',
            ),
            if (controller.loading || controller.busy)
              const LinearProgressIndicator(),
            if (controller.error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(controller.error!.message),
              ),
            if (!controller.loading &&
                controller.items.isEmpty &&
                controller.error == null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 32),
                child: Text('Không có yêu cầu đang chờ.'),
              ),
            for (final detail in controller.accepted.values)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Đã chấp nhận · ${detail.session.patientName}'),
                      Text(detail.session.topic),
                      const Text('Phiên đã được lưu.'),
                      if (_navigationMessages[detail.session.id] != null)
                        Text(_navigationMessages[detail.session.id]!)
                      else if (widget.onAccepted == null &&
                          consultationDestinationHandlers[(
                                ConsultationRole.pharmacist,
                                ConsultationDestinationKind.chat,
                              )] ==
                              null)
                        const Text('Màn hình tư vấn dược sĩ chưa sẵn sàng.'),
                      TextButton(
                        onPressed: controller.accountValid
                            ? () => _open(detail)
                            : null,
                        child: const Text('Mở phiên đã chấp nhận'),
                      ),
                    ],
                  ),
                ),
              ),
            for (final item in controller.items)
              Card(
                key: ValueKey(item.id),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.patientName,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(item.topic),
                      if (item.requestNote != null) Text(item.requestNote!),
                      Text(
                        'Đã chờ ${item.waitingSeconds ~/ 60} phút ${item.waitingSeconds % 60} giây · theo cập nhật máy chủ',
                      ),
                      const Text('Hết hạn sau 15 phút theo thời gian máy chủ.'),
                      Wrap(
                        spacing: 12,
                        children: [
                          FilledButton(
                            key: ValueKey('accept-${item.id}'),
                            onPressed: controller.canAct
                                ? () => _decide(item.id, true)
                                : null,
                            child: Text(
                              controller.actingId == item.id
                                  ? 'Đang xử lý…'
                                  : 'Chấp nhận',
                            ),
                          ),
                          TextButton(
                            key: ValueKey('reject-${item.id}'),
                            onPressed: controller.canAct
                                ? () => _decide(item.id, false)
                                : null,
                            child: const Text('Từ chối'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
