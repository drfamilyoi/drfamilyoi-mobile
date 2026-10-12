import 'package:flutter/material.dart';
import 'consultation_repository.dart';
import 'consultation_routing.dart';

const pharmacistConsultationRequestsRoute = 'pharmacist.consultationRequests';

/// Reuses/reveals the pharmacist inbox and returns immediately after dispatch.
Future<bool> dispatchPharmacistConsultationRequests(
  ConsultationDestination destination, {
  required ConsultationQueueRepository repository,
  required bool Function() ready,
  required NavigatorState? navigator,
  Route<dynamic>? existing,
}) async {
  if (!ready() ||
      navigator == null ||
      repository.accountId == null ||
      destination.role != ConsultationRole.pharmacist ||
      destination.kind != ConsultationDestinationKind.requests ||
      destination.detail.session.pharmacistId != repository.accountId) {
    return false;
  }
  if (existing != null) {
    navigator.popUntil((r) => identical(r, existing));
  } else {
    navigator.pushNamed(
      pharmacistConsultationRequestsRoute,
      arguments: destination,
    );
  }
  return true;
}

class ConsultationQueueRouteObserver extends NavigatorObserver {
  final _routes = <Route<dynamic>>[];
  Route<dynamic>? get queue {
    for (final route in _routes.reversed) {
      if (route.settings.name == 'p15' ||
          route.settings.name == pharmacistConsultationRequestsRoute) {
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
