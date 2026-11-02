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
          title: 'Chuyển sang chế độ dược sĩ',
          subtitle: 'Bảng trực, phiên tư vấn và thu nhập',
          route: 'p11',
          isSwitch: true,
        ),
      PharmStage.suspended => const PharmacistEntry(
          title: 'Tài khoản dược sĩ đang tạm ngưng',
          subtitle: 'Đăng nhập được, phần tư vấn bị khoá · BR-12',
          route: 'p49',
          isSwitch: true,
        ),
      PharmStage.pending || PharmStage.changesRequested => const PharmacistEntry(
          title: 'Hồ sơ dược sĩ đang chờ duyệt',
          subtitle: 'Admin thẩm định chứng chỉ và thông tin nhận tiền · BR-14',
          route: 'p05',
          isSwitch: false,
        ),
      PharmStage.rejected => const PharmacistEntry(
          title: 'Hồ sơ bị từ chối · nộp lại',
          subtitle: 'Xem lý do và nộp lại hồ sơ · UC-15',
          route: 'p05',
          isSwitch: false,
        ),
      // Khách chưa đăng nhập nhìn giống người đã đăng nhập mà chưa nộp hồ sơ:
      // cả hai đều chưa có hồ sơ nào, và cả hai đều bắt đầu từ cùng một chỗ.
      PharmStage.guest || PharmStage.user => const PharmacistEntry(
          title: 'Đăng ký làm dược sĩ',
          subtitle: 'Nộp chứng chỉ hành nghề & thông tin nhận tiền · UC-15',
          route: 'p03',
          isSwitch: false,
        ),
    };
