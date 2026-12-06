// Group E — Consultation room (UC-PHAR-06/07 · UC 54, 55, 56, 58, 67).
import 'dart:async';
import '../tab_shell.dart';
import 'package:flutter/material.dart';
export 'drug_lookup.dart' show P23InCallDrugLookup;
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../features/consultation/call/call_engine.dart';
import '../../features/consultation/call/call_log_controller.dart';
import '../../features/consultation/call/call_models.dart';
import '../../features/consultation/call/call_screens.dart';
import '../../features/consultation/consultation_actions.dart';
import '../../features/consultation/consultation_attachments.dart';
import '../../features/consultation/consultation_attention.dart';
import '../../features/consultation/consultation_api.dart';
import '../../features/consultation/consultation_chat_controller.dart';
import '../../features/consultation/consultation_typing.dart';
import '../../features/consultation/consultation_chat_widgets.dart';
import '../../features/consultation/consultation_models.dart';
import '../../features/consultation/consultation_names.dart';
import '../../features/consultation/consultation_start_notice.dart';
import '../../features/consultation/consultation_repository.dart';
import '../../features/consultation/consultation_routing.dart';
import '../../features/consultation/consultation_runtime.dart';
import '../../features/consultation/consultation_workspace_navigation.dart';
import '../../features/orders/prescription_purchase.dart';
import '../../features/profile/profile_service.dart' show healthList, text;
import '../data/backend.dart';
import '../design.dart';
import 'prescription_purchase.dart';

String _hm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

String _initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  return (parts.length == 1 ? parts.first.characters.first : '${parts.first.characters.first}${parts.last.characters.first}')
      .toUpperCase();
}

/// 19 · Phòng tư vấn · chat — the pharmacist's workspace for one accepted consultation
/// (DFOI-29/241, UC-68): chat, EMR / medicines / note tabs, end (DFOI-49).
///
/// Chat chạy trên đúng bộ của bệnh nhân (DFOI-239/240): [ConsultationChatController] vai dược sĩ
/// qua `consultationRepository` — không có client chat thứ hai. Phiên ACTIVE nhắn được kể cả khi
/// ngoài ca trực; COMPLETED chỉ đọc. Kết thúc ca vẫn đi `ConsultationApi.end` (065).
///
/// Route argument: id phiên (p17, push CONSULT_ENDED) hoặc [ConsultationDestination] (nhận ca ở
/// p15, bấm push CONSULTATION_*). Không có thì chỉ hiện lời nhắc, không dữ liệu mẫu.
/// BR-68: text generates no payout and never enters the call queue.
class P19Chat extends StatefulWidget {
  /// RouteObserver của navigator dược sĩ (app.dart). Không có thì coi như luôn hiện.
  final RouteObserver<ModalRoute<dynamic>>? observer;
  // Cho test: mặc định là bộ chung của consultation_runtime.dart.
  final ConsultationChatRepository? repository;
  final ConsultationApi? api;
  final Stream<ConsultationPush>? pushes;
  final Stream<void>? reconnections;
  final Stream<String?>? accounts;
  final Future<bool> Function(bool video)? callPermissions;
  final PrescriptionPurchaseApi prescriptionApi;
  const P19Chat({
    super.key,
    this.observer,
    this.repository,
    this.api,
    this.pushes,
    this.reconnections,
    this.accounts,
    this.callPermissions,
    this.prescriptionApi = const PrescriptionPurchaseApi(),
  });
  @override
  State<P19Chat> createState() => _P19ChatState();
}

class _P19ChatState extends State<P19Chat> with WidgetsBindingObserver, RouteAware {
  late final _api = widget.api ?? ConsultationApi();
  final _input = TextEditingController();
  ConsultationChatController? _chat;
  CallLogController? _calls; // DFOI-367
  ConsultationDetail? _opened; // chi tiết đi kèm route (p15/push): hiện tên trong lúc tải lượt đầu
  String? _id;
  Widget? _prescription;
  bool _rxProbed = false; // đã hỏi toa của phiên khi DTO không mang prescriptionPurchaseId
  bool _denied = false; // route mang một đích không phải phòng chat của dược sĩ
  ModalRoute<dynamic>? _route;
  bool _visible = true, _foreground = true;

  @override
  void initState() {
    super.initState();
    _foreground = WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
  }

  void _start(Object? arg) {
    if (arg is ConsultationWorkspaceEntry) _prescription = arg.prescription;
    if (arg is ConsultationDestination) {
      if (arg.role != ConsultationRole.pharmacist || arg.kind != ConsultationDestinationKind.chat) {
        _denied = true;
        return;
      }
      _opened = arg.detail;
    }
    final id = workspaceSessionId(arg);
    // Không có Supabase (prototype, test dựng mọi route) thì không gọi mạng.
    if (id == null || (widget.repository == null && !Backend.ready)) return;
    _id = id;
    _chat = ConsultationChatController(
      widget.repository ?? consultationRepository,
      sessionId: id,
      role: ConsultationRole.pharmacist,
      pushes: widget.pushes ?? consultationRouter.events,
      reconnections: widget.reconnections ?? consultationReconnections,
      accounts: widget.accounts ?? consultationRouter.accounts,
      typing: widget.repository == null ? TypingLink.supabase(id, ConsultationRole.pharmacist) : null,
    )..addListener(_changed);
    if (widget.repository == null) {
      _calls = CallLogController(() => _api.callLog(id))..addListener(_changed);
    }
  }

  /// Mở / lộ lại / về foreground: tải ngay và chạy lượt 5 giây; bị che, chạy nền: dừng hết.
  void _visibility() {
    _chat?.setVisible(_visible && _foreground);
    _calls?.setVisible(_visible && _foreground);
  }

