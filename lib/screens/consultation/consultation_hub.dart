import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/ui/paged_list.dart';
import '../../core/network/page_connection.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../features/consultation/booking_api.dart';
import '../../features/consultation/call_quota.dart';
import '../../features/consultation/consultation_account_scope.dart';
import '../../features/consultation/pharmacist_directory_live.dart';
import '../../features/consultation/consultation_attachments.dart';
import '../../features/consultation/consultation_attention.dart';
import '../../features/consultation/consultation_checkout_api.dart';
import '../../features/consultation/consultation_controller.dart';
import '../../features/consultation/consultation_eligibility.dart';
import '../../features/consultation/consultation_history.dart'
    show bookingUpcoming;
import '../../features/consultation/consultation_models.dart';
import '../../features/consultation/rating_format.dart';
import '../../features/consultation/consultation_repository.dart';
import '../../features/consultation/consultation_request_cooldown.dart';
import '../../features/consultation/consultation_routing.dart';
import '../../features/consultation/consultation_runtime.dart';
import '../../features/subscription/subscription_api.dart';
import '../../prototype/design.dart';
import '../../prototype/customer_tab_activity.dart';
import '../../widgets/page_refresh_gesture.dart';
import '../../widgets/modal_sheet_drag_handle.dart';
import 'booking_views.dart' show BookingPharmacist;
import 'consultation_payment_view.dart';
import 'consultation_recovery.dart';
import 'pharmacist_profile_sheet.dart';
import 'plan_call_waiting_view.dart';
import '../../features/consultation/plan_call_api.dart';
import '../../features/consultation/plan_call_cooldown.dart';
import 'consultation_views.dart'
    show
        ConsultationRequestView,
        consultationRequestRoute,
        consultationChatRoute;

/// Raw editable values; the existing repository owns trimming/null-note semantics.
class ConsultationRequestDraft {
  final String topic, note;
  const ConsultationRequestDraft({this.topic = '', this.note = ''});
  factory ConsultationRequestDraft.fromSession(ConsultationSession session) =>
      ConsultationRequestDraft(
        topic: session.topic,
        note: session.requestNote ?? '',
      );
}

typedef _QuickSearchInput = ({PlanRequestNote note, ConsultationFee fee, bool autoVoice, bool paid});

/// Recovery entry for 298. Caller retains an account-scoped controller (including
/// uncertainCreate), performs fresh eligibility authorization, and owns navigation.
/// Opening/dismissing never submits. Result is the id of the session created by a PAID checkout (DFOI-308):
/// callers open it by id, so a failed detail read can never turn a paid request into null.
Future<String?> showConsultationRequestSheet(
  BuildContext context, {
  required ConsultationController controller,
  required ConsultationPharmacist pharmacist,
  required Future<bool> Function(BuildContext) authorize,
  ConsultationRequestDraft draft = const ConsultationRequestDraft(),
  ValueChanged<ConsultationRequestDraft>? onDraftChanged,
  ConsultationCheckoutApi? checkout,
  Future<ConsultationFee> Function()? loadFee,
  Future<String?> Function(ConsultationFee, PlanRequestNote)? sendFree,
  bool autoVoice = false,
}) async {
  if (controller.submitting || controller.uncertainCreate) return null;
  final seconds = consultationRequestCooldown.remaining(
    controller.repository.accountId,
    pharmacist.id,
  );
  if (seconds > 0) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '${consultationRequestCooldown.notice(controller.repository.accountId, pharmacist.id)} Vui lòng chờ $seconds giây trước khi gửi lại.',
        ),
      ),
    );
    return null;
  }
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    enableDrag: false,
    isDismissible: false,
    useSafeArea: true,
    backgroundColor: T.ground,
    builder: (_) => _RequestSheet(
      controller: controller,
      pharmacist: pharmacist,
      draft: draft,
      onDraftChanged: onDraftChanged,
      authorize: authorize,
      checkout: checkout,
      loadFee: loadFee,
      sendFree: sendFree,
      autoVoice: autoVoice,
    ),
  );
}

class S31ConsultationDirectory extends StatefulWidget {
  final ConsultationRepository? repository;
  final ConsultationProfileRepository? profileRepository;
  final ConsultationAttentionController? attention;
  final BookingRepository? bookings;
  final SubscriptionApi? subscriptions;
  final ConsultationEligibilityReader? eligibility;

  /// DFOI-375: lượt gọi thử. Test không truyền thì hub không đọc (như [subscriptions]).
  final TrialOfferReader? trialOffers;

  /// DFOI-376: ghép nhanh bằng lượt. Chỉ test truyền vào.
  final PlanCallApi? planCalls;
  final PlanCallCooldown? planCooldown;

  /// Chỉ test: bảng tệp giả cho bảng yêu cầu dùng lượt.
  final NoteAttachmentUploads Function()? planUploads;
  final Stream<ConsultationPush>? pushes;
  /// DFOI-491: thay đổi thẻ dược sĩ theo thời gian thực. Để trống thì dùng kênh Realtime thật khi chạy với
  /// repository mặc định (không mở kênh trong test có repository giả).
  final Stream<PharmacistDirectoryChange>? directoryChanges;
  final Duration Function()? elapsedNow;
  final bool visible;
  final Future<bool> Function(ConsultationDestination)? onChat;

  /// Chỉ test truyền vào.
  final ConsultationCheckoutApi? checkout;
  final Future<ConsultationQuote> Function(String?)? quotes;
  const S31ConsultationDirectory({
    super.key,
    this.repository,
    this.profileRepository,
    this.attention,
    this.bookings,
    this.subscriptions,
    this.eligibility,
    this.trialOffers,
    this.planCalls,
    this.planCooldown,
    this.planUploads,
    this.pushes,
    this.directoryChanges,
    this.elapsedNow,
    this.visible = true,
    this.onChat,
    this.checkout,
    this.quotes,
  });
  @override
  State<S31ConsultationDirectory> createState() => _HubState();
}

