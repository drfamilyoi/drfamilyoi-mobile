import 'dart:async';
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../core/network/page_connection.dart';
import '../../features/consultation/consultation_api.dart';
import '../data/backend.dart';
import '../design.dart';

String reviewHistoryDate(Object? value) {
  final date = DateTime.tryParse('$value')?.toLocal();
  if (date == null) return 'Không rõ thời gian';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(date.day)}/${two(date.month)}/${date.year} ${two(date.hour)}:${two(date.minute)}';
}

/// Review context intentionally never constructs an active chat/call/note editor.
class ReviewHistory extends StatefulWidget {
  final String sessionId;
  final Review? review;
  final ConsultationApi api;
  final String? Function()? accountId;
  const ReviewHistory({
    super.key,
    required this.sessionId,
    required this.api,
    this.review,
    this.accountId,
  });
  @override
  State<ReviewHistory> createState() => _ReviewHistoryState();
}

class _ReviewHistoryState extends State<ReviewHistory> {
  Map<String, dynamic>? _history;
  final _messages = <Map<String, dynamic>>[];
  String? _next;
  String? _error;
  bool _busy = false;
  bool _accountChanged = false;
  int _generation = 0;
  StreamSubscription<dynamic>? _auth;
  String? _displayActor;
  String? get _actor => (widget.accountId ?? (() => Backend.uid))();

  @override
  void initState() {
    super.initState();
    _displayActor = _actor;
    if (Backend.ready) {
      _auth = Backend.auth.onAuthStateChange.listen((_) {
        if (_displayActor == _actor) return;
        _displayActor = _actor;
        _generation++;
        setState(() {
          _accountChanged = true;
          _history = null;
          _messages.clear();
          _next = null;
          _error = ConsultationApi.expired;
          _busy = false;
        });
      });
    }
    _load();
  }

