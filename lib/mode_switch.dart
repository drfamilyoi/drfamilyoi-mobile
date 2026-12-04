// Chỗ duy nhất hai nửa app chạm nhau.
//
// Chế độ dược sĩ là một route toàn màn hình chứa MaterialApp riêng của nó, nên
// hai theme và hai bảng route giữ nguyên, và thoát ra chỉ là pop. Đổi lại,
// import phải có prefix: hai design.dart cùng khai báo T, serif, go.
import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'features/ai/ai_chat_controller.dart' show aiChat;
import 'features/auth/auth_service.dart'
    show signUpCompleted, prefersUserMode, userModeReady, setLastMode, draftForUserMode, lastModeUser,
        lastModePharmacist;
import 'features/consultation/consultation_attachments.dart' show clearConsultationAttachmentCache;
import 'features/family/family_service.dart' show sentInviteEmails;
import 'features/orders/cart.dart' show cart;
import 'features/profile/profile_service.dart' show resetMyFullName;
import 'features/rx/medication_tasks.dart' show MedicationTasks;
import 'pharmacist/app.dart' as pharm;
import 'pharmacist/data/backend.dart';
import 'pharmacist/data/pharmacist_repo.dart' show PharmacistRepo, PharmacistDutyState;
import 'pharmacist/data/pharmacist_repo.dart' show ApplicationDraft;
import 'pharmacist/data/session.dart'
    show Auth, PharmStage, PharmStageX, clearPharmSignupFlow, currentSession;
import 'prototype/design.dart' show ClinicalConfirmation, showClinicalConfirmation, toast;
import 'features/family/invite_deep_link.dart' show openPendingInvite;
import 'features/consultation/consultation_routing.dart';
import 'features/consultation/consultation_runtime.dart';

/// Khoá cho Navigator gốc của app người dùng.
///
/// `DrFamilyOiApp` luôn là widget gốc, kể cả với tài khoản dược sĩ: chế độ dược
/// sĩ là một route trên Navigator này, không phải một app thay thế. Nhờ vậy
/// đăng xuất (`returnToSignIn`) chỉ cần một Navigator để xoá.
final rootNavigatorKey = GlobalKey<NavigatorState>();

/// Route trên cùng của Navigator gốc. `null` trước khung hình đầu tiên; route
/// chế độ dược sĩ không có tên, nên đứng trên cùng thì `settings.name` là
/// `null`.
/// Báo listener mỗi khi [top] có thể đã đổi — có thể giữa lúc Navigator đang build.
class TopRouteObserver extends NavigatorObserver with ChangeNotifier {
  Route<dynamic>? top;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    top = route;
    notifyListeners();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route == top) top = previousRoute;
    notifyListeners();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route == top) top = previousRoute;
    notifyListeners();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (oldRoute == top) top = newRoute;
    notifyListeners();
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

/// Route gốc không cần phiên: cửa đăng nhập và wizard đăng ký. Phiên mất khi
/// đang đứng ở đây là việc của chính màn đó — S01 đăng xuất người bỏ dở wizard
/// rồi tự đi s48, S47 báo "phiên đã hết hạn" ngay ở nút tạo tài khoản — nên
/// [onSignedOut] không chen vào.
const _signedOutRoutes = {
  's01', 's02', 's03', 's04', 's05', 's45', 's46', 's47', 's48',
};

/// Route trên cùng có thuộc cửa đăng nhập không (xem [_signedOutRoutes]).
///
/// S45 chỉ thuộc cửa đăng nhập khi là bước 3/5 của wizard (không route arg).
/// Ba chế độ còn lại — 'reset' sau khi S03 mở phiên recovery, 'change' và
/// 'change-otp' mở từ S53 — đều đang đăng nhập thật, và S45 không còn tự đăng
/// xuất ở chế độ nào: mất phiên ở đó thì về S02 như mọi màn khác.
///
/// S03 cũng vậy khi arg là `change:` — đổi mật khẩu bằng mã email, mở từ S45
/// 'change' lúc đang đăng nhập. 'signup:'/'recovery:' thì vẫn là cửa đăng nhập.
bool _atSignInDoor(Route<dynamic>? route) {
  final settings = route?.settings;
  final args = settings?.arguments;
  return switch (settings?.name) {
    's45' => args == null,
    's03' => !(args is String && args.startsWith('change:')),
    's60' => args is String && args.startsWith('recovery:'),
    final name => _signedOutRoutes.contains(name),
  };
}