class _HubState extends State<S31ConsultationDirectory>
    with
        WidgetsBindingObserver,
        ConsultationAccountScope<S31ConsultationDirectory>,
        CustomerTabRefresh<S31ConsultationDirectory>
    implements RouteAware {
  @override
  Future<void> refreshTab() => _refresh();

  /// Không dùng làm mới 5 giây chung của tab. Khi hub đang hiện, [_ticker] hỏi lại yêu cầu chờ / phiên đang mở mỗi
  /// [_refreshEvery] giây (thứ người dùng chờ thấy ngay). Gói, lượt gọi và lịch hẹn ít đổi: đọc khi hub hiện lại,
  /// khi kéo làm mới, sau mỗi thao tác, và tối đa mỗi [_accountRefreshEvery] giây (DFOI-491 — trước đó 7 request
  /// mỗi 5 giây, mỗi phản hồi vẽ lại cả hub).
  @override
  Duration? get tabRefreshEvery => null;
  static const _refreshEvery = 5;
  static const _accountRefreshEvery = 60;
  int _ticks = 0;
  ConsultationRepository get repository =>
      widget.repository ?? consultationRepository;
  @override
  String? get currentAccountId => repository.accountId;
  late ConsultationController controller;
  late ConsultationRecoveryOwner _recoveryOwner;
  ConsultationCoverage? _coverage;
  BookingList? _bookings;
  Subscription? _subscription;
  bool _subscriptionKnown = false, _readingSubscription = false;
  String? _subscriptionError;
  int _subscriptionRead = 0;
  bool get _readsSubscription =>
      widget.subscriptions != null || widget.repository == null;
  TrialOffer? _trial;
  int _trialRead = 0;
  bool get _readsTrial =>
      widget.trialOffers != null || widget.repository == null;
  String? _bookingError, _openError;
  bool _opening = false;
  bool _refreshing = false;
  bool _connectionRetry = false;
  Future<void>? _refreshTask;
  bool _refreshTaskIncludesDirectory = false;
  bool _foreground = true, _routeVisible = true, _visible = false;
  bool _onDuty = true;

  /// Danh sách dược sĩ dạng lưới (mặc định) hoặc dạng danh sách. Chỉ là tiện ích hiển thị
  /// của người xem: lưu trên máy, đọc lỗi (máy không có bộ nhớ) thì giữ dạng lưới.
  bool _listLayout = false;
  static const _layoutKey = 'pharmacist_directory_layout_v1';

  Future<void> _readLayout() async {
    try {
      final list = (await SharedPreferences.getInstance()).getString(_layoutKey) == 'list';
      if (mounted && list != _listLayout) setState(() => _listLayout = list);
    } catch (_) {}
  }

  void _setLayout(bool list) {
    if (list == _listLayout) return;
    setState(() => _listLayout = list);
    SharedPreferences.getInstance()
        .then((p) => p.setString(_layoutKey, list ? 'list' : 'grid'))
        .catchError((_) => false);
  }
  String? _specialty;
  int _coverageRead = 0, _bookingRead = 0;
  ModalRoute<dynamic>? _route;
  Timer? _ticker;
  // Đếm ngược "Gọi lại sau Ns" có đồng hồ riêng: không phụ thuộc cờ hiển thị của hub (cờ đó có lúc tắt khi vừa
  // quay về từ bảng yêu cầu / màn chờ, làm số đứng yên tới lần làm mới kế tiếp của tab).
  Timer? _cooldownTicker, _routeRecheck;

  // Yêu cầu dùng lượt đang chờ ở nền (bấm back ở màn chờ): hỏi mỗi 5 giây — giữ yêu cầu còn sống (112: máy chủ
  // đóng yêu cầu 60 giây sau lần hỏi cuối) và mở phiên ngay khi có dược sĩ nhận, dù đang ở tab nào.
  String? _bgRequest, _bgPharmacistId, _bgPharmacistName;
  _QuickSearchInput? _bgQuickSearchInput;
  // DFOI-445: yêu cầu đang chờ là tư vấn miễn phí gửi chung hay yêu cầu khác — chỉ nút cùng loại hiện "Đang chờ".
  bool _bgFree = false;
  Timer? _bgPoll;
  bool _bgPolling = false;
  ConsultationQuote? _instantQuote;
  String? _quoteDirectoryKey;

  ConsultationCheckoutApi get _checkoutApi => widget.checkout ?? consultationCheckoutApi;
  Future<ConsultationQuote> _readQuote(String? id, {bool paidOnly = false, String? previousQuickSearchId}) =>
      paidOnly
          ? _checkoutApi.paidFallbackQuote(previousQuickSearchId: previousQuickSearchId)
          : widget.quotes?.call(id) ?? _checkoutApi.quote(pharmacistId: id);

  Future<bool> _hasPaidFallback(String requestId) async {
    try {
      await _readQuote(null, paidOnly: true, previousQuickSearchId: requestId);
      return true;
    } on ConsultationFailure catch (error) {
      if (error.status == 409 && error.code == 4004) return false;
      rethrow;
    }
  }

  Future<void> _cardConsult(ConsultationPharmacist pharmacist, {required bool autoVoice}) =>
      (pharmacist.fee?.feeVnd ?? 0) > 0 && !_hasCalls && _bgRequest == null
          ? _newRequest(pharmacist, autoVoice: autoVoice)
          : _consultNow(pharmacist: pharmacist, autoVoice: autoVoice);

  Future<void> _refreshInstantQuote() async {
    final entries = controller.pharmacists.where((p) => p.onDuty && p.fee != null);
    final key = entries.map((p) => (p.id, p.fee!.feeVnd, p.fee!.priceVersion)).join('|');
    if (_quoteDirectoryKey == key) return;
    _quoteDirectoryKey = key;
    _instantQuote = null;
    if (key.isEmpty || currentAccountId == null) return;
    final ticket = accountTicket;
    try {
      final quote = await _readQuote(null);
      if (ownsTicket(ticket) && _quoteDirectoryKey == key) setState(() => _instantQuote = quote);
    } catch (_) {
      // The action can retry the live quote if this background read failed.
    }
  }

  void _startBackground(String id, String? pharmacistId, String? pharmacistName, {
    bool free = false,
    _QuickSearchInput? quickSearchInput,
  }) {
    _bgPoll?.cancel();
    _bgRequest = id;
    _bgQuickSearchInput = quickSearchInput;
    _bgFree = free;
    _bgPharmacistId = pharmacistId;
    _bgPharmacistName = pharmacistName;
    _bgPoll = Timer.periodic(const Duration(seconds: 5), (_) => _pollBackground());
    if (mounted) setState(() {});
  }

  void _stopBackground() {
    _bgPoll?.cancel();
    _bgPoll = null;
    _bgRequest = null;
    _bgQuickSearchInput = null;
    if (mounted) setState(() {});
  }

  Future<void> _pollBackground() async {
    final id = _bgRequest;
    if (id == null || _bgPolling || !mounted) return;
    _bgPolling = true;
    final ticket = accountTicket;
    try {
      final r = await (widget.planCalls ?? planCallApi).detail(id);
      if (!ownsTicket(ticket) || _bgRequest != id) return;
      switch (r.status) {
        case PlanCallStatus.open:
          break;
        case PlanCallStatus.accepted:
          _stopBackground();
          if (r.sessionId != null) await _openActive(r.sessionId!);
          await _readTrial();
        case PlanCallStatus.expired || PlanCallStatus.cancelled:
          _stopBackground();
      }
    } catch (_) {
      // Mất mạng một lúc: lần sau hỏi lại (máy chủ giữ yêu cầu thêm 60 giây).
    } finally {
      _bgPolling = false;
    }
  }
  void _ensureCooldownTicker() {
    if (_cooldownTicker != null || _planWait <= 0) return;
    _cooldownTicker = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      final left = _planWait;
      setState(() {});
      if (left <= 0) {
        t.cancel();
        _cooldownTicker = null;
      }
    });
  }

  final _elapsed = Stopwatch()..start();
  Duration get _time => widget.elapsedNow?.call() ?? _elapsed.elapsed;
  Duration _bookingAnchor = Duration.zero;
  final _zeroRefreshed = <String>{};
  final _drafts = <String, ConsultationRequestDraft>{};

  void _createController() {
    controller = ConsultationController(
      repository,
      elapsedNow: widget.elapsedNow,
      pushes: widget.pushes ?? consultationRouter.events,
      reconnections: widget.repository == null
          ? consultationReconnections
          : null,
      directoryChanges: widget.directoryChanges ??
          (widget.repository == null ? pharmacistDirectoryChanges() : null),
      readOnDuty: widget.repository == null ? readOnDutyPharmacists : null,
    );
    controller.addListener(_changed);
    _recoveryOwner = ConsultationRecoveryOwner(controller);
  }

  @override
  void initState() {
    super.initState();
    _foreground =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    _createController();
    WidgetsBinding.instance.addObserver(this);
    _readLayout();
  }

  @override
  void accountChanged() {
    _instantQuote = null;
    _quoteDirectoryKey = null;
    _bgPoll?.cancel();
    _bgPoll = null;
    _bgRequest = null;
    _bgQuickSearchInput = null;
    controller.removeListener(_changed);
    controller.dispose();
    _createController();
    _coverageRead++;
    _bookingRead++;
    _subscriptionRead++;
    _trialRead++;
    _trial = null;
    _subscription = null;
    _subscriptionKnown = false;
    _readingSubscription = false;
    _subscriptionError = null;
    _coverage = null;
    _bookings = null;
    _bookingError = null;
    _openError = null;
    _drafts.clear();
    _zeroRefreshed.clear();
    controller.setVisible(_visible);
    if (_visible) {
      _readCoverage();
      _readBookings();
      _readSubscription();
      _readTrial();
    }
    setState(() {});
  }

  void _changed() {
    if (!mounted) return;
    syncAccount();
    setState(() {});
    unawaited(_refreshInstantQuote());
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

  @override
  void didUpdateWidget(S31ConsultationDirectory oldWidget) {
    super.didUpdateWidget(oldWidget);
    syncAccount();
    _visibility();
  }

  void _visibility() {
    final visible =
        widget.visible && tabVisible && _foreground && _routeVisible;
    setCustomerPharmacistHubVisible(this, visible);
    if (visible == _visible) return;
    _visible = visible;
    _ticker?.cancel();
    _ticker = null;
    syncAccount();
    controller.setVisible(visible);
    if (visible) {
      _readCoverage();
      _readBookings();
      _readSubscription();
      _readTrial();
      _ticks = 0;
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        syncAccount();
        ++_ticks;
        // Controller tự hỏi mỗi 5 giây khi có yêu cầu đang chờ ([ConsultationController.polling]); không hỏi trùng.
        if (_ticks % _refreshEvery == 0 && !controller.polling) {
          controller.refresh(refreshDirectory: false);
        }
        if (_ticks % _accountRefreshEvery == 0) {
          _readBookings();
          _readSubscription();
          _readTrial();
        }
        for (final s in controller.requests) {
          final now = controller.serverTimeFor(s.id);
          if (s.status == ConsultationStatus.pending &&
              now != null &&
              !s.expiresAt.isAfter(now) &&
              _zeroRefreshed.add(s.id)) {
            controller.refresh(refreshDirectory: false);
          }
          if (now != null && s.expiresAt.isAfter(now)) {
            _zeroRefreshed.remove(s.id);
          }
        }
        if (mounted && (_hasCountdown || (_planWait > 0 && _cooldownTicker == null))) {
          setState(() {});
        }
      });
    }
  }

  bool get _hasCountdown =>
      controller.requests.any((s) => s.status == ConsultationStatus.pending) ||
      controller.pharmacists.any((p) => consultationRequestCooldown.remaining(currentAccountId, p.id) > 0);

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

  Future<void> _readCoverage() async {
    final ticket = accountTicket, read = ++_coverageRead;
    ConsultationCoverage result;
    try {
      result = await (widget.eligibility ?? consultationEligibilityReader)
          .read();
    } catch (_) {
      result = const ConsultationCoverage.unavailable();
    }
    if (!ownsTicket(ticket) || read != _coverageRead) return;
    setState(() {
      _coverage = result;
    });
  }

  Future<void> _readSubscription() async {
    if (!_readsSubscription) return;
    final ticket = accountTicket, read = ++_subscriptionRead;
    // Cờ đang đọc chỉ hiện khi đang báo lỗi (nút thử lại); không có lỗi thì không vẽ lại hub vì nó.
    _readingSubscription = true;
    if (_subscriptionError != null) setState(() {});
    try {
      final api = widget.subscriptions ?? SubscriptionApi();
      final values = await Future.wait<Object>([
        api.packages(),
        api.subscriptions(),
      ]).timeout(const Duration(seconds: 12));
      if (!ownsTicket(ticket) || read != _subscriptionRead) return;
      final now =
          _bookings?.serverNow.add(_time - _bookingAnchor) ?? DateTime.now();
      final plan = activeSubscription(
        values[1] as List<Subscription>,
        values[0] as List<SubscriptionPackage>,
        now,
      );
      setState(() {
        _subscription = plan;
        _subscriptionKnown = true;
        _subscriptionError = null;
      });
    } catch (_) {
      if (!ownsTicket(ticket) || read != _subscriptionRead) return;
      setState(() => _subscriptionError = 'Chưa tải được gói dịch vụ.');
    } finally {
      if (ownsTicket(ticket) && read == _subscriptionRead) {
        _readingSubscription = false;
        if (_subscriptionError != null) setState(() {});
      }
    }
  }

  /// Lỗi gì (mất mạng, chưa chạy 098) cũng chỉ ẩn dòng lượt thử, giữ giá trị cũ nếu đã có.
  Future<void> _readTrial() async {
    if (!_readsTrial) return;
    final ticket = accountTicket, read = ++_trialRead;
    try {
      final offer =
          await (widget.trialOffers ?? const SupabaseTrialOfferReader())
              .read()
              .timeout(const Duration(seconds: 12));
      if (!ownsTicket(ticket) || read != _trialRead) return;
      setState(() => _trial = offer);
    } catch (_) {
      // giữ _trial cũ
    }
  }

  Future<void> _readBookings() async {
    final ticket = accountTicket, read = ++_bookingRead;
    try {
      final list = await (widget.bookings ?? bookingRepository).list(
        status: BookingStatus.confirmed,
      );
      if (!ownsTicket(ticket) || read != _bookingRead) return;
      setState(() {
        _bookings = list;
        _bookingAnchor = _time;
        _bookingError = null;
      });
    } catch (_) {
      if (!ownsTicket(ticket) || read != _bookingRead) return;
      setState(() {
        _bookingError = 'Chưa tải được lịch hẹn.';
      });
    }
  }

  Future<void> _refresh({bool refreshDirectory = true}) {
    final pending = _refreshTask;
    if (pending != null) {
      return refreshDirectory && !_refreshTaskIncludesDirectory
          ? pending.then((_) => _refresh())
          : pending;
    }
    _refreshTaskIncludesDirectory = refreshDirectory;
    final task = _refreshAll(refreshDirectory: refreshDirectory);
    _refreshTask = task;
    return task.whenComplete(() {
      if (_refreshTask == task) _refreshTask = null;
    });
  }

  Future<void> _refreshAll({required bool refreshDirectory}) async {
    syncAccount();
    setState(() {
      _connectionRetry = _backendUnavailable;
      _refreshing = true;
    });
    try {
      await Future.wait([
        controller.reconcile(refreshDirectory: refreshDirectory),
        _readCoverage(),
        _readBookings(),
        _readSubscription(),
        _readTrial(),
      ]);
    } finally {
      if (mounted) {
        setState(() {
          _refreshing = false;
          _connectionRetry = false;
        });
      }
    }
  }

  bool get _backendUnavailable {
    bool unreachable(ConsultationFailure? failure) =>
        failure != null && (failure.status == 0 || failure.status >= 500);
    return unreachable(controller.directoryError) &&
        unreachable(controller.requestsError);
  }

  Future<bool> _authorize([BuildContext? source]) async {
    final target = source ?? context;
    final ticket = accountTicket;
    await _readCoverage();
    if (!ownsTicket(ticket) || !target.mounted) return false;
    if (_coverage?.state == CoverageState.uncovered) {
      await Navigator.of(target).pushNamed('s39');
      if (mounted) await _readCoverage();
      return false;
    }
    if (_coverage?.state != CoverageState.covered) {
      if (mounted) {
        ScaffoldMessenger.of(target).showSnackBar(
          const SnackBar(
            content: Text('Chưa kiểm tra được quyền tư vấn. Vui lòng thử lại.'),
          ),
        );
      }
      return false;
    }
    return true;
  }

  Future<void> _newRequest(ConsultationPharmacist p, {required bool autoVoice}) async {
    if (_opening || controller.submitting || controller.uncertainCreate) return;
    _opening = true;
    final ticket = accountTicket;
    try {
      final result = await showConsultationRequestSheet(
        context,
        controller: controller,
        pharmacist: p,
        authorize: _authorize,
        checkout: widget.checkout,
        autoVoice: autoVoice,
        loadFee: () async => (await _readQuote(p.id)).fee,
        sendFree: (fee, note) => _waitForQuote(ConsultationQuote(p.id, p.name, fee), note, autoVoice),
        draft: _drafts[p.id] ?? const ConsultationRequestDraft(),
        onDraftChanged: (draft) {
          if (ownsTicket(ticket)) _drafts[p.id] = draft;
        },
      );
      if (ownsTicket(ticket) && result != null) {
        _drafts.remove(p.id);
        await _waiting(result);
      }
    } finally {
      _opening = false;
    }
  }

  Future<void> _consultNow({
    ConsultationPharmacist? pharmacist,
    bool autoVoice = false,
    bool paidOnly = false,
    _QuickSearchInput? retry,
    String? previousQuickSearchId,
  }) async {
    if (_opening || controller.submitting || controller.uncertainCreate) return;
    if (_bgRequest != null) {
      await _quickMatch(pharmacistId: pharmacist?.id, pharmacistName: pharmacist?.name);
      return;
    }
    _opening = true;
    final ticket = accountTicket;
    // DFOI-492: máy chủ chọn dược sĩ cho "Tư vấn ngay".
    final quick = pharmacist == null;
    final draftKey = 'instant:${pharmacist?.id ?? '*'}';
    String? sessionId;
    String? exhaustedFreeId;
    bool paidSession = false;
    _QuickSearchInput? submitted;
    void rememberExhaustedSearch(String id) => exhaustedFreeId = id;
    try {
      var quote = await _readQuote(pharmacist?.id, paidOnly: paidOnly, previousQuickSearchId: previousQuickSearchId);
      if (!mounted || !ownsTicket(ticket)) return;
      if (quick && quote.fee.feeVnd > 0 && _trial == null) await _readTrial();
      if (!mounted || !ownsTicket(ticket)) return;
      final paid = quote.fee.feeVnd > 0 && !_hasCalls;
      var note = retry?.note ?? await showPlanRequestSheet(
        context,
        account: currentAccountId,
        pharmacistName: quick ? null : quote.pharmacistName,
        pharmacistAvatarUrl: pharmacist?.avatarUrl,
        autoVoice: pharmacist == null ? null : autoVoice,
        paidFeeVnd: paid ? quote.fee.feeVnd : null,
        usesCallQuota: quote.fee.feeVnd > 0,
        quotaLabel: quote.fee.feeVnd == 0 ? 'Miễn phí · Không dùng lượt gọi' : _trial?.quota.hubLabel,
        draft: _drafts[draftKey] ?? const ConsultationRequestDraft(),
        onDraftChanged: (draft) {
          if (ownsTicket(ticket)) _drafts[draftKey] = draft;
        },
        uploads: widget.planUploads?.call(),
      );
      if (note == null || !mounted || !ownsTicket(ticket)) return;
      final previousFee = retry?.fee ?? quote.fee;
      if (retry == null) {
        quote = await _readQuote(quick ? null : quote.pharmacistId,
            paidOnly: paidOnly, previousQuickSearchId: previousQuickSearchId);
      }
      final freeToPaid = quick && previousFee.feeVnd == 0 && quote.fee.feeVnd > 0;
      if (freeToPaid && mounted && ownsTicket(ticket)) await _readTrial();
      if (!mounted || !ownsTicket(ticket)) return;

      final needsPayment = quote.fee.feeVnd > 0 && !_hasCalls;
      final confirmPrice = retry == null
          ? previousFee.feeVnd != quote.fee.feeVnd
          : quote.fee.feeVnd > previousFee.feeVnd;
      if (confirmPrice) {
        final confirmed = freeToPaid
            ? await _confirmPaidFallback(quote.fee, needsPayment: needsPayment)
            : await _confirmPriceChange(previousFee, quote.fee);
        if (!confirmed || !mounted || !ownsTicket(ticket)) return;
      }

      if (retry != null && (retry.paid || needsPayment) && note.attachmentIds.isNotEmpty) {
        final ids = await copyConsultationAttachmentsForRetry(note.attachmentIds);
        if (!mounted || !ownsTicket(ticket)) return;
        note = PlanRequestNote(topic: note.topic, note: note.note, attachmentIds: ids);
      }
      final requestNote = note;
      submitted = (note: requestNote, fee: quote.fee, autoVoice: autoVoice, paid: needsPayment);

      if (needsPayment) {
        final payment = await Navigator.of(context).push<ConsultationPaid>(
          ConnectedMaterialPageRoute(
            offlineMessage: 'Kết nối Internet để thanh toán hoặc kiểm tra giao dịch.',
            builder: (_) => ConsultationPaymentView(
              api: _checkoutApi,
              pharmacistId: quote.pharmacistId,
              pharmacistName: quote.pharmacistName,
              fee: quote.fee,
              autoVoice: autoVoice,
              quick: quick,
              previousQuickSearchId: previousQuickSearchId,
              topic: requestNote.topic,
              note: requestNote.note,
              attachmentIds: requestNote.attachmentIds,
            ),
          ),
        );
        sessionId = payment?.sessionId;
        paidSession = sessionId != null;
        if (payment?.planRequestId case final requestId? when mounted && ownsTicket(ticket)) {
          // Tìm nhanh trả phí theo báo giá: yêu cầu đã mở, chờ ở màn chờ như yêu cầu dùng lượt.
          sessionId = await _waitPaidQuick(requestId, quote.pharmacistId, submitted);
        }
        if (payment?.freeQuote case final freeFee?) {
          if (!mounted || !ownsTicket(ticket)) return;
          submitted = (note: requestNote, fee: freeFee, autoVoice: autoVoice, paid: false);
          sessionId = await _waitForQuote(
            ConsultationQuote(quote.pharmacistId, quote.pharmacistName, freeFee), requestNote, autoVoice,
            quick: quick, previousQuickSearchId: previousQuickSearchId, onPaidFallback: rememberExhaustedSearch,
          );
        }
      } else {
        sessionId = await _waitForQuote(
          quote, requestNote, autoVoice, quick: quick,
          previousQuickSearchId: previousQuickSearchId, onPaidFallback: rememberExhaustedSearch,
        );
      }
    } on ConsultationFailure catch (error) {
      if (ownsTicket(ticket)) setState(() => _openError = error.message);
    } finally {
      _opening = false;
    }
    if (!mounted || !ownsTicket(ticket)) return;
    if (sessionId == planWaitRequote || sessionId == planWaitPaidRequote) {
      _returnedToHub();
      await _consultNow(
        autoVoice: autoVoice, paidOnly: sessionId == planWaitPaidRequote,
        retry: submitted, previousQuickSearchId: exhaustedFreeId,
      );
      return;
    }
    if (sessionId == planWaitBookInstead || sessionId == planWaitBookAfterSearch) {
      _returnedToHub();
      await _bookInstead(pharmacist?.id, pharmacist?.name);
    } else if (sessionId != null) {
      _drafts.remove(draftKey);
      if (paidSession) {
        await _waiting(sessionId);
      } else {
        await _openActive(sessionId);
      }
    } else {
      _returnedToHub();
    }
    if (ownsTicket(ticket)) await _readTrial();
  }

  Future<String?> _waitPaidQuick(String requestId, String pharmacistId, _QuickSearchInput input) {
    final api = widget.planCalls ?? planCallApi;
    return Navigator.of(context).push<String>(
      ConnectedMaterialPageRoute(
        offlineMessage: 'Kết nối Internet để cập nhật yêu cầu tư vấn.',
        settings: const RouteSettings(name: planCallWaitingRoute),
        builder: (_) => PlanCallWaitingView(
          api: api,
          pharmacistId: pharmacistId,
          resumeRequestId: requestId,
          paid: true,
          quick: true,
          onBackground: (id) => _startBackground(id, null, null, quickSearchInput: input),
          account: currentAccountId,
          cooldown: widget.planCooldown ?? planCallCooldown,
        ),
      ),
    );
  }

  Future<String?> _waitForQuote(ConsultationQuote quote, PlanRequestNote note, bool autoVoice, {
    bool quick = false,
    String? previousQuickSearchId,
    ValueChanged<String>? onPaidFallback,
  }) {
    final version = quote.fee.priceVersion;
    if (version == null) throw const ConsultationFailure(502, 4008);
    final api = widget.planCalls ?? planCallApi;
    final id = quote.pharmacistId, name = quote.pharmacistName;
    return Navigator.of(context).push<String>(
      ConnectedMaterialPageRoute(
        offlineMessage: 'Kết nối Internet để cập nhật yêu cầu tư vấn.',
        settings: const RouteSettings(name: planCallWaitingRoute),
        builder: (_) => PlanCallWaitingView(
          api: api,
          pharmacistId: id,
          note: note,
          free: quote.fee.feeVnd == 0,
          autoVoice: autoVoice,
          createRequest: api is HttpPlanCallApi
              ? () => api.createQuoted(
                  pharmacistId: id, priceVersion: version, autoVoice: autoVoice, note: note,
                  quick: quick, previousQuickSearchId: previousQuickSearchId)
              : null,
          quick: quick,
          hasPaidFallback: _hasPaidFallback,
          onPaidFallback: onPaidFallback,
          onBackground: (requestId) => _startBackground(requestId, id, name,
            quickSearchInput: quick ? (note: note, fee: quote.fee, autoVoice: autoVoice, paid: false) : null),
          account: currentAccountId,
          cooldown: widget.planCooldown ?? planCallCooldown,
        ),
      ),
    );
  }

  Future<bool> _confirmPriceChange(ConsultationFee before, ConsultationFee after) async =>
      await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Giá đã thay đổi'),
          content: Text('${vnd(before.feeVnd)} → ${vnd(after.feeVnd)}. Tiếp tục?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Huỷ')),
            FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('Tiếp tục')),
          ],
        ),
      ) == true;

  Future<bool> _confirmPaidFallback(ConsultationFee fee, {required bool needsPayment}) async =>
      await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Chưa tìm được dược sĩ miễn phí'),
          content: Text(
            needsPayment
                ? 'Có dược sĩ đang trực với phí tư vấn ${vnd(fee.feeVnd)}. '
                    'Bạn có thể xem thông tin thanh toán trước khi quyết định.'
                : 'Có dược sĩ đang trực nhận tư vấn bằng lượt trong gói. '
                    'Bạn chỉ dùng 1 lượt khi dược sĩ nhận yêu cầu.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Quay lại')),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(needsPayment ? 'Xem thanh toán' : 'Tiếp tục bằng 1 lượt'),
            ),
          ],
        ),
      ) == true;

  Future<void> _book(ConsultationPharmacist p) async {
    if (_opening) return;
    _opening = true;
    try {
      await Navigator.of(context).pushNamed(
        's55',
        arguments: BookingPharmacist(p.id, p.name, requireCoverage: true, avatarUrl: p.avatarUrl),
      );
    } finally {
      _opening = false;
    }
  }

  bool _profileOpen = false;
  Future<void> _profile(ConsultationPharmacist pharmacist) async {
    if (_profileOpen) return;
    _profileOpen = true;
    final ticket = accountTicket;
    bool? book;
    try {
      book = await showCustomerPharmacistProfile(
        context,
        pharmacist.id,
        repository: widget.profileRepository,
        canBook: !controller.submitting,
      );
    } finally {
      _profileOpen = false;
    }
    if (book == true && ownsTicket(ticket) && !controller.submitting) {
      await _book(pharmacist);
    }
  }

  Future<void> _waiting(String id) async {
    final ticket = accountTicket;
    await Navigator.of(context).push<void>(
      ConnectedMaterialPageRoute(
        offlineMessage: 'Kết nối Internet để cập nhật trạng thái yêu cầu tư vấn.',
        settings: RouteSettings(name: consultationRequestRoute, arguments: id),
        builder: (_) => ConsultationRequestView(
          sessionId: id,
          repository: widget.repository,
          pushes: widget.pushes,
          onChat: widget.onChat,
          eligibility: widget.eligibility,
          elapsedNow: widget.elapsedNow,
          recoveryOwner: _recoveryOwner,
          checkout: widget.checkout,
        ),
      ),
    );
    if (ownsTicket(ticket)) _returnedToHub();
  }

  // Route callbacks can overlap sheet dismissal or a borrowed recovery owner's
  // cleanup. Reconcile after our navigation future settles as well as on reveal.
  void _returnedToHub() {
    _routeVisible = _route?.isCurrent ?? false;
    _visibility();
    if (_visible) {
      controller.setVisible(true);
      controller.refresh(refreshDirectory: false);
    }
    _ensureCooldownTicker();
    // Lúc vừa pop, route trên có thể chưa rời hẳn (đang chạy hiệu ứng đóng) nên isCurrent còn sai: kiểm lại sau đó.
    _routeRecheck?.cancel();
    _routeRecheck = Timer(const Duration(milliseconds: 450), () {
      if (!mounted) return;
      final current = _route?.isCurrent ?? false;
      if (current == _routeVisible) return;
      _routeVisible = current;
      _visibility();
    });
  }

  Future<void> _active(ConsultationSession s) => _openActive(s.id);

  Future<void> _openActive(String id) async {
    if (_opening) return;
    _opening = true;
    final ticket = accountTicket;
    try {
      final d = await repository.detail(id);
      if (!ownsTicket(ticket)) return;
      if (d.session.id != id || d.session.patientId != currentAccountId) {
        throw const ConsultationFailure(403, 4012);
      }
      if (d.session.status != ConsultationStatus.active) {
        await _waiting(id);
        return;
      }
      final destination = ConsultationDestination(
        ConsultationRole.patient,
        ConsultationDestinationKind.chat,
        d,
      );
      final handler =
          widget.onChat ??
          consultationDestinationHandlers[(destination.role, destination.kind)];
      // fix #3 (Gọi ngay): handler chung trả false khi nó cho là chưa sẵn sàng (route gốc chưa đặt tên, tài khoản
      // của repository chưa khớp…) và trước đây hub im lặng đứng yên — dược sĩ đã nhận mà bệnh nhân không vào chat.
      // Phiên đã kiểm là của chính người này và đang ACTIVE, nên tự mở chat trên navigator của hub.
      final opened = handler != null && await handler(destination);
      if (!opened && mounted && ownsTicket(ticket)) {
        if (handler != null) {
          debugPrint('S31: handler chat từ chối mở phiên $id, mở trực tiếp');
        }
        await Navigator.of(
          context,
        ).pushNamed(consultationChatRoute, arguments: destination);
      }
    } catch (e) {
      if (ownsTicket(ticket)) {
        setState(() {
          _openError = e is ConsultationFailure
              ? e.message
              : 'Chưa mở được cuộc tư vấn.';
        });
      }
    } finally {
      _opening = false;
      if (ownsTicket(ticket)) _returnedToHub();
    }
  }

  Future<void> _reconcile() async {
    final c = controller;
    final confirmed = await showClinicalConfirmation(
      context,
      ClinicalConfirmation(
        title: 'Gửi yêu cầu mới?',
        message:
            'Yêu cầu trước có thể đã được gửi. Hãy kiểm tra các yêu cầu đang chờ trước khi gửi thêm.',
        confirmLabel: 'Cho phép yêu cầu khác',
        cancelLabel: 'Quay lại',
      ),
    );
    if (confirmed == true && mounted && c == controller) {
      c.acknowledgeUncertainCreate();
    }
  }

  @override
  void dispose() {
    setCustomerPharmacistHubVisible(this, false);
    _ticker?.cancel();
    _cooldownTicker?.cancel();
    _routeRecheck?.cancel();
    _bgPoll?.cancel();
    _elapsed.stop();
    consultationRouteObserver.unsubscribe(this);
    WidgetsBinding.instance.removeObserver(this);
    controller.removeListener(_changed);
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _ensureCooldownTicker();
    final specialties =
        controller.pharmacists
            .expand((p) => p.specialties)
            .where((specialty) => specialty.trim().toLowerCase() != 'qa only')
            .toSet()
            .toList()
          ..sort();
    final pharmacists = controller.pharmacists
        .where(
          (p) =>
              (!_onDuty || p.onDuty) &&
              (_specialty == null || p.specialties.contains(_specialty)),
        )
        .toList();
    final bookingNow = _bookings?.serverNow.add(_time - _bookingAnchor);
    final upcoming =
        _bookings?.items
            .where(
              (b) =>
                  b.patientId == currentAccountId &&
                  b.status == BookingStatus.confirmed &&
                  bookingUpcoming(b, bookingNow!) &&
                  !b.startsAt.isAfter(bookingNow.add(const Duration(days: 7))),
            )
            .toList()
          ?..sort((a, b) => a.startsAt.compareTo(b.startsAt));
    final sessions =
        controller.requests
            .where((s) => s.patientId == currentAccountId)
            .toList()
          ..sort((a, b) {
            final priority = (a.status == ConsultationStatus.active ? 0 : 1)
                .compareTo(b.status == ConsultationStatus.active ? 0 : 1);
            return priority != 0
                ? priority
                : b.createdAt.compareTo(a.createdAt);
          });
    final showLoading =
        controller.loading && !controller.directoryLoaded && !controller.hasDutySnapshot;
    final showConnectionError =
        !controller.hasDutySnapshot && (_backendUnavailable || _connectionRetry);
    final loaded = !showLoading && !showConnectionError;
    return PageRefreshGesture(
      builder: (refreshKey, scrollController) => Scaffold(
        backgroundColor: T.ground,
        body: ClinicalBackdrop(
          tint: T.infoTint,
          child: SafeArea(
            bottom: false,
            child: Column(
              children: [
                Masthead(
                  kicker: '',
                  title: 'Dược sĩ',
                  actions: [
                    RoundIconButton(
                      PhosphorIconsRegular.clockCounterClockwise,
                      tooltip: 'Lịch sử tư vấn',
                      onTap: () => Navigator.of(context).pushNamed('s51', arguments: 'history'),
                    ),
                  ],
                ),
                Expanded(
                  child: RefreshIndicator(
                    key: refreshKey,
                    onRefresh: refreshPage,
                    triggerMode: RefreshIndicatorTriggerMode.anywhere,
                    child: CustomScrollView(
                      controller: scrollController,
                      physics: const AlwaysScrollableScrollPhysics(),
                      slivers: [
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                          sliver: SliverToBoxAdapter(
                            child: AnimatedSwitcher(
                              duration:
                                  MediaQuery.disableAnimationsOf(context)
                                  ? Duration.zero
                                  : const Duration(milliseconds: 280),
                              switchInCurve: Curves.easeOut,
                              switchOutCurve: Curves.easeIn,
                              layoutBuilder: (current, previous) => Stack(
                                alignment: Alignment.topLeft,
                                children: [
                                  ...previous.map(
                                    (w) => IgnorePointer(child: w),
                                  ),
                                  ?current,
                                ],
                              ),
                              child: showLoading
                                  ? _hubSkeleton()
                                  : showConnectionError
                                  ? _connectionError()
                                  : Column(
                                      key: const ValueKey('hub-loaded'),
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        _coverageStrip(),
                                        if (controller.requestsError != null)
                                          _notice(
                                            'Chưa cập nhật được yêu cầu của bạn.',
                                            controller.refresh,
                                          ),
                                        if (_openError != null)
                                          _notice(_openError!, () {
                                            setState(() => _openError = null);
                                            controller.refresh(
                                              refreshDirectory: false,
                                            );
                                          }),
                                        for (final s in sessions) ...[
                                          _sessionCard(s),
                                          const SizedBox(height: 12),
                                        ],
                                        // Không hiện thanh tải: hub làm mới mỗi 5 giây, thanh chạy liên tục chỉ gây nhiễu.
                                        _upcomingRow(upcoming?.firstOrNull),
                                        if (_bookingError != null)
                                          _notice(
                                            _bookingError!,
                                            _readBookings,
                                          ),
                                      ],
                                    ),
                            ),
                          ),
                        ),
                        if (loaded) ...[
                          _directoryHeaderSliver(specialties),
                          SliverPadding(
                            padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
                            sliver: SliverToBoxAdapter(
                              child: _directoryNotices(pharmacists),
                            ),
                          ),
                          SliverPadding(
                            padding: EdgeInsets.fromLTRB(
                              20,
                              0,
                              20,
                              navClearance(context),
                            ),
                            sliver: _pharmacistList(pharmacists),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Tiêu đề, bộ lọc và nút đổi dạng của danh sách dược sĩ. Ghim ngay dưới Masthead khi cuộn
  /// để luôn đổi được bộ lọc; cỡ chữ lớn thì không ghim, kẻo thanh này che gần hết danh sách.
  /// Nền là chính gradient phía sau ([BackdropFill]): thẻ khuất bên dưới, không thành dải màu riêng.
  Widget _directoryHeaderSliver(List<String> specialties) {
    final header = BackdropFill(
      key: const ValueKey('directory-header'),
      child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          SectionLabel(
            'Danh sách dược sĩ',
            trailing: controller.directoryLoaded || controller.hasDutySnapshot ? Text(
              controller.hasMorePharmacists
                  ? '${controller.pharmacists.where((p) => p.onDuty).length} đang trực · đã tải'
                  : '${controller.pharmacists.where((p) => p.onDuty).length} đang trực',
              style: serif(
                14,
                weight: FontWeight.w600,
                color: T.n700,
              ),
            ) : null,
          ),
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    // Huy 13/11: "Tất cả" bên trái, "Đang trực" bên phải, hàng riêng.
                    _directoryFilter(
                      'Tất cả',
                      selected: !_onDuty,
                      onTap: () => setState(
                        () => _onDuty = false,
                      ),
                    ),
                    _directoryFilter(
                      'Đang trực',
                      selected: _onDuty,
                      onTap: () => setState(
                        () => _onDuty = true,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _layoutToggle(),
            ],
          ),
          if (specialties.isNotEmpty) ...[
            const SizedBox(height: 8),
            // Chuyên khoa nằm trên một hàng cuộn ngang, không xuống dòng.
            SingleChildScrollView(
              key: const ValueKey(
                'specialty-filters',
              ),
              scrollDirection: Axis.horizontal,
              child: Row(
                spacing: 8,
                children: [
                  for (final specialty
                      in specialties)
                    _directoryFilter(
                      specialty,
                      selected:
                          _specialty == specialty,
                      onTap: () => setState(
                        () => _specialty =
                            _specialty ==
                                specialty
                            ? null
                            : specialty,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    ),
    );
    final large = MediaQuery.textScalerOf(context).scale(14) > 14 * 1.3;
    return large
        ? SliverToBoxAdapter(child: header)
        : PinnedHeaderSliver(child: header);
  }

  Widget _directoryNotices(List<ConsultationPharmacist> pharmacists) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (controller.directoryError != null)
        _notice(
          controller.directoryError!.code ==
                  4401
              ? controller
                    .directoryError!
                    .message
              : 'Chưa cập nhật được danh sách dược sĩ.',
          controller.refresh,
        ),
      if (!controller.loading &&
          pharmacists.isEmpty &&
          !controller.hasMorePharmacists &&
          controller.directoryError == null)
        Text(
          'Không có dược sĩ phù hợp. Hãy thử bộ lọc khác hoặc quay lại sau.',
          style: serif(14),
        ),
      if (controller.uncertainCreate) ...[
        _notice(
          'Chưa xác nhận được yêu cầu trước. Kéo xuống cập nhật và kiểm tra các yêu cầu đang chờ để tránh gửi trùng.',
          controller.refresh,
        ),
        TextButton(
          onPressed: _reconcile,
          child: const Text(
            'Tùy chọn gửi yêu cầu khác',
          ),
        ),
      ],
      if (controller.error != null)
        _notice(
          controller.error!.message,
          controller.refresh,
        ),
    ],
  );

  Widget _pharmacistList(
    List<ConsultationPharmacist> pharmacists,
  ) => SliverLayoutBuilder(
    builder: (context, constraints) {
      final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
      final columns = _listLayout
          ? 1
          : ((constraints.crossAxisExtent + 12) / (150 * scale + 12))
              .floor()
              .clamp(1, 4);
      return PagedSliverList(
        itemCount: (pharmacists.length + columns - 1) ~/ columns,
        itemBuilder: (context, row) {
          final start = row * columns;
          final first = pharmacists[start];
          return Padding(
            key: ValueKey(first.id),
            padding: const EdgeInsets.only(bottom: 12),
            child: _listLayout
                ? _pharmacistRow(context, first)
                : columns == 1
                ? _pharmacistCard(context, first)
                : IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var offset = 0; offset < columns; offset++) ...[
                          if (offset > 0) const SizedBox(width: 12),
                          Expanded(
                            child: start + offset < pharmacists.length
                                ? _pharmacistCard(
                                    context,
                                    pharmacists[start + offset],
                                    alignActions: true,
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ],
                      ],
                    ),
                  ),
          );
        },
        footer: controller.directoryLoaded
            ? PageContinuation(
                hasMore: controller.hasMorePharmacists,
                loading: controller.loadingMorePharmacists,
                error: controller.morePharmacistsError == null
                    ? null
                    : 'Chưa tải được thêm dược sĩ.',
                onLoad: controller.loadMorePharmacists,
              )
            : null,
      );
    },
  );

  /// Hai nút icon chọn dạng hiển thị; nút đang chọn có nền nhạt và được đọc là "đã chọn".
  Widget _layoutToggle() {
    Widget option(bool list, IconData icon, String label) {
      final selected = _listLayout == list;
      return Semantics(
        selected: selected,
        button: true,
        label: label,
        excludeSemantics: true,
        child: IconButton(
          key: ValueKey(list ? 'directory-layout-list' : 'directory-layout-grid'),
          tooltip: label,
          isSelected: selected,
          style: IconButton.styleFrom(
            minimumSize: const Size.square(48),
            backgroundColor: selected ? T.greenTint : Colors.transparent,
            foregroundColor: selected ? T.greenHover : T.n700,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(T.smallRadius)),
          ),
          onPressed: () => _setLayout(list),
          icon: Icon(icon, size: 20),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: T.shell,
        borderRadius: BorderRadius.circular(T.buttonRadius),
        border: Border.all(color: T.n300),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          option(false, PhosphorIconsRegular.squaresFour, 'Xem dạng lưới'),
          option(true, PhosphorIconsRegular.rows, 'Xem dạng danh sách'),
        ],
      ),
    );
  }

  String _experienceText(int? years) => switch (years) {
        null || < 0 => 'Chưa cập nhật kinh nghiệm',
        0 => 'Dưới 1 năm kinh nghiệm',
        _ => '$years năm kinh nghiệm',
      };

  Widget _nameText(ConsultationPharmacist p, {required bool center}) => Text(
        p.name,
        key: ValueKey('profile-name-${p.id}'),
        textAlign: center ? TextAlign.center : TextAlign.start,
        style: serif(16, weight: FontWeight.w700, height: 1.35),
      );

  /// Số sao ở góc trên bên phải thẻ: chỉ điểm trung bình, không ghi số lượt đánh giá.
  /// Chưa có đánh giá thì nhãn "Mới".
  Widget _ratingBadge(ConsultationPharmacist p) {
    if (p.ratingCount == 0) {
      return Semantics(
        key: ValueKey('profile-rating-${p.id}'),
        label: 'Chưa có đánh giá',
        excludeSemantics: true,
        child: Tag('Mới', bg: T.surface, fg: T.n700),
      );
    }
    final value = consultationRatingText(p.rating);
    return Semantics(
      key: ValueKey('profile-rating-${p.id}'),
      label: '$value trên 5 sao',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(PhosphorIconsFill.star, size: 15, color: T.amber),
          const SizedBox(width: 3),
          Text(value, style: serif(13.5, weight: FontWeight.w700, color: T.n800, height: 1.35)),
        ],
      ),
    );
  }

  String _availabilityText(ConsultationPharmacist p) => switch ((p.onDuty, p.fee != null)) {
        (true, true) => 'Sẵn sàng tư vấn ngay',
        (true, false) => 'Chưa nhận tư vấn ngay, đặt lịch trước',
        _ => 'Đặt lịch để được tư vấn',
      };

  /// Dạng danh sách: ảnh trái, thông tin phải, hai nút cùng hàng bên dưới. Cùng thứ tự ưu tiên
  /// với thẻ lưới (tên, chuyên môn, sẵn sàng tư vấn), cùng khoá để mọi luồng giữ nguyên.
  Widget _pharmacistRow(BuildContext context, ConsultationPharmacist p) {
    final metaStyle = serif(13, color: T.n700, height: 1.4);
    final ready = p.onDuty && p.fee != null;
    // Cỡ chữ lớn: bỏ cột ảnh đại diện để tên và thông tin dùng hết chiều ngang.
    final large = MediaQuery.textScalerOf(context).scale(14) > 14 * 1.3;
    return ShellCard(
      key: ValueKey('pharmacist-${p.id}'),
      radius: T.dialogRadius,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            hint: 'Mở hồ sơ dược sĩ',
            button: true,
            child: InkWell(
              borderRadius: BorderRadius.circular(T.dialogRadius),
              onTap: () => _profile(p),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!large) ...[
                      ExcludeSemantics(
                        child: Avatar(
                          pharmacistInitials(p.name),
                          key: ValueKey('profile-avatar-${p.id}'),
                          size: 52,
                          fill: T.greenTint,
                          text: T.greenHover,
                          url: p.avatarUrl,
                        ),
                      ),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: _nameText(p, center: false)),
                              const SizedBox(width: 8),
                              Padding(padding: const EdgeInsets.only(top: 2), child: _ratingBadge(p)),
                            ],
                          ),
                          Text(
                            p.specialties.isEmpty ? 'Dược sĩ tư vấn' : p.specialties.join(', '),
                            style: serif(13.5, weight: FontWeight.w500, color: T.n800, height: 1.4),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              _dutyStatus(p.onDuty),
                              Text(
                                _availabilityText(p),
                                style: serif(12.5, color: ready ? T.greenHover : T.n700, height: 1.35),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(_experienceText(p.yearsExperience), style: metaStyle),
                          if (p.pharmacyName case final name?)
                            Text(name, style: metaStyle, maxLines: 2, overflow: TextOverflow.ellipsis),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            child: _pharmacistActions(p, horizontal: true),
          ),
        ],
      ),
    );
  }

  Widget _directoryFilter(
    String label, {
    required bool selected,
    required VoidCallback onTap,
  }) => ChoiceChip(
    label: Text(label),
    labelStyle: serif(
      14,
      weight: selected ? FontWeight.w700 : FontWeight.w500,
      color: selected ? T.infoInk : T.n800,
    ),
    backgroundColor: T.shell,
    selectedColor: T.infoTint,
    side: BorderSide(color: selected ? T.info : T.n300),
    shape: const StadiumBorder(),
    showCheckmark: false,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    onSelected: (_) => onTap(),
    selected: selected,
  );

  Widget _dutyStatus(bool onDuty) => Tag(
    onDuty ? 'Đang trực' : 'Ngoài ca',
    bg: onDuty ? T.greenTint : T.surface,
    fg: onDuty ? T.greenHover : T.n700,
  );

  /// 106: còn lượt (thử / gói / túi chủ nhóm) thì gọi dược sĩ nào cũng trừ lượt, không mở thanh toán.
  bool get _hasCalls => _trial?.quota.source == CallSource.groupQuota;

  /// Chống bấm liên tục: còn bao nhiêu giây mới gửi được yêu cầu dùng lượt mới (ticker 1 s của hub vẽ lại).
  int get _planWait => (widget.planCooldown ?? planCallCooldown).remaining(currentAccountId);

  Widget _pharmacistCard(BuildContext context, ConsultationPharmacist p, {bool alignActions = false}) {
    final experience = _experienceText(p.yearsExperience);
    final metaStyle = serif(13, color: T.n700, height: 1.4);
    // Thứ tự ưu tiên: tên, chuyên môn, sẵn sàng tư vấn; số sao ở góc trên bên phải. Kinh nghiệm, nhà thuốc
    // nằm dưới đường kẻ mảnh, mỗi thứ một dòng.
    return ShellCard(
      key: ValueKey('pharmacist-${p.id}'),
      radius: T.dialogRadius,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: Colors.transparent,
            child: Semantics(
              hint: 'Mở hồ sơ dược sĩ',
              button: true,
              child: InkWell(
                borderRadius: BorderRadius.circular(T.dialogRadius),
                onTap: () => _profile(p),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
                  child: Column(
                    children: [
                      SizedBox(
                        width: double.infinity,
                        child: Stack(
                          alignment: Alignment.topCenter,
                          children: [
                            ExcludeSemantics(
                              child: Avatar(
                                pharmacistInitials(p.name),
                                key: ValueKey('profile-avatar-${p.id}'),
                                size: 64,
                                fill: T.greenTint,
                                text: T.greenHover,
                                url: p.avatarUrl,
                              ),
                            ),
                            Positioned(top: -4, right: 0, child: _ratingBadge(p)),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      _nameText(p, center: true),
                      const SizedBox(height: 2),
                      Text(
                        p.specialties.isEmpty ? 'Dược sĩ tư vấn' : p.specialties.join(', '),
                        textAlign: TextAlign.center,
                        style: serif(13.5, weight: FontWeight.w500, color: T.n800, height: 1.4),
                      ),
                      const SizedBox(height: 10),
                      _dutyStatus(p.onDuty),
                      const SizedBox(height: 4),
                      // Chỉ hứa "tư vấn ngay" khi nút đó bấm được (đang trực và đã có giá).
                      Text(
                        _availabilityText(p),
                        textAlign: TextAlign.center,
                        style: serif(12.5, color: p.onDuty && p.fee != null ? T.greenHover : T.n700, height: 1.35),
                      ),
                      const SizedBox(height: 12),
                      const Divider(height: 1, color: T.n200),
                      const SizedBox(height: 10),
                      Text(experience, textAlign: TextAlign.center, style: metaStyle),
                      if (p.pharmacyName case final name?)
                        Text(name, textAlign: TextAlign.center, style: metaStyle,
                            maxLines: 2, overflow: TextOverflow.ellipsis),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (alignActions) const Spacer(),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: _pharmacistActions(p),
          ),
        ],
      ),
    );
  }

  /// Một nút chính "Tư vấn ngay" khi dược sĩ đang trực. "Đặt lịch" là nút viền phụ
  /// (nút chính khi dược sĩ ngoài ca). Gọi điện mở từ đầu cuộc trò chuyện.
  Widget _pharmacistActions(ConsultationPharmacist p, {bool horizontal = false}) {
    final disabled = controller.submitting || controller.uncertainCreate || _opening;
    final cooldown = consultationRequestCooldown.remaining(currentAccountId, p.id);
    final seconds = _planWait > cooldown ? _planWait : cooldown;
    final instant = !disabled && p.fee != null && seconds == 0;
    const minimumSize = Size(48, 48);
    const buttonPadding = EdgeInsets.symmetric(horizontal: 10, vertical: 8);
    final feeText = switch (p.fee?.feeVnd) {
      null => 'Chưa có giá tư vấn',
      0 => 'Miễn phí',
      final int fee => '${vnd(fee)} / phiên',
    };

    // Dạng danh sách: hai nút cùng hàng, trừ khi cỡ chữ lớn (lúc đó xếp dọc như thẻ lưới).
    final row = horizontal && MediaQuery.textScalerOf(context).scale(14) <= 14 * 1.3;
    if (row) {
      final consult = p.onDuty
          ? FilledButton(
              key: ValueKey('message-${p.id}'),
              style: FilledButton.styleFrom(minimumSize: minimumSize, padding: buttonPadding),
              onPressed: instant ? () => _cardConsult(p, autoVoice: false) : null,
              child: Text(seconds > 0 ? 'Chờ ${seconds}s' : 'Tư vấn ngay', textAlign: TextAlign.center),
            )
          : null;
      final book = OutlinedButton(
        key: ValueKey('book-${p.id}'),
        style: OutlinedButton.styleFrom(
          minimumSize: minimumSize,
          padding: buttonPadding,
          foregroundColor: p.onDuty ? T.n800 : T.green,
          side: BorderSide(color: p.onDuty ? T.n300 : T.green),
        ),
        onPressed: disabled ? null : () => _book(p),
        child: const Text('Đặt lịch'),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (p.onDuty) ...[
            Text(feeText, key: ValueKey('fee-${p.id}'), style: serif(13, weight: FontWeight.w600)),
            const SizedBox(height: 8),
          ],
          Row(
            children: [
              if (consult != null) ...[
                Expanded(flex: 3, child: consult),
                const SizedBox(width: 8),
              ],
              Expanded(flex: 2, child: book),
            ],
          ),
          if (p.onDuty && !_hasCalls && cooldown > 0) ...[
            const SizedBox(height: 6),
            Text(
              '${consultationRequestCooldown.notice(currentAccountId, p.id)} Bạn có thể gửi lại trong chốc lát.',
              style: serif(13, color: T.n700),
            ),
          ],
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (p.onDuty) ...[
          Text(feeText, key: ValueKey('fee-${p.id}'), textAlign: TextAlign.center,
              style: serif(13, weight: FontWeight.w600)),
          const SizedBox(height: 8),
          FilledButton(
            key: ValueKey('message-${p.id}'),
            style: FilledButton.styleFrom(
              minimumSize: minimumSize,
              padding: buttonPadding,
            ),
            onPressed: instant ? () => _cardConsult(p, autoVoice: false) : null,
            child: Text(seconds > 0 ? 'Chờ ${seconds}s' : 'Tư vấn ngay', textAlign: TextAlign.center),
          ),
          const SizedBox(height: 8),
        ],
        OutlinedButton(
          key: ValueKey('book-${p.id}'),
          style: OutlinedButton.styleFrom(
            minimumSize: minimumSize,
            padding: buttonPadding,
            foregroundColor: p.onDuty ? T.n800 : T.green,
            side: BorderSide(color: p.onDuty ? T.n300 : T.green),
          ),
          onPressed: disabled ? null : () => _book(p),
          child: const Text('Đặt lịch'),
        ),
        if (p.onDuty && !_hasCalls && cooldown > 0) ...[
          const SizedBox(height: 6),
          Text(
            '${consultationRequestCooldown.notice(currentAccountId, p.id)} Bạn có thể gửi lại trong chốc lát.',
            style: serif(13, color: T.n700),
          ),
        ],
      ],
    );
  }

  String _remaining(ConsultationSession s) {
    final now = controller.serverTimeFor(s.id);
    if (now == null) return 'Đang cập nhật thời gian chờ…';
    final seconds = s.expiresAt.difference(now).inSeconds;
    return seconds <= 0
        ? 'Đang cập nhật trạng thái…'
        : 'Còn ${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  Widget _directoryAvatar(String name, bool onDuty, {String? url}) => Stack(
    children: [
      Avatar(pharmacistInitials(name), size: 46, url: url),
      if (onDuty)
        Positioned(
          right: 0,
          bottom: 0,
          child: Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: const Color(0xFF438B45),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 2),
            ),
          ),
        ),
    ],
  );

  Widget _sessionCard(ConsultationSession s) {
    final active = s.status == ConsultationStatus.active;
    final started = (s.acceptedAt ?? s.createdAt).toLocal();
    final time =
        '${started.hour.toString().padLeft(2, '0')}:${started.minute.toString().padLeft(2, '0')}';
    final button = _action(
      active ? 'Mở chat' : 'Xem yêu cầu',
      () => active ? _active(s) : _waiting(s.id),
      key: ValueKey('hub-chat-action-${s.id}'),
      icon: active ? PhosphorIconsRegular.chatCircle : null,
    );
    final action = active
        ? ConsultationUnreadIcon(
            controller: widget.attention ?? consultationAttention,
            sessionId: s.id,
            padding: EdgeInsets.zero,
            child: button,
          )
        : button;
    return Container(
      key: ValueKey('session-${s.id}'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: active ? T.infoTint : T.shell,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: microLabel(
                  active ? 'ĐANG TƯ VẤN' : 'ĐANG CHỜ DƯỢC SĨ',
                  color: active ? T.infoInk : T.n700,
                ),
              ),
              if (active) Text('từ $time', style: serif(12, color: T.n700)),
            ],
          ),
          const SizedBox(height: 10),
          if (MediaQuery.sizeOf(context).width >= 350 &&
              s.pharmacistName.length < 24 &&
              MediaQuery.textScalerOf(context).scale(14) <= 16)
            Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      _directoryAvatar(s.pharmacistName, active, url: s.pharmacistAvatarUrl),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s.pharmacistName,
                              style: serif(18, weight: FontWeight.w600),
                            ),
                            Text(s.topic, style: serif(14, color: T.n700)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(width: active ? 116 : 130, child: action),
              ],
            )
          else ...[
            Row(
              children: [
                _directoryAvatar(s.pharmacistName, active, url: s.pharmacistAvatarUrl),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.pharmacistName,
                        style: serif(18, weight: FontWeight.w600),
                      ),
                      Text(s.topic, style: serif(14, color: T.n700)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            action,
          ],
          if (!active) ...[
            const SizedBox(height: 8),
            Text(_remaining(s), style: serif(14, color: T.green)),
          ],
        ],
      ),
    );
  }

  Widget _upcomingRow(Booking? booking) => Container(
    padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
    decoration: BoxDecoration(color: T.shell, borderRadius: BorderRadius.circular(20)),
    child: Row(
      children: [
        const ClinicalGlyph(
          PhosphorIconsRegular.calendarBlank,
          tint: T.infoTint,
          ink: T.infoInk,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              microLabel('LỊCH HẸN SẮP TỚI', color: T.n600),
              const SizedBox(height: 3),
              Text(
                booking == null
                    ? 'Chưa có lịch hẹn đã xác nhận trong 7 ngày tới.'
                    : booking.pharmacistName,
                style: serif(
                  15,
                  weight: booking == null ? FontWeight.w400 : FontWeight.w600,
                ),
              ),
              if (booking != null)
                Text(_appointmentTime(booking.startsAt), style: serif(13, color: T.n700)),
            ],
          ),
        ),
        TextButton(
          key: const ValueKey('consultation-history'),
          onPressed: () => Navigator.of(context).pushNamed('s51'),
          child: const Text('Tất cả'),
        ),
      ],
    ),
  );

  String _appointmentTime(DateTime date) {
    final local = date.toUtc().add(const Duration(hours: 7));
    final weekday = local.weekday == 7 ? 'CN' : 'T${local.weekday + 1}';
    return '$weekday ${local.day}/${local.month}, ${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }

  Widget _connectionError() => ConnectionRetry(
    key: const ValueKey('hub-connection-error'),
    retryKey: const ValueKey('hub-connection-retry'),
    failureTitle: 'Không thể kết nối máy chủ',
    message: 'Kiểm tra kết nối Internet và thử lại sau ít phút.',
    onRetry: _refresh,
    retrying: _refreshing,
  );

  Widget _hubSkeleton() => Semantics(
    key: const ValueKey('hub-loading'),
    label: 'Đang tải danh sách dược sĩ',
    child: ExcludeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: T.n300),
            ),
            child: Row(
              children: [
                _placeholder(92, 22),
                const SizedBox(width: 12),
                Expanded(child: _placeholder(70, 14)),
                const SizedBox(width: 20),
                _placeholder(48, 16),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              _placeholder(22, 24),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _placeholder(126, 10),
                    const SizedBox(height: 9),
                    _placeholder(double.infinity, 17),
                  ],
                ),
              ),
              const SizedBox(width: 20),
              _placeholder(40, 14),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [_placeholder(72, 10), _placeholder(86, 10)],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final width in [94.0, 70.0, 116.0, 102.0, 138.0])
                _placeholder(width, 34),
            ],
          ),
          const SizedBox(height: 16),
          for (var i = 0; i < 3; i++)
            Container(
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: T.n300),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClipOval(child: _placeholder(46, 46)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _placeholder(double.infinity, 19),
                            const SizedBox(height: 10),
                            _placeholder(double.infinity, 14),
                            const SizedBox(height: 10),
                            _placeholder(136, 13),
                            const SizedBox(height: 10),
                            _placeholder(106, 13),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      _placeholder(70, 20),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(child: _placeholder(double.infinity, 48)),
                      const SizedBox(width: 8),
                      Expanded(child: _placeholder(double.infinity, 48)),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
  );

  Widget _placeholder(double width, double height) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: T.n300,
      borderRadius: BorderRadius.circular(3),
    ),
  );

  Future<void> _planDetails() async {
    await Navigator.of(context).pushNamed('s39');
    if (mounted) await Future.wait([_readCoverage(), _readSubscription()]);
  }

  Widget _coverageStrip() {
    // Thao tác tư vấn đứng trước thông tin gói thành viên (S39).
    final known = _readsSubscription ? _subscriptionKnown : true;
    final badge = hubPlanBadge(_subscription?.package);
    final end = _subscription?.endsAt;
    final now =
        _bookings?.serverNow.add(_time - _bookingAnchor) ?? DateTime.now();
    final days = end == null
        ? null
        : (end.difference(now).inSeconds / 86400).ceil().clamp(0, 9999);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: ClinicalSpotlight(
        tint: T.infoTint,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Bắt đầu tư vấn',
                    style: serif(18, weight: FontWeight.w600),
                  ),
                ),
                const SizedBox(width: 12),
                const ClinicalIllustration(ClinicalArt.consultation, size: 54),
              ],
            ),
            if (_bgRequest != null && _bgFree)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _action(
                  'Xem yêu cầu đang chờ',
                  () => _quickMatch(free: true),
                  icon: PhosphorIconsRegular.chatCircleText,
                ),
              ),
            _quickMatchRow(),
            const Divider(height: 1, color: T.n200),
            if (known)
              Row(
                children: [
                  Expanded(
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        Tag(
                          badge.label,
                          key: const ValueKey('hub-plan-badge'),
                          bg: badge.bg,
                          fg: badge.fg,
                          weight: badge.bold ? FontWeight.w800 : FontWeight.w600,
                        ),
                        if (days != null)
                          Text('còn $days ngày', style: serif(14, color: T.n700)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: _planDetails,
                    child: const Text('Xem gói'),
                  ),
                ],
              )
            else if (_subscriptionError != null && !_readingSubscription)
              _notice(_subscriptionError!, _readSubscription)
            else
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Row(
                  children: [
                    _placeholder(92, 22),
                    const SizedBox(width: 12),
                    Expanded(child: _placeholder(70, 14)),
                    const SizedBox(width: 20),
                    _placeholder(48, 16),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _quickMatchRow() {
    final quota = _trial?.quota;
    final fee = _instantQuote?.fee;
    final waiting = _bgRequest != null && !_bgFree;
    final label = waiting
        ? 'Đang chờ dược sĩ nhận · Xem'
        : _bgRequest == null && _planWait > 0
        ? 'Gọi lại sau ${_planWait}s'
        : fee != null && fee.feeVnd > 0 && !_hasCalls
            ? 'Tư vấn ngay · ${vnd(fee.feeVnd)}'
            : 'Tư vấn ngay';
    final remaining = switch (quota?.source) {
      CallSource.groupQuota => quota!.groupRemaining,
      _ => 0,
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (quota != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text('Còn $remaining lượt gọi', key: const ValueKey('hub-quota-label'),
              style: serif(13, color: T.n700)),
          ),
        if (quota != null && quota.groupRemaining > 0 && !quota.memberAllowed)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(quota.hubLabel, style: serif(13, color: T.n700)),
          ),
        _action(label, waiting || (_planWait == 0 && currentAccountId != null) ? () => _consultNow() : null,
          key: const ValueKey('hub-quick-match'),
          secondary: _bgRequest != null && _bgFree),
      ]),
    );
  }

  Future<void> _quickMatch({String? pharmacistId, String? pharmacistName, bool free = false}) async {
    if (_opening) return;
    // Yêu cầu khác loại hoặc khác dược sĩ cần xử lý yêu cầu đang chờ trước.
    if (_bgRequest != null &&
        (free != _bgFree || (pharmacistId != null && pharmacistId != _bgPharmacistId))) {
      await _confirmCancelBackground();
      return;
    }
    // Đang có yêu cầu chờ ở nền: mở lại đúng yêu cầu đó, không hỏi chủ đề lại.
    final resume = _bgRequest;
    final retry = resume == null ? null : _bgQuickSearchInput;
    if (resume == null && _planWait > 0) return;
    if (resume != null) {
      pharmacistId = _bgPharmacistId;
      pharmacistName = _bgPharmacistName;
      free = _bgFree;
    }
    _opening = true;
    final ticket = accountTicket;
    final draftKey = free ? 'free' : 'plan:${pharmacistId ?? '*'}';
    String? result;
    String? exhaustedFreeId;
    try {
      PlanRequestNote? note;
      if (resume == null) {
        // (110) Chủ đề, ghi chú, tệp trước khi gửi — như bảng "Nhắn ngay", không qua thanh toán.
        note = await showPlanRequestSheet(
          context,
          account: currentAccountId,
          pharmacistName: pharmacistName,
          pharmacistAvatarUrl: controller.pharmacists.where((p) => p.id == pharmacistId).firstOrNull?.avatarUrl,
          usesCallQuota: !free,
          quotaLabel: free ? 'Miễn phí · nhắn tin và gọi thoại, không trừ lượt' : _trial?.quota.hubLabel,
          draft: _drafts[draftKey] ?? const ConsultationRequestDraft(),
          onDraftChanged: (d) => _drafts[draftKey] = d,
          uploads: widget.planUploads?.call(),
        );
        if (note == null || !mounted || !ownsTicket(ticket)) return;
      } else {
        // Màn chờ tự hỏi trạng thái; hub thôi hỏi ở nền cho tới khi người dùng lại bấm back.
        _bgPoll?.cancel();
        _bgPoll = null;
        _bgRequest = null;
        _bgQuickSearchInput = null;
      }
      final id = pharmacistId, name = pharmacistName;
      result = await Navigator.of(context).push<String>(
        ConnectedMaterialPageRoute(
          offlineMessage: 'Kết nối Internet để cập nhật tình trạng tìm dược sĩ.',
          settings: const RouteSettings(name: planCallWaitingRoute),
          builder: (_) => PlanCallWaitingView(
            api: widget.planCalls ?? planCallApi,
            pharmacistId: id,
            note: note,
            free: free,
            resumeRequestId: resume,
            hasPaidFallback: _hasPaidFallback,
            onPaidFallback: (id) => exhaustedFreeId = id,
            onBackground: (requestId) => _startBackground(requestId, id, name, free: free, quickSearchInput: retry),
            account: currentAccountId,
            cooldown: widget.planCooldown ?? planCallCooldown,
          ),
        ),
      );
    } finally {
      _opening = false;
    }
    if (!ownsTicket(ticket) || !mounted) return;
    if (result == planWaitRequote || result == planWaitPaidRequote) {
      _returnedToHub();
      await _consultNow(
        autoVoice: retry?.autoVoice ?? false,
        paidOnly: result == planWaitPaidRequote,
        retry: retry,
        previousQuickSearchId: exhaustedFreeId,
      );
    } else if (result == planWaitBookInstead || result == planWaitBookAfterSearch) {
      _drafts.remove(draftKey);
      _returnedToHub();
      if (result == planWaitBookAfterSearch) {
        await _bookInstead(null, null);
      } else {
        await _bookInstead(pharmacistId, pharmacistName);
      }
    } else if (result != null) {
      _drafts.remove(draftKey);
      await _openActive(result);
    } else {
      _returnedToHub();
    }
    if (ownsTicket(ticket)) await _readTrial();
  }

  Future<void> _confirmCancelBackground() async {
    final id = _bgRequest;
    if (id == null) return;
    final quick = _bgPharmacistId == null;
    final pharmacistName = _bgPharmacistName;
    final yes = await showClinicalConfirmation(
      context,
      ClinicalConfirmation(
        key: const ValueKey('plan-cancel-background'),
        title: quick ? 'Huỷ tìm nhanh?' : 'Huỷ yêu cầu đang chờ?',
        message: pharmacistName?.isNotEmpty == true
            ? 'Yêu cầu tư vấn với $pharmacistName sẽ dừng. Bạn giữ nguyên lượt và có thể thử lại sau 30 giây.'
            : 'Bạn giữ nguyên lượt tư vấn và có thể thử lại sau 30 giây.',
        confirmLabel: quick ? 'Huỷ tìm nhanh' : 'Huỷ yêu cầu',
        cancelLabel: 'Tiếp tục chờ',
        confirmKey: const ValueKey('plan-cancel-background-yes'),
        destructive: true,
      ),
    );
    if (yes != true || !mounted || _bgRequest != id) return;
    final ticket = accountTicket;
    try {
      final after = await (widget.planCalls ?? planCallApi).cancel(id);
      if (!ownsTicket(ticket)) return;
      _stopBackground();
      if (after.status == PlanCallStatus.accepted && after.sessionId != null) {
        // Có dược sĩ vừa nhận đúng lúc bấm huỷ: vào phiên thay vì bỏ.
        await _openActive(after.sessionId!);
        return;
      }
      if (after.status == PlanCallStatus.cancelled) {
        (widget.planCooldown ?? planCallCooldown).start(currentAccountId);
        _ensureCooldownTicker();
      }
      if (mounted) setState(() {});
    } on PlanCallFailure catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  /// "Bạn đã chờ quá lâu? … đặt ngay": yêu cầu đã huỷ, mở màn đặt lịch (S55). Gửi thẳng một dược sĩ thì đặt với
  /// đúng dược sĩ đó; ghép nhanh (chưa có dược sĩ) thì chọn dược sĩ trước — S55 cần một dược sĩ.
  Future<void> _bookInstead(String? pharmacistId, String? pharmacistName) async {
    var id = pharmacistId, name = pharmacistName;
    String? avatarUrl;
    if (id == null) {
      final picked = await _pickPharmacist();
      if (picked == null || !mounted) return;
      id = picked.id;
      name = picked.name;
      avatarUrl = picked.avatarUrl;
    }
    final listed = controller.pharmacists.where((p) => p.id == id).firstOrNull;
    name ??= listed?.name ?? '';
    avatarUrl ??= listed?.avatarUrl;
    await Navigator.of(context).pushNamed(
      's55',
      arguments: BookingPharmacist(id, name, requireCoverage: true, avatarUrl: avatarUrl),
    );
  }

  Future<ConsultationPharmacist?> _pickPharmacist() {
    final list = [...controller.pharmacists]..sort((a, b) => (b.onDuty ? 1 : 0).compareTo(a.onDuty ? 1 : 0));
    return showModalBottomSheet<ConsultationPharmacist>(
      context: context,
      isScrollControlled: true,
      backgroundColor: T.ground,
      builder: (sheet) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * 0.7),
          child: Column(
            key: const ValueKey('plan-book-picker'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
                child: Text('Chọn dược sĩ để đặt lịch', style: serif(19, weight: FontWeight.w600)),
              ),
              if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text('Chưa tải được danh sách dược sĩ.', style: serif(14, color: T.n700)),
                ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final p in list)
                      ListTile(
                        key: ValueKey('plan-book-${p.id}'),
                        title: Text(p.name, style: serif(15.5, weight: FontWeight.w600)),
                        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          if (p.specialties.isNotEmpty)
                            Text(p.specialties.take(2).join(', '), style: serif(13, color: T.n700)),
                          _dutyStatus(p.onDuty),
                        ]),
                        trailing: const PhosphorIcon(PhosphorIconsDuotone.caretRight, size: 16, color: T.n600),
                        onTap: () => Navigator.of(sheet).pop(p),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}


