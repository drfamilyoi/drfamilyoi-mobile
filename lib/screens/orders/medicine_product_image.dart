import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../prototype/design.dart';

class MedicineProductImage extends StatelessWidget {
  const MedicineProductImage({
    super.key,
    required this.url,
    this.size = 48,
    this.backgroundColor = T.surface,
  });

  final String? url;
  final double size;
  final Color backgroundColor;

  @override
  Widget build(BuildContext context) {
    final uri = Uri.tryParse(url?.trim() ?? '');
    final fallback = Icon(
      PhosphorIconsRegular.pill,
      size: (size * .42).clamp(20.0, 52.0).toDouble(),
      color: T.n700,
    );
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(T.smallRadius),
          child: ColoredBox(
            color: backgroundColor,
            child: uri != null && uri.scheme == 'https' && uri.host.isNotEmpty
                ? Image.network(
                    uri.toString(),
                    fit: BoxFit.contain,
                    cacheWidth: (size * MediaQuery.devicePixelRatioOf(context))
                        .round(),
                    frameBuilder: (_, child, frame, synchronous) =>
                        frame != null || synchronous ? child : fallback,
                    errorBuilder: (_, _, _) => fallback,
                  )
                : fallback,
          ),
        ),
      ),
    );
  }
}
