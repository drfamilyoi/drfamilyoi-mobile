// Nối Supabase. App hiện nói thẳng với Supabase Auth + Storage + Postgres, mọi
// ràng buộc quyền nằm ở RLS (`database/pharmacist.sql`).
//
// Quyết định 17/09 (SDD mục 3.1.2): chỉ phần danh tính — đăng nhập, đăng ký,
// mật khẩu — ở lại Supabase Auth. Phần hồ sơ và phân giải trạng thái sẽ chuyển
// sang Spring Boot (DFOI-169, DFOI-170). Khi đó `pharmacist_repo.dart` và nửa
// sau của `session.dart` đổi sang gọi HTTP; `Backend.db` chỉ còn phục vụ Auth.
//
// `ready` sai nghĩa là chưa có `--dart-define=SUPABASE_URL/...`: prototype vẫn
// chạy và mọi màn rơi về dữ liệu mẫu. Widget test dựa vào đúng điều đó — nó
// dựng mọi route mà không có Supabase nào.
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/auth/resend_cooldown.dart' show resendWaitSeconds;

class Backend {
  Backend._();

  /// `main()` bật cờ này sau khi `Supabase.initialize` thành công.
  static bool ready = false;

  static SupabaseClient get db => Supabase.instance.client;
  static GoTrueClient get auth => db.auth;
  static User? get user => ready ? auth.currentUser : null;
  static String? get uid => user?.id;

  /// Bucket riêng tư cho CCHN, CCCD, ảnh chân dung và mã QR (BR-13).
  static const docsBucket = 'pharmacist-docs';
}

/// Lỗi có thông điệp đã dịch, đủ để ném thẳng lên UI.
class PharmError implements Exception {
  final String message;

  /// Có khi Supabase từ chối gửi mail vì mã trước chưa quá 60s: số giây còn
  /// phải chờ. Mã trước vẫn dùng được, nên màn gọi có thể đi tiếp thay vì báo
  /// lỗi (p40). Xem `resendWaitSeconds`.
  final int? retryAfter;

  const PharmError(this.message, {this.retryAfter});
  @override
  String toString() => message;
}

/// Gói một lời gọi Supabase, đổi lỗi thô thành câu tiếng Việt cho người dùng.
/// ponytail: một chỗ dịch lỗi duy nhất thay vì try/catch rải khắp các màn.
Future<T> guard<T>(Future<T> Function() run) async {
  try {
    return await run();
  } on AuthException catch (e) {
    throw PharmError(_authMessage(e),
        retryAfter: resendWaitSeconds(e.message));
  } on StorageException catch (e) {
    throw PharmError(switch (e.statusCode) {
      '413' => 'Tệp vượt quá 5 MB. Chụp lại ở độ phân giải thấp hơn.',
      '403' => 'Không có quyền tải tệp này lên.',
      _ => 'Không tải được tệp lên. Kiểm tra kết nối rồi thử lại.',
    });
  } on PostgrestException catch (e) {
    if (e.code == 'P0001') {
      final m = e.message;
      final i = m.indexOf(':');
      throw PharmError(i < 0 ? m : m.substring(i + 1).trim());
    }
    throw PharmError(switch (e.code) {
      '23505' => 'Hồ sơ của bạn đã tồn tại và đang chờ thẩm định.',
      '23514' => 'Dữ liệu không hợp lệ. Kiểm tra lại các trường bắt buộc.',
      '42501' => 'Tài khoản không có quyền thực hiện thao tác này.',
      _ => 'Máy chủ từ chối yêu cầu. Thử lại sau ít phút.',
    });
  } catch (_) {
    throw const PharmError('Mất kết nối tới máy chủ. Kiểm tra mạng rồi thử lại.');
  }
}

String _authMessage(AuthException e) {
  final m = e.message.toLowerCase();
  if (m.contains('invalid login')) {
    return 'Email hoặc mật khẩu không đúng.';
  }
  if (m.contains('email not confirmed')) {
    return 'Email chưa được xác thực. Kiểm tra hộp thư để lấy mã.';
  }
  if (m.contains('already registered') || m.contains('already been registered')) {
    return 'Email này đã có tài khoản. Hãy đăng nhập hoặc đặt lại mật khẩu.';
  }
  if (m.contains('should be different')) {
    return 'Mật khẩu mới phải khác mật khẩu đang dùng.';
  }
  if (m.contains('token has expired') || m.contains('expired')) {
    return 'Mã xác thực đã hết hạn. Bấm gửi lại để nhận mã mới.';
  }
  if (m.contains('invalid token') || m.contains('otp')) {
    return 'Mã xác thực không đúng.';
  }
  // "For security purposes, you can only request this after 42 seconds." —
  // khoảng cách 60s mỗi user giữa hai mail, không chứa chữ "rate limit".
  if (m.contains('rate limit') ||
      m.contains('too many') ||
      m.contains('security purposes')) {
    return 'Bạn thử quá nhiều lần. Đợi một phút rồi thử lại.';
  }
  return 'Không đăng nhập được. Thử lại sau ít phút.';
}
