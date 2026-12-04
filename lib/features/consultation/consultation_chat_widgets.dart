import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../prototype/design.dart';
import 'call/call_models.dart';
import 'consultation_attachments.dart';
import 'consultation_chat_controller.dart';
import '../profile/profile_service.dart' show initials;

/// Tabs shared by both participants in a prescription consultation. Keep each
/// pane mounted after opening it so switching preserves a draft or drug edits.
class ConsultationPrescriptionTabs extends StatefulWidget {
  const ConsultationPrescriptionTabs({
    super.key,
    required this.chat,
    required this.prescription,
  });

  final Widget chat;
  final Widget prescription;

  @override
  State<ConsultationPrescriptionTabs> createState() =>
      _ConsultationPrescriptionTabsState();
}

class _ConsultationPrescriptionTabsState extends State<ConsultationPrescriptionTabs> {
  bool _showPrescription = false;
  bool _openedPrescription = false;

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    child: Column(
      children: [
        TabBar(
          labelColor: T.green,
          unselectedLabelColor: T.n700,
          indicatorColor: T.green,
          onTap: (index) {
            if (_showPrescription == (index == 1)) return;
            FocusManager.instance.primaryFocus?.unfocus();
            setState(() {
              _showPrescription = index == 1;
              _openedPrescription = true;
            });
          },
          tabs: const [
            Tab(text: 'Trò chuyện'),
            Tab(text: 'Toa thuốc'),
          ],
        ),
        Expanded(
          child: IndexedStack(
            index: _showPrescription ? 1 : 0,
            sizing: StackFit.expand,
            children: [
              ExcludeFocus(excluding: _showPrescription, child: widget.chat),
              if (_openedPrescription)
                ExcludeFocus(
                  excluding: !_showPrescription,
                  child: widget.prescription,
                )
              else
                const SizedBox.shrink(),
            ],
          ),
        ),
      ],
    ),
  );
}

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
  final dm = '${day.day.toString().padLeft(2, '0')}/${day.month.toString().padLeft(2, '0')}';
  return day.year == today.year ? dm : '$dm/${day.year}';
}

/// Vạch ngày giữa các tin, như các app nhắn tin: "Hôm nay", "Hôm qua", "27/10".
class ConsultationDayDivider extends StatelessWidget {
  final String label;
  const ConsultationDayDivider(this.label, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(
          color: T.n200,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(label, style: serif(12, weight: FontWeight.w600, color: T.n700)),
      ),
    ),
  );
}

/// Danh sách tin của hai phía (DFOI-335): đảo chiều để tin mới nhất ở đáy, vạch ngày trước tin đầu
/// tiên của mỗi ngày, và nút mũi tên xuống khi đã cuộn lên xem tin cũ — có số tin mới của bên kia
/// đến trong lúc đó. Tự gửi tin thì cuộn về đáy.
class ConsultationMessageList extends StatefulWidget {
  final List<ConsultationChatItem> items;
  final String? peerAvatarUrl;
  final String? accountId;
  final bool canRetry;
  final void Function(String id) onRetry;

  /// Trên tin đầu tiên: thẻ yêu cầu tư vấn.
  final Widget? top;
  final EdgeInsetsGeometry padding;
  final DateTime Function() now;

  /// DFOI-367: cuộc gọi của phiên, xếp giữa các tin theo giờ bắt đầu.
  final List<CallLogEntry> calls;
  const ConsultationMessageList({
    super.key,
    required this.items,
    this.peerAvatarUrl,
    required this.accountId,
    required this.canRetry,
    required this.onRetry,
    this.top,
    this.padding = const EdgeInsets.all(12),
    this.now = DateTime.now,
    this.calls = const [],
  });
  @override
  State<ConsultationMessageList> createState() => _ConsultationMessageListState();
}

