import 'dart:async';
import 'package:flutter/material.dart';
import '../../features/consultation/consultation_controller.dart';
import '../../features/consultation/consultation_models.dart';
import '../../features/consultation/consultation_repository.dart';
import '../../features/consultation/consultation_routing.dart';
import '../../features/consultation/consultation_runtime.dart';
import '../../prototype/design.dart';
import 'booking_views.dart' show BookingPharmacist;

const consultationRequestRoute = 'patient.consultationRequest';
const consultationChatRoute = 'patient.consultationChat';

/// Production patient tab S31. Auth/API dependencies can be replaced in tests.
class S31ConsultationDirectory extends StatefulWidget {
  final ConsultationRepository? repository;
  final Stream<ConsultationPush>? pushes;
  final bool visible;
  const S31ConsultationDirectory({
    super.key,
    this.repository,
    this.pushes,
    this.visible = true,
  });
  @override
  State<S31ConsultationDirectory> createState() => _DirectoryState();
}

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

class _DirectoryState extends State<S31ConsultationDirectory>
    with
        WidgetsBindingObserver,
        _ConsultationLifecycle<S31ConsultationDirectory> {
  @override
  late final controller = ConsultationController(
    widget.repository ?? consultationRepository,
    pushes: widget.pushes ?? consultationRouter.events,
    reconnections: widget.repository == null ? consultationReconnections : null,
    accounts: widget.repository == null ? consultationRouter.accounts : null,
  );
  final _topic = TextEditingController(), _note = TextEditingController();
  @override
  bool get tabVisible => widget.visible;
  @override
  void initState() {
    super.initState();
    startLifecycle();
  }

  @override
  void didUpdateWidget(S31ConsultationDirectory oldWidget) {
    super.didUpdateWidget(oldWidget);
    updateVisibility();
  }

  @override
  void dispose() {
    stopLifecycle();
    controller.dispose();
    _topic.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _open(String id) => Navigator.of(context).push<void>(
    MaterialPageRoute(
      settings: RouteSettings(name: consultationRequestRoute, arguments: id),
      builder: (_) => ConsultationRequestView(
        sessionId: id,
        repository: widget.repository,
        pushes: widget.pushes,
      ),
    ),
  );
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    builder: (context, _) => Screen(
      masthead: const Masthead(kicker: 'DƯỢC SĨ', title: 'Gặp dược sĩ'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Chọn dược sĩ đang trực để gửi yêu cầu tư vấn nhắn tin.',
            style: serif(14),
          ),
          TextButton(
            onPressed: controller.submitting ? null : controller.refresh,
            child: const Text('Làm mới'),
          ),
          if (controller.loading)
            const Center(child: CircularProgressIndicator()),
          if (controller.error != null)
            _error(controller.error!, controller.refresh),
          if (controller.error?.code == 4002)
            TextButton(
              onPressed: () => Navigator.of(context).pushNamed('s39'),
              child: const Text('Xem các gói dịch vụ'),
            ),
          if (controller.uncertainCreate) ...[
            const Text(
              'Kiểm tra danh sách yêu cầu bên dưới. Không tự động gửi lại yêu cầu.',
            ),
            TextButton(
              onPressed: controller.acknowledgeUncertainCreate,
              child: const Text('Tôi đã kiểm tra — cho phép gửi yêu cầu mới'),
            ),
          ],
          if (controller.requests.isNotEmpty) ...[
            const SectionLabel('YÊU CẦU CỦA BẠN'),
            for (final s in controller.requests)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(s.pharmacistName),
                subtitle: Text('${s.topic} · ${_status(s.status)}'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _open(s.id),
              ),
          ],
          const SectionLabel('DƯỢC SĨ'),
          if (!controller.loading &&
              controller.pharmacists.isEmpty &&
              controller.error == null)
            const Text('Chưa có dược sĩ được duyệt. Vui lòng quay lại sau.'),
          for (final p in controller.pharmacists)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.fromLTRB(14, 4, 12, 12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: p.id == controller.selectedId ? T.green : T.n300,
                  width: p.id == controller.selectedId ? 1.5 : 1,
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x14201E1D),
                    blurRadius: 12,
                    offset: Offset(0, 3),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Opacity(
                    opacity: p.onDuty ? 1 : 0.45,
                    child: ListTile(
                      key: ValueKey('pharmacist-${p.id}'),
                      contentPadding: EdgeInsets.zero,
                      enabled: p.onDuty && !controller.submitting,
                      onTap: p.onDuty ? () => controller.select(p.id) : null,
                      leading: Icon(
                        Icons.circle,
                        color: p.onDuty ? T.green : T.n500,
                        size: 16,
                      ),
                      title: Text(
                        p.name,
                        style: serif(16, weight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        '${p.specialties.join(' · ')}\n★ ${p.rating.toStringAsFixed(1)} · ${p.ratingCount} đánh giá\n${p.onDuty ? 'Đang trực' : 'Ngoài ca'}',
                      ),
                      trailing: p.id == controller.selectedId
                          ? const Icon(Icons.check_circle, color: T.green)
                          : null,
                    ),
                  ),
                  // DFOI-232: đặt lịch theo khung trực, kể cả khi dược sĩ đang ngoài ca.
                  Align(
                    alignment: Alignment.centerRight,
                    child: OutlinedButton.icon(
                      key: ValueKey('book-${p.id}'),
                      style: OutlinedButton.styleFrom(
                        shape: const StadiumBorder(),
                        side: const BorderSide(color: T.green),
                        backgroundColor: T.greenTint,
                        foregroundColor: T.green,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: () => Navigator.of(context).pushNamed(
                        's55',
                        arguments: BookingPharmacist(p.id, p.name),
                      ),
                      icon: const Icon(Icons.event_outlined, size: 16),
                      label: Text(
                        'Đặt lịch',
                        style: serif(
                          14,
                          weight: FontWeight.w600,
                          color: T.green,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const SectionLabel('CHỦ ĐỀ'),
          TextField(
            key: const ValueKey('consultation-topic'),
            controller: _topic,
            enabled: !controller.submitting,
            decoration: const InputDecoration(
              hintText: 'Bạn muốn hỏi điều gì?',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('consultation-note'),
            controller: _note,
            enabled: !controller.submitting,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Ghi chú (không bắt buộc)',
            ),
          ),
          if (controller.validation != null)
            Text(controller.validation!, style: const TextStyle(color: T.red)),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: controller.canSubmit
                ? () async {
                    final result = await controller.submit(
                      _topic.text,
                      _note.text,
                    );
                    if (result != null && mounted) {
                      _topic.clear();
                      _note.clear();
                      await _open(result.session.id);
                    }
                  }
                : null,
            child: Text(
              controller.submitting ? 'Đang gửi…' : 'Gửi yêu cầu tư vấn',
            ),
          ),
        ],
      ),
    ),
  );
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
