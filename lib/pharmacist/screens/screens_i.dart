// Group I — Payout information & records (UC 19 · 90 · 74 · 47) + settings (UC 49).
import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../mode_switch.dart' show rootNavigatorKey;
import '../data/backend.dart';
import '../data/pharmacist_repo.dart';
import '../data/picker.dart';
import '../data/rules.dart';
import '../data/session.dart';
import '../design.dart';

/// 32 · Thông tin nhận thanh toán — payout info (UC 19, BR-74).
/// A change stays unverified and unused until Admin approves it: bản đã xác
/// minh vẫn là bản dùng để trả tiền cho tới khi Admin duyệt bản mới.
class P32 extends StatefulWidget {
  const P32({super.key});
  @override
  State<P32> createState() => _P32State();
}

class _P32State extends State<P32> {
  final _bank = TextEditingController();
  final _account = TextEditingController();
  final _holder = TextEditingController();
  PickedDoc? _qr;
  PayoutAccount? _verified;
  PayoutAccount? _pending;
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

  @override
  void dispose() {
    for (final c in [_bank, _account, _holder]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final (verified, pending) = await PharmacistRepo.payoutAccounts();
      final profile = await PharmacistRepo.profile();
      if (!mounted) return;
      setState(() {
        _verified = verified;
        _pending = pending;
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

  bool get _holderTyped => _holder.text.trim().isNotEmpty;
  bool get _holderMatches =>
      payoutNameMatchesCertificate(_holder.text, _certificateName);

  bool get _canSubmit =>
      _bank.text.trim().isNotEmpty &&
      _account.text.trim().isNotEmpty &&
      _holderMatches &&
      _qr != null &&
      _confirmed &&
      _pending == null;

  Future<void> _pickQr() async {
    final doc = await askForDoc(context, title: 'Ảnh mã QR nhận tiền');
    if (doc == null || !mounted) return;
    if (doc.tooLarge) {
      notify(context, 'Ảnh QR vượt quá 5 MB.', bad: true);
      return;
    }
    setState(() => _qr = doc);
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await PharmacistRepo.proposePayoutChange(
        bankName: _bank.text,
        accountNumber: _account.text,
        accountHolderName: _holder.text,
        qr: _qr!,
        certificateName: _certificateName,
      );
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
      bottom: const HomePill(),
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
                const Icon(PhosphorIconsDuotone.sealCheck,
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
              ],
            ),
          ),
        if (pending != null)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(border: Border.all(color: T.n400)),
            child: Row(
              children: [
                const Icon(PhosphorIconsDuotone.hourglassMedium,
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
              Field.input('Tên ngân hàng',
                  controller: _bank,
                  hint: 'Ngân hàng TMCP Á Châu (ACB)',
                  onChanged: (_) => setState(() {})),
              const SizedBox(height: 14),
              Field.input('Số tài khoản',
                  controller: _account,
                  hint: '0123 4567 8901',
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setState(() {})),
              const SizedBox(height: 14),
              Field.input('Chủ tài khoản',
                  controller: _holder,
                  hint: 'TRAN MINH KHOA',
                  onChanged: (_) => setState(() {}),
                  error: _holderTyped && !_holderMatches
                      ? 'Không trùng tên trên chứng chỉ hành nghề.'
                      : null,
                  suffix: _holderTyped && _holderMatches
                      ? const Icon(PhosphorIconsDuotone.sealCheck,
                          size: 17, color: T.primary)
                      : null),
              const SizedBox(height: 14),
              microLabel('Ảnh mã QR nhận tiền', size: 9.5, track: 0.16),
              const SizedBox(height: 8),
              GestureDetector(
                onTap: _pickQr,
                behavior: HitTestBehavior.opaque,
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  decoration: BoxDecoration(
                      border: Border.all(color: _qr == null ? T.n400 : T.primary),
                      color: _qr == null ? null : T.tint),
                  child: Column(
                    children: [
                      const Icon(PhosphorIconsDuotone.qrCode,
                          size: 34, color: T.primary),
                      const SizedBox(height: 8),
                      Text(_qr == null ? 'Tải ảnh QR' : _qr!.name,
                          style: serif(13, weight: FontWeight.w600)),
                      const SizedBox(height: 3),
                      Text(
                          _qr == null
                              ? 'PNG hoặc JPG · tối đa 5 MB'
                              : '${_qr!.sizeLabel} · chạm để thay ảnh khác',
                          style: serif(11.5, color: T.n700)),
                    ],
                  ),
                ),
              ),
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

/// 33 · Chi tiết kỳ thanh toán — one payout period (UC 90, BR-80/81).
class P33 extends StatelessWidget {
  const P33({super.key});

  Widget _call(BuildContext context, String id, String who, String meta, String dur,
          String amount) =>
      GestureDetector(
        onTap: () => go(context, 'p31'),
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 11),
          decoration:
              const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300))),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Flexible(
                          child: Text(who,
                              overflow: TextOverflow.ellipsis,
                              style: serif(14, weight: FontWeight.w600))),
                      const SizedBox(width: 7),
                      Text(id, style: serif(11, color: T.n700)),
                    ]),
                    const SizedBox(height: 2),
                    Text(meta, style: serif(11.5, color: T.n700)),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  money(amount, size: 14.5, w: FontWeight.w600),
                  const SizedBox(height: 2),
                  Text(dur, style: serif(11, color: T.n700)),
                ],
              ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => PScreen(
        top: PharmTopBar(
          kicker: 'Payout period · BR-80',
          title: 'Kỳ tháng 07.2026',
          back: true,
          onBack: () => back(context),
          trailing: '#PO-2607',
        ),
        bottom: const HomePill(),
        body: gap(16, [
          Column(
            children: [
              const SectionHead('Kỳ này'),
              KV('Khoảng tính công', money('01.07 — 31.07.2026')),
              KV('Ngày đến hạn trả', money('05.08.2026')),
              KV('Phút tính công', money('2.568 phút')),
              KV('Đơn giá', money('500 đ / phút')),
              KV('Trạng thái', payoutPill('Chờ trả')),
              KV.total('Phải trả',
                  money('1.284.000 đ', color: T.primary, size: 16, w: FontWeight.w600)),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionHead('Cuộc gọi tính công', trailing: Pill.neutral('53 cuộc')),
              _call(context, '#C-2846', 'Nguyễn T. L.', '12.07 · video · đặt lịch',
                  '31 phút', '15.500 đ'),
              _call(context, '#C-2839', 'Phạm Đ. H.', '11.07 · thoại · tức thì',
                  '18 phút', '9.000 đ'),
              _call(context, '#C-2831', 'Lê T. T.', '10.07 · video · tức thì',
                  '44 phút', '22.000 đ'),
              _call(context, '#C-2822', 'Trần V. B.', '09.07 · thoại · đặt lịch',
                  '0 phút', '0 đ'),
              const SizedBox(height: 6),
              Text('Cuộc #C-2822 kết nối 47 giây — dưới một phút nên tính 0 đ.',
                  style: serif(11.5, color: T.n700, height: 1.5)),
            ],
          ),
          Panel.neutral(
              '61 phiên tư vấn bằng tin nhắn trong kỳ này không nằm trong bảng trên vì tin nhắn không phát sinh thu nhập.'),
        ]),
        footer: footnote(
            'Admin chuyển khoản thủ công theo thông tin nhận tiền đã xác minh, rồi ghi nhận kỳ này là Đã trả kèm mã tham chiếu và ngày trả.'),
      );
}

