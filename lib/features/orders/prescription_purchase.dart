import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' show ClientException;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'prescription_rx.dart';

const prescriptionPurchaseNewPush = 'PRESCRIPTION_PURCHASE_NEW';
const prescriptionPurchaseInboxRoute = 'p59-prescriptions';
const prescriptionPurchaseReviewedPush = 'PRESCRIPTION_PURCHASE_REVIEWED';
const prescriptionPurchaseResultRoute = 's63-prescription-result';
final prescriptionPurchasePushes = ValueNotifier<String?>(null);
final prescriptionPurchaseResultPushes = ValueNotifier<String?>(null);

/// DFOI-488: how often an open screen asks again while a request waits for the pharmacist. The result
/// push only goes out with the orders-routing cron (once a minute) and is lost while the app is in the
/// background, so the screen cannot rely on it alone.
const resultPollInterval = Duration(seconds: 10);

class PrescriptionLine {
  const PrescriptionLine({
    required this.name,
    this.details,
    this.drugId,
    this.classification,
    this.productName,
    this.strength,
    this.packaging,
    this.unitPriceVnd,
    this.rx,
    this.rxOriginal,
    this.rxReason,
  });

  final String name;
  final String? details,
      drugId,
      classification,
      productName,
      strength,
      packaging;

  final int? unitPriceVnd;

  /// DFOI-496: liều từng trường; null với toa gửi trước 180.
  final Rx? rx;

  /// DFOI-497: liều trước khi dược sĩ chỉnh, và lý do (null khi chưa chỉnh).
  final Rx? rxOriginal;
  final String? rxReason;

  bool get canAddToCart => classification == 'OTC';

  factory PrescriptionLine.fromJson(Map<String, dynamic> json) =>
      PrescriptionLine(
        name: json['name'] as String,
        details: json['details'] as String?,
        drugId: json['drugId'] as String?,
        classification: json['classification'] as String?,
        productName: json['productName'] as String?,
        strength: json['strength'] as String?,
        packaging: json['packaging'] as String?,
        unitPriceVnd: (json['unitPriceVnd'] as num?)?.toInt(),
        rx: Rx.tryParse(json['rx']),
        rxOriginal: Rx.tryParse(json['rxOriginal']),
        rxReason: switch (json['rxChange']) {
          {'reason': final String reason} => reason,
          _ => null,
        },
      );

  Map<String, Object?> get transcription => {
    'name': name,
    'details': details,
    if (rx case final value? when !value.isEmpty || value.uncertain) 'rx': value.toJson(),
  };
}

/// Quy cách bán dược sĩ chọn cho thuốc theo toa (báo giá toa, p60): chỉ đơn vị đếm theo liều, không Vỉ/Hộp, để
/// số mua thành đúng tồn kho trong tủ thuốc (186).
const saleUnits = ['Viên', 'Gói', 'Ống', 'Chai', 'Tuýp'];

/// 184: [rxConfirmed] = dược sĩ xác nhận liều đúng với ảnh toa (bắt buộc cho dòng bán); [rx] khác null = liều
/// dược sĩ sửa cho khớp toa.
typedef PrescriptionReviewLine = ({
  String classification,
  String? packaging,
  int? unitPriceVnd,
  Rx? rx,
  bool rxConfirmed,
});

class PrescriptionRequest {
  const PrescriptionRequest({
    required this.id,
    required this.createdAt,
    required this.status,
    this.imagePath,
    this.sessionId,
    this.patientName,
    this.drugCount,
    this.reviewNote,
    this.pharmacy,
    this.counterAddress,
    this.quoteDeliveryFeeVnd,
    this.lines = const [],
    this.forMemberId,
    this.forMemberName,
  });

  /// 187: toa mua hộ — người dùng thuốc (null = toa của người gửi).
  final String? forMemberId, forMemberName;

  final String id, status;
  final DateTime createdAt;
  final String? imagePath, sessionId, patientName, reviewNote;
  final int? drugCount, quoteDeliveryFeeVnd;
  final PurchasePharmacy? pharmacy;
  final String? counterAddress;

  bool get needsClaim =>
      status == 'WAITING' ||
      (status == 'REVIEWING' && sessionId == null && imagePath == null);
  final List<PrescriptionLine> lines;

  bool get reviewed => status == 'REVIEWED';
  bool get cancelled => status == 'CANCELLED';

