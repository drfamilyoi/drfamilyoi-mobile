import 'package:flutter/material.dart';

/// A generous drag target whose owner can block dismissal during a write.
class ModalSheetDragHandle extends StatefulWidget {
  final VoidCallback? onDismiss;
  final Color color;
  const ModalSheetDragHandle({
    super.key,
    required this.onDismiss,
    required this.color,
  });
  @override
  State<ModalSheetDragHandle> createState() => _HandleState();
}

class _HandleState extends State<ModalSheetDragHandle> {
  double _distance = 0, _height = 1;
  BottomSheet? _sheet;

  void _start(DragStartDetails details) {
    _distance = 0;
    _sheet = null;
    if (widget.onDismiss == null) return;
    context.visitAncestorElements((element) {
      if (element.widget case final BottomSheet sheet) {
        _sheet = sheet;
        final box = element.findRenderObject();
        if (box is RenderBox && box.hasSize) _height = box.size.height;
        return false;
      }
      return true;
    });
    _sheet?.animationController?.stop();
    // Use the route's linear drag phase so the entire sheet follows the finger.
    _sheet?.onDragStart?.call(details);
  }

  void _update(DragUpdateDetails details) {
    if (widget.onDismiss == null) return;
    _distance = (_distance + details.delta.dy).clamp(0, double.infinity);
    final animation = _sheet?.animationController;
    if (animation != null && _height > 0) {
      animation.value = (animation.value - details.delta.dy / _height).clamp(
        0,
        1,
      );
    }
  }

  void _end(DragEndDetails details, {bool cancelled = false}) {
    final dismiss =
        !cancelled &&
        widget.onDismiss != null &&
        (_distance >= (_sheet == null ? 40 : _height * .25) ||
            (details.primaryVelocity ?? 0) >= 600);
    _distance = 0;
    // Resume the route's easing from the current finger position, without a jump.
    _sheet?.onDragEnd?.call(details, isClosing: dismiss);
    if (dismiss) {
      widget.onDismiss?.call();
    } else {
      _sheet?.animationController?.forward();
    }
    _sheet = null;
  }

  @override
  void didUpdateWidget(ModalSheetDragHandle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.onDismiss != null && widget.onDismiss == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.onDismiss == null) {
          _end(DragEndDetails(), cancelled: true);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Vuốt xuống để đóng',
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragStart: _start,
      onVerticalDragUpdate: _update,
      onVerticalDragCancel: () => _end(DragEndDetails(), cancelled: true),
      onVerticalDragEnd: _end,
      child: SizedBox(
        width: double.infinity,
        height: 40,
        child: Center(
          child: Container(
            width: 36,
            height: 4,
            decoration: BoxDecoration(
              color: widget.color,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        ),
      ),
    ),
  );
}
