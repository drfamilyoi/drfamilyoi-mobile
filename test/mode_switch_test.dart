import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:drfamilyoi_mobile_pharmacist/mode_switch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('chưa chọn gì thì mặc định là chế độ người dùng', () async {
    expect(await lastModeWasPharmacist(), isFalse);
  });

  test('ghi rồi đọc lại ra đúng giá trị', () async {
    await rememberMode(pharmacist: true);
    expect(await lastModeWasPharmacist(), isTrue);

    await rememberMode(pharmacist: false);
    expect(await lastModeWasPharmacist(), isFalse);
  });
}
