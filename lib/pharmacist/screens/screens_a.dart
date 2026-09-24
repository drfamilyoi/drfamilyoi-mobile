// Group A — Registration & vetting (UC-PHAR-01, 02 · UC 07/06/08).
// DFOI-23 (nộp hồ sơ + tải giấy tờ) và DFOI-24 (đăng nhập) chạy thật ở đây:
// Supabase Auth cấp JWT, Storage giữ giấy tờ, trạng thái Chờ/Duyệt/Từ chối
// được phân giải ở tầng ứng dụng (`data/session.dart`).
import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../features/auth/auth_service.dart' as auth;
import '../data/backend.dart';
import '../data/notifications.dart';
import '../data/pharmacist_repo.dart';
import '../data/picker.dart';
import '../data/rules.dart';
import '../data/session.dart';
import '../design.dart';

/// 01 · Khởi động — splash while the practising-licence status is fetched.
class P01 extends StatefulWidget {
  const P01({super.key});
  @override
  State<P01> createState() => _P01State();
}

class _P01State extends State<P01> {
  @override
  void initState() {
    super.initState();
    // Không có Supabase thì giữ nguyên hành vi prototype: chạm để đi tiếp.
    if (Backend.ready) _resolve();
  }

  Future<void> _resolve() async {
    late final PharmSession session;
    try {
      session = await Auth.resolve();
    } on PharmError {
      session = PharmSession.guest;
    }
    if (!mounted) return;
    goRoot(context, session.stage.landingRoute);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: T.ink,
        body: GestureDetector(
          onTap: Backend.ready ? null : () => go(context, 'p02'),
          behavior: HitTestBehavior.opaque,
          child: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 34),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        microLabel('Pharmacist edition · Clinical console',
                            color: T.accent, size: 9.5, track: 0.2),
                        const SizedBox(height: 14),
                        RichText(
                          text: TextSpan(
                            style: serif(52,
                                weight: FontWeight.w600,
                                height: 0.94,
                                spacing: -1.56,
                                color: T.onInk),
                            children: [
                              const TextSpan(text: 'AN DƯỢC\n'),
                              TextSpan(
                                  text: 'DƯỢC SĨ',
                                  style: serif(52,
                                      weight: FontWeight.w600,
                                      height: 0.94,
                                      spacing: -1.56,
                                      color: T.accent)),
                            ],
                          ),
                        ),
                        const SizedBox(height: 22),
                        Container(height: 1, color: T.onInk30),
                        const SizedBox(height: 14),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 265),
                          child: Text(
                            'Nhận tư vấn tức thì và theo lịch hẹn, đọc EMR, ghi chú và theo dõi thanh toán — bản dành riêng cho dược sĩ hành nghề.',
                            style: serif(15, height: 1.5, color: T.onInk78),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(34, 0, 34, 46),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Icon(PhosphorIconsDuotone.circleNotch,
                              size: 15, color: T.accent),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text('Đang kiểm tra trạng thái hành nghề…',
                                style: serif(11.5, color: T.onInk70)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Container(
                        height: 2,
                        color: T.onInk22,
                        child: FractionallySizedBox(
                          alignment: Alignment.centerLeft,
                          widthFactor: 0.58,
                          child: Container(color: T.accent),
                        ),
                      ),
                      const SizedBox(height: 26),
                      microLabel(
                          Backend.ready
                              ? 'v1.0 · Đang kết nối máy chủ'
                              : 'v1.0 · Prototype · Chạm để tiếp tục',
                          color: T.onInk45,
                          size: 9.5,
                          track: 0.16),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

/// 02 · Đăng nhập dược sĩ — Supabase Auth + FCM token registration (DFOI-24).
class P02 extends StatefulWidget {
  const P02({super.key});
  @override
  State<P02> createState() => _P02State();
}

class _P02State extends State<P02> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _remember = true;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  bool get _canSubmit =>
      isValidEmail(_email.text) && _password.text.isNotEmpty;

  Future<void> _signIn() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final session =
          await Auth.signIn(email: normalizeEmail(_email.text), password: _password.text);
      // AC4 · token đẩy được đăng ký ngay sau khi đăng nhập.
      await Notifications.register();
      if (!mounted) return;
      _route(session);
    } on PharmError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signInWithGoogle() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final session = await Auth.signInWithGoogle();
      if (session == null || !mounted) return;
      // Lần đầu đăng nhập Google: email đã được Google chứng minh và Google
      // thay cho mật khẩu, nên nhập wizard ở bước hồ sơ (p51 → p41) — đúng
      // những bước luồng email đi sau p39 — thay vì nhảy thẳng vào p03.
      if (auth.supabaseReady && !await auth.hasCompletedSignUp()) {
        auth.draftFromGoogle();
        pharmSignupFlow = true;
        if (mounted) go(context, 'p51');
        return;
      }
      await Notifications.register();
      if (!mounted) return;
      _route(session);
    } on PharmError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// AC1/AC2/AC3 — Supabase xác thực xong rồi trạng thái ứng dụng mới quyết
  /// định đi đâu. Chờ duyệt và Tạm ngưng vẫn vào app, chỉ khác đích đến.
  void _route(PharmSession session) {
    switch (session.stage) {
      case PharmStage.pending:
        notify(context, 'Hồ sơ của bạn đang chờ Admin thẩm định.');
      case PharmStage.suspended:
        notify(context,
            'Tài khoản đang tạm ngưng — phần tư vấn bị khoá.', bad: true);
      case PharmStage.rejected:
        notify(context, 'Hồ sơ hành nghề đã bị từ chối.', bad: true);
      default:
        break;
    }
    goRoot(context, session.stage.landingRoute);
  }

