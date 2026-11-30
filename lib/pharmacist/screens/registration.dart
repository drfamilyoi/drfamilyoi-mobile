// Group A — Registration & vetting (UC-PHAR-01, 02 · UC 07/06/08).
// DFOI-23 (nộp hồ sơ + tải giấy tờ) chạy thật ở đây: Storage giữ giấy tờ,
// trạng thái Chờ/Duyệt/Từ chối được phân giải ở tầng ứng dụng
// (`data/session.dart`). Không có p01/p02: đăng nhập chỉ có một cổng là S02
// của app người dùng — xem `mode_switch.dart`.
import 'dart:async';
import '../../core/widgets/date_wheel.dart';
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../mode_switch.dart' show lockPharmacistMode;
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

/// 04 · Giấy tờ của hồ sơ. Ảnh chỉ nằm trong bản nháp cho đến khi nộp.
class P04DocumentUpload extends StatefulWidget {
  const P04DocumentUpload({super.key, this.pickDocument});

  final Future<PickedDoc?> Function(BuildContext context, String title)?
  pickDocument;

  @override
  State<P04DocumentUpload> createState() => _P04DocumentUploadState();
}

class _P04DocumentUploadState extends State<P04DocumentUpload> {
  final _draft = ApplicationDraft.current;

  Future<void> _pickOne(void Function(PickedDoc) assign, String title) async {
    final doc =
        await (widget.pickDocument?.call(context, title) ??
            askForDoc(context, title: title));
    if (doc == null || !mounted) return;
    if (doc.tooLarge) {
      notify(
        context,
        '${doc.name} vượt quá 5 MB. Vui lòng chọn ảnh nhỏ hơn.',
        bad: true,
      );
      return;
    }
    setState(() => assign(doc));
  }

