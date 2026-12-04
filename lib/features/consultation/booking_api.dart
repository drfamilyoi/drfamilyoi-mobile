// DFOI-232 · Lịch hẹn tư vấn: client của `/api/v1/bookings` (Spring, migration 068).
// Cùng phong bì `{code, message, data}` và cùng kiểu lỗi với HttpConsultationRepository.
import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'consultation_models.dart';
import 'consultation_repository.dart' show ConsultationIdentity;

enum BookingStatus { requested, confirmed, rejected, expired, cancelled }

const bookingClosed = {
  BookingStatus.rejected,
  BookingStatus.expired,
  BookingStatus.cancelled,
};

DateTime _t(Object? v) => DateTime.parse(v as String);
DateTime? _tn(Object? v) => v == null ? null : DateTime.parse(v as String);

class Booking {
  final String id, role, patientId, patientName, pharmacistId, pharmacistName;
  final String topic;
  final String? requestNote, rejectReason, sessionId, pharmacistAvatarUrl, patientAvatarUrl;
  final BookingStatus status;
  final DateTime startsAt, endsAt, createdAt, expiresAt;
  final DateTime? decidedAt;
  final bool canJoin;
  const Booking({
    required this.id,
    required this.role,
    required this.patientId,
    required this.patientName,
    required this.pharmacistId,
    required this.pharmacistName,
    this.pharmacistAvatarUrl,
    this.patientAvatarUrl,
    required this.topic,
    this.requestNote,
    this.rejectReason,
    this.sessionId,
    required this.status,
    required this.startsAt,
    required this.endsAt,
    required this.createdAt,
    required this.expiresAt,
    this.decidedAt,
    required this.canJoin,
  });
  factory Booking.fromJson(Map<String, dynamic> j) => Booking(
    id: j['id'] as String,
    role: j['role'] as String,
    patientId: j['patientId'] as String,
    patientName: j['patientName'] as String? ?? '',
    pharmacistId: j['pharmacistId'] as String,
    pharmacistName: j['pharmacistName'] as String? ?? '',
    pharmacistAvatarUrl: j['pharmacistAvatarUrl'] as String?,
    patientAvatarUrl: j['patientAvatarUrl'] as String?,
    topic: consultationTopic(j['topic']),
    requestNote: j['requestNote'] as String?,
    rejectReason: j['rejectReason'] as String?,
    sessionId: j['sessionId'] as String?,
    status: BookingStatus.values.byName((j['status'] as String).toLowerCase()),
    startsAt: _t(j['startsAt']),
    endsAt: _t(j['endsAt']),
    createdAt: _t(j['createdAt']),
    expiresAt: _t(j['expiresAt']),
    decidedAt: _tn(j['decidedAt']),
    canJoin: j['canJoin'] as bool? ?? false,
  );
}

/// [startsAt] là chuỗi máy chủ trả về, gửi lại nguyên văn khi đặt.
class BookingSlot {
  final String startsAt;
  final DateTime start, end;
  const BookingSlot(this.startsAt, this.start, this.end);
}

class BookingSlots {
  final int slotMinutes;

  /// Khoá là ngày giờ VN `yyyy-MM-dd`; chỉ có những ngày còn khung trống.
  final Map<String, List<BookingSlot>> days;
  final DateTime serverNow;

  /// DFOI-308: giá một lịch hẹn với dược sĩ này; null = dược sĩ chưa có giá (không đặt được).
  final ConsultationFee? fee;
  const BookingSlots(this.slotMinutes, this.days, this.serverNow, [this.fee]);
  factory BookingSlots.fromJson(Map<String, dynamic> j) =>
      BookingSlots((j['slotMinutes'] as num).toInt(), {
        for (final d in j['days'] as List)
          (d as Map<String, dynamic>)['date'] as String: [
            for (final s in d['slots'] as List)
              BookingSlot(
                (s as Map<String, dynamic>)['startsAt'] as String,
                _t(s['startsAt']),
                _t(s['endsAt']),
              ),
          ],
      }, _t(j['serverNow']), ConsultationFee.maybe(j['fee']));
}