class _ConsultationMessageListState extends State<ConsultationMessageList> {
  /// Cuộn lên quá chừng này (px) thì hiện nút về tin mới nhất.
  static const _away = 240.0;
  final _scroll = ScrollController();
  bool _showJump = false;
  int _unseen = 0;
  String? _lastId;

  @override
  void initState() {
    super.initState();
    _lastId = widget.items.lastOrNull?.id;
    _scroll.addListener(_scrolled);
  }

  bool get _isAway => _scroll.hasClients && _scroll.offset > _away;

  void _scrolled() {
    final away = _isAway;
    if (away == _showJump && (away || _unseen == 0)) return;
    setState(() {
      _showJump = away;
      if (!away) _unseen = 0;
    });
  }

  @override
  void didUpdateWidget(ConsultationMessageList old) {
    super.didUpdateWidget(old);
    final items = widget.items;
    final last = items.lastOrNull?.id;
    if (last == _lastId) return;
    final from = items.indexWhere((e) => e.id == _lastId);
    _lastId = last;
    // Không thấy tin cuối cũ (tải lại cả danh sách): không đếm gì.
    if (from < 0 && old.items.isNotEmpty) return;
    final added = items.sublist(from + 1);
    if (added.any((e) => e.senderId == widget.accountId)) {
      // Tự gửi: về đáy để thấy tin vừa gửi.
      WidgetsBinding.instance.addPostFrameCallback((_) => _jumpToLatest());
    } else if (_isAway) {
      _unseen += added.length;
    }
  }

  void _jumpToLatest() {
    if (!_scroll.hasClients) return;
    _scroll.animateTo(0, duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic);
    setState(() => _unseen = 0);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    final now = widget.now();
    // Tin đang gửi chưa có giờ của máy chủ: nó thuộc về lúc này.
    DateTime at(int i) => items[i].message?.createdAt ?? now;
    final top = widget.top;
    final placed = placeCalls([for (var i = 0; i < items.length; i++) at(i)], widget.calls);
    List<Widget> chips(List<CallLogEntry>? list) => [for (final c in list ?? const <CallLogEntry>[]) ConsultationCallEntry(c)];
    return Stack(children: [
      ListView.builder(
        controller: _scroll,
        // Chưa có tin thì thẻ yêu cầu nằm trên cùng, không dạt xuống đáy.
        reverse: items.isNotEmpty,
        padding: widget.padding,
        itemCount: items.length + (top == null ? 0 : 1),
        itemBuilder: (context, index) {
          if (index == items.length) {
            if (items.isEmpty) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [top!, ...chips(placed.before)],
              );
            }
            return top!;
          }
          final i = items.length - 1 - index;
          final item = items[i];
          final dayStart = i == 0 || consultationDay(at(i)) != consultationDay(at(i - 1));
          final bubble = ConsultationMessageBubble(
            item: item,
            own: item.senderId == widget.accountId,
            canRetry: widget.canRetry,
            onRetry: () => widget.onRetry(item.id),
          );
          final incoming = item.senderId != widget.accountId;
          final startsRun = dayStart || items[i - 1].senderId != item.senderId || placed.after.containsKey(i - 1);
          final message = incoming
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 5, right: 8),
                      child: startsRun
                          ? Avatar('', size: 26, url: widget.peerAvatarUrl)
                          : const SizedBox(width: 26),
                    ),
                    Expanded(child: bubble),
                  ],
                )
              : bubble;
          final before = i == 0 ? chips(placed.before) : const <Widget>[];
          final after = chips(placed.after[i]);
          if (!dayStart && before.isEmpty && after.isEmpty) return message;
          return Column(mainAxisSize: MainAxisSize.min, children: [
            ...before,
            if (dayStart)
              ConsultationDayDivider(consultationDateLabel(at(i), now), key: ValueKey('chat-day-${consultationDay(at(i))}')),
            message,
            ...after,
          ]);
        },
      ),
      Positioned(
        right: 12,
        bottom: 12,
        child: IgnorePointer(
          ignoring: !_showJump,
          child: AnimatedScale(
            scale: _showJump ? 1 : 0,
            duration: const Duration(milliseconds: 160),
            child: _JumpToLatest(unseen: _unseen, onTap: _jumpToLatest),
          ),
        ),
      ),
    ]);
  }
}

