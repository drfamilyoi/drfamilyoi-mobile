// DrFamilyOi prototype — route registry + app entry.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:internet_connection_checker/internet_connection_checker.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../core/network/connection_banner.dart';
import '../core/network/mobile_offline_pages.dart';
import '../features/auth/auth_service.dart' as auth;
import '../features/auth/session_guard.dart';
import 'customer_tab_activity.dart';
import '../widgets/page_refresh_gesture.dart';
import '../features/ai/ai_chat_controller.dart' show aiChat;
import '../features/ai/assistive_touch.dart' show AssistiveTouchLayer;
import '../features/settings/text_size.dart' show TextSizeLayer;
import '../screens/personal_profile/personal_profile_controller.dart'
    show personalProfileController;
import 'design.dart';
import '../prototype_v2/design.dart';
import '../features/auth/auth_screens.dart';
import '../features/auth/phone_screens.dart';
import '../screens/family/s62_plan_sharing.dart';
import '../mode_switch.dart';
import '../screens/health_profile/health_profile_view.dart';
import '../screens/personal_profile/personal_profile_views.dart';
import '../screens/vitals_tracking/vitals_tracking_view.dart';
import 'screens/screens_auth.dart';
import 'screens/screens_profile.dart';
import 'screens/screens_today.dart';
import 'screens/screens_rx.dart';
import 'screens/screens_safety.dart';
import 'screens/screens_ai.dart';
import 'screens/screens_pharmacist.dart';
import 'screens/screens_misc.dart';
import 'screens/screens_extra.dart';
import '../features/rx/medication_tasks.dart';
import '../screens/consultation/consultation_views.dart';
import '../features/consultation/consultation_routing.dart';
import '../features/consultation/consultation_runtime.dart';
import '../features/consultation/consultation_chat_navigation.dart';
import '../screens/consultation/consultation_chat_view.dart';
import '../screens/orders/s66_orders.dart';
import '../features/orders/prescription_purchase.dart' show prescriptionPurchaseResultRoute;
import '../screens/orders/prescription_purchase.dart' show PrescriptionRequestsPage;
import '../screens/orders/shop.dart';
import '../screens/address/address_book_views.dart';
import '../screens/payments/consultation_history_views.dart';
import '../core/widgets/route_not_found.dart';

final Map<String, WidgetBuilder> kRoutes = {
  's01': (_) => const S01(),
  's02': (_) => const S02(),
  's03': (_) => const S03(),
  's04': (_) => const S04(),
  's05': (_) => const S05(),
  's06': (_) => const S06(),
  's07': (_) => const TabShell(5),
  's08': (_) => const PersonalProfileEditView(),
  's09': (_) => const HealthProfileView(),
  's10': (_) => const S10(),
  's11': (_) => const TabShell(4),
  's12': (_) => const S12(),
  's13': (_) => const S13(),
  's14': (_) => const TabShell(0),
  's16': (_) => const S16(),
  's18': (_) => const TabShell(1),
  's19': (_) => const S19(),
  's21': (_) => const S21(),
  's22': (_) => const S22(),
  's23': (_) => const S23(),
  's24': (_) => const S24(),
  's25': (_) => const S25(),
  's26': (_) => const S26(),
  's27': (_) => const S27(),
  's28': (_) => const S28(),
  's29': (_) => const S29(),
  's30': (_) => const S30(),
  's31': (_) => const TabShell(2),
  's32': (_) => const S32(),
  // The old S33 mock chat is not a production destination.
  's33': (_) => const Scaffold(
    body: Center(child: Text('Mở cuộc tư vấn từ yêu cầu của bạn.')),
  ),
  consultationRequestRoute: (context) {
    final id = ModalRoute.of(context)?.settings.arguments;
    return id is String
        ? ConsultationRequestView(sessionId: id)
        : const Scaffold(
            body: Center(child: Text('Chọn một yêu cầu tư vấn để tiếp tục.')),
          );
  },
  consultationChatRoute: (context) {
    final destination = ModalRoute.of(context)?.settings.arguments;
    return destination is ConsultationDestination
        ? PatientConsultationChatView(
            key: ValueKey(
              '${destination.role}:${destination.detail.session.id}',
            ),
            destination: destination,
          )
        : const Scaffold(
            body: Center(child: Text('Mở cuộc tư vấn từ yêu cầu của bạn.')),
          );
  },
  's34': (_) => const S34(),
  's35': (_) => const S35(),
  's36': (_) => const S36(),
  's37': (_) => const S37(),
  's38': (_) => const S38(),
  's39': (_) => const S39(),
  's42': (_) => const S42(),
  's40': (_) => const VitalsTrackingView(),
  's44': (_) => const S44(),
  's45': (_) => const S45(),
  's46': (_) => const S46(),
  's47': (_) => const S47(),
  's48': (_) => const S48(),
  's49': (_) => const S49(),
  's50': (_) => const S50(),
  's51': (context) => S51(
    showHistory: ModalRoute.of(context)?.settings.arguments == 'history',
  ),
  's52': (_) => const S52(),
  's53': (_) => const S53(),
  's54': (_) => const S54ConsultationHistory(),
  's55': (_) => const S55(),
  's58': (_) => const S58ConsultationReceipt(),
  's59': (_) => const S59Inbox(),
  's60': (_) => const S60PhoneVerify(),
  's61': (_) => const S61ChangePhone(),
  's62': (_) => const S62PlanSharing(),
  's66': (_) => const S66Orders(),
  's63': (_) => const S63Shop(),
  prescriptionPurchaseResultRoute: (context) => PrescriptionRequestsPage(
    requestId: ModalRoute.of(context)?.settings.arguments as String?,
  ),
  's64': (_) => const S64DrugToBuy(),
  's65': (_) => const S65Cart(),
  's67': (_) => const S67AddressBook(),
  's56': (_) => const S56(),
  's57': (_) => const S57(),
  's99': (_) => const S99(),
};

