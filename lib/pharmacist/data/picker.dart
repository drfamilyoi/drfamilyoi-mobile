// Chọn ảnh giấy tờ. Tách khỏi repo để widget test không phải giả lập plugin.
import 'dart:io';
import 'dart:typed_data';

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

/// Ảnh trong thư viện lớn hơn 5 MB: báo ngay, không đọc cả tệp vào bộ nhớ.
class DocTooLargeException implements Exception {
  final String name;
  final int bytes;
  const DocTooLargeException(this.name, this.bytes);

  String get message =>
      'Ảnh ${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB vượt quá giới hạn 5 MB. Vui lòng chọn ảnh nhỏ hơn.';

  @override
  String toString() => message;
}

/// Ảnh hồ sơ hành nghề (p04): ảnh thư viện giữ nguyên tệp gốc — kiểm dung lượng **tệp người dùng chọn**
/// (> 5 MB thì [DocTooLargeException]) rồi mới đọc từng khúc, báo tiến độ 0..1 qua [onProgress]. Ảnh chụp mới
/// vẫn nén như [pickDoc]: máy ảnh 50 MP ra tệp > 5 MB, chặn ảnh vừa chụp thì người dùng không có cách nào khác.
Future<PickedDoc?> pickOriginalDoc(ImageSource source, {void Function(double progress)? onProgress}) async {
  final file = source == ImageSource.camera
      ? await _picker.pickImage(source: source, maxWidth: 2200, imageQuality: 85)
      : await _picker.pickImage(source: source, requestFullMetadata: false);
  if (file == null) return null;
  try {
    final size = await file.length();
    if (size > PickedDoc.maxBytes) throw DocTooLargeException(file.name, size);
    onProgress?.call(0);
    final out = BytesBuilder(copy: false);
    var read = 0;
    await for (final chunk in file.openRead()) {
      out.add(chunk);
      read += chunk.length;
      onProgress?.call(size == 0 ? 1 : (read / size).clamp(0.0, 1.0));
    }
    onProgress?.call(1);
    return PickedDoc(file.name, out.takeBytes());
  } finally {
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
///
/// [original] true (p04): dùng [pickOriginalDoc] — kiểm > 5 MB trên tệp gốc (ném [DocTooLargeException]) và
/// báo tiến độ đọc qua [onProgress].
Future<PickedDoc?> askForDoc(BuildContext context,
    {String? title, bool original = false, void Function(double progress)? onProgress}) async {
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
    return original ? await pickOriginalDoc(source, onProgress: onProgress) : await pickDoc(source);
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
