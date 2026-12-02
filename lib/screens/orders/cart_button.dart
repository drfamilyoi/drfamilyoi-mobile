import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../features/orders/cart.dart';
import '../../prototype/design.dart' show T;

class CartButton extends StatelessWidget {
  const CartButton({super.key, this.label, this.onReturn});

  final String? label;
  final VoidCallback? onReturn;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<List<CartLine>>(
    valueListenable: cart,
    builder: (context, lines, _) {
      final quantity = lines.fold(0, (sum, line) => sum + line.quantity);
      final tooltip = quantity == 0
          ? 'Giỏ thuốc'
          : 'Giỏ thuốc ($quantity đơn vị)';
      final icon = Badge.count(
        count: quantity,
        isLabelVisible: quantity > 0,
        backgroundColor: label == null ? T.green : T.ink,
        child: const Icon(PhosphorIconsRegular.shoppingCart, size: 22),
      );
      Future<void> openCart() async {
        await Navigator.of(context).pushNamed('s65');
        if (context.mounted) onReturn?.call();
      }

      if (label case final text?) {
        return Tooltip(
          message: tooltip,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size(48, 50)),
            onPressed: openCart,
            icon: icon,
            label: Text(text),
          ),
        );
      }
      return IconButton(
        tooltip: tooltip,
        style: IconButton.styleFrom(
          foregroundColor: T.green,
          backgroundColor: T.shell,
          minimumSize: const Size.square(48),
          side: const BorderSide(color: T.n200),
        ),
        onPressed: openCart,
        icon: icon,
      );
    },
  );
}
