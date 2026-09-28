// Group G — Trợ lý AI (screens 28–30).
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../design.dart';

// 28 · Trợ lý AI · chat. Tab: Trợ lý.
class S28 extends StatelessWidget {
  const S28({super.key});

  Widget _incoming(Widget child) => Align(
        alignment: Alignment.centerLeft,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 300),
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          decoration: BoxDecoration(color: T.surface, borderRadius: BorderRadius.circular(2)),
          child: child,
        ),
      );
  Widget _outgoing(String text) => Align(
        alignment: Alignment.centerRight,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 300),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(color: T.green, borderRadius: BorderRadius.circular(2)),
          child: Text(text, style: serif(14, color: T.ground, height: 1.5)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Screen(
      tab: 's28',
      masthead: const Masthead(kicker: 'TRỢ LÝ · UC-43', title: 'Trợ lý DrFamilyOi', trailing: 'GEMINI'),
      padding: const EdgeInsets.fromLTRB(T.pageH, 16, T.pageH, 16),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // UC-44 · lối vào lịch sử hội thoại.
          GestureDetector(
            onTap: () => go(context, 's50'),
            behavior: HitTestBehavior.opaque,
            child: Row(children: [
              PhosphorIcon(PhosphorIconsDuotone.clockCounterClockwise, size: 18, color: T.n700),
              const SizedBox(width: 8),
              Expanded(child: Text('Lịch sử trò chuyện · 12 phiên', style: serif(13, color: T.n700))),
              PhosphorIcon(PhosphorIconsDuotone.caretRight, size: 15, color: T.n500),
            ]),
          ),
          const InkRule(top: 10, bottom: 14, color: T.n300),
          _incoming(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            microLabel('TRỢ LÝ', color: T.green, size: 9.5),
            const SizedBox(height: 6),
            Text('Chào bà Lan! Em có thể giải thích thuốc, kiểm tra tương tác và tạo lịch nhắc. Bà cần gì ạ?', style: serif(14, height: 1.5)),
          ])),
          const SizedBox(height: 11),
          _outgoing('Amoxicillin có dùng được với tôi không?'),
          const SizedBox(height: 11),
          _incoming(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            microLabel('TRỢ LÝ', color: T.green, size: 9.5),
            const SizedBox(height: 6),
            Text('Hồ sơ của bà có dị ứng Penicillin. Amoxicillin cùng nhóm beta-lactam nên có nguy cơ phản ứng chéo.', style: serif(14, height: 1.5)),
            const SizedBox(height: 8),
            Text('Không nên tự dùng — hãy hỏi dược sĩ.', style: serif(13.5, color: T.red, weight: FontWeight.w600, height: 1.4)),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              Chip2('Gặp dược sĩ', selected: true, onTap: () => go(context, 's31')),
              Chip2('Tra dược thư', onTap: () => go(context, 's36')),
            ]),
            const SizedBox(height: 10),
            const InkRule(bottom: 8, color: T.n300),
            // UC-45 · đánh giá câu trả lời của AI.
            Row(children: [
              Expanded(child: Text('Câu trả lời có hữu ích?', style: serif(11.5, color: T.n600))),
              const SizedBox(width: 8),
              PhosphorIcon(PhosphorIconsDuotone.thumbsUp, size: 18, color: T.green),
              const SizedBox(width: 14),
              PhosphorIcon(PhosphorIconsDuotone.thumbsDown, size: 18, color: T.n500),
              const SizedBox(width: 14),
              PhosphorIcon(PhosphorIconsDuotone.copySimple, size: 18, color: T.n500),
            ]),
          ])),
          const SizedBox(height: 11),
          _incoming(Container(
            decoration: const BoxDecoration(border: Border(left: BorderSide(color: T.green, width: 3))),
            padding: const EdgeInsets.only(left: 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              microLabel('TÁC VỤ TRỢ LÝ · UC-41', color: T.green, size: 9.5),
              const SizedBox(height: 6),
              Text('Em đã soạn lịch nhắc: Metformin 500mg · 20:00 · hằng ngày.', style: serif(14, height: 1.5)),
              const SizedBox(height: 8),
              GestureDetector(onTap: () => go(context, 's30'), child: Text('Xem & xác nhận →', style: serif(13.5, weight: FontWeight.w600, color: T.green))),
            ]),
          )),
          const SizedBox(height: 16),
          const InkRule(bottom: 12),
          Row(children: [
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(border: Border.all(color: T.n400, width: 1), borderRadius: BorderRadius.circular(2)),
                child: Text('Hỏi trợ lý…', style: serif(14, color: T.n500)),
              ),
            ),
            const SizedBox(width: 10),
            GestureDetector(
              onTap: () => go(context, 's29'),
              child: Container(width: 42, height: 42, decoration: const BoxDecoration(color: T.green, shape: BoxShape.circle), child: PhosphorIcon(PhosphorIconsDuotone.microphone, size: 20, color: T.ground)),
            ),
          ]),
        ],
      ),
    );
  }
}

