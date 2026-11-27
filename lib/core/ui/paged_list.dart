import 'package:flutter/material.dart';

/// The visible list and its continuation share a single scroll viewport.
class PagedSliverList extends StatelessWidget {
  const PagedSliverList({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.footer,
  });

  static const pageSize = 24;

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final Widget? footer;

  @override
  Widget build(BuildContext context) => SliverMainAxisGroup(
    slivers: [
      SliverList.builder(itemCount: itemCount, itemBuilder: itemBuilder),
      if (footer case final child?) SliverToBoxAdapter(child: child),
    ],
  );
}

/// Handles prefetch and the manual fallback in an existing scroll viewport.
class PageContinuation extends StatefulWidget {
  const PageContinuation({
    super.key,
    required this.hasMore,
    required this.loading,
    required this.onLoad,
    this.error,
    this.endLabel = 'Đã tải hết danh sách.',
  });

  static const prefetchDistance = 250.0;

  final bool hasMore;
  final bool loading;
  final Future<void> Function() onLoad;
  final String? error;
  final String? endLabel;

  @override
  State<PageContinuation> createState() => _PageContinuationState();
}

class _PageContinuationState extends State<PageContinuation> {
  ScrollPosition? _position;
  double? _lastPixels;
  bool _scheduled = false;
  bool _requestInFlight = false;
  String? _unexpectedError;

  String? get _error => widget.error ?? _unexpectedError;

  bool get _canLoad =>
      !widget.loading &&
      !_requestInFlight &&
      (widget.hasMore || _error != null);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final position = Scrollable.maybeOf(context)?.position;
    if (identical(position, _position)) return;
    _position?.removeListener(_onScroll);
    _position = position;
    _lastPixels = position?.hasPixels == true ? position!.pixels : null;
    position?.addListener(_onScroll);
  }

  void _onScroll() {
    final position = _position!;
    final previous = _lastPixels;
    _lastPixels = position.pixels;
    if (previous == null ||
        position.pixels <= previous ||
        !position.hasContentDimensions ||
        position.extentAfter > PageContinuation.prefetchDistance ||
        !_canLoad ||
        _error != null ||
        _scheduled) {
      return;
    }
    _scheduled = true;
    // A ScrollPosition can notify during layout. Let the parent update after it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (mounted &&
          identical(position, _position) &&
          _canLoad &&
          _error == null &&
          position.extentAfter <= PageContinuation.prefetchDistance) {
        _load();
      }
    });
  }

  Future<void> _load() async {
    if (!_canLoad) return;
    setState(() {
      _requestInFlight = true;
      _unexpectedError = null;
    });
    try {
      // The page owner supplies the error message and keeps its cursor for retry.
      await widget.onLoad();
    } catch (_) {
      if (mounted && widget.error == null) {
        _unexpectedError = 'Chưa tải được trang tiếp theo.';
      }
    } finally {
      if (mounted) setState(() => _requestInFlight = false);
    }
  }

  @override
  void dispose() {
    _position?.removeListener(_onScroll);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.loading || _requestInFlight) {
      return const Padding(
        padding: EdgeInsets.all(12),
        child: Center(
          child: CircularProgressIndicator(semanticsLabel: 'Đang tải thêm'),
        ),
      );
    }
    final error = _error;
    if (!widget.hasMore && error == null) {
      final label = widget.endLabel;
      return label == null
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Text(label, textAlign: TextAlign.center),
            );
    }
    return Column(
      children: [
        if (error != null)
          Semantics(
            liveRegion: true,
            child: Text(error, textAlign: TextAlign.center),
          ),
        TextButton(
          onPressed: _load,
          child: Text(error == null ? 'Tải thêm' : 'Thử lại'),
        ),
      ],
    );
  }
}
