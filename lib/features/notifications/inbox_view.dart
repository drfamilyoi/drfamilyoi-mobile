// DFOI-361 · thân hộp thư dùng chung cho S59 (người dùng) và P55 (dược sĩ), cùng chuông có số chưa đọc.
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../prototype/design.dart' show serif, T;
import 'inbox.dart';

typedef InboxLoader = Future<List<InboxItem>> Function({InboxCategory category, InboxItem? after});

class NotificationInboxBody extends StatefulWidget {
  final InboxLoader load;
  final Future<void> Function() markAll;
  final Future<void> Function(String id) markOne;
  final void Function(InboxItem item) open;
  final DateTime Function() now;
  const NotificationInboxBody({super.key, required this.load, required this.markAll, required this.markOne,
      required this.open, required this.now});

  /// Bản thật, nối với Supabase và bộ định tuyến push.
  factory NotificationInboxBody.live({Key? key, required void Function(InboxItem) open}) => NotificationInboxBody(
      key: key, load: InboxRepo.page, markAll: InboxRepo.markAllRead, markOne: InboxRepo.markRead,
      open: open, now: DateTime.now);

  @override
  State<NotificationInboxBody> createState() => _NotificationInboxBodyState();
}

class _NotificationInboxBodyState extends State<NotificationInboxBody> with WidgetsBindingObserver {
  InboxCategory _cat = InboxCategory.all;
  final List<InboxItem> _items = [];
  bool _loading = true, _more = true, _failed = false;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 200) _next();
    });
    _reload();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scroll.dispose();
    super.dispose();
  }

  // Qua nửa đêm thì tiêu đề nhóm phải tính lại.
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) setState(() {});
  }

  Future<void> _reload() async {
    setState(() { _loading = true; _failed = false; _items.clear(); _more = true; });
    await _next(force: true);
  }

  Future<void> _next({bool force = false}) async {
    if (!force && (_loading || !_more)) return;
    _loading = true;
    final cat = _cat;
    try {
      final page = await widget.load(category: cat, after: _items.isEmpty ? null : _items.last);
      // Đổi bộ lọc giữa chừng: bỏ trang của bộ lọc cũ.
      if (!mounted || cat != _cat) return;
      setState(() { _items.addAll(page); _more = page.length == InboxRepo.pageSize; _failed = false; });
    } catch (_) {
      if (mounted && cat == _cat) setState(() => _failed = true);
    } finally {
      if (mounted && cat == _cat) setState(() => _loading = false);
    }
  }

  void _tap(int i) {
    final it = _items[i];
    if (!it.read) {
      setState(() => _items[i] = it.markedRead());
      widget.markOne(it.id).catchError((_) {});
    }
    widget.open(it);
  }

  Future<void> _markAll() async {
    try {
      await widget.markAll();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Không đánh dấu được, thử lại sau.')));
      }
      return;
    }
    if (!mounted) return;
    setState(() { for (var i = 0; i < _items.length; i++) { _items[i] = _items[i].markedRead(); } });
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Đã đánh dấu tất cả là đã đọc.')));
  }

  @override
  Widget build(BuildContext context) {
    final now = widget.now();
    final rows = <Widget>[];
    String? header;
    for (var i = 0; i < _items.length; i++) {
      final g = groupLabel(_items[i].createdAt, now);
      if (g != header) {
        header = g;
        rows.add(Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
            child: Text(g, style: serif(12, weight: FontWeight.w600, color: T.n600))));
      }
      final it = _items[i];
      rows.add(ListTile(
        onTap: () => _tap(i),
        leading: Icon(Icons.circle, size: 8, color: it.read ? Colors.transparent : T.green),
        title: Text(it.title, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: serif(14, weight: it.read ? FontWeight.w400 : FontWeight.w700)),
        // Nhóm + giờ luôn ở dòng riêng, thân dài không đẩy chúng ra khỏi mục.
        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(it.body, maxLines: 2, overflow: TextOverflow.ellipsis, style: serif(12.5, color: T.n700)),
          Text('${const {'GENERAL': 'Chung', 'PROMOTION': 'Khuyến mãi', 'TRANSACTION': 'Giao dịch'}[it.category]} · ${timeLabel(it.createdAt, now)}',
              style: serif(11.5, color: T.n600)),
        ]),
      ));
    }
    return Column(children: [
      SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
        for (final c in InboxCategory.values)
          Padding(padding: const EdgeInsets.only(left: 8),
              child: ChoiceChip(label: Text(c.label), selected: c == _cat,
                  onSelected: (_) { _cat = c; _reload(); })),
      ])),
      Align(alignment: Alignment.centerRight,
          child: ValueListenableBuilder<int>(
            valueListenable: unreadCount,
            builder: (context, n, _) => TextButton(
                onPressed: _items.any((i) => !i.read) || n > 0 ? _markAll : null,
                child: const Text('Đánh dấu tất cả đã đọc')),
          )),
      Expanded(child: RefreshIndicator(
        onRefresh: _reload,
        child: _failed && _items.isEmpty
            ? ListView(children: [
                const SizedBox(height: 80),
                Center(child: Text('Không tải được thông báo.', style: serif(13.5))),
                Center(child: TextButton(onPressed: _reload, child: const Text('Thử lại'))),
              ])
            : !_loading && _items.isEmpty
                ? ListView(children: [
                    const SizedBox(height: 80),
                    Center(child: Text('Bạn chưa có thông báo nào.', style: serif(13.5, color: T.n700))),
                  ])
                : ListView(controller: _scroll, children: rows),
      )),
    ]);
  }
}

/// Chuông + số chưa đọc. Ẩn số khi bằng 0.
class NotificationBell extends StatelessWidget {
  final VoidCallback onTap;
  final Color color;
  const NotificationBell({super.key, required this.onTap, this.color = T.ink});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
        valueListenable: unreadCount,
        builder: (context, n, _) => IconButton(
          tooltip: 'Thông báo',
          onPressed: onTap,
          icon: Badge(isLabelVisible: badgeText(n) != null, label: Text(badgeText(n) ?? ''),
              child: PhosphorIcon(PhosphorIconsDuotone.bell, color: color)),
        ),
      );
}
