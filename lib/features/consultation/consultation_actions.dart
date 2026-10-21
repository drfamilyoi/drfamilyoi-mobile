// Kết thúc phiên (DFOI-49), dùng chung cho p19 (dược sĩ) và S33 (bệnh nhân). Câu chữ theo mã
// thông báo của SRS 3.5 (bản 08/2026) — đối chiếu lại với Phụ lục 5.3 hiện hành.
import 'package:flutter/material.dart';

import 'consultation_api.dart';

const cons007 =
    'Kết thúc phiên tư vấn? Sau khi kết thúc, hai bên không nhắn tin thêm được.';
const cons008 = 'Phiên tư vấn đã kết thúc.';
const cons015 = 'Đã lưu ghi chú.';
const cons016 = 'Cảm ơn bạn đã đánh giá.';

void snack(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

/// Hỏi lại (CONS_007), kết thúc, báo CONS_008. Trả về phiên đã COMPLETED; null khi người dùng
/// đổi ý hoặc máy chủ từ chối (đã báo lỗi bằng toast).
Future<ConsultSession?> confirmEndConsultation(
  BuildContext context,
  ConsultationApi api,
  String sessionId, {
  bool Function()? isCurrent,
  bool Function()? canEnd,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Kết thúc phiên tư vấn'),
      content: const Text(cons007),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: const Text('Huỷ'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(c, true),
          child: const Text('Kết thúc'),
        ),
      ],
    ),
  );
  if (ok != true ||
      !context.mounted ||
      isCurrent?.call() == false ||
      canEnd?.call() == false) {
    return null;
  }
  try {
    final s = await api.end(sessionId);
    if (!context.mounted || isCurrent?.call() == false) return null;
    if (s.id != sessionId || s.status != 'COMPLETED') {
      throw const ConsultationException(
        502,
        'Chưa kết thúc được phiên tư vấn. Vui lòng thử lại.',
      );
    }
    snack(context, cons008);
    return s;
  } on ConsultationException catch (e) {
    if (context.mounted && isCurrent?.call() != false) {
      snack(context, e.message);
    }
    return null;
  }
}
