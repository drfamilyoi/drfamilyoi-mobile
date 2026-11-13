import 'dart:async';

import 'package:flutter/material.dart';

/// Device connection state shared by the app's navigators and their pages.
class PageConnection extends InheritedWidget {
  const PageConnection({
    super.key,
    required this.offline,
    required this.check,
    required super.child,
  });

  final bool? offline;
  final Future<bool> Function() check;

  static PageConnection? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PageConnection>();

  @override
  bool updateShouldNotify(PageConnection oldWidget) =>
      offline != oldWidget.offline;
}

/// Screen content for an unavailable load. Retry never runs the original action
/// while the device is known to be offline.
class ConnectionRetry extends StatefulWidget {
  const ConnectionRetry({
    super.key,
    required this.message,
    this.onRetry,
    this.compact = false,
  });

  final String message;
  final FutureOr<void> Function()? onRetry;
  final bool compact;

  @override
  State<ConnectionRetry> createState() => _ConnectionRetryState();
}

class _ConnectionRetryState extends State<ConnectionRetry> {
  bool _checking = false;

  Future<void> _retry() async {
    if (_checking) return;
    final connection = PageConnection.of(context);
    setState(() => _checking = true);
    try {
      if (connection?.offline == true && !await connection!.check()) return;
      if (mounted) await widget.onRetry?.call();
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final offline = PageConnection.of(context)?.offline == true;
    final retry = OutlinedButton(
      onPressed: _checking ? null : _retry,
      child: Text(_checking ? 'Đang kiểm tra…' : 'Thử lại'),
    );
    final heading = Text(
      'Mất kết nối',
      style: Theme.of(context).textTheme.titleSmall,
    );
    if (widget.compact) {
      return Material(
        key: const ValueKey('page-offline-notice'),
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              const Icon(Icons.wifi_off, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [heading, Text(widget.message)],
                ),
              ),
              const SizedBox(width: 8),
              retry,
            ],
          ),
        ),
      );
    }

    return Padding(
      key: const ValueKey('connection-retry'),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(offline ? Icons.wifi_off : Icons.cloud_off_outlined, size: 36),
          const SizedBox(height: 12),
          if (offline) ...[heading, const SizedBox(height: 8)],
          Text(widget.message, textAlign: TextAlign.center),
          if (offline) ...[
            const SizedBox(height: 8),
            const Text(
              'Kiểm tra Wi-Fi hoặc dữ liệu di động.',
              textAlign: TextAlign.center,
            ),
          ],
          const SizedBox(height: 12),
          retry,
        ],
      ),
    );
  }
}

/// A page can open with an offline fallback, then mount its real content on
/// reconnect. Once mounted, its data, draft fields and scroll position survive
/// subsequent connection changes.
class ConnectedPage extends StatefulWidget {
  const ConnectedPage({
    super.key,
    required this.child,
    this.requiresConnection = false,
    this.title,
    this.offlineMessage =
        'Các thao tác cần Internet sẽ khả dụng khi có kết nối.',
  });

  final Widget child;
  final bool requiresConnection;
  final String? title;
  final String offlineMessage;

  @override
  State<ConnectedPage> createState() => _ConnectedPageState();
}

class _ConnectedPageState extends State<ConnectedPage> {
  bool _opened = false;

  @override
  Widget build(BuildContext context) {
    final connection = PageConnection.of(context);
    final offline = connection?.offline == true;
    final checking = connection != null && connection.offline == null;
    if ((!offline && !checking) || !widget.requiresConnection) _opened = true;
    if (!_opened) {
      return Scaffold(
        appBar: AppBar(
          title: widget.title == null ? null : Text(widget.title!),
        ),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              child: checking
                  ? const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('Đang kiểm tra kết nối…'),
                    )
                  : ConnectionRetry(message: widget.offlineMessage),
            ),
          ),
        ),
      );
    }

    return Column(
      children: [
        if (offline)
          ConnectionRetry(message: widget.offlineMessage, compact: true)
        else
          const SizedBox.shrink(),
        Expanded(child: widget.child),
      ],
    );
  }
}

/// For pages pushed directly, outside the named route tables.
class ConnectedMaterialPageRoute<T> extends MaterialPageRoute<T> {
  ConnectedMaterialPageRoute({
    required WidgetBuilder builder,
    bool requiresConnection = false,
    String? title,
    String offlineMessage =
        'Các thao tác cần Internet sẽ khả dụng khi có kết nối.',
    super.settings,
  }) : super(
         builder: (context) => ConnectedPage(
           requiresConnection: requiresConnection,
           title: title,
           offlineMessage: offlineMessage,
           child: Builder(builder: builder),
         ),
       );
}
