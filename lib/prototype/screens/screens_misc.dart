// Groups I–L — Dược thư, Ví, Báo cáo, Hỗ trợ & Cài đặt (36–39, 41–44).
// Screen 40 (Chỉ số theo dõi / Vitals) removed per requirement.
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../design.dart';
export '../../screens/drug_dictionary/user_drug_screens.dart';
export '../../features/subscription/subscription_screens.dart' show S38, S39;
import '../../mode_switch.dart' show signOutEverywhere;

// 41 · Xuất báo cáo PDF (Report export).
class S41 extends StatelessWidget {
  const S41({super.key});
  @override
  Widget build(BuildContext context) {
    Widget check(String label, bool on) => Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300, width: 1))),
          child: Row(children: [
            PhosphorIcon(on ? PhosphorIconsDuotone.checkSquare : PhosphorIconsDuotone.square, size: 20, color: on ? T.green : T.n400),
            const SizedBox(width: 12),
            Text(label, style: serif(14.5)),
          ]),
        );
    return Screen(
      masthead: Masthead(kicker: 'BÁO CÁO · UC-48', title: 'Xuất báo cáo PDF', back: true, onBack: () => back(context)),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(child: Chip2('7 ngày')),
            const SizedBox(width: 10),
            Expanded(child: Chip2('30 ngày', selected: true)),
            const SizedBox(width: 10),
            Expanded(child: Chip2('90 ngày')),
          ]),
          const SectionLabel('NỘI DUNG ĐƯA VÀO BÁO CÁO'),
          check('Lịch sử tuân thủ thuốc', true),
          check('Danh sách đơn thuốc', true),
          check('Tiền sử dị ứng & bệnh mãn tính', true),
          check('Ghi chú của dược sĩ', true),
          check('Nhật ký khiếu nại', false),
          const InkRule(top: 20, bottom: 16),
          Row(children: [
            Container(width: 88, height: 88, padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: Colors.white, border: Border.all(color: T.ink, width: 1)), child: PhosphorIcon(PhosphorIconsDuotone.qrCode, size: 60, color: T.ink)),
            const SizedBox(width: 14),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Kèm mã QR xác thực', style: serif(14.5, weight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text('Bác sĩ quét để mở bản online gốc — chống giả mạo.', style: serif(12, color: T.n700, height: 1.45)),
            ])),
          ]),
          const SizedBox(height: 20),
          PrimaryButton('Tạo PDF (4 trang)'),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(border: Border.all(color: T.n400, width: 1), borderRadius: BorderRadius.circular(2)),
            child: Row(children: [
              PhosphorIcon(PhosphorIconsDuotone.filePdf, size: 24, color: T.red),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('bao-cao-an-duoc-30ngay.pdf', style: serif(13.5, weight: FontWeight.w600)),
                Text('312 KB · 04/08 12:40', style: serif(11.5, color: T.n600)),
              ])),
              PhosphorIcon(PhosphorIconsDuotone.shareNetwork, size: 22, color: T.green),
            ]),
          ),
        ],
      ),
    );
  }
}

