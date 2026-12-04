import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/network/page_connection.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../features/consultation/call/call_log_controller.dart';
import '../../features/consultation/call/call_models.dart';
import '../../features/consultation/call/call_screens.dart';
import '../../features/consultation/consultation_actions.dart';
import '../../features/consultation/consultation_api.dart';
import '../../features/consultation/consultation_attachments.dart';
import '../../features/consultation/consultation_chat_controller.dart';
import '../../features/consultation/consultation_typing.dart';
import '../../features/consultation/consultation_repository.dart';
import '../../features/consultation/consultation_models.dart';
import '../../features/consultation/consultation_routing.dart';
import '../../features/consultation/consultation_runtime.dart';
import '../../pharmacist/data/backend.dart';
import '../../prototype/design.dart';
import '../../features/consultation/consultation_chat_widgets.dart';
import '../../features/consultation/consultation_names.dart';
import '../../features/consultation/consultation_start_notice.dart';
import '../../features/profile/profile_service.dart' show initials;

const endFailed = 'Chưa kết thúc được phiên tư vấn. Vui lòng thử lại.';

class PatientConsultationChatView extends StatefulWidget {
  final ConsultationDestination destination;
  final ConsultationChatRepository? repository;
  final Stream<ConsultationPush>? pushes;
  final Stream<void>? reconnections;
  final Stream<String?>? accounts;
  final ConsultationApi? api;
  final Future<bool> Function(bool video)? callPermissions;
  final DateTime Function()? displayNow;

  /// DFOI-464: thẻ thuốc thay thế của chat đơn thuốc, ghim trên danh sách tin.
  final Widget? banner;
  final Widget? prescription;
  const PatientConsultationChatView({
    super.key,
    required this.destination,
    this.repository,
    this.pushes,
    this.reconnections,
    this.accounts,
    this.api,
    this.callPermissions,
    this.displayNow,
    this.banner,
    this.prescription,
  });
  @override
  State<PatientConsultationChatView> createState() => _ChatState();
}

