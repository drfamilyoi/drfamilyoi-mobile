// Group B — Profile, credentials & availability (UC 17, 18, 54).
// Đọc/ghi thật qua `pharmacist_profiles`, `pharmacist_credentials` và
// `availability_periods`; không có Supabase thì rơi về dữ liệu mẫu.
import 'package:flutter/material.dart';
import '../../core/network/page_connection.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../features/consultation/consultation_runtime.dart' show consultationWorkspaceApi;
import '../../features/profile/profile_service.dart' show uploadAvatarBytes;
import '../../mode_switch.dart' show confirmSignOutEverywhere, switchToUserMode;
import '../data/backend.dart';
import '../data/pharmacist_repo.dart';
import '../setup_tour.dart';
import '../data/picker.dart';
import '../data/rules.dart' show firstBadPeriod, licenceIssuedFirst;
import '../data/session.dart';
import '../../prototype/design.dart' show ClinicalChoiceRow, ClinicalChoiceSheet, ClinicalConfirmation, ClinicalGlyph;
import '../design.dart';
import '../tab_shell.dart';
import 'records_settings.dart' show ConsultHistoryOrigin;

/// 07 · Hồ sơ dược sĩ — professional profile (UC 17, 18). Tab **Tôi**.
/// DFOI-324 AC5: không chuyển sang tài khoản người dùng khi đang trong ca hoặc còn phiên tư vấn
/// mở — chuyển đi không được lặng lẽ kết thúc ca hay phiên. Trả câu báo, hoặc null nếu được.
Future<String?> userAccountBlocker({
  required Future<PharmProfile> Function() profile,
  required Future<int> Function() activeSessions,
}) async {
  try {
    if ((await profile()).onDuty) return 'Hãy ra ca trước khi chuyển sang tài khoản người dùng.';
    if (await activeSessions() > 0) {
      return 'Bạn còn phiên tư vấn chưa kết thúc. Kết thúc phiên trước khi chuyển tài khoản.';
    }
    return null;
  } catch (_) {
    return 'Không kiểm tra được ca trực và phiên tư vấn. Vui lòng thử lại.';
  }
}

class P07Profile extends StatefulWidget {
  final Future<PharmProfile> Function()? load;
  const P07Profile({super.key, this.load});
  @override
  State<P07Profile> createState() => _P07ProfileState();
}