  Widget _documentThumbnail(IconData icon, PickedDoc? doc) {
    final placeholder = Icon(
      icon,
      size: 21,
      color: doc == null ? T.n700 : T.greenDeep,
    );
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: 44,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: ColoredBox(
            color: doc == null ? T.surface : T.tint,
            child: doc == null
                ? placeholder
                : Image.memory(
                    doc.bytes,
                    fit: BoxFit.cover,
                    cacheWidth: 132,
                    errorBuilder: (_, _, _) => placeholder,
                  ),
          ),
        ),
      ),
    );
  }

  Future<void> _preview(
    String title,
    PickedDoc doc, {
    VoidCallback? replace,
  }) async {
    final change = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(T.pageH, 4, T.pageH, 18),
          child: PharmTabContent(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(title, style: serif(18, weight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(doc.name, style: serif(13, color: T.n700)),
                const SizedBox(height: 12),
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * .50),
                  child: InteractiveViewer(
                    child: Image.memory(
                      doc.bytes,
                      fit: BoxFit.contain,
                      semanticLabel: title,
                      errorBuilder: (_, _, _) => const Panel.neutral('Ảnh này chưa xem trước được.'),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                if (replace != null)
                  Btn('Thay ảnh', onTap: () => Navigator.pop(sheet, true)),
                TextButton(
                  onPressed: () => Navigator.pop(sheet),
                  child: const Text('Đóng'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (change == true && mounted) replace?.call();
  }

  Widget _document(
    IconData icon,
    String title,
    PickedDoc? doc,
    void Function(PickedDoc) assign, {
    String hint = 'Chụp hoặc chọn ảnh',
  }) {
    final selected = doc != null;
    void pick() => _pickOne(assign, title);
    return Semantics(
      hint: selected ? 'Xem hoặc thay ảnh' : 'Chọn ảnh',
      child: InkWell(
        onTap: doc == null ? pick : () => _preview(title, doc, replace: pick),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              _documentThumbnail(icon, doc),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: serif(15, weight: FontWeight.w600, height: 1.35)),
                    const SizedBox(height: 4),
                    Text(doc?.name ?? hint, style: serif(13, color: T.n700, height: 1.4)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ExcludeSemantics(
                child: Icon(
                  selected ? PhosphorIconsRegular.caretRight : PhosphorIconsRegular.plus,
                  size: 19,
                  color: selected ? T.n700 : T.primary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _requiredDocuments() {
    final docs = [
      (
        PhosphorIconsRegular.fileText,
        'Chứng chỉ hành nghề (CCHN)',
        _draft.certificate,
        (PickedDoc doc) => _draft.certificate = doc,
      ),
      (
        PhosphorIconsRegular.identificationCard,
        'Mặt trước căn cước',
        _draft.idFront,
        (PickedDoc doc) => _draft.idFront = doc,
      ),
      (
        PhosphorIconsRegular.identificationCard,
        'Mặt sau căn cước',
        _draft.idBack,
        (PickedDoc doc) => _draft.idBack = doc,
      ),
      (
        PhosphorIconsRegular.user,
        'Ảnh chân dung',
        _draft.portrait,
        (PickedDoc doc) => _draft.portrait = doc,
      ),
    ];
    final selected = docs.where((entry) => entry.$3 != null).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHead('Giấy tờ bắt buộc'),
        Text(
          'Đã chọn $selected/${docs.length} ảnh',
          style: serif(13, color: T.n700),
        ),
        const SizedBox(height: 7),
        ExcludeSemantics(
          child: LinearProgressIndicator(
            value: selected / docs.length,
            minHeight: 4,
            borderRadius: BorderRadius.circular(2),
            color: T.primary,
            backgroundColor: T.n200,
          ),
        ),
        const SizedBox(height: 10),
        ShellCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (final (index, (icon, title, doc, assign))
                  in docs.indexed) ...[
                if (index > 0)
                  const Divider(
                    height: 1,
                    indent: 14,
                    endIndent: 14,
                    color: T.n200,
                  ),
                _document(
                  icon,
                  title,
                  doc,
                  assign,
                  hint: index == 3
                      ? 'Dùng trong hồ sơ công khai'
                      : 'Chụp hoặc chọn ảnh',
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _extraCertificates() {
    final extras = _draft.extraCertificates;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHead('Chứng chỉ chuyên môn'),
        Text('Không bắt buộc', style: serif(13, color: T.n700)),
        const SizedBox(height: 8),
        ShellCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (index, doc) in extras.indexed) ...[
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: _documentThumbnail(PhosphorIconsRegular.fileText, doc),
                  onTap: () => _preview('Chứng chỉ chuyên môn', doc),
                  title: Text(
                    doc.name,
                    style: serif(14, weight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    doc.sizeLabel,
                    style: serif(13, color: T.n700),
                  ),
                  trailing: IconButton(
                    tooltip: 'Bỏ ảnh ${doc.name}',
                    icon: const Icon(PhosphorIconsRegular.x, size: 19),
                    onPressed: () => setState(
                      () =>
                          _draft.extraCertificates = [...extras]
                            ..removeAt(index),
                    ),
                  ),
                ),
                const Divider(height: 1, color: T.n200),
              ],
              PharmLinkRow(
                icon: PhosphorIconsRegular.plus,
                title: 'Thêm ảnh chứng chỉ',
                onTap: () => _pickOne(
                  (doc) => _draft.extraCertificates = [
                    ..._draft.extraCertificates,
                    doc,
                  ],
                  'Chứng chỉ chuyên môn',
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => PScreen(
    top: PharmTopBar(
      kicker: '',
      title: 'Tải bằng cấp & giấy tờ',
      back: true,
      onBack: () => back(context),
    ),
    body: PharmTabContent(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Bước 3/5', style: serif(13, color: T.n700, weight: FontWeight.w600)),
          const SizedBox(height: 6),
          steps(3, of: 5),
          const SizedBox(height: 14),
          ShellCard(
            color: T.tint,
            child: PharmIllustratedContent(
              art: ClinicalArt.receipt,
              size: 56,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Chuẩn bị ảnh giấy tờ',
                    style: serif(16, weight: FontWeight.w700),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    'Ảnh rõ, đủ bốn góc và tối đa 5 MB mỗi ảnh.',
                    style: serif(14, color: T.n700, height: 1.4),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          _requiredDocuments(),
          const SizedBox(height: 16),
          _extraCertificates(),
          const SizedBox(height: 12),
          const Panel.neutral(
            'Chỉ người thẩm định được xem ảnh giấy tờ của bạn.',
            icon: PhosphorIconsRegular.lock,
          ),
          if (!_draft.termsAccepted)
            TextButton(
              onPressed: () async {
                await go(context, 'p41');
                if (mounted) setState(() {});
              },
              child: const Text('Đọc và đồng ý điều khoản'),
            ),
        ],
      ),
    ),
    footer: PharmTabContent(
      child: Btn(
        'Tiếp tục',
        enabled: _draft.step2Complete,
        onTap: () => go(context, 'p44'),
      ),
    ),
  );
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

class _P05PendingReviewState extends State<P05PendingReview> with WidgetsBindingObserver {
  // DFOI-420: null = chưa tải được lần nào. Không có giá trị mẫu: lỗi thì báo lỗi + Thử lại.
  ApplicationStatus? _status;
  String? _error;
  bool _busy = false;
  bool _sending = false;
  bool _reading = false;

  /// DFOI-407: Admin duyệt trên web, không có push — màn đang mở tự hỏi lại.
  static const _pollEvery = Duration(seconds: 15);
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _poll = Timer.periodic(_pollEvery, (_) => _refreshInBackground());
    _refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshInBackground();
  }

  @override
  void dispose() {
    _poll?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Chỉ khi app ở trước mặt và p05 đang trên cùng. Bị từ chối / cần bổ sung thì lượt tiếp theo là của người nộp.
  /// Đã duyệt mà chưa chuyển được màn (mất mạng ở bước phân giải phiên) thì vẫn hỏi tiếp.
  void _refreshInBackground() {
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != null && state != AppLifecycleState.resumed) return;
    if (_status case final s? when s.isRejected || s.isChangesRequested) return;
    if (ModalRoute.of(context)?.isCurrent == false) return;
    _refresh(quiet: true);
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

  /// [quiet]: lần hỏi nền — không quay vòng, lỗi thì giữ nguyên màn.
  Future<void> _refresh({bool quiet = false}) async {
    if (_reading) return;
    _reading = true;
    if (!quiet) {
      setState(() {
        _busy = true;
        _error = null;
      });
    }
    try {
      final status = await (widget.load ?? PharmacistRepo.applicationStatus)();
      if (!mounted) return;
      setState(() {
        _status = status;
        _error = null;
      });
      if (status.isApproved) {
        await Auth.resolve();
        // Từ giờ là dược sĩ: khoá trong chế độ này như lúc đăng nhập.
        lockPharmacistMode();
        _poll?.cancel();
        if (mounted) goRoot(context, 'p06');
      }
    } on PharmError catch (e) {
      if (!mounted) return;
      // Đã có trạng thái thật thì giữ nó và chỉ báo; chưa có thì cả màn là lỗi.
      if (_status == null) {
        setState(() => _error = e.message);
      } else if (!quiet) {
        notify(context, e.message, bad: true);
      }
    } finally {
      _reading = false;
      if (mounted && !quiet) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    if (status == null) {
      return PScreen(
        top: PharmTopBar(
          kicker: 'Chờ thẩm định',
          title: 'Trạng thái hồ sơ',
          trailing: 'Bước 5/5',
          back: true,
          onBack: () => back(context),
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
          title: 'Hồ sơ cần bổ sung',
          trailing: 'Bước 5/5',
          back: true,
          onBack: () => back(context),
        ),
        padding: const EdgeInsets.all(T.pageH),
        body: gap(18, [
          steps(5, of: 5),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              microLabel('Ghi chú của quản trị viên'),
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
    final reason = status.reason?.trim();
    final description = reason != null && reason.isNotEmpty
        ? reason
        : rejected ? null : 'Quản trị viên đang xem xét hồ sơ của bạn.';
    return PScreen(
      top: PharmTopBar(
        kicker: rejected ? 'Bị từ chối' : 'Chờ thẩm định',
        title: rejected ? 'Hồ sơ chưa được duyệt' : 'Hồ sơ đang được thẩm định',
        trailing: 'Bước 5/5',
        back: true,
        onBack: () => back(context),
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
              if (description != null) ...[
                const SizedBox(height: 8),
                Text(
                  description,
                  textAlign: TextAlign.center,
                  style: serif(14, color: T.n700, height: 1.45),
                ),
              ],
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
                  title: 'Kiểm tra giấy tờ',
                  subtitle: 'Đã hoàn tất'),
              StepRow(
                  icon: rejected
                      ? PhosphorIconsDuotone.xCircle
                      : PhosphorIconsDuotone.circleDashed,
                  iconColor: rejected ? T.red : T.primary,
                  title: 'Đối chiếu chứng chỉ hành nghề',
                  subtitle: rejected ? 'Bị từ chối' : 'Đang thẩm định',
                  subColor: rejected ? T.redDeep : T.deep),
              const StepRow(
                  icon: PhosphorIconsDuotone.circle,
                  iconColor: T.n400,
                  title: 'Xác minh thông tin nhận tiền',
                  titleColor: T.n600,
                  subtitle: 'Chờ xác minh'),
              const StepRow(
                  icon: PhosphorIconsDuotone.circle,
                  iconColor: T.n400,
                  title: 'Cấp quyền dược sĩ',
                  titleColor: T.n600,
                  subtitle: 'Sau khi hồ sơ được duyệt',
                  last: true),
            ],
          ),
        ),
        rejected
            ? const Panel.alert(
                'Bạn có thể chỉnh sửa và nộp lại hồ sơ.')
            : const Panel.neutral(
                'Màn hình này tự cập nhật khi có kết quả.'),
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