  /// Không còn chờ dược sĩ: thôi hỏi lại.
  bool get settled => reviewed || cancelled;
  String get statusLabel => switch (status) {
    'REVIEWED' => 'Đã có phản hồi',
    'REVIEWING' => 'Dược sĩ đang xem',
    'CANCELLED' => 'Đã huỷ',
    _ => 'Chờ dược sĩ',
  };

  factory PrescriptionRequest.fromJson(Map<String, dynamic> json) =>
      PrescriptionRequest(
        id: json['id'] as String,
        createdAt: DateTime.parse(json['createdAt'] as String).toLocal(),
        status: json['status'] as String,
        imagePath: json['imagePath'] as String?,
        sessionId: json['sessionId'] as String?,
        patientName: json['patientName'] as String?,
        drugCount: (json['drugCount'] as num?)?.toInt(),
        reviewNote: json['reviewNote'] as String?,
        counterAddress: json['counterAddress'] as String?,
        quoteDeliveryFeeVnd: (json['quoteDeliveryFeeVnd'] as num?)?.toInt(),
        pharmacy: switch (json['pharmacy']) {
          {'name': final String name, 'address': final String address} => (
            name: name,
            address: address,
          ),
          _ => null,
        },
        forMemberId: json['forMemberId'] as String?,
        forMemberName: json['forMemberName'] as String?,
        lines: [
          for (final line in json['drugs'] as List? ?? const [])
            PrescriptionLine.fromJson(line as Map<String, dynamic>),
        ],
      );
}

class PrescriptionPurchaseInbox {
  const PrescriptionPurchaseInbox({
    required this.items,
    required this.pendingCount,
  });

  final List<PrescriptionRequest> items;
  final int pendingCount;

  factory PrescriptionPurchaseInbox.fromList(List<PrescriptionRequest> items) =>
      PrescriptionPurchaseInbox(
        items: items,
        pendingCount: items.where((item) => item.needsClaim).length,
      );
}

String prescriptionInboxError(Object? error) {
  if (error is AuthException) {
    return 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.';
  }
  if (error is SocketException ||
      error is ClientException ||
      error is TimeoutException) {
    return 'Không kết nối được máy chủ. Kiểm tra mạng rồi thử lại.';
  }
  if (error is PostgrestException) {
    if (error.code == '42501' ||
        error.code == 'P0001' &&
            error.message.contains('approved pharmacist required')) {
      return 'Hàng đợi chỉ dành cho tài khoản dược sĩ đã hoàn tất thiết lập và được duyệt.';
    }
    if (error.code == '42703' && error.message.contains('session_id')) {
      return 'Máy chủ thiếu dữ liệu phiên chat của toa thuốc. Cần cập nhật migration 146.';
    }
    return switch (error.code) {
      '401' ||
      'PGRST301' ||
      'PGRST303' => 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.',
      'PGRST202' ||
      '42883' ||
      '42P01' ||
      '42703' => 'Máy chủ chưa cập nhật đầy đủ chức năng tư vấn toa thuốc.',
      _ => 'Máy chủ chưa tải được toa cần tư vấn.',
    };
  }
  return 'Chưa tải được toa cần tư vấn.';
}

String prescriptionCancelError(Object error) =>
    error is PostgrestException && error.message.contains('an order was placed')
        ? 'Toa này đã có đơn đặt mua. Huỷ đơn ở "Đơn thuốc của tôi" trước.'
        : 'Chưa huỷ được toa. Vui lòng thử lại.';

typedef PurchasePharmacy = ({String name, String address});

class PrescriptionClaimed implements Exception {
  const PrescriptionClaimed();
}

class PrescriptionPurchaseApi {
  const PrescriptionPurchaseApi();

  static const maxPhotoBytes = 10 * 1024 * 1024;
  static const maxLines = 50;
  SupabaseClient get _db => Supabase.instance.client;
  StorageFileApi get _photos => _db.storage.from('prescription-purchase');

  String createRequestId() {
    final random = Random.secure();
    final bytes = List.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
        '${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  Future<void> upload(String id, Uint8List bytes, String contentType) async {
    final user = _db.auth.currentUser;
    if (user == null) throw StateError('Sign in required');
    final path = '${user.id}/$id';
    try {
      await _photos.uploadBinary(
        path,
        bytes,
        fileOptions: FileOptions(contentType: contentType),
      );
    } on StorageException catch (error) {
      // The first upload may have arrived even if the client lost its response.
      if (error.statusCode != '409' && error.error != 'Duplicate') rethrow;
    }
  }

