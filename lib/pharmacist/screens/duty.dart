import '../../prototype/design.dart' show ClinicalChoiceRow, ClinicalChoiceSheet;
// Group C — Duty console (UC 55 On/Off Duty, UC 79 analytics).
// BR-59: a single manual toggle, green on duty and red off duty.
import 'dart:async';
import 'package:flutter/foundation.dart' show kDebugMode, listEquals;
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../features/notifications/inbox_view.dart' show NotificationBell;
import '../data/backend.dart';
import '../data/earnings_repo.dart';
import '../data/pharmacist_repo.dart';
import '../setup_tour.dart';
import '../data/session.dart';
import '../design.dart';
import '../../features/consultation/booking_api.dart';
import '../../features/consultation/consultation_api.dart';
import '../../features/consultation/consultation_runtime.dart';
import '../../features/consultation/consultation_queue_controller.dart';
import '../../features/consultation/consultation_repository.dart';
import '../../features/consultation/consultation_routing.dart';
import 'consult_room.dart' show ActiveConsultations, ActiveConsultationsState;
import 'plan_call_inbox.dart';
import '../../features/consultation/plan_call_api.dart';
import '../tab_shell.dart';

/// 11 · Trang chủ — duty console. Tab **Ca trực**. Một màn, hai trạng thái
/// theo `pharmacist_profiles.on_duty` (BR-59): xanh Trong ca, đỏ Ngoài ca.
/// Route `p12` (ngoài ca) dựng đúng màn này: trạng thái nằm ở dữ liệu chứ
/// không ở route, nên mở app lúc đang ngoài ca thấy đỏ như bệnh nhân thấy.
class P11DutyConsole extends StatefulWidget {
  /// Thay cho Supabase trong test.
  final Future<PharmProfile> Function()? load;
  final Future<void> Function(bool onDuty)? save;
  final Future<PharmacistDutyState> Function(String action)? duty;
  final Future<DutyNumbers> Function()? loadNumbers;
  /// (số yêu cầu ở trang đầu, còn trang sau không).
  final Future<(int, bool)> Function()? loadPending;
  final ConsultationQueueRepository? pendingRepository;
  final Stream<ConsultationPush>? pendingPushes;
  final Future<List<ConsultSession>> Function()? loadCompleted;
  final Future<int> Function()? loadRequestedBookings;
  final Future<List<Period>> Function()? loadPeriods;
  final PlanCallApi? planCalls;
  const P11DutyConsole({
    super.key,
    this.load,
    this.save,
    this.duty,
    this.loadNumbers,
    this.loadPending,
    this.pendingRepository,
    this.pendingPushes,
    this.loadCompleted,
    this.loadRequestedBookings,
    this.loadPeriods,
    this.planCalls,
  });
  @override
  State<P11DutyConsole> createState() => _P11DutyConsoleState();
}

