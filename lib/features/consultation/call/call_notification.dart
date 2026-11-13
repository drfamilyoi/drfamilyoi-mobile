// Thông báo cuộc gọi đến do app tự dựng (DFOI-362), như các app gọi điện thường gặp.
//
// Máy chủ gửi INCOMING_CALL chỉ có data (BE `CallService`) tới máy đã đăng ký `user_devices`, nên app luôn
// chạy được code — kể cả nền / đã tắt, qua [callPushInBackground] — thay vì Android tự hiện một thông báo
// mà app không gỡ được:
//   - chỉ đổ chuông khi tài khoản đang đăng nhập trên máy này đúng là người được gọi (`calleeId`): máy đã
//     đăng xuất (kể cả đăng xuất lúc mất mạng, chưa gỡ được ở máy chủ) không reo;
//   - màn khoá: full-screen intent mở thẳng màn nghe máy; mở khoá: heads-up, chuông reo liên tục
//     (FLAG_INSISTENT) tới khi nghe / từ chối / hết 50 giây;
//   - CALL_ANSWERED (máy khác của mình đã nghe) gỡ thông báo; CALL_ENDED khi còn đang reo thì thay bằng
//     "Cuộc gọi nhỡ".

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/constant/strings.dart' show notificationIcon, notificationAccent;
import '../../auth/device_id.dart';
import 'call_models.dart';

const incomingCallType = 'INCOMING_CALL';
const callEndedType = 'CALL_ENDED';
const callAnsweredType = 'CALL_ANSWERED';
const callMissedType = 'CALL_MISSED'; // chỉ là payload của thông báo cuộc gọi nhỡ, máy chủ không gửi

/// Kênh mới: âm thanh của kênh không đổi được sau khi tạo, kênh `calls` cũ chỉ "ting" một lần.
const callRingChannel = AndroidNotificationChannel(
  'call_ring',
  'Cuộc gọi đến',
  description: 'Chuông cuộc gọi thoại/video của dược sĩ hoặc bệnh nhân',
  importance: Importance.max,
  playSound: true,
  sound: UriAndroidNotificationSound('content://settings/system/ringtone'),
  audioAttributesUsage: AudioAttributesUsage.notificationRingtone,
  enableVibration: true,
);
const _missedChannel = AndroidNotificationChannel('call_missed', 'Cuộc gọi nhỡ', importance: Importance.high);

/// Tài khoản đang đăng nhập trên máy này, đọc được ở isolate nền (không có Supabase ở đó).
const _uidKey = 'push_uid_v1';
final _plugin = FlutterLocalNotificationsPlugin();

String _tag(String callId) => 'call:$callId';

Future<void> setPushUser(String? uid) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    uid == null ? await prefs.remove(_uidKey) : await prefs.setString(_uidKey, uid);
  } catch (e) {
    debugPrint('setPushUser: $e');
  }
}

/// Push cuộc gọi tới đúng người đang đăng nhập trên máy này? Push cũ không có `calleeId`: tin như trước.
Future<bool> isForThisDevice(Map<String, dynamic> data) async {
  final callee = data['calleeId'];
  if (callee is! String || callee.isEmpty) return true;
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload(); // isolate khác (app chính) có thể vừa ghi
  return prefs.getString(_uidKey) == callee;
}

Future<void> showIncomingCallNotification(IncomingCall call) async {
  final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
  await android?.createNotificationChannel(callRingChannel);
  await _plugin.show(
    0,
    call.callerName,
    call.video ? 'Cuộc gọi video đến' : 'Cuộc gọi thoại đến',
    NotificationDetails(
      android: AndroidNotificationDetails(
        callRingChannel.id,
        callRingChannel.name,
        importance: Importance.max,
        priority: Priority.max,
        category: AndroidNotificationCategory.call,
        fullScreenIntent: true,
        ongoing: true,
        autoCancel: false,
        // Bên gọi bỏ sau 45 giây; lỡ mất CALL_ENDED thì chuông cũng không reo mãi.
        timeoutAfter: 50000,
        additionalFlags: Int32List.fromList([4]), // FLAG_INSISTENT: reo lặp tới khi gỡ
        tag: _tag(call.callId),
        // DFOI-315: icon trắng của app, không phải logo Flutter (ảnh màu thành ô vuông xám trên thanh trạng thái).
        icon: notificationIcon,
        color: notificationAccent,
      ),
    ),
    payload: call.toPayload(incomingCallType),
  );
}

/// Gỡ thông báo đang reo (nghe máy, từ chối, máy khác đã nghe, màn nghe máy đã mở và tự reo).
Future<void> cancelCallNotification(String? callId) async {
  if (callId == null || callId.isEmpty) return;
  try {
    await _plugin.cancel(0, tag: _tag(callId));
  } catch (e) {
    debugPrint('cancelCallNotification: $e'); // widget test: không có plugin
  }
}

/// Bên gọi gác máy khi máy này còn đang reo: thay bằng "Cuộc gọi nhỡ" (cùng tag, nên chuông tắt).
Future<void> _missed(String callId) async {
  final active = await _plugin
      .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
      ?.getActiveNotifications();
  final ringing = active?.where((n) => n.tag == _tag(callId)).firstOrNull;
  if (ringing == null) return; // đã nghe / đã từ chối / đã hết giờ
  final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
  await android?.createNotificationChannel(_missedChannel);
  await _plugin.show(
    0,
    'Cuộc gọi nhỡ',
    ringing.title ?? '',
    NotificationDetails(
      android: AndroidNotificationDetails(_missedChannel.id, _missedChannel.name,
          tag: _tag(callId), icon: notificationIcon, color: notificationAccent),
    ),
    payload: callMissedType, // bấm vào chỉ mở app, không rơi vào màn báo thức S25
  );
}

/// Ba push cuộc gọi khi app không ở trước mặt. true = đã xử lý.
Future<bool> handleCallPushInBackground(Map<String, dynamic> data) async {
  switch (data['type']) {
    case incomingCallType:
      final call = IncomingCall.fromData(data);
      if (call != null && await isForThisDevice(data)) await showIncomingCallNotification(call);
      return true;
    case callAnsweredType:
      if (data['deviceId'] != await deviceId()) await cancelCallNotification(data['callId'] as String?);
      return true;
    case callEndedType:
      final id = data['callId'];
      if (id is String && id.isNotEmpty) await _missed(id);
      return true;
  }
  return false;
}

/// Đăng ký bằng `FirebaseMessaging.onBackgroundMessage` (main.dart). Chạy ở isolate riêng.
@pragma('vm:entry-point')
Future<void> callPushInBackground(RemoteMessage message) async {
  try {
    await handleCallPushInBackground(message.data);
  } catch (e) {
    debugPrint('callPushInBackground: $e');
  }
}