class _P07ProfileState extends State<P07Profile>
    with PharmacistTabRefresh<P07Profile> {
  late Future<PharmProfile> _profile;
  PharmProfile? _cached;
  int _read = 0;
  Future<PharmProfile> _load() => (widget.load ?? PharmacistRepo.profile)();
  Object _signature(PharmProfile p) => (p.fullName, p.specialties.join('|'),
      p.yearsExperience, p.ratingAvg, p.ratingCount, p.licenceNumber,
      p.workplace, p.onDuty, p.suspended);

  @override
  Future<void> refreshTab() async {
    final read = ++_read;
    try {
      final p = await _load();
      if (!mounted || read != _read) return;
      if (_cached != null && _signature(_cached!) == _signature(p)) return;
      setState(() {
        _cached = p;
        _profile = Future.value(p);
      });
    } catch (_) {
      // A failed refresh keeps the existing profile visible.
    }
  }

  @override
  void initState() {
    super.initState();
    _profile = _load();
  }

  Future<void> _reload() => refreshTab();

  bool _switching = false;

  /// DFOI-324: dùng app với một tài khoản người dùng KHÁC. Không đăng xuất trước: S02/S05 mở
  /// đè lên chế độ dược sĩ trên Navigator gốc, huỷ là quay lại đây với phiên còn nguyên; chỉ
  /// khi tài khoản kia vào được phiên thì chế độ dược sĩ mới bị gỡ (onAccountSwitched).
  /// Không biết chắc người này đã có tài khoản người dùng chưa, nên luôn cho chọn cả hai.
  Future<void> _useUserAccount() async {
    if (_switching) return;
    setState(() => _switching = true);
    try {
      final blocked = await userAccountBlocker(
        profile: PharmacistRepo.profile,
        activeSessions: () async => (await consultationWorkspaceApi.mine('ACTIVE')).length,
      );
      if (!mounted) return;
      if (blocked != null) {
        notify(context, blocked, bad: true);
        return;
      }
      final route = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (sheet) => ClinicalChoiceSheet(
          title: 'Dùng ứng dụng với vai trò người dùng',
          description: 'Bạn có thể quay lại chế độ dược sĩ từ Hồ sơ.',
          children: [
            ClinicalChoiceRow(
              key: const ValueKey('p07-user-mode'),
              icon: PhosphorIconsRegular.arrowsLeftRight,
              title: 'Chuyển sang chế độ người dùng',
              description: 'Dùng chính tài khoản này',
              onTap: () => Navigator.pop(sheet, 'self'),
            ),
            ClinicalChoiceRow(
              icon: PhosphorIconsRegular.signIn,
              title: 'Đăng nhập tài khoản người dùng khác',
              onTap: () => Navigator.pop(sheet, 's02'),
            ),
            ClinicalChoiceRow(
              icon: PhosphorIconsRegular.userPlus,
              title: 'Tạo tài khoản người dùng',
              onTap: () => Navigator.pop(sheet, 's05'),
            ),
          ],
        ),
      );
      if (route == null || !mounted) return;
      if (route == 'self') {
        await switchToUserMode(context, fullName: _cached?.fullName);
        return;
      }
      // Navigator gốc: S02/S05 thuộc app người dùng, mở đè lên chế độ dược sĩ.
      // Both get 'switch': S05's "Đăng nhập" link then opens S02 'switch', whose
      // back arrow returns here.
      Navigator.of(context, rootNavigator: true).pushNamed(route, arguments: 'switch');
    } finally {
      if (mounted) setState(() => _switching = false);
    }
  }

  Future<void> _setDuty(bool value) async {
    _read++;
    try {
      await PharmacistRepo.setDuty(value);
      _reload();
    } on PharmError catch (e) {
      if (mounted) notify(context, e.message, bad: true);
    }
  }

  @override
  Widget build(BuildContext context) => PScreen(
        bg: T.shell,
        onRefresh: refreshPage,
        top: const PharmTopBar(
            kicker: 'Profile · UC-PHAR-03', title: 'Hồ sơ dược sĩ'),
        bottom: const PharmTabBar(active: 'p07'),
        body: FutureBuilder<PharmProfile>(
          future: _profile,
          builder: (context, snap) {
            if (snap.connectionState == ConnectionState.done && snap.hasData) {
              _cached = snap.data;
            }
            final p = _cached ?? snap.data;
            if (p == null) {
              if (snap.hasError || PageConnection.of(context)?.offline == true) {
                return ConnectionRetry(
                  message: 'Chưa tải được hồ sơ dược sĩ.',
                  onRetry: () async {
                    setState(() => _profile = _load());
                    try { await _profile; } catch (_) { /* FutureBuilder shows the error. */ }
                  },
                );
              }
              return const Center(child: CircularProgressIndicator());
            }
            return _profileContent(p);
          },
        ),
      );

  Widget _profileContent(PharmProfile profile) {
    final session = currentSession.value;
    final specialty = profile.specialties.firstOrNull ?? 'Dược sĩ';
    final years = profile.yearsExperience;
    return PharmTabContent(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ShellCard(
            color: T.tint,
            radius: 16,
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PharmIllustratedContent(
                  art: ClinicalArt.pharmacistProfile,
                  size: 68,
                  child: Row(
                    children: [
                      ExcludeSemantics(
                        child: Avatar(session.initials, size: 56, url: session.avatarUrl),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(profile.fullName,
                                style: serif(21, weight: FontWeight.w700, height: 1.3)),
                            const SizedBox(height: 4),
                            Text(
                              [specialty, if (years != null) years == 0 ? 'Dưới 1 năm' : '$years năm kinh nghiệm'].join(' · '),
                              style: serif(13, color: T.n700, height: 1.4),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Btn.outline(
                  'Chỉnh sửa hồ sơ công khai',
                  icon: PhosphorIconsRegular.pencilSimple,
                  key: PharmacistSetup.of(context)?.anchor(PharmacistSetupStep.publicProfile),
                  onTap: () async {
                    PharmacistSetup.of(context)?.tap(PharmacistSetupStep.publicProfile);
                    await go(context, 'p08');
                    if (mounted) _reload();
                  },
                ),
              ],
            ),
          ),
          _profileSection('Hành nghề', [
            PharmLinkRow(
              icon: PhosphorIconsRegular.firstAidKit,
              title: 'Nhà thuốc',
              subtitle: profile.workplace.isEmpty ? 'Chưa cập nhật' : profile.workplace,
            ),
            PharmLinkRow(
              icon: PhosphorIconsRegular.certificate,
              title: 'Chứng chỉ & giấy phép',
              subtitle: profile.licenceNumber.isEmpty ? null : profile.licenceNumber,
              onTap: () => go(context, 'p09'),
            ),
            PharmLinkRow(
              icon: PhosphorIconsRegular.star,
              title: 'Đánh giá của tôi',
              subtitle: profile.ratingCount == 0
                  ? 'Chưa có đánh giá'
                  : '${profile.ratingAvg.toStringAsFixed(1)} · ${profile.ratingCount} đánh giá',
              onTap: () async {
                await go(context, 'p27');
                if (mounted) _reload();
              },
            ),
          ]),
          _profileSection('Công việc', [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              activeThumbColor: T.shell,
              activeTrackColor: T.primary,
              title: Text('Nhận tư vấn tức thì',
                  style: serif(14, weight: FontWeight.w600)),
              subtitle: Text(
                profile.suspended
                    ? 'Tài khoản đang tạm ngưng'
                    : profile.onDuty ? 'Trong ca' : 'Ngoài ca',
                style: serif(13, color: profile.suspended ? T.redDeep : T.n700),
              ),
              value: profile.onDuty,
              onChanged: profile.suspended ? null : _setDuty,
            ),
            PharmLinkRow(
              icon: PhosphorIconsRegular.calendarBlank,
              title: 'Khung giờ nhận đặt lịch',
              onTap: () => go(context, 'p10'),
            ),
            PharmLinkRow(
              icon: PhosphorIconsRegular.clockCounterClockwise,
              title: 'Lịch sử tư vấn',
              onTap: () => go(context, 'p34', ConsultHistoryOrigin.profile),
            ),
            PharmLinkRow(
              icon: PhosphorIconsRegular.bookOpen,
              title: 'Tra cứu dược thư',
              onTap: () => go(context, 'p35'),
            ),
            PharmLinkRow(
              icon: PhosphorIconsRegular.bank,
              title: 'Thông tin nhận thanh toán',
              onTap: () => go(context, 'p32'),
            ),
          ]),
          _profileSection('Tài khoản', [
            PharmLinkRow(
              icon: PhosphorIconsRegular.shieldCheck,
              title: 'Tài khoản & bảo mật',
              onTap: () => go(context, 'p42'),
            ),
            PharmLinkRow(
              icon: PhosphorIconsRegular.bell,
              title: 'Cài đặt & thông báo',
              onTap: () => go(context, 'p36'),
            ),
            PharmLinkRow(
              icon: PhosphorIconsRegular.headset,
              title: 'Khiếu nại & hỗ trợ',
              onTap: () => go(context, 'p43'),
            ),
            PharmLinkRow(
              icon: PhosphorIconsRegular.arrowsLeftRight,
              title: _switching ? 'Đang kiểm tra…' : 'Dùng tài khoản người dùng',
              onTap: _switching ? null : _useUserAccount,
            ),
          ]),
          const SizedBox(height: 16),
          Btn.outline('Đăng xuất', color: T.red, onTap: () => confirmSignOutEverywhere(context)),
        ],
      ),
    );
  }

  Widget _profileSection(String title, List<Widget> rows) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHead(title),
        ShellCard(
          color: T.ground,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            children: [
              for (final (index, row) in rows.indexed) ...[
                if (index > 0) const Divider(height: 1, color: T.n200),
                row,
              ],
            ],
          ),
        ),
      ],
    ),
  );
}

