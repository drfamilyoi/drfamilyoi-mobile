// 14 · Hôm nay, bản v2 "Vỉ thuốc". S14 giữ dữ liệu và việc ghi liều; màn này chỉ vẽ.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../features/ai/medication_check.dart' show MedicationConflict;
import '../features/rx/medication_tasks.dart';
import '../prototype/design.dart' show go;
import '../prototype/screens/screens_ai.dart' show S28;
import '../screens/daily_tips/daily_tip_service.dart';
import '../widgets/page_refresh_gesture.dart';
import 'design.dart';

/// Trợ lý AI không còn là tab: sheet 92% chiều cao, mở từ ô hỏi hoặc chip theo ngữ cảnh.
Future<void> showAssistant(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: T2.shell,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      clipBehavior: Clip.antiAlias,
      builder: (_) => const FractionallySizedBox(heightFactor: .92, child: S28()),
    );

class TodayV2 extends StatefulWidget {
  final List<TodayDose>? doses; // null = đang tải
  final bool failed;
  final String greeting;
  final String name; // tên gọi, cho ảnh đại diện góc phải
  final VoidCallback onRetry;
  final Future<void> Function(List<TodayDose>) onMark;
  final Future<void> Function() onRefresh;
  final DailyTipController tips;
  final VoidCallback onOpenTip;

  /// Xung đột thật từ `/ai/medication-check {}`; rỗng (kể cả khi chưa kiểm được) thì không có thẻ.
  final List<MedicationConflict> conflicts;

  /// Chỉ test truyền vào để cố định giờ.
  final DateTime Function() clock;
  const TodayV2({
    super.key,
    required this.doses,
    required this.failed,
    required this.greeting,
    this.name = '',
    required this.onRetry,
    required this.onMark,
    required this.onRefresh,
    required this.tips,
    required this.onOpenTip,
    this.conflicts = const [],
    this.clock = DateTime.now,
  });
  @override
  State<TodayV2> createState() => _TodayV2State();
}

class _TodayV2State extends State<TodayV2> {
  final _rows = <String, GlobalKey>{};
  GlobalKey _rowKey(TodayDose d) => _rows.putIfAbsent('${d.scheduleId}@${d.time}', GlobalKey.new);

  /// Buổi đã xong mà người dùng chạm mở ra xem lại.
  final _expanded = <Slot>{};

  static bool _settled(List<TodayDose> g) => g.every((d) => d.isTaken || d.isSkipped);

  static const _weekdays = ['Thứ Hai', 'Thứ Ba', 'Thứ Tư', 'Thứ Năm', 'Thứ Sáu', 'Thứ Bảy', 'Chủ Nhật'];

  void _mark(List<TodayDose> doses) {
    HapticFeedback.lightImpact();
    widget.onMark(doses);
  }

  void _reveal(TodayDose d) {
    void scroll() {
      final row = _rowKey(d).currentContext;
      if (row != null) {
        Scrollable.ensureVisible(row,
            alignment: .3,
            duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 300));
      }
    }

