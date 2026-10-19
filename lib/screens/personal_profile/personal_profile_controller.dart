import 'package:flutter/foundation.dart';

import '../../features/auth/auth_service.dart' show authErrorText;
import 'personal_profile_repository.dart';

class PersonalProfileController extends ChangeNotifier {
  final PersonalProfileRepository repository;

  PersonalProfileController(this.repository);

  PersonalProfileSnapshot? snapshot;
  String? error;
  bool loading = false;
  bool saving = false;
  bool uploading = false;
  int _loadGeneration = 0;
  void clear() {
    _loadGeneration++;
    snapshot = null;
    error = null;
    loading = false;
    notifyListeners();
  }

  Future<void> load({bool quiet = false}) async {
    final generation = ++_loadGeneration;
    loading = true;
    error = null;
    if (!quiet) snapshot = null;
    notifyListeners();
    try {
      final result = await repository.load();
      if (generation == _loadGeneration) snapshot = result;
    } catch (e) {
      if (generation == _loadGeneration) error = authErrorText(e);
    } finally {
      if (generation == _loadGeneration) {
        loading = false;
        notifyListeners();
      }
    }
  }

  String? validateName(String value) {
    if (value.trim().isEmpty) return 'Vui lòng nhập họ và tên.';
    if (value.trim().length > 120) return 'Họ và tên không được quá 120 ký tự.';
    return null;
  }

  Future<bool> save({
    required String fullName,
    required String? address,
    required DateTime? dateOfBirth,
    required String? gender,
  }) async {
    final validation = validateName(fullName);
    if (validation != null) {
      error = validation;
      notifyListeners();
      return false;
    }

    saving = true;
    error = null;
    notifyListeners();
    try {
      await repository.update(
        fullName: fullName.trim(),
        address: _orNull(address),
        dateOfBirth: dateOfBirth,
        gender: gender,
      );
      snapshot = await repository.load();
      return true;
    } catch (e) {
      error = authErrorText(e);
      return false;
    } finally {
      saving = false;
      notifyListeners();
    }
  }

  Future<bool> uploadCroppedAvatar(String filePath) async {
    uploading = true;
    error = null;
    notifyListeners();
    try {
      await repository.uploadAvatar(filePath);
      snapshot = await repository.load();
      return true;
    } catch (e) {
      error = authErrorText(e);
      return false;
    } finally {
      uploading = false;
      notifyListeners();
    }
  }

  void clearError() {
    if (error == null) return;
    error = null;
    notifyListeners();
  }

  String? _orNull(String? value) {
    final trimmed = value?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }
}

final personalProfileController = PersonalProfileController(
  const SupabasePersonalProfileRepository(),
);
