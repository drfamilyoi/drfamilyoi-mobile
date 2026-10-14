// FCM token registration — the missing half of firebase_messaging in
// pubspec.yaml. The reminder job (drfamilyoi-backend/src/jobs.ts) reads
// users.fcm_token and pushes through FCM; migrations/004 made that column
// client-writable for exactly this reason. Nothing ever called this, so every
// row's fcm_token stayed null and the job had nowhere to push.
//
// Call initNotificationChannel() once at startup, and registerPushToken()
// right after every successful sign-in (see auth_service.dart) and again at
// startup for a session that was already open (app relaunch, no fresh login).
import 'dart:io';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/constant/strings.dart';
import '../../mode_switch.dart' show canOpenUserScreen, pharmacistNavigator, rootNavigatorKey;
import '../consultation/consultation_chat_controller.dart';
import '../consultation/consultation_routing.dart';
import '../consultation/consultation_runtime.dart';
import '../consultation/consultation_workspace_navigation.dart';

SupabaseClient get _db => Supabase.instance.client;

final _localNotifications = FlutterLocalNotificationsPlugin();

/// FCM `data.type` của lời mời vào nhóm gia đình (BE `FamilyInviteService.TYPE`) — cũng là
/// payload của thông báo cục bộ hiện nó khi app đang mở.
const familyInvitePush = 'FAMILY_INVITE';

/// Kênh riêng (BE `FamilyInviteService.CHANNEL`): kênh nhắc thuốc reo như báo thức.
const _familyChannel = AndroidNotificationChannel(
  'family_invites',
  'Lời mời gia đình',
  description: 'Có người mời bạn vào nhóm gia đình',
  importance: Importance.high,
);

/// FCM `data.type` của cảnh báo liều thuốc người thân chưa uống (BE `/jobs/missed-doses`, DFOI-44).
const missedDosePush = 'MISSED_DOSE';

/// Kênh của BE: tách khỏi kênh nhắc thuốc để không reo như báo thức.
const _missedDoseChannel = AndroidNotificationChannel(
  'missed_doses',
  'Người thân quên thuốc',
  description: 'Người thân chưa uống thuốc đúng giờ',
  importance: Importance.high,
);

/// FCM `data.type` khi một gói vừa kích hoạt (BE `SubscriptionService.TYPE`, DFOI-51).
const subscriptionPush = 'SUBSCRIPTION_ACTIVATED';

/// Kênh của BE `SubscriptionService.CHANNEL`: thông báo thường, không reo như chuông thuốc.
const _paymentsChannel = AndroidNotificationChannel(
  'payments',
  'Thanh toán',
  description: 'Gói dịch vụ đã kích hoạt',
  importance: Importance.high,
);

/// FCM `data.type` của phòng tư vấn và khiếu nại (BE `ConsultationWorkspaceService`,
/// `ComplaintService`, DFOI-29/49/55). Kết thúc mang `sessionId` và `role` (vai của người NHẬN:
/// PATIENT | PHARMACIST). Tin nhắn chat là `CONSULTATION_MESSAGE` của DFOI-239, đi qua
/// `consultationRouter` — `CONSULT_MESSAGE` cũ máy chủ không còn gửi.
const consultEndedPush = 'CONSULT_ENDED';
const reportPush = 'REPORT_UPDATED';

/// Payload `CONSULT_MESSAGE:<sessionId>:<role>` của bản app trước: máy chủ thôi gửi, nhưng thông
/// báo cũ còn nằm trên khay. Bấm vào không bao giờ được rơi sang màn báo thức thuốc.
const legacyConsultMessagePush = 'CONSULT_MESSAGE';

/// Kênh của BE `ConsultationWorkspaceService.CHANNEL`.
const _consultChannel = AndroidNotificationChannel(
  'consultations',
  'Tư vấn & khiếu nại',
  description: 'Phiên tư vấn kết thúc, phản hồi khiếu nại',
  importance: Importance.high,
);

/// FCM `data.type` của lịch hẹn (BE `BookingService`, DFOI-232), kèm `bookingId`. Yêu cầu mới
/// tới dược sĩ; xác nhận, từ chối, hết hạn tới bệnh nhân.
const bookingRequestedPush = 'BOOKING_REQUESTED';
const bookingPatientPushes = {'BOOKING_CONFIRMED', 'BOOKING_REJECTED', 'BOOKING_EXPIRED'};

