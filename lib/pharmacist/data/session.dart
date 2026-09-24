// DFOI-24 · Đăng nhập dược sĩ.
//
// Supabase Auth xác thực danh tính và cấp JWT. Trạng thái dược sĩ
// (Chờ duyệt / Đã duyệt / Tạm ngưng) là chuyện của tầng ứng dụng mà Supabase
// Auth không biết gì — nó được phân giải ở đây từ `pharmacist_applications` và
// `pharmacist_profiles`, đúng vai trò mà DFOI-169 mô tả cho Spring Boot.
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/auth/auth_service.dart' as auth;
import 'backend.dart';

/// Trạng thái hiệu lực của tài khoản, theo BR-07/BR-09/BR-11/BR-12.
enum PharmStage {
  /// Chưa đăng nhập.
  guest,

  /// Đã đăng nhập nhưng chưa nộp hồ sơ hành nghề — vẫn là User (BR-09).
  user,

  /// Hồ sơ đang chờ Admin thẩm định. Tính năng dược sĩ khoá.
  pending,

  /// Hồ sơ bị từ chối. Giữ nguyên quyền User (AC5).
  rejected,

  /// Đã được cấp quyền dược sĩ.
  approved,

  /// Đã duyệt nhưng bị tạm ngưng: đăng nhập được, phần tư vấn bị khoá (BR-12).
  suspended,
}

extension PharmStageX on PharmStage {
  bool get canConsult => this == PharmStage.approved;
  bool get isSignedIn => this != PharmStage.guest;

  /// Route mà `p01` đẩy tới sau khi phân giải phiên.
  String get landingRoute => switch (this) {
        PharmStage.guest => 'p02',
        PharmStage.user => 'p03',
        PharmStage.pending => 'p05',
        PharmStage.rejected => 'p05',
        PharmStage.approved => 'p11',
        PharmStage.suspended => 'p49',
      };
}

@immutable
class PharmSession {
  final PharmStage stage;
  final String userId;
  final String fullName;
  final String email;
  final String? avatarUrl;

  /// Lý do bị từ chối (AC5) hoặc lý do tạm ngưng (BR-11).
  final String? reason;

  const PharmSession({
    required this.stage,
    this.userId = '',
    this.fullName = '',
    this.email = '',
    this.avatarUrl,
    this.reason,
  });

  static const guest = PharmSession(stage: PharmStage.guest);

  /// Phiên mẫu dùng khi chạy prototype không có Supabase.
  static const sample = PharmSession(
    stage: PharmStage.approved,
    userId: 'sample',
    fullName: 'DS. Trần Minh Khoa',
    email: 'khoa.tran@anduoc.vn',
  );

  String get initials {
    final words = fullName
        .replaceFirst(RegExp(r'^DS\.\s*', caseSensitive: false), '')
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty) return '?';
    if (words.length == 1) return words.first.characters2(2);
    return '${words[words.length - 2][0]}${words.last[0]}'.toUpperCase();
  }
}

extension on String {
  String characters2(int n) =>
      (length <= n ? this : substring(0, n)).toUpperCase();
}

/// Phiên hiện tại. Các màn nghe cái này thay vì tự hỏi Supabase.
final ValueNotifier<PharmSession> currentSession =
    ValueNotifier(Backend.ready ? PharmSession.guest : PharmSession.sample);

class Auth {
  Auth._();

  // -------------------------------------------------------------------------
  // Đăng nhập (AC1–AC3)

  /// Đăng nhập bằng email hoặc số điện thoại. Supabase Auth xác thực; phân giải
  /// trạng thái dược sĩ là bước riêng sau đó, nên tài khoản Chờ duyệt / Tạm
  /// ngưng vẫn đăng nhập thành công rồi mới bị chặn đúng chỗ (AC2, AC3).
  static Future<PharmSession> signIn(
      {String? email, String? phone, required String password}) async {
    if (!Backend.ready) return _offline();
    await guard(() => Backend.auth.signInWithPassword(
        email: email, phone: phone, password: password));
    return resolve();
  }

  /// UC-08 · Đăng nhập với Google — cùng luồng native của app người dùng, nên
  /// trả về khi phiên đã mở thật (luồng OAuth qua trình duyệt cũ trả về ngay,
  /// trước deep link, và p02 không bao giờ điều hướng được).
  ///
  /// `null` khi người dùng đóng bảng chọn tài khoản. [PharmStage.user] kèm
  /// `!auth.hasCompletedSignUp()` nghĩa là tài khoản Google mới: nó phải đi
  /// tiếp p51 → p41 như luồng email, xem `_P02State._signInWithGoogle`.
  static Future<PharmSession?> signInWithGoogle() async {
    if (!Backend.ready) return _offline();
    if (!await guard(auth.signInWithGoogle)) return null;
    return resolve();
  }

