// Defect A · `pharmSignupFlow` phải không bao giờ kẹt `true` khi luồng
// quên-mật-khẩu (p37 → p38 → p39) có thể chạy sau đó. `clearPharmSignupFlow()`
// là seam duy nhất cả hai điểm vào không phụ thuộc lối ra trước đó gọi tới:
// `_P37ForgotPasswordState.initState()` (account.dart) và `enterPharmacistMode()`
// (mode_switch.dart). Test này chứng minh chính hàm đó dọn cờ đúng, mà không
// cần dựng widget P37ForgotPassword hay cả `PharmacistApp`.
import 'package:flutter_test/flutter_test.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/session.dart';

void main() {
  test(
      'clearPharmSignupFlow() dọn cờ còn kẹt true từ một wizard đăng ký bỏ dở',
      () {
    // Mô phỏng đúng kịch bản lỗi: p50 bật cờ rồi người dùng rời đi bằng một
    // đường không tự dọn cờ.
    pharmSignupFlow = true;

    clearPharmSignupFlow();

    expect(pharmSignupFlow, isFalse,
        reason:
            'cờ còn true thì p38 đọc nhầm _email từ signUpDraft và gọi nhầm '
            'verifySignUpOtp() thay vì verifyResetCode() ở luồng quên-mật-khẩu');
  });

  test('clearPharmSignupFlow() vẫn an toàn khi cờ đã là false', () {
    pharmSignupFlow = false;
    clearPharmSignupFlow();
    expect(pharmSignupFlow, isFalse);
  });
}
