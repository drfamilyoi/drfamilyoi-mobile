// DFOI-310 · Biên nhận PDF của một phiên, dựng từ hàng consultation_invoices bất biến (082). Mọi số lấy
// nguyên từ details, không tính lại (BR-new-18). Font giống health_report_document.dart (Roboto có dấu).
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../subscription/subscription_api.dart' show vnd;
import 'consultation_history_api.dart';

Future<Uint8List> buildInvoicePdf(Map<String, dynamic> invoice,
    {required bool pharmacistCopy, AssetBundle? assetBundle}) async {
  final bundle = assetBundle ?? rootBundle;
  final regular = pw.Font.ttf(await bundle.load('assets/fonts/Roboto-Regular.ttf'));
  final bold = pw.Font.ttf(await bundle.load('assets/fonts/Roboto-Bold.ttf'));
  final d = Map<String, dynamic>.from(invoice['details'] as Map);
  final when = DateFormat('dd/MM/yyyy HH:mm');
  String at(Object? v) => v == null ? '—' : when.format(DateTime.parse('$v').toLocal());
  int n(String k) => (d[k] as num? ?? 0).toInt();
  final times = timesText((d['multiplier'] as num? ?? 1).toDouble());
  final rows = <(String, String)>[
    ('Chủ đề', '${d['topic'] ?? ''}'),
    ('Bệnh nhân', '${d['patientName'] ?? ''}'),
    ('Dược sĩ', '${d['pharmacistName'] ?? ''}'),
    ('Hình thức', [for (final c in d['channels'] as List? ?? const []) channelLabel('$c')].join(', ')),
    ('Thời gian', '${at(d['startedAt'])} – ${at(d['endedAt'])}'),
    ('Hạng dược sĩ', '${tierYears((d['tier'] as num? ?? 1).toInt())} · ×$times'),
    ('Phí tư vấn', '${vnd(n('baseFeeVnd'))} × $times = ${vnd(n('feeVnd'))}'),
    ('Đã thanh toán', '${vnd(n('amountPaidVnd'))} · ${gatewayLabel('${d['gateway'] ?? ''}')} · ${at(d['paidAt'])}'),
    ('Mã giao dịch', '${d['gatewayRef'] ?? '—'}'),
    if (pharmacistCopy) ...[
      ('Phí nền tảng ${((d['commissionRate'] as num? ?? 0) * 100).round()}%', '−${vnd(n('commissionVnd'))}'),
      ('Thực nhận (chuyển từ ngày 05 tháng sau)', vnd(n('netVnd'))),
    ],
  ];
  final doc = pw.Document(
      title: 'Biên nhận ${invoice['reference']}',
      author: 'DrFamilyOi',
      theme: pw.ThemeData.withFont(base: regular, bold: bold));
  doc.addPage(pw.Page(
    pageFormat: PdfPageFormat.a4,
    build: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pw.Text('BIÊN NHẬN PHÍ TƯ VẤN', style: pw.TextStyle(font: bold, fontSize: 18)),
      pw.SizedBox(height: 4),
      pw.Text('Số ${invoice['reference']} · ${at(invoice['issued_at'])}${pharmacistCopy ? ' · Bản của dược sĩ' : ''}'),
      pw.SizedBox(height: 16),
      for (final (k, v) in rows)
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 4),
          child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.SizedBox(width: 190, child: pw.Text(k)),
            pw.Expanded(child: pw.Text(v, style: pw.TextStyle(font: bold))),
          ]),
        ),
      pw.Spacer(),
      pw.Text('Biên nhận nội bộ, không phải hoá đơn GTGT.', style: const pw.TextStyle(fontSize: 9)),
    ]),
  ));
  return doc.save();
}

Future<void> shareInvoicePdf(Map<String, dynamic> invoice, {required bool pharmacistCopy}) async {
  await Printing.sharePdf(
      bytes: await buildInvoicePdf(invoice, pharmacistCopy: pharmacistCopy), filename: '${invoice['reference']}.pdf');
}
