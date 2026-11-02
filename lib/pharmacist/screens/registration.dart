// Group A — Registration & vetting (UC-PHAR-01, 02 · UC 07/06/08).
// DFOI-23 (nộp hồ sơ + tải giấy tờ) chạy thật ở đây: Storage giữ giấy tờ,
// trạng thái Chờ/Duyệt/Từ chối được phân giải ở tầng ứng dụng
// (`data/session.dart`). Không có p01/p02: đăng nhập chỉ có một cổng là S02
// của app người dùng — xem `mode_switch.dart`.
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../mode_switch.dart' show lockPharmacistMode, confirmSignOutEverywhere;
import '../data/backend.dart';
import '../data/pharmacist_repo.dart';
import '../data/picker.dart';
import '../data/rules.dart';
import '../data/session.dart';
import '../design.dart';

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
  late final _workplace = TextEditingController(text: _draft.workplace);
  late final _years = TextEditingController(
      text: _draft.yearsExperience == null ? '' : '${_draft.yearsExperience}');
  late final _fee = TextEditingController(
      text: _draft.proposedFeeVnd == null ? '' : '${_draft.proposedFeeVnd}');

  static const _allSpecialties = [
    'Dược lâm sàng',
    'Tim mạch · Nội tiết',
    'Nhi khoa',
    'Ung thư',
    'Sản phụ khoa',
  ];

  @override
  void dispose() {
    for (final c in [_name, _licence, _issuer, _workplace, _years, _fee]) {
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
      ..yearsExperience = int.tryParse(_years.text.replaceAll(RegExp(r'\D'), ''))
      ..proposedFeeVnd = parseFee(_fee.text);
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
                ? const PhosphorIcon(PhosphorIconsDuotone.sealCheck,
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
        Builder(builder: (context) {
          final fee = parseFee(_fee.text);
          final typed = _fee.text.trim().isNotEmpty;
          return Field.input('Giá tư vấn đề xuất (₫/phiên)',
              controller: _fee,
              hint: '50000',
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() {}),
              error: typed ? feeError(fee) : null,
              helper: fee != null && feeError(fee) == null
                  ? 'Bạn nhận 70%: ${vnd(takeHomeVnd(fee))} / phiên'
                  : 'Tối thiểu 50.000 ₫, bước 1.000 ₫. Admin đồng ý giá khi duyệt hồ sơ.');
        }),
      ]),
      footer: Btn('Tiếp tục · Tải giấy tờ',
          enabled: _name.text.trim().isNotEmpty &&
              licenceOk &&
              _draft.specialties.isNotEmpty &&
              feeError(parseFee(_fee.text)) == null,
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
class P05PendingReview extends StatefulWidget {
  const P05PendingReview({super.key});
  @override
  State<P05PendingReview> createState() => _P05PendingReviewState();
}

class _P05PendingReviewState extends State<P05PendingReview> {
  ApplicationStatus _status = ApplicationStatus.sample;
  bool _busy = false;
  late final _fee = TextEditingController();
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _fee.dispose();
    super.dispose();
  }

  Future<void> _resubmit() async {
    final fee = parseFee(_fee.text);
    if (feeError(fee) != null) return;
    setState(() => _sending = true);
    try {
      await PharmacistRepo.resubmitApplication(fee!);
      await Auth.resolve();
      await _refresh();
    } on PharmError catch (e) {
      if (mounted) notify(context, e.message, bad: true);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _refresh() async {
    setState(() => _busy = true);
    try {
      final status = await PharmacistRepo.applicationStatus();
      if (!mounted) return;
      setState(() => _status = status);
      if (status.isChangesRequested && _fee.text.isEmpty && status.proposedFeeVnd != null) {
        _fee.text = '${status.proposedFeeVnd}';
      }
      if (status.isApproved) {
        await Auth.resolve();
        // Từ giờ là dược sĩ: khoá trong chế độ này như lúc đăng nhập.
        lockPharmacistMode();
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
    if (_status.isChangesRequested) {
      final fee = parseFee(_fee.text);
      final typed = _fee.text.trim().isNotEmpty;
      return PScreen(
        top: PharmTopBar(
          kicker: 'Changes requested · UC 16',
          title: 'Admin cần bạn bổ sung',
          trailing: 'Bước 4/4',
          back: true,
          onBack: () => back(context),
        ),
        padding: const EdgeInsets.all(T.pageH),
        body: gap(18, [
          steps(4, of: 4),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              microLabel('Ghi chú của Admin'),
              const SizedBox(height: 6),
              Text(
                _status.reason ?? '',
                style: serif(13.5, color: T.n700, height: 1.55),
              ),
            ],
          ),
          Field.input('Giá tư vấn đề xuất (₫/phiên)',
              controller: _fee,
              hint: '50000',
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() {}),
              error: typed ? feeError(fee) : null,
              helper: fee != null && feeError(fee) == null
                  ? 'Bạn nhận 70%: ${vnd(takeHomeVnd(fee))} / phiên'
                  : 'Tối thiểu 50.000 ₫, bước 1.000 ₫. Admin đồng ý giá khi duyệt hồ sơ.'),
        ]),
        footer: Column(
          children: [
            Btn('Gửi lại hồ sơ',
                busy: _sending,
                enabled: feeError(parseFee(_fee.text)) == null,
                onTap: _resubmit),
            const SizedBox(height: 9),
            Btn('Dùng DrFamilyOi trong lúc chờ',
                bg: Colors.transparent,
                fg: T.ink,
                border: T.ink,
                pad: 12,
                size: 13.5,
                onTap: () =>
                    Navigator.of(context, rootNavigator: true).maybePop()),
            const SizedBox(height: 8),
            LinkBtn('Đăng xuất', color: T.n700, onTap: () => confirmSignOutEverywhere(context)),
          ],
        ),
      );
    }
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
                  _status.reason ??
                      'Admin đối chiếu số CCHN với cơ sở dữ liệu Sở Y tế. Cho tới khi có kết quả, mỗi lần mở app bạn sẽ thấy màn này; được duyệt thì app tự chuyển vào chế độ dược sĩ.',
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
                'Trong lúc chờ, bạn vẫn là User và dùng DrFamilyOi như bình thường. Tính năng dược sĩ (trực, nhận tư vấn, thu nhập) mở khi hồ sơ được duyệt. '
                'Muốn xem lại màn này: Hồ sơ → "Hồ sơ dược sĩ đang chờ duyệt". Hồ sơ bị từ chối thì bạn vẫn giữ nguyên tài khoản User.'),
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
          const SizedBox(height: 9),
          // Chế độ dược sĩ đè lên app người dùng; pop gốc là về app đó.
          Btn(rejected ? 'Về DrFamilyOi' : 'Dùng DrFamilyOi trong lúc chờ',
              bg: Colors.transparent,
              fg: T.ink,
              border: T.ink,
              pad: 12,
              size: 13.5,
              onTap: () =>
                  Navigator.of(context, rootNavigator: true).maybePop()),
          const SizedBox(height: 8),
          LinkBtn('Đăng xuất', color: T.n700, onTap: () => confirmSignOutEverywhere(context)),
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
class P06Approved extends StatelessWidget {
  const P06Approved({super.key});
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
                          child: _darkStat('Đơn giá', '30.000', ' đ/phiên')),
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
