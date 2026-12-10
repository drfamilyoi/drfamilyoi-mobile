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
import '../../core/network/page_connection.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/constant/strings.dart';
import '../../pharmacist/data/backend.dart' show Backend;
import '../../pharmacist/data/session.dart' show currentSession, PharmStageX;
import '../../pharmacist/tab_shell.dart' show pharmacistMessageListVisible;
import '../../prototype/customer_tab_activity.dart' show customerPharmacistHubVisible;
import '../../mode_switch.dart' show canOpenUserScreen, pharmacistNavigator, rootNavigatorKey, rootRouteObserver;
import '../consultation/call/call_controller.dart';
import '../consultation/call/call_notification.dart';
import 'device_id.dart';
import '../consultation/call/call_models.dart';
import '../consultation/call/call_screens.dart';
import '../consultation/consultation_api.dart';
import '../consultation/consultation_chat_controller.dart';
import '../consultation/consultation_queue_navigation.dart' show QueueTapTarget, queueTapTarget;
import '../consultation/consultation_routing.dart';
import '../consultation/consultation_runtime.dart';
import '../consultation/plan_call_api.dart' show notifyPlanCallPush;
import '../consultation/consultation_workspace_navigation.dart';
import '../notifications/inbox.dart';
import '../orders/order_api.dart' show orderPushes;
import '../orders/prescription_purchase.dart';
import '../rx/medication_tasks.dart' show MedicationTasks;

SupabaseClient get _db => Supabase.instance.client;

final _localNotifications = FlutterLocalNotificationsPlugin();

/// FCM `data.type` of the server's medication reminder (BE `ReminderJob`, data `log_id`). The only server push
/// whose tap may open the medication alarm screen S25.
const medicationReminderPush = 'MEDICATION_REMINDER';

/// Channel for typed server pushes that have no channel of their own (admin broadcast, unknown types). Without it
/// they fell onto the medication alarm channel and rang like a dose alarm.
const _generalChannel = AndroidNotificationChannel(
  'general',
  'Thông báo chung',
  description: 'Thông báo hệ thống và các thông báo khác',
  importance: Importance.high,
);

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

/// FCM `data.type` của "Đã uống ___" (BE `/jobs/dose-taken`, DFOI-361): người thân vừa uống một liều. Kênh `general`,
/// bấm vào mở S16 như [missedDosePush].
const doseTakenPush = 'DOSE_TAKEN';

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

/// DFOI-339 (bỏ ở 106): push cũ vẫn có thể tới — chỉ mở app, không phải chuông thuốc.
const feeChangePushes = {'FEE_CHANGE_APPROVED', 'FEE_CHANGE_REJECTED'};

