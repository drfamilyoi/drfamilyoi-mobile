// An Dược Dược sĩ — route registry + app entry.
// Screen ids match the handoff (`p01`–`p36`); `p37`+ come from the UC doc.
// The widget test pumps every entry, so a route is dead the moment it stops
// building.
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'design.dart';
import 'screens/screens_a.dart';
import 'screens/screens_b.dart';
import 'screens/screens_c.dart';
import 'screens/screens_d.dart';
import 'screens/screens_e.dart';
import 'screens/screens_f.dart';
import 'screens/screens_g.dart';
import 'screens/screens_h.dart';
import 'screens/screens_i.dart';
import 'screens/screens_j.dart';
import 'screens/screens_k.dart';
import 'screens/screens_l.dart';

final Map<String, WidgetBuilder> kRoutes = <String, WidgetBuilder>{
  // A — Registration & vetting (UC 02, 04, 05, 16)
  'p01': (_) => const P01(),
  'p02': (_) => const P02(),
  'p03': (_) => const P03(),
  'p04': (_) => const P04(),
  'p05': (_) => const P05(),
  'p06': (_) => const P06(),
  // B — Profile, credentials & availability (UC 17, 18, 54)
  'p07': (_) => const P07(),
  'p08': (_) => const P08(),
  'p09': (_) => const P09(),
  'p10': (_) => const P10(),
  // C — Duty console & analytics (UC 55, 79)
  'p11': (_) => const P11(),
  'p12': (_) => const P12(),
  'p13': (_) => const P13(),
  'p14': (_) => const P14(),
  // D — Instant consultation intake (UC 64, 66)
  'p15': (_) => const P15(),
  'p16': (_) => const P16(),
  'p17': (_) => const P17(),
  'p18': (_) => const P18(),
  // E — Consultation room (UC 68–72)
  'p19': (_) => const P19(),
  'p20': (_) => const P20(),
  'p21': (_) => const P21(),
  'p22': (_) => const P22(),
  'p23': (_) => const P23(),
  // F — Notes & session end (UC 72, 73)
  'p24': (_) => const P24(),
  'p25': (_) => const P25(),
  'p26': (_) => const P26(),
  // G — Reviews (UC 76)
  'p27': (_) => const P27(),
  // H — Earnings & payout (UC 78, 90)
  'p29': (_) => const P29(),
  'p30': (_) => const P30(),
  'p31': (_) => const P31(),
  // I — Payout info, records & settings (UC 19, 74, 47, 49)
  'p32': (_) => const P32(),
  'p33': (_) => const P33(),
  'p34': (_) => const P34(),
  'p35': (_) => const P35(),
  'p36': (_) => const P36(),
  // K — account, auth & compliance (from the UC doc, not the design handoff)
  'p37': (_) => const P37(),
  'p38': (_) => const P38(),
  'p39': (_) => const P39(),
  'p40': (_) => const P40(),
  'p41': (_) => const P41(),
  'p42': (_) => const P42(),
  'p43': (_) => const P43(),
  // J — payout application step, duty prompt, scheduled bookings, suspension
  'p44': (_) => const P44(),
  'p45': (_) => const P45(),
  'p46': (_) => const P46(),
  'p47': (_) => const P47(),
  'p48': (_) => const P48(),
  'p49': (_) => const P49(),
  // L — đăng ký dược sĩ, hai bước app dược sĩ chưa có
  'p50': (_) => const P50(),
  'p51': (_) => const P51(),
};

/// Screens 13 and 45 are sheets: they sit over the screen below them.
const _transparent = {'p13', 'p45'};

class PharmacistApp extends StatelessWidget {
  /// Chế độ dược sĩ mở thẳng vào đâu. Mặc định `p01` — màn splash tự phân giải
  /// trạng thái rồi đẩy tiếp, đúng hành vi khi app dược sĩ còn chạy riêng.
  /// Người dùng chuyển chế độ từ app chính thì đã biết trạng thái rồi, truyền
  /// đích vào đây để khỏi nháy qua splash.
  final String initialRoute;

  /// Khoá cho Navigator của MaterialApp lồng này. `mode_switch.dart` cần nó
  /// để đưa hệ thống back (nút vật lý / vuốt cạnh Android) vào đúng navigator
  /// lồng trước khi rơi xuống navigator gốc — xem `enterPharmacistMode`.
  final GlobalKey<NavigatorState>? navigatorKey;
  const PharmacistApp(
      {super.key, this.initialRoute = 'p01', this.navigatorKey});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: navigatorKey,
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
            seedColor: T.primary, primary: T.primary, surface: T.ground),
        useMaterial3: true,
      ),
      initialRoute: initialRoute,
      onGenerateRoute: (settings) {
        final b = kRoutes[settings.name];
        if (b == null) return null;
        return _transparent.contains(settings.name)
            ? PageRouteBuilder(
                opaque: false,
                barrierColor: Colors.transparent,
                pageBuilder: (c, _, _) => b(c),
                settings: settings)
            : MaterialPageRoute(builder: b, settings: settings);
      },
    );
  }
}