// 42 · Gửi khiếu nại (Report issue).
class S42 extends StatelessWidget {
  const S42({super.key});
  @override
  Widget build(BuildContext context) {
    return Screen(
      masthead: Masthead(kicker: 'KHIẾU NẠI · UC-50', title: 'Gửi khiếu nại', back: true, onBack: () => go(context, 's44')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          microLabel('LOẠI', color: T.n600, size: 10),
          const SizedBox(height: 10),
          Wrap(spacing: 10, runSpacing: 10, children: [
            Chip2('Chất lượng tư vấn', selected: true),
            Chip2('Thanh toán'),
            Chip2('Kỹ thuật'),
            Chip2('Khác'),
          ]),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.only(bottom: 8),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.ink, width: 1))),
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text('Liên quan tới · Phiên DS. Hoàng Mai', style: serif(14)),
              PhosphorIcon(PhosphorIconsDuotone.caretDown, size: 18, color: T.n500),
            ]),
          ),
          const SizedBox(height: 20),
          Container(
            height: 118,
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(border: Border.all(color: T.n400, width: 1), borderRadius: BorderRadius.circular(2)),
            child: Text('Mô tả vấn đề (tối thiểu 20 ký tự)…', style: serif(13.5, color: T.n500)),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Container(width: 64, height: 64, decoration: BoxDecoration(border: Border.all(color: T.n400, width: 1, style: BorderStyle.solid)), child: PhosphorIcon(PhosphorIconsDuotone.plus, size: 22, color: T.n500)),
            const SizedBox(width: 12),
            Container(width: 64, height: 64, color: T.surface, child: PhosphorIcon(PhosphorIconsDuotone.images, size: 22, color: T.n400)),
          ]),
          const SectionLabel('KHIẾU NẠI TRƯỚC ĐÓ'),
          const InkRule(bottom: 4),
          HairlineRow(title: 'Lỗi thanh toán trùng', subtitle: '28/07 · Đã giải quyết', trailing: const Tag('Đã xong')),
          const SizedBox(height: 20),
          PrimaryButton('Gửi khiếu nại', onTap: () => go(context, 's44')),
          const SizedBox(height: 12),
          Text('Chúng tôi phản hồi trong vòng 24 giờ.', style: serif(11.5, color: T.n600)),
        ],
      ),
    );
  }
}

// 43 · Đồng bộ offline (Sync queue).
class S43 extends StatelessWidget {
  const S43({super.key});
  @override
  Widget build(BuildContext context) {
    Widget item(String action, String entity, {bool synced = false}) => Opacity(
          opacity: synced ? 0.6 : 1,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300, width: 1))),
            child: Row(children: [
              PhosphorIcon(synced ? PhosphorIconsDuotone.checkCircle : PhosphorIconsDuotone.clockCountdown, size: 20, color: synced ? T.green : T.red),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(action, style: serif(14.5, weight: FontWeight.w600)),
                Text(entity, style: serif(11.5, color: T.n600)),
              ])),
            ]),
          ),
        );
    return Screen(
      masthead: Masthead(kicker: 'ĐỒNG BỘ · UC-31', title: 'Đồng bộ offline', back: true, onBack: () => go(context, 's44')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Panel(
            bg: T.redTint,
            border: T.red,
            child: Row(children: [
              PhosphorIcon(PhosphorIconsDuotone.cloudSlash, size: 22, color: T.red),
              const SizedBox(width: 12),
              Expanded(child: Text('Đang ngoại tuyến — 3 thay đổi đang chờ đẩy lên máy chủ.', style: serif(13, color: T.redDeep, height: 1.45))),
            ]),
          ),
          const SectionLabel('HÀNG ĐỢI GHI'),
          item('Ghi nhận đã uống Insulin', 'dose_log · tạo offline'),
          item('Cập nhật hồ sơ dị ứng', 'health_profile · tạo offline'),
          item('Đổi giờ nhắc', 'reminder · 19:00 → 19:30'),
          item('Ghi nhận đã uống Metformin', 'dose_log · đã đồng bộ', synced: true),
          const SectionLabel('THIẾT BỊ CỦA BẠN'),
          const InkRule(bottom: 4),
          HairlineRow(leading: PhosphorIcon(PhosphorIconsDuotone.house, size: 20, color: T.n700), title: 'Android này', subtitle: 'Samsung A54', trailing: const Tag('Chờ sync', bg: T.redTint, fg: T.red)),
          HairlineRow(leading: PhosphorIcon(PhosphorIconsDuotone.house, size: 20, color: T.n700), title: 'Phiên web', subtitle: 'Chrome · máy tính', trailing: const Tag('Mới nhất 12:58')),
          const SizedBox(height: 12),
          Text('Báo thức đã tắt trên thiết bị khác qua FCM im lặng (UC-38).', style: serif(11.5, color: T.n600, height: 1.45)),
          const SizedBox(height: 20),
          PrimaryButton('Thử đồng bộ ngay', onTap: () => go(context, 's14')),
          const SizedBox(height: 12),
          Text('Xung đột giải quyết theo nguyên tắc ghi sau thắng (last-write-wins).', style: serif(11, color: T.n600, height: 1.45)),
        ],
      ),
    );
  }
}

