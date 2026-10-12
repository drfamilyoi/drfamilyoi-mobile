import 'dart:async';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:internet_connection_checker/internet_connection_checker.dart';
import '../../pharmacist/data/backend.dart';
import 'consultation_repository.dart';
import 'consultation_routing.dart';

final consultationRepository = HttpConsultationRepository(
  client: http.Client(),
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
final consultationRouter = ConsultationRouter(consultationRepository);
final consultationRouteObserver = RouteObserver<ModalRoute<dynamic>>();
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

/// Replace the patient chat handler in 240 and register pharmacist handlers in
/// 238/241. Return false when the corresponding production UI is unavailable.
final consultationDestinationHandlers =
    <
      (ConsultationRole, ConsultationDestinationKind),
      Future<bool> Function(ConsultationDestination)
    >{};
