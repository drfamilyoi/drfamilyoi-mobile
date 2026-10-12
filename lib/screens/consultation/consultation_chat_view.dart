import 'dart:async';
import 'package:flutter/material.dart';
import '../../features/consultation/consultation_chat_controller.dart';
import '../../features/consultation/consultation_repository.dart';
import '../../features/consultation/consultation_models.dart';
import '../../features/consultation/consultation_routing.dart';
import '../../features/consultation/consultation_runtime.dart';
import '../../prototype/design.dart';
import '../../features/consultation/consultation_chat_widgets.dart';

class PatientConsultationChatView extends StatefulWidget {
  final ConsultationDestination destination;
  final ConsultationChatRepository? repository;
  final Stream<ConsultationPush>? pushes;
  final Stream<void>? reconnections;
  final Stream<String?>? accounts;
  const PatientConsultationChatView({
    super.key,
    required this.destination,
    this.repository,
    this.pushes,
    this.reconnections,
    this.accounts,
  });
  @override
  State<PatientConsultationChatView> createState() => _ChatState();
}

class _ChatState extends State<PatientConsultationChatView>
    with WidgetsBindingObserver, RouteAware {
  late ConsultationChatController controller = _createController();
  ConsultationChatController _createController() => ConsultationChatController(
    widget.repository ?? consultationRepository,
    sessionId: widget.destination.detail.session.id,
    role: ConsultationRole.patient,
    pushes: widget.pushes ?? consultationRouter.events,
    reconnections: widget.reconnections ?? consultationReconnections,
    accounts: widget.accounts ?? consultationRouter.accounts,
  );
  final _input = TextEditingController();
  ModalRoute<dynamic>? _route;
  bool _foreground = true, _visible = true;
  bool get _destinationValid =>
      widget.destination.role == ConsultationRole.patient &&
      widget.destination.kind == ConsultationDestinationKind.chat;
  void _visibility() =>
      controller.setVisible(_destinationValid && _foreground && _visible);
  void _changed() {
    if (_input.text != controller.draft) {
      _input.value = TextEditingValue(
        text: controller.draft,
        selection: TextSelection.collapsed(offset: controller.draft.length),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _foreground =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    controller.addListener(_changed);
  }

  @override
  void didUpdateWidget(PatientConsultationChatView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.destination.detail.session.id !=
            widget.destination.detail.session.id ||
        oldWidget.destination.role != widget.destination.role ||
        oldWidget.destination.kind != widget.destination.kind ||
        oldWidget.repository != widget.repository ||
        oldWidget.accounts != widget.accounts ||
        oldWidget.pushes != widget.pushes ||
        oldWidget.reconnections != widget.reconnections) {
      controller.dispose();
      _input.clear();
      controller = _createController()..addListener(_changed);
      _visibility();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != _route && route != null) {
      consultationRouteObserver.unsubscribe(this);
      _route = route;
      _visible = route.isCurrent;
      consultationRouteObserver.subscribe(this, route);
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
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    consultationRouteObserver.unsubscribe(this);
    controller.dispose();
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    builder: (context, _) {
      final items = controller.items;
      final session = controller.current?.session;
      return Scaffold(
        backgroundColor: T.ground,
        appBar: AppBar(title: Text(session?.pharmacistName ?? 'Cuộc tư vấn')),
        body: SafeArea(
          child: Column(
            children: [
              if (!_destinationValid)
                const Text('Không có quyền mở cuộc tư vấn này.'),
              if (session != null)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    '${session.topic}\n${session.status == ConsultationStatus.completed
                        ? 'Đã hoàn tất · Chỉ đọc'
                        : session.status == ConsultationStatus.active
                        ? 'Tư vấn nhắn tin'
                        : 'Không nhận tin nhắn mới'}',
                  ),
                ),
              if (controller.loading) const LinearProgressIndicator(),
              if (controller.error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      Expanded(child: Text(controller.error!.message)),
                      TextButton(
                        onPressed: controller.accountValid
                            ? controller.refresh
                            : null,
                        child: const Text('Thử lại'),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: !controller.loading && items.isEmpty
                    ? const Center(child: Text('Chưa có tin nhắn.'))
                    : ListView.builder(
                        reverse: true,
                        padding: const EdgeInsets.all(12),
                        itemCount: items.length,
                        itemBuilder: (context, index) {
                          final item = items[items.length - 1 - index];
                          return ConsultationMessageBubble(
                            item: item,
                            own:
                                item.senderId ==
                                controller.repository.accountId,
                            onRetry: () => controller.retry(item.id),
                          );
                        },
                      ),
              ),
              if (controller.validation != null)
                Text(
                  controller.validation!,
                  style: const TextStyle(color: T.red),
                ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey('consultation-message-input'),
                        controller: _input,
                        enabled: controller.canCompose,
                        onChanged: controller.setDraft,
                        minLines: 1,
                        maxLines: 5,
                        decoration: InputDecoration(
                          hintText: controller.canCompose
                              ? 'Nhập tin nhắn…'
                              : 'Cuộc tư vấn chỉ đọc',
                        ),
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('consultation-message-send'),
                      tooltip: 'Gửi tin nhắn',
                      onPressed: controller.canSend ? controller.send : null,
                      icon: const Icon(Icons.send, color: T.green),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
