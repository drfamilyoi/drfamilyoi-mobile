import 'package:flutter/material.dart';
import 'consultation_models.dart';
import 'consultation_repository.dart';
import 'consultation_routing.dart';

const pharmacistConsultationRequestsRoute = 'pharmacist.consultationRequests';

/// Shown on p15 when a tapped consultation request push points at a request that is no longer open.
const consultationRequestUnavailableMessage =
    'Yêu cầu tư vấn này không còn khả dụng: đã có dược sĩ khác nhận, bệnh nhân đã huỷ hoặc yêu cầu đã hết hạn.';

/// What a consultation request push tap wants p15 to check: a plan-call request id that must still be pending,
/// or a request already known to be gone.
class QueueTapTarget {
  final String? planRequestId;
  final bool unavailable;
  const QueueTapTarget.planRequest(String this.planRequestId) : unavailable = false;
  const QueueTapTarget.unavailable() : planRequestId = null, unavailable = true;
}

/// Set by a push tap right before p15 is opened or revealed; p15 consumes it (sets it back to null) and shows
/// [consultationRequestUnavailableMessage] when the request is gone.
final queueTapTarget = ValueNotifier<QueueTapTarget?>(null);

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
  // Cancelled / expired / rejected meanwhile: still the consultation page, with a clear message.
  if (destination.detail.session.status != ConsultationStatus.pending) {
    queueTapTarget.value = const QueueTapTarget.unavailable();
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
