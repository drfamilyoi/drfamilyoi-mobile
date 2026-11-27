// Group G — Reviews & ratings (UC 76, BR-71, DFOI-31).
// ponytail: the UC doc has no pharmacist reply to a review, so the old
// reply screen is gone — read-only is the whole use case.
import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/network/page_connection.dart';
import '../../features/consultation/consultation_runtime.dart' show consultationWorkspaceApi;
import 'review_history.dart';
import '../../features/consultation/consultation_api.dart';
import '../../features/consultation/rating_format.dart';
import '../data/backend.dart';
import '../design.dart';

String _ddmmyyyy(DateTime d) => '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';

/// 27 · Đánh giá & nhận xét — ratings left by patients on this pharmacist's completed sessions,
/// with the average and count (UC 76). Only one's own: the endpoint takes no pharmacist id.
/// The patient shows by first name only (decided 12/10/2026). Tab **Tôi**.
class P27Reviews extends StatefulWidget {
  final ConsultationApi? api;
  final String? Function()? accountId;
  const P27Reviews({super.key, this.api, this.accountId});
  @override
  State<P27Reviews> createState() => _P27ReviewsState();
}

class _P27ReviewsState extends State<P27Reviews> {
  static const _size = 20;
  late final _api = widget.api ?? consultationWorkspaceApi;
  int _generation = 0;
  int? _filter;
  StreamSubscription<dynamic>? _auth;
  String? _displayActor;
  String? get _actor => (widget.accountId ?? (() => Backend.uid))();
  ReviewPage? _page;
  final List<Review> _items = [];
  String? _error;
  bool _more = false;
  bool _busy = false;
  bool _retryReset = false;
  int _next = 0;

  @override
  void initState() {
    super.initState();
    _displayActor = _actor;
    if (Backend.ready || widget.api != null) {
      if (Backend.ready) {
        _auth = Backend.auth.onAuthStateChange.listen((_) {
          if (_displayActor != _actor) {
            _page = null;
            _items.clear();
            _displayActor = _actor;
            _load(reset: true);
          }
        });
      }
      _load(reset: true);
    } else {
      _page = _sample;
      _items.addAll(_sample.items);
    }
  }

  @override
  void dispose() {
    _generation++;
    _auth?.cancel();
    super.dispose();
  }

  Future<void> _load({bool reset = false}) async {
    if (!reset && (_busy || (!_more && _error == null))) return;
    if (reset) {
      _generation++;
    }
    final generation = _generation;
    final actor = _actor;
    final index = reset ? 0 : _next;
    setState(() {
      _busy = true;
      _error = null;
    });
    bool current() => mounted && generation == _generation && actor == _actor;
    try {
      final p = await _api.reviews(page: index, size: _size, minRating: _filter == 2 ? 1 : _filter, maxRating: _filter);
      if (!current()) return;
      setState(() {
        _page = p;
        _next = index + 1;
        if (reset) _items.clear();
        final seen = {for (final r in _items) r.sessionId};
        _items.addAll(p.items.where((r) => seen.add(r.sessionId)));
        _more = p.hasMore ?? p.items.length == _size;
      });
    } catch (e) {
      if (current()) {
        setState(() {
          _retryReset = reset;
          _error = switch (e) {
            ConsultationException(:final message) => message,
            _ => ConsultationApi.busy,
          };
        });
      }
    } finally {
      if (current()) setState(() => _busy = false);
    }
  }

  void _select(int? filter) {
    if (_filter == filter) return;
    _filter = filter;
    _items.clear();
    _load(reset: true);
  }

  void _open(Review review) {
    Navigator.of(context).push(
      ConnectedMaterialPageRoute<void>(
        requiresConnection: true,
        title: 'Chi tiết đánh giá',
        offlineMessage: 'Kết nối Internet để tải nội dung phiên tư vấn đã được đánh giá.',
        builder: (_) => ReviewHistory(
          sessionId: review.sessionId,
          review: review,
          api: _api,
          accountId: widget.accountId,
        ),
      ),
    );
  }