  /// 187: [forMemberId] = toa mua hộ thành viên nhóm mình làm chủ; null = toa của mình (DB cũ vẫn nhận).
  Future<void> submit(String id, List<PrescriptionLine> lines, {String? forMemberId}) async {
    await _db.rpc<void>(
      'prescription_purchase_submit',
      params: {
        'p_id': id,
        'p_drugs': lines.map((line) => line.transcription).toList(),
        'p_for_member': ?forMemberId,
      },
    );
  }

  Future<void> cancel(String id) =>
      _db.rpc<void>('prescription_purchase_cancel', params: {'p_id': id});

  Future<List<PrescriptionRequest>> list({required bool queue}) async {
    final rows = await _db.rpc<List<dynamic>>(
      'prescription_purchase_list',
      params: {'p_queue': queue},
    );
    return _requests(rows);
  }

  List<PrescriptionRequest> _requests(List<dynamic> rows) => rows
      .map((row) => PrescriptionRequest.fromJson(row as Map<String, dynamic>))
      .toList();

  Future<PrescriptionPurchaseInbox> inbox() async {
    try {
      final data = await _db.rpc<Map<String, dynamic>>(
        'prescription_purchase_inbox',
      );
      return PrescriptionPurchaseInbox(
        items: _requests(data['items'] as List<dynamic>),
        pendingCount: (data['pendingCount'] as num).toInt(),
      );
    } on PostgrestException catch (error) {
      // Older servers still provide the inbox list. A failure of that RPC
      // must surface to the UI instead of being presented as an empty inbox.
      if (error.code != 'PGRST202') rethrow;
      return PrescriptionPurchaseInbox.fromList(await list(queue: true));
    }
  }

  Future<String> photoUrl(String path) => _photos.createSignedUrl(path, 60);

  Future<void> claim(String id) async {
    await _db.rpc<void>('prescription_purchase_claim', params: {'p_id': id});
  }

  Future<PrescriptionRequest?> forSession(String sessionId) async {
    final data = await _db.rpc<Map<String, dynamic>?>(
      'prescription_purchase_for_session',
      params: {'p_session': sessionId},
    );
    return data == null ? null : PrescriptionRequest.fromJson(data);
  }

  Future<PrescriptionRequest> claimAndOpen(String id) async {
    try {
      final data = await _db.rpc<Map<String, dynamic>>(
        'prescription_purchase_claim_and_open',
        params: {'p_id': id},
      );
      return PrescriptionRequest.fromJson(data);
    } on PostgrestException catch (error) {
      if (error.code != 'PGRST202') rethrow;
    }
    await claim(id);
    try {
      final requests = await list(queue: true);
      return requests.firstWhere((item) => item.id == id && !item.needsClaim);
    } catch (_) {
      throw const PrescriptionClaimed();
    }
  }

  Future<void> release(String id) async {
    await _db.rpc<void>('prescription_purchase_release', params: {'p_id': id});
  }

  Future<void> review(
    String id,
    List<PrescriptionReviewLine> lines,
    String note, {
    required int deliveryFeeVnd,
    String? counterAddress,
  }) async {
    await _db.rpc<void>(
      'prescription_purchase_quote_with_counter',
      params: {
        'p_id': id,
        'p_lines': [
          for (final line in lines)
            {
              'classification': line.classification,
              'packaging': ?line.packaging,
              'unitPriceVnd': ?line.unitPriceVnd,
              'rx': ?line.rx?.toJson(),
              if (line.rxConfirmed) 'rxConfirmed': true,
            },
        ],
        'p_delivery_fee_vnd': deliveryFeeVnd,
        'p_note': note,
        'p_counter_address': counterAddress,
      },
    );
  }

  Future<List<PurchasePharmacy>> pharmacies() async {
    final rows = await _db.rpc<List<dynamic>>(
      'prescription_purchase_pharmacies',
    );
    return [
      for (final row in rows)
        (
          name: row['name'] as String? ?? 'Nhà thuốc',
          address: row['address'] as String,
        ),
    ];
  }
}
