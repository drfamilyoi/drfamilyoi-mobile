import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/auth/auth_service.dart' show supabaseReady;
import '../../prototype/design.dart';
import '../health_profile/health_record.dart';
import '../health_profile/health_record_repository.dart';
import '../health_report/health_report_export_screen.dart';
import 'supabase_vital_reading_repository.dart';
import 'vital_reading.dart';
import 'vital_reading_repository.dart';
import 'vital_reference_ranges.dart';
import 'vitals_tracking_controller.dart';

const _paper = Color(0xFFF7F3EA);

class VitalsTrackingView extends StatefulWidget {
  final VitalReadingRepository? repository;
  final HealthRecordRepository? healthRecordRepository;
  final DateTime Function()? now;

  const VitalsTrackingView({
    super.key,
    this.repository,
    this.healthRecordRepository,
    this.now,
  });

  @override
  State<VitalsTrackingView> createState() => _VitalsTrackingViewState();
}

class _VitalsTrackingViewState extends State<VitalsTrackingView> {
  late final VitalsTrackingController controller;
  bool _openingReport = false;

  @override
  void initState() {
    super.initState();
    controller = VitalsTrackingController(
      widget.repository ?? _appRepository(),
      now: widget.now,
    )..addListener(_refresh);
    controller.load();
  }