  void _changed() {
    final chat = _chat;
    if (chat != null && _input.text != chat.draft) {
      _input.value = TextEditingValue(
        text: chat.draft,
        selection: TextSelection.collapsed(offset: chat.draft.length),
      );
    }
    final session = chat?.current?.session;
    if (session != null && _visible && _foreground && shouldAnnounceStart(session, DateTime.now())) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || ModalRoute.of(context)?.isCurrent == false || _chat != chat) return;
        unawaited(announceConsultationStart(context, session, asPharmacist: true));
      });
    }
    if (session != null && chat != null) _probePrescription(chat, session);
    if (mounted) setState(() {});
  }

  /// `GET /api/v1/consultations/{id}` của BE bỏ `prescriptionPurchaseId` khỏi phiên, nên mở
  /// p19 chỉ bằng id (Ca trực "Phiên đang mở", Hàng đợi p17) không biết phiên có toa. Hỏi
  /// thẳng `prescription_purchase_for_session` một lần; có toa thì hiện tab như khi mở từ
  /// hộp toa thuốc (p59) / thông báo.
  void _probePrescription(ConsultationChatController chat, ConsultationSession session) {
    if (_rxProbed || _prescription != null || session.prescriptionPurchaseId != null) return;
    _rxProbed = true;
    final api = widget.prescriptionApi;
    () async {
      try {
        return await api.forSession(session.id);
      } catch (_) {
        return null; // không có toa hoặc chưa tải được: giữ phòng chat như cũ
      }
    }().then((request) {
      if (request == null || !mounted || _chat != chat || _prescription != null) return;
      setState(() => _prescription = PrescriptionReviewDetail(request: request, api: api));
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != _route && route != null) {
      widget.observer?.unsubscribe(this);
      if (_route == null) _start(route.settings.arguments);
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
    widget.observer?.unsubscribe(this);
    WidgetsBinding.instance.removeObserver(this);
    _calls?.dispose();
    _chat?.dispose();
    _input.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final chat = _chat;
    // Đang có lượt tải chạy thì controller xếp tin vào hàng, gửi ngay khi lượt đó xong.
    if (chat == null || !chat.canSend || (_input.text.trim().isEmpty && chat.draftFiles.isEmpty)) return;
    chat.setDraft(_input.text);
    await chat.send();
  }

  Future<void> _end() async {
    final id = _id;
    if (id == null) return;
    final ended = await confirmEndConsultation(context, _api, id);
    if (ended == null || ended.status != 'COMPLETED') return;
    // Máy chủ đã xác nhận: khoá ô nhắn ngay, rồi vẫn tải lại (lượt tải lỗi cũng không mở lại).
    _chat?.markCompleted(endedAt: ended.endedAt);
    unawaited(consultationAttention.refresh());
    unawaited(_chat?.refresh());
  }

  /// Gọi thoại / video (DFOI-56): chỉ khi phiên còn ACTIVE. Lỗi của máy chủ là snackbar, không mở p22.
  Widget _callButton(PhosphorDuotoneIconData icon, bool active, {required bool video, String? name, String? avatarUrl}) =>
      GestureDetector(
        key: ValueKey(video ? 'p19-video-call' : 'p19-voice-call'),
        onTap: !active || _id == null
            ? null
            : () => placeCall(context,
                backend: _api,
                sessionId: _id!,
                video: video,
                peerName: name ?? 'Bệnh nhân',
                peerAvatarUrl: avatarUrl,
                permissions: widget.callPermissions,
                open: (launch) => go(context, 'p22', launch)),
        child: Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: const BoxDecoration(color: T.shell, shape: BoxShape.circle),
          child: PhosphorIcon(icon, size: 20, color: active ? T.ink : T.n400),
        ),
      );

  Widget _tab(
    String label,
    String to, {
    bool showProfileIcon = false,
    bool enabled = true,
  }) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: Semantics(
      enabled: enabled,
      child: Material(
        color: enabled ? T.shell : T.n200,
        shape: const StadiumBorder(),
        child: InkWell(
          key: ValueKey('p19-shortcut-$to'),
          customBorder: const StadiumBorder(),
          onTap: enabled ? () => go(context, to, _id) : null,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.center,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (showProfileIcon) ...[
                  Icon(
                    PhosphorIconsRegular.identificationCard,
                    size: 17,
                    color: enabled ? T.primary : T.n500,
                  ),
                  const SizedBox(width: 7),
                ],
                Text(
                  label,
                  style: serif(
                    14,
                    weight: FontWeight.w600,
                    color: enabled ? T.ink : T.n500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _request(ConsultationSession s) => Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: T.surface, borderRadius: BorderRadius.circular(14)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Yêu cầu tư vấn', style: serif(13, color: T.n700)),
            const SizedBox(height: 2),
            Text(s.topic, style: serif(15, weight: FontWeight.w600, height: 1.4)),
            if ((s.requestNote ?? '').isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(s.requestNote!, style: serif(14, height: 1.45, color: T.n800)),
            ],
            NoteAttachments(sessionId: s.id),
          ],
        ),
      );

  Widget _center(String text, {VoidCallback? retry}) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(text, textAlign: TextAlign.center, style: serif(15, color: T.n700, height: 1.45)),
            if (retry != null) ...[
              const SizedBox(height: 10),
              GestureDetector(onTap: retry, child: const Chip2('Thử lại')),
            ],
          ]),
        ),
      );

  String _footer(ConsultationChatController? chat) {
    final current = chat?.current;
    if (chat == null) return 'Chưa mở phiên nào.';
    if (current == null) return chat.loading ? 'Đang tải phiên tư vấn…' : 'Chưa tải được phiên tư vấn.';
    return 'Phiên không nhận tin nhắn mới.';
  }

  @override
  Widget build(BuildContext context) {
    final chat = _chat;
    final loaded = chat?.current?.session;
    // Trạng thái chỉ lấy từ máy chủ; chi tiết đi kèm route chỉ để hiện tên trong lúc tải.
    final s = loaded ?? (chat?.accountValid == false ? null : _opened?.session);
    final active = chat?.canCompose ?? false;
    final items = chat?.items ?? const <ConsultationChatItem>[];
    final status = loaded == null
        ? ''
        : switch (loaded.status) {
            ConsultationStatus.active => 'Đang tư vấn',
            ConsultationStatus.completed =>
              'Đã kết thúc${loaded.endedAt == null ? '' : ' lúc ${_hm(loaded.endedAt!.toLocal())}'}',
            _ => 'Không nhận tin nhắn mới',
          };
    final Widget body;
    if (_denied) {
      body = _center('Không có quyền mở cuộc tư vấn này.');
    } else if (chat == null) {
      body = _center(_prescription == null
          ? 'Mở từ một ca đã nhận (Hàng đợi hoặc Yêu cầu tư vấn) để nhắn tin.'
          : 'Toa này chưa có lịch sử trò chuyện.');
    } else if (loaded == null && chat.loading) {
      body = const Center(child: CircularProgressIndicator(color: T.primary));
    } else if (loaded == null) {
      body = _center(chat.error?.message ?? ConsultationApi.busy, retry: chat.accountValid ? chat.refresh : null);
    } else {
      // Tin mới nhất luôn ở đáy, bàn phím mở lên không che nó; vạch ngày và nút về tin mới nhất.
      body = ConsultationMessageList(
        items: items,
        peerAvatarUrl: loaded.patientAvatarUrl,
        accountId: chat.repository.accountId,
        canRetry: chat.canCompose,
        onRetry: chat.retry,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
        calls: _calls?.log.calls ?? const [],
        top: _request(loaded),
      );
    }
    final prescription = chat?.accountValid == false
        ? null
        : _prescription ??
              (loaded?.prescriptionPurchaseId == null
                  ? null
                  : _SessionPrescription(
                      key: ValueKey(loaded!.id),
                      sessionId: loaded.id,
                      api: widget.prescriptionApi,
                    ));
    final conversation = Column(
      children: [
          // Lỗi khi đã có lịch sử: giữ tin trên màn, báo ở dải trên cùng.
          if (chat?.error != null && loaded != null)
            Container(
              width: double.infinity,
              color: T.redTint,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(chat!.error!.message, style: serif(14, color: T.redDeep)),
            ),
          Expanded(child: body),
          if (chat?.validation != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(chat!.validation!, style: serif(14, color: T.red)),
            ),
          if (chat?.peerTyping == true) ConsultationTypingIndicator(patientTitle(s?.patientName ?? '')),
          if (loaded?.status == ConsultationStatus.completed)
            ConsultationEndedPanel(
              peerName: patientTitle(loaded!.patientName),
              peerRole: 'Bệnh nhân',
              peerAvatarUrl: loaded.patientAvatarUrl,
              facts: consultationEndFacts(loaded.acceptedAt, loaded.endedAt, _calls?.log ?? CallLog.empty),
              onHome: () => goTab(context, 'p11'),
            )
          else
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            decoration: const BoxDecoration(
                color: T.shell, borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
            child: SafeArea(
              top: false,
              child: active
                  ? Column(mainAxisSize: MainAxisSize.min, children: [
                    if (chat!.draftFiles.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: ComposerAttachmentTiles(files: chat.draftFiles, onRemove: chat.removeFile),
                        ),
                      ),
                    Row(children: [
                      ConsultationComposerAttachments(controller: chat, enabled: true),
                      Expanded(
                        child: TextField(
                          key: const ValueKey('consultation-message-input'),
                          controller: _input,
                          onChanged: chat.setDraft,
                          minLines: 1,
                          maxLines: 4,
                          maxLength: 4000,
                          textInputAction: TextInputAction.send,
                          onEditingComplete: () {}, // giữ bàn phím mở sau khi gửi
                          onSubmitted: (_) => _send(),
                          style: serif(16),
                          decoration: InputDecoration(
                              hintText: 'Nhập câu trả lời…',
                              counterText: '',
                              hintStyle: serif(16, color: T.n600),
                              filled: true,
                              fillColor: T.ground,
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                              border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                              enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                              focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(24),
                                  borderSide: const BorderSide(color: T.ink, width: 1.5))),
                        ),
                      ),
                      const SizedBox(width: 10),
                      ValueListenableBuilder<TextEditingValue>(
                        valueListenable: _input,
                        builder: (context, value, _) {
                          final canSend =
                              chat.canSend && (value.text.trim().isNotEmpty || chat.draftFiles.isNotEmpty);
                          return Semantics(
                            label: 'Gửi tin nhắn',
                            button: true,
                            enabled: canSend,
                            child: GestureDetector(
                              key: const ValueKey('consultation-message-send'),
                              onTap: canSend ? _send : null,
                              child: Container(
                                width: 48,
                                height: 48,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                    color: canSend ? T.primary : T.n200, shape: BoxShape.circle),
                                child: PhosphorIcon(PhosphorIconsDuotone.paperPlaneRight,
                                    size: 20, color: canSend ? T.shell : T.n500),
                              ),
                            ),
                          );
                        },
                      ),
                    ]),
                  ])
                  : Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Text(_footer(chat), style: serif(15, color: T.n700)),
                    ),
            ),
          ),
      ],
    );
    return Scaffold(
      backgroundColor: T.ground,
      body: Column(
        children: [
          Container(
            color: T.ground,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const StatusBar(dark: false),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                  child: Row(
                    children: [
                      RoundIconButton(PhosphorIconsRegular.arrowLeft,
                          tooltip: 'Quay lại',
                          onTap: () {
                            final navigator = Navigator.of(context);
                            if (prescription != null && navigator.canPop()) {
                              navigator.maybePop();
                            } else {
                              back(context);
                            }
                          }),
                      const SizedBox(width: 10),
                      Avatar(_initials(s?.patientName ?? ''), url: s?.patientAvatarUrl, size: 40),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(s?.patientName ?? '',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: serif(17, weight: FontWeight.w700, height: 1.3)),
                            Row(children: [
                              if (status.isNotEmpty) ...[
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                      color: active ? T.green : T.n500, shape: BoxShape.circle),
                                ),
                                const SizedBox(width: 6),
                              ],
                              Flexible(
                                child: Text(status,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: serif(13, color: T.n700)),
                              ),
                            ]),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      _callButton(PhosphorIconsDuotone.phone, active, video: false, name: s?.patientName, avatarUrl: s?.patientAvatarUrl),
                      if (s?.videoAllowed != false) ...[
                        const SizedBox(width: 6),
                        _callButton(PhosphorIconsDuotone.videoCamera, active, video: true, name: s?.patientName, avatarUrl: s?.patientAvatarUrl),
                      ],
                      if (active) ...[
                        const SizedBox(width: 6),
                        IconButton(
                          key: const ValueKey('p19-end-consultation'),
                          tooltip: 'Kết thúc ca',
                          onPressed: _end,
                          constraints: const BoxConstraints.tightFor(width: 44, height: 44),
                          padding: EdgeInsets.zero,
                          style: IconButton.styleFrom(
                            fixedSize: const Size.square(44),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            backgroundColor: T.redTint,
                            shape: const CircleBorder(),
                          ),
                          icon: const ConsultationExitIcon(color: T.red),
                        ),
                      ],
                    ],
                  ),
                ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(16, 0, 8, 10),
                  child: Row(
                    children: [
                      _tab(
                        'Hồ sơ bệnh nhân',
                        'p20',
                        showProfileIcon: true,
                        enabled: active && _id != null,
                      ),
                      _tab('Thuốc đang dùng', 'p21', enabled: active && _id != null),
                      // Lịch sử (phiên đã kết thúc): không tra dược thư (phản hồi 04/12).
                      if (loaded?.status != ConsultationStatus.completed) _tab('Tra dược thư', 'p23'),
                      _tab('Ghi chú', 'p24'),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(child: prescription == null
              ? conversation
              : ConsultationPrescriptionTabs(chat: conversation, prescription: prescription)),
        ],
      ),
    );
  }
}

