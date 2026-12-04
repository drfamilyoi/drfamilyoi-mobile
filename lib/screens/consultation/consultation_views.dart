import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/network/page_connection.dart';
import '../../features/consultation/consultation_attachments.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../features/consultation/consultation_account_scope.dart';
import '../../features/consultation/consultation_controller.dart';
import '../../features/consultation/consultation_checkout_api.dart';
import '../../features/consultation/consultation_eligibility.dart';
import '../../features/consultation/consultation_models.dart';
import '../../features/consultation/consultation_names.dart';
import '../../features/consultation/consultation_repository.dart';
import '../../features/consultation/consultation_routing.dart';
import '../../features/consultation/consultation_runtime.dart';
import '../../prototype/design.dart';
import 'booking_views.dart' show BookingPharmacist;
import 'consultation_chat_view.dart' show PatientConsultationChatView;
import 'consultation_recovery.dart';
export 'consultation_hub.dart';
export 'consultation_recovery.dart' show ConsultationRecoveryOwner;

const consultationRequestRoute = 'patient.consultationRequest';
const consultationChatRoute = 'patient.consultationChat';

/// Opens the same consultation workspace for medicine orders and prescriptions.
Future<void> openPatientConsultationChat(
  BuildContext context,
  String sessionId, {
  Widget? banner,
  Widget? prescription,
}) async {
  final detail = await consultationRepository.detail(sessionId);
  if (!context.mounted) return;
  final destination = ConsultationDestination(
    ConsultationRole.patient, ConsultationDestinationKind.chat, detail,
  );
  await Navigator.of(context).push(MaterialPageRoute<void>(
    settings: RouteSettings(name: consultationChatRoute, arguments: destination),
    builder: (_) => PatientConsultationChatView(
      destination: destination, banner: banner, prescription: prescription,
    ),
  ));
}


class ConsultationRequestView extends StatefulWidget {
  final String sessionId;
  final ConsultationRepository? repository;
  final Stream<ConsultationPush>? pushes;
  final Future<bool> Function(ConsultationDestination)? onChat;
  final Duration Function()? elapsedNow;
  final ConsultationEligibilityReader? eligibility;
  final ConsultationRecoveryOwner? recoveryOwner;

  /// Chỉ test truyền vào (DFOI-308): đi tới luồng khôi phục → thanh toán.
  final ConsultationCheckoutApi? checkout;
  const ConsultationRequestView({
    super.key,
    required this.sessionId,
    this.repository,
    this.pushes,
    this.onChat,
    this.elapsedNow,
    this.eligibility,
    this.recoveryOwner,
    this.checkout,
  });
  @override
  State<ConsultationRequestView> createState() => _RequestState();
}

