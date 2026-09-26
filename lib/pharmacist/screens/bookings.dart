// Group J — the use cases the earlier prototype had no screen for:
// payout info in the application (BR-14), the scheduled-duty prompt
// (BR-60…62), scheduled bookings (UC 58 · 59 · 60 · 63) and suspension (BR-12).
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../data/backend.dart';
import '../data/pharmacist_repo.dart';
import '../data/picker.dart';
import '../data/rules.dart';
import '../data/session.dart';
import '../design.dart';

/// 44 · Thông tin nhận thanh toán — application step 3/4 (BR-14).
/// The application is not complete without it; Admin verifies credentials and
/// payout details together.
///
/// Đây là chốt chặn BR-14: tên chủ tài khoản phải trùng tên trên CCHN, và
/// kiểm tra đó chạy **trước** khi bất kỳ tệp nào được tải lên Storage.
class P44ApplicationPayout extends StatefulWidget {
  const P44ApplicationPayout({super.key});
  @override
  State<P44ApplicationPayout> createState() => _P44ApplicationPayoutState();
}

class _P44ApplicationPayoutState extends State<P44ApplicationPayout> {
  final _draft = ApplicationDraft.current;
  late final _bank = TextEditingController(text: _draft.bankName);
  late final _account = TextEditingController(text: _draft.accountNumber);
  late final _holder = TextEditingController(text: _draft.accountHolderName);
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_bank, _account, _holder]) {
      c.dispose();
    }
    super.dispose();
  }

  void _commit() {
    _draft
      ..bankName = _bank.text
      ..accountNumber = _account.text
      ..accountHolderName = _holder.text;
  }

  bool get _holderTyped => _holder.text.trim().isNotEmpty;

  /// BR-14 — so sánh sau khi bỏ dấu; ngân hàng in `TRAN MINH KHOA`, chứng chỉ
  /// ghi `Trần Minh Khoa`.
  bool get _holderMatches =>
      payoutNameMatchesCertificate(_holder.text, _draft.certificateName);

  Future<void> _pickQr() async {
    final doc = await askForDoc(context, title: 'Ảnh mã QR nhận tiền');
    if (doc == null || !mounted) return;
    if (doc.tooLarge) {
      notify(context, 'Ảnh QR vượt quá 5 MB.', bad: true);
      return;
    }
    setState(() => _draft.paymentQr = doc);
  }

  Future<void> _submit() async {
    _commit();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await PharmacistRepo.submitApplication(_draft);
      if (!mounted) return;
      goRoot(context, 'p05');
    } on PharmError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final qr = _draft.paymentQr;
    final blocked = _holderTyped && !_holderMatches;
    return PScreen(
      top: PharmTopBar(
        kicker: 'Application · UC 16',
        title: 'Thông tin nhận thanh toán',
        back: true,
        onBack: () {
          _commit();
          back(context);
        },
        trailing: 'Bước 3/4',
      ),
      padding: const EdgeInsets.fromLTRB(T.pageH, 18, T.pageH, 16),
      bottom: const HomePill(),
      body: gap(15, [
        steps(3, of: 4),
        body(
            'Nền tảng trả tiền cho bạn bằng chuyển khoản thủ công mỗi tháng. Admin xét duyệt chứng chỉ và thông tin nhận tiền cùng lúc — thiếu phần này thì hồ sơ chưa hợp lệ.'),
        Field.input('Tên ngân hàng',
            controller: _bank,
            hint: 'Ngân hàng TMCP Ngoại thương Việt Nam',
            onChanged: (_) => setState(_commit)),
        Field.input('Số tài khoản',
            controller: _account,
            hint: '0071 0004 1274',
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(_commit)),
        Field.input('Chủ tài khoản',
            controller: _holder,
            hint: 'TRAN MINH KHOA',
            onChanged: (_) => setState(_commit),
            error: blocked
                ? 'Không trùng tên trên chứng chỉ hành nghề'
                    '${_draft.certificateName.isEmpty ? '.' : ' (${_draft.certificateName}).'}'
                : null,
            suffix: _holderTyped && _holderMatches
                ? const PhosphorIcon(PhosphorIconsDuotone.sealCheck,
                    size: 17, color: T.primary)
                : null),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            microLabel('Ảnh mã QR nhận tiền', size: 9.5, track: 0.16),
            const SizedBox(height: 8),
            GestureDetector(
              onTap: _pickQr,
              behavior: HitTestBehavior.opaque,
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 22),
                decoration: BoxDecoration(
                    border: Border.all(color: qr == null ? T.n400 : T.primary),
                    color: qr == null ? null : T.tint),
                child: Column(
                  children: [
                    const PhosphorIcon(PhosphorIconsDuotone.qrCode,
                        size: 34, color: T.primary),
                    const SizedBox(height: 9),
                    Text(qr == null ? 'Tải ảnh QR' : qr.name,
                        style: serif(14, weight: FontWeight.w600)),
                    const SizedBox(height: 3),
                    Text(
                        qr == null
                            ? 'PNG hoặc JPG · tối đa 5 MB'
                            : '${qr.sizeLabel} · chạm để thay ảnh khác',
                        style: serif(11.5, color: T.n700)),
                  ],
                ),
              ),
            ),
          ],
        ),
        const Panel(
            'Tên chủ tài khoản phải trùng với tên trên chứng chỉ hành nghề. Sai lệch sẽ khiến hồ sơ bị từ chối.'),
      ]),
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ErrorNote(_error),
          Btn('Gửi hồ sơ thẩm định',
              busy: _busy,
              // BR-14 chặn ngay ở nút, không để tệp nào lên Storage rồi mới báo.
              enabled: _draft.step3Complete && _holderMatches,
              onTap: _submit),
        ],
      ),
    );
  }
}