  /// Đăng xuất. Google dùng chung một `google_sign_in` cho cả hai nửa app từ
  /// sau khi gộp, nên "cũng đăng xuất Google, kẻo lần 'Tiếp tục với Google' kế
  /// tiếp âm thầm đăng nhập lại đúng người đó mà không có bộ chọn tài khoản"
  /// chỉ nên nằm ở một chỗ — xem comment tại `signOut()` của
  /// `features/auth/auth_service.dart`. Gọi thẳng nó thay vì lặp lại
  /// `GoogleSignIn().signOut()` ở đây.
  static Future<void> signOut() async {
    if (Backend.ready) await guard(() => auth.signOut());
    currentSession.value = PharmSession.guest;
  }

  // -------------------------------------------------------------------------
  // Mật khẩu (UC 07, 08 — p37/p38/p39/p40)

  /// Gửi mã 6 số đặt lại mật khẩu.
  static Future<void> sendResetCode(String email) async {
    if (!Backend.ready) return;
    await guard(() => Backend.auth.resetPasswordForEmail(email));
  }

  /// Xác thực mã rồi mở phiên tạm để đặt mật khẩu mới.
  static Future<void> verifyResetCode(
      {required String email, required String token}) async {
    if (!Backend.ready) return;
    await guard(() => Backend.auth.verifyOTP(
        email: email, token: token, type: OtpType.recovery));
  }

  /// Đặt mật khẩu mới. Supabase là bên duy nhất biết mật khẩu cũ, nên luật
  /// "không trùng mật khẩu gần nhất" chỉ lộ ra ở đây.
  static Future<void> setPassword(String password) async {
    if (!Backend.ready) return;
    await guard(() =>
        Backend.auth.updateUser(UserAttributes(password: password)));
  }

  /// UC 08 · Đổi mật khẩu khi đang đăng nhập: xác thực lại mật khẩu hiện tại
  /// trước, để một máy bị bỏ quên không đổi được mật khẩu.
  static Future<void> changePassword(
      {required String currentPassword, required String newPassword}) async {
    if (!Backend.ready) return;
    final email = Backend.user?.email;
    if (email == null) throw const PharmError('Phiên đăng nhập đã hết hạn.');
    try {
      await guard(() => Backend.auth
          .signInWithPassword(email: email, password: currentPassword));
    } on PharmError {
      // guard() dịch theo ngữ cảnh đăng nhập; ở đây chỉ có thể là mật khẩu
      // hiện tại sai, nên nói thẳng ra (DFOI-190 AC2).
      throw const PharmError('Mật khẩu hiện tại không đúng.');
    }
    await setPassword(newPassword);
    // DFOI-190 AC6 · đá mọi thiết bị khác ra. Đổi mật khẩu vì nghi bị lộ mà
    // phiên cũ vẫn sống thì việc đổi gần như vô nghĩa.
    await guard(() => Backend.auth.signOut(scope: SignOutScope.others));
  }

  // -------------------------------------------------------------------------
  // UC 12 · Gỡ liên kết Google

  static Future<List<UserIdentity>> identities() async {
    if (!Backend.ready) return const [];
    return guard(() => Backend.auth.getUserIdentities());
  }

  static Future<void> unlink(UserIdentity identity) async {
    if (!Backend.ready) return;
    await guard(() => Backend.auth.unlinkIdentity(identity));
  }

  // -------------------------------------------------------------------------
  // Phân giải trạng thái

