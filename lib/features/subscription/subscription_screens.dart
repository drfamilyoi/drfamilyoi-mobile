// S39 Gói dịch vụ (UC-51 so sánh gói) và S38 Mua / gia hạn gói (UC-52), DFOI-51.
// Một tháng, không tự gia hạn. Thanh toán ở trang của cổng (WebView trong app), app
// chỉ chờ BE xác nhận: quay về app chưa phải là đã trả.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../prototype/design.dart';
import 'payment_webview.dart';
import 'subscription_api.dart';

// DFOI-342: một nhóm mỗi tài khoản; DFOI-373: lượt gọi dược sĩ dùng chung cả nhóm.
String _capacity(SubscriptionPackage p) => '1 nhóm, tối đa ${p.groupCapacity} người kể cả chủ nhóm';

String _consult(SubscriptionPackage p) => p.monthlyCallQuota > 0
    ? '${p.monthlyCallQuota} lượt gọi dược sĩ/tháng cho cả nhóm, mỗi lượt ${p.maxCallMinutes} phút'
    : p.trialCalls > 0
        ? '${p.trialCalls} lượt gọi thử, mỗi lượt ${p.maxCallMinutes} phút'
        // 128: Miễn phí không còn lượt thử — tư vấn trả theo từng phiên (giá ở platform_settings).
        : 'Tư vấn dược sĩ: trả phí theo từng phiên';

/// AI quota on its own line (Fu 18/11), written out instead of "AI 15 tin/ngày".
String planAiLine(SubscriptionPackage p) => p.aiWeeklyLimit != null
    ? 'Trợ lý AI: tối đa ${p.aiWeeklyLimit} tin nhắn trong 7 ngày'
    : 'Trợ lý AI: tối đa ${p.aiDailyLimit} tin nhắn mỗi ngày';

/// S38 plan row: capacity and calls, then the AI line below.
String _summary(SubscriptionPackage p) => '${_capacity(p)} · ${_consult(p)}\n${planAiLine(p)}';

/// S39 plan card: the short check-mark lines used before 18/11 (Fu asked to go back to
/// them), with the written-out AI line kept as the last line.
/// DFOI-376: the two paid plans have the same features and differ only in limits.
List<String> planLines(SubscriptionPackage p) => [_capacity(p), _consult(p), planAiLine(p)];

String _yearlyNote(SubscriptionPackage p) {
  final saving = p.priceVnd * 12 - (p.yearlyPriceVnd ?? 0);
  return saving > 0 ? 'Trả một lần cho cả năm, tiết kiệm ${vnd(saving)}' : 'Trả một lần cho cả năm';
}

/// Cổng thanh toán sandbox: dùng chung cho S38 và màn trả phí tư vấn (DFOI-308).
const paymentGateways = [
  ('VNPAY', 'VNPay', 'Thẻ ATM, ứng dụng ngân hàng, QR VNPay'),
  ('PAYOS', 'Chuyển khoản VietQR', 'Quét mã bằng ứng dụng ngân hàng bất kỳ'),
];

String _gatewayName(String code) => paymentGateways.where((g) => g.$1 == code).map((g) => g.$2).firstOrNull ?? code;

/// Một dòng chọn (gói hoặc cổng) của S38 và màn trả phí tư vấn: thẻ trắng bo 20, chọn thì nền xanh nhạt.
Widget paymentRadio(String title, String sub, {String? price, required bool on, required VoidCallback tap}) =>
    Semantics(
      button: true,
      selected: on,
      child: GestureDetector(
        onTap: tap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: on ? T.greenTint : T.shell,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: on ? T.green : T.n200, width: on ? 1.5 : 1),
          ),
          child: Row(children: [
            Icon(on ? PhosphorIconsFill.checkCircle : PhosphorIconsRegular.circle,
                size: 24, color: on ? T.green : T.n500),
            const SizedBox(width: 12),
            Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: serif(16, weight: FontWeight.w600)),
              Text(sub, style: serif(14, color: T.n700, height: 1.4)),
            ])),
            if (price != null) ...[const SizedBox(width: 8), Text(price, style: serif(16, weight: FontWeight.w700))],
          ]),
        ),
      ),
    );

/// DFOI-308 (chốt 26/10/2026): bỏ gói Gold, tư vấn trả theo từng phiên. App chỉ còn bán gói Gia
/// đình; người đang có Gold vẫn thấy kỳ gói của mình cho tới khi hết hạn.
bool _sold(SubscriptionPackage p) => p.priceVnd > 0 && p.sellable;

