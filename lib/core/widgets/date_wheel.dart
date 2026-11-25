// Huy 13/11: lịch Material (showDatePicker) ở đăng ký dược sĩ giật và chậm, nhất là khi phải lùi hàng chục năm để
// chọn ngày sinh. Bánh xe ngày/tháng/năm trong bottom sheet nhẹ hơn và cuộn thẳng tới năm cần chọn.
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// Mở bánh xe chọn ngày (ngày / tháng / năm). Trả về ngày đã chọn, null khi đóng không chọn.
Future<DateTime?> pickDateWheel(
  BuildContext context, {
  required String title,
  required DateTime initial,
  required DateTime first,
  required DateTime last,
}) {
  DateTime clamp(DateTime d) =>
      d.isBefore(first) ? first : (d.isAfter(last) ? last : d);
  var value = clamp(DateTime(initial.year, initial.month, initial.day));
  final accent = Theme.of(context).colorScheme.primary;
  return showModalBottomSheet<DateTime>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 8, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  TextButton(
                    key: const ValueKey('date-wheel-done'),
                    onPressed: () => Navigator.of(sheet).pop(value),
                    child: Text(
                      'Xong',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: accent,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              height: 216,
              child: CupertinoDatePicker(
                mode: CupertinoDatePickerMode.date,
                dateOrder: DatePickerDateOrder.dmy,
                initialDateTime: value,
                minimumDate: first,
                maximumDate: last,
                onDateTimeChanged: (d) =>
                    value = DateTime(d.year, d.month, d.day),
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    ),
  );
}
