import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../data/models/health_profiles_model.dart';
import '../../data/models/users_model.dart';
import '../../features/auth/auth_service.dart' show currentUser;
import '../../features/profile/profile_service.dart'
    show dmy, genderCodes, genderLabels, initials, profileLive, text;
import '../../mode_switch.dart';
import '../../pharmacist/data/session.dart';
import '../../prototype/design.dart';
import '../../prototype/customer_tab_activity.dart';
import '../../prototype/screens/pharmacist_entry.dart';
import 'avatar_image_flow.dart';
import 'personal_profile_controller.dart';
import 'personal_profile_repository.dart';

class PersonalProfileView extends StatefulWidget {
  final PersonalProfileController? controller;

  const PersonalProfileView({super.key, this.controller});

  @override
  State<PersonalProfileView> createState() => _PersonalProfileViewState();
}

class _PersonalProfileViewState extends State<PersonalProfileView>
    with CustomerTabRefresh<PersonalProfileView> {
  @override
  Future<void> refreshTab() async {
    if (_live && !_controller.saving && !_controller.uploading) {
      await _controller.load(quiet: true);
    }
  }
  late final PersonalProfileController _controller =
      widget.controller ?? personalProfileController;

  bool get _live => widget.controller != null || profileLive;

  @override
  void initState() {
    super.initState();
    final needsCurrentUser =
        widget.controller == null &&
        _controller.snapshot?.user.id != currentUser?.id;
    if (_live && (needsCurrentUser ||
        (!_controller.loading && _controller.snapshot == null))) {
      _controller.load();
    }
  }

  @override
  Widget build(BuildContext context) => Screen(
    tab: 's07',
    onRefresh: refreshPage,
    masthead: const Masthead(kicker: 'HỒ SƠ', title: 'Hồ sơ của tôi'),
    body: AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        if (!_live) return _profileBody(context, _mockSnapshot);
        if (_controller.loading && _controller.snapshot == null) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 56),
            child: Center(child: CircularProgressIndicator(color: T.green)),
          );
        }
        if (_controller.snapshot == null) {
          return _ProfileError(
            message: _controller.error ?? 'Không thể tải hồ sơ.',
            onRetry: _controller.load,
          );
        }
        return _profileBody(context, _controller.snapshot!);
      },
    ),
  );

  Widget _profileBody(BuildContext context, PersonalProfileSnapshot snapshot) {
    final user = snapshot.user;
    final health = snapshot.health;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _ProfileAvatar(name: user.fullName, url: user.avatarUrl, size: 74),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    user.fullName,
                    style: serif(21, weight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  microLabel(user.email, color: T.green, size: 10),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        SecondaryButton('Chỉnh sửa hồ sơ', onTap: () => go(context, 's08')),
        const SectionLabel('THÔNG TIN CÁ NHÂN'),
        _valueRow('Số điện thoại', text(user.phone) ?? '—'),
        _valueRow('Ngày sinh', dmy(health?.dateOfBirth)),
        _valueRow('Giới tính', genderLabels[health?.gender] ?? '—'),
        _valueRow('Địa chỉ', text(user.address) ?? '—'),
        const SectionLabel('SỨC KHỎE'),
        HairlineRow(
          title: 'Hồ sơ sức khỏe',
          chevron: true,
          onTap: () => go(context, 's09'),
        ),
        HairlineRow(
          title: 'Chỉ số sức khỏe',
          subtitle: 'Huyết áp, đường huyết',
          chevron: true,
          onTap: () => go(context, 's40'),
        ),
        HairlineRow(
          title: 'Nhật ký uống thuốc',
          subtitle: 'Theo dõi mức độ tuân thủ',
          chevron: true,
          onTap: () => go(context, 's49'),
        ),
        const SectionLabel('KHÁC'),
        HairlineRow(
          title: 'Lịch hẹn & lịch sử tư vấn',
          chevron: true,
          onTap: () => go(context, 's51'),
        ),
        HairlineRow(
          title: 'Lịch sử thanh toán tư vấn',
          chevron: true,
          onTap: () => go(context, 's54'),
        ),
        HairlineRow(
          title: 'Gói dịch vụ',
          chevron: true,
          onTap: () => go(context, 's39'),
        ),
        ValueListenableBuilder<PharmSession>(
          valueListenable: currentSession,
          builder: (context, session, _) {
            final entry = pharmacistEntryFor(session.stage);
            return HairlineRow(
              title: entry.title,
              subtitle: entry.subtitle,
              chevron: true,
              onTap: () => openPharmacistModeFromUser(context, entry.route),
            );
          },
        ),
        HairlineRow(
          title: 'Cài đặt',
          chevron: true,
          onTap: () => go(context, 's44'),
        ),
      ],
    );
  }

  Widget _valueRow(String label, String value) => Container(
    padding: const EdgeInsets.symmetric(vertical: 12),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: T.n300)),
    ),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: serif(13.5, color: T.n700)),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: serif(14.5, weight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
}

