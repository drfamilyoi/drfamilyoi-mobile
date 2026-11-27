import 'package:flutter/material.dart';

/// The visible list and its continuation share a single scroll viewport.
class PagedSliverList extends StatelessWidget {
  const PagedSliverList({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    required this.footer,
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final Widget footer;

  @override
  Widget build(BuildContext context) => SliverMainAxisGroup(
    slivers: [
      SliverList.builder(itemCount: itemCount, itemBuilder: itemBuilder),
      SliverToBoxAdapter(child: footer),
    ],
  );
}

class PageContinuation extends StatelessWidget {
  const PageContinuation({
    super.key,
    required this.hasMore,
    required this.loading,
    required this.onLoad,
    this.error,
  });

  static const prefetchDistance = 250.0;

  final bool hasMore;
  final bool loading;
  final VoidCallback onLoad;
  final String? error;

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Padding(
        padding: EdgeInsets.all(12),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (!hasMore && error == null) return const SizedBox.shrink();
    return Column(
      children: [
        if (error != null) Text(error!, textAlign: TextAlign.center),
        TextButton(
          onPressed: onLoad,
          child: Text(error == null ? 'Tải thêm' : 'Thử lại'),
        ),
      ],
    );
  }
}
