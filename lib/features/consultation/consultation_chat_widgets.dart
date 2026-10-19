import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../prototype/design.dart';
import 'consultation_chat_controller.dart';

String consultationTime(DateTime value) {
  final local = value.toLocal();
  return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
}

DateTime consultationDay(DateTime value) {
  final local = value.toLocal();
  return DateTime(local.year, local.month, local.day);
}

String consultationDateLabel(DateTime value, DateTime now) {
  final day = consultationDay(value), today = consultationDay(now);
  if (day == today) return 'Hôm nay';
  if (day == DateTime(today.year, today.month, today.day - 1)) return 'Hôm qua';
  return '${day.day.toString().padLeft(2, '0')}/${day.month.toString().padLeft(2, '0')}';
}

/// Shared TEXT row. A check acknowledges server persistence, never delivery/read.
class ConsultationMessageBubble extends StatelessWidget {
  final ConsultationChatItem item;
  final bool own;
  final VoidCallback onRetry;
  final bool canRetry;
  const ConsultationMessageBubble({
    super.key,
    required this.item,
    required this.own,
    required this.onRetry,
    this.canRetry = true,
  });
  @override
  Widget build(BuildContext context) {
    final failed = own && item.delivery == ConsultationDelivery.failed;
    final foreground = own && !failed ? Colors.white : T.ink;
    final retryable =
        failed &&
        canRetry &&
        item.failure?.code != 4014 &&
        item.failure?.code != 4013;
    return Align(
      alignment: own ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        key: ValueKey('message-${item.id}'),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * .82,
        ),
        margin: const EdgeInsets.symmetric(vertical: 5),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: failed
              ? Colors.white
              : own
              ? T.green
              : T.surface,
          border: failed ? Border.all(color: T.red) : null,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            SelectableText(item.content, style: serif(16, color: foreground)),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (item.message != null)
                  Text(
                    consultationTime(item.message!.createdAt),
                    style: serif(11, color: foreground),
                  ),
                if (own && !failed) ...[
                  const SizedBox(width: 6),
                  Semantics(
                    label: item.delivery == ConsultationDelivery.sending
                        ? 'Đang gửi'
                        : 'Máy chủ đã nhận tin nhắn',
                    child: PhosphorIcon(
                      item.delivery == ConsultationDelivery.sending
                          ? PhosphorIconsDuotone.clock
                          : PhosphorIconsDuotone.check,
                      size: 16,
                      color: foreground,
                    ),
                  ),
                ],
              ],
            ),
            if (failed) ...[
              const SizedBox(height: 4),
              Text(switch (item.failure?.code) {
                4014 => 'Tin nhắn này bị trùng mã và không thể gửi lại.',
                4013 => 'Phiên tư vấn không còn nhận tin nhắn mới.',
                4001 => 'Tin nhắn không hợp lệ.',
                _ => 'Chưa xác nhận được tin nhắn. Kiểm tra kết nối.',
              }, style: serif(12, color: T.red)),
              if (retryable)
                TextButton(
                  onPressed: onRetry,
                  style: TextButton.styleFrom(foregroundColor: T.red),
                  child: const Text('Chạm để gửi lại'),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
