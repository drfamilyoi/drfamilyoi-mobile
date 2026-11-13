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
  Duration get tabRefreshEvery => const Duration(seconds: 5);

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
  late final _save = widget.save ?? PharmacistRepo.setDuty;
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
      final p = await _load();
      if (!mounted || read != _profileRead || _saving) return;
      if (_profile?.fullName == p.fullName &&
          _profile?.suspended == p.suspended &&
          _profile?.licenceNumber == p.licenceNumber &&
          _profile?.ratingAvg == p.ratingAvg && _profile?.ratingCount == p.ratingCount &&
          _profile?.slotMinutes == p.slotMinutes && _onDuty == p.onDuty) {
        return;
      }
      setState(() {
        _profile = p;
        _onDuty = p.onDuty;
        _failed = false;
      });
    } on PharmError {
      if (mounted && read == _profileRead) setState(() => _failed = true);
    }
  }

  /// Đổi màu ngay rồi mới lưu; lưu hỏng thì trả về như cũ và báo lỗi.
  Future<void> _setDuty(bool value) async {
    if (_saving || value == _onDuty) return;
    _profileRead++;
    setState(() {
      _onDuty = value;
      _saving = true;
    });
    try {
      await _save(value);
      if (mounted) _fetchExtras();
    } on PharmError catch (e) {
      if (mounted) {
        setState(() => _onDuty = !value);
        notify(context, e.message, bad: true);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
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
        onRefresh: refreshPage,
        bottom: const PharmTabBar(active: 'p11'),
        // Header đen giữ chỗ lúc tải: đổi tab sang đây không làm thanh trên nháy.
        top: const InkHeader(child: SizedBox(height: 120)),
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
            microLabel(label, color: T.onInk60, size: 9, track: 0.14),
            const SizedBox(height: 2),
            // Số tiền bảy chữ số không vừa một phần ba hàng ở 390 px.
            FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: value),
          ],
        ),
      );

  /// Nút trực ở chân màn. [toggle] null khi đang tạm ngưng hoặc đang lưu.
  Widget _dutyButton(bool onDuty, VoidCallback? toggle) => onDuty
      ? Btn('Ra ca',
          bg: Colors.transparent,
          fg: T.redDeep,
          border: T.red,
          pad: 15,
          icon: PhosphorIconsDuotone.power,
          busy: _saving,
          enabled: toggle != null,
          onTap: toggle)
      : Btn('Vào ca',
          bg: T.green,
          pad: 15,
          icon: PhosphorIconsDuotone.broadcast,
          busy: _saving,
          enabled: toggle != null,
          onTap: toggle == null ? null : () => _setDuty(true));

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

  Widget _profileAvatar() => ValueListenableBuilder<PharmSession>(
        valueListenable: currentSession,
        builder: (_, session, _) => Avatar(
          session.initials,
          size: 40,
          fill: T.primary,
          border: T.accent,
          text: T.onInk,
          url: session.avatarUrl,
        ),
      );

  Widget _payoutTodo(Payout po) => _Todo(
        onTap: () => go(context, 'p33', po.id),
        arrow: T.red,
        child: RichText(
          text: TextSpan(
            style: serif(14, color: T.redDeep),
            children: [
              TextSpan(text: 'Kỳ T${_two(po.period.month)} · '),
              TextSpan(text: vnd(po.netVnd), style: serif(14, weight: FontWeight.w600, color: T.redDeep)),
              TextSpan(text: po.attempts < 3 ? ' · chuyển lỗi, hệ thống thử lại' : ' · chuyển lỗi, Admin đang xử lý'),
            ],
          ),
        ),
      );

  Widget _big(String v, {String? unit, Color color = T.onInk, String? unit2, String? v2}) =>
      RichText(
        text: TextSpan(
          text: v,
          style: serif(20, weight: FontWeight.w600, color: color, tabular: true),
          children: [
            if (unit != null) TextSpan(text: unit, style: serif(11, color: T.onInk60)),
            if (v2 != null)
              TextSpan(
                  text: v2,
                  style: serif(20, weight: FontWeight.w600, color: color, tabular: true)),
            if (unit2 != null) TextSpan(text: unit2, style: serif(11, color: T.onInk60)),
          ],
        ),
      );

  Widget _onDutyView(String name, VoidCallback? toggle) => PScreen(
        onRefresh: refreshPage,
        bottom: const PharmTabBar(active: 'p11'),
        top: InkHeader(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(T.pageH, 9, T.pageH, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _profileAvatar(),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const DutyStatus(true),
                          const SizedBox(height: 3),
                          Text(name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: serif(23,
                                  weight: FontWeight.w600,
                                  height: 1.06,
                                  color: T.onInk)),
                        ],
                      ),
                    ),
                    NotificationBell(color: T.onInk, onTap: () => go(context, 'p55')),
                  ],
                ),
                const SizedBox(height: 13),
                Container(height: 1, color: T.onInk22),
                const SizedBox(height: 11),
                GestureDetector(
                  onTap: () => go(context, 'p14'),
                  behavior: HitTestBehavior.opaque,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _inlineStat(
                          'Hôm nay',
                          _CountUp(_sessions((n) => n.payableOn(vnDay())),
                              (v, ready) => _big(v, unit: ready ? ' phiên' : null))),
                      const SizedBox(width: 18),
                      _inlineStat(
                          'Thu nhập',
                          _CountUp(_earned((n) => n.earnedOn(vnDay())),
                              format: _money,
                              step: 1000,
                              (v, ready) => _big(v, unit: ready ? ' đ' : null, color: T.accent))),
                      const SizedBox(width: 18),
                      _inlineStat(
                          'Tháng ${vnMonth().month}',
                          _CountUp(_earned((n) => n.earnedIn(vnMonth())),
                              format: _money,
                              step: 1000,
                              (v, ready) => _big(v, unit: ready ? ' đ' : null))),
                      const Padding(
                        padding: EdgeInsets.only(top: 14),
                        child: PhosphorIcon(PhosphorIconsDuotone.caretRight,
                            size: 14, color: T.onInk60),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        body: gap(15, _rise([
          const _DrugSearchEntry(),
          if ((_pending?.$1 ?? 0) + _plan > 0)
          Semantics(
            button: true,
            child: GestureDetector(
              onTap: () async {
                await go(context, 'p15');
                if (mounted) _fetchExtras();
              },
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(
                  border: Border.all(color: T.ink),
                  borderRadius: BorderRadius.circular(2),
                ),
                child: Text.rich(
                  TextSpan(children: [
                    const TextSpan(text: 'XEM YÊU CẦU TƯ VẤN · '),
                    TextSpan(text: _pendingText(), style: const TextStyle(color: T.red)),
                    const TextSpan(text: ' ĐANG CHỜ...'),
                  ]),
                  textAlign: TextAlign.center,
                  style: serif(13, weight: FontWeight.w600, color: T.ink, spacing: 0.65),
                ),
              ),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // fix #2: yêu cầu "Gọi dược sĩ ngay" / "Tư vấn miễn phí" đếm chung vào nút "Yêu cầu tư vấn" ở trên như màn
              // cũ (hỏi mỗi 5 giây khi trong ca); thẻ nằm ở p15.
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
                onCount: (n) {
                  if (mounted && n != _planPending) setState(() => _planPending = n);
                },
              ),
              const SectionHead('Phiên đang mở'),
              ActiveConsultations(key: _activeKey, emptyText: 'Chưa có ca đang tư vấn.'),
              Text('Đã kết thúc hôm nay: ${_completed ?? '—'} phiên tư vấn',
                  style: serif(12.5, color: T.n700)),
            ],
          ),
          Column(
            children: [
              if ((_bookings ?? 0) > 0 || _numbers?.failedPayout != null)
                const SectionHead('Việc cần làm'),
              if ((_bookings ?? 0) > 0)
                _Todo(
                  onTap: () => goRoot(context, 'p46'),
                  child: RichText(
                    text: TextSpan(
                      style: serif(14),
                      children: [
                        TextSpan(
                            text: '$_bookings lịch hẹn',
                            style: serif(14, weight: FontWeight.w600)),
                        const TextSpan(text: ' chờ duyệt'),
                      ],
                    ),
                  ),
                ),
              if (_numbers?.failedPayout case final po?) _payoutTodo(po),
            ],
          ),
        ])),
        footer: _dutyButton(true, toggle),
      );

  /// Ngoài ca (BR-59, đỏ) — từng là p12.
  Widget _offDutyView(PharmProfile p, String name, VoidCallback? toggle) => PScreen(
        onRefresh: refreshPage,
        bottom: const PharmTabBar(active: 'p11'),
        top: InkHeader(
          rule: T.onInk22,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(T.pageH, 9, T.pageH, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _profileAvatar(),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const DutyStatus(false),
                          const SizedBox(height: 3),
                          Text(name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: serif(23,
                                  weight: FontWeight.w600,
                                  height: 1.06,
                                  color: const Color(0xD9F3F2F2))),
                        ],
                      ),
                    ),
                    NotificationBell(color: T.onInk, onTap: () => go(context, 'p55')),
                  ],
                ),
                const SizedBox(height: 13),
                Container(height: 1, color: T.onInk22),
                const SizedBox(height: 11),
                Text(
                    'Không nhận tư vấn tức thì. Lịch hẹn vẫn diễn ra.',
                    style: serif(13, height: 1.5, color: T.onInk70)),
              ],
            ),
          ),
        ),
        body: gap(16, _rise([
          const _DrugSearchEntry(),
          Text(
              _windowsText(),
              style: serif(11.5, color: T.n700, height: 1.5)),
          // Lối vào p45 (lời nhắc đầu khung giờ) cho tới khi push gọi nó. Chỉ bản debug.
          if (kDebugMode)
            Btn.outline('Mô phỏng lời nhắc vào ca', onTap: () => go(context, 'p45')),
          Column(
            children: [
              SectionHead('Tổng kết',
                  trailing: LinkBtn('Chi tiết', size: 12, onTap: () => go(context, 'p14'))),
              const SizedBox(height: 12),
              cellGrid(cols: 2, [
                _CountUp(
                    _sessions((n) => n.payableOn(_yesterday())),
                    (v, ready) => statCell('Hôm qua', v,
                        unit: ready ? ' phiên' : null,
                        valueSize: 25,
                        valueColor: T.primary,
                        pad: const EdgeInsets.symmetric(horizontal: 13, vertical: 12))),
                _CountUp(
                    _earned((n) => n.earnedOn(_yesterday())),
                    format: _money,
                    step: 1000,
                    (v, ready) => statCell('Thu nhập', v,
                        unit: ready ? ' đ' : null,
                        valueSize: 25,
                        valueColor: T.primary,
                        pad: const EdgeInsets.symmetric(horizontal: 13, vertical: 12))),
                _CountUp(
                    _earned((n) => n.earnedIn(vnMonth())),
                    format: _money,
                    step: 1000,
                    (v, ready) => statCell('Tháng ${vnMonth().month}', v,
                        unit: ready ? ' đ' : null,
                        valueSize: 25,
                        pad: const EdgeInsets.symmetric(horizontal: 13, vertical: 12))),
                Semantics(button: true, label: 'Đánh giá của tôi', child: InkWell(
                  onTap: () => go(context, 'p27'), child: statCell('Đánh giá',
                    p.ratingCount == 0 ? '—' : p.ratingAvg.toStringAsFixed(1),
                    valueSize: 25,
                    pad: const EdgeInsets.symmetric(horizontal: 13, vertical: 12)))),
              ]),
            ],
          ),
        ])),
        footer: _dutyButton(false, toggle),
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
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: 'Tra thuốc',
        child: GestureDetector(
          onTap: () => go(context, 'p35'),
          behavior: HitTestBehavior.opaque,
          child: Container(
            height: 46,
            padding: const EdgeInsets.symmetric(horizontal: 13),
            decoration: BoxDecoration(
              color: T.n200,
              border: Border.all(color: T.n300),
              borderRadius: BorderRadius.circular(2),
            ),
            child: Row(
              children: [
                const PhosphorIcon(PhosphorIconsDuotone.magnifyingGlass,
                    size: 18, color: T.n700),
                const SizedBox(width: 10),
                Expanded(
                  child: Text('Tra thuốc, hoạt chất, số đăng ký',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: serif(14, color: T.n700)),
                ),
              ],
            ),
          ),
        ),
      );
}

