import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/pharmacist_repo.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/profile.dart';
import 'package:flutter_test/flutter_test.dart';

// DFOI-324 AC5/AC6: chuyển sang tài khoản người dùng không được lặng lẽ kết thúc ca hay phiên.
void main() {
  Future<PharmProfile> offDuty() async =>
      const PharmProfile(fullName: 'DS', licenceNumber: '1', onDuty: false);
  Future<PharmProfile> onDuty() async =>
      const PharmProfile(fullName: 'DS', licenceNumber: '1', onDuty: true);
  Future<int> none() async => 0;
  Future<int> one() async => 1;

  test('đang trong ca thì chặn', () async {
    expect(await userAccountBlocker(profile: onDuty, activeSessions: none),
        'Hãy ra ca trước khi chuyển sang tài khoản người dùng.');
  });

  test('còn phiên tư vấn đang mở thì chặn', () async {
    expect(await userAccountBlocker(profile: offDuty, activeSessions: one),
        'Bạn còn phiên tư vấn chưa kết thúc. Kết thúc phiên trước khi chuyển tài khoản.');
  });

  test('ngoài ca, không phiên nào thì cho qua', () async {
    expect(await userAccountBlocker(profile: offDuty, activeSessions: none), isNull);
  });

  test('không kiểm tra được thì chặn và mời thử lại', () async {
    expect(
        await userAccountBlocker(
            profile: () => Future<PharmProfile>.error('offline'), activeSessions: none),
        'Không kiểm tra được ca trực và phiên tư vấn. Vui lòng thử lại.');
  });
}