/// 45 · Nhắc vào ca theo lịch — the scheduled-duty prompt (BR-60/61/62).
/// The notification never flips the status by itself; only this button does.
class P45ScheduledDutyPrompt extends StatelessWidget {
  const P45ScheduledDutyPrompt({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.transparent,
        body: Stack(
          children: [
            GestureDetector(
                onTap: () => back(context), child: Container(color: T.scrim)),
            Align(
              alignment: Alignment.bottomCenter,
              child: Container(
                color: T.ground,
                padding: const EdgeInsets.fromLTRB(T.pageH, 18, T.pageH, 22),
                child: SafeArea(
                  top: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 44,
                          height: 4,
                          decoration: BoxDecoration(
                              color: T.n400, borderRadius: BorderRadius.circular(2)),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          const PhosphorIcon(PhosphorIconsDuotone.bellRinging,
                              size: 22, color: T.primary),
                          const SizedBox(width: 9),
                          microLabel('Khung giờ trực đã bắt đầu',
                              color: T.primary, size: 10, track: 0.19),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text('Bạn có muốn vào ca không?',
                          style: serif(24, weight: FontWeight.w600, height: 1.1)),
                      const SizedBox(height: 8),
                      body(
                          'Khung 14:00 — 18:00 hôm nay vừa tới nhưng bạn đang Ngoài ca. Hệ thống không tự bật trạng thái — chỉ bạn bật.'),
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(13),
                        decoration:
                            BoxDecoration(color: T.n200, border: Border.all(color: T.n300)),
                        child: Row(
                          children: [
                            const DutyBadge(false),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                  'Ngoài ca — bệnh nhân không chọn được bạn cho tư vấn tức thì.',
                                  style: serif(12, height: 1.45, color: T.n800)),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      Btn('Vào ca ngay',
                          bg: T.green,
                          icon: PhosphorIconsDuotone.broadcast,
                          onTap: () => goRoot(context, 'p11')),
                      const SizedBox(height: 9),
                      Btn.outline('Giữ nguyên ngoài ca',
                          onTap: () => goRoot(context, 'p12')),
                      const SizedBox(height: 12),
                      Text(
                          'Bỏ qua thông báo này cũng giữ bạn ở trạng thái Ngoài ca. Lịch hẹn đã xác nhận không phụ thuộc trạng thái này.',
                          style: serif(11.5, color: T.n700, height: 1.5)),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      );
}

/// 46 · Lịch hẹn — pending booking requests + confirmed appointments
/// (UC 58, sorted by appointment time). Tab **Lịch hẹn**.
class P46Appointments extends StatelessWidget {
  const P46Appointments({super.key});

  Widget _request(BuildContext context,
          {required String initials,
          required String name,
          required String when,
          required String topic,
          required String submitted,
          required List<Widget> tags,
          bool first = false}) =>
      GestureDetector(
        onTap: () => go(context, 'p47'),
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
              Avatar(initials, size: 40, fill: T.tint2, border: null, text: T.deep),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(when,
                        style: serif(15, weight: FontWeight.w600, color: T.deep)),
                    const SizedBox(height: 2),
                    Text('$name · $topic',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: serif(12, color: T.n700)),
                    const SizedBox(height: 2),
                    Text(submitted, style: serif(11, color: T.n600)),
                    const SizedBox(height: 6),
                    Wrap(spacing: 6, runSpacing: 6, children: tags),
                  ],
                ),
              ),
              const Padding(
                padding: EdgeInsets.only(top: 11, left: 8),
                child: PhosphorIcon(PhosphorIconsDuotone.arrowRight, size: 16, color: T.primary),
              ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => PScreen(
        bottom: const PharmTabBar(active: 'p46'),
        top: const PharmTopBar(
            kicker: 'Bookings · UC 58', title: 'Lịch hẹn', trailing: '3 chờ duyệt'),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              decoration: BoxDecoration(
                border: Border.all(color: T.ink),
                borderRadius: BorderRadius.circular(2),
              ),
              child: Row(
                children: [
                  for (final (i, label)
                      in ['Chờ duyệt', 'Đã xác nhận', 'Đã huỷ'].indexed)
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        color: i == 0 ? T.primary : null,
                        alignment: Alignment.center,
                        child: microLabel(label,
                            color: i == 0 ? T.ground : T.n700, size: 12, track: 0.06),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                    child: Text('Sắp theo giờ hẹn',
                        style: serif(12, color: T.n700))),
                LinkBtn('Sắp theo giờ gửi', size: 12, onTap: () {}),
              ],
            ),
            const SizedBox(height: 12),
            const SectionHead('Chờ bạn duyệt'),
            _request(context,
                initials: 'NL',
                name: 'Nguyễn Thị Lan',
                when: 'Mai · T5 26.08 · 09:00 — 09:30',
                topic: 'Xem lại đơn huyết áp sau tái khám',
                submitted: 'Gửi lúc 14:22 hôm nay',
                tags: const [Pill('Gọi video'), Pill.neutral('Gold')],
                first: true),
            _request(context,
                initials: 'PH',
                name: 'Phạm Đức Huy',
                when: 'Mai · T5 26.08 · 15:30 — 16:00',
                topic: 'Liều Insulin khi đổi giờ ăn',
                submitted: 'Gửi lúc 11:04 hôm nay',
                tags: const [Pill('Gọi thoại'), Pill.neutral('Gold')]),
            _request(context,
                initials: 'VN',
                name: 'Vũ Hồng Nhung',
                when: 'T7 28.08 · 10:00 — 10:30',
                topic: 'Kháng sinh cho con 6 tuổi',
                submitted: 'Gửi lúc 08:47 hôm qua',
                tags: const [Pill('Tin nhắn'), Pill.neutral('Gold')]),
            const SectionHead('Đã xác nhận · 7 ngày tới', top: 18),
            KV('Hôm nay · 16:00 · Lê Thị Thu',
                const Pill('Video'),
                kColor: T.ink, pad: 12, onTap: () => go(context, 'p48')),
            KV('T6 27.08 · 08:30 · Trần Văn Bình',
                const Pill('Thoại'),
                kColor: T.ink, pad: 12, onTap: () => go(context, 'p48')),
            KV('CN 30.08 · 19:00 · Đỗ Minh An',
                const Pill('Video'),
                kColor: T.ink, pad: 12, onTap: () => go(context, 'p48')),
            const SizedBox(height: 14),
            NavRow('Khung giờ nhận đặt lịch', onTap: () => go(context, 'p10')),
            NavRow('Lịch sử tư vấn', onTap: () => go(context, 'p34')),
          ],
        ),
        footer: footnote(
            'Khung giờ bạn cấu hình quyết định slot bệnh nhân đặt được. Trạng thái Trong ca / Ngoài ca chỉ ảnh hưởng tư vấn tức thì, không ảnh hưởng lịch hẹn đã xác nhận.'),
      );
}

/// 47 · Yêu cầu đặt lịch — accept or reject one request (UC 59, 60, BR-65).
class P47BookingRequest extends StatelessWidget {
  const P47BookingRequest({super.key});
  @override
  Widget build(BuildContext context) => PScreen(
        top: PharmTopBar(
          kicker: 'Booking request · UC 59/60',
          title: 'Yêu cầu đặt lịch',
          back: true,
          onBack: () => back(context),
          trailing: '#B-4471',
        ),
        padding: const EdgeInsets.fromLTRB(T.pageH, 18, T.pageH, 16),
        bottom: const HomePill(),
        body: gap(16, [
          Container(
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(color: T.tint, border: Border.all(color: T.primary)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                microLabel('Giờ hẹn bệnh nhân chọn',
                    color: T.deep, size: 9.5, track: 0.16),
                const SizedBox(height: 5),
                Text('T5 · 26.08.2026',
                    style: serif(15, color: T.deep)),
                Text('09:00 — 09:30',
                    style: serif(30,
                        weight: FontWeight.w600, height: 1.15, color: T.deep)),
                const SizedBox(height: 6),
                Text('Nằm trong khung 08:00 — 12:00 bạn đã cấu hình.',
                    style: serif(12, color: T.deep, height: 1.45)),
              ],
            ),
          ),
          Row(
            children: [
              const Avatar('NL', size: 46, fill: T.tint2, border: null, text: T.deep),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Nguyễn Thị Lan · 68',
                        style: serif(17, weight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text('Gói Gold Health · còn hiệu lực đến 14.09',
                        style: serif(12, color: T.n700)),
                  ],
                ),
              ),
            ],
          ),
          Column(
            children: [
              const SectionHead('Yêu cầu'),
              KV('Hình thức', Text('Gọi video', style: serif(14))),
              KV('Gửi lúc', money('25.08 · 14:22')),
              KV('Chủ đề', Text('Đơn huyết áp', style: serif(14))),
              KV('Đã tư vấn trước đó', Text('3 phiên', style: serif(14))),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHead('Ghi chú bệnh nhân gửi kèm'),
              const SizedBox(height: 10),
              body(
                  'Bác sĩ vừa đổi Amlodipin sang 10 mg. Cháu muốn hỏi có cần đổi giờ uống Metformin không, và mẹ cháu hay chóng mặt buổi sáng.'),
            ],
          ),
          Panel.neutral(
              'Từ chối sẽ báo cho bệnh nhân và cho phép họ chọn dược sĩ khác hoặc khung giờ khác. Slot này được trả lại ngay.'),
        ]),
        footer: Column(
          children: [
            Btn('Chấp nhận · xác nhận lịch hẹn',
                size: 14, onTap: () => goRoot(context, 'p46')),
            const SizedBox(height: 9),
            Btn('Từ chối yêu cầu',
                bg: Colors.transparent,
                fg: T.red,
                border: T.red,
                pad: 12,
                size: 13.5,
                onTap: () => goRoot(context, 'p46')),
          ],
        ),
      );
}

