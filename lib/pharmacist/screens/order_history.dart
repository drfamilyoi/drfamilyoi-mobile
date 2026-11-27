import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../core/network/page_connection.dart';
import '../../core/ui/paged_list.dart';
import '../data/order_history_repo.dart';
import '../design.dart';

/// P52 also accepts a legacy String argument for consultation earnings.
class PharmacyOrderHistoryArgs {
  const PharmacyOrderHistoryArgs(this.id);

  final String id;
}

class PharmacyOrderHistoryScreen extends StatefulWidget {
  const PharmacyOrderHistoryScreen({
    super.key,
    this.month,
    this.sectionPicker,
    this.repository = const PharmacyOrderHistoryRepository(),
  });

  final DateTime? month;
  final Widget? sectionPicker;
  final PharmacyOrderHistoryRepository repository;

  @override
  State<PharmacyOrderHistoryScreen> createState() =>
      _PharmacyOrderHistoryScreenState();
}

class _PharmacyOrderHistoryScreenState
    extends State<PharmacyOrderHistoryScreen> {
  late bool _monthOnly = widget.month != null;
  List<PharmacyOrderHistoryEntry> _items = const [];
  PharmacyOrderHistoryCursor? _next;
  bool _loading = false;
  bool _failed = false;
  bool _failedLoadingMore = false;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool more = false, bool reset = false}) async {
    if (more && (_loading || _next == null)) return;
    final request = ++_request;
    final before = more ? _next : null;
    setState(() {
      _loading = true;
      _failed = false;
      if (reset) {
        _items = const [];
        _next = null;
      }
    });
    try {
      final result = await widget.repository.page(
        month: _monthOnly ? widget.month : null,
        before: before,
      );
      if (!mounted || request != _request) return;
      setState(() {
        _items = more ? [..._items, ...result.items] : result.items;
        _next = result.next;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || request != _request) return;
      setState(() {
        _loading = false;
        _failed = true;
        _failedLoadingMore = more;
      });
    }
  }

  void _selectMonth(bool monthOnly) {
    if (_monthOnly == monthOnly) return;
    _monthOnly = monthOnly;
    _load(reset: true);
  }

  @override
  Widget build(BuildContext context) => PScreen(
    bg: T.shell,
    onRefresh: _load,
    top: PharmTopBar(
      kicker: '',
      title: widget.sectionPicker == null
          ? 'Lịch sử đơn thuốc'
          : 'Lịch sử thu nhập',
      back: true,
    ),
    slivers: [
      if (widget.sectionPicker != null || widget.month != null)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ?widget.sectionPicker,
                if (widget.month != null)
                  Wrap(
                    spacing: 8,
                    children: [
                      ChoiceChip(
                        label: const Text('Tháng này'),
                        selected: _monthOnly,
                        onSelected: (_) => _selectMonth(true),
                      ),
                      ChoiceChip(
                        label: const Text('Tất cả'),
                        selected: !_monthOnly,
                        onSelected: (_) => _selectMonth(false),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      if (_items.isEmpty && !_loading)
        SliverToBoxAdapter(
          child: _failed
              ? ConnectionRetry(
                  message: 'Chưa tải được lịch sử đơn thuốc.',
                  onRetry: _load,
                )
              : Panel.neutral(
                  _monthOnly
                      ? 'Chưa có đơn thuốc trong tháng này.'
                      : 'Chưa có đơn thuốc.',
                ),
        ),
      PagedSliverList(
        itemCount: _items.length,
        itemBuilder: (context, index) {
          final item = _items[index];
          return Padding(
            key: ValueKey('order-history-${item.id}'),
            padding: const EdgeInsets.only(bottom: 12),
            child: _OrderHistoryCard(
              entry: item,
              onTap: () =>
                  go(context, 'p52', PharmacyOrderHistoryArgs(item.id)),
            ),
          );
        },
        footer: PageContinuation(
          hasMore: _next != null,
          loading: _loading,
          onLoad: () => _load(more: !_failed || _failedLoadingMore),
          error: _failed && _items.isNotEmpty
              ? 'Chưa tải được lịch sử. Thử lại để tiếp tục.'
              : null,
        ),
      ),
    ],
  );
}

class PharmacyOrderEarning extends StatefulWidget {
  const PharmacyOrderEarning({
    super.key,
    required this.orderId,
    this.repository = const PharmacyOrderHistoryRepository(),
  });

  final String orderId;
  final PharmacyOrderHistoryRepository repository;

  @override
  State<PharmacyOrderEarning> createState() => _PharmacyOrderEarningState();
}

class _PharmacyOrderEarningState extends State<PharmacyOrderEarning> {
  late Future<PharmacyOrderHistoryEntry?> _detail = widget.repository.detail(
    widget.orderId,
  );

  Future<void> _reload() async {
    setState(() => _detail = widget.repository.detail(widget.orderId));
    try {
      await _detail;
    } catch (_) {
      // The FutureBuilder shows the retry state.
    }
  }

  @override
  Widget build(BuildContext context) => PScreen(
    bg: T.shell,
    onRefresh: _reload,
    top: const PharmTopBar(kicker: '', title: 'Chi tiết đơn thuốc', back: true),
    body: FutureBuilder<PharmacyOrderHistoryEntry?>(
      future: _detail,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return ConnectionRetry(
            message: 'Chưa tải được chi tiết đơn thuốc.',
            onRetry: _reload,
          );
        }
        final entry = snapshot.data;
        if (entry == null) {
          return const Panel.neutral('Không tìm thấy đơn thuốc.');
        }
        return _OrderHistoryCard(entry: entry);
      },
    ),
  );
}

class _OrderHistoryCard extends StatelessWidget {
  const _OrderHistoryCard({required this.entry, this.onTap});

  final PharmacyOrderHistoryEntry entry;
  final VoidCallback? onTap;

  String get _status => switch (entry.status) {
    'TRANSFERRED' => 'Đã chuyển',
    'PENDING' => 'Chờ tiếp nhận',
    'ACCEPTED' => 'Đang soạn đơn',
    'AWAITING_PAYMENT' => 'Chờ thanh toán',
    'SHIPPING' => 'Đang giao',
    'DELIVERED' => 'Đã giao',
    'CANNOT_FULFIL' => 'Không thể xử lý',
    'CANCELLED' => 'Đã hủy',
    _ => 'Chưa rõ',
  };

  String? get _outcome => switch (entry.outcome) {
    'REFUSED' => 'Dược sĩ đã từ chối đơn',
    'TIMEOUT' => 'Hết thời gian phản hồi',
    _ => null,
  };

  String get _date {
    final date = entry.occurredAt.toUtc().add(const Duration(hours: 7));
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/${date.year}';
  }

  String _amount(int? value) => value == null ? '—' : vnd(value);

  @override
  Widget build(BuildContext context) {
    final rate = entry.commissionRate;
    final percent = rate == null
        ? ''
        : ' (${NumberFormat('0.##%', 'vi').format(rate)})';
    final reason = entry.reason;
    final outcome = _outcome;
    final radius = BorderRadius.circular(16);
    return Material(
      color: T.shell,
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: T.n200),
        borderRadius: radius,
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      entry.code,
                      style: serif(17, weight: FontWeight.w700),
                    ),
                  ),
                  if (onTap != null)
                    const Icon(PhosphorIconsRegular.caretRight, size: 18),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '${entry.customerName ?? 'Khách hàng'} · $_date',
                style: serif(14, color: T.n700),
              ),
              const SizedBox(height: 8),
              entry.status == 'DELIVERED'
                  ? Pill(_status)
                  : Pill.neutral(_status),
              if (outcome != null || (reason != null && reason.isNotEmpty)) ...[
                const SizedBox(height: 8),
                if (outcome != null) Text(outcome, style: serif(14)),
                if (reason != null && reason.isNotEmpty)
                  Text(reason, style: serif(14, color: T.n700)),
              ],
              const SizedBox(height: 6),
              KV('Tổng đơn', money(_amount(entry.totalVnd)), pad: 6),
              KV(
                'Hoa hồng$percent',
                money(_amount(entry.commissionVnd)),
                pad: 6,
              ),
              KV(
                'Đã chi trả (mô phỏng)',
                money(
                  _amount(entry.paidOutVnd),
                  w: FontWeight.w700,
                  color: entry.payoutStatus == 'PAID' ? T.primary : T.ink,
                ),
                pad: 6,
                bottom: BorderSide.none,
              ),
              if (entry.payoutStatus == 'NO_ACCOUNT')
                Text(
                  'Chưa có tài khoản nhận tiền',
                  style: serif(13, color: T.n700),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
