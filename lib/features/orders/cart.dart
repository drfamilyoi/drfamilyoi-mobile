// DFOI-456 · Giỏ thuốc (S65): một giỏ cho cả app, chỉ trong bộ nhớ.
// ponytail: tắt app là mất giỏ; lưu SharedPreferences khi có người cần.
import 'package:flutter/foundation.dart';

class CartLine {
  final String drugId, name;
  final int quantity;
  final String? imageUrl, packaging, dosageForm;
  const CartLine(
    this.drugId,
    this.name,
    this.quantity, {
    this.imageUrl,
    this.packaging,
    this.dosageForm,
  });

  CartLine withQuantity(
    int quantity, {
    String? imageUrl,
    String? packaging,
    String? dosageForm,
  }) => CartLine(
    drugId,
    name,
    quantity,
    imageUrl: imageUrl ?? this.imageUrl,
    packaging: packaging ?? this.packaging,
    dosageForm: dosageForm ?? this.dosageForm,
  );
}

class Cart extends ValueNotifier<List<CartLine>> {
  Cart() : super(const []);

  /// order_create nhận 1–30 dòng.
  static const maxLines = 30;
  int get count => value.length;

  /// false khi giỏ đã đủ 30 thuốc.
  bool add(
    String drugId,
    String name, {
    String? imageUrl,
    String? packaging,
    String? dosageForm,
  }) {
    final i = value.indexWhere((l) => l.drugId == drugId);
    if (i >= 0) {
      setQuantity(
        drugId,
        value[i].quantity + 1,
        imageUrl: imageUrl,
        packaging: packaging,
        dosageForm: dosageForm,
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
  }) {
    if (quantity <= 0) {
      remove(drugId);
      return;
    }
    value = [
      for (final line in value)
        if (line.drugId == drugId)
          line.withQuantity(
            quantity.clamp(1, 1000),
            imageUrl: imageUrl,
            packaging: packaging,
            dosageForm: dosageForm,
          )
        else
          line,
    ];
  }

  void remove(String drugId) => value = [
    for (final l in value)
      if (l.drugId != drugId) l,
  ];
  void clear() => value = const [];
}

final cart = Cart();
