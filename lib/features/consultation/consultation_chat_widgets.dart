import 'package:flutter/material.dart';
import '../../prototype/design.dart';
import 'consultation_chat_controller.dart';

/// Role-neutral shared TEXT row for teammate chat integration.
class ConsultationMessageBubble extends StatelessWidget {
  final ConsultationChatItem item;
  final bool own;
  final VoidCallback onRetry;
  const ConsultationMessageBubble({
    super.key,
    required this.item,
    required this.own,
    required this.onRetry,
  });
  @override
  Widget build(BuildContext context) => Align(
    alignment: own ? Alignment.centerRight : Alignment.centerLeft,
    child: Container(
      key: ValueKey('message-${item.id}'),
      constraints: BoxConstraints(
        maxWidth: MediaQuery.sizeOf(context).width * .82,
      ),
      margin: const EdgeInsets.symmetric(vertical: 5),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: own ? T.green.withValues(alpha: .10) : Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SelectableText(item.content),
          if (item.message != null)
            Text(
              item.message!.createdAt.toLocal().toString().substring(0, 16),
              style: const TextStyle(fontSize: 11),
            ),
          if (own)
            Text(switch (item.delivery) {
              ConsultationDelivery.sending => 'Đang gửi…',
              ConsultationDelivery.saved => 'Đã lưu',
              ConsultationDelivery.failed => 'Chưa xác nhận gửi',
            }, style: const TextStyle(fontSize: 12)),
          if (item.delivery == ConsultationDelivery.failed) ...[
            Text(
              item.failure?.code == 4001
                  ? 'Tin nhắn không hợp lệ.'
                  : item.failure?.message ?? 'Kiểm tra kết nối.',
            ),
            if (item.failure?.code != 4014)
              TextButton(
                onPressed: onRetry,
                child: const Text('Gửi lại cùng tin nhắn'),
              ),
          ],
        ],
      ),
    ),
  );
}
