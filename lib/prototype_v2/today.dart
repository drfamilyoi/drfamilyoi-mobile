// 14 · Hôm nay, bản v2 "Vỉ thuốc". S14 giữ dữ liệu và việc ghi liều; màn này chỉ vẽ.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../features/ai/medication_check.dart' show ConflictGroup, MedicationCheck, groupConflicts;
import '../features/notifications/inbox_view.dart' show NotificationBell;
import '../features/rx/medication_tasks.dart';
import '../prototype/design.dart' show ClinicalArt, ClinicalBackdrop, ClinicalIllustration, T, go;
import '../prototype/screens/screens_rx.dart' show showPrescriptionSource;
import '../screens/daily_tips/daily_tip_service.dart';
import '../screens/vitals_tracking/vital_reading.dart';
import '../widgets/page_refresh_gesture.dart';
import 'design.dart';

Future<void> showAssistant(BuildContext context) =>
    Navigator.of(context).pushNamed<void>('s28');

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

  /// Kết quả POST /ai/medication-check `{}` (như S24); null = chưa có hoặc lỗi, không hiện gì.
  final MedicationCheck? check;

  /// false = chưa đọc được `vital_readings` hôm nay: dòng chỉ số không nói trạng thái.
  final bool vitalsKnown;
  final VitalReading? vitalToday; // lần ghi mới nhất hôm nay

  /// Chỉ test truyền vào; app dùng giờ máy.
  final DateTime? now;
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
    this.check,
    this.vitalsKnown = false,
    this.vitalToday,
    this.now,
  });
  @override
  State<TodayV2> createState() => _TodayV2State();
}

class _TodayV2State extends State<TodayV2> {
  final _expanded = <Slot>{}; // buổi thu gọn (đã xong / chưa tới giờ) mà người dùng mở ra

  static const _weekdays = ['Thứ Hai', 'Thứ Ba', 'Thứ Tư', 'Thứ Năm', 'Thứ Sáu', 'Thứ Bảy', 'Chủ Nhật'];

  void _mark(List<TodayDose> doses) {
    HapticFeedback.lightImpact();
    widget.onMark(doses);
  }

