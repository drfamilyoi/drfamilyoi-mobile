// DFOI-388: máy chủ gắn `X-Session-Revoked: 1` khi phiên của token đã bị thu hồi — đổi mật
// khẩu ở máy khác (signOut others), hoặc đã đăng xuất. PostgREST gắn qua migration 107, BE qua
// RevokedSessionFilter. Bọc mọi http client của app (Supabase + BE) để máy này đăng xuất ngay
// thay vì chờ token hết hạn (tới 1 giờ).
import 'package:http/http.dart' as http;

class SessionGuardClient extends http.BaseClient {
  final http.Client _inner;
  SessionGuardClient([http.Client? inner]) : _inner = inner ?? http.Client();

  /// `main()` gắn hàm đăng xuất. Null trong test và chế độ prototype.
  static void Function()? onRevoked;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final response = await _inner.send(request);
    if (response.headers.containsKey('x-session-revoked')) onRevoked?.call();
    return response;
  }

  @override
  void close() => _inner.close();
}
