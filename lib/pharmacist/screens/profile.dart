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
import '../data/rules.dart' show licenceIssuedFirst;
import '../data/session.dart';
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
        backgroundColor: T.ground,
        shape: const RoundedRectangleBorder(),
        builder: (sheet) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                child: Text(
                    'Tài khoản dược sĩ vẫn giữ nguyên. Quay lại chế độ dược sĩ bất cứ lúc nào trong Hồ sơ.',
                    style: serif(13.5, color: T.n700, height: 1.4)),
              ),
              // fix #3 (Option A): chính tài khoản này ở chế độ người dùng.
              ListTile(
                key: const ValueKey('p07-user-mode'),
                leading: PhosphorIcon(PhosphorIconsDuotone.arrowsLeftRight, color: T.primary),
                title: Text('Chuyển sang chế độ người dùng', style: serif(15, weight: FontWeight.w600)),
                subtitle: Text('Dùng chính tài khoản này', style: serif(12.5, color: T.n700)),
                onTap: () => Navigator.pop(sheet, 'self'),
              ),
              ListTile(
                leading: PhosphorIcon(PhosphorIconsDuotone.signIn, color: T.primary),
                title: Text('Đăng nhập tài khoản người dùng khác', style: serif(15)),
                onTap: () => Navigator.pop(sheet, 's02'),
              ),
              ListTile(
                leading: PhosphorIcon(PhosphorIconsDuotone.userPlus, color: T.primary),
                title: Text('Tạo tài khoản người dùng', style: serif(15)),
                onTap: () => Navigator.pop(sheet, 's05'),
              ),
            ],
          ),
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
            return gap(14, [
              Row(
                children: [
                  Avatar(currentSession.value.initials,
                      size: 80, url: currentSession.value.avatarUrl),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(p.fullName,
                            style:
                                serif(20, weight: FontWeight.w700, height: 1.3)),
                        const SizedBox(height: 2),
                        Text(
                            '${p.specialties.isEmpty ? 'Dược sĩ' : p.specialties.first}'
                            '${p.yearsExperience == null ? '' : ' · ${p.yearsExperience} năm'}',
                            style: serif(14, color: T.n700)),
                        const SizedBox(height: 4),
                        Semantics(button: true, label: 'Đánh giá của tôi', child: InkWell(
                          onTap: () async { await go(context, 'p27'); _reload(); },
                          child: Padding(padding: const EdgeInsets.symmetric(vertical: 10), child:
                          Row(
                          children: [
                            const Icon(PhosphorIconsFill.star,
                                size: 16, color: Color(0xFFF2C14E)),
                            const SizedBox(width: 4),
                            Text(p.ratingAvg.toStringAsFixed(1),
                                style: serif(14, weight: FontWeight.w700)),
                            Flexible(
                              child: Text(' · ${p.ratingCount} đánh giá',
                                  overflow: TextOverflow.ellipsis,
                                  style: serif(14, color: T.n700)),
                            ),
                          ],
                        )))),
                      ],
                    ),
                  ),
                ],
              ),
              cellGrid([
                statCell('Phiên tư vấn', '486'),
                statCell('Phiên tính tiền', '312', valueColor: T.primary),
                statCell('Đánh giá TB', p.ratingAvg.toStringAsFixed(1)),
              ]),
              Btn.outline('Chỉnh sửa hồ sơ công khai',
                  key: PharmacistSetup.of(context)?.anchor(PharmacistSetupStep.publicProfile),
                  onTap: () async {
                PharmacistSetup.of(context)?.tap(PharmacistSetupStep.publicProfile);
                await go(context, 'p08');
                _reload();
              }),
              const SectionHead('Hành nghề'),
              ShellCard(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: Column(
                  children: [
                    KV('Số CCHN', Text(p.licenceNumber, style: serif(15), textAlign: TextAlign.right)),
                    KV('Nhà thuốc',
                        Text(p.workplace.isEmpty ? '—' : p.workplace,
                            style: serif(15), textAlign: TextAlign.right)),
                    KV('Trạng thái', DutyBadge(p.onDuty)),
                    if (p.suspended)
                      KV('Tạm ngưng', const Pill.alert('Khoá tư vấn')),
                    // BR-59 · toggle nhị phân, chỉ ảnh hưởng tư vấn tức thì.
                    // BR-12 · đang tạm ngưng thì khoá, nhưng phần còn lại vẫn dùng được.
                    ToggleRow(
                      p.onDuty ? 'Trong ca' : 'Ngoài ca',
                      rationale: p.suspended
                          ? 'Tài khoản đang tạm ngưng — không nhận được ca mới.'
                          : 'Bệnh nhân chỉ gọi tức thì được khi bạn Trong ca.',
                      value: p.onDuty,
                      locked: p.suspended,
                      onChanged: _setDuty,
                      topRule: true,
                    ),
                  ],
                ),
              ),
              const SectionHead('Khác'),
              ShellCard(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                children: [
                  NavRow('Chứng chỉ & giấy phép', onTap: () => go(context, 'p09')),
                  NavRow('Khung giờ nhận đặt lịch',
                      onTap: () => go(context, 'p10')),
                  NavRow('Đánh giá của tôi', onTap: () async { await go(context, 'p27'); _reload(); }),
                  NavRow('Lịch sử tư vấn', onTap: () => go(context, 'p34', ConsultHistoryOrigin.profile)),
                  NavRow('Tra cứu dược thư', onTap: () => go(context, 'p35')),
                  NavRow('Thông tin nhận thanh toán',
                      onTap: () => go(context, 'p32')),
                  NavRow('Tài khoản & bảo mật', onTap: () => go(context, 'p42')),
                  NavRow('Khiếu nại & hỗ trợ', onTap: () => go(context, 'p43')),
                  NavRow('Cài đặt & thông báo', onTap: () => go(context, 'p36')),
                  NavRow(_switching ? 'Đang kiểm tra…' : 'Dùng tài khoản người dùng',
                      onTap: _useUserAccount),
                ],
              ),
              ),
              const SizedBox(height: 4),
              Btn.outline('Đăng xuất', color: T.red, onTap: () => confirmSignOutEverywhere(context)),
            ]);
          },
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
          kicker: 'Public profile · UC 18',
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
                        style: serif(23, weight: FontWeight.w700, color: T.deep),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Text(
              'Đây là những gì bệnh nhân thấy khi chọn dược sĩ. Tên và số CCHN lấy từ giấy tờ đã thẩm định — không sửa được.',
              style: serif(13, color: T.n700, height: 1.5)),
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
          const Panel('Phiên trả tiền: bạn nhận 70% sau phí nền tảng 30%. Phiên dùng lượt gói tính theo đơn giá lượt. Chuyển khoản tự động ngày 05 hằng tháng.'),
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
      title: const Text('Phí tư vấn'),
      content: TextField(
        controller: _fee,
        keyboardType: TextInputType.number,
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
    'CCHN': 'Chứng chỉ hành nghề (gia hạn)',
    'OTHER': 'Giấy tờ khác',
  };

  Future<void> _upload() async {
    final kind = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: T.ground,
      shape: const RoundedRectangleBorder(),
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final e in _kinds.entries)
              ListTile(
                leading: PhosphorIcon(_icon(e.key), color: T.primary),
                title: Text(e.value, style: serif(15)),
                onTap: () => Navigator.pop(sheet, e.key),
              ),
          ],
        ),
      ),
    );
    if (kind == null || !mounted) return;

    // DFOI-384: CCHN không có hạn, chỉ có ngày cấp (không ở tương lai). CME có hạn — thiếu hạn thì cảnh báo
    // "sắp hết hiệu lực" không bao giờ bật. Bỏ qua bộ chọn ngày (bấm Huỷ) thì lưu không ngày.
    DateTime? issuedOn, expiresOn;
    final now = DateTime.now();
    if (kind == 'CCHN') {
      issuedOn = await showDatePicker(
        context: context,
        helpText: 'Ngày cấp',
        initialDate: now,
        firstDate: licenceIssuedFirst,
        lastDate: now,
      );
      if (!mounted) return;
    } else if (kind == 'CME') {
      expiresOn = await showDatePicker(
        context: context,
        helpText: 'Hiệu lực đến',
        initialDate: DateTime(now.year + 2, now.month, now.day),
        firstDate: now,
        lastDate: DateTime(now.year + 10),
      );
      if (!mounted) return;
    }

    final doc = await askForDoc(context, title: _kinds[kind]);
    if (doc == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await PharmacistRepo.addCredential(
          kind: kind, title: _kinds[kind]!, file: doc, issuedOn: issuedOn, expiresOn: expiresOn);
      if (!mounted) return;
      notify(context, 'Đã tải lên. Admin sẽ xác minh trước khi hiển thị.');
      setState(() => _credentials = PharmacistRepo.credentials());
    } on PharmError catch (e) {
      if (mounted) notify(context, e.message, bad: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static dynamic _icon(String kind) => switch (kind) {
        'CCHN' => PhosphorIconsDuotone.fileText,
        'CME' => PhosphorIconsDuotone.certificate,
        'CCCD' => PhosphorIconsDuotone.identificationCard,
        _ => PhosphorIconsDuotone.file,
      };

  Widget _row(Credential c, {bool first = false}) {
    final alert = c.expiringSoon || c.expired;
    final meta = <String>[
      [c.reference, c.issuer].where((s) => s != null && s.isNotEmpty).join(' · '),
      if (c.expired)
        'Đã hết hiệu lực'
      else if (c.daysLeft != null && c.expiringSoon)
        'Hết hiệu lực sau ${c.daysLeft} ngày'
      else if (c.kind == 'CCHN' && c.issuedOn != null)
        'Cấp ngày ${c.issuedOn!.day.toString().padLeft(2, '0')}/${c.issuedOn!.month.toString().padLeft(2, '0')}/${c.issuedOn!.year}'
      else if (c.daysLeft != null)
        'Hiệu lực đến ${c.expiresOn!.month.toString().padLeft(2, '0')} · ${c.expiresOn!.year}',
    ].where((s) => s.isNotEmpty).toList();

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: BoxDecoration(
        border: Border(
          top: first ? const BorderSide(color: T.ink) : BorderSide.none,
          bottom: const BorderSide(color: T.n300),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 52,
            height: 66,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: alert ? T.redTint : T.tint,
              border: Border.all(color: alert ? T.red : T.primary),
            ),
            child: PhosphorIcon(_icon(c.kind),
                size: 20, color: alert ? T.red : T.primary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(c.title, style: serif(15, weight: FontWeight.w600)),
                for (final (i, m) in meta.indexed)
                  Padding(
                    padding: EdgeInsets.only(top: i == 0 ? 3 : 2),
                    child: Text(m,
                        style: serif(i == 0 ? 12 : 11.5,
                            color: i > 0 && alert ? T.redDeep : T.n700)),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          if (!c.verified)
            const Pill.neutral('Chờ duyệt')
          else if (c.expired)
            const Pill.alert('Hết hạn')
          else if (c.expiringSoon)
            const Pill.alert('Sắp hết')
          else
            const Pill('Hợp lệ'),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PScreen(
        top: PharmTopBar(
          kicker: 'Credentials · UC-PHAR-01/03',
          title: 'Chứng chỉ & giấy phép',
          back: true,
          onBack: () => back(context),
          trailing: 'Storage',
        ),
        padding: const EdgeInsets.fromLTRB(T.pageH, 18, T.pageH, 16),
        body: FutureBuilder<List<Credential>>(
          future: _credentials,
          builder: (context, snap) {
            if (!snap.hasData && (snap.hasError || PageConnection.of(context)?.offline == true)) {
              return ConnectionRetry(
                message: 'Chưa tải được chứng chỉ và giấy phép.',
                onRetry: () => setState(() => _credentials = PharmacistRepo.credentials()),
              );
            }
            final items = snap.data ?? const <Credential>[];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (snap.connectionState == ConnectionState.waiting)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 28),
                    child: Center(
                        child: SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 1.8))),
                  )
                else if (items.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 28),
                    child: Text(
                        'Chưa có giấy tờ nào. Tải CCHN lên để Admin thẩm định.',
                        textAlign: TextAlign.center,
                        style: serif(13, color: T.n700, height: 1.5)),
                  )
                else
                  for (final (i, c) in items.indexed) _row(c, first: i == 0),
                const SizedBox(height: 18),
                Panel.alert('',
                    icon: PhosphorIconsDuotone.warning,
                    child: RichText(
                      text: TextSpan(
                        style: serif(12, height: 1.5, color: T.redDeepest),
                        children: [
                          const TextSpan(
                              text: 'Nếu CME hết hiệu lực, tài khoản chuyển sang '),
                          TextSpan(
                              text: 'chỉ đọc',
                              style: serif(12,
                                  weight: FontWeight.w600,
                                  height: 1.5,
                                  color: T.redDeepest)),
                          const TextSpan(
                              text:
                                  ': bạn vẫn xem được ca cũ và các kỳ thanh toán, nhưng không nhận ca mới.'),
                        ],
                      ),
                    )),
                const SizedBox(height: 16),
                Btn.outline('Tải chứng chỉ mới',
                    icon: PhosphorIconsDuotone.uploadSimple,
                    busy: _busy,
                    onTap: _upload),
              ],
            );
          },
        ),
        footer: footnote(
            'Giấy tờ lưu ở bucket riêng tư, có nhật ký truy cập. Bệnh nhân chỉ thấy trạng thái "đã xác thực", không thấy ảnh gốc.'),
      );
}