const _statusText = {'PAID': 'Thành công', 'PENDING': 'Đang chờ', 'FAILED': 'Không thành công', 'CANCELLED': 'Đã huỷ'};

// ---------------------------------------------------------------------------
/// DFOI-493: dòng mời mua dưới thẻ "Đang dùng gói miễn phí" — lấy từ gói trả phí rẻ nhất đang bán (096/098/102), nên
/// đổi số lượt / số tin trong `subscription_packages` là câu này đổi theo. Không có gói nào đang bán thì không hiện.
String? freePlanUpsell(List<SubscriptionPackage> packages) {
  final next = (packages.where((p) => p.sellable && p.priceVnd > 0).toList()..sort((a, b) => a.sort.compareTo(b.sort)))
      .firstOrNull;
  if (next == null) return null;
  final perks = [
    if (next.monthlyCallQuota > 0) '${next.monthlyCallQuota} lượt gọi dược sĩ mỗi tháng cho cả nhóm gia đình',
    if (next.aiDailyLimit > 0) '${next.aiDailyLimit} tin nhắn trợ lý AI mỗi ngày',
  ];
  return perks.isEmpty
      ? 'Nâng cấp lên ${next.name} để dùng thêm tính năng.'
      : 'Nâng cấp lên ${next.name} để có ${perks.join(' và ')}, thay vì trả phí từng phiên tư vấn.';
}

/// DFOI-493: màu tên gói ở thẻ gói hiện tại của S39 — Miễn phí xám, Gia đình xanh, Sức khỏe là Vàng vàng.
Color planNameColor(String? code) => switch (code) {
      'GOLD' => T.warning,
      'FAMILY' => T.green,
      _ => T.n600,
    };

String? _subscriptionArtwork(String code) => switch (code) {
      'GOLD' => 'assets/images/subscription_gold.png',
      'FAMILY' => 'assets/images/subscription_family.png',
      'FREE' => _freeArtwork,
      _ => null,
    };

const _freeArtwork = 'assets/images/subscription_free.webp';

class _PlanBanner extends StatelessWidget {
  final String asset;
  const _PlanBanner(this.asset);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(T.cardRadius),
          child: AspectRatio(
            // The free-plan banner is a 16:9 photo, the paid ones are 756×528 cards.
            aspectRatio: asset == _freeArtwork ? 1672 / 941 : 756 / 528,
            child: Image.asset(asset,
                fit: asset == _freeArtwork ? BoxFit.cover : BoxFit.contain, excludeFromSemantics: true),
          ),
        ),
      );
}

/// One plan payment: plan name, gateway, reference, status and amount. S54 "Gói cước" tab.
class SubscriptionPaymentTile extends StatelessWidget {
  final SubscriptionPayment payment;
  final String planName;
  const SubscriptionPaymentTile(this.payment, {super.key, required this.planName});

  @override
  Widget build(BuildContext context) {
    final pay = payment;
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const ExcludeSemantics(
            child: ClinicalGlyph(PhosphorIconsRegular.receipt, tint: T.infoTint, ink: T.infoInk, size: 36)),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(planName, style: serif(15, weight: FontWeight.w600)),
            const SizedBox(height: 3),
            Text(
                'Giờ thanh toán ${_hhmm(pay.createdAt.toUtc().add(const Duration(hours: 7)))} · '
                '${_gatewayName(pay.gateway)}',
                style: serif(13, color: T.n700)),
            Text('#${pay.reference}', style: serif(13, color: T.n700)),
            const SizedBox(height: 8),
            OverflowBar(
              alignment: MainAxisAlignment.spaceBetween,
              spacing: 8,
              overflowSpacing: 6,
              overflowAlignment: OverflowBarAlignment.start,
              children: [
                Tag(subscriptionPaymentStatus(pay.status),
                    bg: pay.status == 'PAID' ? T.greenTint : T.ground,
                    fg: pay.status == 'PAID' ? T.greenHover : T.n700),
                Text(vnd(pay.amount), style: serif(15, weight: FontWeight.w700)),
              ],
            ),
          ]),
        ),
      ]),
    );
  }
}

String _hhmm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

String subscriptionPaymentStatus(String status) => _statusText[status] ?? status;

// 39 · Gói dịch vụ

class S39 extends StatefulWidget {
  /// Chỉ test truyền vào.
  final SubscriptionApi? api;
  final DateTime Function()? now;
  const S39({super.key, this.api, this.now});
  @override
  State<S39> createState() => _S39State();
}

class _S39State extends State<S39> {
  late final _api = widget.api ?? SubscriptionApi();
  late Future<(List<SubscriptionPackage>, List<Subscription>, List<SubscriptionPayment>)> _data = _load();

