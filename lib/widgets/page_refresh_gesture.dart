import 'dart:math' as math;
import 'package:flutter/material.dart';

class PageRefreshSlot {
  PageRefreshGestureState? current;
}

class PageRefreshTarget extends InheritedWidget {
  final PageRefreshSlot slot;
  const PageRefreshTarget({
    super.key,
    required this.slot,
    required super.child,
  });
  @override
  bool updateShouldNotify(PageRefreshTarget oldWidget) =>
      slot != oldWidget.slot;
}

/// The scrollable owns normal body drags. This fallback handles downward drags
/// starting on fixed chrome/buttons without replacing their tap gestures.
class PageRefreshGesture extends StatefulWidget {
  final Widget Function(GlobalKey<RefreshIndicatorState>, ScrollController)
  builder;
  final ScrollController? scrollController;
  const PageRefreshGesture({
    super.key,
    required this.builder,
    this.scrollController,
  });
  @override
  State<PageRefreshGesture> createState() => PageRefreshGestureState();
}

class PageRefreshGestureState extends State<PageRefreshGesture> {
  final _refreshKey = GlobalKey<RefreshIndicatorState>();
  late final _scroll = widget.scrollController ?? ScrollController();
  PageRefreshSlot? _slot;
  double _pull = 0;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final slot = context
        .dependOnInheritedWidgetOfExactType<PageRefreshTarget>()
        ?.slot;
    if (_slot != slot && _slot?.current == this) _slot!.current = null;
    _slot = slot;
    if (slot != null) slot.current = this;
  }

  @override
  void dispose() {
    if (_slot?.current == this) _slot!.current = null;
    if (widget.scrollController == null) _scroll.dispose();
    super.dispose();
  }

  void start(DragStartDetails _) => _pull = 0;
  void update(DragUpdateDetails details) {
    final delta = details.primaryDelta ?? 0;
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    if (position.pixels > position.minScrollExtent) {
      _scroll.jumpTo(
        (position.pixels - delta).clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        ),
      );
      _pull = 0;
    } else {
      _pull = math.max(0, _pull + delta);
    }
  }

  void end(DragEndDetails _) {
    if (_pull >= 80 &&
        _scroll.hasClients &&
        _scroll.position.pixels <= _scroll.position.minScrollExtent) {
      _refreshKey.currentState?.show();
    }
    _pull = 0;
  }

  void cancel() => _pull = 0;
  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.translucent,
    onVerticalDragStart: start,
    onVerticalDragUpdate: update,
    onVerticalDragEnd: end,
    onVerticalDragCancel: cancel,
    child: widget.builder(_refreshKey, _scroll),
  );
}
