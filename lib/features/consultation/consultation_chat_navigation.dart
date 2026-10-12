import 'package:flutter/material.dart';
import 'consultation_repository.dart';
import 'consultation_routing.dart';

/// Tracks only production chat routes so taps can reveal an existing session.
class ConsultationChatRouteObserver extends NavigatorObserver {
  final _routes = <Route<dynamic>>[];
  Route<dynamic>? find(ConsultationDestination destination) {
    for (final route in _routes.reversed) {
      final args = route.settings.arguments;
      if (route.settings.name == 'patient.consultationChat' &&
          args is ConsultationDestination &&
          args.role == destination.role &&
          args.detail.session.id == destination.detail.session.id &&
          args.detail.session.patientId ==
              destination.detail.session.patientId) {
        return route;
      }
    }
    return null;
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _routes.add(route);
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _routes.remove(route);
  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _routes.remove(route);
  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _routes.remove(oldRoute);
    if (newRoute != null) _routes.add(newRoute);
  }
}

/// Both acceptance and push taps use this dispatcher, returning before route pop.
Future<bool> dispatchPatientConsultationChat(
  ConsultationDestination destination, {
  required ConsultationChatRepository repository,
  required bool Function() ready,
  required NavigatorState? navigator,
  required RouteSettings? top,
  Route<dynamic>? existing,
}) async {
  if (!ready() ||
      navigator == null ||
      destination.role != ConsultationRole.patient ||
      destination.kind != ConsultationDestinationKind.chat ||
      repository.accountId != destination.detail.session.patientId) {
    return false;
  }
  const route = 'patient.consultationChat';
  if (existing != null) {
    navigator.popUntil((route) => identical(route, existing));
    return true;
  }
  final args = top?.arguments;
  if (top?.name == route &&
      args is ConsultationDestination &&
      args.detail.session.id == destination.detail.session.id &&
      args.role == destination.role) {
    return true;
  }
  navigator.pushNamed(route, arguments: destination);
  return true;
}
