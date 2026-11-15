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
    this.failureTitle = 'Không tải được nội dung',
    this.onRetry,
    this.retryKey,
    this.retrying = false,
  });

  final String message;
  final String failureTitle;
  final FutureOr<void> Function()? onRetry;
  final Key? retryKey;
  final bool retrying;

  @override
  State<ConnectionRetry> createState() => _ConnectionRetryState();
}

class _ConnectionRetryState extends State<ConnectionRetry> {
  bool _checking = false;

  Future<void> _retry() async {
    if (_checking || widget.retrying) return;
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
    final busy = _checking || widget.retrying;
    final theme = Theme.of(context);

    return Semantics(
      key: const ValueKey('connection-retry'),
      liveRegion: true,
      child: Align(
        alignment: Alignment.center,
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            child: Material(
              color: theme.colorScheme.surfaceContainerLow,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: theme.colorScheme.outlineVariant),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ExcludeSemantics(
                      child: Icon(
                        offline ? Icons.wifi_off : Icons.cloud_off_outlined,
                        color: theme.colorScheme.primary,
                        size: 32,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Semantics(
                      header: true,
                      child: Text(
                        offline ? 'Mất kết nối' : widget.failureTitle,
                        style: theme.textTheme.titleMedium,
                        textAlign: TextAlign.center,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(widget.message, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    Center(
                      child: OutlinedButton.icon(
                        key: widget.retryKey,
                        onPressed: busy ? null : _retry,
                        icon: busy
                            ? const SizedBox.square(
                                dimension: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.refresh, size: 18),
                        label: Text(busy ? 'Đang kết nối…' : 'Thử lại'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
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
  bool _viewingContentOffline = false;

  @override
  Widget build(BuildContext context) {
    final connection = PageConnection.of(context);
    final offline = connection?.offline == true;
    final checking = connection != null && connection.offline == null;
    if ((!offline && !checking) || !widget.requiresConnection) _opened = true;
    if (!offline) _viewingContentOffline = false;
    final showFallback = !_opened || (offline && !_viewingContentOffline);

    return Stack(
      fit: StackFit.expand,
      children: [
        if (_opened)
          Visibility(
            visible: !showFallback,
            maintainState: true,
            child: widget.child,
          ),
        if (showFallback)
          Scaffold(
            appBar:
                widget.title != null ||
                    (ModalRoute.of(context)?.impliesAppBarDismissal ?? false)
                ? AppBar(
                    title: widget.title == null ? null : Text(widget.title!),
                  )
                : null,
            body: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (checking)
                        const Padding(
                          padding: EdgeInsets.all(24),
                          child: Text('Đang kiểm tra kết nối…'),
                        )
                      else
                        ConnectionRetry(message: widget.offlineMessage),
                      if (_opened && offline)
                        TextButton(
                          onPressed: () =>
                              setState(() => _viewingContentOffline = true),
                          child: const Text('Tiếp tục ngoại tuyến'),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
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
