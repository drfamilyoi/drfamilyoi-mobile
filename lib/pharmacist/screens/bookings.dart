// Group J — the use cases the earlier prototype had no screen for:
// payout info in the application (BR-14), the scheduled-duty prompt
// (BR-60…62), scheduled bookings (UC 58 · 59 · 60 · 63) and suspension (BR-12).
import 'dart:async';
import 'package:flutter/material.dart';
import '../../features/consultation/consultation_attachments.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../data/backend.dart';
import '../data/pharmacist_repo.dart';
import 'payout_fields.dart';
import '../../features/consultation/booking_api.dart';
import '../../features/consultation/consultation_account_scope.dart';
import '../../features/consultation/consultation_models.dart';
import '../../features/consultation/consultation_runtime.dart';
import '../../features/consultation/consultation_workspace_navigation.dart';
import '../design.dart';
import '../tab_shell.dart';
import 'package:flutter/foundation.dart' show listEquals;
import '../../features/notifications/inbox_view.dart' show NotificationBell;

/// 44 · Thông tin nhận thanh toán — application step 3/4 (BR-14).
/// The application is not complete without it; Admin verifies credentials and
/// payout details together.
///
/// Đây là chốt chặn BR-14: tên chủ tài khoản phải trùng tên trên CCHN, và
/// kiểm tra đó chạy **trước** khi bất kỳ tệp nào được tải lên Storage.
class P44ApplicationPayout extends StatefulWidget {
  const P44ApplicationPayout({super.key});
  @override
  State<P44ApplicationPayout> createState() => _P44ApplicationPayoutState();
}

class _P44ApplicationPayoutState extends State<P44ApplicationPayout> {
  final _draft = ApplicationDraft.current;
  bool _busy = false;
  String? _error;

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await PharmacistRepo.submitApplication(_draft);
      if (!mounted) return;
      goRoot(context, 'p05');
    } on PharmError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PScreen(
        top: PharmTopBar(
          kicker: 'Application · UC 16',
          title: 'Thông tin nhận thanh toán',
          back: true,
          onBack: () => back(context),
          trailing: 'Bước 3/4',
        ),
        padding: const EdgeInsets.fromLTRB(T.pageH, 18, T.pageH, 16),
        body: gap(15, [
          steps(3, of: 4),
          body(
              'Nền tảng trả tiền cho bạn bằng chuyển khoản thủ công mỗi tháng. Admin xét duyệt chứng chỉ và thông tin nhận tiền cùng lúc — thiếu phần này thì hồ sơ chưa hợp lệ.'),
          PayoutFields(
              value: _draft.payout,
              certificateName: _draft.certificateName,
              onChanged: (v) => setState(() => _draft.payout = v)),
          const Panel(
              'Tên chủ tài khoản phải trùng với tên trên chứng chỉ hành nghề. Sai lệch sẽ khiến hồ sơ bị từ chối.'),
        ]),
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ErrorNote(_error),
            Btn('Gửi hồ sơ thẩm định',
                busy: _busy,
                // BR-14 chặn ngay ở nút, không để tệp nào lên Storage rồi mới báo.
                enabled: _draft.step3Complete && _draft.payoutNameMatches,
                onTap: _submit),
          ],
        ),
      );
}

