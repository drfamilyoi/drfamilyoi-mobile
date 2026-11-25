// Group A — Registration & vetting (UC-PHAR-01, 02 · UC 07/06/08).
// DFOI-23 (nộp hồ sơ + tải giấy tờ) chạy thật ở đây: Storage giữ giấy tờ,
// trạng thái Chờ/Duyệt/Từ chối được phân giải ở tầng ứng dụng
// (`data/session.dart`). Không có p01/p02: đăng nhập chỉ có một cổng là S02
// của app người dùng — xem `mode_switch.dart`.
import '../../core/widgets/date_wheel.dart';
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../mode_switch.dart' show lockPharmacistMode, signOutEverywhere;
import '../data/backend.dart';
import '../data/pharmacist_repo.dart';
import '../data/picker.dart';
import '../data/rules.dart';
import '../data/session.dart';
import '../design.dart';
import 'profile.dart' show AvailabilityOrigin;

/// 03 · Thông tin hành nghề — pharmacist application step 1/4 (UC 16).
class P03ApplicationInfo extends StatefulWidget {
  const P03ApplicationInfo({super.key});
  @override
  State<P03ApplicationInfo> createState() => _P03ApplicationInfoState();
}

class _P03ApplicationInfoState extends State<P03ApplicationInfo> {
  final _draft = ApplicationDraft.current;
  late final _name = TextEditingController(text: _draft.certificateName);
  late final _licence = TextEditingController(text: _draft.licenceNumber);
  late final _issuer = TextEditingController(text: _draft.licenceIssuer);
  late final _issuedOn = TextEditingController(text: _ddmmyyyy(_draft.licenceIssuedOn));
  late final _years = TextEditingController(
      text: _draft.yearsExperience == null ? '' : '${_draft.yearsExperience}');
  // Huy 13/11: số CCHN không trùng người khác — kiểm khi bấm Tiếp tục (migration 124).
  bool _checking = false;
  String? _licenceTaken;

  int? get _yearsValue => int.tryParse(_years.text.replaceAll(RegExp(r'\D'), ''));

  static const _allSpecialties = [
    'Dược lâm sàng',
    'Tim mạch · Nội tiết',
    'Nhi khoa',
    'Ung thư',
    'Sản phụ khoa',
  ];

  @override
  void dispose() {
    for (final c in [_name, _licence, _issuer, _issuedOn, _years]) {
      c.dispose();
    }
    super.dispose();
  }

  static String _ddmmyyyy(DateTime? d) => d == null
      ? ''
      : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  /// DFOI-384: ngày cấp CCHN, không bao giờ là ngày trong tương lai.
  Future<void> _pickIssuedOn() async {
    final today = DateTime.now();
    final picked = await pickDateWheel(context,
        title: 'Ngày cấp CCHN',
        initial: _draft.licenceIssuedOn ?? DateTime(today.year - 1, today.month, today.day),
        first: licenceIssuedFirst,
        last: today);
    if (picked == null || !mounted) return;
    setState(() {
      _draft.licenceIssuedOn = picked;
      _issuedOn.text = _ddmmyyyy(picked);
    });
  }

  void _commit() {
    _draft
      ..certificateName = _name.text
      ..licenceNumber = _licence.text
      ..licenceIssuer = _issuer.text
      ..yearsExperience = int.tryParse(_years.text.replaceAll(RegExp(r'\D'), ''));
  }

