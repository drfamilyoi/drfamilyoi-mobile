// DrFamilyOi Dược sĩ — route registry + app entry.
// Screen ids match the handoff (`p03`–`p36`; p01/p02 splash + login were
// dropped for S01/S02); `p37`+ come from the UC doc.
// The widget test pumps every entry, so a route is dead the moment it stops
// building.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import '../prototype/design.dart' show appTheme;
import 'design.dart';
import 'tab_shell.dart';
import 'setup_tour.dart';
import 'screens/registration.dart';
import 'screens/profile.dart';
import 'screens/duty.dart';
import '../features/orders/prescription_purchase.dart' show prescriptionPurchaseInboxRoute;
import 'screens/orders.dart';
import 'screens/consult_requests.dart';
import 'screens/consult_room.dart';
import 'screens/consult_notes.dart';
import 'screens/reviews.dart';
import 'screens/earnings.dart';
import 'screens/records_settings.dart';
import 'screens/bookings.dart';
import 'screens/account.dart';
import 'screens/signup.dart';
import '../features/auth/phone_screens.dart' as auth;
import 'screens/consultation_queue.dart';
import 'screens/history.dart';
import 'screens/order_history.dart';
import 'screens/clinical_review.dart';
import 'data/backend.dart';
import 'data/session.dart';
import '../features/consultation/consultation_runtime.dart';
import '../features/consultation/consultation_routing.dart';
import '../features/consultation/consultation_queue_navigation.dart';
import '../features/consultation/consultation_workspace_navigation.dart';
import '../core/network/mobile_offline_pages.dart';
import '../core/widgets/route_not_found.dart';
import '../features/notifications/inbox.dart' show InboxRepo;

