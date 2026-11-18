// DFOI-359 · Kiểm duyệt chuyên môn (DFOI-355 AC2–AC6). P57 hàng chờ, P58 một ca.
import 'package:flutter/material.dart';

import '../../features/consultation/consultation_api.dart';
import '../data/backend.dart';
import '../data/clinical_review.dart';
import '../design.dart';

String _dmy(DateTime? d) => d == null ? '' : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

/// Cờ kiểm duyệt của chính mình, qua `am_i_clinical_reviewer()` (migration 111): cột
/// `pharmacist_profiles.is_clinical_reviewer` không cấp SELECT cho client (020). Lỗi = không hiện mục.
Future<bool> isClinicalReviewer() async {
  if (!Backend.ready || Backend.uid == null) return false;
  try {
    return await Backend.db.rpc('am_i_clinical_reviewer') == true;
  } catch (_) {
    return false;
  }
}

class P57ReviewQueue extends StatefulWidget {
  final ConsultationApi? api;
  const P57ReviewQueue({super.key, this.api});
  @override
  State<P57ReviewQueue> createState() => _P57State();
}

class _P57State extends State<P57ReviewQueue> {
  late final _api = widget.api ?? ConsultationApi();
  String _tab = 'unclaimed';
  late Future<ReviewQueuePage> _page = _load();

  Future<ReviewQueuePage> _load() async => ReviewQueuePage.fromJson(await _api.clinicalQueue(_tab));

  void _switch(String tab) => setState(() {
        _tab = tab;
        _page = _load();
      });

  Future<void> _refresh() async {
    setState(() => _page = _load());
    await _page.catchError((_) => const ReviewQueuePage([], 1, 1));
  }

  @override
  Widget build(BuildContext context) => PScreen(
        onRefresh: _refresh,
        top: PharmTopBar(kicker: 'Khiếu nại · DFOI-355', title: 'Kiểm duyệt chuyên môn', back: true, onBack: () => Navigator.of(context).maybePop()),
        body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            for (final (key, label) in reviewTabs)
              Expanded(
                child: GestureDetector(
                  key: ValueKey('review-tab-$key'),
                  onTap: () => _switch(key),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(border: Border(bottom: BorderSide(color: _tab == key ? T.primary : T.n300, width: 2))),
                    alignment: Alignment.center,
                    child: Text(label, style: TextStyle(fontWeight: _tab == key ? FontWeight.w600 : FontWeight.w400)),
                  ),
                ),
              ),
          ]),
          const SizedBox(height: 12),
          FutureBuilder<ReviewQueuePage>(
            future: _page,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
              }
              if (snap.hasError) {
                // Lỗi tải hiện thử lại, không bao giờ là danh sách rỗng.
                return Column(children: [
                  Panel(snap.error is ConsultationException ? (snap.error as ConsultationException).message : ConsultationApi.busy),
                  const SizedBox(height: 12),
                  Btn('Thử lại', onTap: _refresh),
                ]);
              }
              final items = snap.data!.items;
              if (items.isEmpty) return Panel(_tab == 'unclaimed' ? 'Không có ca nào chờ nhận.' : 'Chưa có ca nào.');
              return Column(children: [
                for (final i in items)
                  NavRow(
                    i.topic.isEmpty ? i.reference : i.topic,
                    sub: [
                      if (i.topic.isNotEmpty) i.reference,
                      priorityLabel(i.priority),
                      if (i.finding != null) findingLabels[i.finding] ?? i.finding!,
                      _dmy(i.createdAt),
                    ].where((line) => line.isNotEmpty).join('\n'),
                    key: ValueKey('review-item-${i.id}'),
                    onTap: () async {
                      await go(context, 'p58', i.id);
                      if (mounted) _refresh();
                    },
                  ),
              ]);
            },
          ),
        ]),
      );
}

class P58ReviewCase extends StatefulWidget {
  final ConsultationApi? api;
  final String? caseId; // test; route arg otherwise
  const P58ReviewCase({super.key, this.api, this.caseId});
  @override
  State<P58ReviewCase> createState() => _P58State();
}