  @override
  Widget build(BuildContext context) {
    final licenceTyped = _licence.text.trim().isNotEmpty;
    final licenceOk = isValidLicenceNumber(_licence.text);
    final yearsError = yearsExperienceError(_yearsValue, _draft.licenceIssuedOn, DateTime.now());
    return PScreen(
      top: PharmTopBar(
        kicker: 'Registration · UC-PHAR-01',
        title: 'Thông tin hành nghề',
        back: true,
        onBack: () => back(context),
        trailing: 'Bước 1/5',
      ),
      padding: const EdgeInsets.fromLTRB(T.pageH, 18, T.pageH, 16),
      body: gap(15, [
        steps(1, of: 5),
        Field.input('Họ và tên trên chứng chỉ',
            controller: _name,
            hint: 'Trần Minh Khoa',
            onChanged: (_) => setState(() {})),
        Field.input('Số CCHN',
            controller: _licence,
            hint: '257/CCHN-D-SYT-ĐNA',
            onChanged: (_) => setState(() => _licenceTaken = null),
            error: licenceTyped && !licenceOk
                ? 'Định dạng chưa đúng, ví dụ 257/CCHN-D-SYT-ĐNA'
                : _licenceTaken,
            suffix: licenceOk && _licenceTaken == null
                ? const PhosphorIcon(PhosphorIconsDuotone.sealCheck,
                    size: 17, color: T.primary)
                : null),
        Field.input('Nơi cấp',
            controller: _issuer, hint: 'Sở Y tế Đà Nẵng', onChanged: (_) => setState(() {})),
        GestureDetector(
          key: const Key('licence-issued-on'),
          behavior: HitTestBehavior.opaque,
          onTap: _pickIssuedOn,
          child: AbsorbPointer(
            child: Field.input('Ngày cấp CCHN',
                controller: _issuedOn,
                hint: 'dd/mm/yyyy',
                readOnly: true,
                helper: 'Ngày ghi ở dòng "có hiệu lực từ ngày" trên chứng chỉ',
                suffix: const PhosphorIcon(PhosphorIconsDuotone.calendarBlank, size: 17, color: T.primary)),
          ),
        ),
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
        Field.input('Số năm hành nghề',
            controller: _years,
            hint: '6',
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() {}),
            error: yearsError),
      ]),
      footer: Btn('Tiếp tục · Nhà thuốc',
          enabled: _name.text.trim().isNotEmpty &&
              licenceOk &&
              _issuer.text.trim().isNotEmpty &&
              isValidLicenceIssuedOn(_draft.licenceIssuedOn, DateTime.now()) &&
              yearsError == null &&
              _licenceTaken == null &&
              _draft.specialties.isNotEmpty,
          busy: _checking,
          onTap: () async {
            setState(() => _checking = true);
            final free = await PharmacistRepo.licenceNumberAvailable(_licence.text);
            if (!mounted || !context.mounted) return;
            setState(() {
              _checking = false;
              _licenceTaken = free ? null : 'Số CCHN này đã được đăng ký bởi tài khoản khác.';
            });
            if (!free) return;
            _commit();
            go(context, pharmacyApplicationRoute);
          }),
    );
  }
}

const pharmacyApplicationRoute = 'pharmacy-application';

class PharmacyApplicationStep extends StatefulWidget {
  const PharmacyApplicationStep({super.key});

  @override
  State<PharmacyApplicationStep> createState() => _PharmacyApplicationStepState();
}

class _PharmacyApplicationStepState extends State<PharmacyApplicationStep> {
  final _draft = ApplicationDraft.current;
  late final _name = TextEditingController(text: _draft.pharmacyName);
  late final _address = TextEditingController(text: _draft.pharmacyAddress);
  late final _phone = TextEditingController(text: _draft.pharmacyPhone);
  late final _gpp = TextEditingController(text: _draft.pharmacyGppNumber);
  bool _attempted = false;
  bool _picking = false;
  String? _logoError;

  @override
  void dispose() {
    for (final controller in [_name, _address, _phone, _gpp]) {
      controller.dispose();
    }
    super.dispose();
  }

  String? _error(TextEditingController field, int max) {
    final value = field.text.trim();
    if (!_attempted) return null;
    if (value.isEmpty) return 'Bắt buộc';
    if (value.runes.length > max) return 'Tối đa $max ký tự';
    return null;
  }

  void _update() => setState(() {
    _draft
      ..pharmacyName = _name.text
      ..pharmacyAddress = _address.text
      ..pharmacyPhone = _phone.text
      ..pharmacyGppNumber = _gpp.text;
  });

  bool get _validPhone => RegExp(r'^\+?[0-9][0-9 .()-]{6,24}$').hasMatch(_phone.text.trim());

