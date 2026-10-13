// Group E — Consultation room (UC-PHAR-06/07 · UC 54, 55, 56, 58, 67).
import 'package:flutter/material.dart';
export 'drug_lookup.dart' show P23InCallDrugLookup;
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../features/consultation/chat_poller.dart';
import '../../features/consultation/consultation_actions.dart';
import '../../features/consultation/consultation_api.dart';
import '../data/backend.dart';
import '../design.dart';

String _hm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

String _initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  return (parts.length == 1 ? parts.first.characters.first : '${parts.first.characters.first}${parts.last.characters.first}')
      .toUpperCase();
}

/// 19 · Phòng tư vấn · chat — the pharmacist's workspace for one accepted consultation
/// (DFOI-29, UC-68): chat (DFOI-48 endpoints), EMR / medicines / note tabs, end (DFOI-49).
/// Route argument: the consultation id. Without one (prototype, route tests) it shows a sample.
/// BR-68: text generates no payout and never enters the call queue.
class P19Chat extends StatefulWidget {
  const P19Chat({super.key});
  @override
  State<P19Chat> createState() => _P19ChatState();
}

class _P19ChatState extends State<P19Chat> {
  final _api = ConsultationApi();
  final _input = TextEditingController();
  ChatPoller? _chat;
  String? _id;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final arg = ModalRoute.of(context)?.settings.arguments;
    if (_id == null && arg is String && Backend.ready) {
      _id = arg;
      _chat = ChatPoller(_api, arg, pushes: consultPushes.stream)
        ..addListener(_changed)
        ..start();
    }
  }

  void _changed() => setState(() {});

  @override
  void dispose() {
    _chat?.dispose();
    _input.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _input.text;
    if (text.trim().isEmpty) return;
    if (!(_chat?.canSend ?? false)) return; // giữ chữ đã gõ, đừng xoá
    _input.clear();
    await _chat?.send(text);
  }

  Future<void> _end() async {
    final chat = _chat;
    if (chat == null) return;
    final ended = await confirmEndConsultation(context, _api, chat.sessionId);
    if (ended != null) chat.applySession(ended);
  }

  Widget _tab(String label, String to, {bool sides = false}) => Expanded(
        child: GestureDetector(
          onTap: () => go(context, to, _id),
          behavior: HitTestBehavior.opaque,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 9),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              border: sides
                  ? const Border(left: BorderSide(color: T.onInk22), right: BorderSide(color: T.onInk22))
                  : null,
            ),
            child: microLabel(label, color: T.accent, size: 10.5, track: 0.11),
          ),
        ),
      );

  Widget _bubble(ChatMessage m, bool outbound) {
    final open = _chat?.canSend ?? false;
    final status = switch (m.state) {
      SendState.sending => 'Đang gửi…',
      SendState.failed => open ? 'Chưa gửi được · chạm để gửi lại' : 'Chưa gửi được',
      SendState.sent => _hm(m.createdAt),
    };
    return Align(
      alignment: outbound ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onTap: m.state == SendState.failed && open ? () => _chat?.send('', retryOf: m) : null,
        child: Container(
          constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.8),
          margin: const EdgeInsets.only(bottom: 11),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
          decoration: BoxDecoration(
            color: outbound ? T.primary : T.n200,
            borderRadius: BorderRadius.circular(2),
            border: m.state == SendState.failed ? Border.all(color: T.red) : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(m.content, style: serif(14, height: 1.5, color: outbound ? T.ground : T.ink)),
              const SizedBox(height: 5),
              Text(status,
                  style: serif(10,
                      color: m.state == SendState.failed ? T.redTint : (outbound ? T.onInk70 : T.n600))),
            ],
          ),
        ),
      ),
    );
  }

  Widget _request(ConsultSession s) => Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
        decoration: const BoxDecoration(color: T.tint, border: Border(left: BorderSide(color: T.primary, width: 3))),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            microLabel('Yêu cầu tư vấn', color: T.primary, size: 9.5, track: 0.14),
            const SizedBox(height: 4),
            Text(s.topic, style: serif(13.5, weight: FontWeight.w600, color: T.deep)),
            if ((s.requestNote ?? '').isNotEmpty) ...[
              const SizedBox(height: 3),
              Text(s.requestNote!, style: serif(12.5, height: 1.45, color: T.deep)),
            ],
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final chat = _chat;
    final s = chat == null ? _sample : chat.session; // null = chưa tải được lần nào
    final messages = chat == null ? _sampleMessages : chat.messages;
    final open = chat?.canSend ?? false;
    final status = s == null
        ? ''
        : s.active
            ? 'Đang tư vấn'
            : s.status == 'COMPLETED'
                ? 'Đã kết thúc${s.endedAt == null ? '' : ' lúc ${_hm(s.endedAt!)}'}'
                : s.status;
    return Scaffold(
      backgroundColor: T.ground,
      body: Column(
        children: [
          Container(
            color: T.ink,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const StatusBar(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 11),
                  child: Row(
                    children: [
                      GestureDetector(
                        onTap: () => back(context),
                        child: Container(
                          width: 26,
                          height: 26,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                              border: Border.all(color: T.onInk45), borderRadius: BorderRadius.circular(2)),
                          child: const PhosphorIcon(PhosphorIconsDuotone.arrowLeft, size: 14, color: T.onInk),
                        ),
                      ),
                      const SizedBox(width: 11),
                      Avatar(_initials(s?.patientName ?? ''), size: 34, fill: T.primary, border: T.accent, text: T.onInk),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(s?.patientName ?? '',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: serif(15, weight: FontWeight.w600, height: 1.1, color: T.onInk)),
                            const SizedBox(height: 2),
                            microLabel(status, color: s?.active == true ? T.accent : T.onInk60, size: 10.5, track: 0.1),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      GestureDetector(
                        onTap: () => go(context, 'p22', _id),
                        child: Container(
                          width: 34,
                          height: 34,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: T.primary, borderRadius: BorderRadius.circular(2)),
                          child: const PhosphorIcon(PhosphorIconsDuotone.videoCamera, size: 16, color: T.ground),
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  decoration: const BoxDecoration(border: Border(top: BorderSide(color: T.onInk22))),
                  child: Row(children: [
                    _tab('EMR', 'p20'),
                    _tab('Thuốc đang dùng', 'p21', sides: true),
                    _tab('Ghi chú', 'p24'),
                  ]),
                ),
                Container(height: 3, color: T.primary),
              ],
            ),
          ),
          if (chat?.error != null)
            Container(
              width: double.infinity,
              color: T.redTint,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(chat!.error!.message, style: serif(12, color: T.redDeepest)),
            ),
          Expanded(
            child: chat != null && chat.loading
                ? const Center(child: CircularProgressIndicator(color: T.primary))
                : s == null
                    ? Center(
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Text(chat!.error?.message ?? ConsultationApi.busy, style: serif(13, color: T.n700)),
                          const SizedBox(height: 10),
                          GestureDetector(onTap: chat.refresh, child: const Chip2('Thử lại', size: 12)),
                        ]),
                      )
                    : ListView(
                    // Đảo chiều: tin mới nhất luôn ở đáy, bàn phím mở lên không che nó.
                    reverse: true,
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                    children: [
                      for (final m in messages.reversed) _bubble(m, chat == null ? m.senderId == 'ph' : chat.mine(m)),
                      _request(s),
                    ],
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
            child: Wrap(spacing: 7, runSpacing: 7, children: [
              GestureDetector(onTap: () => go(context, 'p23'), child: const Chip2('Tra dược thư', size: 11.5)),
              if (open) GestureDetector(onTap: _end, child: const Chip2('Kết thúc ca', size: 11.5)),
            ]),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            decoration: const BoxDecoration(color: T.ground, border: Border(top: BorderSide(color: T.ink))),
            child: SafeArea(
              top: false,
              child: open
                  ? Row(children: [
                      Expanded(
                        child: TextField(
                          controller: _input,
                          minLines: 1,
                          maxLines: 4,
                          maxLength: 4000,
                          textInputAction: TextInputAction.send,
                          onEditingComplete: () {}, // giữ bàn phím mở sau khi gửi
                          onSubmitted: (_) => _send(),
                          style: serif(14),
                          decoration: InputDecoration(
                              hintText: 'Nhập câu trả lời…', counterText: '', hintStyle: serif(14, color: T.n600)),
                        ),
                      ),
                      const SizedBox(width: 10),
                      GestureDetector(
                        onTap: _send,
                        child: Container(
                          width: 38,
                          height: 38,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: T.primary, borderRadius: BorderRadius.circular(2)),
                          child: const PhosphorIcon(PhosphorIconsDuotone.paperPlaneRight, size: 17, color: T.ground),
                        ),
                      ),
                    ])
                  : Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Text(
                          chat == null
                              ? 'Bản xem thử — mở từ một ca đã nhận để nhắn tin.'
                              : 'Phiên đã kết thúc. Chỉ xem lại, không nhắn thêm được.',
                          style: serif(13, color: T.n700)),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

const _sample = ConsultSession(
  id: 'sample',
  status: 'ACTIVE',
  topic: 'Tương tác thuốc',
  requestNote: 'Bác sĩ mới kê thêm Amlodipin 5mg, tôi đang uống Metformin và Aspirin.',
  patientId: 'pt',
  pharmacistId: 'ph',
  patientName: 'Nguyễn Thị Lan',
  pharmacistName: 'DS. Hoàng Mai',
);

final _sampleMessages = [
  ChatMessage('m1', 'pt', 'Chào dược sĩ. Ba thuốc này uống chung có sao không ạ?', DateTime(2026, 10, 12, 9, 41)),
  ChatMessage('m2', 'ph',
      'Chào cô Lan. Ba thuốc này dùng chung được. Cô uống Amlodipin buổi sáng sau ăn và đo huyết áp sau 3 ngày đầu.',
      DateTime(2026, 10, 12, 9, 43)),
];

/// Hồ sơ/thuốc thật của bệnh nhân chưa được nối: p20/p21 vẫn là dữ liệu mẫu, nên khi mở từ
/// một phiên thật phải nói rõ.
Widget _sampleBanner(BuildContext context) => ModalRoute.of(context)?.settings.arguments is String
    ? Container(
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(color: T.redTint, border: Border.all(color: T.red)),
        child: Text('Dữ liệu mẫu — hồ sơ thật của bệnh nhân chưa được nối. Không dùng để tư vấn.',
            style: serif(12.5, weight: FontWeight.w600, color: T.red, height: 1.4)),
      )
    : const SizedBox.shrink();

/// 20 · EMR · hồ sơ bệnh nhân — read-only, scoped to the active session only
/// (UC 71, BR-34: access is revoked when the session ends).
class P20PatientRecord extends StatelessWidget {
  const P20PatientRecord({super.key});
  @override
  Widget build(BuildContext context) => PScreen(
        top: PharmTopBar(
          kicker: 'EMR · UC-PHAR-06',
          title: 'Hồ sơ bệnh nhân',
          back: true,
          onBack: () => back(context),
          trailing: 'Chỉ đọc',
        ),
        body: gap(15, [
          _sampleBanner(context),
          Container(
            padding: const EdgeInsets.only(bottom: 14),
            decoration:
                const BoxDecoration(border: Border(bottom: BorderSide(color: T.ink))),
            child: Row(
              children: [
                const Avatar('NL', size: 52, border: null),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Nguyễn Thị Lan',
                          style: serif(18, weight: FontWeight.w600)),
                      const SizedBox(height: 3),
                      microLabel('Nữ · 68 tuổi · O+ · #AD-10482',
                          size: 11.5, track: 0.09),
                    ],
                  ),
                ),
              ],
            ),
          ),
          cellGrid([
            statCell('Huyết áp', '148/92',
                sub: '3 ngày trước', subColor: T.redDeep, valueSize: 19),
            statCell('HbA1c', '7.4', unit: '%', sub: 'Tháng 6', valueSize: 19),
            statCell('eGFR', '62', sub: 'Giảm nhẹ', valueSize: 19),
          ]),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              microLabel('Dị ứng · phải kiểm tra trước khi khuyên', color: T.red),
              const SizedBox(height: 8),
              chips(const [
                Chip2('Penicillin · Cao', bg: T.redTint, fg: T.redDeepest),
                Chip2('Aspirin · Trung bình', bg: T.redTint, fg: T.redDeep),
                Chip2('Tôm cua · Cao', bg: T.redTint, fg: T.redDeepest),
              ]),
            ],
          ),
          Column(
            children: [
              const SectionHead('Bệnh lý nền'),
              KV('Đái tháo đường type 2', Text('Từ 2016', style: serif(14, color: T.n700)),
                  kColor: T.ink),
              KV('Tăng huyết áp độ 1', Text('Từ 2021', style: serif(14, color: T.n700)),
                  kColor: T.ink),
              KV('Suy thận mạn giai đoạn 2',
                  Text('Từ 2024', style: serif(14, color: T.n700)),
                  kColor: T.ink),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHead('Tuân thủ 30 ngày'),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 11),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    RichText(
                      text: TextSpan(
                        text: '86',
                        style: serif(32,
                            weight: FontWeight.w600, height: 1, color: T.primary),
                        children: [
                          TextSpan(
                              text: '%',
                              style: serif(14,
                                  weight: FontWeight.w600, color: T.primary)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text('Bỏ 12 liều, hầu hết là liều tối của Metformin.',
                          style: serif(12.5, height: 1.45, color: T.n700)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ]),
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Btn('Xem 4 thuốc đang dùng',
                      pad: 13, size: 13, onTap: () => go(context, 'p21')),
                ),
                const SizedBox(width: 9),
                GestureDetector(
                  onTap: () => back(context),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
                    decoration: BoxDecoration(
                        border: Border.all(color: T.ink),
                        borderRadius: BorderRadius.circular(2)),
                    child: Text('Về chat', style: serif(13)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
                'Bạn chỉ xem được EMR trong thời gian ca mở và 24 giờ sau khi kết thúc. Mọi lần mở đều được ghi nhật ký.',
                style: serif(11, height: 1.5, color: T.n700)),
          ],
        ),
      );
}

