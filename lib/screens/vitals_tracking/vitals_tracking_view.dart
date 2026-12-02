import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../core/network/page_connection.dart';
import '../../core/ui/paged_list.dart';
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

const _paper = T.ground; // same page colour as the rest of the app (Fu 18/11)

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
              icon: const PhosphorIcon(PhosphorIconsRegular.arrowLeft),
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
    bottomNavigationBar: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(T.pageH, 6, T.pageH, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: PrimaryButton(
                    'Ghi chỉ số mới',
                    key: const Key('add-vital-reading'),
                    onTap: controller.saving ? null : _openEntryForm,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: SecondaryButton(
                    'Xuất PDF',
                    key: const Key('export-health-report-from-vitals'),
                    onTap: _openingReport ? null : _openHealthReport,
                    icon: PhosphorIconsRegular.filePdf,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
    body: ClinicalBackdrop(
      child: Stack(
        children: [
          RefreshIndicator(
            color: T.green,
            onRefresh: controller.load,
            child: ListView(
              key: const Key('vitals-scroll'),
              padding: const EdgeInsets.fromLTRB(T.pageH, 10, T.pageH, 20),
              children: [
                const ClinicalSpotlight(
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Theo dõi tại nhà',
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                                color: T.ink,
                              ),
                            ),
                            SizedBox(height: 5),
                            Text(
                              'Ghi lại kết quả đo và xem xu hướng theo thời gian.',
                              style: TextStyle(
                                fontSize: 13,
                                height: 1.4,
                                color: T.n700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(width: 12),
                      ClinicalIllustration(ClinicalArt.vitals, size: 82),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                _MetricSwitch(controller: controller),
                const SizedBox(height: 12),
                _PeriodSwitch(
                  controller: controller,
                  onCustomRange: _openCustomRange,
                ),
                const SizedBox(height: 8),
                _content(),
                const SizedBox(height: 24),
                const SectionLabel('Lịch sử đo'),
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
                  for (final (index, reading)
                      in controller.readings.take(10).indexed)
                    _ReadingRow(
                      reading: reading,
                      showDate:
                          index == 0 ||
                          !DateUtils.isSameDay(
                            controller.readings[index - 1].measuredAt,
                            reading.measuredAt,
                          ),
                      onEdit: () => _openEntryForm(reading),
                      onDelete: () => _confirmDelete(reading),
                    ),
                if (controller.readings.length > 10) ...[
                  const SizedBox(height: 12),
                  SecondaryButton(
                    'Xem tất cả',
                    key: const Key('vitals-view-all'),
                    onTap: _openHistory,
                  ),
                ],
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
    ),
  );

  Future<void> _openHistory() async {
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => _VitalsHistory(
        repository: controller.repository,
        metric: controller.metric,
        from: controller.rangeFrom,
        to: controller.rangeTo,
        onEdit: _openEntryForm,
        onDelete: _confirmDelete,
      ),
    ));
  }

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
        ConnectedMaterialPageRoute<void>(
          offlineMessage: 'Kết nối Internet để tải dữ liệu mới cho báo cáo hoặc tạo mã QR.',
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
      if (controller.error == vitalConnectionErrorMessage) {
        return ConnectionRetry(
          key: const Key('vitals-error'),
          message: vitalConnectionErrorMessage,
          onRetry: controller.load,
        );
      }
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
    final onClearRange = controller.hasCustomRange
        ? controller.clearCustomRange
        : null;
    if (controller.readings.isEmpty) {
      // Giữ nguyên khung như khi có biểu đồ để vẫn thấy đang xem khoảng nào
      // và bỏ được khoảng tùy chỉnh.
      return _ChartFrame(
        key: const Key('vitals-chart-empty'),
        children: [
          _ChartTitleRow(label: _periodLabel(), onClearRange: onClearRange),
          SizedBox(
            height: 150,
            child: Center(
              child: Text(
                'Chưa có chỉ số trong khoảng thời gian này.',
                textAlign: TextAlign.center,
                style: serif(13, color: T.n600),
              ),
            ),
          ),
        ],
      );
    }
    return _VitalsLineChart(
      key: const Key('vitals-line-chart'),
      readings: controller.readings.reversed.toList(growable: false),
      metric: controller.metric,
      periodLabel: _periodLabel(),
      timeAxis: controller.timeAxis,
      onClearRange: onClearRange,
    );
  }

  String _periodLabel() {
    final from = controller.rangeFrom;
    final to = controller.rangeTo;
    if (controller.timeAxis?.scale.slotIsDay == false) {
      final month = DateFormat('MM/yyyy');
      return '${month.format(from)} – ${month.format(to)}';
    }
    final date = DateFormat('dd/MM/yyyy');
    if (!controller.hasCustomRange && controller.period == VitalPeriod.day) {
      return date.format(to);
    }
    return '${date.format(from)} – ${date.format(to)}';
  }

  Future<void> _openEntryForm([VitalReading? existing]) async {
    VitalReading? draft = existing;
    String? draftError;
    while (true) {
      if (!mounted) return;
      final reading = await showModalBottomSheet<VitalReading>(
        context: context,
        isScrollControlled: true,
        backgroundColor: T.ground,
        builder: (_) => _VitalEntrySheet(
          metric: controller.metric,
          now: controller.now,
          initial: draft,
          editing: existing != null,
          operationError: draftError,
        ),
      );
      if (reading == null) return;
      final saved = existing == null
          ? await controller.save(reading)
          : await controller.update(reading);
      if (!mounted) return;
      if (!saved) {
        draft = reading;
        draftError = controller.error ?? vitalUnknownErrorMessage;
        continue;
      }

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
            scrollable: true,
            icon: const PhosphorIcon(PhosphorIconsRegular.warning, color: T.red),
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
      return;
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
            controller.customFrom ?? VitalPeriod.quarter.rollingStart(current),
        initialTo: controller.customTo ?? current,
      ),
    );
    if (range == null) return;
    await controller.selectCustomRange(range.from, range.to);
  }

  Future<void> _confirmDelete(VitalReading reading) async {
    final confirmed = await showClinicalConfirmation(
      context,
      ClinicalConfirmation(
        title: 'Xóa chỉ số này?',
        message: 'Kết quả đo sẽ bị xóa khỏi lịch sử chỉ số sức khỏe.',
        confirmLabel: 'Xóa',
        confirmKey: const Key('confirm-delete-vital'),
        destructive: true,
      ),
    );
    if (confirmed != true) return;
    final removed = await controller.remove(reading);
    if (!mounted || removed) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        key: const Key('vitals-operation-error'),
        content: Text(controller.error ?? vitalUnknownErrorMessage),
      ),
    );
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
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const gap = 6.0;
      const customWidth = 42.0;
      final width = (constraints.maxWidth - customWidth - gap * 4 - 1) / 4;
      final fitsOneRow = width >= 54 && MediaQuery.textScalerOf(context).scale(14) <= 16;
      return Wrap(
        key: const Key('vital-period-switch'),
        spacing: gap,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final period in VitalPeriod.values)
            SizedBox(
              width: fitsOneRow ? width : null,
              child: ChoiceChip(
                key: Key('period-${period.name}'),
                label: fitsOneRow
                    ? SizedBox(
                        width: double.infinity,
                        child: Text(period.label, textAlign: TextAlign.center),
                      )
                    : Text(period.label),
                padding: const EdgeInsets.symmetric(horizontal: 4),
                labelPadding: const EdgeInsets.symmetric(horizontal: 2),
                showCheckmark: false,
                selected: !controller.hasCustomRange && controller.period == period,
                onSelected: (_) => controller.selectPeriod(period),
                selectedColor: T.greenTint2,
                side: const BorderSide(color: T.n400),
              ),
            ),
          SizedBox(
            width: customWidth,
            child: IconButton(
              key: const Key('period-custom'),
              tooltip: 'Tùy chỉnh khoảng thời gian',
              onPressed: onCustomRange,
              padding: EdgeInsets.zero,
              style: IconButton.styleFrom(
                foregroundColor: T.green,
                backgroundColor: controller.hasCustomRange ? T.greenTint2 : Colors.transparent,
                side: const BorderSide(color: T.n400),
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.all(Radius.circular(8)),
                ),
              ),
              icon: const PhosphorIcon(PhosphorIconsRegular.slidersHorizontal),
            ),
          ),
        ],
      );
    },
  );
}