  @override
  Widget build(BuildContext context) {
    final now = widget.now ?? DateTime.now();
    final initial = widget.name.trim().isEmpty ? '' : widget.name.trim().characters.first.toUpperCase();
    return Scaffold(
      backgroundColor: T2.foil,
      body: ClinicalBackdrop(
        child: SafeArea(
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
                      Text(widget.greeting, style: vn(T.titleSize, weight: FontWeight.w600, height: 30)),
                      const SizedBox(height: 4),
                      Text('${_weekdays[now.weekday - 1]}, ${_two(now.day)}/${_two(now.month)}',
                          style: vn(16, height: 22, color: T2.muted)),
                    ]),
                  ),
                  NotificationBell(color: T2.forest, onTap: () => go(context, 's59')),
                  if (initial.isNotEmpty) ...[
                    const SizedBox(width: 4),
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
                ..._doses(context, now),
              ]),
            ),
          ),
        ),
        ),
      ),
    );
  }

  List<Widget> _doses(BuildContext context, DateTime now) {
    final doses = widget.doses;
    final groups = groupConflicts(widget.check?.conflicts ?? const []);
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
        const SizedBox(height: 40),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(color: T2.alertTint, borderRadius: BorderRadius.circular(T.cardRadius)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(PhosphorIconsRegular.warningCircle, size: 28, color: T2.alert),
            const SizedBox(height: 12),
            Text('Chưa tải được lịch hôm nay. Kiểm tra mạng rồi thử lại.', style: vn(16, height: 24)),
          ]),
        ),
        const SizedBox(height: 24),
        _WideButton('Thử lại', icon: PhosphorIconsRegular.arrowClockwise, onTap: widget.onRetry),
        ..._rest(context),
      ];
    }
    if (doses.isEmpty) {
      return [
        const SizedBox(height: 24),
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(color: T2.shell, borderRadius: BorderRadius.circular(T.cardRadius)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Icon(PhosphorIconsRegular.pill, size: 32, color: T2.forestMid),
            const SizedBox(height: 12),
            Text('Hôm nay không có liều nào.',
                textAlign: TextAlign.center, style: vn(T.sectionSize, weight: FontWeight.w600, height: 24)),
            const SizedBox(height: 8),
            Text('Lịch hiển thị các cữ của thuốc đã đến ngày bắt đầu và còn trong liệu trình.',
                textAlign: TextAlign.center, style: vn(16, height: 24, color: T2.muted)),
            const SizedBox(height: 20),
            _WideButton('Thêm thuốc', icon: PhosphorIconsRegular.plus, onTap: () => go(context, 's19')),
            const SizedBox(height: 10),
            _WideButton('Chụp đơn thuốc',
                icon: PhosphorIconsRegular.camera, light: true, onTap: () => showPrescriptionSource(context)),
          ]),
        ),
        if (groups.isNotEmpty) ...[
          const SizedBox(height: 16),
          _ConflictNotice(groups: groups),
        ],
        ..._rest(context),
      ];
    }
    final taken = doses.where((d) => d.isTaken).length;
    final periods = <Slot, Map<String, List<TodayDose>>>{};
    for (final dose in doses) {
      final times = periods.putIfAbsent(Slot.of(dose.time), () => {});
      times.putIfAbsent(dose.time, () => []).add(dose);
    }
    return [
      _DueCard(doses: doses, now: now, onMark: _mark),
      const SizedBox(height: 20),
      // Con số tiến độ duy nhất trên màn; không đỏ: đỏ chỉ dành cho liều quá giờ.
      Text('Đã uống $taken/${doses.length} liều hôm nay', style: vn(16, weight: FontWeight.w600, height: 22)),
      const SizedBox(height: 8),
      ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: LinearProgressIndicator(
          value: taken / doses.length,
          minHeight: 8,
          color: T2.forest,
          backgroundColor: T2.line,
        ),
      ),
      if (groups.isNotEmpty) ...[
        const SizedBox(height: 16),
        _ConflictNotice(groups: groups),
      ],
      const SizedBox(height: 28),
      Semantics(
        header: true,
        child: Text('Lịch uống hôm nay', style: vn(T.sectionSize, weight: FontWeight.w600, height: 24)),
      ),
      const SizedBox(height: 12),
      Column(
        key: const ValueKey('today-schedule'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, slot) in Slot.values.where(periods.containsKey).indexed) ...[
            if (index > 0) const SizedBox(height: 10),
            _period(slot, periods[slot]!, now),
          ],
        ],
      ),
      ..._rest(context),
    ];
  }

  /// Các liều cùng giờ dùng một tiêu đề. Buổi đã xong và buổi chưa tới giờ (DFOI-474) thu gọn
  /// một dòng, chạm để mở; buổi đang tới giờ / quá giờ luôn mở.
  Widget _period(Slot slot, Map<String, List<TodayDose>> times, DateTime now) {
    final entries = times.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    final group = times.values.expand((doses) => doses);
    final pending = [
      for (final e in entries)
        for (final dose in e.value)
          if (!dose.isTaken && !dose.isSkipped) dose,
    ];
    final settled = pending.isEmpty;
    final later = !settled && !pending.any((dose) => dose.canMarkAt(now));
    final collapsible = settled || later;
    final open = !collapsible || _expanded.contains(slot);
    final taken = group.where((dose) => dose.isTaken).length;
    final summary = later
        ? '${pending.length} liều · ${pending.first.time}'
        : taken == group.length
        ? 'Đã uống đủ $taken liều'
        : 'Đã uống $taken/${group.length} liều';
    final icon = switch (slot) {
      Slot.sang => PhosphorIconsRegular.sunHorizon,
      Slot.trua => PhosphorIconsRegular.sun,
      Slot.chieu => PhosphorIconsRegular.sunDim,
      Slot.toi => PhosphorIconsRegular.moonStars,
    };
    final header = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          ExcludeSemantics(
            child: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: slot.color,
                borderRadius: BorderRadius.circular(T.smallRadius),
              ),
              child: Icon(icon, size: 20, color: slot.onColor),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  slot.label,
                  style: vn(
                    T.cardTitleSize,
                    weight: FontWeight.w600,
                    height: 22,
                  ),
                ),
                if (collapsible) ...[
                  const SizedBox(height: 3),
                  Text(summary, style: vn(13, color: T2.muted, height: 19)),
                ],
              ],
            ),
          ),
          if (collapsible)
            ExcludeSemantics(
              child: Icon(
                open
                    ? PhosphorIconsRegular.caretUp
                    : PhosphorIconsRegular.caretDown,
                size: 18,
                color: T2.muted,
              ),
            ),
        ],
      ),
    );
    return Material(
      key: ValueKey('today-period-${slot.name}'),
      color: T2.shell,
      shape: const RoundedRectangleBorder(
        side: BorderSide(color: T.n400),
        borderRadius: BorderRadius.all(Radius.circular(T.cardRadius)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: T2.foil,
            child: collapsible
                ? Semantics(
                    expanded: open,
                    child: InkWell(
                      onTap: () => setState(
                        () =>
                            open ? _expanded.remove(slot) : _expanded.add(slot),
                      ),
                      child: header,
                    ),
                  )
                : Semantics(header: true, child: header),
          ),
          if (open) ...[
            const Divider(height: 1, color: T.n200),
            for (final (index, entry) in entries.indexed) ...[
              if (index > 0)
                const Divider(
                  height: 1,
                  indent: 14,
                  endIndent: 14,
                  color: T.n200,
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 2),
                child: Semantics(
                  header: true,
                  child: Row(
                    children: [
                      const ExcludeSemantics(
                        child: Icon(
                          PhosphorIconsRegular.clock,
                          size: 17,
                          color: T2.muted,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          entry.key,
                          style: vn(15, weight: FontWeight.w700, height: 21),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              for (final dose in entry.value)
                _DoseRow(dose: dose, now: now, onMark: () => _mark([dose])),
              const SizedBox(height: 4),
            ],
          ],
        ],
      ),
    );
  }

  /// Phần dưới lịch, có cả khi chưa có liều: việc khác, hỏi trợ lý, mẹo.
  List<Widget> _rest(BuildContext context) => [
        const SizedBox(height: 28),
        Text('Việc khác hôm nay', style: vn(T.sectionSize, weight: FontWeight.w600, height: 24)),
        const SizedBox(height: 12),
        _LinkRow(
          icon: PhosphorIconsRegular.heartbeat,
          title: 'Ghi chỉ số hôm nay',
          subtitle: _vitalsLine(),
          onTap: () => go(context, 's40'),
        ),
        const SizedBox(height: 12),
        _AskBar(onTap: () => showAssistant(context)),
        _TipRow(controller: widget.tips, onOpen: widget.onOpenTip),
      ];

  String _vitalsLine() {
    if (!widget.vitalsKnown) return 'Huyết áp và đường huyết';
    final r = widget.vitalToday;
    if (r == null) return 'Chưa ghi hôm nay';
    final at = r.measuredAt.toLocal();
    final value = r.metricType == VitalMetricType.bloodPressure
        ? '${r.systolic}/${r.diastolic}'
        : '${r.glucoseValue?.toStringAsFixed(1).replaceAll('.', ',')} mmol/L';
    return 'Đã ghi $value lúc ${_two(at.hour)}:${_two(at.minute)}';
  }
}

String _two(int n) => n.toString().padLeft(2, '0');

String _doseLabel(TodayDose dose) {
  final amount = dose.dosage.split('(').first.trim();
  return amount.isEmpty ? dose.name : '$amount ${dose.name}';
}

/// Giờ hẹn của liều theo giờ máy, cùng cách [TodayDose.canMarkAt] tính.
DateTime? _at(TodayDose d) {
  final day = DateTime.tryParse(d.date);
  final t = d.time.split(':');
  if (day == null) return null;
  return DateTime(day.year, day.month, day.day, int.tryParse(t[0]) ?? 0, t.length > 1 ? int.tryParse(t[1]) ?? 0 : 0);
}

/// "còn 2 giờ", "còn 3 giờ 45 phút", "còn 20 phút".
String _until(DateTime at, DateTime now) {
  final m = at.difference(now).inMinutes.clamp(1, 24 * 60);
  final h = m ~/ 60, r = m % 60;
  return 'còn ${[if (h > 0) '$h giờ', if (r > 0) '$r phút'].join(' ')}';
}

/// Khối đầu màn: liều cần uống ngay (nút to), liều tiếp theo, hoặc đã xong cả ngày.
class _DueCard extends StatelessWidget {
  final List<TodayDose> doses;
  final DateTime now;
  final void Function(List<TodayDose>) onMark;
  const _DueCard({
    required this.doses,
    required this.now,
    required this.onMark,
  });

  @override
  Widget build(BuildContext context) {
    // Nhóm cùng giờ sớm nhất đang đánh dấu được: tới giờ, quá giờ, hoặc còn dưới 60 phút.
    final markable = doses.where((d) => d.canMarkAt(now)).toList()
      ..sort((a, b) => a.time.compareTo(b.time));
    final batch = markable.isEmpty
        ? <TodayDose>[]
        : markable.where((d) => d.time == markable.first.time).toList();
    final upcoming = doses.where((d) => !d.isTaken && !d.isSkipped).toList()
      ..sort((a, b) => a.time.compareTo(b.time));

    final String title;
    final String timing;
    final List<TodayDose> listed;
    var late = false;
    if (batch.isNotEmpty) {
      final at = _at(batch.first);
      late = batch.any((d) => d.outcomeAt(now) == DoseOutcome.missed);
      final soon = at != null && at.isAfter(now);
      title = late
          ? 'Đã quá giờ uống'
          : soon
          ? 'Sắp đến giờ'
          : 'Cần uống ngay';
      timing =
          'Giờ hẹn ${batch.first.time}${soon ? ', ${_until(at, now)}' : ''}';
      listed = batch;
    } else if (upcoming.isNotEmpty) {
      final next = upcoming.first;
      final at = _at(next);
      title = 'Liều tiếp theo';
      timing = '${next.time}${at == null ? '' : ', ${_until(at, now)}'}';
      listed = upcoming.where((d) => d.time == next.time).toList();
    } else {
      final allTaken = doses.every((d) => d.isTaken);
      return Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [T.shell, T.greenTint, T.infoTint],
          ),
          borderRadius: BorderRadius.circular(T.dialogRadius),
          border: Border.all(color: T.shell),
        ),
        child: Row(
          children: [
            const Icon(
              PhosphorIconsRegular.checkCircle,
              size: 28,
              color: T2.forest,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                allTaken
                    ? 'Hôm nay bạn đã uống đủ thuốc'
                    : 'Đã xong lịch thuốc hôm nay',
                style: vn(18, weight: FontWeight.w600, height: 24),
              ),
            ),
            Image.asset(
              'assets/images/medication_still_life.png',
              width: 76,
              height: 68,
              fit: BoxFit.contain,
              excludeFromSemantics: true,
            ),
          ],
        ),
      );
    }

    final due = batch.isNotEmpty;
    final bg = due ? (late ? T2.alert : T2.forest) : T2.shell;
    final fg = due ? T2.shell : T2.forest;
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          style: vn(
            16,
            weight: FontWeight.w600,
            height: 22,
            color: due ? fg : T2.muted,
          ),
        ),
        const SizedBox(height: 4),
        Text(timing, style: vn(14, height: 20, color: due ? fg : T2.muted)),
        const SizedBox(height: 8),
        for (final dose in listed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Text(
              _doseLabel(dose),
              style: vn(18, weight: FontWeight.w600, height: 24, color: fg),
            ),
          ),
        if (due) ...[
          const SizedBox(height: 16),
          _WideButton(
            batch.length >= 2 ? 'Uống cả ${batch.length}' : 'Ghi đã uống',
            light: true,
            ink: bg,
            onTap: () => onMark(batch),
          ),
        ],
      ],
    );
    return Container(
      key: const ValueKey('today-dose-reminder'),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: due ? null : bg,
        gradient: due
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: late ? [T.redDeeper, T.red] : [T.emerald, T.greenHover],
              )
            : null,
        borderRadius: BorderRadius.circular(T.dialogRadius),
        border: due ? null : Border.all(color: T2.line),
      ),
      child: due
          ? details
          : Row(
              children: [
                Expanded(child: details),
                const SizedBox(width: 10),
                ClinicalIllustration(
                  ClinicalArt.nextDose,
                  size: MediaQuery.textScalerOf(context).scale(14) > 19 ? 60 : 84,
                ),
              ],
            ),
    );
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
                color: fill, border: border, borderRadius: BorderRadius.circular(compact ? T.smallRadius : T.cardRadius)),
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
    final instructions = dose.instructions.replaceFirst('Bữa ăn: ', '').trim();
    final String? status;
    if (dose.isTaken) {
      status = outcome == DoseOutcome.late ? 'Uống trễ' : 'Đã uống';
    } else if (dose.isSkipped) {
      status = 'Đã bỏ qua';
    } else {
      status = overdue ? 'Quá giờ' : null;
    }
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _doseLabel(dose),
          style: vn(T.cardTitleSize, weight: FontWeight.w500, height: 22),
        ),
        if (instructions.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(instructions, style: vn(13, height: 19, color: T2.muted)),
        ],
        if (status != null) ...[
          const SizedBox(height: 3),
          Text(
            status,
            style: vn(
              13,
              height: 19,
              color: overdue
                  ? T2.alert
                  : dose.isTaken
                  ? T2.forestHover
                  : T2.muted,
            ),
          ),
        ],
      ],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(39, 8, 14, 8),
      child: due
          ? LayoutBuilder(
              builder: (context, constraints) {
                final action = _OutlinePill('Đã uống', onTap: onMark);
                final scale = MediaQuery.textScalerOf(context).scale(15) / 15;
                if (constraints.maxWidth < 245 || scale > 1.25) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [details, const SizedBox(height: 6), action],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: details),
                    const SizedBox(width: 10),
                    action,
                  ],
                );
              },
            )
          : details,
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