class _P11DutyConsoleState extends State<P11DutyConsole>
    with WidgetsBindingObserver, PharmacistTabRefresh<P11DutyConsole> {
  /// Ca trực làm mới mọi thứ mỗi 5 giây khi đang hiện (trạng thái ca, số liệu đầu màn, phiên đã xong, lịch hẹn,
  /// khung giờ). Yêu cầu chờ, "Phiên đang mở" và "Gọi theo gói" đã tự hỏi mỗi 5 giây nên không hỏi lại ở đây.
  @override
  Future<void> refreshTick() async {
    if (_saving) return;
    await Future.wait([_fetch(), _fetchNumbers(), _fetchExtras()]);
  }

  @override
  Future<void> refreshTab() async {
    if (_saving) return;
    await Future.wait([
      _fetch(), _fetchNumbers(), _fetchExtras(),
      if (_requests != null) _requests.reconcile(),
      if (_activeKey.currentState != null) _activeKey.currentState!.refresh(),
      if (_planKey.currentState != null) _planKey.currentState!.refresh(),
    ]);
  }
  late final _load = widget.load ?? PharmacistRepo.profile;
  late final _save = widget.save ?? (bool onDuty) async {
    if (widget.duty == null) {
      await PharmacistRepo.setDuty(onDuty);
    } else {
      await _dutyApi(onDuty ? 'START' : 'STOP');
    }
  };
  late final Future<PharmacistDutyState> Function(String) _dutyApi =
      widget.duty ?? PharmacistRepo.duty;
  bool get _readsDutyState => widget.duty != null || (widget.load == null && Backend.ready);
  PharmacistDutyState? _dutyState;
  late final _loadNumbers = widget.loadNumbers ?? EarningsRepo.duty;
  late final _loadPending = widget.loadPending ?? _defaultPending;
  late final _loadCompleted = widget.loadCompleted ?? _defaultCompleted;
  late final _loadBookings = widget.loadRequestedBookings ?? _defaultBookings;
  late final _loadPeriods = widget.loadPeriods ?? PharmacistRepo.periods;
  PharmProfile? _profile;
  final _activeKey = GlobalKey<ActiveConsultationsState>();
  final _planKey = GlobalKey<PlanCallInboxState>();
  late final _requests = widget.loadPending != null
      ? null
      : ConsultationQueueController(
          widget.pendingRepository ?? consultationRepository,
          pushes: widget.pendingPushes ?? consultationRouter.events,
          reconnections: consultationReconnections,
          accounts: consultationRouter.accounts,
        );
  bool _foreground = true, _tabVisible = true, _routeVisible = true;

  void _pendingChanged() {
    final requests = _requests!;
    final next = requests.accountValid && requests.authorized && requests.error == null
        ? (requests.items.length, false)
        : null;
    if (mounted && _pending != next) setState(() => _pending = next);
  }

  void _pendingVisibility() =>
      _requests?.setVisible(_foreground && _tabVisible && _routeVisible);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tabVisible = PharmacistTabActivity.of(context) ?? true;
    _routeVisible = ModalRoute.isCurrentOf(context) ?? true;
    _pendingVisibility();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _pendingVisibility();
    if (_foreground && _tabVisible) unawaited(_fetch());
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _requests?.removeListener(_pendingChanged);
    _requests?.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
  int _profileRead = 0;
  final _extraKeys = <String, Object>{};
  Object? _numbersKey;

  /// Số yêu cầu chờ nhận ('+' khi còn trang sau), phiên đã xong hôm nay, lịch hẹn
  /// chờ duyệt, khung giờ hôm nay. null = đang tải hoặc hỏng: hiện "—" / ẩn.
  (int, bool)? _pending;
  int? _completed;
  int? _bookings;
  List<Period>? _periods;

  static Future<V> _online<V>(Future<V> Function() f) async {
    if (!Backend.ready) throw const PharmError('offline');
    return f();
  }

  static Future<(int, bool)> _defaultPending() => _online(() async {
        final page = await consultationRepository.pending();
        return (page.items.length, page.nextCursor != null);
      });

  static Future<List<ConsultSession>> _defaultCompleted() =>
      _online(() => ConsultationApi().mine('COMPLETED'));

  static Future<int> _defaultBookings() => _online(() async =>
      (await bookingRepository.list(status: BookingStatus.requested)).items.length);

  /// Mỗi khối tải riêng: hỏng khối nào chỉ mất khối đó, không chặn nút trực.
  Future<void> _fetchExtras() async {
    Future<void> run<V>(String name, Future<V> Function() f,
        Object Function(V) signature, void Function(V v) set) async {
      try {
        final v = await f();
        if (!mounted) return;
        final key = signature(v), previous = _extraKeys[name];
        if (previous == key ||
            (previous is List && key is List && listEquals(previous, key))) {
          return;
        }
        setState(() { _extraKeys[name] = key; set(v); });
      } catch (_) {}
    }

    await Future.wait([
    if (widget.loadPending != null)
      run('pending', _loadPending, (v) => v, (v) => _pending = v),
    run('completed', _loadCompleted,
      (v) => v.where((x) => x.endedAt != null && vnDay(x.endedAt) == vnDay()).length, (v) {
      final today = vnDay();
      _completed = v.where((x) => x.endedAt != null && vnDay(x.endedAt) == today).length;
    }),
    run('bookings', _loadBookings, (v) => v, (v) => _bookings = v),
    run('periods', _loadPeriods,
      (v) => [for (final p in v) (p.id, p.weekday, p.startsAt, p.endsAt)], (v) => _periods = v),
    ]);
  }

  /// Yêu cầu dùng lượt đang chờ (đếm chung vào nút "Yêu cầu tư vấn", thẻ nằm ở p15 — fix #2).
  int _planPending = 0;

  /// Ngoài ca không hỏi (máy chủ cũng chỉ cho người trong ca thấy): không đếm số cũ.
  int get _plan => _onDuty ? _planPending : 0;

  String _pendingText() {
    final p = _pending;
    if (p == null) return _plan > 0 ? '$_plan' : '—';
    return '${p.$1 + _plan}${p.$2 ? '+' : ''}';
  }

  /// "Khung giờ hôm nay: 08:00 — 12:00, 14:00 — 18:00" (thứ 1 = T2 … 7 = CN, giờ VN).
  String _windowsText() {
    final all = _periods;
    if (all == null) return 'Khung giờ hôm nay: —';
    final today = all.where((p) => p.weekday == vnDay().weekday).map((p) => p.label);
    return today.isEmpty
        ? 'Hôm nay không có khung giờ nhận lịch hẹn'
        : 'Khung giờ hôm nay: ${today.join(', ')}';
  }

  /// null khi đang tải hoặc tải hỏng: các ô số hiện "—".
  DutyNumbers? _numbers;
  bool _onDuty = false;
  bool _saving = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _foreground = WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    _requests?.addListener(_pendingChanged);
    _fetch();
    _fetchNumbers();
    _fetchExtras();
  }

  /// Tách khỏi [_fetch]: số liệu hỏng không được chặn nút trực.
  Future<void> _fetchNumbers() async {
    try {
      final n = await _loadNumbers();
      final p = n.failedPayout;
      final key = (n.sessions.map((s) => '${s.$1.toIso8601String()}:${s.$2}').join(','),
          p == null ? null : (p.id, p.attempts, p.failureReason));
      if (mounted && key != _numbersKey) {
        setState(() { _numbers = n; _numbersKey = key; });
      }
    } catch (_) {
      // Giữ "—"; P29 là nơi báo lỗi thu nhập đầy đủ.
    }
  }

  Future<void> _fetch() async {
    final read = ++_profileRead;
    try {
      final (p, duty) = await (
        _load(),
        _readsDutyState
            ? _dutyApi('STATUS')
            : Future<PharmacistDutyState?>.value(),
      ).wait;
      final onDuty = duty == null ? p.onDuty : duty == PharmacistDutyState.on;
      if (!mounted || read != _profileRead || _saving) return;
      if (!_failed && _profile?.fullName == p.fullName &&
          _profile?.suspended == p.suspended &&
          _profile?.licenceNumber == p.licenceNumber &&
          _profile?.ratingAvg == p.ratingAvg && _profile?.ratingCount == p.ratingCount &&
          _profile?.slotMinutes == p.slotMinutes && _onDuty == onDuty && _dutyState == duty) {
        return;
      }
      setState(() {
        _profile = p;
        _onDuty = onDuty;
        _dutyState = duty;
        _failed = false;
      });
    } catch (_) {
      if (mounted && read == _profileRead) setState(() => _failed = true);
    }
  }

  Future<void> _setDuty(bool value) async {
    if (_saving) return;
    final setup = PharmacistSetup.of(context);
    if (value == _onDuty) {
      if (value) setup?.tap(PharmacistSetupStep.duty);
      return;
    }
    final showAfterSave = _readsDutyState || (value && setup?.step == PharmacistSetupStep.duty);
    _profileRead++;
    setState(() {
      if (!showAfterSave) _onDuty = value;
      _saving = true;
    });
    try {
      PharmacistDutyState? saved;
      if (_readsDutyState && widget.save == null) {
        saved = await _dutyApi(value ? 'START' : 'STOP');
      } else {
        await _save(value);
      }
      if (mounted) {
        if (showAfterSave) {
          setState(() {
            _onDuty = saved == null ? value : saved == PharmacistDutyState.on;
            _dutyState = saved ?? _dutyState;
          });
        }
        if (_onDuty) setup?.tap(PharmacistSetupStep.duty);
        _fetchExtras();
      }
    } on PharmError catch (e) {
      if (mounted) {
        setState(() => _onDuty = !value);
        notify(context, e.message, bad: true);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
      if (mounted && _readsDutyState) await _fetch();
    }
  }

  Future<void> _changeDeviceDuty(String action) async {
    if (_saving) return;
    ++_profileRead;
    setState(() => _saving = true);
    try {
      final saved = await _dutyApi(action);
      if (mounted) {
        setState(() {
          _dutyState = saved;
          _onDuty = saved == PharmacistDutyState.on;
        });
      }
    } on PharmError catch (e) {
      if (mounted) notify(context, e.message, bad: true);
    } finally {
      if (mounted) {
        setState(() => _saving = false);
        await _fetch();
      }
    }
  }

  /// p13 không tự lưu: nó trả về lựa chọn, màn này lưu.
  Future<void> _openToggle() async {
    // Không `pushNamed<bool>`: onGenerateRoute dựng route `<dynamic>`, ép kiểu
    // sang Route<bool?> là lỗi lúc chạy.
    final picked = await Navigator.of(context).pushNamed('p13', arguments: _onDuty);
    if (picked is bool) await _setDuty(picked);
  }

  @override
  Widget build(BuildContext context) {
    final p = _profile;
    if (p == null) {
      return PScreen(
        bg: T.shell,
        onRefresh: refreshPage,
        bottom: const PharmTabBar(active: 'p11'),
        // Đầu màn giữ chỗ lúc tải: đổi tab sang đây không làm thanh trên nháy.
        top: const PharmTopBar(kicker: '', title: 'Ca trực'),
        body: _failed
            ? Column(children: [
                Text('Chưa tải được trạng thái trực.', style: serif(14, color: T.n700)),
                const SizedBox(height: 12),
                Btn.outline('Thử lại', onTap: () {
                  setState(() => _failed = false);
                  _fetch();
                }),
              ])
            : const Padding(
                padding: EdgeInsets.only(top: 40),
                child: Center(child: CircularProgressIndicator(color: T.primary))),
      );
    }
    final name = p.fullName.isNotEmpty ? p.fullName : currentSession.value.fullName;
    // BR-12 · đang tạm ngưng thì không đổi trạng thái, giống p07.
    final toggle = p.suspended || _saving ? null : _openToggle;
    return AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 280),
      child: KeyedSubtree(
        key: ValueKey(_onDuty),
        child: _onDuty ? _onDutyView(name, toggle) : _offDutyView(p, name, toggle),
      ),
    );
  }

  // ponytail: Expanded — the three stats share the row width like the CSS flex row.
  Widget _inlineStat(String label, Widget value) => Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: serif(13, color: T.n700)),
            const SizedBox(height: 2),
            // Số tiền bảy chữ số không vừa một phần ba hàng ở 390 px.
            FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: value),
          ],
        ),
      );

  /// Nút trực ở chân màn. [toggle] null khi đang tạm ngưng hoặc đang lưu.
  Widget _dutyButton(bool onDuty, VoidCallback? toggle) {
    if (_dutyState == PharmacistDutyState.confirm) {
      return Column(mainAxisSize: MainAxisSize.min, children: [
        Btn('Tôi vẫn đang trực', busy: _saving, enabled: !_saving,
            onTap: () => _changeDeviceDuty('CONFIRM')),
        const SizedBox(height: 8),
        Btn.outline('Ra ca', enabled: !_saving, onTap: () => _changeDeviceDuty('STOP')),
      ]);
    }
    if (_dutyState == PharmacistDutyState.otherDevice) {
      return Btn('Chuyển ca sang máy này', busy: _saving, enabled: !_saving,
          onTap: () => _changeDeviceDuty('TAKEOVER'));
    }
    final setup = PharmacistSetup.of(context);
    final showStart = !onDuty || setup?.step == PharmacistSetupStep.duty;
    return !showStart
      ? Btn.outline('Ra ca',
          color: T.redDeep,
          icon: PhosphorIconsRegular.power,
          busy: _saving,
          enabled: toggle != null,
          onTap: toggle)
      : Btn('Vào ca',
          key: setup?.anchor(PharmacistSetupStep.duty),
          icon: PhosphorIconsRegular.broadcast,
          busy: _saving,
          enabled: toggle != null,
          onTap: toggle == null ? null : () => _setDuty(true));
  }

  /// null khi chưa có số liệu.
  int? _sessions(int Function(DutyNumbers n) pick) {
    final n = _numbers;
    return n == null ? null : pick(n);
  }

  int? _earned(int Function(DutyNumbers n) pick) {
    final n = _numbers;
    return n == null ? null : pick(n);
  }

  /// Số tiền không kèm " đ" — đơn vị vẽ nhỏ riêng.
  static String _money(int v) => vnd(v).replaceAll(' đ', '');

  Widget _payoutTodo(Payout po) => _Todo(
        onTap: () => go(context, 'p33', po.id),
        arrow: T.red,
        child: RichText(
          text: TextSpan(
            style: serif(15, color: T.redDeep),
            children: [
              TextSpan(text: 'Kỳ T${_two(po.period.month)} · '),
              TextSpan(text: vnd(po.netVnd), style: serif(15, weight: FontWeight.w700, color: T.redDeep)),
              TextSpan(text: po.attempts < 3 ? ' · chuyển lỗi, hệ thống thử lại' : ' · chuyển lỗi, Admin đang xử lý'),
            ],
          ),
        ),
      );

  Widget _big(String v, {String? unit, Color color = T.ink, String? unit2, String? v2}) =>
      RichText(
        text: TextSpan(
          text: v,
          style: serif(22, weight: FontWeight.w700, color: color, tabular: true),
          children: [
            if (unit != null) TextSpan(text: unit, style: serif(13, color: T.n700)),
            if (v2 != null)
              TextSpan(
                  text: v2,
                  style: serif(22, weight: FontWeight.w700, color: color, tabular: true)),
            if (unit2 != null) TextSpan(text: unit2, style: serif(13, color: T.n700)),
          ],
        ),
      );

  static const _weekdays = ['Thứ Hai', 'Thứ Ba', 'Thứ Tư', 'Thứ Năm', 'Thứ Sáu', 'Thứ Bảy', 'Chủ Nhật'];

  Widget _header(String name) {
    final date = vnDay();
    return InkHeader(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(T.pageH, 8, T.pageH, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('Ca trực', style: serif(27, weight: FontWeight.w600, height: 1.25)),
                ),
                NotificationBell(onTap: () => go(context, 'p55')),
              ],
            ),
            Wrap(
              spacing: 10,
              runSpacing: 4,
              children: [
                if (name.isNotEmpty)
                  Text(name, style: serif(13, weight: FontWeight.w600)),
                Text('${_weekdays[date.weekday - 1]}, ${date.day} tháng ${date.month}',
                    style: serif(13, color: T.n700)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _dutyCard(bool on, Widget details) => ShellCard(
        color: on ? T.tint : T.ground,
        radius: 16,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PharmIllustratedContent(
              art: ClinicalArt.pharmacistDuty,
              size: 80,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DutyStatus(on),
                  const SizedBox(height: 6),
                  Text(
                    on
                        ? 'Đang nhận yêu cầu tư vấn tức thì.'
                        : 'Tạm dừng nhận tư vấn tức thì. Lịch hẹn vẫn diễn ra.',
                    style: serif(14, color: T.n700, height: 1.4),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            const Divider(color: T.n200, height: 1),
            const SizedBox(height: 12),
            details,
          ],
        ),
      );

  Widget _pendingCard() => ShellCard(
        color: T.ground,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        child: PharmLinkRow(
          icon: PhosphorIconsRegular.tray,
          title: '${_pendingText()} yêu cầu đang chờ',
          onTap: () async {
            await go(context, 'p15');
            if (mounted) _fetchExtras();
          },
        ),
      );

  Widget _todayStats() => Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => go(context, 'p14'),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _inlineStat(
                  'Phiên đã tính phí',
                  _CountUp(_sessions((n) => n.payableOn(vnDay())),
                      (v, ready) => _big(v, unit: ready ? ' phiên' : null)),
                ),
                const SizedBox(width: 12),
                _inlineStat(
                  'Thu nhập hôm nay',
                  _CountUp(_earned((n) => n.earnedOn(vnDay())),
                      format: _money, step: 1000,
                      (v, ready) => _big(v, unit: ready ? ' đ' : null)),
                ),
                const SizedBox(width: 12),
                _inlineStat(
                  'Thu nhập tháng ${vnMonth().month}',
                  _CountUp(_earned((n) => n.earnedIn(vnMonth())),
                      format: _money, step: 1000,
                      (v, ready) => _big(v, unit: ready ? ' đ' : null)),
                ),
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: Icon(PhosphorIconsRegular.caretRight, size: 16, color: T.n700),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _onDutyView(String name, VoidCallback? toggle) => PScreen(
        bg: T.shell,
        onRefresh: refreshPage,
        bottom: const PharmTabBar(active: 'p11'),
        top: _header(name),
        body: PharmTabContent(
          child: gap(12, [
            _dutyCard(true, _todayStats()),
            if ((_pending?.$1 ?? 0) + _plan > 0) _pendingCard(),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PlanCallInbox(
                  key: _planKey,
                  api: widget.planCalls ?? planCallApi,
                  active: _onDuty &&
                      _foreground &&
                      _tabVisible &&
                      _routeVisible &&
                      (widget.planCalls != null || Backend.ready),
                  onAccepted: openAcceptedPlanSession,
                  headless: true,
                  onCount: (count) {
                    if (mounted && count != _planPending) setState(() => _planPending = count);
                  },
                ),
                const SectionHead('Phiên đang mở'),
                ActiveConsultations(key: _activeKey, emptyText: 'Chưa có ca đang tư vấn.'),
                const SizedBox(height: 6),
                Text('Đã kết thúc hôm nay: ${_completed ?? '—'} phiên tư vấn',
                    style: serif(13, color: T.n700)),
              ],
            ),
            const _DrugSearchEntry(),
            // DFOI-457: lối vào hộp đơn thuốc p59 (dev đặt bằng NavRow; ở đây theo kiểu thẻ của UI 2.1).
            const _OrdersEntry(),
            if ((_bookings ?? 0) > 0 || _numbers?.failedPayout != null)
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SectionHead('Việc cần làm'),
                  if ((_bookings ?? 0) > 0)
                    _Todo(
                      onTap: () => goTab(context, 'p46'),
                      child: RichText(
                        text: TextSpan(
                          style: serif(14),
                          children: [
                            TextSpan(text: '$_bookings lịch hẹn',
                                style: serif(14, weight: FontWeight.w700)),
                            const TextSpan(text: ' chờ duyệt'),
                          ],
                        ),
                      ),
                    ),
                  if (_numbers?.failedPayout case final payout?) _payoutTodo(payout),
                ],
              ),
          ]),
        ),
        footer: PharmTabContent(child: _dutyButton(true, toggle)),
      );

  Widget _offDutyView(PharmProfile p, String name, VoidCallback? toggle) => PScreen(
        bg: T.shell,
        onRefresh: refreshPage,
        bottom: const PharmTabBar(active: 'p11'),
        top: _header(name),
        body: PharmTabContent(
          child: gap(12, [
            if (_dutyState == PharmacistDutyState.confirm ||
                _dutyState == PharmacistDutyState.otherDevice)
              ShellCard(
                child: Text(
                  _dutyState == PharmacistDutyState.confirm
                      ? 'Yêu cầu mới đang tạm dừng. Xác nhận để tiếp tục ca trực.'
                      : 'Một thiết bị khác đang giữ ca trực của bạn.',
                ),
              )
            else
              _dutyCard(false,
                  Text(_windowsText(), style: serif(13, color: T.n700, height: 1.4))),
            const _DrugSearchEntry(),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SectionHead('Tổng kết',
                    trailing: TextButton(onPressed: () => go(context, 'p14'), child: const Text('Chi tiết'))),
                ShellCard(
                  color: T.ground,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _inlineStat(
                        'Phiên tính phí hôm qua',
                        _CountUp(_sessions((n) => n.payableOn(_yesterday())),
                            (v, ready) => _big(v, unit: ready ? ' phiên' : null)),
                      ),
                      const SizedBox(width: 12),
                      _inlineStat(
                        'Thu nhập hôm qua',
                        _CountUp(_earned((n) => n.earnedOn(_yesterday())),
                            format: _money, step: 1000,
                            (v, ready) => _big(v, unit: ready ? ' đ' : null)),
                      ),
                    ],
                  ),
                ),
                PharmLinkRow(
                  icon: PhosphorIconsRegular.coins,
                  title: 'Thu nhập tháng ${vnMonth().month}',
                  subtitle: switch (_earned((n) => n.earnedIn(vnMonth()))) {
                    final int amount => vnd(amount),
                    null => '—',
                  },
                  onTap: () => goTab(context, 'p29'),
                ),
                const Divider(height: 1, color: T.n200),
                PharmLinkRow(
                  icon: PhosphorIconsRegular.star,
                  title: 'Đánh giá của tôi',
                  subtitle: p.ratingCount == 0 ? null : p.ratingAvg.toStringAsFixed(1),
                  onTap: () => go(context, 'p27'),
                ),
              ],
            ),
          ]),
        ),
        footer: PharmTabContent(child: _dutyButton(false, toggle)),
      );

}