  @override
  Widget build(BuildContext context) => PScreen(
        top: PharmTopBar(
            kicker: 'Authentication · UC-PHAR-02',
            title: 'Đăng nhập dược sĩ',
            back: true,
            onBack: () => back(context)),
        padding: const EdgeInsets.all(T.pageH),
        bottom: const HomePill(),
        body: gap(17, [
          Field.input('Email hành nghề',
              controller: _email,
              hint: 'khoa.tran@anduoc.vn',
              keyboardType: TextInputType.emailAddress,
              onChanged: (_) => setState(() {}),
              size: 17),
          Field.input('Mật khẩu',
              controller: _password,
              hint: '••••••••••',
              obscure: true,
              onChanged: (_) => setState(() {}),
              size: 17),
          Row(
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => _remember = !_remember),
                  behavior: HitTestBehavior.opaque,
                  child: Row(
                    children: [
                      Icon(
                          _remember
                              ? PhosphorIconsDuotone.checkSquare
                              : PhosphorIconsDuotone.square,
                          size: 17,
                          color: _remember ? T.primary : T.n500),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text('Giữ đăng nhập trên máy này',
                            style: serif(13, color: T.n800)),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              LinkBtn('Quên?', onTap: () => go(context, 'p37')),
            ],
          ),
          const ErrorNote(null),
          Btn('Đăng nhập',
              busy: _busy, enabled: _canSubmit, onTap: _signIn),
          // UC-08: not in the handoff, required by the UC doc.
          Btn('Đăng nhập với Google',
              bg: Colors.transparent,
              fg: T.ink,
              border: T.n400,
              pad: 12,
              size: 13.5,
              icon: PhosphorIconsDuotone.googleLogo,
              enabled: !_busy,
              onTap: _signInWithGoogle),
          ErrorNote(_error),
          const Panel(
            'Thiết bị này đã bật đăng nhập sinh trắc học. Phiên tư vấn yêu cầu xác thực lại sau 12 giờ.',
            icon: PhosphorIconsDuotone.fingerprint,
            iconColor: T.primary,
          ),
        ]),
        footer: Container(
          padding: const EdgeInsets.only(top: 14),
          decoration:
              const BoxDecoration(border: Border(top: BorderSide(color: T.n300))),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                  'Chưa có tài khoản dược sĩ? Bạn sẽ cần Chứng chỉ hành nghề (CCHN) để đăng ký.',
                  style: serif(13, color: T.n700, height: 1.4)),
              const SizedBox(height: 10),
              Btn.outline('Đăng ký & tải bằng cấp',
                  onTap: () => go(context, 'p50')),
            ],
          ),
        ),
      );
}

