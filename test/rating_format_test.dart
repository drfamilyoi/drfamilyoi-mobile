import 'package:flutter_test/flutter_test.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/rating_format.dart';

void main() {
  test('rating display matches decimal profile rounding at half-step boundaries', () {
    expect(consultationRatingText(4.85), '4.9');
    expect(consultationRatingText(4.35), '4.4');
    expect(consultationRatingText(4.05), '4.1');
    expect(consultationRatingText(4.83), '4.8');
    expect(consultationRatingText(3.94), '3.9');
    expect(consultationRatingText(5), '5.0');
    expect(consultationRatingText(double.nan), '–');
  });
}