const _systolicColor = T.red;
const _diastolicColor = Color(0xFFE56B8F);

/// Một chấm trên biểu đồ: một lần đo (Ngày, Tuần, tùy chỉnh), hoặc trung bình
/// các lần đo trong một ngày (Quý) hay một tháng (Tháng).
class _ChartPoint {
  final double x;
  final String label;
  final List<VitalReading> readings;
  const _ChartPoint(this.x, this.label, this.readings);

  double average(double Function(VitalReading) value) =>
      readings.map(value).reduce((a, b) => a + b) / readings.length;
}

class _VitalsLineChart extends StatefulWidget {
  /// Các lần đo theo thứ tự thời gian tăng dần.
  final List<VitalReading> readings;
  final VitalMetricType metric;

  /// Khoảng thời gian đang xem, hiện ở đầu khung khi chưa chọn chấm nào.
  final String periodLabel;

  /// Trục hoành theo thời gian (Tuần, Quý, Tháng) thay vì theo thứ tự bản ghi.
  final VitalTimeAxis? timeAxis;

  /// Có khi đang xem khoảng tùy chỉnh: nút ✕ ở đầu khung bỏ khoảng đó.
  final VoidCallback? onClearRange;

  const _VitalsLineChart({
    super.key,
    required this.readings,
    required this.metric,
    required this.periodLabel,
    this.timeAxis,
    this.onClearRange,
  });

