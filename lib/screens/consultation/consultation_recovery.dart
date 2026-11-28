import 'dart:async';
import 'package:flutter/material.dart';
import '../../features/consultation/consultation_account_scope.dart';
import '../../features/consultation/consultation_controller.dart';
import '../../features/consultation/consultation_checkout_api.dart';
import '../../features/consultation/consultation_eligibility.dart';
import '../../features/consultation/consultation_models.dart';
import '../../features/consultation/consultation_runtime.dart';
import '../../prototype/design.dart';
import 'consultation_hub.dart';

/// One account-bound owner shared by waiting and its selection/new-session routes.
/// Borrowed hub controllers are never disposed here. Cold controllers live until
/// the last waiting route releases them; opening/dismissing selection cannot reset
/// uncertainCreate. Draft keys are source session IDs, not selected pharmacists.
class ConsultationRecoveryOwner {
  final ConsultationController controller;
  final bool ownsController;
  final String? _account;
  final _drafts = <String, ConsultationRequestDraft>{};
  int _references = 0;
  ConsultationRecoveryOwner(this.controller, {this.ownsController = false})
    : _account = controller.repository.accountId;
  bool get valid =>
      controller.validAccount && _account == controller.repository.accountId;
  void retain() => _references++;
  void release() {
    if (--_references == 0 && ownsController) controller.dispose();
  }

  void clearDrafts() => _drafts.clear();
  void seed(ConsultationSession session) {
    if (valid && session.patientId == _account) {
      _drafts.putIfAbsent(
        session.id,
        () => ConsultationRequestDraft.fromSession(session),
      );
    }
  }

  ConsultationRequestDraft draft(ConsultationSession session) {
    if (!valid) {
      clearDrafts();
      return const ConsultationRequestDraft();
    }
    seed(session);
    return _drafts[session.id] ?? const ConsultationRequestDraft();
  }

  void edit(String id, ConsultationRequestDraft draft) {
    if (valid) _drafts[id] = draft;
  }
}

Future<bool> authorizeConsultationRecovery(
  BuildContext context,
  ConsultationRecoveryOwner owner,
  ConsultationEligibilityReader eligibility,
) async {
  if (!owner.valid) return false;
  ConsultationCoverage coverage;
  try {
    coverage = await eligibility.read();
  } catch (_) {
    coverage = const ConsultationCoverage.unavailable();
  }
  if (!context.mounted || !owner.valid) return false;
  if (coverage.state == CoverageState.uncovered) {
    await Navigator.of(context).pushNamed('s39');
    return false;
  }
  if (coverage.state != CoverageState.covered) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Chưa kiểm tra được quyền tư vấn. Vui lòng thử lại.'),
      ),
    );
    return false;
  }
  return true;
}

/// A narrow directory selector; does not create another TabShell or hub owner.
class ConsultationRecoverySelection extends StatefulWidget {
  final ConsultationRecoveryOwner owner;
  final ConsultationSession source;
  final ConsultationEligibilityReader eligibility;

  /// Chỉ test truyền vào (DFOI-308).
  final ConsultationCheckoutApi? checkout;
  const ConsultationRecoverySelection({
    super.key,
    required this.owner,
    required this.source,
    required this.eligibility,
    this.checkout,
  });
  @override
  State<ConsultationRecoverySelection> createState() => _SelectionState();
}

