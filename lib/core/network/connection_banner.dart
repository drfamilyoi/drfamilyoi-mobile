import 'dart:async';

import 'package:flutter/material.dart';
import 'package:internet_connection_checker/internet_connection_checker.dart';
import 'page_connection.dart';

/// Wraps the root navigator, including the nested pharmacist navigator.
class ConnectionBanner extends StatefulWidget {
  const ConnectionBanner({
    super.key,
    required this.statusChanges,
    required this.checkStatus,
    required this.serverFailures,
    this.serverSuccesses = const Stream.empty(),
    required this.child,
  });

  final Stream<InternetConnectionStatus> statusChanges;
  final Future<InternetConnectionStatus> Function() checkStatus;
  /// Mỗi sự kiện mang khoá của máy chủ (host); null = không rõ.
  final Stream<Object?> serverFailures;

  /// Máy chủ trả lời được, cùng khoá như [serverFailures]. Chỉ đúng máy chủ vừa lỗi mới tính là "kết nối lại".
  final Stream<Object?> serverSuccesses;
  final Widget child;

  /// Banner xanh "đã kết nối lại" hiện bao lâu.
  static const restoredFor = Duration(seconds: 3);

  /// Máy chủ vừa lỗi phải trả lời liền [settleFor] không lỗi lần nào mới hiện banner xanh — lúc máy chủ mới bật,
  /// request lúc được lúc không, không để banner nhảy đỏ ↔ xanh liên tục.
  static const settleFor = Duration(seconds: 3);

  @override
  State<ConnectionBanner> createState() => _ConnectionBannerState();
}

class _ConnectionBannerState extends State<ConnectionBanner> {
  late final StreamSubscription<InternetConnectionStatus> _statusSubscription;
  late final StreamSubscription<Object?> _failureSubscription;
  late final StreamSubscription<Object?> _successSubscription;
  bool _offline = false;
  bool _connectionKnown = false;
  bool _serverFailed = false;
  // Máy chủ (theo host) đang lỗi, kể cả khi banner đỏ 8 giây đã ẩn; mỗi host chờ [settleFor] không lỗi mới hết.
  final _down = <Object?>{};
  final _settling = <Object?, Timer>{};
  // Banner xanh: null = không hiện; true = Internet trở lại; false = máy chủ trả lời lại.
  bool? _restored;
  Timer? _noticeTimer, _restoredTimer;
  int _statusVersion = 0;

  @override
  void initState() {
    super.initState();
    _statusSubscription = widget.statusChanges.listen((status) {
      _statusVersion++;
      _updateStatus(status);
    });
    // The checker is shared with consultation reconnects. Its broadcast stream
    // may have emitted before this widget mounted.
    unawaited(_checkConnection());
    _successSubscription = widget.serverSuccesses.listen((host) {
      if (_offline || !_down.contains(host) || _settling.containsKey(host)) return;
      _settling[host] = Timer(ConnectionBanner.settleFor, () {
        _settling.remove(host);
        if (!mounted || _offline || !_down.remove(host) || _down.isNotEmpty) return;
        _noticeTimer?.cancel();
        setState(() => _serverFailed = false);
        _showRestored(false);
      });
    });
    _failureSubscription = widget.serverFailures.listen((host) {
      if (_offline) return;
      _down.add(host);
      _settling.remove(host)?.cancel();
      _hideRestored();
      setState(() => _serverFailed = true);
      _noticeTimer?.cancel();
      _noticeTimer = Timer(const Duration(seconds: 8), () {
        setState(() => _serverFailed = false);
      });
    });
  }

  void _updateStatus(InternetConnectionStatus status) {
    final offline = status == InternetConnectionStatus.disconnected;
    if (_connectionKnown && _offline == offline) return;
    final reconnected = _connectionKnown && _offline && !offline;
    _noticeTimer?.cancel();
    setState(() {
      _connectionKnown = true;
      _offline = offline;
      _serverFailed = false;
    });
    if (offline) {
      _hideRestored();
    } else if (reconnected) {
      _clearDown();
      _showRestored(true);
    }
  }

  void _clearDown() {
    for (final t in _settling.values) {
      t.cancel();
    }
    _settling.clear();
    _down.clear();
  }

  void _showRestored(bool internet) {
    _restoredTimer?.cancel();
    setState(() => _restored = internet);
    _restoredTimer = Timer(ConnectionBanner.restoredFor, () {
      if (mounted) setState(() => _restored = null);
    });
  }

  void _hideRestored() {
    _restoredTimer?.cancel();
    if (_restored != null) setState(() => _restored = null);
  }

  Future<bool> _checkConnection() async {
    final version = ++_statusVersion;
    try {
      final status = await widget.checkStatus();
      if (mounted && version == _statusVersion) _updateStatus(status);
    } catch (_) {
      if (mounted && version == _statusVersion && !_connectionKnown) {
        _updateStatus(InternetConnectionStatus.disconnected);
      }
      return false;
    }
    return mounted && _connectionKnown && !_offline;
  }

  @override
  void dispose() {
    _statusSubscription.cancel();
    _failureSubscription.cancel();
    _successSubscription.cancel();
    _noticeTimer?.cancel();
    _restoredTimer?.cancel();
    _clearDown();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final problem = _offline || _serverFailed;
    final restored = !problem ? _restored : null;
    final visible = problem || restored != null;
    return Column(
      children: [
        if (restored != null)
          Material(
            key: const ValueKey('connection-restored'),
            color: const Color(0xFF2E6B2E),
            child: SafeArea(
              bottom: false,
              child: Semantics(
                liveRegion: true,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Row(
                    children: [
                      Icon(restored ? Icons.wifi : Icons.cloud_done, color: Colors.white, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          restored ? 'Đã kết nối lại Internet.' : 'Đã kết nối lại máy chủ.',
                          style: const TextStyle(color: Colors.white, fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          )
        else if (problem)
          Material(
            color: const Color(0xFFA61B1B),
            child: SafeArea(
              bottom: false,
              child: Semantics(
                liveRegion: true,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _offline ? Icons.wifi_off : Icons.cloud_off,
                        color: Colors.white,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _offline
                              ? 'Mất kết nối Internet. Kiểm tra Wi-Fi hoặc dữ liệu di động.'
                              : 'Không thể kết nối đến máy chủ. Vui lòng thử lại.',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          )
        else
          const SizedBox.shrink(),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final media = MediaQuery.of(context);
              return MediaQuery(
                data: visible
                    ? media
                          .removePadding(removeTop: true)
                          .copyWith(size: constraints.biggest)
                    : media,
                child: PageConnection(
                  offline: _connectionKnown ? _offline : null,
                  check: _checkConnection,
                  child: widget.child,
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