typedef EmrLoader = Future<Map<String, dynamic>> Function(String sessionId);

class _SessionPrescription extends StatefulWidget {
  const _SessionPrescription({
    super.key,
    required this.sessionId,
    required this.api,
  });

  final String sessionId;
  final PrescriptionPurchaseApi api;

  @override
  State<_SessionPrescription> createState() => _SessionPrescriptionState();
}

class _SessionPrescriptionState extends State<_SessionPrescription> {
  late var _request = widget.api.forSession(widget.sessionId);

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _request,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      if (snapshot.data case final request?) {
        return PrescriptionReviewDetail(request: request, api: widget.api);
      }
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                snapshot.hasError
                    ? 'Chưa tải được toa thuốc.'
                    : 'Toa thuốc không còn thuộc phiên này.',
                textAlign: TextAlign.center,
                style: serif(15, color: T.n700),
              ),
              if (snapshot.hasError)
                TextButton(
                  onPressed: () {
                    final request = widget.api.forSession(widget.sessionId);
                    setState(() {
                      _request = request;
                    });
                  },
                  child: const Text('Tải lại toa thuốc'),
                ),
            ],
          ),
        ),
      );
    },
  );
}

Future<Map<String, dynamic>> _defaultEmr(String sessionId) => ConsultationApi().emr(sessionId);