/// Mở được một màn app người dùng từ thông báo (lời mời gia đình) không: có phiên, không ở
/// cửa đăng nhập/wizard, không ở chế độ dược sĩ (route không tên trên cùng). fcm_token không
/// bị xoá khi đăng xuất, nên máy đã đăng xuất vẫn nhận push của tài khoản cũ.
bool canOpenUserScreen() {
  final top = rootRouteObserver.top;
  return Backend.ready && Backend.user != null && top?.settings.name != null && !_atSignInDoor(top);
}

/// DFOI-421: mở S99 từ link mời ngay được không. Khác [canOpenUserScreen]: route trên cùng
/// không cần có tên (đang ở một màn chi tiết vẫn mở được), nhưng không đè lên chế độ dược sĩ,
/// và không giữa wizard đăng ký (hộp chọn ngày ở S46 là route không tên — không có cờ
/// điều khoản thì chưa được vào nhóm).
bool canOpenInvite() =>
    Backend.ready && Backend.user != null && pharmacistRoute == null &&
    signUpCompleted(Backend.user?.userMetadata) &&
    rootRouteObserver.top != null && !_atSignInDoor(rootRouteObserver.top);

/// Xoá sạch Navigator gốc, kể cả chế độ dược sĩ đang đè lên, và mở s02.
void returnToSignIn() =>
    rootNavigatorKey.currentState?.pushNamedAndRemoveUntil('s02', (_) => false);

/// Wipes all in-memory and device-local user state (alarms, offline dose queue, cart, KYC draft,
/// signed attachment URLs, invite emails, image cache) so shared devices never leak across accounts.
void clearUserLocalState() {
  aiChat.clear();
  cart.clear();
  ApplicationDraft.current.clear();
  clearConsultationAttachmentCache();
  sentInviteEmails.clear();
  resetMyFullName();
  try {
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  } catch (_) {}
  unawaited(MedicationTasks.clearLocalData());
}

/// Phản ứng với việc phiên vừa mất. Tách khỏi [listenForSignOut] để test được
/// mà không cần Supabase.
void onSignedOut() {
  consultationRouter.accountChanged(null);
  clearUserLocalState();
  if (_atSignInDoor(rootRouteObserver.top)) return;
  returnToSignIn();
}

/// `main()` gọi một lần, ngay sau `Supabase.initialize`.
void listenForSignOut() {
  consultationRouter.accountChanged(Backend.uid);
  var lastUid = Backend.uid;
  Backend.auth.onAuthStateChange.listen((state) {
    final uid = state.session?.user.id;
    consultationRouter.accountChanged(uid);
    if (lastUid != null && uid != null && uid != lastUid) onAccountSwitched();
    if (uid != null) lastUid = uid;
    if (state.event == AuthChangeEvent.signedOut) lastUid = null;
  }, onError: (Object error) { /* Resume/reconnect retries without logging auth data. */ });
  Backend.auth.onAuthStateChange
      .where((s) => s.event == AuthChangeEvent.signedOut)
      .listen((_) => onSignedOut(), onError: (Object error) {});
}

final _logoutConfirmations = <NavigatorState>{};