  /// Đọc `users` + `pharmacist_applications` + `pharmacist_profiles` và quy về
  /// một `PharmStage`. Đây là chỗ AC2/AC3 được thực thi.
  static Future<PharmSession> resolve() async {
    if (!Backend.ready) return _offline();
    final user = Backend.user;
    if (user == null) {
      currentSession.value = PharmSession.guest;
      return PharmSession.guest;
    }

    final row = await guard(() => Backend.db
        .from('users')
        .select('full_name, email, avatar_url, role, '
            // Hint FK bắt buộc: pharmacist_applications trỏ về users bằng HAI
            // khoá ngoại (user_id và reviewed_by), nên embed trống tay là
            // PGRST201 — guard() dịch thành 'Máy chủ từ chối yêu cầu' và không
            // ai đăng nhập được.
            'pharmacist_applications!pharmacist_applications_user_id_fkey'
            '(status, rejection_reason), '
            'pharmacist_profiles(suspended, suspension_reason)')
        .eq('id', user.id)
        .maybeSingle());

    final application = _firstRow(row?['pharmacist_applications']);
    final profile = _firstRow(row?['pharmacist_profiles']);
    final approved = row?['role'] == 'PHARMACIST';
    final suspended = profile?['suspended'] == true;

    final stage = switch ((approved, suspended, application?['status'])) {
      (true, true, _) => PharmStage.suspended,
      (true, _, _) => PharmStage.approved,
      (_, _, 'PENDING') => PharmStage.pending,
      (_, _, 'REJECTED') => PharmStage.rejected,
      _ => PharmStage.user,
    };

    final session = PharmSession(
      stage: stage,
      userId: user.id,
      fullName: (row?['full_name'] as String?) ?? '',
      email: (row?['email'] as String?) ?? user.email ?? '',
      avatarUrl: row?['avatar_url'] as String?,
      reason: stage == PharmStage.suspended
          ? (profile?['suspension_reason'] as String?)
          : (application?['rejection_reason'] as String?),
    );
    currentSession.value = session;
    return session;
  }

  /// AC4 · Đăng ký FCM token sau khi đăng nhập, để nhận yêu cầu tư vấn và nhắc
  /// thanh toán.
  static Future<void> registerFcmToken(String token) async {
    if (!Backend.ready || Backend.uid == null || token.isEmpty) return;
    await guard(() => Backend.db
        .from('users')
        .update({'fcm_token': token}).eq('id', Backend.uid!));
  }

  /// Nghe Supabase để phiên tự cập nhật sau OAuth redirect hoặc khi token hết hạn.
  static void listen() {
    if (!Backend.ready) return;
    Backend.auth.onAuthStateChange.listen((data) {
      if (data.session == null) {
        currentSession.value = PharmSession.guest;
      } else {
        // resolve() đi qua guard() nên nó NÉM khi mất mạng. Gọi trống tay ở
        // đây là một unhandled async error mỗi lần token hết hạn giữa lúc sóng
        // yếu. Phiên cũ giữ nguyên cho tới lần resolve sau — main.dart bọc
        // try/catch quanh cùng lời gọi này vì đúng lý do đó.
        resolve().catchError((Object e) {
          debugPrint('Không phân giải được phiên dược sĩ ($e)');
          return currentSession.value;
        });
      }
    });
  }

  static PharmSession _offline() {
    currentSession.value = PharmSession.sample;
    return PharmSession.sample;
  }
}

/// Supabase trả quan hệ 1-n về dạng list, 1-1 về dạng map — chịu cả hai.
Map<String, dynamic>? _firstRow(dynamic value) => switch (value) {
      final List l => l.isEmpty ? null : l.first as Map<String, dynamic>,
      final Map m => m.cast<String, dynamic>(),
      _ => null,
    };

/// Bật trong lúc wizard đăng ký dược sĩ đang chạy (p50 → p38 → p39 → p51 → p41).
///
/// p38, p39 và p41 phục vụ cả luồng quên-mật-khẩu lẫn luồng đăng ký; cờ này là
/// thứ duy nhất phân biệt chúng.
///
/// ponytail: một biến module cho một wizard đi thẳng, không rẽ nhánh — cùng
/// kiểu với `_resetEmail` ở screens_k.dart. Đổi sang provider khi nào nó rẽ.
bool pharmSignupFlow = false;

/// Dọn cờ về `false`. Trước đây chỉ ba lối ra khỏi wizard đăng ký tự dọn cờ
/// (`P50.onBack`, link đăng nhập ở `P50`, và hai nhánh thành công/offline của
/// `P41`) — bỏ dở wizard bằng đường nào khác (ví dụ thoát chế độ dược sĩ giữa
/// chừng) để cờ kẹt `true`. Lần sau `p38`/`p39` phục vụ luồng quên-mật-khẩu
/// thật sẽ đọc nhầm `_email` từ `signUpDraft` và gọi nhầm `verifySignUpOtp()`
/// thay vì `verifyResetCode()`, không bao giờ khớp mã (Defect A). Gọi hàm này
/// ở hai điểm KHÔNG phụ thuộc lối ra trước đó: đầu `_P37State` (điểm vào của
/// luồng quên-mật-khẩu, screens_k.dart) và đầu `enterPharmacistMode()`
/// (mode_switch.dart, điểm vào chung cho mọi lần mở chế độ dược sĩ).
void clearPharmSignupFlow() => pharmSignupFlow = false;