  /// DFOI-494: màn hiện ngay khi đọc xong gói / kỳ gói / lịch sử (cùng lúc, đều từ Supabase). Trước đây màn chờ
  /// BE hỏi cổng thanh toán cho từng thanh toán còn chờ rồi mới vẽ — 10–15 giây khi cổng chậm hoặc lỗi.
  Future<(List<SubscriptionPackage>, List<Subscription>, List<SubscriptionPayment>)> _load() async {
    final (packages, subs, payments) = await (_api.packages(), _api.subscriptions(), _api.payments()).wait;
    _checkPending(payments);
    return (packages, subs, payments);
  }

  /// Ai trả xong rồi đóng màn chờ: hỏi lại các thanh toán còn chờ trong ngày — BE tự hỏi cổng và kích hoạt nếu
  /// đã trả, kể cả khi callback của cổng (IPN) không tới. Chạy nền, mỗi lần hỏi tối đa [_pendingCheckFor]; có cái
  /// đã trả thì tải lại màn. Mỗi thanh toán chỉ hỏi một lần mỗi lần mở màn.
  static const _pendingCheckFor = Duration(seconds: 8);
  final _checkedPending = <String>{};

  void _checkPending(List<SubscriptionPayment> payments) {
    final now = (widget.now ?? DateTime.now)();
    final pending = payments
        .where((p) => p.status == 'PENDING' && now.difference(p.createdAt) < const Duration(days: 1))
        .where((p) => _checkedPending.add(p.id))
        .toList();
    if (pending.isEmpty) return;
    Future.wait(pending.map((p) => _api
        .status(p.id)
        .timeout(_pendingCheckFor)
        .then((s) => s.settled, onError: (_) => false))).then((settled) {
      if (settled.contains(true) && mounted) {
        setState(() {
          _data = _load();
        });
      }
    });
  }

  Future<void> _buy([String? package]) async {
    await Navigator.of(context).pushNamed('s38', arguments: package == null ? null : {'package': package});
    if (mounted) {
      setState(() {
        _data = _load();
      });
    }
  }

  bool _cancelling = false;

  Future<void> _cancel() async {
    if (_cancelling) return;
    setState(() {
      _cancelling = true;
    });
    try {
      if (await _cancelFlow() && mounted) {
        final refreshed = _load();
        setState(() {
          _data = refreshed;
        });
        await refreshed.then<void>((_) {}, onError: (Object _, StackTrace _) {
          // The FutureBuilder displays the refresh error and offers a retry.
        });
      }
    } finally {
      if (mounted) setState(() => _cancelling = false);
    }
  }

  Future<bool> _cancelFlow() async {
    final CancelImpact impact;
    try {
      impact = await _api.cancelPreview();
    } on SubscriptionException catch (e) {
      toast(e.message, error: true);
      return false;
    }
    if (!mounted) return false;
    final endsAt = impact.endsAt;
    if (endsAt == null) {
      toast('Máy chủ chưa hỗ trợ dừng gia hạn cuối kỳ.', error: true);
      return false;
    }
    var reason = '';
    final answer = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: const Text('Ghi nhận không mua thêm kỳ?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(stopRenewalSummary(impact.packages, endsAt), style: serif(14, height: 1.45)),
            const SizedBox(height: 8),
            const Text('Các kỳ mua trước tiếp tục có hiệu lực. Gói chỉ gia hạn khi bạn chủ động mua thêm.'),
            const SizedBox(height: 12),
            TextField(
              onChanged: (value) => reason = value,
              maxLength: 500,
              decoration: const InputDecoration(labelText: 'Lý do (không bắt buộc)'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Quay lại')),
          FilledButton(
            onPressed: () => Navigator.pop(c, reason.trim()),
            child: const Text('Xác nhận'),
          ),
        ],
      ),
    );
    if (answer == null || !mounted) return false;
    if (answer.runes.length > 500) {
      toast(SubscriptionApi.reasonTooLong, error: true);
      return false;
    }
    try {
      await _api.cancel(answer.isEmpty ? null : answer);
      if (mounted) toast('Đã ghi nhận. Quyền lợi dùng đến ${ddmmyyyy(endsAt)}.');
      return true;
    } on SubscriptionException catch (e) {
      if (mounted) toast(e.message, error: true);
      return false;
    }
  }

