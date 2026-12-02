// Dòng "dược sĩ" trong màn hồ sơ đổi mặt theo trạng thái hành nghề.
//
// Tách phần quyết định ra khỏi widget để test được cả sáu trạng thái mà không
// phải dựng Supabase hay bơm một frame.
import '../../pharmacist/data/session.dart';

class PharmacistEntry {
  final String title;
  final String subtitle;

  /// Route trong bảng route của app dược sĩ, không phải của app người dùng.
  final String route;

  /// Đã là dược sĩ thật — dòng này là nút chuyển chế độ, không phải lời mời.
  final bool isSwitch;

  const PharmacistEntry({
    required this.title,
    required this.subtitle,
    required this.route,
    required this.isSwitch,
  });
}

PharmacistEntry pharmacistEntryFor(PharmStage stage) => switch (stage) {
  PharmStage.approved => const PharmacistEntry(
    title: 'Chế độ dược sĩ',
    subtitle: 'Mở bảng điều khiển dược sĩ',
    route: 'p11',
    isSwitch: true,
  ),
  PharmStage.suspended => const PharmacistEntry(
    title: 'Chế độ dược sĩ',
    subtitle: 'Xem thông tin tạm ngưng',
    route: 'p49',
    isSwitch: true,
  ),
  PharmStage.pending => const PharmacistEntry(
    title: 'Hồ sơ dược sĩ',
    subtitle: 'Xem tiến độ xét duyệt',
    route: 'p05',
    isSwitch: false,
  ),
  PharmStage.changesRequested => const PharmacistEntry(
    title: 'Hồ sơ dược sĩ',
    subtitle: 'Xem yêu cầu bổ sung và gửi lại hồ sơ',
    route: 'p05',
    isSwitch: false,
  ),
  PharmStage.rejected => const PharmacistEntry(
    title: 'Hồ sơ dược sĩ',
    subtitle: 'Xem lý do và nộp lại hồ sơ',
    route: 'p05',
    isSwitch: false,
  ),
  // Khách chưa đăng nhập nhìn giống người đã đăng nhập mà chưa nộp hồ sơ:
  // cả hai đều chưa có hồ sơ nào, và cả hai đều bắt đầu từ cùng một chỗ.
  PharmStage.guest || PharmStage.user => const PharmacistEntry(
    title: 'Hồ sơ dược sĩ',
    subtitle: 'Bắt đầu đăng ký làm dược sĩ',
    route: 'p03',
    isSwitch: false,
  ),
};