/// 45 · Nhắc vào ca theo lịch — the scheduled-duty prompt (BR-60/61/62).
/// The notification never flips the status by itself; only this button does.
class P45ScheduledDutyPrompt extends StatelessWidget {
  const P45ScheduledDutyPrompt({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.transparent,
        body: Stack(
          children: [
            GestureDetector(
                onTap: () => back(context), child: Container(color: T.scrim)),
            Align(
              alignment: Alignment.bottomCenter,
              child: Container(
                color: T.ground,
                padding: const EdgeInsets.fromLTRB(T.pageH, 18, T.pageH, 22),
                child: SafeArea(
                  top: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 44,
                          height: 4,
                          decoration: BoxDecoration(
                              color: T.n400, borderRadius: BorderRadius.circular(2)),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          const PhosphorIcon(PhosphorIconsDuotone.bellRinging,
                              size: 22, color: T.primary),
                          const SizedBox(width: 9),
                          Expanded(
                            child: microLabel('Khung giờ trực đã bắt đầu', color: T.primary),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text('Bạn có muốn vào ca không?',
                          style: serif(24, weight: FontWeight.w600, height: 1.1)),
                      const SizedBox(height: 8),
                      body(
                          'Khung 14:00 — 18:00 hôm nay vừa tới nhưng bạn đang Ngoài ca. Hệ thống không tự bật trạng thái — chỉ bạn bật.'),
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(13),
                        decoration:
                            BoxDecoration(color: T.n200, border: Border.all(color: T.n300)),
                        child: Row(
                          children: [
                            const DutyBadge(false),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                  'Ngoài ca — bệnh nhân không chọn được bạn cho tư vấn tức thì.',
                                  style: serif(12, height: 1.45, color: T.n800)),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      Btn('Vào ca ngay',
                          bg: T.green,
                          icon: PhosphorIconsDuotone.broadcast,
                          onTap: () async {
                            try {
                              await PharmacistRepo.setDuty(true);
                            } on PharmError catch (e) {
                              if (context.mounted) notify(context, e.message, bad: true);
                              return;
                            }
                            if (context.mounted) goRoot(context, 'p11');
                          }),
                      const SizedBox(height: 9),
                      Btn.outline('Giữ nguyên ngoài ca',
                          onTap: () => goRoot(context, 'p12')),
                      const SizedBox(height: 12),
                      Text(
                          'Bỏ qua thông báo này cũng giữ bạn ở trạng thái Ngoài ca. Lịch hẹn đã xác nhận không phụ thuộc trạng thái này.',
                          style: serif(11.5, color: T.n700, height: 1.5)),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      );
}

/// 46 · Lịch hẹn — yêu cầu chờ duyệt, lịch đã xác nhận và lịch đã đóng (UC 58,
/// DFOI-232). Sắp theo giờ hẹn hoặc giờ gửi (AC4). Tab **Lịch hẹn**.
class P46Appointments extends StatefulWidget {
  final BookingRepository? repository;
  const P46Appointments({super.key, this.repository});
  @override
  State<P46Appointments> createState() => _P46AppointmentsState();
}

class _P46AppointmentsState extends State<P46Appointments>
    with PharmacistTabRefresh<P46Appointments> {
  @override
  Future<void> refreshTab() => _load(quiet: true);
  BookingRepository get _repo => widget.repository ?? bookingRepository;
  static const _tabs = ['Chờ duyệt', 'Đã xác nhận', 'Đã đóng'];
  int _tab = 0;
  String _sort = 'startsAt';
  List<Booking>? _items;
  int? _pending;
  String? _error;
  int _loadVersion = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool quiet = false}) async {
    final version = ++_loadVersion;
    final tab = _tab, sort = _sort;
    if (!quiet) setState(() => _error = null);
    try {
      // Đã đóng = mọi trạng thái rồi lọc ở đây: máy chủ nhận một trạng thái mỗi lần.
      final list = await _repo.list(
          status: [BookingStatus.requested, BookingStatus.confirmed, null][tab], sort: sort);
      final pending = tab == 0
          ? list
          : await _repo.list(status: BookingStatus.requested, sort: sort);
      if (!mounted || version != _loadVersion || tab != _tab || sort != _sort) return;
      final now = list.serverNow;
      final nextItems = switch (tab) {
        1 => list.items.where((b) => !bookingFinished(b, now)).toList(),
        2 => list.items.where((b) => bookingClosed.contains(b.status) || bookingFinished(b, now)).toList(),
        _ => list.items,
      };
      Object signature(Booking b) => (b.id, b.patientName, b.pharmacistName, b.patientAvatarUrl,
          b.topic, b.requestNote, b.status, b.startsAt, b.endsAt,
          b.createdAt, b.expiresAt, b.decidedAt, b.canJoin, b.sessionId, b.sessionStatus, b.rejectReason);
      if (_error == null && _pending == pending.items.length &&
          _items != null && listEquals(_items!.map(signature).toList(), nextItems.map(signature).toList())) {
        return;
      }
      setState(() {
        _items = nextItems;
        _pending = pending.items.length;
        _error = null;
      });
    } on ConsultationFailure catch (e) {
      if (mounted && version == _loadVersion && (!quiet || _items == null)) setState(() => _error = bookingError(e));
    }
  }

  void _show({int? tab, String? sort}) {
    setState(() {
      _tab = tab ?? _tab;
      _sort = sort ?? _sort;
      _items = null;
    });
    _load();
  }

  Widget _row(Booking b, {bool first = false}) => GestureDetector(
        key: ValueKey('booking-${b.id}'),
        onTap: () async {
          await go(context, 'p47', b.id);
          if (mounted) _load();
        },
        behavior: HitTestBehavior.opaque,
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: T.shell, borderRadius: BorderRadius.circular(20)),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Avatar('', size: 36, border: null, url: b.patientAvatarUrl),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(bookingTime(b.startsAt),
                        style: serif(17, weight: FontWeight.w700, height: 1.35)),
                    const SizedBox(height: 2),
                    Text('${b.patientName} · ${b.topic}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: serif(15, color: T.n800, height: 1.4)),
                    const SizedBox(height: 2),
                    Text('Gửi lúc ${bookingTime(b.createdAt)}',
                        style: serif(13, color: T.n700)),
                    if (_tab == 2) ...[
                      const SizedBox(height: 6),
                      b.status == BookingStatus.rejected
                          ? Pill.alert(bookingStatusLabel(b.status))
                          // A confirmed booking only reaches this tab once it is finished.
                          : Pill.neutral(b.status != BookingStatus.confirmed
                              ? bookingStatusLabel(b.status)
                              : b.sessionStatus == 'COMPLETED'
                                  ? 'Đã hoàn thành'
                                  : 'Đã qua giờ hẹn'),
                    ],
                  ],
                ),
              ),
              const Padding(
                padding: EdgeInsets.only(top: 2, left: 8),
                child: Icon(PhosphorIconsRegular.caretRight, size: 20, color: T.n700),
              ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return PScreen(
      bottom: const PharmTabBar(active: 'p46'),
      onRefresh: refreshPage,
      top: PharmTopBar(
          kicker: 'Bookings · UC 58',
          title: 'Lịch hẹn',
          trailing: _pending == null ? null : '$_pending chờ duyệt',
          actions: [NotificationBell(onTap: () => go(context, 'p55'))]),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(color: T.n200, borderRadius: BorderRadius.circular(999)),
            child: Row(
              children: [
                for (final (i, label) in _tabs.indexed)
                  Expanded(
                    child: Semantics(
                      button: true,
                      selected: i == _tab,
                      child: GestureDetector(
                        onTap: i == _tab ? null : () => _show(tab: i),
                        behavior: HitTestBehavior.opaque,
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 44),
                          decoration: BoxDecoration(
                            color: i == _tab ? T.primary : null,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          alignment: Alignment.center,
                          child: Text(label,
                              textAlign: TextAlign.center,
                              style: serif(14,
                                  weight: FontWeight.w600, color: i == _tab ? T.shell : T.ink)),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                  child: Text(_sort == 'startsAt' ? 'Theo giờ hẹn' : 'Theo giờ gửi',
                      style: serif(14, color: T.n700))),
              LinkBtn(_sort == 'startsAt' ? 'Theo giờ gửi' : 'Theo giờ hẹn',
                  size: 14,
                  onTap: () => _show(sort: _sort == 'startsAt' ? 'createdAt' : 'startsAt')),
            ],
          ),
          const SizedBox(height: 12),
          if (_error != null) ...[
            ErrorNote(_error),
            Btn.outline('Thử lại', onTap: _load),
          ] else if (items == null)
            const Center(child: CircularProgressIndicator())
          else if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: body(const [
                'Không có yêu cầu nào đang chờ duyệt.',
                'Chưa có lịch hẹn đã xác nhận.',
                'Chưa có lịch hẹn đã đóng.',
              ][_tab]),
            )
          else
            for (final (i, b) in items.indexed) _row(b, first: i == 0),
          const SizedBox(height: 6),
          ShellCard(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: NavRow('Khung giờ nhận đặt lịch', onTap: () => go(context, 'p10')),
          ),
        ],
      ),
      footer: footnote(
          'Khung giờ bạn cấu hình quyết định slot bệnh nhân đặt được. Trạng thái Trong ca / Ngoài ca chỉ ảnh hưởng tư vấn tức thì, không ảnh hưởng lịch hẹn đã xác nhận.'),
    );
  }
}

/// 47 · Yêu cầu đặt lịch — xem, chấp nhận hoặc từ chối một yêu cầu (UC 59, 60,
/// BR-65); lịch đã xác nhận vào phiên từ đây khi tới giờ. Route arg = id lịch hẹn.
class P47BookingRequest extends StatefulWidget {
  final BookingRepository? repository;
  final String? Function()? accountId;
  const P47BookingRequest({super.key, this.repository, this.accountId});
  @override
  State<P47BookingRequest> createState() => _P47BookingRequestState();
}

class _P47BookingRequestState extends State<P47BookingRequest>
    with WidgetsBindingObserver, ConsultationAccountScope<P47BookingRequest> {
  BookingRepository get _repo => widget.repository ?? bookingRepository;
  @override
  String? get currentAccountId =>
      widget.accountId != null ? widget.accountId!() : Backend.uid;
  String? _id, _error;
  Booking? _booking;
  bool _busy = false, _started = false, _loading = false, _readFailed = false;
  bool _foreground = true, _visible = true, _accountChanged = false;
  int _readGeneration = 0;
  Timer? _boundary;
  DateTime? _serverNow;
  final _elapsed = Stopwatch();
  DateTime? get _now => _serverNow?.add(_elapsed.elapsed);

  @override
  void initState() {
    super.initState();
    _foreground =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    final wasVisible = _visible;
    _visible = route?.isCurrent ?? true;
    if (!_started) {
      _started = true;
      final arg = route?.settings.arguments;
      if (arg is String) _id = arg;
      _load();
    } else if (_visible && !wasVisible) {
      _load();
    }
    if (!_visible) _boundary?.cancel();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _boundary?.cancel();
    if (_foreground && _visible) _load();
  }

  @override
  void accountChanged() {
    _boundary?.cancel();
    _readGeneration++;
    _elapsed.stop();
    _serverNow = null;
    _accountChanged = true;
    setState(() {
      _booking = null;
      _busy = _loading = false;
      _error = 'Phiên đăng nhập đã thay đổi. Vui lòng mở lại lịch hẹn.';
    });
  }

  void _scheduleBoundary() {
    _boundary?.cancel();
    if (!_visible || !_foreground || _busy || _accountChanged) return;
    final b = _booking;
    final now = _now;
    Duration? delay;
    if (_readFailed) {
      delay = const Duration(seconds: 2);
    } else if (b != null && now != null) {
      final times = [
        if (b.status == BookingStatus.requested) b.expiresAt,
        if (b.status == BookingStatus.confirmed) ...[
          b.startsAt.subtract(const Duration(minutes: 5)),
          b.endsAt,
        ],
      ].where((time) => time.isAfter(now)).toList()..sort();
      if (times.isNotEmpty) delay = times.first.difference(now);
      if (b.status == BookingStatus.confirmed &&
          !b.canJoin &&
          !now.isBefore(b.startsAt.subtract(const Duration(minutes: 5))) &&
          now.isBefore(b.endsAt)) {
        delay = const Duration(seconds: 2);
      }
    }
    if (delay != null) _boundary = Timer(delay, _load);
  }

  Future<void> _load({
    bool preserveError = false,
    bool afterWrite = false,
  }) async {
    syncAccount();
    if (_id == null ||
        _loading ||
        (_busy && !afterWrite) ||
        _accountChanged ||
        !_visible ||
        !_foreground) {
      return;
    }
    final ticket = accountTicket;
    final generation = ++_readGeneration;
    _loading = true;
    try {
      final (booking, serverNow) = await _repo.detail(_id!);
      if (!ownsTicket(ticket) || generation != _readGeneration) return;
      _serverNow = serverNow;
      _elapsed
        ..reset()
        ..start();
      setState(() {
        _booking = booking;
        _readFailed = false;
        if (!preserveError) _error = null;
      });
    } on ConsultationFailure catch (e) {
      if (ownsTicket(ticket) && generation == _readGeneration) {
        setState(() {
          _error = bookingError(e);
          _readFailed = true;
        });
      }
    } finally {
      if (ownsTicket(ticket) && generation == _readGeneration) {
        _loading = false;
        _scheduleBoundary();
      }
    }
  }

  @override
  void dispose() {
    _readGeneration++;
    _boundary?.cancel();
    _elapsed.stop();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    syncAccount();
    if (_busy || _accountChanged) return;
    final ticket = accountTicket;
    _boundary?.cancel();
    // A pre-write GET must not overwrite the result of accept/reject/join.
    _readGeneration++;
    _loading = false;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on ConsultationFailure catch (e) {
      if (ownsTicket(ticket)) setState(() => _error = bookingError(e));
      if (ownsTicket(ticket) && (e.code == 4103 || e.code == 4104)) {
        await _load(preserveError: true, afterWrite: true);
      }
    } finally {
      if (ownsTicket(ticket)) {
        setState(() => _busy = false);
        _scheduleBoundary();
      }
    }
  }

  Future<void> _accept() => _run(() async {
    final ticket = accountTicket;
    await _repo.accept(_id!);
    if (!mounted || !ownsTicket(ticket)) return;
    notify(context, 'Đã xác nhận lịch hẹn');
    await _load(afterWrite: true);
  });

  Future<void> _reject() async {
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => const _RejectDialog(),
    );
    if (reason == null || !mounted) return;
    await _run(() async {
      final ticket = accountTicket;
      await _repo.reject(_id!, reason: reason);
      if (!mounted || !ownsTicket(ticket)) return;
      notify(context, 'Đã từ chối yêu cầu');
      await _load(afterWrite: true);
    });
  }

  Future<void> _join() => _run(() async {
    final ticket = accountTicket;
    final sessionId = await _repo.join(_id!);
    if (!mounted || !ownsTicket(ticket)) return;
    // Phòng tư vấn của dược sĩ (p19), lộ lại nếu đang mở — không bao giờ là chat bệnh nhân.
    await openPharmacistWorkspace(
      Navigator.of(context),
      sessionId,
      routes: pharmacistWorkspaceRoutes,
    );
    if (mounted && ownsTicket(ticket)) await _load(afterWrite: true);
  });

  @override
  Widget build(BuildContext context) {
    final b = _booking;
    final requested = b?.status == BookingStatus.requested;
    return PScreen(
      top: PharmTopBar(
        kicker: 'Booking request · UC 59/60',
        title: 'Yêu cầu đặt lịch',
        back: true,
        onBack: () => back(context),
        trailing: b == null ? null : bookingStatusLabel(b.status),
      ),
      padding: const EdgeInsets.fromLTRB(T.pageH, 18, T.pageH, 16),
      body: b == null
          ? (_id == null || _error != null
                ? body(_error ?? 'Không tìm thấy yêu cầu đặt lịch.')
                : const Center(child: CircularProgressIndicator()))
          : gap(16, [
              Container(
                padding: const EdgeInsets.all(15),
                decoration: BoxDecoration(
                  color: T.tint,
                  border: Border.all(color: T.primary),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    microLabel(
                      'Giờ hẹn bệnh nhân chọn',
                      color: T.deep,
                      size: 9.5,
                      track: 0.16,
                    ),
                    const SizedBox(height: 5),
                    Text(
                      bookingTime(b.startsAt),
                      style: serif(15, color: T.deep),
                    ),
                    Text(
                      '${bookingHour(b.startsAt)} — ${bookingHour(b.endsAt)}',
                      style: serif(
                        30,
                        weight: FontWeight.w600,
                        height: 1.15,
                        color: T.deep,
                      ),
                    ),
                  ],
                ),
              ),
              Row(children: [
                Avatar('', size: 36, border: null, url: b.patientAvatarUrl),
                const SizedBox(width: 10),
                Expanded(child: Text(b.patientName, style: serif(17, weight: FontWeight.w600))),
              ]),
              Column(
                children: [
                  const SectionHead('Yêu cầu'),
                  KV('Gửi lúc', money(bookingTime(b.createdAt))),
                  if (requested)
                    KV('Hết hạn lúc', money(bookingTime(b.expiresAt))),
                  if (b.decidedAt != null)
                    KV('Xử lý lúc', money(bookingTime(b.decidedAt!))),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SectionHead('Chủ đề'),
                  const SizedBox(height: 10),
                  body(b.topic),
                ],
              ),
              if ((b.requestNote ?? '').isNotEmpty)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SectionHead('Ghi chú bệnh nhân gửi kèm'),
                    const SizedBox(height: 10),
                    body(b.requestNote!),
                  ],
                ),
              // Có thể có tệp mà không có chữ.
              NoteAttachments(bookingId: b.id),
              if ((b.status == BookingStatus.rejected || b.status == BookingStatus.cancelled) &&
                  (b.rejectReason ?? '').isNotEmpty)
                Panel.alert('${b.status == BookingStatus.cancelled ? 'Lý do huỷ' : 'Lý do từ chối'}: ${b.rejectReason}'),
              if (requested)
                Panel.neutral(
                  'Từ chối sẽ báo cho bệnh nhân và trả lại khung giờ ngay. Không trả lời trước giờ hết hạn thì yêu cầu tự hết hạn.',
                ),
              if (b.status == BookingStatus.confirmed && !b.canJoin)
                Panel.neutral('Phòng tư vấn mở 5 phút trước giờ hẹn.'),
            ]),
      footer: Column(
        children: [
          ErrorNote(b == null ? null : _error),
          if (_error != null && !_accountChanged)
            Btn.outline('Thử lại', onTap: _busy ? null : _load),
          if (requested) ...[
            Btn('Xác nhận', size: 14, busy: _busy, onTap: _accept),
            const SizedBox(height: 9),
            Btn(
              'Từ chối',
              bg: Colors.transparent,
              fg: T.red,
              border: T.red,
              pad: 12,
              size: 13.5,
              enabled: !_busy,
              onTap: _reject,
            ),
          ],
          if (b != null && b.canJoin)
            Btn('Vào phiên', size: 14, busy: _busy, onTap: _join),
        ],
      ),
    );
  }
}