  @override
  Widget build(BuildContext context) => Screen(
        // Same name as the profile-menu row that opens it.
        masthead: const Masthead(kicker: '', title: 'Gói & thanh toán', back: true),
        body: FutureBuilder(
          future: _data,
          builder: (context, snap) {
            if (snap.hasError) {
              return Column(children: [
                Text('Chưa tải được gói dịch vụ.', style: serif(16, color: T.n700)),
                const SizedBox(height: 12),
                SecondaryButton('Thử lại', onTap: () => setState(() {
                      _data = _load();
                    })),
              ]);
            }
            if (!snap.hasData) {
              return const Padding(
                  padding: EdgeInsets.only(top: 40), child: Center(child: CircularProgressIndicator(color: T.green)));
            }
            final (packages, subs, payments) = snap.data!;
            return _body(packages, subs, payments);
          },
        ),
      );

  Widget _body(List<SubscriptionPackage> packages, List<Subscription> subs, List<SubscriptionPayment> payments) {
    final now = (widget.now ?? DateTime.now)();
    final active = activeSubscription(subs, packages, now);
    final current = packages.where((p) => p.code == (active?.package ?? 'FREE')).firstOrNull;
    final until = active == null ? null : paidThrough(active, subs);
    final renewalStopped = active != null && subs
        .where((s) => s.package == active.package && s.cancelledAt == null && s.endsAt == until)
        .every((s) => s.renewalCancelledAt != null);
    final daysLeft = until == null ? 0 : (until.difference(now).inHours / 24).ceil();
    final activeArtwork = current != null && !current.sellable && active != null
        ? _subscriptionArtwork(current.code)
        : null;

    // DFOI-385, như ChatGPT/Claude: gói đang dùng ghi "Gói hiện tại" + Gia hạn; gói cao hơn là Nâng cấp (bắt đầu
    // ngay); gói thấp hơn không mua được tới khi gói hiện tại hết hạn (không tự gia hạn nên không hẹn hạ gói được).
    Widget plan(SubscriptionPackage p) {
      final artwork = _subscriptionArtwork(p.code);
      final on = p.code == current?.code;
      final lower = active != null && current != null && p.sort < current.sort;
      return Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: on ? T.greenTint : T.shell,
          borderRadius: BorderRadius.circular(T.dialogRadius),
          border: Border.all(color: on ? T.green : T.n200),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (artwork != null) _PlanBanner(artwork),
          Row(children: [
            Expanded(child: Text(p.name, style: serif(16, weight: FontWeight.w700, color: on ? T.green : T.ink))),
            if (on) const Tag('Gói hiện tại', key: ValueKey('plan-current')),
          ]),
          // No monthly price here (Fu 16/11): S38 asks monthly or yearly and shows both prices.
          const SizedBox(height: 8),
          for (final (i, line) in planLines(p).indexed)
            Padding(
              key: i == 0 ? ValueKey('plan-desc-${p.code}') : null,
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(PhosphorIconsRegular.checkCircle, size: 18, color: T.green),
                const SizedBox(width: 8),
                Expanded(child: Text(line, style: serif(14, color: T.n700, height: 1.4))),
              ]),
            ),
          // Fu 18/11: buttons sit on the left like the lines above, not stretched and centred.
          if (_sold(p) && lower) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: SecondaryButton('Dùng được khi gói hiện tại hết hạn (${ddmmyyyy(active.endsAt)})',
                  key: ValueKey('plan-lower-${p.code}'), border: T.n300, text: T.n500, onTap: null, expand: false),
            ),
          ] else if (_sold(p)) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: PrimaryButton(
                  on
                      ? 'Gia hạn ${p.name}'
                      : active != null
                          ? 'Nâng cấp lên ${p.name}'
                          : 'Mua ${p.name}',
                  key: ValueKey('plan-buy-${p.code}'),
                  expand: false,
                  onTap: () => _buy(p.code)),
            ),
          ],
        ]),
      );
    }

    Widget rows(List<Widget> children) => ShellCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(children: children),
        );

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ShellCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (activeArtwork != null) _PlanBanner(activeArtwork),
          Tag(active == null
              ? 'Đang dùng gói miễn phí'
              : renewalStopped ? 'Đã ghi nhận hết hạn cuối kỳ' : 'Đang hoạt động'),
          const SizedBox(height: 10),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            // The plan name heads the current-plan card, in the plan's own colour (as its artwork): DFOI-493.
            Expanded(
                child: Text(current?.name ?? 'Miễn phí',
                    key: const ValueKey('s39-plan-name'),
                    style: serif(22, weight: FontWeight.w700, height: 1.2, color: planNameColor(current?.code)))),
            if (active != null) Text('còn $daysLeft ngày', style: serif(14, weight: FontWeight.w600, color: T.green)),
          ]),
          const SizedBox(height: 8),
          for (final line in [
            if (active == null)
              ?freePlanUpsell(packages)
            else ...[
              'Kích hoạt ${ddmmyyyy(active.startsAt)}',
              'Quyền lợi đến ${ddmmyyyy(until!)}',
              if (until != active.endsAt) 'Đã gia hạn trước. Kỳ hiện tại tới ${ddmmyyyy(active.endsAt)}.',
            ],
          ])
            Text(line, style: serif(14, color: T.n700, height: 1.45)),
        ]),
      ),
      if (active != null && !renewalStopped) ...[
        const SizedBox(height: 12),
        SecondaryButton(
          _cancelling ? 'Đang kiểm tra…' : 'Ghi nhận không mua thêm kỳ',
          onTap: _cancelling ? null : _cancel,
        ),
      ],
      const SectionLabel('So sánh gói'),
      for (final p in packages.where((p) => p.sellable)) plan(p),
      Text(
          current != null && !current.sellable
              ? '${current.name} không còn bán; dùng tới hết hạn.'
              : 'Gói không tự động gia hạn. Khi hết hạn bạn cần mua lại.',
          style: serif(13, color: T.n700, height: 1.45)),
      if (subs.isNotEmpty) ...[
        const SectionLabel('Các kỳ gói'),
        rows([
        for (final (i, s) in subs.indexed)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(
                border: i < subs.length - 1 ? const Border(bottom: BorderSide(color: T.n200, width: 1)) : null),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(packages.where((p) => p.code == s.package).firstOrNull?.name ?? s.package,
                      style: serif(14, weight: FontWeight.w600)),
                  Text('${ddmmyyyy(s.startsAt)} – ${ddmmyyyy(s.endsAt)}',
                      style: serif(13, color: T.n700)),
                ]),
              ),
              Text(
                  s.cancelledAt != null
                      ? 'Đã huỷ ${ddmmyyyy(s.cancelledAt!)}'
                      : s.activeAt(now)
                          ? 'Đang dùng'
                          : now.isBefore(s.startsAt)
                              ? 'Chờ tới lượt'
                              : 'Đã hết hạn',
                  style: serif(13, weight: FontWeight.w600, color: s.activeAt(now) ? T.green : T.n700)),
            ]),
          ),
        ]),
        if (subs.any((s) => s.cancelledAt != null || !now.isBefore(s.endsAt)))
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: GhostButton('Lịch hẹn bị huỷ khi gói kết thúc →', onTap: () => Navigator.of(context).pushNamed('s51')),
          ),
      ],
      // Plan payments moved to the "Gói cước" tab of S54.
      const SizedBox(height: 8),
      GhostButton('Lịch sử thanh toán gói cước →',
          key: const ValueKey('s39-payment-history'),
          onTap: () => Navigator.of(context).pushNamed('s54', arguments: 'subscription')),
    ]);
  }
}

