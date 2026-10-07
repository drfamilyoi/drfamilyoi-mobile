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

SupabaseClient get _db => Supabase.instance.client;

final _localNotifications = FlutterLocalNotificationsPlugin();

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
  await _localNotifications
      .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>()
      ?.createNotificationChannel(channel);

  try {
    await FirebaseMessaging.instance.setForegroundNotificationPresentationOptions(
      alert: true,
      badge: true,
      sound: true,
    );
    FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      final title = message.notification?.title ?? message.data['title'] ?? 'Nhắc uống thuốc';
      final body = message.notification?.body ?? message.data['body'] ?? '';

      // 🐴 ponytail: suppress duplicate medication reminder banner
      // Native AlarmManager and AlarmPlayer already play audio and display the actionable alarm banner.
      final titleLower = title.toLowerCase();
      if (titleLower.contains('uống') || titleLower.contains('đến giờ') || message.data['type'] == 'medication_reminder') {
        debugPrint('[FCM] Suppressed duplicate medication reminder push');
        return;
      }

      _localNotifications.show(
        message.hashCode,
        title,
        body,
        const NotificationDetails(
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
      );
    });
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
