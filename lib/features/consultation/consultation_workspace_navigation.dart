import 'package:flutter/material.dart';
import 'consultation_repository.dart';
import 'consultation_routing.dart';

/// p19 là phòng tư vấn của dược sĩ (DFOI-241). `pharmacist.consultationChat` là tên
/// ngữ nghĩa trong hợp đồng của DFOI-238, cùng một màn.
const pharmacistWorkspaceRoute = 'p19';
const pharmacistConsultationChatRoute = 'pharmacist.consultationChat';

class ConsultationWorkspaceEntry {
  const ConsultationWorkspaceEntry(
    this.sessionId, {
    required this.prescription,
  });

  final String? sessionId;
  final Widget prescription;
}

/// Id phiên mà một route p19 đang mở: chuỗi id (p17, push CONSULT_ENDED) hoặc
/// [ConsultationDestination] (nhận ca ở p15, bấm push CONSULTATION_*).
String? workspaceSessionId(Object? args) => switch (args) {
  String id => id,
  ConsultationWorkspaceEntry entry => entry.sessionId,
  ConsultationDestination d => d.detail.session.id,
  _ => null,
};

/// Chỉ theo dõi các route p19 của navigator dược sĩ, để mở lại đúng phòng đang có
/// thay vì đẩy thêm một bản thứ hai — kể cả khi nó đang nằm dưới một màn khác.
class ConsultationWorkspaceRouteObserver extends NavigatorObserver {
  final _routes = <Route<dynamic>>[];
  Route<dynamic>? find(String sessionId) {
    for (final route in _routes.reversed) {
      final name = route.settings.name;
      if ((name == pharmacistWorkspaceRoute ||
              name == pharmacistConsultationChatRoute) &&
          workspaceSessionId(route.settings.arguments) == sessionId) {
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

/// Tracker của PharmacistApp đang mở (null khi không ở chế độ dược sĩ), để bấm push
/// CONSULT_ENDED (push_notification_service.dart) cũng mở lại p19 sẵn có.
ConsultationWorkspaceRouteObserver? pharmacistWorkspaceRoutes;

/// Mở p19 theo id phiên: lộ lại route sẵn có của phiên đó, không có thì đẩy mới.
/// Future xong khi route vừa đẩy đóng lại (lộ lại thì xong ngay), để p17 tải lại.
Future<void> openPharmacistWorkspace(
  NavigatorState navigator,
  String? sessionId, {
  ConsultationWorkspaceRouteObserver? routes,
  Widget? prescription,
}) async {
  final existing = sessionId == null ? null : routes?.find(sessionId);
  if (existing != null) {
    navigator.popUntil((route) => identical(route, existing));
  } else {
    await navigator.pushNamed(
      pharmacistWorkspaceRoute,
      arguments: prescription == null
          ? sessionId
          : ConsultationWorkspaceEntry(sessionId, prescription: prescription),
    );
  }
}

/// Nhận ca ở p15 và bấm thông báo đều đi qua đây. Trả true ngay sau khi điều hướng,
/// không chờ route p19 đóng; false khi chế độ dược sĩ chưa sẵn sàng hoặc phiên
/// không phải của đúng tài khoản đang đăng nhập.
Future<bool> dispatchPharmacistConsultationChat(
  ConsultationDestination destination, {
  required ConsultationChatRepository repository,
  required bool Function() ready,
  required String? userId,
  required NavigatorState? navigator,
  Route<dynamic>? existing,
}) async {
  final session = destination.detail.session;
  if (!ready() ||
      navigator == null ||
      userId == null ||
      repository.accountId != userId ||
      session.pharmacistId != userId ||
      destination.role != ConsultationRole.pharmacist ||
      destination.kind != ConsultationDestinationKind.chat) {
    return false;
  }
  if (existing != null) {
    navigator.popUntil((route) => identical(route, existing));
  } else {
    navigator.pushNamed(pharmacistWorkspaceRoute, arguments: destination);
  }
  return true;
}
