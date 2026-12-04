// Group I — Payout information & records (UC 19 · 90 · 74 · 47) + settings (UC 49).
import 'package:flutter/material.dart';
import '../../core/network/page_connection.dart';
export 'drug_lookup.dart' show P35DrugLookup;
import '../../features/consultation/consultation_api.dart';
import '../../features/consultation/consultation_names.dart';
import '../../features/consultation/consultation_workspace_navigation.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../mode_switch.dart' show confirmSignOutEverywhere;
import '../data/backend.dart';
import '../data/pharmacist_repo.dart';
import '../data/rules.dart';
import '../data/vietqr.dart';
import '../design.dart';
import '../../features/notifications/inbox_view.dart';
import '../../features/profile/profile_service.dart' show initials;
import '../../features/notifications/preferences.dart';
import '../../features/auth/push_notification_service.dart' show openPushData;
import 'clinical_review.dart';
import 'payout_fields.dart';

/// 32 · Thông tin nhận thanh toán — payout info (UC 19, BR-74).
/// A change stays unverified and unused until Admin approves it: bản đã xác
/// minh vẫn là bản dùng để trả tiền cho tới khi Admin duyệt bản mới.
class P32PayoutInfo extends StatefulWidget {
  const P32PayoutInfo({super.key});
  @override
  State<P32PayoutInfo> createState() => _P32PayoutInfoState();
}

