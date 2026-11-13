import 'dart:async';
import 'package:flutter/material.dart';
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
  final ConsultationApi api;
  final String? Function()? accountId;
  const ReviewHistory({super.key, required this.sessionId, required this.api, this.accountId});
  @override
  State<ReviewHistory> createState() => _ReviewHistoryState();
}

class _ReviewHistoryState extends State<ReviewHistory> {
  Map<String, dynamic>? _history;
  final _messages = <Map<String, dynamic>>[];
  String? _next;
  String? _error;
  bool _busy = false;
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
      final h = await widget.api.reviewHistory(widget.sessionId, after: _next ?? '0');
      if (!current()) return;
      if (h['readOnly'] != true || h['sessionId'] != widget.sessionId) { throw StateError('Invalid history'); }
      setState(() {
        _history = h;
        final seen = {for (final m in _messages) m['id']};
        _messages.addAll((h['messages'] as List).cast<Map<String, dynamic>>().where((m) => seen.add(m['id'])));
        _next = h['nextAfter'] as String?;
      });
    } catch (e) {
      if (current()) { setState(() => _error = e is ConsultationException ? e.message : ConsultationApi.busy); }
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

  @override
  Widget build(BuildContext context) {
    final h = _history;
    return PScreen(
      top: PharmTopBar(
        kicker: 'Lịch sử tư vấn',
        title: 'Chi tiết phiên · Chỉ đọc',
        back: true,
        onBack: () => back(context),
      ),
      body: h == null && (PageConnection.of(context)?.offline == true || _error != null)
          ? ConnectionRetry(
              message: _error ?? 'Bạn đang ngoại tuyến. Chưa tải được chi tiết phiên.',
              onRetry: () => _load(retry: true),
            )
          : gap(14, [
        if (_error != null)
          ConnectionRetry(message: _error!, onRetry: _load),
        if (_busy) const LinearProgressIndicator(),
        if (h != null) ...[
          Text('${h['topic'] ?? ''}', style: serif(20)),
          Text('Phiên đã hoàn tất · ${reviewHistoryDate(h['endedAt'])}', style: serif(12)),
          Text('Ghi chú của tôi', style: serif(16)),
          SelectableText((h['note'] as String?)?.trim().isNotEmpty == true ? h['note'] as String : 'Chưa có ghi chú'),
          Text('Lịch sử cuộc gọi', style: serif(16)),
          if ((h['calls'] as List).isEmpty) const Text('Không có cuộc gọi'),
          for (final c in h['calls'] as List)
            Text(
              '${c['type'] == 'VIDEO' ? 'Video' : 'Thoại'} · ${reviewHistoryDate(c['startedAt'])} · '
              '${c['connectedAt'] == null ? 'Không kết nối' : 'Đã kết nối'}',
            ),
          Text('Lịch sử trò chuyện', style: serif(16)),
          if (_messages.isEmpty) const Text('Không có tin nhắn'),
          for (final m in _messages)
            Semantics(
              label: '${m['mine'] == true ? 'Tôi' : 'Bệnh nhân'} · ${reviewHistoryDate(m['createdAt'])}',
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Avatar('', size: 26, border: null),
                    const SizedBox(width: 8),
                    Expanded(child: SelectableText(
                      '${m['mine'] == true ? 'Tôi' : 'Bệnh nhân'}: '
                      '${m['type'] == 'TEXT' ? m['content'] ?? '' : 'Tệp đính kèm'}',
                    )),
                  ],
                ),
              ),
            ),
          if (_next != null) Btn.outline('Xem thêm tin nhắn', onTap: _busy ? null : _load),
        ],
      ]),
    );
  }
}