    // Ô của một buổi đang gọn: mở buổi đó ra trước, dòng mới có sau khung hình kế tiếp.
    final slot = Slot.of(d.time);
    final group = [for (final x in widget.doses ?? const <TodayDose>[]) if (Slot.of(x.time) == slot) x];
    if (_settled(group) && !_expanded.contains(slot)) {
      setState(() => _expanded.add(slot));
      WidgetsBinding.instance.addPostFrameCallback((_) => scroll());
    } else {
      scroll();
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = widget.clock();
    final initial = widget.name.trim().isEmpty ? '' : widget.name.trim().characters.first.toUpperCase();
    return Scaffold(
      backgroundColor: T2.foil,
      body: SafeArea(
        bottom: false,
        child: PageRefreshGesture(
          builder: (refreshKey, controller) => RefreshIndicator(
            key: refreshKey,
            onRefresh: widget.onRefresh,
            color: T2.forest,
            backgroundColor: T2.shell,
            child: SingleChildScrollView(
              controller: controller,
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(20, 16, 20, T2.navClearance(context)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${_weekdays[now.weekday - 1]}, ${now.day} tháng ${now.month}',
                          style: vn(14, height: 20, color: T2.muted)),
                      const SizedBox(height: 4),
                      Text(widget.greeting, style: vn(28, weight: FontWeight.w700, height: 34)),
                    ]),
                  ),
                  if (initial.isNotEmpty) ...[
                    const SizedBox(width: 12),
                    ExcludeSemantics(
                      child: Container(
                        width: 56,
                        height: 56,
                        alignment: Alignment.center,
                        decoration: const BoxDecoration(color: T2.shell, shape: BoxShape.circle),
                        child: Text(initial, style: vn(20, weight: FontWeight.w700)),
                      ),
                    ),
                  ],
                ]),
                const SizedBox(height: 16),
                _AskBar(onTap: () => showAssistant(context)),
                const SizedBox(height: 16),
                ..._doses(context, now),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _doses(BuildContext context, DateTime now) {
    final doses = widget.doses;
    if (doses == null) {
      if (!widget.failed) {
        return [
          const Padding(
            padding: EdgeInsets.all(40),
            child: Center(child: CircularProgressIndicator(color: T2.forest)),
          ),
        ];
      }
      return [
        const SizedBox(height: 56),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(color: T2.alertTint, borderRadius: BorderRadius.circular(14)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(PhosphorIconsRegular.warningCircle, size: 28, color: T2.alert),
            const SizedBox(height: 12),
            Text('Chưa tải được lịch hôm nay. Kiểm tra mạng rồi thử lại.', style: vn(16, height: 24)),
          ]),
        ),
        const SizedBox(height: 24),
        _WideButton('Thử lại', icon: PhosphorIconsRegular.arrowClockwise, onTap: widget.onRetry),
      ];
    }
    if (doses.isEmpty) {
      return [
        const SizedBox(height: 40),
        Center(
          child: Container(
            width: 224,
            padding: const EdgeInsets.fromLTRB(24, 32, 24, 28),
            decoration: BoxDecoration(
              color: const Color(0xFFE3E8E3),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: T2.line),
            ),
            child: Column(children: [
              const Icon(PhosphorIconsRegular.pill, size: 32, color: T2.forestMid),
              const SizedBox(height: 12),
              Text('Vỉ thuốc đang trống', style: vn(14, color: T2.muted)),
              const SizedBox(height: 12),
              Container(height: 1, color: T2.line),
            ]),
          ),
        ),
        const SizedBox(height: 24),
        Text('Hôm nay không có liều nào.',
            textAlign: TextAlign.center, style: vn(20, weight: FontWeight.w600, height: 26)),
        const SizedBox(height: 8),
        Text('Thêm thuốc để bắt đầu lưu lịch dùng thuốc của bạn.',
            textAlign: TextAlign.center, style: vn(16, height: 24, color: T2.muted)),
        const SizedBox(height: 24),
        _WideButton('Thêm thuốc', icon: PhosphorIconsRegular.plus, onTap: () => go(context, 's19')),
      ];
    }
    // DFOI-319: lịch chia theo buổi (Sáng/Trưa/Chiều/Tối), trong buổi theo giờ; buổi đã xong gọn một dòng.
    final sorted = [...doses]..sort((a, b) => a.time.compareTo(b.time));
    final bySlot = <Slot, List<TodayDose>>{
      for (final s in Slot.values) s: [for (final d in sorted) if (Slot.of(d.time) == s) d],
    }..removeWhere((_, v) => v.isEmpty);
    return [
      _BlisterCard(doses: doses, now: now, onMark: _mark, onCell: _reveal),
      if (widget.conflicts.isNotEmpty) ...[
        const SizedBox(height: 16),
        _ConflictCard(conflicts: widget.conflicts, onAsk: () => showAssistant(context)),
      ],
      for (final MapEntry(key: slot, value: group) in bySlot.entries) ...[
        const SizedBox(height: 24),
        if (_settled(group))
          _SettledSlot(
            slot: slot,
            doses: group,
            open: _expanded.contains(slot),
            onToggle: () => setState(() => _expanded.contains(slot) ? _expanded.remove(slot) : _expanded.add(slot)),
          )
        else
          Row(children: [
            Container(width: 8, height: 8, decoration: BoxDecoration(color: slot.color, shape: BoxShape.circle)),
            const SizedBox(width: 8),
            Text(slot.label, style: vn(20, weight: FontWeight.w600, height: 26)),
          ]),
        if (!_settled(group) || _expanded.contains(slot)) ...[
          const SizedBox(height: 10),
          Container(
            decoration: BoxDecoration(color: T2.shell, borderRadius: BorderRadius.circular(20)),
            child: Column(children: [
              for (final (i, d) in group.indexed) ...[
                if (i > 0) const Divider(height: 1, thickness: 1, indent: 16, endIndent: 16, color: T2.foil),
                KeyedSubtree(key: _rowKey(d), child: _DoseRow(dose: d, now: now, onMark: () => _mark([d]))),
              ],
            ]),
          ),
        ],
      ],
      const SizedBox(height: 24),
      _LinkRow(
        icon: PhosphorIconsRegular.heartbeat,
        title: 'Ghi chỉ số hôm nay',
        subtitle: 'Huyết áp · đường huyết',
        onTap: () => go(context, 's40'),
      ),
      _TipRow(controller: widget.tips, onOpen: widget.onOpenTip),
    ];
  }
}