/// 48 · Lịch hẹn đã xác nhận — the confirmed appointment, cancellable
/// before it starts (UC 63, BR-85 for the Gold-expiry auto-cancel).
class P48ConfirmedAppointment extends StatelessWidget {
  const P48ConfirmedAppointment({super.key});
  @override
  Widget build(BuildContext context) => PScreen(
        top: PharmTopBar(
          kicker: 'Appointment · UC 63',
          title: 'Lịch hẹn đã xác nhận',
          back: true,
          onBack: () => back(context),
          trailing: '#B-4468',
        ),
        padding: const EdgeInsets.fromLTRB(T.pageH, 18, T.pageH, 16),
        bottom: const HomePill(),
        body: gap(16, [
          Container(
            padding: const EdgeInsets.only(bottom: 15),
            decoration:
                const BoxDecoration(border: Border(bottom: BorderSide(color: T.ink))),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      microLabel('Hôm nay', size: 11, track: 0.1),
                      const SizedBox(height: 3),
                      Text('16:00 — 16:30',
                          style: serif(30, weight: FontWeight.w600, height: 1.1)),
                      const SizedBox(height: 3),
                      Text('Còn 2 giờ 14 phút', style: serif(12.5, color: T.primary)),
                    ],
                  ),
                ),
                const Pill('Đã xác nhận'),
              ],
            ),
          ),
          Column(
            children: [
              const SectionHead('Phiên tư vấn'),
              KV('Bệnh nhân', Text('Lê Thị Thu · 41', style: serif(14))),
              KV('Hình thức', Text('Gọi video', style: serif(14))),
              KV('Chủ đề', Text('Kháng sinh trẻ em', style: serif(14))),
              KV('Bạn xác nhận lúc', money('24.08 · 19:31')),
            ],
          ),
          Panel('',
              icon: PhosphorIconsDuotone.clock,
              iconColor: T.primary,
              child: RichText(
                text: TextSpan(
                  style: serif(12, height: 1.5, color: T.deep),
                  children: [
                    const TextSpan(text: 'Phòng tư vấn mở '),
                    TextSpan(
                        text: '5 phút trước giờ hẹn',
                        style: serif(12,
                            weight: FontWeight.w600, height: 1.5, color: T.deep)),
                    const TextSpan(
                        text:
                            '. Bạn không cần bật Trong ca — trạng thái đó chỉ dùng cho tư vấn tức thì.'),
                  ],
                ),
              )),
          Panel.alert(
              'Nếu gói Gold của bệnh nhân hết hạn trước giờ hẹn, hệ thống tự huỷ lịch này, báo cho cả hai bên và trả lại khung giờ cho bạn.'),
          Column(
            children: [
              const SectionHead('Trước phiên'),
              NavRow('Xem hồ sơ bệnh nhân khi phiên bắt đầu',
                  color: T.n600, arrow: T.n400),
              NavRow('Nhắn tin cho bệnh nhân', onTap: () => go(context, 'p19')),
            ],
          ),
        ]),
        footer: Column(
          children: [
            Btn('Vào phòng tư vấn', size: 14, onTap: () => go(context, 'p19')),
            const SizedBox(height: 9),
            Btn('Huỷ lịch hẹn này',
                bg: Colors.transparent,
                fg: T.red,
                border: T.red,
                pad: 12,
                size: 13.5,
                onTap: () => goRoot(context, 'p46')),
          ],
        ),
      );
}