class _RejectDialog extends StatefulWidget {
  const _RejectDialog();
  @override
  State<_RejectDialog> createState() => _RejectDialogState();
}

class _RejectDialogState extends State<_RejectDialog> {
  final _reason = TextEditingController();
  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Từ chối yêu cầu đặt lịch?'),
        content: TextField(
          key: const ValueKey('reject-reason'),
          controller: _reason,
          maxLength: 500,
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'Lý do (không bắt buộc)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Huỷ')),
          TextButton(
            onPressed: () => Navigator.of(context).pop(_reason.text.trim()),
            child: const Text('Từ chối', style: TextStyle(color: T.red)),
          ),
        ],
      );
}

/// 48 · Lịch hẹn đã xác nhận — the confirmed appointment, cancellable
/// before it starts (UC 63).
class P48ConfirmedAppointment extends StatelessWidget {
  const P48ConfirmedAppointment({super.key});
  @override
  Widget build(BuildContext context) => PScreen(
        top: PharmTopBar(
          kicker: 'Appointment · UC 63',
          title: 'Lịch hẹn đã xác nhận',
          back: true,
          onBack: () => back(context),
          trailing: '#B-4468',
        ),
        padding: const EdgeInsets.fromLTRB(T.pageH, 18, T.pageH, 16),
        body: gap(16, [
          Container(
            padding: const EdgeInsets.only(bottom: 15),
            decoration:
                const BoxDecoration(border: Border(bottom: BorderSide(color: T.ink))),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      microLabel('Hôm nay', size: 11, track: 0.1),
                      const SizedBox(height: 3),
                      Text('16:00 — 16:30',
                          style: serif(30, weight: FontWeight.w600, height: 1.1)),
                      const SizedBox(height: 3),
                      Text('Còn 2 giờ 14 phút', style: serif(12.5, color: T.primary)),
                    ],
                  ),
                ),
                const Pill('Đã xác nhận'),
              ],
            ),
          ),
          Column(
            children: [
              const SectionHead('Phiên tư vấn'),
              KV('Bệnh nhân', Text('Lê Thị Thu · 41', style: serif(14))),
              KV('Hình thức', Text('Gọi video', style: serif(14))),
              KV('Chủ đề', Text('Kháng sinh trẻ em', style: serif(14))),
              KV('Bạn xác nhận lúc', money('24.08 · 19:31')),
            ],
          ),
          Panel('',
              icon: PhosphorIconsDuotone.clock,
              iconColor: T.primary,
              child: RichText(
                text: TextSpan(
                  style: serif(12, height: 1.5, color: T.deep),
                  children: [
                    const TextSpan(text: 'Phòng tư vấn mở '),
                    TextSpan(
                        text: '5 phút trước giờ hẹn',
                        style: serif(12,
                            weight: FontWeight.w600, height: 1.5, color: T.deep)),
                    const TextSpan(
                        text:
                            '. Bạn không cần bật Trong ca — trạng thái đó chỉ dùng cho tư vấn tức thì.'),
                  ],
                ),
              )),
          Column(
            children: [
              const SectionHead('Trước phiên'),
              NavRow('Xem hồ sơ bệnh nhân khi phiên bắt đầu',
                  color: T.n600, arrow: T.n400),
              NavRow('Nhắn tin cho bệnh nhân', onTap: () => go(context, 'p19')),
            ],
          ),
        ]),
        footer: Column(
          children: [
            Btn('Vào phòng tư vấn', size: 14, onTap: () => go(context, 'p19')),
            const SizedBox(height: 9),
            Btn('Huỷ lịch hẹn này',
                bg: Colors.transparent,
                fg: T.red,
                border: T.red,
                pad: 12,
                size: 13.5,
                onTap: () => goRoot(context, 'p46')),
          ],
        ),
      );
}