/// 34 · Lịch sử tư vấn — completed sessions (UC 74, BR-70).
class P34 extends StatelessWidget {
  const P34({super.key});

  Widget _session(BuildContext context,
          {required String initials,
          required String name,
          required String id,
          required String meta,
          required List<Widget> tags,
          Color fill = T.n200,
          Color text = T.n800}) =>
      GestureDetector(
        onTap: () => go(context, 'p25'),
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration:
              const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300))),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Avatar(initials, size: 38, fill: fill, border: null, text: text),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Flexible(
                          child: Text(name,
                              overflow: TextOverflow.ellipsis,
                              style: serif(14.5, weight: FontWeight.w600))),
                      const SizedBox(width: 7),
                      Text(id, style: serif(11, color: T.n700)),
                    ]),
                    const SizedBox(height: 2),
                    Text(meta, style: serif(11.5, color: T.n700)),
                    const SizedBox(height: 6),
                    Wrap(spacing: 6, runSpacing: 6, children: tags),
                  ],
                ),
              ),
              const Padding(
                padding: EdgeInsets.only(top: 10, left: 8),
                child: Icon(PhosphorIconsDuotone.arrowRight, size: 16, color: T.primary),
              ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => PScreen(
        bottom: const PharmTabBar(active: 'p17'),
        top: PharmTopBar(
          kicker: 'History · UC 74',
          title: 'Lịch sử tư vấn',
          back: true,
          onBack: () => back(context),
          trailing: '412 phiên',
        ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            chips(const [
              Chip2('Tất cả', bg: T.primary, fg: T.ground, size: 11.5),
              Chip2('Đặt lịch', size: 11.5),
              Chip2('Tức thì', size: 11.5),
              Chip2('Video', size: 11.5),
              Chip2('Thoại', size: 11.5),
              Chip2('Tin nhắn', size: 11.5),
            ]),
            const SizedBox(height: 14),
            const SectionHead('Tháng 07.2026'),
            _session(context,
                initials: 'NL',
                name: 'Nguyễn Thị Lan',
                id: '#2846',
                meta: '12.07 · 09:41 · video đặt lịch · 31 phút',
                tags: [
                  const Pill('15.500 đ'),
                  Pill.neutral(stars(5)),
                  const Pill.neutral('Có ghi chú'),
                ],
                fill: T.tint2,
                text: T.deep),
            _session(context,
                initials: 'PH',
                name: 'Phạm Đức Huy',
                id: '#2839',
                meta: '11.07 · 20:12 · thoại tức thì · 18 phút',
                tags: [const Pill('9.000 đ'), Pill.neutral(stars(4))]),
            _session(context,
                initials: 'LT',
                name: 'Lê Thị Thu',
                id: '#2833',
                meta: '10.07 · 14:05 · tin nhắn · 22 tin',
                tags: const [
                  Pill.neutral('0 đ · tin nhắn'),
                  Pill.neutral('Chưa đánh giá'),
                ]),
            _session(context,
                initials: 'TB',
                name: 'Trần Văn Bình',
                id: '#2822',
                meta: '09.07 · 08:50 · thoại đặt lịch · 47 giây',
                tags: const [Pill.alert('0 đ · dưới 1 phút')]),
          ],
        ),
        footer: footnote(
            'Tin nhắn và tệp đã chia sẻ trong mỗi phiên được lưu và tải lại đầy đủ khi bạn mở lại phiên đó.'),
      );
}

