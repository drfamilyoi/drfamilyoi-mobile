// 188 · Câu về tiền / lượt khi huỷ và sau khi lịch đóng. Máy chủ quyết định; đây chỉ đọc lại trạng thái.
// Hoàn tiền qua cổng hiện là giả lập (RefundJob): "Đang hoàn" và "Đã hoàn" là hai câu khác nhau.
import '../subscription/subscription_api.dart' show vnd;
import 'booking_api.dart';

/// Before confirming a cancel (D2: full refund or credit back before any session).
String bookingCancelConsequence(Booking b) {
  if (b.role == 'PHARMACIST') {
    return 'Bệnh nhân được hoàn đủ tiền hoặc lượt gọi đã giữ và nhận thông báo ngay. '
        'Khung giờ được mở lại cho người khác.';
  }
  if (b.paymentStatus == 'PAID' || b.paymentStatus == 'SETTLED') {
    return 'Bạn được hoàn đủ ${vnd(b.paymentAmountVnd ?? 0)} về phương thức thanh toán ban đầu. '
        'Tiền về sau khi cổng xử lý xong.';
  }
  if (b.credit == 'HELD') return 'Lượt gọi đã giữ cho lịch này được trả lại ngay.';
  return 'Khung giờ được trả lại cho người khác. Lịch này không tính phí nên không có khoản hoàn.';
}

/// After the fact: refund pending vs done, or credit returned. Null when nothing moved.
String? bookingMoneyOutcome(Booking b) {
  final amount = vnd(b.paymentAmountVnd ?? 0);
  return switch ((b.paymentStatus, b.credit)) {
    ('REFUND_PENDING', _) => 'Đang hoàn $amount về phương thức thanh toán ban đầu.',
    ('REFUNDED', _) when b.refundSimulated => 'Đã ghi nhận hoàn tiền mô phỏng $amount.',
    ('REFUNDED', _) => 'Đã hoàn $amount về phương thức thanh toán ban đầu.',
    (_, 'RETURNED') => 'Đã trả lại 1 lượt gọi.',
    _ => null,
  };
}

/// "Bạn / Dược sĩ / Bệnh nhân / Hệ thống đã huỷ lúc …"; null unless cancelled.
String? bookingCancelledByText(Booking b) {
  if (b.status != BookingStatus.cancelled) return null;
  final who = switch (b.cancelledBy) {
    final by? when by == b.role => 'Bạn',
    'PATIENT' => 'Bệnh nhân',
    'PHARMACIST' => 'Dược sĩ',
    _ => 'Hệ thống',
  };
  final at = b.cancelledAt;
  return at == null ? '$who đã huỷ lịch.' : '$who đã huỷ lúc ${bookingTime(at)}.';
}