/// Khối nổi bật duy nhất: cữ tới, số liều còn lại và vỉ thuốc của cả ngày.
class _BlisterCard extends StatelessWidget {
  final List<TodayDose> doses;
  final DateTime now;
  final void Function(List<TodayDose>) onMark;
  final ValueChanged<TodayDose> onCell;
  const _BlisterCard({required this.doses, required this.now, required this.onMark, required this.onCell});

  /// "còn 3 giờ 40 phút" tới giờ hẹn của [d].
  static String _until(TodayDose d, DateTime now) {
    final day = DateTime.tryParse(d.date) ?? now;
    final p = d.time.split(':');
    final at = DateTime(day.year, day.month, day.day, int.tryParse(p[0]) ?? 0, p.length > 1 ? int.tryParse(p[1]) ?? 0 : 0);
    final m = at.difference(now).inMinutes;
    if (m < 60) return 'còn $m phút';
    return m % 60 == 0 ? 'còn ${m ~/ 60} giờ' : 'còn ${m ~/ 60} giờ ${m % 60} phút';
  }

  @override
  Widget build(BuildContext context) {
    // DFOI-319: khối đầu luôn trả lời "uống gì bây giờ / tiếp theo"; theo giờ, không theo thứ tự tải về.
    final open = [...doses.where((d) => !d.isTaken && !d.isSkipped)]..sort((a, b) => a.time.compareTo(b.time));
    final taken = doses.where((d) => d.isTaken).length;
    final due = open.where((d) => d.canMarkAt(now)).toList();
    final batch = due.isEmpty ? <TodayDose>[] : due.where((d) => d.time == due.first.time).toList();
    final next = due.isNotEmpty ? due.first : (open.isEmpty ? null : open.first);
    final late = next != null && next.outcomeAt(now) == DoseOutcome.missed;
    final title = next == null
        ? (taken == doses.length ? 'Hôm nay bạn đã uống đủ thuốc' : 'Xong thuốc hôm nay')
        : due.isEmpty
            ? 'Liều tiếp theo'
            : (late ? 'Trễ giờ uống' : 'Tới giờ uống');
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: T2.shell,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: T2.line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: vn(20, weight: FontWeight.w600, height: 26, color: late ? T2.alert : T2.forest)),
        if (next != null)
          Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
            Text(next.time,
                style: vn(40, weight: FontWeight.w700, height: 44, spacing: -1, color: late ? T2.alert : T2.forest)),
            if (due.isEmpty) ...[
              const SizedBox(width: 10),
              Text(_until(next, now), style: vn(16, height: 22, color: T2.muted)),
            ],
          ]),
        const SizedBox(height: 16),
        BlisterStrip(doses: doses, now: now, onCell: onCell),
        if (batch.isNotEmpty) ...[
          const SizedBox(height: 16),
          _WideButton(
              batch.length == 1
                  ? 'Đã uống ${batch.first.name}'
                  : 'Uống cả ${batch.length} liều ${Slot.of(batch.first.time).label.toLowerCase()}',
              onTap: () => onMark(batch)),
        ],
        const SizedBox(height: 16),
        // Con số tiến độ duy nhất trên màn; không đỏ chỉ vì chưa đủ 100%.
        Text('Đã uống $taken/${doses.length} liều hôm nay', style: vn(16, weight: FontWeight.w600, height: 22)),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: doses.isEmpty ? 0 : taken / doses.length,
            minHeight: 8,
            color: T2.forest,
            backgroundColor: T2.foil,
          ),
        ),
      ]),
    );
  }
}

