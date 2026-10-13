// Group D — Instant consultation intake (UC 64 respond, UC 66 call queue).
// BR-63: only an approved, non-suspended, On-Duty pharmacist gets these.
// BR-68: text requests never enter the voice/video queue.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../design.dart';
import 'consult_room.dart' show ActiveConsultations;

/// 15 · Yêu cầu tư vấn tức thì · 18 giây — accept or reject (UC 64).
/// The countdown is real: it decrements once a second, pulses at 5s, and on
/// expiry the offer forwards to the next pharmacist (back to the console).
class P15ConsultRequest extends StatefulWidget {
  const P15ConsultRequest({super.key});
  @override
  State<P15ConsultRequest> createState() => _P15ConsultRequestState();
}

class _P15ConsultRequestState extends State<P15ConsultRequest> {
  static const _total = 18;
  int _left = _total;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _left--);
      if (_left == 5) HapticFeedback.heavyImpact();
      if (_left <= 0) {
        _t?.cancel();
        goRoot(context, 'p11'); // timeout auto-forwards and counts as a miss
      }
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  Widget _chip(String text, {bool alert = false}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: alert ? T.redTint : T.onInk14,
          border: alert ? null : Border.all(color: T.onInk30),
        ),
        child: Text(text,
            style: serif(11.5, color: alert ? T.redDeepest : T.onInk)),
      );

  // ponytail: Expanded — the two stats share the row width like the CSS flex row.
  Widget _footStat(String label, String value, {Color color = T.onInk}) => Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            microLabel(label, color: T.onInk60, size: 9.5, track: 0.14),
            const SizedBox(height: 3),
            Text(value, style: serif(16, weight: FontWeight.w600, color: color)),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) => PScreen(
        bg: T.deep,
        top: Container(color: T.deep, child: const StatusBar()),
        padding: const EdgeInsets.fromLTRB(24, 26, 24, 16),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: microLabel('Instant request · UC 64',
                      color: T.accent, size: 10, track: 0.2),
                ),
                Container(
                    width: 7,
                    height: 7,
                    decoration:
                        const BoxDecoration(color: T.accent, shape: BoxShape.circle)),
                const SizedBox(width: 7),
                microLabel('Ưu tiên bạn', color: T.onInk70, size: 11, track: 0.1),
              ],
            ),
            const SizedBox(height: 22),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text('${_left < 0 ? 0 : _left}',
                    style: serif(74,
                        weight: FontWeight.w600,
                        height: 0.9,
                        spacing: -2.96,
                        color: T.onInk,
                        tabular: true)),
                const SizedBox(width: 12),
                Text('giây\nđể phản hồi',
                    style: serif(14, height: 1.3, color: T.onInk70)),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              height: 4,
              color: T.onInk22,
              child: FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: (_left / _total).clamp(0.0, 1.0),
                child: Container(color: T.accent),
              ),
            ),
            const SizedBox(height: 26),
            Container(height: 1, color: const Color(0x47F3F2F2)),
            const SizedBox(height: 18),
            Row(
              children: [
                const Avatar('NL',
                    size: 56, fill: T.onInk14, border: T.onInk45, text: T.onInk),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Nguyễn Thị Lan · 68 tuổi',
                          style: serif(20, weight: FontWeight.w600, color: T.onInk)),
                      const SizedBox(height: 4),
                      microLabel('Nữ · ĐTĐ type 2 · Tăng huyết áp',
                          color: T.accent, size: 12, track: 0.09),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            microLabel('Lý do cần tư vấn', color: T.onInk60, size: 9.5, track: 0.16),
            const SizedBox(height: 7),
            Text(
                '"Bác sĩ mới kê thêm Amlodipin, tôi đang uống Metformin và Aspirin. Uống chung có sao không ạ?"',
                style: serif(16, height: 1.5, color: T.onInk)),
            const SizedBox(height: 14),
            chips([
              _chip('4 thuốc đang dùng'),
              _chip('Dị ứng Penicillin', alert: true),
              _chip('AI đã gắn cờ 1 tương tác'),
            ]),
            const SizedBox(height: 20),
            Container(height: 1, color: const Color(0x47F3F2F2)),
            const SizedBox(height: 16),
            Row(
              children: [
                _footStat('Hình thức', 'Gọi video'),
                const SizedBox(width: 22),
                _footStat('Tính tiền', '30.000 đ / phiên', color: T.accent),
              ],
            ),
          ],
        ),
        footer: Column(
          children: [
            Btn('Chấp nhận',
                bg: T.accent,
                fg: T.deep,
                pad: 17,
                size: 16,
                onTap: () => go(context, 'p18')),
            const SizedBox(height: 10),
            Btn('Từ chối yêu cầu',
                bg: Colors.transparent,
                fg: T.onInk,
                border: T.onInk45,
                pad: 14,
                size: 14,
                onTap: () => go(context, 'p16')),
            const SizedBox(height: 10),
            Text('Hết 18 giây, yêu cầu được trả về để bệnh nhân chọn dược sĩ khác. Bạn đang bận gọi thì bệnh nhân xếp vào hàng đợi.',
                textAlign: TextAlign.center,
                style: serif(11, height: 1.5, color: T.onInk60)),
          ],
        ),
      );
}