// 44 · Cài đặt (Settings). Tab: Tôi. (No vitals entry per requirement.)
class S44 extends StatelessWidget {
  const S44({super.key});
  @override
  Widget build(BuildContext context) {
    return Screen(
      tab: 's07',
      masthead: Masthead(kicker: 'CÀI ĐẶT · UC-49', title: 'Cài đặt', back: true, onBack: () => go(context, 's07')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionLabel('THÔNG BÁO TUỲ CHỌN · UC-49'),
          const ToggleRow(title: 'Báo thức uống thuốc', rationale: 'Chạy cả khi không có mạng.', value: true),
          const ToggleRow(title: 'Cảnh báo bỏ liều cho chủ nhóm', rationale: 'Báo nếu thành viên bỏ liều sau 30 phút.', value: true),
          const ToggleRow(title: 'Tin nhắn tư vấn không bắt buộc', rationale: 'Nhắc đọc tin nhắn dược sĩ chưa xem.', value: true),
          const ToggleRow(title: 'Khuyến mãi & mẹo hằng ngày', value: false),
          const SectionLabel('THÔNG BÁO BẮT BUỘC'),
          const InkRule(bottom: 12),
          Panel(
            bg: T.greenTint,
            border: T.green,
            child: Text('Thông báo bảo mật, trạng thái gói dịch vụ và trạng thái phiên tư vấn luôn được gửi '
                'và không thể tắt.',
                style: serif(12.5, color: T.n800, height: 1.45)),
          ),
          const SectionLabel('ỨNG DỤNG'),
          HairlineRow(title: 'Ngôn ngữ', trailing: Text('Tiếng Việt · EN', style: serif(13, color: T.n600)), chevron: true),
          HairlineRow(title: 'Cỡ chữ', trailing: Text('Lớn', style: serif(13, color: T.n600)), chevron: true),
          HairlineRow(title: 'Đồng bộ & dữ liệu offline', trailing: const Tag('3 chờ', bg: T.redTint, fg: T.red), chevron: true, onTap: () => go(context, 's43')),
          HairlineRow(title: 'Khiếu nại', chevron: true, onTap: () => go(context, 's42')),
          HairlineRow(title: 'Quyền ứng dụng', chevron: true, onTap: () => go(context, 's06')),
          const SectionLabel('TÀI KHOẢN'),
          HairlineRow(title: 'Gói dịch vụ', subtitle: 'Gold Health · còn 18 ngày · UC-51/53', chevron: true, onTap: () => go(context, 's39')),
          HairlineRow(title: 'Tài khoản & bảo mật', subtitle: 'Mật khẩu, Google, xuất/xoá dữ liệu', chevron: true, onTap: () => go(context, 's53')),
          HairlineRow(title: 'Điều khoản & quyền riêng tư', chevron: true, onTap: () => go(context, 's47')),
          const SizedBox(height: 24),
          // UC-09 · đăng xuất, thu hồi phiên và access token. Chung một hàm
          // với nút đăng xuất bên chế độ dược sĩ — xem mode_switch.dart.
          SecondaryButton('Đăng xuất', border: T.red, text: T.red,
              onTap: () => signOutEverywhere(message: 'Đã đăng xuất.')),
          const SizedBox(height: 16),
          Center(child: Text('v1.0 · Prototype · Khoá/mở khoá tài khoản, duyệt dược sĩ và thống kê là chức năng admin web.', textAlign: TextAlign.center, style: serif(11, color: T.n600, height: 1.45))),
        ],
      ),
    );
  }
}
