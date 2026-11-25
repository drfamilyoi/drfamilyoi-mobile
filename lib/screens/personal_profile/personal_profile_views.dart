import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../data/models/health_profiles_model.dart';
import '../../data/models/users_model.dart';
import '../../features/auth/auth_service.dart' show currentUser;
import '../../features/subscription/subscription_api.dart';
import '../../features/profile/profile_service.dart'
    show dmy, genderCodes, initials, profileLive, text;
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
  final Future<SubscriptionPackage?> Function()? plan; // chỉ test truyền vào

  const PersonalProfileView({super.key, this.controller, this.plan});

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
    masthead: const Masthead(
      kicker: '',
      title: 'Tôi',
      actions: [ClinicalIllustration(ClinicalArt.family, size: 44)],
    ),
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

  /// Gói đang dùng; null khi chưa đọc được (không chặn màn).
  late final Future<SubscriptionPackage?> _plan = _readPlan();
  Future<SubscriptionPackage?> _readPlan() async {
    if (widget.plan != null) return widget.plan!();
    if (!_live) return null;
    try {
      final api = SubscriptionApi();
      final results = await Future.wait([api.packages(), api.subscriptions()]);
      final packages = results[0] as List<SubscriptionPackage>;
      final active = activeSubscription(results[1] as List<Subscription>, packages, DateTime.now());
      final code = active?.package ?? 'FREE';
      return packages.where((p) => p.code == code).firstOrNull;
    } catch (_) {
      return null;
    }
  }

  Widget _group(List<Widget> rows) => ShellCard(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    child: Column(children: rows),
  );

  Widget _row(IconData icon, String title, VoidCallback onTap, {String? subtitle, bool last = false}) =>
      HairlineRow(
        leading: Icon(icon, size: 22, color: T.green),
        title: title,
        subtitle: subtitle,
        chevron: true,
        divider: !last,
        onTap: onTap,
      );

  Widget _profileBody(BuildContext context, PersonalProfileSnapshot snapshot) {
    final user = snapshot.user;
    return FutureBuilder<SubscriptionPackage?>(
      future: _plan,
      builder: (context, plan) {
        final package = plan.data;
        final planName = package == null ? null : 'Gói ${package.name}';
        final free = package?.code == 'FREE';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () => go(context, 's08'),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    _ProfileAvatar(name: user.fullName, url: user.avatarUrl, size: 80),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(user.fullName, style: serif(20, weight: FontWeight.w600, height: 26 / 20)),
                          if (planName != null) Text(planName, style: serif(16, color: T.n700, height: 1.4)),
                          Text('Hồ sơ cá nhân của bạn', style: serif(14, color: T.n700, height: 1.4)),
                        ],
                      ),
                    ),
                    const Icon(PhosphorIconsRegular.caretRight, size: 20, color: T.n700),
                  ],
                ),
              ),
            ),
            if (free) ...[
              const SizedBox(height: 16),
              Panel(
                child: HairlineRow(
                  leading: const Icon(PhosphorIconsRegular.usersThree, size: 24, color: T.green),
                  title: 'Cùng chăm sóc cả nhà',
                  subtitle: 'Gói Gia đình cho thêm nhóm và thêm người trong mỗi nhóm.',
                  chevron: true,
                  divider: false,
                  onTap: () => go(context, 's38', {'package': 'FAMILY'}),
                ),
              ),
            ],
            const SizedBox(height: 16),
            _group([
              _row(PhosphorIconsRegular.heartbeat, 'Hồ sơ sức khoẻ', () => go(context, 's09'),
                  subtitle: 'Dị ứng, bệnh nền và chỉ số'),
              _row(PhosphorIconsRegular.chartLineUp, 'Chỉ số sức khoẻ', () => go(context, 's40'),
                  subtitle: 'Huyết áp, đường huyết'),
              _row(PhosphorIconsRegular.clockCounterClockwise, 'Nhật ký uống thuốc', () => go(context, 's49'),
                  subtitle: 'Liều đã uống, uống trễ, bỏ lỡ'),
              _row(PhosphorIconsRegular.chatCircleText, 'Trò chuyện với trợ lý AI', () => go(context, 's50'), last: true),
            ]),
            const SizedBox(height: 16),
            _group([
              _row(PhosphorIconsRegular.calendarCheck, 'Lịch hẹn & tư vấn của tôi', () => go(context, 's51')),
              _row(PhosphorIconsRegular.receipt, 'Lịch sử thanh toán tư vấn', () => go(context, 's54')),
              _row(PhosphorIconsRegular.package, 'Đơn thuốc của tôi', () => go(context, 's66')),
              _row(PhosphorIconsRegular.creditCard, 'Gói & thanh toán', () => go(context, 's39'),
                  subtitle: planName == null ? null : '$planName đang sử dụng'),
              _row(PhosphorIconsRegular.gearSix, 'Cài đặt', () => go(context, 's44'), last: true),
            ]),
            const SizedBox(height: 16),
            _group([
              ValueListenableBuilder<PharmSession>(
                valueListenable: currentSession,
                builder: (context, session, _) {
                  final entry = pharmacistEntryFor(session.stage);
                  return _row(PhosphorIconsRegular.firstAidKit, entry.title,
                      () => openPharmacistModeFromUser(context, entry.route),
                      subtitle: entry.subtitle);
                },
              ),
              _row(PhosphorIconsRegular.signOut, 'Đăng xuất',
                  () => confirmSignOutEverywhere(context, message: 'Đã đăng xuất.'),
                  last: true),
            ]),
            const SizedBox(height: 20),
            Center(
              child: Text('DrFamilyOi · Chăm sóc từ những điều nhỏ',
                  style: serif(14, color: T.n700)),
            ),
          ],
        );
      },
    );
  }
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
      kicker: '',
      title: 'Chỉnh sửa hồ sơ',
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
        crossAxisAlignment: CrossAxisAlignment.stretch,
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
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: T.shell,
                          shape: BoxShape.circle,
                          border: Border.all(color: T.green, width: 2),
                        ),
                        child: _ProfileAvatar(
                          name: snapshot.user.fullName,
                          url: snapshot.user.avatarUrl,
                          size: 96,
                        ),
                      ),
                      Positioned(
                        right: -2,
                        bottom: -2,
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: T.green,
                            shape: BoxShape.circle,
                            border: Border.all(color: T.shell, width: 2),
                          ),
                          child: const Icon(PhosphorIconsRegular.camera, size: 18, color: T.shell),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _controller.uploading ? 'Đang tải ảnh lên…' : 'Chạm để đổi ảnh đại diện',
                    style: serif(14, color: T.n700),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          ShellCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                const Icon(PhosphorIconsRegular.identificationCard, size: 22, color: T.green),
                const SizedBox(width: 8),
                Expanded(child: Text('Thông tin cá nhân', style: serif(18, weight: FontWeight.w600))),
              ]),
              const SizedBox(height: 16),
              UnderlineField(
                'Họ và tên',
                'Nguyễn Thị Lan',
                focused: true,
                controller: _name,
              ),
              const SizedBox(height: 16),
              // DFOI-353: Đổi số điện thoại qua S61 → S60; quay về thì tải lại hồ sơ.
              GestureDetector(
                onTap: () => Navigator.of(context)
                    .pushNamed('s61', arguments: text(snapshot.user.phone) == null ? 'add' : null)
                    .then((_) {
                  if (_live && mounted) _controller.load(quiet: true);
                }),
                behavior: HitTestBehavior.opaque,
                child: UnderlineField(
                  'Số điện thoại',
                  text(snapshot.user.phone) ?? 'Chưa cập nhật',
                  suffix: Text('Đổi số',
                      style: serif(15, weight: FontWeight.w600, decoration: TextDecoration.underline)),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Thay đổi số điện thoại qua xác thực OTP.',
                style: serif(14, color: T.n700, height: 1.4),
              ),
              const SizedBox(height: 16),
              UnderlineField('Địa chỉ', 'Quận 3, TP.HCM', controller: _address),
              const SizedBox(height: 16),
              GestureDetector(
                key: const Key('profile-birthday-picker'),
                onTap: _pickBirthday,
                child: UnderlineField(
                  'Ngày sinh',
                  dmy(_birthday),
                  suffix: const Icon(PhosphorIconsRegular.calendarBlank, size: 20, color: T.n700),
                ),
              ),
              const SizedBox(height: 16),
              Text('Giới tính', style: serif(14, weight: FontWeight.w600)),
              const SizedBox(height: 8),
              Row(
                children: [
                  for (final (index, label) in ['Nam', 'Nữ', 'Khác'].indexed) ...[
                    if (index > 0) const SizedBox(width: 8),
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: _gender == index,
                        child: Material(
                          color: _gender == index ? T.green : T.n200,
                          shape: const StadiumBorder(),
                          child: InkWell(
                            customBorder: const StadiumBorder(),
                            onTap: () => setState(() => _gender = index),
                            child: SizedBox(
                              height: 48,
                              child: Center(
                                child: Text(label,
                                    style: serif(16,
                                        weight: FontWeight.w600, color: _gender == index ? T.shell : T.ink)),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ]),
          ),
          if (_controller.error != null) ...[
            const SizedBox(height: 16),
            Text(
              _controller.error!,
              key: const Key('profile-error'),
              style: serif(15, color: T.red, height: 1.45),
            ),
          ],
          const SizedBox(height: 24),
          PrimaryButton(
            _controller.saving ? 'Đang lưu…' : 'Lưu thay đổi',
            icon: PhosphorIconsRegular.floppyDisk,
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
          style: serif(16, color: T.red, height: 1.45),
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