  Future<void> _pickLogo() async {
    setState(() => _picking = true);
    try {
      final image = await askForDoc(context, title: 'Logo nhà thuốc');
      if (!mounted || image == null) return;
      if (image.tooLarge || image.unsupported || image.extension == 'pdf') {
        setState(() => _logoError = 'Chọn ảnh JPG, PNG hoặc WEBP, tối đa 5 MB.');
        return;
      }
      setState(() {
        _draft.pharmacyLogo = image;
        _logoError = null;
      });
    } catch (_) {
      if (mounted) setState(() => _logoError = 'Không đọc được ảnh. Vui lòng thử lại.');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  void _continue() {
    setState(() => _attempted = true);
    if (!_draft.pharmacyComplete ||
        _error(_name, 150) != null || _error(_address, 300) != null || _error(_gpp, 80) != null) {
      return;
    }
    go(context, 'p04');
  }

  @override
  Widget build(BuildContext context) => PScreen(
    top: PharmTopBar(kicker: 'Hồ sơ hành nghề', title: 'Nhà thuốc', trailing: 'Bước 2/5',
      back: true, onBack: () => back(context)),
    padding: const EdgeInsets.fromLTRB(T.pageH, 18, T.pageH, 16),
    body: gap(15, [
      steps(2, of: 5),
      Field.input('Tên nhà thuốc', controller: _name, onChanged: (_) => _update(), error: _error(_name, 150)),
      Field.input('Địa chỉ', controller: _address, onChanged: (_) => _update(), error: _error(_address, 300)),
      Field.input('Số điện thoại', controller: _phone, keyboardType: TextInputType.phone,
        onChanged: (_) => _update(), error: _attempted && !_validPhone ? 'Nhập số điện thoại hợp lệ' : null),
      Field.input('Số GPP', controller: _gpp, onChanged: (_) => _update(), error: _error(_gpp, 80)),
      Btn.outline(_draft.pharmacyLogo?.name ?? 'Tải logo nhà thuốc', onTap: _picking ? null : _pickLogo),
      ErrorNote(_logoError ?? (_attempted && _draft.pharmacyLogo == null ? 'Cần tải logo nhà thuốc.' : null)),
    ]),
    footer: Btn('Tiếp tục · Tải giấy tờ', enabled: !_picking, onTap: _continue),
  );
}

/// 04 · Tải bằng cấp & giấy tờ — step 2/4 (Supabase Storage, private bucket).
/// Tệp chỉ nằm trong bộ nhớ tới lúc nộp: BR-14 phải chặn được hồ sơ sai tên
/// **trước khi** bất kỳ byte nào chạm Storage.
class P04DocumentUpload extends StatefulWidget {
  const P04DocumentUpload({super.key});
  @override
  State<P04DocumentUpload> createState() => _P04DocumentUploadState();
}

class _P04DocumentUploadState extends State<P04DocumentUpload> {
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


  Widget _doc(dynamic icon, String title, String sub,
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
                    PhosphorIcon(icon, size: 18, color: uploaded ? T.primary : T.n600),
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
    final portrait = _draft.portrait;
    final extras = _draft.extraCertificates;

    return PScreen(
      top: PharmTopBar(
        kicker: 'License upload · UC-PHAR-01',
        title: 'Tải bằng cấp & giấy tờ',
        back: true,
        onBack: () => back(context),
        trailing: 'Bước 3/5',
      ),
      padding: const EdgeInsets.fromLTRB(T.pageH, 18, T.pageH, 16),
      body: gap(14, [
        steps(3, of: 5),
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
          for (final (side, label, doc) in [
            (0, 'CCCD · mặt trước', _draft.idFront),
            (1, 'CCCD · mặt sau', _draft.idBack),
          ])
            _doc(
                PhosphorIconsDuotone.identificationCard,
                label,
                doc == null ? 'Chạm để chụp hoặc chọn ảnh' : '${doc.name} · ${doc.sizeLabel}',
                uploaded: doc != null,
                status: doc == null ? const Pill.alert('Còn thiếu') : const Pill('Đã chọn'),
                onTap: () => _pickOne((d) => side == 0 ? _draft.idFront = d : _draft.idBack = d, label)),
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
        // Huy 13/11: bỏ nút chụp lại (thẻ ảnh chân dung đã mở bộ chọn) và ô đồng ý (đã đồng ý ở P41 khi đăng ký).
        // Chỉ còn đường đọc điều khoản cho tài khoản chưa đồng ý (vào thẳng p03, không qua wizard p50).
        if (!_draft.termsAccepted)
          Align(
            alignment: Alignment.centerLeft,
            child: LinkBtn('Đọc và đồng ý điều khoản', size: 12, onTap: () async {
              await go(context, 'p41');
              if (mounted) setState(() {});
            }),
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
class P05PendingReview extends StatefulWidget {
  const P05PendingReview({super.key, this.load});

  /// Thay nguồn trạng thái trong test.
  final Future<ApplicationStatus> Function()? load;
  @override
  State<P05PendingReview> createState() => _P05PendingReviewState();
}

class _P05PendingReviewState extends State<P05PendingReview> {
  // DFOI-420: null = chưa tải được lần nào. Không có giá trị mẫu: lỗi thì báo lỗi + Thử lại.
  ApplicationStatus? _status;
  String? _error;
  bool _busy = false;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  // fix #4: "Gửi lại hồ sơ" mở lại form (điền sẵn) để bổ sung / thay giấy tờ theo ghi chú của Admin. Trước đây nút
  // này chỉ đổi trạng thái về PENDING với nguyên tệp cũ — Admin nhận lại đúng hồ sơ thiếu.
  Future<void> _resubmit() async {
    setState(() => _sending = true);
    try {
      await PharmacistRepo.loadDraftForResubmit();
    } on PharmError {
      // Không đọc được hồ sơ cũ: vẫn mở form trống để nhập lại.
    }
    try {
      if (mounted) go(context, 'p03');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _refresh() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final status = await (widget.load ?? PharmacistRepo.applicationStatus)();
      if (!mounted) return;
      setState(() => _status = status);
      if (status.isApproved) {
        await Auth.resolve();
        // Từ giờ là dược sĩ: khoá trong chế độ này như lúc đăng nhập.
        lockPharmacistMode();
        if (mounted) goRoot(context, 'p06');
      }
    } on PharmError catch (e) {
      if (!mounted) return;
      // Đã có trạng thái thật thì giữ nó và chỉ báo; chưa có thì cả màn là lỗi.
      if (_status == null) {
        setState(() => _error = e.message);
      } else {
        notify(context, e.message, bad: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // Huy 13/11: hồ sơ chưa được duyệt thì không có đường vào app người dùng. Back (nút trên màn hoặc back hệ
  // thống) là thoát về màn đăng nhập; listenForSignOut đưa về S02.
  bool get _locked => !(_status?.isRejected ?? false);

  Future<void> _leave() => signOutEverywhere();

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_locked,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && _locked) _leave();
        },
        child: _page(context),
      );

  Widget _page(BuildContext context) {
    final status = _status;
    if (status == null) {
      return PScreen(
        top: PharmTopBar(
          kicker: 'Chờ thẩm định',
          title: 'Trạng thái hồ sơ',
          trailing: 'Bước 5/5',
          back: true,
          onBack: _leave,
        ),
        padding: const EdgeInsets.all(T.pageH),
        body: _error == null
            ? const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()))
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ErrorNote(_error),
                  Btn.outline('Thử lại',
                      key: const ValueKey('p05-retry'),
                      busy: _busy,
                      onTap: _refresh),
                ],
              ),
      );
    }
    if (status.isChangesRequested) {
      return PScreen(
        top: PharmTopBar(
          kicker: 'Cần bổ sung',
          title: 'Admin cần bạn bổ sung',
          trailing: 'Bước 5/5',
          back: true,
          onBack: _leave,
        ),
        padding: const EdgeInsets.all(T.pageH),
        body: gap(18, [
          steps(5, of: 5),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              microLabel('Ghi chú của Admin'),
              const SizedBox(height: 6),
              Text(
                status.reason ?? '',
                style: serif(13.5, color: T.n700, height: 1.55),
              ),
            ],
          ),
        ]),
        footer: Column(
          children: [
            Btn('Bổ sung & gửi lại hồ sơ',
                key: const ValueKey('p05-resubmit'),
                busy: _sending,
                onTap: _resubmit),
          ],
        ),
      );
    }
    final rejected = status.isRejected;
    return PScreen(
      top: PharmTopBar(
        kicker: rejected ? 'Bị từ chối' : 'Chờ thẩm định',
        title: rejected ? 'Hồ sơ chưa được duyệt' : 'Hồ sơ đang được thẩm định',
        trailing: 'Bước 5/5',
        back: true,
        onBack: rejected ? () => back(context) : _leave,
      ),
      padding: const EdgeInsets.all(T.pageH),
      body: gap(18, [
        steps(5, of: 5),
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
                child: PhosphorIcon(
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
                  status.reason ??
                      'Admin đối chiếu số CCHN với cơ sở dữ liệu Sở Y tế. Cho tới khi có kết quả, mỗi lần đăng nhập bạn sẽ thấy màn này; được duyệt thì app tự chuyển vào chế độ dược sĩ.',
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
                  subtitle: _when(status.submittedAt) ?? '—'),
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
                  subtitle: 'Ngân hàng, số tài khoản và tên chủ tài khoản'),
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
                'Bạn sẽ nhận thông báo khi Admin duyệt xong. Tính năng dược sĩ (trực, nhận tư vấn, thu nhập) mở khi hồ sơ được duyệt.'),
      ]),
      footer: Column(
        children: [
          if (rejected)
            Btn('Nộp lại hồ sơ', onTap: () => goRoot(context, 'p03'))
          else
            Btn('Kiểm tra lại trạng thái', busy: _busy, onTap: _refresh),
          if (rejected) ...[
            const SizedBox(height: 9),
            // Chế độ dược sĩ đè lên app người dùng; pop gốc là về app đó.
            Btn('Về DrFamilyOi',
                bg: Colors.transparent,
                fg: T.ink,
                border: T.ink,
                pad: 12,
                size: 13.5,
                onTap: () => Navigator.of(context, rootNavigator: true).maybePop()),
          ],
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
class P06Approved extends StatefulWidget {
  const P06Approved({super.key});
  @override
  State<P06Approved> createState() => _P06ApprovedState();
}

class _P06ApprovedState extends State<P06Approved> {
  // Giữ future ở state: tạo trong build() là gọi lại mỗi lần currentSession đổi.
  late Future<PharmProfile> _profile = PharmacistRepo.profile();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: currentSession,
        builder: (context, session, _) => PScreen(
          bg: T.ink,
          top: const InkHeaderBare(),
          padding: const EdgeInsets.fromLTRB(26, 36, 26, 16),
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
                      size: 62, fill: T.primary, border: T.accent, text: T.onInk, url: session.avatarUrl),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FutureBuilder<PharmProfile>(
                      future: _profile,
                      builder: (context, snap) {
                        // DFOI-420: không bao giờ hiện hồ sơ mẫu — đang tải / lỗi + Thử lại.
                        final profile = snap.data;
                        final name = session.fullName.isNotEmpty
                            ? session.fullName
                            : profile?.fullName ?? '';
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(name,
                                style: serif(19,
                                    weight: FontWeight.w600, color: T.onInk)),
                            const SizedBox(height: 3),
                            if (profile != null)
                              microLabel(
                                  'CCHN ${profile.licenceNumber} · '
                                  '${profile.specialties.isEmpty ? 'Dược lâm sàng' : profile.specialties.first}',
                                  color: T.accent,
                                  size: 11.5,
                                  track: 0.1)
                            else if (snap.hasError)
                              GestureDetector(
                                key: const ValueKey('p06-retry'),
                                onTap: () => setState(() {
                                  _profile = PharmacistRepo.profile();
                                }),
                                child: Text(
                                    'Không tải được hồ sơ · Thử lại',
                                    style: serif(12.5,
                                        color: T.accent,
                                        weight: FontWeight.w600)),
                              )
                            else
                              const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2, color: T.accent)),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              // Hàng thống kê: không dùng IntrinsicHeight — số serif 22 + đơn vị 12 cao hơn
              // chiều cao nó tính ra ~2 px (tràn đáy). Mỗi ô tự co theo nội dung, có minHeight chung.
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: FutureBuilder<PharmProfile>(
                      future: _profile,
                      builder: (context, snap) {
                        final profile = snap.data;
                        final fee = profile?.consultationSetupComplete == true ? profile?.consultationFee : null;
                        return _darkStat('Phí tư vấn', switch (fee) {
                          null => 'Chưa đặt giá',
                          0 => 'Miễn phí',
                          final int value => vnd(value).replaceAll(' đ', ''),
                        }, fee != null && fee > 0 ? ' đ/phiên' : '');
                      },
                    ),
                  ),
                  Container(width: 1, height: _statHeight, color: T.onInk22),
                  Expanded(
                      child: _darkStat('Ngày trả tiền', '05', ' hằng tháng',
                          left: 13)),
                ],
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
                            ', bệnh nhân thấy bạn màu xanh và gọi được ngay. Lịch hẹn thì chạy theo khung giờ bạn cấu hình.'),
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
                  onTap: () => go(context, 'p10', AvailabilityOrigin.onboarding)),
            ],
          ),
        ),
      );

  static const double _statHeight = 72;

  static Widget _darkStat(String label, String value, String unit,
          {double left = 2}) =>
      Container(
        color: T.ink,
        constraints: const BoxConstraints(minHeight: _statHeight),
        padding: EdgeInsets.fromLTRB(left, 12, 2, 12),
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
