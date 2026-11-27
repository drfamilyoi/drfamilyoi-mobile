import 'package:flutter/widgets.dart';

import 'page_connection.dart';

// Read-only pages without a local data source can wait to start their first
// load. Editing, calls, and local medication tools retain their own controls.
const _customerReads = <String, (String, String)>{
  's13': (
    'Tuân thủ dùng thuốc',
    'Kết nối Internet để tải lịch sử dùng thuốc của thành viên.',
  ),
  's16': (
    'Theo dõi gia đình',
    'Kết nối Internet để tải lịch dùng thuốc của gia đình.',
  ),
  's40': (
    'Chỉ số sức khỏe',
    'Kết nối Internet để tải lịch sử chỉ số sức khỏe.',
  ),
  's49': ('Nhật ký dùng thuốc', 'Kết nối Internet để tải nhật ký dùng thuốc.'),
  's50': ('Lịch sử trò chuyện', 'Kết nối Internet để tải lịch sử trò chuyện.'),
  's51': ('Lịch hẹn của tôi', 'Kết nối Internet để tải lịch hẹn.'),
  's54': (
    'Lịch sử thanh toán',
    'Kết nối Internet để tải các khoản thanh toán tư vấn.',
  ),
  's66': ('Đơn thuốc của tôi', 'Kết nối Internet để tải đơn thuốc.'),
  's63': ('Mua thuốc', 'Kết nối Internet để tìm thuốc.'),
  's64': ('Mua thuốc', 'Kết nối Internet để xem thuốc.'),
  's65': ('Giỏ thuốc', 'Kết nối Internet để gửi đơn cho dược sĩ.'),
  's58': ('Hóa đơn tư vấn', 'Kết nối Internet để tải hóa đơn.'),
  's59': ('Thông báo', 'Kết nối Internet để tải thông báo mới.'),
  's62': (
    'Quyền dùng gói',
    'Kết nối Internet để tải quyền dùng gói của gia đình.',
  ),
};

const _pharmacistReads = <String, (String, String)>{
  'p09': ('Chứng chỉ', 'Kết nối Internet để tải danh sách chứng chỉ.'),
  'p14': ('Thống kê', 'Kết nối Internet để tải thống kê.'),
  'p15': ('Yêu cầu tư vấn', 'Kết nối Internet để tải yêu cầu tư vấn mới.'),
  'p17': ('Hàng đợi', 'Kết nối Internet để cập nhật hàng đợi.'),
  'p27': ('Đánh giá của tôi', 'Kết nối Internet để tải đánh giá.'),
  'p28': ('Lịch sử từng phiên', 'Kết nối Internet để tải lịch sử thu nhập.'),
  'p29': ('Thu nhập', 'Kết nối Internet để tải thông tin thu nhập.'),
  'p30': (
    'Lịch sử chuyển khoản',
    'Kết nối Internet để tải lịch sử chuyển khoản.',
  ),
  'p33': (
    'Chi tiết chuyển khoản',
    'Kết nối Internet để tải chi tiết chuyển khoản.',
  ),
  'p34': ('Lịch sử tư vấn', 'Kết nối Internet để tải các phiên tư vấn.'),
  'p43': ('Khiếu nại', 'Kết nối Internet để tải khiếu nại.'),
  'p46': ('Lịch hẹn', 'Kết nối Internet để tải lịch hẹn.'),
  'p59': ('Đơn thuốc', 'Kết nối Internet để tải đơn thuốc.'),
  'p47': ('Yêu cầu đặt lịch', 'Kết nối Internet để tải chi tiết lịch hẹn.'),
  'p52': (
    'Thu nhập phiên tư vấn',
    'Kết nối Internet để tải chi tiết thu nhập.',
  ),
  'p55': ('Thông báo', 'Kết nối Internet để tải thông báo mới.'),
  'p57': (
    'Hàng đợi đánh giá',
    'Kết nối Internet để tải các hồ sơ cần đánh giá.',
  ),
  'p58': ('Chi tiết đánh giá', 'Kết nối Internet để tải hồ sơ đánh giá.'),
};

Widget customerConnectionPage(String? route, Widget child) {
  // Login switches its body to the shared fallback and keeps its draft fields.
  if (route == 's02') return child;
  final read = _customerReads[route];
  return ConnectedPage(
    requiresConnection: read != null,
    title: read?.$1,
    offlineMessage:
        read?.$2 ??
        switch (route) {
          's14' ||
          's18' ||
          's25' => 'Bạn vẫn có thể xem nhắc thuốc và dữ liệu đã có trên máy.',
          's28' ||
          's29' ||
          's30' => 'Kết nối Internet để gửi câu hỏi mới cho trợ lý.',
          's11' ||
          's12' ||
          's52' ||
          's99' => 'Kết nối Internet để cập nhật nhóm hoặc xử lý lời mời.',
          's31' ||
          's32' ||
          's55' => 'Kết nối Internet để cập nhật dược sĩ hoặc đặt lịch tư vấn.',
          's03' ||
          's04' ||
          's05' ||
          's45' ||
          's60' ||
          's61' => 'Kết nối Internet để đăng nhập hoặc xác minh tài khoản.',
          _ =>
            'Bạn có thể tiếp tục xem nội dung đã tải. Kết nối Internet để cập nhật.',
        },
    child: child,
  );
}

Widget pharmacistConnectionPage(String? route, Widget child) {
  final read = _pharmacistReads[route];
  return ConnectedPage(
    requiresConnection: read != null,
    title: read?.$1,
    offlineMessage:
        read?.$2 ??
        switch (route) {
          'p11' ||
          'p12' ||
          'p13' ||
          'p45' => 'Kết nối Internet để cập nhật trạng thái ca trực.',
          'p18' ||
          'p19' ||
          'p22' => 'Kết nối Internet để gửi tin nhắn hoặc tiếp tục cuộc gọi.',
          'p24' ||
          'p25' ||
          'p26' => 'Kết nối Internet để lưu nội dung của phiên tư vấn.',
          'p08' || 'p10' || 'p32' =>
            'Kết nối Internet để lưu thay đổi. Bạn vẫn có thể xem nội dung đã tải.',
          _ =>
            'Bạn có thể tiếp tục xem nội dung đã tải. Kết nối Internet để cập nhật.',
        },
    child: child,
  );
}