class _P58State extends State<P58ReviewCase> {
  late final _api = widget.api ?? ConsultationApi();
  String? _id;
  Future<ReviewCase>? _case;
  String? _finding;
  final _rationale = TextEditingController();
  final _notes = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _id ??= widget.caseId ?? ModalRoute.of(context)?.settings.arguments as String?;
    _case ??= _id == null ? null : _reload();
  }

  Future<ReviewCase> _reload() async => ReviewCase.fromJson(await _api.clinicalCase(_id!));

  Future<void> _act(Future<void> Function() run, String done) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await run();
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(done)));
      setState(() => _case = _reload());
    } on ConsultationException catch (e) {
      setState(() => _error = e.message);
    } catch (_) {
      setState(() => _error = ConsultationApi.busy);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _rationale.dispose();
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PScreen(
        top: PharmTopBar(kicker: 'Kiểm duyệt chuyên môn', title: 'Đánh giá ca', back: true, onBack: () => Navigator.of(context).maybePop()),
        body: _case == null
            ? const Panel('Mở một ca từ hàng chờ.')
            : FutureBuilder<ReviewCase>(
                future: _case,
                builder: (context, snap) {
                  if (snap.connectionState != ConnectionState.done) {
                    return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
                  }
                  if (snap.hasError) {
                    return Column(children: [
                      Panel(snap.error is ConsultationException ? (snap.error as ConsultationException).message : ConsultationApi.busy),
                      const SizedBox(height: 12),
                      Btn('Thử lại', onTap: () => setState(() => _case = _reload())),
                    ]);
                  }
                  final c = snap.data!;
                  final s = c.sessionSummary;
                  return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    ShellCard(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Text(c.reference, style: serif(18, weight: FontWeight.w700)),
                        const SizedBox(height: 6),
                        Align(alignment: AlignmentDirectional.centerStart, child: Pill.neutral(priorityLabel(c.priority))),
                        const SizedBox(height: 8),
                        KV('Chủ đề', Text(c.topic)),
                        KV('Ngày gửi', Text(_dmy(c.createdAt))),
                      ]),
                    ),
                    if (s != null) ...[
                      const SizedBox(height: 12),
                      const SectionHead('TÓM TẮT CỦA HỆ THỐNG'),
                      KV('Chủ đề phiên', Text('${s['topic'] ?? ''}')),
                      if (s['rating'] != null) KV('Đánh giá của người dùng', Text('${s['rating']}/5')),
                      if (s['duration_seconds'] != null) KV('Thời lượng phiên', Text('${((s['duration_seconds'] as num) / 60).round()} phút')),
                    ],
                    const SizedBox(height: 12),
                    const SectionHead('MÔ TẢ CỦA NGƯỜI DÙNG'),
                    Text(c.reason),
                    const SizedBox(height: 12),
                    const SectionHead('TRÍCH ĐOẠN ĐÃ CHỌN'),
                    const Text('Chỉ là các đoạn người dùng chọn, không phải toàn bộ cuộc trò chuyện.',
                        style: TextStyle(fontSize: 12, color: T.n600)),
                    for (final e in c.excerpts)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: ShellCard(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            Text(e.role == 'PHARMACIST' ? 'Dược sĩ' : 'Người dùng',
                                style: serif(14, weight: FontWeight.w700)),
                            Text(_dmy(e.at), style: serif(12, color: T.n700)),
                            const SizedBox(height: 6),
                            SelectableText(e.text, style: serif(14, height: 1.45)),
                          ]),
                        ),
                      ),
                    if (c.excerpts.isEmpty) const Text('Không có trích đoạn.'),
                    const SizedBox(height: 16),
                    if (c.canClaim)
                      Btn('Nhận hồ sơ', busy: _busy, onTap: () => _act(() => _api.clinicalClaim(c.id), 'Đã nhận ca.'))
                    else if (c.canAssess) ...[
                      const SectionHead('KẾT LUẬN'),
                      RadioGroup<String>(
                        groupValue: _finding,
                        onChanged: (v) {
                          if (!_busy) setState(() => _finding = v);
                        },
                        child: Column(
                          children: [
                            for (final f in findingLabels.entries)
                              RadioListTile<String>(
                                key: ValueKey('finding-${f.key}'),
                                value: f.key,
                                title: Text(f.value),
                                enabled: !_busy,
                              ),
                          ],
                        ),
                      ),
                      Field('Lý do (bắt buộc)', '', controller: _rationale, maxLines: 4, onChanged: (_) => setState(() {})),
                      const SizedBox(height: 12),
                      Btn('Gửi đánh giá cho Admin',
                          busy: _busy,
                          enabled: _finding != null && _rationale.text.trim().isNotEmpty,
                          onTap: () => _act(() => _api.clinicalAssess(c.id, _finding!, _rationale.text.trim()), 'Đã gửi đánh giá.')),
                      const SizedBox(height: 16),
                      Field('Đề nghị Admin hỏi thêm', '', controller: _notes, maxLines: 3, onChanged: (_) => setState(() {})),
                      const SizedBox(height: 8),
                      LinkBtn('Đề nghị Admin hỏi thêm',
                          onTap: _busy || _notes.text.trim().isEmpty
                              ? null
                              : () => _act(() => _api.clinicalRequestInfo(c.id, _notes.text.trim()), 'Đã gửi đề nghị cho Admin.')),
                    ] else ...[
                      const SectionHead('ĐÁNH GIÁ'),
                      KV('Kết luận', Text(c.finding == null ? 'Chưa có' : findingLabels[c.finding] ?? c.finding!)),
                      if (c.rationale != null) KV('Lý do', Text(c.rationale!)),
                      if (c.lockedAt != null) const Panel('Admin đã ra quyết định. Đánh giá chỉ còn để xem.'),
                    ],
                    if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: const TextStyle(color: T.red))),
                  ]);
                },
              ),
      );
}