final Map<String, WidgetBuilder> kRoutes = <String, WidgetBuilder>{
  // A — Registration & vetting (UC 02, 04, 05, 16)
  'p03': (_) => const P03ApplicationInfo(),
  pharmacyApplicationRoute: (_) => const PharmacyApplicationStep(),
  'p04': (_) => const P04DocumentUpload(),
  'p05': (_) => const P05PendingReview(),
  'p06': (_) => const P06Approved(),
  // B — Profile, credentials & availability (UC 17, 18, 54)
  'p07': (_) => const P07Profile(),
  'p08': (_) => const P08PublicProfile(),
  'p09': (_) => const P09Credentials(),
  'p10': (_) => const P10Availability(),
  // C — Duty console & analytics (UC 55, 79)
  // p12 (ngoài ca) là cùng màn với p11: trạng thái lấy từ on_duty, không từ route.
  'p11': (_) => const P11DutyConsole(),
  'p12': (_) => const P11DutyConsole(),
  'p13': (_) => const P13DutyToggle(),
  'p14': (_) => const P14Stats(),
  // D — Instant consultation intake (UC 64, 66)
  'p15': (_) => const P15ConsultationQueue(),
  pharmacistConsultationRequestsRoute: (_) => const P15ConsultationQueue(),
  'p16': (_) => const P16RejectReasons(),
  'p17': (_) => const P17CallQueue(),
  'p18': (_) => const P18Connecting(),
  // E — Consultation room (UC 68–72)
  'p19': (_) => const P19Chat(),
  pharmacistConsultationChatRoute: (_) => const P19Chat(),
  'p20': (_) => const P20PatientRecord(),
  'p21': (_) => const P21CurrentMeds(),
  'p22': (_) => const P22VideoCall(),
  'p23': (_) => const P23InCallDrugLookup(),
  // F — Notes (UC 72). Kết thúc phiên là nút "Kết thúc ca" trên p19; p25/p26 mock đã bỏ (DFOI-405).
  'p24': (_) => const P24ConsultNote(),
  // G — Reviews (UC 76)
  'p27': (_) => const P27Reviews(),
  // H — Earnings & payout (UC 78, 90)
  'p28': (_) => const P28ConsultationHistory(),
  'p29': (_) => const P29Earnings(),
  'p30': (_) => const P30PayoutHistory(),
  'p52': (context) => switch (ModalRoute.of(context)?.settings.arguments) {
        PharmacyOrderHistoryArgs(:final id) => PharmacyOrderEarning(orderId: id),
        String paymentId => P52ConsultationEarning(paymentId: paymentId),
        _ => const PharmacyOrderHistoryScreen(),
      },
  // I — Payout info, records & settings (UC 19, 74, 47, 49)
  'p32': (_) => const P32PayoutInfo(),
  'p33': (_) => const P33PayoutPeriod(),
  'p34': (_) => const P34ConsultHistory(),
  'p35': (_) => const P35DrugLookup(),
  'p36': (_) => const P36Settings(),
  'p55': (_) => const P55Inbox(),
  // K — account, auth & compliance (from the UC doc, not the design handoff)
  'p37': (_) => const P37ForgotPassword(),
  'p38': (_) => const P38Otp(),
  'p39': (_) => const P39NewPassword(),
  'p40': (_) => const P40ChangePassword(),
  'p41': (_) => const P41Terms(),
  'p42': (_) => const P42DataAccount(),
  'p43': (_) => const P43Complaints(),
  // J — payout application step, duty prompt, scheduled bookings, suspension
  'p44': (_) => const P44ApplicationPayout(),
  'p45': (_) => const P45ScheduledDutyPrompt(),
  'p46': (_) => const P46Appointments(),
  'p47': (_) => const P47BookingRequest(),
  // DFOI-457 — đơn thuốc
  'p59': (_) => const P59OrdersRoute(),
  prescriptionPurchaseInboxRoute: (_) => const P59OrdersRoute(prescriptions: true),
  'p48': (_) => const P48ConfirmedAppointment(),
  'p49': (_) => const P49Suspended(),
  // L — đăng ký dược sĩ, hai bước app dược sĩ chưa có
  'p50': (_) => const P50SignupEmail(),
  'p51': (_) => const P51SignupProfile(),
  'p56': (context) {
    final (:purpose, :phone) = auth.parsePhoneArg(ModalRoute.of(context)?.settings.arguments as String?);
    return auth.PhoneVerifyView(purpose: purpose, phone: phone, onVerified: (c) => go(c, 'p41'));
  },
  'p57': (_) => const P57ReviewQueue(),
  'p58': (_) => const P58ReviewCase(),
};

/// Screens 13 and 45 are sheets: they sit over the screen below them.
const _sheetRoutes = {'p13', 'p45'};

class PharmacistApp extends StatefulWidget {
  /// Chế độ dược sĩ mở thẳng vào đâu. Người gọi đã biết trạng thái hồ sơ
  /// (`PharmStage.landingRoute`, `pharmacistEntryFor`), nên không còn splash
  /// p01 tự phân giải như thời app dược sĩ chạy riêng.
  final String initialRoute;

  /// Khoá cho Navigator của MaterialApp lồng này. `mode_switch.dart` cần nó
  /// để đưa hệ thống back (nút vật lý / vuốt cạnh Android) vào đúng navigator
  /// lồng trước khi rơi xuống navigator gốc — xem `enterPharmacistMode`.
  final GlobalKey<NavigatorState>? navigatorKey;
  const PharmacistApp({
    super.key,
    this.initialRoute = 'p11',
    this.navigatorKey,
  });
  @override
  State<PharmacistApp> createState() => _PharmacistAppState();
}

