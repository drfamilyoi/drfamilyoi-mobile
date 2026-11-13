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
    required this.child,
  });

  final Stream<InternetConnectionStatus> statusChanges;
  final Future<InternetConnectionStatus> Function() checkStatus;
  final Stream<void> serverFailures;
  final Widget child;

  @override
  State<ConnectionBanner> createState() => _ConnectionBannerState();
}

class _ConnectionBannerState extends State<ConnectionBanner> {
  late final StreamSubscription<InternetConnectionStatus> _statusSubscription;
  late final StreamSubscription<void> _failureSubscription;
  bool _offline = false;
  bool _connectionKnown = false;
  bool _serverFailed = false;
  Timer? _noticeTimer;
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
    _failureSubscription = widget.serverFailures.listen((_) {
      if (_offline) return;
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
    _noticeTimer?.cancel();
    setState(() {
      _connectionKnown = true;
      _offline = offline;
      _serverFailed = false;
    });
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
    _noticeTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final visible = _offline || _serverFailed;
    return Column(
      children: [
        if (visible)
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