class _P32PayoutInfoState extends State<P32PayoutInfo> {
  PayoutInput _input = const PayoutInput();
  PayoutAccount? _verified;
  PayoutAccount? _pending;
  PayoutAccount? _rejected;
  String _certificateName = '';
  bool _editing = false;
  bool _expandedQr = false;
  bool _confirmed = false;
  bool _loading = true;
  bool _busy = false;
  String? _loadError;
  String? _error;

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
      final accounts = await PharmacistRepo.payoutAccounts();
      final profile = await PharmacistRepo.profile();
      final verified = accounts.verified, pending = accounts.pending;
      if (!mounted) return;
      setState(() {
        _verified = verified;
        _pending = pending;
        _rejected = accounts.rejected;
        // BR-14 vẫn áp dụng cho thay đổi: đối chiếu tên trên CCHN đã thẩm
        // định, không phải tên hiển thị.
        _certificateName = profile.certificateName;
        _loading = false;
      });
    } on PharmError catch (e) {
      if (mounted) {
        setState(() {
          _loadError = e.message;
          _loading = false;
        });
      }
    }
  }

  bool get _canSubmit =>
      !_loading &&
      _input.complete &&
      payoutNameMatchesCertificate(_input.holder, _certificateName) &&
      _confirmed &&
      _pending == null;

  Future<void> _submit() async {
    if (_busy || !_canSubmit) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await PharmacistRepo.proposePayoutChange(
        _input,
        certificateName: _certificateName,
      );
      if (!mounted) return;
      setState(() {
        _input = const PayoutInput();
        _confirmed = false;
        _editing = false;
      });
      notify(context, 'Đã gửi yêu cầu thay đổi tài khoản.');
      await _load();
    } on PharmError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _accountQr(String payload) {
    final toggle = TextButton.icon(
      onPressed: () => setState(() => _expandedQr = !_expandedQr),
      icon: Icon(
        _expandedQr ? PhosphorIconsRegular.magnifyingGlassMinus : PhosphorIconsRegular.magnifyingGlassPlus,
        size: 18,
      ),
      label: Text(_expandedQr ? 'Thu nhỏ VietQR' : 'Phóng to VietQR'),
    );
    if (_expandedQr) {
      return LayoutBuilder(
        builder: (context, constraints) => Column(
          children: [
            VietQrImage(payload, size: (constraints.maxWidth * .8).clamp(0.0, 224.0).toDouble()),
            toggle,
          ],
        ),
      );
    }
    return Wrap(
      spacing: 12,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: ExcludeSemantics(child: VietQrImage(payload, size: 96)),
        ),
        toggle,
      ],
    );
  }

  Widget _activeAccount(PayoutAccount account) {
    final qr = account.qrPayload;
    return ShellCard(
      color: T.tint,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Tài khoản đang nhận tiền',
            style: serif(13, color: T.greenDeep, weight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Text(account.bankName, style: serif(18, weight: FontWeight.w700)),
          const SizedBox(height: 2),
          money(account.masked, size: 16, w: FontWeight.w600),
          const SizedBox(height: 4),
          Text(account.accountHolderName, style: serif(14, color: T.n700)),
          if (qr != null) ...[
            const SizedBox(height: 12),
            const Divider(height: 1, color: T.line),
            const SizedBox(height: 12),
            _accountQr(qr),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final verified = _verified;
    final pending = _pending;
    final rejected = _rejected;
    return PScreen(
      bg: T.shell,
      top: PharmTopBar(
        kicker: '',
        title: 'Thông tin nhận tiền',
        back: true,
        onBack: () => back(context),
      ),
      body: PharmTabContent(
        child: gap(16, [
          if (_loading)
            const LinearProgressIndicator(color: T.primary)
          else if (_loadError case final message?)
            ConnectionRetry(message: message, onRetry: _load)
          else ...[
            if (verified != null)
              _activeAccount(verified)
            else
              const Panel(
                'Chưa có tài khoản nhận thanh toán.',
                icon: PhosphorIconsRegular.bank,
              ),
            if (pending != null)
              ShellCard(
                color: T.ground,
                child: gap(6, [
                  const Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Pill.neutral('Đang chờ duyệt'),
                  ),
                  Text(
                    '${pending.bankName} ${pending.masked}',
                    style: serif(15, weight: FontWeight.w700),
                  ),
                  Text(
                    verified == null
                        ? 'Tài khoản sẽ dùng để nhận tiền sau khi được duyệt.'
                        : 'Các khoản thanh toán tiếp tục về tài khoản đang dùng cho đến khi yêu cầu được duyệt.',
                    style: serif(14, height: 1.5, color: T.n700),
                  ),
                ]),
              )
            else ...[
              if (rejected != null)
                Panel.alert(
                  'Yêu cầu cho ${rejected.bankName} ${rejected.masked} bị từ chối.'
                  '${rejected.rejectionReason?.trim().isNotEmpty == true ? '\n${rejected.rejectionReason}' : ''}',
                ),
              if (!_editing)
                Btn.outline(
                  verified == null
                      ? 'Thêm tài khoản'
                      : 'Đổi tài khoản nhận tiền',
                  icon: verified == null
                      ? PhosphorIconsRegular.plus
                      : PhosphorIconsRegular.pencilSimple,
                  onTap: () => setState(() => _editing = true),
                )
              else ...[
                SectionHead(
                  verified == null
                      ? 'Tài khoản mới'
                      : 'Đổi tài khoản nhận tiền',
                ),
                Text(
                  verified == null
                      ? 'Tài khoản sẽ dùng để nhận tiền sau khi được duyệt.'
                      : 'Bạn vẫn nhận tiền qua tài khoản hiện tại trong thời gian chờ duyệt.',
                  style: serif(14, height: 1.5, color: T.n700),
                ),
                AbsorbPointer(
                  absorbing: _busy,
                  child: PayoutFields(
                    value: _input,
                    certificateName: _certificateName,
                    onChanged: (value) => setState(() => _input = value),
                  ),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(
                    'Tôi xác nhận đây là tài khoản của tôi và thông tin đã nhập là chính xác.',
                    style: serif(14, height: 1.5),
                  ),
                  value: _confirmed,
                  onChanged: _busy
                      ? null
                      : (value) => setState(() => _confirmed = value ?? false),
                ),
                if (_error != null) ErrorNote(_error),
                Btn(
                  'Gửi yêu cầu',
                  busy: _busy,
                  enabled: _canSubmit,
                  onTap: _submit,
                ),
                TextButton(
                  onPressed: _busy
                      ? null
                      : () {
                          setState(() {
                            _editing = false;
                            _input = const PayoutInput();
                            _confirmed = false;
                            _error = null;
                          });
                        },
                  child: const Text('Hủy thay đổi'),
                ),
              ],
            ],
          ],
        ]),
      ),
    );
  }
}

enum ConsultHistoryOrigin { profile, queue }

/// 34 · Lịch sử tư vấn — phiên đã kết thúc của chính dược sĩ (UC 74). fix #3 (Huy 13/11): trước đây là màn mẫu;
/// giờ đọc 50 phiên COMPLETED gần nhất (`/api/v1/consultations/mine`), chạm một phiên mở lại chat của phiên đó ở chế
/// độ chỉ đọc (p19 — phiên COMPLETED không gửi được tin).
class P34ConsultHistory extends StatefulWidget {
  final Future<List<ConsultSession>> Function()? load;
  const P34ConsultHistory({super.key, this.load});
  @override
  State<P34ConsultHistory> createState() => _P34State();
}

class _P34State extends State<P34ConsultHistory> {
  late Future<List<ConsultSession>> _future = _read();
  String _filter = 'ALL'; // ALL | ACTIVE | COMPLETED

  static DateTime? _at(ConsultSession s) => (s.endedAt ?? s.acceptedAt)?.toLocal();

  Future<List<ConsultSession>> _read() async {
    final list = await (widget.load?.call() ?? _both());
    return [...list]..sort((a, b) => (_at(b) ?? DateTime(0)).compareTo(_at(a) ?? DateTime(0)));
  }

  /// Phiên đang mở và đã kết thúc (phản hồi 04/12: lọc theo trạng thái).
  static Future<List<ConsultSession>> _both() async {
    final api = ConsultationApi();
    final (active, done) = await (api.mine('ACTIVE'), api.mine('COMPLETED')).wait;
    return [...active, ...done];
  }

  Future<void> _refresh() async {
    final next = _read();
    setState(() => _future = next);
    await next.catchError((_) => const <ConsultSession>[]);
  }

  String _two(int n) => n.toString().padLeft(2, '0');
  String _when(DateTime d) => '${_two(d.day)}/${_two(d.month)}, ${_two(d.hour)}:${_two(d.minute)}';

  Widget _filters() => Wrap(
    spacing: 8,
    runSpacing: 4,
    children: [
      for (final (f, label) in const [('ALL', 'Tất cả'), ('ACTIVE', 'Đang tư vấn'), ('COMPLETED', 'Đã kết thúc')])
        ChoiceChip(
          key: ValueKey('p34-filter-$f'),
          label: Text(label),
          selected: _filter == f,
          selectedColor: T.primary,
          backgroundColor: T.shell,
          showCheckmark: false,
          shape: const StadiumBorder(),
          materialTapTargetSize: MaterialTapTargetSize.padded,
          side: BorderSide(color: _filter == f ? Colors.transparent : T.n200),
          labelStyle: serif(13, weight: FontWeight.w600, color: _filter == f ? T.shell : T.n700),
          onSelected: (on) {
            if (on) setState(() => _filter = f);
          },
        ),
    ],
  );

  /// Một mốc trên dòng thời gian: chấm (xanh = đang tư vấn) + đường nối, rồi thẻ phiên.
  Widget _timelineRow(ConsultSession session, {required bool first, required bool last}) {
    final active = session.active;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 20,
            child: Column(
              children: [
                Container(width: 2, height: 18, color: first ? Colors.transparent : T.n300),
                Container(
                  key: ValueKey('p34-timeline-dot-${session.id}'),
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    color: active ? T.primary : T.n400,
                    shape: BoxShape.circle,
                    border: Border.all(color: T.shell, width: 2),
                  ),
                ),
                Expanded(child: Container(width: 2, color: last ? Colors.transparent : T.n300)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(padding: const EdgeInsets.only(bottom: 10), child: _row(session)),
          ),
        ],
      ),
    );
  }

  Widget _row(ConsultSession session) {
    final name = session.patientName.trim();
    final topic = session.topic.trim();
    final date = _at(session);
    final rating = session.rating;
    return ShellCard(
      key: ValueKey('p34-${session.id}'),
      padding: EdgeInsets.zero,
      radius: 12,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => openPharmacistWorkspace(Navigator.of(context), session.id, routes: pharmacistWorkspaceRoutes),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ExcludeSemantics(child: Avatar(initials(name), url: session.patientAvatarUrl, size: 40)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(patientTitle(name), style: serif(15, weight: FontWeight.w700)),
                    if (topic.isNotEmpty && topic != name) ...[
                      const SizedBox(height: 4),
                      Text(topic, style: serif(14, height: 1.4)),
                    ],
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        session.active
                            ? const Pill('Đang tư vấn', bg: T.tint, fg: T.primary, size: 12)
                            : const Pill.neutral('Đã kết thúc'),
                        if (date != null) Text(_when(date), style: serif(12.5, color: T.n700)),
                        if (rating != null)
                          Text('$rating/5 sao', style: serif(12.5, color: T.n700, weight: FontWeight.w600)),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              const ExcludeSemantics(child: Icon(PhosphorIconsRegular.caretRight, size: 16, color: T.n700)),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _months(List<ConsultSession> items) {
    final groups = <String, List<ConsultSession>>{};
    for (final s in items) {
      final d = _at(s);
      groups.putIfAbsent(d == null ? 'Chưa rõ thời gian' : 'Tháng ${_two(d.month)}/${d.year}', () => []).add(s);
    }
    return [
      for (final MapEntry(key: month, value: rows) in groups.entries) ...[
        Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 8),
          child: Row(children: [
            Expanded(child: Semantics(header: true, child: Text(month, style: serif(15, weight: FontWeight.w700)))),
            Text('${rows.length} phiên', style: serif(13, color: T.n700)),
          ]),
        ),
        for (final (i, s) in rows.indexed) _timelineRow(s, first: i == 0, last: i == rows.length - 1),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) => PScreen(
    bottom: ModalRoute.of(context)?.settings.arguments == ConsultHistoryOrigin.profile
        ? null
        : const PharmTabBar(active: 'p17'),
    onRefresh: _refresh,
    top: PharmTopBar(kicker: '', title: 'Lịch sử tư vấn', back: true, onBack: () => back(context)),
    body: PharmTabContent(
      child: FutureBuilder<List<ConsultSession>>(
        future: _future,
        builder: (context, snap) {
          final all = snap.data;
          if (all == null && snap.connectionState != ConnectionState.done) {
            return const LinearProgressIndicator(color: T.primary);
          }
          if (snap.hasError) {
            return ConnectionRetry(message: 'Chưa tải được lịch sử tư vấn.', onRetry: _refresh);
          }
          final items = [
            for (final s in all ?? const <ConsultSession>[])
              if (_filter == 'ALL' || s.status == _filter) s,
          ];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _filters(),
              if (items.isEmpty) ...[
                const SizedBox(height: 12),
                Panel.neutral(switch (_filter) {
                  'ACTIVE' => 'Không có phiên nào đang tư vấn.',
                  'COMPLETED' => 'Chưa có phiên tư vấn nào đã kết thúc.',
                  _ => 'Chưa có phiên tư vấn nào.',
                }),
              ] else
                ..._months(items),
            ],
          );
        },
      ),
    ),
  );
}