  @override
  void dispose() {
    controller
      ..removeListener(_refresh)
      ..dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: _paper,
    appBar: AppBar(
      backgroundColor: _paper,
      foregroundColor: T.ink,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      centerTitle: false,
      leading: Navigator.of(context).canPop()
          ? IconButton(
              icon: const Icon(Icons.arrow_back),
              onPressed: () => Navigator.of(context).pop(),
            )
          : null,
      titleSpacing: Navigator.of(context).canPop() ? 0 : 20,
      title: const Text(
        'Chỉ số sức khỏe',
        style: TextStyle(
          color: T.ink,
          fontSize: 23,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
    body: Stack(
      children: [
        RefreshIndicator(
          color: T.green,
          onRefresh: controller.load,
          child: ListView(
            key: const Key('vitals-scroll'),
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 36),
            children: [
              _MetricSwitch(controller: controller),
              const SizedBox(height: 12),
              _PeriodSwitch(
                controller: controller,
                onCustomRange: _openCustomRange,
              ),
              if (controller.hasCustomRange) ...[
                const SizedBox(height: 10),
                Text(
                  'Từ ${DateFormat('dd/MM/yyyy HH:mm').format(controller.customFrom!)} '
                  'đến ${DateFormat('dd/MM/yyyy HH:mm').format(controller.customTo!)}',
                  key: const Key('custom-range-summary'),
                  style: serif(12, color: T.n600),
                ),
              ],
              const SizedBox(height: 22),
              SectionLabel(
                'XU HƯỚNG',
                trailing: Text(
                  controller.metric == VitalMetricType.bloodPressure
                      ? 'mmHg'
                      : 'mmol/L',
                  style: serif(12, color: T.n600),
                ),
              ),
              const SizedBox(height: 8),
              _content(),
              const SizedBox(height: 22),
              PrimaryButton(
                'Ghi chỉ số mới',
                key: const Key('add-vital-reading'),
                onTap: controller.saving ? null : _openEntryForm,
              ),
              const SizedBox(height: 24),
              const SectionLabel('LỊCH SỬ ĐO'),
              const InkRule(bottom: 4),
              if (!controller.loading && controller.readings.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Text(
                    'Chưa có chỉ số trong khoảng thời gian này.',
                    key: const Key('vitals-empty'),
                    textAlign: TextAlign.center,
                    style: serif(14, color: T.n600),
                  ),
                )
              else
                ...controller.readings.map(
                  (reading) => _ReadingRow(
                    reading: reading,
                    onEdit: () => _openEntryForm(reading),
                    onDelete: () => _confirmDelete(reading),
                  ),
                ),
              const SizedBox(height: 24),
              OutlinedButton.icon(
                key: const Key('export-health-report-from-vitals'),
                onPressed: _openingReport ? null : _openHealthReport,
                icon: const Icon(Icons.picture_as_pdf_outlined),
                label: const Text('Xuất báo cáo sức khỏe'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: T.green,
                  minimumSize: const Size.fromHeight(52),
                  side: const BorderSide(color: T.green),
                  shape: const RoundedRectangleBorder(),
                ),
              ),
            ],
          ),
        ),
        if (controller.saving || _openingReport)
          const Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: LinearProgressIndicator(color: T.green),
          ),
      ],
    ),
  );

  Future<void> _openHealthReport() async {
    setState(() => _openingReport = true);
    try {
      final repository =
          widget.healthRecordRepository ?? _appHealthRecordRepository();
      final record = await repository.load();
      if (!mounted) return;
      if (record == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Hãy tạo hồ sơ sức khỏe trước khi xuất báo cáo.'),
          ),
        );
        return;
      }
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => HealthReportExportScreen(record: record),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Không thể tải hồ sơ sức khỏe. Vui lòng thử lại.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _openingReport = false);
    }
  }

  Widget _content() {
    if (controller.loading) {
      return const SizedBox(
        height: 220,
        child: Center(child: CircularProgressIndicator(color: T.green)),
      );
    }
    if (controller.error != null && controller.readings.isEmpty) {
      return SizedBox(
        height: 220,
        child: Column(
          key: const Key('vitals-error'),
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              controller.error!,
              textAlign: TextAlign.center,
              style: serif(13, color: T.red, height: 1.4),
            ),
            TextButton(
              onPressed: controller.load,
              child: const Text('Thử lại'),
            ),
          ],
        ),
      );
    }
    if (controller.readings.isEmpty) {
      return Container(
        height: 180,
        alignment: Alignment.center,
        decoration: BoxDecoration(border: Border.all(color: T.n300)),
        child: Text(
          'Biểu đồ sẽ xuất hiện sau khi bạn ghi chỉ số.',
          style: serif(13, color: T.n600),
        ),
      );
    }
    return _VitalsLineChart(
      key: const Key('vitals-line-chart'),
      readings: controller.readings.reversed.toList(growable: false),
      metric: controller.metric,
    );
  }

  Future<void> _openEntryForm([VitalReading? existing]) async {
    final reading = await showModalBottomSheet<VitalReading>(
      context: context,
      isScrollControlled: true,
      backgroundColor: T.ground,
      builder: (_) => _VitalEntrySheet(
        metric: controller.metric,
        now: controller.now,
        initial: existing,
      ),
    );
    if (reading == null) return;
    final saved = existing == null
        ? await controller.save(reading)
        : await controller.update(reading);
    if (!mounted) return;
    if (saved) {
      final flag = VitalReferenceRanges.classify(reading);
      if (flag.isOutside) {
        final urgentMessage =
            reading.metricType == VitalMetricType.bloodPressure
            ? 'Hãy đo lại ngay. Nếu kết quả vẫn ở mức này, hãy liên hệ cơ sở y tế ngay. '
                  'Nếu có đau ngực, khó thở, yếu hoặc tê, thay đổi thị lực, khó nói, lú lẫn hoặc ngất, hãy gọi 115.'
            : 'Hãy đo lại ngay. Nếu kết quả vẫn ở mức này hoặc bạn có triệu chứng bất thường, '
                  'hãy đến cơ sở y tế gần nhất hoặc gọi 115.';
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            icon: const Icon(Icons.warning_amber_rounded, color: T.red),
            title: Text(
              flag.isUrgent
                  ? 'Chỉ số có thể cần xử trí khẩn cấp'
                  : 'Chỉ số cần lưu ý',
            ),
            content: Text(
              flag.isUrgent
                  ? '${flag.label}. $urgentMessage Kết quả này không phải chẩn đoán y tế.'
                  : '${flag.label}. ${flag.advice} '
                        'Kết quả này không phải chẩn đoán y tế.',
            ),
            actions: [
              FilledButton(
                key: const Key('dismiss-vital-warning'),
                onPressed: () => Navigator.pop(context),
                child: const Text('Đã hiểu'),
              ),
            ],
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              existing == null
                  ? 'Đã lưu chỉ số sức khỏe.'
                  : 'Đã cập nhật chỉ số sức khỏe.',
            ),
          ),
        );
      }
    }
  }

  Future<void> _openCustomRange() async {
    final current = controller.now();
    final range = await showModalBottomSheet<({DateTime from, DateTime to})>(
      context: context,
      isScrollControlled: true,
      backgroundColor: T.ground,
      builder: (_) => _CustomRangeSheet(
        now: controller.now,
        initialFrom:
            controller.customFrom ?? VitalPeriod.quarter.start(current),
        initialTo: controller.customTo ?? current,
      ),
    );
    if (range == null) return;
    await controller.selectCustomRange(range.from, range.to);
  }

  Future<void> _confirmDelete(VitalReading reading) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Xóa chỉ số này?'),
        content: const Text('Thao tác này không thể hoàn tác.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            key: const Key('confirm-delete-vital'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    if (confirmed == true) await controller.remove(reading);
  }
}

