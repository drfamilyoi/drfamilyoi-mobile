import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../prototype/design.dart';
import 'consultation_attachments.dart';
import 'consultation_chat_controller.dart';

/// Ô soạn tin chung của hai phía (DFOI-335): tệp đã chọn ở trên, nút kẹp giấy bên trái ô chữ.
class ConsultationComposerAttachments extends StatelessWidget {
  final ConsultationChatController controller;
  final bool enabled;
  const ConsultationComposerAttachments({
    super.key,
    required this.controller,
    required this.enabled,
  });
  @override
  Widget build(BuildContext context) => AttachButton(
    onPressed:
        enabled &&
            controller.canCompose &&
            controller.draftFiles.length < maxAttachmentFiles
        ? () async {
            final files = await pickConsultationAttachments(
              context,
              already: controller.draftFiles.length,
            );
            if (files.isNotEmpty) controller.addFiles(files);
          }
        : null,
  );
}

/// Door on the right, arrow pointing out to the left.
class ConsultationExitIcon extends StatelessWidget {
  final Color? color;
  const ConsultationExitIcon({super.key, this.color});
  @override
  Widget build(BuildContext context) => Transform.flip(
    flipX: true,
    child: PhosphorIcon(PhosphorIconsBold.signOut, size: 20, color: color),
  );
}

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
        item.failure?.code != 4013 &&
        item.failure?.code != 4015;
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
            if (item.attachments.isNotEmpty)
              AttachmentGallery(
                attachments: item.attachments,
                foreground: foreground,
              )
            else if (item.files.isNotEmpty)
              // Chưa lưu: ảnh/video xem từ tệp trên máy, cùng ô vuông như khi đã lưu.
              LocalAttachmentPreview(files: item.files),
            if ((item.attachments.isNotEmpty || item.files.isNotEmpty) &&
                item.content.isNotEmpty)
              const SizedBox(height: 6),
            if (item.content.isNotEmpty)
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
                    container: true,
                    excludeSemantics: true,
                    label: item.delivery == ConsultationDelivery.sending
                        ? 'Đang gửi'
                        : 'Máy chủ đã nhận tin nhắn',
                    child: item.delivery == ConsultationDelivery.sending
                        ? _SendingClock(
                            key: ValueKey('sending-clock-${item.id}'),
                            color: foreground,
                          )
                        : PhosphorIcon(
                            PhosphorIconsDuotone.check,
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
                4015 => 'Tệp đính kèm không hợp lệ hoặc đã được gửi.',
                4301 => 'Chưa tải được tệp lên. Kiểm tra kết nối.',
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

class _SendingClock extends StatefulWidget {
  final Color color;
  const _SendingClock({super.key, required this.color});
  @override
  State<_SendingClock> createState() => _SendingClockState();
}

class _SendingClockState extends State<_SendingClock>
    with SingleTickerProviderStateMixin {
  late final _rotation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 4000),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _rotation.stop();
      _rotation.value = 0;
    } else if (!_rotation.isAnimating) {
      _rotation.repeat();
    }
  }

  @override
  void dispose() {
    _rotation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _rotation,
    builder: (context, _) {
      final frame = (_rotation.value * 4).floor().clamp(0, 3);
      final hour = const [3, 6, 9, 12][frame];
      return CustomPaint(
        key: ValueKey('sending-clock-hour-$hour'),
        size: const Size(16, 16),
        painter: _ClockFacePainter(hour, widget.color),
      );
    },
  );
}

class _ClockFacePainter extends CustomPainter {
  final int hour;
  final Color color;
  const _ClockFacePainter(this.hour, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    final center = Offset(size.width / 2, size.height / 2);
    canvas.drawCircle(center, size.shortestSide * .39, paint);
    // The face and minute hand stay fixed; the hour hand ticks every second.
    canvas.drawLine(center, Offset(center.dx, size.height * .21), paint);
    final end = switch (hour) {
      3 => Offset(size.width * .73, center.dy),
      6 => Offset(center.dx, size.height * .73),
      9 => Offset(size.width * .27, center.dy),
      _ => Offset(center.dx, size.height * .27),
    };
    canvas.drawLine(center, end, paint);
  }

  @override
  bool shouldRepaint(_ClockFacePainter oldDelegate) =>
      hour != oldDelegate.hour || color != oldDelegate.color;
}