/// Mở p20/p21 từ một phiên thật (route argument là id phiên): tải hồ sơ thật một lần; không có id
/// (prototype tap-through) thì vẫn là dữ liệu mẫu. 403 = hết quyền xem (DFOI-28 AC3).
class _EmrGate extends StatefulWidget {
  final String sessionId;
  final EmrLoader load;
  final Widget Function(Map<String, dynamic> emr) builder;
  const _EmrGate({required this.sessionId, required this.load, required this.builder});
  @override
  State<_EmrGate> createState() => _EmrGateState();
}

class _EmrGateState extends State<_EmrGate> {
  late Future<Map<String, dynamic>> _f = widget.load(widget.sessionId);

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>>(
        future: _f,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()));
          }
          final err = snap.error;
          if (err != null) {
            final terminal = err is ConsultationException && const {401, 403, 404}.contains(err.status);
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(err is ConsultationException ? err.message : ConsultationApi.busy,
                  style: serif(14, color: terminal ? T.n700 : T.red, height: 1.45)),
              if (!terminal) ...[
                const SizedBox(height: 12),
                Btn('Thử lại', pad: 12, size: 13, onTap: () {
                  final next = widget.load(widget.sessionId);
                  setState(() {
                    _f = next;
                  });
                }),
              ],
            ]);
          }
          return widget.builder(snap.data ?? const {});
        },
      );
}

String _vnTime(Object? v) {
  final d = v is String ? DateTime.tryParse(v)?.toLocal() : null;
  if (d == null) return '';
  String p(int n) => n.toString().padLeft(2, '0');
  return '${p(d.hour)}:${p(d.minute)} ${p(d.day)}/${p(d.month)}/${d.year}';
}

String _gender(String? g) => switch (g?.toLowerCase()) {
      'male' => 'Nam',
      'female' => 'Nữ',
      'other' => 'Khác',
      _ => g ?? '',
    };