/// Explicit logout buttons ask first; automatic session expiry stays immediate.
///
/// Dược sĩ đang trong ca trên máy này: hộp thoại nói rõ đăng xuất sẽ kết thúc ca; đồng ý thì ra ca
/// (`pharmacist_duty` STOP) rồi mới đăng xuất. Ra ca lỗi thì không đăng xuất — ca không bị bỏ lơ lửng.
/// [pharmacist] / [readDuty] / [stopDuty] chỉ test truyền vào.
Future<void> confirmSignOutEverywhere(
  BuildContext context, {
  String? message,
  @visibleForTesting bool? pharmacist,
  @visibleForTesting Future<PharmacistDutyState> Function()? readDuty,
  @visibleForTesting Future<void> Function()? stopDuty,
}) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  if (!_logoutConfirmations.add(navigator)) return;
  try {
    final isPharmacist =
        pharmacist ?? (Backend.ready && currentSession.value.stage.isPharmacist);
    var onShift = false;
    if (isPharmacist) {
      try {
        final duty = await (readDuty ?? PharmacistRepo.duty)();
        onShift = duty == PharmacistDutyState.on || duty == PharmacistDutyState.confirm;
      } on PharmError {
        toast('Không kiểm tra được ca trực. Vui lòng thử lại.');
        return;
      }
      if (!context.mounted) return;
    }
    final confirmed = await showClinicalConfirmation(
      context,
      onShift
          ? const ClinicalConfirmation(
              title: 'Bạn đang trong ca trực',
              message: 'Đăng xuất sẽ kết thúc ca trực của bạn. Bạn có muốn tiếp tục?',
              confirmLabel: 'Ra ca và đăng xuất',
              destructive: true,
            )
          : const ClinicalConfirmation(
              title: 'Đăng xuất?',
              message: 'Bạn cần đăng nhập lại để truy cập tài khoản trên thiết bị này.',
              confirmLabel: 'Đăng xuất',
              destructive: true,
            ),
    );
    if (confirmed != true || !context.mounted) return;
    if (onShift) {
      try {
        await (stopDuty ?? () => PharmacistRepo.setDuty(false))();
      } on PharmError catch (e) {
        toast(e.message.isEmpty ? 'Không ra ca được. Vui lòng thử lại.' : e.message);
        return;
      }
    }
    await signOutEverywhere(message: message);
  } finally {
    _logoutConfirmations.remove(navigator);
  }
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

var _revoking = false;

