// Group F — Notes & advice (UC-PHAR-08 · UC 59, 50).
import '../../prototype/design.dart' show ClinicalConfirmation, showClinicalConfirmation;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../features/consultation/consultation_actions.dart';
import '../../features/consultation/consultation_api.dart';
import '../data/backend.dart';
import '../design.dart';

/// 24 · Ghi chú phiên — the pharmacist's private note for one consultation (DFOI-30, UC-72).
/// Only this pharmacist ever sees it, never the patient (SRS 3.5.5). Editable while the session
/// is ACTIVE, read-only once it is COMPLETED. Route argument: the consultation id.
class P24ConsultNote extends StatefulWidget {
  const P24ConsultNote({super.key});
  @override
  State<P24ConsultNote> createState() => _P24ConsultNoteState();
}

class _P24ConsultNoteState extends State<P24ConsultNote> {
  final _api = ConsultationApi();
  final _text = TextEditingController();
  String? _id;
  ConsultNote? _note;
  String? _error;
  String? _inputError;
  bool _saving = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final arg = ModalRoute.of(context)?.settings.arguments;
    if (_id == null && arg is String && Backend.ready) {
      _id = arg;
      _load();
    }
  }

  Future<void> _load() async {
    try {
      final n = await _api.note(_id!);
      if (!mounted) return;
      setState(() {
        // chữ đang gõ dở (khác bản đã lưu) thì giữ nguyên, chỉ cập nhật trạng thái đã lưu
        if (_text.text == (_note?.content ?? '')) _text.text = n.content;
        _note = n;
        _error = null;
      });
    } on ConsultationException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _save() async {
    if (_saving || _note?.editable != true) return;
    final content = _text.text.trim();
    final error = content.isEmpty
        ? 'Nhập nội dung ghi chú.'
        : content.runes.length > 10000
        ? 'Ghi chú tối đa 10.000 ký tự.'
        : null;
    setState(() {
      _inputError = error;
      _saving = error == null;
      _error = null;
    });
    if (error != null) return;
    try {
      final n = await _api.saveNote(_id!, content);
      if (!mounted) return;
      setState(() {
        _text.text = n.content;
        _note = n;
      });
      snack(context, cons015);
    } on ConsultationException catch (e) {
      if (!mounted) return;
      setState(() => _inputError = e.message);
      if (e.status == 409) _load(); // phiên vừa kết thúc: chuyển sang chỉ đọc
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final note = _note;
    final editable = note?.editable ?? false;
    final updated = note?.updatedAt;
    final dirty = editable && _text.text != (note?.content ?? '');
    return PopScope(
      canPop: !dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final nav = Navigator.of(context);
        final leave = await showClinicalConfirmation(
          context,
          ClinicalConfirmation(
            title: 'Bỏ thay đổi chưa lưu?',
            message: 'Nội dung vừa chỉnh sửa sẽ không được lưu vào ghi chú tư vấn.',
            confirmLabel: 'Bỏ',
            cancelLabel: 'Ở lại',
            destructive: true,
          ),
        );
        if (leave == true) nav.pop();
      },
      child: PScreen(
        top: const PharmTopBar(
          kicker: '',
          title: 'Ghi chú phiên tư vấn',
          back: true,
        ),
        body: gap(14, [
          ShellCard(
            color: T.tint,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  PhosphorIconsRegular.lockSimple,
                  size: 20,
                  color: T.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Ghi chú riêng tư',
                        style: serif(15, weight: FontWeight.w700),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Chỉ bạn xem được. Bạn có thể sửa khi phiên đang mở.',
                        style: serif(14, color: T.n700, height: 1.4),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (_id == null)
            const Panel('Ghi chú chỉ có trong phiên tư vấn.')
          else if (note == null && _error != null) ...[
            ErrorNote(_error!),
            Btn.outline('Thử lại', onTap: _load),
          ] else if (note == null)
            const LinearProgressIndicator()
          else
            ShellCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    editable ? 'Nội dung' : 'Nội dung đã lưu',
                    style: serif(16, weight: FontWeight.w700),
                  ),
                  const SizedBox(height: 10),
                  if (editable)
                    TextField(
                      controller: _text,
                      readOnly: _saving,
                      onChanged: (_) => setState(() => _inputError = null),
                      minLines: 7,
                      maxLines: 12,
                      maxLength: 10000,
                      textCapitalization: TextCapitalization.sentences,
                      style: serif(15, height: 1.5),
                      decoration: InputDecoration(
                        hintText:
                            'Ghi lại vấn đề người dùng trao đổi, nội dung tư vấn và việc cần theo dõi.',
                        errorText: _inputError,
                        errorMaxLines: 3,
                        border: const OutlineInputBorder(),
                      ),
                    )
                  else
                    Text(
                      note.content.isEmpty ? 'Chưa có ghi chú.' : note.content,
                      style: serif(15, height: 1.5),
                    ),
                  if (!editable && _inputError != null) ErrorNote(_inputError!),
                  if (updated != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Lưu lần cuối ${DateFormat('HH:mm · dd/MM/yyyy').format(updated.toLocal())}',
                      style: serif(13, color: T.n700),
                    ),
                  ],
                ],
              ),
            ),
        ]),
        footer: editable
            ? Btn(
                'Lưu ghi chú',
                busy: _saving,
                onTap: dirty && !_saving ? _save : null,
              )
            : null,
      ),
    );
  }
}