/// Kênh của BE `BookingService.CHANNEL`.
const _bookingsChannel = AndroidNotificationChannel(
  'bookings',
  'Lịch hẹn tư vấn',
  description: 'Yêu cầu đặt lịch và phản hồi của dược sĩ',
  importance: Importance.high,
);

/// Push tin nhắn của đúng phiên chat đang mở trên màn hình: không cần thông báo.
bool chatOnScreen(Map<String, dynamic> data) {
  final push = ConsultationPush.parse(data);
  return push != null &&
      push.type == 'CONSULTATION_MESSAGE' &&
      ConsultationChatController.isOnScreen(push.sessionId, push.role);
}

bool isBookingPush(Object? type) => type == bookingRequestedPush || bookingPatientPushes.contains(type);

/// Đích khi bấm thông báo lịch hẹn: dược sĩ mở p47 của đúng lịch (thiếu id thì p46), bệnh nhân
/// mở S51. Null khi payload không phải lịch hẹn.
({bool pharmacist, String route, String? bookingId})? bookingPushDestination(String? payload) {
  final parts = (payload ?? '').split(':');
  if (parts.first == bookingRequestedPush) {
    final id = parts.length > 1 && parts[1].isNotEmpty ? parts[1] : null;
    return (pharmacist: true, route: id == null ? 'p46' : 'p47', bookingId: id);
  }
  if (bookingPatientPushes.contains(parts.first)) return (pharmacist: false, route: 's51', bookingId: null);
  return null;
}

/// Payload của thông báo cục bộ cho một push của máy chủ: `type`, `type:sessionId:role` hoặc
/// `type:bookingId`.
String serverPushPayload(Map<String, dynamic> data) {
  final type = '${data['type'] ?? ''}';
  if (type == consultEndedPush) return '$type:${data['sessionId']}:${data['role']}';
  if (isBookingPush(type)) return '$type:${data['bookingId'] ?? ''}';
  return type;
}

bool isServerPushPayload(String? payload) {
  final type = (payload ?? '').split(':').first;
  return const {familyInvitePush, missedDosePush, subscriptionPush, consultEndedPush, reportPush, legacyConsultMessagePush}
          .contains(type) ||
      isBookingPush(type);
}

/// Bấm một thông báo của máy chủ. Trả về false khi payload không phải của máy chủ (chuông thuốc).
bool openServerPush(String? payload) {
  final booking = bookingPushDestination(payload);
  if (booking != null) {
    // Tài khoản dược sĩ luôn ở trong chế độ dược sĩ; không có navigator đó thì thôi.
    if (booking.pharmacist) {
      pharmacistNavigator?.currentState?.pushNamed(booking.route, arguments: booking.bookingId);
    } else if (canOpenUserScreen()) {
      rootNavigatorKey.currentState?.pushNamed(booking.route);
    }
    return true;
  }
  final parts = (payload ?? '').split(':');
  switch (parts.first) {
    case familyInvitePush:
      openFamilyInvites();
    case missedDosePush:
      openMissedDoses();
    case subscriptionPush:
      openSubscription();
    case reportPush:
      final pn = pharmacistNavigator?.currentState;
      if (pn != null) {
        pn.pushNamed('p43');
      } else if (canOpenUserScreen()) {
        rootNavigatorKey.currentState?.pushNamed('s42');
      }
    case consultEndedPush when parts.length == 3:
      openConsultationEnded(parts[1], parts[2]);
    case legacyConsultMessagePush:
      // Dược sĩ: lộ lại / mở p19 của phiên đó. Bệnh nhân: thôi — chat mở từ yêu cầu tư vấn.
      if (parts.length == 3 && parts[2] == 'PHARMACIST') openConsultationEnded(parts[1], parts[2]);
    default:
      return false;
  }
  return true;
}

/// Bấm thông báo phiên kết thúc. Dược sĩ: p19 của phiên đó, chỉ đọc (chỉ khi đang ở chế độ dược
/// sĩ). Bệnh nhân: S35 để đánh giá.
void openConsultationEnded(String sessionId, String role) {
  if (role == 'PHARMACIST') {
    final navigator = pharmacistNavigator?.currentState;
    if (navigator != null) openPharmacistWorkspace(navigator, sessionId, routes: pharmacistWorkspaceRoutes);
    return;
  }
  if (!canOpenUserScreen()) return;
  rootNavigatorKey.currentState?.pushNamed('s35', arguments: sessionId);
}

/// Bấm thông báo gói đã kích hoạt: mở S39 Gói dịch vụ.
void openSubscription() {
  if (!canOpenUserScreen()) return;
  rootNavigatorKey.currentState?.pushNamed('s39');
}

