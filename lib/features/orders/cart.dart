// DFOI-456 · Giỏ thuốc (S65): một giỏ cho cả app, chỉ trong bộ nhớ.
// ponytail: tắt app là mất giỏ; lưu SharedPreferences khi có người cần.
import 'package:flutter/foundation.dart';

import '../../core/request_id.dart';

class CartLine {
  final String drugId, name;
  final int quantity;
  final String? imageUrl, packaging, dosageForm, prescriptionId;

  /// 187: người dùng thuốc của toa (dòng từ toa mua hộ); null = người đặt.
  final String? forMemberId, forMemberName;
  final int? prescriptionLine, unitPriceVnd, quoteDeliveryFeeVnd;
  const CartLine(
    this.drugId,
    this.name,
    this.quantity, {
    this.imageUrl,
    this.packaging,
    this.dosageForm,
    this.prescriptionId,
    this.prescriptionLine,
    this.unitPriceVnd,
    this.quoteDeliveryFeeVnd,
    this.forMemberId,
    this.forMemberName,
  });

  CartLine withQuantity(
    int quantity, {
    String? imageUrl,
    String? packaging,
    String? dosageForm,
    int? unitPriceVnd,
    int? quoteDeliveryFeeVnd,
  }) => CartLine(
    drugId,
    name,
    quantity,
    imageUrl: imageUrl ?? this.imageUrl,
    packaging: packaging ?? this.packaging,
    dosageForm: dosageForm ?? this.dosageForm,
    prescriptionId: prescriptionId,
    prescriptionLine: prescriptionLine,
    unitPriceVnd: unitPriceVnd ?? this.unitPriceVnd,
    quoteDeliveryFeeVnd: quoteDeliveryFeeVnd ?? this.quoteDeliveryFeeVnd,
    forMemberId: forMemberId,
    forMemberName: forMemberName,
  );
}

class Cart extends ValueNotifier<List<CartLine>> {
  Cart() : super(const []);

  final _submissions = <String, String>{};

  String submissionId(String requestBody) => _submissions.putIfAbsent(requestBody, newRequestId);

  /// order_create nhận 1–30 dòng.
  static const maxLines = 30;

  /// Matches the order_items quantity constraint.
  static const maxQuantity = 1000;

  int quantityOf(String drugId) =>
      value.where((line) => line.drugId == drugId).firstOrNull?.quantity ?? 0;
  int get count => value.length;

  bool acceptsSource(String? prescriptionId) =>
      value.isEmpty || value.first.prescriptionId == prescriptionId;

  /// False if the cart has another source or would exceed either limit.
  bool add(
    String drugId,
    String name, {
    String? imageUrl,
    String? packaging,
    String? dosageForm,
    String? prescriptionId,
    int? prescriptionLine,
    int? unitPriceVnd,
    int? quoteDeliveryFeeVnd,
    String? forMemberId,
    String? forMemberName,
  }) {
    if (!acceptsSource(prescriptionId)) return false;
    final i = value.indexWhere((l) => l.drugId == drugId);
    if (i >= 0) {
      if (value[i].quantity >= maxQuantity) return false;
      setQuantity(
        drugId,
        value[i].quantity + 1,
        imageUrl: imageUrl,
        packaging: packaging,
        dosageForm: dosageForm,
        unitPriceVnd: unitPriceVnd,
        quoteDeliveryFeeVnd: quoteDeliveryFeeVnd,
      );
      return true;
    }
    if (value.length >= maxLines) return false;
    value = [
      ...value,
      CartLine(
        drugId,
        name,
        1,
        imageUrl: imageUrl,
        packaging: packaging,
        dosageForm: dosageForm,
        prescriptionId: prescriptionId,
        prescriptionLine: prescriptionLine,
        unitPriceVnd: unitPriceVnd,
        quoteDeliveryFeeVnd: quoteDeliveryFeeVnd,
        forMemberId: forMemberId,
        forMemberName: forMemberName,
      ),
    ];
    return true;
  }

  void setQuantity(
    String drugId,
    int quantity, {
    String? imageUrl,
    String? packaging,
    String? dosageForm,
    int? unitPriceVnd,
    int? quoteDeliveryFeeVnd,
  }) {
    if (quantity <= 0) {
      remove(drugId);
      return;
    }
    value = [
      for (final line in value)
        if (line.drugId == drugId)
          line.withQuantity(
            quantity.clamp(1, maxQuantity),
            imageUrl: imageUrl,
            packaging: packaging,
            dosageForm: dosageForm,
            unitPriceVnd: unitPriceVnd,
            quoteDeliveryFeeVnd: quoteDeliveryFeeVnd,
          )
        else
          line,
    ];
  }

  void remove(String drugId) => value = [
    for (final l in value)
      if (l.drugId != drugId) l,
  ];
  void clear() {
    _submissions.clear();
    value = const [];
  }
}

final cart = Cart();
