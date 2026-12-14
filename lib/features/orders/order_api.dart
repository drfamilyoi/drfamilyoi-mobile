// DFOI-455/458/459 · Đơn thuốc (migration 133, BE /api/v1/orders). Mọi luật ở máy chủ; app chỉ hiện và gửi lệnh,
// không bao giờ gửi số tiền.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:http/http.dart' as http;

import '../consultation/consultation_repository.dart' show ConsultationIdentity;
import '../consultation/consultation_runtime.dart' show consultationRepository;
import 'prescription_rx.dart';

enum OrderStatus { pending, accepted, awaitingPayment, shipping, deliveryFailed, delivered, cannotFulfil, cancelled }

OrderStatus _status(Object? v) => switch (v) {
  'ACCEPTED' => OrderStatus.accepted,
  'AWAITING_PAYMENT' => OrderStatus.awaitingPayment,
  'SHIPPING' => OrderStatus.shipping,
  'DELIVERY_FAILED' => OrderStatus.deliveryFailed,
  'DELIVERED' => OrderStatus.delivered,
  'CANNOT_FULFIL' => OrderStatus.cannotFulfil,
  'CANCELLED' => OrderStatus.cancelled,
  _ => OrderStatus.pending,
};

class OrderSubstitute {
  final String drugId, name;
  final int quantity;
  final String? note;
  const OrderSubstitute({required this.drugId, required this.name, required this.quantity, this.note});
  static OrderSubstitute? fromJson(Object? j) => j is Map
      ? OrderSubstitute(drugId: '${j['drugId']}', name: '${j['name'] ?? ''}',
          quantity: (j['quantity'] as num?)?.toInt() ?? 1, note: j['note'] as String?)
      : null;
}

class OrderItem {
  final String id, name;
  final String? drugId, packaging;
  final int? prescriptionLine;
  final int quantity;
  final int? unitPriceVnd;
  final bool available;

  /// DFOI-464 (138): đề nghị thay thế chưa trả lời.
  final OrderSubstitute? substitute;

  /// DFOI-497 (182): liều của dòng (của dòng toa khi dòng chưa có), bản trước khi dược sĩ chỉnh, lý do.
  final Rx? rx, rxOriginal;
  final String? rxReason;
  const OrderItem({required this.id, required this.name, required this.quantity, this.drugId, this.unitPriceVnd, this.packaging, this.prescriptionLine,
      this.available = true, this.substitute, this.rx, this.rxOriginal, this.rxReason});
  factory OrderItem.fromJson(Map<String, dynamic> j) => OrderItem(
    id: '${j['id']}',
    name: '${j['name'] ?? ''}',
    drugId: j['drugId'] as String?,
    packaging: j['packaging'] as String?,
    prescriptionLine: (j['prescriptionLine'] as num?)?.toInt(),
    quantity: (j['quantity'] as num?)?.toInt() ?? 0,
    unitPriceVnd: (j['unitPriceVnd'] as num?)?.toInt(),
    available: j['available'] != false,
    substitute: OrderSubstitute.fromJson(j['substitute']),
    rx: Rx.tryParse(j['rx']),
    rxOriginal: Rx.tryParse(j['rxOriginal']),
    rxReason: j['rxReason'] as String?,
  );
}

/// Một nhà thuốc đơn đã đi qua (DFOI-461 cũng đọc cái này).
class OrderHop {
  final String pharmacistName;
  final DateTime routedAt;
  final String? outcome, reason;
  const OrderHop({required this.pharmacistName, required this.routedAt, this.outcome, this.reason});
  factory OrderHop.fromJson(Map<String, dynamic> j) => OrderHop(
    pharmacistName: '${j['pharmacistName'] ?? ''}',
    routedAt: DateTime.tryParse('${j['routedAt']}')?.toLocal() ?? DateTime.now(),
    outcome: j['outcome'] as String?,
    reason: j['reason'] as String?,
  );
}

class Order {
  final String id, code;
  final OrderStatus status;
  final String? forMemberName, pharmacistId, pharmacistName, pharmacyName, sessionId, deliveryAddress, cancelReason;
  final bool pickup;
  final String? deliveryIssueReason, deliveryResolution, deliveryResolutionNote, deliveryRefundStatus;
  final bool deliveryRefundSimulated;
  final int deliveryFeeVnd;
  final int? subtotalVnd, totalVnd;
  final DateTime createdAt;
  final DateTime? pricedAt, paidAt, deliveredAt;
  final List<OrderItem> items;
  final String? forMemberId, userName, note, prescriptionId;
  final List<OrderHop> history;

