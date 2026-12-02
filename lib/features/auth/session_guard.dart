// DFOI-388: máy chủ gắn `X-Session-Revoked: 1` khi phiên của token đã bị thu hồi — đổi mật
// khẩu ở máy khác (signOut others), hoặc đã đăng xuất. PostgREST gắn qua migration 107, BE qua
// RevokedSessionFilter. Bọc mọi http client của app (Supabase + BE) để máy này đăng xuất ngay
// thay vì chờ token hết hạn (tới 1 giờ).
import 'dart:async';
import 'dart:io' show SocketException;

import 'package:http/http.dart' as http;
import 'package:sentry_flutter/sentry_flutter.dart';

class SessionGuardClient extends http.BaseClient {
  final http.Client _inner;
  // When BE clients construct SessionGuardClient() with no custom inner client, attach
  // SentryHttpClient automatically so distributed tracing covers Mobile -> Spring Boot BE.
  SessionGuardClient([http.Client? inner])
      : _inner = inner ?? (Sentry.isEnabled ? SentryHttpClient(client: http.Client()) : http.Client());

  /// `main()` gắn hàm đăng xuất. Null trong test và chế độ prototype.
  static void Function()? onRevoked;
  /// Máy chủ không trả lời được. Giá trị là host của request (BE và Supabase tách riêng).
  static final _connectionFailures = StreamController<String>.broadcast();
  static Stream<String> get connectionFailures => _connectionFailures.stream;

  /// Máy chủ trả lời được (mọi mã trừ 502/503/504), theo host: banner xanh "Đã kết nối lại máy chủ" chỉ khi
  /// đúng host vừa lỗi trả lời lại.
  static final _connectionSuccesses = StreamController<String>.broadcast();
  static Stream<String> get connectionSuccesses => _connectionSuccesses.stream;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final http.StreamedResponse response;
    try {
      response = await _inner.send(request);
    } on TimeoutException {
      _connectionFailures.add(request.url.host);
      rethrow;
    } on SocketException {
      _connectionFailures.add(request.url.host);
      rethrow;
    } on http.ClientException {
      _connectionFailures.add(request.url.host);
      rethrow;
    }
    if (const {502, 503, 504}.contains(response.statusCode)) {
      _connectionFailures.add(request.url.host);
    } else {
      _connectionSuccesses.add(request.url.host);
    }
    if (response.headers.containsKey('x-session-revoked')) onRevoked?.call();
    return response;
  }

  @override
  void close() => _inner.close();
}