/// 03 · Thông tin hành nghề — pharmacist application step 1/4 (UC 16).
class P03 extends StatefulWidget {
  const P03({super.key});
  @override
  State<P03> createState() => _P03State();
}

class _P03State extends State<P03> {
  final _draft = ApplicationDraft.current;
  late final _name = TextEditingController(text: _draft.certificateName);
  late final _licence = TextEditingController(text: _draft.licenceNumber);
  late final _issuer = TextEditingController(text: _draft.licenceIssuer);
  late final _workplace = TextEditingController(text: _draft.workplace);
  late final _years = TextEditingController(
      text: _draft.yearsExperience == null ? '' : '${_draft.yearsExperience}');

  static const _allSpecialties = [
    'Dược lâm sàng',
    'Tim mạch · Nội tiết',
    'Nhi khoa',
    'Ung thư',
    'Sản phụ khoa',
  ];

  @override
  void dispose() {
    for (final c in [_name, _licence, _issuer, _workplace, _years]) {
      c.dispose();
    }
    super.dispose();
  }

  void _commit() {
    _draft
      ..certificateName = _name.text
      ..licenceNumber = _licence.text
      ..licenceIssuer = _issuer.text
      ..workplace = _workplace.text
      ..yearsExperience = int.tryParse(_years.text.replaceAll(RegExp(r'\D'), ''));
  }

  @override
  Widget build(BuildContext context) {
    final licenceTyped = _licence.text.trim().isNotEmpty;
    final licenceOk = isValidLicenceNumber(_licence.text);
    return PScreen(
      top: PharmTopBar(
        kicker: 'Registration · UC-PHAR-01',
        title: 'Thông tin hành nghề',
        back: true,
        onBack: () => back(context),
        trailing: 'Bước 1/4',
      ),
      padding: const EdgeInsets.fromLTRB(T.pageH, 18, T.pageH, 16),
      bottom: const HomePill(),
      body: gap(15, [
        steps(1, of: 4),
        Field.input('Họ và tên trên chứng chỉ',
            controller: _name,
            hint: 'Trần Minh Khoa',
            onChanged: (_) => setState(() {})),
        Field.input('Số CCHN',
            controller: _licence,
            hint: '04-1198/HCM-CCHN',
            onChanged: (_) => setState(() {}),
            error: licenceTyped && !licenceOk
                ? 'Định dạng chưa đúng, ví dụ 04-1198/HCM-CCHN.'
                : null,
            suffix: licenceOk
                ? const Icon(PhosphorIconsDuotone.sealCheck,
                    size: 17, color: T.primary)
                : null),
        Field.input('Nơi cấp · Năm cấp',
            controller: _issuer, hint: 'Sở Y tế TP.HCM · 2019'),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            microLabel('Chuyên môn', size: 9.5, track: 0.16),
            const SizedBox(height: 8),
            chips([
              for (final s in _allSpecialties)
                Chip2(s,
                    selected: _draft.specialties.contains(s),
                    onTap: () => setState(() {
                          _draft.specialties.contains(s)
                              ? _draft.specialties.remove(s)
                              : _draft.specialties.add(s);
                        })),
            ]),
            if (_draft.specialties.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 7),
                child: Text('Chọn ít nhất một chuyên môn.',
                    style: serif(11.5, color: T.n700)),
              ),
          ],
        ),
        Field.input('Nơi làm việc hiện tại',
            controller: _workplace, hint: 'Nhà thuốc Long Châu · Q.3'),
        Field.input('Số năm hành nghề',
            controller: _years,
            hint: '6',
            keyboardType: TextInputType.number),
      ]),
      footer: Btn('Tiếp tục · Tải giấy tờ',
          enabled: _name.text.trim().isNotEmpty &&
              licenceOk &&
              _draft.specialties.isNotEmpty,
          onTap: () {
            _commit();
            go(context, 'p04');
          }),
    );
  }
}