/// 49 · Tài khoản bị tạm ngưng — suspended pharmacist (BR-12).
/// Non-consultation features stay open; consultations do not.
class P49Suspended extends StatefulWidget {
  const P49Suspended({super.key, this.load});

  /// Thay nguồn lý do trong test.
  final Future<String?> Function()? load;
  @override
  State<P49Suspended> createState() => _P49SuspendedState();
}

class _P49SuspendedState extends State<P49Suspended> {
  // DFOI-420: đọc lại lý do khi mở màn. Lỗi thì nói lỗi, không bao giờ "Admin chưa ghi lý do".
  late Future<String?> _reason = _fetch();
  Future<String?> _fetch() => (widget.load ?? PharmacistRepo.suspensionReason)();

  Widget _line(dynamic icon, Color color, String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PhosphorIcon(icon, size: 18, color: color),
            const SizedBox(width: 10),
            Expanded(child: Text(text, style: serif(15, height: 1.45))),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) => PScreen(
        bottom: const PharmTabBar(active: 'p11'),
        top: InkHeader(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(T.pageH, 12, T.pageH, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const DutyBadge(false),
                const SizedBox(height: 10),
                Text('Tài khoản dược sĩ đang bị tạm ngưng',
                    style: serif(26, weight: FontWeight.w700, height: 1.25, color: T.redDeep)),
                const SizedBox(height: 6),
                FutureBuilder<String?>(
                  future: _reason,
                  builder: (context, snap) {
                    if (snap.connectionState != ConnectionState.done) {
                      return const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2));
                    }
                    if (snap.hasError) {
                      return GestureDetector(
                        key: const ValueKey('p49-retry'),
                        onTap: () => setState(() {
                          _reason = _fetch();
                        }),
                        child: Text('Không tải được lý do · Thử lại',
                            style: serif(15,
                                color: T.redDeep,
                                weight: FontWeight.w600,
                                height: 1.45)),
                      );
                    }
                    return Text(snap.data ?? 'Admin chưa ghi lý do',
                        style: serif(15, color: T.n700, height: 1.45));
                  },
                ),
              ],
            ),
          ),
        ),
        body: gap(16, [
          Panel.alert(
              'Bạn không nhận được yêu cầu tư vấn tức thì, không duyệt được lịch hẹn mới và không vào được phòng tư vấn cho tới khi Admin khôi phục.'),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHead('Vẫn dùng được'),
              const SizedBox(height: 4),
              _line(PhosphorIconsDuotone.checkCircle, T.green,
                  'Hồ sơ cá nhân và hồ sơ dược sĩ'),
              _line(PhosphorIconsDuotone.checkCircle, T.green,
                  'Thu nhập, kỳ thanh toán và thông tin nhận tiền'),
              _line(PhosphorIconsDuotone.checkCircle, T.green,
                  'Lịch sử tư vấn và đánh giá đã có'),
              _line(PhosphorIconsDuotone.checkCircle, T.green,
                  'Tra cứu dược thư, khiếu nại & hỗ trợ'),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHead('Đang bị khoá'),
              const SizedBox(height: 4),
              _line(PhosphorIconsDuotone.xCircle, T.red,
                  'Nhận và trả lời yêu cầu tư vấn tức thì'),
              _line(PhosphorIconsDuotone.xCircle, T.red,
                  'Duyệt yêu cầu đặt lịch mới'),
              _line(PhosphorIconsDuotone.xCircle, T.red,
                  'Vào phòng tư vấn, gọi thoại/video'),
            ],
          ),
          Panel.neutral(
              'Các cuộc gọi đã hoàn tất trước khi tạm ngưng vẫn được tính tiền và trả trong kỳ tương ứng.'),
        ]),
        footer: Column(
          children: [
            Btn('Gửi phản hồi cho Admin', onTap: () => go(context, 'p43')),
            const SizedBox(height: 9),
            Btn.outline('Xem thu nhập', onTap: () => goRoot(context, 'p29')),
          ],
        ),
      );
}