class _JumpToLatest extends StatelessWidget {
  final int unseen;
  final VoidCallback onTap;
  const _JumpToLatest({required this.unseen, required this.onTap});
  @override
  Widget build(BuildContext context) => Stack(clipBehavior: Clip.none, children: [
    Material(
      color: Colors.white,
      shape: const CircleBorder(side: BorderSide(color: T.n200)),
      elevation: 3,
      child: InkWell(
        key: const ValueKey('chat-jump-latest'),
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: const SizedBox(
          width: 40,
          height: 40,
          child: Center(child: PhosphorIcon(PhosphorIconsBold.caretDown, size: 18, color: T.ink)),
        ),
      ),
    ),
    if (unseen > 0)
      Positioned(
        top: -4,
        right: -4,
        child: Container(
          key: const ValueKey('chat-jump-unseen'),
          constraints: const BoxConstraints(minWidth: 18),
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
          decoration: BoxDecoration(color: T.red, borderRadius: BorderRadius.circular(9)),
          child: Text(unseen > 99 ? '99+' : '$unseen',
              textAlign: TextAlign.center, style: serif(11, weight: FontWeight.w700, color: Colors.white)),
        ),
      ),
  ]);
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
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
        // Đuôi bong bóng (góc nhỏ) quay về phía người gửi — giống nhau ở cả hai app.
        decoration: BoxDecoration(
          color: failed
              ? Colors.white
              : own
              ? T.green
              : T.shell,
          border: failed ? Border.all(color: T.red) : null,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(20),
            topRight: const Radius.circular(20),
            bottomLeft: Radius.circular(own ? 20 : 6),
            bottomRight: Radius.circular(own ? 6 : 20),
          ),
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
              SelectableText(item.content, style: serif(15, color: foreground, height: 1.45)),
            const SizedBox(height: 4),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (item.message != null)
                  Text(
                    consultationTime(item.message!.createdAt),
                    style: serif(12, color: foreground.withValues(alpha: .75)),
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

/// Đặt mỗi cuộc gọi ngay sau tin cuối cùng gửi trước nó (DFOI-367). [messageTimes] theo thứ tự hiển thị.
({List<CallLogEntry> before, Map<int, List<CallLogEntry>> after}) placeCalls(
    List<DateTime> messageTimes, List<CallLogEntry> calls) {
  final before = <CallLogEntry>[];
  final after = <int, List<CallLogEntry>>{};
  final sorted = [...calls]..sort((a, b) => a.startedAt.compareTo(b.startedAt));
  for (final c in sorted) {
    var i = messageTimes.length - 1;
    while (i >= 0 && messageTimes[i].isAfter(c.startedAt)) {
      i--;
    }
    if (i < 0) {
      before.add(c);
    } else {
      (after[i] ??= []).add(c);
    }
  }
  return (before: before, after: after);
}

/// Một dòng cuộc gọi giữa các tin nhắn: chỉ đọc.
class ConsultationCallEntry extends StatelessWidget {
  final CallLogEntry entry;
  const ConsultationCallEntry(this.entry, {super.key});
  @override
  Widget build(BuildContext context) {
    final missed = entry.outcome == 'MISSED' || entry.outcome == 'CANCELLED';
    return Padding(
      key: ValueKey('chat-call-${entry.callId}'),
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(color: T.n200, border: Border.all(color: T.n200), borderRadius: BorderRadius.circular(14)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            PhosphorIcon(
                entry.video ? PhosphorIconsRegular.videoCamera : PhosphorIconsRegular.phone,
                size: 15, color: missed ? T.red : T.n700),
            const SizedBox(width: 6),
            Text('${callLogLabel(entry)} · ${consultationTime(entry.startedAt)}',
                style: serif(12.5, color: missed ? T.red : T.n700)),
          ]),
        ),
      ),
    );
  }
}

