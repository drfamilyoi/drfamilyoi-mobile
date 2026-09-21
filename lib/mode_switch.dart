// Chỗ duy nhất hai nửa app chạm nhau.
//
// Chế độ dược sĩ là một route toàn màn hình chứa MaterialApp riêng của nó, nên
// hai theme và hai bảng route giữ nguyên, và thoát ra chỉ là pop. Đổi lại,
// import phải có prefix: hai design.dart cùng khai báo T, serif, go.
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'pharmacist/app.dart' as pharm;

const _kLastModePharmacist = 'last_mode_pharmacist';

/// Khoá cho Navigator gốc của app người dùng.
///
/// Lần mở app vào thẳng chế độ dược sĩ vẫn phải đẩy chế độ đó LÊN TRÊN app
/// người dùng chứ không thay thế nó. Thay thế thì `PharmacistApp` thành widget
/// gốc, `rootNavigator: true` trỏ vào chính Navigator của nó, và dòng "chuyển
/// về chế độ người dùng" ở p36 không còn gì để pop — người dùng kẹt lại.
final rootNavigatorKey = GlobalKey<NavigatorState>();

/// Chế độ dùng lần trước. Chưa chọn bao giờ — máy mới, vừa cài lại — thì là
/// chế độ người dùng.
Future<bool> lastModeWasPharmacist() async {
  final prefs = await SharedPreferences.getInstance();
  return prefs.getBool(_kLastModePharmacist) ?? false;
}

Future<void> rememberMode({required bool pharmacist}) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setBool(_kLastModePharmacist, pharmacist);
}

/// Mở chế độ dược sĩ chồng lên app người dùng. Trả về khi người dùng thoát ra.
Future<void> enterPharmacistMode(BuildContext context,
    {String route = 'p11'}) async {
  await rememberMode(pharmacist: true);
  if (!context.mounted) return;
  await Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute(builder: (_) => pharm.PharmacistApp(initialRoute: route)),
  );
  // Về được tới đây nghĩa là đã pop khỏi chế độ dược sĩ.
  await rememberMode(pharmacist: false);
}

/// Mở thẳng chế độ dược sĩ ngay sau khung hình đầu của app người dùng.
///
/// Đi qua `enterPharmacistMode` để chỉ có một đường vào duy nhất: cùng một
/// ngăn xếp điều hướng dù người dùng tự chuyển chế độ hay app tự mở vào đó.
void openPharmacistModeOnLaunch({String route = 'p11'}) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    final context = rootNavigatorKey.currentContext;
    if (context != null) enterPharmacistMode(context, route: route);
  });
}