class _ChatState extends State<PatientConsultationChatView>
    with WidgetsBindingObserver, RouteAware {
  static final _autoVoiceAttempts = <String>{};
  late ConsultationChatController controller = _createController();
  ConsultationChatController _createController() => ConsultationChatController(
    widget.repository ?? consultationRepository,
    sessionId: widget.destination.detail.session.id,
    role: ConsultationRole.patient,
    pushes: widget.pushes ?? consultationRouter.events,
    reconnections: widget.reconnections ?? consultationReconnections,
    accounts: widget.accounts ?? consultationRouter.accounts,
    typing: widget.repository == null
        ? TypingLink.supabase(
            widget.destination.detail.session.id,
            ConsultationRole.patient,
          )
        : null,
  );
  final _input = TextEditingController();
  // DFOI-367. Test chỉ truyền repository (không api) thì không gọi mạng.
  CallLogController? _calls;
  CallLogController? _makeCalls() {
    if (!Backend.ready || (widget.repository != null && widget.api == null)) return null;
    final id = widget.destination.detail.session.id;
    return CallLogController(() => _api.callLog(id))..addListener(_changed);
  }
  ConsultationApi get _api => widget.api ?? consultationWorkspaceApi;
  ModalRoute<dynamic>? _route;
  bool _foreground = true,
      _visible = true,
      _ending = false,
      _ratingOpen = false;
  bool _ratingBusy = false, _completionSeen = false;
  bool? _rated;
  int _ratingRead = 0;
  bool get _destinationValid =>
      widget.destination.role == ConsultationRole.patient &&
      widget.destination.kind == ConsultationDestinationKind.chat;
  bool _current(ConsultationChatController owner) =>
      mounted &&
      identical(controller, owner) &&
      _destinationValid &&
      owner.accountValid;
  bool get _completed =>
      _destinationValid &&
      controller.accountValid &&
      controller.current?.session.status == ConsultationStatus.completed;
  void _visibility() {
    controller.setVisible(_destinationValid && _foreground && _visible);
    _calls?.setVisible(_destinationValid && _foreground && _visible);
  }
  void _inputChanged() {
    if (mounted) setState(() {});
  }

  void _changed() {
    if (_input.text != controller.draft) {
      _input.value = TextEditingValue(
        text: controller.draft,
        selection: TextSelection.collapsed(offset: controller.draft.length),
      );
    }
    if (_completed && !_completionSeen) {
      _completionSeen = true;
      // One read on authoritative completion, never on each message/poll tick.
      scheduleMicrotask(_refreshRating);
    }
    final owner = controller;
    final session = owner.current?.session;
    if (session?.autoVoice == true && owner.canCompose && _visible && _foreground &&
        !_autoVoiceAttempts.contains(session!.id)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || ModalRoute.of(context)?.isCurrent == false ||
            !_current(owner) || !owner.canCompose) {
          return;
        }
        if (!_autoVoiceAttempts.add(session.id)) return;
        if (_autoVoiceAttempts.length > 64) _autoVoiceAttempts.remove(_autoVoiceAttempts.first);
        unawaited(_call(false, session.pharmacistName));
      });
    }
    if (session != null && _visible && _foreground && shouldAnnounceStart(session, DateTime.now())) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || ModalRoute.of(context)?.isCurrent == false || !_current(owner)) return;
        unawaited(announceConsultationStart(context, session, asPharmacist: false));
      });
    }
  }

  Future<void> _refreshRating({bool force = false}) async {
    if (!_completed || (_ratingBusy && !force)) return;
    final owner = controller, api = _api;
    final read = ++_ratingRead;
    final account = owner.repository.accountId;
    setState(() {
      _ratingBusy = true;
      _rated = null;
    });
    bool? result;
    try {
      final value = await api.session(owner.sessionId);
      if (value.id == owner.sessionId &&
          value.patientId == account &&
          value.pharmacistId == owner.current?.session.pharmacistId &&
          value.status == 'COMPLETED') {
        result = value.rating != null;
      }
    } catch (_) {
      /* Unknown is distinct from unrated. History stays visible. */
    }
    if (!_current(owner) || read != _ratingRead) return;
    setState(() {
      _ratingBusy = false;
      _rated = result;
    });
  }

  @override
  void initState() {
    super.initState();
    _foreground =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    _input.addListener(_inputChanged);
    controller.addListener(_changed);
    _calls = _makeCalls();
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
        oldWidget.reconnections != widget.reconnections ||
        oldWidget.api != widget.api) {
      _ratingRead++;
      _ratingBusy = false;
      _rated = null;
      _completionSeen = false;
      _ending = false;
      _ratingOpen = false;
      controller.dispose();
      _calls?.dispose();
      _calls = _makeCalls();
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
    if (!_ratingOpen) unawaited(_refreshRating(force: true));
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
    if (_foreground && _visible) unawaited(_refreshRating(force: true));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    consultationRouteObserver.unsubscribe(this);
    _calls?.dispose();
    controller.dispose();
    _input.dispose();
    super.dispose();
  }

  Future<void> _end() async {
    if (_ending || !controller.canCompose) return;
    final owner = controller;
    setState(() => _ending = true);
    try {
      final ended = await confirmEndConsultation(
        context,
        _api,
        owner.sessionId,
        isCurrent: () => _current(owner),
        canEnd: () => owner.canCompose,
      );
      if (!_current(owner) ||
          ended == null ||
          ended.id != owner.sessionId ||
          ended.patientId != owner.repository.accountId ||
          ended.pharmacistId != owner.current?.session.pharmacistId ||
          ended.status != 'COMPLETED') {
        return;
      }
      owner.markCompleted(endedAt: ended.endedAt);
      unawaited(consultationAttention.refresh());
      unawaited(owner.refresh());
      unawaited(_rate(automatic: true));
    } catch (_) {
      if (mounted && _current(owner)) snack(context, endFailed);
    } finally {
      if (_current(owner)) setState(() => _ending = false);
    }
  }

  Future<void> _call(bool video, String name) async {
    final owner = controller, api = _api;
    if (!owner.canCompose || !_destinationValid ||
        (video && owner.current?.session.videoAllowed == false)) {
      return;
    }
    await placeCall(
      context,
      backend: api,
      sessionId: owner.sessionId,
      video: video,
      peerName: name,
      peerAvatarUrl: owner.current?.session.pharmacistAvatarUrl,
      permissions: (video) async {
        final allowed =
            await (widget.callPermissions ?? requestCallPermissions)(video);
        return allowed && _current(owner) && owner.canCompose;
      },
      open: (launch) {
        if (!_current(owner) || !owner.canCompose) {
          unawaited(api.endCall(launch.info.callId).catchError((_) {}));
          return;
        }
        Navigator.of(context).push(
          ConnectedMaterialPageRoute<void>(
            offlineMessage: 'Kết nối Internet để tiếp tục cuộc gọi.',
            builder: (_) => CallScreen(launch: launch),
          ),
        );
      },
    );
  }

  Future<void> _rate({bool automatic = false}) async {
    if (!_completed || _ratingOpen || (!automatic && _rated != false)) return;
    final owner = controller;
    _ratingOpen = true;
    try {
      await Navigator.of(context).pushNamed('s35', arguments: owner.sessionId);
    } finally {
      if (_current(owner)) {
        _ratingOpen = false;
        // Refresh for true, false and null; opening S35 never means rated.
        await _refreshRating(force: true);
      }
    }
  }

  Future<void> _info(ConsultationSession session) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) {
      final ended = session.status == ConsultationStatus.completed;
      final rating = switch (_rated) {
        true => 'Đã đánh giá',
        false => 'Chưa đánh giá',
        null => 'Chưa kiểm tra được',
      };
      return ClinicalChoiceSheet(
        title: 'Thông tin phiên',
        children: [
          const SizedBox(height: 10),
          Row(children: [
            Avatar(initials(session.pharmacistName), size: 56, url: session.pharmacistAvatarUrl),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Dược sĩ tư vấn', style: serif(13, color: T.n700)),
                Text(pharmacistTitle(session.pharmacistName),
                    style: serif(18, weight: FontWeight.w700, height: 1.3)),
              ]),
            ),
          ]),
          const SizedBox(height: 16),
          microLabel('THỜI GIAN'),
          const SizedBox(height: 4),
          ConsultationFactRow('Trạng thái', ended ? 'Đã kết thúc' : 'Đang tư vấn'),
          ConsultationFactRow(
            'Bắt đầu lúc',
            session.acceptedAt == null ? 'Chưa có' : consultationTime(session.acceptedAt!),
          ),
          if (ended)
            for (final (l, v) in consultationEndFacts(session.acceptedAt, session.endedAt, _calls?.log ?? CallLog.empty))
              ConsultationFactRow(l, v),
          if (ended) ConsultationFactRow('Đánh giá', rating),
          const SizedBox(height: 16),
          microLabel('YÊU CẦU'),
          const SizedBox(height: 6),
          _opening(session),
        ],
      );
    },
  );

  Widget _opening(ConsultationSession session) => Container(
    key: const ValueKey('consultation-opening'),
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: T.surface,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Yêu cầu tư vấn của bạn', style: serif(13, color: T.n700)),
        const SizedBox(height: 2),
        Text(session.topic, style: serif(15, weight: FontWeight.w600, height: 1.4)),
        if (session.requestNote?.trim().isNotEmpty == true) ...[
          const SizedBox(height: 4),
          Text(session.requestNote!, style: serif(14, color: T.n800, height: 1.45)),
        ],
        NoteAttachments(sessionId: session.id),
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const PhosphorIcon(
              PhosphorIconsDuotone.shieldCheck,
              size: 18,
              color: T.green,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                session.status == ConsultationStatus.active
                    ? 'Dược sĩ được xem hồ sơ sức khỏe của bạn trong phiên này.'
                    : 'Quyền xem hồ sơ sức khỏe trong phiên này đã kết thúc.',
                style: serif(13, color: T.n700),
              ),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _footer(ConsultationSession session) => ConsultationEndedPanel(
    peerName: pharmacistTitle(session.pharmacistName),
    peerRole: 'Dược sĩ tư vấn',
    peerAvatarUrl: session.pharmacistAvatarUrl,
    facts: consultationEndFacts(session.acceptedAt, session.endedAt, _calls?.log ?? CallLog.empty),
    onHome: () => Navigator.of(context, rootNavigator: true).popUntil((route) => route.isFirst),
    actions: [
      if (_ratingBusy) Text('Đang kiểm tra đánh giá…', style: serif(13)),
      if (!_ratingBusy && _rated == null)
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('Chưa kiểm tra được đánh giá.', style: serif(13)),
            TextButton(
              key: const ValueKey('consultation-rating-retry'),
              onPressed: _refreshRating,
              child: const Text('Thử lại'),
            ),
          ],
        ),
      const SizedBox(height: 8),
      Row(
        children: [
          if (!_ratingBusy && _rated == false) ...[
            Expanded(
              child: FilledButton(
                key: const ValueKey('consultation-rate'),
                style: FilledButton.styleFrom(
                  backgroundColor: T.green,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(48),
                  shape: const StadiumBorder(),
                ),
                onPressed: _rate,
                child: const Text('Đánh giá'),
              ),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: OutlinedButton(
              key: const ValueKey('consultation-complaint'),
              style: OutlinedButton.styleFrom(
                foregroundColor: T.green,
                backgroundColor: T.greenTint,
                side: BorderSide.none,
                minimumSize: const Size.fromHeight(48),
                shape: const StadiumBorder(),
              ),
              onPressed: () {
                if (!_completed || controller.sessionId != session.id) return;
                Navigator.of(context).pushNamed('s42', arguments: session.id);
              },
              child: const Text('Khiếu nại'),
            ),
          ),
        ],
      ),
    ],
  );

  Widget _header(ConsultationSession? session) {
    final owner = controller;
    final active =
        _destinationValid && controller.canCompose && controller.error == null;
    final name = session == null ? 'Cuộc tư vấn' : pharmacistTitle(session.pharmacistName);
    final words = (session?.pharmacistName ?? name)
        .trim()
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .toList();
    final initials = words.isEmpty
        ? '?'
        : words
              .skip(words.length > 1 ? words.length - 2 : 0)
              .map((s) => s.characters.first)
              .join();
    final status = session == null
        ? controller.error != null || !_destinationValid
              ? 'Không thể mở phiên tư vấn'
              : 'Đang tải phiên tư vấn…'
        : controller.error != null
        ? 'Chưa cập nhật được phiên tư vấn'
        : session.status == ConsultationStatus.completed
        ? 'Đã kết thúc'
        : active
        ? 'Đang tư vấn'
        : 'Không nhận tin nhắn mới';
    final topic = session?.topic.trim() ?? '';
    // Cỡ chữ lớn: tên được hai dòng, ảnh đại diện ẩn để nhường chỗ, nút video chỉ còn icon.
    final large = MediaQuery.textScalerOf(context).scale(14) > 14 * 1.3;
    final header = Row(
        children: [
          RoundIconButton(
            PhosphorIconsRegular.arrowLeft,
            tooltip: 'Quay lại',
            onTap: () => Navigator.maybePop(context),
          ),
          const SizedBox(width: 10),
          if (!large) ...[
            Avatar(initials, size: 40, url: session?.pharmacistAvatarUrl),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: large ? 2 : 1,
                  overflow: TextOverflow.ellipsis,
                  style: serif(17, weight: FontWeight.w700, height: 1.3),
                ),
                Row(children: [
                  if (session != null) ...[
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: active ? T.green : T.n500,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Flexible(child: Text(
                    status,
                    maxLines: large ? 2 : 1,
                    overflow: TextOverflow.ellipsis,
                    style: serif(13, color: T.n700),
                  )),
                ]),
                // Chủ đề một dòng riêng, không ghép với trạng thái.
                if (topic.isNotEmpty)
                  Text(
                    'Chủ đề: $topic',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: serif(13, color: T.n700),
                  ),
              ],
            ),
          ),
          if (session != null && _destinationValid && controller.accountValid) ...[
            const SizedBox(width: 6),
            if (active)
              IconButton(
                key: const ValueKey('consultation-end'),
                tooltip: 'Kết thúc phiên',
                onPressed: _ending ? null : _end,
                style: IconButton.styleFrom(
                  fixedSize: const Size.square(48),
                  backgroundColor: T.redTint,
                  shape: const CircleBorder(),
                ),
                icon: const ConsultationExitIcon(color: T.red),
              )
            else
              IconButton(
                key: const ValueKey('consultation-info'),
                tooltip: 'Thông tin phiên',
                onPressed: () {
                  if (_current(owner) && owner.current != null) _info(owner.current!.session);
                },
                style: IconButton.styleFrom(
                  fixedSize: const Size.square(48),
                  backgroundColor: T.shell,
                  shape: const CircleBorder(),
                ),
                icon: const Icon(PhosphorIconsRegular.info, size: 22, color: T.ink),
              ),
          ],
        ],
      );
    // Gọi là thao tác người dùng chủ động chọn, nên nằm ngay dưới tên dược sĩ:
    // một nút chính "Gọi dược sĩ", video là nút viền bên cạnh.
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          if (active) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Tooltip(
                    message: 'Gọi thoại',
                    child: FilledButton.icon(
                      key: const ValueKey('consultation-voice-call'),
                      style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
                      onPressed: () => _call(false, name),
                      icon: const Icon(PhosphorIconsRegular.phoneCall, size: 18),
                      label: const Text('Gọi dược sĩ', maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                  ),
                ),
                if (session?.videoAllowed != false) ...[
                  const SizedBox(width: 8),
                  Tooltip(
                    message: 'Gọi video',
                    child: large
                        ? IconButton.outlined(
                            key: const ValueKey('consultation-video-call'),
                            style: IconButton.styleFrom(
                              minimumSize: const Size(52, 52),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(T.buttonRadius)),
                              side: const BorderSide(color: T.line),
                            ),
                            onPressed: () => _call(true, name),
                            icon: const Icon(PhosphorIconsRegular.videoCamera, size: 22),
                          )
                        : OutlinedButton.icon(
                            key: const ValueKey('consultation-video-call'),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(48, 48),
                              padding: const EdgeInsets.symmetric(horizontal: 14),
                            ),
                            onPressed: () => _call(true, name),
                            icon: const Icon(PhosphorIconsRegular.videoCamera, size: 18),
                            label: const Text('Video'),
                          ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    builder: (context, _) {
      final items = controller.items;
      final session = _destinationValid && controller.accountValid
          ? controller.current?.session
          : null;
      final prescription = _destinationValid && controller.accountValid ? widget.prescription : null;
      final conversation = Column(
        children: [
              ?widget.banner,
              if (!_destinationValid)
                const Text('Không có quyền mở cuộc tư vấn này.'),
              if (controller.loading) const LinearProgressIndicator(),
              if (controller.error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          controller.error!.message,
                          style: serif(13),
                        ),
                      ),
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
                child: ConsultationMessageList(
                  items: items,
                  peerAvatarUrl: session?.pharmacistAvatarUrl,
                  accountId: controller.repository.accountId,
                  canRetry: controller.canCompose,
                  onRetry: controller.retry,
                  now: widget.displayNow ?? DateTime.now,
                  calls: _calls?.log.calls ?? const [],
                  top: session == null
                      ? null
                      : Column(
                          children: [
                            _opening(session),
                            if (items.isEmpty)
                              Text('Chưa có tin nhắn.', style: serif(14)),
                          ],
                        ),
                ),
              ),
              if (controller.validation != null)
                Text(
                  'Nhập tin nhắn không trống, tối đa 4000 ký tự và không chứa ký tự không hợp lệ.',
                  style: const TextStyle(color: T.red),
                ),
              if (controller.peerTyping && controller.canCompose)
                ConsultationTypingIndicator(pharmacistTitle(session?.pharmacistName ?? '')),
              if (session?.status == ConsultationStatus.completed)
                _footer(session!)
              else ...[
                if (controller.draftFiles.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: ComposerAttachmentTiles(
                        files: controller.draftFiles,
                        onRemove: controller.removeFile,
                      ),
                    ),
                  ),
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                  decoration: const BoxDecoration(
                    color: T.shell,
                    borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      ConsultationComposerAttachments(
                        controller: controller,
                        enabled: _destinationValid,
                      ),
                      Expanded(
                        child: TextField(
                          key: const ValueKey('consultation-message-input'),
                          controller: _input,
                          enabled: _destinationValid && controller.canCompose,
                          onChanged: controller.setDraft,
                          minLines: 1,
                          maxLines: 5,
                          style: serif(16),
                          decoration: InputDecoration(
                            hintText: 'Nhập tin nhắn…',
                            filled: true,
                            fillColor: T.ground,
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                            enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                            disabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                            focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(24),
                                borderSide: const BorderSide(color: T.ink, width: 1.5)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      IconButton(
                        key: const ValueKey('consultation-message-send'),
                        tooltip: 'Gửi tin nhắn',
                        style: IconButton.styleFrom(
                          backgroundColor: T.green,
                          foregroundColor: Colors.white,
                          fixedSize: const Size.square(48),
                          shape: const CircleBorder(),
                          disabledBackgroundColor: T.n200,
                          disabledForegroundColor: T.n500,
                        ),
                        onPressed:
                            _destinationValid &&
                                controller.canSend &&
                                (_input.text.trim().isNotEmpty ||
                                    controller.draftFiles.isNotEmpty)
                            ? controller.send
                            : null,
                        icon: const PhosphorIcon(
                          PhosphorIconsDuotone.paperPlaneTilt,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
        ],
      );
      return Scaffold(
        backgroundColor: T.ground,
        body: SafeArea(
          child: Column(
            children: [
              _header(session),
              Expanded(
                child: prescription == null
                    ? conversation
                    : ConsultationPrescriptionTabs(chat: conversation, prescription: prescription),
              ),
            ],
          ),
        ),
      );
    },
  );
}
