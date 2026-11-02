import 'package:flutter_test/flutter_test.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/rules.dart';

void main() {
  test('fee must be at least 50.000 and a multiple of 1.000', () {
    expect(feeError(null), 'Nhập giá tư vấn đề xuất.');
    expect(feeError(49000), 'Giá tối thiểu là 50.000 ₫/phiên.');
    expect(feeError(50500), 'Giá phải chia hết cho 1.000 ₫.');
    expect(feeError(50000), isNull);
    expect(feeError(70000), isNull);
  });

  test('take-home is 70% of the fee', () {
    expect(takeHomeVnd(50000), 35000);
    expect(takeHomeVnd(70000), 49000);
  });

  test('change percent with sign, one decimal when needed', () {
    expect(changePercentText(50000, 60000), '+20%');
    expect(changePercentText(60000, 50000), '−16.7%');
  });

  test('parses typed fee text', () {
    expect(parseFee('70.000'), 70000);
    expect(parseFee('70000 ₫'), 70000);
    expect(parseFee(''), isNull);
  });
}