/// 36 · Cài đặt & thông báo — settings (UC 49, BR-54). Tab **Tôi**.
class P36Settings extends StatefulWidget {
  const P36Settings({super.key});
  @override
  State<P36Settings> createState() => _P36SettingsState();
}

class _P36SettingsState extends State<P36Settings> with NotificationPrefsState<P36Settings> {
  late final _reviewer = isClinicalReviewer();
  bool _savingPreferences = false;
  bool? _acceptsFree;
  bool _savingFree = false;

  @override
  void initState() {
    super.initState();
    _loadFreeSetting();
  }

  Future<void> _loadFreeSetting() async {
    try {
      final value = await PharmacistRepo.acceptsFreeSessions();
      if (mounted) setState(() => _acceptsFree = value);
    } catch (_) {
      // Hide this setting when the profile flag could not be loaded.
    }
  }

  Future<void> _setAcceptsFree(bool value) async {
    if (_savingFree) return;
    setState(() {
      _savingFree = true;
      _acceptsFree = value;
    });
    try {
      await PharmacistRepo.setAcceptsFreeSessions(value);
    } catch (_) {
      if (!mounted) return;
      setState(() => _acceptsFree = !value);
      notify(context, 'Chưa lưu được. Vui lòng thử lại.', bad: true);
    } finally {
      if (mounted) setState(() => _savingFree = false);
    }
  }