/// 35 · Tra cứu dược thư — drug dictionary, outside a session (UC 47).
class P35 extends StatelessWidget {
  const P35({super.key});

  Widget _hit(BuildContext context, String name, String generic, String note,
          {bool first = false}) =>
      GestureDetector(
        onTap: () => go(context, 'p23'),
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            border: Border(
              top: first ? const BorderSide(color: T.ink) : BorderSide.none,
              bottom: const BorderSide(color: T.n300),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: serif(15, weight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text(generic, style: serif(12, color: T.n700)),
                    const SizedBox(height: 4),
                    Text(note, style: serif(11.5, color: T.n600, height: 1.45)),
                  ],
                ),
              ),
              const Padding(
                padding: EdgeInsets.only(top: 10, left: 8),
                child: Icon(PhosphorIconsDuotone.arrowRight, size: 16, color: T.primary),
              ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => PScreen(
        bottom: const PharmTabBar(active: 'p07'),
        top: PharmTopBar(
          kicker: 'Drug dictionary · UC 47',
          title: 'Tra cứu dược thư',
          back: true,
          onBack: () => back(context),
        ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              decoration: BoxDecoration(border: Border.all(color: T.ink)),
              child: Row(children: [
                const Icon(PhosphorIconsDuotone.magnifyingGlass,
                    size: 18, color: T.primary),
                const SizedBox(width: 9),
                Expanded(
                    child: Text('amlodipin', style: serif(15, weight: FontWeight.w600))),
                const Icon(PhosphorIconsDuotone.x, size: 16, color: T.n600),
              ]),
            ),
            const SizedBox(height: 12),
            chips(const [
              Chip2('Tên thuốc', selected: true, size: 11.5),
              Chip2('Hoạt chất', size: 11.5),
              Chip2('Nhóm điều trị', size: 11.5),
            ]),
            const SizedBox(height: 16),
            const SectionHead('4 kết quả'),
            _hit(context, 'Amlodipin 5 mg', 'Amlodipine besylate · viên nén',
                'Chẹn kênh canxi · tăng huyết áp, đau thắt ngực', first: true),
            _hit(context, 'Amlodipin 10 mg', 'Amlodipine besylate · viên nén',
                'Cùng hoạt chất, hàm lượng gấp đôi'),
            _hit(context, 'Amlor', 'Amlodipine besylate · biệt dược',
                'Biệt dược gốc, cùng chỉ định'),
            _hit(context, 'Exforge', 'Amlodipine + Valsartan · viên phối hợp',
                'Phối hợp cố định liều · chú ý chồng liều amlodipin'),
            const SizedBox(height: 16),
            microLabel('Tra gần đây'),
            const SizedBox(height: 9),
            chips(const [
              Chip2('Metformin', size: 12),
              Chip2('Warfarin', size: 12),
              Chip2('Levothyroxin', size: 12),
              Chip2('Aspirin 81', size: 12),
            ]),
          ],
        ),
        footer: footnote(
            'Mỗi chuyên luận nêu chỉ định, liều dùng, tác dụng phụ và tương tác. Trong phiên tư vấn, cùng dữ liệu này đối chiếu được với thuốc bệnh nhân đang dùng.'),
      );
}

