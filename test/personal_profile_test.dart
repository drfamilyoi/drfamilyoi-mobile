import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:drfamilyoi_mobile_pharmacist/data/models/health_profiles_model.dart';
import 'package:drfamilyoi_mobile_pharmacist/data/models/users_model.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/session.dart' show PharmSession, currentSession;
import 'package:drfamilyoi_mobile_pharmacist/screens/personal_profile/avatar_image_flow.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/personal_profile/personal_profile_controller.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/personal_profile/personal_profile_repository.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/personal_profile/personal_profile_views.dart';

void main() {
  group('PersonalProfileController', () {
    test('quiet load preserves snapshot and clear discards late old-account reads', () async {
      final repo = _FakeProfileRepository();
      final c = PersonalProfileController(repo);
      await c.load();
      final original = c.snapshot;
      repo.held = Completer<PersonalProfileSnapshot>();
      final load = c.load(quiet: true);
      expect(c.snapshot, same(original));
      c.clear();
      repo.held!.complete(original!);
      await load;
      expect(c.snapshot, isNull);
      c.dispose();
    });
    test('rejects a blank name without writing', () async {
      final repository = _FakeProfileRepository();
      final controller = PersonalProfileController(repository);
      await controller.load();

      final saved = await controller.save(
        fullName: '   ',
        address: 'Hà Nội',
        dateOfBirth: DateTime(1990, 1, 2),
        gender: 'FEMALE',
      );

      expect(saved, isFalse);
      expect(repository.updateCalls, 0);
      expect(controller.error, 'Vui lòng nhập họ và tên.');
    });

    test(
      'saves editable fields but leaves phone and health record intact',
      () async {
        final repository = _FakeProfileRepository();
        final controller = PersonalProfileController(repository);
        await controller.load();

        final saved = await controller.save(
          fullName: '  Trần Minh Huy  ',
          address: 'TP.HCM',
          dateOfBirth: DateTime(2000, 6, 10),
          gender: 'MALE',
        );

        expect(saved, isTrue);
        expect(repository.updateCalls, 1);
        expect(controller.snapshot!.user.fullName, 'Trần Minh Huy');
        expect(controller.snapshot!.user.phone, '+84912345678');
        expect(controller.snapshot!.health!.bloodType, 'O+');
        expect(controller.snapshot!.health!.medicalData, {
          'allergies': ['Penicillin'],
        });
      },
    );

    test(
      'uploads the confirmed cropped path and refreshes the avatar',
      () async {
        final repository = _FakeProfileRepository();
        final controller = PersonalProfileController(repository);
        await controller.load();

        final uploaded = await controller.uploadCroppedAvatar(
          'crop/avatar.jpg',
        );

        expect(uploaded, isTrue);
        expect(repository.uploadedPath, 'crop/avatar.jpg');
        expect(controller.snapshot!.user.avatarUrl, contains('avatar.jpg'));
      },
    );
  });

  testWidgets('profile view displays current persisted values', (tester) async {
    final previous = currentSession.value;
    currentSession.value = PharmSession.guest;
    addTearDown(() => currentSession.value = previous);
    final controller = PersonalProfileController(_FakeProfileRepository());
    await controller.load();

    await tester.pumpWidget(
      MaterialApp(home: PersonalProfileView(controller: controller)),
    );
    await tester.pump();

    expect(find.text('Nguyễn Thị Lan'), findsOneWidget);
    // v2: trang Tôi chỉ hiện tên; số điện thoại và địa chỉ nằm ở S08 (test dưới).
    expect(find.text('Hồ sơ cá nhân của bạn'), findsOneWidget);
    expect(find.text('Hồ sơ sức khoẻ'), findsOneWidget);
    expect(find.text('Chỉ số sức khoẻ'), findsOneWidget);
    expect(find.text('Giờ ăn'), findsOneWidget);
    expect(find.text('Nhật ký uống thuốc'), findsOneWidget);
    expect(find.text('Dị ứng, bệnh nền và chỉ số'), findsNothing);
    expect(find.text('Huyết áp, đường huyết'), findsNothing);
    expect(find.text('Liều đã uống, uống trễ, bỏ lỡ'), findsNothing);
    expect(find.text('Nộp hồ sơ để quản trị viên duyệt.'), findsOneWidget);
    expect(find.textContaining('UC-'), findsNothing);
  });

  testWidgets('edit screen keeps phone read-only and blocks an empty name', (
    tester,
  ) async {
    final repository = _FakeProfileRepository();
    final controller = PersonalProfileController(repository);
    await controller.load();

    await tester.pumpWidget(
      MaterialApp(home: PersonalProfileEditView(controller: controller)),
    );
    await tester.pump();

    expect(find.text('+84912345678'), findsOneWidget);
    expect(find.textContaining('xác thực OTP'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(2));

    await tester.enterText(find.byType(TextField).first, '');
    await tester.ensureVisible(find.text('Lưu thay đổi'));
    await tester.tap(find.text('Lưu thay đổi'));
    await tester.pump();

    expect(find.text('Vui lòng nhập họ và tên.'), findsOneWidget);
    expect(repository.updateCalls, 0);
  });

  testWidgets('avatar action crops before it uploads', (tester) async {
    final repository = _FakeProfileRepository();
    final controller = PersonalProfileController(repository);
    final imageFlow = _FakeAvatarImageFlow('crop/confirmed.jpg');
    await controller.load();

    await tester.pumpWidget(
      MaterialApp(
        home: PersonalProfileEditView(
          controller: controller,
          avatarImageFlow: imageFlow,
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.byKey(const Key('profile-avatar-picker')));
    await tester.pumpAndSettle();

    expect(imageFlow.calls, 1);
    expect(repository.uploadedPath, 'crop/confirmed.jpg');
  });
}

class _FakeAvatarImageFlow implements AvatarImageFlow {
  final String? result;
  int calls = 0;

  _FakeAvatarImageFlow(this.result);

  @override
  Future<String?> pickAndCrop() async {
    calls++;
    return result;
  }
}

class _FakeProfileRepository implements PersonalProfileRepository {
  Completer<PersonalProfileSnapshot>? held;
  int updateCalls = 0;
  String? uploadedPath;

  PersonalProfileSnapshot value = PersonalProfileSnapshot(
    user: const UsersModel(
      id: 'user-1',
      email: 'lan@example.com',
      fullName: 'Nguyễn Thị Lan',
      phone: '+84912345678',
      address: 'Quận 3, TP.HCM',
    ),
    health: HealthProfilesModel(
      id: 'health-1',
      userId: 'user-1',
      dateOfBirth: DateTime(1957, 5, 12),
      gender: 'FEMALE',
      bloodType: 'O+',
      heightCm: 158,
      weightKg: 54,
      medicalData: const {
        'allergies': ['Penicillin'],
      },
    ),
  );

  @override
  Future<PersonalProfileSnapshot> load() async => held == null ? value : held!.future;

  @override
  Future<void> update({
    required String fullName,
    required String? address,
    required DateTime? dateOfBirth,
    required String? gender,
  }) async {
    updateCalls++;
    value = PersonalProfileSnapshot(
      user: value.user.copyWith(fullName: fullName, address: address),
      health: value.health!.copyWith(dateOfBirth: dateOfBirth, gender: gender),
    );
  }

  @override
  Future<String> uploadAvatar(String filePath) async {
    uploadedPath = filePath;
    final url = 'https://example.test/$filePath';
    value = PersonalProfileSnapshot(
      user: value.user.copyWith(avatarUrl: url),
      health: value.health,
    );
    return url;
  }
}
