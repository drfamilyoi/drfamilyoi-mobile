import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_names.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('prefixes once and leaves generic or already-prefixed names alone', () {
    expect(pharmacistTitle('Hoàng Mai'), 'DS. Hoàng Mai');
    expect(pharmacistTitle('  Hoàng Mai '), 'DS. Hoàng Mai');
    expect(pharmacistTitle('DS. Hoàng Mai'), 'DS. Hoàng Mai');
    expect(pharmacistTitle('DS Hoàng Mai'), 'DS Hoàng Mai');
    expect(pharmacistTitle('ds. hoàng mai'), 'ds. hoàng mai');
    expect(pharmacistTitle(''), 'Dược sĩ');
    expect(pharmacistTitle('Dược sĩ'), 'Dược sĩ');
    expect(patientTitle('Nguyễn Văn A'), 'BN. Nguyễn Văn A');
    expect(patientTitle('Bệnh nhân'), 'Bệnh nhân');
    expect(patientTitle('Người dùng'), 'Người dùng');
    expect(patientTitle(''), 'Bệnh nhân');
  });
}
