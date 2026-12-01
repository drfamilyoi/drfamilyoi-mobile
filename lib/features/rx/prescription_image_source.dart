import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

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
