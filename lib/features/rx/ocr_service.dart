import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../auth/auth_service.dart' show supabaseReady, currentUser;

class OcrDrug {
  String name;
  String dosage;
  String instructions;
  double confidence;
  bool isLowConfidence;

  OcrDrug({
    required this.name,
    required this.dosage,
    required this.instructions,
    required this.confidence,
    required this.isLowConfidence,
  });

  OcrDrug copyWith({
    String? name,
    String? dosage,
    String? instructions,
    double? confidence,
    bool? isLowConfidence,
  }) {
    return OcrDrug(
      name: name ?? this.name,
      dosage: dosage ?? this.dosage,
      instructions: instructions ?? this.instructions,
      confidence: confidence ?? this.confidence,
      isLowConfidence: isLowConfidence ?? this.isLowConfidence,
    );
  }

  factory OcrDrug.fromJson(Map<String, dynamic> json) {
    final conf = (json['confidence'] as num?)?.toDouble() ?? 1.0;
    return OcrDrug(
      name: json['name'] as String? ?? '',
      dosage: json['dosage'] as String? ?? '',
      instructions: json['instructions'] as String? ?? '',
      confidence: conf,
      isLowConfidence: (json['isLowConfidence'] as bool?) ?? (conf < 0.8),
    );
  }
}

class OcrResult {
  final List<OcrDrug> drugs;
  final String sourceInfo;
  final String rawText;
  final String? imageUrl;

  OcrResult({
    required this.drugs,
    required this.sourceInfo,
    required this.rawText,
    this.imageUrl,
  });
}

class OcrService {
  Future<OcrResult> analyzePrescription(File imageFile) async {
    // 1. Upload to Supabase Storage bucket 'prescriptions' if available
    String? storageUrl;
    if (supabaseReady && currentUser != null) {
      try {
        final path = '${currentUser!.id}/${DateTime.now().millisecondsSinceEpoch}.jpg';
        await Supabase.instance.client.storage.from('prescriptions').upload(path, imageFile);
        storageUrl = Supabase.instance.client.storage.from('prescriptions').getPublicUrl(path);
      } catch (e) {
        debugPrint('[OCR] Supabase storage upload skipped or failed: $e');
      }
    }

    // 2. On-device OCR processing via Google ML Kit
    final inputImage = InputImage.fromFile(imageFile);
    final textRecognizer = TextRecognizer(script: TextRecognitionScript.latin);

    try {
      final RecognizedText recognizedText = await textRecognizer.processImage(inputImage);
      final text = recognizedText.text;

      final List<OcrDrug> drugs = [];
      final lines = text.split('\n');

      final drugRegExp = RegExp(r'\d+\s*(mg|ml|mcg|g|iu|đv|viên|gói|ống)', caseSensitive: false);
      final indexRegExp = RegExp(r'^\s*(\d+|[ivxIVX]+)[\.\:\-]\s*');

      for (var i = 0; i < lines.length; i++) {
        final rawLine = lines[i].trim();
        if (rawLine.isEmpty) continue;

        // Clean index prefix if any (e.g. "1. Paracetamol 500mg" -> "Paracetamol 500mg")
        final cleanLine = rawLine.replaceFirst(indexRegExp, '').trim();

        if (drugRegExp.hasMatch(cleanLine) || cleanLine.toLowerCase().contains('tab') || cleanLine.toLowerCase().contains('cap')) {
          String instructions = '';
          String dosage = '1 viên';

          // Extract dosage from the line if possible
          final doseMatch = drugRegExp.firstMatch(cleanLine);
          if (doseMatch != null) {
            dosage = doseMatch.group(0)!;
          }

          // Check following line for usage instructions
          if (i + 1 < lines.length) {
            final next = lines[i + 1].trim();
            final nextLower = next.toLowerCase();
            if (nextLower.contains('lần') ||
                nextLower.contains('ngày') ||
                nextLower.contains('ăn') ||
                nextLower.contains('uống') ||
                nextLower.contains('sáng') ||
                nextLower.contains('tối')) {
              instructions = next;
            }
          }

          final hasCompleteInfo = instructions.isNotEmpty && dosage.isNotEmpty;
          final confidence = hasCompleteInfo ? 0.92 : 0.72;

          drugs.add(OcrDrug(
            name: cleanLine,
            dosage: dosage,
            instructions: instructions.isNotEmpty ? instructions : 'Uống theo chỉ dẫn',
            confidence: confidence,
            isLowConfidence: confidence < 0.8,
          ));
        }
      }

      if (drugs.isEmpty && lines.isNotEmpty) {
        final fallbackName = lines.firstWhere((l) => l.trim().length > 3, orElse: () => 'Thuốc đơn kê');
        drugs.add(OcrDrug(
          name: fallbackName.trim(),
          dosage: '1 viên',
          instructions: 'Chạm để sửa liều lượng',
          confidence: 0.50,
          isLowConfidence: true,
        ));
      }

      return OcrResult(
        drugs: drugs,
        sourceInfo: storageUrl != null ? 'Supabase Storage & ML Kit' : 'ML Kit On-device',
        rawText: text,
        imageUrl: storageUrl,
      );
    } finally {
      await textRecognizer.close();
    }
  }
}