  @override
  void prefsToast(String message, {bool error = false}) => notify(context, message, bad: error);

  Future<void> _setPromotions(bool enabled) async {
    setState(() => _savingPreferences = true);
    try {
      await setPrefs(prefs.copyWith(promotions: enabled));
    } finally {
      if (mounted) setState(() => _savingPreferences = false);
    }
  }

  @override
  Widget build(BuildContext context) => PScreen(
        bg: T.shell,
        top: PharmTopBar(
          kicker: '',
          title: 'Cài đặt & thông báo',
          back: true,
          onBack: () => back(context),
        ),
        body: PharmTabContent(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ShellCard(
                color: T.tint,
                radius: 16,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: PharmIllustratedContent(
                  art: ClinicalArt.pharmacistSettings,
                  size: 84,
                  child: PharmLinkRow(
                    icon: PhosphorIconsRegular.bell,
                    title: 'Hộp thư thông báo',
                    subtitle: 'Xem cập nhật về tư vấn, lịch hẹn và chi trả',
                    onTap: () => go(context, 'p55'),
                  ),
                ),
              ),
              if (_acceptsFree case final acceptsFree?)
                _section('Tư vấn', [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    activeThumbColor: T.shell,
                    activeTrackColor: T.primary,
                    title: Text('Nhận khách hàng mới',
                        style: serif(14, weight: FontWeight.w600)),
                    subtitle: Text('Nhận phiên tư vấn miễn phí qua tin nhắn và gọi thoại.',
                        style: serif(13, color: T.n700)),
                    value: acceptsFree,
                    onChanged: _savingFree ? null : _setAcceptsFree,
                  ),
                ]),
              _section('Thông báo', [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeThumbColor: T.shell,
                  activeTrackColor: T.primary,
                  title: Text('Tin tức & khuyến mại', style: serif(14, weight: FontWeight.w600)),
                  subtitle: Text('Chương trình và ưu đãi từ DrFamilyOi', style: serif(13, color: T.n700)),
                  value: prefs.promotions,
                  onChanged: _savingPreferences ? null : _setPromotions,
                ),
                _requiredNotices(),
              ]),
              _section('Bảo mật', [
                PharmLinkRow(
                  icon: PhosphorIconsRegular.shieldCheck,
                  title: 'Tài khoản & bảo mật',
                  subtitle: 'Phiên đăng nhập và thông tin bảo mật',
                  onTap: () => go(context, 'p42'),
                ),
                PharmLinkRow(
                  icon: PhosphorIconsRegular.lockKey,
                  title: 'Đổi mật khẩu',
                  onTap: () => go(context, 'p40'),
                ),
              ]),
              _section('Hành nghề & chi trả', [
                PharmLinkRow(
                  icon: PhosphorIconsRegular.bank,
                  title: 'Thông tin nhận thanh toán',
                  onTap: () => go(context, 'p32'),
                ),
                PharmLinkRow(
                  icon: PhosphorIconsRegular.certificate,
                  title: 'Cập nhật chứng chỉ hành nghề',
                  onTap: () => go(context, 'p09'),
                ),
              ]),
              _section('Hỗ trợ', [
                PharmLinkRow(
                  icon: PhosphorIconsRegular.headset,
                  title: 'Khiếu nại & hỗ trợ',
                  onTap: () => go(context, 'p43'),
                ),
                PharmLinkRow(
                  icon: PhosphorIconsRegular.fileText,
                  title: 'Điều khoản cộng tác & quyền riêng tư',
                  onTap: () => go(context, 'p41'),
                ),
              ]),
              FutureBuilder<bool>(
                future: _reviewer,
                builder: (context, snap) => snap.data == true
                    ? _section('Kiểm duyệt', [
                        PharmLinkRow(
                          icon: PhosphorIconsRegular.clipboardText,
                          title: 'Kiểm duyệt chuyên môn',
                          onTap: () => go(context, 'p57'),
                        ),
                      ])
                    : const SizedBox.shrink(),
              ),
              const SizedBox(height: 16),
              Btn.outline('Đăng xuất', color: T.red, onTap: () => confirmSignOutEverywhere(context)),
            ],
          ),
        ),
      );

  Widget _requiredNotices() => ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: 12),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        shape: const Border(),
        collapsedShape: const Border(),
        title: Text('Thông báo luôn bật', style: serif(14, weight: FontWeight.w600)),
        subtitle: Text('Tư vấn, lịch hẹn, ca trực, chi trả và bảo mật',
            style: serif(13, color: T.n700, height: 1.4)),
        children: [
          for (final notice in const [
            'Thông báo hệ thống',
            'Yêu cầu tư vấn tức thì',
            'Yêu cầu và huỷ lịch hẹn',
            'Nhắc vào ca theo lịch trực',
            'Thanh toán hằng tháng',
            'Bảo mật tài khoản',
          ])
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(notice, style: serif(13, color: T.n700)),
            ),
        ],
      );

  Widget _section(String title, List<Widget> rows) => Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHead(title),
            ShellCard(
              color: T.ground,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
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

// P55 · Hộp thư thông báo của dược sĩ. Thân hộp thư tự cuộn.
class P55Inbox extends StatelessWidget {
  const P55Inbox({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: T.ground,
        body: SafeArea(
          child: NotificationInboxBody.live(
            onBack: () => back(context),
            summaryArt: ClinicalArt.pharmacistInbox,
            open: (item) => openPushData(item.data, fromInbox: true),
          ),
        ),
      );
}
