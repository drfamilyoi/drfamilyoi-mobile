import '../../data/models/health_profiles_model.dart';
import '../../data/models/users_model.dart';
import '../../features/profile/profile_service.dart';

class PersonalProfileSnapshot {
  final UsersModel user;
  final HealthProfilesModel? health;

  const PersonalProfileSnapshot({required this.user, required this.health});
}

abstract interface class PersonalProfileRepository {
  Future<PersonalProfileSnapshot> load();

  Future<void> update({
    required String fullName,
    required String? address,
    required DateTime? dateOfBirth,
    required String? gender,
  });

  Future<String> uploadAvatar(String filePath);
}

class SupabasePersonalProfileRepository implements PersonalProfileRepository {
  const SupabasePersonalProfileRepository();

  @override
  Future<PersonalProfileSnapshot> load() async {
    final (user, health) = await loadProfile();
    return PersonalProfileSnapshot(user: user, health: health);
  }

  @override
  Future<void> update({
    required String fullName,
    required String? address,
    required DateTime? dateOfBirth,
    required String? gender,
  }) => savePersonalProfile(
    fullName: fullName,
    address: address,
    dateOfBirth: isoDate(dateOfBirth),
    gender: gender,
  );

  @override
  Future<String> uploadAvatar(String filePath) => uploadAvatarFile(filePath);
}