String _num(Object? n) => n is num ? (n == n.roundToDouble() ? n.toInt().toString() : n.toString()) : '$n';

const _noData = 'Chưa có dữ liệu';
Widget _empty() => Text(_noData, style: serif(15, color: T.n700));

/// Dòng nhắc quyền xem (DFOI-28 AC3) trên đầu hồ sơ.
Widget _accessNote() => Row(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    const Icon(PhosphorIconsRegular.lockSimple, size: 18, color: T.n700),
    const SizedBox(width: 8),
    Expanded(
      child: Text(
        'Chỉ xem được khi phiên đang mở. Mỗi lần mở đều được ghi nhật ký.',
        style: serif(13, color: T.n700, height: 1.4),
      ),
    ),
  ],
);

/// Thẻ đầu hồ sơ: chữ tắt, tên, giới · tuổi · nhóm máu.
Widget _patientCard(
  String initials,
  String name,
  List<String> details, {
  String? avatarUrl,
}) => ShellCard(
  radius: 28,
  padding: const EdgeInsets.all(20),
  child: Row(
    children: [
      Avatar(initials, size: 56, url: avatarUrl),
      const SizedBox(width: 14),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(name, style: serif(20, weight: FontWeight.w700, height: 1.3)),
            const SizedBox(height: 6),
            if (details.isEmpty)
              _empty()
            else
              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  for (final value in details)
                    Text(value, style: serif(13, color: T.n700, height: 1.4)),
                ],
              ),
          ],
        ),
      ),
    ],
  ),
);

/// Một khối trắng có tiêu đề 17/600.
Widget _block(
  String title,
  List<Widget> children, {
  Color titleColor = T.ink,
}) => ShellCard(
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: serif(
          17,
          weight: FontWeight.w600,
          color: titleColor,
          height: 1.4,
        ),
      ),
      const SizedBox(height: 8),
      ...children,
    ],
  ),
);

/// 20 · EMR · hồ sơ bệnh nhân — read-only, scoped to the active session only
/// (UC 71, BR-34: access is revoked when the session ends).
class P20PatientRecord extends StatelessWidget {
  /// Thay được trong test; mặc định gọi BE (`ConsultationApi.emr`).
  final EmrLoader loadEmr;
  const P20PatientRecord({super.key, this.loadEmr = _defaultEmr});