class _PharmacistAppState extends State<PharmacistApp> {
  final _key = GlobalKey<NavigatorState>();
  final _observer = RouteObserver<ModalRoute<dynamic>>();
  final _routes = ConsultationQueueRouteObserver();
  final _workspaces = ConsultationWorkspaceRouteObserver();
  static const _requestsKey = (
    ConsultationRole.pharmacist,
    ConsultationDestinationKind.requests,
  );
  static const _chatKey = (
    ConsultationRole.pharmacist,
    ConsultationDestinationKind.chat,
  );
  bool _ready() =>
      mounted &&
      Backend.ready &&
      Backend.uid != null &&
      currentSession.value.stage.isPharmacist &&
      currentSession.value.userId == Backend.uid;
  Future<bool> _handleRequests(ConsultationDestination destination) =>
      dispatchPharmacistConsultationRequests(
        destination,
        repository: consultationRepository,
        ready: _ready,
        navigator: (widget.navigatorKey ?? _key).currentState,
        existing: _routes.queue,
      );
  // DFOI-241: nhận ca ở p15 và bấm push CONSULTATION_* mở p19 của đúng phiên đó.
  Future<bool> _handleChat(ConsultationDestination destination) =>
      dispatchPharmacistConsultationChat(
        destination,
        repository: consultationRepository,
        ready: _ready,
        userId: Backend.uid,
        navigator: (widget.navigatorKey ?? _key).currentState,
        existing: _workspaces.find(destination.detail.session.id),
      );
  late final Future<bool> Function(ConsultationDestination) _requests =
      _handleRequests;
  late final Future<bool> Function(ConsultationDestination) _chat =
      _handleChat;
  @override
  void initState() {
    super.initState();
    consultationDestinationHandlers[_requestsKey] = _requests;
    consultationDestinationHandlers[_chatKey] = _chat;
    pharmacistWorkspaceRoutes = _workspaces;
    consultationRouter.onUnavailable = _requestUnavailable;
    // DFOI-414: số trên chuông đếm theo vai — đếm lại khi vào chế độ dược sĩ và khi phiên đổi (vừa được duyệt).
    currentSession.addListener(InboxRepo.refreshUnread);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      consultationRouter.retryPending();
      InboxRepo.refreshUnread();
    });
  }

  /// A tapped consultation request push whose request is gone: open (or reveal) p15 with a clear message instead
  /// of leaving the pharmacist wherever the app happened to be.
  void _onRequestUnavailable(ConsultationPush push) {
    if (!_ready() || push.role != ConsultationRole.pharmacist) return;
    final navigator = (widget.navigatorKey ?? _key).currentState;
    if (navigator == null) return;
    queueTapTarget.value = const QueueTapTarget.unavailable();
    final existing = _routes.queue;
    if (existing != null) {
      navigator.popUntil((r) => identical(r, existing));
    } else {
      navigator.pushNamed('p15');
    }
  }

  late final void Function(ConsultationPush) _requestUnavailable = _onRequestUnavailable;

  @override
  void dispose() {
    currentSession.removeListener(InboxRepo.refreshUnread);
    if (identical(consultationRouter.onUnavailable, _requestUnavailable)) {
      consultationRouter.onUnavailable = null;
    }
    // Chỉ gỡ handler của chính mình: một PharmacistApp mới có thể đã đăng ký đè.
    for (final (key, handler) in [(_requestsKey, _requests), (_chatKey, _chat)]) {
      if (identical(consultationDestinationHandlers[key], handler)) {
        consultationDestinationHandlers.remove(key);
      }
    }
    if (identical(pharmacistWorkspaceRoutes, _workspaces)) {
      pharmacistWorkspaceRoutes = null;
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: widget.navigatorKey ?? _key,
      navigatorObservers: [_observer, _routes, _workspaces, SentryNavigatorObserver()],
      // MaterialApp lồng vẫn là một WidgetsApp đầy đủ, và WidgetsApp mặc định
      // TỰ NUỐT NavigationNotification của Navigator bên trong nó
      // (`_defaultOnNavigationNotification` trả `true`, nghĩa là "dừng nổi
      // lên"). `NavigatorPopHandler` mà `enterPharmacistMode` bọc ngoài
      // route này lại cần chính notification đó nổi hết lên tới nó để biết
      // navigator lồng còn route để lùi hay không. Trả `false` ở đây để
      // notification tiếp tục nổi lên qua khỏi WidgetsApp này. Thiếu dòng
      // này: `NavigatorPopHandler` không bao giờ biết navigator lồng còn gì
      // để lùi, và nút back hệ thống lại pop thẳng toàn bộ route dược sĩ —
      // y hệt Defect 1 dù đã bọc `NavigatorPopHandler`.
      onNavigationNotification: (_) => false,
      title: 'DrFamilyOi Dược sĩ',
      locale: const Locale('vi'),
      supportedLocales: const [Locale('vi')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      debugShowCheckedModeBanner: false,
      // Cùng theme với app người dùng: chữ, hộp thoại, nút và hiệu ứng chuyển màn giống nhau.
      theme: appTheme().copyWith(
        popupMenuTheme: const PopupMenuThemeData(
          color: T.shell,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(14)),
            side: BorderSide(color: T.line),
          ),
        ),
        timePickerTheme: const TimePickerThemeData(
          backgroundColor: T.shell,
          dialBackgroundColor: T.ground,
          dialHandColor: T.primary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(24)),
          ),
        ),
      ),
      builder: (_, child) => ValueListenableBuilder<PharmSession>(
        valueListenable: currentSession,
        builder: (_, session, _) => Backend.ready && session.stage == PharmStage.approved
            ? PharmacistSetupHost(key: ValueKey(session.userId), child: child!)
            : child!,
      ),
      initialRoute: widget.initialRoute,
      onUnknownRoute: routeNotFound,
      onGenerateRoute: (settings) {
        // p15 và p19 nghe RouteObserver của chính navigator dược sĩ (không dùng
        // consultationRouteObserver của app người dùng) để biết lúc bị che / lộ lại.
        final WidgetBuilder? screenBuilder = switch (settings.name) {
          'p17' => (_) => P17CallQueue(observer: _observer),
          'p15' || pharmacistConsultationRequestsRoute => (_) =>
              P15ConsultationQueue(observer: _observer),
          pharmacistWorkspaceRoute || pharmacistConsultationChatRoute => (_) =>
              P19Chat(observer: _observer),
          _ => kRoutes[settings.name],
        };
        if (screenBuilder == null) return null;
        final WidgetBuilder b = pharmacistTabRoutes.contains(settings.name)
            ? (_) => ValueListenableBuilder<PharmSession>(
                valueListenable: currentSession,
                builder: (_, session, _) => PharmacistTabShell(
                  key: ValueKey((session.userId, session.stage)),
                  initialRoute: settings.name!,
                  observer: _observer,
                    bottomNavigationBuilder: (_, route) => PharmTabBar(active: route),
                  builderFor: (route) => (context) => pharmacistConnectionPage(
                    route,
                    route == 'p17' ? P17CallQueue(observer: _observer) : kRoutes[route]!(context),
                  ),
                ),
              )
            : (context) => pharmacistConnectionPage(
                settings.name == pharmacistConsultationRequestsRoute ? 'p15'
                  : settings.name == pharmacistConsultationChatRoute || settings.name == pharmacistWorkspaceRoute ? 'p19'
                  : settings.name,
                screenBuilder(context),
              );
        if (settings.arguments == kTabSwitch) {
          return PageRouteBuilder(
            transitionDuration: Duration.zero,
            reverseTransitionDuration: Duration.zero,
            pageBuilder: (c, _, _) => b(c),
            settings: settings,
          );
        }
        return _sheetRoutes.contains(settings.name)
            ? ModalBottomSheetRoute(
                builder: b,
                isScrollControlled: true,
                useSafeArea: true,
                showDragHandle: true,
                modalBarrierColor: T.scrim,
                barrierLabel: 'Đóng bảng chọn',
                settings: settings,
              )
            : MaterialPageRoute(builder: b, settings: settings);
      },
    );
  }
}