/// Bấm thông báo người thân chưa uống thuốc: mở S13 (tuân thủ của gia đình), cùng điều kiện
/// [canOpenUserScreen] như lời mời. Không bao giờ rơi sang S25.
void openMissedDoses() {
  if (!canOpenUserScreen()) return;
  rootNavigatorKey.currentState?.pushNamed('s13');
}

/// Bấm thông báo lời mời: mở tab Gia đình (S11), nơi lời mời đang chờ. Chưa đăng nhập, đang ở
/// cửa đăng nhập, chế độ dược sĩ hay một hộp thoại đang mở thì thôi ([canOpenUserScreen]) —
/// lời mời vẫn chờ ở S11.
void openFamilyInvites() {
  if (!canOpenUserScreen()) return;
  rootNavigatorKey.currentState?.pushNamed('s11');
}

/// Creates the Android channel the server's pushes are addressed to
/// (android/app/.../AndroidManifest.xml's default_notification_channel_id and
/// drfamilyoi-backend/src/fcm.ts's channel_id both say the same string). A
/// channel that doesn't exist yet just means Android falls back silently —
/// no crash, no sound, no heads-up — so this has to run before any push can
/// arrive, not on demand when one does.
Future<void> initNotificationChannel() async {
  if (!Platform.isAndroid) return;
  const channel = AndroidNotificationChannel(
    notificationChannelId,
    notificationChannelName,
    description: notificationChannelDesc,
    importance: Importance.max,
    playSound: true,
    sound: RawResourceAndroidNotificationSound(notificationRingtoneName),
  );
  final android = _localNotifications
      .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
  await android?.createNotificationChannel(channel);
  await android?.createNotificationChannel(_familyChannel);
  await android?.createNotificationChannel(_missedDoseChannel);
  for (final channel in const [
    AndroidNotificationChannel('consultation_requests', 'Yêu cầu tư vấn', importance: Importance.high),
    AndroidNotificationChannel('consultation_messages', 'Tin nhắn tư vấn', importance: Importance.high),
  ]) {
    await android?.createNotificationChannel(channel);
  }
  await android?.createNotificationChannel(_paymentsChannel);
  await android?.createNotificationChannel(_consultChannel);
  await android?.createNotificationChannel(_bookingsChannel);

  try {
    await FirebaseMessaging.instance.setForegroundNotificationPresentationOptions(
      alert: true,
      badge: true,
      sound: true,
    );
    FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      final consultation = ConsultationPush.isConsultation(message.data);
      if (consultation) consultationRouter.receive(message.data, open: false);
      if (chatOnScreen(message.data)) return; // màn chat của phiên này đang mở và tự tải lại
      final type = message.data['type'];
      final invite = type == familyInvitePush;
      final missed = type == missedDosePush;
      final paid = type == subscriptionPush;
      final consult = type == consultEndedPush || type == reportPush;
      final booking = isBookingPush(type);
      final title = message.notification?.title ?? message.data['title'] ?? 'Nhắc uống thuốc';
      final body = message.notification?.body ?? message.data['body'] ?? '';
      _localNotifications.show(
        message.hashCode,
        title,
        body,
        consultation
            ? NotificationDetails(android: AndroidNotificationDetails(
                message.data['type'] == 'CONSULTATION_MESSAGE' ? 'consultation_messages' : 'consultation_requests',
                message.data['type'] == 'CONSULTATION_MESSAGE' ? 'Tin nhắn tư vấn' : 'Yêu cầu tư vấn',
                importance: Importance.high, priority: Priority.high, icon: '@mipmap/ic_launcher'))
            : consult
            ? const NotificationDetails(
                android: AndroidNotificationDetails(
                  'consultations',
                  'Tư vấn & khiếu nại',
                  channelDescription: 'Phiên tư vấn kết thúc, phản hồi khiếu nại',
                  importance: Importance.high,
                  priority: Priority.high,
                  icon: '@mipmap/ic_launcher',
                ),
              )
            : booking
            ? const NotificationDetails(
                android: AndroidNotificationDetails(
                  'bookings',
                  'Lịch hẹn tư vấn',
                  channelDescription: 'Yêu cầu đặt lịch và phản hồi của dược sĩ',
                  importance: Importance.high,
                  priority: Priority.high,
                  icon: '@mipmap/ic_launcher',
                ),
              )
            : paid
            ? const NotificationDetails(
                android: AndroidNotificationDetails(
                  'payments',
                  'Thanh toán',
                  channelDescription: 'Gói dịch vụ đã kích hoạt',
                  importance: Importance.high,
                  priority: Priority.high,
                  icon: '@mipmap/ic_launcher',
                ),
              )
            : missed
            ? const NotificationDetails(
                android: AndroidNotificationDetails(
                  'missed_doses',
                  'Người thân quên thuốc',
                  channelDescription: 'Người thân chưa uống thuốc đúng giờ',
                  importance: Importance.high,
                  priority: Priority.high,
                  icon: '@mipmap/ic_launcher',
                ),
              )
            : invite
            ? const NotificationDetails(
                android: AndroidNotificationDetails(
                  'family_invites',
                  'Lời mời gia đình',
                  channelDescription: 'Có người mời bạn vào nhóm gia đình',
                  importance: Importance.high,
                  priority: Priority.high,
                  icon: '@mipmap/ic_launcher',
                ),
              )
            : const NotificationDetails(
                android: AndroidNotificationDetails(
                  notificationChannelId,
                  notificationChannelName,
                  channelDescription: notificationChannelDesc,
                  importance: Importance.max,
                  priority: Priority.high,
                  sound: RawResourceAndroidNotificationSound(notificationRingtoneName),
                  playSound: true,
                  icon: '@mipmap/ic_launcher',
                ),
                iOS: DarwinNotificationDetails(
                  presentAlert: true,
                  presentSound: true,
                ),
              ),
        // Không có payload này thì bấm vào là mở màn báo thức S25 (MedicationTasks._onNotificationTap).
        payload: consultation
            ? consultationLocalPayload(message.data)
            : invite || missed || paid || consult || booking
            ? serverPushPayload(message.data)
            : null,
      );
    });
    // App đang chạy nền, người dùng bấm thông báo lời mời. App đã tắt hẳn thì mở như thường:
    // ponytail: không đọc getInitialMessage — splash tự đưa vào S14, lời mời chờ ở S11.
    FirebaseMessaging.onMessageOpenedApp.listen((message) {
      if (ConsultationPush.isConsultation(message.data)) {
        consultationRouter.receive(message.data, open: true);
        return;
      }
      openServerPush(serverPushPayload(message.data));
    });
    final initial = await FirebaseMessaging.instance.getInitialMessage();
    if (initial != null && ConsultationPush.isConsultation(initial.data)) {
      consultationRouter.receive(initial.data, open: true);
    }
  } catch (_) {}
}