/// 04 · Tải bằng cấp & giấy tờ — step 2/4 (Supabase Storage, private bucket).
/// Tệp chỉ nằm trong bộ nhớ tới lúc nộp: BR-14 phải chặn được hồ sơ sai tên
/// **trước khi** bất kỳ byte nào chạm Storage.
class P04 extends StatefulWidget {
  const P04({super.key});
  @override
  State<P04> createState() => _P04State();
}

class _P04State extends State<P04> {
  final _draft = ApplicationDraft.current;

  Future<void> _pickOne(void Function(PickedDoc) assign, String title) async {
    final doc = await askForDoc(context, title: title);
    if (doc == null || !mounted) return;
    if (doc.tooLarge) {
      notify(context, '${doc.name} vượt quá 5 MB. Chụp lại nhỏ hơn.', bad: true);
      return;
    }
    setState(() => assign(doc));
  }

  Future<void> _pickIdDocuments() async {
    final docs = await pickDocs();
    if (!mounted || docs.isEmpty) return;
    final oversize = docs.where((d) => d.tooLarge).toList();
    if (oversize.isNotEmpty) {
      notify(context, '${oversize.first.name} vượt quá 5 MB.', bad: true);
      return;
    }
    setState(() => _draft.idDocuments = docs);
  }

  Widget _doc(IconData icon, String title, String sub,
          {required bool uploaded,
          Pill? status,
          bool first = false,
          Widget? titleWidget,
          VoidCallback? onTap}) =>
      GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 13),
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
                width: 58,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: uploaded ? T.tint : null,
                  border: Border.all(color: uploaded ? T.primary : T.n400),
                ),
                child:
                    Icon(icon, size: 18, color: uploaded ? T.primary : T.n600),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    titleWidget ??
                        Text(title, style: serif(14.5, weight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text(sub, style: serif(11.5, color: T.n700)),
                  ],
                ),
              ),
              if (status != null) ...[const SizedBox(width: 10), status],
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final cert = _draft.certificate;
    final ids = _draft.idDocuments;
    final portrait = _draft.portrait;
    final extras = _draft.extraCertificates;

    return PScreen(
      top: PharmTopBar(
        kicker: 'License upload · UC-PHAR-01',
        title: 'Tải bằng cấp & giấy tờ',
        back: true,
        onBack: () => back(context),
        trailing: 'Bước 2/4',
      ),
      padding: const EdgeInsets.fromLTRB(T.pageH, 18, T.pageH, 16),
      bottom: const HomePill(),
      body: gap(14, [
        steps(2, of: 4),
        body(
            'Ảnh chụp rõ, không loá, đủ 4 góc. Giấy tờ lưu trên Supabase Storage ở chế độ riêng tư và chỉ Admin thẩm định được xem.'),
        Column(children: [
          _doc(
              PhosphorIconsDuotone.fileText,
              'Chứng chỉ hành nghề (CCHN)',
              cert == null
                  ? 'Chạm để chụp hoặc chọn ảnh'
                  : '${cert.name} · ${cert.sizeLabel}',
              uploaded: cert != null,
              status: cert == null
                  ? const Pill.alert('Còn thiếu')
                  : const Pill('Đã chọn'),
              first: true,
              onTap: () => _pickOne((d) => _draft.certificate = d, 'Chứng chỉ hành nghề')),
          _doc(
              PhosphorIconsDuotone.identificationCard,
              'CCCD · hai mặt',
              ids.isEmpty
                  ? 'Chạm để chọn cả mặt trước và mặt sau'
                  : ids.map((d) => d.name).join(', '),
              uploaded: ids.isNotEmpty,
              status: ids.isEmpty
                  ? const Pill.alert('Còn thiếu')
                  : Pill('${ids.length} ảnh'),
              onTap: _pickIdDocuments),
          _doc(
              PhosphorIconsDuotone.camera,
              'Ảnh chân dung',
              portrait == null
                  ? 'Dùng làm avatar bệnh nhân nhìn thấy'
                  : '${portrait.name} · ${portrait.sizeLabel}',
              uploaded: portrait != null,
              status: portrait == null
                  ? const Pill.alert('Còn thiếu')
                  : const Pill('Đã chọn'),
              onTap: () => _pickOne((d) => _draft.portrait = d, 'Ảnh chân dung')),
          _doc(
              PhosphorIconsDuotone.certificate,
              '',
              extras.isEmpty
                  ? 'Tăng độ tin cậy trong hồ sơ công khai'
                  : '${extras.length} tệp đã chọn',
              uploaded: extras.isNotEmpty,
              status: extras.isEmpty ? null : Pill('${extras.length} tệp'),
              titleWidget: RichText(
                text: TextSpan(
                  text: 'Chứng chỉ chuyên môn ',
                  style: serif(14.5, weight: FontWeight.w600),
                  children: [
                    TextSpan(
                        text: '(không bắt buộc)',
                        style: serif(14.5, color: T.n700)),
                  ],
                ),
              ),
              onTap: () => _pickOne(
                  (d) => _draft.extraCertificates = [..._draft.extraCertificates, d],
                  'Chứng chỉ chuyên môn')),
        ]),
        Btn.outline(portrait == null ? 'Chụp ảnh chân dung' : 'Chụp lại ảnh chân dung',
            icon: PhosphorIconsDuotone.uploadSimple,
            onTap: () => _pickOne((d) => _draft.portrait = d, 'Ảnh chân dung')),
        // UC-05: consent is recorded at the point medical data starts flowing.
        checkRow(
          'Tôi đồng ý với Điều khoản cộng tác & Quyền riêng tư dữ liệu y tế (v2.1).',
          topRule: true,
          size: 12.5,
          value: _draft.termsAccepted,
          onChanged: (v) => setState(() => _draft.termsAccepted = v),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: LinkBtn('Đọc toàn văn điều khoản',
              size: 12, onTap: () => go(context, 'p41')),
        ),
      ]),
      footer: Btn('Tiếp tục · Thông tin nhận tiền',
          enabled: _draft.step2Complete, onTap: () => go(context, 'p44')),
    );
  }
}