/// Buổi đã xong gọn lại một dòng: "Sáng · đã uống đủ 3 liều"; chạm để xem lại từng liều.
class _SettledSlot extends StatelessWidget {
  final Slot slot;
  final List<TodayDose> doses;
  final bool open;
  final VoidCallback onToggle;
  const _SettledSlot({required this.slot, required this.doses, required this.open, required this.onToggle});

  @override
  Widget build(BuildContext context) {
    final all = doses.every((d) => d.isTaken);
    return Material(
      color: T2.shell,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onToggle,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(children: [
              Icon(all ? PhosphorIconsRegular.checkCircle : PhosphorIconsRegular.minusCircle,
                  size: 22, color: all ? T2.forest : T2.muted),
              const SizedBox(width: 10),
              Expanded(
                child: Text('${slot.label} · ${all ? 'đã uống đủ' : 'xong'} ${doses.length} liều',
                    style: vn(17, weight: FontWeight.w600, height: 24)),
              ),
              Icon(open ? PhosphorIconsRegular.caretUp : PhosphorIconsRegular.caretDown, size: 20, color: T2.muted),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Vỉ thuốc: mỗi liều một ô, nhóm theo cữ. Uống rồi thì ô "bóc" xẹp xuống.
class BlisterStrip extends StatelessWidget {
  final List<TodayDose> doses;
  final DateTime now;
  final ValueChanged<TodayDose>? onCell;
  const BlisterStrip({super.key, required this.doses, required this.now, this.onCell});

  @override
  Widget build(BuildContext context) {
    final bySlot = <Slot, List<TodayDose>>{
      for (final s in Slot.values) s: [for (final d in doses) if (Slot.of(d.time) == s) d],
    }..removeWhere((_, v) => v.isEmpty);
    return Wrap(spacing: 12, runSpacing: 12, alignment: WrapAlignment.spaceBetween, children: [
      for (final MapEntry(key: slot, value: group) in bySlot.entries)
        Column(crossAxisAlignment: CrossAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
          Text(slot.label, style: vn(14, weight: FontWeight.w600, height: 18, color: T2.muted)),
          const SizedBox(height: 6),
          Wrap(spacing: 4, runSpacing: 4, children: [
            for (final d in group)
              BlisterCell(key: ValueKey('${d.scheduleId}@${d.time}'), dose: d, now: now, onTap: () => onCell?.call(d)),
          ]),
        ]),
    ]);
  }
}

class BlisterCell extends StatelessWidget {
  final TodayDose dose;
  final DateTime now;
  final VoidCallback? onTap;
  final bool compact; // vỉ thu nhỏ ở tab Gia đình
  const BlisterCell({super.key, required this.dose, required this.now, this.onTap, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final slot = Slot.of(dose.time);
    final outcome = dose.outcomeAt(now);
    final missed = !dose.isTaken && !dose.isSkipped && outcome == DoseOutcome.missed;
    final due = !missed && dose.canMarkAt(now);
    final g = compact ? 13.0 : 18.0;
    final (Color fill, Border? border, Widget? glyph, String state) = dose.isTaken
        ? (T2.forestTint, null, Icon(PhosphorIconsBold.check, size: g, color: T2.forest), 'đã uống')
        : dose.isSkipped
            ? (T2.foil, null, Icon(PhosphorIconsBold.minus, size: g - 2, color: T2.faint), 'đã bỏ qua')
            : missed
                ? (T2.shell, Border.all(color: T2.alert, width: 1.5),
                    Icon(PhosphorIconsBold.minus, size: g - 2, color: T2.alert), 'bỏ lỡ')
                : due
                    ? (slot.color, null, Icon(PhosphorIconsFill.pill, size: g, color: slot.onColor), 'tới giờ')
                    : (T2.shell, Border.all(color: T2.line), null, 'chưa đến');
    final still = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      button: onTap != null,
      label: '${dose.name} lúc ${dose.time}, $state',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        // Đổi trạng thái sang "đã uống" thì ô co lại rồi xẹp xuống — khoảnh khắc chuyển động duy nhất.
        child: TweenAnimationBuilder<double>(
          key: ValueKey(dose.isTaken),
          tween: Tween(begin: dose.isTaken && !still ? .85 : 1, end: 1),
          duration: still ? Duration.zero : const Duration(milliseconds: 300),
          curve: Curves.easeOutBack,
          builder: (_, scale, child) => Transform.scale(scale: scale, child: child),
          child: AnimatedContainer(
            duration: still ? Duration.zero : const Duration(milliseconds: 300),
            width: compact ? 22 : 36,
            height: compact ? 26 : 44,
            decoration: BoxDecoration(
                color: fill, border: border, borderRadius: BorderRadius.circular(compact ? 7 : 12)),
            alignment: Alignment.center,
            child: glyph ??
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Container(
                    margin: EdgeInsets.only(bottom: compact ? 4 : 6),
                    width: compact ? 10 : 14,
                    height: 3,
                    decoration: BoxDecoration(color: slot.color, borderRadius: BorderRadius.circular(2)),
                  ),
                ),
          ),
        ),
      ),
    );
  }
}

class _DoseRow extends StatelessWidget {
  final TodayDose dose;
  final DateTime now;
  final VoidCallback onMark;
  const _DoseRow({required this.dose, required this.now, required this.onMark});

  @override
  Widget build(BuildContext context) {
    final outcome = dose.outcomeAt(now);
    final due = dose.canMarkAt(now);
    final overdue = due && outcome == DoseOutcome.missed;
    // Nhóm theo buổi nên giờ hẹn nằm ở dòng phụ: "08:00 · 1 viên · sau ăn".
    final meta = [dose.time, dose.meta.replaceAll('Sau ăn', 'sau ăn').replaceAll('Trước ăn', 'trước ăn')]
        .where((s) => s.isNotEmpty)
        .join(' · ');
    final Widget right;
    String? status;
    if (dose.isTaken) {
      right = Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(PhosphorIconsRegular.checkCircle, size: 22, color: T2.forest),
        const SizedBox(height: 2),
        Text(outcome == DoseOutcome.late ? 'Uống trễ' : 'Đã uống', style: vn(14, color: T2.muted)),
      ]);
    } else if (dose.isSkipped) {
      right = Text('Đã bỏ qua', style: vn(14, color: T2.muted));
    } else if (due) {
      right = _OutlinePill('Đã uống', onTap: onMark);
    } else {
      right = const Icon(PhosphorIconsRegular.clock, size: 22, color: T2.forest);
      status = 'Sắp tới';
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 72),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(dose.name, style: vn(17, weight: FontWeight.w600, height: 24)),
              if (meta.isNotEmpty || overdue)
                Text(overdue ? [meta, 'quá giờ'].where((s) => s.isNotEmpty).join(' · ') : meta,
                    style: vn(14, height: 20, color: overdue ? T2.alert : T2.muted)),
              if (status != null) Text(status, style: vn(14, height: 20, color: T2.muted)),
            ]),
          ),
          const SizedBox(width: 12),
          right,
        ]),
      ),
    );
  }
}