/// DFOI-388: máy chủ báo phiên của máy này đã bị thu hồi (đổi mật khẩu ở máy khác).
/// Nhiều request cùng về một lúc chỉ đăng xuất một lần.
void onSessionRevoked() {
  if (_revoking || Backend.auth.currentSession == null) return;
  _revoking = true;
  signOutEverywhere(
    message: 'Phiên đăng nhập đã hết hạn hoặc mật khẩu đã được đổi. Vui lòng đăng nhập lại.',
  ).whenComplete(() => _revoking = false);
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

/// Navigator của chế độ dược sĩ đang mở, null khi không ở chế độ đó. Bấm push của một ca tư
/// vấn (push_notification_service.dart) mở p19 trên navigator này.
GlobalKey<NavigatorState>? pharmacistNavigator;

/// Route của chế độ dược sĩ đang mở (null khi không mở). [onAccountSwitched] gỡ nó khi một
/// tài khoản khác vào phiên từ S02/S05 mở đè lên (DFOI-324).
@visibleForTesting
Route<dynamic>? pharmacistRoute;

/// Phiên vừa đổi sang một tài khoản KHÁC mà không qua đăng xuất: S02/S05 mở đè lên chế độ
/// dược sĩ (DFOI-324). Dọn như đăng xuất, và gỡ chế độ dược sĩ của tài khoản cũ nếu nó còn
/// nằm dưới — wizard đăng ký bỏ dở sau bước OTP không được lùi về đó. Điều hướng còn lại do
/// luồng của tài khoản mới lo (goHome / S01).
void onAccountSwitched() {
  clearUserLocalState();
  final route = pharmacistRoute;
  if (route == null || !route.isActive || route.isCurrent) return;
  pharmacistRoute = null;
  rootNavigatorKey.currentState?.removeRoute(route);
}

/// Routes reachable before pharmacist approval (signup, application wizard, waiting/rejected status).
const _applicantPharmacistRoutes = {
  'p50', 'p38', 'p39', 'p51', 'p41', 'p03', 'p04', 'p05', 'p44', 'p37',
};

/// Mở chế độ dược sĩ chồng lên app người dùng. Trả về khi người dùng thoát ra.
///
/// Tài khoản dược sĩ (đã duyệt hoặc tạm ngưng) bị khoá trong chế độ này: app
/// người dùng bên dưới bị gỡ đi, không còn gì để lùi về, và thoát chỉ bằng
/// đăng xuất. Người chưa được duyệt (đăng ký, chờ duyệt, bị từ chối) vẫn lùi
/// về app người dùng được.
Future<void> enterPharmacistMode(BuildContext context,
    {String route = 'p11'}) async {
  // Chế độ dược sĩ không có cửa đăng nhập riêng: S02 là cổng chung. Tới đây
  // mà chưa có phiên thì đi đăng nhập, và mở chế độ dược sĩ ngay khi vào được
  // app. Ngoại lệ duy nhất là wizard đăng ký dược sĩ — nó tạo ra phiên.
  if (Backend.ready && Backend.user == null && route != _signUpRoute) {
    pharmacistModePending = true;
    returnToSignIn();
    return;
  }
  // Client-side route guard: non-pharmacist accounts cannot directly open pharmacist workspace routes.
  if (Backend.ready &&
      !_applicantPharmacistRoutes.contains(route) &&
      !currentSession.value.stage.isPharmacist) {
    final stage = await _resolveStage();
    if (!context.mounted) return;
    if (!stage.isPharmacist) {
      route = stage.landingRoute;
    }
  }
  // Đã vào được thì lời hẹn cũ, nếu còn, đã xong việc.
  pharmacistModePending = false;
  // Mỗi lần vào chế độ dược sĩ là một khởi đầu sạch, bất kể lần trước thoát ra
  // bằng đường nào. Không dọn ở đây, một `pharmSignupFlow` còn kẹt `true` từ
  // một wizard đăng ký dược sĩ bỏ dở ở lần trước sẽ hỏng luồng quên-mật-khẩu
  // thật ở lần vào này (Defect A) — `_P37ForgotPasswordState.initState()` cũng dọn cờ, nhưng
  // đây là lối vào chung cho MỌI route, không riêng p37.
  clearPharmSignupFlow();
  // Tài khoản mở chế độ này. Wizard p50 mở từ lúc chưa có phiên nên là null.
  final owner = Backend.uid;
  // Khoá riêng cho lần mở này, không phải hằng số cấp module.
  // `enterPharmacistMode` luôn được `await`, và route nó push ra là toàn màn
  // hình che hết app người dùng — không có đường nào gọi lại hàm này lần hai
  // trước khi lần push trước đó pop xong. Một GlobalKey vẫn không được gắn
  // vào hai widget cùng lúc, nhưng ở đây chỉ có tối đa một `PharmacistApp` tồn
  // tại tại một thời điểm, nên khoá theo lần push là an toàn — và rõ ràng hơn
  // một hằng số dùng chung, phòng khi giả định "chỉ mở một lần" sau này không
  // còn đúng.
  final navKey = GlobalKey<NavigatorState>();
  pharmacistNavigator = navKey;
  final opened = MaterialPageRoute<void>(
    builder: (_) => wrapNestedSystemBack(
      navigatorKey: navKey,
      child: pharm.PharmacistApp(initialRoute: route, navigatorKey: navKey),
    ),
  );
  final exited = Navigator.of(context, rootNavigator: true).push(opened);
  pharmacistRoute = opened;
  consultationRouter.notReady();
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (Backend.uid != null && currentSession.value.stage.isPharmacist) {
      consultationRouter.ready(ConsultationRole.pharmacist);
    }
  });
  if (Backend.ready && currentSession.value.stage.isPharmacist) {
    _dropRoutesBelow(opened);
  }
  await exited;
  if (pharmacistNavigator == navKey) pharmacistNavigator = null;
  if (pharmacistRoute == opened) pharmacistRoute = null;
  // Tài khoản khác đã vào phiên đè lên (DFOI-324): luồng của nó lo điều hướng.
  if (owner != null && Backend.uid != owner) return;
  if (Backend.uid != null) consultationRouter.ready(ConsultationRole.patient);
  // Về được tới đây nghĩa là đã pop khỏi chế độ dược sĩ.
  await _settleUserAppAfterSignUp(guestSignup: route == _signUpRoute && owner == null);
  openPendingInvite(); // DFOI-421: link mời tới lúc p05/p03 đang đè lên S14
}