  @override
  State<_VitalsLineChart> createState() => _VitalsLineChartState();
}

class _VitalsLineChartState extends State<_VitalsLineChart> {
  /// Chấm đang chọn: chạm một chấm thì giữ sáng và đầu khung đổi sang số liệu
  /// của chấm đó, tới khi chạm chỗ trống hoặc bấm đóng.
  int? _selected;

  VitalMetricType get metric => widget.metric;
  VitalTimeAxis? get timeAxis => widget.timeAxis;
  bool get _bloodPressure => metric == VitalMetricType.bloodPressure;

  /// Quý/Tháng nhiều điểm nên chỉ vẽ chấm; Tuần vẫn nối đường.
  bool get _dotsOnly =>
      timeAxis != null && timeAxis!.scale != VitalChartScale.week;

  @override
  void didUpdateWidget(_VitalsLineChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(oldWidget.readings, widget.readings) ||
        oldWidget.timeAxis != widget.timeAxis) {
      _selected = null;
    }
  }

  List<_ChartPoint> _points() {
    final axis = timeAxis;
    if (axis == null) {
      return [
        for (final (index, reading) in widget.readings.indexed)
          _ChartPoint(
            index.toDouble(),
            DateFormat('dd/MM/yyyy HH:mm').format(reading.measuredAt),
            [reading],
          ),
      ];
    }
    final groups = <DateTime, List<VitalReading>>{};
    for (final reading in widget.readings) {
      final at = reading.measuredAt;
      final key = axis.scale.groupsByMonth
          ? DateTime(at.year, at.month)
          : DateTime(at.year, at.month, at.day);
      groups.putIfAbsent(key, () => []).add(reading);
    }
    return [
      for (final MapEntry(key: day, value: readings) in groups.entries)
        _ChartPoint(
          switch (axis.scale) {
            VitalChartScale.week => _dayOffset(axis, day).toDouble(),
            VitalChartScale.quarter =>
              _monthOffset(axis, day) +
                  (day.day - 0.5) / DateTime(day.year, day.month + 1, 0).day -
                  0.5,
            VitalChartScale.year => _monthOffset(axis, day).toDouble(),
          },
          switch (axis.scale) {
            VitalChartScale.week =>
              '${_weekdayNames[day.weekday - 1]}, '
                  '${DateFormat('dd/MM/yyyy').format(day)}',
            VitalChartScale.quarter => DateFormat('dd/MM/yyyy').format(day),
            VitalChartScale.year => 'Tháng ${day.month}/${day.year}',
          },
          readings,
        ),
    ];
  }

  static const _weekdayNames = [
    'Thứ hai',
    'Thứ ba',
    'Thứ tư',
    'Thứ năm',
    'Thứ sáu',
    'Thứ bảy',
    'Chủ nhật',
  ];
  static const _weekdayShort = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];

  /// Tâm mỗi ô (ngày hoặc tháng) nằm ở số nguyên, trùng với nhãn trục hoành.
  static int _monthOffset(VitalTimeAxis axis, DateTime at) =>
      (at.year - axis.start.year) * 12 + at.month - axis.start.month;

  static int _dayOffset(VitalTimeAxis axis, DateTime at) =>
      DateTime.utc(at.year, at.month, at.day)
          .difference(
            DateTime.utc(axis.start.year, axis.start.month, axis.start.day),
          )
          .inDays;

  void _onTouch(FlTouchEvent event, LineTouchResponse? response) {
    final spots = response?.lineBarSpots;
    final hit = spots == null || spots.isEmpty ? null : spots.first.spotIndex;
    if (event is FlTapUpEvent) {
      setState(() => _selected = hit);
    } else if (hit != null &&
        hit != _selected &&
        (event is FlPanUpdateEvent ||
            event is FlLongPressStart ||
            event is FlLongPressMoveUpdate)) {
      // Rê ngón tay dọc biểu đồ để dò từng điểm.
      setState(() => _selected = hit);
    }
  }

  @override
  Widget build(BuildContext context) {
    final points = _points();
    final selected = _selected != null && _selected! < points.length
        ? points[_selected!]
        : null;

    final values = <double>[
      for (final r in widget.readings)
        if (_bloodPressure) ...[
          r.systolic!.toDouble(),
          r.diastolic!.toDouble(),
        ] else
          r.glucoseValue!,
    ];
    final low = values.reduce((a, b) => a < b ? a : b);
    final high = values.reduce((a, b) => a > b ? a : b);
    // Trục tung chỉ ghi vài mốc có nghĩa: hai đầu và các ngưỡng tham chiếu.
    final double minY = _bloodPressure
        ? ((low - 10) / 10).floorToDouble().clamp(0, 5) * 10
        : (low - 1).floorToDouble().clamp(0, 3);
    final double maxY = _bloodPressure
        ? (((high + 10) / 10).ceilToDouble() * 10).clamp(160, 300)
        : (high + 1).ceilToDouble().clamp(10, 70);
    final references = _bloodPressure ? const [80.0, 120.0] : const [3.9, 7.0];
    bool isMark(double value) =>
        (value - minY).abs() < 0.01 ||
        (value - maxY).abs() < 0.01 ||
        references.any((r) => (value - r).abs() < 0.01);

    final colors = _bloodPressure
        ? const [_systolicColor, _diastolicColor]
        : const [T.green];
    final lines = _bloodPressure
        ? [
            _line(points, (r) => r.systolic!.toDouble(), colors[0]),
            _line(points, (r) => r.diastolic!.toDouble(), colors[1]),
          ]
        : [_line(points, (r) => r.glucoseValue!, colors[0])];

    return _ChartFrame(
      children: [
        _ChartHeader(
          label: selected?.label ?? widget.periodLabel,
          readings: selected?.readings ?? widget.readings,
          metric: metric,
          isSelection: selected != null,
          onClose: () => setState(() => _selected = null),
          onClearRange: widget.onClearRange,
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 210,
          child: LineChart(
            LineChartData(
              minX: timeAxis == null ? null : -0.5,
              maxX: timeAxis == null ? null : timeAxis!.scale.slots - 0.5,
              minY: minY,
              maxY: maxY,
              lineBarsData: lines,
              gridData: FlGridData(
                drawVerticalLine: false,
                horizontalInterval: _bloodPressure ? 10 : 0.1,
                checkToShowHorizontalLine: isMark,
                getDrawingHorizontalLine: (_) =>
                    const FlLine(color: T.n300, strokeWidth: 1),
              ),
              borderData: FlBorderData(show: false),
              titlesData: FlTitlesData(
                topTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
                leftTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
                rightTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 34,
                    interval: _bloodPressure ? 10 : 0.1,
                    getTitlesWidget: (value, meta) {
                      if (!isMark(value)) return const SizedBox();
                      return SideTitleWidget(
                        meta: meta,
                        child: Text(
                          value.toStringAsFixed(_bloodPressure ? 0 : 1),
                          style: serif(10, color: T.n600),
                        ),
                      );
                    },
                  ),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize:
                        timeAxis == null ||
                            timeAxis!.scale == VitalChartScale.quarter
                        ? 30
                        : 40,
                    interval: timeAxis != null
                        ? 1
                        : points.length > 6
                        ? (points.length / 4).ceilToDouble()
                        : 1,
                    getTitlesWidget: (value, meta) =>
                        _bottomTitle(value, meta, points),
                  ),
                ),
              ),
              lineTouchData: LineTouchData(
                handleBuiltInTouches: false,
                touchSpotThreshold: _dotsOnly ? 24 : 16,
                touchCallback: _onTouch,
                getTouchedSpotIndicator: (bar, indexes) {
                  final index = lines.indexOf(bar);
                  final color = colors[index < 0 ? 0 : index];
                  return [
                    for (final _ in indexes)
                      TouchedSpotIndicatorData(
                        const FlLine(
                          color: T.n500,
                          strokeWidth: 1,
                          dashArray: [4, 3],
                        ),
                        FlDotData(
                          getDotPainter: (_, _, _, _) => FlDotCirclePainter(
                            radius: 7,
                            color: color,
                            strokeWidth: 2.5,
                            strokeColor: Colors.white,
                          ),
                        ),
                      ),
                  ];
                },
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _bottomTitle(double value, TitleMeta meta, List<_ChartPoint> points) {
    final axis = timeAxis;
    if (value != value.roundToDouble()) return const SizedBox();
    final offset = value.round();
    if (axis != null) {
      if (offset < 0 || offset >= axis.scale.slots) return const SizedBox();
      if (axis.scale.slotIsDay) {
        final day = DateTime(
          axis.start.year,
          axis.start.month,
          axis.start.day + offset,
        );
        return SideTitleWidget(
          meta: meta,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _weekdayShort[day.weekday - 1],
                style: serif(9, color: T.n700, weight: FontWeight.w600),
              ),
              Text(
                DateFormat('dd/MM').format(day),
                style: serif(8, color: T.n500),
              ),
            ],
          ),
        );
      }
      final month = DateTime(axis.start.year, axis.start.month + offset);
      // Tháng: chỉ ghi tháng lẻ, kèm năm dưới Tháng 1 như Samsung Health.
      if (axis.scale.groupsByMonth && month.month.isEven) {
        return const SizedBox();
      }
      return SideTitleWidget(
        meta: meta,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Tháng ${month.month}', style: serif(9, color: T.n600)),
            if (axis.scale.groupsByMonth && month.month == 1)
              Text('${month.year}', style: serif(8, color: T.n500)),
          ],
        ),
      );
    }
    if (offset < 0 || offset >= points.length) return const SizedBox();
    return SideTitleWidget(
      meta: meta,
      child: Text(
        DateFormat('dd/MM').format(points[offset].readings.first.measuredAt),
        style: serif(9, color: T.n600),
      ),
    );
  }

  LineChartBarData _line(
    List<_ChartPoint> points,
    double Function(VitalReading) value,
    Color color,
  ) => LineChartBarData(
    spots: [for (final point in points) FlSpot(point.x, point.average(value))],
    // Tháng/Quý thì đường nối dày đặc, chỉ để chấm cho dễ nhìn và dễ chạm.
    // barWidth 0 vẫn vẽ nét mảnh, nên ẩn đường bằng màu trong suốt.
    color: _dotsOnly ? Colors.transparent : color,
    barWidth: 2.5,
    isCurved: false,
    dotData: _dotsOnly
        ? FlDotData(
            getDotPainter: (_, _, _, _) =>
                FlDotCirclePainter(radius: 4.5, color: color, strokeWidth: 0),
          )
        : const FlDotData(show: true),
    belowBarData: BarAreaData(show: false),
    showingIndicators: _selected == null || _selected! >= points.length
        ? const []
        : [_selected!],
  );
}