/// 21 · Thuốc đang dùng — current meds + interaction summary.
class P21CurrentMeds extends StatelessWidget {
  const P21CurrentMeds({super.key});

  Widget _med(String name, Widget badge, String regimen,
          {String? note, Color noteColor = T.n700, bool isNew = false, bool first = false}) =>
      Container(
        padding: const EdgeInsets.symmetric(vertical: 13),
        decoration: BoxDecoration(
          border: Border(
            top: first ? const BorderSide(color: T.ink) : BorderSide.none,
            bottom: const BorderSide(color: T.n300),
          ),
        ),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(width: 4, color: isNew ? T.red : T.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                            child: Text(name,
                                style: serif(15.5, weight: FontWeight.w600))),
                        const SizedBox(width: 8),
                        badge,
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(regimen, style: serif(12.5, color: T.n700)),
                    if (note != null) ...[
                      const SizedBox(height: 4),
                      Text(note, style: serif(12, color: noteColor, height: 1.4)),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => PScreen(
        top: PharmTopBar(
          kicker: 'Current meds · UC-PHAR-06',
          title: 'Thuốc đang dùng',
          back: true,
          onBack: () => back(context),
          trailing: '4 thuốc',
        ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (ModalRoute.of(context)?.settings.arguments is String) ...[
              _sampleBanner(context),
              const SizedBox(height: 12),
            ],
            _med('Amlodipin 5 mg', const Pill.alert('Mới thêm'),
                '1 viên · sáng sau ăn · từ 03.08',
                note: 'Theo dõi hạ huyết áp thế đứng — bệnh nhân 68 tuổi.',
                noteColor: T.redDeepest,
                isNew: true,
                first: true),
            _med('Metformin 850 mg',
                Text('Tuân thủ 74%', style: serif(11, color: T.n700)),
                '2 viên · sáng & tối sau ăn · từ 2016',
                note: 'eGFR 62 — vẫn dùng được, không cần giảm liều.'),
            _med('Aspirin 81 mg',
                Text('Tuân thủ 95%', style: serif(11, color: T.n700)),
                '1 viên · sáng sau ăn · từ 2021',
                note:
                    'Hồ sơ ghi dị ứng Aspirin mức trung bình — cần xác nhận lại với bệnh nhân.',
                noteColor: T.redDeepest),
            _med('Atorvastatin 20 mg',
                Text('Tuân thủ 88%', style: serif(11, color: T.n700)),
                '1 viên · tối · từ 2022'),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(13),
              decoration:
                  BoxDecoration(color: T.tint, border: Border.all(color: T.primary)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  microLabel('Kiểm tra tương tác · 6 cặp',
                      color: T.deep, size: 10, track: 0.16),
                  const SizedBox(height: 9),
                  _pair('Amlodipin × Metformin', 'Cần theo dõi', bold: true),
                  const SizedBox(height: 6),
                  _pair('Aspirin × Atorvastatin', 'Không đáng kể'),
                  const SizedBox(height: 6),
                  _pair('4 cặp còn lại', 'Không đáng kể'),
                ],
              ),
            ),
          ],
        ),
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Btn('Viết lời khuyên',
                      pad: 13, size: 13, onTap: () => go(context, 'p25')),
                ),
                const SizedBox(width: 9),
                GestureDetector(
                  onTap: () => go(context, 'p23'),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
                    decoration: BoxDecoration(
                        border: Border.all(color: T.ink),
                        borderRadius: BorderRadius.circular(2)),
                    child: Text('Tra dược thư', style: serif(13)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 9),
            Text(
                'Danh sách do bệnh nhân và OCR đơn thuốc tạo ra — không phải hồ sơ kê đơn chính thức của bệnh viện.',
                style: serif(11, height: 1.5, color: T.n700)),
          ],
        ),
      );

  static Widget _pair(String k, String v, {bool bold = false}) => Row(
        children: [
          Expanded(child: Text(k, style: serif(13, color: T.deep))),
          Text(v,
              style: serif(13,
                  weight: bold ? FontWeight.w600 : FontWeight.w400, color: T.deep)),
        ],
      );
}

