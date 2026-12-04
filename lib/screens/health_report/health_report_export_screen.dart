import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../features/auth/auth_service.dart' show supabaseReady;
import '../../prototype/design.dart'
    show T, ClinicalArt, ClinicalBackdrop, ClinicalPageIntro, Masthead, serif;
import '../health_profile/health_record.dart';
import '../vitals_tracking/vital_reading.dart';
import 'health_report_medications.dart';
import 'health_report_document.dart';
import 'health_report_api.dart';

typedef HealthReportBuild =
    Future<Uint8List> Function(HealthRecord record, DateTime generatedAt);
typedef HealthReportPreview = Future<bool> Function(Uint8List bytes);
typedef HealthReportShare =
    Future<bool> Function(Uint8List bytes, String filename);
typedef HealthReportUpload =
    Future<TemporaryHealthReport> Function(Uint8List bytes, String filename);
typedef HealthReportVitalsLoad =
    Future<List<VitalReading>> Function(DateTime from, DateTime to);
typedef HealthReportVitalsRangePicker =
    Future<DateTimeRange?> Function(
      DateTimeRange initialRange,
      DateTime lastDate,
    );

// Màu lấy từ token v2 (prototype/design.dart).
const _paper = T.shell;
const _ink = T.ink;
const _green = T.green;
const _line = T.n200;
const _muted = T.n700;
const _red = T.red;

class HealthReportExportScreen extends StatefulWidget {
  final HealthRecord record;
  final HealthReportBuild? buildReport;
  final HealthReportPreview? previewReport;
  final HealthReportShare? shareReport;
  final HealthReportUpload? uploadReport;
  final HealthReportVitalsLoad? loadVitals;
  final Future<HealthReportMedications> Function(
    String ownerId,
    HealthReportPeriod period,
    DateTime generatedAt,
  )?
  loadMedications;
  final Future<HealthRecord> Function(String ownerId)? loadRecord;
  final String? Function()? currentUserId;
  final Stream<String?>? accountChanges;
  final HealthReportVitalsRangePicker? pickVitalsRange;
  final DateTime Function()? now;

  const HealthReportExportScreen({
    super.key,
    required this.record,
    this.buildReport,
    this.previewReport,
    this.shareReport,
    this.uploadReport,
    this.loadVitals,
    this.loadMedications,
    this.loadRecord,
    this.currentUserId,
    this.accountChanges,
    this.pickVitalsRange,
    this.now,
  });

  @override
  State<HealthReportExportScreen> createState() =>
      _HealthReportExportScreenState();
}