/// Khung trắng chung của biểu đồ, dùng cả khi chưa có dữ liệu.
class _ChartFrame extends StatelessWidget {
  final List<Widget> children;
  const _ChartFrame({super.key, required this.children});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(16, 12, 8, 10),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: T.n300),
      borderRadius: BorderRadius.circular(T.dialogRadius),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
}

/// Dòng đầu khung: khoảng thời gian (hoặc chấm đang chọn) và nút ✕. Đang chọn
/// chấm thì ✕ về tổng quan; ngoài ra, đang xem khoảng tùy chỉnh thì ✕ bỏ nó.
class _ChartTitleRow extends StatelessWidget {
  final String label;
  final VoidCallback? onCloseSelection;
  final VoidCallback? onClearRange;

  const _ChartTitleRow({
    required this.label,
    this.onCloseSelection,
    this.onClearRange,
  });

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 32,
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            key: const Key('vitals-chart-period'),
            style: serif(13, color: T.n700),
          ),
        ),
        if (onCloseSelection != null)
          IconButton(
            key: const Key('vitals-chart-selection-close'),
            tooltip: 'Về tổng quan',
            onPressed: onCloseSelection,
            padding: EdgeInsets.zero,
            icon: const PhosphorIcon(PhosphorIconsRegular.x, size: 20, color: T.n600),
          )
        else if (onClearRange != null)
          IconButton(
            key: const Key('clear-custom-range'),
            tooltip: 'Bỏ khoảng tùy chỉnh',
            onPressed: onClearRange,
            padding: EdgeInsets.zero,
            icon: const PhosphorIcon(PhosphorIconsRegular.x, size: 20, color: T.n600),
          ),
      ],
    ),
  );
}

