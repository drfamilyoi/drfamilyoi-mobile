// import 'dart:developer';
// import 'package:cloud_firestore/cloud_firestore.dart';
// import 'package:firebase_core/firebase_core.dart';
// import 'package:firebase_messaging/firebase_messaging.dart';
// import 'package:flutter_local_notifications/flutter_local_notifications.dart';
// import 'package:eshop/core/constant/strings.dart';
//
// class NotificationService {
//   final FirebaseMessaging _fcm = FirebaseMessaging.instance;
//   final FlutterLocalNotificationsPlugin _localNotificationsPlugin =
//       FlutterLocalNotificationsPlugin();
//
//   static const AndroidNotificationChannel channel = AndroidNotificationChannel(
//     notificationChannelId,
//     notificationChannelName,
//     description: notificationChannelDesc,
//     importance: Importance.max, // Bắt buộc để hiện biểu ngữ
//     playSound: true,
//     sound: RawResourceAndroidNotificationSound(notificationRingtoneName),
//   );
//
//   Future<void> init() async {
//     // 1. Request Permission
//     await _fcm.requestPermission(
//       alert: true,
//       badge: true,
//       sound: true,
//       criticalAlert: true,
//     );
//
//     // 2. Initialize Local Notifications
//     const AndroidInitializationSettings initializationSettingsAndroid =
//         AndroidInitializationSettings('@mipmap/ic_launcher');
//
//     const DarwinInitializationSettings initializationSettingsIOS =
//         DarwinInitializationSettings(
//       requestAlertPermission: true,
//       requestBadgePermission: true,
//       requestSoundPermission: true,
//     );
//
//     const InitializationSettings initializationSettings =
//         InitializationSettings(
//       android: initializationSettingsAndroid,
//       iOS: initializationSettingsIOS,
//     );
//
//     await _localNotificationsPlugin.initialize(initializationSettings);
//
//     // 3. Create Android Channel (Quan trọng: Xóa kênh cũ nếu bạn thay đổi cấu hình)
//     final androidPlugin =
//         _localNotificationsPlugin.resolvePlatformSpecificImplementation<
//             AndroidFlutterLocalNotificationsPlugin>();
//
//     if (androidPlugin != null) {
//       await androidPlugin.createNotificationChannel(channel);
//       await androidPlugin.requestNotificationsPermission();
//     }
//
//     // 4. Configure FCM Foreground Presentation
//     await _fcm.setForegroundNotificationPresentationOptions(
//       alert: true,
//       badge: true,
//       sound: true,
//     );
//
//     // 5. Register Background Handler
//     FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);
//
//     // 6. Listeners
//     FirebaseMessaging.onMessage.listen((RemoteMessage message) {
//       log('Foreground message received');
//       _showLocalNotification(message);
//     });
//
//     FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
//       log('Notification opened app');
//     });
//   }
//
//   void _showLocalNotification(RemoteMessage message) {    String? title = message.notification?.title ?? message.data['title'] ?? "New Message";
//   String? body = message.notification?.body ?? message.data['body'] ?? "";
//
//   _localNotificationsPlugin.show(
//     message.hashCode,
//     title,
//     body,
//     NotificationDetails(
//       android: AndroidNotificationDetails(
//         channel.id,
//         channel.name,
//         channelDescription: channel.description,
//         importance: Importance.max, // Required for banner
//         priority: Priority.high,    // Required for banner
//         ticker: 'ticker',
//         icon: '@mipmap/ic_launcher',
//         // Ensure this file exists in android/app/src/main/res/raw/special_ringtone.mp3
//         sound: RawResourceAndroidNotificationSound(notificationRingtoneName),
//         playSound: true,
//       ),
//       iOS: const DarwinNotificationDetails(
//         presentAlert: true,
//         presentSound: true,
//         presentBadge: true,
//       ),
//     ),
//     // Optional: Add payload to navigate to chat screen when tapped
//     payload: message.data['userId'],
//   );
//   }
//
//   Future<void> saveTokenToDatabase(String userId) async {
//     String? token = await _fcm.getToken();
//     if (token != null) {
//       await FirebaseFirestore.instance
//           .collection('users')
//           .doc(userId)
//           .set({'fcmToken': token}, SetOptions(merge: true));
//     }
//   }
// }
//
// @pragma('vm:entry-point')
// Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
//   await Firebase.initializeApp();
//   print("🔥 [BACKGROUND] Nhận thông báo: ${message.notification?.title} - ${message.notification?.body}");
// }