  Widget _sample() => gap(14, [
    Text('Hồ sơ minh họa', style: serif(13, color: T.n700)),
    _patientCard('NL', 'Nguyễn Thị Lan', const ['Nữ', '68 tuổi', 'O+']),
    cellGrid([
      statCell(
        'Huyết áp',
        '148/92',
        sub: '3 ngày trước',
        subColor: T.redDeep,
        valueSize: 19,
      ),
      statCell('HbA1c', '7.4', unit: '%', sub: 'Tháng 6', valueSize: 19),
      statCell('eGFR', '62', sub: 'Giảm nhẹ', valueSize: 19),
    ]),
    _block('Dị ứng · phải kiểm tra trước khi khuyên', titleColor: T.redDeep, [
      chips(const [
        Chip2('Penicillin · Cao', bg: T.redTint, fg: T.redDeep),
        Chip2('Aspirin · Trung bình', bg: T.redTint, fg: T.redDeep),
        Chip2('Tôm cua · Cao', bg: T.redTint, fg: T.redDeep),
      ]),
    ]),
    Column(
      children: [
        const SectionHead('Bệnh lý nền'),
        KV(
          'Đái tháo đường type 2',
          Text('Từ 2016', style: serif(14, color: T.n700)),
          kColor: T.ink,
        ),
        KV(
          'Tăng huyết áp độ 1',
          Text('Từ 2021', style: serif(14, color: T.n700)),
          kColor: T.ink,
        ),
        KV(
          'Suy thận mạn giai đoạn 2',
          Text('Từ 2024', style: serif(14, color: T.n700)),
          kColor: T.ink,
        ),
      ],
    ),
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHead('Tuân thủ 30 ngày'),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 11),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              RichText(
                text: TextSpan(
                  text: '86',
                  style: serif(
                    32,
                    weight: FontWeight.w600,
                    height: 1,
                    color: T.primary,
                  ),
                  children: [
                    TextSpan(
                      text: '%',
                      style: serif(
                        14,
                        weight: FontWeight.w600,
                        color: T.primary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Bỏ 12 liều, hầu hết là liều tối của Metformin.',
                  style: serif(12.5, height: 1.45, color: T.n700),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  ]);

  Widget _real(Map<String, dynamic> emr) {
    final pt = (emr['patient'] as Map?)?.cast<String, dynamic>() ?? const {};
    final dob = pt['date_of_birth'] is String
        ? DateTime.tryParse(pt['date_of_birth'] as String)
        : null;
    String? age;
    if (dob != null) {
      final n = DateTime.now();
      final months =
          (n.year - dob.year) * 12 +
          n.month -
          dob.month -
          (n.day >= dob.day ? 0 : 1);
      if (months >= 24) {
        age = '${months ~/ 12} tuổi';
      } else if (months >= 0) {
        age = '$months tháng';
      }
    }
    final name = text(pt['full_name']) ?? 'Bệnh nhân';
    final body = [
      if (text(pt['gender']) != null) _gender(text(pt['gender'])),
      age,
    ].whereType<String>().toList();
    final allergies = healthList(emr, 'allergies').toSet().toList();
    final chronic = healthList(emr, 'chronic_conditions').toSet().toList();
    final vitals = [
      for (final v
          in (emr['vitals'] is List ? emr['vitals'] as List : const []))
        if (v is Map) v.cast<String, dynamic>(),
    ];
    return gap(14, [
      _patientCard(
        _initials(name),
        name,
        body,
        avatarUrl: text(pt['avatar_url']),
      ),
      _block('Chỉ số cơ bản', [
        if (text(pt['blood_type']) case final bloodType?)
          _metric('Nhóm máu', bloodType),
        if (pt['height_cm'] case final height?)
          _metric('Chiều cao', '${_num(height)} cm'),
        if (pt['weight_kg'] case final weight?)
          _metric('Cân nặng', '${_num(weight)} kg'),
        if (vitals.isEmpty &&
            text(pt['blood_type']) == null &&
            pt['height_cm'] == null &&
            pt['weight_kg'] == null)
          _empty(),
        for (final vital in vitals) _vital(vital),
      ]),
      ShellCard(
        color: allergies.isEmpty ? T.shell : T.redTint,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  PhosphorIconsRegular.warningCircle,
                  size: 21,
                  color: allergies.isEmpty ? T.n700 : T.redDeep,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Dị ứng',
                    style: serif(
                      17,
                      weight: FontWeight.w700,
                      color: allergies.isEmpty ? T.ink : T.redDeep,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (allergies.isEmpty)
              _empty()
            else
              for (final allergy in allergies)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text(
                    allergy,
                    style: serif(15, height: 1.45, color: T.redDeep),
                  ),
                ),
          ],
        ),
      ),
      _block('Bệnh lý nền', [
        if (chronic.isEmpty)
          _empty()
        else
          for (final condition in chronic)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(condition, style: serif(15, height: 1.45)),
            ),
      ]),
      _accessNote(),
    ]);
  }

  Widget _metric(String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Text(label, style: serif(14, color: T.n700)),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(value, style: serif(15, weight: FontWeight.w700)),
        ),
      ],
    ),
  );

  static const _contexts = {
    'fasting': 'Lúc đói',
    'two_hours_after_meal': 'Sau ăn 2 giờ',
    'random': 'Ngẫu nhiên',
  };

  Widget _vital(Map<String, dynamic> v) {
    final bp = v['metric_type'] == 'blood_pressure';
    final value = bp
        ? (v['systolic'] != null && v['diastolic'] != null
              ? '${_num(v['systolic'])}/${_num(v['diastolic'])} mmHg'
              : _noData)
        : (v['glucose_value'] != null
              ? '${_num(v['glucose_value'])} mmol/L'
              : _noData);
    final extra = [
      if (bp && v['heart_rate'] != null)
        'Nhịp tim ${_num(v['heart_rate'])} bpm',
      if (!bp && text(v['glucose_context']) != null)
        _contexts[v['glucose_context']] ?? '${v['glucose_context']}',
      if (!bp && v['insulin_units'] != null)
        'Insulin ${_num(v['insulin_units'])} đơn vị',
      _vnTime(v['measured_at']),
    ].where((e) => e.isNotEmpty).toList();
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: T.n200)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            bp
                ? 'Huyết áp'
                : (v['metric_type'] == 'blood_glucose'
                      ? 'Đường huyết'
                      : '${v['metric_type']}'),
            style: serif(13, color: T.n700),
          ),
          const SizedBox(height: 2),
          Text(value, style: serif(20, weight: FontWeight.w700)),
          if (extra.isNotEmpty) ...[
            const SizedBox(height: 5),
            Wrap(
              spacing: 12,
              runSpacing: 3,
              children: [
                for (final detail in extra)
                  Text(detail, style: serif(13, color: T.n700, height: 1.4)),
              ],
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final arg = ModalRoute.of(context)?.settings.arguments;
    final sid = arg is String ? arg : null;
    return PScreen(
      top: PharmTopBar(
        kicker: 'EMR · UC-PHAR-06',
        title: 'Hồ sơ bệnh nhân',
        back: true,
        onBack: () => back(context),
        trailing: 'Chỉ đọc',
      ),
      body: sid == null
          ? _sample()
          : _EmrGate(sessionId: sid, load: loadEmr, builder: _real),
      footer: Btn(
        sid == null ? 'Xem 4 thuốc đang dùng' : 'Xem thuốc đang dùng',
        onTap: () => go(context, 'p21', sid),
      ),
    );
  }
}

/// 21 · Danh sách thuốc bệnh nhân đã ghi nhận trong hồ sơ.
class P21CurrentMeds extends StatelessWidget {
  final EmrLoader loadEmr;
  const P21CurrentMeds({super.key, this.loadEmr = _defaultEmr});

  static const _sampleMeds = [
    _CurrentMedication(
      'Amlodipin 5 mg',
      dose: '1 viên',
      schedule: 'Buổi sáng',
      instructions: 'Sau ăn',
    ),
    _CurrentMedication(
      'Metformin 850 mg',
      dose: '2 viên',
      schedule: 'Buổi sáng và buổi tối',
      instructions: 'Sau ăn',
    ),
    _CurrentMedication(
      'Aspirin 81 mg',
      dose: '1 viên',
      schedule: 'Buổi sáng',
      instructions: 'Sau ăn',
    ),
    _CurrentMedication(
      'Atorvastatin 20 mg',
      dose: '1 viên',
      schedule: 'Buổi tối',
    ),
  ];

  Widget _real(Map<String, dynamic> emr) {
    final rows = emr['medications'];
    final medications = [
      if (rows is List)
        for (final row in rows)
          if (row is Map)
            _CurrentMedication(
              text(row['name']) ?? 'Thuốc',
              dose: _displayDose(row['dosage'], text(row['instructions'])),
              schedule: row['times'] is List
                  ? text(
                      (row['times'] as List)
                          .whereType<String>()
                          .where((time) => time.trim().isNotEmpty)
                          .join(', '),
                    )
                  : null,
              instructions: text(row['instructions']),
            ),
    ];
    return _medications(medications);
  }

