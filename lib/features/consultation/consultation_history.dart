import 'booking_api.dart';
import 'consultation_api.dart';

/// A linked session may still be accessible after the appointment window.
bool bookingUpcoming(Booking b, DateTime now) =>
    (b.status == BookingStatus.requested ||
        b.status == BookingStatus.confirmed) &&
    b.endsAt.isAfter(now);

/// Server permission wins for resumption; time alone never grants permission.
bool bookingJoinAllowed(Booking b, DateTime now) =>
    b.canJoin &&
    (b.sessionId != null ||
        (!now.isBefore(b.startsAt.subtract(const Duration(minutes: 5))) &&
            now.isBefore(b.endsAt)));

class ConsultationHistoryEntry {
  final Booking? booking;
  final ConsultSession? session;
  const ConsultationHistoryEntry(this.booking, this.session);
  String get id => session?.id ?? booking!.id;
  String? get sessionId => session?.id ?? booking?.sessionId;
  DateTime? get date => session?.endedAt ?? session?.acceptedAt ?? booking?.startsAt;
}

List<ConsultationHistoryEntry> consultationHistoryEntries(
  List<Booking> bookings,
  List<ConsultSession> completed,
  DateTime now,
) {
  final sessions = {
    for (final s in completed.where((s) => s.status == 'COMPLETED')) s.id: s,
  };
  final metadata = {
    for (final b in bookings)
      if (b.sessionId != null) b.sessionId!: b,
  };
  final closed = <String, Booking>{};
  final ordered = [...bookings]..sort((a, b) => a.id.compareTo(b.id));
  for (final b in ordered) {
    if (!bookingUpcoming(b, now) && !sessions.containsKey(b.sessionId)) {
      closed.putIfAbsent(
        b.sessionId == null ? 'booking:${b.id}' : 'session:${b.sessionId}',
        () => b,
      );
    }
  }
  final entries = [
    for (final s in sessions.values)
      ConsultationHistoryEntry(metadata[s.id], s),
    for (final b in closed.values) ConsultationHistoryEntry(b, null),
  ];
  entries.sort((a, b) {
    final order = (b.date ?? DateTime.fromMillisecondsSinceEpoch(0)).compareTo(
      a.date ?? DateTime.fromMillisecondsSinceEpoch(0),
    );
    return order == 0 ? a.id.compareTo(b.id) : order;
  });
  return entries;
}
