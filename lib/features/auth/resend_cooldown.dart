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

  static int? _next;

  /// Màn OTP mở kế tiếp đếm từ [seconds] thay vì 60. Dùng khi Supabase từ chối
  /// gửi mã mới vì mã trước chưa quá 60s ([resendWaitSeconds]) — mã đó vẫn
  /// dùng được, nên vẫn mở màn nhập mã, chỉ đếm nốt phần còn lại.
  ///
  /// ponytail: một biến tĩnh dùng một lần, người gọi điều hướng ngay sau đó.
  static void startNextAt(int seconds) => _next = seconds;

  /// Số giây còn phải chờ. `0` là gửi lại được.
  int cooldown = cooldownSeconds;
  Timer? _ticker;

  bool get canResend => cooldown <= 0;

  @override
  void initState() {
    super.initState();
    startCooldown(_next ?? cooldownSeconds);
    _next = null;
  }

  /// Đếm lại từ đầu. Gọi sau mỗi lần gửi lại thành công.
  ///
  /// Không tự `setState`: lần gọi đầu nằm trong `initState`, nơi `setState`
  /// bị cấm. Gọi từ chỗ khác thì bọc `setState(startCooldown)` nếu cần vẽ lại
  /// ngay, không thì con số đổi ở nhịp một giây kế tiếp.
  void startCooldown([int seconds = cooldownSeconds]) {
    _ticker?.cancel();
    cooldown = seconds;
    if (cooldown <= 0) return;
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

/// Số giây Supabase bắt chờ trước khi gửi mail kế tiếp cho cùng user, đọc từ
/// câu "For security purposes, you can only request this after 42 seconds."
/// Câu đó mà không kèm số thì 60. Lỗi khác (sai mã, mất mạng, giới hạn giờ
/// của cả project) là `null` — mấy lỗi đó phải hiện ra như lỗi.
int? resendWaitSeconds(String message) {
  final m = message.toLowerCase();
  if (!m.contains('security purposes') && !m.contains('only request this after')) {
    return null;
  }
  final n = RegExp(r'after (\d+) second').firstMatch(m);
  return n == null ? ResendCooldown.cooldownSeconds : int.parse(n.group(1)!);
}