  /// Chỉ có trong trả lời của "Đã nhận hàng": số thuốc vừa thêm vào danh sách thuốc.
  final int? addedPlans;

  /// 183: trong số đó, bao nhiêu thuốc đã có giờ uống. Null khi DB chưa có 183.
  final int? scheduledPlans;

  /// 187: người đặt không còn quyền quản lý thuốc của người được mua hộ lúc nhận hàng — không thuốc nào vào lịch.
  final bool skippedMember;
  const Order({
    required this.id,
    required this.code,
    required this.status,
    this.forMemberName,
    this.pharmacistId,
    this.pharmacistName,
    this.pharmacyName,
    this.sessionId,
    this.deliveryAddress,
    this.cancelReason,
    this.deliveryIssueReason,
    this.deliveryResolution,
    this.deliveryResolutionNote,
    this.deliveryRefundStatus,
    this.deliveryRefundSimulated = false,
    this.pickup = false,
    this.deliveryFeeVnd = 0,
    this.subtotalVnd,
    this.totalVnd,
    required this.createdAt,
    this.pricedAt,
    this.paidAt,
    this.deliveredAt,
    this.items = const [],
    this.forMemberId,
    this.userName,
    this.note,
    this.prescriptionId,
    this.history = const [],
    this.addedPlans,
    this.scheduledPlans,
    this.skippedMember = false,
  });

  factory Order.fromJson(Map<String, dynamic> j) => Order(
    id: '${j['id']}',
    code: '${j['code'] ?? ''}',
    status: _status(j['status']),
    forMemberName: j['forMemberName'] as String?,
    pharmacistId: j['pharmacistId'] as String?,
    pharmacistName: j['pharmacistName'] as String?,
    pharmacyName: j['pharmacyName'] as String?,
    sessionId: j['sessionId'] as String?,
    deliveryAddress: j['deliveryAddress'] as String?,
    cancelReason: j['cancelReason'] as String?,
    deliveryIssueReason: j['deliveryIssueReason'] as String?,
    deliveryResolution: j['deliveryResolution'] as String?,
    deliveryResolutionNote: j['deliveryResolutionNote'] as String?,
    deliveryRefundStatus: j['deliveryRefundStatus'] as String?,
    deliveryRefundSimulated: j['deliveryRefundSimulated'] == true,
    pickup: j['deliveryMethod'] == 'PICKUP',
    deliveryFeeVnd: (j['deliveryFeeVnd'] as num?)?.toInt() ?? 0,
    subtotalVnd: (j['subtotalVnd'] as num?)?.toInt(),
    totalVnd: (j['totalVnd'] as num?)?.toInt(),
    createdAt: _readTime(j['createdAt']) ?? DateTime.now(),
    pricedAt: _readTime(j['pricedAt']),
    paidAt: _readTime(j['paidAt']),
    deliveredAt: _readTime(j['deliveredAt']),
    items: [for (final i in (j['items'] as List? ?? const [])) OrderItem.fromJson(Map<String, dynamic>.from(i as Map))],
    addedPlans: (j['addedPlans'] as num?)?.toInt(),
    scheduledPlans: (j['scheduledPlans'] as num?)?.toInt(),
    skippedMember: j['skippedMember'] == true,
    forMemberId: j['forMemberId'] as String?,
    userName: j['userName'] as String?,
    note: j['note'] as String?,
    prescriptionId: j['prescriptionId'] as String?,
    history: [for (final h in (j['history'] as List? ?? const [])) OrderHop.fromJson(Map<String, dynamic>.from(h as Map))],
  );

  static DateTime? _readTime(Object? value) =>
      value is String ? DateTime.tryParse(value)?.toLocal() : null;

  String get statusLabel => switch (status) {
    OrderStatus.pending => 'Chờ xác nhận',
    OrderStatus.accepted => 'Đang soạn',
    OrderStatus.awaitingPayment => 'Chờ thanh toán',
    OrderStatus.shipping => deliveryResolution == 'RETRY'
        ? (pickup ? 'Đã hẹn nhận lại' : 'Đang giao lại')
        : (pickup ? 'Sẵn sàng lấy' : 'Đang giao'),
    OrderStatus.deliveryFailed => 'Sự cố giao nhận đang được xử lý',
    OrderStatus.delivered => 'Đã giao',
    OrderStatus.cannotFulfil => pharmacistId == null ? 'Chưa có nhà thuốc nhận đơn này' : 'Nhà thuốc không xử lý được',
    OrderStatus.cancelled => deliveryResolution == 'REFUND' ? 'Đã đóng đơn' : 'Đã huỷ',
  };

