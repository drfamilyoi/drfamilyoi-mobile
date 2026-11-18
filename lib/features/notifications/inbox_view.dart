// DFOI-361 · thân hộp thư dùng chung cho S59 (người dùng) và P55 (dược sĩ), cùng chuông có số chưa đọc.
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../prototype/design.dart' show ClinicalArt, ClinicalGlyph, ClinicalIllustration, serif, T;
import 'inbox.dart';

typedef InboxLoader =
    Future<List<InboxItem>> Function({
      InboxCategory category,
      InboxItem? after,
    });

class NotificationInboxBody extends StatefulWidget {
  final InboxLoader load;
  final Future<void> Function() markAll;
  final Future<void> Function(String id) markOne;
  final void Function(InboxItem item) open;
  final DateTime Function() now;
  const NotificationInboxBody({
    super.key,
    required this.load,
    required this.markAll,
    required this.markOne,
    required this.open,
    required this.now,
  });

  /// Bản thật, nối với Supabase và bộ định tuyến push.
  factory NotificationInboxBody.live({
    Key? key,
    required void Function(InboxItem) open,
  }) => NotificationInboxBody(
    key: key,
    load: InboxRepo.page,
    markAll: InboxRepo.markAllRead,
    markOne: InboxRepo.markRead,
    open: open,
    now: DateTime.now,
  );

  @override
  State<NotificationInboxBody> createState() => _NotificationInboxBodyState();
}

class _NotificationInboxBodyState extends State<NotificationInboxBody>
    with WidgetsBindingObserver {
  InboxCategory _cat = InboxCategory.all;
  final List<InboxItem> _items = [];
  bool _loading = true, _more = true, _failed = false;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scroll.addListener(() {
      if (!_failed && _scroll.position.extentAfter < 200) {
        _next();
      }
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
    setState(() {
      _loading = true;
      _failed = false;
      _items.clear();
      _more = true;
    });
    await _next(force: true);
  }

  Future<void> _next({bool force = false}) async {
    if (!force && (_loading || !_more)) return;
    _loading = true;
    final cat = _cat;
    try {
      final page = await widget.load(
        category: cat,
        after: _items.isEmpty ? null : _items.last,
      );
      // Đổi bộ lọc giữa chừng: bỏ trang của bộ lọc cũ.
      if (!mounted || cat != _cat) return;
      setState(() {
        _items.addAll(page);
        _more = page.length == InboxRepo.pageSize;
        _failed = false;
      });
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
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('Không đánh dấu được, thử lại sau.')),
        );
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      for (var i = 0; i < _items.length; i++) {
        _items[i] = _items[i].markedRead();
      }
    });
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(content: Text('Đã đánh dấu tất cả là đã đọc.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final now = widget.now();
    final rows = <Widget>[];
    String? header;
    for (var i = 0; i < _items.length; i++) {
      final item = _items[i];
      final group = groupLabel(item.createdAt, now);
      if (group != header) {
        header = group;
        rows.add(
          Padding(
            padding: const EdgeInsets.only(top: 18, bottom: 9),
            child: Text(
              group,
              style: serif(13, weight: FontWeight.w700, color: T.n700),
            ),
          ),
        );
      }
      rows.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _InboxRow(
            item: item,
            time: timeLabel(item.createdAt, now),
            onTap: () => _tap(i),
          ),
        ),
      );
    }
    if (_loading) {
      rows.add(
        const Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    } else if (_failed) {
      rows.add(
        _InboxState(
          icon: PhosphorIconsRegular.cloudSlash,
          message: 'Không tải được thông báo.',
          retry: _items.isEmpty ? _reload : _next,
        ),
      );
    } else if (_items.isEmpty) {
      rows.add(
        _InboxState(
          icon: PhosphorIconsRegular.bell,
          art: _cat == InboxCategory.all ? ClinicalArt.inbox : null,
          message: _cat == InboxCategory.all
              ? 'Bạn chưa có thông báo nào.'
              : 'Chưa có thông báo trong mục này.',
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  children: [
                    for (final category in InboxCategory.values)
                      ChoiceChip(
                        label: Text(category.label),
                        labelPadding: const EdgeInsets.symmetric(horizontal: 5),
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        labelStyle: serif(
                          13,
                          weight: category == _cat
                              ? FontWeight.w700
                              : FontWeight.w400,
                          color: category == _cat ? colors.onPrimary : T.ink,
                        ),
                        selected: category == _cat,
                        showCheckmark: false,
                        selectedColor: colors.primary,
                        shape: const StadiumBorder(),
                        side: BorderSide(
                          color: category == _cat ? Colors.transparent : T.n300,
                        ),
                        onSelected: (selected) {
                          if (!selected || category == _cat) return;
                          _cat = category;
                          _reload();
                        },
                      ),
                  ],
                ),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: ValueListenableBuilder<int>(
                    valueListenable: unreadCount,
                    builder: (context, n, _) {
                      if (!_items.any((item) => !item.read) && n == 0) {
                        return const SizedBox(height: 4);
                      }
                      return TextButton.icon(
                        onPressed: _markAll,
                        icon: const Icon(Icons.done_all, size: 18),
                        label: const Text('Đánh dấu tất cả đã đọc'),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
        const Divider(height: 1, color: T.n300),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _reload,
            child: ListView(
              controller: _scroll,
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              children: rows,
            ),
          ),
        ),
      ],
    );
  }
}

