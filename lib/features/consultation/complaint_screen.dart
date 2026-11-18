// S42 · Gửi & theo dõi khiếu nại (UC-50, DFOI-55). Route argument (không bắt buộc): id phiên tư
// vấn — mở từ S35 thì phiên đó được gắn sẵn. Gắn một phiên rồi thì chọn tin nhắn để đính kèm:
// chỉ những tin được chọn được chụp lại cho Admin xem, phần còn lại của cuộc trò chuyện ở yên.
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../pharmacist/data/backend.dart';
import '../../prototype/design.dart';
import 'consultation_actions.dart';
import 'consultation_api.dart';
import 'consultation_models.dart';
import 'consultation_repository.dart';
import 'consultation_runtime.dart';

const complaintTopics = {
  'CONSULTATION': 'Chất lượng tư vấn',
  'PAYMENT': 'Thanh toán',
  'TECHNICAL': 'Kỹ thuật',
  'OTHER': 'Khác',
};

String complaintStatus(String s) => switch (s) {
      'IN_PROGRESS' => 'Đang xử lý',
      'RESOLVED' => 'Đã giải quyết',
      _ => 'Đã tiếp nhận',
    };

String _ddmm(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';

/// Lỗi của biểu mẫu, hoặc null khi gửi được (AC3).
String? complaintFormError(String? topic, String reason) {
  if (topic == null) return 'Chọn loại khiếu nại.';
  if (reason.trim().length < 20) return 'Mô tả vấn đề tối thiểu 20 ký tự.';
  return null;
}

/// Toàn bộ tin của một phiên, cũ trước (để chọn đính kèm). Đi đúng đường của chat
/// (DFOI-239): GET theo `nextAfter` tới khi hết trang.
Future<List<ConsultationMessage>> consultationHistory(ConsultationChatRepository repo, String sessionId) async {
  final byId = <String, ConsultationMessage>{};
  var cursor = '0';
  for (var page = 0; page < 200; page++) {
    final p = await repo.messages(sessionId, after: cursor);
    for (final m in p.items) {
      byId[m.id] = m;
    }
    // Con trỏ không tiến thì dừng, đừng quay vòng.
    if (!p.hasMore || BigInt.parse(p.nextAfter) <= BigInt.parse(cursor)) break;
    cursor = p.nextAfter;
  }
  return byId.values.toList()..sort((a, b) => BigInt.parse(a.sequence).compareTo(BigInt.parse(b.sequence)));
}

class S42 extends StatefulWidget {
  const S42({super.key});
  @override
  State<S42> createState() => _S42State();
}

class _S42State extends State<S42> {
  final _api = ConsultationApi();
  final _reason = TextEditingController();
  String? _topic;
  ConsultSession? _session;
  final Set<String> _picked = {};
  List<Complaint>? _mine;
  String? _formError;
  bool _sending = false;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (!Backend.ready) {
      _mine = const [];
      return;
    }
    _loadMine();
    final arg = ModalRoute.of(context)?.settings.arguments;
    if (arg is String) {
      _topic = 'CONSULTATION';
      _api.session(arg).then((session) {
        if (mounted && _session == null) setState(() => _session = session);
      }, onError: (_) {
        if (mounted && _session == null) {
          setState(() => _formError = 'Không tải được tin nhắn của phiên để đính kèm.');
        }
      });
    }
  }

  Future<void> _loadMine() async {
    try {
      final m = await _api.myReports();
      if (mounted) setState(() => _mine = m);
    } on ConsultationException catch (e) {
      if (mounted) {
        setState(() => _mine = const []);
        snack(context, e.message);
      }
    }
  }

  Future<void> _pickSession() async {
    if (!Backend.ready) return;
    final List<ConsultSession> past;
    try {
      past = await _api.mine('COMPLETED');
    } on ConsultationException catch (e) {
      if (mounted) snack(context, e.message);
      return;
    }
    if (!mounted) return;
    final chosen = await showModalBottomSheet<ConsultSession>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (c) => ClinicalChoiceSheet(
        title: 'Chọn phiên tư vấn',
        description: past.isEmpty ? 'Bạn chưa có phiên tư vấn nào đã kết thúc.' : null,
        children: [
          for (final s in past)
            ClinicalChoiceRow(
              icon: PhosphorIconsRegular.chatCircleText,
              title: s.pharmacistName,
              description: [s.topic, if (s.endedAt != null) _ddmm(s.endedAt!)].join('\n'),
              onTap: () => Navigator.pop(c, s),
            ),
        ],
      ),
    );
    if (chosen != null && mounted) {
      setState(() {
        _session = chosen;
        _picked.clear();
      });
    }
  }

  Future<void> _pickMessages() async {
    final s = _session;
    if (s == null) return;
    final List<ConsultationMessage> messages;
    try {
      messages = await consultationHistory(consultationRepository, s.id);
    } on ConsultationFailure catch (e) {
      if (mounted) snack(context, e.message);
      return;
    }
    if (!mounted) return;
    final picked = Set<String>.of(_picked);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (c) => StatefulBuilder(
        builder: (c, setSheet) => SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(c).height * 0.7,
            child: Column(children: [
              ListTile(
                title: Text('Chọn tin nhắn đính kèm (${picked.length}/20)', style: serif(16, weight: FontWeight.w600)),
                subtitle: const Text('Admin chỉ thấy những tin bạn chọn.'),
              ),
              Expanded(
                child: messages.isEmpty
                    ? const Center(child: Text('Phiên này không có tin nhắn.'))
                    : ListView(children: [
                        for (final m in messages)
                          CheckboxListTile(
                            value: picked.contains(m.id),
                            title: Text(m.content, maxLines: 3, overflow: TextOverflow.ellipsis),
                            subtitle: Text(m.senderId == s.patientId ? 'Bạn' : s.pharmacistName),
                            onChanged: (on) => setSheet(() {
                              if (on == true && picked.length < 20) {
                                picked.add(m.id);
                              } else {
                                picked.remove(m.id);
                              }
                            }),
                          ),
                      ]),
              ),
              Padding(
                padding: const EdgeInsets.all(T.pageH),
                child: PrimaryButton('Xong', onTap: () => Navigator.pop(c)),
              ),
            ]),
          ),
        ),
      ),
    );
    if (mounted) {
      setState(() => _picked
        ..clear()
        ..addAll(picked));
    }
  }

  Future<void> _submit() async {
    final error = complaintFormError(_topic, _reason.text);
    setState(() => _formError = error);
    if (error != null) return;
    if (!Backend.ready) {
      snack(context, 'Bản xem thử: chưa gửi.');
      return;
    }
    setState(() => _sending = true);
    try {
      final r = await _api.submitReport(
          topic: _topic!, reason: _reason.text.trim(), sessionId: _session?.id, messageIds: _picked.toList());
      if (!mounted) return;
      setState(() {
        _reason.clear();
        _picked.clear();
        _session = null;
        _topic = null;
        _mine = [r, ...?_mine];
      });
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          scrollable: true,
          title: const Text('Đã gửi khiếu nại'),
          content: Text('Mã khiếu nại của bạn: ${r.reference}\nChúng tôi sẽ báo khi có phản hồi.'),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Đóng'))],
        ),
      );
    } on ConsultationException catch (e) {
      if (mounted) snack(context, e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _openReport(Complaint r) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (c) => SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(c).height * 0.7,
            child: ListView(padding: const EdgeInsets.all(T.pageH), children: [
              Text('${r.reference} · ${complaintStatus(r.status)}', style: serif(17, weight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text('${complaintTopics[r.topic] ?? r.topic} · gửi ${_ddmm(r.createdAt)}'
                  '${r.pharmacistName == null ? '' : ' · phiên ${r.pharmacistName}'}',
                  style: serif(12.5, color: T.n700)),
              const SectionLabel('NỘI DUNG'),
              Text(r.reason, style: serif(14, height: 1.5)),
              const SectionLabel('PHẢN HỒI'),
              Text(r.adminNotes ?? 'Chưa có phản hồi.', style: serif(14, height: 1.5, color: r.adminNotes == null ? T.n600 : T.ink)),
              if (r.attachments.isNotEmpty) ...[
                const SectionLabel('TIN NHẮN ĐÍNH KÈM'),
                for (final a in r.attachments)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(a.from == 'PATIENT' ? 'Bạn' : 'Dược sĩ',
                            style: serif(13, weight: FontWeight.w700)),
                        Text(a.content, style: serif(14, height: 1.45)),
                      ],
                    ),
                  ),
              ],
            ]),
          ),
        ),
      );

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = _session;
    return Screen(
      masthead: Masthead(kicker: 'KHIẾU NẠI', title: 'Gửi khiếu nại', back: true, onBack: () => back(context)),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const ClinicalPageIntro(
            title: 'Yêu cầu hỗ trợ',
            description: 'Chọn vấn đề cần hỗ trợ. Bạn có thể đính kèm phiên tư vấn và chọn tin nhắn liên quan.',
            art: ClinicalArt.consultation,
          ),
          const SizedBox(height: 16),
          ShellCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Loại khiếu nại', style: serif(15, weight: FontWeight.w700)),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final e in complaintTopics.entries)
                    Chip2(e.value, selected: _topic == e.key, onTap: () => setState(() => _topic = e.key)),
                ]),
                const SizedBox(height: 18),
                Text('Phiên tư vấn liên quan', style: serif(15, weight: FontWeight.w700)),
                const SizedBox(height: 4),
                if (s != null) ...[
                  Text(s.pharmacistName, style: serif(14, weight: FontWeight.w600)),
                  if (s.topic.isNotEmpty) Text(s.topic, style: serif(13, color: T.n700)),
                ],
                Wrap(spacing: 8, children: [
                  TextButton(
                    onPressed: _pickSession,
                    child: Text(s == null ? 'Chọn phiên (không bắt buộc)' : 'Đổi phiên'),
                  ),
                  if (s != null)
                    TextButton(
                      onPressed: () => setState(() {
                        _session = null;
                        _picked.clear();
                      }),
                      child: const Text('Gỡ phiên'),
                    ),
                ]),
                if (s != null)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: OutlinedButton.icon(
                      onPressed: _pickMessages,
                      icon: const Icon(PhosphorIconsRegular.paperclip, size: 18),
                      label: Text(_picked.isEmpty ? 'Đính kèm tin nhắn' : 'Sửa ${_picked.length} tin nhắn đã chọn'),
                    ),
                  ),
                const SizedBox(height: 16),
                TextField(
                  controller: _reason,
                  minLines: 4,
                  maxLines: 8,
                  maxLength: 2000,
                  style: serif(14),
                  decoration: const InputDecoration(
                    labelText: 'Mô tả vấn đề',
                    helperText: 'Nhập ít nhất 20 ký tự.',
                    alignLabelWithHint: true,
                  ),
                ),
              ],
            ),
          ),
          if (_formError != null) Text(_formError!, style: serif(13, color: T.red)),
          const SizedBox(height: 12),
          PrimaryButton(_sending ? 'Đang gửi…' : 'Gửi khiếu nại', onTap: _sending ? null : _submit),
          const SizedBox(height: 12),
          Text('Chúng tôi phản hồi trong vòng 24 giờ.', style: serif(11.5, color: T.n600)),
          const SectionLabel('KHIẾU NẠI CỦA TÔI'),
          const InkRule(bottom: 4),
          if (_mine == null)
            const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()))
          else if (_mine!.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text('Bạn chưa gửi khiếu nại nào.', style: serif(13.5, color: T.n700)),
            )
          else
            for (final r in _mine!)
              HairlineRow(
                title: complaintTopics[r.topic] ?? r.topic,
                subtitle: '${r.reference}\n${_ddmm(r.createdAt)}\n${complaintStatus(r.status)}',
                chevron: true,
                onTap: () => _openReport(r),
              ),
        ],
      ),
    );
  }
}
