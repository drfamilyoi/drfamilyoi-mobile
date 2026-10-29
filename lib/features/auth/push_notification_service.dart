// FCM token registration — the missing half of firebase_messaging in
// pubspec.yaml. The reminder job (drfamilyoi-backend/src/jobs.ts) reads
// users.fcm_token and pushes through FCM; migrations/004 made that column
// client-writable for exactly this reason. Nothing ever called this, so every
// row's fcm_token stayed null and the job had nowhere to push.
//
// Call initNotificationChannel() once at startup, and registerPushToken()
// right after every successful sign-in (see auth_service.dart) and again at
// startup for a session that was already open (app relaunch, no fresh login).
import 'dart:async';
import 'dart:io';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/constant/strings.dart';
import '../../pharmacist/data/backend.dart' show Backend;
import '../../pharmacist/tab_shell.dart' show pharmacistMessageListVisible;
import '../../prototype/customer_tab_activity.dart' show customerPharmacistHubVisible;
import '../../mode_switch.dart' show canOpenUserScreen, pharmacistNavigator, rootNavigatorKey, rootRouteObserver;
import '../consultation/call/call_controller.dart';
import '../consultation/call/call_models.dart';
import '../consultation/call/call_screens.dart';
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

/// DFOI-233/295 (BE `SubscriptionLifecycle`): gói vừa hết hạn / vừa huỷ. Cùng kênh, cùng mở S39.
const subscriptionExpiredPush = 'SUBSCRIPTION_EXPIRED';
const subscriptionCancelledPush = 'SUBSCRIPTION_CANCELLED';
const subscriptionPushes = {subscriptionPush, subscriptionExpiredPush, subscriptionCancelledPush};

/// DFOI-309 (BE `PayoutService`): kỳ chuyển khoản đã về / bị lỗi, kèm `payoutId`. Mở P33 của kỳ đó.
const payoutPushes = {'PAYOUT_PAID', 'PAYOUT_FAILED'};

({bool pharmacist, String route, String? bookingId})? payoutPushDestination(String? payload) {
  final parts = (payload ?? '').split(':');
  if (!payoutPushes.contains(parts.first)) return null;
  return (pharmacist: true, route: 'p33', bookingId: parts.length > 1 && parts[1].isNotEmpty ? parts[1] : null);
}

/// DFOI-308/310 (BE `PaymentNotices`): hoàn tiền / hoá đơn của một thanh toán tư vấn, kèm `paymentId` và `role` của
/// người NHẬN. Bệnh nhân mở S58, dược sĩ mở P52.
const paymentPushes = {'PAYMENT_REFUNDED', 'INVOICE_ISSUED'};

({bool pharmacist, String route, String? bookingId})? paymentPushDestination(String? payload) {
  final parts = (payload ?? '').split(':');
  if (!paymentPushes.contains(parts.first) || parts.length < 2 || parts[1].isEmpty) return null;
  final pharmacist = parts.length > 2 && parts[2] == 'PHARMACIST';
  return (pharmacist: pharmacist, route: pharmacist ? 'p52' : 's58', bookingId: parts[1]);
}

/// DFOI-331 (BE `SubscriptionService`): thanh toán tư vấn trả trước đã xác nhận, kèm `paymentId` và `sessionId`
/// (yêu cầu tức thì) hoặc `bookingId` (lịch hẹn); và giao dịch bỏ dở mà BE đóng sau 15 phút. Chỉ tới bệnh nhân.
const consultationPaidPush = 'CONSULTATION_PAID';
const consultationPaymentExpiredPush = 'CONSULTATION_PAYMENT_EXPIRED';
const consultationPaymentPushes = {consultationPaidPush, consultationPaymentExpiredPush};