({bool pharmacist, String route, String? bookingId})? paymentPushDestination(String? payload) {
  final parts = (payload ?? '').split(':');
  if (!paymentPushes.contains(parts.first) || parts.length < 2 || parts[1].isEmpty) return null;
  if (parts.length > 3 && parts[3].isNotEmpty) {
    return (pharmacist: false, route: 's66', bookingId: parts[3]);
  }
  final pharmacist = parts.length > 2 && parts[2] == 'PHARMACIST';
  return (pharmacist: pharmacist, route: pharmacist ? 'p52' : 's58', bookingId: parts[1]);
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

/// DFOI-376 (BE `PlanCallService`, kênh `consultation_requests`): yêu cầu ghép nhanh tới mọi dược sĩ
/// đang trực (mở p15) và "đã có dược sĩ nhận" tới bệnh nhân (`sessionId`, mở hub S31 — màn chờ đang mở
/// thì tự vào phiên, không cần thông báo).
const planCallRequestPush = 'PLAN_CALL_REQUEST';
const planCallAcceptedPush = 'PLAN_CALL_ACCEPTED';
const planCallPushes = {planCallRequestPush, planCallAcceptedPush};
const pharmacistDutyConfirmPush = 'PHARMACIST_DUTY_CONFIRM';

/// Admin cancelled a consultation because the patient's account was suspended (BE `UserManagementService`), data
/// `sessionId` + `role`. The pharmacist opens the read-only workspace of that session.
const consultationCancelledPush = 'CONSULTATION_CANCELLED';

/// Lịch hẹn bị huỷ (073). Gửi cả hai bên: dược sĩ mở p47, bệnh nhân S51.
const bookingCancelledPush = 'BOOKING_CANCELLED';
/// 188: đề nghị đổi giờ / đồng ý / không nhận — gửi người phải làm hoặc người đề nghị, mang `role` như BOOKING_CANCELLED.
const bookingChangePushes = {'BOOKING_CHANGE_PROPOSED', 'BOOKING_CHANGE_ACCEPTED', 'BOOKING_CHANGE_DECLINED'};

/// Kênh của BE `BookingService.CHANNEL`.
const _bookingsChannel = AndroidNotificationChannel(
  'bookings',
  'Lịch hẹn tư vấn',
  description: 'Yêu cầu đặt lịch và phản hồi của dược sĩ',
  importance: Importance.high,
);

/// DFOI-460 (BE `OrderService.CHANNEL`): đơn thuốc. data `type`, `orderId`, `role` của người NHẬN (138).
const _ordersChannel = AndroidNotificationChannel(
  'orders',
  'Đơn thuốc',
  description: 'Đơn mua thuốc và toa cần tư vấn',
  importance: Importance.high,
);
const orderPatientPushes = {'ORDER_ACCEPTED', 'ORDER_PRICED', 'ORDER_CANNOT_FULFIL', 'ORDER_UNASSIGNED', 'ORDER_SUBSTITUTE', 'ORDER_DELIVERY_UPDATED'};
const orderPharmacistPushes = {'ORDER_NEW', 'ORDER_PAID', 'ORDER_DELIVERED', 'ORDER_SUBSTITUTE_ANSWERED'};
const orderCancelledPush = 'ORDER_CANCELLED';
bool isOrderPush(Object? type) =>
    type == orderCancelledPush || orderPatientPushes.contains(type) || orderPharmacistPushes.contains(type);

/// Dược sĩ mở p59 của đơn, bệnh nhân S66 của đơn. `ORDER_CANCELLED` tới cả hai bên: theo `role`; push trước 138
/// không có `role` thì theo [pharmacistMode].
({bool pharmacist, String route, String? bookingId})? orderPushDestination(String? payload, {bool pharmacistMode = false}) {
  final parts = (payload ?? '').split(':');
  if (!isOrderPush(parts.first)) return null;
  final id = parts.length > 1 && parts[1].isNotEmpty ? parts[1] : null;
  final role = parts.length > 2 ? parts[2] : '';
  final pharmacist = orderPharmacistPushes.contains(parts.first) ||
      (parts.first == orderCancelledPush && (role == 'PHARMACIST' || (role != 'PATIENT' && pharmacistMode)));
  return (pharmacist: pharmacist, route: pharmacist ? 'p59' : 's66', bookingId: id);
}

({bool pharmacist, String route, String? bookingId})? prescriptionPushDestination(String? payload) {
  final parts = (payload ?? '').split(':');
  final pharmacist = parts.first == prescriptionPurchaseNewPush;
  if ((!pharmacist && parts.first != prescriptionPurchaseReviewedPush) ||
      parts.length != 3 ||
      parts[1].isEmpty ||
      parts[2].isEmpty) {
    return null;
  }
  return (
    pharmacist: pharmacist,
    route: pharmacist ? prescriptionPurchaseInboxRoute : prescriptionPurchaseResultRoute,
    bookingId: parts[1],
  );
}

/// FCM `data.type` của cuộc gọi (BE `CallService`, DFOI-255). `INCOMING_CALL` tới người được gọi,
/// kèm `callId, sessionId, callType, callerName`; `CALL_ENDED` chỉ có data (`callId`), không hiện gì.
const incomingCallPush = incomingCallType;
const callEndedPush = callEndedType;

/// DFOI-362: một máy của người được gọi đã nghe (`callId`, `deviceId` của máy đó), chỉ có data.
const callAnsweredPush = callAnsweredType;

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

/// Mở màn cuộc gọi đến. Đang trong một cuộc gọi khác thì bỏ cuộc gọi đến và báo bên gọi là bận
/// (DFOI-370): engine chỉ có một.
void openIncomingCall(IncomingCall call, {int attempt = 0}) {
  if (CallRegistry.isOpen(call.callId)) return; // đúng cuộc này đang hiện rồi
  if (CallRegistry.busy) {
    // DFOI-370 AC5: đang trong cuộc khác — báo bên gọi ngay thay vì để họ chờ 45 giây.
    unawaited(ConsultationApi().endCall(call.callId, reason: 'BUSY').catchError((_) {}));
    return;
  }
  final pharmacist = pharmacistNavigator?.currentState;
  switch (incomingCallTarget(pharmacistOpen: pharmacist != null, userOpen: canOpenUserScreen())) {
    case CallTarget.pharmacist:
      pharmacist!.pushNamed('p22', arguments: call);
    case CallTarget.patient:
      rootNavigatorKey.currentState?.push(ConnectedMaterialPageRoute<void>(
        offlineMessage: 'Kết nối Internet để trả lời cuộc gọi.',
        builder: (_) => IncomingCallScreen(
          call: call,
          openCall: (context, launch) => Navigator.of(context)
              .pushReplacement(ConnectedMaterialPageRoute<void>(
                offlineMessage: 'Kết nối Internet để tiếp tục cuộc gọi.',
                builder: (_) => CallScreen(launch: launch),
              )),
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

bool isBookingPush(Object? type) =>
    type == bookingRequestedPush ||
    type == bookingDuePush ||
    type == bookingCancelledPush ||
    bookingChangePushes.contains(type) ||
    bookingPatientPushes.contains(type);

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
  final roleRouted = parts.first == bookingCancelledPush || bookingChangePushes.contains(parts.first);
  final forPharmacist = roleRouted && (role == 'PHARMACIST' || (role != 'PATIENT' && pharmacistMode));
  if (parts.first == bookingRequestedPush || forPharmacist) {
    return (pharmacist: true, route: id == null ? 'p46' : 'p47', bookingId: id);
  }
  if (roleRouted || bookingPatientPushes.contains(parts.first)) {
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
  if ((type == bookingCancelledPush || bookingChangePushes.contains(type)) && data['role'] != null) {
    return '$type:${data['bookingId'] ?? ''}:${data['role']}';
  }
  if (isBookingPush(type)) return '$type:${data['bookingId'] ?? ''}';
  // PLAN_CALL_REQUEST carries `requestId` (p15 checks it is still open); PLAN_CALL_ACCEPTED carries `sessionId`.
  if (type == planCallRequestPush) return '$type:${data['requestId'] ?? ''}';
  if (planCallPushes.contains(type)) return '$type:${data['sessionId'] ?? ''}';
  if (type == pharmacistDutyConfirmPush) return '$type:${data['recipientId'] ?? ''}';
  if (type == consultationCancelledPush) return '$type:${data['sessionId'] ?? ''}:${data['role'] ?? ''}';
  if (type == incomingCallPush) return IncomingCall.fromData(data)?.toPayload(type) ?? type;
  if (payoutPushes.contains(type)) return '$type:${data['payoutId'] ?? ''}';
  if (paymentPushes.contains(type)) {
    final orderId = data['orderId'];
    return '$type:${data['paymentId'] ?? ''}:${data['role'] ?? ''}${orderId is String && orderId.isNotEmpty ? ':$orderId' : ''}';
  }
  if (type == prescriptionPurchaseNewPush || type == prescriptionPurchaseReviewedPush) {
    return '$type:${data['prescriptionId'] ?? ''}:${data['recipientId'] ?? ''}';
  }
  if (isOrderPush(type)) return '$type:${data['orderId'] ?? ''}:${data['role'] ?? ''}';
  return type;
}

bool isServerPushPayload(String? payload) {
  final type = (payload ?? '').split(':').first;
  return const {
        familyInvitePush,
        missedDosePush,
        doseTakenPush,
        ...subscriptionPushes,
        ...payoutPushes,
        ...paymentPushes,
        ...feeChangePushes,
        consultEndedPush,
        reportPush,
        legacyConsultMessagePush,
        consultationCancelledPush,
        callMissedType,
        incomingCallPush,
        ...planCallPushes,
        pharmacistDutyConfirmPush,
        prescriptionPurchaseNewPush,
        prescriptionPurchaseReviewedPush,
        'BROADCAST',
      }
          .contains(type) ||
      isBookingPush(type) || isOrderPush(type);
}

/// Một chỗ quyết định bấm vào dữ liệu push mở màn nào: dùng cho cả push lẫn mục trong hộp thư.
///
/// [fromInbox]: the tap came from the notification center itself, so an unknown type stays there instead of
/// opening a second inbox on top of it.
void openPushData(Map<String, dynamic> data, {bool fromInbox = false}) {
  if (ConsultationPush.isConsultation(data)) {
    consultationRouter.receive(data, open: true);
    return;
  }
  if (data['type'] == 'BROADCAST') {
    if (!fromInbox) openInbox();
    return;
  }
  openServerPush(serverPushPayload(data), fallbackToInbox: !fromInbox);
}

/// The local-notification payload for a server push shown while the app is in the foreground.
///
/// Every typed server push gets a non-empty payload, so a tap is routed by its type — the medication reminder too
/// (DFOI-486: it opens Today). Only an untyped push keeps the empty payload ([isMedicationTapPayload]). Before this, any type missing from a
/// hand-written list (PLAN_CALL_REQUEST, CONSULTATION_CANCELLED, ...) got a null payload and its tap opened the
/// medication alarm screen, even for a pharmacist.
String? foregroundTapPayload(Map<String, dynamic> data) {
  if (ConsultationPush.isConsultation(data)) return consultationLocalPayload(data);
  final type = '${data['type'] ?? ''}';
  if (type.isEmpty) return null;
  return serverPushPayload(data);
}

/// A notification-tap payload that belongs to the medication alarm (S25): a dose payload from the alarm
/// (`dose_...`), or the empty payload of an untyped push. Everything else is routed by type.
bool isMedicationTapPayload(String? payload) =>
    payload == null || payload.isEmpty || payload.startsWith('dose_');

/// Medication reminders are patient-only. A pharmacist account (approved or suspended, always locked in pharmacist
/// mode) never gets S25 from a notification tap. An applicant still waiting for review is a user and keeps S25.
bool get pharmacistAccountActive => currentSession.value.stage.isPharmacist;

/// Bấm thông báo hệ thống: mở hộp thư ở đúng chế độ. Mở app từ thông báo (splash chưa xong) thì chờ.
void openInbox({int attempt = 0}) {
  final pn = pharmacistNavigator?.currentState;
  if (pn != null) {
    pn.pushNamed('p55');
  } else if (canOpenUserScreen()) {
    rootNavigatorKey.currentState?.pushNamed('s59');
  } else if (attempt < 120) {
    Timer(const Duration(milliseconds: 500), () => openInbox(attempt: attempt + 1));
  }
}

/// Bấm một thông báo của máy chủ. Trả về false chỉ khi payload là của chuông thuốc ([isMedicationTapPayload]).
///
/// A typed payload this build does not know opens the notification center (safe default), never S25. With
/// [fallbackToInbox] false (tap inside the notification center) it does nothing.
bool openServerPush(String? payload, {bool fallbackToInbox = true}) {
  if (isMedicationTapPayload(payload)) return false;
  final prescription = prescriptionPushDestination(payload);
  if (prescription != null) {
    _openBookingWhenReady(payload!, prescription);
    return true;
  }
  final booking = bookingPushDestination(payload, pharmacistMode: pharmacistNavigator?.currentState != null);
  if (booking != null) {
    _openBookingWhenReady(payload!, booking);
    return true;
  }
  final order = orderPushDestination(payload, pharmacistMode: pharmacistNavigator?.currentState != null);
  if (order != null) {
    _openBookingWhenReady(payload!, order);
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
  final parts = (payload ?? '').split(':');
  switch (parts.first) {
    case familyInvitePush:
      openFamilyInvites();
    case missedDosePush || doseTakenPush:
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
    case 'BROADCAST':
      openInbox();
    case callMissedType:
      break; // chỉ mở app
    case planCallRequestPush:
      // p15 checks the request id and says so when the request is gone (taken by another pharmacist, cancelled,
      // expired) instead of showing an empty list without explanation.
      if (parts.length > 1 && parts[1].isNotEmpty) queueTapTarget.value = QueueTapTarget.planRequest(parts[1]);
      _openBookingWhenReady(payload!, (pharmacist: true, route: 'p15', bookingId: null));
    case pharmacistDutyConfirmPush when parts.length == 2 && parts[1].isNotEmpty:
      _openBookingWhenReady(payload!, (pharmacist: true, route: 'p11', bookingId: null));
    case consultationCancelledPush:
      if (parts.length == 3 && parts[1].isNotEmpty && parts[2] == 'PHARMACIST') {
        openConsultationEnded(parts[1], parts[2]);
      } else if (fallbackToInbox) {
        openInbox();
      }
    case medicationReminderPush:
      MedicationTasks.openToday(); // DFOI-486: a dose reminder opens Today, the alarm is the only way to S25
    case planCallAcceptedPush:
      if (parts.length > 1 && parts[1].isNotEmpty) {
        consultationRouter.receive({
          'type': 'CONSULTATION_STATE',
          'session_id': parts[1],
          'event_id': parts[1],
          'recipient_role': 'PATIENT',
        }, open: true);
      }
    case final t when feeChangePushes.contains(t):
      break;
    default:
      if (fallbackToInbox) openInbox();
  }
  return true;
}

/// The app was started by tapping a tray notification FCM drew while it was killed. Family invites and
/// subscription pushes keep opening the app normally (their screens need the user app, which the splash opens
/// anyway); everything a pharmacist can receive is routed like a background tap.
@visibleForTesting
void openKilledAppPush(Map<String, dynamic> data) {
  final type = data['type'];
  if (type == familyInvitePush || subscriptionPushes.contains(type)) return;
  openPushData(data);
}

/// Cold launches restore auth/navigation after FCM delivers the tap.
/// A due reminder belongs to one recipient; never replay it into another login.
void _openBookingWhenReady(String payload,
    ({bool pharmacist, String route, String? bookingId}) booking, {int attempt = 0}) {
  final parts = payload.split(':');
  final recipient = switch (parts.first) {
    bookingDuePush when parts.length > 3 && parts[3].isNotEmpty => parts[3],
    pharmacistDutyConfirmPush when parts.length == 2 => parts[1],
    prescriptionPurchaseNewPush || prescriptionPurchaseReviewedPush when parts.length > 2 && parts[2].isNotEmpty => parts[2],
    _ => null,
  };
  if (recipient != null && Backend.uid != null && Backend.uid != recipient) return;
  final pharmacist = pharmacistNavigator?.currentState;
  if (booking.pharmacist && pharmacist != null && (recipient == null || recipient == Backend.uid)) {
    pharmacist.pushNamed(booking.route, arguments: booking.bookingId);
    return;
  }
  if (!booking.pharmacist && canOpenUserScreen() && rootNavigatorKey.currentState != null &&
      (recipient == null || recipient == Backend.uid)) {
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
  await android?.createNotificationChannel(_ordersChannel);
  await android?.createNotificationChannel(_callsChannel);
  await android?.createNotificationChannel(_generalChannel);
  await android?.createNotificationChannel(callRingChannel);

  try {
    // DFOI-362: cuộc gọi đến / đã nghe ở máy khác / đã kết thúc khi app ở nền hoặc đã tắt.
    FirebaseMessaging.onBackgroundMessage(callPushInBackground);
    await FirebaseMessaging.instance.setForegroundNotificationPresentationOptions(
      alert: false,
      badge: false,
      sound: false,
    );
    FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      final prescriptionEvent = switch (message.data['type']) {
        prescriptionPurchaseNewPush => prescriptionPurchasePushes,
        prescriptionPurchaseReviewedPush => prescriptionPurchaseResultPushes,
        _ => null,
      };
      if (prescriptionEvent != null) {
        final userId = _db.auth.currentUser?.id;
        if (userId == null || message.data['recipientId'] != userId) return;
        prescriptionEvent
          ..value = null
          ..value = message.data['prescriptionId'] as String?;
      }
      InboxRepo.refreshUnread();
      if (isBookingPush(message.data['type']) || ConsultationPush.isConsultation(message.data) || message.data['type'] == consultEndedPush) {
        consultationAttention.refresh();
      }
      if (isBookingPush(message.data['type'])) bookingPushes.value++;
      // App đang mở: cuộc gọi đến mở thẳng màn nghe máy, không thêm thông báo; CALL_ENDED đóng nó.
      if (message.data['type'] == incomingCallPush) {
        // Máy này đang đăng nhập tài khoản khác (vừa đổi tài khoản, DFOI-324): không phải cuộc gọi của mình.
        final callee = message.data['calleeId'];
        final call = IncomingCall.fromData(message.data);
        if (call != null && (callee == null || callee == _db.auth.currentUser?.id)) openIncomingCall(call);
        return;
      }
      if (message.data['type'] == callEndedPush) {
        unawaited(cancelCallNotification(message.data['callId'] as String?));
        CallRegistry.close(
            message.data['callId'] as String?,
            message.data['reason'] == 'BUSY'
                // Người gọi đang ở chế độ dược sĩ thì người được gọi là bệnh nhân.
                ? calleeBusyMessage(calleeIsPatient: pharmacistNavigator?.currentState != null)
                : callOverMessage);
        return;
      }
      if (message.data['type'] == callAnsweredPush) {
        // Tới mọi máy của người nghe, kể cả máy đã nghe: máy đó bỏ qua, máy khác thôi đổ chuông.
        final callId = message.data['callId'] as String?;
        unawaited(deviceId().then((me) {
          if (message.data['deviceId'] == me) return;
          unawaited(cancelCallNotification(callId));
          CallRegistry.close(callId, answeredElsewhereMessage);
        }));
        return;
      }
      final consultation = ConsultationPush.isConsultation(message.data);
      if (consultation) consultationRouter.receive(message.data, open: false);
      if (message.data['category'] != 'SYSTEM_ANNOUNCEMENT' &&
          (chatOnScreen(message.data) || pharmacistTextOnList(message.data) ||
              customerTextOnPharmacistTab(message.data))) {
        return;
      }
      final type = message.data['type'];
      if (type == pharmacistDutyConfirmPush) {
        final expiresAt = DateTime.tryParse('${message.data['expiresAt']}');
        if (message.data['recipientId'] != Backend.uid ||
            expiresAt == null || !DateTime.now().isBefore(expiresAt)) return;
      }
      if (planCallPushes.contains(type)) {
        final rawExpiry = message.data['offerExpiresAt'];
        final expiry = rawExpiry is String ? DateTime.tryParse(rawExpiry) : null;
        if (type == planCallRequestPush && expiry != null && !DateTime.now().isBefore(expiry)) return;
        final requestId = message.data['requestId'];
        if (requestId is String) notifyPlanCallPush(requestId, accepted: type == planCallAcceptedPush);
      }
      // DFOI-376: bệnh nhân đang ở màn chờ thì màn đó tự vào phiên.
      if (type == planCallAcceptedPush && rootRouteObserver.top?.settings.name == 'plan-call-waiting') return;
      final invite = type == familyInvitePush;
      final missed = type == missedDosePush;
      final paid = subscriptionPushes.contains(type) || payoutPushes.contains(type) || paymentPushes.contains(type) ||
          feeChangePushes.contains(type);
      final consult = type == consultEndedPush || type == reportPush;
      final booking = isBookingPush(type);
      final order = isOrderPush(type);
      // p59 / S66 đang mở tải lại. null trước: push thứ hai cho cùng đơn vẫn báo (ValueNotifier bỏ qua giá trị trùng).
      final orderId = message.data['orderId'];
      if ((order || paymentPushes.contains(type)) && orderId is String) {
        orderPushes..value = null..value = orderId;
      }
      // A typed push with no channel of its own (broadcast, CONSULTATION_CANCELLED, a type this build does not
      // know) must not ring on the medication alarm channel. Only an untyped push or the reminder itself does.
      final reminder = type == null || '$type'.isEmpty || type == medicationReminderPush;
      final title = message.notification?.title ?? message.data['title'] ?? 'Nhắc uống thuốc';
      final body = message.notification?.body ?? message.data['body'] ?? '';
      _localNotifications.show(
        message.hashCode,
        title,
        body,
        foregroundNotificationDetails(consultation || planCallPushes.contains(type) || type == pharmacistDutyConfirmPush
            ? NotificationDetails(android: AndroidNotificationDetails(
                message.data['type'] == 'CONSULTATION_MESSAGE' ? 'consultation_messages' : 'consultation_requests',
                message.data['type'] == 'CONSULTATION_MESSAGE' ? 'Tin nhắn tư vấn' : 'Yêu cầu tư vấn',
                importance: Importance.high, priority: Priority.high, icon: notificationIcon, color: notificationAccent))
            : consult
            ? const NotificationDetails(
                android: AndroidNotificationDetails(
                  'consultations',
                  'Tư vấn & khiếu nại',
                  channelDescription: 'Phiên tư vấn kết thúc, phản hồi khiếu nại',
                  importance: Importance.high,
                  priority: Priority.high,
                  icon: notificationIcon, color: notificationAccent,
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
                  icon: notificationIcon, color: notificationAccent,
                ),
              )
            : order || prescriptionEvent != null
            ? const NotificationDetails(
                android: AndroidNotificationDetails(
                  'orders',
                  'Đơn thuốc',
                  channelDescription: 'Đơn mua thuốc và toa cần tư vấn',
                  importance: Importance.high,
                  priority: Priority.high,
                  icon: notificationIcon, color: notificationAccent,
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
                  icon: notificationIcon, color: notificationAccent,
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
                  icon: notificationIcon, color: notificationAccent,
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
                  icon: notificationIcon, color: notificationAccent,
                ),
              )
            : !reminder
            ? const NotificationDetails(
                android: AndroidNotificationDetails(
                  'general',
                  'Thông báo chung',
                  channelDescription: 'Thông báo hệ thống và các thông báo khác',
                  importance: Importance.high,
                  priority: Priority.high,
                  icon: notificationIcon, color: notificationAccent,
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
                  icon: notificationIcon, color: notificationAccent,
                ),
                iOS: DarwinNotificationDetails(
                  presentAlert: true,
                  presentSound: true,
                ),
              )),
        // Every typed push is routed by its type (the reminder opens Today, DFOI-486); only an untyped one keeps
        // the empty payload.
        payload: foregroundTapPayload(message.data),
      );
    });
    // App in the background: the tray notification FCM drew is tapped.
    FirebaseMessaging.onMessageOpenedApp.listen((message) {
      openPushData(message.data);
    });
    // App killed: same routing. Every destination waits for the splash to restore the session and the mode
    // (pharmacist navigator or user app) before it opens.
    final initial = await FirebaseMessaging.instance.getInitialMessage();
    if (initial != null) openKilledAppPush(initial.data);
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
  unawaited(InboxRepo.refreshUnread());
  // Cuộc gọi chỉ đổ chuông cho đúng người đang đăng nhập máy này (call_notification.dart). Mất phiên
  // bằng bất kỳ đường nào (kể cả lúc mất mạng) là máy thôi reo, không cần máy chủ biết.
  await setPushUser(uid);
  _signOutWatch ??= _db.auth.onAuthStateChange.listen((s) {
    if (s.event == AuthChangeEvent.signedOut) unawaited(setPushUser(null));
  });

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
      await _registerDevice(token);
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
      unawaited(_registerDevice(newToken));
    });
  } catch (e) {
    debugPrint('registerPushToken: $e');
  }
}

StreamSubscription<AuthState>? _signOutWatch;

/// Cuộc gọi đổ chuông trên mọi máy đang đăng nhập (DFOI-362): ngoài users.fcm_token (một máy, cho mọi
/// push khác), mỗi máy có một dòng riêng trong `user_devices`. Chưa có 091 thì lỗi, bỏ qua.
Future<void> _registerDevice(String token) async {
  try {
    await _db.rpc('register_push_device', params: {'p_device': await deviceId(), 'p_token': token});
  } catch (e) {
    debugPrint('register_push_device: $e');
  }
}

/// Sign-out: this phone stops being the user's push address. Otherwise a shared
/// or handed-down phone keeps getting the previous account's reminders (drug
/// names) and family invites. Never blocks sign-out — offline, migration 046
/// still moves the address off the old account when the next person signs in here.
Future<void> unregisterPushToken() async {
  unreadCount.value = 0;
  await setPushUser(null); // trước mọi việc qua mạng: đăng xuất lúc mất mạng cũng thôi reo

  final uid = _db.auth.currentUser?.id;
  if (uid == null) return;
  try {
    // 091: gỡ đúng máy này, và users.fcm_token chỉ khi nó đang là token của máy này — đăng xuất ở đây
    // không làm máy khác của cùng tài khoản mất push (DFOI-362).
    await _db.rpc('unregister_push_device', params: {'p_device': await deviceId()}).timeout(const Duration(seconds: 5));
  } catch (e) {
    debugPrint('unregister_push_device: $e');
    try {
      await _db.from('users').update({'fcm_token': null}).eq('id', uid).timeout(const Duration(seconds: 5));
    } catch (e) {
      debugPrint('unregisterPushToken: $e');
    }
  }
}
