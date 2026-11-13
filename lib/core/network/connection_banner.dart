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

  /// A short interruption should not make the global banner flash.
  static const showLossAfter = Duration(seconds: 2);

  /// Keep the warning steady until the reported recovery has had time to settle.
  static const settleFor = Duration(seconds: 4);

  @override
  State<ConnectionBanner> createState() => _ConnectionBannerState();
}

class _ConnectionBannerState extends State<ConnectionBanner> {
  late final StreamSubscription<InternetConnectionStatus> _statusSubscription;
  late final StreamSubscription<Object?> _failureSubscription;
  late final StreamSubscription<Object?> _successSubscription;
  bool _offline = false;
  bool _connectionKnown = false;
  bool _showInternetWarning = false;
  bool _serverFailed = false;
  // Máy chủ (theo host) đang lỗi, kể cả khi banner đỏ 8 giây đã ẩn; mỗi host chờ [settleFor] không lỗi mới hết.
  final _down = <Object?>{};
  final _pendingFailures = <Object?, Timer>{};
  final _settling = <Object?, Timer>{};
  // Banner xanh: null = không hiện; true = Internet trở lại; false = máy chủ trả lời lại.
  bool? _restored;
  Timer? _internetTimer, _noticeTimer, _restoredTimer;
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
      _pendingFailures.remove(host)?.cancel();
      if (_offline || !_down.contains(host) || _settling.containsKey(host)) {
        return;
      }
      _settling[host] = Timer(ConnectionBanner.settleFor, () {
        _settling.remove(host);
        if (!mounted || _offline || !_down.remove(host) || _down.isNotEmpty) {
          return;
        }
        _noticeTimer?.cancel();
        setState(() => _serverFailed = false);
        if (!_showInternetWarning) _showRestored(false);
      });
    });
    _failureSubscription = widget.serverFailures.listen((host) {
      if (_offline) return;
      _settling.remove(host)?.cancel();
      if (_down.contains(host)) {
        _showServerWarning();
        return;
      }
      _pendingFailures.putIfAbsent(host, () {
        return Timer(ConnectionBanner.showLossAfter, () {
          _pendingFailures.remove(host);
          if (!mounted || _offline) return;
          _down.add(host);
          _showServerWarning();
        });
      });
    });
  }

  void _showServerWarning() {
    _hideRestored();
    setState(() => _serverFailed = true);
    _noticeTimer?.cancel();
    _noticeTimer = Timer(const Duration(seconds: 8), () {
      setState(() => _serverFailed = false);
    });
  }

  void _updateStatus(InternetConnectionStatus status) {
    final offline = status == InternetConnectionStatus.disconnected;
    if (_connectionKnown && _offline == offline) return;
    _internetTimer?.cancel();
    setState(() {
      _connectionKnown = true;
      _offline = offline;
    });
    if (offline && !_showInternetWarning) {
      _internetTimer = Timer(ConnectionBanner.showLossAfter, () {
        if (!mounted || !_offline) return;
        _noticeTimer?.cancel();
        _clearDown();
        _hideRestored();
        setState(() {
          _showInternetWarning = true;
          _serverFailed = false;
        });
      });
    } else if (!offline && _showInternetWarning) {
      _internetTimer = Timer(ConnectionBanner.settleFor, () {
        if (!mounted || _offline) return;
        setState(() => _showInternetWarning = false);
        if (_down.isEmpty && _pendingFailures.isEmpty) _showRestored(true);
      });
    }
  }

  void _clearDown() {
    for (final timer in _pendingFailures.values) {
      timer.cancel();
    }
    _pendingFailures.clear();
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
    _internetTimer?.cancel();
    _noticeTimer?.cancel();
    _restoredTimer?.cancel();
    _clearDown();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final problem = _showInternetWarning || _serverFailed;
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
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        restored ? Icons.wifi : Icons.cloud_done,
                        color: Colors.white,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          restored
                              ? 'Đã kết nối lại Internet.'
                              : 'Đã kết nối lại máy chủ.',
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
                        _showInternetWarning ? Icons.wifi_off : Icons.cloud_off,
                        color: Colors.white,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _showInternetWarning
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