Widget _requestHeading(BuildContext context, {bool? autoVoice, bool enabled = true}) {
  final (title, icon) = switch (autoVoice) {
    true => ('Gọi dược sĩ', PhosphorIconsRegular.phoneCall),
    false => ('Tư vấn với dược sĩ', PhosphorIconsRegular.chatCircleText),
    null => ('Tư vấn ngay', PhosphorIconsRegular.chatCircleText),
  };
  return Padding(
    padding: const EdgeInsets.fromLTRB(20, 4, 12, 6),
    child: Row(
      children: [
        if (autoVoice != null) ...[
          ExcludeSemantics(child: ClinicalGlyph(icon, tint: T.infoTint, ink: T.infoInk)),
          const SizedBox(width: 9),
        ],
        Expanded(
          child: Semantics(
            header: true,
            child: Text(title, style: serif(20, weight: FontWeight.w700, height: 1.25)),
          ),
        ),
        IconButton(
          tooltip: 'Đóng bảng tư vấn',
          style: IconButton.styleFrom(
            minimumSize: const Size.square(48),
            visualDensity: VisualDensity.standard,
          ),
          onPressed: enabled ? () => Navigator.of(context).maybePop() : null,
          icon: const Icon(PhosphorIconsRegular.x, color: T.n700),
        ),
      ],
    ),
  );
}

