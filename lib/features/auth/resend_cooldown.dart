// Đếm ngược cho nút "Gửi lại mã" — dùng chung cho S03 (app người dùng) và p38
// (chế độ dược sĩ), vì giới hạn nằm ở Supabase chứ không ở màn nào.
import 'dart:async';

import 'package:flutter/widgets.dart';

/// Supabase chỉ gửi mỗi user một mail mỗi 60s ("minimum interval per user",
/// Auth → Emails → SMTP), và đồng hồ tính từ lần gửi *đưa người dùng tới màn
/// này* — màn trước gửi mã rồi mới đẩy màn OTP. Nên đếm từ lúc vào màn, không
/// phải từ lần bấm đầu: không thì chính lần "Gửi lại mã" đầu tiên bị từ chối,
/// và một lần gửi lại bị từ chối trông y hệt một mã không bao giờ tới.
///
/// ponytail: một int và một timer tuần hoàn. Không animation, không vòng tiến
/// độ — con số đếm ngược là toàn bộ gợi ý.
mixin ResendCooldown<W extends StatefulWidget> on State<W> {
  static const cooldownSeconds = 60;

  /// Số giây còn phải chờ. `0` là gửi lại được.
  int cooldown = cooldownSeconds;
  Timer? _ticker;

  bool get canResend => cooldown <= 0;

  @override
  void initState() {
    super.initState();
    startCooldown();
  }

  /// Đếm lại từ đầu. Gọi sau mỗi lần gửi lại thành công.
  ///
  /// Không tự `setState`: lần gọi đầu nằm trong `initState`, nơi `setState`
  /// bị cấm. Gọi từ chỗ khác thì bọc `setState(startCooldown)` nếu cần vẽ lại
  /// ngay, không thì con số đổi ở nhịp một giây kế tiếp.
  void startCooldown() {
    _ticker?.cancel();
    cooldown = cooldownSeconds;
    _ticker = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => cooldown--);
      if (cooldown <= 0) t.cancel();
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }
}
