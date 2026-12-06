// Group H — Tư vấn dược sĩ (screens 31, 35, 55).
import '../../screens/consultation/booking_views.dart';
import '../../screens/consultation/consultation_views.dart';
export '../../features/consultation/rating_screen.dart' show S35;

// S31 now uses the authenticated production directory/request flow.
class S31 extends S31ConsultationDirectory {
  const S31({super.key});
}

// 55 · Đặt lịch tư vấn (UC-57) — màn thật ở consultation/booking_views.dart (DFOI-232).
class S55 extends S55BookingForm {
  const S55({super.key});
}