String _two(int n) => n.toString().padLeft(2, '0');

DateTime _yesterday() {
  final t = vnDay();
  return DateTime(t.year, t.month, t.day - 1);
}

/// Trông như ô nhập nhưng là lối vào: chạm là mở p35 với bàn phím bật sẵn.
/// Tra thuốc là việc dược sĩ làm nhiều nhất trong ca.
class _DrugSearchEntry extends StatelessWidget {
  const _DrugSearchEntry();
  @override
  Widget build(BuildContext context) => ShellCard(
        color: T.ground,
        radius: 12,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: PharmLinkRow(
          icon: PhosphorIconsRegular.magnifyingGlass,
          title: 'Tra thuốc',
          subtitle: 'Tên thuốc, hoạt chất hoặc số đăng ký',
          onTap: () => go(context, 'p35'),
        ),
      );
}

class _OrdersEntry extends StatelessWidget {
  const _OrdersEntry();
  @override
  Widget build(BuildContext context) => ShellCard(
        color: T.ground,
        radius: 12,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: PharmLinkRow(
          key: const ValueKey('p11-orders'),
          icon: PhosphorIconsRegular.package,
          title: 'Đơn thuốc',
          subtitle: 'Nhận, báo giá và giao đơn của khách',
          onTap: () => go(context, 'p59'),
        ),
      );
}