/// Requests notification permission, reads this device's FCM token, and
/// writes it to the signed-in user's own row. A no-op if nobody is signed in.
///
/// Deliberately swallows every failure: a denied permission, no Play Services
/// (common on emulators), or a flaky token fetch should cost this device its
/// reminders, not block sign-in.
Future<void> registerPushToken() async {
  final uid = _db.auth.currentUser?.id;
  if (uid == null) return;

  // One try around both the token fetch and the listener setup: if Firebase
  // was never initialized (no google-services.json yet — see main.dart),
  // FirebaseMessaging.instance throws on first touch, and that must not
  // propagate into signIn()/signInWithGoogle()/createAccount() and block
  // sign-in itself.
  try {
    await FirebaseMessaging.instance.requestPermission();
    final token = await FirebaseMessaging.instance.getToken();
    if (token != null) {
      await _db.from('users').update({'fcm_token': token}).eq('id', uid);
    }

    // The token rotates on reinstall, cleared app data, or a restored backup.
    // This listener is what keeps a long-lived session's row current; it's
    // only set up here (i.e. after we know someone is signed in) so it never
    // fires with no user to attribute the token to.
    FirebaseMessaging.instance.onTokenRefresh.listen((newToken) {
      final id = _db.auth.currentUser?.id;
      if (id == null) return;
      _db
          .from('users')
          .update({'fcm_token': newToken})
          .eq('id', id)
          .catchError((e) => debugPrint('onTokenRefresh: $e'));
    });
  } catch (e) {
    debugPrint('registerPushToken: $e');
  }
}

/// Sign-out: this phone stops being the user's push address. Otherwise a shared
/// or handed-down phone keeps getting the previous account's reminders (drug
/// names) and family invites. Never blocks sign-out — offline, migration 046
/// still moves the address off the old account when the next person signs in here.
Future<void> unregisterPushToken() async {
  final uid = _db.auth.currentUser?.id;
  if (uid == null) return;
  try {
    await _db.from('users').update({'fcm_token': null}).eq('id', uid).timeout(const Duration(seconds: 5));
  } catch (e) {
    debugPrint('unregisterPushToken: $e');
  }
}
