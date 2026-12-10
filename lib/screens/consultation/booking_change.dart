// 188 · Hai hộp dùng chung cho S51 (bệnh nhân) và p47 (dược sĩ): chọn giờ mới, xác nhận huỷ.
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../features/consultation/booking_api.dart';
import '../../features/consultation/consultation_models.dart';

/// Free slots of [b]'s pharmacist (the same 8-day, 1-hour-ahead window as S55), minus the current time.
/// Null = closed without choosing.
Future<BookingSlot?> pickBookingSlot(BuildContext context, BookingRepository repo, Booking b) =>
    showModalBottomSheet<BookingSlot>(
      context: context,
      isScrollControlled: true,
      builder: (_) => SafeArea(child: _SlotSheet(repo, b)),
    );

class _SlotSheet extends StatefulWidget {
  final BookingRepository repo;
  final Booking booking;
  const _SlotSheet(this.repo, this.booking);
  @override
  State<_SlotSheet> createState() => _SlotSheetState();
}

class _SlotSheetState extends State<_SlotSheet> {
  late final Future<BookingSlots> _slots = widget.repo.slots(widget.booking.pharmacistId);

  @override
  Widget build(BuildContext context) => FutureBuilder<BookingSlots>(
        future: _slots,
        builder: (context, snap) {
          if (snap.hasError) {
            final e = snap.error;
            return Padding(
              padding: const EdgeInsets.all(24),
              child: Text(e is ConsultationFailure ? bookingError(e) : 'Chưa tải được khung giờ trống. Vui lòng thử lại.'),
            );
          }
          final data = snap.data;
          if (data == null) {
            return const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()));
          }
          final b = widget.booking;
          final days = [
            for (final e in data.days.entries)
              (e.key, [for (final s in e.value) if (!s.start.isAtSameMomentAs(b.startsAt)) s]),
          ].where((d) => d.$2.isNotEmpty).toList();
          return ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.75),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
              children: [
                Text('Chọn giờ mới', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 4),
                Text('Đang hẹn: ${bookingTime(b.startsAt)}'),
                if (days.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 16),
                    child: Text('Dược sĩ chưa có khung trống nào trong 8 ngày tới.'),
                  ),
                for (final (day, slots) in days) ...[
                  const SizedBox(height: 16),
                  Text(DateFormat('dd/MM/yyyy').format(DateTime.parse(day)),
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final s in slots)
                      OutlinedButton(
                        key: ValueKey('change-slot-${s.startsAt}'),
                        onPressed: () => Navigator.of(context).pop(s),
                        child: Text(bookingHour(s.start)),
                      ),
                  ]),
                ],
              ],
            ),
          );
        },
      );
}

/// Confirms a cancel after showing [consequence]. Returns the trimmed reason ('' when none), null when kept.
Future<String?> askBookingCancel(BuildContext context,
        {required String title, required String consequence, required bool reasonRequired}) =>
    showDialog<String>(
      context: context,
      useRootNavigator: false,
      builder: (_) => _CancelDialog(title, consequence, reasonRequired),
    );

class _CancelDialog extends StatefulWidget {
  final String title, consequence;
  final bool reasonRequired;
  const _CancelDialog(this.title, this.consequence, this.reasonRequired);
  @override
  State<_CancelDialog> createState() => _CancelDialogState();
}

class _CancelDialogState extends State<_CancelDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final blocked = widget.reasonRequired && _reason.text.trim().isEmpty;
    return AlertDialog(
      scrollable: true,
      title: Text(widget.title),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(widget.consequence),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('cancel-reason'),
          controller: _reason,
          maxLength: 500,
          maxLines: 3,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
              labelText: widget.reasonRequired ? 'Lý do (bắt buộc, gửi cho bệnh nhân)' : 'Lý do (không bắt buộc)'),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Giữ lịch')),
        FilledButton(
          key: const ValueKey('cancel-confirm'),
          style: FilledButton.styleFrom(backgroundColor: Colors.red.shade800),
          onPressed: blocked ? null : () => Navigator.of(context).pop(_reason.text.trim()),
          child: const Text('Huỷ lịch'),
        ),
      ],
    );
  }
}
