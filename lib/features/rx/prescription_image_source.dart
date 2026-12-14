import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../family/family_service.dart' show MedicationOwner;
import '../../prototype/design.dart'
    show ClinicalChoiceRow, ClinicalChoiceSheet;

Future<ImageSource?> choosePrescriptionImageSource(
  BuildContext context, {
  required String title,
}) => showModalBottomSheet<ImageSource>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (sheet) => ClinicalChoiceSheet(
    title: title,
    description: 'Chọn ảnh rõ chữ và thấy trọn trang đơn thuốc.',
    children: [
      ClinicalChoiceRow(
        icon: PhosphorIconsRegular.camera,
        title: 'Chụp ảnh đơn thuốc',
        onTap: () => Navigator.pop(sheet, ImageSource.camera),
      ),
      ClinicalChoiceRow(
        icon: PhosphorIconsRegular.image,
        title: 'Chọn ảnh có sẵn trong máy',
        onTap: () => Navigator.pop(sheet, ImageSource.gallery),
      ),
    ],
  ),
);

/// "Thêm đơn thuốc này cho ai?" — chủ nhóm / phó nhóm chọn tủ thuốc nhận đơn trước khi chụp.
/// null = đã đóng bảng; `(owner: null)` = của chính mình.
Future<({MedicationOwner? owner})?> choosePrescriptionOwner(
  BuildContext context,
  List<MedicationOwner> members,
) => showModalBottomSheet<({MedicationOwner? owner})>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (sheet) => ClinicalChoiceSheet(
    title: 'Thêm đơn thuốc này cho ai?',
    description: 'Thuốc trong đơn sẽ vào tủ thuốc và lịch uống của người được chọn.',
    children: [
      ClinicalChoiceRow(
        icon: PhosphorIconsRegular.user,
        title: 'Tôi',
        onTap: () => Navigator.pop(sheet, (owner: null)),
      ),
      for (final m in members)
        ClinicalChoiceRow(
          icon: PhosphorIconsRegular.users,
          title: m.name,
          onTap: () => Navigator.pop(sheet, (owner: m)),
        ),
    ],
  ),
);
