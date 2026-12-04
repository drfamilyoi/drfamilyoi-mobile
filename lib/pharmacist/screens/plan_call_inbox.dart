import 'dart:async';
import 'package:flutter/material.dart';
import '../../features/consultation/consultation_routing.dart';
import '../../features/consultation/consultation_runtime.dart';
import '../../features/consultation/plan_call_api.dart';
import '../data/patient_brief.dart';
import '../design.dart';
import 'request_summary.dart';

/// DFOI-376 · Yêu cầu dùng lượt ("Gọi dược sĩ ngay" / "Tư vấn miễn phí"), cũ nhất trước. Mọi dược sĩ đang trực thấy
/// cùng lúc; ai bấm Nhận trước thì được phiên. Từ chối chỉ ẩn với mình. Hỏi lại mỗi 5 giây khi màn đang mở.
/// fix #2: không còn mục "Gọi theo gói" riêng — p15 xếp các thẻ này chung danh sách "Đang chờ" (cùng kiểu thẻ),
/// Ca trực / Hàng đợi chỉ đếm ([headless] + [onCount]) vào nút "Yêu cầu tư vấn" như màn cũ.
class PlanCallInbox extends StatefulWidget {
  final PlanCallApi api;
  final bool active;

  /// Đã thắng: mở phiên (p19) của [sessionId].
  final Future<void> Function(String sessionId) onAccepted;
  final Duration pollEvery;

  /// Chỉ hỏi và đếm, không vẽ gì (Ca trực, Hàng đợi).
  final bool headless;

  /// Số yêu cầu dùng lượt đang chờ, sau mỗi lần hỏi.
  final ValueChanged<int>? onCount;
  const PlanCallInbox({
    super.key,
    required this.api,
    required this.active,
    required this.onAccepted,
    this.pollEvery = const Duration(seconds: 5),
    this.headless = false,
    this.onCount,
  });
  @override
  State<PlanCallInbox> createState() => PlanCallInboxState();
}

class PlanCallInboxState extends State<PlanCallInbox> {
  List<PlanCallPendingItem> _items = const [];
  final _hiddenDeclines = <String>{};
  DateTime? _waitingObservedAt;
  String? _acting, _declining, _message;
  bool _loading = false;
  Timer? _poll;
  StreamSubscription<({String id, bool accepted})>? _pushes;

  @override
  void initState() {
    super.initState();
    _pushes = planCallPushEvents.listen((event) {
      if (widget.active && !event.accepted) unawaited(refresh());
    });
    _sync();
  }

  @override
  void didUpdateWidget(PlanCallInbox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) _sync();
  }

  void _sync() {
    _poll?.cancel();
    if (!widget.active) return;
    refresh();
    _poll = Timer.periodic(widget.pollEvery, (_) => refresh());
  }

  Future<void> refresh() async {
    if (_loading) return;
    _loading = true;
    try {
      final items = await widget.api.pending();
      if (mounted) {
        final pendingIds = items.map((item) => item.id).toSet();
        // A poll can finish with an old snapshot after the pharmacist declines.
        _hiddenDeclines.removeWhere((id) => id != _declining && !pendingIds.contains(id));
        setState(() {
          _items = items.where((item) => !_hiddenDeclines.contains(item.id)).toList();
          _waitingObservedAt = DateTime.now();
        });
        widget.onCount?.call(_items.length);
      }
    } catch (_) {
      // Không phải dược sĩ đã duyệt, mất mạng: giữ danh sách cũ, lần sau thử lại.
    } finally {
      _loading = false;
    }
  }

  Future<void> _accept(PlanCallPendingItem item) async {
    setState(() {
      _acting = item.id;
      _message = null;
    });
    try {
      final r = await widget.api.accept(item.id);
      if (!mounted) return;
      if (r.sessionId != null) {
        setState(() => _items = _items.where((i) => i.id != item.id).toList());
        await widget.onAccepted(r.sessionId!);
      } else {
        setState(() => _message = 'Người dùng vừa hết lượt. Yêu cầu đã đóng.');
      }
    } on PlanCallFailure catch (e) {
      if (mounted) setState(() => _message = e.message);
    } finally {
      if (mounted) setState(() => _acting = null);
      await refresh();
    }
  }

  Future<void> _reject(PlanCallPendingItem item) async {
    setState(() {
      _acting = item.id;
      _declining = item.id;
      _hiddenDeclines.add(item.id);
      _message = null;
      _items = _items.where((i) => i.id != item.id).toList();
    });
    widget.onCount?.call(_items.length);
    try {
      await widget.api.reject(item.id);
    } on PlanCallFailure catch (e) {
      if (mounted) {
        _hiddenDeclines.remove(item.id);
        setState(() => _message = e.message);
      }
    } finally {
      if (mounted) {
        setState(() {
          _acting = null;
          _declining = null;
        });
        await refresh();
      }
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    _pushes?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.headless || (_items.isEmpty && _message == null)) {
      return const SizedBox.shrink();
    }
    return Column(
      key: const ValueKey('plan-inbox'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_message != null) ...[
          Panel.alert(_message!),
          const SizedBox(height: 14),
        ],
        for (final item in _items) _card(item),
      ],
    );
  }

  WaitingRequest _summary(PlanCallPendingItem item) => WaitingRequest(
        id: item.id,
        patientName: item.patientName,
        patientAvatarUrl: item.patientAvatarUrl,
        topic: item.topic,
        note: item.requestNote,
        waitingSeconds: item.waitingSeconds,
        waitingObservedAt: _waitingObservedAt,
        declarations: item.declarations,
        attachmentCount: item.attachmentCount,
        mode: item.paid ? 'Đã thanh toán' : item.free ? 'Miễn phí, nhắn tin và gọi thoại' : 'Trừ 1 lượt của gói',
        footnote: item.free || item.paid ? null : 'Nhận là mở phiên tư vấn, người dùng bị trừ 1 lượt.',
        brief: PatientBriefs.of(item.id),
      );

  Future<void> _detail(PlanCallPendingItem item) async {
    final decision = await showWaitingRequestSummary(
      context,
      _summary(item),
      acceptKey: ValueKey('plan-accept-${item.id}'),
      rejectKey: ValueKey('plan-reject-${item.id}'),
    );
    if (!mounted || _acting != null) return;
    switch (decision) {
      case RequestDecision.accept:
        await _accept(item);
      case RequestDecision.reject:
        await _reject(item);
      case null:
        break;
    }
  }

  Widget _card(PlanCallPendingItem item) => KeyedSubtree(
        key: ValueKey('plan-${item.id}'),
        child: WaitingRequestCard(
          request: _summary(item),
          detailKey: ValueKey('plan-detail-${item.id}'),
          busy: _acting == item.id,
          onDetail: _acting == null ? () => _detail(item) : null,
        ),
      );
}

/// Mở phiên dùng lượt vừa nhận (p19) từ một tab bất kỳ (Ca trực, Hàng đợi). p15 có đường riêng kèm thông báo lỗi.
Future<void> openAcceptedPlanSession(String sessionId) async {
  try {
    final detail = await consultationRepository.detail(sessionId);
    const key = (ConsultationRole.pharmacist, ConsultationDestinationKind.chat);
    final handler = consultationDestinationHandlers[key];
    if (handler != null) {
      await handler(ConsultationDestination(key.$1, key.$2, detail));
    }
  } catch (_) {
    // Phiên vẫn nằm ở "Phiên đang mở" (hỏi lại mỗi 5 giây): bấm vào đó để mở lại.
  }
}