  Widget _histo(int star, int count, int total) => Padding(
    padding: const EdgeInsets.only(top: 5),
    child: Row(
      children: [
        SizedBox(
          width: 14,
          child: Text('$star', style: serif(11, color: T.n700)),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Container(
            height: 6,
            color: T.n300,
            child: FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: total == 0 ? 0 : (count / total).clamp(0.0, 1.0),
              child: Container(color: star <= 2 ? T.red : T.primary),
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 28,
          child: Text(
            '$count',
            textAlign: TextAlign.right,
            style: serif(11, color: T.n700),
          ),
        ),
      ],
    ),
  );

  Widget _review(Review r, {bool first = false}) => InkWell(
    onTap: () => _open(r),
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 13),
      decoration: BoxDecoration(
        border: Border(
          top: first ? const BorderSide(color: T.ink) : BorderSide.none,
          bottom: const BorderSide(color: T.n300),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Avatar('', size: 32, border: null),
              const SizedBox(width: 10),
              Expanded(
                child: Text(r.patientFirstName, style: serif(14.5, weight: FontWeight.w600)),
              ),
              Text(stars(r.rating), style: serif(12, color: r.rating <= 3 ? T.red : T.primary)),
            ],
          ),
          ...[
            const SizedBox(height: 6),
            Text(
              (r.feedback ?? '').trim().isEmpty ? 'Không có nhận xét' : r.feedback!.trim(),
              style: serif(13.5, height: 1.5, color: T.n900),
            ),
          ],
          const SizedBox(height: 7),
          if (r.topic.trim().isNotEmpty)
            Text(r.topic, style: serif(13, weight: FontWeight.w600)),
          Tooltip(
            message: r.ratedAt == null ? 'Không rõ ngày' : _ddmmyyyy(r.ratedAt!),
            child: Text(reviewRelativeDate(r.ratedAt, DateTime.now()), style: serif(12, color: T.n700)),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final page = _page;
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.depth == 0 && n.metrics.extentAfter < 300 && _more && !_busy && _error == null) _load();
        return false;
      },
      child: PScreen(
        top: PharmTopBar(
          kicker: 'Reviews · UC-PHAR-09',
          title: 'Đánh giá của tôi',
          back: true,
          onBack: () => back(context),
          trailing: page == null ? null : '${page.ratingCount}',
        ),
        onRefresh: () => _load(reset: true),
        body: page == null
            ? (PageConnection.of(context)?.offline == true || _error != null
                  ? ConnectionRetry(
                      message: _error ?? 'Bạn đang ngoại tuyến. Chưa tải được đánh giá.',
                      onRetry: () => _load(reset: true),
                    )
                  : Column(
                      children: [
                        Text('Đang tải đánh giá…', style: serif(14, color: T.n700)),
                        const SizedBox(height: 12),
                        for (var i = 0; i < 4; i++)
                          Container(height: 90, margin: const EdgeInsets.only(bottom: 12), color: T.n300),
                      ],
                    ))
            : gap(15, [
                Container(
                  padding: const EdgeInsets.only(bottom: 14),
                  decoration: const BoxDecoration(
                    border: Border(bottom: BorderSide(color: T.ink)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            page.ratingCount == 0 ? '–' : consultationRatingText(page.ratingAvg),
                            style: serif(46, weight: FontWeight.w600, height: 0.9, color: T.primary),
                          ),
                          const SizedBox(height: 5),
                          microLabel('${page.ratingCount} đánh giá', size: 11, track: 0.1),
                        ],
                      ),
                      const SizedBox(width: 20),
                      Expanded(
                        child: Column(
                          children: [for (var s = 5; s >= 1; s--) _histo(s, page.histogram[s] ?? 0, page.ratingCount)],
                        ),
                      ),
                    ],
                  ),
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final f in <int?>[null, 5, 4, 3, 2])
                      ChoiceChip(
                        label: Text(
                          f == null
                              ? 'Tất cả'
                              : f == 2
                              ? '≤2 sao'
                              : '$f sao',
                        ),
                        selected: _filter == f,
                        onSelected: (_) => _select(f),
                      ),
                  ],
                ),
                if (_items.isEmpty && !_busy && _error == null)
                  // ponytail: Phụ lục 5.3 chưa có câu cho trạng thái rỗng (DFOI-31 AC3).
                  Text(
                    _filter == null ? 'Chưa có đánh giá nào' : 'Không có đánh giá phù hợp với bộ lọc',
                    style: serif(14, color: T.n700, height: 1.45),
                  )
                else
                  Column(children: [for (var i = 0; i < _items.length; i++) _review(_items[i], first: i == 0)]),
                if (_busy) const LinearProgressIndicator(),
                if (_error != null)
                  ConnectionRetry(
                    message: _error!,
                    onRetry: () => _load(reset: _retryReset),
                  ),
                if (!_more && _items.isNotEmpty) Text('Đã xem tất cả đánh giá', style: serif(12, color: T.n700)),
              ]),
        footer: footnote(
          'Bệnh nhân chỉ đánh giá được sau khi phiên đã Hoàn tất, mỗi phiên một lần. Điểm trung bình cập nhật ngay sau mỗi lượt đánh giá.',
        ),
      ),
    );
  }
}

String reviewRelativeDate(DateTime? date, DateTime now) {
  if (date == null) return 'Không rõ ngày';
  final age = now.difference(date);
  if (age.isNegative || age.inMinutes < 1) return 'Vừa xong';
  if (age.inHours < 1) return '${age.inMinutes} phút trước';
  if (age.inDays < 1) return '${age.inHours} giờ trước';
  if (age.inDays < 30) return '${age.inDays} ngày trước';
  if (age.inDays < 365) return '${age.inDays ~/ 30} tháng trước';
  return '${age.inDays ~/ 365} năm trước';
}

final _sample = ReviewPage(
  4.5,
  2,
  const {1: 0, 2: 0, 3: 0, 4: 1, 5: 1},
  [
    Review(
      's2',
      5,
      'Dược sĩ giải thích rất dễ hiểu, còn dặn tôi cách đứng lên chậm.',
      'Tương tác thuốc',
      DateTime(2026, 10, 12),
      'Lan',
    ),
    Review('s1', 4, null, 'Huyết áp', DateTime(2026, 10, 10), 'Hùng'),
  ],
);