class _MetricSwitch extends StatelessWidget {
  final VitalsTrackingController controller;
  const _MetricSwitch({required this.controller});

  @override
  Widget build(BuildContext context) => SegmentedButton<VitalMetricType>(
    key: const Key('vital-metric-switch'),
    segments: const [
      ButtonSegment(
        value: VitalMetricType.bloodPressure,
        label: Text('Huyết áp'),
      ),
      ButtonSegment(
        value: VitalMetricType.bloodGlucose,
        label: Text('Đường huyết'),
      ),
    ],
    selected: {controller.metric},
    showSelectedIcon: false,
    onSelectionChanged: (value) => controller.selectMetric(value.first),
    style: ButtonStyle(
      foregroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? T.ground : T.green,
      ),
      backgroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? T.green : T.ground,
      ),
    ),
  );
}

class _PeriodSwitch extends StatelessWidget {
  final VitalsTrackingController controller;
  final VoidCallback onCustomRange;
  const _PeriodSwitch({required this.controller, required this.onCustomRange});

  @override
  Widget build(BuildContext context) => Row(
    key: const Key('vital-period-switch'),
    children: [
      for (final period in VitalPeriod.values)
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(right: 6),
            child: ChoiceChip(
              key: Key('period-${period.name}'),
              label: SizedBox(
                width: double.infinity,
                child: Text(period.label, textAlign: TextAlign.center),
              ),
              labelPadding: EdgeInsets.zero,
              selected:
                  !controller.hasCustomRange && controller.period == period,
              onSelected: (_) => controller.selectPeriod(period),
              selectedColor: T.greenTint2,
              side: const BorderSide(color: T.n400),
              visualDensity: VisualDensity.compact,
            ),
          ),
        ),
      SizedBox(
        width: 42,
        child: IconButton(
          key: const Key('period-custom'),
          tooltip: 'Tùy chỉnh khoảng thời gian',
          onPressed: onCustomRange,
          padding: EdgeInsets.zero,
          style: IconButton.styleFrom(
            foregroundColor: T.green,
            backgroundColor: controller.hasCustomRange
                ? T.greenTint2
                : Colors.transparent,
            side: const BorderSide(color: T.n400),
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.all(Radius.circular(8)),
            ),
          ),
          icon: const Icon(Icons.tune),
        ),
      ),
    ],
  );
}

class _VitalsLineChart extends StatelessWidget {
  final List<VitalReading> readings;
  final VitalMetricType metric;

  const _VitalsLineChart({
    super.key,
    required this.readings,
    required this.metric,
  });

  @override
  Widget build(BuildContext context) {
    final allValues = <double>[
      for (final r in readings)
        if (metric == VitalMetricType.bloodPressure) ...[
          r.systolic!.toDouble(),
          r.diastolic!.toDouble(),
        ] else
          r.glucoseValue!,
    ];
    final min = allValues.reduce((a, b) => a < b ? a : b);
    final max = allValues.reduce((a, b) => a > b ? a : b);
    final padding = metric == VitalMetricType.bloodPressure ? 15.0 : 1.5;
    final lines = metric == VitalMetricType.bloodPressure
        ? [
            _line((r) => r.systolic!.toDouble(), T.red),
            _line((r) => r.diastolic!.toDouble(), T.greenMid),
          ]
        : [_line((r) => r.glucoseValue!, T.green)];

    return Container(
      height: 230,
      padding: const EdgeInsets.fromLTRB(8, 18, 14, 8),
      decoration: BoxDecoration(border: Border.all(color: T.n300)),
      child: LineChart(
        LineChartData(
          minY: (min - padding).clamp(0, double.infinity),
          maxY: max + padding,
          lineBarsData: lines,
          gridData: const FlGridData(show: true, drawVerticalLine: false),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            rightTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 32,
                interval: readings.length > 6
                    ? (readings.length / 4).ceilToDouble()
                    : 1,
                getTitlesWidget: (value, _) {
                  final index = value.round();
                  if (index < 0 || index >= readings.length) {
                    return const SizedBox();
                  }
                  return Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      DateFormat('dd/MM').format(readings[index].measuredAt),
                      style: serif(9, color: T.n600),
                    ),
                  );
                },
              ),
            ),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 30,
                getTitlesWidget: (value, _) => Text(
                  value.toStringAsFixed(
                    metric == VitalMetricType.bloodPressure ? 0 : 1,
                  ),
                  style: serif(9, color: T.n600),
                ),
              ),
            ),
          ),
          lineTouchData: LineTouchData(
            touchTooltipData: LineTouchTooltipData(
              getTooltipItems: (spots) => spots.map((spot) {
                final reading = readings[spot.x.round()];
                final context = reading.glucoseContext?.label;
                return LineTooltipItem(
                  '${spot.y.toStringAsFixed(metric == VitalMetricType.bloodPressure ? 0 : 1)}\n${DateFormat('dd/MM HH:mm').format(reading.measuredAt)}${context == null ? '' : '\n$context'}',
                  const TextStyle(color: Colors.white, fontSize: 11),
                );
              }).toList(),
            ),
          ),
        ),
      ),
    );
  }

  LineChartBarData _line(double Function(VitalReading) value, Color color) =>
      LineChartBarData(
        spots: [
          for (final (index, reading) in readings.indexed)
            FlSpot(index.toDouble(), value(reading)),
        ],
        color: color,
        barWidth: 2.5,
        isCurved: false,
        dotData: const FlDotData(show: true),
        belowBarData: BarAreaData(show: false),
      );
}