/// 05 · Chờ thẩm định — pending review, step 4/4 (BR-14).
/// Admin verifies credentials AND payout information before granting the
/// Pharmacist actor; until then the account stays a plain User.
class P05 extends StatefulWidget {
  const P05({super.key});
  @override
  State<P05> createState() => _P05State();
}

class _P05State extends State<P05> {
  ApplicationStatus _status = ApplicationStatus.sample;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() => _busy = true);
    try {
      final status = await PharmacistRepo.applicationStatus();
      if (!mounted) return;
      setState(() => _status = status);
      if (status.isApproved) {
        await Auth.resolve();
        if (mounted) goRoot(context, 'p06');
      }
    } on PharmError catch (e) {
      if (mounted) notify(context, e.message, bad: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rejected = _status.isRejected;
    return PScreen(
      top: PharmTopBar(
        kicker: rejected ? 'Rejected · UC 16' : 'Pending review · UC 16',
        title: rejected ? 'Hồ sơ chưa được duyệt' : 'Hồ sơ đang được thẩm định',
        trailing: 'Bước 4/4',
        back: true,
        onBack: () => back(context),
      ),
      padding: const EdgeInsets.all(T.pageH),
      bottom: const HomePill(),
      body: gap(18, [
        steps(4, of: 4),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Column(
            children: [
              Container(
                width: 78,
                height: 78,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: rejected ? T.redTint : T.tint,
                  shape: BoxShape.circle,
                  border: Border.all(color: rejected ? T.red : T.primary),
                ),
                child: Icon(
                    rejected
                        ? PhosphorIconsDuotone.xCircle
                        : PhosphorIconsDuotone.hourglassMedium,
                    size: 32,
                    color: rejected ? T.red : T.primary),
              ),
              const SizedBox(height: 14),
              Text(
                  rejected
                      ? 'Hồ sơ cần chỉnh sửa'
                      : 'Thường trong 1–2 ngày làm việc',
                  textAlign: TextAlign.center,
                  style: serif(26, weight: FontWeight.w600, height: 1.15)),
              const SizedBox(height: 8),
              Text(
                  _status.reason ??
                      'Chúng tôi đối chiếu số CCHN với cơ sở dữ liệu Sở Y tế. Bạn sẽ nhận thông báo đẩy ngay khi có kết quả.',
                  textAlign: TextAlign.center,
                  style: serif(13.5, color: T.n700, height: 1.55)),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.only(top: 6),
          decoration:
              const BoxDecoration(border: Border(top: BorderSide(color: T.ink))),
          child: Column(
            children: [
              StepRow(
                  icon: PhosphorIconsDuotone.checkCircle,
                  title: 'Nhận hồ sơ',
                  subtitle: _when(_status.submittedAt) ?? 'Hôm nay · 09:12'),
              const StepRow(
                  icon: PhosphorIconsDuotone.checkCircle,
                  title: 'Kiểm tra giấy tờ hợp lệ',
                  subtitle: 'Tự động'),
              StepRow(
                  icon: rejected
                      ? PhosphorIconsDuotone.xCircle
                      : PhosphorIconsDuotone.circleDashed,
                  iconColor: rejected ? T.red : T.primary,
                  title: 'Admin đối chiếu CCHN',
                  subtitle: rejected ? 'Bị từ chối' : 'Đang xử lý…',
                  subColor: rejected ? T.redDeep : T.deep),
              const StepRow(
                  icon: PhosphorIconsDuotone.circle,
                  iconColor: T.n400,
                  title: 'Admin xác minh thông tin nhận tiền',
                  titleColor: T.n600,
                  subtitle: 'Ngân hàng, số tài khoản, chủ TK và mã QR'),
              const StepRow(
                  icon: PhosphorIconsDuotone.circle,
                  iconColor: T.n400,
                  title: 'Cấp quyền dược sĩ',
                  titleColor: T.n600,
                  subtitle: 'Sau khi cả hai phần được duyệt',
                  last: true),
            ],
          ),
        ),
        rejected
            ? const Panel.alert(
                'Hồ sơ bị từ chối không làm mất tài khoản của bạn — bạn vẫn là User và nộp lại được sau khi sửa phần Admin đã nêu.')
            : const Panel.neutral(
                'Trong lúc chờ, tài khoản của bạn vẫn là User: hoàn thiện được hồ sơ công khai và khung giờ, nhưng chưa dùng được tính năng dược sĩ. Hồ sơ bị từ chối thì bạn vẫn giữ nguyên tài khoản User.'),
        // ponytail: DFOI-14 (màn Admin duyệt hồ sơ) chưa có, nên trigger
        // on_application_auto_approve trong database/pharmacist.sql duyệt ngay
        // lúc nhận hồ sơ. Màn này vì thế gần như không kịp hiện — nó nhảy
        // thẳng sang p06. Xoá panel này cùng lúc với trigger.
        if (!rejected)
          const Panel.alert(
              'Bản dựng thử: hồ sơ được duyệt tự động ngay khi gửi, không có Admin thẩm định. '
              'Các bước ở trên là luồng thật sẽ chạy khi màn duyệt hồ sơ của Admin hoàn thành.',
              icon: PhosphorIconsDuotone.flask),
      ]),
      footer: Column(
        children: [
          if (rejected)
            Btn('Nộp lại hồ sơ', onTap: () => goRoot(context, 'p03'))
          else
            Btn('Kiểm tra lại trạng thái', busy: _busy, onTap: _refresh),
          const SizedBox(height: 8),
          LinkBtn('Đăng xuất', color: T.n700, onTap: () async {
            await Auth.signOut();
            if (context.mounted) goRoot(context, 'p02');
          }),
        ],
      ),
    );
  }

  static String? _when(DateTime? at) {
    if (at == null) return null;
    final d = at.toLocal();
    return '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')} · '
        '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }
}