/// Rời chế độ dược sĩ về app người dùng: lùi khỏi màn đầu ([back] của design.dart dược sĩ) và
/// "Về DrFamilyOi" ở p05. Có route bên dưới thì pop như cũ. DFOI-482: không còn gì bên dưới
/// (app người dùng đã bị gỡ) thì người chưa là dược sĩ — đăng ký, chờ duyệt, cần bổ sung,
/// bị từ chối — vẫn là User, nên dựng lại S14 thay vì đứng im. Dược sĩ thì đứng im như cũ:
/// lối ra của họ là đăng xuất.
void leaveToUserApp(NavigatorState root) {
  if (root.canPop()) {
    root.maybePop();
  } else if (Backend.user != null && !currentSession.value.stage.isPharmacist) {
    openUserMode();
  }
}

/// Khoá chế độ dược sĩ đang mở: gỡ app người dùng bên dưới. Dùng khi hồ sơ
/// vừa được duyệt ngay trong chế độ này (p05 → p06) — người đó từ giờ là dược
/// sĩ, giống như vừa đăng nhập bằng tài khoản dược sĩ.
void lockPharmacistMode() {
  final top = rootRouteObserver.top;
  if (top != null && top.settings.name == null) _dropRoutesBelow(top);
  if (Backend.uid != null && currentSession.value.stage.isPharmacist) {
    consultationRouter.ready(ConsultationRole.pharmacist);
  }
}

/// Không còn route nào dưới [anchor]: back hệ thống ở màn đầu của chế độ dược
/// sĩ rơi xuống Navigator gốc chỉ có một route, và Android đóng app như ở màn
/// gốc của bất kỳ app nào. `back()` của design.dart dược sĩ thì đứng yên.
void _dropRoutesBelow(Route<dynamic> anchor) {
  final nav = rootNavigatorKey.currentState;
  if (nav == null) return;
  while (nav.canPop()) {
    nav.removeRouteBelow(anchor);
  }
}

/// Route đầu của wizard đăng ký dược sĩ (p50 → p38 → p39 → p51 → p41).
const _signUpRoute = 'p50';

/// A pharmacist application can end above the sign-in screen after the
/// separate account-creation wizard. A signed-in applicant returns to the
/// patient app. Only an abandoned guest signup may require session cleanup.
Future<void> _settleUserAppAfterSignUp({required bool guestSignup}) async {
  final user = Backend.user;
  if (user == null || pharmacistRoute != null ||
      !_atSignInDoor(rootRouteObserver.top)) {
    return;
  }

  if (!guestSignup || signUpCompleted(user.userMetadata)) {
    openUserMode();
    return;
  }
  try {
    await Auth.signOut();
  } catch (e) {
    debugPrint('Không đăng xuất được tài khoản đăng ký dở ($e)');
  }
}

/// Có một lần mở chế độ dược sĩ đang chờ người dùng vào được app.
///
/// Đặt cờ: [enterPharmacistMode] khi bị gọi lúc chưa đăng nhập, và "Đã có tài
/// khoản? Đăng nhập" ở p50, đưa người đang đăng ký dược sĩ về S02. Tiêu cờ:
/// [goHome]. Tài khoản dược sĩ thì không cần cờ — [goHome] luôn đưa họ vào.
///
/// ponytail: một biến module cho một lần bàn giao đi thẳng, cùng kiểu với
/// `pharmSignupFlow`. Đổi sang provider khi nào có màn thứ hai cần đọc nó.
bool pharmacistModePending = false;