class _CustomRangeSheet extends StatefulWidget {
  final DateTime Function() now;
  final DateTime initialFrom;
  final DateTime initialTo;

  const _CustomRangeSheet({
    required this.now,
    required this.initialFrom,
    required this.initialTo,
  });

  @override
  State<_CustomRangeSheet> createState() => _CustomRangeSheetState();
}

class _CustomRangeSheetState extends State<_CustomRangeSheet> {
  late DateTime _from = widget.initialFrom;
  late DateTime _to = widget.initialTo;
  String? _error;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      20,
      20,
      20,
      MediaQuery.viewInsetsOf(context).bottom + 24,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Tùy chỉnh khoảng biểu đồ', style: titleStyle),
        const SizedBox(height: 18),
        _rangeRow('Từ', _from, true),
        const SizedBox(height: 16),
        _rangeRow('Đến', _to, false),
        if (_error != null) ...[
          const SizedBox(height: 10),
          Text(_error!, style: serif(12, color: T.red)),
        ],
        const SizedBox(height: 18),
        FilledButton(
          key: const Key('apply-custom-range'),
          onPressed: _apply,
          style: FilledButton.styleFrom(
            backgroundColor: T.green,
            foregroundColor: T.ground,
            minimumSize: const Size.fromHeight(50),
          ),
          child: const Text('Áp dụng'),
        ),
      ],
    ),
  );

  Widget _rangeRow(String label, DateTime value, bool isFrom) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: serif(14, weight: FontWeight.w600)),
      const SizedBox(height: 8),
      Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              key: Key('custom-${isFrom ? 'from' : 'to'}-date'),
              onPressed: () => _pickDate(isFrom),
              icon: const Icon(Icons.calendar_month_outlined),
              label: Text(DateFormat('dd/MM/yyyy').format(value)),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: OutlinedButton.icon(
              key: Key('custom-${isFrom ? 'from' : 'to'}-time'),
              onPressed: () => _pickTime(isFrom),
              icon: const Icon(Icons.schedule_outlined),
              label: Text(DateFormat('HH:mm').format(value)),
            ),
          ),
        ],
      ),
    ],
  );

  Future<void> _pickDate(bool isFrom) async {
    final value = isFrom ? _from : _to;
    final picked = await showDatePicker(
      context: context,
      initialDate: value,
      firstDate: DateTime(1900),
      lastDate: widget.now(),
    );
    if (picked == null) return;
    _setValue(
      isFrom,
      DateTime(picked.year, picked.month, picked.day, value.hour, value.minute),
    );
  }

  Future<void> _pickTime(bool isFrom) async {
    final value = isFrom ? _from : _to;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(value),
    );
    if (picked == null) return;
    _setValue(
      isFrom,
      DateTime(value.year, value.month, value.day, picked.hour, picked.minute),
    );
  }

  void _setValue(bool isFrom, DateTime value) {
    setState(() {
      if (isFrom) {
        _from = value;
      } else {
        _to = value;
      }
      _error = null;
    });
  }

  void _apply() {
    final now = widget.now();
    final error = _from.isAfter(_to)
        ? 'Thời điểm bắt đầu phải trước thời điểm kết thúc.'
        : _to.isAfter(now)
        ? 'Khoảng thời gian không thể kết thúc trong tương lai.'
        : null;
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.pop(context, (from: _from, to: _to));
  }
}

