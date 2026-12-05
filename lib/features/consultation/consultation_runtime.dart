import 'dart:async';
import 'package:flutter/material.dart';
import '../auth/session_guard.dart';
import 'package:internet_connection_checker/internet_connection_checker.dart';
import '../../pharmacist/data/backend.dart';
import 'booking_api.dart';
import 'consultation_api.dart';
import 'consultation_checkout_api.dart';
import 'consultation_eligibility.dart';
import 'consultation_repository.dart';
import 'consultation_routing.dart';
import 'consultation_attention.dart';
import 'plan_call_api.dart';

final HttpConsultationRepository consultationRepository =
    HttpConsultationRepository(
      onAttentionChanged: () {
        consultationAttention.refresh();
      },
      client: SessionGuardClient(),
      baseUrl: Uri.parse(
        const String.fromEnvironment(
          'BACKEND_BASE_URL',
          defaultValue: 'https://drfamilyoi-backend.onrender.com',
        ),
      ),
      identity: () {
        if (!Backend.ready) return null;
        final session = Backend.auth.currentSession;
        return session == null
            ? null
            : ConsultationIdentity(session.user.id, session.accessToken);
      },
    );
// DFOI-232: lịch hẹn đi cùng máy chủ và cùng token với tư vấn tức thì.
final consultationAttention = ConsultationAttentionController(
  accountId: () => consultationRepository.accountId,
  read: consultationRepository.attention,
);

final bookingRepository = HttpBookingRepository(
  client: consultationRepository.client,
  baseUrl: consultationRepository.baseUrl,
  identity: consultationRepository.identity,
);
final consultationCheckoutApi = ConsultationCheckoutApi(
  client: consultationRepository.client,
  baseUrl: consultationRepository.baseUrl,
  identity: consultationRepository.identity,
);
// DFOI-376: ghép nhanh bằng lượt.
final PlanCallApi planCallApi = HttpPlanCallApi(
  client: consultationRepository.client,
  baseUrl: consultationRepository.baseUrl,
  identity: consultationRepository.identity,
);
final ConsultationEligibilityReader consultationEligibilityReader = const PaidPerSessionEligibility();
final consultationWorkspaceApi = ConsultationApi(
  client: consultationRepository.client,
  baseUrl: consultationRepository.baseUrl.toString(),
  accessToken: () => consultationRepository.identity()?.accessToken,
  accountId: () => consultationRepository.accountId,
);
final consultationRouter = ConsultationRouter(consultationRepository);
final consultationRouteObserver = RouteObserver<ModalRoute<dynamic>>();

/// Tăng mỗi push lịch hẹn lúc app đang mở: S31 đọc lại "Lịch hẹn sắp tới" ngay (lịch vừa được xác nhận).
final bookingPushes = ValueNotifier<int>(0);
final _reconnections = StreamController<void>.broadcast();
Stream<void> get consultationReconnections => _reconnections.stream;

/// Started only by configured main(), never by importing a screen in tests.
void listenForConsultationReconnect() {
  InternetConnectionChecker().onStatusChange.listen((status) {
    if (status == InternetConnectionStatus.connected) {
      _reconnections.add(null);
      consultationRouter.retryPending();
    }
  });
}

/// Patient chat is registered by app setup; pharmacist handlers belong to
/// 238/241. Return false when the corresponding production UI is unavailable.
final consultationDestinationHandlers =
    <
      (ConsultationRole, ConsultationDestinationKind),
      Future<bool> Function(ConsultationDestination)
    >{};
