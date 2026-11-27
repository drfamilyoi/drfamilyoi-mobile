// DFOI-464 A2/A3 · Thẻ thuốc thay thế: cùng một widget ở S66 và đầu chat của đơn.
import 'package:flutter/material.dart';

import '../../features/orders/order_api.dart';
import '../../prototype/design.dart';
import 'medicine_product_image.dart';

class OrderSubstituteCards extends StatelessWidget {
  final Order order;
  final bool busy;
  final Map<String, String> images;
  final void Function(OrderItem line, bool accept) onAnswer;
  const OrderSubstituteCards({super.key, required this.order, required this.onAnswer, this.busy = false, this.images = const {}});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final line in order.items)
        if (line.substitute case final s?)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            // Không bấm cả thẻ: hai nút bên dưới là chỗ trả lời. Nền xanh nhạt = đang chờ bạn chọn.
            child: ShellCard(
              color: T.greenTint,
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Nhà thuốc đề nghị thay thuốc', style: serif(13, color: T.n700)),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      MedicineProductImage(url: images[s.drugId]),
                      const SizedBox(width: 10),
                      Expanded(child: Text(
                        '${line.name} → ${s.name} × ${s.quantity}',
                        style: serif(15, weight: FontWeight.w600),
                      )),
                    ],
                  ),
                  if (s.note != null) Text(s.note!, style: serif(13.5, color: T.n700)),
                  const SizedBox(height: 10),
                  PrimaryButton(
                    'Chọn thuốc này',
                    key: ValueKey('sub-accept-${line.id}'),
                    onTap: busy ? null : () => onAnswer(line, true),
                  ),
                  const SizedBox(height: 6),
                  GhostButton(
                    'Không đồng ý',
                    key: ValueKey('sub-refuse-${line.id}'),
                    onTap: busy ? null : () => onAnswer(line, false),
                  ),
                ],
              ),
            ),
          ),
    ],
  );
}
