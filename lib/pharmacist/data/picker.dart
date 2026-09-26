// Chọn ảnh giấy tờ. Tách khỏi repo để widget test không phải giả lập plugin.
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../design.dart';
import 'pharmacist_repo.dart';

final _picker = ImagePicker();

/// Ảnh chụp từ máy ảnh được nén sẵn: người dùng không chọn "một tệp" nào nên
/// không có kích thước nào để vượt, và ảnh gốc 12 MP thường quá 5 MB.
/// Ảnh chọn từ thư viện thì giữ nguyên — đó là tệp người dùng chọn, trần 5 MB
/// áp lên đúng tệp đó (DFOI-215 B2/C4: nén trước khi kiểm làm tệp 8 MB lọt qua).
Future<PickedDoc?> pickDoc(ImageSource source) async {
  final camera = source == ImageSource.camera;
  final file = await _picker.pickImage(
      source: source,
      maxWidth: camera ? 2200 : null,
      imageQuality: camera ? 85 : null);
  if (file == null) return null;
  return PickedDoc(file.name, await file.readAsBytes());
}

Future<List<PickedDoc>> pickDocs() async {
  final files = await _picker.pickMultiImage();
  return [
    for (final f in files) PickedDoc(f.name, await f.readAsBytes()),
  ];
}

/// Hỏi Máy ảnh hay Thư viện. Trả `null` nếu người dùng đóng sheet.
Future<PickedDoc?> askForDoc(BuildContext context, {String? title}) async {
  final source = await showModalBottomSheet<ImageSource>(
    context: context,
    backgroundColor: T.ground,
    shape: const RoundedRectangleBorder(),
    builder: (sheet) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(T.pageH, 18, T.pageH, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            microLabel(title ?? 'Tải giấy tờ', size: 9.5, track: 0.16),
            const SizedBox(height: 14),
            _SourceRow(
              icon: PhosphorIconsDuotone.camera,
              label: 'Chụp ảnh',
              onTap: () => Navigator.pop(sheet, ImageSource.camera),
              first: true,
            ),
            _SourceRow(
              icon: PhosphorIconsDuotone.images,
              label: 'Chọn từ thư viện',
              onTap: () => Navigator.pop(sheet, ImageSource.gallery),
            ),
            const SizedBox(height: 14),
            Btn.outline('Huỷ', onTap: () => Navigator.pop(sheet)),
          ],
        ),
      ),
    ),
  );
  if (source == null) return null;
  return pickDoc(source);
}

class _SourceRow extends StatelessWidget {
  final dynamic icon;
  final String label;
  final VoidCallback onTap;
  final bool first;
  const _SourceRow(
      {required this.icon,
      required this.label,
      required this.onTap,
      this.first = false});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 15),
          decoration: BoxDecoration(
            border: Border(
              top: first ? const BorderSide(color: T.ink) : BorderSide.none,
              bottom: const BorderSide(color: T.n300),
            ),
          ),
          child: Row(
            children: [
              PhosphorIcon(icon, size: 20, color: T.primary),
              const SizedBox(width: 12),
              Text(label, style: serif(15, weight: FontWeight.w600)),
            ],
          ),
        ),
      );
}
