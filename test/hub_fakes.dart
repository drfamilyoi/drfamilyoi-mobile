import 'dart:async';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/booking_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_eligibility.dart';

class HubEligibility implements ConsultationEligibilityReader {
  ConsultationCoverage value = ConsultationCoverage.covered(
    'OWN',
    'GOLD',
    DateTime.utc(2027),
  );
  Completer<ConsultationCoverage>? held;
  int reads = 0;
  @override
  Future<ConsultationCoverage> read() async {
    reads++;
    return held == null ? value : held!.future;
  }
}

class HubBookings implements BookingRepository {
  BookingList value = BookingList([], DateTime.utc(2026, 10, 12));
  Completer<BookingList>? held;
  bool fail = false;
  int reads = 0;
  @override
  Future<BookingList> list({
    BookingStatus? status,
    String sort = 'startsAt',
  }) async {
    reads++;
    if (fail) throw StateError('isolated booking read failure');
    return held == null ? value : held!.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