class BookingList {
  final List<Booking> items;
  final DateTime serverNow;
  final String? nextCursor;
  const BookingList(this.items, this.serverNow, {this.nextCursor});
}

abstract interface class BookingRepository {
  Future<BookingSlots> slots(String pharmacistId);

  /// [attachmentIds]: tệp ghi chú đã tải lên (DFOI-495, 176) — máy chủ gắn vào lịch hẹn cùng giao dịch.
  Future<Booking> create(
    String pharmacistId,
    String startsAt,
    String topic,
    String? note, {
    List<String> attachmentIds = const [],
  });

  /// [status] null = mọi trạng thái; [sort] là `startsAt` hoặc `createdAt`.
  Future<BookingList> list({BookingStatus? status, String sort = 'startsAt'});
  Future<(Booking, DateTime)> detail(String id);
  Future<Booking> accept(String id);
  Future<Booking> reject(String id, {String? reason});

  /// Trả về id phiên tư vấn của lịch hẹn.
  Future<String> join(String id);
}

abstract interface class ClosedBookingPageSource {
  Future<BookingList> closedPage({required String sort, String? cursor});
}

class HttpBookingRepository implements BookingRepository, ClosedBookingPageSource {
  final http.Client client;
  final Uri baseUrl;
  final ConsultationIdentity? Function() identity;
  HttpBookingRepository({
    required this.client,
    required this.baseUrl,
    required this.identity,
  });

  @override
  Future<BookingSlots> slots(String pharmacistId) => _request(
    'GET',
    '/slots',
    BookingSlots.fromJson,
    query: {'pharmacistId': _id(pharmacistId)},
  );
  @override
  Future<Booking> create(
    String pharmacistId,
    String startsAt,
    String topic,
    String? note, {
    List<String> attachmentIds = const [],
  }) => createQuoted(pharmacistId, startsAt, topic, note, attachmentIds: attachmentIds);

  Future<Booking> createQuoted(
    String pharmacistId,
    String startsAt,
    String topic,
    String? note, {
    int? priceVersion,
    List<String> attachmentIds = const [],
  }) => _request(
    'POST',
    '',
    _booking,
    body: {
      'pharmacistId': _id(pharmacistId),
      'startsAt': startsAt,
      'topic': topic.trim(),
      'requestNote': note == null || note.trim().isEmpty ? null : note.trim(),
      'priceVersion': ?priceVersion,
      // Không có tệp thì không gửi khoá: BE cũ vẫn nhận như trước.
      if (attachmentIds.isNotEmpty) 'attachmentIds': attachmentIds,
    },
  );
  @override
  Future<BookingList> list({BookingStatus? status, String sort = 'startsAt'}) =>
      _request(
        'GET',
        '',
        (j) => BookingList([
          for (final b in j['items'] as List)
            Booking.fromJson(b as Map<String, dynamic>),
        ], _t(j['serverNow'])),
        query: {'status': ?status?.name.toUpperCase(), 'sort': sort},
      );
  @override
  Future<BookingList> closedPage({required String sort, String? cursor}) => _request(
    'GET',
    '/closed',
    (j) => BookingList([
      for (final b in j['items'] as List)
        Booking.fromJson(b as Map<String, dynamic>),
    ], _t(j['serverNow']), nextCursor: j['nextCursor'] as String?),
    query: {'sort': sort, 'cursor': ?cursor},
  );
  @override
  Future<(Booking, DateTime)> detail(String id) =>
      _request('GET', '/${_id(id)}', (j) => (_booking(j), _t(j['serverNow'])));
  @override
  Future<Booking> accept(String id) =>
      _request('POST', '/${_id(id)}/accept', _booking);
  @override
  Future<Booking> reject(String id, {String? reason}) => _request(
    'POST',
    '/${_id(id)}/reject',
    _booking,
    body: {
      'reason': reason == null || reason.trim().isEmpty ? null : reason.trim(),
    },
  );
  @override
  Future<String> join(String id) =>
      _request('POST', '/${_id(id)}/join', (j) => j['sessionId'] as String);