/// "<tên> đang nhập…" ở mép trái — cùng phía với tin của người kia — trên mọi màn chat (phản hồi 04/12).
class ConsultationTypingIndicator extends StatelessWidget {
  final String name;
  const ConsultationTypingIndicator(this.name, {super.key});
  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Text(
        '$name đang nhập…',
        key: const ValueKey('consultation-typing'),
        style: serif(14, color: T.n700, italic: true),
      ),
    ),
  );
}

/// Tóm tắt phiên đã kết thúc: nhãn trái, giá trị phải. Không ghép bằng dấu chấm giữa (phản hồi 04/12).
List<(String, String)> consultationEndFacts(DateTime? start, DateTime? end, CallLog log) => [
  ('Kết thúc lúc', end == null ? 'Chưa có giờ kết thúc' : consultationTime(end)),
  (
    'Thời lượng chat',
    start != null && end != null && !end.isBefore(start)
        ? '${end.difference(start).inMinutes} phút'
        : 'Chưa có thời lượng',
  ),
  if (log.count > 0) ('Cuộc gọi', '${log.count} cuộc, ${formatCallDuration(log.totalConnectedSeconds)}'),
];

class ConsultationFactRow extends StatelessWidget {
  final String label, value;
  const ConsultationFactRow(this.label, this.value, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Text(label, style: serif(14, color: T.n700))),
        const SizedBox(width: 12),
        Flexible(
          child: Text(value, textAlign: TextAlign.end, style: serif(14, weight: FontWeight.w600)),
        ),
      ],
    ),
  );
}

/// Phiên đã kết thúc: khung chiếm nửa màn hình dưới danh sách tin, cho cả hai vai.
/// Người kia, các dòng tóm tắt, [actions] (đánh giá / khiếu nại của bệnh nhân) và "Về trang chủ".
class ConsultationEndedPanel extends StatelessWidget {
  final String peerName, peerRole;
  final String? peerAvatarUrl;
  final List<(String, String)> facts;
  final List<Widget> actions;
  final VoidCallback onHome;
  const ConsultationEndedPanel({
    super.key,
    required this.peerName,
    required this.peerRole,
    this.peerAvatarUrl,
    required this.facts,
    this.actions = const [],
    required this.onHome,
  });

  @override
  Widget build(BuildContext context) => Container(
    key: const ValueKey('consultation-ended-panel'),
    height: MediaQuery.sizeOf(context).height * .5,
    decoration: const BoxDecoration(
      color: T.shell,
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      boxShadow: [BoxShadow(color: Color(0x14000000), blurRadius: 12, offset: Offset(0, -2))],
    ),
    child: SafeArea(
      top: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    const PhosphorIcon(PhosphorIconsDuotone.checkCircle, size: 22, color: T.green),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text('Phiên tư vấn đã kết thúc', style: serif(18, weight: FontWeight.w700)),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: T.surface, borderRadius: BorderRadius.circular(14)),
                    child: Row(children: [
                      Avatar(initials(peerName), size: 48, url: peerAvatarUrl),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(peerRole, style: serif(13, color: T.n700)),
                          Text(peerName, style: serif(16, weight: FontWeight.w700, height: 1.3)),
                        ]),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 8),
                  for (final (label, value) in facts) ConsultationFactRow(label, value),
                  if (actions.isNotEmpty) const SizedBox(height: 8),
                  ...actions,
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
            child: OutlinedButton.icon(
              key: const ValueKey('consultation-home'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                shape: const StadiumBorder(),
                foregroundColor: T.ink,
                side: const BorderSide(color: T.n300),
              ),
              onPressed: onHome,
              icon: const PhosphorIcon(PhosphorIconsRegular.house, size: 18),
              label: const Text('Về trang chủ'),
            ),
          ),
        ],
      ),
    ),
  );
}