/// Đầu khung biểu đồ kiểu Samsung Health: khoảng thời gian (hoặc chấm đang
/// chọn) rồi khoảng thấp nhất–cao nhất bằng chữ lớn.
class _ChartHeader extends StatelessWidget {
  final String label;
  final List<VitalReading> readings;
  final VitalMetricType metric;
  final bool isSelection;
  final VoidCallback onClose;
  final VoidCallback? onClearRange;

  const _ChartHeader({
    required this.label,
    required this.readings,
    required this.metric,
    required this.isSelection,
    required this.onClose,
    this.onClearRange,
  });

  static String _range(Iterable<num> values, int digits) {
    final sorted = values.toList()..sort();
    final low = sorted.first.toStringAsFixed(digits);
    final high = sorted.last.toStringAsFixed(digits);
    return low == high ? low : '$low–$high';
  }

  @override
  Widget build(BuildContext context) {
    final single = isSelection && readings.length == 1 ? readings.first : null;
    final flag = single == null ? null : VitalReferenceRanges.classify(single);
    final stats = metric == VitalMetricType.bloodPressure
        ? [
            _BigStat(
              name: 'Tâm thu',
              color: _systolicColor,
              value: _range(readings.map((r) => r.systolic!), 0),
              unit: 'mmHg',
            ),
            _BigStat(
              name: 'Tâm trương',
              color: _diastolicColor,
              value: _range(readings.map((r) => r.diastolic!), 0),
              unit: 'mmHg',
            ),
          ]
        : [
            _BigStat(
              name: 'Đường huyết',
              color: T.green,
              value: _range(readings.map((r) => r.glucoseValue!), 1),
              unit: 'mmol/L',
            ),
          ];
    final footnote = single != null
        ? _readingDetails(single)
        : '${readings.length} lần đo';

    return Column(
      key: Key(isSelection ? 'vitals-chart-selection' : 'vitals-chart-summary'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _ChartTitleRow(
          label: label,
          onCloseSelection: isSelection ? onClose : null,
          onClearRange: onClearRange,
        ),
        const SizedBox(height: 6),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (index, stat) in stats.indexed) ...[
              if (index > 0) const SizedBox(width: 12),
              Expanded(child: stat),
            ],
          ],
        ),
        const SizedBox(height: 8),
        Text(footnote, style: serif(12, color: T.n700)),
        if (flag != null)
          Text(
            flag.label,
            style: serif(12, color: flag.isOutside ? T.red : T.green),
          ),
      ],
    );
  }
}

