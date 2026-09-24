// Chỗ duy nhất hai nửa app chạm nhau.
//
// Chế độ dược sĩ là một route toàn màn hình chứa MaterialApp riêng của nó, nên
// hai theme và hai bảng route giữ nguyên, và thoát ra chỉ là pop. Đổi lại,
// import phải có prefix: hai design.dart cùng khai báo T, serif, go.
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'pharmacist/app.dart' as pharm;
import 'pharmacist/data/backend.dart';
import 'pharmacist/data/session.dart' show Auth, clearPharmSignupFlow;
import 'prototype/design.dart' show toast;

const _kLastModePharmacist = 'last_mode_pharmacist';

/// Khoá cho Navigator gốc của app người dùng.
///
/// Lần mở app vào thẳng chế độ dược sĩ vẫn phải đẩy chế độ đó LÊN TRÊN app
/// người dùng chứ không thay thế nó. Thay thế thì `PharmacistApp` thành widget
/// gốc, `rootNavigator: true` trỏ vào chính Navigator của nó, và dòng "chuyển
/// về chế độ người dùng" ở p36 không còn gì để pop — người dùng kẹt lại.
final rootNavigatorKey = GlobalKey<NavigatorState>();

/// Route trên cùng của Navigator gốc. `null` trước khung hình đầu tiên; route
/// chế độ dược sĩ không có tên, nên đứng trên cùng thì `settings.name` là
/// `null`.
class TopRouteObserver extends NavigatorObserver {
  Route<dynamic>? top;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      top = route;

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route == top) top = previousRoute;
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route == top) top = previousRoute;
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (oldRoute == top) top = newRoute;
  }
}

/// Gắn vào `navigatorObservers` của app người dùng, cùng Navigator với
/// [rootNavigatorKey].
final rootRouteObserver = TopRouteObserver();

// ---------------------------------------------------------------------------
// Đăng xuất
//
// Cả app chỉ có MỘT phiên Supabase. Trước đây mỗi nút đăng xuất tự điều hướng
// trong nửa app của nó: p05/p07 `goRoot('p02')` trên Navigator lồng, nên app
// người dùng bên dưới vẫn đứng ở S14 như chưa có gì, thoát chế độ dược sĩ ra
// là thấy một app "đang đăng nhập" không có phiên. Giờ chỉ còn một đường:
// phiên mất → Navigator gốc về s02, bất kể ai làm mất nó — nút đăng xuất,
// refresh token bị thu hồi, hay token hết hạn giữa phiên tư vấn.

/// Route gốc không cần phiên. Phiên mất khi đang đứng ở đây là việc của chính
/// màn đó — S01 đăng xuất người bỏ dở wizard rồi tự đi s48, S45 đặt lại mật
/// khẩu xong rồi tự đi s02 — nên [onSignedOut] không chen vào.
const _signedOutRoutes = {
  's01', 's02', 's03', 's04', 's05', 's45', 's46', 's47', 's48',
};

/// Xoá sạch Navigator gốc, kể cả chế độ dược sĩ đang đè lên, và mở s02.
void returnToSignIn() =>
    rootNavigatorKey.currentState?.pushNamedAndRemoveUntil('s02', (_) => false);

/// Phản ứng với việc phiên vừa mất. Tách khỏi [listenForSignOut] để test được
/// mà không cần Supabase.
void onSignedOut() {
  if (_signedOutRoutes.contains(rootRouteObserver.top?.settings.name)) return;
  returnToSignIn();
}

/// `main()` gọi một lần, ngay sau `Supabase.initialize`.
void listenForSignOut() {
  Backend.auth.onAuthStateChange
      .where((s) => s.event == AuthChangeEvent.signedOut)
      .listen((_) => onSignedOut());
}

/// Nút "Đăng xuất" ở bất kỳ nửa nào của app.
///
/// Có Supabase thì chỉ huỷ phiên; [listenForSignOut] lo điều hướng. Chế độ
/// prototype không có sự kiện nào để nghe, nên tự đưa về s02. [message] hiện
/// ở s02 — `toast` treo trên ScaffoldMessenger gốc nên sống qua lần chuyển
/// route, còn `notify` của màn dược sĩ thì chết cùng Navigator lồng.
Future<void> signOutEverywhere({String? message}) async {
  await Auth.signOut();
  if (message != null) toast(message);
  if (!Backend.ready) returnToSignIn();
}

/// Chế độ dùng lần trước. Chưa chọn bao giờ — máy mới, vừa cài lại — thì là
/// chế độ người dùng.
Future<bool> lastModeWasPharmacist() async {
  final prefs = await SharedPreferences.getInstance();
  return prefs.getBool(_kLastModePharmacist) ?? false;
}

Future<void> rememberMode({required bool pharmacist}) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setBool(_kLastModePharmacist, pharmacist);
}