/// 16 · Từ chối yêu cầu — reject reasons (UC 64).
class P16RejectReasons extends StatelessWidget {
  const P16RejectReasons({super.key});

  Widget _reason(BuildContext context, dynamic icon, String label,
          {bool first = false, bool alert = false}) =>
      GestureDetector(
        onTap: () => goRoot(context, 'p11'),
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            border: Border(
              top: first ? const BorderSide(color: T.ink) : BorderSide.none,
              bottom: const BorderSide(color: T.n300),
            ),
          ),
          child: Row(
            children: [
              PhosphorIcon(icon, size: 21, color: alert ? T.red : T.primary),
              const SizedBox(width: 12),
              Expanded(child: Text(label, style: serif(15))),
              const PhosphorIcon(PhosphorIconsDuotone.arrowRight, size: 16, color: T.n600),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => PScreen(
        top: PharmTopBar(
          kicker: 'Decline case · UC-PHAR-05',
          title: 'Vì sao bạn từ chối ca này?',
          back: true,
          onBack: () => back(context),
        ),
        padding: const EdgeInsets.fromLTRB(T.pageH, 18, T.pageH, 16),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            body(
                'Lý do giúp hệ thống ghép ca đúng chuyên môn hơn. Ca sẽ chuyển ngay cho dược sĩ kế tiếp.'),
            const SizedBox(height: 14),
            _reason(context, PhosphorIconsDuotone.userFocus, 'Ngoài chuyên môn của tôi',
                first: true),
            _reason(context, PhosphorIconsDuotone.clockCountdown, 'Đang bận ca khác'),
            _reason(context, PhosphorIconsDuotone.wifiSlash, 'Mạng yếu, không gọi được'),
            _reason(context, PhosphorIconsDuotone.shieldWarning,
                'Xung đột lợi ích · người quen',
                alert: true),
            _reason(context, PhosphorIconsDuotone.firstAid,
                'Ca cần bác sĩ, không phải dược sĩ',
                alert: true),
            const SizedBox(height: 18),
            Panel.alert('',
                icon: PhosphorIconsDuotone.info,
                child: RichText(
                  text: TextSpan(
                    style: serif(12, height: 1.5, color: T.redDeepest),
                    children: [
                      const TextSpan(text: 'Bạn đã từ chối '),
                      TextSpan(
                          text: '4 ca',
                          style: serif(12,
                              weight: FontWeight.w600,
                              height: 1.5,
                              color: T.redDeepest)),
                      const TextSpan(
                          text:
                              ' trong tuần này. Từ ca thứ 7, mức ưu tiên ghép ca của bạn giảm trong 7 ngày.'),
                    ],
                  ),
                )),
          ],
        ),
        footer: Btn('Quay lại lời mời',
            bg: Colors.transparent,
            fg: T.ink,
            border: T.ink,
            pad: 12,
            size: 13.5,
            onTap: () => back(context)),
      );
}

