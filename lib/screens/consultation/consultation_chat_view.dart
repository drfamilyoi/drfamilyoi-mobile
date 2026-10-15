import 'dart:async';
import 'package:flutter/material.dart';
import '../../features/consultation/call/call_screens.dart';
import '../../features/consultation/consultation_actions.dart';
import '../../features/consultation/consultation_api.dart';
import '../../features/consultation/consultation_chat_controller.dart';
import '../../features/consultation/consultation_typing.dart';
import '../../features/consultation/consultation_repository.dart';
import '../../features/consultation/consultation_models.dart';
import '../../features/consultation/consultation_routing.dart';
import '../../features/consultation/consultation_runtime.dart';
import '../../prototype/design.dart';
import '../../features/consultation/consultation_chat_widgets.dart';

const endFailed = 'Chưa kết thúc được phiên tư vấn. Vui lòng thử lại.';

class PatientConsultationChatView extends StatefulWidget {
  final ConsultationDestination destination;
  final ConsultationChatRepository? repository;
  final Stream<ConsultationPush>? pushes;
  final Stream<void>? reconnections;
  final Stream<String?>? accounts;
  // Kết thúc phiên (DFOI-49/245) đi qua BE của phòng tư vấn; test truyền bản giả.
  final ConsultationApi? api;
  final Future<bool> Function(bool video)? callPermissions;
  const PatientConsultationChatView({
    super.key,
    required this.destination,
    this.repository,
    this.pushes,
    this.reconnections,
    this.accounts,
    this.api,
    this.callPermissions,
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
    typing: widget.repository == null
        ? TypingLink.supabase(widget.destination.detail.session.id, ConsultationRole.patient)
        : null,
  );
  final _input = TextEditingController();
  late final _api = widget.api ?? ConsultationApi();
  ModalRoute<dynamic>? _route;
  bool _foreground = true, _visible = true, _ending = false;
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

  /// Hỏi lại rồi kết thúc (DFOI-245). Máy chủ xác nhận COMPLETED thì khoá ô nhắn ngay, tải lại,
  /// và mở S35 một lần để đánh giá. Lỗi: toast của API, không giả là đã xong.
  Future<void> _end() async {
    if (_ending) return;
    setState(() => _ending = true);
    ConsultSession? ended;
    try {
      ended = await confirmEndConsultation(
        context,
        _api,
        controller.sessionId,
      );
    } catch (_) {
      // Lỗi ngoài ConsultationException (thân trả về lạ…): báo chung, không coi là đã kết thúc.
      if (mounted) snack(context, endFailed);
    } finally {
      if (mounted) setState(() => _ending = false);
    }
    if (!mounted || ended == null || ended.status != 'COMPLETED') return;
    controller.markCompleted(endedAt: ended.endedAt);
    unawaited(controller.refresh());
    _rate();
  }

  /// Gọi dược sĩ (DFOI-56). Lỗi của máy chủ (403/409/503) là snackbar, không mở màn cuộc gọi.
  void _call(bool video, String? pharmacist) => placeCall(
        context,
        backend: _api,
        sessionId: controller.sessionId,
        video: video,
        peerName: pharmacist ?? 'Dược sĩ',
        permissions: widget.callPermissions,
        open: (launch) => Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => CallScreen(launch: launch))),
      );

  void _rate() => Navigator.of(
    context,
  ).pushNamed('s35', arguments: controller.sessionId);

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    builder: (context, _) {
      final items = controller.items;
      final session = controller.current?.session;
      return Scaffold(
        backgroundColor: T.ground,
        appBar: AppBar(
          title: Text(session?.pharmacistName ?? 'Cuộc tư vấn'),
          actions: [
            if (_destinationValid && controller.canCompose) ...[
              IconButton(
                key: const ValueKey('consultation-voice-call'),
                tooltip: 'Gọi thoại',
                onPressed: () => _call(false, session?.pharmacistName),
                icon: const Icon(Icons.call),
              ),
              IconButton(
                key: const ValueKey('consultation-video-call'),
                tooltip: 'Gọi video',
                onPressed: () => _call(true, session?.pharmacistName),
                icon: const Icon(Icons.videocam),
              ),
            ],
            if (_destinationValid && controller.canCompose)
              TextButton(
                key: const ValueKey('consultation-end'),
                onPressed: _ending ? null : _end,
                child: const Text('Kết thúc', style: TextStyle(color: T.red)),
              ),
          ],
        ),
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
              if (_destinationValid &&
                  controller.accountValid &&
                  session?.status == ConsultationStatus.completed)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      key: const ValueKey('consultation-rate'),
                      style: FilledButton.styleFrom(backgroundColor: T.green),
                      onPressed: _rate,
                      child: const Text('Đánh giá dược sĩ'),
                    ),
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
              if (controller.peerTyping)
                const Padding(
                  padding: EdgeInsets.fromLTRB(12, 4, 12, 0),
                  child: Text('Dược sĩ đang nhập…', style: TextStyle(color: T.n700, fontSize: 12)),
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
