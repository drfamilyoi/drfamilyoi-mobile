/// DFOI-376 · Chống bấm liên tục: huỷ một yêu cầu dùng lượt thì 30 giây sau mới gửi được yêu cầu mới (Huy, 12/11:
/// đồng hồ bắt đầu khi HUỶ, không phải khi gửi; ghép nhanh lẫn gửi thẳng một dược sĩ). Máy chủ cũng chặn (429
/// "too many requests") — đây là phần hiển thị đếm ngược, không phải lớp bảo vệ.
class PlanCallCooldown {
  static const length = Duration(seconds: 30);
  final Duration Function() now;
  final _until = <String, Duration>{};
  PlanCallCooldown(this.now);

  /// Vừa huỷ được một yêu cầu đang chờ, hoặc máy chủ trả 429.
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