  static Booking _booking(Map<String, dynamic> j) =>
      Booking.fromJson(j['booking'] as Map<String, dynamic>);

  /// [parse] chạy trong cùng khối bắt lỗi: JSON lạ cũng thành [ConsultationFailure].
  Future<T> _request<T>(
    String method,
    String path,
    T Function(Map<String, dynamic>) parse, {
    Map<String, String>? query,
    Map<String, dynamic>? body,
  }) async {
    final actor = identity(); // Token sống, đọc lại cho từng lời gọi.
    if (actor == null) throw const ConsultationFailure(401, 0);
    try {
      final uri = baseUrl
          .resolve('/api/v1/bookings$path')
          .replace(queryParameters: query);
      final headers = {
        'Authorization': 'Bearer ${actor.accessToken}',
        'Content-Type': 'application/json',
      };
      final abort = Completer<void>();
      final request = http.AbortableRequest(
        method,
        uri,
        abortTrigger: abort.future,
      )..headers.addAll(headers);
      if (body != null) request.body = jsonEncode(body);
      final response = await client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(
            Duration(seconds: method == 'GET' ? 12 : 40),
            onTimeout: () {
              if (!abort.isCompleted) abort.complete();
              throw TimeoutException('Booking request timed out');
            },
          );
      if (identity()?.userId != actor.userId || response.statusCode == 401) {
        throw const ConsultationFailure(401, 0);
      }
      final j =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      if (response.statusCode < 200 ||
          response.statusCode >= 300 ||
          j['code'] != 0) {
        throw ConsultationFailure(
          response.statusCode,
          (j['code'] as num?)?.toInt() ?? 0,
        );
      }
      return parse(j['data'] as Map<String, dynamic>);
    } on ConsultationFailure {
      rethrow;
    } catch (_) {
      throw const ConsultationFailure(0, 0);
    }
  }

  String _id(String id) {
    if (!RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
    ).hasMatch(id)) {
      throw const ConsultationFailure(400, 4001);
    }
    return id;
  }
}

/// Lỗi riêng của lịch hẹn; mã chung (4009 dược sĩ, mạng…) dùng câu của tư vấn.
/// 4002 = hết lượt gọi: S55 chuyển sang thanh toán qua checkout.
String bookingError(ConsultationFailure e) => switch (e.code) {
  4001 =>
    'Khung giờ không còn đặt được, hoặc nội dung quá dài. Kiểm tra lại rồi gửi.',
  4002 => 'Bạn đã hết lượt gọi. Bấm lại để thanh toán.',
  4101 => 'Khung giờ này vừa có người đặt. Chọn khung khác.',
  4102 => 'Bạn đang có 3 lịch hẹn chờ hoặc đã xác nhận.',
  4103 => 'Yêu cầu này đã hết hạn hoặc đã được xử lý.',
  4104 =>
    'Phòng tư vấn mở từ 5 phút trước giờ hẹn tới hết giờ hẹn, và chỉ cho lịch đã xác nhận.',
  _ => e.message,
};

/// Giờ VN (UTC+7, không đổi giờ mùa hè) của một mốc máy chủ.
DateTime bookingVn(DateTime t) => t.toUtc().add(const Duration(hours: 7));
String bookingTime(DateTime t) =>
    DateFormat('HH:mm dd/MM/yyyy').format(bookingVn(t));
String bookingHour(DateTime t) => DateFormat('HH:mm').format(bookingVn(t));

String bookingStatusLabel(BookingStatus s) => switch (s) {
  BookingStatus.requested => 'Chờ xác nhận',
  BookingStatus.confirmed => 'Đã xác nhận',
  BookingStatus.rejected => 'Bị từ chối',
  BookingStatus.expired => 'Hết hạn',
  BookingStatus.cancelled => 'Đã huỷ',
};