class _ReferenceNote extends StatelessWidget {
  const _ReferenceNote();

  @override
  Widget build(BuildContext context) => Panel(
    bg: const Color(0xFFFFF7D6),
    border: const Color(0xFFB7791F),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(
          Icons.warning_amber_rounded,
          color: Color(0xFF8A5A00),
          size: 21,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            'Ứng dụng đánh dấu các chỉ số cần lưu ý để hỗ trợ theo dõi. '
            'Kết quả không thay thế chẩn đoán y tế.',
            key: const Key('vitals-safety-note'),
            style: serif(12.5, color: const Color(0xFF6B4700), height: 1.45),
          ),
        ),
      ],
    ),
  );
}

class _ReadingRow extends StatelessWidget {
  final VitalReading reading;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  const _ReadingRow({
    required this.reading,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final flag = VitalReferenceRanges.classify(reading);
    final value = reading.metricType == VitalMetricType.bloodPressure
        ? '${reading.systolic}/${reading.diastolic} mmHg'
        : '${reading.glucoseValue!.toStringAsFixed(1)} mmol/L';
    final details = reading.metricType == VitalMetricType.bloodPressure
        ? 'Nhịp tim: ${reading.heartRate?.toString() ?? 'Chưa ghi'} nhịp/phút · '
              'Đã dùng thuốc: ${switch (reading.isMedicationTaken) {
                true => 'Có',
                false => 'Chưa',
                null => 'Không rõ',
              }}'
        : '${reading.glucoseContext!.label}${reading.insulinUnits == null ? '' : ' · Insulin: ${_formatInsulinUnits(reading.insulinUnits!)} đơn vị'}';
    return Container(
      key: Key(
        'vital-reading-${reading.id ?? reading.measuredAt.microsecondsSinceEpoch}',
      ),
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: T.n300)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            flag.isOutside
                ? Icons.warning_amber_rounded
                : Icons.check_circle_outline,
            color: flag.isOutside ? T.red : T.green,
            size: 21,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(value, style: serif(15, weight: FontWeight.w600)),
                Text(
                  '${DateFormat('dd/MM/yyyy HH:mm').format(reading.measuredAt)} · $details',
                  style: serif(12, color: T.n600),
                ),
                Text(
                  flag.isOutside ? '${flag.label}. ${flag.advice}' : flag.label,
                  style: serif(11.5, color: flag.isOutside ? T.red : T.green),
                ),
              ],
            ),
          ),
          Column(
            children: [
              IconButton(
                key: Key('edit-vital-${reading.id}'),
                tooltip: 'Sửa',
                onPressed: onEdit,
                icon: const Icon(Icons.edit_outlined, color: T.green),
              ),
              IconButton(
                key: Key('delete-vital-${reading.id}'),
                tooltip: 'Xóa',
                onPressed: onDelete,
                icon: const Icon(Icons.delete_outline, color: T.n600),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

String _formatInsulinUnits(double units) => units == units.roundToDouble()
    ? units.toStringAsFixed(0)
    : units.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '');

class _VitalEntrySheet extends StatefulWidget {
  final VitalMetricType metric;
  final DateTime Function() now;
  final VitalReading? initial;
  _VitalEntrySheet({required this.metric, required this.now, this.initial})
    : assert(initial == null || initial.metricType == metric);

  @override
  State<_VitalEntrySheet> createState() => _VitalEntrySheetState();
}

class _VitalEntrySheetState extends State<_VitalEntrySheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _first;
  late final TextEditingController _second;
  late final TextEditingController _heartRate;
  late final TextEditingController _insulinUnits;
  late final TextEditingController _note;
  late GlucoseContext _context;
  late _MedicationStatus _medicationStatus;
  late DateTime _measuredAt;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    _first = TextEditingController(
      text: widget.metric == VitalMetricType.bloodPressure
          ? initial?.systolic?.toString() ?? ''
          : initial?.glucoseValue == null
          ? ''
          : initial!.glucoseValue!.toString(),
    );
    _second = TextEditingController(text: initial?.diastolic?.toString() ?? '');
    _heartRate = TextEditingController(
      text: initial?.heartRate?.toString() ?? '',
    );
    _insulinUnits = TextEditingController(
      text: initial?.insulinUnits == null
          ? ''
          : _formatInsulinUnits(initial!.insulinUnits!),
    );
    _note = TextEditingController(text: initial?.note ?? '');
    _context = initial?.glucoseContext ?? GlucoseContext.fasting;
    _medicationStatus = _MedicationStatusValue.fromDatabase(
      initial?.isMedicationTaken,
    );
    _measuredAt = initial?.measuredAt ?? widget.now();
    _first.addListener(_refreshSubmitState);
    _second.addListener(_refreshSubmitState);
    _heartRate.addListener(_refreshSubmitState);
    _insulinUnits.addListener(_refreshSubmitState);
    _note.addListener(_refreshSubmitState);
  }

  @override
  void dispose() {
    _first.removeListener(_refreshSubmitState);
    _second.removeListener(_refreshSubmitState);
    _heartRate.removeListener(_refreshSubmitState);
    _insulinUnits.removeListener(_refreshSubmitState);
    _note.removeListener(_refreshSubmitState);
    _first.dispose();
    _second.dispose();
    _heartRate.dispose();
    _insulinUnits.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      20,
      20,
      20,
      MediaQuery.viewInsetsOf(context).bottom + 24,
    ),
    child: SingleChildScrollView(
      child: Form(
        key: _formKey,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${widget.initial == null ? 'Ghi' : 'Sửa'} ${widget.metric.label.toLowerCase()}',
              style: titleStyle,
            ),
            const SizedBox(height: 14),
            const _ReferenceNote(),
            const SizedBox(height: 18),
            if (widget.metric == VitalMetricType.bloodPressure)
              Column(
                children: [
                  _numberField(
                    _first,
                    'Tâm thu',
                    'mmHg',
                    key: const Key('systolic-field'),
                    validator: (value) {
                      final rangeError = _wholeNumberRangeError(
                        value,
                        label: 'Tâm thu',
                        minimum: 20,
                        maximum: 300,
                      );
                      if (rangeError != null) return rangeError;
                      final systolic = int.tryParse(value!.trim());
                      final diastolic = int.tryParse(_second.text.trim());
                      if (systolic != null &&
                          diastolic != null &&
                          systolic <= diastolic) {
                        return 'Tâm thu phải lớn hơn tâm trương.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  _numberField(
                    _second,
                    'Tâm trương',
                    'mmHg',
                    key: const Key('diastolic-field'),
                    validator: (value) {
                      final rangeError = _wholeNumberRangeError(
                        value,
                        label: 'Tâm trương',
                        minimum: 15,
                        maximum: 250,
                      );
                      if (rangeError != null) return rangeError;
                      final systolic = int.tryParse(_first.text.trim());
                      final diastolic = int.tryParse(value!.trim());
                      if (systolic != null &&
                          diastolic != null &&
                          systolic <= diastolic) {
                        return 'Tâm trương phải nhỏ hơn tâm thu.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  _numberField(
                    _heartRate,
                    'Nhịp tim',
                    'nhịp/phút',
                    key: const Key('heart-rate-field'),
                    validator: (value) => _wholeNumberRangeError(
                      value,
                      label: 'Nhịp tim',
                      minimum: 15,
                      maximum: 300,
                      unit: 'nhịp/phút',
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<_MedicationStatus>(
                    key: const Key('medication-taken-field'),
                    initialValue: _medicationStatus,
                    decoration: const InputDecoration(
                      labelText: 'Đã dùng thuốc trước khi đo?',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      for (final status in _MedicationStatus.values)
                        DropdownMenuItem(
                          value: status,
                          child: Text(status.label),
                        ),
                    ],
                    onChanged: (value) => setState(
                      () => _medicationStatus =
                          value ?? _MedicationStatus.unknown,
                    ),
                  ),
                ],
              )
            else ...[
              _numberField(
                _first,
                'Đường huyết',
                'mmol/L',
                decimal: true,
                key: const Key('glucose-field'),
                validator: _glucoseRangeError,
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<GlucoseContext>(
                key: const Key('glucose-context-field'),
                initialValue: _context,
                decoration: const InputDecoration(
                  labelText: 'Bối cảnh đo',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final value in GlucoseContext.values)
                    DropdownMenuItem(value: value, child: Text(value.label)),
                ],
                onChanged: (value) =>
                    setState(() => _context = value ?? _context),
              ),
              const SizedBox(height: 14),
              _numberField(
                _insulinUnits,
                'Liều insulin (không bắt buộc)',
                'đơn vị',
                decimal: true,
                key: const Key('insulin-units-field'),
                validator: _optionalInsulinRangeError,
              ),
            ],
            const SizedBox(height: 14),
            Row(
              key: const Key('measured-at-field'),
              children: [
                Expanded(
                  child: _dateTimeField(
                    key: const Key('measured-date-field'),
                    label: 'Ngày đo',
                    value: DateFormat('dd/MM/yyyy').format(_measuredAt),
                    icon: Icons.calendar_month_outlined,
                    onTap: _pickDate,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _dateTimeField(
                    key: const Key('measured-time-field'),
                    label: 'Giờ đo',
                    value: DateFormat('HH:mm').format(_measuredAt),
                    icon: Icons.schedule_outlined,
                    onTap: _pickTime,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _note,
              maxLength: 500,
              decoration: const InputDecoration(
                labelText: 'Ghi chú (không bắt buộc)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(
              key: const Key('save-vital-reading'),
              onPressed: _canSubmit ? _submit : null,
              style: FilledButton.styleFrom(
                backgroundColor: T.green,
                foregroundColor: T.ground,
                disabledBackgroundColor: T.n300,
                disabledForegroundColor: T.n600,
                minimumSize: const Size.fromHeight(50),
              ),
              child: Text(
                widget.initial == null ? 'Lưu chỉ số' : 'Cập nhật chỉ số',
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _numberField(
    TextEditingController controller,
    String label,
    String suffix, {
    bool decimal = false,
    Key? key,
    String? Function(String?)? validator,
  }) => TextFormField(
    key: key,
    controller: controller,
    keyboardType: TextInputType.numberWithOptions(decimal: decimal),
    inputFormatters: [
      FilteringTextInputFormatter.allow(
        decimal ? RegExp(r'[0-9,.]') : RegExp(r'[0-9]'),
      ),
    ],
    decoration: InputDecoration(
      labelText: label,
      suffixText: suffix,
      floatingLabelBehavior: FloatingLabelBehavior.always,
      errorMaxLines: 2,
      border: const OutlineInputBorder(),
    ),
    validator:
        validator ??
        (value) => value == null || value.trim().isEmpty ? 'Bắt buộc' : null,
  );

  Widget _dateTimeField({
    required Key key,
    required String label,
    required String value,
    required IconData icon,
    required VoidCallback onTap,
  }) => InkWell(
    key: key,
    onTap: onTap,
    borderRadius: BorderRadius.circular(4),
    child: InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        suffixIcon: Icon(icon),
        border: const OutlineInputBorder(),
      ),
      child: Text(value),
    ),
  );

  String? _wholeNumberRangeError(
    String? value, {
    required String label,
    required int minimum,
    required int maximum,
    String unit = 'mmHg',
  }) {
    if (value == null || value.trim().isEmpty) return 'Bắt buộc';
    final parsed = int.tryParse(value.trim());
    if (parsed == null || parsed < minimum || parsed > maximum) {
      return '$label phải từ $minimum đến $maximum $unit.';
    }
    return null;
  }

  String? _glucoseRangeError(String? value) {
    if (value == null || value.trim().isEmpty) return 'Bắt buộc';
    final parsed = double.tryParse(value.trim().replaceAll(',', '.'));
    if (parsed == null || parsed < 1 || parsed > 60) {
      return 'Đường huyết phải từ 1,0 đến 60,0 mmol/L.';
    }
    return null;
  }

  String? _optionalInsulinRangeError(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    final parsed = double.tryParse(value.trim().replaceAll(',', '.'));
    if (parsed == null || parsed < 0.01 || parsed > 1000) {
      return 'Liều insulin phải từ 0,01 đến 1.000 đơn vị.';
    }
    return null;
  }

  bool get _canSubmit {
    if (_note.text.trim().length > 500 || _measuredAt.isAfter(widget.now())) {
      return false;
    }

    if (widget.metric == VitalMetricType.bloodGlucose) {
      return _glucoseRangeError(_first.text) == null &&
          _optionalInsulinRangeError(_insulinUnits.text) == null;
    }

    final systolic = int.tryParse(_first.text.trim());
    final diastolic = int.tryParse(_second.text.trim());
    final heartRate = int.tryParse(_heartRate.text.trim());
    return systolic != null &&
        systolic >= 20 &&
        systolic <= 300 &&
        diastolic != null &&
        diastolic >= 15 &&
        diastolic <= 250 &&
        systolic > diastolic &&
        heartRate != null &&
        heartRate >= 15 &&
        heartRate <= 300;
  }

  void _refreshSubmitState() {
    if (mounted) setState(() {});
  }

  Future<void> _pickDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _measuredAt,
      firstDate: DateTime(1900),
      lastDate: widget.now(),
    );
    if (date == null || !mounted) return;
    _setMeasuredAt(
      DateTime(
        date.year,
        date.month,
        date.day,
        _measuredAt.hour,
        _measuredAt.minute,
      ),
    );
  }

  Future<void> _pickTime() async {
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_measuredAt),
    );
    if (time == null) return;
    _setMeasuredAt(
      DateTime(
        _measuredAt.year,
        _measuredAt.month,
        _measuredAt.day,
        time.hour,
        time.minute,
      ),
    );
  }

  void _setMeasuredAt(DateTime selected) {
    if (selected.isAfter(widget.now())) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Thời điểm đo không thể ở trong tương lai.'),
        ),
      );
      return;
    }
    setState(() => _measuredAt = selected);
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final VitalReading reading;
    if (widget.metric == VitalMetricType.bloodPressure) {
      reading = VitalReading.bloodPressure(
        id: widget.initial?.id,
        systolic: int.parse(_first.text),
        diastolic: int.parse(_second.text),
        heartRate: int.parse(_heartRate.text),
        isMedicationTaken: _medicationStatus.databaseValue,
        measuredAt: _measuredAt,
        note: _note.text,
      );
    } else {
      reading = VitalReading.bloodGlucose(
        id: widget.initial?.id,
        value: double.parse(_first.text.replaceAll(',', '.')),
        context: _context,
        insulinUnits: _insulinUnits.text.trim().isEmpty
            ? null
            : double.parse(_insulinUnits.text.replaceAll(',', '.')),
        measuredAt: _measuredAt,
        note: _note.text,
      );
    }
    final validation = reading.validationError(now: widget.now());
    if (validation != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(validation)));
      return;
    }
    Navigator.pop(context, reading);
  }
}

enum _MedicationStatus { unknown, taken, notTaken }

extension _MedicationStatusValue on _MedicationStatus {
  static _MedicationStatus fromDatabase(bool? value) => switch (value) {
    true => _MedicationStatus.taken,
    false => _MedicationStatus.notTaken,
    null => _MedicationStatus.unknown,
  };

  String get label => switch (this) {
    _MedicationStatus.unknown => 'Không rõ / Không ghi nhận',
    _MedicationStatus.taken => 'Đã dùng thuốc',
    _MedicationStatus.notTaken => 'Chưa dùng thuốc',
  };

  bool? get databaseValue => switch (this) {
    _MedicationStatus.unknown => null,
    _MedicationStatus.taken => true,
    _MedicationStatus.notTaken => false,
  };
}

VitalReadingRepository _appRepository() {
  if (!supabaseReady) return const _UnavailableVitalReadingRepository();
  return SupabaseVitalReadingRepository(Supabase.instance.client);
}

HealthRecordRepository _appHealthRecordRepository() {
  if (!supabaseReady) return const _UnavailableHealthRecordRepository();
  return SupabaseHealthRecordRepository(Supabase.instance.client);
}

class _UnavailableHealthRecordRepository implements HealthRecordRepository {
  const _UnavailableHealthRecordRepository();

  @override
  Future<HealthRecord?> load() =>
      Future.error(StateError('Chưa cấu hình Supabase.'));

  @override
  Future<HealthRecord> save(HealthRecord record) =>
      Future.error(UnsupportedError('Không thể lưu hồ sơ từ màn hình chỉ số.'));
}

class _UnavailableVitalReadingRepository implements VitalReadingRepository {
  const _UnavailableVitalReadingRepository();

  @override
  Future<VitalReading> create(VitalReading reading) =>
      Future.error(StateError('Chưa cấu hình Supabase.'));

  @override
  Future<VitalReading> update(VitalReading reading) =>
      Future.error(StateError('Chưa cấu hình Supabase.'));

  @override
  Future<void> delete(String id) =>
      Future.error(StateError('Chưa cấu hình Supabase.'));

  @override
  Future<List<VitalReading>> load({
    VitalMetricType? metricType,
    required DateTime from,
    required DateTime to,
  }) => Future.error(
    StateError(
      'Chưa cấu hình Supabase. Chạy ứng dụng với --dart-define-from-file=env.json.',
    ),
  );
}
