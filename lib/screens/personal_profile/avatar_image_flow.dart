import 'dart:io';

import 'package:image_cropper/image_cropper.dart';
import 'package:image_picker/image_picker.dart';

import '../../prototype/design.dart';

abstract interface class AvatarImageFlow {
  Future<String?> pickAndCrop();
}

class NativeAvatarImageFlow implements AvatarImageFlow {
  final ImagePicker picker;
  final ImageCropper cropper;

  NativeAvatarImageFlow({ImagePicker? picker, ImageCropper? cropper})
    : picker = picker ?? ImagePicker(),
      cropper = cropper ?? ImageCropper();

  static void _deleteIfTemp(String path) {
    final lower = path.toLowerCase();
    if (!lower.contains('/cache/') && !lower.contains('\\cache\\') && !lower.contains('/tmp/')) {
      return;
    }
    try {
      final f = File(path);
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
  }

  @override
  Future<String?> pickAndCrop() async {
    final selected = await picker.pickImage(source: ImageSource.gallery);
    if (selected == null) return null;

    try {
      final cropped = await cropper.cropImage(
        sourcePath: selected.path,
        aspectRatio: const CropAspectRatio(ratioX: 1, ratioY: 1),
        compressFormat: ImageCompressFormat.jpg,
        compressQuality: 85,
        maxWidth: 800,
        maxHeight: 800,
        uiSettings: [
          AndroidUiSettings(
            toolbarTitle: 'Cắt ảnh đại diện',
            toolbarColor: T.green,
            toolbarWidgetColor: T.ground,
            cropStyle: CropStyle.circle,
            lockAspectRatio: true,
            hideBottomControls: false,
            showCropGrid: false,
          ),
          IOSUiSettings(
            title: 'Cắt ảnh đại diện',
            cropStyle: CropStyle.circle,
            aspectRatioLockEnabled: true,
            resetAspectRatioEnabled: false,
            doneButtonTitle: 'Chọn',
            cancelButtonTitle: 'Huỷ',
          ),
        ],
      );
      if (cropped == null || cropped.path != selected.path) {
        _deleteIfTemp(selected.path);
      }
      return cropped?.path;
    } catch (_) {
      _deleteIfTemp(selected.path);
      rethrow;
    }
  }
}