/// 10 · Khung giờ nhận đặt lịch — daily consultation periods (UC 54).
/// BR-58: these periods are what produce bookable future slots.
class P10Availability extends StatefulWidget {
  const P10Availability({super.key});
  @override
  State<P10Availability> createState() => _P10AvailabilityState();
}

class _P10AvailabilityState extends State<P10Availability> {
  static const _labels = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];

  List<Period> _periods = [];
  int _day = DateTime.now().weekday;
  int _slotMinutes = 30;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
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
        _error = e.message;
        _loading = false;
      });
    }
  }

  List<Period> get _today =>
      _periods.where((p) => p.weekday == _day).toList()
        ..sort((a, b) => a.startsAt.compareTo(b.startsAt));

  int _countFor(int weekday) => _periods.where((p) => p.weekday == weekday).length;

  Future<void> _addPeriod() async {
    final start = await showTimePicker(
        context: context,
        initialTime: const TimeOfDay(hour: 8, minute: 0),
        helpText: 'Giờ bắt đầu');
    if (start == null || !mounted) return;
    final end = await showTimePicker(
        context: context,
        initialTime: TimeOfDay(hour: (start.hour + 4) % 24, minute: start.minute),
        helpText: 'Giờ kết thúc');
    if (end == null || !mounted) return;

    final period = Period(
        weekday: _day, startsAt: _hhmm(start), endsAt: _hhmm(end));
    if (!period.endsAfterStart) {
      notify(context, 'Giờ kết thúc phải sau giờ bắt đầu.', bad: true);
      return;
    }
    setState(() => _periods = [..._periods, period]);
  }

  static String _hhmm(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await PharmacistRepo.savePeriods(_periods, _slotMinutes);
      if (!mounted) return;
      notify(context, 'Đã lưu khung giờ nhận đặt lịch.');
      goRoot(context, 'p46');
    } on PharmError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _dayBlock(int count) => Container(
        height: 40,
        decoration: BoxDecoration(
          color: count >= 2 ? T.primary : (count == 1 ? T.tint2 : null),
          border: count == 0 ? Border.all(color: T.n300) : null,
        ),
      );

  Widget _legend(int kind, String label) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: kind == 2 ? T.primary : (kind == 1 ? T.tint2 : null),
                border: kind == 0 ? Border.all(color: T.n300) : null,
              )),
          const SizedBox(width: 5),
          Text(label, style: serif(11, color: T.n700)),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final today = _today;
    return PScreen(
      top: PharmTopBar(
        kicker: 'Availability · UC 54',
        title: 'Khung giờ nhận đặt lịch',
        back: true,
        onBack: () => back(context),
      ),
      padding: const EdgeInsets.fromLTRB(T.pageH, 18, T.pageH, 16),
      body: gap(16, [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            microLabel('Khung giờ trong tuần'),
            const SizedBox(height: 9),
            Row(
              children: [
                for (final (i, label) in _labels.indexed) ...[
                  if (i > 0) const SizedBox(width: 4),
                  Expanded(
                    child: GestureDetector(
                      onTap: () => setState(() => _day = i + 1),
                      behavior: HitTestBehavior.opaque,
                      child: Column(
                        children: [
                          Text(label,
                              style: serif(10,
                                  weight: _day == i + 1
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                  color: _day == i + 1 ? T.ink : T.n700)),
                          const SizedBox(height: 5),
                          Container(
                            decoration: BoxDecoration(
                              border: Border.all(
                                  color: _day == i + 1
                                      ? T.ink
                                      : Colors.transparent,
                                  width: 1.5),
                            ),
                            padding: const EdgeInsets.all(1.5),
                            child: _dayBlock(_countFor(i + 1)),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 9),
            Row(children: [
              _legend(2, '2 khung'),
              const SizedBox(width: 14),
              _legend(1, '1 khung'),
              const SizedBox(width: 14),
              _legend(0, 'Nghỉ'),
            ]),
          ],
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHead('Khung giờ · ${_labels[_day - 1]}',
                trailing: LinkBtn('+ Thêm', size: 12, onTap: _addPeriod)),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 22),
                child: Center(
                    child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 1.8))),
              )
            else if (today.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text('Ngày này đang để nghỉ — không nhận đặt lịch.',
                    style: serif(13, color: T.n700, height: 1.5)),
              )
            else
              for (final (i, p) in today.indexed)
                KV(
                    'Khung ${i + 1}',
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      money(p.label, size: 14.5),
                      const SizedBox(width: 10),
                      GestureDetector(
                        onTap: () => setState(() => _periods = [
                              for (final q in _periods)
                                if (!identical(q, p)) q
                            ]),
                        child: const PhosphorIcon(PhosphorIconsDuotone.trash,
                            size: 16, color: T.red),
                      ),
                    ]),
                    size: 14.5,
                    kColor: T.ink,
                    pad: 11),
            const SizedBox(height: 8),
            Text(
                'Mỗi khung phải có giờ bắt đầu và giờ kết thúc hợp lệ. Bệnh nhân chỉ đặt được lịch trong các khung này.',
                style: serif(11.5, color: T.n700, height: 1.5)),
          ],
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionHead('Độ dài mỗi lượt hẹn'),
            const SizedBox(height: 8),
            Row(children: [
              for (final (i, m) in const [20, 30, 45].indexed) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: _CountCell('$m phút',
                      selected: _slotMinutes == m,
                      onTap: () => setState(() => _slotMinutes = m)),
                ),
              ],
            ]),
            const SizedBox(height: 8),
            Text(
                today.isEmpty
                    ? 'Chọn một khung giờ để biết số slot mỗi ngày.'
                    : 'Khung ${today.first.label} sinh ra '
                        '${today.first.slots(_slotMinutes)} slot đặt lịch mỗi ngày.',
                style: serif(11.5, color: T.n700, height: 1.5)),
          ],
        ),
        const Panel(
            'Khi một khung giờ bắt đầu mà bạn đang Ngoài ca, hệ thống hỏi bạn có muốn vào ca không. Trạng thái không bao giờ tự đổi.'),
      ]),
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ErrorNote(_error),
          Btn('Lưu khung giờ', busy: _busy, enabled: !_loading, onTap: _save),
        ],
      ),
    );
  }
}

class _CountCell extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback? onTap;
  const _CountCell(this.label, {this.selected = false, this.onTap});
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 11),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? T.tint : null,
            border: Border.all(color: selected ? T.primary : T.n300),
            borderRadius: BorderRadius.circular(2),
          ),
          child: Text(label,
              style: serif(14,
                  weight: selected ? FontWeight.w600 : FontWeight.w400,
                  color: selected ? T.deep : T.n700)),
        ),
      );
}