/// Số đếm từ 0 lên [value] khi số liệu về; đổi số sau đó thì chạy từ số cũ
/// sang số mới. `null` (đang tải / tải hỏng) → "—", `ready` false để màn gọi
/// bỏ đơn vị. Số trung gian làm tròn theo [step] cho đỡ nhảy lẻ (tiền: 1.000).
class _CountUp extends StatelessWidget {
  final int? value;
  final String Function(int v) format;
  final int step;
  final Widget Function(String text, bool ready) builder;
  const _CountUp(this.value, this.builder, {this.format = _plain, this.step = 1});
  static String _plain(int v) => '$v';
  @override
  Widget build(BuildContext context) {
    final v = value;
    if (v == null) return builder('—', false);
    if (MediaQuery.disableAnimationsOf(context)) return builder(format(v), true);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: v.toDouble()),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeOutCubic,
      builder: (_, x, _) =>
          builder(format(x >= v ? v : (x / step).round() * step), true),
    );
  }
}

class _Todo extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final Color arrow;
  const _Todo({required this.child, this.onTap, this.arrow = T.n700});
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: T.shell, borderRadius: BorderRadius.circular(20)),
          child: Row(
            children: [
              Expanded(child: child),
              const SizedBox(width: 10),
              Icon(PhosphorIconsRegular.caretRight, size: 20, color: arrow),
            ],
          ),
        ),
      );
}