class PersonalProfileEditView extends StatefulWidget {
  final PersonalProfileController? controller;
  final AvatarImageFlow? avatarImageFlow;

  const PersonalProfileEditView({
    super.key,
    this.controller,
    this.avatarImageFlow,
  });

  @override
  State<PersonalProfileEditView> createState() =>
      _PersonalProfileEditViewState();
}

class _PersonalProfileEditViewState extends State<PersonalProfileEditView> {
  late final PersonalProfileController _controller =
      widget.controller ?? personalProfileController;
  late final AvatarImageFlow _avatarImageFlow =
      widget.avatarImageFlow ?? NativeAvatarImageFlow();

  final _name = TextEditingController();
  final _address = TextEditingController();
  DateTime? _birthday;
  int _gender = -1;
  bool _seeded = false;

  bool get _live => widget.controller != null || profileLive;

  @override
  void initState() {
    super.initState();
    final needsCurrentUser =
        widget.controller == null &&
        _controller.snapshot?.user.id != currentUser?.id;
    if (_live &&
        !_controller.loading &&
        (_controller.snapshot == null || needsCurrentUser)) {
      _controller.load();
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    super.dispose();
  }

  void _seed(PersonalProfileSnapshot snapshot) {
    if (_seeded) return;
    _seeded = true;
    _name.text = snapshot.user.fullName;
    _address.text = snapshot.user.address ?? '';
    _birthday = snapshot.health?.dateOfBirth;
    _gender = genderCodes.indexOf(snapshot.health?.gender ?? '');
  }

  Future<void> _pickAvatar() async {
    _controller.clearError();
    final croppedPath = await _avatarImageFlow.pickAndCrop();
    if (croppedPath == null) return;
    if (await _controller.uploadCroppedAvatar(croppedPath)) {
      toast('Đã cập nhật ảnh đại diện.');
    }
  }

  Future<void> _pickBirthday() async {
    final now = DateTime.now();
    final selected = await showDatePicker(
      context: context,
      initialDate: _birthday ?? DateTime(now.year - 30),
      firstDate: DateTime(1900),
      lastDate: now,
      helpText: 'Chọn ngày sinh',
    );
    if (selected != null) setState(() => _birthday = selected);
  }

  Future<void> _save() async {
    final saved = await _controller.save(
      fullName: _name.text,
      address: _address.text,
      dateOfBirth: _birthday,
      gender: _gender < 0 ? null : genderCodes[_gender],
    );
    if (!saved) return;
    toast('Đã lưu hồ sơ.');
    if (mounted) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) => Screen(
    masthead: Masthead(
      kicker: 'CHỈNH SỬA HỒ SƠ',
      title: 'Thông tin cá nhân',
      back: true,
      onBack: () => Navigator.of(context).maybePop(),
    ),
    body: AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        if (!_live) return _form(context, _mockSnapshot);
        if (_controller.loading && _controller.snapshot == null) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 56),
            child: Center(child: CircularProgressIndicator(color: T.green)),
          );
        }
        if (_controller.snapshot == null) {
          return _ProfileError(
            message: _controller.error ?? 'Không thể tải hồ sơ.',
            onRetry: _controller.load,
          );
        }
        _seed(_controller.snapshot!);
        return _form(context, _controller.snapshot!);
      },
    ),
  );

  Widget _form(BuildContext context, PersonalProfileSnapshot snapshot) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: GestureDetector(
              key: const Key('profile-avatar-picker'),
              onTap: _controller.uploading ? null : _pickAvatar,
              behavior: HitTestBehavior.opaque,
              child: Column(
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      _ProfileAvatar(
                        name: snapshot.user.fullName,
                        url: snapshot.user.avatarUrl,
                        size: 88,
                      ),
                      Positioned(
                        right: -2,
                        bottom: -2,
                        child: Container(
                          width: 30,
                          height: 30,
                          decoration: const BoxDecoration(
                            color: T.green,
                            shape: BoxShape.circle,
                          ),
                          child: PhosphorIcon(
                            PhosphorIconsDuotone.camera,
                            size: 16,
                            color: T.ground,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  microLabel(
                    _controller.uploading
                        ? 'ĐANG TẢI LÊN…'
                        : 'CHỌN VÀ CẮT ẢNH ĐẠI DIỆN',
                    color: T.n600,
                    size: 10,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 28),
          UnderlineField(
            'Họ và tên',
            'Nguyễn Thị Lan',
            focused: true,
            controller: _name,
          ),
          const SizedBox(height: 20),
          // DFOI-353: Đổi số điện thoại qua S61 → S60; quay về thì tải lại hồ sơ.
          GestureDetector(
            onTap: () => Navigator.of(context)
                .pushNamed(
                  's61',
                  arguments: text(snapshot.user.phone) == null ? 'add' : null,
                )
                .then((_) {
              if (_live && mounted) _controller.load(quiet: true);
            }),
            behavior: HitTestBehavior.opaque,
            child: UnderlineField(
              'Số điện thoại',
              text(snapshot.user.phone) ?? 'Chưa cập nhật',
              suffix: Text(
                'Đổi số',
                style: serif(
                  13,
                  color: T.green,
                  weight: FontWeight.w600,
                  decoration: TextDecoration.underline,
                ),
              ),
            ),
          ),
          const SizedBox(height: 7),
          Text(
            'Thay đổi số điện thoại qua xác thực OTP.',
            style: serif(12, color: T.n600, height: 1.35),
          ),
          const SizedBox(height: 20),
          UnderlineField('Địa chỉ', 'Quận 3, TP.HCM', controller: _address),
          const SizedBox(height: 20),
          GestureDetector(
            key: const Key('profile-birthday-picker'),
            onTap: _pickBirthday,
            child: UnderlineField(
              'Ngày sinh',
              dmy(_birthday),
              suffix: PhosphorIcon(
                PhosphorIconsDuotone.calendarBlank,
                size: 18,
                color: T.n600,
              ),
            ),
          ),
          const SizedBox(height: 20),
          microLabel('GIỚI TÍNH', color: T.n600, size: 10),
          const SizedBox(height: 10),
          Row(
            children: [
              for (final (index, label) in ['Nam', 'Nữ', 'Khác'].indexed) ...[
                if (index > 0) const SizedBox(width: 10),
                Expanded(
                  child: Chip2(
                    label,
                    selected: _gender == index,
                    onTap: () => setState(() => _gender = index),
                  ),
                ),
              ],
            ],
          ),
          if (_controller.error != null) ...[
            const SizedBox(height: 18),
            Text(
              _controller.error!,
              key: const Key('profile-error'),
              style: serif(13, color: T.red, height: 1.45),
            ),
          ],
          const SizedBox(height: 28),
          PrimaryButton(
            _controller.saving ? 'Đang lưu…' : 'Lưu thay đổi',
            color: _controller.saving ? T.n400 : T.green,
            onTap: _controller.saving || _controller.uploading ? null : _save,
          ),
        ],
      );
}

class _ProfileAvatar extends StatelessWidget {
  final String name;
  final String? url;
  final double size;

  const _ProfileAvatar({
    required this.name,
    required this.url,
    required this.size,
  });

  @override
  Widget build(BuildContext context) {
    if (url == null || url!.isEmpty) return Avatar(initials(name), size: size);
    return ClipOval(
      child: Image.network(
        url!,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => Avatar(initials(name), size: size),
      ),
    );
  }
}

class _ProfileError extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _ProfileError({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 40),
    child: Column(
      children: [
        Text(
          message,
          textAlign: TextAlign.center,
          style: serif(13.5, color: T.red, height: 1.45),
        ),
        const SizedBox(height: 18),
        SecondaryButton('Thử lại', onTap: onRetry),
      ],
    ),
  );
}

final _mockSnapshot = PersonalProfileSnapshot(
  user: const UsersModel(
    id: 'prototype',
    email: 'lan@example.com',
    fullName: 'Nguyễn Thị Lan',
    phone: '+84 912 345 678',
    address: 'Quận 3, TP.HCM',
  ),
  health: HealthProfilesModel(
    id: 'prototype',
    dateOfBirth: DateTime(1957, 5, 12),
    gender: 'FEMALE',
  ),
);
