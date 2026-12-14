// DFOI-361 · thân hộp thư dùng chung cho S59 (người dùng) và P55 (dược sĩ), cùng chuông có số chưa đọc.
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../core/ui/paged_list.dart';
import '../../prototype/design.dart' show ClinicalArt, ClinicalGlyph, ClinicalIllustration, RoundIconButton, ShellCard, serif, T;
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
  final VoidCallback? onBack;
  final ClinicalArt? summaryArt;
  const NotificationInboxBody({
    super.key,
    required this.load,
    required this.markAll,
    required this.markOne,
    required this.open,
    required this.now,
    this.onBack,
    this.summaryArt,
  });

  /// Bản thật, nối với Supabase và bộ định tuyến push.
  factory NotificationInboxBody.live({
    Key? key,
    required void Function(InboxItem) open,
    VoidCallback? onBack,
    ClinicalArt? summaryArt,
  }) => NotificationInboxBody(
    key: key,
    load: InboxRepo.page,
    markAll: InboxRepo.markAllRead,
    markOne: InboxRepo.markRead,
    open: open,
    now: DateTime.now,
    onBack: onBack,
    summaryArt: summaryArt,
  );

  @override
  State<NotificationInboxBody> createState() => _NotificationInboxBodyState();
}

class _NotificationInboxBodyState extends State<NotificationInboxBody>
    with WidgetsBindingObserver {
  InboxCategory _cat = InboxCategory.all;
  final List<InboxItem> _items = [];
  bool _loading = true, _more = true, _failed = false;
  int _generation = 0;
  final _markingRead = <String>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _reload();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Qua nửa đêm thì tiêu đề nhóm phải tính lại.
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) setState(() {});
  }

  Future<void> _reload() async {
    _generation++;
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
    final generation = _generation;
    setState(() {
      _loading = true;
      _failed = false;
    });
    final cat = _cat;
    try {
      final page = await widget.load(
        category: cat,
        after: _items.isEmpty ? null : _items.last,
      );
      // Đổi bộ lọc giữa chừng: bỏ trang của bộ lọc cũ.
      if (!mounted || generation != _generation) return;
      setState(() {
        _items.addAll(page);
        _more = page.length == InboxRepo.pageSize;
        _failed = false;
      });
    } catch (_) {
      if (mounted && generation == _generation) setState(() => _failed = true);
    } finally {
      if (mounted && generation == _generation) setState(() => _loading = false);
    }
  }

  void _tap(int i) {
    final item = _items[i];
    if (!item.read && _markingRead.add(item.id)) _markRead(item.id);
    widget.open(item);
  }

  Future<void> _markRead(String id) async {
    try {
      await widget.markOne(id);
      if (!mounted) return;
      final index = _items.indexWhere((item) => item.id == id);
      if (index != -1) setState(() => _items[index] = _items[index].markedRead());
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
        content: const Text('Chưa đồng bộ trạng thái đã đọc.'),
        action: SnackBarAction(label: 'Thử lại', onPressed: () {
          if (mounted && _markingRead.add(id)) _markRead(id);
        }),
      ));
    } finally {
      _markingRead.remove(id);
    }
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
    final summaryArt = widget.summaryArt;
    final showSummary =
        summaryArt != null &&
        _cat == InboxCategory.all &&
        (_items.isNotEmpty || (!_loading && !_failed));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ValueListenableBuilder<int>(
          valueListenable: unreadCount,
          builder: (context, unread, _) {
            final canMarkAll = unread > 0 || _items.any((item) => !item.read);
            final onBack = widget.onBack;
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (onBack != null) ...[
                    Row(
                      children: [
                        RoundIconButton(
                          PhosphorIconsRegular.arrowLeft,
                          tooltip: 'Quay lại',
                          onTap: onBack,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Semantics(
                            header: true,
                            child: Text(
                              'Thông báo',
                              style: serif(
                                22,
                                weight: FontWeight.w700,
                                height: 1.2,
                              ),
                            ),
                          ),
                        ),
                        if (canMarkAll) ...[
                          const SizedBox(width: 8),
                          RoundIconButton(
                            PhosphorIconsRegular.checks,
                            color: colors.primary,
                            tooltip: 'Đánh dấu tất cả đã đọc',
                            onTap: _markAll,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 8),
                  ],
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final category in InboxCategory.values)
                        ChoiceChip(
                          label: Text(category.label),
                          labelPadding: const EdgeInsets.symmetric(
                            horizontal: 4,
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          materialTapTargetSize: MaterialTapTargetSize.padded,
                          visualDensity: VisualDensity.standard,
                          labelStyle: serif(
                            13,
                            weight: FontWeight.w600,
                            color: category == _cat ? colors.onPrimary : T.n800,
                          ),
                          selected: category == _cat,
                          showCheckmark: false,
                          selectedColor: colors.primary,
                          backgroundColor: T.shell,
                          shape: const StadiumBorder(),
                          side: BorderSide(
                            color: category == _cat
                                ? Colors.transparent
                                : T.n200,
                          ),
                          onSelected: (selected) {
                            if (!selected || category == _cat) return;
                            _cat = category;
                            _reload();
                          },
                        ),
                    ],
                  ),
                  if (onBack == null && canMarkAll)
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: TextButton.icon(
                        onPressed: _markAll,
                        icon: const Icon(PhosphorIconsRegular.checks, size: 18),
                        label: const Text('Đánh dấu tất cả đã đọc'),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
        const Divider(height: 1, color: T.n200),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _reload,
            child: CustomScrollView(
              key: ValueKey(_cat),
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  sliver: SliverMainAxisGroup(
                    slivers: [
                      if (showSummary)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.only(top: 12, bottom: 4),
                            child: _UnreadSummary(
                              art: summaryArt,
                              loadedUnread: _items
                                  .where((item) => !item.read)
                                  .length,
                              empty: _items.isEmpty,
                            ),
                          ),
                        ),
                      if (_items.isNotEmpty)
                        PagedSliverList(
                          itemCount: _items.length,
                          itemBuilder: (_, index) {
                            final item = _items[index];
                            final group = groupLabel(item.createdAt, now);
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (index == 0 ||
                                    group !=
                                        groupLabel(
                                          _items[index - 1].createdAt,
                                          now,
                                        ))
                                  Padding(
                                    padding: EdgeInsets.only(
                                      top: index == 0 ? 12 : 16,
                                      bottom: 8,
                                    ),
                                    child: Semantics(
                                      header: true,
                                      child: Text(
                                        group,
                                        style: serif(
                                          13,
                                          weight: FontWeight.w700,
                                          color: T.n700,
                                        ),
                                      ),
                                    ),
                                  ),
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: _InboxRow(
                                    item: item,
                                    time: timeLabel(item.createdAt, now),
                                    onTap: () => _tap(index),
                                  ),
                                ),
                              ],
                            );
                          },
                          footer: PageContinuation(
                            hasMore: _more,
                            loading: _loading,
                            error: _failed
                                ? 'Không tải được thêm thông báo.'
                                : null,
                            onLoad: _next,
                          ),
                        )
                      else if (_loading)
                        const SliverToBoxAdapter(
                          child: Padding(
                            padding: EdgeInsets.all(24),
                            child: Center(child: CircularProgressIndicator()),
                          ),
                        )
                      else if (_failed || !showSummary)
                        SliverToBoxAdapter(
                          child: _InboxState(
                            icon: _failed
                                ? PhosphorIconsRegular.cloudSlash
                                : PhosphorIconsRegular.bell,
                            art:
                                !_failed &&
                                    _cat == InboxCategory.all &&
                                    summaryArt == null
                                ? ClinicalArt.inbox
                                : null,
                            message: _failed
                                ? 'Không tải được thông báo.'
                                : _cat == InboxCategory.all
                                ? 'Bạn chưa có thông báo nào.'
                                : 'Chưa có thông báo trong mục này.',
                            retry: _failed ? _reload : null,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _UnreadSummary extends StatelessWidget {
  final ClinicalArt art;
  final int loadedUnread;
  final bool empty;

  const _UnreadSummary({
    required this.art,
    required this.loadedUnread,
    required this.empty,
  });

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
        valueListenable: unreadCount,
        builder: (context, count, _) {
          final unread = count > loadedUnread ? count : loadedUnread;
          return ShellCard(
            color: T.greenTint,
            padding: const EdgeInsets.fromLTRB(16, 8, 10, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    unread > 0
                        ? '${badgeText(unread)} thông báo chưa đọc'
                        : empty ? 'Bạn chưa có thông báo nào.' : 'Bạn đã đọc hết thông báo',
                    style: serif(16, weight: FontWeight.w700, height: 1.35),
                  ),
                ),
                const SizedBox(width: 8),
                ClinicalIllustration(art, size: 72),
              ],
            ),
          );
        },
      );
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
        null,
        switch (item.type) {
          'PLAN_CALL_REQUEST' ||
          'PLAN_CALL_ACCEPTED' => PhosphorIconsDuotone.phoneCall,
          'PRESCRIPTION_PURCHASE_NEW' || 'PRESCRIPTION_PURCHASE_REVIEWED' => PhosphorIconsDuotone.fileText,
          'BOOKING_REQUESTED' ||
          'BOOKING_DUE' ||
          'BOOKING_CANCELLED' ||
          'BOOKING_CHANGE_PROPOSED' ||
          'BOOKING_CHANGE_ACCEPTED' ||
          'BOOKING_CHANGE_DECLINED' => PhosphorIconsDuotone.calendarBlank,
          'CONSULT_ENDED' ||
          'CONSULT_MESSAGE' ||
          'CONSULTATION_CANCELLED' => PhosphorIconsDuotone.chatCircleText,
          _ => PhosphorIconsDuotone.bell,
        },
      ),
    };
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(T.cardRadius),
      side: const BorderSide(color: T.n200),
    );
    return Semantics(
      label: item.read ? null : 'Chưa đọc',
      button: true,
      child: Material(
        color: T.shell,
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
                    color: item.read ? T.ground : T.greenTint,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: SizedBox.square(
                    dimension: 36,
                    child: Center(
                      child: ExcludeSemantics(
                        child: PhosphorIcon(
                          icon,
                          size: 19,
                          color: item.read ? T.n700 : colors.primary,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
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
                      const SizedBox(height: 8),
                      Text(
                        category == null ? time : '$category · $time',
                        style: serif(12, color: T.n700),
                      ),
                    ],
                  ),
                ),
                if (!item.read) ...[
                  const SizedBox(width: 8),
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: SizedBox.square(
                      dimension: 7,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.primary,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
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
