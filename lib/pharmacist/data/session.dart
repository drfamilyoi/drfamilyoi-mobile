// DFOI-24 · Phiên dược sĩ.
//
// Supabase Auth xác thực danh tính và cấp JWT — ở S02, cổng đăng nhập chung
// của cả app; chế độ dược sĩ không có màn đăng nhập riêng. Trạng thái dược sĩ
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

  /// Admin yêu cầu bổ sung hồ sơ. Gửi lại ở p05.
  changesRequested,

  /// Đã được cấp quyền dược sĩ.
  approved,

  /// Đã duyệt nhưng bị tạm ngưng: đăng nhập được, phần tư vấn bị khoá (BR-12).
  suspended,
}

extension PharmStageX on PharmStage {
  bool get canConsult => this == PharmStage.approved;
  bool get isSignedIn => this != PharmStage.guest;

  /// `users.role = PHARMACIST`. Tạm ngưng vẫn là dược sĩ — chỉ phần tư vấn bị
  /// khoá (BR-12) — nên cũng vào thẳng chế độ dược sĩ khi đăng nhập.
  bool get isPharmacist =>
      this == PharmStage.approved || this == PharmStage.suspended;

  /// Màn đầu tiên khi mở chế độ dược sĩ ở trạng thái này. Khách chỉ vào được
  /// wizard đăng ký; đăng nhập là việc của S02.
  String get landingRoute => switch (this) {
        PharmStage.guest => 'p50',
        PharmStage.user => 'p03',
        PharmStage.pending => 'p05',
        PharmStage.rejected => 'p05',
        PharmStage.changesRequested => 'p05',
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
    await setNewPassword(newPassword);
  }

  /// UC 07/08 · Đặt mật khẩu mới trên phiên đang có — sau khi xác thực lại
  /// bằng mật khẩu hiện tại ([changePassword]) hoặc bằng mã gửi qua email
  /// (p38 → p39). Máy này giữ nguyên phiên; chỉ các máy khác bị đăng xuất.
  static Future<void> setNewPassword(String newPassword) async {
    if (!Backend.ready) return;
    await setPassword(newPassword);
    // DFOI-190 AC6 · đá mọi thiết bị khác ra. Đổi mật khẩu vì nghi bị lộ mà
    // phiên cũ vẫn sống thì việc đổi gần như vô nghĩa. `others` không phát
    // signedOut trên máy này, nên listenForSignOut() không đá ai về S02.
    //
    // Cố gắng hết sức, không ném: tới đây mật khẩu mới ĐÃ có hiệu lực. Ném ra
    // thì p39/p40 báo thất bại cho một lần đổi đã thành công, và bấm lại thì
    // Supabase trả "should be different" — người dùng tưởng mật khẩu cũ vẫn
    // còn. Trượt thì chỉ mất phần đá máy khác ra (chúng vẫn đăng nhập tới khi
    // phiên tự hết), nên ghi log là đủ.
    try {
      await Backend.auth.signOut(scope: SignOutScope.others);
    } catch (e) {
      debugPrint('Không đăng xuất được các máy khác sau khi đổi mật khẩu ($e)');
    }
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

  /// Hàng [resolve] đọc. Hồ sơ bị từ chối rồi nộp lại có hai dòng: dòng mới nhất quyết định
  /// (DFOI-410, như `PharmacistService.session` của BE).
  @visibleForTesting
  static Future<Map<String, dynamic>?> sessionRow(SupabaseClient db, String uid) async => await db
      .from('users')
      .select('full_name, email, avatar_url, role, '
          // Hint FK bắt buộc: pharmacist_applications trỏ về users bằng HAI
          // khoá ngoại (user_id và reviewed_by), nên embed trống tay là
          // PGRST201 — guard() dịch thành 'Máy chủ từ chối yêu cầu' và không
          // ai đăng nhập được.
          'pharmacist_applications!pharmacist_applications_user_id_fkey'
          '(status, rejection_reason), '
          'pharmacist_profiles(suspended)')
      .eq('id', uid)
      .order('created_at', referencedTable: 'pharmacist_applications', ascending: false)
      .limit(1, referencedTable: 'pharmacist_applications')
      .maybeSingle();

  /// Đọc `users` + `pharmacist_applications` + `pharmacist_profiles` và quy về
  /// một `PharmStage`. Đây là chỗ AC2/AC3 được thực thi.
  static Future<PharmSession> resolve() async {
    if (!Backend.ready) return _offline();
    final user = Backend.user;
    if (user == null) {
      currentSession.value = PharmSession.guest;
      return PharmSession.guest;
    }

    final row = await guard(() => sessionRow(Backend.db, user.id));

    final application = _firstRow(row?['pharmacist_applications']);
    final profile = _firstRow(row?['pharmacist_profiles']);
    final approved = row?['role'] == 'PHARMACIST';
    final suspended = profile?['suspended'] == true;

    final stage = switch ((approved, suspended, application?['status'])) {
      (true, true, _) => PharmStage.suspended,
      (true, _, _) => PharmStage.approved,
      (_, _, 'PENDING') => PharmStage.pending,
      (_, _, 'REJECTED') => PharmStage.rejected,
      (_, _, 'CHANGES_REQUESTED') => PharmStage.changesRequested,
      _ => PharmStage.user,
    };

    // 020 · suspension_reason không cho đọc thẳng (profiles_read mở hàng cho
    // mọi người đăng nhập); chỉ chủ hồ sơ đọc được, qua hàm này.
    final suspensionReason = stage == PharmStage.suspended
        ? await guard(() => Backend.db.rpc<String?>('my_suspension_reason'))
        : null;

    final session = PharmSession(
      stage: stage,
      userId: user.id,
      fullName: (row?['full_name'] as String?) ?? '',
      email: (row?['email'] as String?) ?? user.email ?? '',
      avatarUrl: row?['avatar_url'] as String?,
      reason: stage == PharmStage.suspended
          ? suspensionReason
          : (application?['rejection_reason'] as String?),
    );
    currentSession.value = session;
    return session;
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
/// kiểu với `_resetEmail` ở account.dart. Đổi sang provider khi nào nó rẽ.
bool pharmSignupFlow = false;

/// Dọn cờ về `false`. Trước đây chỉ ba lối ra khỏi wizard đăng ký tự dọn cờ
/// (`P50SignupEmail.onBack`, link đăng nhập ở `P50SignupEmail`, và hai nhánh thành công/offline của
/// `P41Terms`) — bỏ dở wizard bằng đường nào khác (ví dụ thoát chế độ dược sĩ giữa
/// chừng) để cờ kẹt `true`. Lần sau `p38`/`p39` phục vụ luồng quên-mật-khẩu
/// thật sẽ đọc nhầm `_email` từ `signUpDraft` và gọi nhầm `verifySignUpOtp()`
/// thay vì `verifyResetCode()`, không bao giờ khớp mã (Defect A). Gọi hàm này
/// ở hai điểm KHÔNG phụ thuộc lối ra trước đó: đầu `_P37ForgotPasswordState` (điểm vào của
/// luồng quên-mật-khẩu, account.dart) và đầu `enterPharmacistMode()`
/// (mode_switch.dart, điểm vào chung cho mọi lần mở chế độ dược sĩ).
void clearPharmSignupFlow() => pharmSignupFlow = false;