/// 25 · Lời khuyên gửi bệnh nhân — the patient-facing advice document.
class P25PatientAdvice extends StatelessWidget {
  const P25PatientAdvice({super.key});

  Widget _item(String num, List<InlineSpan> spans,
          {bool escalation = false, bool last = false}) =>
      Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          border: Border(
              bottom: last ? BorderSide.none : const BorderSide(color: T.n300)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 18,
              child: Text(num,
                  style: serif(15,
                      weight: FontWeight.w600,
                      color: escalation ? T.red : T.primary)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: RichText(
                text: TextSpan(
                  style: serif(13.5,
                      height: 1.5, color: escalation ? T.redDeepest : T.ink),
                  children: spans,
                ),
              ),
            ),
          ],
        ),
      );

  static TextSpan _b(String t, {bool esc = false}) => TextSpan(
      text: t,
      style: serif(13.5,
          weight: FontWeight.w600, height: 1.5, color: esc ? T.redDeepest : T.ink));

  @override
  Widget build(BuildContext context) => PScreen(
        top: PharmTopBar(
          kicker: 'Written advice · UC-PHAR-08',
          title: 'Lời khuyên gửi bệnh nhân',
          back: true,
          onBack: () => back(context),
        ),
        body: gap(14, [
          Text(
              'Bản này bệnh nhân giữ lại trong app, đọc được cả khi offline, và có thể xuất PDF cho bác sĩ. Viết bằng lời thường, tránh thuật ngữ.',
              style: serif(13, color: T.n700, height: 1.5)),
          Container(
            padding: const EdgeInsets.fromLTRB(15, 15, 15, 17),
            decoration: BoxDecoration(border: Border.all(color: T.ink)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.only(bottom: 9),
                  decoration: const BoxDecoration(
                      border: Border(bottom: BorderSide(color: T.n300))),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                          child: microLabel('Lời khuyên dược sĩ',
                              color: T.primary, size: 10, track: 0.16)),
                      Text('04.08.2026', style: serif(10.5, color: T.n700)),
                    ],
                  ),
                ),
                const SizedBox(height: 11),
                Text(
                    'Ba thuốc của cô uống chung được, chỉ cần theo dõi huyết áp mấy ngày đầu.',
                    style: serif(16, weight: FontWeight.w600, height: 1.25)),
                const SizedBox(height: 12),
                _item('1', [
                  const TextSpan(text: 'Amlodipin uống '),
                  _b('buổi sáng sau ăn'),
                  const TextSpan(text: ', cùng lúc với Metformin sáng.'),
                ]),
                _item('2', [
                  const TextSpan(text: 'Ba ngày đầu, '),
                  _b('đo huyết áp mỗi tối'),
                  const TextSpan(text: ' và ghi vào app để tôi xem lại.'),
                ]),
                _item('3', [
                  const TextSpan(text: 'Khi đứng lên từ giường hoặc ghế, '),
                  _b('đứng chậm'),
                  const TextSpan(text: ' — thuốc mới có thể gây choáng nhẹ.'),
                ]),
                _item('!', [
                  const TextSpan(text: 'Gọi lại ngay nếu '),
                  _b('phù mắt cá chân', esc: true),
                  const TextSpan(text: ', choáng nhiều, hoặc huyết áp dưới 100/60.'),
                ], escalation: true, last: true),
                const SizedBox(height: 13),
                Container(
                  padding: const EdgeInsets.only(top: 11),
                  decoration: const BoxDecoration(
                      border: Border(top: BorderSide(color: T.ink))),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('DS. Trần Minh Khoa',
                                style: serif(13.5, weight: FontWeight.w600)),
                            const SizedBox(height: 2),
                            microLabel('CCHN 257/CCHN-D-SYT-HCM', size: 10.5, track: 0.09),
                          ],
                        ),
                      ),
                      Container(
                        width: 44,
                        height: 44,
                        color: T.n200,
                        alignment: Alignment.center,
                        child: Text('QR xác\nthực',
                            textAlign: TextAlign.center,
                            style: serif(8,
                                height: 1.3, spacing: 0.48, color: T.n700)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const ToggleRow('Tạo nhắc đo huyết áp cho bệnh nhân',
              rationale: '3 ngày · 20:00 · cần bệnh nhân đồng ý',
              value: true,
              topRule: true),
        ]),
        footer: Row(
          children: [
            Expanded(
              child: Btn('Gửi cho bệnh nhân',
                  pad: 14, size: 13.5, onTap: () => go(context, 'p26')),
            ),
            const SizedBox(width: 9),
            GestureDetector(
              onTap: () => back(context),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
                decoration: BoxDecoration(
                    border: Border.all(color: T.ink),
                    borderRadius: BorderRadius.circular(2)),
                child: Text('Sửa', style: serif(13)),
              ),
            ),
          ],
        ),
      );
}