/// 08 · Hồ sơ công khai — the patient-facing view (UC 17, 18).
/// Dược sĩ tự đặt phí tư vấn. Tên và số CCHN lấy từ giấy tờ đã thẩm định.
class P08PublicProfile extends StatefulWidget {
  /// Chỉ test truyền vào.
  final Future<PharmProfile> Function()? load;
  const P08PublicProfile({super.key, this.load});
  @override
  State<P08PublicProfile> createState() => _P08PublicProfileState();
}

class _P08PublicProfileState extends State<P08PublicProfile> {
  final _bio = TextEditingController();
  final _languages = TextEditingController();
  Future<String?>? _pharmacyLogo;
  PharmProfile _profile = PharmProfile.sample;
  List<String> _specialties = [];
  bool _loading = true;
  bool _loaded = false; // chưa tải được thì không hiện số năm của hồ sơ mẫu
  bool _busy = false;
  int? _consultationFee;
  String? _error;

  static const _catalogue = [
    'Dược lâm sàng',
    'Tim mạch',
    'Nội tiết · ĐTĐ',
    'Nhi khoa',
    'Ung thư',
    'Sản phụ khoa',
    'Hô hấp',
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _bio.dispose();
    _languages.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final p = await (widget.load ?? PharmacistRepo.profile)();
      if (!mounted) return;
      setState(() {
        _profile = p;
        _consultationFee = p.consultationSetupComplete ? p.consultationFee : null;
        _loaded = true;
        _bio.text = p.bio;
        _languages.text = p.languages.join(' · ');
        final logoPath = p.pharmacyLogoPath;
        _pharmacyLogo = logoPath == null || !Backend.ready
            ? null
            : Backend.db.storage.from(Backend.docsBucket).createSignedUrl(logoPath, 300)
                .then<String?>((url) => url, onError: (Object _) => null);
        _specialties = [...p.specialties];
        _loading = false;
      });
    } on PharmError catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    }
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await PharmacistRepo.saveProfile(
        bio: _bio.text,
        specialties: _specialties,
        languages: _languages.text
            .split(RegExp(r'[·,]'))
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .toList(),
      );
      if (!mounted) return;
      notify(context, 'Đã lưu hồ sơ công khai.');
      back(context);
    } on PharmError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _changeAvatar() async {
    final doc = await askForDoc(context, title: 'Ảnh đại diện');
    if (doc == null || !mounted) return;
    final problem = doc.avatarProblem;
    if (problem != null) {
      notify(context, problem, bad: true);
      return;
    }
    setState(() => _busy = true);
    try {
      if (Backend.ready) {
        await guard(() => uploadAvatarBytes(doc.bytes, ext: doc.extension));
        // currentSession giữ avatarUrl — đọc lại để p07 và mọi Avatar khác đổi
        // theo. Ảnh đã lên rồi, nên đọc lại hỏng không phải lỗi của lần đổi ảnh:
        // lần mở app sau tự đọc đúng.
        try {
          await Auth.resolve();
        } catch (_) {}
      }
      if (mounted) notify(context, 'Đã đổi ảnh đại diện.');
    } on PharmError catch (e) {
      if (mounted) notify(context, e.message, bad: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editFee() async {
    final setup = PharmacistSetup.of(context);
    final finishing = setup?.step == PharmacistSetupStep.fee;
    if (finishing) setup!.tap(PharmacistSetupStep.fee);
    final price = await showDialog<int>(
      context: context,
      useRootNavigator: false,
      barrierDismissible: !finishing,
      builder: (_) => _ConsultationFeeDialog(initial: _consultationFee, finishSetup: finishing),
    );
    if (!mounted) return;
    if (finishing) setup!.finishEditing(saved: price != null);
    if (price != null) setState(() => _consultationFee = price);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: PharmacistSetup.of(context)?.step != PharmacistSetupStep.fee,
    child: PScreen(
        top: PharmTopBar(
          kicker: 'Public profile',
          title: 'Hồ sơ công khai',
          back: true,
          onBack: () => back(context),
        ),
        padding: const EdgeInsets.fromLTRB(T.pageH, 18, T.pageH, 16),
        body: gap(15, [
          KeyedSubtree(
            key: PharmacistSetup.of(context)?.anchor(PharmacistSetupStep.fee),
            child: Material(
              color: T.tint,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: T.n300),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: _loaded ? _editFee : null,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: Text(
                              'Phí tư vấn',
                              style: serif(14, weight: FontWeight.w600, color: T.n800),
                            ),
                          ),
                          if (_loaded)
                            Flexible(
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const SizedBox(width: 8),
                                  const Icon(
                                    PhosphorIconsRegular.pencilSimple,
                                    size: 16,
                                    color: T.primary,
                                  ),
                                  const SizedBox(width: 5),
                                  Flexible(
                                    child: Text(
                                      'Chỉnh sửa',
                                      textAlign: TextAlign.end,
                                      style: serif(13, weight: FontWeight.w600, color: T.primary),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text.rich(
                        TextSpan(
                          text: switch (_consultationFee) {
                            _ when _loading => 'Đang tải…',
                            _ when !_loaded => '—',
                            null => 'Chưa đặt giá',
                            0 => 'Miễn phí',
                            final int fee => vnd(fee).replaceFirst(' đ', '\u00a0₫'),
                          },
                          children: [
                            if ((_consultationFee ?? 0) > 0)
                              TextSpan(
                                text: ' / phiên',
                                style: serif(13, weight: FontWeight.w500, color: T.n700),
                              ),
                          ],
                        ),
                        textAlign: TextAlign.start,
                        style: serif(23, weight: FontWeight.w700, color: T.deep),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Center(
            child: GestureDetector(
              onTap: _busy ? null : _changeAvatar,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Avatar(currentSession.value.initials,
                      size: 84, url: currentSession.value.avatarUrl),
                  Positioned(
                    right: -4,
                    bottom: -4,
                    child: Container(
                      width: 30,
                      height: 30,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(
                          color: T.primary, shape: BoxShape.circle),
                      child: const PhosphorIcon(PhosphorIconsDuotone.camera,
                          size: 14, color: T.ground),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Field('Họ tên · đã xác thực', _profile.fullName,
              valueColor: T.n600,
              rule: T.n300,
              suffix: const PhosphorIcon(PhosphorIconsDuotone.lockSimple,
                  size: 16, color: T.n600)),
          Field.input('Giới thiệu ngắn',
              controller: _bio,
              hint: _loading ? 'Đang tải…' : 'Vài dòng về thế mạnh của bạn',
              maxLines: 4,
              size: 14.5,
              height: 1.5),
          if (_loaded) ...[
            const SectionHead('Nhà thuốc'),
            KV('Tên nhà thuốc', Text(_profile.workplace.isEmpty ? '—' : _profile.workplace)),
            KV('Địa chỉ', Text(_profile.pharmacyAddress ?? '—')),
            KV('Số điện thoại', Text(_profile.pharmacyPhone ?? '—')),
            KV('Số GPP', Text(_profile.pharmacyGppNumber ?? '—')),
            if (_pharmacyLogo case final logo?)
              FutureBuilder<String?>(
                future: logo,
                builder: (_, snapshot) => switch (snapshot.data) {
                  final String url => Align(alignment: Alignment.centerLeft, child: Image.network(url, height: 56,
                      errorBuilder: (_, _, _) => const Text('Không tải được logo'))),
                  null => const SizedBox.shrink(),
                },
              ),
            const Panel('Liên hệ quản trị viên để thay đổi thông tin nhà thuốc.'),
          ],
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            microLabel('Số năm kinh nghiệm', size: 9.5, track: 0.16),
            const SizedBox(height: 6),
            Text(
                _loading
                    ? 'Đang tải…'
                    : !_loaded
                        ? '—'
                        : _profile.yearsExperience == null
                            ? 'Chưa xác minh'
                            : '${_profile.yearsExperience} năm',
                key: const ValueKey('p08-years'), style: serif(15)),
            Text('Đã xác minh khi duyệt hồ sơ. Liên hệ Admin để cập nhật.', style: serif(12, color: T.n600)),
          ]),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              microLabel('Chuyên môn hiển thị', size: 9.5, track: 0.16),
              const SizedBox(height: 8),
              chips([
                for (final s in _catalogue)
                  Chip2(s,
                      selected: _specialties.contains(s),
                      onTap: () => setState(() => _specialties.contains(s)
                          ? _specialties.remove(s)
                          : _specialties.add(s))),
              ]),
            ],
          ),
          Field.input('Ngôn ngữ tư vấn',
              controller: _languages, hint: 'Tiếng Việt · English'),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              microLabel('Bệnh nhân thấy gì thêm', size: 9.5, track: 0.16),
              const SizedBox(height: 8),
              KV('Trạng thái trực', DutyBadge(_profile.onDuty),
                  size: 13.5, kColor: T.ink, pad: 10),
              KV(
                  'Đánh giá trung bình',
                  Text('${_profile.ratingAvg.toStringAsFixed(1)} · '
                      '${_profile.ratingCount} lượt', style: serif(13.5)),
                  size: 13.5,
                  kColor: T.ink,
                  pad: 10),
              KV('Khung giờ nhận đặt lịch',
                  Text('Theo lịch', style: serif(13.5, color: T.n700)),
                  size: 13.5,
                  kColor: T.ink,
                  pad: 10,
                  onTap: () => go(context, 'p10')),
            ],
          ),
          const Panel('Phiên trả phí: bạn nhận 70%, phí nền tảng 30%. Mỗi lượt gọi theo gói: 30.000₫. Phiên miễn phí không có thù lao. Chuyển khoản từ ngày 05 hằng tháng, sau khi kỳ được duyệt.'),
        ]),
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ErrorNote(_error),
            Btn('Lưu thay đổi', busy: _busy, enabled: !_loading, onTap: _save),
          ],
        ),
      ),
  );
}

class _ConsultationFeeDialog extends StatefulWidget {
  const _ConsultationFeeDialog({required this.initial, required this.finishSetup});
  final int? initial;
  final bool finishSetup;

  @override
  State<_ConsultationFeeDialog> createState() => _ConsultationFeeDialogState();
}

class _ConsultationFeeDialogState extends State<_ConsultationFeeDialog> {
  late final _fee = TextEditingController(text: widget.initial?.toString() ?? '');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _fee.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final fee = int.tryParse(_fee.text.trim());
    if (fee == null || fee < 0 || fee > 50000 || fee % 1000 != 0) {
      setState(() => _error = 'Nhập phí từ 0 đến 50.000 ₫, theo bước 1.000 ₫.');
      return;
    }
    setState(() { _saving = true; _error = null; });
    try {
      await PharmacistRepo.setConsultationFee(fee, finishSetup: widget.finishSetup);
      if (mounted) Navigator.pop(context, fee);
    } on PharmError catch (e) {
      if (mounted) setState(() { _saving = false; _error = e.message; });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !widget.finishSetup && !_saving,
    child: AlertDialog(
      scrollable: true,
      title: const Text('Phí tư vấn'),
      content: TextField(
        controller: _fee,
        keyboardType: TextInputType.number,
        textAlign: TextAlign.end,
        enabled: !_saving,
        decoration: InputDecoration(
          labelText: 'Phí mỗi phiên (₫)',
          helperText: '0 ₫ nghĩa là Miễn phí.',
          errorText: _error,
        ),
      ),
      actions: [
        if (!widget.finishSetup)
          TextButton(onPressed: _saving ? null : () => Navigator.pop(context), child: const Text('Huỷ')),
        FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Đang lưu…' : 'Lưu')),
      ],
    ),
  );
}

/// 09 · Chứng chỉ & giấy phép — credentials (Supabase Storage).
class P09Credentials extends StatefulWidget {
  const P09Credentials({super.key});
  @override
  State<P09Credentials> createState() => _P09CredentialsState();
}

class _P09CredentialsState extends State<P09Credentials> {
  late Future<List<Credential>> _credentials;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _credentials = PharmacistRepo.credentials();
  }

  static const _kinds = {
    'CME': 'Chứng nhận đào tạo liên tục (CME)',
    'CCHN': 'Chứng chỉ hành nghề',
    'OTHER': 'Giấy tờ khác',
  };

  Future<void> _upload() async {
    final kind = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheet) => ClinicalChoiceSheet(
        title: 'Chọn loại giấy tờ',
        children: [
          for (final entry in _kinds.entries)
            ClinicalChoiceRow(
              icon: PhosphorIconsRegular.fileText,
              title: entry.value,
              onTap: () => Navigator.pop(sheet, entry.key),
            ),
        ],
      ),
    );
    if (kind == null || !mounted) return;

    // DFOI-384: CCHN không có hạn, chỉ có ngày cấp (không ở tương lai). CME có hạn — thiếu hạn thì cảnh báo
    // "sắp hết hiệu lực" không bao giờ bật. Hủy bộ chọn ngày sẽ dừng tải lên.
    DateTime? issuedOn, expiresOn;
    final now = DateTime.now();
    if (kind == 'CCHN') {
      issuedOn = await showDatePicker(
        context: context,
        useRootNavigator: false,
        helpText: 'Ngày cấp',
        initialDate: now,
        firstDate: licenceIssuedFirst,
        lastDate: now,
      );
      if (!mounted || issuedOn == null) return;
    } else if (kind == 'CME') {
      expiresOn = await showDatePicker(
        context: context,
        useRootNavigator: false,
        helpText: 'Hiệu lực đến',
        initialDate: DateTime(now.year + 2, now.month, now.day),
        firstDate: now,
        lastDate: DateTime(now.year + 10),
      );
      if (!mounted || expiresOn == null) return;
    }

    final doc = await askForDoc(context, title: _kinds[kind]);
    if (doc == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await PharmacistRepo.addCredential(
        kind: kind,
        title: _kinds[kind]!,
        file: doc,
        issuedOn: issuedOn,
        expiresOn: expiresOn,
      );
      if (!mounted) return;
      notify(context, 'Đã tải lên. Admin sẽ xác minh trước khi hiển thị.');
      setState(() => _credentials = PharmacistRepo.credentials());
    } on PharmError catch (e) {
      if (mounted) notify(context, e.message, bad: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static IconData _icon(String kind) => switch (kind) {
    'CCHN' => PhosphorIconsRegular.fileText,
    'CME' => PhosphorIconsRegular.certificate,
    'CCCD' => PhosphorIconsRegular.identificationCard,
    _ => PhosphorIconsRegular.file,
  };

  static Pill _status(Credential credential) {
    if (!credential.verified) return const Pill.neutral('Chờ duyệt');
    if (credential.expired) return const Pill.alert('Hết hiệu lực');
    if (credential.expiringSoon) return const Pill.alert('Sắp hết hiệu lực');
    return const Pill('Đã xác thực');
  }

  Widget _row(Credential credential) {
    final formatDate = MaterialLocalizations.of(context).formatCompactDate;
    final alert = credential.verified && credential.expiringSoon;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: ClinicalGlyph(
              _icon(credential.kind),
              tint: alert ? T.redTint : T.tint,
              ink: alert ? T.redDeep : T.primary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  credential.title,
                  style: serif(15, weight: FontWeight.w700),
                ),
                for (final detail in [
                  credential.reference,
                  credential.issuer,
                  if (credential.issuedOn case final date?)
                    'Cấp ngày ${formatDate(date)}',
                  if (credential.kind != 'CCHN')
                    if (credential.expiresOn case final date?)
                      'Hiệu lực đến ${formatDate(date)}',
                ].nonNulls.where((text) => text.trim().isNotEmpty))
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      detail,
                      style: serif(13, height: 1.35, color: T.n700),
                    ),
                  ),
                const SizedBox(height: 8),
                _status(credential),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PScreen(
    bg: T.shell,
    top: PharmTopBar(
      kicker: '',
      title: 'Chứng chỉ & giấy phép',
      back: true,
      onBack: () => back(context),
    ),
    body: PharmTabContent(
      child: gap(16, [
        ShellCard(
          color: T.tint,
          child: PharmIllustratedContent(
            art: ClinicalArt.report,
            child: Text(
              'Bệnh nhân chỉ thấy trạng thái xác thực. Tệp gốc được lưu riêng tư.',
              style: serif(14, height: 1.5, weight: FontWeight.w600),
            ),
          ),
        ),
        Btn(
          'Tải giấy tờ lên',
          icon: PhosphorIconsRegular.uploadSimple,
          busy: _busy,
          onTap: _upload,
        ),
        const SectionHead('Giấy tờ của bạn'),
        FutureBuilder<List<Credential>>(
          future: _credentials,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const LinearProgressIndicator(color: T.primary);
            }
            if (!snapshot.hasData &&
                (snapshot.hasError ||
                    PageConnection.of(context)?.offline == true)) {
              return ConnectionRetry(
                message: 'Chưa tải được chứng chỉ và giấy phép.',
                onRetry: () =>
                    setState(() => _credentials = PharmacistRepo.credentials()),
              );
            }
            final items = snapshot.data ?? const <Credential>[];
            if (items.isEmpty) {
              return ShellCard(
                color: T.ground,
                child: Text(
                  'Chưa có giấy tờ nào.',
                  style: serif(14, color: T.n700),
                ),
              );
            }
            final cmeNeedsAttention = items.any(
              (item) =>
                  item.kind == 'CME' && item.verified && item.expiringSoon,
            );
            return gap(0, [
              if (cmeNeedsAttention)
                const Panel.alert(
                  'Hãy cập nhật CME để tiếp tục nhận ca mới. Khi CME hết hiệu lực, bạn vẫn xem được ca cũ và các kỳ thanh toán.',
                ),
              for (final (i, credential) in items.indexed) ...[
                if (i > 0) const Divider(height: 1, color: T.line),
                _row(credential),
              ],
            ]);
          },
        ),
      ]),
    ),
  );
}

