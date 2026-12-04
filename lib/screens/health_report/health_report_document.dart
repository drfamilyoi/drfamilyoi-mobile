import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../health_profile/health_record.dart';
import '../vitals_tracking/vital_reading.dart';
import '../vitals_tracking/vital_reference_ranges.dart';
import 'health_report_medications.dart';
import '../../features/rx/medication_tasks.dart' show DoseOutcome;

class HealthReportDocumentBuilder {
  final AssetBundle? assetBundle;

  const HealthReportDocumentBuilder({this.assetBundle});

  Future<Uint8List> build({
    required HealthRecord record,
    required DateTime generatedAt,
    List<VitalReading> vitalReadings = const [],
    DateTime? vitalsPeriodStart,
    DateTime? vitalsPeriodEnd,
    HealthReportMedications? medications,
    bool includeProfile = true,
    bool includeVitals = true,
    bool includeMedications = true,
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
    final generatedLabel = reportTime(generatedAt);
    final period = HealthReportPeriod(
      vitalsPeriodStart ?? HealthReportPeriod.latest(generatedAt).start,
      vitalsPeriodEnd ?? HealthReportPeriod.latest(generatedAt).end,
    );
    final medicationData = medications ?? HealthReportMedications.empty();

    document.addPage(
      pw.MultiPage(
        // Full history is intentional. The default debug guard of 20 pages is
        // unsuitable; this bound grows with the complete input, including text.
        maxPages:
            100 +
            medicationData.doses.fold<int>(
              0,
              (n, d) =>
                  n +
                  10 +
                  medicationData.medicines
                          .firstWhere((m) => m.id == d.planId)
                          .name
                          .length ~/
                      40,
            ) +
            medicationData.medicines.fold<int>(
              0,
              (n, m) =>
                  n +
                  (m.name.length + m.dosage.length + m.instructions.length) ~/
                      80 +
                  10,
            ),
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
          pw.SizedBox(height: 12),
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
              'Báo cáo này phản ánh ${_includedLabel(includeProfile, includeVitals, includeMedications)} được lưu trên DrFamilyOi tại thời điểm xuất. '
              'Thông tin và các khoảng tham chiếu chỉ dùng để hỗ trợ theo dõi, không phải chẩn đoán hoặc chỉ định điều trị.',
              style: const pw.TextStyle(fontSize: 9.5, lineSpacing: 3),
            ),
          ),
          if (includeProfile) ...[
            pw.SizedBox(height: 18),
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
            pw.SizedBox(height: 18),
            _entrySection(
              title: 'TIỀN SỬ DỊ ỨNG',
              entries: record.allergies,
              showSeverity: true,
              emptyText: 'Không có ghi nhận dị ứng.',
            ),
            pw.SizedBox(height: 16),
            _entrySection(
              title: 'BỆNH MÃN TÍNH',
              entries: record.chronicConditions,
              showSeverity: false,
              emptyText: 'Không có ghi nhận bệnh mãn tính.',
            ),
          ],
          if (includeVitals) ...[
            pw.SizedBox(height: 16),
            ..._vitalsSection(
              readings: vitalReadings,
              periodStart: period.start,
              periodEnd: period.end,
            ),
          ],
          if (includeMedications) ...[
            pw.SizedBox(height: 16),
            ..._medicationsSection(medicationData, period),
          ],
        ],
      ),
    );

    return document.save();
  }

  /// "hồ sơ sức khỏe, lịch sử chỉ số và lịch sử dùng thuốc" — chỉ các mục có trong bản này.
  static String _includedLabel(bool profile, bool vitals, bool medications) {
    final parts = [
      if (profile) 'hồ sơ sức khỏe',
      if (vitals) 'lịch sử chỉ số',
      if (medications) 'lịch sử dùng thuốc',
    ];
    if (parts.length < 2) return parts.join();
    return '${parts.sublist(0, parts.length - 1).join(', ')} và ${parts.last}';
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

  // Bounded fragments make even a very long word/instruction flow across pages.
  // No characters are discarded; a continuation row has blank metadata cells.
  static List<String> _fragments(String value, int width) {
    final text = value.isEmpty ? '—' : value;
    final lines = <String>[];
    for (final line in text.split('\n')) {
      if (line.isEmpty) {
        lines.add('');
        continue;
      }
      final chars = line.runes.toList();
      var offset = 0;
      while (offset < chars.length) {
        var end = (offset + width).clamp(0, chars.length);
        if (end < chars.length) {
          for (var split = end - 1; split > offset + width ~/ 2; split--) {
            if (chars[split] == 32) {
              end = split + 1;
              break;
            }
          }
        }
        lines.add(String.fromCharCodes(chars.sublist(offset, end)));
        offset = end;
      }
    }
    return lines;
  }

  static List<pw.Widget> _flowTable(
    List<String> headings,
    List<List<String>> rows,
    List<int> widths,
  ) {
    final fragments = <pw.TableRow>[];
    for (final row in rows) {
      final cells = [
        for (var i = 0; i < row.length; i++) _fragments(row[i], widths[i] * 5),
      ];
      final length = cells.fold<int>(0, (n, c) => c.length > n ? c.length : n);
      for (var line = 0; line < length; line += 4) {
        fragments.add(
          pw.TableRow(
            children: [
              for (final cell in cells)
                _tableCell(cell.skip(line).take(4).join('\n')),
            ],
          ),
        );
      }
    }
    // Keep layout work bounded per table: the PDF library relays out remaining
    // rows on every page. This chunks layout work, never report content.
    return [
      for (var offset = 0; offset < fragments.length; offset += 80)
        pw.Table(
          border: pw.TableBorder.all(
            color: const PdfColor.fromInt(0xFFD7D3CD),
            width: 0.6,
          ),
          columnWidths: {
            for (var i = 0; i < widths.length; i++)
              i: pw.FlexColumnWidth(widths[i].toDouble()),
          },
          children: [
            pw.TableRow(
              repeat: true,
              decoration: const pw.BoxDecoration(
                color: PdfColor.fromInt(0xFFEDF1EB),
              ),
              children: [
                for (final heading in headings) _tableCell(heading, bold: true),
              ],
            ),
            ...fragments.skip(offset).take(80),
          ],
        ),
    ];
  }

  static List<pw.Widget> _medicineTable(ReportMedicine medicine, int index) {
    final rows = [
      ['Thuốc $index · Tên', medicine.name],
      ['Liều dùng', medicine.dosage],
      ['Hướng dẫn', medicine.instructions],
      [
        'Điều trị',
        '${DateFormat('dd/MM/yyyy').format(DateTime.parse(medicine.startDate))} – ${medicine.endLabel} · ${medicine.statusLabel}',
      ],
    ];
    final tables = _flowTable(
      ['Thuốc / Trường', 'Thông tin kê dùng'],
      rows,
      [5, 14],
    );
    // A normal prescription stays together. Long fields retain the spanning
    // path so arbitrary names/instructions can never create an oversized box.
    final lines = rows.fold<int>(
      0,
      (n, row) => n + _fragments(row[1], 70).length,
    );
    return [
      if (lines <= 12) pw.Inseparable(child: tables.single) else ...tables,
      pw.SizedBox(height: 6),
    ];
  }

  static List<pw.Widget> _medicationsSection(
    HealthReportMedications data,
    HealthReportPeriod period,
  ) {
    final indices = {
      for (var i = 0; i < data.medicines.length; i++)
        data.medicines[i].id: i + 1,
    };
    return [
      _sectionTitle('LỊCH SỬ DÙNG THUỐC'),
      pw.SizedBox(height: 6),
      pw.Text(
        'Kỳ báo cáo: ${period.label} · Giờ Việt Nam (UTC+7)',
        style: const pw.TextStyle(fontSize: 9),
      ),
      pw.SizedBox(height: 9),
      if (data.medicines.isEmpty && data.doses.isEmpty)
        pw.Text(
          'Không có dữ liệu dùng thuốc trong kỳ đã chọn.',
          style: const pw.TextStyle(fontSize: 10.5),
        )
      else ...[
        pw.Text(
          'THUỐC TRONG KỲ',
          style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
        ),
        pw.Text(
          'Thông tin đơn thuốc hiện tại, không phải bản chụp đơn tại từng lần uống.',
          style: const pw.TextStyle(fontSize: 9),
        ),
        pw.SizedBox(height: 6),
        for (final medicine in data.medicines)
          ..._medicineTable(medicine, indices[medicine.id]!),
        pw.SizedBox(height: 12),
        pw.NewPage(freeSpace: 130),
        _sectionTitle('TỔNG HỢP TUÂN THỦ'),
        pw.SizedBox(height: 6),
        pw.Text(
          'Đã uống: ${data.taken} · Đúng giờ: ${data.count(DoseOutcome.onTime)} · Trễ: ${data.count(DoseOutcome.late)}\n'
          'Bỏ lỡ: ${data.count(DoseOutcome.missed)} · Bỏ qua: ${data.count(DoseOutcome.skipped)} · Chờ: ${data.count(DoseOutcome.upcoming)}\n'
          'Tuân thủ: ${data.adherence}',
          style: const pw.TextStyle(fontSize: 10, lineSpacing: 3),
        ),
        pw.Text(
          'Tuân thủ = (đúng giờ + trễ) / (đúng giờ + trễ + bỏ lỡ + bỏ qua). Liều chưa quá hạn không tính vào mẫu số. '
          'Trễ khi quá 30 phút. PENDING quá hạn được tính bỏ lỡ tại thời điểm tạo báo cáo.',
          style: const pw.TextStyle(fontSize: 9),
        ),
        pw.SizedBox(height: 12),
        if (data.doses.isEmpty)
          pw.Text(
            'Có thuốc được kê nhưng chưa có liều dùng được ghi nhận trong kỳ. Chưa đủ dữ liệu.',
            style: const pw.TextStyle(fontSize: 10),
          )
        else
          ..._flowTable(
            ['# / Ngày hẹn', 'Thuốc / Liều', 'Kết quả / Gốc', 'Thực uống'],
            [
              for (final (index, dose) in data.doses.indexed)
                [
                  '#${index + 1}\n${DateFormat('dd/MM/yyyy').format(DateTime.parse(dose.scheduledDate))}\n${dose.scheduledTime}',
                  // A numbered medicine reference disambiguates equal names while the
                  // complete name/dosage remains in the preceding, flowing list.
                  'Thuốc ${indices[dose.planId]} · ${data.medicines.firstWhere((m) => m.id == dose.planId).name}\n${data.medicines.firstWhere((m) => m.id == dose.planId).dosage}',
                  '${dose.label}\n${dose.storedStatus}',
                  dose.takenAt == null ? '—' : reportTime(dose.takenAt!),
                ],
            ],
            [5, 4, 6, 5],
          ),
      ],
    ];
  }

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

  // Trả danh sách phẳng, không bọc Column: Column không tách trang được, nên bảng
  // dài hơn một trang làm MultiPage ném TooManyPagesException. Table nằm thẳng
  // trong MultiPage thì tự chảy sang trang sau (hàng tiêu đề lặp lại).
  static List<pw.Widget> _vitalsSection({
    required List<VitalReading> readings,
    required DateTime periodStart,
    required DateTime periodEnd,
  }) {
    final sorted = [...readings]
      ..sort((a, b) => b.measuredAt.compareTo(a.measuredAt));
    return [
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
              repeat: true,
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
    ];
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
    DateFormat('dd/MM/yyyy HH:mm').format(vietnamTime(reading.measuredAt)),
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
