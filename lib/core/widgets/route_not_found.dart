import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../prototype/design.dart';

/// Shown by both navigators (user app and pharmacist mode) when a route name
/// has no screen: a stale push payload, a deep link to a removed screen, or a
/// typo in `go()`. Without it Flutter throws and the user gets a blank/red
/// page with no way out.
Route<dynamic> routeNotFound(RouteSettings settings) {
  debugPrint('router: no screen for "${settings.name}"');
  return MaterialPageRoute(builder: (_) => const RouteNotFound(), settings: settings);
}

class RouteNotFound extends StatelessWidget {
  const RouteNotFound({super.key});

  void _leave(BuildContext context) {
    final nav = Navigator.of(context);
    if (nav.canPop()) {
      nav.pop();
      return;
    }
    // Nothing underneath: restart at the splash gate, which sends the user to
    // S02, S14 or pharmacist mode depending on the session.
    Navigator.of(context, rootNavigator: true).pushNamedAndRemoveUntil('s01', (_) => false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: T.ground,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: T.pageH),
            child: Column(
              children: [
                const Spacer(),
                Container(
                  width: 96,
                  height: 96,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(color: T.greenTint, shape: BoxShape.circle),
                  child: const Icon(PhosphorIconsRegular.compass, size: 44, color: T.green),
                ),
                const SizedBox(height: 24),
                Text('Không tìm thấy trang',
                    textAlign: TextAlign.center, style: serif(24, weight: FontWeight.w700)),
                const SizedBox(height: 8),
                Text('Trang bạn mở không tồn tại hoặc đã được chuyển đi.',
                    textAlign: TextAlign.center, style: serif(16, color: T.n700, height: 1.5)),
                const Spacer(),
                PrimaryButton(Navigator.of(context).canPop() ? 'Quay lại' : 'Về trang chính',
                    onTap: () => _leave(context)),
                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
      );
}