Widget _requestTopics(TextEditingController controller, {bool enabled = true}) => Wrap(
  spacing: 8,
  runSpacing: 4,
  children: [
    for (final topic in const ['Tương tác thuốc', 'Liều dùng', 'Tác dụng phụ', 'Đơn thuốc', 'Khác'])
      ChoiceChip(
        label: Text(topic),
        labelStyle: serif(13, color: controller.text == topic ? T.infoInk : T.n800, weight: FontWeight.w600),
        selected: controller.text == topic,
        selectedColor: T.infoTint,
        backgroundColor: T.shell,
        showCheckmark: false,
        materialTapTargetSize: MaterialTapTargetSize.padded,
        shape: const StadiumBorder(),
        side: BorderSide(color: controller.text == topic ? T.info : T.n200),
        onSelected: enabled ? (_) => controller.text = topic : null,
      ),
  ],
);

Widget _requestPrivacy() => Padding(
  padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const ExcludeSemantics(
        child: Icon(PhosphorIconsRegular.shieldCheck, size: 18, color: T.infoInk),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          'Dược sĩ chỉ xem hồ sơ và thuốc bạn đã cấp quyền. Mỗi lần xem đều được ghi lại.',
          style: serif(13, color: T.n700, height: 1.4),
        ),
      ),
    ],
  ),
);

