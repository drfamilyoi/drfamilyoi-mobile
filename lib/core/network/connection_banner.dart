import 'dart:async';

import 'package:flutter/material.dart';
import 'package:internet_connection_checker/internet_connection_checker.dart';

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
  bool _serverFailed = false;
  Timer? _noticeTimer;

  @override
  void initState() {
    super.initState();
    var receivedStatus = false;
    _statusSubscription = widget.statusChanges.listen((status) {
      receivedStatus = true;
      _updateStatus(status);
    });
    // The checker is shared with consultation reconnects. Its broadcast stream
    // may have emitted before this widget mounted.
    unawaited(
      widget.checkStatus().then((status) {
        if (mounted && !receivedStatus) _updateStatus(status);
      }),
    );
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
    if (_offline == offline) return;
    _noticeTimer?.cancel();
    setState(() {
      _offline = offline;
      _serverFailed = false;
    });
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
            color: const Color(0xFFFFE8BC),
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
                        color: const Color(0xFF573900),
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _offline
                              ? 'Mất kết nối Internet. Kiểm tra Wi-Fi hoặc dữ liệu di động.'
                              : 'Không thể kết nối đến máy chủ. Vui lòng thử lại.',
                          style: const TextStyle(
                            color: Color(0xFF573900),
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
                child: widget.child,
              );
            },
          ),
        ),
      ],
    );
  }
}
