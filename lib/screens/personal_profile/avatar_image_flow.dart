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

  @override
  Future<String?> pickAndCrop() async {
    final selected = await picker.pickImage(source: ImageSource.gallery);
    if (selected == null) return null;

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
          lockAspectRatio: true,
          hideBottomControls: false,
        ),
        IOSUiSettings(
          title: 'Cắt ảnh đại diện',
          aspectRatioLockEnabled: true,
          resetAspectRatioEnabled: false,
        ),
      ],
    );
    return cropped?.path;
  }
}