  Future<void> _load({bool retry = false}) async {
    if (_busy && !retry) return;
    final generation = ++_generation;
    final actor = _actor;
    setState(() {
      _busy = true;
      _error = null;
    });
    bool current() => mounted && generation == _generation && actor == _actor;
    try {
      final h = await widget.api.reviewHistory(
        widget.sessionId,
        after: _next ?? '0',
      );
      if (!current()) return;
      if (h['readOnly'] != true || h['sessionId'] != widget.sessionId) {
        throw StateError('Invalid history');
      }
      setState(() {
        _history ??= h;
        final seen = {for (final m in _messages) m['id']};
        _messages.addAll(
          (h['messages'] as List).cast<Map<String, dynamic>>().where(
            (m) => seen.add(m['id']),
          ),
        );
        _next = h['nextAfter'] as String?;
      });
    } catch (e) {
      if (current()) {
        setState(
          () => _error = e is ConsultationException
              ? e.message
              : ConsultationApi.busy,
        );
      }
    } finally {
      if (current()) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _generation++;
    _auth?.cancel();
    super.dispose();
  }

  Widget _review(Review review) {
    final name = review.patientFirstName.trim();
    final feedback = review.feedback?.trim() ?? '';
    final ratedAt = review.ratedAt;
    return ShellCard(
      radius: 12,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const ExcludeSemantics(
                child: Icon(
                  PhosphorIconsFill.star,
                  size: 19,
                  color: T.greenDeep,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${review.rating}/5 sao',
                  style: serif(20, weight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            name.isEmpty ? 'Bệnh nhân' : name,
            style: serif(15, weight: FontWeight.w600),
          ),
          if (ratedAt != null) ...[
            const SizedBox(height: 4),
            Text(
              'Đánh giá lúc ${reviewHistoryDate(ratedAt)}',
              style: serif(13, color: T.n700),
            ),
          ],
          const SizedBox(height: 12),
          if (feedback.isEmpty)
            Text('Không có nhận xét', style: serif(14, color: T.n700))
          else
            SelectableText(feedback, style: serif(15, height: 1.5)),
        ],
      ),
    );
  }

  Widget _section(String title, List<Widget> children) => ShellCard(
    radius: 12,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: serif(16, weight: FontWeight.w700)),
        ),
        const SizedBox(height: 8),
        ...children,
      ],
    ),
  );

  Widget _call(Map<String, dynamic> call) {
    final connectedAt = DateTime.tryParse('${call['connectedAt']}');
    final endedAt = DateTime.tryParse('${call['endedAt']}');
    final elapsed = connectedAt == null || endedAt == null
        ? null
        : endedAt.difference(connectedAt);
    final status = call['connectedAt'] == null
        ? 'Không kết nối'
        : elapsed != null && elapsed.inSeconds > 0
        ? '${elapsed.inMinutes} phút ${elapsed.inSeconds % 60} giây'
        : 'Đã kết nối';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            call['type'] == 'VIDEO' ? 'Gọi video' : 'Gọi thoại',
            style: serif(14, weight: FontWeight.w600),
          ),
          const SizedBox(height: 3),
          Text(
            '${reviewHistoryDate(call['startedAt'])} · $status',
            style: serif(13, color: T.n700),
          ),
        ],
      ),
    );
  }

  Widget _message(Map<String, dynamic> message) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 4,
          children: [
            Text(
              message['mine'] == true ? 'Tôi' : 'Bệnh nhân',
              style: serif(13, weight: FontWeight.w700),
            ),
            if (message['createdAt'] != null)
              Text(
                reviewHistoryDate(message['createdAt']),
                style: serif(12.5, color: T.n700),
              ),
          ],
        ),
        const SizedBox(height: 4),
        SelectableText(
          message['type'] == 'TEXT'
              ? '${message['content'] ?? ''}'
              : 'Tệp đính kèm',
          style: serif(14, height: 1.45),
        ),
      ],
    ),
  );

  Widget _conversation() => ShellCard(
    radius: 12,
    padding: EdgeInsets.zero,
    child: ExpansionTile(
      title: Text('Tin nhắn', style: serif(16, weight: FontWeight.w700)),
      tilePadding: const EdgeInsets.symmetric(horizontal: 16),
      childrenPadding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
      shape: const Border(),
      collapsedShape: const Border(),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final message in _messages) _message(message),
        if (_error != null)
          ConnectionRetry(message: _error!, onRetry: _load)
        else if (_busy)
          const LinearProgressIndicator(color: T.primary)
        else if (_next != null)
          Btn.outline('Xem thêm tin nhắn', onTap: _load),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final history = _history;
    final review = _displayActor == _actor && !_accountChanged
        ? widget.review
        : null;
    final topic = (history?['topic'] as String?)?.trim();
    final title = (topic == null || topic.isEmpty)
        ? review?.topic.trim()
        : topic;
    final endedAt = history?['endedAt'];
    final note = (history?['note'] as String?)?.trim();
    final calls =
        (history?['calls'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
    final unavailable =
        PageConnection.of(context)?.offline == true || _error != null;
    return PScreen(
      top: const PharmTopBar(
        kicker: '',
        title: 'Chi tiết đánh giá',
        back: true,
      ),
      body: PharmTabContent(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (review != null) ...[
              _review(review),
              const SizedBox(height: 12),
            ],
            if (history == null && unavailable)
              ConnectionRetry(
                message:
                    _error ??
                    'Bạn đang ngoại tuyến. Chưa tải được chi tiết phiên.',
                onRetry: () => _load(retry: true),
              )
            else if (history == null)
              const LinearProgressIndicator(color: T.primary)
            else ...[
              if ((title != null && title.isNotEmpty) || endedAt != null)
                _section('Phiên tư vấn', [
                  if (title != null && title.isNotEmpty)
                    Text(title, style: serif(15, weight: FontWeight.w600)),
                  if (endedAt != null)
                    Padding(
                      padding: EdgeInsets.only(
                        top: title != null && title.isNotEmpty ? 5 : 0,
                      ),
                      child: Text(
                        'Kết thúc ${reviewHistoryDate(endedAt)}',
                        style: serif(13, color: T.n700),
                      ),
                    ),
                ]),
              if (note != null && note.isNotEmpty) ...[
                const SizedBox(height: 10),
                _section('Ghi chú của tôi', [
                  SelectableText(note, style: serif(14, height: 1.5)),
                ]),
              ],
              if (calls.isNotEmpty) ...[
                const SizedBox(height: 10),
                _section('Cuộc gọi', [for (final call in calls) _call(call)]),
              ],
              if (_messages.isNotEmpty || _next != null) ...[
                const SizedBox(height: 10),
                _conversation(),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
