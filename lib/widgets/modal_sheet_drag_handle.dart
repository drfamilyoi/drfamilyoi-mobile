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
  double _distance = 0;
  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Vuốt xuống để đóng',
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragStart: (_) => _distance = 0,
      onVerticalDragUpdate: (event) => _distance += event.delta.dy,
      onVerticalDragCancel: () => _distance = 0,
      onVerticalDragEnd: (event) {
        final dismiss = _distance >= 40 || (event.primaryVelocity ?? 0) >= 400;
        _distance = 0;
        if (dismiss) widget.onDismiss?.call();
      },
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