/// Nút viên thuốc viền mảnh nền trắng ("Đã uống" trên từng dòng).
class _OutlinePill extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _OutlinePill(this.label, {required this.onTap});
  @override
  Widget build(BuildContext context) => Material(
        color: T2.shell,
        shape: const StadiumBorder(side: BorderSide(color: T2.line)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Center(widthFactor: 1, child: Text(label, style: vn(15, weight: FontWeight.w600))),
            ),
          ),
        ),
      );
}

/// Nút chính cả chiều ngang, cao 52.
class _WideButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback onTap;
  const _WideButton(this.label, {this.icon, required this.onTap});
  @override
  Widget build(BuildContext context) => Material(
        color: T2.forest,
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: SizedBox(
            height: 52,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              if (icon != null) ...[Icon(icon, size: 20, color: T2.shell), const SizedBox(width: 8)],
              Text(label, style: vn(16, weight: FontWeight.w600, color: T2.shell)),
            ]),
          ),
        ),
      );
}

class _AskBar extends StatelessWidget {
  final VoidCallback onTap;
  const _AskBar({required this.onTap});
  @override
  Widget build(BuildContext context) => Material(
        color: T2.shell,
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: SizedBox(
            height: 56,
            child: Row(children: [
              const SizedBox(width: 18),
              const Icon(PhosphorIconsRegular.chatCircleText, size: 22, color: T2.forest),
              const SizedBox(width: 10),
              Expanded(child: Text('Hỏi về thuốc của bạn…', style: vn(16, color: T2.muted))),
              const Icon(PhosphorIconsRegular.microphone, size: 22, color: T2.forest, semanticLabel: 'Hỏi bằng giọng nói'),
              const SizedBox(width: 18),
            ]),
          ),
        ),
      );
}