/// 13 · Trạng thái trực — the single manual On Duty / Off Duty toggle
/// (UC 55, BR-59). Bottom sheet. Route argument là trạng thái hiện tại;
/// chọn xong thì pop lựa chọn (`bool`) về P11, P11 lưu. Sheet không tự lưu.
class P13DutyToggle extends StatelessWidget {
  const P13DutyToggle({super.key});

  @override
  Widget build(BuildContext context) {
    final currentStatus = ModalRoute.of(context)?.settings.arguments;
    return ClinicalChoiceSheet(
      title: 'Trạng thái trực',
      description: 'Lịch hẹn đã xác nhận vẫn diễn ra theo giờ đã đặt.',
      children: [
        ClinicalChoiceRow(
          icon: PhosphorIconsRegular.broadcast,
          title: 'Trong ca',
          description: 'Nhận yêu cầu tư vấn tức thì.',
          selected: currentStatus == true,
          onTap: () => Navigator.pop(context, true),
        ),
        ClinicalChoiceRow(
          icon: PhosphorIconsRegular.power,
          title: 'Ngoài ca',
          description: 'Tạm dừng nhận yêu cầu tư vấn tức thì.',
          selected: currentStatus == false,
          onTap: () => Navigator.pop(context, false),
        ),
        if (currentStatus != false) ...[
          const SizedBox(height: 12),
          const Panel('Phiên đang mở vẫn cần bạn trả lời.'),
        ],
        if (kDebugMode)
          TextButton(
            onPressed: () => goRoot(context, 'p49'),
            child: const Text('Mô phỏng tài khoản bị tạm ngưng'),
          ),
      ],
    );
  }
}

