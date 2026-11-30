import '../../prototype/design.dart' show ClinicalChoiceSheet;
// Group J — the use cases the earlier prototype had no screen for:
// payout info in the application (BR-14), the scheduled-duty prompt
// (BR-60…62), scheduled bookings (UC 58 · 59 · 60 · 63) and suspension (BR-12).
import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/ui/paged_list.dart';
import '../../features/profile/profile_service.dart' show initials;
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
          kicker: 'Application',
          title: 'Thông tin nhận thanh toán',
          back: true,
          onBack: () => back(context),
          trailing: 'Bước 4/5',
        ),
        padding: const EdgeInsets.fromLTRB(T.pageH, 18, T.pageH, 16),
        body: gap(15, [
          steps(4, of: 5),
          body(
              'Từ ngày 05 hằng tháng, thu nhập tư vấn được chuyển vào tài khoản này sau khi kỳ chi trả được duyệt. Admin xét duyệt chứng chỉ và thông tin nhận tiền cùng lúc — thiếu phần này thì hồ sơ chưa hợp lệ.'),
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
class P45ScheduledDutyPrompt extends StatefulWidget {
  const P45ScheduledDutyPrompt({super.key});

  @override
  State<P45ScheduledDutyPrompt> createState() => _P45ScheduledDutyPromptState();
}

class _P45ScheduledDutyPromptState extends State<P45ScheduledDutyPrompt> {
  bool _saving = false;
  String? _error;

  Future<void> _startDuty() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await PharmacistRepo.setDuty(true);
      if (mounted) goRoot(context, 'p11');
    } on PharmError catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: ClinicalChoiceSheet(
      title: 'Bạn có muốn vào ca không?',
      description:
          'Đã đến khung giờ trong lịch của bạn. Vào ca để nhận yêu cầu tư vấn tức thì.',
      canClose: !_saving,
      children: [
        if (_error != null) ErrorNote(_error),
        Btn(
          'Vào ca ngay',
          busy: _saving,
          icon: PhosphorIconsRegular.broadcast,
          onTap: _startDuty,
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: _saving ? null : () => goRoot(context, 'p12'),
          child: const Text('Tiếp tục ngoài ca'),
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
  String? _closedCursor, _moreError;
  bool _loadingFirstPage = false, _loadingMore = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool quiet = false}) async {
    final version = ++_loadVersion;
    final tab = _tab, sort = _sort;
    final account = Backend.uid;
    _loadingFirstPage = true;
    _loadingMore = false;
    _moreError = null;
    if (!quiet) setState(() => _error = null);
    try {
      final list = tab == 2
          ? await _closedPage(sort)
          : await _repo.list(status: [BookingStatus.requested, BookingStatus.confirmed][tab], sort: sort);
      final pending = tab == 0
          ? list
          : await _repo.list(status: BookingStatus.requested, sort: sort);
      if (!mounted || version != _loadVersion || account != Backend.uid) return;
      final nextItems = list.items;
      Object signature(Booking b) => (b.id, b.patientName, b.pharmacistName, b.patientAvatarUrl,
          b.topic, b.requestNote, b.status, b.startsAt, b.endsAt,
          b.createdAt, b.expiresAt, b.decidedAt, b.canJoin, b.sessionId, b.rejectReason);
      if (_error == null && _pending == pending.items.length && _closedCursor == list.nextCursor &&
          _items != null && listEquals(_items!.map(signature).toList(), nextItems.map(signature).toList())) {
        return;
      }
      setState(() {
        _items = nextItems;
        _pending = pending.items.length;
        _error = null;
        _closedCursor = list.nextCursor;
      });
    } on ConsultationFailure catch (e) {
      if (mounted && version == _loadVersion && account == Backend.uid && (!quiet || _items == null)) {
        setState(() => _error = bookingError(e));
      }
    } finally {
      if (version == _loadVersion) _loadingFirstPage = false;
    }
  }

  Future<BookingList> _closedPage(String sort, [String? cursor]) async {
    final repo = _repo;
    if (repo is ClosedBookingPageSource) {
      return (repo as ClosedBookingPageSource).closedPage(sort: sort, cursor: cursor);
    }
    // Injected repositories without the HTTP page endpoint.
    final all = await repo.list(sort: sort);
    final closed = all.items.where((b) => bookingClosed.contains(b.status)).toList();
    final start = cursor == null ? 0 : closed.indexWhere((b) => b.id == cursor) + 1;
    final remaining = closed.skip(start).toList();
    final items = remaining.take(24).toList();
    return BookingList(items, all.serverNow, nextCursor: remaining.length > 24 ? items.last.id : null);
  }

  Future<void> _loadMore() async {
    final cursor = _closedCursor;
    if (_tab != 2 || cursor == null || _loadingFirstPage || _loadingMore) return;
    final version = _loadVersion;
    final account = Backend.uid;
    setState(() {
      _loadingMore = true;
      _moreError = null;
    });
    try {
      final page = await _closedPage(_sort, cursor);
      if (!mounted || version != _loadVersion || account != Backend.uid) return;
      if (page.nextCursor == cursor) throw const ConsultationFailure(502, 4008);
      setState(() {
        final previous = _items ?? const <Booking>[];
        final seen = previous.map((row) => row.id).toSet();
        _items = [...previous, ...page.items.where((row) => seen.add(row.id))];
        _closedCursor = page.nextCursor;
      });
    } on ConsultationFailure catch (e) {
      if (mounted && version == _loadVersion && account == Backend.uid) {
        setState(() => _moreError = bookingError(e));
      }
    } finally {
      if (mounted && version == _loadVersion) setState(() => _loadingMore = false);
    }
  }

  void _show({int? tab, String? sort}) {
    setState(() {
      _tab = tab ?? _tab;
      _sort = sort ?? _sort;
      _items = null;
      _closedCursor = null;
    });
    _load();
  }

  Widget _row(Booking booking) => Material(
        key: ValueKey('booking-${booking.id}'),
        color: T.shell,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () async {
            await go(context, 'p47', booking.id);
            if (mounted) _load();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExcludeSemantics(
                  child: Avatar(
                    initials(booking.patientName),
                    size: 40,
                    border: null,
                    url: booking.patientAvatarUrl,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(booking.patientName,
                          style: serif(16, weight: FontWeight.w700, height: 1.35)),
                      const SizedBox(height: 4),
                      Text(bookingTime(booking.startsAt),
                          style: serif(14, color: T.greenDeep, weight: FontWeight.w600)),
                      if (booking.topic.trim().isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(booking.topic, style: serif(14, color: T.n700, height: 1.4)),
                      ],
                      if (_tab == 0 || _sort == 'createdAt') ...[
                        const SizedBox(height: 4),
                        Text('Gửi lúc ${bookingTime(booking.createdAt)}',
                            style: serif(13, color: T.n700)),
                      ],
                      if (_tab == 2) ...[
                        const SizedBox(height: 6),
                        booking.status == BookingStatus.rejected
                            ? Pill.alert(bookingStatusLabel(booking.status))
                            : Pill.neutral(bookingStatusLabel(booking.status)),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                const ExcludeSemantics(
                  child: Icon(PhosphorIconsRegular.caretRight, size: 18, color: T.n700),
                ),
              ],
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return PScreen(
      bg: T.shell,
      bottom: const PharmTabBar(active: 'p46'),
      onRefresh: refreshPage,
      top: PharmTopBar(
        kicker: '',
        title: 'Lịch hẹn',
        action: RoundIconButton(
          PhosphorIconsRegular.calendarBlank,
          tooltip: 'Khung giờ nhận đặt lịch',
          onTap: () => go(context, 'p10'),
        ),
      ),
      slivers: [
        SliverToBoxAdapter(
          child: PharmTabContent(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Ba tab chia đều hết chiều ngang.
                Row(
                  children: [
                    for (final (index, label) in _tabs.indexed) ...[
                      if (index > 0) const SizedBox(width: 8),
                      Expanded(
                        child: ChoiceChip(
                          label: SizedBox(
                            width: double.infinity,
                            // Chip mặc định một dòng rồi làm mờ: chữ cỡ lớn thì cho xuống dòng.
                            child: Text(label, textAlign: TextAlign.center, softWrap: true, maxLines: 3),
                          ),
                          labelPadding: EdgeInsets.zero,
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                          selected: index == _tab,
                          selectedColor: T.primary,
                          showCheckmark: false,
                          backgroundColor: T.shell,
                          // Bo 24: cao một dòng thì như viên thuốc, nhiều dòng vẫn không thành hình tròn.
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                          side: BorderSide(
                            color: index == _tab ? Colors.transparent : T.n200,
                          ),
                          materialTapTargetSize: MaterialTapTargetSize.padded,
                          visualDensity: VisualDensity.standard,
                          labelStyle: serif(
                            13,
                            weight: FontWeight.w600,
                            color: index == _tab ? T.shell : T.n700,
                          ),
                          onSelected: (selected) {
                            if (selected) _show(tab: index);
                          },
                        ),
                      ),
                    ],
                  ],
                ),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _pending == null ? '' : '$_pending chờ duyệt',
                        style: serif(13, color: T.n700),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: PopupMenuButton<String>(
                          tooltip: 'Sắp xếp lịch hẹn',
                          initialValue: _sort,
                          onSelected: (sort) {
                            if (sort != _sort) _show(sort: sort);
                          },
                          itemBuilder: (_) => [
                            CheckedPopupMenuItem(
                              value: 'startsAt',
                              checked: _sort == 'startsAt',
                              child: const Text('Theo giờ hẹn'),
                            ),
                            CheckedPopupMenuItem(
                              value: 'createdAt',
                              checked: _sort == 'createdAt',
                              child: const Text('Theo giờ gửi'),
                            ),
                          ],
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 48),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  PhosphorIconsRegular.sortAscending,
                                  size: 17,
                                  color: T.n700,
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    _sort == 'startsAt'
                                        ? 'Theo giờ hẹn'
                                        : 'Theo giờ gửi',
                                    style: serif(13, color: T.n700),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                const Icon(
                                  PhosphorIconsRegular.caretDown,
                                  size: 14,
                                  color: T.n700,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const Divider(height: 1, color: T.n200),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  ErrorNote(_error),
                  Btn.outline('Thử lại', onTap: _load),
                ] else if (items == null)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (items.isEmpty) ...[
                  const SizedBox(height: 16),
                  ShellCard(
                    color: T.ground,
                    child: PharmIllustratedContent(
                      art: ClinicalArt.pharmacistAppointments,
                      child: Text(
                        const [
                          'Không có yêu cầu nào đang chờ duyệt.',
                          'Chưa có lịch hẹn đã xác nhận.',
                          'Chưa có lịch hẹn đã đóng.',
                        ][_tab],
                        style: serif(14, color: T.n700, height: 1.4),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        if (_error == null && items != null && items.isNotEmpty)
          PagedSliverList(
            itemCount: items.length,
            itemBuilder: (_, index) => PharmTabContent(
              child: Column(
                children: [
                  _row(items[index]),
                  const Divider(height: 1, color: T.n200),
                ],
              ),
            ),
            footer: _tab != 2
                ? const SizedBox.shrink()
                : PharmTabContent(
                    child: PageContinuation(
                      hasMore: _closedCursor != null,
                      loading: _loadingMore,
                      error: _moreError,
                      onLoad: _loadMore,
                    ),
                  ),
          ),
      ],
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
      useRootNavigator: false,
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
        kicker: 'Booking request',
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
    scrollable: true,
    title: const Text('Từ chối yêu cầu đặt lịch?'),
    content: TextField(
      key: const ValueKey('reject-reason'),
      controller: _reason,
      maxLength: 500,
      maxLines: 3,
      decoration: const InputDecoration(labelText: 'Lý do (không bắt buộc)'),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Huỷ'),
      ),
      FilledButton(
        style: FilledButton.styleFrom(backgroundColor: T.redDeep),
        onPressed: () => Navigator.of(context).pop(_reason.text.trim()),
        child: const Text('Từ chối'),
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
          kicker: 'Appointment',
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