/// Bọc [child] — chứa Navigator lồng gắn với [navigatorKey] — sao cho nút
/// back hệ thống (phím vật lý Android / vuốt cạnh) lùi Navigator LỒNG đó
/// trước, cùng ngữ nghĩa `back()` trong `pharmacist/design.dart` đã có cho
/// nút back vẽ trong app. Chỉ khi Navigator lồng rỗng thì pop mới rơi xuống
/// Navigator gốc.
///
/// Lý do cần cái này: `WidgetsApp` của app người dùng đăng ký làm
/// `WidgetsBindingObserver` từ lúc `runApp()`, sớm hơn route chứa `child` rất
/// nhiều. `WidgetsBinding.handlePopRoute()` hỏi observer theo đúng thứ tự đăng
/// ký, nên observer của app người dùng luôn được hỏi trước — nhưng
/// `didPopRoute()` của nó chỉ gọi `maybePop()` trên chính Navigator gốc, và
/// `maybePop()` tôn trọng `popDisposition` của ROUTE đang đứng đầu, không
/// quan tâm ai được hỏi trước. `NavigatorPopHandler` đặt một `PopScope` vào
/// đúng route đó (route bọc `child`, được `push` lên Navigator gốc) — nên dù
/// observer nào thắng cuộc đua, `maybePop()` trên Navigator gốc vẫn thấy route
/// này chặn pop và gọi [onPopWithResult] thay vì pop thẳng.
///
/// Tách khỏi `enterPharmacistMode` để test được bằng một `MaterialApp` lồng
/// bất kỳ, không phải dựng cả `PharmacistApp` với hơn năm mươi màn thật.
Widget wrapNestedSystemBack({
  required GlobalKey<NavigatorState> navigatorKey,
  required Widget child,
}) {
  return NavigatorPopHandler(
    onPopWithResult: (_) => navigatorKey.currentState?.maybePop(),
    child: child,
  );
}

/// Mở chế độ dược sĩ chồng lên app người dùng. Trả về khi người dùng thoát ra.
Future<void> enterPharmacistMode(BuildContext context,
    {String route = 'p11'}) async {
  // Mỗi lần vào chế độ dược sĩ là một khởi đầu sạch, bất kể lần trước thoát ra
  // bằng đường nào. Không dọn ở đây, một `pharmSignupFlow` còn kẹt `true` từ
  // một wizard đăng ký dược sĩ bỏ dở ở lần trước sẽ hỏng luồng quên-mật-khẩu
  // thật ở lần vào này (Defect A) — `_P37State.initState()` cũng dọn cờ, nhưng
  // đây là lối vào chung cho MỌI route, không riêng p37.
  clearPharmSignupFlow();
  await rememberMode(pharmacist: true);
  if (!context.mounted) return;
  // Khoá riêng cho lần mở này, không phải hằng số cấp module.
  // `enterPharmacistMode` luôn được `await`, và route nó push ra là toàn màn
  // hình che hết app người dùng — không có đường nào gọi lại hàm này lần hai
  // trước khi lần push trước đó pop xong. Một GlobalKey vẫn không được gắn
  // vào hai widget cùng lúc, nhưng ở đây chỉ có tối đa một `PharmacistApp` tồn
  // tại tại một thời điểm, nên khoá theo lần push là an toàn — và rõ ràng hơn
  // một hằng số dùng chung, phòng khi giả định "chỉ mở một lần" sau này không
  // còn đúng.
  final navKey = GlobalKey<NavigatorState>();
  await Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute(
      builder: (_) => wrapNestedSystemBack(
        navigatorKey: navKey,
        child: pharm.PharmacistApp(initialRoute: route, navigatorKey: navKey),
      ),
    ),
  );
  // Về được tới đây nghĩa là đã pop khỏi chế độ dược sĩ.
  await rememberMode(pharmacist: false);
}

/// Route dược sĩ mà `main()` muốn mở thẳng khi bật app, hoặc `null` nếu lần
/// này vào chế độ người dùng.
///
/// Là một biến chờ chứ không phải một lời gọi ngay, vì thời điểm mới là chỗ
/// khó: `main()` biết câu trả lời TRƯỚC `runApp()`, nhưng app người dùng khởi
/// động vào splash `s01`, và sau 900ms splash gọi `goRoot()` —
/// `pushNamedAndRemoveUntil(..., (r) => false)` trên navigator GỐC, tức xoá
/// sạch mọi route đang có. Đẩy chế độ dược sĩ lên trước mốc đó thì nó nằm
/// trong đống bị xoá: người dùng thấy màn dược sĩ nháy một cái rồi rơi về app
/// người dùng, và tệ hơn, `enterPharmacistMode` thấy route của mình bị pop
/// nên chạy nốt `rememberMode(pharmacist: false)` — cờ ghi nhớ chế độ bị xoá
/// ngay trong lúc khởi động, lần mở sau không còn gì để nhớ.
///
/// `s01` gọi [openPharmacistModeIfRemembered] ngay sau `goRoot()` của nó.
///
/// ponytail: một biến module cho một lần bàn giao đi thẳng, cùng kiểu với
/// `pharmSignupFlow`. Đổi sang provider khi nào có màn thứ hai cần đọc nó.
String? pharmacistRouteOnLaunch;

/// Bàn giao từ splash: mở chế độ dược sĩ nếu [pharmacistRouteOnLaunch] còn
/// hàng. Gọi SAU khi splash đã thay mình bằng màn chính, không sớm hơn.
void openPharmacistModeIfRemembered() {
  final route = pharmacistRouteOnLaunch;
  if (route == null) return;
  pharmacistRouteOnLaunch = null;
  openPharmacistModeOnLaunch(route: route);
}

/// Mở thẳng chế độ dược sĩ ngay sau khung hình kế tiếp của app người dùng.
///
/// Đi qua `enterPharmacistMode` để chỉ có một đường vào duy nhất: cùng một
/// ngăn xếp điều hướng dù người dùng tự chuyển chế độ hay app tự mở vào đó.
void openPharmacistModeOnLaunch({String route = 'p11'}) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    final context = rootNavigatorKey.currentContext;
    if (context != null) enterPharmacistMode(context, route: route);
  });
}
