import 'package:flutter_test/flutter_test.dart';

import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/session.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/pharmacist_entry.dart';

void main() {
  test('chưa nộp hồ sơ thì mời đăng ký, đi tới bước thông tin hành nghề', () {
    final e = pharmacistEntryFor(PharmStage.user);
    expect(e.title, 'Hồ sơ dược sĩ');
    expect(e.subtitle, 'Bắt đầu đăng ký làm dược sĩ');
    expect(e.route, 'p03');
    expect(e.isSwitch, isFalse);
  });

  test('khách chưa đăng nhập nhìn giống người chưa nộp hồ sơ', () {
    expect(pharmacistEntryFor(PharmStage.guest).route, 'p03');
  });

  test('đang chờ duyệt thì báo trạng thái, đi tới màn chờ', () {
    final e = pharmacistEntryFor(PharmStage.pending);
    expect(e.title, 'Hồ sơ dược sĩ');
    expect(e.subtitle, 'Xem tiến độ xét duyệt');
    expect(e.route, 'p05');
    expect(e.isSwitch, isFalse);
  });

  test('bị từ chối thì mời nộp lại', () {
    final e = pharmacistEntryFor(PharmStage.rejected);
    expect(e.title, 'Hồ sơ dược sĩ');
    expect(e.subtitle, 'Xem lý do và nộp lại hồ sơ');
    expect(e.route, 'p05');
  });

  test('hồ sơ cần bổ sung hiển thị thao tác tương ứng', () {
    final e = pharmacistEntryFor(PharmStage.changesRequested);
    expect(e.title, 'Hồ sơ dược sĩ');
    expect(e.subtitle, 'Xem yêu cầu bổ sung và gửi lại hồ sơ');
    expect(e.route, 'p05');
  });

  test('đã duyệt thì thành nút chuyển chế độ', () {
    final e = pharmacistEntryFor(PharmStage.approved);
    expect(e.title, 'Chế độ dược sĩ');
    expect(e.subtitle, 'Mở bảng điều khiển dược sĩ');
    expect(e.route, 'p11');
    expect(e.isSwitch, isTrue);
  });

  test('bị tạm ngưng vẫn vào được, nhưng đúng màn tạm ngưng', () {
    final e = pharmacistEntryFor(PharmStage.suspended);
    expect(e.title, 'Chế độ dược sĩ');
    expect(e.subtitle, 'Xem thông tin tạm ngưng');
    expect(e.route, 'p49');
    expect(e.isSwitch, isTrue);
  });
}
