// Gia đình v2: vòng tiến độ của từng người + "Hôm nay của cả nhà" với vỉ thuốc thu nhỏ.
// Dùng ở tab Gia đình (S11) và S16 (đích của push bỏ liều).
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../features/family/family_service.dart' show MemberToday;
import '../features/rx/medication_tasks.dart';
import '../prototype/design.dart';
import 'today.dart' show BlisterCell;

String _initial(String name) {
  final last = name.trim().split(RegExp(r'\s+')).last;
  return last.isEmpty ? '?' : last.characters.first.toUpperCase();
}

({int taken, int missed, int total}) familyDoseCounts(List<TodayDose>? doses, DateTime now) => (
      taken: doses?.where((d) => d.isTaken).length ?? 0,
      missed: doses
              ?.where((d) => !d.isTaken && !d.isSkipped && d.outcomeAt(now) == DoseOutcome.missed)
              .length ??
          0,
      total: doses?.length ?? 0,
    );

/// Hàng vòng tiến độ: cung xanh = đã uống, cung đỏ = bỏ lỡ.
class FamilyRings extends StatelessWidget {
  final List<MemberToday> members;
  final DateTime now;
  final ValueChanged<MemberToday> onOpen;
  const FamilyRings({super.key, required this.members, required this.now, required this.onOpen});
  @override
  Widget build(BuildContext context) => SizedBox(
        height: 150,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: members.length,
          separatorBuilder: (_, _) => const SizedBox(width: 12),
          itemBuilder: (_, i) {
            final m = members[i];
            final c = familyDoseCounts(m.doses, now);
            return Semantics(
              button: !m.locked,
              label: '${m.name}, ${m.relationship}, '
                  '${m.locked ? 'đang tạm khoá' : '${c.taken} trên ${c.total} liều đã uống'}',
              excludeSemantics: true,
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: m.locked ? null : () => onOpen(m),
                child: Opacity(
                  opacity: m.locked ? .45 : 1,
                  child: SizedBox(
                    width: 80,
                    child: Column(children: [
                      SizedBox(
                        width: 64,
                        height: 64,
                        child: CustomPaint(
                          painter: _RingPainter(
                            taken: c.total == 0 ? 0 : c.taken / c.total,
                            missed: c.total == 0 ? 0 : c.missed / c.total,
                          ),
                          child: Center(
                            child: Avatar(_initial(m.name), size: 50, fill: T.shell, url: m.avatarUrl),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(m.name.split(' ').last,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: serif(15, weight: FontWeight.w600, height: 1.3)),
                      Text(m.relationship,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: serif(13, color: T.n700, height: 1.3)),
                      Text(m.locked ? 'Đang tạm khoá' : '${c.taken} / ${c.total} đã uống',
                          maxLines: 2,
                          textAlign: TextAlign.center,
                          style: serif(12, weight: FontWeight.w600, height: 1.3)),
                    ]),
                  ),
                ),
              ),
            );
          },
        ),
      );
}

class _RingPainter extends CustomPainter {
  final double taken, missed;
  const _RingPainter({required this.taken, required this.missed});
  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 4.0;
    final rect = Offset.zero & size;
    final arc = rect.deflate(stroke / 2);
    Paint p(Color c) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(arc, 0, 2 * math.pi, false, p(T.n300));
    const start = -math.pi / 2;
    if (taken > 0) canvas.drawArc(arc, start, 2 * math.pi * taken, false, p(T.green));
    if (missed > 0) canvas.drawArc(arc, start + 2 * math.pi * taken, 2 * math.pi * missed, false, p(T.red));
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.taken != taken || old.missed != missed;
}

/// "Hôm nay của cả nhà": tổng số liều + mỗi người một vỉ thu nhỏ.
class FamilyTodayCard extends StatelessWidget {
  final List<MemberToday> members;
  final DateTime now;
  final ValueChanged<MemberToday> onOpen;
  const FamilyTodayCard({super.key, required this.members, required this.now, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final active = members.where((m) => !m.locked && m.doses != null).toList();
    final all = [for (final m in active) familyDoseCounts(m.doses, now)];
    final taken = all.fold(0, (s, c) => s + c.taken);
    final missed = all.fold(0, (s, c) => s + c.missed);
    final total = all.fold(0, (s, c) => s + c.total);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Hôm nay của cả nhà', style: serif(T.sectionSize, weight: FontWeight.w600, height: 1.35)),
      const SizedBox(height: 4),
      Text('$taken / $total liều đã uống${missed > 0 ? ' · $missed liều bỏ lỡ' : ''}',
          style: serif(14, color: T.n700, height: 20 / 14)),
      Text('Tính trên ${active.length} lịch đang hoạt động', style: serif(14, color: T.n700, height: 20 / 14)),
      const SizedBox(height: 12),
      ShellCard(
        padding: EdgeInsets.zero,
        child: Column(children: [
          for (final (i, m) in members.indexed) ...[
            if (i > 0) const Divider(height: 1, thickness: 1, indent: 16, endIndent: 16, color: T.n200),
            _MemberRow(member: m, now: now, onOpen: onOpen),
          ],
        ]),
      ),
    ]);
  }
}

class _MemberRow extends StatelessWidget {
  final MemberToday member;
  final DateTime now;
  final ValueChanged<MemberToday> onOpen;
  const _MemberRow({required this.member, required this.now, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final m = member;
    final doses = m.doses;
    final c = familyDoseCounts(doses, now);
    final dim = m.locked ? T.n500 : T.ink;
    return InkWell(
      onTap: m.locked ? null : () => onOpen(m),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text('${m.name.split(' ').last} · ${m.relationship}',
                  style: serif(17, weight: FontWeight.w600, height: 24 / 17, color: dim)),
            ),
            if (m.locked) const Icon(PhosphorIconsRegular.lock, size: 20, color: T.n700),
          ]),
          const SizedBox(height: 8),
          if (doses != null && doses.isNotEmpty)
            Opacity(
              opacity: m.locked ? .4 : 1,
              child: Wrap(spacing: 6, runSpacing: 6, children: [
                for (final d in doses) BlisterCell(dose: d, now: now, compact: true),
              ]),
            ),
          const SizedBox(height: 8),
          Text(
            m.locked
                ? 'Đang tạm khoá · lịch nhắc đang tạm dừng.'
                : doses == null
                    ? 'Chưa tải được lịch hôm nay.'
                    : doses.isEmpty
                        ? 'Hôm nay không có liều nào.'
                        : '${c.taken} / ${c.total} đã uống · Còn ${c.total - c.taken - c.missed} liều',
            style: serif(14, color: T.n700, height: 20 / 14),
          ),
          if (c.missed > 0) ...[
            const SizedBox(height: 6),
            Row(children: [
              const Icon(PhosphorIconsRegular.warningCircle, size: 18, color: T.red),
              const SizedBox(width: 6),
              Text('Bỏ lỡ ${c.missed} liều', style: serif(14, weight: FontWeight.w600, color: T.red)),
            ]),
          ],
        ]),
      ),
    );
  }
}