class _BigStat extends StatelessWidget {
  final String name;
  final Color color;
  final String value;
  final String unit;

  const _BigStat({
    required this.name,
    required this.color,
    required this.value,
    required this.unit,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          border: Border.all(color: T.n300),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
            Flexible(child: Text(name, style: serif(12, color: T.ink))),
          ],
        ),
      ),
      const SizedBox(height: 4),
      FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: value,
                style: serif(30, weight: FontWeight.w700, height: 1.1),
              ),
              TextSpan(
                text: ' $unit',
                style: serif(14, color: T.n600),
              ),
            ],
          ),
        ),
      ),
    ],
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
        PrimaryButton(
          'Áp dụng',
          key: const Key('apply-custom-range'),
          onTap: _apply,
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
            child: SecondaryButton(
              DateFormat('dd/MM/yyyy').format(value),
              key: Key('custom-${isFrom ? 'from' : 'to'}-date'),
              onTap: () => _pickDate(isFrom),
              icon: PhosphorIconsRegular.calendarBlank,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: SecondaryButton(
              DateFormat('HH:mm').format(value),
              key: Key('custom-${isFrom ? 'from' : 'to'}-time'),
              onTap: () => _pickTime(isFrom),
              icon: PhosphorIconsRegular.clock,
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
        const PhosphorIcon(
          PhosphorIconsRegular.warning,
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

class _VitalsHistory extends StatefulWidget {
  const _VitalsHistory({
    required this.repository,
    required this.metric,
    required this.from,
    required this.to,
    required this.onEdit,
    required this.onDelete,
  });

  final VitalReadingRepository repository;
  final VitalMetricType metric;
  final DateTime from, to;
  final Future<void> Function(VitalReading) onEdit, onDelete;

  @override
  State<_VitalsHistory> createState() => _VitalsHistoryState();
}

class _VitalsHistoryState extends State<_VitalsHistory> {
  final _rows = <VitalReading>[];
  VitalReading? _next;
  bool _loading = false;
  String? _error;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  Future<void> _load({bool reset = false}) async {
    if (!reset && _loading) return;
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final repo = widget.repository;
      final VitalReadingPage page;
      if (repo is VitalReadingPageSource) {
        page = await (repo as VitalReadingPageSource).loadPage(
          metricType: widget.metric,
          from: widget.from,
          to: widget.to,
          after: reset ? null : _next,
        );
      } else {
        final all = await repo.load(
          metricType: widget.metric,
          from: widget.from,
          to: widget.to,
        );
        final remaining = all.skip(reset ? 0 : _rows.length).toList();
        final items = remaining.take(24).toList();
        page = (items: items, next: remaining.length > 24 ? items.last : null);
      }
      if (!mounted || generation != _generation) return;
      setState(() {
        if (reset) _rows.clear();
        final seen = _rows.map((row) => row.id).whereType<String>().toSet();
        _rows.addAll(
          page.items.where((row) => row.id == null || seen.add(row.id!)),
        );
        _next = page.next;
      });
    } catch (e) {
      if (!mounted || generation != _generation) return;
      setState(
        () => _error = e is VitalReadingRepositoryException
            ? e.userMessage
            : vitalUnknownErrorMessage,
      );
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _change(
    Future<void> Function(VitalReading) action,
    VitalReading row,
  ) async {
    await action(row);
    if (mounted) await _load(reset: true);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Lịch sử đo')),
    body: ClinicalBackdrop(
      child: RefreshIndicator(
        onRefresh: () => _load(reset: true),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              sliver: PagedSliverList(
                itemCount: _rows.length,
                itemBuilder: (_, index) {
                  final row = _rows[index];
                  return _ReadingRow(
                    reading: row,
                    showDate:
                        index == 0 ||
                        !DateUtils.isSameDay(
                          _rows[index - 1].measuredAt,
                          row.measuredAt,
                        ),
                    onEdit: () => _change(widget.onEdit, row),
                    onDelete: () => _change(widget.onDelete, row),
                  );
                },
                footer: !_loading && _rows.isEmpty && _error == null
                    ? const Center(
                        child: Text(
                          'Chưa có chỉ số trong khoảng thời gian này.',
                        ),
                      )
                    : PageContinuation(
                        hasMore: _next != null,
                        loading: _loading,
                        error: _error,
                        onLoad: () => _load(reset: _rows.isEmpty),
                      ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

enum _ReadingAction { edit, delete }

class _ReadingRow extends StatelessWidget {
  const _ReadingRow({
    required this.reading,
    required this.showDate,
    required this.onEdit,
    required this.onDelete,
  });

  final VitalReading reading;
  final bool showDate;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final flag = VitalReferenceRanges.classify(reading);
    final id = reading.id ?? reading.measuredAt.microsecondsSinceEpoch;
    final note = reading.note?.trim();
    final isPressure = reading.metricType == VitalMetricType.bloodPressure;
    final heartRate = reading.heartRate;
    final units = reading.insulinUnits;
    final facts = isPressure
        ? [
            (
              'Nhịp tim',
              heartRate == null ? 'Chưa ghi' : '$heartRate nhịp/phút',
            ),
            (
              'Đã dùng thuốc',
              switch (reading.isMedicationTaken) {
                true => 'Có',
                false => 'Chưa',
                null => 'Không rõ',
              },
            ),
          ]
        : [
            ('Thời điểm đo', reading.glucoseContext!.label),
            if (units != null)
              ('Insulin', '${_formatInsulinUnits(units)} đơn vị'),
          ];
    final date = DateFormat('dd/MM/yyyy').format(reading.measuredAt);
    final time = DateFormat('HH:mm').format(reading.measuredAt);
    final value = isPressure
        ? '${reading.systolic}/${reading.diastolic} mmHg'
        : '${reading.glucoseValue!.toStringAsFixed(1)} mmol/L';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showDate)
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 8),
            child: Semantics(
              header: true,
              child: Text(
                date,
                style: serif(14, color: T.n800, weight: FontWeight.w700),
              ),
            ),
          ),
        ShellCard(
          key: Key('vital-reading-$id'),
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 10,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(value, style: serif(18, weight: FontWeight.w700)),
                        Text(
                          time,
                          semanticsLabel: 'Đo lúc $time ngày $date',
                          style: serif(13, color: T.n700),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<_ReadingAction>(
                    key: Key('vital-actions-$id'),
                    tooltip: 'Tuỳ chọn chỉ số',
                    icon: const PhosphorIcon(
                      PhosphorIconsRegular.dotsThreeVertical,
                      color: T.n700,
                    ),
                    onSelected: (action) => switch (action) {
                      _ReadingAction.edit => onEdit(),
                      _ReadingAction.delete => onDelete(),
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        key: Key('edit-vital-$id'),
                        value: _ReadingAction.edit,
                        child: const Text('Sửa chỉ số'),
                      ),
                      PopupMenuItem(
                        key: Key('delete-vital-$id'),
                        value: _ReadingAction.delete,
                        child: const Text(
                          'Xóa chỉ số',
                          style: TextStyle(color: T.redDeep),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              Wrap(
                spacing: 18,
                runSpacing: 8,
                children: [
                  for (final (label, detail) in facts)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(label, style: serif(12, color: T.n700)),
                        Text(detail, style: serif(14, weight: FontWeight.w600)),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: 10),
              _ReadingClassification(flag: flag),
              if (note != null && note.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text('Ghi chú', style: serif(12, color: T.n700)),
                const SizedBox(height: 2),
                Text(note, style: serif(14, height: 1.4)),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}

class _ReadingClassification extends StatelessWidget {
  const _ReadingClassification({required this.flag});

  final VitalReferenceFlag flag;

  @override
  Widget build(BuildContext context) {
    final ink = flag.isUrgent
        ? T.redDeep
        : flag.isOutside
        ? T.amber
        : T.greenHover;
    final content = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(
          child: PhosphorIcon(
            flag.isOutside
                ? PhosphorIconsRegular.warning
                : PhosphorIconsRegular.checkCircle,
            color: ink,
            size: 17,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                flag.label,
                style: serif(13, color: ink, weight: FontWeight.w600),
              ),
              if (flag.isOutside) ...[
                const SizedBox(height: 3),
                Text(flag.advice, style: serif(13, color: ink, height: 1.4)),
              ],
            ],
          ),
        ),
      ],
    );
    if (!flag.isOutside) return content;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: flag.isUrgent ? T.redTint : T.amberTint,
        borderRadius: BorderRadius.circular(T.smallRadius),
      ),
      child: content,
    );
  }
}

String _readingDetails(VitalReading reading) =>
    reading.metricType == VitalMetricType.bloodPressure
    ? 'Nhịp tim: ${reading.heartRate?.toString() ?? 'Chưa ghi'} nhịp/phút · '
          'Đã dùng thuốc: ${switch (reading.isMedicationTaken) {
            true => 'Có',
            false => 'Chưa',
            null => 'Không rõ',
          }}'
    : '${reading.glucoseContext!.label}${reading.insulinUnits == null ? '' : ' · Insulin: ${_formatInsulinUnits(reading.insulinUnits!)} đơn vị'}';

String _formatInsulinUnits(double units) => units == units.roundToDouble()
    ? units.toStringAsFixed(0)
    : units.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '');

class _VitalEntrySheet extends StatefulWidget {
  final VitalMetricType metric;
  final DateTime Function() now;
  final VitalReading? initial;
  final bool editing;
  final String? operationError;
  _VitalEntrySheet({
    required this.metric,
    required this.now,
    required this.editing,
    this.initial,
    this.operationError,
  }) : assert(initial == null || initial.metricType == metric);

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
              '${widget.editing ? 'Sửa' : 'Ghi'} ${widget.metric.label.toLowerCase()}',
              style: titleStyle,
            ),
            if (widget.operationError != null) ...[
              const SizedBox(height: 12),
              Container(
                key: const Key('vital-entry-operation-error'),
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: const BoxDecoration(
                  color: Color(0xFFFFF1F0),
                  border: Border(left: BorderSide(color: T.red, width: 3)),
                ),
                child: Text(
                  widget.operationError!,
                  style: serif(12.5, color: T.red, height: 1.4),
                ),
              ),
            ],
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
                    icon: PhosphorIconsRegular.calendarBlank,
                    onTap: _pickDate,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _dateTimeField(
                    key: const Key('measured-time-field'),
                    label: 'Giờ đo',
                    value: DateFormat('HH:mm').format(_measuredAt),
                    icon: PhosphorIconsRegular.clock,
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
            PrimaryButton(
              widget.editing ? 'Cập nhật chỉ số' : 'Lưu chỉ số',
              key: const Key('save-vital-reading'),
              onTap: _canSubmit ? _submit : null,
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
