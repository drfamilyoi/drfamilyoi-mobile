// DFOI-455/458/459 · Đơn thuốc (migration 133, BE /api/v1/orders). Mọi luật ở máy chủ; app chỉ hiện và gửi lệnh,
// không bao giờ gửi số tiền.
import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../consultation/consultation_repository.dart' show ConsultationIdentity;
import '../consultation/consultation_runtime.dart' show consultationRepository;

enum OrderStatus { pending, accepted, awaitingPayment, shipping, delivered, cannotFulfil, cancelled }

OrderStatus _status(Object? v) => switch (v) {
  'ACCEPTED' => OrderStatus.accepted,
  'AWAITING_PAYMENT' => OrderStatus.awaitingPayment,
  'SHIPPING' => OrderStatus.shipping,
  'DELIVERED' => OrderStatus.delivered,
  'CANNOT_FULFIL' => OrderStatus.cannotFulfil,
  'CANCELLED' => OrderStatus.cancelled,
  _ => OrderStatus.pending,
};

class OrderItem {
  final String id, name;
  final int quantity;
  final int? unitPriceVnd;
  final bool available;
  const OrderItem({required this.id, required this.name, required this.quantity, this.unitPriceVnd, this.available = true});
  factory OrderItem.fromJson(Map<String, dynamic> j) => OrderItem(
    id: '${j['id']}',
    name: '${j['name'] ?? ''}',
    quantity: (j['quantity'] as num?)?.toInt() ?? 0,
    unitPriceVnd: (j['unitPriceVnd'] as num?)?.toInt(),
    available: j['available'] != false,
  );
}

class Order {
  final String id, code;
  final OrderStatus status;
  final String? forMemberName, pharmacistId, pharmacistName, pharmacyName, sessionId, deliveryAddress, cancelReason;
  final bool pickup;
  final int deliveryFeeVnd;
  final int? subtotalVnd, totalVnd;
  final DateTime createdAt;
  final List<OrderItem> items;

  /// Chỉ có trong trả lời của "Đã nhận hàng": số thuốc vừa thêm vào danh sách thuốc.
  final int? addedPlans;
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
    this.pickup = false,
    this.deliveryFeeVnd = 0,
    this.subtotalVnd,
    this.totalVnd,
    required this.createdAt,
    this.items = const [],
    this.addedPlans,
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
    pickup: j['deliveryMethod'] == 'PICKUP',
    deliveryFeeVnd: (j['deliveryFeeVnd'] as num?)?.toInt() ?? 0,
    subtotalVnd: (j['subtotalVnd'] as num?)?.toInt(),
    totalVnd: (j['totalVnd'] as num?)?.toInt(),
    createdAt: DateTime.tryParse('${j['createdAt']}')?.toLocal() ?? DateTime.now(),
    items: [for (final i in (j['items'] as List? ?? const [])) OrderItem.fromJson(Map<String, dynamic>.from(i as Map))],
    addedPlans: (j['addedPlans'] as num?)?.toInt(),
  );

  String get statusLabel => switch (status) {
    OrderStatus.pending => 'Chờ xác nhận',
    OrderStatus.accepted => 'Đang soạn',
    OrderStatus.awaitingPayment => 'Chờ thanh toán',
    OrderStatus.shipping => pickup ? 'Sẵn sàng lấy' : 'Đang giao',
    OrderStatus.delivered => 'Đã giao',
    OrderStatus.cannotFulfil => pharmacistId == null ? 'Chưa có nhà thuốc nhận đơn này' : 'Nhà thuốc không xử lý được',
    OrderStatus.cancelled => 'Đã huỷ',
  };
}

enum OrderAction { pay, cancel, received, transfer, complain }

/// DFOI-459: huỷ chỉ trước khi trả; đã trả thì khiếu nại (qua chat của đơn, S42 gắn order_id).
Set<OrderAction> orderActions(Order o) => switch (o.status) {
  OrderStatus.pending || OrderStatus.accepted => {OrderAction.cancel},
  OrderStatus.awaitingPayment => {OrderAction.pay, OrderAction.cancel},
  OrderStatus.cannotFulfil => {OrderAction.transfer, OrderAction.cancel},
  OrderStatus.shipping => {OrderAction.received, if (o.sessionId != null) OrderAction.complain},
  OrderStatus.delivered => {if (o.sessionId != null) OrderAction.complain},
  OrderStatus.cancelled => {},
};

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
    (409, _) => 'Đơn vừa đổi trạng thái. Kéo xuống để tải lại.',
    (404, _) => 'Không tìm thấy đơn.',
    (503, _) => 'Cổng thanh toán tạm thời không dùng được. Chọn cổng khác.',
    _ => 'Có lỗi xảy ra. Vui lòng thử lại.',
  };
  @override
  String toString() => 'OrderFailure($status, $error)';
}

abstract class OrderApi {
  Future<List<Order>> mine();
  Future<Order> detail(String id);
  Future<Order> cancel(String id);
  Future<Order> transfer(String id);
  Future<Order> received(String id);
  Future<OrderCheckout> checkout(String id, String gateway);

  /// `GET /payments/{id}`: PENDING / PAID / FAILED / CANCELLED / REFUND_PENDING…
  Future<String> paymentStatus(String paymentId);
}

class HttpOrderApi implements OrderApi {
  final http.Client client;
  final Uri baseUrl;
  final ConsultationIdentity? Function() identity;
  HttpOrderApi({required this.client, required this.baseUrl, required this.identity});

  static const _base = '/api/v1/orders';

  @override
  Future<List<Order>> mine() async => [
    for (final i in ((await _send('GET', '$_base?role=USER'))['items'] as List? ?? const []))
      Order.fromJson(Map<String, dynamic>.from(i as Map)),
  ];
  @override
  Future<Order> detail(String id) async => Order.fromJson(await _send('GET', '$_base/$id'));
  @override
  Future<Order> cancel(String id) async => Order.fromJson(await _send('POST', '$_base/$id/cancel'));
  @override
  Future<Order> transfer(String id) async => Order.fromJson(await _send('POST', '$_base/$id/transfer'));
  @override
  Future<Order> received(String id) async => Order.fromJson(await _send('POST', '$_base/$id/received'));
  @override
  Future<OrderCheckout> checkout(String id, String gateway) async {
    final j = await _send('POST', '$_base/$id/checkout', {'gateway': gateway});
    return OrderCheckout('${j['paymentId']}', Uri.parse('${j['checkoutUrl']}'));
  }

  @override
  Future<String> paymentStatus(String paymentId) async => '${(await _send('GET', '/payments/$paymentId'))['status']}';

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

final OrderApi orderApi = HttpOrderApi(
  client: consultationRepository.client,
  baseUrl: consultationRepository.baseUrl,
  identity: consultationRepository.identity,
);
