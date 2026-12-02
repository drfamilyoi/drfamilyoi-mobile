// Chọn ảnh giấy tờ. Tách khỏi repo để widget test không phải giả lập plugin.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../prototype/design.dart'
    show ClinicalChoiceRow, ClinicalChoiceSheet;
import 'pharmacist_repo.dart';

final _picker = ImagePicker();

void _deleteTempPickerFile(String path) {
  final lower = path.toLowerCase();
  if (!lower.contains('/cache/') && !lower.contains('\\cache\\') && !lower.contains('/tmp/')) {
    return;
  }
  try {
    final f = File(path);
    if (f.existsSync()) f.deleteSync();
  } catch (_) {}
}

/// Mọi ảnh đều nén về JPEG ≤ 2200px trước khi tải: người dùng không gặp lỗi
/// kích thước, và ảnh HEIC ra JPEG. 5 MB chỉ còn là trần của bucket — ảnh PNG
/// có nền trong suốt không nén được nên vẫn có thể chạm trần đó.
Future<PickedDoc?> pickDoc(ImageSource source) async {
  final file = await _picker.pickImage(
    source: source,
    maxWidth: 2200,
    imageQuality: 85,
  );
  if (file == null) return null;
  try {
    return PickedDoc(file.name, await file.readAsBytes());
  } finally {
    // KYC/CCHN images must not linger in unencrypted app cache after reading bytes into memory.
    _deleteTempPickerFile(file.path);
  }
}

Future<List<PickedDoc>> pickDocs() async {
  final files = await _picker.pickMultiImage(maxWidth: 2200, imageQuality: 85);
  final out = <PickedDoc>[];
  for (final f in files) {
    try {
      out.add(PickedDoc(f.name, await f.readAsBytes()));
    } finally {
      _deleteTempPickerFile(f.path);
    }
  }
  return out;
}

/// Hỏi Máy ảnh hay Thư viện. Trả `null` nếu người dùng đóng sheet.
Future<PickedDoc?> askForDoc(BuildContext context, {String? title}) async {
  final source = await showModalBottomSheet<ImageSource>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheet) => ClinicalChoiceSheet(
      title: title ?? 'Tải giấy tờ',
      children: [
        ClinicalChoiceRow(
          icon: PhosphorIconsRegular.camera,
          title: 'Chụp ảnh',
          onTap: () => Navigator.pop(sheet, ImageSource.camera),
        ),
        ClinicalChoiceRow(
          icon: PhosphorIconsRegular.images,
          title: 'Chọn từ thư viện',
          onTap: () => Navigator.pop(sheet, ImageSource.gallery),
        ),
      ],
    ),
  );
  if (source == null || !context.mounted) return null;
  try {
    return await pickDoc(source);
  } on PlatformException {
    if (context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(source == ImageSource.camera
            ? 'Không mở được máy ảnh. Bạn có thể chọn ảnh từ thư viện.'
            : 'Không mở được thư viện ảnh. Kiểm tra quyền truy cập.')),
      );
    }
    return null;
  }
}
