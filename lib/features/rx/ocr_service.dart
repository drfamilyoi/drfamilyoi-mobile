import 'dart:io';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

class OcrDrug {
  final String name;
  final String dosage;
  final String instructions;
  final double confidence;
  final bool isLowConfidence;
  /// Số ngày uống ghi trên đơn, null khi không đọc được — S19 để trống cho người dùng nhập.
  final int? durationDays;

  OcrDrug({
    required this.name,
    required this.dosage,
    required this.instructions,
    required this.confidence,
    required this.isLowConfidence,
    this.durationDays,
  });

  factory OcrDrug.fromJson(Map<String, dynamic> json) {
    return OcrDrug(
      name: json['name'] as String? ?? '',
      dosage: json['dosage'] as String? ?? '',
      instructions: json['instructions'] as String? ?? '',
      confidence: (json['confidence'] as num?)?.toDouble() ?? 1.0,
      isLowConfidence: json['isLowConfidence'] as bool? ?? false,
      durationDays: json['durationDays'] as int?,
    );
  }
}

/// Số ngày uống trong một dòng đơn thuốc (DFOI-280): "x 7 ngày", "uống trong 2 tuần",
/// "1 tháng", "Số ngày: 10". Không đọc ra (hoặc ngoài 1–365) thì null, không đoán.
/// "2 lần/ngày", "ngày uống 2 lần" là số lần, không phải số ngày; "21 tháng 10" là ngày tháng.
/// Chấp nhận cả chữ mất dấu ("7 ngay") — ML Kit hay đọc rớt dấu.
int? parseDurationDays(String text) {
  final t = text.toLowerCase();
  final labelled = RegExp(r'số\s*ngày[^\d\n]{0,12}(\d{1,3})').firstMatch(t);
  if (labelled != null) return _inRange(int.parse(labelled.group(1)!));
  final m = RegExp(r'(?<!\d)(\d{1,3})\s*(ngày|ngay|tuần|tuan|tháng|thang)(?!\s*\d)').firstMatch(t);
  if (m == null) return null;
  final n = int.parse(m.group(1)!);
  return _inRange(switch (m.group(2)) {
    'tuần' || 'tuan' => n * 7,
    'tháng' || 'thang' => n * 30,
    _ => n,
  });
}

int? _inRange(int days) => days >= 1 && days <= 365 ? days : null;

class OcrResult {
  final List<OcrDrug> drugs;
  final String sourceInfo;
  final String rawText;

  OcrResult({
    required this.drugs,
    required this.sourceInfo,
    required this.rawText,
  });
}

class OcrService {
  Future<OcrResult> analyzePrescription(File imageFile) async {
    // 🐴 Ponytail Ultra: On-device OCR bằng ML Kit, parse chuỗi thủ công, khỏi cần backend.
    final inputImage = InputImage.fromFile(imageFile);
    final textRecognizer = TextRecognizer(script: TextRecognitionScript.latin);
    
    try {
      final RecognizedText recognizedText = await textRecognizer.processImage(inputImage);
      final text = recognizedText.text;
      
      final List<OcrDrug> drugs = [];
      final lines = text.split('\n');
      
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i].trim();
        final l = line.toLowerCase();
        
        if (l.contains(RegExp(r'\d+\s*(mg|ml|viên|nén|nang|g|iu|đv)'))) {
            String instructions = '';
            if (i + 1 < lines.length) {
                final next = lines[i+1].toLowerCase();
                if (next.contains('lần') || next.contains('ngày') || next.contains('ăn') || next.contains('uống') || next.contains('viên')) {
                    instructions = lines[i+1].trim();
                }
            }
            
            drugs.add(OcrDrug(
              name: line,
              dosage: 'Xem ảnh',
              instructions: instructions,
              confidence: 0.9,
              isLowConfidence: true,
              durationDays: parseDurationDays('$line\n$instructions'),
            ));
        }
      }
      
      if (drugs.isEmpty && lines.isNotEmpty) {
          drugs.add(OcrDrug(name: lines.first, dosage: 'N/A', instructions: 'Vui lòng sửa', confidence: 0.5, isLowConfidence: true));
      }

      return OcrResult(
        drugs: drugs,
        sourceInfo: 'ML Kit On-device',
        rawText: text,
      );
    } finally {
      await textRecognizer.close();
    }
  }
}