class _SelectionState extends State<ConsultationRecoverySelection>
    with
        WidgetsBindingObserver,
        ConsultationAccountScope<ConsultationRecoverySelection>
    implements RouteAware {
  ConsultationController get controller => widget.owner.controller;
  @override
  String? get currentAccountId => controller.repository.accountId;
  bool _foreground = true,
      _routeVisible = true,
      _opening = false,
      _authorized = false;
  ModalRoute<dynamic>? _route;
  String? _error;
  bool _loading = true, _loadInFlight = false;
  Completer<void>? _loadDone;
  @override
  void initState() {
    super.initState();
    widget.owner.retain();
    controller.addListener(_changed);
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void accountChanged() {
    widget.owner.clearDrafts();
    controller.setVisible(false);
    setState(() {
      _authorized = false;
    });
  }

  void _changed() {
    if (mounted) {
      syncAccount();
      setState(() {});
    }
  }

  Future<void> _load() async {
    if (_loadInFlight) return _loadDone!.future;
    if (!widget.owner.valid) return;
    _loadInFlight = true;
    final done = _loadDone = Completer<void>();
    setState(() => _loading = true);
    try {
      final allowed = await authorizeConsultationRecovery(
        context,
        widget.owner,
        widget.eligibility,
      );
      if (!mounted || !widget.owner.valid) return;
      setState(() {
        _authorized = allowed;
      });
      if (allowed) await controller.reconcile(refreshDirectory: true);
    } finally {
      _loadInFlight = false;
      _loadDone = null;
      done.complete();
      if (mounted) setState(() => _loading = false);
    }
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

  void _visibility() =>
      controller.setVisible(_foreground && _routeVisible && widget.owner.valid);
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
    syncAccount();
    _visibility();
  }

  Future<void> _choose(String id) async {
    if (_loading ||
        _opening ||
        !widget.owner.valid ||
        controller.uncertainCreate) {
      return;
    }
    _opening = true;
    try {
      // Reconcile duty before opening the prefilled sheet. Selection alone is read-only.
      await controller.reconcile(refreshDirectory: true);
      if (!mounted || !widget.owner.valid) return;
      final candidates = controller.pharmacists
          .where((p) => p.id == id && p.onDuty)
          .toList();
      if (controller.directoryError != null || candidates.isEmpty) {
        setState(() {
          _error = 'Dược sĩ không còn khả dụng. Vui lòng chọn lại.';
        });
        return;
      }
      final result = await showConsultationRequestSheet(
        context,
        controller: controller,
        pharmacist: candidates.single,
        authorize: (sheetContext) => authorizeConsultationRecovery(
          sheetContext,
          widget.owner,
          widget.eligibility,
        ),
        draft: widget.owner.draft(widget.source),
        onDraftChanged: (draft) => widget.owner.edit(widget.source.id, draft),
        checkout: widget.checkout,
      );
      if (mounted && widget.owner.valid && result != null) {
        // Đã trả: đọc detail theo id; lỗi gì cũng không được nuốt yêu cầu đã trả.
        ConsultationDetail? detail;
        try {
          detail = await controller.repository.detail(result);
        } catch (_) {}
        if (!mounted || !widget.owner.valid) return;
        if (detail != null &&
            detail.session.id != widget.source.id &&
            detail.session.patientId == currentAccountId) {
          Navigator.of(context).pop(detail);
        } else {
          setState(() {
            // Tiền đã trả (result != null): nói rõ để người dùng không trả lần hai.
            _error = 'Đã thanh toán và gửi yêu cầu mới nhưng chưa tải được. '
                'Vui lòng tải lại danh sách, đừng thanh toán lại.';
          });
        }
      }
    } finally {
      _opening = false;
    }
  }

  Future<void> _existing(ConsultationSession s) async {
    if (_opening || !widget.owner.valid) return;
    _opening = true;
    try {
      final detail = await controller.repository.detail(s.id);
      if (mounted &&
          widget.owner.valid &&
          detail.session.id == s.id &&
          detail.session.patientId == currentAccountId) {
        Navigator.of(context).pop(detail);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'Chưa mở được yêu cầu. Vui lòng thử lại.';
        });
      }
    } finally {
      _opening = false;
    }
  }

  @override
  void dispose() {
    controller.setVisible(false);
    controller.removeListener(_changed);
    widget.owner.release();
    WidgetsBinding.instance.removeObserver(this);
    consultationRouteObserver.unsubscribe(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Screen(
    onRefresh: _load,
    masthead: Masthead(
      kicker: 'TƯ VẤN NHẮN TIN',
      title: 'Chọn dược sĩ khác',
      back: true,
      fitTitle: true,
      actions: [
        TextButton(
          onPressed: _loading || !widget.owner.valid ? null : _load,
          style: TextButton.styleFrom(
            padding: const EdgeInsets.only(left: 8),
            minimumSize: const Size(0, 48),
          ),
          child: Text(
            'Tải lại danh sách',
            style: serif(13, color: _loading ? T.n500 : T.green),
          ),
        ),
      ],
    ),
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Câu hỏi được giữ lại. Chọn dược sĩ đang trực rồi xem và gửi yêu cầu.',
          style: serif(16),
        ),
        const SizedBox(height: 16),
        if (!widget.owner.valid)
          Text(
            'Phiên đăng nhập đã thay đổi. Vui lòng mở lại yêu cầu.',
            style: serif(16),
          )
        else ...[
          AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 280),
            switchInCurve: Curves.easeOut,
            switchOutCurve: Curves.easeIn,
            layoutBuilder: (current, previous) => Stack(
              alignment: Alignment.topLeft,
              children: [...previous, ?current],
            ),
            child: _loading
                ? _listSkeleton()
                : Column(
                    key: const ValueKey('recovery-list-content'),
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!_authorized)
                        TextButton(
                          onPressed: _load,
                          child: const Text('Thử lại quyền tư vấn'),
                        ),
                      if (_error != null)
                        Text(_error!, style: serif(15, color: T.red)),
                      if (controller.error != null)
                        Text(
                          controller.error!.message,
                          style: serif(15, color: T.red),
                        ),
                      if (controller.directoryError != null)
                        Text(
                          controller.directoryError!.code == 4401
                              ? controller.directoryError!.message
                              : 'Chưa tải được danh sách dược sĩ.',
                          style: serif(15, color: T.red),
                        ),
                      if (controller.uncertainCreate) ...[
                        Text(
                          'Yêu cầu trước có thể đã được gửi. Hãy kiểm tra các yêu cầu bên dưới trước khi tiếp tục.',
                          style: serif(16),
                        ),
                        for (final s in controller.requests.where(
                          (s) => s.patientId == currentAccountId,
                        ))
                          TextButton(
                            onPressed: () => _existing(s),
                            child: Text('Xem yêu cầu: ${s.topic}'),
                          ),
                      ],
                      if (_authorized &&
                          !controller.loading &&
                          controller.directoryError == null) ...[
                        if (!controller.pharmacists.any(
                          (p) => p.onDuty && p.id != widget.source.pharmacistId,
                        ))
                          Text(
                            'Chưa có dược sĩ khác đang trực. Bạn có thể quay lại để đặt lịch.',
                            style: serif(16),
                          ),
                        for (final p in controller.pharmacists.where(
                          (p) => p.id != widget.source.pharmacistId,
                        )) ...[
                          const Divider(height: 28, color: T.n300),
                          Text(
                            p.name,
                            style: serif(19, weight: FontWeight.w600),
                          ),
                          Text(
                            p.onDuty ? 'Đang trực' : 'Ngoài ca',
                            style: serif(14, color: T.n700),
                          ),
                          if (p.onDuty) ...[
                            const SizedBox(height: 10),
                            PrimaryButton(
                              'Chọn ${p.name}',
                              key: ValueKey('recover-${p.id}'),
                              color: controller.uncertainCreate
                                  ? T.n400
                                  : T.green,
                              onTap: controller.uncertainCreate
                                  ? null
                                  : () => _choose(p.id),
                            ),
                          ],
                        ],
                      ],
                    ],
                  ),
          ),
        ],
      ],
    ),
  );

  Widget _listSkeleton() => Semantics(
    label: 'Đang tải danh sách dược sĩ',
    child: ExcludeSemantics(
      child: IgnorePointer(
        child: Column(
          key: const ValueKey('recovery-list-loading'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 12),
            const Center(
              child: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: T.green,
                ),
              ),
            ),
            const SizedBox(height: 12),
            for (var i = 0; i < 3; i++) ...[
              const Divider(height: 28, color: T.n300),
              Align(
                alignment: Alignment.centerLeft,
                child: _placeholder(width: 220, height: 23),
              ),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: _placeholder(width: 85, height: 18),
              ),
              const SizedBox(height: 10),
              _placeholder(height: 52),
            ],
          ],
        ),
      ),
    ),
  );

  Widget _placeholder({double? width, required double height}) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: T.n200,
      border: Border.all(color: T.n300),
      borderRadius: BorderRadius.circular(2),
    ),
  );
}
