// DFOI-456 · Giỏ thuốc (S65): một giỏ cho cả app, chỉ trong bộ nhớ.
// ponytail: tắt app là mất giỏ; lưu SharedPreferences khi có người cần.
import 'package:flutter/foundation.dart';

class CartLine {
  final String drugId, name;
  final int quantity;
  const CartLine(this.drugId, this.name, this.quantity);
}

class Cart extends ValueNotifier<List<CartLine>> {
  Cart() : super(const []);

  /// order_create nhận 1–30 dòng.
  static const maxLines = 30;
  int get count => value.length;

  /// false khi giỏ đã đủ 30 thuốc.
  bool add(String drugId, String name) {
    final i = value.indexWhere((l) => l.drugId == drugId);
    if (i >= 0) {
      setQuantity(drugId, value[i].quantity + 1);
      return true;
    }
    if (value.length >= maxLines) return false;
    value = [...value, CartLine(drugId, name, 1)];
    return true;
  }

  void setQuantity(String drugId, int quantity) {
    if (quantity <= 0) {
      remove(drugId);
      return;
    }
    value = [for (final l in value) l.drugId == drugId ? CartLine(l.drugId, l.name, quantity.clamp(1, 1000)) : l];
  }

  void remove(String drugId) => value = [for (final l in value) if (l.drugId != drugId) l];
  void clear() => value = const [];
}

final cart = Cart();