  static String? _displayDose(Object? value, String? instructions) {
    final dose = text(value) ?? (value is num ? value.toString() : null);
    if (dose == null || num.tryParse(dose.replaceAll(',', '.')) == null) {
      return dose;
    }
    if (dose == '1' && instructions?.startsWith('Thêm tự động từ đơn ') == true) {
      return 'Chưa thiết lập liều dùng';
    }
    return 'Liều ghi nhận: $dose (chưa có đơn vị)';
  }

  Widget _medications(
    List<_CurrentMedication> medications, {
    bool sample = false,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (sample || medications.isNotEmpty) ...[
        Text(
          sample
              ? 'Danh sách minh họa'
              : '${medications.length} thuốc trong hồ sơ',
          style: serif(14, color: T.n700),
        ),
        const SizedBox(height: 10),
      ],
      if (medications.isEmpty)
        ShellCard(child: _empty())
      else
        DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            border: Border.all(color: T.n200),
            borderRadius: BorderRadius.circular(16),
          ),
          child: ShellCard(
            radius: 16,
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (index, medication) in medications.indexed) ...[
                  if (index > 0)
                    const Divider(
                      height: 1,
                      indent: 16,
                      endIndent: 16,
                      color: T.n200,
                    ),
                  medication,
                ],
              ],
            ),
          ),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final arg = ModalRoute.of(context)?.settings.arguments;
    final sessionId = arg is String ? arg : null;

    return PScreen(
      top: PharmTopBar(
        kicker: '',
        title: 'Thuốc đang dùng',
        back: true,
        action: IconButton(
          tooltip: 'Tra dược thư',
          icon: const Icon(PhosphorIconsRegular.magnifyingGlass),
          onPressed: () => go(context, 'p23'),
        ),
      ),
      body: sessionId == null
          ? _medications(_sampleMeds, sample: true)
          : _EmrGate(sessionId: sessionId, load: loadEmr, builder: _real),
      footer: sessionId == null
          ? null
          : Btn.outline(
              'Ghi chú phiên',
              icon: PhosphorIconsRegular.note,
              onTap: () => go(context, 'p24', sessionId),
            ),
    );
  }
}

class _CurrentMedication extends StatelessWidget {
  const _CurrentMedication(
    this.name, {
    this.dose,
    this.schedule,
    this.instructions,
  });
  final String name;
  final String? dose, schedule, instructions;

  @override
  Widget build(BuildContext context) {
    final title = Text(
      name,
      style: serif(16, weight: FontWeight.w700, height: 1.35),
    );
    final dosage = dose;
    final subtitle = dosage == null
        ? null
        : Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(dosage, style: serif(14, color: T.n700, height: 1.4)),
          );
    final timing = schedule;
    final directions = instructions;
    const padding = EdgeInsets.symmetric(horizontal: 16, vertical: 6);

    if (timing == null && directions == null) {
      return ListTile(
        title: title,
        subtitle: subtitle,
        contentPadding: padding,
      );
    }

    return ExpansionTile(
      title: title,
      subtitle: subtitle,
      tilePadding: padding,
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      shape: const Border(),
      collapsedShape: const Border(),
      children: [
        const Divider(height: 1, color: T.n200),
        if (timing != null) _detail('Giờ uống', timing),
        if (directions != null) _detail('Hướng dẫn', directions),
      ],
    );
  }

  Widget _detail(String label, String value) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: serif(13, color: T.n700, height: 1.3)),
        const SizedBox(height: 3),
        Text(value, style: serif(14, height: 1.45)),
      ],
    ),
  );
}

/// Bảng màu + PhosphorIcon của chế độ dược sĩ cho màn cuộc gọi dùng chung (call_screens.dart).
const pharmacistCallStyle = CallStyle(
  background: T.videoInk,
  panel: Color(0x29F3F2F2),
  text: T.onInk,
  muted: T.onInk60,
  danger: T.red,
  accept: T.primary,
  icon: _phosphorCallIcon,
);

Widget _phosphorCallIcon(CallIcon icon, Color color, double size) => PhosphorIcon(
      switch (icon) {
        CallIcon.mic => PhosphorIconsDuotone.microphone,
        CallIcon.micOff => PhosphorIconsDuotone.microphoneSlash,
        CallIcon.speaker => PhosphorIconsDuotone.speakerHigh,
        CallIcon.speakerOff => PhosphorIconsDuotone.ear,
        CallIcon.camera => PhosphorIconsDuotone.videoCamera,
        CallIcon.cameraOff => PhosphorIconsDuotone.videoCameraSlash,
        CallIcon.voiceOnly => PhosphorIconsDuotone.phoneCall,
        CallIcon.hangUp => PhosphorIconsDuotone.phoneX,
        CallIcon.accept || CallIcon.phone => PhosphorIconsDuotone.phone,
        CallIcon.video => PhosphorIconsDuotone.videoCamera,
      },
      color: color,
      size: size,
    );

/// 22 · Cuộc gọi thoại/video (UC 70, DFOI-56/256). Route argument:
/// - [CallLaunch]: đang gọi (p19 bấm gọi, hoặc vừa nghe máy);
/// - [IncomingCall]: cuộc gọi đến (push INCOMING_CALL), nghe máy thì thay bằng chính p22;
/// - id phiên / không gì: chưa có cuộc gọi, chỉ còn các nút sang hồ sơ.
/// Đồng hồ chỉ để xem; tiền của dược sĩ tính từ callback của ZegoCloud ở máy chủ (061/072).
class P22VideoCall extends StatelessWidget {
  // Cho test: mặc định là ConsultationApi và ZegoCallEngine.
  final CallBackend? backend;
  final CallEngine? engine;
  final Future<bool> Function(bool video)? permissions;
  const P22VideoCall({super.key, this.backend, this.engine, this.permissions});

