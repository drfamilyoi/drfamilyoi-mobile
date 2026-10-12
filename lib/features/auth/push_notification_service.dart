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
import '../../mode_switch.dart' show canOpenUserScreen, rootNavigatorKey;
import '../consultation/consultation_routing.dart';
import '../consultation/consultation_runtime.dart';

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
  for (final channel in const [
    AndroidNotificationChannel('consultation_requests', 'Yêu cầu tư vấn', importance: Importance.high),
    AndroidNotificationChannel('consultation_messages', 'Tin nhắn tư vấn', importance: Importance.high),
  ]) {
    await android?.createNotificationChannel(channel);
  }

  try {
    await FirebaseMessaging.instance.setForegroundNotificationPresentationOptions(
      alert: true,
      badge: true,
      sound: true,
    );
    FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      final consultation = ConsultationPush.isConsultation(message.data);
      if (consultation) consultationRouter.receive(message.data, open: false);
      final invite = message.data['type'] == familyInvitePush;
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
        payload: consultation ? consultationLocalPayload(message.data) : invite ? familyInvitePush : null,
      );
    });
    // App đang chạy nền, người dùng bấm thông báo lời mời. App đã tắt hẳn thì mở như thường:
    // ponytail: không đọc getInitialMessage — splash tự đưa vào S14, lời mời chờ ở S11.
    FirebaseMessaging.onMessageOpenedApp.listen((message) {
      if (ConsultationPush.isConsultation(message.data)) {
        consultationRouter.receive(message.data, open: true);
        return;
      }
      if (message.data['type'] == familyInvitePush) openFamilyInvites();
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