/// Xung đột thật của các thuốc đang dùng (DFOI-319): câu của máy chủ, đỏ khi có mức HIGH, hổ phách khi
/// chỉ là lưu ý. "Xem" mở S24, nơi liệt kê đủ từng xung đột.
class _ConflictCard extends StatelessWidget {
  final List<MedicationConflict> conflicts;
  final VoidCallback onAsk;
  const _ConflictCard({required this.conflicts, required this.onAsk});
  @override
  Widget build(BuildContext context) {
    final high = conflicts.where((c) => c.risk == 'HIGH').toList();
    final shown = high.isNotEmpty ? high.first : conflicts.first;
    final serious = high.isNotEmpty;
    return Container(
      key: const Key('today-conflict'),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      decoration: BoxDecoration(color: serious ? T2.alertTint : T2.cautionTint, borderRadius: BorderRadius.circular(14)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(PhosphorIconsRegular.warningCircle, size: 22, color: serious ? T2.alert : T2.caution),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(shown.message, style: vn(16, height: 24)),
              if (conflicts.length > 1)
                Text('và ${conflicts.length - 1} lưu ý khác', style: vn(14, height: 20, color: T2.muted)),
            ]),
          ),
        ]),
        Row(children: [
          const SizedBox(width: 22),
          TextButton(onPressed: () => go(context, 's24'), child: const Text('Xem')),
          TextButton(onPressed: onAsk, child: const Text('Hỏi trợ lý')),
        ]),
      ]),
    );
  }
}

class _LinkRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Widget? leading;
  const _LinkRow({super.key, required this.icon, required this.title, required this.subtitle, required this.onTap, this.leading});
  @override
  Widget build(BuildContext context) => Material(
        color: T2.shell,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              leading ?? Icon(icon, size: 24, color: T2.forest),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: vn(17, weight: FontWeight.w600, height: 24)),
                  Text(subtitle, style: vn(14, height: 20, color: T2.muted), maxLines: 2, overflow: TextOverflow.ellipsis),
                ]),
              ),
              const Icon(PhosphorIconsRegular.caretRight, size: 20, color: T2.muted),
            ]),
          ),
        ),
      );
}

/// Mẹo hôm nay (DFOI-58): cùng controller với bản cũ, chỉ đổi cách vẽ.
class _TipRow extends StatelessWidget {
  final DailyTipController controller;
  final VoidCallback onOpen;
  const _TipRow({required this.controller, required this.onOpen});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final Widget? body = switch (controller.status) {
            DailyTipStatus.success => _LinkRow(
                key: const Key('daily-tip-card'),
                icon: PhosphorIconsRegular.lightbulb,
                title: controller.tip!.title,
                subtitle: 'Mẹo sức khoẻ hằng ngày',
                onTap: onOpen,
                leading: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: controller.tip!.imageUrl == null
                      ? Container(
                          width: 80,
                          height: 80,
                          color: T2.forestTint,
                          child: const Icon(PhosphorIconsRegular.lightbulb, size: 28, color: T2.forest),
                        )
                      : Image.network(
                          controller.tip!.imageUrl!,
                          width: 80,
                          height: 80,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => Container(width: 80, height: 80, color: T2.forestTint),
                        ),
                ),
              ),
            DailyTipStatus.error => Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: T2.shell, borderRadius: BorderRadius.circular(20)),
                child: Row(children: [
                  Expanded(child: Text('Chưa tải được mẹo hôm nay.', style: vn(16, color: T2.muted))),
                  TextButton(onPressed: controller.load, child: const Text('Thử lại')),
                ]),
              ),
            _ => null,
          };
          if (body == null) return const SizedBox.shrink();
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const SizedBox(height: 24),
            Text('Mẹo hôm nay', style: vn(20, weight: FontWeight.w600, height: 26)),
            const SizedBox(height: 10),
            body,
          ]);
        },
      );
}