// ---------------------------------------------------------------------------
// 38 · Mua / gia hạn gói. Bán Gia đình và Gold (096), theo tháng hoặc năm. Route arg `{'package': 'GOLD'|'FAMILY'}`
// (nếu có) chọn sẵn gói đó — hộp thoại hết lượt AI (DFOI-318) mở S38 với gói nên nâng lên.

class S38 extends StatefulWidget {
  /// Chỉ test truyền vào.
  final SubscriptionApi? api;
  final Future<bool> Function(Uri)? openUrl;
  final DateTime Function()? now;
  final Duration poll;
  const S38({super.key, this.api, this.openUrl, this.now, this.poll = const Duration(seconds: 3)});
  @override
  State<S38> createState() => _S38State();
}

enum _Stage { choose, opening, waiting, paid, failed }

class _S38State extends State<S38> with WidgetsBindingObserver {
  late final _api = widget.api ?? SubscriptionApi();
  late Future<(List<SubscriptionPackage>, List<Subscription>)> _data = _load();

  Future<(List<SubscriptionPackage>, List<Subscription>)> _load() async =>
      (await _api.packages(), await _api.subscriptions());
  String _package = 'FAMILY';
  String _gateway = 'VNPAY';
  PlanPeriod _period = PlanPeriod.monthly;
  _Stage _stage = _Stage.choose;
  String? _error;
  CheckoutResult? _checkout;
  DateTime? _endsAt;
  Timer? _timer;
  DateTime? _waitingSince;
  static const _giveUpAfter = Duration(minutes: 20);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  bool _argRead = false;