/// 26 · Kết thúc phiên — session Completed (UC 73) and the payable-minute
/// record it produces (BR-76, BR-81).
class P26SessionEnd extends StatelessWidget {
  const P26SessionEnd({super.key});
  @override
  Widget build(BuildContext context) => PScreen(
        top: const PharmTopBar(
            kicker: 'Session completed', title: 'Kết thúc phiên #2846'),
        padding: const EdgeInsets.fromLTRB(T.pageH, 18, T.pageH, 16),
        body: gap(16, [
          Container(
            padding: const EdgeInsets.only(bottom: 15),
            decoration:
                const BoxDecoration(border: Border(bottom: BorderSide(color: T.ink))),
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: T.tint,
                    shape: BoxShape.circle,
                    border: Border.all(color: T.primary),
                  ),
                  child: const PhosphorIcon(PhosphorIconsDuotone.checkCircle,
                      size: 20, color: T.primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Đã gửi lời khuyên',
                          style: serif(19, weight: FontWeight.w600, height: 1.15)),
                      const SizedBox(height: 2),
                      Text('Ghi chú đã ký · bệnh nhân nhận được lúc 09:52',
                          style: serif(12, color: T.n700)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          cellGrid(cols: 2, [
            statCell('Thời gian kết nối', '31:25',
                valueSize: 24,
                pad: const EdgeInsets.symmetric(horizontal: 13, vertical: 12)),
            statCell('Hình thức', 'Video',
                valueSize: 24,
                pad: const EdgeInsets.symmetric(horizontal: 13, vertical: 12)),
          ]),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHead('Tính tiền phiên này'),
              KV('Thời gian kết nối đo được', money('31 phút 25 giây')),
              KV('Điều kiện', money('Cuộc gọi từ 1 phút')),
              KV('Đơn giá', money('30.000 đ / phiên')),
              KV.total('Cộng vào kỳ tháng 08',
                  money('30.000 đ', color: T.primary, size: 16, w: FontWeight.w600)),
              const SizedBox(height: 7),
              Text(
                  'Phiên có cuộc gọi kết nối từ 1 phút được tính một lần, dù gọi lại nhiều lần. Tin nhắn trong phiên không tính tiền. Kỳ tháng 08 được Admin chuyển khoản trước 05.09.',
                  style: serif(11.5, color: T.n700, height: 1.45)),
            ],
          ),
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(border: Border.all(color: T.n300)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                microLabel('Theo dõi sau ca', size: 10, track: 0.16),
                const SizedBox(height: 9),
                Row(
                  children: [
                    Expanded(
                        child: Text('Nhắc tôi xem lại huyết áp cô Lan',
                            style: serif(13.5))),
                    Text('Sau 3 ngày', style: serif(12, color: T.primary)),
                  ],
                ),
              ],
            ),
          ),
        ]),
        footer: Column(
          children: [
            Btn('Về ca trực · nhận phiên tiếp',
                size: 14, onTap: () => goRoot(context, 'p11')),
            const SizedBox(height: 9),
            Btn('Xem thu nhập & thanh toán',
                bg: Colors.transparent,
                fg: T.ink,
                border: T.ink,
                pad: 12,
                size: 13.5,
                onTap: () => goRoot(context, 'p29')),
          ],
        ),
      );
}