/// 10 · Khung giờ nhận đặt lịch — daily consultation periods (UC 54).
/// BR-58: these periods are what produce bookable future slots.
class P10Availability extends StatefulWidget {
  const P10Availability({super.key});
  @override
  State<P10Availability> createState() => _P10AvailabilityState();
}

enum AvailabilityOrigin { onboarding }

class _P10AvailabilityState extends State<P10Availability> {
  static const _shortDays = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];
  static const _days = [
    'Thứ Hai',
    'Thứ Ba',
    'Thứ Tư',
    'Thứ Năm',
    'Thứ Sáu',
    'Thứ Bảy',
    'Chủ nhật',
  ];

  List<Period> _periods = [];
  int _day = DateTime.now().toUtc().add(const Duration(hours: 7)).weekday;
  int _slotMinutes = 30;
  bool _loading = true;
  bool _busy = false;
  bool _dirty = false;
  String? _loadError;
  String? _saveError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final periods = await PharmacistRepo.periods();
      final profile = await PharmacistRepo.profile();
      if (!mounted) return;
      setState(() {
        _periods = periods;
        _slotMinutes = profile.slotMinutes;
        _loading = false;
      });
    } on PharmError catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = e.message;
        _loading = false;
      });
    }
  }

  List<Period> get _selectedPeriods =>
      _periods.where((p) => p.weekday == _day).toList()
        ..sort((a, b) => a.startsAt.compareTo(b.startsAt));

  void _update(List<Period> periods, int minutes) {
    setState(() {
      _periods = periods;
      _slotMinutes = minutes;
      _dirty = true;
      _saveError = null;
    });
  }

  Future<void> _editPeriod([Period? existing]) async {
    final day = _day;
    final otherWindows = _selectedPeriods
        .where((period) => !identical(period, existing))
        .toList();
    final changed = await showDialog<Period>(
      context: context,
      useRootNavigator: false,
      builder: (_) => _AvailabilityWindowDialog(
        weekday: day,
        dayLabel: _days[day - 1],
        otherWindows: otherWindows,
        existing: existing,
      ),
    );
    if (changed == null || !mounted) return;
    _update([
      for (final period in _periods)
        if (!identical(period, existing)) period,
      changed,
    ], _slotMinutes);
  }

  Future<void> _save() async {
    if (_busy || _loading || _loadError != null || !_dirty) return;
    setState(() {
      _busy = true;
      _saveError = null;
    });
    try {
      await PharmacistRepo.savePeriods(_periods, _slotMinutes);
      if (!mounted) return;
      setState(() => _dirty = false);
      notify(context, 'Đã lưu khung giờ nhận đặt lịch.');
      if (ModalRoute.of(context)?.settings.arguments ==
          AvailabilityOrigin.onboarding) {
        goRoot(context, 'p46');
      }
    } on PharmError catch (e) {
      if (mounted) setState(() => _saveError = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _leave() async {
    if (_busy) return;
    if (!_dirty) {
      back(context);
      return;
    }
    final discard = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (_) => const ClinicalConfirmation(
        title: 'Bỏ thay đổi khung giờ?',
        message: 'Các thay đổi chưa lưu sẽ bị mất.',
        cancelLabel: 'Chỉnh tiếp',
        confirmLabel: 'Bỏ thay đổi',
        destructive: true,
      ),
    );
    if (discard == true && mounted) back(context);
  }

  Widget _week() => LayoutBuilder(
    builder: (context, constraints) {
      const spacing = 6.0;
      final textScale = MediaQuery.textScalerOf(context).scale(1);
      final columns = constraints.maxWidth >= 344 && textScale <= 1.3 ? 7 : 4;
      final width = (constraints.maxWidth - (columns - 1) * spacing) / columns;
      return Wrap(
        spacing: spacing,
        runSpacing: spacing,
        children: [
          for (final (i, label) in _shortDays.indexed)
            SizedBox(width: width, child: _dayButton(i, label)),
        ],
      );
    },
  );

  Widget _dayButton(int index, String label) {
    final day = index + 1;
    final selected = _day == day;
    final count = _periods.where((period) => period.weekday == day).length;
    final onTap = _busy ? null : () => setState(() => _day = day);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: BorderSide(color: selected ? T.primary : T.line),
    );
    return Semantics(
      button: true,
      selected: selected,
      enabled: !_busy,
      label: '${_days[index]}, ${count == 0 ? 'nghỉ' : '$count khung giờ'}',
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: selected ? T.tint : T.shell,
        shape: shape,
        child: InkWell(
          customBorder: shape,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 3),
            child: Column(
              children: [
                Text(
                  label,
                  style: serif(14, color: T.ink, weight: FontWeight.w700),
                ),
                const SizedBox(height: 3),
                Text(
                  count == 0 ? 'Nghỉ' : '$count',
                  style: serif(12, color: selected ? T.greenDeep : T.n700),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _periodRow(Period period) {
    final slots = period.slots(_slotMinutes);
    return Row(
      children: [
        Expanded(
          child: PharmLinkRow(
            icon: PhosphorIconsRegular.clock,
            title: period.label,
            subtitle: slots == 0
                ? 'Ngắn hơn thời lượng một lượt hẹn'
                : '$slots lượt có thể đặt',
            onTap: _busy ? null : () => _editPeriod(period),
          ),
        ),
        const SizedBox(width: 4),
        IconButton(
          tooltip: 'Xóa khung giờ ${period.label}',
          onPressed: _busy
              ? null
              : () => _update(
                  _periods.where((p) => !identical(p, period)).toList(),
                  _slotMinutes,
                ),
          icon: const Icon(
            PhosphorIconsRegular.trash,
            size: 20,
            color: T.redDeep,
          ),
        ),
      ],
    );
  }

  Widget _editor() {
    final today = _selectedPeriods;
    final slotCount = today.fold<int>(
      0,
      (total, period) => total + period.slots(_slotMinutes),
    );
    final durations = {20, 30, 45, _slotMinutes}.toList()..sort();
    return gap(16, [
      const SectionHead('Lịch lặp hằng tuần'),
      _week(),
      const Divider(height: 1, color: T.line),
      gap(8, [
        Text(_days[_day - 1], style: serif(18, weight: FontWeight.w700)),
        if (today.isEmpty)
          ShellCard(
            color: T.ground,
            child: Text(
              'Ngày này đang để nghỉ.',
              style: serif(14, color: T.n700),
            ),
          )
        else
          for (final (i, period) in today.indexed) ...[
            if (i > 0) const Divider(height: 1, color: T.line),
            _periodRow(period),
          ],
        Btn.outline(
          'Thêm khung giờ',
          icon: PhosphorIconsRegular.plus,
          onTap: _busy ? null : () => _editPeriod(),
        ),
      ]),
      const Divider(height: 1, color: T.line),
      gap(4, [
        const SectionHead('Thời lượng mỗi lượt hẹn'),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final minutes in durations)
              ChoiceChip(
                label: Text('$minutes phút'),
                selected: _slotMinutes == minutes,
                selectedColor: T.tint,
                backgroundColor: T.shell,
                side: BorderSide(
                  color: _slotMinutes == minutes ? T.primary : T.line,
                ),
                materialTapTargetSize: MaterialTapTargetSize.padded,
                visualDensity: VisualDensity.standard,
                onSelected: _busy
                    ? null
                    : (selected) {
                        if (selected && _slotMinutes != minutes) {
                          _update(_periods, minutes);
                        }
                      },
              ),
          ],
        ),
        Text(
          today.isEmpty
              ? 'Áp dụng cho tất cả các ngày.'
              : '${_days[_day - 1]} có $slotCount lượt có thể đặt theo khung giờ đã chọn.',
          style: serif(13, height: 1.4, color: T.n700),
        ),
      ]),
    ]);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_dirty && !_busy,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && (_dirty || _busy)) _leave();
    },
    child: PScreen(
      bg: T.shell,
      top: PharmTopBar(
        kicker: '',
        title: 'Khung giờ nhận đặt lịch',
        back: true,
        onBack: _leave,
      ),
      body: PharmTabContent(
        child: gap(16, [
          ShellCard(
            color: T.tint,
            child: PharmIllustratedContent(
              art: ClinicalArt.pharmacistAppointments,
              child: Text(
                'Bệnh nhân chỉ đặt được lịch trong các khung giờ bạn mở. Giờ hiển thị theo giờ Việt Nam.',
                style: serif(14, height: 1.5, weight: FontWeight.w600),
              ),
            ),
          ),
          if (_loading)
            const LinearProgressIndicator(color: T.primary)
          else if (_loadError case final message?)
            ConnectionRetry(message: message, onRetry: _load)
          else
            _editor(),
        ]),
      ),
      footer: _loading || _loadError != null
          ? null
          : PharmTabContent(
              child: gap(0, [
                ErrorNote(_saveError),
                Btn(
                  'Lưu khung giờ',
                  busy: _busy,
                  enabled: _dirty,
                  onTap: _save,
                ),
              ]),
            ),
    ),
  );
}

