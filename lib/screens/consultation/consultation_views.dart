import 'dart:async';
import 'package:flutter/material.dart';
import '../../features/consultation/consultation_controller.dart';
import '../../features/consultation/consultation_models.dart';
import '../../features/consultation/consultation_repository.dart';
import '../../features/consultation/consultation_routing.dart';
import '../../features/consultation/consultation_runtime.dart';
import '../../prototype/design.dart';
export 'consultation_hub.dart';

const consultationRequestRoute = 'patient.consultationRequest';
const consultationChatRoute = 'patient.consultationChat';

mixin _ConsultationLifecycle<W extends StatefulWidget> on State<W>
    implements RouteAware {
  ConsultationController get controller;
  bool get tabVisible;
  bool _foreground = true, _routeVisible = true;
  ModalRoute<dynamic>? _route;
  void updateVisibility() =>
      controller.setVisible(_foreground && _routeVisible && tabVisible);
  void startLifecycle() {
    WidgetsBinding.instance.addObserver(this as WidgetsBindingObserver);
  }

  void stopLifecycle() {
    WidgetsBinding.instance.removeObserver(this as WidgetsBindingObserver);
    consultationRouteObserver.unsubscribe(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (_route != route && route != null) {
      consultationRouteObserver.unsubscribe(this);
      _route = route;
      _routeVisible = route.isCurrent;
      consultationRouteObserver.subscribe(this, route);
    }
    updateVisibility();
  }

  @override
  void didPush() {
    _routeVisible = true;
    updateVisibility();
  }

  @override
  void didPopNext() {
    _routeVisible = true;
    updateVisibility();
  }

  @override
  void didPushNext() {
    _routeVisible = false;
    updateVisibility();
  }

  @override
  void didPop() {
    _routeVisible = false;
    updateVisibility();
  }

  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    updateVisibility();
  }
}

class ConsultationRequestView extends StatefulWidget {
  final String sessionId;
  final ConsultationRepository? repository;
  final Stream<ConsultationPush>? pushes;
  final Future<bool> Function(ConsultationDestination)? onChat;
  const ConsultationRequestView({
    super.key,
    required this.sessionId,
    this.repository,
    this.pushes,
    this.onChat,
  });
  @override
  State<ConsultationRequestView> createState() => _RequestState();
}

class _RequestState extends State<ConsultationRequestView>
    with
        WidgetsBindingObserver,
        _ConsultationLifecycle<ConsultationRequestView> {
  @override
  late final controller = ConsultationController(
    widget.repository ?? consultationRepository,
    sessionId: widget.sessionId,
    pushes: widget.pushes ?? consultationRouter.events,
    reconnections: widget.repository == null ? consultationReconnections : null,
    accounts: widget.repository == null ? consultationRouter.accounts : null,
  );
  String? _opened;
  @override
  bool get tabVisible => true;
  @override
  void initState() {
    super.initState();
    startLifecycle();
    controller.addListener(_accepted);
  }

  void _accepted() {
    final d = controller.current;
    if (d?.session.status != ConsultationStatus.active ||
        _opened == d!.session.id) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          controller.current == d &&
          ModalRoute.of(context)?.isCurrent == true) {
        _opened = d.session.id;
        _chat(d);
      }
    });
  }

  Future<void> _chat(ConsultationDetail d) async {
    if (controller.repository.accountId != d.session.patientId) return;
    final destination = ConsultationDestination(
      ConsultationRole.patient,
      ConsultationDestinationKind.chat,
      d,
    );
    final handler =
        widget.onChat ??
        consultationDestinationHandlers[(destination.role, destination.kind)];
    if (handler != null) {
      await handler(destination);
      return;
    }
    if (!mounted) return;
    Navigator.of(
      context,
    ).pushNamed(consultationChatRoute, arguments: destination);
  }

  @override
  void dispose() {
    stopLifecycle();
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    builder: (context, _) {
      final d = controller.current, s = d?.session;
      final remaining = d == null
          ? 0
          : s!.expiresAt.difference(d.serverNow).inSeconds.clamp(0, 900);
      return Scaffold(
        backgroundColor: T.ground,
        body: Screen(
          masthead: const Masthead(
            kicker: 'TƯ VẤN NHẮN TIN',
            title: 'Yêu cầu tư vấn',
            back: true,
          ),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (controller.loading) const CircularProgressIndicator(),
              if (controller.error != null)
                _error(controller.error!, controller.refresh),
              if (s != null) ...[
                Text(
                  s.pharmacistName,
                  style: serif(20, weight: FontWeight.w600),
                ),
                const SizedBox(height: 12),
                Text(s.topic, style: serif(16)),
                if (s.requestNote != null)
                  Text(s.requestNote!, style: serif(14)),
                const SizedBox(height: 24),
                Text(_status(s.status), style: serif(18, color: T.green)),
                if (s.status == ConsultationStatus.pending) ...[
                  const Text(
                    'Yêu cầu chờ tối đa 15 phút. Trạng thái do máy chủ xác nhận.',
                  ),
                  Text(
                    'Còn khoảng ${remaining ~/ 60} phút ${remaining % 60} giây (lần cập nhật gần nhất).',
                  ),
                  OutlinedButton(
                    onPressed: controller.submitting ? null : controller.cancel,
                    child: Text(
                      controller.submitting ? 'Đang hủy…' : 'Hủy yêu cầu',
                    ),
                  ),
                ],
                if (s.status == ConsultationStatus.active ||
                    s.status == ConsultationStatus.completed)
                  FilledButton(
                    onPressed: () => _chat(d!),
                    child: const Text('Mở cuộc tư vấn'),
                  ),
              ],
              TextButton(
                onPressed: controller.submitting ? null : controller.refresh,
                child: const Text('Cập nhật trạng thái'),
              ),
            ],
          ),
        ),
      );
    },
  );
}

Widget _error(ConsultationFailure error, VoidCallback retry) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    Text(error.message, style: const TextStyle(color: T.red)),
    TextButton(onPressed: retry, child: const Text('Thử lại')),
  ],
);
String _status(ConsultationStatus status) => switch (status) {
  ConsultationStatus.pending => 'Đang chờ dược sĩ',
  ConsultationStatus.active => 'Dược sĩ đã chấp nhận',
  ConsultationStatus.rejected => 'Dược sĩ đã từ chối yêu cầu (CONS_006)',
  ConsultationStatus.cancelled => 'Yêu cầu đã hủy',
  ConsultationStatus.expired => 'Yêu cầu đã hết hạn',
  ConsultationStatus.completed => 'Cuộc tư vấn đã hoàn tất',
};