// Persistent tab shell: content swipes/slides, the bottom bar stays put.
const _customerTabs = ['s14', 's18', 's31', 's28', 's11', 's07'];

class TabShell extends StatefulWidget {
  final int initial;
  final List<Widget>? pages;
  final Stream<String?>? accounts;
  const TabShell(this.initial, {super.key, this.pages, this.accounts})
    : assert(pages == null || pages.length == 6);
  @override
  State<TabShell> createState() => _TabShellState();
}

class _TabShellState extends State<TabShell>
    with WidgetsBindingObserver, RouteAware {
  final _slots = List.generate(6, (_) => PageRefreshSlot());
  StreamSubscription<String?>? _auth;
  String? _account;
  int _generation = 0;
  bool _foreground = true, _revealed = true;
  ModalRoute<dynamic>? _route;
  // Trang thứ i của PageView là tab [_order[i]] trong bộ 6 tab cũ (chỉ số route giữ nguyên).
  // v2 bỏ tab Trợ lý (3) và đưa Gia đình (4) lên trước Dược sĩ (2).
  static const _order = [0, 1, 4, 2, 5];
  late final int _start = _order.indexOf(widget.initial).clamp(0, _order.length - 1);
  late final PageController _pages = PageController(initialPage: _start);
  late int _active = _start;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _foreground =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    _account = auth.currentUser?.id;
    final accounts =
        widget.accounts ??
        (auth.supabaseReady
            ? Supabase.instance.client.auth.onAuthStateChange.map(
                (event) => event.session?.user.id,
              )
            : null);
    if (accounts != null) {
      _auth = accounts.listen(
        (account) {
          if (!mounted || account == _account) return;
          aiChat.clear();
          personalProfileController.clear();
          setState(() {
            _account = account;
            _generation++;
          });
        },
        onError: (Object error, StackTrace stack) {
          // A failed token refresh is not an account change.
        },
      );
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != null && route != _route) {
      consultationRouteObserver.unsubscribe(this);
      _route = route;
      _revealed = route.isCurrent;
      setTabBarShowing(this, _revealed);
      consultationRouteObserver.subscribe(this, route);
    }
  }

  void _reveal(bool value) {
    setTabBarShowing(this, value);
    if (mounted) setState(() => _revealed = value);
  }

  @override
  void didPush() => _reveal(true);
  @override
  void didPopNext() => _reveal(true);
  @override
  void didPushNext() => _reveal(false);
  @override
  void didPop() => _reveal(false);
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (mounted) {
      setState(() => _foreground = state == AppLifecycleState.resumed);
    }
  }

  @override
  void dispose() {
    setTabBarShowing(this, false);
    _auth?.cancel();
    consultationRouteObserver.unsubscribe(this);
    WidgetsBinding.instance.removeObserver(this);
    _pages.dispose();
    super.dispose();
  }

  void _go(int i) {
    FocusScope.of(context).unfocus();
    final far = (i - (_pages.page ?? _active)).abs() > 1;
    setState(() => _active = i);
    // Trượt qua nhiều trang thì từng tab ở giữa lần lượt được bật rồi tắt (tải dữ liệu, thanh nhảy từng nấc): nhảy thẳng.
    if (far) return _pages.jumpToPage(i);
    _pages.animateToPage(
      i,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final all = widget.pages ??
        <Widget>[
          const S14(),
          S18(onOpenToday: () => _go(_order.indexOf(0))),
          S31ConsultationDirectory(
            visible: _order[_active] == 2 && _revealed && _foreground,
          ),
          const S28(),
          const S11(),
          const PersonalProfileView(),
        ];
    final pages = PageView(
      controller: _pages,
      onPageChanged: (i) {
        FocusScope.of(context).unfocus();
        setState(() => _active = i);
      },
      children: [
        for (final (index, page) in [for (final o in _order) all[o]].indexed)
          _KeptCustomerTab(
            key: ValueKey((_account, _generation, index)),
            child: CustomerTabActivity(
              active: index == _active && _revealed && _foreground,
              child: PageRefreshTarget(
                slot: _slots[index],
                child: TickerMode(
                  enabled: index == _active && _revealed && _foreground,
                  child: customerConnectionPage(_customerTabs[_order[index]], page),
                ),
              ),
            ),
          ),
      ],
    );
    // Kéo trên thanh điều hướng cũng làm mới trang đang mở.
    Widget pullable(Widget bar) => GestureDetector(
      behavior: HitTestBehavior.translucent,
      onVerticalDragStart: (details) => _slots[_active].current?.start(details),
      onVerticalDragUpdate: (details) => _slots[_active].current?.update(details),
      onVerticalDragEnd: (details) => _slots[_active].current?.end(details),
      onVerticalDragCancel: () => _slots[_active].current?.cancel(),
      child: bar,
    );
    // Thanh nổi chỉ có ở 5 màn gốc; màn con đẩy lên trên TabShell nên tự che nó đi.
    // Snackbars on this Scaffold sit just above the floating bar instead of covering it (Fu 18/11).
    return tabBarSnackBars(context, Scaffold(
      backgroundColor: T.ground,
      body: Stack(
        children: [
          Positioned.fill(child: pages),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: pullable(FloatingTabBar(active: _active, onTap: _go)),
          ),
        ],
      ),
    ));
  }
}