class _HealthReportExportScreenState extends State<HealthReportExportScreen>
    with WidgetsBindingObserver {
  int _generation = 0;
  String? _ownerId;
  StreamSubscription<Object?>? _authSubscription;
  Uint8List? _bytes;
  DateTime? _generatedAt;
  String? _error;
  bool _working = false;
  bool _uploadingQr = false;
  bool _qrExpired = false;
  String? _qrError;
  TemporaryHealthReport? _temporaryReport;
  DateTime? _vitalsPeriodStart;
  DateTime? _vitalsPeriodEnd;
  // Ba mục người dùng chọn đưa vào PDF; bỏ chọn thì không tải và không in mục đó.
  bool _includeProfile = true;
  bool _includeVitals = true;
  bool _includeMedications = true;
  bool get _anySection =>
      _includeProfile || _includeVitals || _includeMedications;
  final _generatedReport = GlobalKey();
  Timer? _expiryTimer;
  final ValueNotifier<int> _remainingSeconds = ValueNotifier(0);

  DateTime get _now => (widget.now ?? DateTime.now)();
  HealthReportPeriod get _period => _vitalsPeriodStart == null
      ? HealthReportPeriod.latest(_now)
      : HealthReportPeriod(_vitalsPeriodStart!, _vitalsPeriodEnd!);
  DateTime get _selectedVitalsStart => _period.start;
  DateTime get _selectedVitalsEnd => _period.end;
  String? get _currentOwner => widget.currentUserId != null
      ? widget.currentUserId!()
      : supabaseReady
      ? Supabase.instance.client.auth.currentUser?.id
      : null;

  void _invalidate() {
    _generation++;
    _bytes = null;
    _generatedAt = null;
    _working = false;
    _uploadingQr = false;
    _error = null;
    _clearQrState();
  }

  void _accountChanged() {
    final owner = _currentOwner;
    if (owner == _ownerId || !mounted) return;
    setState(() {
      _ownerId = owner;
      _invalidate();
    });
  }

  bool _isCurrent(int generation, String? owner) =>
      mounted && generation == _generation && owner == _currentOwner;

  @override
  void didUpdateWidget(covariant HealthReportExportScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.record != widget.record) _invalidate();
    _accountChanged();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ownerId = _currentOwner;
    if (widget.accountChanges != null) {
      _authSubscription = widget.accountChanges!.listen(
        (_) => _accountChanged(),
      );
    } else if (supabaseReady) {
      _authSubscription = Supabase.instance.client.auth.onAuthStateChange
          .listen((_) => _accountChanged());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _updateCountdown();
  }

  @override
  void dispose() {
    _generation++;
    _authSubscription?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _expiryTimer?.cancel();
    _remainingSeconds.dispose();
    super.dispose();
  }

  void _toggleSection(void Function() change) {
    if (_working) return;
    setState(() {
      change();
      _invalidate();
    });
  }

  Future<void> _generate() async {
    if (!_anySection) return;
    _accountChanged();
    setState(() {
      _invalidate();
      _working = true;
    });
    final generation = _generation;
    final owner = _currentOwner;
    final generatedAt = _now.toUtc();
    final period = _vitalsPeriodStart == null
        ? HealthReportPeriod.latest(generatedAt)
        : _period;
    final includeProfile = _includeProfile;
    final includeVitals = _includeVitals;
    final includeMedications = _includeMedications;
    try {
      final Uint8List bytes;
      if (widget.buildReport != null) {
        bytes = await widget.buildReport!(widget.record, generatedAt);
      } else {
        if (owner == null) throw StateError('Authentication required');
        final record =
            await (widget.loadRecord?.call(owner) ?? _loadOwnedRecord(owner));
        if (!_isCurrent(generation, owner)) return;
        final readings = !includeVitals
            ? const <VitalReading>[]
            : widget.loadVitals != null
            ? await widget.loadVitals!(
                period.from,
                period.until.subtract(const Duration(microseconds: 1)),
              )
            : await _defaultLoadVitals(owner, period);
        if (!_isCurrent(generation, owner)) return;
        final medications = !includeMedications
            ? null
            : await (widget.loadMedications?.call(owner, period, generatedAt) ??
                  HealthReportMedicationRepository(
                    Supabase.instance.client,
                  ).load(
                    ownerId: owner,
                    period: period,
                    generatedAt: generatedAt,
                  ));
        if (!_isCurrent(generation, owner)) return;
        bytes = await const HealthReportDocumentBuilder().build(
          record: record,
          generatedAt: generatedAt,
          vitalReadings: readings,
          vitalsPeriodStart: period.start,
          vitalsPeriodEnd: period.end,
          medications: medications,
          includeProfile: includeProfile,
          includeVitals: includeVitals,
          includeMedications: includeMedications,
        );
      }
      if (!_isCurrent(generation, owner)) return;
      setState(() {
        _bytes = Uint8List.fromList(bytes).asUnmodifiableView();
        _generatedAt = generatedAt;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final result = _generatedReport.currentContext;
        if (result != null && _isCurrent(generation, owner)) {
          Scrollable.ensureVisible(result, alignment: 0.65);
        }
      });
    } catch (_) {
      if (!_isCurrent(generation, owner)) return;
      setState(() {
        _error =
            'Không thể tải đầy đủ dữ liệu hoặc tạo báo cáo. Vui lòng thử lại.';
      });
    } finally {
      if (_isCurrent(generation, owner)) setState(() => _working = false);
    }
  }

  Future<HealthRecord> _loadOwnedRecord(String owner) async {
    final row = await Supabase.instance.client
        .from('users')
        .select(
          'full_name, health_profiles(id, date_of_birth, gender, blood_type, height_cm, weight_kg, medical_data)',
        )
        .eq('id', owner)
        .single();
    final profiles = row['health_profiles'] as List;
    if (profiles.length != 1) throw StateError('Missing health profile');
    return HealthRecord.fromDatabaseJson(
      Map<String, dynamic>.from(profiles.single as Map)
        ..['patient_name'] = row['full_name'],
    );
  }

  Future<void> _selectVitalsRange() async {
    final current = vietnamTime(_now);
    final request = _generation;
    final owner = _currentOwner;
    final lastDate = DateUtils.dateOnly(current);
    final selectedEnd = DateUtils.dateOnly(_selectedVitalsEnd);
    final initialRange = DateTimeRange(
      start: DateUtils.dateOnly(_selectedVitalsStart),
      end: selectedEnd.isAfter(lastDate) ? lastDate : selectedEnd,
    );
    final selected = widget.pickVitalsRange != null
        ? await widget.pickVitalsRange!(initialRange, lastDate)
        : await showDateRangePicker(
            context: context,
            initialDateRange: initialRange,
            firstDate: DateTime(2000),
            lastDate: lastDate,
            helpText: 'Chọn kỳ báo cáo',
            cancelText: 'Hủy',
            confirmText: 'Áp dụng',
            saveText: 'Áp dụng',
          );
    if (selected == null || !_isCurrent(request, owner)) return;
    setState(() {
      _invalidate();
      _vitalsPeriodStart = selected.start;
      _vitalsPeriodEnd = selected.end;
    });
  }

  String get _vitalsPeriodLabel {
    if (_vitalsPeriodStart == null || _vitalsPeriodEnd == null) {
      return 'Huyết áp và đường huyết\n90 ngày gần nhất';
    }
    return 'Huyết áp và đường huyết\n'
        '${DateFormat('dd/MM/yyyy').format(_selectedVitalsStart)} – '
        '${DateFormat('dd/MM/yyyy').format(_selectedVitalsEnd)}';
  }

  Future<List<VitalReading>> _defaultLoadVitals(
    String owner,
    HealthReportPeriod period,
  ) async {
    final rows = await loadReportPages(
      'vital_readings',
      (_, offset, size) => Supabase.instance.client
          .from('vital_readings')
          .select()
          .eq('user_id', owner)
          .gte('measured_at', period.from.toIso8601String())
          .lt('measured_at', period.until.toIso8601String())
          .order('measured_at')
          .order('id')
          .range(offset, offset + size - 1),
    );
    return rows.map(VitalReading.fromJson).toList();
  }

  Future<void> _preview() async {
    _accountChanged();
    final bytes = _bytes;
    if (bytes == null) return;
    final preview =
        widget.previewReport ??
        (data) => Printing.layoutPdf(onLayout: (_) async => data);
    await preview(bytes);
  }

  Future<void> _share() async {
    _accountChanged();
    final bytes = _bytes;
    final generatedAt = _generatedAt;
    if (bytes == null || generatedAt == null) return;
    final share =
        widget.shareReport ??
        (data, filename) => Printing.sharePdf(bytes: data, filename: filename);
    await share(bytes, _filename(generatedAt));
  }

  Future<void> _openQr() async {
    _accountChanged();
    if (_uploadingQr) return;
    final bytes = _bytes;
    final generatedAt = _generatedAt;
    if (bytes == null || generatedAt == null) return;

    if (bytes.length > healthReportQrMaxBytes) {
      setState(() => _qrError = healthReportOversizeMessage);
      return;
    }
    final request = _generation;
    final owner = _currentOwner;
    if (_hasActiveQr) {
      _updateCountdown();
      await _showQrDialog();
      return;
    }

    setState(() {
      _uploadingQr = true;
      _qrError = null;
      _qrExpired = false;
    });
    HealthReportApiClient? client;
    try {
      final upload =
          widget.uploadReport ??
          (data, filename) {
            client = HealthReportApiClient();
            return client!.upload(data, filename);
          };
      final report = await upload(bytes, _filename(generatedAt));
      if (!_isCurrent(request, owner)) return;
      setState(() {
        _temporaryReport = report;
        _qrExpired = false;
        _uploadingQr = false;
      });
      _startCountdown();
      client?.close();
      client = null;
      await _showQrDialog();
    } on HealthReportApiException catch (error) {
      if (_isCurrent(request, owner)) setState(() => _qrError = error.message);
    } catch (_) {
      if (_isCurrent(request, owner)) {
        setState(() {
          _qrError = 'Không thể tạo mã QR. Bạn vẫn có thể chia sẻ tệp PDF.';
        });
      }
    } finally {
      client?.close();
      if (_isCurrent(request, owner)) setState(() => _uploadingQr = false);
    }
  }

  bool get _hasActiveQr {
    final report = _temporaryReport;
    return report != null && _now.isBefore(report.expiresAt);
  }

  void _clearQrState() {
    _expiryTimer?.cancel();
    _temporaryReport = null;
    _qrExpired = false;
    _qrError = null;
    _remainingSeconds.value = 0;
  }

  void _startCountdown() {
    _expiryTimer?.cancel();
    _updateCountdown();
    if (_hasActiveQr) {
      _expiryTimer = Timer.periodic(
        const Duration(seconds: 1),
        (_) => _updateCountdown(),
      );
    }
  }

  void _updateCountdown() {
    final report = _temporaryReport;
    if (report == null) {
      _remainingSeconds.value = 0;
      return;
    }
    final milliseconds = report.expiresAt.difference(_now).inMilliseconds;
    final seconds = milliseconds <= 0 ? 0 : (milliseconds / 1000).ceil();
    _remainingSeconds.value = seconds;
    if (seconds == 0 && !_qrExpired) {
      _expiryTimer?.cancel();
      _qrExpired = true;
      if (mounted) setState(() {});
    }
  }

  Future<void> _showQrDialog() async {
    final report = _temporaryReport;
    if (report == null || !mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        backgroundColor: _paper,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
        contentPadding: const EdgeInsets.fromLTRB(24, 18, 24, 8),
        actionsPadding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
        title: const Text(
          'Chia sẻ bằng mã QR',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
        ),
        content: ValueListenableBuilder<int>(
          valueListenable: _remainingSeconds,
          builder: (context, seconds, _) {
            final active = seconds > 0;
            return SizedBox(
              width: 300,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (active)
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFD8D8D0)),
                        ),
                        child: Semantics(
                          label: 'Mã QR tải báo cáo sức khỏe',
                          child: SizedBox(
                            width: 200,
                            height: 200,
                            child: QrImageView(
                              key: const Key('health-report-qr-image'),
                              data: report.downloadUrl.toString(),
                              backgroundColor: Colors.white,
                            ),
                          ),
                        ),
                      )
                    else
                      const PhosphorIcon(
                        PhosphorIconsRegular.timer,
                        size: 64,
                        color: _muted,
                      ),
                    if (active) ...[
                      const SizedBox(height: 12),
                      Container(
                        key: const Key('qr-temporary-link-info'),
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: Color(0xFFEDF1EB),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            PhosphorIcon(
                              PhosphorIconsRegular.timer,
                              color: _green,
                              size: 19,
                            ),
                            SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                'Quét mã để tải báo cáo. Liên kết tự động hết hạn sau 10 phút.',
                                style: TextStyle(
                                  color: _green,
                                  height: 1.4,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          active
                              ? PhosphorIconsRegular.clock
                              : PhosphorIconsRegular.timer,
                          size: 18,
                          color: active ? _green : _red,
                        ),
                        const SizedBox(width: 7),
                        Text(
                          active
                              ? 'Còn hiệu lực ${_formatRemaining(seconds)}'
                              : 'Mã QR đã hết hạn',
                          key: const Key('qr-countdown'),
                          style: TextStyle(
                            color: active ? _green : _red,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Hết hạn lúc ${DateFormat('HH:mm, dd/MM/yyyy').format(report.expiresAt.toLocal())}',
                      style: const TextStyle(color: _muted, fontSize: 12),
                    ),
                    if (active) ...[
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF2F0E9),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            PhosphorIcon(
                              PhosphorIconsRegular.lockSimple,
                              size: 18,
                              color: _muted,
                            ),
                            SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                'Chỉ chia sẻ mã này với người bạn tin tưởng. Bất kỳ ai có mã đều có thể tải báo cáo trước khi hết hạn.',
                                style: TextStyle(
                                  color: _muted,
                                  fontSize: 12,
                                  height: 1.4,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        ),
        actions: [
          ValueListenableBuilder<int>(
            valueListenable: _remainingSeconds,
            builder: (context, seconds, _) => FilledButton(
              key: seconds == 0 ? const Key('regenerate-qr') : null,
              onPressed: () {
                Navigator.of(dialogContext).pop();
                if (seconds == 0) {
                  setState(() {
                    _temporaryReport = null;
                    _qrExpired = false;
                  });
                  Future<void>.microtask(_openQr);
                }
              },
              style: FilledButton.styleFrom(
                backgroundColor: _green,
                foregroundColor: _paper,
                minimumSize: const Size(112, 44),
              ),
              child: Text(seconds == 0 ? 'Tạo mã mới' : 'Đóng'),
            ),
          ),
        ],
      ),
    );
  }

  static String _formatRemaining(int seconds) {
    final minutes = seconds ~/ 60;
    final remainder = seconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:${remainder.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final generatedAt = _generatedAt;
    return Scaffold(
      backgroundColor: T.ground,
      body: ClinicalBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              const Masthead(kicker: '', title: 'Xuất báo cáo PDF', back: true),
              Expanded(
                child: ListView(
                  cacheExtent: 600,
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 36),
                  children: [
                    const ClinicalPageIntro(
                      title: 'Báo cáo gửi bác sĩ',
                      description:
                          'Xem trước báo cáo rồi chia sẻ tệp PDF hoặc mã QR với bác sĩ.',
                      art: ClinicalArt.report,
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'Nội dung báo cáo',
                      style: serif(16, weight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: T.shell,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Column(
                        children: [
                          _ReportSectionRow(
                            key: const Key('health-record-section'),
                            title: 'Hồ sơ sức khỏe',
                            subtitle:
                                'Nhóm máu, chiều cao, cân nặng, BMI, dị ứng và bệnh mãn tính',
                            checked: _includeProfile,
                            onToggle: _working
                                ? null
                                : () => _toggleSection(
                                    () => _includeProfile = !_includeProfile,
                                  ),
                          ),
                          _ReportSectionRow(
                            key: Key('vitals-history-section'),
                            title: 'Lịch sử chỉ số sức khỏe',
                            subtitle: _vitalsPeriodLabel,
                            checked: _includeVitals,
                            onToggle: _working
                                ? null
                                : () => _toggleSection(
                                    () => _includeVitals = !_includeVitals,
                                  ),
                            trailing: IconButton(
                              key: const Key('customize-report-vitals-range'),
                              tooltip: 'Tùy chỉnh kỳ báo cáo',
                              onPressed: _working ? null : _selectVitalsRange,
                              style: IconButton.styleFrom(
                                foregroundColor: _green,
                                side: const BorderSide(color: _line),
                                shape: const RoundedRectangleBorder(
                                  borderRadius: BorderRadius.all(
                                    Radius.circular(8),
                                  ),
                                ),
                              ),
                              icon: const PhosphorIcon(
                                PhosphorIconsRegular.slidersHorizontal,
                              ),
                            ),
                          ),
                          _ReportSectionRow(
                            key: Key('medication-section'),
                            title: 'Lịch sử dùng thuốc',
                            subtitle: 'Thuốc và liều dùng\n${_period.label}',
                            checked: _includeMedications,
                            onToggle: _working
                                ? null
                                : () => _toggleSection(
                                    () => _includeMedications =
                                        !_includeMedications,
                                  ),
                            last: true,
                          ),
                        ],
                      ),
                    ),
                    if (_qrError != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        _qrError!,
                        key: const Key('qr-upload-error'),
                        style: const TextStyle(color: _red, height: 1.4),
                      ),
                    ],
                    if (_bytes != null && generatedAt != null) ...[
                      const SizedBox(height: 16),
                      KeyedSubtree(
                        key: _generatedReport,
                        child: Container(
                          key: const Key('generated-report'),
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: T.shell,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(
                                    PhosphorIconsFill.filePdf,
                                    color: _red,
                                    size: 32,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          _filename(generatedAt),
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          'Tạo lúc ${DateFormat('dd/MM/yyyy HH:mm').format(vietnamTime(generatedAt))}',
                                          style: const TextStyle(
                                            color: _muted,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 14),
                              SizedBox(
                                width: double.infinity,
                                child: OutlinedButton.icon(
                                  key: const Key('preview-health-report'),
                                  onPressed: _preview,
                                  icon: const PhosphorIcon(
                                    PhosphorIconsRegular.eye,
                                  ),
                                  label: const Text('Xem trước'),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: _green,
                                    side: const BorderSide(color: _green),
                                    shape: const StadiumBorder(),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),
                              SizedBox(
                                width: double.infinity,
                                child: OutlinedButton.icon(
                                  key: const Key('qr-health-report'),
                                  onPressed: _uploadingQr ? null : _openQr,
                                  icon: _uploadingQr
                                      ? const SizedBox.square(
                                          dimension: 16,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : Icon(
                                          _qrExpired
                                              ? PhosphorIconsRegular
                                                    .arrowClockwise
                                              : PhosphorIconsRegular.qrCode,
                                        ),
                                  label: Text(
                                    _qrExpired ? 'Tạo mã mới' : 'Mã QR',
                                  ),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: _green,
                                    side: const BorderSide(color: _green),
                                    shape: const StadiumBorder(),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),
                              SizedBox(
                                width: double.infinity,
                                child: FilledButton.icon(
                                  key: const Key('share-health-report'),
                                  onPressed: _share,
                                  icon: const PhosphorIcon(
                                    PhosphorIconsRegular.shareNetwork,
                                  ),
                                  label: const Text('Chia sẻ'),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: _green,
                                    foregroundColor: _paper,
                                    shape: const StadiumBorder(),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (!_anySection)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                  child: Text(
                    'Chọn ít nhất một mục để tạo báo cáo.',
                    key: const Key('no-section-selected'),
                    style: serif(14, color: _red, height: 1.4),
                  ),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                  child: Text(
                    _error!,
                    key: const Key('report-error'),
                    style: serif(14, color: _red, height: 1.4),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    key: const Key('generate-health-report'),
                    onPressed: _working || !_anySection ? null : _generate,
                    icon: _working
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: _paper,
                            ),
                          )
                        : const PhosphorIcon(PhosphorIconsRegular.filePdf),
                    label: Text(
                      _working ? 'Đang tạo báo cáo...' : 'Tạo báo cáo PDF',
                    ),
                    style: FilledButton.styleFrom(
                      backgroundColor: _green,
                      foregroundColor: _paper,
                      minimumSize: const Size.fromHeight(52),
                      shape: const StadiumBorder(),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _filename(DateTime date) =>
      'bao-cao-suc-khoe-${DateFormat('yyyyMMdd-HHmm').format(vietnamTime(date))}.pdf';
}

class _ReportSectionRow extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool checked;
  final VoidCallback? onToggle;
  final Widget? trailing;
  final bool last;

  const _ReportSectionRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.checked,
    required this.onToggle,
    this.trailing,
    this.last = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        border: last ? null : const Border(bottom: BorderSide(color: _line)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Semantics(
              checked: checked,
              enabled: onToggle != null,
              child: InkWell(
                onTap: onToggle,
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        checked
                            ? PhosphorIconsFill.checkSquare
                            : PhosphorIconsRegular.square,
                        key: const Key('report-section-checkbox'),
                        color: checked ? _green : _muted,
                        size: 24,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: serif(
                                16,
                                weight: FontWeight.w600,
                                color: checked ? _ink : _muted,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              subtitle,
                              style: serif(14, color: _muted, height: 1.4),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (trailing != null)
            Padding(
              padding: const EdgeInsets.only(left: 8, top: 14),
              child: trailing!,
            ),
        ],
      ),
    );
  }
}