/// 49 · Tài khoản bị tạm ngưng — suspended pharmacist (BR-12).
/// Non-consultation features stay open; consultations do not.
class P49Suspended extends StatelessWidget {
  const P49Suspended({super.key});

  Widget _line(dynamic icon, Color color, String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PhosphorIcon(icon, size: 18, color: color),
            const SizedBox(width: 10),
            Expanded(child: Text(text, style: serif(13.5, height: 1.45))),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) => PScreen(
        bottom: const PharmTabBar(active: 'p11'),
        top: InkHeader(
          rule: T.red,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(T.pageH, 9, T.pageH, 15),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: microLabel('Suspended · BR-12',
                          color: T.reminder, size: 10, track: 0.19),
                    ),
                    const DutyBadge(false),
                  ],
                ),
                const SizedBox(height: 8),
                Text('Tài khoản dược sĩ đang bị tạm ngưng',
                    style: serif(23,
                        weight: FontWeight.w600, height: 1.08, color: T.onInk)),
                const SizedBox(height: 6),
                Text(currentSession.value.reason ?? 'Admin chưa ghi lý do',
                    style: serif(12, color: T.onInk70)),
              ],
            ),
          ),
        ),
        body: gap(16, [
          Panel.alert(
              'Bạn không nhận được yêu cầu tư vấn tức thì, không duyệt được lịch hẹn mới và không vào được phòng tư vấn cho tới khi Admin khôi phục.'),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHead('Vẫn dùng được'),
              const SizedBox(height: 4),
              _line(PhosphorIconsDuotone.checkCircle, T.green,
                  'Hồ sơ cá nhân và hồ sơ dược sĩ'),
              _line(PhosphorIconsDuotone.checkCircle, T.green,
                  'Thu nhập, kỳ thanh toán và thông tin nhận tiền'),
              _line(PhosphorIconsDuotone.checkCircle, T.green,
                  'Lịch sử tư vấn và đánh giá đã có'),
              _line(PhosphorIconsDuotone.checkCircle, T.green,
                  'Tra cứu dược thư, khiếu nại & hỗ trợ'),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHead('Đang bị khoá'),
              const SizedBox(height: 4),
              _line(PhosphorIconsDuotone.xCircle, T.red,
                  'Nhận và trả lời yêu cầu tư vấn tức thì'),
              _line(PhosphorIconsDuotone.xCircle, T.red,
                  'Duyệt yêu cầu đặt lịch mới'),
              _line(PhosphorIconsDuotone.xCircle, T.red,
                  'Vào phòng tư vấn, gọi thoại/video'),
            ],
          ),
          Panel.neutral(
              'Các cuộc gọi đã hoàn tất trước khi tạm ngưng vẫn được tính công và trả trong kỳ tương ứng.'),
        ]),
        footer: Column(
          children: [
            Btn('Gửi phản hồi cho Admin', size: 14, onTap: () => go(context, 'p43')),
            const SizedBox(height: 9),
            Btn.outline('Xem thu nhập', onTap: () => goRoot(context, 'p29')),
          ],
        ),
      );
}