  bool get hasPendingSubstitute => items.any((i) => i.substitute != null);
}

enum OrderAction { pay, cancel, received, transfer, complain }

/// DFOI-459: huỷ chỉ trước khi trả; đã trả thì khiếu nại (qua chat của đơn, S42 gắn order_id).
Set<OrderAction> orderActions(Order o) => switch (o.status) {
  OrderStatus.pending || OrderStatus.accepted => {OrderAction.cancel},
  OrderStatus.awaitingPayment => {OrderAction.pay, OrderAction.cancel},
  OrderStatus.cannotFulfil => {if (o.prescriptionId == null) OrderAction.transfer, OrderAction.cancel},
  // A reported delivery issue keeps "received" and complaints open: the parcel can still arrive.
  OrderStatus.shipping || OrderStatus.deliveryFailed => {OrderAction.received, if (o.sessionId != null) OrderAction.complain},
  OrderStatus.delivered => {if (o.sessionId != null) OrderAction.complain},
  OrderStatus.cancelled => {},
};

enum PharmacistOrderAction { accept, refuse, price, substitute, cancel, chat }

/// DFOI-457: chỉ dược sĩ đang giữ đơn mới làm gì được; đã trả tiền thì không huỷ (AC4).
Set<PharmacistOrderAction> pharmacistOrderActions(Order o, String? me) {
  if (me == null || o.pharmacistId != me) return {};
  final chat = {if (o.sessionId != null) PharmacistOrderAction.chat};
  return switch (o.status) {
    OrderStatus.pending => {PharmacistOrderAction.accept, PharmacistOrderAction.refuse},
    OrderStatus.accepted => {PharmacistOrderAction.price, if (o.prescriptionId == null) PharmacistOrderAction.substitute, PharmacistOrderAction.refuse,
        PharmacistOrderAction.cancel, ...chat},
    OrderStatus.awaitingPayment => {PharmacistOrderAction.cancel, ...chat},
    OrderStatus.shipping || OrderStatus.deliveryFailed || OrderStatus.delivered || OrderStatus.cannotFulfil => chat,
    OrderStatus.cancelled => {},
  };
}

/// "Gửi cho dược sĩ" (S65). Không có số tiền nào.
class OrderDraft {
  final String? forMemberId, deliveryAddress, note, prescriptionId, requestId;
  final bool pickup;
  final List<({String drugId, int quantity})> lines;
  final List<({int index, int quantity})> prescriptionLines;
  const OrderDraft({required this.pickup, required this.lines, this.forMemberId, this.deliveryAddress, this.note,
    this.prescriptionId, this.requestId, this.prescriptionLines = const []});
  Map<String, Object?> toJson() => {
    'requestId': ?requestId,
    'forMemberId': ?forMemberId,
    'deliveryMethod': pickup ? 'PICKUP' : 'DELIVERY',
    if (!pickup) 'deliveryAddress': ?deliveryAddress,
    'note': ?note,
    'prescriptionId': ?prescriptionId,
    'items': prescriptionId == null
        ? [for (final l in lines) {'drugId': l.drugId, 'quantity': l.quantity}]
        : [for (final l in prescriptionLines) {'prescriptionLine': l.index, 'quantity': l.quantity}],
  };
}

typedef OrderPriceLine = ({String id, int? unitPriceVnd, bool available});

/// DFOI-498: phí giao hàng 0–100.000₫ — cùng luật với ràng buộc của migration 179.
const maxDeliveryFeeVnd = 100000;

String? deliveryFeeError(String? value) {
  final fee = int.tryParse(value?.trim() ?? '');
  return fee == null || fee < 0 || fee > maxDeliveryFeeVnd
      ? 'Nhập phí giao hàng từ 0 đến 100.000 ₫.'
      : null;
}

abstract interface class PrescriptionOrderPricing {
  Future<Order> pricePrescription(String id, List<OrderPriceLine> lines, int deliveryFeeVnd, Map<String, String> packaging);
}

class OrderCheckout {
  final String paymentId;
  final Uri url;
  const OrderCheckout(this.paymentId, this.url);
}

