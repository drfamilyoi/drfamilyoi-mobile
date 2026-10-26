// DFOI-232 · Đặt lịch tư vấn phía bệnh nhân: S55 đặt lịch, S51 lịch hẹn của tôi.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../features/consultation/booking_api.dart';
import '../../features/consultation/consultation_account_scope.dart';
import '../../features/consultation/consultation_api.dart';
import '../../features/consultation/consultation_eligibility.dart';
import '../../features/consultation/consultation_history.dart';
import '../../features/consultation/consultation_models.dart';
import '../../features/consultation/consultation_repository.dart';
import '../../features/consultation/consultation_routing.dart';
import '../../features/consultation/consultation_runtime.dart';
import '../../prototype/design.dart';
import 'consultation_views.dart' show consultationChatRoute;

/// Route arg của S55: dược sĩ được chọn ở S31.
class BookingPharmacist {
  final String id, name;
  final bool requireCoverage;
  const BookingPharmacist(this.id, this.name, {this.requireCoverage = false});
}

String _initials(String name) {
  final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
  if (words.isEmpty) return '?';
  return (words.length == 1
          ? words.first[0]
          : '${words.elementAt(words.length - 2)[0]}${words.last[0]}')
      .toUpperCase();
}

const _dow = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];

/// 55 · Đặt lịch tư vấn (UC-57). Khung giờ do máy chủ tính từ lịch trực của dược sĩ;
/// đặt được cả khi dược sĩ đang ngoài ca. Đổi lịch (UC-61) chưa làm.
class S55BookingForm extends StatefulWidget {
  final BookingRepository? repository;
  final ConsultationEligibilityReader? eligibility;
  final String? Function()? accountId;
  const S55BookingForm({
    super.key,
    this.repository,
    this.eligibility,
    this.accountId,
  });
  @override
  State<S55BookingForm> createState() => _S55State();
}