class _InboxRow extends StatelessWidget {
  const _InboxRow({
    required this.item,
    required this.time,
    required this.onTap,
  });

  final InboxItem item;
  final String time;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final (category, icon) = switch (item.category) {
      'PROMOTION' => ('Khuyến mãi', PhosphorIconsDuotone.gift),
      'TRANSACTION' => ('Giao dịch', PhosphorIconsDuotone.wallet),
      _ => (
        'Chung',
        switch (item.type) {
          'PLAN_CALL_REQUEST' ||
          'PLAN_CALL_ACCEPTED' => PhosphorIconsDuotone.phoneCall,
          'BOOKING_REQUESTED' ||
          'BOOKING_DUE' ||
          'BOOKING_CANCELLED' => PhosphorIconsDuotone.calendarBlank,
          'CONSULT_ENDED' ||
          'CONSULT_MESSAGE' ||
          'CONSULTATION_CANCELLED' => PhosphorIconsDuotone.chatCircleText,
          _ => PhosphorIconsDuotone.bell,
        },
      ),
    };
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(8),
      side: BorderSide(color: item.read ? T.n300 : colors.outlineVariant),
    );
    return Semantics(
      label: item.read ? null : 'Chưa đọc',
      button: true,
      child: Material(
        color: item.read
            ? Colors.white
            : colors.primaryContainer.withValues(alpha: .34),
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: item.read ? T.n200 : colors.primaryContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: SizedBox.square(
                    dimension: 36,
                    child: Center(
                      child: PhosphorIcon(
                        icon,
                        size: 19,
                        color: colors.primary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        style: serif(
                          15,
                          weight: item.read ? FontWeight.w600 : FontWeight.w700,
                          height: 1.2,
                        ),
                      ),
                      if (item.body.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          item.body,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: serif(13, color: T.n800, height: 1.35),
                        ),
                      ],
                      const SizedBox(height: 7),
                      Text(
                        category,
                        style: serif(12, color: T.n700, weight: FontWeight.w600),
                      ),
                      const SizedBox(height: 3),
                      Text(time, style: serif(12, color: T.n700)),
                    ],
                  ),
                ),
                if (!item.read) ...[
                  const SizedBox(width: 8),
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Icon(Icons.circle, size: 7, color: colors.primary),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InboxState extends StatelessWidget {
  const _InboxState({required this.icon, required this.message, this.art, this.retry});

  final IconData icon;
  final String message;
  final ClinicalArt? art;
  final VoidCallback? retry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 12),
    child: Column(
      children: [
        if (art case final illustration?)
          ClinicalIllustration(illustration, size: 144)
        else
          ClinicalGlyph(icon, size: 48),
        const SizedBox(height: 16),
        Text(
          message,
          textAlign: TextAlign.center,
          style: serif(16, weight: FontWeight.w600, height: 1.4),
        ),
        if (retry != null)
          TextButton(onPressed: retry, child: const Text('Thử lại')),
      ],
    ),
  );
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
      icon: Badge(
        isLabelVisible: badgeText(n) != null,
        label: Text(badgeText(n) ?? ''),
        child: PhosphorIcon(PhosphorIconsDuotone.bell, color: color),
      ),
    ),
  );
}