class _AvailabilityWindowDialog extends StatefulWidget {
  final int weekday;
  final String dayLabel;
  final List<Period> otherWindows;
  final Period? existing;

  const _AvailabilityWindowDialog({
    required this.weekday,
    required this.dayLabel,
    required this.otherWindows,
    this.existing,
  });

  @override
  State<_AvailabilityWindowDialog> createState() =>
      _AvailabilityWindowDialogState();
}

class _AvailabilityWindowDialogState extends State<_AvailabilityWindowDialog> {
  late TimeOfDay _start = _parse(widget.existing?.startsAt ?? '08:00');
  late TimeOfDay _end = _parse(widget.existing?.endsAt ?? '12:00');
  String? _error;

  static TimeOfDay _parse(String value) => TimeOfDay(
    hour: int.parse(value.substring(0, 2)),
    minute: int.parse(value.substring(3, 5)),
  );

  static String _format(TimeOfDay value) =>
      '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';

  Future<void> _pick({required bool start}) async {
    final value = await showTimePicker(
      context: context,
      useRootNavigator: false,
      initialTime: start ? _start : _end,
      helpText: start ? 'Giờ bắt đầu' : 'Giờ kết thúc',
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (value == null || !mounted) return;
    setState(() {
      if (start) {
        _start = value;
      } else {
        _end = value;
      }
      _error = null;
    });
  }

  void _apply() {
    final period = Period(
      id: widget.existing?.id,
      weekday: widget.weekday,
      startsAt: _format(_start),
      endsAt: _format(_end),
    );
    if (!period.endsAfterStart) {
      setState(() => _error = 'Giờ kết thúc phải sau giờ bắt đầu.');
      return;
    }
    for (final other in widget.otherWindows) {
      final bad = firstBadPeriod([
        (
          weekday: other.weekday,
          startsAt: period.startsAt,
          endsAt: period.endsAt,
        ),
        (
          weekday: other.weekday,
          startsAt: other.startsAt,
          endsAt: other.endsAt,
        ),
      ]);
      if (other.endsAfterStart && bad != null) {
        setState(() => _error = 'Trùng với khung ${other.label}.');
        return;
      }
    }
    Navigator.pop(context, period);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: T.shell,
    scrollable: true,
    title: Text(widget.existing == null ? 'Thêm khung giờ' : 'Sửa khung giờ'),
    content: SizedBox(
      width: 300,
      child: gap(4, [
        Text(widget.dayLabel, style: serif(14, color: T.n700)),
        PharmLinkRow(
          icon: PhosphorIconsRegular.clock,
          title: 'Giờ bắt đầu',
          subtitle: _format(_start),
          onTap: () => _pick(start: true),
        ),
        const Divider(height: 1, color: T.line),
        PharmLinkRow(
          icon: PhosphorIconsRegular.clock,
          title: 'Giờ kết thúc',
          subtitle: _format(_end),
          onTap: () => _pick(start: false),
        ),
        if (_error != null)
          Semantics(liveRegion: true, child: ErrorNote(_error)),
      ]),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Hủy'),
      ),
      FilledButton(onPressed: _apply, child: const Text('Áp dụng')),
    ],
  );
}
