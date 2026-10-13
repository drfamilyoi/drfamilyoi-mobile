// An Dược Dược sĩ — route registry + app entry.
// Screen ids match the handoff (`p03`–`p36`; p01/p02 splash + login were
// dropped for S01/S02); `p37`+ come from the UC doc.
// The widget test pumps every entry, so a route is dead the moment it stops
// building.
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'design.dart';
import 'screens/registration.dart';
import 'screens/profile.dart';
import 'screens/duty.dart';
import 'screens/consult_requests.dart';
import 'screens/consult_room.dart';
import 'screens/consult_notes.dart';
import 'screens/reviews.dart';
import 'screens/earnings.dart';
import 'screens/records_settings.dart';
import 'screens/bookings.dart';
import 'screens/account.dart';
import 'screens/signup.dart';
import 'screens/consultation_queue.dart';
import 'data/backend.dart';
import 'data/session.dart';
import '../features/consultation/consultation_runtime.dart';
import '../features/consultation/consultation_routing.dart';
import '../features/consultation/consultation_queue_navigation.dart';

final Map<String, WidgetBuilder> kRoutes = <String, WidgetBuilder>{
  // A — Registration & vetting (UC 02, 04, 05, 16)
  'p03': (_) => const P03ApplicationInfo(),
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
  'p20': (_) => const P20PatientRecord(),
  'p21': (_) => const P21CurrentMeds(),
  'p22': (_) => const P22VideoCall(),
  'p23': (_) => const P23InCallDrugLookup(),
  // F — Notes & session end (UC 72, 73)
  'p24': (_) => const P24ConsultNote(),
  'p25': (_) => const P25PatientAdvice(),
  'p26': (_) => const P26SessionEnd(),
  // G — Reviews (UC 76)
  'p27': (_) => const P27Reviews(),
  // H — Earnings & payout (UC 78, 90)
  'p29': (_) => const P29Earnings(),
  'p30': (_) => const P30PayoutHistory(),
  'p31': (_) => const P31CallRecord(),
  // I — Payout info, records & settings (UC 19, 74, 47, 49)
  'p32': (_) => const P32PayoutInfo(),
  'p33': (_) => const P33PayoutPeriod(),
  'p34': (_) => const P34ConsultHistory(),
  'p35': (_) => const P35DrugLookup(),
  'p36': (_) => const P36Settings(),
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
  'p48': (_) => const P48ConfirmedAppointment(),
  'p49': (_) => const P49Suspended(),
  // L — đăng ký dược sĩ, hai bước app dược sĩ chưa có
  'p50': (_) => const P50SignupEmail(),
  'p51': (_) => const P51SignupProfile(),
};

/// Screens 13 and 45 are sheets: they sit over the screen below them.
const _transparent = {'p13', 'p45'};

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
  Future<bool> _handleRequests(ConsultationDestination destination) =>
      dispatchPharmacistConsultationRequests(
        destination,
        repository: consultationRepository,
        ready: () =>
            mounted &&
            Backend.ready &&
            Backend.uid != null &&
            currentSession.value.stage.isPharmacist &&
            currentSession.value.userId == Backend.uid,
        navigator: (widget.navigatorKey ?? _key).currentState,
        existing: _routes.queue,
      );
  late final Future<bool> Function(ConsultationDestination) _requests =
      _handleRequests;
  @override
  void initState() {
    super.initState();
    consultationDestinationHandlers[(
          ConsultationRole.pharmacist,
          ConsultationDestinationKind.requests,
        )] =
        _requests;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) consultationRouter.retryPending();
    });
  }

  @override
  void dispose() {
    final key = (
      ConsultationRole.pharmacist,
      ConsultationDestinationKind.requests,
    );
    if (identical(consultationDestinationHandlers[key], _requests)) {
      consultationDestinationHandlers.remove(key);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: widget.navigatorKey ?? _key,
      navigatorObservers: [_observer, _routes],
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
      title: 'An Dược Dược sĩ',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        scaffoldBackgroundColor: T.ground,
        textTheme: GoogleFonts.sourceSerif4TextTheme(),
        colorScheme: ColorScheme.fromSeed(
          seedColor: T.primary,
          primary: T.primary,
          surface: T.ground,
        ),
        useMaterial3: true,
      ),
      initialRoute: widget.initialRoute,
      onGenerateRoute: (settings) {
        final WidgetBuilder? b =
            settings.name == 'p15' ||
                settings.name == pharmacistConsultationRequestsRoute
            ? (_) => P15ConsultationQueue(observer: _observer)
            : kRoutes[settings.name];
        if (b == null) return null;
        return _transparent.contains(settings.name)
            ? PageRouteBuilder(
                opaque: false,
                barrierColor: Colors.transparent,
                pageBuilder: (c, _, _) => b(c),
                settings: settings,
              )
            : MaterialPageRoute(builder: b, settings: settings);
      },
    );
  }
}
