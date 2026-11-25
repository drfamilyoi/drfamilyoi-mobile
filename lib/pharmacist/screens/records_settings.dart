// Group I — Payout information & records (UC 19 · 90 · 74 · 47) + settings (UC 49).
import 'package:flutter/material.dart';
export 'drug_lookup.dart' show P35DrugLookup;
import '../../features/consultation/consultation_api.dart';
import '../../features/consultation/consultation_workspace_navigation.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../mode_switch.dart' show confirmSignOutEverywhere;
import '../data/backend.dart';
import '../data/pharmacist_repo.dart';
import '../data/rules.dart';
import '../data/vietqr.dart';
import '../design.dart';
import '../../features/notifications/inbox_view.dart';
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
  bool _confirmed = false;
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
      final accounts = await PharmacistRepo.payoutAccounts();
      final verified = accounts.verified, pending = accounts.pending;
      final profile = await PharmacistRepo.profile();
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
          _error = e.message;
          _loading = false;
        });
      }
    }
  }

  bool get _canSubmit =>
      _input.complete &&
      payoutNameMatchesCertificate(_input.holder, _certificateName) &&
      _confirmed &&
      _pending == null;

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await PharmacistRepo.proposePayoutChange(_input,
          certificateName: _certificateName);
      if (!mounted) return;
      notify(context,
          'Đã gửi Admin xác minh. Tiền vẫn về tài khoản cũ tới khi duyệt.');
      back(context);
    } on PharmError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final verified = _verified;
    final pending = _pending;
    return PScreen(
      top: PharmTopBar(
        kicker: 'Payout info · UC 19',
        title: 'Thông tin nhận thanh toán',
        back: true,
        onBack: () => back(context),
      ),
      padding: const EdgeInsets.fromLTRB(T.pageH, 18, T.pageH, 16),
      body: gap(16, [
        if (_loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 28),
            child: Center(
                child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 1.8))),
          )
        else if (verified == null)
          const Panel.neutral(
              'Chưa có tài khoản nhận tiền nào được xác minh. Thông tin bạn gửi ở đây sẽ được Admin duyệt cùng hồ sơ hành nghề.')
        else
          Container(
            padding: const EdgeInsets.all(14),
            decoration:
                BoxDecoration(border: Border.all(color: T.primary), color: T.tint),
            child: Row(
              children: [
                const PhosphorIcon(PhosphorIconsDuotone.sealCheck,
                    size: 24, color: T.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      microLabel('Đang dùng để trả tiền',
                          color: T.deep, size: 9.5, track: 0.14),
                      const SizedBox(height: 3),
                      Text('${verified.bankName} ${verified.masked}',
                          style:
                              serif(15, weight: FontWeight.w600, color: T.deep)),
                      const SizedBox(height: 2),
                      Text('${verified.accountHolderName}${_verifiedOn(verified)}',
                          style: serif(11.5, color: T.deep)),
                    ],
                  ),
                ),
                if (verified.qrPayload case final qr?) ...[
                  const SizedBox(width: 10),
                  VietQrImage(qr, size: 64),
                ],
              ],
            ),
          ),
        if (pending == null && _rejected != null)
          Panel.alert(
              'Đề nghị đổi sang ${_rejected!.bankName} ${_rejected!.masked} '
              'bị từ chối: ${_rejected!.rejectionReason ?? 'Admin không ghi lý do'}. '
              'Tài khoản đang dùng giữ nguyên. Sửa lại và gửi đề nghị mới bên dưới.',
              icon: PhosphorIconsDuotone.warning),
        if (pending != null)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(border: Border.all(color: T.n400)),
            child: Row(
              children: [
                const PhosphorIcon(PhosphorIconsDuotone.hourglassMedium,
                    size: 22, color: T.n700),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      microLabel('Đang chờ Admin xác minh', size: 9.5, track: 0.14),
                      const SizedBox(height: 3),
                      Text('${pending.bankName} ${pending.masked}',
                          style: serif(14, weight: FontWeight.w600)),
                    ],
                  ),
                ),
              ],
            ),
          )
        else ...[
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHead('Đề nghị thay đổi'),
              const SizedBox(height: 4),
              PayoutFields(
                  value: _input,
                  certificateName: _certificateName,
                  onChanged: (v) => setState(() => _input = v)),
            ],
          ),
          Panel.alert('',
              icon: PhosphorIconsDuotone.warningCircle,
              child: RichText(
                text: TextSpan(
                  style: serif(12, height: 1.5, color: T.redDeepest),
                  children: [
                    const TextSpan(text: 'Thông tin mới '),
                    TextSpan(
                        text: 'chưa được xác minh',
                        style: serif(12,
                            weight: FontWeight.w600,
                            height: 1.5,
                            color: T.redDeepest)),
                    TextSpan(
                        text: ' và sẽ không dùng cho kỳ nào cho tới khi Admin '
                            'duyệt. Trong lúc chờ, tiền vẫn về tài khoản '
                            '${verified?.bankName ?? 'đã xác minh'} ở trên.'),
                  ],
                ),
              )),
          checkRow(
              'Tôi xác nhận tài khoản nhận tiền thuộc chính tôi và thông tin trên là đúng.',
              size: 12.5,
              value: _confirmed,
              onChanged: (v) => setState(() => _confirmed = v)),
        ],
      ]),
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ErrorNote(_error),
          if (pending != null)
            footnote(
                'Bạn đã có một đề nghị đang chờ duyệt. Admin phản hồi trong 2 ngày làm việc.')
          else
            Btn('Gửi Admin xác minh',
                size: 14, busy: _busy, enabled: _canSubmit, onTap: _submit),
        ],
      ),
    );
  }

  static String _verifiedOn(PayoutAccount a) {
    final at = a.verifiedAt;
    if (at == null) return '';
    final d = at.toLocal();
    return ' · Admin xác minh ${d.day.toString().padLeft(2, '0')}.'
        '${d.month.toString().padLeft(2, '0')}.${d.year}';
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

  Future<List<ConsultSession>> _read() async {
    final list = await (widget.load?.call() ?? ConsultationApi().mine('COMPLETED'));
    final sorted = [...list]..sort((a, b) =>
        (b.endedAt ?? b.acceptedAt ?? DateTime(0)).compareTo(a.endedAt ?? a.acceptedAt ?? DateTime(0)));
    return sorted;
  }

  Future<void> _refresh() async {
    final next = _read();
    setState(() => _future = next);
    await next.catchError((_) => const <ConsultSession>[]);
  }

  static String _when(DateTime? at) {
    if (at == null) return '';
    final d = at.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)}/${d.year} · ${two(d.hour)}:${two(d.minute)}';
  }

  static String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    return parts.length == 1 ? parts.first[0].toUpperCase() : (parts[parts.length - 2][0] + parts.last[0]).toUpperCase();
  }

  Widget _row(ConsultSession s) => GestureDetector(
        key: ValueKey('p34-${s.id}'),
        onTap: () => openPharmacistWorkspace(Navigator.of(context), s.id, routes: pharmacistWorkspaceRoutes),
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300))),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Avatar(_initials(s.patientName), url: s.patientAvatarUrl, size: 38, fill: T.n200, border: null, text: T.n800),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(s.patientName, overflow: TextOverflow.ellipsis, style: serif(14.5, weight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(s.topic, maxLines: 2, overflow: TextOverflow.ellipsis, style: serif(12.5, color: T.n800)),
                const SizedBox(height: 2),
                Text([_when(s.endedAt ?? s.acceptedAt), if (s.rating != null) '${s.rating}★'].join(' · '),
                    style: serif(11.5, color: T.n700)),
              ]),
            ),
            const Padding(
              padding: EdgeInsets.only(top: 10, left: 8),
              child: PhosphorIcon(PhosphorIconsDuotone.chatCircleText, size: 18, color: T.primary),
            ),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) => PScreen(
        bottom: ModalRoute.of(context)?.settings.arguments == ConsultHistoryOrigin.profile
            ? null
            : const PharmTabBar(active: 'p17'),
        onRefresh: _refresh,
        top: PharmTopBar(kicker: 'Lịch sử', title: 'Lịch sử tư vấn', back: true, onBack: () => back(context)),
        body: FutureBuilder<List<ConsultSession>>(
          future: _future,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Padding(
                  padding: EdgeInsets.only(top: 24), child: LinearProgressIndicator(color: T.primary));
            }
            if (snap.hasError) {
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('Chưa tải được lịch sử tư vấn.', style: serif(14, color: T.n700)),
                const SizedBox(height: 10),
                Btn.outline('Thử lại', onTap: _refresh),
              ]);
            }
            final items = snap.data!;
            if (items.isEmpty) {
              return Text('Chưa có phiên tư vấn nào đã kết thúc.', style: serif(14, color: T.n700));
            }
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              microLabel('${items.length} phiên gần nhất', color: T.n700, size: 10, track: 0.14),
              const SizedBox(height: 6),
              for (final s in items) _row(s),
            ]);
          },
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
  bool? _acceptsFree;

  @override
  void initState() {
    super.initState();
    PharmacistRepo.acceptsFreeSessions().then((v) {
      if (mounted) setState(() => _acceptsFree = v);
    }, onError: (_) {});
  }

  Future<void> _setAcceptsFree(bool v) async {
    setState(() => _acceptsFree = v);
    try {
      await PharmacistRepo.setAcceptsFreeSessions(v);
    } catch (_) {
      if (!mounted) return;
      setState(() => _acceptsFree = !v);
      notify(context, 'Chưa lưu được. Vui lòng thử lại.', bad: true);
    }
  }

  @override
  void prefsToast(String message, {bool error = false}) => notify(context, message, bad: error);

  @override
  Widget build(BuildContext context) => PScreen(
        top: PharmTopBar(
          kicker: 'Settings · UC 49',
          title: 'Cài đặt & thông báo',
          back: true,
          onBack: () => back(context),
        ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_acceptsFree != null) ...[
              const SectionHead('Tư vấn'),
              ToggleRow('Nhận khách hàng mới',
                  rationale: 'Nhận các phiên tư vấn miễn phí để tiếp xúc nhiều khách hàng mới hơn.',
                  value: _acceptsFree!,
                  onChanged: _setAcceptsFree),
              const SizedBox(height: 16),
            ],
            // BR-54: consultation-state, payout and security notices cannot be
            // switched off; only the optional categories below them can.
            const SectionHead('Thông báo bắt buộc'),
            const ToggleRow('Thông báo hệ thống',
                rationale: 'Thông báo quan trọng từ DrFamilyOi', value: true, locked: true),
            const ToggleRow('Yêu cầu tư vấn tức thì',
                rationale: 'Trạng thái phiên tư vấn', value: true, locked: true),
            const ToggleRow('Yêu cầu và huỷ lịch hẹn',
                rationale: 'Trạng thái phiên tư vấn', value: true, locked: true),
            const ToggleRow('Nhắc vào ca theo lịch trực',
                rationale: 'Khi khung giờ đã cấu hình bắt đầu',
                value: true,
                locked: true),
            const ToggleRow('Thanh toán hằng tháng',
                rationale: 'Kỳ trả tiền và xác minh thông tin nhận tiền',
                value: true,
                locked: true),
            const ToggleRow('Bảo mật tài khoản',
                rationale: 'Đăng nhập lạ, đổi mật khẩu', value: true, locked: true),
            const SectionHead('Thông báo tuỳ chọn', top: 16),
            const ToggleRow('Đánh giá mới từ bệnh nhân',
                rationale: 'Gộp một lần mỗi ngày', value: true),
            const ToggleRow('Nhắc hoàn tất ghi chú tư vấn',
                rationale: 'Khi phiên kết thúc mà chưa có ghi chú', value: true),
            ToggleRow('Tin tức & khuyến mại nền tảng',
                rationale: 'Không liên quan tới phiên tư vấn', value: prefs.promotions,
                onChanged: (v) => setPrefs(prefs.copyWith(promotions: v))),
            const SectionHead('Bảo mật', top: 16),
            const ToggleRow('Yêu cầu sinh trắc học khi mở EMR',
                rationale: 'Bắt buộc theo chính sách dữ liệu y tế', value: true),
            KV('Thiết bị đang đăng nhập',
                Text('2 thiết bị', style: serif(14.5, color: T.n700)),
                size: 14.5, kColor: T.ink, pad: 12),
            NavRow('Đổi mật khẩu', onTap: () => go(context, 'p40')),
            NavRow('Tài khoản & bảo mật', onTap: () => go(context, 'p42')),
            const SectionHead('Hỗ trợ', top: 16),
            FutureBuilder<bool>(
              future: isClinicalReviewer(),
              builder: (context, snap) => snap.data == true
                  ? NavRow('Kiểm duyệt chuyên môn', onTap: () => go(context, 'p57'))
                  : const SizedBox.shrink(),
            ),
            NavRow('Khiếu nại & hỗ trợ', onTap: () => go(context, 'p43')),
            NavRow('Thông tin nhận thanh toán', onTap: () => go(context, 'p32')),
            NavRow('Cập nhật chứng chỉ hành nghề', onTap: () => go(context, 'p09')),
            NavRow('Điều khoản cộng tác & quyền riêng tư',
                icon: PhosphorIconsDuotone.arrowSquareOut,
                onTap: () => go(context, 'p41')),
            const SizedBox(height: 18),
            Btn('Đăng xuất',
                bg: Colors.transparent,
                fg: T.red,
                border: T.red,
                pad: 12,
                size: 13,
                caps: true,
                // Không chỉ pop khỏi chế độ dược sĩ: pop bỏ người dùng lại
                // đúng màn họ rời đi (thường là tab Hồ sơ) với dữ liệu mẫu cho
                // một người đã đăng xuất. signOutEverywhere() đưa Navigator
                // GỐC về s02.
                onTap: () => confirmSignOutEverywhere(context)),
            const SizedBox(height: 12),
            Center(
              child: microLabel('DrFamilyOi Dược sĩ · v1.0 · build 2026.08',
                  color: T.n600, size: 11, track: 0.1),
            ),
          ],
        ),
      );
}

// P55 · Hộp thư thông báo của dược sĩ (DFOI-361). Thân hộp thư tự cuộn nên không qua PScreen.
class P55Inbox extends StatelessWidget {
  const P55Inbox({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: T.ground,
        body: SafeArea(top: false, child: Column(children: [
          PharmTopBar(kicker: 'Inbox · DFOI-361', title: 'Thông báo', back: true, onBack: () => back(context)),
          Expanded(child: NotificationInboxBody.live(open: (i) => openPushData(i.data, fromInbox: true))),
        ])),
      );
}
