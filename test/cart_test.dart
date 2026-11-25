import 'package:drfamilyoi_mobile_pharmacist/features/orders/cart.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('adding the same drug twice raises its quantity; 0 removes it', () {
    final c = Cart();
    expect(c.add('d1', 'Paracetamol'), isTrue);
    c.add('d1', 'Paracetamol');
    expect(c.value.single.quantity, 2);
    c.setQuantity('d1', 0);
    expect(c.value, isEmpty);
  });

  test('a cart holds at most 30 drugs (order_create limit)', () {
    final c = Cart();
    for (var i = 0; i < 30; i++) {
      expect(c.add('d$i', 'T$i'), isTrue);
    }
    expect(c.add('d30', 'T30'), isFalse);
    expect(c.count, 30);
  });
}