/// 36 · Cài đặt & thông báo — settings (UC 49, BR-54). Tab **Tôi**.
class P36 extends StatelessWidget {
  const P36({super.key});
  @override
  Widget build(BuildContext context) => PScreen(
        bottom: const PharmTabBar(active: 'p07'),
        top: PharmTopBar(
          kicker: 'Settings · UC 49',
          title: 'Cài đặt & thông báo',
          back: true,
          onBack: () => back(context),
        ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // BR-54: consultation-state, payout and security notices cannot be
            // switched off; only the optional categories below them can.
            const SectionHead('Thông báo bắt buộc'),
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
            const ToggleRow('Tin tức & khuyến mại nền tảng',
                rationale: 'Không liên quan tới phiên tư vấn', value: false),
            const SectionHead('Bảo mật', top: 16),
            const ToggleRow('Yêu cầu sinh trắc học khi mở EMR',
                rationale: 'Bắt buộc theo chính sách dữ liệu y tế', value: true),
            KV('Thiết bị đang đăng nhập',
                Text('2 thiết bị', style: serif(14.5, color: T.n700)),
                size: 14.5, kColor: T.ink, pad: 12),
            NavRow('Đổi mật khẩu', onTap: () => go(context, 'p40')),
            NavRow('Dữ liệu & tài khoản', onTap: () => go(context, 'p42')),
            const SectionHead('Hỗ trợ', top: 16),
            NavRow('Khiếu nại & hỗ trợ', onTap: () => go(context, 'p43')),
            NavRow('Thông tin nhận thanh toán', onTap: () => go(context, 'p32')),
            NavRow('Cập nhật chứng chỉ hành nghề', onTap: () => go(context, 'p09')),
            NavRow('Điều khoản cộng tác & quyền riêng tư',
                icon: PhosphorIconsDuotone.arrowSquareOut,
                onTap: () => go(context, 'p41')),
            const SectionHead('Chế độ', top: 16),
            NavRow('Chuyển sang chế độ người dùng',
                icon: PhosphorIconsDuotone.arrowsLeftRight,
                onTap: () => Navigator.of(context, rootNavigator: true).pop()),
            const SizedBox(height: 18),
            Btn('Đăng xuất',
                bg: Colors.transparent,
                fg: T.red,
                border: T.red,
                pad: 12,
                size: 13,
                caps: true,
                onTap: () async {
                  // Auth.signOut() giờ đăng xuất cả Google (qua signOut() của
                  // app người dùng — features/auth/auth_service.dart), không
                  // chỉ Supabase: thiếu bước đó, lần "Tiếp tục với Google" kế
                  // tiếp âm thầm đăng nhập lại đúng người vừa đăng xuất, không
                  // có bộ chọn tài khoản.
                  await Auth.signOut();
                  if (!context.mounted) return;
                  // Phải đẩy NAVIGATOR GỐC — của app người dùng — về s02, chứ
                  // không chỉ pop khỏi chế độ dược sĩ. Pop đơn thuần bỏ người
                  // dùng lại đúng màn họ rời đi (thường là tab Hồ sơ); vì
                  // `profileLive` giờ là false, `PersonalProfileView` rơi về
                  // nhánh dữ liệu mẫu và vẽ tên/ngày sinh giả cho một người đã
                  // đăng xuất, mà app vẫn điều hướng được như đang đăng nhập.
                  // `goRoot()` của design.dart dược sĩ KHÔNG dùng được ở đây —
                  // nó nhắm vào navigator lồng, và 's02' không có trong bảng
                  // route dược sĩ nên `onGenerateRoute` trả `null`, push không
                  // làm gì cả, âm thầm. `rootNavigatorKey` (mode_switch.dart)
                  // mới là Navigator của chính app người dùng — cùng cái
                  // `pushNamedAndRemoveUntil` gốc app người dùng tự dùng khi
                  // đăng xuất (prototype/screens/screens_misc.dart).
                  rootNavigatorKey.currentState
                      ?.pushNamedAndRemoveUntil('s02', (route) => false);
                }),
            const SizedBox(height: 12),
            Center(
              child: microLabel('An Dược Dược sĩ · v1.0 · build 2026.08',
                  color: T.n600, size: 11, track: 0.1),
            ),
          ],
        ),
      );
}