class _RequestState extends State<ConsultationRequestView>
    with
        WidgetsBindingObserver,
        ConsultationAccountScope<ConsultationRequestView>
    implements RouteAware {
  ConsultationRepository get repository =>
      widget.repository ?? consultationRepository;
  @override
  String? get currentAccountId => repository.accountId;
  late final controller = ConsultationController(
    repository,
    sessionId: widget.sessionId,
    elapsedNow: widget.elapsedNow,
    pushes: widget.pushes ?? consultationRouter.events,
    reconnections: widget.repository == null ? consultationReconnections : null,
    accounts: widget.repository == null ? consultationRouter.accounts : null,
  );
  late final recovery =
      widget.recoveryOwner ??
      ConsultationRecoveryOwner(
        ConsultationController(
          repository,
          pushes: widget.pushes ?? consultationRouter.events,
          reconnections: widget.repository == null
              ? consultationReconnections
              : null,
          accounts: widget.repository == null
              ? consultationRouter.accounts
              : null,
        ),
        ownsController: true,
      );
  Timer? _ticker;
  ModalRoute<dynamic>? _route;
  DialogRoute<bool>? _dialog;
  bool _foreground = true, _routeVisible = true, _visible = false;
  bool _zeroRead = false,
      _confirming = false,
      _opening = false,
      _recovering = false,
      _autoScheduled = false;
  String? _opened, _autoAttempt, _openError;

  @override
  void initState() {
    super.initState();
    recovery.retain();
    controller.addListener(_changed);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void accountChanged() {
    recovery.clearDrafts();
    _ticker?.cancel();
    controller.setVisible(false);
    _closeDialog();
    setState(() {});
  }

  void _closeDialog() {
    final dialog = _dialog;
    if (dialog != null && dialog.isActive) {
      dialog.navigator?.removeRoute(dialog);
    }
    _dialog = null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != _route && route != null) {
      consultationRouteObserver.unsubscribe(this);
      _route = route;
      _routeVisible = route.isCurrent;
      consultationRouteObserver.subscribe(this, route);
    }
    _visibility();
  }

  void _visibility() {
    final visible = _foreground && _routeVisible && controller.validAccount;
    if (visible == _visible) return;
    _visible = visible;
    _ticker?.cancel();
    _ticker = null;
    syncAccount();
    controller.setVisible(visible);
    if (visible) {
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        syncAccount();
        if (!mounted || !controller.validAccount) return;
        _checkZero();
        setState(() {});
      });
    }
  }

  @override
  void didPush() {
    _routeVisible = true;
    _visibility();
  }

  @override
  void didPopNext() {
    _routeVisible = true;
    _visibility();
  }

  @override
  void didPushNext() {
    _routeVisible = false;
    _visibility();
  }

  @override
  void didPop() {
    _routeVisible = false;
    _visibility();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _visibility();
  }

  int get _remaining {
    final s = controller.current?.session;
    final now = controller.serverTimeFor(widget.sessionId);
    if (s == null || now == null) return 0;
    final ms = s.expiresAt.difference(now).inMilliseconds;
    return ms <= 0 ? 0 : (ms / 1000).ceil();
  }

  void _checkZero() {
    if (!_visible ||
        controller.reading ||
        !controller.lastReadSucceeded ||
        controller.current?.session.status != ConsultationStatus.pending) {
      return;
    }
    if (_remaining > 0) {
      _zeroRead = false;
      return;
    }
    if (!_zeroRead) {
      _zeroRead = true;
      controller.refresh();
    }
  }

  void _changed() {
    if (!mounted) return;
    syncAccount();
    if (!controller.validAccount) {
      recovery.clearDrafts();
      _ticker?.cancel();
      _closeDialog();
      setState(() {});
      return;
    }
    final s = controller.current?.session;
    if (s != null) recovery.seed(s);
    if (_remaining > 0) _zeroRead = false;
    _accepted();
    setState(() {});
  }

  void _accepted() {
    final d = controller.current;
    if (!_visible ||
        controller.reading ||
        !controller.lastReadSucceeded ||
        _confirming ||
        _recovering ||
        _opening ||
        _autoScheduled ||
        d?.session.status != ConsultationStatus.active ||
        _opened == d!.session.id ||
        _autoAttempt == d.session.id) {
      return;
    }
    _autoScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _autoScheduled = false;
      final latest = controller.current;
      if (mounted &&
          _visible &&
          !_confirming &&
          !_recovering &&
          !controller.reading &&
          controller.lastReadSucceeded &&
          latest?.session.status == ConsultationStatus.active &&
          _opened != latest!.session.id &&
          _autoAttempt != latest.session.id) {
        _autoAttempt = latest.session.id;
        _chat(latest, refresh: false);
      }
    });
  }

  Future<void> _chat(ConsultationDetail d, {bool refresh = true}) async {
    if (_opening ||
        !controller.validAccount ||
        !_visible ||
        d != controller.current ||
        d.session.id != widget.sessionId ||
        repository.accountId != d.session.patientId) {
      return;
    }
    _opening = true;
    final ticket = accountTicket;
    try {
      if (refresh) {
        await controller.reconcile();
        if (!mounted ||
            !ownsTicket(ticket) ||
            !controller.validAccount ||
            !_visible) {
          return;
        }
        if (!controller.lastReadSucceeded) {
          throw StateError('Detail unavailable');
        }
        d = controller.current!;
        if (d.session.status != ConsultationStatus.active &&
            d.session.status != ConsultationStatus.completed) {
          return;
        }
      }
      final destination = ConsultationDestination(
        ConsultationRole.patient,
        ConsultationDestinationKind.chat,
        d,
      );
      final handler =
          widget.onChat ??
          consultationDestinationHandlers[(destination.role, destination.kind)];
      if (handler != null) {
        if (!await handler(destination)) throw StateError('Chat unavailable');
      } else {
        final route = Navigator.of(
          context,
        ).pushNamed(consultationChatRoute, arguments: destination);
        _opened = d.session.id;
        await route;
      }
      if (ownsTicket(ticket)) {
        _opened = d.session.id;
        _openError = null;
      }
    } catch (_) {
      if (ownsTicket(ticket)) {
        setState(() {
          _openError = 'Chưa mở được cuộc tư vấn. Vui lòng thử lại.';
        });
      }
    } finally {
      _opening = false;
    }
  }

  Future<void> _cancel() async {
    if (_confirming ||
        controller.submitting ||
        !controller.validAccount ||
        controller.current?.session.status != ConsultationStatus.pending) {
      return;
    }
    final ticket = accountTicket;
    _confirming = true;
    final dialog = DialogRoute<bool>(
      context: context,
      builder: (_) => const ClinicalConfirmation(
        title: 'Hủy yêu cầu tư vấn?',
        message: 'Dược sĩ sẽ không thể tiếp nhận yêu cầu này sau khi hủy.',
        confirmLabel: 'Hủy yêu cầu',
        cancelLabel: 'Tiếp tục chờ',
        confirmKey: ValueKey('confirm-cancel'),
        destructive: true,
      ),
    );
    _dialog = dialog;
    try {
      final confirmed = await Navigator.of(context).push(dialog);
      _dialog = null;
      if (!ownsTicket(ticket) || !controller.validAccount) return;
      if (confirmed == true) await controller.reconcile();
      if (!mounted ||
          !ownsTicket(ticket) ||
          !controller.validAccount ||
          !controller.lastReadSucceeded) {
        return;
      }
      final s = controller.current?.session;
      if (confirmed == true &&
          s?.id == widget.sessionId &&
          s?.patientId == currentAccountId &&
          s?.status == ConsultationStatus.pending) {
        await controller.cancel();
      }
    } finally {
      _confirming = false;
      if (mounted) {
        setState(() {});
        _accepted();
      }
    }
  }

  Future<void> _recover() async {
    if (_recovering || !controller.validAccount || !recovery.valid) return;
    _recovering = true;
    final ticket = accountTicket;
    try {
      final result = await Navigator.of(context).push<ConsultationDetail>(
        ConnectedMaterialPageRoute(
          offlineMessage: 'Kết nối Internet để chọn dược sĩ thay thế.',
          builder: (_) => ConsultationRecoverySelection(
            owner: recovery,
            source: controller.current!.session,
            eligibility: widget.eligibility ?? consultationEligibilityReader,
            checkout: widget.checkout,
          ),
        ),
      );
      if (!mounted ||
          !ownsTicket(ticket) ||
          result == null ||
          !recovery.valid ||
          result.session.patientId != currentAccountId) {
        return;
      }
      await Navigator.of(context).push<void>(
        ConnectedMaterialPageRoute(
          offlineMessage: 'Kết nối Internet để cập nhật trạng thái yêu cầu tư vấn.',
          settings: RouteSettings(
            name: consultationRequestRoute,
            arguments: result.session.id,
          ),
          builder: (_) => ConsultationRequestView(
            sessionId: result.session.id,
            repository: widget.repository,
            pushes: widget.pushes,
            onChat: widget.onChat,
            eligibility: widget.eligibility,
            elapsedNow: widget.elapsedNow,
            recoveryOwner: recovery,
          ),
        ),
      );
    } finally {
      _recovering = false;
      if (mounted) _accepted();
    }
  }

  Future<void> _book(ConsultationSession s) async {
    if (_recovering || !controller.validAccount) return;
    _recovering = true;
    final ticket = accountTicket;
    try {
      if (await authorizeConsultationRecovery(
            context,
            recovery,
            widget.eligibility ?? consultationEligibilityReader,
          ) &&
          ownsTicket(ticket) &&
          mounted) {
        await Navigator.of(context).pushNamed(
          's55',
          arguments: BookingPharmacist(s.pharmacistId, s.pharmacistName, avatarUrl: s.pharmacistAvatarUrl),
        );
      }
    } finally {
      _recovering = false;
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    // The navigator removes any dialog above a removed route; callbacks are invalidated by mounted/accountTicket.
    consultationRouteObserver.unsubscribe(this);
    WidgetsBinding.instance.removeObserver(this);
    controller.removeListener(_changed);
    controller.dispose();
    recovery.release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = controller.validAccount ? controller.current?.session : null;
    final pending = s?.status == ConsultationStatus.pending;
    final terminal =
        s != null &&
        [
          ConsultationStatus.rejected,
          ConsultationStatus.expired,
          ConsultationStatus.cancelled,
        ].contains(s.status);
    return Screen(
      masthead: Masthead(
        kicker: 'TƯ VẤN NHẮN TIN',
        title: s == null ? 'Yêu cầu tư vấn' : _status(s.status),
        back: true,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (controller.validAccount && controller.loading)
            const Center(child: CircularProgressIndicator()),
          if (!controller.validAccount)
            Text(
              'Phiên đăng nhập đã thay đổi. Vui lòng mở lại yêu cầu.',
              style: serif(16),
            ),
          if (controller.error != null) ...[
            Text(controller.error!.message, style: serif(15, color: T.red)),
            if (s != null)
              Text(
                'Đang hiển thị thông tin đã tải trước đó.',
                style: serif(14, color: T.n700),
              ),
            TextButton(
              onPressed: controller.refresh,
              child: const Text('Thử lại'),
            ),
          ],
          if (s != null) ...[
            Center(
              child: _WaitingRings(
                pending: pending,
                seconds: _remaining,
                status: s.status,
              ),
            ),
            const SizedBox(height: 16),
            Center(
              child: Text(
                pharmacistTitle(s.pharmacistName),
                textAlign: TextAlign.center,
                style: serif(16, weight: FontWeight.w600, color: T.green),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              pending
                  ? (_remaining == 0
                        ? 'Đang cập nhật trạng thái…'
                        : s.autoVoice
                        ? 'Đang gọi ${pharmacistTitle(s.pharmacistName)}'
                        : 'Đang chờ ${pharmacistTitle(s.pharmacistName)} nhận yêu cầu')
                  : _outcome(s.status),
              textAlign: TextAlign.center,
              style: serif(23, weight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            Text(
              pending
                  ? 'Yêu cầu chờ tối đa 15 phút để dược sĩ phản hồi.'
                  : _body(s.status),
              textAlign: TextAlign.center,
              style: serif(15, color: T.n700),
            ),
            const SizedBox(height: 26),
            microLabel('CHỦ ĐỀ'),
            const SizedBox(height: 6),
            Text(s.topic, style: serif(18)),
            if (s.requestNote?.isNotEmpty == true) ...[
              const SizedBox(height: 14),
              microLabel('GHI CHÚ'),
              const SizedBox(height: 6),
              Text(s.requestNote!, style: serif(16)),
            ],
            NoteAttachments(sessionId: s.id),
            const Divider(height: 32, color: T.n300),
            if (pending) ...[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: const BoxDecoration(
                  color: T.greenTint,
                  border: Border(left: BorderSide(color: T.green, width: 4)),
                ),
                child: Text(
                  'Bạn có thể rời màn hình này. Bạn sẽ nhận thông báo khi dược sĩ phản hồi.',
                  style: serif(15),
                ),
              ),
              const SizedBox(height: 24),
              SecondaryButton(
                controller.submitting ? 'Đang hủy…' : 'Hủy yêu cầu',
                onTap: controller.submitting || _confirming ? null : _cancel,
                border: T.red,
                text: T.red,
              ),
            ],
            if (terminal) ...[
              PrimaryButton('Chọn dược sĩ khác', onTap: _recover),
              const SizedBox(height: 12),
              SecondaryButton(
                'Đặt lịch với ${s.pharmacistName}',
                onTap: () => _book(s),
              ),
            ],
            if (s.status == ConsultationStatus.active ||
                s.status == ConsultationStatus.completed) ...[
              if (_openError != null)
                Text(_openError!, style: serif(15, color: T.red)),
              PrimaryButton(
                'Mở cuộc tư vấn',
                onTap: () => _chat(controller.current!),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _WaitingRings extends StatelessWidget {
  final bool pending;
  final int seconds;
  final ConsultationStatus status;
  const _WaitingRings({
    required this.pending,
    required this.seconds,
    required this.status,
  });
  @override
  Widget build(BuildContext context) => Semantics(
    label: pending
        ? 'Còn ${seconds ~/ 60} phút ${seconds % 60} giây'
        : _status(status),
    child: SizedBox(
      width: 210,
      height: 210,
      child: Stack(
        alignment: Alignment.center,
        children: [
          for (final (size, color) in [
            (210.0, T.greenMid3),
            (156.0, T.greenMid2),
            (106.0, T.greenMid),
          ])
            Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: pending ? color : T.n300),
              ),
            ),
          Container(
            width: 94,
            height: 94,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: pending ? T.green : T.surface,
            ),
            child: pending
                ? Text(
                    '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}',
                    key: const ValueKey('waiting-countdown'),
                    style: serif(25, weight: FontWeight.w600, color: T.ground),
                  )
                : PhosphorIcon(
                    PhosphorIconsDuotone.hourglass,
                    size: 32,
                    color: T.n600,
                  ),
          ),
        ],
      ),
    ),
  );
}

String _status(ConsultationStatus status) => switch (status) {
  ConsultationStatus.pending => 'Đang chờ dược sĩ',
  ConsultationStatus.active => 'Dược sĩ đã chấp nhận',
  ConsultationStatus.rejected => 'Chưa được nhận',
  ConsultationStatus.cancelled => 'Yêu cầu đã hủy',
  ConsultationStatus.expired => 'Yêu cầu đã hết hạn',
  ConsultationStatus.completed => 'Cuộc tư vấn đã hoàn tất',
};
String _outcome(ConsultationStatus status) => switch (status) {
  ConsultationStatus.rejected => 'Dược sĩ đã từ chối yêu cầu này',
  ConsultationStatus.expired => 'Đã hết thời gian chờ phản hồi',
  ConsultationStatus.cancelled => 'Bạn đã hủy yêu cầu tư vấn',
  ConsultationStatus.active => 'Cuộc tư vấn đã sẵn sàng',
  _ => _status(status),
};
String _body(ConsultationStatus status) => switch (status) {
  ConsultationStatus.rejected =>
    'Bạn có thể chọn dược sĩ khác hoặc đặt lịch. Câu hỏi của bạn vẫn được giữ lại.',
  ConsultationStatus.expired =>
    'Dược sĩ chưa nhận yêu cầu trong thời gian chờ. Câu hỏi của bạn vẫn được giữ lại.',
  ConsultationStatus.cancelled =>
    'Yêu cầu này không còn chờ phản hồi. Bạn vẫn có thể dùng lại câu hỏi khi cần.',
  ConsultationStatus.active => 'Cuộc tư vấn đã sẵn sàng.',
  ConsultationStatus.completed => 'Bạn có thể xem lại cuộc trò chuyện.',
  _ => '',
};
