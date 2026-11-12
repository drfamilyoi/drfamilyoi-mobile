import 'dart:async';
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../features/consultation/consultation_routing.dart';
import '../../features/consultation/consultation_runtime.dart';
import '../../features/consultation/plan_call_api.dart';
import '../design.dart';

/// DFOI-376 · Phần "Gọi theo gói" của p15: yêu cầu ghép nhanh của mọi gói, cũ nhất trước. Mọi dược sĩ đang trực
/// thấy cùng lúc; ai bấm Nhận trước thì được phiên. Từ chối chỉ ẩn với mình. Hỏi lại mỗi 5 giây khi màn đang mở.
class PlanCallInbox extends StatefulWidget {
  final PlanCallApi api;
  final bool active;

  /// Đã thắng: mở phiên (p19) của [sessionId].
  final Future<void> Function(String sessionId) onAccepted;
  final Duration pollEvery;

  /// Hiện khi không có yêu cầu nào (tab Hàng đợi); null thì ẩn cả phần (p15, Ca trực).
  final String? emptyText;
  const PlanCallInbox({
    super.key,
    required this.api,
    required this.active,
    required this.onAccepted,
    this.pollEvery = const Duration(seconds: 5),
    this.emptyText,
  });
  @override
  State<PlanCallInbox> createState() => PlanCallInboxState();
}

class PlanCallInboxState extends State<PlanCallInbox> {
  List<PlanCallPendingItem> _items = const [];
  String? _acting, _message;
  bool _loading = false;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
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
      if (mounted) setState(() => _items = items);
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
      _message = null;
      _items = _items.where((i) => i.id != item.id).toList();
    });
    try {
      await widget.api.reject(item.id);
    } on PlanCallFailure catch (e) {
      if (mounted) setState(() => _message = e.message);
    } finally {
      if (mounted) setState(() => _acting = null);
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_items.isEmpty && _message == null) {
      if (widget.emptyText == null) return const SizedBox.shrink();
      return Column(
        key: const ValueKey('plan-inbox-empty'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHead('Gọi theo gói', trailing: LinkBtn('Làm mới', onTap: refresh)),
          const SizedBox(height: 10),
          Panel.neutral(widget.emptyText!),
        ],
      );
    }
    return Column(
      key: const ValueKey('plan-inbox'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHead('Gọi theo gói', trailing: LinkBtn('Làm mới', onTap: refresh)),
        const SizedBox(height: 10),
        Text(
          'Người dùng trả bằng lượt của gói. Mọi dược sĩ đang trực đều thấy; người nhận trước được phiên. Cũ nhất trước.',
          style: serif(12, height: 1.5, color: T.n700),
        ),
        const SizedBox(height: 14),
        if (_message != null) ...[
          Panel.alert(_message!),
          const SizedBox(height: 14),
        ],
        for (final item in _items) _card(item),
      ],
    );
  }

  Widget _card(PlanCallPendingItem item) {
    final acting = _acting == item.id;
    return Container(
      key: ValueKey('plan-${item.id}'),
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: T.n100,
        border: Border.all(color: T.n300),
        borderRadius: BorderRadius.circular(2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(height: 3, color: T.green),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 13, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const PhosphorIcon(PhosphorIconsDuotone.phoneCall, size: 20, color: T.green),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(item.patientName,
                              style: serif(17, weight: FontWeight.w600, height: 1.15)),
                          const SizedBox(height: 3),
                          Text(
                            'Đã chờ ${item.waitingSeconds ~/ 60} phút ${item.waitingSeconds % 60} giây',
                            style: serif(11.5, color: T.n700, tabular: true),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      key: ValueKey('plan-label-${item.id}'),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      color: T.greenTint,
                      child: Text('Gọi theo gói', style: serif(11.5, color: T.greenDeep, weight: FontWeight.w600)),
                    ),
                  ],
                ),
                // (110) Chủ đề + ghi chú như thẻ yêu cầu trả phí; tệp chỉ mở được sau khi nhận.
                if (item.topic != null) ...[
                  const SizedBox(height: 13),
                  microLabel('Lý do cần tư vấn'),
                  const SizedBox(height: 4),
                  Text(item.topic!, key: ValueKey('plan-topic-${item.id}'),
                      style: serif(15, weight: FontWeight.w600, height: 1.35)),
                ],
                if (item.requestNote != null) ...[
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(11, 2, 0, 2),
                    decoration: const BoxDecoration(border: Border(left: BorderSide(color: T.tint2, width: 2))),
                    child: Text(item.requestNote!, style: serif(13.5, height: 1.5, color: T.n800, italic: true)),
                  ),
                ],
                if (item.attachmentCount > 0) ...[
                  const SizedBox(height: 8),
                  Text('📎 ${item.attachmentCount} tệp đính kèm · xem được sau khi nhận',
                      key: ValueKey('plan-files-${item.id}'), style: serif(12.5, color: T.n700)),
                ],
                const SizedBox(height: 12),
                footnote('Hết hạn 3 phút sau khi gửi. Nhận là mở phiên tư vấn, người dùng bị trừ 1 lượt.'),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: Btn(
                        acting ? 'Đang xử lý…' : 'Nhận',
                        key: ValueKey('plan-accept-${item.id}'),
                        pad: 12,
                        busy: acting,
                        onTap: _acting == null ? () => _accept(item) : null,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: Btn.outline(
                        'Từ chối',
                        key: ValueKey('plan-reject-${item.id}'),
                        onTap: _acting == null ? () => _reject(item) : null,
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
