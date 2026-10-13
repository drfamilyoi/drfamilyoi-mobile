// Group G — Reviews & ratings (UC 76, BR-71, DFOI-31).
// ponytail: the UC doc has no pharmacist reply to a review, so the old
// reply screen is gone — read-only is the whole use case.
import 'package:flutter/material.dart';
import '../../features/consultation/consultation_api.dart';
import '../data/backend.dart';
import '../design.dart';

String _ddmmyyyy(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';

/// 27 · Đánh giá & nhận xét — ratings left by patients on this pharmacist's completed sessions,
/// with the average and count (UC 76). Only one's own: the endpoint takes no pharmacist id.
/// The patient shows by first name only (decided 12/10/2026). Tab **Tôi**.
class P27Reviews extends StatefulWidget {
  const P27Reviews({super.key});
  @override
  State<P27Reviews> createState() => _P27ReviewsState();
}

class _P27ReviewsState extends State<P27Reviews> {
  static const _size = 20;
  final _api = ConsultationApi();
  ReviewPage? _page;
  final List<Review> _items = [];
  String? _error;
  bool _more = false;
  bool _busy = false;
  int _next = 0;

  @override
  void initState() {
    super.initState();
    if (Backend.ready) {
      _load(reset: true);
    } else {
      _page = _sample;
      _items.addAll(_sample.items);
    }
  }

  Future<void> _load({bool reset = false}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final p = await _api.reviews(page: reset ? 0 : _next, size: _size);
      if (!mounted) return;
      setState(() {
        _page = p;
        if (reset) _items.clear();
        _next = (reset ? 0 : _next) + 1;
        final seen = {for (final r in _items) r.sessionId};
        _items.addAll(p.items.where((r) => seen.add(r.sessionId)));
        _more = p.items.length == _size;
        _error = null;
      });
    } on ConsultationException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _histo(int star, int count, int total) => Padding(
        padding: const EdgeInsets.only(top: 5),
        child: Row(
          children: [
            SizedBox(width: 14, child: Text('$star', style: serif(11, color: T.n700))),
            const SizedBox(width: 8),
            Expanded(
              child: Container(
                height: 6,
                color: T.n300,
                child: FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: total == 0 ? 0 : count / total,
                  child: Container(color: star <= 2 ? T.red : T.primary),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(width: 28, child: Text('$count', textAlign: TextAlign.right, style: serif(11, color: T.n700))),
          ],
        ),
      );

  Widget _review(Review r, {bool first = false}) => Container(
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
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(child: Text(r.patientFirstName, style: serif(14.5, weight: FontWeight.w600))),
                Text(stars(r.rating), style: serif(12, color: r.rating <= 3 ? T.red : T.primary)),
              ],
            ),
            if ((r.feedback ?? '').isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(r.feedback!, style: serif(13.5, height: 1.5, color: T.n900)),
            ],
            const SizedBox(height: 7),
            Text('${_ddmmyyyy(r.ratedAt)} · ${r.topic}', style: serif(11, color: T.n700)),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final page = _page;
    return PScreen(
      bottom: const PharmTabBar(active: 'p07'),
      top: PharmTopBar(
        kicker: 'Reviews · UC-PHAR-09',
        title: 'Đánh giá từ bệnh nhân',
        back: true,
        onBack: () => back(context),
        trailing: page == null ? null : '${page.ratingCount}',
      ),
      body: page == null
          ? (_error != null
              ? Column(children: [
                  Text(_error!, style: serif(14, color: T.n700)),
                  const SizedBox(height: 12),
                  Btn.outline('Thử lại', onTap: () => _load(reset: true)),
                ])
              : const Padding(
                  padding: EdgeInsets.only(top: 40),
                  child: Center(child: CircularProgressIndicator(color: T.primary))))
          : gap(15, [
              if (_error != null) Text(_error!, style: serif(13, color: T.red)),
              Container(
                padding: const EdgeInsets.only(bottom: 14),
                decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.ink))),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(page.ratingCount == 0 ? '–' : page.ratingAvg.toStringAsFixed(1),
                            style: serif(46, weight: FontWeight.w600, height: 0.9, color: T.primary)),
                        const SizedBox(height: 5),
                        microLabel('${page.ratingCount} đánh giá', size: 11, track: 0.1),
                      ],
                    ),
                    const SizedBox(width: 20),
                    Expanded(
                      child: Column(children: [
                        for (var s = 5; s >= 1; s--) _histo(s, page.histogram[s] ?? 0, page.ratingCount),
                      ]),
                    ),
                  ],
                ),
              ),
              if (_items.isEmpty)
                // ponytail: Phụ lục 5.3 chưa có câu cho trạng thái rỗng (DFOI-31 AC3).
                Text('Chưa có đánh giá nào. Bệnh nhân đánh giá sau khi phiên tư vấn kết thúc.',
                    style: serif(14, color: T.n700, height: 1.45))
              else
                Column(children: [
                  for (var i = 0; i < _items.length; i++) _review(_items[i], first: i == 0),
                ]),
              if (_more) Btn.outline('Xem thêm', onTap: _busy ? null : () => _load()),
              if (Backend.ready) Btn.outline('Làm mới', onTap: _busy ? null : () => _load(reset: true)),
            ]),
      footer: footnote(
          'Bệnh nhân chỉ đánh giá được sau khi phiên đã Hoàn tất, mỗi phiên một lần. Điểm trung bình cập nhật ngay sau mỗi lượt đánh giá.'),
    );
  }
}

final _sample = ReviewPage(4.5, 2, const {1: 0, 2: 0, 3: 0, 4: 1, 5: 1}, [
  Review('s2', 5, 'Dược sĩ giải thích rất dễ hiểu, còn dặn tôi cách đứng lên chậm.', 'Tương tác thuốc',
      DateTime(2026, 10, 12), 'Lan'),
  Review('s1', 4, null, 'Huyết áp', DateTime(2026, 10, 10), 'Hùng'),
]);