/// Bọc từng khối của trang chủ để chúng hiện lần lượt.
List<Widget> _rise(List<Widget> blocks) =>
    [for (final (i, b) in blocks.indexed) _Rise(order: i, child: b)];

/// Mờ → rõ và trượt lên 10 px, khối sau trễ hơn khối trước 70 ms. Chạy một lần
/// khi khối được dựng (mở màn hoặc đổi trạng thái trực), không chạy lại khi
/// số liệu cập nhật.
class _Rise extends StatelessWidget {
  final int order;
  final Widget child;
  const _Rise({required this.order, required this.child});
  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    const run = 380, step = 70;
    final total = run + step * order;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      curve: Interval(step * order / total, 1, curve: Curves.easeOutCubic),
      child: child,
      builder: (_, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, 10 * (1 - t)), child: child),
      ),
    );
  }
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
  const _Todo({required this.child, this.onTap, this.arrow = T.primary});
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration:
              const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300))),
          child: Row(
            children: [
              Expanded(child: child),
              const SizedBox(width: 10),
              PhosphorIcon(PhosphorIconsDuotone.arrowRight, size: 17, color: arrow),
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

  Widget _option(BuildContext context,
          {required dynamic icon,
          required String title,
          required String desc,
          required bool value,
          required Color color,
          bool selected = false}) =>
      GestureDetector(
        onTap: () => Navigator.of(context).pop(value),
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: selected ? color.withValues(alpha: 0.08) : null,
            border: Border.all(color: selected ? color : T.n300),
            borderRadius: BorderRadius.circular(2),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PhosphorIcon(icon, size: 22, color: selected ? color : T.n800),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: serif(16,
                            weight: FontWeight.w600,
                            color: selected ? color : T.ink)),
                    const SizedBox(height: 2),
                    Text(desc,
                        style: serif(12.5, height: 1.45, color: T.n700)),
                  ],
                ),
              ),
              if (selected) ...[
                const SizedBox(width: 8),
                PhosphorIcon(PhosphorIconsDuotone.checkCircle, size: 20, color: color),
              ],
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final arg = ModalRoute.of(context)?.settings.arguments;
    final onDuty = arg is bool ? arg : null;
    return Scaffold(
        backgroundColor: Colors.transparent,
        body: Stack(
          children: [
            GestureDetector(
              onTap: () => back(context),
              child: Container(color: T.scrim),
            ),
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
                      const SizedBox(height: 14),
                      microLabel('Duty status · UC 55',
                          color: T.primary, size: 10, track: 0.19),
                      const SizedBox(height: 5),
                      Text('Trạng thái trực',
                          style: serif(24, weight: FontWeight.w600, height: 1.1)),
                      const SizedBox(height: 16),
                      _option(context,
                          icon: PhosphorIconsDuotone.broadcast,
                          title: 'Trong ca',
                          desc:
                              'Bệnh nhân đã thanh toán gọi hoặc nhắn cho bạn ngay.',
                          value: true,
                          color: T.green,
                          selected: onDuty == true),
                      const SizedBox(height: 9),
                      _option(context,
                          icon: PhosphorIconsDuotone.power,
                          title: 'Ngoài ca',
                          desc:
                              'Không nhận yêu cầu tức thì.',
                          value: false,
                          color: T.red,
                          selected: onDuty == false),
                      const SizedBox(height: 15),
                      Panel.neutral('',
                          icon: PhosphorIconsDuotone.calendarCheck,
                          child: RichText(
                            text: TextSpan(
                              style: serif(12, height: 1.5, color: T.n800),
                              children: [
                                TextSpan(
                                    text: 'Lịch hẹn đã xác nhận',
                                    style: serif(12,
                                        weight: FontWeight.w600,
                                        height: 1.5,
                                        color: T.n800)),
                                const TextSpan(text: ' không bị ảnh hưởng.'),
                              ],
                            ),
                          )),
                      // Chỉ cảnh báo khi lựa chọn có thể là ra ca. Câu chung
                      // cho tới khi màn có số phiên đang mở thật.
                      if (onDuty != false) ...[
                        const SizedBox(height: 10),
                        Panel.alert(
                            'Phiên đang mở vẫn cần bạn trả lời.'),
                      ],
                      const SizedBox(height: 14),
                      Btn('Huỷ',
                          bg: Colors.transparent,
                          fg: T.ink,
                          border: T.ink,
                          pad: 12,
                          size: 13.5,
                          onTap: () => back(context)),
                      // ponytail: prototype-only entry so the suspended state
                      // (BR-12) is reachable without an Admin backend. Chỉ bản
                      // debug: ở bản phát hành nó cho dược sĩ đang hoạt động
                      // xem thông báo tạm ngưng giả.
                      if (kDebugMode) ...[
                        const SizedBox(height: 10),
                        Center(
                          child: LinkBtn('Mô phỏng tài khoản bị tạm ngưng',
                              size: 12,
                              color: T.n700,
                              onTap: () => goRoot(context, 'p49')),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      );
  }
}

/// 14 · Thống kê của tôi — pharmacist dashboard analytics (UC 79):
/// consultation counts, payable call minutes, earnings and average rating.
class P14Stats extends StatelessWidget {
  const P14Stats({super.key});
  @override
  Widget build(BuildContext context) => PScreen(
        bottom: const PharmTabBar(active: 'p11'),
        top: PharmTopBar(
          kicker: 'Analytics · UC 79',
          title: 'Thống kê của tôi',
          back: true,
          onBack: () => back(context),
          trailing: 'Tháng 08',
        ),
        padding: const EdgeInsets.fromLTRB(T.pageH, 18, T.pageH, 16),
        body: gap(17, [
          cellGrid(cols: 2, [
            statCell('Phiên tư vấn', '41',
                sub: '18 đặt lịch · 23 tức thì',
                subColor: T.deep,
                valueSize: 27,
                pad: const EdgeInsets.symmetric(horizontal: 13, vertical: 12)),
            statCell('Phiên tính tiền', '31',
                sub: 'Có gọi thoại/video ≥ 1 phút',
                subColor: T.deep,
                valueColor: T.primary,
                valueSize: 27,
                pad: const EdgeInsets.symmetric(horizontal: 13, vertical: 12)),
            statCell('Thu nhập kỳ này', '930',
                unit: 'k',
                sub: '31 phiên × 30.000 đ',
                valueColor: T.primary,
                valueSize: 27,
                pad: const EdgeInsets.symmetric(horizontal: 13, vertical: 12)),
            statCell('Đánh giá TB', '4.9',
                sub: 'Trên 213 lượt',
                valueSize: 27,
                pad: const EdgeInsets.symmetric(horizontal: 13, vertical: 12)),
          ]),
          Column(
            children: [
              const SectionHead('Phiên theo hình thức'),
              KV('Gọi video · tính tiền',
                  Text('19 phiên', style: serif(14)),
                  kColor: T.ink),
              KV('Gọi thoại · tính tiền',
                  Text('12 phiên', style: serif(14)),
                  kColor: T.ink),
              KV('Tin nhắn · không tính tiền',
                  Text('10 phiên', style: serif(14, color: T.n600)),
                  kColor: T.n600),
            ],
          ),
          Column(
            children: [
              const SectionHead('Phiên tính tiền theo ngày'),
              const SizedBox(height: 14),
              barChart(const [
                ('T2', 62.0, T.primary),
                ('T3', 88.0, T.primary),
                ('T4', 44.0, T.tint2),
                ('T5', 104.0, T.primary),
                ('T6', 96.0, T.primary),
                ('T7', 34.0, T.tint2),
                ('CN', 8.0, T.n300),
              ]),
            ],
          ),
          Column(
            children: [
              const SectionHead('Chủ đề tư vấn nhiều nhất'),
              KV('Tương tác thuốc · đa trị liệu',
                  Text('14', style: serif(14, weight: FontWeight.w600)),
                  kColor: T.ink),
              KV('Liều dùng cho người cao tuổi',
                  Text('11', style: serif(14, weight: FontWeight.w600)),
                  kColor: T.ink),
              KV('Tác dụng phụ · dị ứng',
                  Text('9', style: serif(14, weight: FontWeight.w600)),
                  kColor: T.ink),
            ],
          ),
        ]),
        footer: footnote(
            'Mỗi phiên có cuộc gọi thoại/video kết nối từ 1 phút được tính 30.000 đ, gọi lại trong cùng phiên không tính thêm. Tin nhắn không phát sinh thu nhập.'),
      );
}
