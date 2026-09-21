import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:drfamilyoi_mobile_pharmacist/mode_switch.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/app.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/design.dart' show back;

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

  testWidgets(
      'mở app vào thẳng chế độ dược sĩ thì app người dùng vẫn nằm dưới để pop về',
      (tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});

    // DrFamilyOiApp phải luôn là widget gốc — kể cả khi mở app thẳng vào chế
    // độ dược sĩ. Đây là điều bug cũ vi phạm: main.dart từng dựng thẳng
    // PharmacistApp làm widget gốc thay vì DrFamilyOiApp.
    await tester.pumpWidget(const DrFamilyOiApp());
    await tester.pump();
    expect(rootNavigatorKey.currentState!.canPop(), isFalse,
        reason: 'app người dùng mới mở, chưa có gì để pop');

    // Đây đúng là đường main.dart đi khi mở thẳng vào chế độ dược sĩ (Change
    // 3 của bản sửa lỗi này) — openPharmacistModeOnLaunch thay cho việc dựng
    // thẳng PharmacistApp làm widget gốc như trước.
    openPharmacistModeOnLaunch(route: 'p11');
    // addPostFrameCallback chỉ chạy sau một khung hình THỰC SỰ được vẽ. Ở app
    // thật, khung đầu tiên sau runApp() vẫn đang treo lúc gọi hàm này nên nó
    // tự nhận được callback. Trong widget test, khung đó đã vẽ xong và không
    // có gì đổi để tự lên lịch khung mới — phải tự ép một khung để mô phỏng
    // đúng thời điểm đó.
    WidgetsBinding.instance.scheduleFrame();
    await tester.pump();
    // Các màn p* có animation không bao giờ dừng nên không dùng được
    // pumpAndSettle — bơm thêm một khoảng để transition đẩy route xong.
    await tester.pump(const Duration(milliseconds: 300));

    // Đây là thứ hỏng dưới bug cũ: dựng thẳng PharmacistApp làm widget gốc
    // của toàn app khiến rootNavigatorKey — được gắn vào MaterialApp của
    // DrFamilyOiApp — không còn được build ra Navigator nào cả, nên
    // rootNavigatorKey.currentState là null (test sẽ ném lỗi ngay ở dòng
    // trên, hoặc ở dòng dưới). Sau khi sửa, DrFamilyOiApp luôn là gốc và chế
    // độ dược sĩ chỉ được đẩy lên trên nó, nên root Navigator luôn có route
    // dược sĩ để pop về.
    expect(rootNavigatorKey.currentState!.canPop(), isTrue);
  });

  testWidgets(
      'hết màn để lùi thì back() rời chế độ dược sĩ thay vì đứng im',
      (tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});

    await tester.pumpWidget(const DrFamilyOiApp());
    await tester.pump();

    // Đẩy một MaterialApp lồng lên trên, đúng hình dạng của chế độ dược sĩ.
    late BuildContext nestedContext;
    unawaited(Navigator.of(rootNavigatorKey.currentContext!).push(
      MaterialPageRoute(
        builder: (_) => MaterialApp(
          home: Builder(builder: (c) {
            nestedContext = c;
            return const SizedBox.shrink();
          }),
        ),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(rootNavigatorKey.currentState!.canPop(), isTrue);

    // Navigator lồng không còn gì để pop — back() phải rơi xuống navigator gốc.
    back(nestedContext);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(rootNavigatorKey.currentState!.canPop(), isFalse,
        reason: 'back() ở route đầu của app lồng phải thoát hẳn ra ngoài');
  });
}