/// 14 · Thống kê của tôi.
class P14Stats extends StatefulWidget {
  const P14Stats({super.key});

  @override
  State<P14Stats> createState() => _P14StatsState();
}

class _P14StatsState extends State<P14Stats> {
  var _today = vnDay();
  late var _sessions = _loadSessions(_today);
  late var _reviews = ConsultationApi().reviews(size: 1);

  Future<List<(DateTime, int)>> _loadSessions(DateTime today) {
    final month = DateTime(today.year, today.month);
    final weekStart = DateTime(today.year, today.month, today.day - 6);
    return EarningsRepo.consultationEarnings(
      month.isBefore(weekStart) ? month : weekStart,
    );
  }

  Future<void> _refresh() async {
    final today = vnDay();
    final sessions = _loadSessions(today);
    final reviews = ConsultationApi().reviews(size: 1);
    setState(() {
      _today = today;
      _sessions = sessions;
      _reviews = reviews;
    });
    // The two panels report their own errors through their FutureBuilders.
    try {
      await (sessions, reviews).wait;
    } on ParallelWaitError {
      return;
    }
  }

  @override
  Widget build(BuildContext context) => PScreen(
    onRefresh: _refresh,
    top: const PharmTopBar(kicker: '', title: 'Thống kê của tôi', back: true),
    body: gap(14, [
      FutureBuilder(
        future: _sessions,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const LinearProgressIndicator();
          }
          if (snapshot.hasError) {
            return _unavailable('Chưa tải được số liệu tư vấn.');
          }
          return _performance(snapshot.requireData);
        },
      ),
      FutureBuilder(
        future: _reviews,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const LinearProgressIndicator();
          }
          if (snapshot.hasError) {
            return _unavailable('Chưa tải được đánh giá.');
          }
          final reviews = snapshot.requireData;
          return ShellCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Đánh giá từ người dùng',
                  style: serif(16, weight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Text(
                  reviews.ratingCount == 0
                      ? 'Chưa có đánh giá'
                      : '${reviews.ratingAvg.toStringAsFixed(1).replaceAll('.', ',')} / 5 · ${reviews.ratingCount} lượt đánh giá',
                  style: serif(14, color: T.n700),
                ),
              ],
            ),
          );
        },
      ),
    ]),
  );

  Widget _unavailable(String message) => ShellCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(message, style: serif(14, color: T.n700)),
        TextButton(onPressed: _refresh, child: const Text('Thử lại')),
      ],
    ),
  );

  Widget _performance(List<(DateTime, int)> sessions) {
    final month = DateTime(_today.year, _today.month);
    final counts = <DateTime, int>{};
    var payable = 0;
    var earned = 0;
    for (final (createdAt, amount) in sessions) {
      final day = vnDay(createdAt);
      counts.update(day, (count) => count + 1, ifAbsent: () => 1);
      if (vnMonth(createdAt) == month) {
        payable++;
        earned += amount;
      }
    }
    final days = [
      for (var offset = 6; offset >= 0; offset--)
        DateTime(_today.year, _today.month, _today.day - offset),
    ];
    final peak = days.fold<int>(0, (max, day) {
      final count = counts[day] ?? 0;
      return count > max ? count : max;
    });

    return gap(14, [
      ShellCard(
        color: T.tint,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Tháng ${month.month}/${month.year}',
              style: serif(14, weight: FontWeight.w700, color: T.primary),
            ),
            const SizedBox(height: 10),
            Text(vnd(earned), style: serif(28, weight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(
              'Thu nhập tư vấn đã ghi nhận',
              style: serif(14, color: T.n700),
            ),
            const SizedBox(height: 10),
            Text(
              '$payable phiên tính tiền',
              style: serif(15, weight: FontWeight.w700),
            ),
          ],
        ),
      ),
      ShellCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Phiên tính tiền trong 7 ngày',
              style: serif(16, weight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            if (peak == 0)
              Text(
                'Chưa có phiên tính tiền trong 7 ngày qua.',
                style: serif(14, color: T.n700),
              )
            else
              for (final day in days)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Text(
                        '${day.day}/${day.month}',
                        style: serif(13, color: T.n700),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ExcludeSemantics(
                          child: LinearProgressIndicator(
                            value: (counts[day] ?? 0) / peak,
                            minHeight: 7,
                            borderRadius: BorderRadius.circular(4),
                            backgroundColor: T.n200,
                            color: T.primary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        '${counts[day] ?? 0}',
                        semanticsLabel: '${counts[day] ?? 0} phiên',
                        style: serif(14, weight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
          ],
        ),
      ),
    ]);
  }
}