Widget _person(
  String name,
  String subtitle, {
  String? avatarUrl,
  Widget? badge,
}) => Row(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    Avatar(pharmacistInitials(name), size: 44, fill: T.shell, text: T.infoInk, url: avatarUrl),
    const SizedBox(width: 10),
    Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(name, style: serif(18, weight: FontWeight.w600)),
          if (subtitle.isNotEmpty || badge != null)
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (subtitle.isNotEmpty)
                  Text(subtitle, style: serif(14, color: T.n700)),
                ?badge,
              ],
            ),
        ],
      ),
    ),
  ],
);
Widget _notice(String text, VoidCallback retry) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    Text(text, style: serif(14, color: T.n700)),
    TextButton(onPressed: retry, child: const Text('Thử lại')),
  ],
);
Widget _action(
  String label,
  VoidCallback? tap, {
  Key? key,
  bool secondary = false,
  IconData? icon,
}) => Semantics(
  button: true,
  enabled: tap != null,
  child: secondary
      ? SecondaryButton(
          label,
          key: key,
          onTap: tap,
          icon: icon,
          text: tap == null ? T.n500 : T.green,
        )
      : PrimaryButton(
          label,
          key: key,
          onTap: tap,
          icon: icon,
          color: tap == null ? T.n400 : T.green,
        ),
);