  /// Opened for one plan (S39 "Mua/Gia hạn/Nâng cấp", the AI-limit dialog, the S53 promo): S38 only asks
  /// monthly or yearly for that plan instead of listing every plan again (Fu 18/11).
  bool _locked = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_argRead) return;
    _argRead = true;
    final arg = ModalRoute.of(context)?.settings.arguments;
    final pkg = arg is Map ? arg['package'] : arg;
    if (pkg == 'GOLD' || pkg == 'FAMILY') {
      _package = pkg as String;
      _locked = true;
    }
  }

  void _stopPolling() {
    _timer?.cancel();
    _timer = null;
  }

  @override
  void dispose() {
    _stopPolling();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Quay lại từ app ví/ngân hàng: hỏi ngay, không chờ nhịp kế tiếp.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _stage == _Stage.waiting) _check();
  }

  Future<void> _pay(String code, PlanPeriod period, {bool retried = false}) async {
    setState(() {
      _package = code;
      _stage = _Stage.opening;
      _error = null;
    });
    try {
      final c = await _api.checkout(code, _gateway, period: period);
      if (!mounted) return;
      setState(() {
        _checkout = c;
        _stage = _Stage.waiting;
        _waitingSince = DateTime.now();
      });
      _timer = Timer.periodic(widget.poll, (_) => _check());
      await _open(c.checkoutUrl);
    } on SubscriptionException catch (e) {
      if (!mounted) return;
      setState(() {
        _stage = _Stage.choose;
        _error = e.message;
      });
      if (e.message == SubscriptionApi.checkoutOpen && !retried) await _checkoutAlreadyOpen(code, period);
    }
  }

  /// DFOI-398: máy chủ chỉ cho một thanh toán gói đang mở. Cho chờ (đang trả ở máy kia) hoặc huỷ nó rồi trả lại.
  Future<void> _checkoutAlreadyOpen(String code, PlanPeriod period) async {
    final SubscriptionPayment? open;
    try {
      open = await _api.openCheckout();
    } on Object {
      return; // _error đã hiện "Đang có một giao dịch…"
    }
    // Vừa xong giữa hai lần đọc: thử lại một lần.
    if (open == null) return _pay(code, period, retried: true);
    if (!mounted) return;
    final (packages, _) = await _data;
    final name = packages.where((p) => p.code == open!.package).map((p) => p.name).firstOrNull ?? open.package;
    final at = '${open.createdAt.hour.toString().padLeft(2, '0')}:${open.createdAt.minute.toString().padLeft(2, '0')}';
    if (!mounted) return;
    final cancel = await showClinicalConfirmation(
      context,
      ClinicalConfirmation(
        title: 'Giao dịch chưa hoàn tất',
        message: 'Gói $name\n${vnd(open.amount)} qua ${_gatewayName(open.gateway)}\nMở lúc $at\n\n'
            'Nếu đang thanh toán ở thiết bị khác, hãy hoàn tất tại đó. '
            'Nếu giao dịch đã thành công, gói vẫn được kích hoạt.',
        confirmLabel: 'Huỷ và thanh toán lại',
        cancelLabel: 'Để sau',
      ),
    );
    if (cancel != true || !mounted) return;
    setState(() {
      _stage = _Stage.opening;
      _error = null;
    });
    try {
      final s = await _api.cancelPayment(open.id);
      if (!mounted) return;
      if (s.status == 'PAID') {
        // Máy kia vừa trả xong: không mở thanh toán thứ hai.
        setState(() {
          _stage = _Stage.choose;
          _data = _load();
        });
        toast('Giao dịch trước đã thanh toán xong — gói đã được kích hoạt.');
        return;
      }
      await _pay(code, period, retried: true);
    } on SubscriptionException catch (e) {
      if (mounted) {
        setState(() {
          _stage = _Stage.choose;
          _error = e.message;
        });
      }
    }
  }

  /// Trang của cổng mở trong app (DFOI-330): máy không có trình duyệt vẫn trả được. Đóng trang thì hỏi ngay.
  Future<void> _open(String url) async {
    if (url.isEmpty) return;
    final open = widget.openUrl ??
        (Uri u) async {
          await showPaymentPage(context, u);
          _check();
          return true;
        };
    try {
      await open(Uri.parse(url));
    } catch (_) {
      // Nút "Mở trang thanh toán" vẫn còn ở màn chờ.
    }
  }

  bool _checking = false;
  Future<void> _check() async {
    final c = _checkout;
    if (c == null || _checking || _stage != _Stage.waiting) return;
    if (_waitingSince != null && DateTime.now().difference(_waitingSince!) > _giveUpAfter) {
      _stopPolling();
      if (mounted) setState(() {});
      return;
    }
    _checking = true;
    try {
      final s = await _api.status(c.paymentId);
      if (!mounted || !s.settled) return;
      _stopPolling();
      closePaymentPage(context);
      setState(() {
        _stage = s.status == 'PAID' ? _Stage.paid : _Stage.failed;
        _endsAt = s.endsAt;
      });
    } on SubscriptionException {
      // Mạng chập chờn: nhịp sau hỏi lại.
    } finally {
      _checking = false;
    }
  }

  @override
  Widget build(BuildContext context) => Screen(
        masthead: Masthead(kicker: '', title: 'Xác nhận & thanh toán', back: _stage != _Stage.opening),
        body: FutureBuilder(
          future: _data,
          builder: (context, snap) {
            if (snap.hasError) {
              return Column(children: [
                Text('Chưa tải được bảng giá.', style: serif(16, color: T.n700)),
                const SizedBox(height: 12),
                SecondaryButton('Thử lại', onTap: () => setState(() {
                      _data = _load();
                    })),
              ]);
            }
            if (!snap.hasData) {
              return const Padding(
                  padding: EdgeInsets.only(top: 40), child: Center(child: CircularProgressIndicator(color: T.green)));
            }
            final (packages, subs) = snap.data!;
            return switch (_stage) {
              _Stage.choose || _Stage.opening => _choose(packages, subs),
              _Stage.waiting => _waiting(),
              _Stage.paid => _paid(packages),
              _Stage.failed => _failed(),
            };
          },
        ),
      );

  Widget _choose(List<SubscriptionPackage> packages, List<Subscription> subs) {
    final buyable = packages.where((p) => p.priceVnd > 0 && p.sellable).toList();
    if (buyable.isEmpty) return Text('Chưa có gói nào đang bán.', style: serif(14, color: T.n700));
    final now = (widget.now ?? DateTime.now)();
    // DFOI-385: gói thấp hơn gói đang dùng không chọn được (chỉ gia hạn hoặc nâng cấp).
    final active = activeSubscription(subs, packages, now);
    final activeRank = packages.where((p) => p.code == active?.package).map((p) => p.sort).firstOrNull ?? 0;
    bool isLower(SubscriptionPackage p) => p.sort < activeRank;
    final allowed = buyable.where((p) => !isLower(p)).toList();
    if (allowed.isEmpty) return Text('Chưa có gói nào đang bán.', style: serif(14, color: T.n700));
    final pkg = allowed.where((p) => p.code == _package).firstOrNull ??
        allowed.where((p) => p.code == active?.package).firstOrNull ??
        allowed.last;
    // Gói không bán theo năm thì luôn là tháng.
    final period = pkg.yearlyPriceVnd == null ? PlanPeriod.monthly : _period;
    final price = pkg.priceFor(period)!;
    final busy = _stage == _Stage.opening;

    // Locked to one plan that can still be bought: show that plan only, then its two periods.
    final locked = _locked && pkg.code == _package;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SectionLabel('Gói'),
      if (_subscriptionArtwork(pkg.code) case final asset?) _PlanBanner(asset),
      if (locked)
        ShellCard(
          key: const ValueKey('s38-locked-plan'),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(pkg.name, style: serif(17, weight: FontWeight.w700))),
              if (pkg.code == active?.package) const Tag('Gói hiện tại'),
            ]),
            const SizedBox(height: 6),
            Text(_summary(pkg), style: serif(14, color: T.n700, height: 1.4)),
          ]),
        )
      else
      for (final p in buyable)
        if (isLower(p))
          Opacity(
            key: ValueKey('s38-lower-${p.code}'),
            opacity: 0.45,
            child: paymentRadio(p.name, 'Dùng được khi gói hiện tại hết hạn (${ddmmyyyy(active!.endsAt)})',
                on: false, tap: () {}),
          )
        else
          paymentRadio(p.name, '${p.code == active?.package ? 'Gói hiện tại · ' : ''}${_summary(p)}',
              price: '${vnd(p.priceFor(period) ?? p.priceVnd)}/${period == PlanPeriod.yearly && p.yearlyPriceVnd != null ? 'năm' : 'tháng'}',
              on: p.code == pkg.code, tap: busy ? () {} : () => setState(() => _package = p.code)),
      const SectionLabel('Thời hạn'),
      for (final p in PlanPeriod.values)
        if (p == PlanPeriod.monthly || pkg.yearlyPriceVnd != null)
          paymentRadio(p.label, p == PlanPeriod.yearly ? _yearlyNote(pkg) : 'Trả theo tháng',
              price: vnd(pkg.priceFor(p)!), on: period == p, tap: busy ? () {} : () => setState(() => _period = p)),
      const SectionLabel('Phương thức thanh toán'),
      for (final (code, name, sub) in paymentGateways)
        paymentRadio(name, sub, on: _gateway == code, tap: busy ? () {} : () => setState(() => _gateway = code)),
      if (_error != null) ...[
        const SizedBox(height: 8),
        Text(_error!, style: serif(15, color: T.red, height: 1.4)),
      ],
      const SizedBox(height: 16),
      ShellCard(
        child: Row(children: [
          Expanded(child: Text('Tổng thanh toán', style: serif(16, color: T.n700))),
          Text(vnd(price), style: serif(26, weight: FontWeight.w700)),
        ]),
      ),
      const SizedBox(height: 16),
      PrimaryButton(busy ? 'Đang mở cổng thanh toán…' : 'Thanh toán ${vnd(price)}',
          icon: busy ? null : PhosphorIconsRegular.lockSimple, onTap: busy ? null : () => _pay(pkg.code, period)),
      const SizedBox(height: 12),
      Text('Số tiền do máy chủ tính theo bảng giá. Gói chỉ kích hoạt khi cổng thanh toán xác nhận.',
          textAlign: TextAlign.center, style: serif(13, color: T.n700, height: 1.45)),
    ]);
  }

  Widget _waiting() {
    final c = _checkout!;
    final gaveUp = _waitingSince != null && DateTime.now().difference(_waitingSince!) > _giveUpAfter;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 8),
      Row(children: [
        if (!gaveUp) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: T.green)),
        if (!gaveUp) const SizedBox(width: 12),
        Expanded(
            child: Text(gaveUp ? 'Chưa nhận được xác nhận' : 'Đang chờ xác nhận thanh toán…',
                style: serif(17, weight: FontWeight.w600))),
      ]),
      const SizedBox(height: 10),
      Text(
          'Hoàn tất thanh toán ở trang của cổng rồi quay lại đây. Nếu rời màn này, mở lại Gói dịch vụ để '
          'kiểm tra — gói được kích hoạt ngay khi cổng xác nhận. Mã giao dịch #${c.reference} · ${vnd(c.amount)}.',
          style: serif(15, color: T.n700, height: 1.5)),
      if (c.qrCode != null) ...[
        const SizedBox(height: 18),
        Center(
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: T.shell, borderRadius: BorderRadius.circular(20)),
            child: QrImageView(data: c.qrCode!, size: 200, padding: EdgeInsets.zero),
          ),
        ),
        const SizedBox(height: 6),
        Center(child: Text('Quét bằng ứng dụng ngân hàng · nội dung ${c.reference}', style: serif(14, color: T.n700))),
      ],
      const SizedBox(height: 18),
      SecondaryButton('Mở trang thanh toán', onTap: () => _open(c.checkoutUrl)),
      const SizedBox(height: 10),
      PrimaryButton('Tôi đã thanh toán — kiểm tra ngay', onTap: () {
        if (gaveUp) setState(() => _waitingSince = DateTime.now());
        _timer ??= Timer.periodic(widget.poll, (_) => _check());
        _check();
      }),
    ]);
  }

  Widget _paid(List<SubscriptionPackage> packages) {
    final name = packages.where((p) => p.code == _package).firstOrNull?.name ?? 'Gói dịch vụ';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 8),
      const Icon(PhosphorIconsFill.checkCircle, size: 56, color: T.green),
      const SizedBox(height: 12),
      Text('Đã kích hoạt $name', style: serif(22, weight: FontWeight.w600)),
      const SizedBox(height: 8),
      Text(_endsAt == null ? 'Thanh toán thành công.' : 'Thanh toán thành công. Hiệu lực đến ${ddmmyyyy(_endsAt!)}.',
          style: serif(16, color: T.n700, height: 1.5)),
      const SizedBox(height: 20),
      PrimaryButton('Xong', onTap: () => Navigator.of(context).maybePop()),
    ]);
  }

  Widget _failed() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SizedBox(height: 8),
        Text('Thanh toán không thành công', style: serif(22, weight: FontWeight.w600)),
        const SizedBox(height: 8),
        Text('Giao dịch bị huỷ hoặc không thành công. Gói chưa được kích hoạt và bạn chưa bị trừ tiền cho gói này.',
            style: serif(16, color: T.n700, height: 1.5)),
        const SizedBox(height: 20),
        PrimaryButton('Thử lại', onTap: () => setState(() {
              _stage = _Stage.choose;
              _checkout = null;
            })),
      ]);
}
