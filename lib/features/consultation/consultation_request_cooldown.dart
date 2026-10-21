/// Local UX cooldown after a confirmed cancellation or rejection. Backend rules remain
/// authoritative; this is not a server-enforced rate limit.
class ConsultationRequestCooldown {
  final Duration Function() now;
  final _until = <(String, String), Duration>{};
  final _seenRejections = <(String, String)>{};
  final _rejected = <(String, String)>{};
  ConsultationRequestCooldown(this.now);

  void cancelled(String account, String pharmacist) {
    _rejected.remove((account, pharmacist));
    _start(account, pharmacist);
  }

  void rejected(String account, String pharmacist, String session) {
    // Polling/reopening the same rejected request must not restart the clock.
    if (!_seenRejections.add((account, session))) return;
    _rejected.add((account, pharmacist));
    _start(account, pharmacist);
  }

  void _start(String account, String pharmacist) {
    _until[(account, pharmacist)] = now() + const Duration(seconds: 30);
  }

  String notice(String? account, String pharmacist) =>
      _rejected.contains((account, pharmacist))
      ? 'Dược sĩ vừa từ chối yêu cầu của bạn.'
      : 'Bạn vừa hủy yêu cầu với dược sĩ này.';

  int remaining(String? account, String pharmacist) {
    if (account == null) return 0;
    final key = (account, pharmacist);
    final until = _until[key];
    if (until == null) return 0;
    final milliseconds = (until - now()).inMilliseconds;
    if (milliseconds <= 0) {
      _until.remove(key);
      return 0;
    }
    return (milliseconds / 1000).ceil();
  }
}

final _clock = Stopwatch()..start();
final consultationRequestCooldown = ConsultationRequestCooldown(
  () => _clock.elapsed,
);
