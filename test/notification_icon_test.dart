// DFOI-315: thông báo (push FCM, chuông thuốc native, thông báo cục bộ) dùng icon DrFamilyOi, không phải
// logo Flutter. Android 5+ chỉ đọc kênh alpha của icon nhỏ: ảnh màu thành ô vuông xám.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

const _res = 'android/app/src/main/res';

void main() {
  test('icon thông báo trắng trên nền trong suốt, đủ 5 mật độ', () {
    const sizes = {'mdpi': 24, 'hdpi': 36, 'xhdpi': 48, 'xxhdpi': 72, 'xxxhdpi': 96};
    for (final MapEntry(key: density, value: px) in sizes.entries) {
      final file = File('$_res/drawable-$density/ic_notification.png');
      expect(file.existsSync(), isTrue, reason: density);
      final bytes = file.readAsBytesSync();
      // IHDR: rộng/cao ở byte 16–23, kiểu màu 6 = RGBA (có kênh alpha).
      final data = ByteData.sublistView(bytes);
      expect([data.getUint32(16), data.getUint32(20)], [px, px], reason: density);
      expect(bytes[25], 6, reason: '$density phải là RGBA');
    }
  });

  test('FCM ở nền / app đã tắt cũng dùng icon và màu thương hiệu', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifest, contains('com.google.firebase.messaging.default_notification_icon'));
    expect(manifest, contains('@drawable/ic_notification'));
    expect(manifest, contains('com.google.firebase.messaging.default_notification_color'));
    expect(manifest, contains('@color/notification_accent'));
  });

  test('không thông báo nào còn trỏ logo Flutter hay icon báo thức của hệ thống', () {
    final dart = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .where((f) => f.readAsStringSync().contains('@mipmap/ic_launcher'))
        .map((f) => f.path)
        .toList();
    expect(dart, isEmpty);
    final alarm = File('android/app/src/main/java/com/drfamilyoi/drfamilyoi_mobile_pharmacist/AlarmPlayer.java')
        .readAsStringSync();
    expect(alarm, isNot(contains('ic_lock_idle_alarm')));
    expect(alarm, contains('R.drawable.ic_notification'));
    expect(alarm, contains('setColor('));
  });

  test('launcher là icon adaptive có nền và tiền cảnh', () {
    expect(File('$_res/mipmap-anydpi-v26/ic_launcher.xml').readAsStringSync(), contains('ic_launcher_foreground'));
    expect(File('$_res/values/ic_launcher_background.xml').existsSync(), isTrue);
  });
}