class _KeptCustomerTab extends StatefulWidget {
  final Widget child;
  const _KeptCustomerTab({super.key, required this.child});
  @override
  State<_KeptCustomerTab> createState() => _KeptCustomerTabState();
}

class _KeptCustomerTabState extends State<_KeptCustomerTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

class DrFamilyOiApp extends StatefulWidget {
  final bool introductionCompleted;
  final InternetConnectionChecker? connectionChecker;
  const DrFamilyOiApp({
    super.key,
    this.introductionCompleted = false,
    this.connectionChecker,
  });

  @override
  State<DrFamilyOiApp> createState() => _DrFamilyOiAppState();
}

class _DrFamilyOiAppState extends State<DrFamilyOiApp>
    with WidgetsBindingObserver {
  final _chatRoutes = ConsultationChatRouteObserver();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    consultationDestinationHandlers[(
      ConsultationRole.patient,
      ConsultationDestinationKind.chat,
    )] = (destination) => dispatchPatientConsultationChat(
      destination,
      repository: consultationRepository,
      ready: canOpenUserScreen,
      navigator: rootNavigatorKey.currentState,
      top: rootRouteObserver.top?.settings,
      existing: _chatRoutes.find(destination),
    );
    consultationRouter.onNavigate = (destination) async {
      final handler =
          consultationDestinationHandlers[(destination.role, destination.kind)];
      if (handler != null) return handler(destination);
      if (destination.role != ConsultationRole.patient ||
          !canOpenUserScreen()) {
        return false;
      }
      final route = destination.kind == ConsultationDestinationKind.chat
          ? consultationChatRoute
          : consultationRequestRoute;
      final args = destination.kind == ConsultationDestinationKind.chat
          ? destination
          : destination.detail.session.id;
      final top = rootRouteObserver.top?.settings;
      if (top?.name == route &&
          (top?.arguments == args ||
              top?.arguments is ConsultationDestination &&
                  (top!.arguments as ConsultationDestination)
                          .detail
                          .session
                          .id ==
                      destination.detail.session.id)) {
        return true;
      }
      rootNavigatorKey.currentState?.pushNamed(route, arguments: args);
      return true;
    };
    consultationRouter.retryPending();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    consultationDestinationHandlers.remove((
      ConsultationRole.patient,
      ConsultationDestinationKind.chat,
    ));
    consultationRouter.onNavigate = null;
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // 🐴 ponytail: automatically sync offline doses whenever app is resumed
      MedicationTasks.syncOfflineData().ignore();
      consultationRouter.retryPending();
    }
  }

  @override
  Widget build(BuildContext context) {
    final checker = widget.connectionChecker;
    return MaterialApp(
      title: 'DrFamilyOi',
      // The connection banner (when a checker is given) sits under the floating assistant button.
      builder: (context, child) => TextSizeLayer(
        child: AssistiveTouchLayer(
          child: checker == null
              ? child!
              : ConnectionBanner(
                  statusChanges: checker.onStatusChange,
                  checkStatus: () => checker.connectionStatus,
                  serverFailures: SessionGuardClient.connectionFailures,
                  serverSuccesses: SessionGuardClient.connectionSuccesses,
                  child: child!,
                ),
        ),
      ),
      debugShowCheckedModeBanner: false,
      navigatorKey: rootNavigatorKey,
      navigatorObservers: [
        rootRouteObserver,
        consultationRouteObserver,
        _chatRoutes,
        MedicationTasks.s25Keeper,
        SentryNavigatorObserver(),
      ],
      scaffoldMessengerKey: scaffoldMessengerKey,
      theme: appTheme(),
      initialRoute: widget.introductionCompleted && !auth.isSignedIn ? 's02' : 's01',
      onUnknownRoute: routeNotFound,
      onGenerateRoute: (settings) {
        final b = kRoutes[settings.name];
        if (b == null) return null;
        return MaterialPageRoute(
          builder: (context) {
            final page = b(context);
            return page is TabShell ? page : customerConnectionPage(settings.name, page);
          },
          settings: settings,
        );
      },
    );
  }
}
