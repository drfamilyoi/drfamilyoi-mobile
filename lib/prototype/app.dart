// An Dược prototype — route registry + app entry.
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'design.dart';
import 'screens/screens_auth.dart';
import 'screens/screens_profile.dart';
import 'screens/screens_today.dart';
import 'screens/screens_rx.dart';
import 'screens/screens_safety.dart';
import 'screens/screens_ai.dart';
import 'screens/screens_pharmacist.dart';
import 'screens/screens_misc.dart';

// Screen 40 (Vitals) intentionally omitted per requirement.
final Map<String, WidgetBuilder> kRoutes = {
  's01': (_) => const S01(),
  's02': (_) => const S02(),
  's03': (_) => const S03(),
  's04': (_) => const S04(),
  's05': (_) => const S05(),
  's06': (_) => const S06(),
  's07': (_) => const S07(),
  's08': (_) => const S08(),
  's09': (_) => const S09(),
  's10': (_) => const S10(),
  's11': (_) => const S11(),
  's12': (_) => const S12(),
  's13': (_) => const S13(),
  's14': (_) => const S14(),
  's15': (_) => const S15(),
  's16': (_) => const S16(),
  's17': (_) => const S17(),
  's18': (_) => const S18(),
  's19': (_) => const S19(),
  's20': (_) => const S20(),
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
  's31': (_) => const S31(),
  's32': (_) => const S32(),
  's33': (_) => const S33(),
  's34': (_) => const S34(),
  's35': (_) => const S35(),
  's36': (_) => const S36(),
  's37': (_) => const S37(),
  's38': (_) => const S38(),
  's39': (_) => const S39(),
  's41': (_) => const S41(),
  's42': (_) => const S42(),
  's43': (_) => const S43(),
  's44': (_) => const S44(),
};

class AnDuocApp extends StatelessWidget {
  const AnDuocApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'An Dược',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        scaffoldBackgroundColor: T.ground,
        textTheme: GoogleFonts.sourceSerif4TextTheme(),
        colorScheme: ColorScheme.fromSeed(seedColor: T.green, primary: T.green, surface: T.ground),
        useMaterial3: true,
      ),
      initialRoute: 's01',
      onGenerateRoute: (settings) {
        final b = kRoutes[settings.name];
        if (b == null) return null;
        return MaterialPageRoute(builder: b, settings: settings);
      },
    );
  }
}