class _RequestSheet extends StatefulWidget {
  final Future<bool> Function(BuildContext) authorize;
  final ConsultationController controller;
  final ConsultationPharmacist pharmacist;
  final ConsultationRequestDraft draft;
  final ValueChanged<ConsultationRequestDraft>? onDraftChanged;
  final ConsultationCheckoutApi? checkout;
  final Future<ConsultationFee> Function()? loadFee;
  final Future<String?> Function(ConsultationFee, PlanRequestNote)? sendFree;
  final bool autoVoice;
  const _RequestSheet({
    required this.authorize,
    required this.controller,
    required this.pharmacist,
    required this.draft,
    this.onDraftChanged,
    this.checkout,
    this.loadFee,
    this.sendFree,
    this.autoVoice = false,
  });
  @override
  State<_RequestSheet> createState() => _RequestSheetState();
}

class _RequestSheetState extends State<_RequestSheet>
    with ConsultationAccountScope<_RequestSheet> {
  @override
  String? get currentAccountId => widget.controller.repository.accountId;
  @override
  void accountChanged() {
    _topic.clear();
    _note.clear();
    _uploads.clear();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  late final _topic = TextEditingController(text: widget.draft.topic);
  late final _note = TextEditingController(text: widget.draft.note);
  String? _topicError, _noteError;
  late ConsultationFee? _fee = widget.pharmacist.fee;
  // DFOI-335: tệp tải lên ngay khi chọn; gửi chỉ khi mọi tệp đã lên.
  final _uploads = NoteAttachmentUploads();
  bool _showFileBlocker = false;
  bool _preparing = true;
  String? _prepareError;
  @override
  void initState() {
    super.initState();
    _topic.addListener(_edit);
    _note.addListener(_edit);
    WidgetsBinding.instance.addPostFrameCallback((_) => _prepare());
  }

  Future<void> _prepare() async {
    if (!mounted) return;
    final ticket = accountTicket;
    final c = widget.controller;
    setState(() {
      _preparing = true;
      _prepareError = null;
    });
    try {
      if (!await widget.authorize(context)) {
        if (mounted && ownsTicket(ticket)) Navigator.of(context).pop();
        return;
      }
      if (!ownsTicket(ticket)) return;
      await c.reconcile();
      if (!ownsTicket(ticket)) return;
      if (c.directoryError != null) {
        throw c.directoryError!;
      }
      if (widget.loadFee != null) {
        final fee = await widget.loadFee!();
        if (!ownsTicket(ticket)) return;
        _fee = fee;
      }
      c.select(widget.pharmacist.id);
      if (!c.canSubmit || c.selectedId != widget.pharmacist.id) {
        setState(() {
          _prepareError =
              'Dược sĩ hiện không khả dụng. Vui lòng thử lại hoặc chọn dược sĩ khác.';
        });
      }
    } catch (_) {
      if (ownsTicket(ticket)) {
        setState(() {
          _prepareError = 'Chưa tải được thông tin. Vui lòng thử lại.';
        });
      }
    } finally {
      if (ownsTicket(ticket)) setState(() => _preparing = false);
    }
  }

  void _edit() {
    if (currentAccountId != accountTicket.$1) {
      syncAccount();
      return;
    }
    widget.onDraftChanged?.call(
      ConsultationRequestDraft(topic: _topic.text, note: _note.text),
    );
    setState(() {
      if (_topicError != null &&
          _topic.text.trim().isNotEmpty &&
          _topic.text.trim().runes.length <= 200) {
        _topicError = null;
      }
      if (_noteError != null && _note.text.trim().runes.length <= 2000) {
        _noteError = null;
      }
    });
  }

  @override
  void dispose() {
    _topic.dispose();
    _note.dispose();
    _uploads.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    syncAccount();
    final c = widget.controller;
    if (_preparing ||
        _prepareError != null ||
        !c.canSubmit ||
        c.submitting ||
        c.uncertainCreate) {
      return;
    }
    setState(() {
      _topicError =
          _topic.text.trim().isEmpty || _topic.text.trim().runes.length > 200
          ? 'Nhập chủ đề từ 1–200 ký tự.'
          : null;
      _noteError = _note.text.trim().runes.length > 2000
          ? 'Ghi chú tối đa 2000 ký tự.'
          : null;
      _showFileBlocker = _uploads.blocker != null;
    });
    if (_topicError != null || _noteError != null || _showFileBlocker) return;
    // DFOI-308: trả trước; confirm_payment tạo yêu cầu. Bản nháp chỉ bị xoá khi đã trả xong (S31 làm việc đó).
    final fee = _fee;
    if (fee == null) return;
    final details = PlanRequestNote(
      topic: _topic.text.trim(), note: _note.text.trim(), attachmentIds: _uploads.ids);
    if (fee.feeVnd == 0 && widget.sendFree != null) {
      final session = await widget.sendFree!(fee, details);
      if (mounted && session != null) Navigator.of(context).pop(session);
      return;
    }
    final paid = await Navigator.of(context).push<ConsultationPaid>(
      ConnectedMaterialPageRoute(
        offlineMessage: 'Kết nối Internet để thanh toán hoặc kiểm tra giao dịch.',
        builder: (_) => ConsultationPaymentView(
          api: widget.checkout,
          pharmacistId: widget.pharmacist.id,
          pharmacistName: widget.pharmacist.name,
          fee: fee,
          autoVoice: widget.autoVoice,
          topic: _topic.text.trim(),
          note: _note.text.trim().isEmpty ? null : _note.text.trim(),
          attachmentIds: _uploads.ids,
        ),
      ),
    );
    final session = paid?.freeQuote != null && widget.sendFree != null
        ? await widget.sendFree!(paid!.freeQuote!, details)
        : paid?.sessionId;
    if (!mounted || session == null) return;
    // Đã trả và đã có yêu cầu: trả id cho nơi gọi mở theo id, không đọc detail ở đây.
    Navigator.of(context).pop(session);
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.controller,
    builder: (context, _) {
      final c = widget.controller;
      return PopScope(
        canPop: !c.submitting,
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .9),
            child: SafeArea(
              top: false,
              minimum: const EdgeInsets.only(bottom: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ModalSheetDragHandle(
                    key: const ValueKey('request-sheet-drag-handle'),
                    color: T.n400,
                    onDismiss: c.submitting ? null : () => Navigator.of(context).maybePop(),
                  ),
                  _requestHeading(context, autoVoice: widget.autoVoice, enabled: !c.submitting),
                  const Divider(height: 1, color: T.n200),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                      child: AnimatedSwitcher(
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 220),
                        layoutBuilder: (current, previous) => Stack(
                          alignment: Alignment.topLeft,
                          children: [
                            for (final child in previous) IgnorePointer(child: ExcludeSemantics(child: child)),
                            ?current,
                          ],
                        ),
                        child: _preparing
                            ? _requestSkeleton()
                            : _prepareError != null
                            ? Column(
                                key: const ValueKey('request-sheet-error'),
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(_prepareError!, style: serif(14, color: T.red)),
                                  TextButton(onPressed: _prepare, child: const Text('Thử lại')),
                                ],
                              )
                            : Column(
                                key: const ValueKey('request-sheet-form'),
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  ClinicalSpotlight(
                                    tint: T.infoTint,
                                    padding: const EdgeInsets.all(12),
                                    child: _person(
                                      widget.pharmacist.name,
                                      c.error?.code == 4004 ? 'Ngoài ca' : 'Đang trực',
                                      avatarUrl: widget.pharmacist.avatarUrl,
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                  _requestInput(
                                    label: 'Chủ đề tư vấn',
                                    hint: 'Ví dụ: Cách dùng thuốc sau bữa ăn',
                                    controller: _topic,
                                    key: const ValueKey('consultation-topic'),
                                    limit: 200,
                                    error: _topicError,
                                    enabled: !c.submitting,
                                  ),
                                  const SizedBox(height: 6),
                                  _requestTopics(_topic, enabled: !c.submitting),
                                  const SizedBox(height: 12),
                                  _requestInput(
                                    label: 'Ghi chú (không bắt buộc)',
                                    hint: 'Thuốc đang dùng, triệu chứng…',
                                    controller: _note,
                                    key: const ValueKey('consultation-note'),
                                    limit: 2000,
                                    error: _noteError,
                                    enabled: !c.submitting,
                                  ),
                                  const SizedBox(height: 12),
                                  NoteAttachmentPicker(
                                    uploads: _uploads,
                                    enabled: !c.submitting,
                                    showBlocker: _showFileBlocker,
                                    compact: true,
                                  ),
                                  const SizedBox(height: 10),
                                  _requestPrivacy(),
                                  if (c.error case final error?)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 8),
                                      child: Text(error.message, style: serif(14, color: T.red)),
                                    ),
                                ],
                              ),
                      ),
                    ),
                  ),
                  if (!_preparing && _prepareError == null) ...[
                    const Divider(height: 1, color: T.n200),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if ((_fee?.feeVnd ?? 0) > 0 && MediaQuery.viewInsetsOf(context).bottom == 0) ...[
                            Text(
                              'Tự động hoàn tiền nếu dược sĩ không nhận trong 15 phút.',
                              style: serif(12, color: T.n700, height: 1.35),
                            ),
                            const SizedBox(height: 8),
                          ],
                          _action(
                            switch (_fee?.feeVnd) {
                              null => 'Dược sĩ chưa có giá',
                              0 => 'Gửi yêu cầu miễn phí',
                              final int fee => 'Tiếp tục thanh toán · ${vnd(fee)}',
                            },
                            c.canSubmit && _fee != null && _topic.text.trim().isNotEmpty ? _submit : null,
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    },
  );

  Widget _requestSkeleton() => Semantics(
    label: 'Đang tải biểu mẫu tư vấn',
    child: ExcludeSemantics(
      child: Column(
        key: const ValueKey('request-sheet-loading'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                alignment: Alignment.center,
                children: [
                  _skeletonBox(
                    const SizedBox(width: 44, height: 44),
                    circle: true,
                  ),
                  const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ],
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _skeletonBox(
                      Text(
                        widget.pharmacist.name,
                        style: serif(18, weight: FontWeight.w600),
                      ),
                    ),
                    _skeletonBox(Text('Đang trực', style: serif(14))),
                  ],
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 22, bottom: 8),
            child: _skeletonBox(microLabel('CHỦ ĐỀ', color: T.n700)),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final topic in [
                'Tương tác thuốc',
                'Liều dùng',
                'Tác dụng phụ',
                'Đơn thuốc',
                'Khác',
              ])
                _skeletonBox(Chip2(topic)),
            ],
          ),
          const SizedBox(height: 18),
          _skeletonField('BẠN MUỐN HỎI GÌ?', 200),
          const SizedBox(height: 18),
          _skeletonField('GHI CHÚ · KHÔNG BẮT BUỘC', 2000),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _skeletonBox(const SizedBox(width: 22, height: 22)),
              const SizedBox(width: 8),
              Expanded(
                child: _skeletonBox(
                  Text(
                    'Trong phiên tư vấn, dược sĩ được xem hồ sơ sức khỏe và thuốc mà bạn đã cấp quyền truy cập. Mỗi lần xem đều được ghi lại.',
                    style: serif(14, color: T.n700),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          _skeletonBox(_action('Gửi yêu cầu', null)),
          const SizedBox(height: 12),
          _skeletonBox(
            Text(
              'Dược sĩ có 15 phút để nhận. Bạn sẽ nhận thông báo.',
              style: serif(13, color: T.n700),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _skeletonBox(Widget child, {bool circle = false}) => IgnorePointer(
    child: Stack(
      children: [
        Opacity(opacity: 0, child: child),
        Positioned.fill(
          child: Padding(
            padding: circle
                ? EdgeInsets.zero
                : const EdgeInsets.symmetric(vertical: 3),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: T.n300,
                shape: circle ? BoxShape.circle : BoxShape.rectangle,
                borderRadius: circle ? null : BorderRadius.circular(3),
              ),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _skeletonField(String label, int max) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _skeletonBox(microLabel(label, color: T.n600, size: 10)),
      _skeletonBox(
        InputDecorator(
          decoration: const InputDecoration(border: UnderlineInputBorder()),
          child: Text(' ', style: serif(16)),
        ),
      ),
      Align(
        alignment: Alignment.centerRight,
        child: _skeletonBox(Text('0/$max', style: serif(12, color: T.n600))),
      ),
    ],
  );
}

/// Bảng soạn yêu cầu tư vấn ngay. Caller dùng [PlanRequestNote] để mở màn chờ hoặc thanh toán.
Future<PlanRequestNote?> showPlanRequestSheet(
  BuildContext context, {
  required String? account,
  String? pharmacistName,
  String? pharmacistAvatarUrl,
  String? quotaLabel,
  int? paidFeeVnd,
  bool? autoVoice,
  bool usesCallQuota = true,
  ConsultationRequestDraft draft = const ConsultationRequestDraft(),
  ValueChanged<ConsultationRequestDraft>? onDraftChanged,
  NoteAttachmentUploads? uploads,
}) => showModalBottomSheet<PlanRequestNote>(
  context: context,
  isScrollControlled: true,
  enableDrag: false,
  isDismissible: false,
  useSafeArea: true,
  backgroundColor: T.shell,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
  ),
  builder: (_) => _PlanRequestSheet(
    account: account,
    pharmacistName: pharmacistName,
    pharmacistAvatarUrl: pharmacistAvatarUrl,
    quotaLabel: quotaLabel,
    paidFeeVnd: paidFeeVnd,
    autoVoice: autoVoice,
    usesCallQuota: usesCallQuota,
    draft: draft,
    onDraftChanged: onDraftChanged,
    uploads: uploads,
  ),
);

class _PlanRequestSheet extends StatefulWidget {
  final String? account, pharmacistName, pharmacistAvatarUrl, quotaLabel;

  /// (130) Tìm nhanh trả phí: nút dẫn sang thanh toán, dòng cuối nói về hoàn tiền thay vì lượt.
  final int? paidFeeVnd;
  final bool? autoVoice;
  final bool usesCallQuota;
  final ConsultationRequestDraft draft;
  final ValueChanged<ConsultationRequestDraft>? onDraftChanged;
  final NoteAttachmentUploads? uploads;
  const _PlanRequestSheet({
    required this.account,
    this.pharmacistName,
    this.pharmacistAvatarUrl,
    this.quotaLabel,
    this.paidFeeVnd,
    this.autoVoice,
    required this.usesCallQuota,
    required this.draft,
    this.onDraftChanged,
    this.uploads,
  });
  @override
  State<_PlanRequestSheet> createState() => _PlanRequestSheetState();
}

class _PlanRequestSheetState extends State<_PlanRequestSheet>
    with ConsultationAccountScope<_PlanRequestSheet> {
  @override
  String? get currentAccountId => widget.account;
  @override
  void accountChanged() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  late final _topic = TextEditingController(text: widget.draft.topic);
  late final _note = TextEditingController(text: widget.draft.note);
  late final _uploads = widget.uploads ?? NoteAttachmentUploads();
  String? _topicError, _noteError;
  bool _showFileBlocker = false;
  final _attachmentsKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _topic.addListener(_edit);
    _note.addListener(_edit);
  }

  void _edit() {
    widget.onDraftChanged?.call(ConsultationRequestDraft(topic: _topic.text, note: _note.text));
    setState(() {
      if (_topicError != null && _topic.text.trim().isNotEmpty && _topic.text.trim().runes.length <= 200) {
        _topicError = null;
      }
      if (_noteError != null && _note.text.trim().runes.length <= 2000) _noteError = null;
    });
  }

  void _submit() {
    setState(() {
      _topicError = _topic.text.trim().isEmpty || _topic.text.trim().runes.length > 200
          ? 'Nhập chủ đề từ 1–200 ký tự.'
          : null;
      _noteError = _note.text.trim().runes.length > 2000 ? 'Ghi chú tối đa 2000 ký tự.' : null;
      _showFileBlocker = _uploads.blocker != null;
    });
    final GlobalKey? errorKey = _topicError != null
        ? GlobalObjectKey(_topic)
        : _noteError != null
            ? GlobalObjectKey(_note)
            : _showFileBlocker ? _attachmentsKey : null;
    if (errorKey != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final target = errorKey.currentContext;
        if (target != null) Scrollable.ensureVisible(target, alignment: .12);
      });
      return;
    }
    Navigator.of(context).pop(PlanRequestNote(
      topic: _topic.text.trim(),
      note: _note.text.trim().isEmpty ? null : _note.text.trim(),
      attachmentIds: _uploads.ids,
    ));
  }

  @override
  void dispose() {
    _topic.dispose();
    _note.dispose();
    if (widget.uploads == null) _uploads.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fee = widget.paidFeeVnd;
    final quota = widget.quotaLabel;
    final policy = fee != null
        ? 'Trả trước ${vnd(fee)} cho một phiên. Nếu bạn hủy hoặc không có dược sĩ nhận, tiền được hoàn tự động.'
        : widget.usesCallQuota
            ? 'Chỉ trừ 1 lượt khi có dược sĩ nhận. Bạn có thể chờ tối đa 3 phút.'
            : 'Phiên này miễn phí và không dùng lượt gọi. Bạn có thể chờ tối đa 3 phút.';
    return Padding(
      key: const ValueKey('plan-request-sheet'),
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .9),
        child: SafeArea(
          top: false,
          minimum: const EdgeInsets.only(bottom: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _requestHeading(context, autoVoice: widget.autoVoice),
              const Divider(height: 1, color: T.n200),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ClinicalSpotlight(
                        tint: T.infoTint,
                        padding: const EdgeInsets.all(12),
                        child: _person(
                          widget.pharmacistName ?? 'Mọi dược sĩ đang trực',
                          widget.pharmacistName == null
                              ? 'Người nhận đầu tiên sẽ tư vấn cho bạn'
                              : 'Đang trực',
                          avatarUrl: widget.pharmacistAvatarUrl,
                          badge: quota == null
                              ? null
                              : Tag(
                                  quota,
                                  key: const ValueKey('plan-sheet-quota'),
                                  bg: T.shell,
                                  fg: T.green,
                                ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      _planField(
                        label: 'Chủ đề tư vấn',
                        hint: 'Ví dụ: Cách dùng thuốc sau bữa ăn',
                        controller: _topic,
                        key: const ValueKey('consultation-topic'),
                        limit: 200,
                        error: _topicError,
                      ),
                      const SizedBox(height: 8),
                      _requestTopics(_topic),
                      const SizedBox(height: 12),
                      _planField(
                        label: 'Ghi chú (không bắt buộc)',
                        hint: 'Thuốc đang dùng, triệu chứng…',
                        controller: _note,
                        key: const ValueKey('consultation-note'),
                        limit: 2000,
                        error: _noteError,
                      ),
                      const SizedBox(height: 16),
                      NoteAttachmentPicker(
                        key: _attachmentsKey,
                        uploads: _uploads,
                        showBlocker: _showFileBlocker,
                        compact: true,
                      ),
                      const SizedBox(height: 12),
                      _requestPrivacy(),
                    ],
                  ),
                ),
              ),
              const Divider(height: 1, color: T.n200),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (MediaQuery.viewInsetsOf(context).bottom == 0) ...[
                      Text(policy, style: serif(12, color: T.n700, height: 1.35)),
                      const SizedBox(height: 8),
                    ],
                    _action(
                      fee == null ? 'Gửi yêu cầu' : 'Thanh toán ${vnd(fee)}',
                      _topic.text.trim().isNotEmpty ? _submit : null,
                      key: const ValueKey('plan-sheet-submit'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _planField({
    required String label,
    required String hint,
    required TextEditingController controller,
    required Key key,
    required int limit,
    String? error,
  }) => KeyedSubtree(
    key: GlobalObjectKey(controller),
    child: _requestInput(
      label: label,
      hint: hint,
      controller: controller,
      key: key,
      limit: limit,
      error: error,
    ),
  );
}

Widget _requestInput({
  required String label,
  required String hint,
  required TextEditingController controller,
  required Key key,
  required int limit,
  String? error,
  bool enabled = true,
}) {
  final length = controller.text.trim().runes.length;
  final border = OutlineInputBorder(
    borderRadius: BorderRadius.circular(T.smallRadius),
  );
  return TextField(
    key: key,
    controller: controller,
    enabled: enabled,
    minLines: 1,
    maxLines: 4,
    style: serif(15),
    decoration: InputDecoration(
      labelText: label,
      floatingLabelBehavior: FloatingLabelBehavior.always,
      hintText: hint,
      filled: true,
      fillColor: T.shell,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      border: border,
      enabledBorder: border.copyWith(borderSide: const BorderSide(color: T.n300)),
      errorText: error,
      errorMaxLines: 3,
      counterText: length == 0 ? '' : '$length/$limit',
    ),
  );
}

/// Nhãn gói ở hub S31: tên gói như trong `subscription_packages` (096), màu Vàng (GOLD), bạc (FAMILY), xám (FREE).
({String label, Color bg, Color fg, bool bold}) hubPlanBadge(String? package) => switch (package) {
      'GOLD' => (label: 'Sức Khỏe Là Vàng', bg: const Color(0xFFF5E6B3), fg: const Color(0xFF7A5A00), bold: true),
      'FAMILY' => (label: 'Gia Đình Là Số 1', bg: const Color(0xFFDCE1E7), fg: const Color(0xFF46505C), bold: true),
      _ => (label: 'Miễn Phí', bg: T.n200, fg: T.n700, bold: false),
    };