/// 22 · Gọi video — voice/video consultation (UC 70). The connected duration
/// shown here is what BR-76 turns into payable whole minutes.
class P22VideoCall extends StatelessWidget {
  const P22VideoCall({super.key});

  Widget _ctl(dynamic icon, {VoidCallback? onTap, bool end = false}) =>
      GestureDetector(
        onTap: onTap,
        child: Container(
          width: 52,
          height: 52,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: end ? T.red : const Color(0x29F3F2F2),
            shape: BoxShape.circle,
            border: end ? null : Border.all(color: T.onInk30),
          ),
          child: PhosphorIcon(icon, size: end ? 22 : 20, color: T.onInk),
        ),
      );

  Widget _overlay(Widget child, {EdgeInsets? pad}) => Container(
        color: const Color(0xA8141312),
        padding: pad ?? const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: child,
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: T.videoInk,
        body: Stack(
          children: [
            Positioned.fill(
              child: Container(
                color: T.n800,
                alignment: Alignment.center,
                child: microLabel('Video bệnh nhân',
                    color: const Color(0x80F3F2F2), size: 11, track: 0.18),
              ),
            ),
            SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            _overlay(Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                    width: 7,
                                    height: 7,
                                    decoration: const BoxDecoration(
                                        color: T.red, shape: BoxShape.circle)),
                                const SizedBox(width: 6),
                                microLabel('Đang ghi hình',
                                    color: T.onInk, size: 11, track: 0.1),
                              ],
                            )),
                            const SizedBox(width: 9),
                            _overlay(Text('06:24',
                                style: serif(11,
                                    weight: FontWeight.w600,
                                    spacing: 1.1,
                                    color: T.onInk,
                                    tabular: true))),
                          ],
                        ),
                        const SizedBox(height: 7),
                        // BR-76: only whole connected minutes are payable.
                        Align(
                          alignment: Alignment.centerLeft,
                          child: _overlay(Text('6 phút trọn vẹn · 3.000 đ',
                              style: serif(11,
                                  weight: FontWeight.w600,
                                  color: T.accent,
                                  tabular: true))),
                        ),
                        const SizedBox(height: 10),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 250),
                          child: _overlay(
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                microLabel('Phiên #2846 · UC 70',
                                    color: T.accent, size: 10, track: 0.14),
                                const SizedBox(height: 3),
                                Text('Nguyễn Thị Lan · 68',
                                    style: serif(15,
                                        weight: FontWeight.w600, color: T.onInk)),
                                const SizedBox(height: 2),
                                Text('Dị ứng: Penicillin, Aspirin, tôm cua',
                                    style: serif(11.5, color: const Color(0xBFF3F2F2))),
                              ],
                            ),
                            pad: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Align(
                          alignment: Alignment.centerRight,
                          child: Container(
                            width: 104,
                            height: 150,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: T.deep,
                              border: Border.all(color: const Color(0x59F3F2F2)),
                            ),
                            child: Text('Camera\ncủa bạn',
                                textAlign: TextAlign.center,
                                style: serif(10,
                                    height: 1.4,
                                    spacing: 1.4,
                                    color: T.onInk60)),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
                    child: Column(
                      children: [
                        _overlay(
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const PhosphorIcon(PhosphorIconsDuotone.warning,
                                  size: 17, color: T.reminder),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Text(
                                    'Nhắc: xác nhận lại mức dị ứng Aspirin trước khi kết luận về thuốc chống kết tập tiểu cầu.',
                                    style: serif(12,
                                        height: 1.45,
                                        color: const Color(0xE6F3F2F2))),
                              ),
                            ],
                          ),
                          pad: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            _ctl(PhosphorIconsDuotone.microphone),
                            _ctl(PhosphorIconsDuotone.videoCamera),
                            _ctl(PhosphorIconsDuotone.notePencil,
                                onTap: () => go(context, 'p24')),
                            _ctl(PhosphorIconsDuotone.firstAidKit,
                                onTap: () => go(context, 'p20')),
                            _ctl(PhosphorIconsDuotone.phoneX,
                                end: true, onTap: () => go(context, 'p26')),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
}