class _S55State extends State<S55BookingForm>
    with ConsultationAccountScope<S55BookingForm>, WidgetsBindingObserver {
  @override
  String? get currentAccountId =>
      (widget.accountId ?? () => consultationRepository.accountId)();
  ConsultationCoverage? _coverage;
  int _coverageRequest = 0, _slotRequest = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _readCoverage();
  }

  @override
  void accountChanged() {
    setState(() {
      _coverage = null;
      _slots = null;
      _slot = null;
      _failure = null;
      _sending = false;
      _topic.clear();
      _note.clear();
    });
    _readCoverage();
    if (_target != null) _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      syncAccount();
      _readCoverage();
      if (_target != null) _load();
    }
  }

  Future<void> _readCoverage() async {
    final ticket = accountTicket, request = ++_coverageRequest;
    setState(() => _coverage = null);
    ConsultationCoverage result;
    try {
      result = await (widget.eligibility ?? consultationEligibilityReader)
          .read();
    } catch (_) {
      result = const ConsultationCoverage.unavailable();
    }
    if (ownsTicket(ticket) && request == _coverageRequest) {
      setState(() => _coverage = result);
      if (mounted &&
          _target?.requireCoverage == true &&
          result.state == CoverageState.uncovered) {
        Navigator.of(context).pushReplacementNamed('s39');
      }
    }
  }

  BookingRepository get _repo => widget.repository ?? bookingRepository;
  final _topic = TextEditingController(), _note = TextEditingController();
  BookingPharmacist? _target;
  BookingSlots? _slots;
  String? _day, _error;
  BookingSlot? _slot;
  ConsultationFailure? _failure;
  bool _loading = false, _sending = false, _slotsUnavailable = false;

  Future<void> _refresh() async {
    if (_sending) return;
    await Future.wait([_load(), _readCoverage()]);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final arg = ModalRoute.of(context)?.settings.arguments;
    if (_target == null && arg is BookingPharmacist) {
      _target = arg;
      _load();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _topic.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final ticket = accountTicket, request = ++_slotRequest;
    setState(() {
      _loading = true;
      _slotsUnavailable = false;
    });
    try {
      final slots = await _repo.slots(_target!.id);
      if (!ownsTicket(ticket) || request != _slotRequest) return;
      setState(() {
        _slots = slots;
        _slot = null;
        // Câu "khung vừa có người đặt" phải còn sau khi tải lại khung giờ.
        if (_failure?.code != 4101) _failure = null;
        // Giữ ngày đang chọn nếu còn khung, không thì nhảy tới ngày đầu tiên còn trống.
        if (!slots.days.containsKey(_day)) {
          _day = _week(
            slots.serverNow,
          ).where(slots.days.containsKey).firstOrNull;
        }
      });
    } on ConsultationFailure catch (e) {
      if (ownsTicket(ticket) && request == _slotRequest) {
        setState(() {
          _failure = e;
          _slotsUnavailable = e.status == 0 || e.status >= 500;
        });
      }
    } catch (_) {
      if (ownsTicket(ticket) && request == _slotRequest) {
        setState(() => _slotsUnavailable = true);
      }
    } finally {
      if (ownsTicket(ticket) && request == _slotRequest) {
        setState(() => _loading = false);
      }
    }
  }

  /// Hôm nay + 6 ngày theo giờ VN, khoá `yyyy-MM-dd` như máy chủ gửi.
  List<String> _week(DateTime serverNow) {
    final today = bookingVn(serverNow);
    return [
      for (var i = 0; i < 7; i++)
        DateFormat(
          'yyyy-MM-dd',
        ).format(DateTime.utc(today.year, today.month, today.day + i)),
    ];
  }

  Future<void> _submit() async {
    syncAccount();
    if (_sending) return;
    final ticket = accountTicket;
    final topic = _topic.text.trim(), note = _note.text.trim();
    final invalid = _slot == null
        ? 'Chọn một khung giờ còn trống.'
        : topic.isEmpty
        ? 'Nhập chủ đề bạn muốn hỏi.'
        : topic.length > 200
        ? 'Chủ đề tối đa 200 ký tự.'
        : note.length > 2000
        ? 'Ghi chú tối đa 2000 ký tự.'
        : null;
    setState(() {
      _error = invalid;
      _failure = null;
    });
    if (invalid != null) return;
    setState(() => _sending = true);
    try {
      await _repo.create(
        _target!.id,
        _slot!.startsAt,
        topic,
        note.isEmpty ? null : note,
      );
      if (!mounted || !ownsTicket(ticket)) return;
      toast('Đã gửi yêu cầu đặt lịch');
      Navigator.of(context).pushReplacementNamed('s51');
    } on ConsultationFailure catch (e) {
      if (!ownsTicket(ticket)) return;
      setState(() => _failure = e);
      if (e.code == 4101) await _load();
    } finally {
      if (ownsTicket(ticket)) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final target = _target, slots = _slots;
    final failure = _failure;
    return Screen(
      bottomSafeArea: true,
      onRefresh: target == null ? null : _refresh,
      masthead: const Masthead(
        kicker: '',
        title: 'Đặt lịch tư vấn',
        back: true,
      ),
      body: target == null
          ? Text(
              'Chọn dược sĩ ở mục Gặp dược sĩ để đặt lịch.',
              style: serif(14),
            )
          : _loading || _coverage == null
          ? _skeleton()
          : _slotsUnavailable || _coverage?.state == CoverageState.unavailable
          ? _connectionError()
          : target.requireCoverage && _coverage?.state != CoverageState.covered
          ? _coveragePanel()
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ShellCard(
                  child: Row(
                    children: [
                      Avatar(_initials(target.name), size: 52),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              target.name,
                              style: serif(18, weight: FontWeight.w600),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              slots == null
                                  ? 'Đang tải khung giờ…'
                                  : 'Mỗi lịch hẹn ${slots.slotMinutes} phút',
                              style: serif(14, color: T.n700),
                            ),
                          ],
                        ),
                      ),
                      const Icon(PhosphorIconsRegular.calendarCheck, size: 26, color: T.green),
                    ],
                  ),
                ),
                if (slots != null) ..._picker(slots),
                if (slots == null && failure != null) ...[
                  const SizedBox(height: 16),
                  Text(bookingError(failure), style: serif(15, color: T.red)),
                  TextButton(
                    onPressed: _loading ? null : _load,
                    child: const Text('Thử lại'),
                  ),
                ],
                const SectionLabel('Vấn đề cần tư vấn'),
                UnderlineField(
                  'Bạn muốn hỏi gì?',
                  'Ví dụ: Liều dùng Insulin',
                  controller: _topic,
                ),
                const SizedBox(height: 18),
                UnderlineField(
                  'Ghi chú cho dược sĩ (không bắt buộc)',
                  'Thuốc đang dùng, triệu chứng…',
                  controller: _note,
                ),
                const SizedBox(height: 20),
                _coveragePanel(),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: serif(15, color: T.red)),
                ],
                if (slots != null && failure != null) ...[
                  const SizedBox(height: 12),
                  Text(bookingError(failure), style: serif(15, color: T.red)),
                  if (failure.code == 4002)
                    TextButton(
                      onPressed: () => Navigator.of(context).pushNamed('s39'),
                      child: const Text('Xem các gói dịch vụ'),
                    )
                  else if (!const {4101, 4102}.contains(failure.code))
                    TextButton(
                      onPressed: _sending ? null : _submit,
                      child: const Text('Thử lại'),
                    ),
                ],
                const SizedBox(height: 16),
                PrimaryButton(
                  _sending ? 'Đang gửi…' : 'Xác nhận đặt lịch hẹn',
                  icon: _sending ? null : PhosphorIconsRegular.arrowRight,
                  onTap: _sending || slots == null ? null : _submit,
                ),
                const SizedBox(height: 10),
                Text(
                  'Dược sĩ có thể chấp nhận hoặc từ chối yêu cầu. Bạn sẽ nhận thông báo khi có phản hồi.',
                  textAlign: TextAlign.center,
                  style: serif(14, color: T.n700, height: 1.45),
                ),
              ],
            ),
    );
  }

  Widget _connectionError() => Semantics(
    key: const ValueKey('booking-connection-error'),
    liveRegion: true,
    child: ConstrainedBox(
      constraints: BoxConstraints(
        minHeight: MediaQuery.sizeOf(context).height * .65,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                padding: const EdgeInsets.all(22),
                decoration: const BoxDecoration(
                  color: T.greenTint,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  PhosphorIconsRegular.cloudSlash,
                  size: 48,
                  color: T.green,
                ),
              ),
            ),
            const SizedBox(height: 22),
            Text(
              'Không thể kết nối máy chủ',
              textAlign: TextAlign.center,
              style: serif(22, weight: FontWeight.w600),
            ),
            const SizedBox(height: 10),
            Text(
              'Chưa thể tải lịch tư vấn. Hãy kiểm tra kết nối Internet và thử lại.',
              textAlign: TextAlign.center,
              style: serif(15, color: T.n700, height: 1.5),
            ),
            const SizedBox(height: 24),
            PrimaryButton(
              'Thử lại',
              key: const ValueKey('booking-connection-retry'),
              onTap: _refresh,
            ),
            const SizedBox(height: 12),
            Text(
              'Bạn cũng có thể kéo xuống để thử lại.',
              textAlign: TextAlign.center,
              style: serif(13, color: T.n700),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _skeleton() {
    Widget block(double width, double height, {bool circle = false}) =>
        Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            color: T.n300,
            borderRadius: BorderRadius.circular(circle ? height / 2 : 2),
          ),
        );
    Widget label() => Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 12),
      child: block(112, 10),
    );
    return Semantics(
      key: const ValueKey('booking-form-loading'),
      label: 'Đang tải lịch tư vấn',
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                block(46, 46, circle: true),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      block(double.infinity, 18),
                      const SizedBox(height: 8),
                      block(130, 12),
                    ],
                  ),
                ),
                const SizedBox(width: 14),
                block(40, 18),
              ],
            ),
            label(),
            SizedBox(
              height: 68,
              child: ListView(
                scrollDirection: Axis.horizontal,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  for (var i = 0; i < 7; i++)
                    Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: block(60, 68),
                    ),
                ],
              ),
            ),
            label(),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [for (var i = 0; i < 8; i++) block(78, 34)],
            ),
            label(),
            block(130, 10),
            const SizedBox(height: 12),
            block(double.infinity, 30),
            label(),
            block(double.infinity, 30),
            const SizedBox(height: 20),
            block(double.infinity, 96),
            const SizedBox(height: 16),
            block(double.infinity, 48),
            const SizedBox(height: 10),
            block(double.infinity, 12),
            const SizedBox(height: 6),
            block(190, 12),
          ],
        ),
      ),
    );
  }

  List<Widget> _picker(BookingSlots slots) {
    final daySlots = slots.days[_day] ?? const <BookingSlot>[];
    return [
      const SectionLabel('Thời gian tư vấn'),
      SizedBox(
        height: 68 * MediaQuery.textScalerOf(context).scale(14) / 14,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            for (final key in _week(slots.serverNow))
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: _dayCell(key, slots.days.containsKey(key)),
              ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      Text('Khung giờ trống', style: serif(16, weight: FontWeight.w600)),
      const SizedBox(height: 10),
      if (_day == null)
        Text(
          'Dược sĩ chưa có khung giờ trống trong 7 ngày tới.',
          style: serif(15, color: T.n700),
        )
      else
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final s in daySlots)
              SizedBox(
                width: 92,
                child: Chip2(
                  bookingHour(s.start),
                  key: ValueKey('slot-${s.startsAt}'),
                  selected: identical(s, _slot),
                  onTap: () => setState(() => _slot = s),
                ),
              ),
          ],
        ),
    ];
  }

  Widget _coveragePanel() {
    final coverage = _coverage;
    final warning =
        _slot != null && coverage?.outsideCoverage(_slot!.start) == true;
    final unavailable = coverage?.state == CoverageState.unavailable;
    final uncovered = coverage?.state == CoverageState.uncovered;
    final text = coverage == null
        ? 'Đang kiểm tra quyền lợi tư vấn…'
        : unavailable
        ? 'Chưa kiểm tra được quyền lợi tư vấn. Bạn có thể thử lại.'
        : uncovered
        ? 'Bạn hiện chưa có quyền lợi tư vấn. Xem gói dịch vụ để tìm hiểu thêm.'
        : warning
        ? 'Khung giờ đã chọn bắt đầu ngoài thời gian được hỗ trợ (đến ${bookingTime(coverage.endsAt!)}). Kiểm tra hoặc gia hạn gói trước khi đặt.'
        : '${coverage.source == 'FAMILY' ? 'Bạn được hỗ trợ tư vấn qua gia đình' : 'Gói của bạn hỗ trợ tư vấn'} đến ${bookingTime(coverage.endsAt!)}. Lịch hẹn được xác nhận theo quyền lợi và khung giờ còn trống.';
    return Panel(
      bg: warning ? T.redTint : T.shell,
      border: warning ? T.red : T.n400,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          microLabel(
            'QUYỀN LỢI TƯ VẤN',
            color: warning ? T.red : T.green,
            size: 9.5,
          ),
          const SizedBox(height: 6),
          Text(
            text,
            style: serif(
              15,
              color: warning ? T.redDeep : T.n700,
              height: 1.45,
            ),
          ),
          if (unavailable)
            TextButton(
              onPressed: _readCoverage,
              child: const Text('Thử lại quyền lợi'),
            ),
          if (uncovered)
            TextButton(
              onPressed: () async {
                await Navigator.of(context).pushNamed('s39');
                if (mounted) _readCoverage();
              },
              child: const Text('Xem các gói dịch vụ'),
            ),
        ],
      ),
    );
  }

  Widget _dayCell(String key, bool open) {
    final date = DateTime.parse(key), on = key == _day;
    return GestureDetector(
      key: ValueKey('day-$key'),
      onTap: open
          ? () => setState(() {
              _day = key;
              _slot = null;
            })
          : null,
      child: Opacity(
        opacity: open ? 1 : 0.4,
        child: Container(
          width: 60 * MediaQuery.textScalerOf(context).scale(14) / 14,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on ? T.green : T.shell,
            border: Border.all(color: on ? T.green : T.n200, width: 1),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                _dow[date.weekday - 1],
                style: serif(
                  13,
                  weight: FontWeight.w600,
                  color: on ? T.greenTint2 : T.n700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                DateFormat('dd/MM').format(date),
                style: serif(
                  15,
                  weight: FontWeight.w700,
                  color: on ? T.shell : T.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Existing s51 route; completed workspace reads retain the server's 50-session limit.
class S51Bookings extends StatefulWidget {
  final BookingRepository? repository;
  final ConsultationRepository? consultations;
  final ConsultationApi? workspace;
  final String? Function()? accountId;

  /// Injectable elapsed time for deterministic boundary tests.
  final Duration Function()? elapsed;
  const S51Bookings({
    super.key,
    this.repository,
    this.consultations,
    this.workspace,
    this.accountId,
    this.elapsed,
  });
  @override
  State<S51Bookings> createState() => _S51State();
}

class _S51State extends State<S51Bookings>
    with
        ConsultationAccountScope<S51Bookings>,
        WidgetsBindingObserver,
        RouteAware {
  BookingRepository get _repo => widget.repository ?? bookingRepository;
  ConsultationRepository get _consultations =>
      widget.consultations ?? consultationRepository;
  @override
  String? get currentAccountId =>
      (widget.accountId ?? () => _consultations.accountId)();
  final _stopwatch = Stopwatch()..start();
  Duration get _elapsed => widget.elapsed?.call() ?? _stopwatch.elapsed;
  Duration _anchor = Duration.zero;
  DateTime? get _now => _list?.serverNow.add(_elapsed - _anchor);
  int _tab = 0, _request = 0;
  BookingList? _list;
  List<ConsultSession>? _completed;
  ConsultationFailure? _failure;
  String? _historyError, _actionError, _joining;
  bool _loading = false, _visible = true, _foreground = true;
  Timer? _boundary;
  ModalRoute<dynamic>? _route;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (_route != route && route != null) {
      consultationRouteObserver.unsubscribe(this);
      _route = route;
      consultationRouteObserver.subscribe(this, route);
    }
  }

  @override
  void accountChanged() {
    _boundary?.cancel();
    setState(() {
      _list = null;
      _completed = null;
      _failure = null;
      _historyError = null;
      _actionError = null;
      _joining = null;
    });
    if (_visible && _foreground) _load();
  }

  @override
  void didPushNext() {
    _visible = false;
    _boundary?.cancel();
  }

  @override
  void didPopNext() {
    _visible = true;
    syncAccount();
    _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _boundary?.cancel();
    if (_foreground && _visible) {
      syncAccount();
      _load();
    }
  }

  @override
  void dispose() {
    _boundary?.cancel();
    _stopwatch.stop();
    WidgetsBinding.instance.removeObserver(this);
    consultationRouteObserver.unsubscribe(this);
    super.dispose();
  }

  Future<void> _load({bool boundaryOnly = false}) async {
    _boundary?.cancel();
    final ticket = accountTicket, request = ++_request;
    bool valid() => ownsTicket(ticket) && request == _request;
    if (!boundaryOnly) setState(() => _loading = true);
    // Each successful section survives a failure in the other section.
    await Future.wait([
      () async {
        try {
          final list = await _repo.list();
          if (!valid()) return;
          if (currentAccountId != null &&
              list.items.any((b) => b.patientId != currentAccountId)) {
            throw const ConsultationFailure(403, 0);
          }
          setState(() {
            _list = list;
            _anchor = _elapsed;
            _failure = null;
          });
        } on ConsultationFailure catch (e) {
          if (valid()) setState(() => _failure = e);
        } catch (_) {
          if (valid()) {
            setState(() => _failure = const ConsultationFailure(0, 0));
          }
        }
      }(),
      if (!boundaryOnly)
        () async {
          try {
            final sessions =
                await (widget.workspace ?? consultationWorkspaceApi).mine(
                  'COMPLETED',
                );
            if (!valid()) return;
            if (sessions.any(
              (s) =>
                  s.status != 'COMPLETED' ||
                  (currentAccountId != null && s.patientId != currentAccountId),
            )) {
              throw const FormatException('Unexpected history');
            }
            setState(() {
              _completed = sessions;
              _historyError = null;
            });
          } catch (_) {
            if (valid()) {
              setState(
                () => _historyError = 'Chưa tải được các phiên đã kết thúc.',
              );
            }
          }
        }(),
    ]);
    if (valid()) {
      setState(() => _loading = false);
      _scheduleBoundary();
    }
  }

  void _scheduleBoundary() {
    _boundary?.cancel();
    final now = _now;
    if (!_visible || !_foreground || now == null) return;
    final boundaries = <DateTime>[
      for (final b in _list!.items)
        if (b.status == BookingStatus.confirmed ||
            b.status == BookingStatus.requested) ...[
          b.startsAt.subtract(const Duration(minutes: 5)),
          b.endsAt,
        ],
    ].where((t) => t.isAfter(now)).toList()..sort();
    // A stale permission or failed boundary read must recover without a pull.
    if (_list!.items.any(
      (b) =>
          b.status == BookingStatus.confirmed &&
          !b.canJoin &&
          !now.isBefore(b.startsAt.subtract(const Duration(minutes: 5))) &&
          now.isBefore(b.endsAt),
    )) {
      boundaries.add(now.add(const Duration(seconds: 2)));
      boundaries.sort();
    }
    if (boundaries.isNotEmpty) {
      _boundary = Timer(boundaries.first.difference(now), () {
        if (mounted && _visible && _foreground) {
          setState(() {});
          _load(boundaryOnly: true);
        }
      });
    }
  }

  Future<void> _join(Booking booking) async {
    syncAccount();
    if (_joining != null ||
        _now == null ||
        !bookingJoinAllowed(booking, _now!)) {
      return;
    }
    final ticket = accountTicket;
    setState(() {
      _joining = booking.id;
      _actionError = null;
    });
    try {
      final id = await _repo.join(booking.id);
      if (!ownsTicket(ticket)) return;
      await _open(id, ticket);
    } on ConsultationFailure catch (e) {
      if (!ownsTicket(ticket)) return;
      setState(() => _actionError = bookingError(e));
      await _load(); // 409/4104: refresh authority, retaining the refusal message.
    } catch (_) {
      if (ownsTicket(ticket)) {
        setState(
          () => _actionError = 'Chưa mở được phiên tư vấn. Vui lòng thử lại.',
        );
      }
    } finally {
      if (ownsTicket(ticket)) setState(() => _joining = null);
    }
  }

  Future<void> _open(String id, (String?, int) ticket) async {
    final detail = await _consultations.detail(id);
    if (!ownsTicket(ticket)) return;
    if (detail.session.id != id ||
        (currentAccountId != null &&
            detail.session.patientId != currentAccountId)) {
      throw const ConsultationFailure(403, 0);
    }
    if (detail.session.status != ConsultationStatus.active &&
        detail.session.status != ConsultationStatus.completed) {
      throw const ConsultationFailure(409, 4103);
    }
    final destination = ConsultationDestination(
      ConsultationRole.patient,
      ConsultationDestinationKind.chat,
      detail,
    );
    final handler =
        consultationDestinationHandlers[(destination.role, destination.kind)];
    if (handler != null && await handler(destination)) return;
    if (!mounted || !ownsTicket(ticket)) return;
    _visible = false;
    _boundary?.cancel();
    await Navigator.of(
      context,
    ).pushNamed(consultationChatRoute, arguments: destination);
    if (ownsTicket(ticket)) {
      _visible = true;
      await _load();
    }
  }

  Future<void> _openHistory(ConsultationHistoryEntry entry) async {
    final ticket = accountTicket;
    if (!ownsTicket(ticket)) return;
    final id = entry.sessionId;
    if (id == null || _joining != null) return;
    setState(() {
      _joining = entry.id;
      _actionError = null;
    });
    try {
      await _open(id, ticket);
    } on ConsultationFailure catch (e) {
      if (ownsTicket(ticket)) setState(() => _actionError = bookingError(e));
    } catch (_) {
      if (ownsTicket(ticket)) {
        setState(
          () => _actionError = 'Chưa mở được phiên tư vấn. Vui lòng thử lại.',
        );
      }
    } finally {
      if (ownsTicket(ticket)) setState(() => _joining = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = _now;
    final completedIds = {
      for (final s in _completed ?? <ConsultSession>[]) s.id,
    };
    final upcoming =
        [
          if (now != null)
            ..._list!.items.where(
              (b) =>
                  bookingUpcoming(b, now) &&
                  !completedIds.contains(b.sessionId),
            ),
        ]..sort((a, b) {
          final order = a.startsAt.compareTo(b.startsAt);
          return order == 0 ? a.id.compareTo(b.id) : order;
        });
    final history = consultationHistoryEntries(
      _list?.items ?? [],
      _completed ?? [],
      now ?? DateTime.fromMillisecondsSinceEpoch(0),
    );
    return Scaffold(
      backgroundColor: T.ground,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Masthead(
              kicker: 'TƯ VẤN',
              title: 'Tư vấn của tôi',
              back: true,
              trailing: '${upcoming.length} SẮP TỚI',
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(T.pageH, 16, T.pageH, 28),
                  children: [
                    Segmented(
                      const ['Sắp tới', 'Lịch sử'],
                      selected: _tab,
                      onTap: (i) => setState(() => _tab = i),
                    ),
                    if (_loading)
                      const Padding(
                        padding: EdgeInsets.only(top: 12),
                        child: LinearProgressIndicator(),
                      ),
                    if (_failure != null)
                      _error(
                        'Chưa tải được lịch hẹn. ${bookingError(_failure!)}',
                      ),
                    if (_tab == 1 && _historyError != null)
                      _error(_historyError!),
                    if (_actionError != null) _error(_actionError!),
                    if (_tab == 0) ...[
                      if (!_loading && _list != null && upcoming.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 24),
                          child: Text(
                            'Chưa có lịch hẹn sắp tới.',
                            style: serif(13.5, color: T.n700),
                          ),
                        ),
                      for (final booking in upcoming)
                        _bookingRow(booking, now!),
                    ] else ...[
                      const SizedBox(height: 14),
                      Text(
                        'Hiển thị tối đa 50 phiên đã kết thúc gần nhất cùng lịch hẹn đã đóng.',
                        style: serif(11.5, color: T.n600),
                      ),
                      if (!_loading &&
                          _list != null &&
                          _completed != null &&
                          history.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 24),
                          child: Text(
                            'Chưa có lịch sử tư vấn.',
                            style: serif(13.5, color: T.n700),
                          ),
                        ),
                      for (final entry in history) _historyRow(entry),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _error(String text) => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(text, style: serif(13, color: T.red)),
        TextButton(
          onPressed: _loading ? null : _load,
          child: const Text('Thử lại'),
        ),
      ],
    ),
  );

  Widget _card({
    required Key key,
    required String name,
    required String date,
    required String topic,
    required String label,
    bool confirmed = false,
    bool bad = false,
    String? reason,
    Widget? action,
    String? note,
  }) => Container(
    key: key,
    padding: const EdgeInsets.symmetric(vertical: 18),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: T.n300)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Avatar(_initials(name), size: 40),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _cardHeading(name, label, confirmed, bad),
                  const SizedBox(height: 4),
                  Text(date, style: serif(13)),
                  const SizedBox(height: 3),
                  Text(topic, style: serif(12.5, color: T.n700)),
                  if (reason != null && reason.isNotEmpty)
                    Text('Lý do: $reason', style: serif(12, color: T.red)),
                  if (note != null) Text(note, style: serif(12, color: T.n600)),
                ],
              ),
            ),
          ],
        ),
        if (action != null) ...[const SizedBox(height: 14), action],
      ],
    ),
  );

  Widget _cardHeading(String name, String label, bool confirmed, bool bad) {
    final nameWidget = Text(name, style: serif(15.5, weight: FontWeight.w600));
    final badge = Tag(
      label,
      bg: confirmed
          ? T.greenTint
          : bad
          ? T.redTint
          : T.n200,
      fg: confirmed
          ? T.green
          : bad
          ? T.red
          : T.n600,
    );
    return MediaQuery.textScalerOf(context).scale(14) > 15.4
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [nameWidget, const SizedBox(height: 4), badge],
          )
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: nameWidget),
              const SizedBox(width: 8),
              badge,
            ],
          );
  }

  Widget _bookingRow(Booking b, DateTime now) {
    final allowed = bookingJoinAllowed(b, now);
    final before = now.isBefore(
      b.startsAt.subtract(const Duration(minutes: 5)),
    );
    final label = _joining == b.id
        ? 'Đang vào phiên…'
        : allowed
        ? 'Vào phiên'
        : before
        ? 'Vào phiên · mở lúc ${bookingHour(b.startsAt.subtract(const Duration(minutes: 5)))}'
        : 'Vào phiên · chưa khả dụng';
    return _card(
      key: ValueKey('booking-${b.id}'),
      name: b.pharmacistName,
      date: '${bookingTime(b.startsAt)} – ${bookingHour(b.endsAt)}',
      topic: b.topic,
      label: bookingStatusLabel(b.status),
      confirmed: b.status == BookingStatus.confirmed,
      action: b.status == BookingStatus.confirmed
          ? Semantics(
              button: true,
              enabled: allowed && _joining == null,
              child: allowed
                  ? PrimaryButton(
                      label,
                      onTap: _joining == null ? () => _join(b) : null,
                      color: _joining == null ? T.green : T.n400,
                    )
                  : SecondaryButton(label, border: T.n400, text: T.n600),
            )
          : null,
    );
  }

  Widget _historyRow(ConsultationHistoryEntry entry) {
    final session = entry.session, booking = entry.booking;
    return _card(
      key: ValueKey('history-${entry.id}'),
      name: session?.pharmacistName ?? booking!.pharmacistName,
      date: entry.date == null
          ? 'Chưa có thời điểm kết thúc'
          : '${session != null ? 'Kết thúc · ' : ''}${bookingTime(entry.date!)}',
      topic: session?.topic ?? booking!.topic,
      label: session != null
          ? 'Đã kết thúc'
          : bookingStatusLabel(booking!.status),
      bad:
          booking?.status == BookingStatus.rejected ||
          booking?.status == BookingStatus.cancelled,
      reason: booking?.rejectReason,
      note: session != null && booking != null
          ? 'Lịch hẹn · ${bookingTime(booking.startsAt)}'
          : null,
      action: entry.sessionId == null
          ? null
          : SecondaryButton(
              _joining == entry.id ? 'Đang mở…' : 'Xem phiên tư vấn',
              onTap: _joining == null ? () => _openHistory(entry) : null,
            ),
    );
  }
}
