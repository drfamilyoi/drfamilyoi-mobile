import 'package:flutter_test/flutter_test.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/family/family_service.dart';

void main() {
  test('valid invite', () {
    final p = InvitePreview.fromJson({
      'status': 'OK', 'groupName': 'Nhà Khoa', 'hostName': 'Đỗ Khoa', 'memberCount': 3, 'capacity': 6,
    });
    expect(p.ok, isTrue);
    expect(p.groupName, 'Nhà Khoa');
    expect(p.hostName, 'Đỗ Khoa');
    expect(p.memberCount, 3);
    expect(p.capacity, 6);
  });

  test('invalid invite has only a status', () {
    final p = InvitePreview.fromJson({'status': 'INVITE_INVALID'});
    expect(p.ok, isFalse);
    expect(p.status, 'INVITE_INVALID');
    expect(p.groupName, isNull);
  });
}
