import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';

import '../health_profile/health_record.dart';
import 'health_report_document.dart';

typedef HealthReportBuild =
    Future<Uint8List> Function(HealthRecord record, DateTime generatedAt);
typedef HealthReportPreview = Future<bool> Function(Uint8List bytes);
typedef HealthReportShare =
    Future<bool> Function(Uint8List bytes, String filename);

const _paper = Color(0xFFF7F3EA);
const _ink = Color(0xFF22211F);
const _green = Color(0xFF1A391A);
const _line = Color(0xFFD7D3CD);
const _muted = Color(0xFF6B6862);
const _red = Color(0xFF9C110D);

class HealthReportExportScreen extends StatefulWidget {
  final HealthRecord record;
  final HealthReportBuild? buildReport;
  final HealthReportPreview? previewReport;
  final HealthReportShare? shareReport;
  final DateTime Function()? now;

  const HealthReportExportScreen({
    super.key,
    required this.record,
    this.buildReport,
    this.previewReport,
    this.shareReport,
    this.now,
  });

  @override
  State<HealthReportExportScreen> createState() =>
      _HealthReportExportScreenState();
}

class _HealthReportExportScreenState extends State<HealthReportExportScreen> {
  Uint8List? _bytes;
  DateTime? _generatedAt;
  String? _error;
  bool _working = false;

  Future<void> _generate() async {
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      final generatedAt = (widget.now ?? DateTime.now)();
      final builder = widget.buildReport ?? _defaultBuild;
      final bytes = await builder(widget.record, generatedAt);
      if (!mounted) return;
      setState(() {
        _bytes = bytes;
        _generatedAt = generatedAt;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Không thể tạo báo cáo. Vui lòng thử lại.';
      });
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<Uint8List> _defaultBuild(HealthRecord record, DateTime generatedAt) =>
      const HealthReportDocumentBuilder().build(
        record: record,
        generatedAt: generatedAt,
      );

  Future<void> _preview() async {
    final bytes = _bytes;
    if (bytes == null) return;
    final preview =
        widget.previewReport ??
        (data) => Printing.layoutPdf(onLayout: (_) async => data);
    await preview(bytes);
  }

  Future<void> _share() async {
    final bytes = _bytes;
    final generatedAt = _generatedAt;
    if (bytes == null || generatedAt == null) return;
    final share =
        widget.shareReport ??
        (data, filename) => Printing.sharePdf(bytes: data, filename: filename);
    await share(bytes, _filename(generatedAt));
  }

  @override
  Widget build(BuildContext context) {
    final generatedAt = _generatedAt;
    return Scaffold(
      backgroundColor: _paper,
      appBar: AppBar(
        backgroundColor: _paper,
        foregroundColor: _ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: const Text(
          'Xuất báo cáo sức khỏe',
          style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 36),
        children: [
          const Text(
            'NỘI DUNG BÁO CÁO',
            style: TextStyle(
              color: _green,
              fontSize: 10,
              letterSpacing: 1.35,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 7),
          const Text(
            'Phiên bản hiện tại xuất dữ liệu hồ sơ sức khỏe. Các phần còn lại sẽ được bổ sung trong bản cập nhật sau.',
            style: TextStyle(color: _muted, height: 1.5),
          ),
          const SizedBox(height: 18),
          const _ReportSectionRow(
            key: Key('health-record-section'),
            title: 'Hồ sơ sức khỏe',
            subtitle:
                'Nhóm máu, chiều cao, cân nặng, BMI, dị ứng và bệnh mãn tính',
            available: true,
          ),
          const _ReportSectionRow(
            key: Key('medication-section'),
            title: 'Lịch sử dùng thuốc',
            subtitle: 'Sắp có',
            available: false,
          ),
          const _ReportSectionRow(
            key: Key('vitals-history-section'),
            title: 'Lịch sử chỉ số sức khỏe',
            subtitle: 'Sắp có',
            available: false,
          ),
          const SizedBox(height: 22),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: const BoxDecoration(
              color: Color(0xFFEDF1EB),
              border: Border(left: BorderSide(color: _green, width: 3)),
            ),
            child: const Text(
              'Bản báo cáo hiện chưa kèm mã QR xác thực trực tuyến. Bạn vẫn có thể xem trước và chia sẻ tệp PDF qua thiết bị.',
              style: TextStyle(color: _green, height: 1.45),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 18),
            Text(
              _error!,
              key: const Key('report-error'),
              style: const TextStyle(color: _red, height: 1.4),
            ),
          ],
          const SizedBox(height: 24),
          FilledButton.icon(
            key: const Key('generate-health-report'),
            onPressed: _working ? null : _generate,
            icon: _working
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: _paper,
                    ),
                  )
                : const Icon(Icons.picture_as_pdf_outlined),
            label: Text(_working ? 'Đang tạo báo cáo...' : 'Tạo báo cáo PDF'),
            style: FilledButton.styleFrom(
              backgroundColor: _green,
              foregroundColor: _paper,
              minimumSize: const Size.fromHeight(52),
              shape: const RoundedRectangleBorder(),
            ),
          ),
          if (_bytes != null && generatedAt != null) ...[
            const SizedBox(height: 16),
            Container(
              key: const Key('generated-report'),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(border: Border.all(color: _line)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.picture_as_pdf, color: _red, size: 28),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _filename(generatedAt),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'Tạo lúc ${DateFormat('dd/MM/yyyy HH:mm').format(generatedAt)}',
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
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          key: const Key('preview-health-report'),
                          onPressed: _preview,
                          icon: const Icon(Icons.visibility_outlined),
                          label: const Text('Xem trước'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: _green,
                            side: const BorderSide(color: _green),
                            shape: const RoundedRectangleBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton.icon(
                          key: const Key('share-health-report'),
                          onPressed: _share,
                          icon: const Icon(Icons.share_outlined),
                          label: const Text('Chia sẻ'),
                          style: FilledButton.styleFrom(
                            backgroundColor: _green,
                            foregroundColor: _paper,
                            shape: const RoundedRectangleBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  static String _filename(DateTime date) =>
      'bao-cao-suc-khoe-${DateFormat('yyyyMMdd-HHmm').format(date)}.pdf';
}

class _ReportSectionRow extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool available;

  const _ReportSectionRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.available,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: _line)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            available ? Icons.check_box_outlined : Icons.lock_clock_outlined,
            color: available ? _green : _muted,
            size: 21,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: available ? _ink : _muted,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: const TextStyle(
                    color: _muted,
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
