import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

/// Id ngẫu nhiên của bản cài này (DFOI-362, migration 091): địa chỉ push theo máy (`user_devices`) và
/// máy nào đã nghe cuộc gọi (`call_records.callee_device`). Gỡ app / xoá dữ liệu thì thành máy mới.
const _key = 'push_device_id_v1';
String? _cached;

Future<String> deviceId() async {
  if (_cached != null) return _cached!;
  final prefs = await SharedPreferences.getInstance();
  var id = prefs.getString(_key);
  if (id == null) {
    final r = Random.secure();
    id = List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    await prefs.setString(_key, id);
  }
  return _cached = id;
}