// 29 · Nói bằng giọng nói (Voice input).
class S29 extends StatelessWidget {
  const S29({super.key});
  @override
  Widget build(BuildContext context) {
    final heights = <double>[26, 44, 68, 104, 82, 50, 92, 60, 104, 74, 40, 30];
    final ramp = [T.greenMid3, T.greenMid2, T.greenMid, T.green];
    return Screen(
      masthead: Masthead(kicker: 'GIỌNG NÓI · UC-43', title: 'Nói với trợ lý', back: true, onBack: () => go(context, 's28')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 20),
          SizedBox(
            height: 110,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                for (var i = 0; i < heights.length; i++)
                  Container(width: 6, height: heights[i], margin: const EdgeInsets.symmetric(horizontal: 4), decoration: BoxDecoration(color: ramp[i % 4], borderRadius: BorderRadius.circular(3))),
              ],
            ),
          ),
          const SizedBox(height: 32),
          Text('"Nhắc tôi uống Metformin lúc 8 giờ tối mỗi ngày"', style: serif(21, weight: FontWeight.w600, height: 1.3)),
          const SizedBox(height: 16),
          Text('Đang nghe… Nói tự nhiên, em sẽ tạo lịch nhắc cho bà.', style: serif(13, color: T.n600, height: 1.45)),
          const SizedBox(height: 40),
          Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            _circle(PhosphorIconsDuotone.x, 52, T.ink, false, () => go(context, 's28')),
            _circle(PhosphorIconsDuotone.stopCircle, 74, T.red, true, () => go(context, 's30')),
            _circle(PhosphorIconsDuotone.keyboard, 52, T.ink, false, () => go(context, 's28')),
          ]),
        ],
      ),
    );
  }

  Widget _circle(dynamic icon, double size, Color color, bool filled, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: filled ? color : null,
            shape: BoxShape.circle,
            border: filled ? null : Border.all(color: color, width: 1),
          ),
          child: PhosphorIcon(icon, size: size * 0.4, color: filled ? T.ground : color),
        ),
      );
}

// 30 · AI tạo lịch nhắc (Agent CRUD).
class S30 extends StatelessWidget {
  const S30({super.key});
  @override
  Widget build(BuildContext context) {
    Widget field(String k, String v, {Color color = T.ink}) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300, width: 1))),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text(k, style: serif(13, color: T.n700)),
            Text(v, style: serif(14, weight: FontWeight.w600, color: color)),
          ]),
        );
    return Screen(
      masthead: Masthead(kicker: 'TRỢ LÝ · UC-41', title: 'AI tạo lịch nhắc', back: true, onBack: () => go(context, 's28')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            color: T.surface,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              microLabel('BẠN ĐÃ NÓI', color: T.n600, size: 9.5),
              const SizedBox(height: 6),
              Text('"Nhắc tôi uống Metformin lúc 8 giờ tối mỗi ngày"', style: serif(14.5, italic: true, height: 1.5)),
            ]),
          ),
          const SizedBox(height: 20),
          Container(
            decoration: BoxDecoration(border: Border.all(color: T.ink, width: 1)),
            child: Column(children: [
              Container(width: double.infinity, color: T.green, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), child: microLabel('AI ĐÃ TRÍCH XUẤT', color: T.ground, size: 9.5)),
              field('Thuốc', 'Metformin 500mg'),
              field('Liều', '1 viên'),
              field('Giờ', '20:00'),
              field('Tần suất', 'Hằng ngày'),
              field('Hành động', 'CREATE reminder', color: T.green),
            ]),
          ),
          const SizedBox(height: 16),
          Panel(
            bg: T.greenTint,
            border: T.green,
            child: Text('Không xung đột với dị ứng hay 5 thuốc hiện tại. Nên uống cách Insulin tối thiểu 2 giờ.', style: serif(13, color: T.n800, height: 1.5)),
          ),
          const SectionLabel('NHẬT KÝ AGENT'),
          for (final log in [
            '12:04  parse_intent → create_reminder',
            '12:04  match_drug "Metformin" → id#MET500',
            '12:04  check_conflicts → none',
            '12:04  draft_reminder → 20:00 daily',
          ])
            Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(log, style: serif(10.5, color: T.n700, height: 1.5))),
          const SizedBox(height: 20),
          PrimaryButton('Xác nhận thêm lịch', onTap: () => go(context, 's18')),
          const SizedBox(height: 6),
          GhostButton('Sửa chi tiết', onTap: () => go(context, 's19')),
        ],
      ),
    );
  }
}