/// Nút chính cả chiều ngang, cao 52. [light]: nền trắng, chữ màu [ink] (trên thẻ đậm, hoặc nút phụ).
class _WideButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback onTap;
  final bool light;
  final Color ink;
  const _WideButton(this.label, {this.icon, required this.onTap, this.light = false, this.ink = T2.forest});
  @override
  Widget build(BuildContext context) {
    final fg = light ? ink : T2.shell;
    return Material(
      color: light ? T2.shell : T2.forest,
      shape: light && ink == T2.forest ? const StadiumBorder(side: BorderSide(color: T2.line)) : const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          alignment: Alignment.center,
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            if (icon != null) ...[Icon(icon, size: 20, color: fg), const SizedBox(width: 8)],
            Flexible(child: Text(label, textAlign: TextAlign.center, style: vn(17, weight: FontWeight.w700, color: fg))),
          ]),
        ),
      ),
    );
  }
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

/// Xung đột thật từ /ai/medication-check, gọn một dòng: hổ phách khi chỉ cần lưu ý, đỏ khi có mức cao.
class _ConflictNotice extends StatelessWidget {
  final List<ConflictGroup> groups;
  const _ConflictNotice({required this.groups});
  @override
  Widget build(BuildContext context) {
    final high = groups.where((g) => g.risk == 'HIGH').length;
    final fg = high > 0 ? T2.alert : T2.caution;
    final colors = high > 0
        ? const [T.redTint2, T.redTint]
        : const [T2.cautionTint, T2.shell];
    final text = high > 0
        ? 'Có $high cảnh báo thuốc mức cao'
        : 'Có ${groups.length} lưu ý về thuốc';
    return Material(
      color: T2.shell,
      borderRadius: BorderRadius.circular(T.cardRadius),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        key: const ValueKey('today-medication-alert'),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: colors,
          ),
        ),
        child: InkWell(
          onTap: () => go(context, 's24'),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  const ClinicalIllustration(
                    ClinicalArt.medicationWarning,
                    size: 48,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      text,
                      style: vn(
                        16,
                        weight: FontWeight.w600,
                        height: 22,
                        color: fg,
                      ),
                    ),
                  ),
                  ExcludeSemantics(
                    child: Icon(
                      PhosphorIconsRegular.caretRight,
                      size: 20,
                      color: fg,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LinkRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  const _LinkRow({required this.icon, required this.title, required this.subtitle, required this.onTap});
  @override
  Widget build(BuildContext context) => Material(
        color: T2.shell,
        borderRadius: BorderRadius.circular(T.cardRadius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              Icon(icon, size: 24, color: T2.forest),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: vn(T.cardTitleSize, weight: FontWeight.w500, height: 22)),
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
            DailyTipStatus.success => _TipStory(
                key: const Key('daily-tip-card'),
                title: controller.tip!.title,
                imageUrl: controller.tip!.imageUrl,
                onTap: onOpen,
              ),
            DailyTipStatus.error => Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: T2.shell, borderRadius: BorderRadius.circular(T.cardRadius)),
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
            Text('Mẹo hôm nay', style: vn(T.sectionSize, weight: FontWeight.w600, height: 24)),
            const SizedBox(height: 10),
            body,
          ]);
        },
      );
}