  /// Ghi chú và hồ sơ bệnh nhân của đúng phiên đang gọi, mở đè lên cuộc gọi.
  List<Widget> _extras(BuildContext context, String? sessionId) => [
        callControl(pharmacistCallStyle, CallIcon.phone, 'Ghi chú', () => go(context, 'p24', sessionId),
            child: const PhosphorIcon(PhosphorIconsDuotone.notePencil, size: 22, color: T.onInk)),
        callControl(pharmacistCallStyle, CallIcon.phone, 'Hồ sơ bệnh nhân', () => go(context, 'p20', sessionId),
            child: const PhosphorIcon(PhosphorIconsDuotone.firstAidKit, size: 22, color: T.onInk)),
      ];

  @override
  Widget build(BuildContext context) {
    final arg = ModalRoute.of(context)?.settings.arguments;
    if (arg is CallLaunch) {
      return CallScreen(
        launch: arg,
        style: pharmacistCallStyle,
        backend: backend,
        engine: engine,
        extraControls: (context) => _extras(context, arg.info.sessionId),
      );
    }
    if (arg is IncomingCall) {
      return IncomingCallScreen(
        call: arg,
        style: pharmacistCallStyle,
        backend: backend,
        permissions: permissions,
        openCall: (context, launch) => Navigator.of(context).pushReplacementNamed('p22', arguments: launch),
      );
    }
    return Scaffold(
      backgroundColor: T.videoInk,
      body: SafeArea(
        child: Column(children: [
          const Spacer(),
          Text('Không có cuộc gọi nào đang diễn ra.', style: serif(14, color: T.onInk60)),
          const Spacer(),
          Padding(
            padding: const EdgeInsets.only(bottom: 20),
            child: Wrap(spacing: 14, children: [
              ..._extras(context, arg is String ? arg : null),
              callControl(pharmacistCallStyle, CallIcon.hangUp, 'Quay lại', () => back(context), fill: T.red),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// Ca đang tư vấn của dược sĩ — đầu tab Hàng đợi (p17). Mở lại app vẫn vào lại được phiên ACTIVE
/// (DFOI-29 AC5). Không có Supabase (prototype, test dựng màn) thì không hiện gì.
class ActiveConsultations extends StatefulWidget {
  /// Hiện khi không có ca nào; null thì không hiện gì.
  final String? emptyText;
  const ActiveConsultations({super.key, this.emptyText});
  @override
  State<ActiveConsultations> createState() => ActiveConsultationsState();
}

class ActiveConsultationsState extends State<ActiveConsultations> {
  Future<void> refresh() => _load();
  final _api = ConsultationApi();
  List<ConsultSession> _sessions = const [];
  String? _error;
  Timer? _timer;
  bool _tabActive = true, _reading = false;
  Completer<void>? _readDone;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final active = PharmacistTabActivity.of(context) ?? true;
    if (_tabActive == active) return;
    _tabActive = active;
    _timer?.cancel();
    if (active && Backend.ready) {
      _load();
      _timer = Timer.periodic(const Duration(seconds: 5), (_) => _load());
    }
  }

  @override
  void initState() {
    super.initState();
    if (!Backend.ready) return;
    _load();
    // Ca vừa nhận ở p15 hoặc vừa kết thúc ở phía bệnh nhân hiện ra mà không cần mở lại tab.
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    if (_reading) return _readDone?.future;
    if (!_tabActive || !Backend.ready) return;
    _reading = true;
    final done = _readDone = Completer<void>();
    try {
      final s = await _api.mine('ACTIVE');
      if (mounted) {
        setState(() {
          _sessions = s;
          _error = null;
        });
      }
    } on ConsultationException catch (e) {
      if (mounted && _sessions.isEmpty) setState(() => _error = e.message);
    } finally {
      _reading = false;
      _readDone = null;
      done.complete();
    }
  }

  Future<void> _open(ConsultSession s) async {
    // p19 của phiên này đang mở (dưới màn khác) thì lộ lại, không đẩy bản thứ hai.
    await openPharmacistWorkspace(Navigator.of(context), s.id, routes: pharmacistWorkspaceRoutes);
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return ShellCard(
        color: T.ground,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: PharmLinkRow(
          icon: PhosphorIconsRegular.arrowClockwise,
          title: 'Chưa tải được ca đang tư vấn',
          subtitle: 'Chạm để thử lại',
          onTap: _load,
        ),
      );
    }
    if (_sessions.isEmpty) {
      final empty = widget.emptyText;
      return empty == null || !Backend.ready
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(empty, style: serif(14, color: T.n700)),
            );
    }
    return ShellCard(
      color: T.ground,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Column(
        children: [
          for (final (index, session) in _sessions.indexed) ...[
            if (index > 0) const Divider(height: 1, color: T.n200),
            Material(
              color: Colors.transparent,
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                minVerticalPadding: 10,
                horizontalTitleGap: 12,
                leading: ExcludeSemantics(
                  child: Avatar(_initials(session.patientName), url: session.patientAvatarUrl, size: 40),
                ),
                title: Text(session.patientName,
                    style: serif(15, weight: FontWeight.w600, height: 1.35)),
                subtitle: Text(session.topic, style: serif(13, color: T.n700, height: 1.4)),
                trailing: ConsultationUnreadIcon(
                  controller: consultationAttention,
                  sessionId: session.id,
                  child: const PhosphorIcon(
                    PhosphorIconsRegular.chatCircleText,
                    size: 22,
                    color: T.primary,
                  ),
                ),
                onTap: () => _open(session),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
