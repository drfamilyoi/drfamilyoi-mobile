import 'package:flutter_test/flutter_test.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/notifications/inbox.dart';

DateTime vn(int y, int m, int d, [int h = 12, int min = 0]) => DateTime.utc(y, m, d, h - 7, min);

void main() {
  final now = vn(2026, 11, 2, 8);
  test('group headers on calendar days in VN time', () {
    expect(groupLabel(vn(2026, 11, 2, 0, 1), now), 'Hôm nay');
    expect(groupLabel(vn(2026, 11, 1, 23), now), 'Hôm qua');
    expect(groupLabel(vn(2026, 10, 29), now), '4 ngày trước');
    expect(groupLabel(vn(2026, 10, 3), now), '1 tháng trước');
    expect(groupLabel(vn(2026, 5, 2), now), '6 tháng trước');
    expect(groupLabel(vn(2026, 5, 1), now), 'Cũ hơn');
  });

  test('item time label uses elapsed time', () {
    expect(timeLabel(now.subtract(const Duration(seconds: 30)), now), 'Vừa xong');
    expect(timeLabel(now.subtract(const Duration(minutes: 5)), now), '5 phút trước');
    expect(timeLabel(vn(2026, 11, 1, 23), now), '9 giờ trước');
    expect(timeLabel(vn(2026, 11, 2 - 1, 7), now), 'Chủ Nhật, 01/11');
    expect(timeLabel(vn(2025, 12, 29), now), 'Thứ Hai, 29/12/2025');
  });

  test('badge text', () {
    expect(badgeText(0), isNull);
    expect(badgeText(7), '7');
    expect(badgeText(120), '99+');
  });
}
