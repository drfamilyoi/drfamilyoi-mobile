import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../health_profile/health_record.dart';
import '../vitals_tracking/vital_reading.dart';
import '../vitals_tracking/vital_reference_ranges.dart';

class HealthReportDocumentBuilder {
  final AssetBundle? assetBundle;

  const HealthReportDocumentBuilder({this.assetBundle});

  Future<Uint8List> build({
    required HealthRecord record,
    required DateTime generatedAt,
    List<VitalReading> vitalReadings = const [],
    DateTime? vitalsPeriodStart,
    DateTime? vitalsPeriodEnd,
  }) async {
    final bundle = assetBundle ?? rootBundle;
    final regularData = await bundle.load('assets/fonts/Roboto-Regular.ttf');
    final boldData = await bundle.load('assets/fonts/Roboto-Bold.ttf');
    final regular = pw.Font.ttf(regularData);
    final bold = pw.Font.ttf(boldData);
    final document = pw.Document(
      title: 'Báo cáo hồ sơ sức khỏe',
      author: 'DrFamilyOi',
      subject: 'Hồ sơ sức khỏe tại thời điểm xuất báo cáo',
    );
    final generatedLabel = DateFormat('dd/MM/yyyy HH:mm').format(generatedAt);

    document.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(38, 42, 38, 42),
        theme: pw.ThemeData.withFont(base: regular, bold: bold),
        header: (_) => pw.Container(
          padding: const pw.EdgeInsets.only(bottom: 9),
          decoration: const pw.BoxDecoration(
            border: pw.Border(
              bottom: pw.BorderSide(color: PdfColor.fromInt(0xFFD7D3CD)),
            ),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                'DrFamilyOi',
                style: pw.TextStyle(
                  color: const PdfColor.fromInt(0xFF1A391A),
                  fontWeight: pw.FontWeight.bold,
                  fontSize: 11,
                ),
              ),
              pw.Text(
                'HỒ SƠ SỨC KHỎE',
                style: const pw.TextStyle(
                  color: PdfColor.fromInt(0xFF6B6862),
                  fontSize: 9,
                  letterSpacing: 1.1,
                ),
              ),
            ],
          ),
        ),
        footer: (context) => pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Text(
            'Trang ${context.pageNumber}/${context.pagesCount}',
            style: const pw.TextStyle(
              color: PdfColor.fromInt(0xFF6B6862),
              fontSize: 9,
            ),
          ),
        ),
        build: (_) => [
          pw.SizedBox(height: 18),
          pw.Text(
            'Báo cáo hồ sơ sức khỏe',
            style: pw.TextStyle(
              fontSize: 24,
              fontWeight: pw.FontWeight.bold,
              color: const PdfColor.fromInt(0xFF22211F),
            ),
          ),
          pw.SizedBox(height: 12),
          for (final (index, line) in patientIdentityLines(record).indexed)
            pw.Padding(
              padding: pw.EdgeInsets.only(bottom: index == 0 ? 4 : 2),
              child: pw.Text(
                line,
                style: pw.TextStyle(
                  fontSize: index == 0 ? 13 : 10,
                  fontWeight: index == 0
                      ? pw.FontWeight.bold
                      : pw.FontWeight.normal,
                  color: const PdfColor.fromInt(0xFF22211F),
                ),
              ),
            ),
          pw.SizedBox(height: 6),
          pw.Text(
            'Được tạo lúc $generatedLabel',
            style: const pw.TextStyle(
              fontSize: 10,
              color: PdfColor.fromInt(0xFF6B6862),
            ),
          ),
          pw.SizedBox(height: 26),
          _sectionTitle('CHỈ SỐ CƠ BẢN'),
          pw.SizedBox(height: 10),
          pw.Table(
            border: pw.TableBorder.all(
              color: const PdfColor.fromInt(0xFFD7D3CD),
              width: 0.7,
            ),
            children: [
              pw.TableRow(
                children: [
                  _metric('Nhóm máu', record.bloodType ?? 'Chưa cập nhật'),
                  _metric('Chiều cao', _measurement(record.heightCm, 'cm')),
                ],
              ),
              pw.TableRow(
                children: [
                  _metric('Cân nặng', _measurement(record.weightKg, 'kg')),
                  _metric(
                    'BMI',
                    record.bmi?.toStringAsFixed(1) ?? 'Chưa cập nhật',
                  ),
                ],
              ),
            ],
          ),
          pw.SizedBox(height: 26),
          _entrySection(
            title: 'TIỀN SỬ DỊ ỨNG',
            entries: record.allergies,
            showSeverity: true,
            emptyText: 'Không có ghi nhận dị ứng.',
          ),
          pw.SizedBox(height: 24),
          _entrySection(
            title: 'BỆNH MÃN TÍNH',
            entries: record.chronicConditions,
            showSeverity: false,
            emptyText: 'Không có ghi nhận bệnh mãn tính.',
          ),
          pw.SizedBox(height: 24),
          _vitalsSection(
            readings: vitalReadings,
            periodStart:
                vitalsPeriodStart ??
                generatedAt.subtract(const Duration(days: 89)),
            periodEnd: vitalsPeriodEnd ?? generatedAt,
          ),
          pw.SizedBox(height: 30),
          pw.Container(
            padding: const pw.EdgeInsets.all(12),
            decoration: const pw.BoxDecoration(
              color: PdfColor.fromInt(0xFFEDF1EB),
              border: pw.Border(
                left: pw.BorderSide(
                  color: PdfColor.fromInt(0xFF1A391A),
                  width: 3,
                ),
              ),
            ),
            child: pw.Text(
              'Báo cáo này phản ánh hồ sơ sức khỏe và lịch sử chỉ số được lưu trên DrFamilyOi tại thời điểm xuất. '
              'Các khoảng tham chiếu chỉ dùng để hỗ trợ hiển thị, không phải chẩn đoán. Lịch sử thuốc chưa được bao gồm trong phiên bản này.',
              style: const pw.TextStyle(fontSize: 9.5, lineSpacing: 3),
            ),
          ),
        ],
      ),
    );

    return document.save();
  }

  static pw.Widget _sectionTitle(String text) => pw.Text(
    text,
    style: pw.TextStyle(
      fontSize: 10,
      letterSpacing: 1.2,
      fontWeight: pw.FontWeight.bold,
      color: const PdfColor.fromInt(0xFF1A391A),
    ),
  );

  static List<String> patientIdentityLines(HealthRecord record) => [
    'Họ và tên: ${record.patientName ?? 'Chưa cập nhật'}',
    'Giới tính: ${switch (record.gender) {
      'MALE' => 'Nam',
      'FEMALE' => 'Nữ',
      'OTHER' => 'Khác',
      _ => 'Chưa cập nhật',
    }}',
    'Ngày sinh: ${record.dateOfBirth == null ? 'Chưa cập nhật' : DateFormat('dd/MM/yyyy').format(record.dateOfBirth!)}',
  ];

  static pw.Widget _metric(String label, String value) => pw.Container(
    padding: const pw.EdgeInsets.all(12),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(
          label.toUpperCase(),
          style: const pw.TextStyle(
            fontSize: 8,
            letterSpacing: 0.8,
            color: PdfColor.fromInt(0xFF6B6862),
          ),
        ),
        pw.SizedBox(height: 6),
        pw.Text(
          value,
          style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
        ),
      ],
    ),
  );

  static pw.Widget _entrySection({
    required String title,
    required List<MedicalEntry> entries,
    required bool showSeverity,
    required String emptyText,
  }) => pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      _sectionTitle(title),
      pw.SizedBox(height: 9),
      if (entries.isEmpty)
        pw.Text(
          emptyText,
          style: const pw.TextStyle(
            fontSize: 10.5,
            color: PdfColor.fromInt(0xFF6B6862),
          ),
        )
      else
        ...entries.map(
          (entry) => pw.Container(
            padding: const pw.EdgeInsets.symmetric(vertical: 8),
            decoration: const pw.BoxDecoration(
              border: pw.Border(
                bottom: pw.BorderSide(
                  color: PdfColor.fromInt(0xFFD7D3CD),
                  width: 0.6,
                ),
              ),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Expanded(
                  child: pw.Text(
                    entry.name,
                    style: const pw.TextStyle(fontSize: 11),
                  ),
                ),
                if (showSeverity && entry.severity != null)
                  pw.Text(
                    entry.severity!,
                    style: pw.TextStyle(
                      fontSize: 9,
                      color: const PdfColor.fromInt(0xFF9C110D),
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
              ],
            ),
          ),
        ),
    ],
  );

  static pw.Widget _vitalsSection({
    required List<VitalReading> readings,
    required DateTime periodStart,
    required DateTime periodEnd,
  }) {
    final sorted = [...readings]
      ..sort((a, b) => b.measuredAt.compareTo(a.measuredAt));
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        _sectionTitle('LỊCH SỬ CHỈ SỐ SỨC KHỎE'),
        pw.SizedBox(height: 5),
        pw.Text(
          'Kỳ báo cáo: ${DateFormat('dd/MM/yyyy').format(periodStart)} – ${DateFormat('dd/MM/yyyy').format(periodEnd)}',
          style: const pw.TextStyle(
            fontSize: 9,
            color: PdfColor.fromInt(0xFF6B6862),
          ),
        ),
        pw.SizedBox(height: 9),
        if (sorted.isEmpty)
          pw.Text(
            'Không có chỉ số huyết áp hoặc đường huyết trong kỳ báo cáo.',
            style: const pw.TextStyle(
              fontSize: 10.5,
              color: PdfColor.fromInt(0xFF6B6862),
            ),
          )
        else
          pw.Table(
            border: pw.TableBorder.all(
              color: const PdfColor.fromInt(0xFFD7D3CD),
              width: 0.6,
            ),
            columnWidths: const {
              0: pw.FlexColumnWidth(1.35),
              1: pw.FlexColumnWidth(1.4),
              2: pw.FlexColumnWidth(1.45),
              3: pw.FlexColumnWidth(1.55),
            },
            children: [
              pw.TableRow(
                decoration: const pw.BoxDecoration(
                  color: PdfColor.fromInt(0xFFEDF1EB),
                ),
                children: [
                  _tableCell('Thời điểm', bold: true),
                  _tableCell('Chỉ số', bold: true),
                  _tableCell('Bối cảnh / Chi tiết', bold: true),
                  _tableCell('Tham chiếu', bold: true),
                ],
              ),
              for (final reading in sorted)
                pw.TableRow(
                  children: [
                    _tableCell(vitalReportRow(reading)[0]),
                    _tableCell(vitalReportRow(reading)[1]),
                    _tableCell(vitalReportRow(reading)[2]),
                    _tableCell(
                      vitalReportRow(reading)[3],
                      warning: VitalReferenceRanges.classify(reading).isOutside,
                    ),
                  ],
                ),
            ],
          ),
      ],
    );
  }

  static pw.Widget _tableCell(
    String text, {
    bool bold = false,
    bool warning = false,
  }) => pw.Padding(
    padding: const pw.EdgeInsets.all(7),
    child: pw.Text(
      text,
      style: pw.TextStyle(
        fontSize: 8.5,
        fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
        color: warning
            ? const PdfColor.fromInt(0xFF9C110D)
            : const PdfColor.fromInt(0xFF22211F),
      ),
    ),
  );

  static String vitalValueText(VitalReading reading) =>
      reading.metricType == VitalMetricType.bloodPressure
      ? '${reading.systolic}/${reading.diastolic} mmHg'
      : '${reading.glucoseValue!.toStringAsFixed(1)} mmol/L';

  static List<String> vitalReportRow(VitalReading reading) => [
    DateFormat('dd/MM/yyyy HH:mm').format(reading.measuredAt),
    vitalValueText(reading),
    reading.metricType == VitalMetricType.bloodPressure
        ? 'Nhịp tim: ${reading.heartRate?.toString() ?? 'Chưa ghi'} nhịp/phút\n'
              'Đã dùng thuốc: ${switch (reading.isMedicationTaken) {
                true => 'Có',
                false => 'Chưa',
                null => 'Không rõ',
              }}'
        : '${reading.glucoseContext!.label}\n'
              'Insulin: ${_insulinText(reading.insulinUnits)}',
    VitalReferenceRanges.classify(reading).label,
  ];

  static String _insulinText(double? units) {
    if (units == null) return 'Không ghi nhận';
    final value = units == units.roundToDouble()
        ? units.toStringAsFixed(0)
        : units.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '');
    return '$value đơn vị';
  }

  static String _measurement(double? value, String unit) {
    if (value == null) return 'Chưa cập nhật';
    final text = value == value.roundToDouble()
        ? value.toStringAsFixed(0)
        : value.toStringAsFixed(1);
    return '$text $unit';
  }
}