class _TipStory extends StatelessWidget {
  final String title;
  final String? imageUrl;
  final VoidCallback onTap;
  const _TipStory({super.key, required this.title, required this.imageUrl, required this.onTap});

  @override
  Widget build(BuildContext context) {
    const fallback = Image(
      image: AssetImage('assets/images/daily_tip_cover.jpg'),
      fit: BoxFit.cover,
      excludeFromSemantics: true,
    );
    final url = imageUrl?.trim();
    return Semantics(
      button: true,
      label: 'Đọc mẹo: $title',
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: T2.shell,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(T.dialogRadius),
          side: const BorderSide(color: T.n200),
        ),
        child: Stack(children: [
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AspectRatio(
              aspectRatio: 16 / 9,
              child: url == null || url.isEmpty
                  ? fallback
                  : Image.network(
                      url,
                      fit: BoxFit.cover,
                      excludeFromSemantics: true,
                      frameBuilder: (_, child, frame, synchronous) =>
                          synchronous || frame != null ? child : fallback,
                      errorBuilder: (_, _, _) => fallback,
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 14, 16),
              child: Row(children: [
                Expanded(child: Text(title, style: vn(18, weight: FontWeight.w700, height: 24))),
                const SizedBox(width: 14),
                const ExcludeSemantics(
                  child: Icon(PhosphorIconsRegular.arrowRight, size: 20, color: T2.forest),
                ),
              ]),
            ),
          ]),
          Positioned.fill(
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: onTap,
                excludeFromSemantics: true,
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