/// Payload `type:paymentId:sessionId:bookingId`. Lịch hẹn đã trả mở S51; giao dịch bỏ dở (hay payload thiếu id)
/// mở S31 để gửi lại. Yêu cầu tức thì là null: nó mở màn chờ của đúng yêu cầu qua [openPaidConsultation].
({bool pharmacist, String route, String? bookingId})? consultationPaymentPushDestination(String? payload) {
  final parts = (payload ?? '').split(':');
  if (!consultationPaymentPushes.contains(parts.first)) return null;
  final session = parts.length > 2 ? parts[2] : '', booking = parts.length > 3 ? parts[3] : '';
  if (parts.first == consultationPaidPush && session.isNotEmpty && parts[1].isNotEmpty) return null;
  final s51 = parts.first == consultationPaidPush && booking.isNotEmpty;
  return (pharmacist: false, route: s51 ? 's51' : 's31', bookingId: null);
}

/// Kênh của BE `SubscriptionService.CHANNEL`: thông báo thường, không reo như chuông thuốc.
const _paymentsChannel = AndroidNotificationChannel(
  'payments',
  'Thanh toán',
  description: 'Gói dịch vụ kích hoạt, hết hạn hoặc bị huỷ',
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
const bookingDuePush = 'BOOKING_DUE';
const bookingPatientPushes = {'BOOKING_CONFIRMED', 'BOOKING_REJECTED', 'BOOKING_EXPIRED'};

/// Lịch hẹn bị huỷ (073). Gửi cả hai bên: dược sĩ mở p47, bệnh nhân S51.
const bookingCancelledPush = 'BOOKING_CANCELLED';

/// Kênh của BE `BookingService.CHANNEL`.
const _bookingsChannel = AndroidNotificationChannel(
  'bookings',
  'Lịch hẹn tư vấn',
  description: 'Yêu cầu đặt lịch và phản hồi của dược sĩ',
  importance: Importance.high,
);

/// FCM `data.type` của cuộc gọi (BE `CallService`, DFOI-255). `INCOMING_CALL` tới người được gọi,
/// kèm `callId, sessionId, callType, callerName`; `CALL_ENDED` chỉ có data (`callId`), không hiện gì.
const incomingCallPush = 'INCOMING_CALL';
const callEndedPush = 'CALL_ENDED';

/// Kênh của BE `CallService.CHANNEL`.
const _callsChannel = AndroidNotificationChannel(
  'calls',
  'Cuộc gọi',
  description: 'Cuộc gọi thoại/video của dược sĩ hoặc bệnh nhân',
  importance: Importance.max,
);

enum CallTarget { pharmacist, patient, notYet }

/// Màn cuộc gọi đến mở ở đâu: tài khoản dược sĩ luôn ở trong chế độ dược sĩ (navigator lồng),
/// còn lại là navigator gốc khi app người dùng đang mở được. Chưa đâu cả (mở app từ thông báo,
/// splash còn đang khôi phục phiên) thì chờ.
CallTarget incomingCallTarget({required bool pharmacistOpen, required bool userOpen}) =>
    pharmacistOpen ? CallTarget.pharmacist : userOpen ? CallTarget.patient : CallTarget.notYet;

/// Mở màn cuộc gọi đến. Đang trong một cuộc gọi khác thì bỏ qua: engine chỉ có một, bên gọi tự
/// hết giờ (CONS_013).
void openIncomingCall(IncomingCall call, {int attempt = 0}) {
  if (CallRegistry.busy) return;
  final pharmacist = pharmacistNavigator?.currentState;
  switch (incomingCallTarget(pharmacistOpen: pharmacist != null, userOpen: canOpenUserScreen())) {
    case CallTarget.pharmacist:
      pharmacist!.pushNamed('p22', arguments: call);
    case CallTarget.patient:
      rootNavigatorKey.currentState?.push(MaterialPageRoute<void>(
        builder: (_) => IncomingCallScreen(
          call: call,
          openCall: (context, launch) => Navigator.of(context)
              .pushReplacement(MaterialPageRoute<void>(builder: (_) => CallScreen(launch: launch))),
        ),
      ));
    case CallTarget.notYet:
      // ponytail: thử lại mỗi nửa giây trong 30 giây thay vì móc vào goHome — cuộc gọi chỉ đổ
      // chuông 45 giây, quá đó thì /join trả 409 và màn tự báo "Cuộc gọi đã kết thúc."
      if (attempt < 60) {
        Timer(const Duration(milliseconds: 500), () => openIncomingCall(call, attempt: attempt + 1));
      }
  }
}

/// Push tin nhắn của đúng phiên chat đang mở trên màn hình: không cần thông báo.
bool chatOnScreen(Map<String, dynamic> data) {
  final push = ConsultationPush.parse(data);
  return push != null &&
      push.type == 'CONSULTATION_MESSAGE' &&
      ConsultationChatController.isOnScreen(push.sessionId, push.role);
}

/// Suppress banners/sounds, not router delivery or unread reconciliation.
bool pharmacistTextOnList(Map<String, dynamic> data) {
  final push = ConsultationPush.parse(data);
  return push != null && push.type == 'CONSULTATION_MESSAGE' &&
      push.role == ConsultationRole.pharmacist && pharmacistMessageListVisible;
}

bool customerTextOnPharmacistTab(Map<String, dynamic> data) {
  final push = ConsultationPush.parse(data);
  return push != null && push.type == 'CONSULTATION_MESSAGE' &&
      push.role == ConsultationRole.patient && customerPharmacistHubVisible;
}

/// Foreground iOS presentation is handled here, after the same screen checks as Android.
NotificationDetails foregroundNotificationDetails(NotificationDetails details) => NotificationDetails(
  android: details.android,
  iOS: details.iOS ?? const DarwinNotificationDetails(presentAlert: true, presentSound: true, presentBadge: true),
);

bool isBookingPush(Object? type) => type == bookingRequestedPush || type == bookingDuePush || type == bookingCancelledPush || bookingPatientPushes.contains(type);

/// Đích khi bấm thông báo lịch hẹn: dược sĩ mở p47 của đúng lịch (thiếu id thì p46), bệnh nhân
/// mở S51. `BOOKING_CANCELLED` tới cả hai bên và mang `role` (PATIENT | PHARMACIST) của người
/// NHẬN: có thì theo `role`; BE cũ không gửi thì theo [pharmacistMode] (tài khoản dược sĩ luôn ở
/// trong chế độ dược sĩ). Null khi payload không phải lịch hẹn.
({bool pharmacist, String route, String? bookingId})? bookingPushDestination(String? payload, {bool pharmacistMode = false}) {
  final parts = (payload ?? '').split(':');
  final id = parts.length > 1 && parts[1].isNotEmpty ? parts[1] : null;
  final role = parts.length > 2 ? parts[2] : '';
  if (parts.first == bookingDuePush) {
    final pharmacist = role == 'PHARMACIST';
    return (pharmacist: pharmacist, route: pharmacist ? (id == null ? 'p46' : 'p47') : 's51', bookingId: id);
  }
  final cancelledForPharmacist =
      parts.first == bookingCancelledPush && (role == 'PHARMACIST' || (role != 'PATIENT' && pharmacistMode));
  if (parts.first == bookingRequestedPush || cancelledForPharmacist) {
    return (pharmacist: true, route: id == null ? 'p46' : 'p47', bookingId: id);
  }
  if (parts.first == bookingCancelledPush || bookingPatientPushes.contains(parts.first)) {
    return (pharmacist: false, route: 's51', bookingId: null);
  }
  return null;
}

/// Payload của thông báo cục bộ cho một push của máy chủ: `type`, `type:sessionId:role` hoặc
/// `type:bookingId`.
String serverPushPayload(Map<String, dynamic> data) {
  final type = '${data['type'] ?? ''}';
  if (type == consultEndedPush) return '$type:${data['sessionId']}:${data['role']}';
  if (type == bookingDuePush) return '$type:${data['bookingId'] ?? ''}:${data['role'] ?? ''}:${data['recipientId'] ?? ''}';
  if (type == bookingCancelledPush && data['role'] != null) return '$type:${data['bookingId'] ?? ''}:${data['role']}';
  if (isBookingPush(type)) return '$type:${data['bookingId'] ?? ''}';
  if (type == incomingCallPush) return IncomingCall.fromData(data)?.toPayload(type) ?? type;
  if (payoutPushes.contains(type)) return '$type:${data['payoutId'] ?? ''}';
  if (paymentPushes.contains(type)) return '$type:${data['paymentId'] ?? ''}:${data['role'] ?? ''}';
  if (consultationPaymentPushes.contains(type)) {
    return '$type:${data['paymentId'] ?? ''}:${data['sessionId'] ?? ''}:${data['bookingId'] ?? ''}';
  }
  return type;
}

bool isServerPushPayload(String? payload) {
  final type = (payload ?? '').split(':').first;
  return const {
        familyInvitePush,
        missedDosePush,
        ...subscriptionPushes,
        ...payoutPushes,
        ...paymentPushes,
        ...consultationPaymentPushes,
        consultEndedPush,
        reportPush,
        legacyConsultMessagePush,
        incomingCallPush,
      }
          .contains(type) ||
      isBookingPush(type);
}

/// Bấm một thông báo của máy chủ. Trả về false khi payload không phải của máy chủ (chuông thuốc).
bool openServerPush(String? payload) {
  final booking = bookingPushDestination(payload, pharmacistMode: pharmacistNavigator?.currentState != null);
  if (booking != null) {
    _openBookingWhenReady(payload!, booking);
    return true;
  }
  final payout = payoutPushDestination(payload);
  if (payout != null) {
    _openBookingWhenReady(payload!, payout);
    return true;
  }
  final receipt = paymentPushDestination(payload);
  if (receipt != null) {
    _openBookingWhenReady(payload!, receipt);
    return true;
  }
  final consultationPayment = consultationPaymentPushDestination(payload);
  if (consultationPayment != null) {
    _openBookingWhenReady(payload!, consultationPayment);
    return true;
  }
  final parts = (payload ?? '').split(':');
  switch (parts.first) {
    case consultationPaidPush:
      // consultationPaymentPushDestination chỉ trả null khi có cả paymentId và sessionId.
      openPaidConsultation(parts[1], parts[2]);
    case familyInvitePush:
      openFamilyInvites();
    case missedDosePush:
      // DFOI-311: S16 tổng quan liều hôm nay của cả nhóm. App vừa mở từ push thì chờ S01 khôi
      // phục phiên như push đặt lịch; S16 đang mở sẵn thì không chồng thêm.
      if (rootRouteObserver.top?.settings.name != 's16') {
        _openBookingWhenReady(payload!, (pharmacist: false, route: 's16', bookingId: null));
      }
    case subscriptionPush || subscriptionExpiredPush || subscriptionCancelledPush:
      openSubscription();
    case reportPush:
      final pn = pharmacistNavigator?.currentState;
      if (pn != null) {
        pn.pushNamed('p43');
      } else if (canOpenUserScreen()) {
        rootNavigatorKey.currentState?.pushNamed('s42');
      }
    case incomingCallPush:
      final call = IncomingCall.fromPayload(payload!);
      if (call != null) openIncomingCall(call);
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

/// Cold launches restore auth/navigation after FCM delivers the tap.
/// A due reminder belongs to one recipient; never replay it into another login.
void _openBookingWhenReady(String payload,
    ({bool pharmacist, String route, String? bookingId}) booking, {int attempt = 0}) {
  final parts = payload.split(':');
  final recipient = parts.first == bookingDuePush && parts.length > 3 && parts[3].isNotEmpty ? parts[3] : null;
  if (recipient != null && Backend.uid != null && Backend.uid != recipient) return;
  final pharmacist = pharmacistNavigator?.currentState;
  if (booking.pharmacist && pharmacist != null) {
    pharmacist.pushNamed(booking.route, arguments: booking.bookingId);
    return;
  }
  if (!booking.pharmacist && canOpenUserScreen() && rootNavigatorKey.currentState != null) {
    rootNavigatorKey.currentState!.pushNamed(booking.route, arguments: booking.bookingId);
    return;
  }
  if (attempt < 120) {
    Timer(const Duration(milliseconds: 500), () => _openBookingWhenReady(payload, booking, attempt: attempt + 1));
  }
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

/// Bấm thông báo đã trả một yêu cầu tức thì: mở màn chờ của đúng yêu cầu qua [consultationRouter], như bấm
/// push `CONSULTATION_STATE` — router tự đọc phiên, kiểm đúng chủ và chờ app sẵn sàng sau khởi động lạnh.
/// `paymentId` (UUID) làm `event_id`.
void openPaidConsultation(String paymentId, String sessionId) =>
    consultationRouter.receive(paidConsultationPush(paymentId, sessionId), open: true);

Map<String, dynamic> paidConsultationPush(String paymentId, String sessionId) =>
    {'type': 'CONSULTATION_STATE', 'session_id': sessionId, 'event_id': paymentId, 'recipient_role': 'PATIENT'};

/// Bấm thông báo gói đã kích hoạt: mở S39 Gói dịch vụ.
void openSubscription() {
  if (!canOpenUserScreen()) return;
  rootNavigatorKey.currentState?.pushNamed('s39');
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
  await android?.createNotificationChannel(_callsChannel);

  try {
    await FirebaseMessaging.instance.setForegroundNotificationPresentationOptions(
      alert: false,
      badge: false,
      sound: false,
    );
    FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      if (isBookingPush(message.data['type']) || ConsultationPush.isConsultation(message.data) || message.data['type'] == consultEndedPush ||
          consultationPaymentPushes.contains(message.data['type'])) {
        consultationAttention.refresh();
      }
      // App đang mở: cuộc gọi đến mở thẳng màn nghe máy, không thêm thông báo; CALL_ENDED đóng nó.
      if (message.data['type'] == incomingCallPush) {
        final call = IncomingCall.fromData(message.data);
        if (call != null) openIncomingCall(call);
        return;
      }
      if (message.data['type'] == callEndedPush) {
        CallRegistry.close(message.data['callId'] as String?);
        return;
      }
      final consultation = ConsultationPush.isConsultation(message.data);
      if (consultation) consultationRouter.receive(message.data, open: false);
      if (chatOnScreen(message.data) || pharmacistTextOnList(message.data) ||
          customerTextOnPharmacistTab(message.data)) {
        return;
      }
      final type = message.data['type'];
      final invite = type == familyInvitePush;
      final missed = type == missedDosePush;
      final paid = subscriptionPushes.contains(type) || payoutPushes.contains(type) || paymentPushes.contains(type) ||
          consultationPaymentPushes.contains(type);
      final consult = type == consultEndedPush || type == reportPush;
      final booking = isBookingPush(type);
      final title = message.notification?.title ?? message.data['title'] ?? 'Nhắc uống thuốc';
      final body = message.notification?.body ?? message.data['body'] ?? '';
      _localNotifications.show(
        message.hashCode,
        title,
        body,
        foregroundNotificationDetails(consultation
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
                  channelDescription: 'Gói dịch vụ kích hoạt, hết hạn hoặc bị huỷ',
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
              )),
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
    } else if (initial?.data['type'] == incomingCallPush) {
      // App đã tắt hẳn, người dùng bấm thông báo cuộc gọi: chờ splash đăng nhập lại rồi mở.
      openServerPush(serverPushPayload(initial!.data));
    } else if (initial != null &&
        (isBookingPush(initial.data['type']) || consultationPaymentPushes.contains(initial.data['type']))) {
      // DFOI-331: trả xong rồi tắt app — bấm "Đã thanh toán" phải mở đúng yêu cầu/lịch hẹn.
      openServerPush(serverPushPayload(initial.data));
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