/// 06 · Đã xác thực hành nghề — approved.
class P06 extends StatelessWidget {
  const P06({super.key});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: currentSession,
        builder: (context, session, _) => PScreen(
          bg: T.ink,
          top: const InkHeaderBare(),
          padding: const EdgeInsets.fromLTRB(26, 36, 26, 16),
          bottom: const HomePill(light: true),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              microLabel('Approved · UC-PHAR-01',
                  color: T.accent, size: 9.5, track: 0.2),
              const SizedBox(height: 12),
              Text('Đã xác thực\nhành nghề',
                  style: serif(40,
                      weight: FontWeight.w600,
                      height: 1.0,
                      spacing: -1.0,
                      color: T.onInk)),
              const SizedBox(height: 20),
              Container(height: 1, color: T.onInk30),
              const SizedBox(height: 20),
              Row(
                children: [
                  Avatar(session.initials,
                      size: 62, fill: T.primary, border: T.accent, text: T.onInk),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FutureBuilder(
                      future: PharmacistRepo.profile(),
                      builder: (context, snap) {
                        final profile = snap.data ?? PharmProfile.sample;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                                session.fullName.isEmpty
                                    ? profile.fullName
                                    : session.fullName,
                                style: serif(19,
                                    weight: FontWeight.w600, color: T.onInk)),
                            const SizedBox(height: 3),
                            microLabel(
                                'CCHN ${profile.licenceNumber} · '
                                '${profile.specialties.isEmpty ? 'Dược lâm sàng' : profile.specialties.first}',
                                color: T.accent,
                                size: 11.5,
                                track: 0.1),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              Container(
                color: T.onInk22,
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                          child: _darkStat('Đơn giá tính công', '500', ' đ/phút')),
                      Container(width: 1),
                      Expanded(
                          child: _darkStat('Ngày trả tiền', '05', ' hằng tháng',
                              left: 13)),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 22),
              RichText(
                text: TextSpan(
                  style: serif(13.5, height: 1.6, color: T.onInk78),
                  children: [
                    const TextSpan(text: 'Bạn đã có thể nhận tư vấn. Khi bật '),
                    TextSpan(
                        text: 'Trong ca',
                        style: serif(13.5,
                            weight: FontWeight.w600,
                            height: 1.6,
                            color: T.onInk)),
                    const TextSpan(
                        text:
                            ', bệnh nhân Gold thấy bạn màu xanh và gọi được ngay. Lịch hẹn thì chạy theo khung giờ bạn cấu hình.'),
                  ],
                ),
              ),
            ],
          ),
          footer: Column(
            children: [
              Btn('Vào ca đầu tiên',
                  bg: T.accent,
                  fg: T.deep,
                  pad: 15,
                  onTap: () => goRoot(context, 'p11')),
              const SizedBox(height: 9),
              Btn('Đặt lịch trực trước',
                  bg: Colors.transparent,
                  fg: T.onInk,
                  border: T.onInk45,
                  pad: 12,
                  size: 13.5,
                  onTap: () => go(context, 'p10')),
            ],
          ),
        ),
      );

  static Widget _darkStat(String label, String value, String unit,
          {double left = 2}) =>
      Container(
        color: T.ink,
        padding: EdgeInsets.fromLTRB(left, 13, 2, 13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            microLabel(label, color: T.onInk60, size: 9.5, track: 0.14),
            const SizedBox(height: 3),
            RichText(
              text: TextSpan(
                text: value,
                style: serif(22,
                    weight: FontWeight.w600, color: T.onInk, tabular: true),
                children: [
                  TextSpan(text: unit, style: serif(12, color: T.onInk60)),
                ],
              ),
            ),
          ],
        ),
      );
}

/// Status bar alone on ink — for full-bleed dark screens with no top bar.
class InkHeaderBare extends StatelessWidget {
  const InkHeaderBare({super.key});
  @override
  Widget build(BuildContext context) =>
      Container(color: T.ink, child: const StatusBar());
}