/// Ca đang tư vấn của dược sĩ — đầu tab Hàng đợi (p17). Mở lại app vẫn vào lại được phiên ACTIVE
/// (DFOI-29 AC5). Không có Supabase (prototype, test dựng màn) thì không hiện gì.
class ActiveConsultations extends StatefulWidget {
  const ActiveConsultations({super.key});
  @override
  State<ActiveConsultations> createState() => _ActiveConsultationsState();
}

class _ActiveConsultationsState extends State<ActiveConsultations> {
  final _api = ConsultationApi();
  List<ConsultSession> _sessions = const [];
  String? _error;

  @override
  void initState() {
    super.initState();
    if (Backend.ready) _load();
  }

  Future<void> _load() async {
    try {
      final s = await _api.mine('ACTIVE');
      if (mounted) {
        setState(() {
          _sessions = s;
          _error = null;
        });
      }
    } on ConsultationException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _open(ConsultSession s) async {
    await go(context, 'p19', s.id);
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return GestureDetector(
        onTap: _load,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Text('Chưa tải được ca đang tư vấn · chạm để thử lại', style: serif(12.5, color: T.red)),
        ),
      );
    }
    if (_sessions.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          microLabel('Đang tư vấn · ${_sessions.length}', color: T.primary, size: 10, track: 0.14),
          const SizedBox(height: 6),
          for (final s in _sessions)
            GestureDetector(
              onTap: () => _open(s),
              behavior: HitTestBehavior.opaque,
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 11),
                decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300))),
                child: Row(children: [
                  Avatar(_initials(s.patientName), size: 34, fill: T.primary, border: null, text: T.onInk),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(s.patientName, style: serif(14.5, weight: FontWeight.w600)),
                      Text(s.topic, style: serif(12, color: T.n700)),
                    ]),
                  ),
                  const PhosphorIcon(PhosphorIconsDuotone.chatCircleText, size: 18, color: T.primary),
                ]),
              ),
            ),
        ],
      ),
    );
  }
}