class OrderFailure implements Exception {
  final int status;
  final String error;
  const OrderFailure(this.status, [this.error = '']);
  String get message => switch ((status, error)) {
    (0, _) => 'Không kết nối được máy chủ. Kiểm tra mạng và thử lại.',
    (401, _) => 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.',
    (409, 'a paid order cannot be cancelled') => 'Đơn đã thanh toán không huỷ được. Có vấn đề thì gửi khiếu nại.',
    (409, 'a substitute is waiting for the customer') => 'Còn đề nghị thay thuốc đang chờ khách trả lời.',
    (409, 'drug already on the order') => 'Thuốc này đã có trong đơn.',
    (400, 'only active OTC drugs can be ordered online' ||
        'only active OTC drugs can be paid online') =>
      'Đơn có thuốc không thể mua online. Chỉ thuốc không kê đơn còn lưu hành mới có thể đặt mua.',
    (400, 'only active OTC drugs can be substituted') =>
      'Chỉ có thể chọn thuốc không kê đơn còn lưu hành để thay thế.',
    (400, 'delivery address required') => 'Nhập địa chỉ giao hàng.',
    (400, 'reason required') => 'Cần nhập lý do.',
    (400, 'quoted order total too large') => 'Đơn vượt giới hạn thanh toán. Hãy giảm số lượng thuốc.',
    (400, 'prescription packaging required') => 'Nhập quy cách bán cho từng thuốc có bán.',
    (400, 'only approved prescription lines can be ordered online') =>
      'Toa có thuốc chưa được duyệt mua online. Hãy mở lại kết quả toa.',
    (409, 'prescription pharmacist unavailable') => 'Nhà thuốc đã tư vấn hiện không thể nhận đơn.',
    (400, 'every available line needs a price') => 'Nhập giá cho mọi thuốc có bán.',
    (400, 'at least one line must be available') => 'Đơn cần ít nhất một thuốc có bán.',
    (409, _) => 'Đơn vừa đổi trạng thái. Kéo xuống để tải lại.',
    (404, _) => 'Không tìm thấy đơn.',
    (503, _) => 'Cổng thanh toán tạm thời không dùng được. Chọn cổng khác.',
    _ => 'Có lỗi xảy ra. Vui lòng thử lại.',
  };
  @override
  String toString() => 'OrderFailure($status, $error)';
}

/// Một trang của `GET /api/v1/orders` (DFOI-472, migration 155). [next] null = hết;
/// truyền nó làm `before` để đọc trang sau.
class OrderPage {
  static const size = 20;
  final List<Order> items;
  final String? next;
  const OrderPage(this.items, [this.next]);
}

abstract class OrderApi {
  /// [status]: các trạng thái cách nhau dấu phẩy, null = tất cả.
  Future<OrderPage> mine({String? status, String? before});
  Future<Order> detail(String id);
  Future<Order> cancel(String id);
  Future<Order> transfer(String id);
  Future<Order> received(String id);
  Future<OrderCheckout> checkout(String id, String gateway);
  Future<Order> create(OrderDraft draft);
  Future<Order> answerSubstitute(String id, String itemId, bool accept);

  /// `GET /payments/{id}`: PENDING / PAID / FAILED / CANCELLED / REFUND_PENDING…
  Future<String> paymentStatus(String paymentId);
}

/// Phía dược sĩ (p59/p60).
abstract class PharmacistOrderApi {
  /// [status] như [OrderApi.mine], thêm `GONE` = đơn đã rời mình.
  Future<OrderPage> pharmacistOrders({String? status, String? before});
  Future<Order> detail(String id);
  Future<Order> accept(String id);
  Future<Order> refuse(String id, String reason);
  Future<Order> price(String id, List<OrderPriceLine> lines, int deliveryFeeVnd);
  Future<Order> cancelWithReason(String id, String reason);
  Future<Order> proposeSubstitute(String id, String itemId, {required String drugId, required int quantity, String? note});
}

abstract interface class OrderDeliveryReporting {
  Future<Order> reportDeliveryIssue(String id, String reason);
}

class HttpOrderApi implements OrderApi, PharmacistOrderApi, PrescriptionOrderPricing, OrderDeliveryReporting {
  final http.Client client;
  final Uri baseUrl;
  final ConsultationIdentity? Function() identity;
  HttpOrderApi({required this.client, required this.baseUrl, required this.identity});

  static const _base = '/api/v1/orders';

  Future<OrderPage> _page(String role, String? status, String? before) async {
    final j = await _send('GET', Uri(path: _base, queryParameters: {
      'role': role,
      'limit': '${OrderPage.size}',
      'status': ?status,
      'before': ?before,
    }).toString());
    return OrderPage([
      for (final i in (j['items'] as List? ?? const [])) Order.fromJson(Map<String, dynamic>.from(i as Map)),
    ], j['next'] as String?);
  }

