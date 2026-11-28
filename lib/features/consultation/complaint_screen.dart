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

String _ddmm(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';

/// Lỗi của biểu mẫu, hoặc null khi gửi được (AC3).
String? complaintFormError(String? topic, String reason) {
  if (topic == null) return 'Chọn loại khiếu nại.';
  if (reason.trim().length < 20) return 'Mô tả vấn đề tối thiểu 20 ký tự.';
  return null;
}

/// Toàn bộ tin của một phiên, cũ trước (để chọn đính kèm). Đi đúng đường của chat
/// (DFOI-239): GET theo `nextAfter` tới khi hết trang.
Future<List<ConsultationMessage>> consultationHistory(
  ConsultationChatRepository repo,
  String sessionId,
) async {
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
  return byId.values.toList()..sort(
    (a, b) => BigInt.parse(a.sequence).compareTo(BigInt.parse(b.sequence)),
  );
}

class S42 extends StatefulWidget {
  const S42({super.key, this.api});

  final ConsultationApi? api;
  @override
  State<S42> createState() => _S42State();
}

class _S42State extends State<S42> {
  late final _api = widget.api ?? ConsultationApi();
  bool get _online => widget.api != null || Backend.ready;
  final _reason = TextEditingController();
  String? _topic;
  ConsultSession? _session;
  Complaint? _receipt;
  String? _linkedSessionId;
  bool _loadingSession = false, _sessionFailed = false;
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
    final arg = ModalRoute.of(context)?.settings.arguments;
    if (arg is String && arg.trim().isNotEmpty) {
      _linkedSessionId = arg;
      _topic = 'CONSULTATION';
      if (_online) _loadLinkedSession();
    } else if (_online) {
      _loadMine();
    } else {
      _mine = const [];
    }
  }

  Future<void> _loadLinkedSession() async {
    final id = _linkedSessionId;
    if (id == null || _loadingSession) return;
    setState(() {
      _loadingSession = true;
      _sessionFailed = false;
    });
    try {
      final session = await _api.session(id);
      if (mounted && session.id == id) setState(() => _session = session);
    } on ConsultationException {
      if (mounted) setState(() => _sessionFailed = true);
    } finally {
      if (mounted) setState(() => _loadingSession = false);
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
    if (!_online || _sending) return;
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
        description: past.isEmpty
            ? 'Bạn chưa có phiên tư vấn nào đã kết thúc.'
            : null,
        children: [
          for (final s in past)
            ClinicalChoiceRow(
              icon: PhosphorIconsRegular.chatCircleText,
              title: s.pharmacistName,
              description: [
                s.topic,
                if (s.endedAt != null) _ddmm(s.endedAt!),
              ].join('\n'),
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
    if (s == null || _sending) return;
    final List<ConsultationMessage> messages;
    try {
      messages = await consultationHistory(consultationRepository, s.id);
    } on ConsultationFailure catch (e) {
      if (mounted) snack(context, e.message);
      return;
    }
    if (!mounted) return;
    final picked = Set<String>.of(_picked);
    final confirmed = await showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      builder: (c) => StatefulBuilder(
        builder: (c, setSheet) => SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(c).height * 0.7,
            child: Column(
              children: [
                ListTile(
                  title: Text(
                    'Chọn tin nhắn đính kèm (${picked.length}/20)',
                    style: serif(16, weight: FontWeight.w600),
                  ),
                  subtitle: const Text('Admin chỉ thấy những tin bạn chọn.'),
                ),
                Expanded(
                  child: messages.isEmpty
                      ? const Center(
                          child: Text('Phiên này không có tin nhắn.'),
                        )
                      : ListView(
                          children: [
                            for (final m in messages)
                              CheckboxListTile(
                                value: picked.contains(m.id),
                                title: Text(
                                  m.content,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Text(
                                  m.senderId == s.patientId
                                      ? 'Bạn'
                                      : s.pharmacistName,
                                ),
                                onChanged: (on) => setSheet(() {
                                  if (on == true && picked.length < 20) {
                                    picked.add(m.id);
                                  } else {
                                    picked.remove(m.id);
                                  }
                                }),
                              ),
                          ],
                        ),
                ),
                Padding(
                  padding: const EdgeInsets.all(T.pageH),
                  child: PrimaryButton(
                    'Xong',
                    onTap: () => Navigator.pop(c, picked),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (mounted && confirmed != null && _session?.id == s.id) {
      setState(
        () => _picked
          ..clear()
          ..addAll(confirmed),
      );
    }
  }

  Future<void> _submit() async {
    if (_sending || _receipt != null) return;
    final error = complaintFormError(_topic, _reason.text);
    setState(() => _formError = error);
    if (error != null) return;
    if (!_online) {
      snack(context, 'Bản xem thử: chưa gửi.');
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _sending = true);
    try {
      final r = await _api.submitReport(
        topic: _topic!,
        reason: _reason.text.trim(),
        sessionId: _linkedSessionId ?? _session?.id,
        messageIds: _picked.toList(),
      );
      if (!mounted) return;
      if (_linkedSessionId != null) {
        setState(() => _receipt = r);
        return;
      }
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
          content: Text(
            'Mã khiếu nại của bạn: ${r.reference}\nChúng tôi sẽ báo khi có phản hồi.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Đóng'),
            ),
          ],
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
        child: ListView(
          padding: const EdgeInsets.all(T.pageH),
          children: [
            Text(
              '${r.reference} · ${complaintStatus(r.status)}',
              style: serif(17, weight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text(
              '${complaintTopics[r.topic] ?? r.topic} · gửi ${_ddmm(r.createdAt)}'
              '${r.pharmacistName == null ? '' : ' · phiên ${r.pharmacistName}'}',
              style: serif(12.5, color: T.n700),
            ),
            const SectionLabel('NỘI DUNG'),
            Text(r.reason, style: serif(14, height: 1.5)),
            const SectionLabel('PHẢN HỒI'),
            Text(
              r.adminNotes ?? 'Chưa có phản hồi.',
              style: serif(
                14,
                height: 1.5,
                color: r.adminNotes == null ? T.n600 : T.ink,
              ),
            ),
            if (r.attachments.isNotEmpty) ...[
              const SectionLabel('TIN NHẮN ĐÍNH KÈM'),
              for (final a in r.attachments)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        a.from == 'PATIENT' ? 'Bạn' : 'Dược sĩ',
                        style: serif(13, weight: FontWeight.w700),
                      ),
                      Text(a.content, style: serif(14, height: 1.45)),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    ),
  );

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Widget _sessionContext() {
    final session = _session;
    final linked = _linkedSessionId != null;
    return ShellCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (linked)
                const ClinicalIllustration(ClinicalArt.consultation, size: 58)
              else
                const ExcludeSemantics(
                  child: ClinicalGlyph(
                    PhosphorIconsRegular.chatCircleText,
                    tint: T.infoTint,
                    ink: T.infoInk,
                  ),
                ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Phiên tư vấn liên quan',
                      style: serif(14, color: T.n700),
                    ),
                    if (session != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        session.pharmacistName,
                        style: serif(16, weight: FontWeight.w700),
                      ),
                      if (session.topic.trim().isNotEmpty)
                        Text(session.topic, style: serif(14, color: T.n700)),
                      if (session.endedAt case final ended?)
                        Text(
                          'Kết thúc ngày ${_ddmm(ended)}',
                          style: serif(13, color: T.n700),
                        ),
                    ] else if (linked)
                      Text(
                        _loadingSession
                            ? 'Đang tải thông tin phiên…'
                            : 'Phiên đã được liên kết',
                        style: serif(15, weight: FontWeight.w600),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (!linked)
            Wrap(
              spacing: 8,
              children: [
                TextButton(
                  onPressed: _sending ? null : _pickSession,
                  child: Text(
                    session == null
                        ? 'Chọn phiên (không bắt buộc)'
                        : 'Đổi phiên',
                  ),
                ),
                if (session != null)
                  TextButton(
                    onPressed: _sending
                        ? null
                        : () => setState(() {
                            _session = null;
                            _picked.clear();
                          }),
                    child: const Text('Gỡ phiên'),
                  ),
              ],
            ),
          if (_sessionFailed)
            TextButton(
              onPressed: _sending ? null : _loadLinkedSession,
              child: const Text('Tải lại thông tin phiên'),
            ),
          if (session != null) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _sending ? null : _pickMessages,
              icon: const Icon(PhosphorIconsRegular.paperclip, size: 18),
              label: Text(
                _picked.isEmpty
                    ? 'Đính kèm tin nhắn'
                    : '${_picked.length} tin nhắn đã chọn',
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _form() => ShellCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Loại khiếu nại', style: serif(15, weight: FontWeight.w700)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final entry in complaintTopics.entries)
              ChoiceChip(
                label: Text(entry.value),
                selected: _topic == entry.key,
                showCheckmark: false,
                selectedColor: T.infoTint,
                onSelected: _sending
                    ? null
                    : (_) => setState(() {
                        _topic = entry.key;
                        _formError = null;
                      }),
              ),
          ],
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _reason,
          enabled: !_sending,
          onChanged: (_) {
            if (_formError != null) setState(() => _formError = null);
          },
          minLines: 4,
          maxLines: 8,
          maxLength: 2000,
          style: serif(15),
          decoration: const InputDecoration(
            labelText: 'Mô tả vấn đề',
            helperText: 'Nhập ít nhất 20 ký tự.',
            alignLabelWithHint: true,
          ),
        ),
        if (_formError case final String error)
          Semantics(
            liveRegion: true,
            child: Text(error, style: serif(14, color: T.red)),
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final receipt = _receipt;
    return PopScope(
      canPop: !_sending,
      child: Screen(
        bottomSafeArea: true,
        masthead: const Masthead(
          kicker: '',
          title: 'Gửi khiếu nại',
          back: true,
        ),
        footer: receipt == null
            ? ColoredBox(
                color: T.shell,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(T.pageH, 10, T.pageH, 12),
                  child: PrimaryButton(
                    _sending ? 'Đang gửi…' : 'Gửi khiếu nại',
                    onTap: _sending ? null : _submit,
                  ),
                ),
              )
            : null,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (receipt != null)
              ClinicalSpotlight(
                tint: T.infoTint,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Đã gửi khiếu nại',
                                style: serif(
                                  20,
                                  weight: FontWeight.w700,
                                  height: 1.25,
                                ),
                              ),
                              const SizedBox(height: 6),
                              SelectableText(
                                'Mã khiếu nại: ${receipt.reference}',
                                style: serif(15, weight: FontWeight.w600),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        const ClinicalIllustration(
                          ClinicalArt.receipt,
                          size: 76,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Bạn sẽ nhận thông báo khi có phản hồi.',
                      style: serif(14, color: T.n700, height: 1.45),
                    ),
                    const SizedBox(height: 14),
                    PrimaryButton('Quay lại', onTap: () => back(context)),
                  ],
                ),
              )
            else ...[
              _sessionContext(),
              const SizedBox(height: 12),
              _form(),
              if (_linkedSessionId == null) ...[
                const SectionLabel('Khiếu nại của tôi'),
                if (_mine == null)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_mine!.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      'Bạn chưa gửi khiếu nại nào.',
                      style: serif(14, color: T.n700),
                    ),
                  )
                else
                  for (final report in _mine!)
                    HairlineRow(
                      title: complaintTopics[report.topic] ?? report.topic,
                      subtitle:
                          '${report.reference}\n${_ddmm(report.createdAt)}\n${complaintStatus(report.status)}',
                      chevron: true,
                      onTap: () => _openReport(report),
                    ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
