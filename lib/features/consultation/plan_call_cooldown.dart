/// DFOI-376 · Chống bấm liên tục: mỗi tài khoản chỉ gửi một yêu cầu ghép nhanh mới mỗi 15 giây (đồng hồ bắt đầu
/// khi yêu cầu được tạo, kể cả gửi thẳng một dược sĩ). Máy chủ cũng chặn (429 "too many requests") — đây là phần
/// hiển thị đếm ngược, không phải lớp bảo vệ.
class PlanCallCooldown {
  static const length = Duration(seconds: 15);
  final Duration Function() now;
  final _until = <String, Duration>{};
  PlanCallCooldown(this.now);

  /// Một yêu cầu MỚI vừa được tạo (không tính yêu cầu đang chờ được trả lại), hoặc máy chủ trả 429.
  void start(String? account) {
    if (account == null) return;
    _until[account] = now() + length;
  }

  /// Số giây còn phải chờ (làm tròn lên), 0 = gửi được.
  int remaining(String? account) {
    if (account == null) return 0;
    final until = _until[account];
    if (until == null) return 0;
    final ms = (until - now()).inMilliseconds;
    if (ms <= 0) {
      _until.remove(account);
      return 0;
    }
    return (ms / 1000).ceil();
  }
}

final _clock = Stopwatch()..start();
final planCallCooldown = PlanCallCooldown(() => _clock.elapsed);