  @override
  Future<OrderPage> mine({String? status, String? before}) => _page('USER', status, before);
  @override
  Future<Order> detail(String id) async => Order.fromJson(await _send('GET', '$_base/$id'));
  @override
  Future<Order> cancel(String id) async => Order.fromJson(await _send('POST', '$_base/$id/cancel'));
  @override
  Future<Order> transfer(String id) async => Order.fromJson(await _send('POST', '$_base/$id/transfer'));
  @override
  Future<Order> received(String id) async => Order.fromJson(await _send('POST', '$_base/$id/received'));
  @override
  Future<Order> reportDeliveryIssue(String id, String reason) async =>
      Order.fromJson(await _send('POST', '$_base/$id/delivery-issue', {'reason': reason}));
  @override
  Future<OrderCheckout> checkout(String id, String gateway) async {
    final j = await _send('POST', '$_base/$id/checkout', {'gateway': gateway});
    return OrderCheckout('${j['paymentId']}', Uri.parse('${j['checkoutUrl']}'));
  }

  @override
  Future<String> paymentStatus(String paymentId) async => '${(await _send('GET', '/payments/$paymentId'))['status']}';

  @override
  Future<Order> create(OrderDraft draft) async => Order.fromJson(await _send('POST', _base, draft.toJson()));
  @override
  Future<Order> answerSubstitute(String id, String itemId, bool accept) async =>
      Order.fromJson(await _send('POST', '$_base/$id/items/$itemId/substitute/answer', {'accept': accept}));
  @override
  Future<OrderPage> pharmacistOrders({String? status, String? before}) => _page('PHARMACIST', status, before);
  @override
  Future<Order> accept(String id) async => Order.fromJson(await _send('POST', '$_base/$id/accept'));
  @override
  Future<Order> refuse(String id, String reason) async =>
      Order.fromJson(await _send('POST', '$_base/$id/refuse', {'reason': reason}));
  @override
  Future<Order> price(String id, List<OrderPriceLine> lines, int deliveryFeeVnd) =>
      pricePrescription(id, lines, deliveryFeeVnd, const {});
  @override
  Future<Order> pricePrescription(String id, List<OrderPriceLine> lines, int deliveryFeeVnd, Map<String, String> packaging) async =>
      Order.fromJson(await _send('POST', '$_base/$id/price', {
        'items': [
          for (final l in lines)
            {
              'id': l.id,
              if (l.available) 'unitPriceVnd': l.unitPriceVnd,
              'available': l.available,
              'packaging': ?packaging[l.id],
            },
        ],
        'deliveryFeeVnd': deliveryFeeVnd,
      }));
  @override
  Future<Order> cancelWithReason(String id, String reason) async =>
      Order.fromJson(await _send('POST', '$_base/$id/cancel', {'reason': reason}));
  @override
  Future<Order> proposeSubstitute(String id, String itemId, {required String drugId, required int quantity, String? note}) async =>
      Order.fromJson(await _send('POST', '$_base/$id/items/$itemId/substitute',
          {'drugId': drugId, 'quantity': quantity, 'note': ?note}));

  Future<Map<String, dynamic>> _send(String method, String path, [Map<String, Object?>? body]) async {
    final actor = identity();
    if (actor == null) throw const OrderFailure(401);
    final http.Response res;
    try {
      final uri = baseUrl.resolve(path);
      final headers = {'Authorization': 'Bearer ${actor.accessToken}', 'Content-Type': 'application/json'};
      // Render ngủ dậy mất ~30 s.
      res = await (method == 'POST'
              ? client.post(uri, headers: headers, body: jsonEncode(body ?? const <String, Object?>{}))
              : client.get(uri, headers: headers))
          .timeout(const Duration(seconds: 45));
    } catch (_) {
      throw const OrderFailure(0);
    }
    Map<String, dynamic>? j;
    try {
      j = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {}
    if (res.statusCode < 200 || res.statusCode >= 300 || j == null) {
      throw OrderFailure(res.statusCode, '${j?['error'] ?? ''}');
    }
    return j;
  }
}

final HttpOrderApi orderApi = HttpOrderApi(
  client: consultationRepository.client,
  baseUrl: consultationRepository.baseUrl,
  identity: consultationRepository.identity,
);

/// DFOI-460: id của đơn vừa có push lúc app đang mở — p59 / S66 đang mở tải lại.
final ValueNotifier<String?> orderPushes = ValueNotifier(null);