/// Vào app sau khi đăng nhập, đăng ký xong, hoặc mở lại app còn phiên (S01).
/// Mọi đường ra khỏi cửa đăng nhập đi qua đây, không `goRoot('s14')` trống tay.
///
/// Phân giải trạng thái TRƯỚC khi điều hướng, để tài khoản dược sĩ đi thẳng
/// vào chế độ dược sĩ mà không nháy qua S14:
/// - dược sĩ (đã duyệt / tạm ngưng) → p11 / p49, khoá trong chế độ đó;
/// - người đang hẹn mở chế độ dược sĩ, hoặc có hồ sơ chờ duyệt → S14, rồi chế
///   độ dược sĩ ở đúng bước hồ sơ (p03 / p05) đè lên, lùi về S14 được;
/// - còn lại → S14.
///
/// Chế độ prototype (không Supabase) không khoá ai: phiên mẫu là dược sĩ đã
/// duyệt, khoá thì không còn đường nào vào app người dùng.
Future<void> goHome(BuildContext context) async {
  final stage = await _resolveStage();
  if (!context.mounted) return;
  final pending = pharmacistModePending;
  pharmacistModePending = false;
  // fix #3 (Option A): dược sĩ lần cuối dùng chế độ người dùng thì mở lại ở chế độ người dùng.
  if (Backend.ready && stage.isPharmacist && !prefersUserMode()) {
    enterPharmacistMode(context, route: stage.landingRoute);
    return;
  }
  Navigator.of(context, rootNavigator: true).pushNamedAndRemoveUntil('s14', (_) => false);
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (canOpenUserScreen()) consultationRouter.ready(ConsultationRole.patient);
    openPendingInvite(); // DFOI-421: link mời mở lúc chưa vào app (AC3)
  });
  // Đẩy SAU dòng trên: pushNamedAndRemoveUntil xoá sạch mọi route đang có,
  // kể cả chế độ dược sĩ nếu nó lên trước.
  final root = rootNavigatorKey.currentContext;
  if (opensPharmacistModeOnHome(stage, pending: pending) && root != null) {
    enterPharmacistMode(root, route: stage.landingRoute);
  }
}

/// Ngoài dược sĩ, ai được mở chế độ dược sĩ đè lên S14 khi vào app: người đang
/// hẹn, và người có hồ sơ đang chờ duyệt (DFOI-215 A2) — mở app là thấy p05
/// thay vì S14 như chưa nộp gì. Họ vẫn là User, nên không khoá: p05 có nút về
/// app người dùng. Bị từ chối thì không tự mở mỗi lần; dòng trong Hồ sơ đã báo.
bool opensPharmacistModeOnHome(PharmStage stage, {required bool pending}) =>
    stage == PharmStage.pending || (pending && stage != PharmStage.guest);

/// Mất mạng thì dùng trạng thái đã biết; chưa biết gì (mở app lúc offline) là
/// `guest`, tức vào S14 — dòng trong Hồ sơ vẫn là đường vào chế độ dược sĩ.
Future<PharmStage> _resolveStage() async {
  try {
    return (await Auth.resolve()).stage;
  } catch (e) {
    debugPrint('Không phân giải được phiên dược sĩ ($e)');
    return currentSession.value.stage;
  }
}

/// fix #3 (Huy 13/11, Option A): tài khoản dược sĩ dùng app ở chế độ người dùng bằng **chính tài khoản đó**. Lần
/// đầu đi qua S46 → S47 (mở đè lên chế độ dược sĩ, back là quay lại); những lần sau vào thẳng S14. Chế độ vừa vào được
/// ghi vào metadata auth để lần đăng nhập / mở app sau vào đúng chế độ đó. Quay lại chế độ dược sĩ: dòng "Chế độ dược
/// sĩ" trong Hồ sơ.
Future<void> switchToUserMode(BuildContext context, {String? fullName}) async {
  if (!Backend.ready || userModeReady()) {
    await setLastMode(lastModeUser);
    openUserMode();
    return;
  }
  draftForUserMode(fullName: fullName);
  if (!context.mounted) return;
  Navigator.of(context, rootNavigator: true).pushNamed('s46');
}

/// Gỡ chế độ dược sĩ và mọi thứ bên dưới, mở S14 của app người dùng.
void openUserMode() {
  final nav = rootNavigatorKey.currentState;
  if (nav == null) return;
  pharmacistRoute = null;
  pharmacistNavigator = null;
  nav.pushNamedAndRemoveUntil('s14', (_) => false);
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (canOpenUserScreen()) consultationRouter.ready(ConsultationRole.patient);
    openPendingInvite(); // DFOI-421
  });
}

/// Dòng "Chế độ dược sĩ" trong Hồ sơ của app người dùng: dược sĩ thì ghi lại chế độ trước khi vào.
Future<void> openPharmacistModeFromUser(BuildContext context, String route) async {
  if (currentSession.value.stage.isPharmacist) await setLastMode(lastModePharmacist);
  if (!context.mounted) return;
  await enterPharmacistMode(context, route: route);
}