/// 17 · Hàng đợi gọi — Users waiting for an instant voice/video consultation,
/// in queue order (UC 66). Text sessions are listed separately, never queued.
/// Tab **Hàng đợi**.
class P17CallQueue extends StatelessWidget {
  const P17CallQueue({super.key});

  Widget _case(BuildContext context,
          {required String initials,
          required String name,
          required String id,
          required String topic,
          required List<Widget> tags,
          required String to,
          bool first = false,
          Color fill = T.tint2,
          Color text = T.deep}) =>
      GestureDetector(
        onTap: () => go(context, to),
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 13),
          decoration: BoxDecoration(
            border: Border(
              top: first ? const BorderSide(color: T.ink) : BorderSide.none,
              bottom: const BorderSide(color: T.n300),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Avatar(initials, size: 40, fill: fill, border: null, text: text),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Flexible(
                            child: Text(name,
                                overflow: TextOverflow.ellipsis,
                                style: serif(15, weight: FontWeight.w600))),
                        const SizedBox(width: 7),
                        Text(id, style: serif(11, color: T.n700)),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(topic, style: serif(12, color: T.n700)),
                    const SizedBox(height: 6),
                    Wrap(spacing: 6, runSpacing: 6, children: tags),
                  ],
                ),
              ),
              const Padding(
                padding: EdgeInsets.only(top: 11, left: 8),
                child: PhosphorIcon(PhosphorIconsDuotone.arrowRight, size: 16, color: T.primary),
              ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => PScreen(
        bottom: const PharmTabBar(active: 'p17'),
        top: const PharmTopBar(
            kicker: 'Call queue · UC 66',
            title: 'Hàng đợi gọi',
            trailing: '2 đang chờ'),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const ActiveConsultations(),
            Container(
              decoration: BoxDecoration(
                border: Border.all(color: T.ink),
                borderRadius: BorderRadius.circular(2),
              ),
              child: Row(
                children: [
                  for (final (i, label)
                      in ['Hàng đợi gọi', 'Tin nhắn chờ', 'Hôm nay'].indexed)
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        color: i == 0 ? T.primary : null,
                        alignment: Alignment.center,
                        child: microLabel(label,
                            color: i == 0 ? T.ground : T.n700, size: 12, track: 0.06),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            _case(context,
                initials: 'PH',
                name: 'Phạm Đức Huy',
                id: 'Vị trí 1',
                topic: 'Gọi video · chờ 2 phút 14 giây',
                tags: const [Pill('Gọi video'), Pill.neutral('Gold')],
                to: 'p18',
                first: true),
            _case(context,
                initials: 'VN',
                name: 'Vũ Hồng Nhung',
                id: 'Vị trí 2',
                topic: 'Gọi thoại · chờ 47 giây',
                tags: const [Pill('Gọi thoại'), Pill.neutral('Gold')],
                to: 'p18',
                fill: T.n200,
                text: T.n800),
            const SizedBox(height: 6),
            const Panel.neutral(
                'Hàng đợi chỉ dành cho gọi thoại và gọi video. Bệnh nhân xem được vị trí của mình và rời hàng đợi bất cứ lúc nào trước khi cuộc gọi bắt đầu.'),
            const SectionHead('Tin nhắn đang chờ bạn trả lời', top: 18),
            _case(context,
                initials: 'NL',
                name: 'Nguyễn Thị Lan',
                id: '#2846',
                topic: 'Tương tác Amlodipin × Metformin',
                tags: const [Pill('Tin nhắn'), Pill.alert('Chờ 12 phút')],
                to: 'p19',
                fill: T.n200,
                text: T.n800),
            _case(context,
                initials: 'LT',
                name: 'Lê Thị Thu',
                id: '#2841',
                topic: 'Kháng sinh cho trẻ 6 tuổi',
                tags: const [Pill('Tin nhắn'), Pill.alert('Ghi chú chưa xong')],
                to: 'p26',
                fill: T.n200,
                text: T.n800),
            const SizedBox(height: 14),
            microLabel('Đã hoàn tất hôm nay'),
            const SizedBox(height: 8),
            KV('Trần V. Bình · #2838', money('9 phút · 30.000 đ', color: T.n700),
                kColor: T.ink, pad: 11),
            KV('Đỗ Minh An · #2836', money('14 phút · 30.000 đ', color: T.n700),
                kColor: T.ink, pad: 11),
            KV('Vũ H. Nhung · #2834 · nhắn tin', money('0 đ', color: T.n600),
                kColor: T.n600, pad: 11),
            const SizedBox(height: 12),
            NavRow('Lịch sử tư vấn đầy đủ', onTap: () => go(context, 'p34')),
          ],
        ),
        footer: footnote(
            'Tin nhắn nằm chờ tới khi bạn trả lời và không phát sinh thu nhập. Chỉ phiên có cuộc gọi thoại/video từ 1 phút mới được tính tiền.'),
      );
}

/// 18 · Đang kết nối bệnh nhân — the session opening (UC 70).
class P18Connecting extends StatelessWidget {
  const P18Connecting({super.key});

  Widget _step(dynamic icon, Color iconColor, String label, Color labelColor) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PhosphorIcon(icon, size: 20, color: iconColor),
            const SizedBox(width: 11),
            Expanded(child: Text(label, style: serif(14.5, color: labelColor))),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) => PScreen(
        bg: T.ink,
        top: Container(color: T.ink, child: const StatusBar()),
        padding: const EdgeInsets.fromLTRB(30, 40, 30, 20),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            microLabel('Connecting · UC-PHAR-05',
                color: T.accent, size: 10, track: 0.2),
            const SizedBox(height: 12),
            Text('Đã nhận ca\n#2846',
                style: serif(34,
                    weight: FontWeight.w600,
                    height: 1.06,
                    spacing: -0.68,
                    color: T.onInk)),
            const SizedBox(height: 20),
            Container(height: 1, color: const Color(0x47F3F2F2)),
            const SizedBox(height: 20),
            _step(PhosphorIconsDuotone.checkCircle, T.accent,
                'Giữ ca cho bạn · các dược sĩ khác đã được thông báo', T.onInk),
            _step(PhosphorIconsDuotone.checkCircle, T.accent,
                'Tải EMR và danh sách 4 thuốc đang dùng', T.onInk),
            _step(PhosphorIconsDuotone.circleNotch, T.accent,
                'Mở kênh chat real-time…', const Color(0xCCF3F2F2)),
            _step(PhosphorIconsDuotone.circle, const Color(0x66F3F2F2),
                'Bắt đầu tính giờ tư vấn', const Color(0x8CF3F2F2)),
            const SizedBox(height: 24),
            Container(
              height: 3,
              color: const Color(0x33F3F2F2),
              child: FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: 0.72,
                child: Container(color: T.accent),
              ),
            ),
            const SizedBox(height: 22),
            Text(
                'Bệnh nhân đã được thông báo tên và số CCHN của bạn. Mọi tin nhắn trong ca được lưu và có thể dùng khi khiếu nại.',
                style: serif(12.5, height: 1.55, color: const Color(0xA8F3F2F2))),
          ],
        ),
        footer: Padding(
          padding: const EdgeInsets.only(bottom: 24),
          child: Btn('Vào phòng tư vấn',
              bg: T.accent,
              fg: T.deep,
              pad: 16,
              size: 15,
              onTap: () => goRoot(context, 'p19')),
        ),
      );
}
