import 'dart:math' as math;

// Group A — Registration & vetting (UC-PHAR-01, 02 · UC 07/06/08).
// DFOI-23 (nộp hồ sơ + tải giấy tờ) chạy thật ở đây: Storage giữ giấy tờ,
// trạng thái Chờ/Duyệt/Từ chối được phân giải ở tầng ứng dụng
// (`data/session.dart`). Không có p01/p02: đăng nhập chỉ có một cổng là S02
// của app người dùng — xem `mode_switch.dart`.
import '../../core/widgets/date_wheel.dart';
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../features/address/address_book.dart' show AdminUnit, AddressBook, addressBook;
import '../../screens/address/address_book_views.dart' show pickAdminUnit;
import '../../mode_switch.dart' show leaveToUserApp, lockPharmacistMode;
import '../data/backend.dart';
import '../data/pharmacist_repo.dart';
import '../data/picker.dart';
import '../data/rules.dart';
import '../data/session.dart';
import '../design.dart';
import '../fireworks.dart';
import 'account.dart' show P41Terms;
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
        const RequiredLegend(),
        Field.input('Họ và tên trên chứng chỉ',
            controller: _name,
            required: true,
            hint: 'Trần Minh Khoa',
            onChanged: (_) => setState(() {})),
        Field.input('Số CCHN',
            controller: _licence,
            required: true,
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
            controller: _issuer,
            required: true, hint: 'Sở Y tế Đà Nẵng', onChanged: (_) => setState(() {})),
        GestureDetector(
          key: const Key('licence-issued-on'),
          behavior: HitTestBehavior.opaque,
          onTap: _pickIssuedOn,
          child: AbsorbPointer(
            child: Field.input('Ngày cấp CCHN',
                controller: _issuedOn,
                required: true,
                hint: 'dd/mm/yyyy',
                readOnly: true,
                helper: 'Ngày ghi ở dòng "có hiệu lực từ ngày" trên chứng chỉ',
                suffix: const PhosphorIcon(PhosphorIconsDuotone.calendarBlank, size: 17, color: T.primary)),
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const FieldLabel('Chuyên môn', required: true),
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

/// Bước 2/5 · Nhà thuốc. Địa chỉ chọn tỉnh/thành → xã/phường từ danh mục hành chính (156/157) rồi gõ số nhà;
/// mọi ô đều bắt buộc và có luật riêng (tên, SĐT, số GPP, logo ≤ 5 MB).
class PharmacyApplicationStep extends StatefulWidget {
  const PharmacyApplicationStep({super.key, this.book, this.pickLogo});

  /// Thay danh mục hành chính / bộ chọn ảnh trong test.
  final AddressBook? book;
  final Future<PickedDoc?> Function(BuildContext context)? pickLogo;

  @override
  State<PharmacyApplicationStep> createState() => _PharmacyApplicationStepState();
}

class _PharmacyApplicationStepState extends State<PharmacyApplicationStep> {
  final _draft = ApplicationDraft.current;
  late final AddressBook _book = widget.book ?? addressBook;
  late final _name = TextEditingController(text: _draft.pharmacyName);
  late final _street = TextEditingController(text: _draft.pharmacyStreet);
  late final _phone = TextEditingController(text: _draft.pharmacyPhone);
  late final _gpp = TextEditingController(text: _draft.pharmacyGppNumber);
  bool _attempted = false;
  bool _picking = false;
  String? _logoError;

  @override
  void initState() {
    super.initState();
    _resolveLegacyAddress();
  }

  @override
  void dispose() {
    for (final controller in [_name, _street, _phone, _gpp]) {
      controller.dispose();
    }
    super.dispose();
  }

  /// Hồ sơ gửi lại chỉ còn chuỗi địa chỉ: khớp tên xã/tỉnh với danh mục, không khớp thì để người dùng chọn lại.
  Future<void> _resolveLegacyAddress() async {
    final p = _draft.pharmacyProvince, w = _draft.pharmacyWard;
    if (p == null || p.code.isNotEmpty) return;
    AdminUnit? province, ward;
    try {
      province = (await _book.provinces()).where((u) => u.name == p.name).firstOrNull;
      if (province != null && w != null) {
        ward = (await _book.wards(province.code)).where((u) => u.name == w.name).firstOrNull;
      }
    } catch (_) {
      // Không tải được danh mục: bỏ phần đọc lại, người dùng chọn lại tỉnh/xã.
    }
    if (!mounted) return;
    setState(() {
      _draft
        ..pharmacyProvince = province
        ..pharmacyWard = ward;
      _update();
    });
  }

  void _update() {
    _draft
      ..pharmacyName = _name.text
      ..pharmacyStreet = _street.text
      ..pharmacyPhone = _phone.text
      ..pharmacyGppNumber = _gpp.text
      ..composePharmacyAddress();
  }

  void _changed(String _) => setState(_update);

  Future<void> _pickProvince() async {
    final p = await pickAdminUnit(
      context,
      title: 'Chọn tỉnh/thành phố',
      load: _book.provinces,
      keyPrefix: 'pharmacy-province',
    );
    if (p == null || !mounted || p.code == _draft.pharmacyProvince?.code) return;
    setState(() {
      _draft
        ..pharmacyProvince = p
        ..pharmacyWard = null;
      _update();
    });
  }

  Future<void> _pickWard() async {
    final province = _draft.pharmacyProvince;
    if (province == null || province.code.isEmpty) return;
    final w = await pickAdminUnit(
      context,
      title: 'Chọn xã/phường',
      load: () => _book.wards(province.code),
      keyPrefix: 'pharmacy-ward',
    );
    if (w == null || !mounted) return;
    setState(() {
      _draft.pharmacyWard = w;
      _update();
    });
  }

  Future<void> _pickLogo() async {
    setState(() => _picking = true);
    try {
      final image = await (widget.pickLogo?.call(context) ?? askForDoc(context, title: 'Logo nhà thuốc'));
      if (!mounted || image == null) return;
      final problem = image.imageProblem;
      if (problem != null) {
        setState(() => _logoError = problem);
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

  // Lỗi "bắt buộc" chỉ hiện sau lần bấm Tiếp tục đầu tiên; lỗi định dạng hiện ngay khi đã gõ.
  String? get _nameError {
    final error = pharmacyNameError(_name.text);
    if (_attempted) return error;
    return _name.text.trim().runes.length > 150 ? error : null;
  }

  String? get _provinceError =>
      _attempted && _draft.pharmacyProvince?.code.isNotEmpty != true ? 'Chọn tỉnh/thành phố.' : null;

  String? get _wardError => _attempted && _draft.pharmacyWard == null ? 'Chọn xã/phường.' : null;

  String? get _streetError {
    final v = _street.text.trim();
    if (v.runes.length > 200) return 'Tối đa 200 ký tự.';
    if (!_attempted) return null;
    if (v.isEmpty) return 'Nhập số nhà, tên đường.';
    if (v.runes.length < 3) return 'Địa chỉ quá ngắn.';
    return null;
  }

  String? get _phoneError {
    final v = _phone.text.trim();
    if (v.isEmpty) return _attempted ? 'Nhập số điện thoại nhà thuốc.' : null;
    return isValidPharmacyPhone(v) ? null : 'Số di động 10 số hoặc số bàn 11 số, bắt đầu bằng 0.';
  }

  String? get _gppError {
    final v = _gpp.text.trim();
    if (v.isEmpty) return _attempted ? 'Nhập số giấy chứng nhận GPP.' : null;
    return isValidGppNumber(v) ? null : 'Định dạng chưa đúng, ví dụ 1234/HCM-GPP hoặc 56/GPP';
  }

  String? get _logoProblem =>
      _logoError ?? (_attempted && _draft.pharmacyLogo == null ? 'Cần tải logo nhà thuốc.' : null);

  /// Đủ và đúng mọi ô bắt buộc — như p03, nút Tiếp tục mờ tới khi đúng điều này.
  bool get _complete {
    final street = _street.text.trim().runes.length;
    return pharmacyNameError(_name.text) == null &&
        _draft.pharmacyProvince?.code.isNotEmpty == true &&
        _draft.pharmacyWard != null &&
        street >= 3 &&
        street <= 200 &&
        isValidPharmacyPhone(_phone.text) &&
        isValidGppNumber(_gpp.text) &&
        _draft.pharmacyLogo != null &&
        _logoError == null &&
        _draft.pharmacyComplete;
  }

  void _continue() {
    setState(() {
      _attempted = true;
      _update();
    });
    final ok =
        _nameError == null &&
        _provinceError == null &&
        _wardError == null &&
        _streetError == null &&
        _phoneError == null &&
        _gppError == null &&
        _logoProblem == null &&
        _draft.pharmacyComplete;
    if (!ok) {
      notify(context, 'Vui lòng kiểm tra lại các trường bắt buộc.', bad: true);
      return;
    }
    go(context, 'p04');
  }

  @override
  Widget build(BuildContext context) {
    final province = _draft.pharmacyProvince;
    final provinceReady = province != null && province.code.isNotEmpty;
    final logo = _draft.pharmacyLogo;
    return PScreen(
      top: PharmTopBar(
        kicker: 'Hồ sơ hành nghề',
        title: 'Nhà thuốc',
        trailing: 'Bước 2/5',
        back: true,
        onBack: () => back(context),
      ),
      padding: const EdgeInsets.fromLTRB(T.pageH, 18, T.pageH, 16),
      body: gap(15, [
        steps(2, of: 5),
        const RequiredLegend(),
        Field.input(
          'Tên nhà thuốc',
          key: const ValueKey('pharmacy-name'),
          controller: _name,
          hint: 'Nhà thuốc An Dược',
          required: true,
          onChanged: _changed,
          error: _nameError,
        ),
        PickerField(
          'Tỉnh/thành phố',
          key: const ValueKey('pharmacy-province'),
          value: provinceReady ? province.name : null,
          hint: 'Chọn tỉnh/thành phố',
          required: true,
          onTap: _pickProvince,
          error: _provinceError,
        ),
        PickerField(
          'Xã/phường/đặc khu',
          key: const ValueKey('pharmacy-ward'),
          value: _draft.pharmacyWard?.name,
          hint: provinceReady ? 'Chọn xã/phường' : 'Chọn tỉnh/thành phố trước',
          required: true,
          onTap: provinceReady ? _pickWard : null,
          error: _wardError,
        ),
        Field.input(
          'Số nhà, tên đường',
          key: const ValueKey('pharmacy-street'),
          controller: _street,
          hint: '12 Nguyễn Văn Linh',
          required: true,
          onChanged: _changed,
          error: _streetError,
        ),
        Field.input(
          'Số điện thoại',
          key: const ValueKey('pharmacy-phone'),
          controller: _phone,
          hint: '0236 3812 345',
          keyboardType: TextInputType.phone,
          required: true,
          onChanged: _changed,
          error: _phoneError,
        ),
        Field.input(
          'Số GPP',
          key: const ValueKey('pharmacy-gpp'),
          controller: _gpp,
          hint: '1234/HCM-GPP',
          required: true,
          onChanged: _changed,
          helper: 'Số trên Giấy chứng nhận "Thực hành tốt cơ sở bán lẻ thuốc"',
          error: _gppError,
          suffix: _gpp.text.trim().isNotEmpty && isValidGppNumber(_gpp.text)
              ? const PhosphorIcon(PhosphorIconsDuotone.sealCheck, size: 17, color: T.primary)
              : null,
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 132,
              child: DocPhotoTile(
                key: const ValueKey('pharmacy-logo'),
                title: 'Logo nhà thuốc',
                required: true,
                doc: logo,
                icon: PhosphorIconsRegular.storefront,
                aspectRatio: 1,
                busy: _picking,
                error: _logoProblem != null,
                onTap: _picking ? null : _pickLogo,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 30),
                child: Text(
                  logo == null
                      ? 'Logo hiện trên hồ sơ công khai của bạn. Ảnh vuông, JPG/PNG/WEBP, tối đa 5 MB.'
                      : 'Chạm vào ảnh để thay logo khác.',
                  style: serif(13, color: T.n700, height: 1.45),
                ),
              ),
            ),
          ],
        ),
        ErrorNote(_logoProblem),
      ]),
      footer: Btn('Tiếp tục · Tải giấy tờ', enabled: !_picking && _complete, onTap: _continue),
    );
  }
}

/// Ảnh hồ sơ hiển thị chính: ô trống có biểu tượng + gợi ý, đã chọn thì ảnh phủ kín ô. `masked` phủ lớp xám
/// lên ảnh (CCCD) để không lộ số giấy tờ khi người khác nhìn màn hình; xem rõ khi chạm mở.
class DocPhotoTile extends StatelessWidget {
  final String title;
  final bool required;
  final PickedDoc? doc;
  final IconData icon;
  final double aspectRatio;
  final bool masked;
  final bool busy;
  final bool error;
  final String hint;
  final VoidCallback? onTap;
  final VoidCallback? onRemove;
  final String? removeTooltip;

  /// Đang đọc ảnh: 0..1 hiện thanh tiến độ + phần trăm ở đáy ô, chạm bị khoá. `null` = không tải gì.
  final double? progress;

  const DocPhotoTile({
    super.key,
    required this.title,
    required this.doc,
    required this.icon,
    this.required = false,
    this.aspectRatio = 4 / 3,
    this.masked = false,
    this.busy = false,
    this.error = false,
    this.hint = 'Chụp hoặc chọn ảnh',
    this.onTap,
    this.onRemove,
    this.removeTooltip,
    this.progress,
  });

  @override
  Widget build(BuildContext context) {
    final picked = doc;
    final radius = BorderRadius.circular(16);
    // Ô nhỏ (CCCD hai cột) với chữ phóng to: co cả khối lại thay vì tràn.
    Widget fit(Widget child) => LayoutBuilder(
      builder: (context, box) => Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: SizedBox(width: math.max(box.maxWidth - 16, 40), child: child),
        ),
      ),
    );
    final empty = fit(
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: const BoxDecoration(color: T.tint, shape: BoxShape.circle),
            child: busy
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: T.primary),
                  )
                : Icon(icon, size: 22, color: T.primary),
          ),
          const SizedBox(height: 8),
          Text(
            hint,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: serif(13, weight: FontWeight.w600, color: T.primary),
          ),
          Text('≤ 5 MB', style: serif(13, color: T.n600)),
        ],
      ),
    );
    final image = picked == null
        ? empty
        : Stack(
            fit: StackFit.expand,
            children: [
              Image.memory(
                picked.bytes,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                cacheWidth: 720,
                errorBuilder: (_, _, _) => Center(child: Icon(icon, size: 28, color: T.n600)),
              ),
              if (masked)
                ColoredBox(
                  key: const ValueKey('doc-mask'),
                  color: const Color(0xB3575C5A),
                  child: fit(
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(PhosphorIconsFill.eyeSlash, size: 24, color: Colors.white),
                        const SizedBox(height: 4),
                        Text(
                          'Đã che · chạm để xem',
                          textAlign: TextAlign.center,
                          style: serif(13, weight: FontWeight.w600, color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                ),
              Positioned(
                left: 6,
                bottom: 6,
                right: 6,
                child: Align(
                  alignment: Alignment.bottomLeft,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(color: T.primary, borderRadius: BorderRadius.circular(99)),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(PhosphorIconsBold.check, size: 13, color: Colors.white),
                          const SizedBox(width: 4),
                          Text(
                            'Đã chọn',
                            style: serif(13, weight: FontWeight.w600, color: Colors.white),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FieldLabel(title, required: required, error: error),
        const SizedBox(height: 8),
        Semantics(
          button: true,
          image: picked != null,
          label: progress != null
              ? '$title, đang tải ảnh ${(progress! * 100).round()} phần trăm'
              : picked == null
                  ? '$title, $hint'
                  : '$title, đã chọn ảnh. Chạm để xem hoặc thay',
          excludeSemantics: true,
          child: AspectRatio(
            aspectRatio: aspectRatio,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Material(
                  color: picked == null ? T.shell : T.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: radius,
                    side: BorderSide(
                      color: error ? T.red : (picked == null ? T.line : T.primary),
                      width: error || picked != null ? 1.5 : 1,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(onTap: progress == null ? onTap : null, child: image),
                ),
                if (progress case final value?)
                  Positioned(
                    left: 8,
                    right: 8,
                    bottom: 8,
                    child: Container(
                      key: const ValueKey('doc-progress'),
                      padding: const EdgeInsets.fromLTRB(10, 7, 10, 8),
                      decoration: BoxDecoration(
                        color: T.shell.withValues(alpha: .94),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('Đang tải ảnh ${(value * 100).round()}%',
                              style: serif(13, weight: FontWeight.w600, color: T.ink)),
                        ),
                        const SizedBox(height: 5),
                        LinearProgressIndicator(
                          value: value,
                          minHeight: 5,
                          borderRadius: BorderRadius.circular(3),
                          color: T.primary,
                          backgroundColor: T.n200,
                        ),
                      ]),
                    ),
                  ),
                if (picked != null && onRemove != null)
                  Positioned(
                    top: 4,
                    right: 4,
                    child: Material(
                      color: Colors.white,
                      shape: const CircleBorder(),
                      child: IconButton(
                        tooltip: removeTooltip ?? 'Bỏ ảnh',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(PhosphorIconsRegular.x, size: 17, color: T.ink),
                        onPressed: onRemove,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// 04 · Giấy tờ của hồ sơ. Ảnh chỉ nằm trong bản nháp cho đến khi nộp.
class P04DocumentUpload extends StatefulWidget {
  const P04DocumentUpload({super.key, this.pickDocument});

  /// Thay bộ chọn ảnh trong test. `onProgress` nhận 0..1 trong lúc đọc tệp; ném [DocTooLargeException] khi > 5 MB.
  final Future<PickedDoc?> Function(BuildContext context, String title, void Function(double) onProgress)?
      pickDocument;

  @override
  State<P04DocumentUpload> createState() => _P04DocumentUploadState();
}

class _P04DocumentUploadState extends State<P04DocumentUpload> {
  final _draft = ApplicationDraft.current;

  /// Ô đang đọc ảnh (theo tiêu đề) và tiến độ 0..1 — một ô một lúc.
  String? _loading;
  double _progress = 0;

  Future<void> _pickOne(void Function(PickedDoc) assign, String title) async {
    if (_loading != null) return;
    void onProgress(double value) {
      if (mounted) {
        setState(() {
          _loading = title;
          _progress = value;
        });
      }
    }

    PickedDoc? doc;
    try {
      doc = await (widget.pickDocument?.call(context, title, onProgress) ??
          askForDoc(context, title: title, original: true, onProgress: onProgress));
    } on DocTooLargeException catch (e) {
      if (mounted) notify(context, e.message, bad: true);
      return;
    } catch (_) {
      if (mounted) notify(context, 'Không đọc được ảnh. Vui lòng thử lại.', bad: true);
      return;
    } finally {
      if (mounted) setState(() => _loading = null);
    }
    final picked = doc;
    if (picked == null || !mounted) return;
    // Mọi ảnh hồ sơ ≤ 5 MB và đúng định dạng — chặn ngay lúc chọn, không đợi tới lúc nộp.
    final problem = picked.imageProblem;
    if (problem != null) {
      notify(context, problem, bad: true);
      return;
    }
    setState(() => assign(picked));
  }

  Future<void> _preview(String title, PickedDoc doc, {VoidCallback? replace}) async {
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
                const SizedBox(height: 12),
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * .55),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: InteractiveViewer(
                      child: Image.memory(
                        doc.bytes,
                        fit: BoxFit.contain,
                        semanticLabel: title,
                        errorBuilder: (_, _, _) => const Panel.neutral('Ảnh này chưa xem trước được.'),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                if (replace != null) Btn('Thay ảnh', onTap: () => Navigator.pop(sheet, true)),
                TextButton(onPressed: () => Navigator.pop(sheet), child: const Text('Đóng')),
              ],
            ),
          ),
        ),
      ),
    );
    if (change == true && mounted) replace?.call();
  }

  Widget _tile(
    String title,
    PickedDoc? doc,
    void Function(PickedDoc) assign, {
    required IconData icon,
    double aspectRatio = 4 / 3,
    bool masked = false,
    String hint = 'Chụp hoặc chọn ảnh',
  }) {
    void pick() => _pickOne(assign, title);
    return DocPhotoTile(
      key: ValueKey('doc-$title'),
      title: title,
      required: true,
      doc: doc,
      icon: icon,
      aspectRatio: aspectRatio,
      masked: masked,
      hint: hint,
      progress: _loading == title ? _progress : null,
      onTap: doc == null ? pick : () => _preview(title, doc, replace: pick),
    );
  }

  Widget _requiredDocuments() {
    final selected = [_draft.certificate, _draft.idFront, _draft.idBack, _draft.portrait].nonNulls.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHead('Giấy tờ bắt buộc'),
        Text('Đã chọn $selected/4 ảnh', style: serif(13, color: T.n700)),
        const SizedBox(height: 7),
        ExcludeSemantics(
          child: LinearProgressIndicator(
            value: selected / 4,
            minHeight: 4,
            borderRadius: BorderRadius.circular(2),
            color: T.primary,
            backgroundColor: T.n200,
          ),
        ),
        const SizedBox(height: 14),
        _tile(
          'Chứng chỉ hành nghề (CCHN)',
          _draft.certificate,
          (d) => _draft.certificate = d,
          icon: PhosphorIconsRegular.certificate,
          aspectRatio: 3 / 2,
          hint: 'Chụp rõ cả trang chứng chỉ',
        ),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _tile(
                'Mặt trước căn cước',
                _draft.idFront,
                (d) => _draft.idFront = d,
                icon: PhosphorIconsRegular.identificationCard,
                aspectRatio: 1.58,
                masked: true,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _tile(
                'Mặt sau căn cước',
                _draft.idBack,
                (d) => _draft.idBack = d,
                icon: PhosphorIconsRegular.identificationCard,
                aspectRatio: 1.58,
                masked: true,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            const Icon(PhosphorIconsRegular.eyeSlash, size: 15, color: T.n700),
            const SizedBox(width: 6),
            Expanded(
              child: Text('Ảnh căn cước được che mờ trên màn hình này.', style: serif(13, color: T.n700)),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _tile(
                'Ảnh chân dung',
                _draft.portrait,
                (d) => _draft.portrait = d,
                icon: PhosphorIconsRegular.userFocus,
                aspectRatio: 3 / 4,
                hint: 'Chính diện, nền sáng',
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 30),
                child: Text(
                  'Dùng trên hồ sơ công khai để bệnh nhân nhận ra bạn. Không đeo kính râm, khẩu trang.',
                  style: serif(13, color: T.n700, height: 1.45),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _extraCertificates() {
    final extras = _draft.extraCertificates;
    void add() =>
        _pickOne((doc) => _draft.extraCertificates = [..._draft.extraCertificates, doc], 'Chứng chỉ chuyên môn');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHead('Chứng chỉ chuyên môn'),
        Text('Không bắt buộc', style: serif(13, color: T.n700)),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            final width = (constraints.maxWidth - 12) / 2;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final (index, doc) in extras.indexed)
                  SizedBox(
                    width: width,
                    child: DocPhotoTile(
                      title: 'Chứng chỉ ${index + 1}',
                      doc: doc,
                      icon: PhosphorIconsRegular.certificate,
                      onTap: () => _preview('Chứng chỉ chuyên môn ${index + 1}', doc),
                      removeTooltip: 'Bỏ ảnh chứng chỉ ${index + 1}',
                      onRemove: () => setState(() => _draft.extraCertificates = [...extras]..removeAt(index)),
                    ),
                  ),
                SizedBox(
                  width: width,
                  child: DocPhotoTile(
                    key: const ValueKey('doc-extra-add'),
                    title: 'Thêm chứng chỉ',
                    doc: null,
                    icon: PhosphorIconsRegular.plus,
                    hint: 'Thêm ảnh chứng chỉ',
                    progress: _loading == 'Chứng chỉ chuyên môn' ? _progress : null,
                    onTap: add,
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => PScreen(
    top: PharmTopBar(kicker: '', title: 'Tải bằng cấp & giấy tờ', back: true, onBack: () => back(context)),
    body: PharmTabContent(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Bước 3/5',
            style: serif(13, color: T.n700, weight: FontWeight.w600),
          ),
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
                  Text('Chuẩn bị ảnh giấy tờ', style: serif(16, weight: FontWeight.w700)),
                  const SizedBox(height: 5),
                  Text(
                    'Ảnh rõ, đủ bốn góc, JPG/PNG/WEBP và tối đa 5 MB mỗi ảnh.',
                    style: serif(14, color: T.n700, height: 1.4),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          const RequiredLegend(),
          const SizedBox(height: 4),
          _requiredDocuments(),
          const SizedBox(height: 18),
          _extraCertificates(),
          const SizedBox(height: 16),
          const Panel.neutral('Chỉ người thẩm định được xem ảnh giấy tờ của bạn.', icon: PhosphorIconsRegular.lock),
        ],
      ),
    ),
    footer: PharmTabContent(
      // Điều khoản là bước riêng: chưa đồng ý (vào thẳng p03, không qua wizard tài khoản p50) thì qua P41 rồi
      // mới tới p44; đã đồng ý (wizard tài khoản, hoặc hồ sơ gửi lại) thì thẳng p44.
      child: Btn('Tiếp tục',
          enabled: _draft.step2Complete,
          onTap: () => go(context, _draft.termsAccepted ? 'p44' : 'p41', _draft.termsAccepted ? null : P41Terms.application)),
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
            const SizedBox(height: 9),
            _homeButton(context),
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
                'Bạn sẽ nhận thông báo khi có kết quả.'),
      ]),
      footer: Column(
        children: [
          if (rejected)
            Btn('Nộp lại hồ sơ', onTap: () => goRoot(context, 'p03'))
          else
            Btn('Kiểm tra lại trạng thái', busy: _busy, onTap: _refresh),
          const SizedBox(height: 9),
          _homeButton(context),
        ],
      ),
    );
  }

  // DFOI-482: chờ duyệt / cần bổ sung / bị từ chối vẫn là User — màn trạng thái luôn có lối về app người dùng.
  static Widget _homeButton(BuildContext context) => Btn('Về DrFamilyOi',
      bg: Colors.transparent,
      fg: T.ink,
      border: T.ink,
      pad: 12,
      size: 13.5,
      onTap: () => leaveToUserApp(Navigator.of(context, rootNavigator: true)));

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

  Widget _identity(PharmSession session) => FutureBuilder<PharmProfile>(
    future: _profile,
    builder: (context, snap) {
      // DFOI-420: không bao giờ hiện hồ sơ mẫu — đang tải / lỗi + Thử lại.
      final profile = snap.data;
      final name = session.fullName.isNotEmpty ? session.fullName : profile?.fullName ?? '';
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: T.onInk14,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: T.onInk22),
        ),
        child: Row(
          children: [
            Avatar(
              session.initials,
              size: 54,
              fill: T.primary,
              border: T.accent,
              text: T.onInk,
              url: session.avatarUrl,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          'DS. $name',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: serif(17, weight: FontWeight.w700, color: T.onInk),
                        ),
                      ),
                      const SizedBox(width: 6),
                      const PhosphorIcon(PhosphorIconsDuotone.sealCheck, size: 18, color: T.accent),
                    ],
                  ),
                  const SizedBox(height: 4),
                  if (profile != null)
                    Text(
                      'CCHN ${profile.licenceNumber} · '
                      '${profile.specialties.isEmpty ? 'Dược lâm sàng' : profile.specialties.first}',
                      style: serif(13, color: T.accent, weight: FontWeight.w600),
                    )
                  else if (snap.hasError)
                    GestureDetector(
                      key: const ValueKey('p06-retry'),
                      onTap: () => setState(() {
                        _profile = PharmacistRepo.profile();
                      }),
                      child: Text(
                        'Không tải được hồ sơ · Thử lại',
                        style: serif(12.5, color: T.accent, weight: FontWeight.w600),
                      ),
                    )
                  else
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2, color: T.accent),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: currentSession,
    builder: (context, session, _) => Stack(
      children: [
        PScreen(
          bg: T.ink,
          top: const InkHeaderBare(),
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 16),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Center(child: _CelebrationLogo()),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(PhosphorIconsFill.confetti, size: 18, color: T.accent),
                  const SizedBox(width: 6),
                  Text(
                    'Chúc mừng!',
                    style: serif(15, weight: FontWeight.w700, color: T.accent),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Đã xác thực hành nghề',
                textAlign: TextAlign.center,
                style: serif(31, weight: FontWeight.w700, height: 1.12, spacing: -.6, color: T.onInk),
              ),
              const SizedBox(height: 8),
              Text(
                'Hồ sơ của bạn đã được quản trị viên duyệt. Chào mừng bạn đến với đội ngũ dược sĩ DrFamilyOi.',
                textAlign: TextAlign.center,
                style: serif(14, color: T.onInk78, height: 1.5),
              ),
              const SizedBox(height: 22),
              _identity(session),
              const SizedBox(height: 12),
              // Hàng thống kê: không dùng IntrinsicHeight — số serif 22 + đơn vị 12 cao hơn
              // chiều cao nó tính ra ~2 px (tràn đáy). Mỗi ô tự co theo nội dung, có minHeight chung.
              Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: T.onInk22),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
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
                    Expanded(child: _darkStat('Ngày trả tiền', '05', ' hằng tháng', left: 13)),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              RichText(
                textAlign: TextAlign.center,
                text: TextSpan(
                  style: serif(13.5, height: 1.6, color: T.onInk78),
                  children: [
                    const TextSpan(text: 'Bạn đã có thể nhận tư vấn. Khi bật '),
                    TextSpan(
                      text: 'Trong ca',
                      style: serif(13.5, weight: FontWeight.w600, height: 1.6, color: T.onInk),
                    ),
                    const TextSpan(
                      text:
                          ', bệnh nhân thấy bạn màu xanh và gọi được ngay. Lịch hẹn thì chạy theo khung giờ bạn cấu hình.',
                    ),
                  ],
                ),
              ),
            ],
          ),
          footer: Column(
            children: [
              Btn('Vào ca đầu tiên', bg: T.accent, fg: T.deep, pad: 15, onTap: () => goRoot(context, 'p11')),
              const SizedBox(height: 9),
              Btn(
                'Đặt lịch trực trước',
                bg: Colors.transparent,
                fg: T.onInk,
                border: T.onInk45,
                pad: 12,
                size: 13.5,
                onTap: () => go(context, 'p10', AvailabilityOrigin.onboarding),
              ),
            ],
          ),
        ),
        const Positioned.fill(child: Fireworks()),
      ],
    ),
  );

  static const double _statHeight = 72;

  static Widget _darkStat(String label, String value, String unit, {double left = 2}) => Container(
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
            style: serif(22, weight: FontWeight.w600, color: T.onInk, tabular: true),
            children: [
              TextSpan(
                text: unit,
                style: serif(12, color: T.onInk60),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Logo trong vòng sáng, có dấu xác thực — tâm điểm của p06. Vòng ngoài "thở" nhẹ một lượt khi mở màn.
class _CelebrationLogo extends StatelessWidget {
  const _CelebrationLogo();

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: .6, end: 1),
    duration: const Duration(milliseconds: 700),
    curve: Curves.easeOutBack,
    builder: (context, k, child) => Transform.scale(scale: k, child: child),
    child: SizedBox(
      width: 132,
      height: 132,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(colors: [T.accent.withValues(alpha: .35), T.accent.withValues(alpha: 0)]),
            ),
          ),
          Container(
            width: 104,
            height: 104,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: T.accent.withValues(alpha: .55), width: 1.5),
            ),
          ),
          Container(
            width: 88,
            height: 88,
            padding: const EdgeInsets.all(14),
            decoration: const BoxDecoration(color: T.onInk, shape: BoxShape.circle),
            child: Image.asset(
              'assets/images/logo.png',
              fit: BoxFit.contain,
              semanticLabel: 'DrFamilyOi',
              errorBuilder: (_, _, _) =>
                  const PhosphorIcon(PhosphorIconsDuotone.firstAidKit, size: 40, color: T.primary),
            ),
          ),
          Positioned(
            right: 18,
            bottom: 18,
            child: Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: T.accent,
                shape: BoxShape.circle,
                border: Border.all(color: T.ink, width: 3),
              ),
              child: const Icon(PhosphorIconsBold.check, size: 17, color: T.deep),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Status bar alone on ink — for full-bleed dark screens with no top bar.
class InkHeaderBare extends StatelessWidget {
  const InkHeaderBare({super.key});
  @override
  Widget build(BuildContext context) => Container(color: T.ink, child: const StatusBar());
}
