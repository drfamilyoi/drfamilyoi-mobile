// Group F — Notes & advice (UC-PHAR-08 · UC 59, 50).
import '../../prototype/design.dart' show ClinicalConfirmation, showClinicalConfirmation;
import 'package:flutter/material.dart';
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
    if (_text.text.trim().isEmpty) {
      snack(context, 'Ghi chú đang trống.');
      return;
    }
    setState(() => _saving = true);
    try {
      final n = await _api.saveNote(_id!, _text.text);
      if (!mounted) return;
      setState(() => _note = n);
      snack(context, cons015);
    } on ConsultationException catch (e) {
      if (!mounted) return;
      snack(context, e.message);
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
    final sample = _id == null;
    final note = _note;
    final editable = !sample && (note?.editable ?? false);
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
      top: PharmTopBar(
        kicker: 'Consultation note · UC-72',
        title: 'Ghi chú phiên tư vấn',
        back: true,
        onBack: () => back(context),
        trailing: sample ? 'Mẫu' : (editable ? 'Đang mở' : 'Chỉ đọc'),
      ),
      body: gap(15, [
        const Panel(
          'Ghi chú chỉ bạn xem được — bệnh nhân không bao giờ thấy. Sửa được tới khi phiên kết thúc.',
          icon: PhosphorIconsDuotone.lockSimple,
          iconColor: T.primary,
        ),
        if (_error != null) Text(_error!, style: serif(13, color: T.red)),
        if (!sample && note == null && _error != null)
          Btn.outline('Thử lại', onTap: _load)
        else if (!sample && note == null)
          const Center(child: CircularProgressIndicator(color: T.primary))
        else
          TextField(
            controller: _text,
            readOnly: !editable,
            onChanged: (_) => setState(() {}),
            minLines: 10,
            maxLines: null,
            maxLength: 10000,
            style: serif(14, height: 1.5),
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              hintText: 'S: bệnh nhân kể…\nO: dữ liệu…\nA: nhận định…\nP: kế hoạch…',
              hintStyle: serif(14, color: T.n500, height: 1.5),
            ),
          ),
        if (updated != null)
          Text(
              'Lưu lần cuối ${updated.hour.toString().padLeft(2, '0')}:${updated.minute.toString().padLeft(2, '0')} '
              '${updated.day.toString().padLeft(2, '0')}.${updated.month.toString().padLeft(2, '0')}',
              style: serif(11.5, color: T.n700)),
      ]),
      footer: editable ? Btn('Lưu ghi chú', pad: 14, size: 13.5, busy: _saving, onTap: _saving ? null : _save) : null,
    ));
  }
}
