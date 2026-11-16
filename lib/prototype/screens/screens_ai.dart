// Group G — Trợ lý AI (screens 28–30).
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import '../customer_tab_activity.dart';
import '../../widgets/page_refresh_gesture.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../features/ai/ai_chat_api.dart';
import '../../features/ai/ai_chat_controller.dart';
import '../../features/ai/ai_quota.dart';
import '../../features/ai/voice_input.dart';
import '../../features/rx/medication_tasks.dart';
import '../design.dart';
import '../../prototype_v2/design.dart' show Slot;

/// `**đậm**` và gạch đầu dòng `- ` / `* ` của Gemini thành TextSpan. Không phải
/// markdown đầy đủ — đủ cho những gì BE trả.
///
/// [reveal] 0–1: chỉ lấy phần đầu của chữ hiển thị (S28 hiện dần câu trả lời),
/// cắt sau khi đã bỏ `**` nên dấu không lộ ra giữa chừng.
TextSpan aiRichText(String text, {double reveal = 1}) {
  final parts = text
      // Tiêu đề `### …` thành chữ đậm (câu "Giải thích thêm" hỏi ba ý nên Gemini hay chia mục).
      .replaceAllMapped(RegExp(r'^[ \t]*#{1,6}[ \t]+(.+?)[ \t]*#*[ \t]*$', multiLine: true),
          (m) => '**${m[1]!.replaceAll('**', '')}**')
      .replaceAll(RegExp(r'^[ \t]*[-*] ', multiLine: true), '• ')
      .split('**');
  var left = reveal >= 1 ? -1 : (parts.fold<int>(0, (n, p) => n + p.length) * reveal).round();
  final spans = <TextSpan>[];
  for (var i = 0; i < parts.length && left != 0; i++) {
    var p = parts[i];
    if (p.isEmpty) continue;
    if (left > 0) {
      if (p.length > left) {
        var cut = left;
        // Không cắt đôi cặp surrogate (emoji).
        if ((p.codeUnitAt(cut - 1) & 0xFC00) == 0xD800) cut--;
        p = p.substring(0, cut);
        left = 0;
      } else {
        left -= p.length;
      }
    }
    if (p.isNotEmpty) {
      spans.add(TextSpan(text: p, style: i.isOdd ? const TextStyle(fontWeight: FontWeight.w600) : null));
    }
  }
  return TextSpan(children: spans);
}

const _voteError = 'Chưa lưu được đánh giá. Thử lại sau.';

/// Hộp thoại hết lượt hỏi trợ lý (DFOI-318, AC3–AC5/AC15): giờ đặt lại, nút nâng cấp → S38
/// cho Miễn phí và Gia đình, gói Vàng không có nút nâng cấp.
Future<void> showAiLimitDialog(BuildContext context, AiQuotaExhausted e) {
  final upgrade = aiUpgradeLabel(e);
  return showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      key: const Key('ai-limit-dialog'),
      title: const Text('Đã hết lượt hỏi trợ lý'),
      content: Text(aiLimitMessage(e)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: Text(upgrade == null ? 'Đã hiểu' : 'Để sau')),
        if (upgrade != null)
          TextButton(
            key: const Key('ai-limit-upgrade'),
            onPressed: () {
              Navigator.pop(c);
              go(context, 's38', {'package': e.upgradeTo});
            },
            child: Text(upgrade),
          ),
      ],
    ),
  );
}

/// Dòng hạn mức dưới header S28 (AC2). Chưa đọc được thì không hiện gì.
Widget aiQuotaInfo(AiQuota? q) {
  if (q == null) return const SizedBox.shrink();
  final lines = aiQuotaLines(q);
  if (lines.isEmpty) return const SizedBox.shrink();
  return Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (var i = 0; i < lines.length; i++)
        Text(lines[i], key: Key('s28-quota-$i'), style: serif(11.5, color: T.n600, height: 1.4)),
    ]),
  );
}

// 28 · Trợ lý AI · chat. Tab: Trợ lý. Nối POST /ai/chat (DFOI-45).
class S28 extends StatefulWidget {
  /// Chỉ test truyền vào; app dùng [aiChat] và [voiceInput].
  final AiChatController? chat;
  final VoiceInput? voice;
  const S28({super.key, this.chat, this.voice});
  @override
  State<S28> createState() => _S28State();
}

class _S28State extends State<S28> with CustomerTabRefresh<S28> {
  bool _refreshing = false;
  @override
  Future<void> refreshTab() async {
    if (_chat.sending) return;
    _refreshing = true;
    // Hạn mức (DFOI-318) cũng đọc lại: quay về tab sau khi mua gói / vào nhóm thì dòng hạn mức đúng ngay.
    try { await Future.wait([_chat.refreshHistory(), _chat.refreshQuota()]); } finally { _refreshing = false; }
  }
  @override
  void tabHidden() {
    if (_listening) {
      _session++;
      _voice.stop();
      _listening = false;
    }
  }
  final _input = TextEditingController();
  final _scroll = ScrollController();
  AiChatController get _chat => widget.chat ?? aiChat;
  VoiceInput get _voice => widget.voice ?? voiceInput;

  bool _listening = false;
  String? _micError;

  /// Độ to giọng 0–1. ValueNotifier để chỉ nút mic vẽ lại, không cả màn.
  final _level = ValueNotifier<double>(0);

  /// Chữ đã có trong ô trước khi bấm mic — giọng nói nối tiếp vào sau.
  String _before = '';

  /// Nội dung ô ngay sau lượt nói gần nhất. Bấm mic lại mà ô vẫn y như vậy
  /// (chưa gửi, chưa sửa) thì lượt nói cũ bị xoá ngay, lượt mới thay vào.
  String? _afterVoice;

  /// Tăng mỗi lần bấm mic hoặc gửi. stop() vẫn bắn kết quả cuối qua onWords,
  /// nên lượt nghe đã bị gửi đi phải bỏ qua, nếu không chữ hiện lại sau clear().
  int _session = 0;

  @override
  void initState() {
    super.initState();
    _chat.addListener(_toEnd);
    _chat.addListener(_limitReached);
    _chat.load();
    _chat.refreshQuota();
    // Mở từ S50 (hay quay lại tab): vào thẳng tin mới nhất, không bắt đầu từ lời chào.
    WidgetsBinding.instance.addPostFrameCallback((_) => _settleAtEnd());
  }

  @override
  void dispose() {
    if (_listening) {
      _session++;
      _voice.stop();
    }
    _chat.removeListener(_toEnd);
    _chat.removeListener(_limitReached);
    _input.dispose();
    _scroll.dispose();
    _level.dispose();
    super.dispose();
  }

  Future<void> _toggleMic() async {
    if (_listening) {
      await _voice.stop();
      if (mounted) setState(() => _listening = false);
      return;
    }
    if (_chat.sending) return;
    if (_input.text == _afterVoice) {
      // Xoá lượt nói cũ ngay khi bấm mic, không chờ chữ mới về mới thay.
      _input.text = _before;
      _input.selection = TextSelection.collapsed(offset: _before.length);
    } else {
      _before = _input.text.trim();
    }
    final session = ++_session;
    _level.value = 0;
    setState(() {
      _listening = true;
      _micError = null;
    });
    final ok = await _voice.start(
      onWords: (words) {
        if (session != _session) return;
        _input.text = _before.isEmpty ? words : '$_before $words';
        _input.selection = TextSelection.collapsed(offset: _input.text.length);
        _afterVoice = _input.text;
      },
      onDone: () {
        if (session == _session && mounted) setState(() => _listening = false);
      },
      onLevel: (level) {
        if (session == _session) _level.value = level;
      },
    );
    if (!ok && mounted) {
      setState(() {
        _listening = false;
        _micError = 'Không dùng được micro. Hãy cho phép DrFamilyOi dùng micro trong Cài đặt của máy.';
      });
    }
  }

  bool get _hasText => _input.text.trim().isNotEmpty;

  /// 429 hết lượt (DFOI-318): hiện hộp thoại một lần, sau khung hình đang dựng.
  void _limitReached() {
    final e = _chat.takeExhausted();
    if (e == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) showAiLimitDialog(context, e);
    });
  }

  void _toEnd() {
    if (_refreshing || !tabVisible) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && tabVisible) _scrollToEnd(200);
    });
  }

  /// ListView dựng tin lười nên maxScrollExtent chỉ là ước lượng: cuộn tới đó
  /// mới dựng thêm tin, đáy thật lùi xa hơn. Cuộn xong thì nhảy tiếp tới khi
  /// đáy đứng yên.
  Future<void> _scrollToEnd(int ms) async {
    if (!_scroll.hasClients) return;
    await _scroll.animateTo(_scroll.position.maxScrollExtent,
        duration: Duration(milliseconds: ms), curve: Curves.easeOutCubic);
    // Người dùng chen tay kéo giữa chừng thì thôi, không giật về đáy.
    if (_scroll.hasClients && !_scroll.position.isScrollingNotifier.value) _settleAtEnd();
  }

  void _settleAtEnd([int tries = 8]) {
    if (!mounted || !_scroll.hasClients) return;
    final p = _scroll.position;
    if (p.maxScrollExtent - p.pixels < 1) return;
    _scroll.jumpTo(p.maxScrollExtent);
    if (tries > 1) WidgetsBinding.instance.addPostFrameCallback((_) => _settleAtEnd(tries - 1));
  }

  /// Đang cách đáy đủ xa thì hiện nút "Tin mới nhất".
  bool _farFromEnd = false;

  /// Chạy cả khi cuộn lẫn khi nội dung đổi cỡ (câu trả lời đang hiện dần dài
  /// thêm mà người dùng đang đọc phía trên).
  bool _onScroll(Notification n) {
    final m = switch (n) {
      ScrollNotification(:final metrics) => metrics,
      ScrollMetricsNotification(:final metrics) => metrics,
      _ => null,
    };
    if (m == null || m.axis != Axis.vertical) return false;
    final far = m.maxScrollExtent - m.pixels > 300;
    if (far != _farFromEnd) setState(() => _farFromEnd = far);
    return false;
  }

  void _jumpToEnd() => _scrollToEnd(350);

  /// Trong lúc chữ đang hiện dần: bám đáy, trừ khi người dùng đã cuộn lên đọc.
  void _followTyping() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_scroll.hasClients) return;
        final p = _scroll.position;
        if (p.maxScrollExtent - p.pixels < 120) _scroll.jumpTo(p.maxScrollExtent);
      });

  void _send() {
    if (_chat.sending || _input.text.trim().isEmpty) return;
    _session++;
    if (_listening) {
      _voice.stop();
      setState(() => _listening = false);
    }
    _chat.send(_input.text);
    _input.clear();
    _afterVoice = null;
  }

  Widget _incoming(Widget child, {Color? edge}) => Align(
        alignment: Alignment.centerLeft,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 330),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          decoration: BoxDecoration(
            color: T.greenTint,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(6),
              topRight: Radius.circular(20),
              bottomLeft: Radius.circular(20),
              bottomRight: Radius.circular(20),
            ),
            border: Border.all(color: edge ?? T.greenTint2, width: edge == null ? 1 : 1.5),
          ),
          child: child,
        ),
      );

  Widget _outgoing(AiTurn t, {required bool last}) => Align(
        alignment: Alignment.centerRight,
        child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Container(
            constraints: const BoxConstraints(maxWidth: 300),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: const BoxDecoration(
              color: T.green,
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(20),
                topRight: Radius.circular(20),
                bottomLeft: Radius.circular(20),
                bottomRight: Radius.circular(6),
              ),
            ),
            child: Text(t.text, style: serif(16, color: T.shell, height: 1.45)),
          ),
          if (t.error != null) ...[
            const SizedBox(height: 6),
            Text(t.error!, textAlign: TextAlign.right, style: serif(14, color: T.red, height: 1.4)),
            if (last && _chat.canRetry)
              GestureDetector(
                onTap: _chat.retry,
                child: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('Thử lại', style: serif(15, weight: FontWeight.w600, color: T.green)),
                ),
              ),
          ],
        ]),
      );

  /// Chưa có id (lần ghi chưa xong / ghi lỗi): nút mờ, không bấm được và không
  /// có key — key chỉ có dạng `s28-up-<id>` / `s28-down-<id>` khi đã có id.
  Widget _thumb(AiTurn t, {required bool up}) {
    final id = t.id;
    final busy = id == null || _chat.isVoting(id);
    final mine = t.feedback?.vote == (up ? 'up' : 'down');
    final color = busy ? T.n300 : mine ? (up ? T.green : T.red) : T.n500;
    final fill = mine && !busy;
    final icon = up
        ? (fill ? PhosphorIconsFill.thumbsUp : PhosphorIconsRegular.thumbsUp)
        : (fill ? PhosphorIconsFill.thumbsDown : PhosphorIconsRegular.thumbsDown);
    return GestureDetector(
      key: id == null ? null : Key('s28-${up ? 'up' : 'down'}-$id'),
      behavior: HitTestBehavior.opaque,
      onTap: busy ? null : () => _vote(t, up ? 'up' : 'down'),
      child: Padding(padding: const EdgeInsets.all(6), child: Icon(icon, size: 22, color: color)),
    );
  }

  Future<void> _vote(AiTurn t, String vote) async {
    try {
      await _chat.vote(t, vote);
      if (vote != 'down' || !mounted) return;
      final cur = _chat.turns.where((x) => x.id == t.id).firstOrNull;
      if (cur?.feedback?.vote == 'down') await _reasonSheet(cur!);
    } catch (_) {
      toast(_voteError, error: true);
    }
  }

  Future<void> _reasonSheet(AiTurn t) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: T.shell,
        builder: (_) => _ReasonSheet(chat: _chat, turn: t),
      );

  /// UC-41 · lịch nhắc trợ lý đã soạn (DFOI-46). Chưa lưu gì: S30 → S19 mới lưu.
  Widget _scheduleCard(AiReply r, String said) => Container(
        key: const Key('s28-schedule'),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: T.shell, borderRadius: BorderRadius.circular(20)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Icon(PhosphorIconsRegular.calendarBlank, size: 22, color: T.green),
            const SizedBox(width: 8),
            Flexible(child: Text('Lịch trợ lý soạn', style: serif(17, weight: FontWeight.w600))),
          ]),
          const SizedBox(height: 8),
          Text(scheduleSummary(r.schedule!), style: serif(15, height: 1.5)),
          const SizedBox(height: 10),
          Material(
            color: T.shell,
            shape: const StadiumBorder(side: BorderSide(color: T.line)),
            child: InkWell(
              customBorder: const StadiumBorder(),
              onTap: () => go(context, 's30', {'schedule': r.schedule, 'said': said, 'trace': r.trace}),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  const Icon(PhosphorIconsRegular.calendarCheck, size: 18, color: T.green),
                  const SizedBox(width: 8),
                  Flexible(child: Text('Xem & xác nhận lịch', style: serif(15, weight: FontWeight.w600))),
                ]),
              ),
            ),
          ),
        ]),
      );

  /// [said] là câu người dùng ngay trước — S30 hiện lại ở "Bạn đã nói".
  Widget _answer(AiTurn t, {String said = ''}) {
    final r = t.reply!;
    final typing = _chat.isTyping(t);
    final (Color? edge, String? label) = switch (r.risk) {
      'HIGH' => (T.red, 'Nguy cơ cao'),
      'CAUTION' => (T.amber, 'Cần thận trọng'),
      _ => (null, null),
    };
    return _incoming(
      edge: edge,
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          const Icon(PhosphorIconsRegular.firstAidKit, size: 18, color: T.green),
          Text('Trợ lý DrFamilyOi', style: serif(14, weight: FontWeight.w600)),
          if (label != null) Tag(label, bg: edge == T.red ? T.redTint : T.amberTint, fg: edge!),
        ]),
        const SizedBox(height: 8),
        if (typing)
          _Typewriter(
            key: ObjectKey(r),
            text: r.reply,
            style: serif(16, height: 1.5),
            onTick: _followTyping,
            onDone: () {
              _chat.typed(r);
              // Hiện hết chữ rồi mới hiện nguồn, nút dược sĩ, đánh giá.
              if (mounted) setState(() {});
              _toEnd();
            },
            onDispose: () => _chat.typed(r),
          )
        else
          Text.rich(aiRichText(r.reply), style: serif(16, height: 1.5)),
        if (!typing) ...[
        if (r.citations.isNotEmpty) ...[
          const SizedBox(height: 8),
          // ponytail: chưa bấm được — S36 chưa nối dữ liệu thật.
          Text('Nguồn: ${r.citations.map((c) => c.label).join(' · ')}',
              style: serif(13, color: T.n700, height: 1.4)),
        ],
        if (r.schedule != null) ...[
          const SizedBox(height: 10),
          _scheduleCard(r, said),
        ],
        if (r.askPharmacist) ...[
          const SizedBox(height: 10),
          Chip2('Gặp dược sĩ', selected: true, onTap: () => go(context, 's31')),
        ],
        const SizedBox(height: 10),
        Text('Thông tin tham khảo, không thay lời khuyên của bác sĩ hay dược sĩ.',
            style: serif(13, color: T.n700, height: 1.4)),
        const SizedBox(height: 4),
        // UC-45 · đánh giá câu trả lời của AI (DFOI-223).
        Row(children: [
          Expanded(child: Text('Câu trả lời có hữu ích?', style: serif(13, color: T.n700))),
          const SizedBox(width: 8),
          _thumb(t, up: true),
          const SizedBox(width: 8),
          _thumb(t, up: false),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: () {
              Clipboard.setData(ClipboardData(text: r.reply));
              toast('Đã chép câu trả lời.');
            },
            child: const Padding(
              padding: EdgeInsets.all(6),
              child: Icon(PhosphorIconsRegular.copySimple, size: 22, color: T.n500),
            ),
          ),
        ]),
        ],
      ]),
    );
  }

  /// Nút icon trên title bar; [badge] > 0 thì hiện số góc trên phải.
  Widget _barIcon({
    required Key key,
    required IconData icon,
    required String tooltip,
    required VoidCallback? onTap,
    int badge = 0,
  }) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        key: key,
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          width: 44,
          height: 44,
          decoration: const BoxDecoration(color: T.greenTint, shape: BoxShape.circle),
          child: Stack(alignment: Alignment.center, clipBehavior: Clip.none, children: [
            Icon(icon, size: 22, color: onTap == null ? T.n400 : T.ink),
            if (badge > 0)
              Positioned(
                top: 2,
                right: 0,
                child: Container(
                  key: Key('${(key as ValueKey).value}-badge'),
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                  constraints: const BoxConstraints(minWidth: 16),
                  decoration: BoxDecoration(color: T.green, borderRadius: BorderRadius.circular(8)),
                  child: Text(badge > 99 ? '99+' : '$badge',
                      textAlign: TextAlign.center, style: serif(11, weight: FontWeight.w700, color: T.shell)),
                ),
              ),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PageRefreshGesture(
      scrollController: _scroll,
      builder: (refreshKey, controller) => Scaffold(
      backgroundColor: T.shell,
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          // UC-44 · lối vào lịch sử + cuộc mới, ghim trên title bar: hội thoại dài
          // tự cuộn xuống cuối thì nút vẫn còn đó.
          ListenableBuilder(
            listenable: _chat,
            builder: (context, _) => Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(T.pageH, 12, T.pageH, 0),
                child: Row(children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: const BoxDecoration(color: T.greenTint, shape: BoxShape.circle),
                    child: const Icon(PhosphorIconsRegular.shieldCheck, size: 22, color: T.green),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Trợ lý DrFamilyOi', style: serif(20, weight: FontWeight.w700)),
                      // Phiên đang mở — mở từ S50, phiên nạp lúc vào app, hay cuộc mới.
                      Text(
                        _chat.sessionTitle ?? 'Cuộc trò chuyện mới',
                        key: const Key('s28-title'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: serif(13, color: T.n700),
                      ),
                    ]),
                  ),
                  _barIcon(
                    key: const Key('s28-history'),
                    icon: PhosphorIconsRegular.clockCounterClockwise,
                    tooltip: 'Lịch sử trò chuyện',
                    badge: _chat.sessionCount,
                    onTap: () => go(context, 's50'),
                  ),
                  const SizedBox(width: 6),
                  _barIcon(
                    key: const Key('s28-new'),
                    icon: PhosphorIconsRegular.notePencil,
                    tooltip: 'Cuộc trò chuyện mới',
                    onTap: _chat.sending ? null : _chat.newSession,
                  ),
                  if (Navigator.of(context).canPop()) ...[
                    const SizedBox(width: 6),
                    _barIcon(
                      key: const Key('s28-close'),
                      icon: PhosphorIconsRegular.x,
                      tooltip: 'Đóng',
                      onTap: () => Navigator.of(context).maybePop(),
                    ),
                  ],
                ]),
              ),
              // DFOI-318 · còn bao nhiêu tin nhắn, khi nào đặt lại.
              Padding(
                padding: const EdgeInsets.fromLTRB(T.pageH, 6, T.pageH, 0),
                child: Align(alignment: Alignment.centerLeft, child: aiQuotaInfo(_chat.quota)),
              ),
              const SizedBox(height: 8),
              const Divider(),
            ]),
          ),
          Expanded(
            child: RefreshIndicator(
              key: refreshKey, onRefresh: refreshPage,
              color: T.green, backgroundColor: T.ground,
              semanticsLabel: 'Làm mới trò chuyện',
              triggerMode: RefreshIndicatorTriggerMode.anywhere,
              child: Stack(children: [
              NotificationListener<Notification>(
                onNotification: _onScroll,
                child: ListenableBuilder(
                  listenable: _chat,
                  builder: (context, _) {
                    final turns = _chat.turns;
                    return ListView(
                      controller: _scroll,
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(T.pageH, 16, T.pageH, 16),
                      children: [
                        // Lời chào cố định, không gửi lên BE.
                        _incoming(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [
                            const Icon(PhosphorIconsRegular.firstAidKit, size: 18, color: T.green),
                            const SizedBox(width: 6),
                            Text('Trợ lý DrFamilyOi', style: serif(14, weight: FontWeight.w600)),
                          ]),
                          const SizedBox(height: 8),
                          Text('Chào bạn! Em có thể giải thích thuốc, kiểm tra tương tác và dị ứng theo hồ sơ của bạn, hoặc soạn lịch nhắc uống thuốc. Bạn cần gì ạ?',
                              style: serif(16, height: 1.5)),
                          const SizedBox(height: 10),
                          // UC-43 · DFOI-57: giải thích các thuốc đang dùng (S27).
                          GestureDetector(
                              key: const Key('s28-explain'),
                              onTap: () => go(context, 's27'),
                              child: Row(mainAxisSize: MainAxisSize.min, children: [
                                Flexible(
                                  child: Text('Giải thích các thuốc bạn đang dùng',
                                      style: serif(15, weight: FontWeight.w600, decoration: TextDecoration.underline)),
                                ),
                                const SizedBox(width: 4),
                                const Icon(PhosphorIconsRegular.arrowRight, size: 16, color: T.green),
                              ])),
                        ])),
                        for (var i = 0; i < turns.length; i++) ...[
                          const SizedBox(height: 11),
                          if (turns[i].reply != null)
                            _answer(turns[i], said: i > 0 ? turns[i - 1].text : '')
                          else
                            _outgoing(turns[i], last: i == turns.length - 1),
                        ],
                        if (_chat.sending) ...[
                          const SizedBox(height: 11),
                          _incoming(Text('Đang tra dữ liệu thuốc…',
                              style: serif(15, color: T.n700, italic: true, height: 1.4))),
                        ],
                      ],
                    );
                  },
                ),
              ),
              // Cuộn lên đọc tin cũ thì có lối về tin mới nhất.
              Positioned(
                left: 0,
                right: 0,
                bottom: 12,
                child: Center(
                  child: IgnorePointer(
                    ignoring: !_farFromEnd,
                    child: AnimatedOpacity(
                      opacity: _farFromEnd ? 1 : 0,
                      duration: const Duration(milliseconds: 180),
                      child: GestureDetector(
                        key: const Key('s28-jump'),
                        onTap: _jumpToEnd,
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(12, 7, 14, 7),
                          decoration: BoxDecoration(
                            color: T.green,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            const Icon(PhosphorIconsRegular.arrowDown, size: 16, color: T.shell),
                            const SizedBox(width: 6),
                            Text('Tin mới nhất', style: serif(14, weight: FontWeight.w600, color: T.shell)),
                          ]),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ])),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(T.pageH, 0, T.pageH, 10),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Divider(),
              const SizedBox(height: 10),
              // Câu hỏi gợi ý: chạm là gửi luôn.
              ListenableBuilder(
                listenable: _chat,
                builder: (context, _) => _chat.sending
                    ? const SizedBox.shrink()
                    : SizedBox(
                        height: 40,
                        child: ListView(scrollDirection: Axis.horizontal, children: [
                          for (final (icon, q) in const [
                            (PhosphorIconsRegular.clockCounterClockwise, 'Quên uống thì uống bù thế nào?'),
                            (PhosphorIconsRegular.warning, 'Tác dụng phụ thường gặp?'),
                            (PhosphorIconsRegular.forkKnife, 'Kiêng ăn gì khi uống thuốc?'),
                          ])
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: ActionChip(
                                avatar: Icon(icon, size: 16, color: T.green),
                                label: Text(q, style: serif(14, weight: FontWeight.w600)),
                                backgroundColor: T.shell,
                                side: const BorderSide(color: T.line),
                                shape: const StadiumBorder(),
                                onPressed: () {
                                  _input.text = q;
                                  _send();
                                },
                              ),
                            ),
                        ]),
                      ),
              ),
              const SizedBox(height: 10),
              ListenableBuilder(
                listenable: Listenable.merge([_chat, _input]),
                builder: (context, _) => Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Expanded(
                    child: TextField(
                      controller: _input,
                      enabled: !_chat.sending,
                      maxLength: 4000, // ChatMessage.MAX_CHARS của BE
                      minLines: 1,
                      maxLines: 4,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      // Từ chối micro vẫn chat bằng chữ được: gõ là tắt lỗi, chỉ bấm mic mới hiện lại.
                      onChanged: (_) {
                        if (_micError != null) setState(() => _micError = null);
                      },
                      style: serif(16),
                      decoration: InputDecoration(
                        hintText: 'Nhập câu hỏi…',
                        hintStyle: serif(16, color: T.n500),
                        counterText: '',
                        isDense: true,
                        filled: true,
                        fillColor: T.ground,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                        // Có chữ thì nút chính thành nút gửi; mic nhỏ ở đây để vẫn nói lại được.
                        suffixIcon: _listening || !_hasText
                            ? null
                            : GestureDetector(
                                key: const Key('s28-mic'),
                                onTap: _toggleMic,
                                child: const Icon(PhosphorIconsRegular.microphone, size: 22, color: T.green),
                              ),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(28), borderSide: const BorderSide(color: T.ground)),
                        enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(28), borderSide: const BorderSide(color: T.ground)),
                        focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(28), borderSide: const BorderSide(color: T.green)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  // Một nút đổi vai: đang nghe → sóng âm (bấm để dừng), có chữ → gửi,
                  // ô trống → mic (AC2). S29 vẫn là prototype.
                  if (_listening)
                    GestureDetector(key: const Key('s28-mic'), onTap: _toggleMic, child: _MicWave(level: _level))
                  else if (_hasText)
                    GestureDetector(
                      key: const Key('s28-send'),
                      onTap: _send,
                      child: Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(color: _chat.sending ? T.n400 : T.green, shape: BoxShape.circle),
                        child: const Icon(PhosphorIconsRegular.arrowUp, size: 22, color: T.shell),
                      ),
                    )
                  else
                    GestureDetector(
                      key: const Key('s28-mic'),
                      onTap: _toggleMic,
                      child: Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(color: _chat.sending ? T.n400 : T.green, shape: BoxShape.circle),
                        child: const Icon(PhosphorIconsRegular.microphone, size: 22, color: T.shell),
                      ),
                    ),
                ]),
              ),
              // Không có dòng này thì bị từ chối quyền micro là im lặng (DFOI-45 AC2).
              if (_listening || _micError != null) ...[
                const SizedBox(height: 8),
                Text(_listening ? 'Đang nghe… nói xong bấm sóng âm để dừng.' : _micError!,
                    style: serif(14, color: _listening ? T.green : T.red, height: 1.4)),
              ],
              const SizedBox(height: 8),
              Text('Trợ lý không thay thế dược sĩ hay bác sĩ.', style: serif(13, color: T.n700)),
            ]),
          ),
        ]),
      ),
      ),
    );
  }
}

/// Nút mic lúc đang nghe: năm vạch sóng âm cao theo độ to giọng thật, quầng
/// sáng nở theo cùng mức. Chỉ vẽ lại khi có mức mới, không chạy ticker riêng,
/// nên im lặng thì vạch nằm yên ở mức thấp nhất.
/// Câu trả lời vừa về, hiện ra dần thay vì cả khối một lúc. BE trả nguyên câu
/// (agent tra thuốc xong mới viết) nên đây là hiệu ứng ở client, không phải
/// stream. Câu dài thì chạy nhanh hơn, tối đa ~4 giây; chạm vào để hiện hết.
class _Typewriter extends StatefulWidget {
  final String text;
  final TextStyle style;
  final VoidCallback onTick;

  /// Hiện hết (chạy xong hoặc chạm).
  final VoidCallback onDone;

  /// Rời màn khi chưa xong — lần sau dựng lại thì hiện cả câu, không gõ lại.
  final VoidCallback onDispose;

  const _Typewriter({
    super.key,
    required this.text,
    required this.style,
    required this.onTick,
    required this.onDone,
    required this.onDispose,
  });

  @override
  State<_Typewriter> createState() => _TypewriterState();
}

class _TypewriterState extends State<_Typewriter> with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: (widget.text.length * 15).clamp(500, 4000)),
    )
      ..addListener(() {
        setState(() {});
        widget.onTick();
      })
      ..addStatusListener((s) {
        if (s == AnimationStatus.completed) widget.onDone();
      })
      ..forward();
  }

  @override
  void dispose() {
    if (!_c.isCompleted) widget.onDispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: () => _c.value = 1,
        behavior: HitTestBehavior.opaque,
        child: Text.rich(aiRichText(widget.text, reveal: _c.value), style: widget.style),
      );
}

class _MicWave extends StatelessWidget {
  const _MicWave({required this.level});
  final ValueListenable<double> level;

  static const _weights = [0.45, 0.75, 1.0, 0.75, 0.45];
  static final _jitter = math.Random();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<double>(
        valueListenable: level,
        builder: (context, v, _) => AnimatedContainer(
          key: const Key('s28-mic-wave'),
          duration: const Duration(milliseconds: 120),
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: T.green,
            shape: BoxShape.circle,
            boxShadow: [BoxShadow(color: T.green.withValues(alpha: 0.25), spreadRadius: v * 8)],
          ),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (final w in _weights)
              AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                curve: Curves.easeOut,
                width: 3,
                height: 4 + 16 * v * w * (0.6 + 0.4 * _jitter.nextDouble()),
                margin: const EdgeInsets.symmetric(horizontal: 1.5),
                decoration: BoxDecoration(color: T.ground, borderRadius: BorderRadius.circular(1.5)),
              ),
          ]),
        ),
      );
}

// 29 · Nói bằng giọng nói (Voice input).
class S29 extends StatelessWidget {
  const S29({super.key});
  @override
  Widget build(BuildContext context) {
    final heights = <double>[26, 44, 68, 104, 82, 50, 92, 60, 104, 74, 40, 30];
    final ramp = [T.greenMid3, T.greenMid2, T.greenMid, T.green];
    return Screen(
      masthead: Masthead(kicker: 'GIỌNG NÓI · UC-43', title: 'Nói với trợ lý', back: true, onBack: () => go(context, 's28')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 20),
          SizedBox(
            height: 110,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                for (var i = 0; i < heights.length; i++)
                  Container(width: 6, height: heights[i], margin: const EdgeInsets.symmetric(horizontal: 4), decoration: BoxDecoration(color: ramp[i % 4], borderRadius: BorderRadius.circular(3))),
              ],
            ),
          ),
          const SizedBox(height: 32),
          Text('"Nhắc tôi uống Metformin lúc 8 giờ tối mỗi ngày"', style: serif(21, weight: FontWeight.w600, height: 1.3)),
          const SizedBox(height: 16),
          Text('Đang nghe… Nói tự nhiên, em sẽ tạo lịch nhắc cho bà.', style: serif(13, color: T.n600, height: 1.45)),
          const SizedBox(height: 40),
          Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            _circle(PhosphorIconsDuotone.x, 52, T.ink, false, () => go(context, 's28')),
            _circle(PhosphorIconsDuotone.stopCircle, 74, T.red, true, () => go(context, 's28')),
            _circle(PhosphorIconsDuotone.keyboard, 52, T.ink, false, () => go(context, 's28')),
          ]),
        ],
      ),
    );
  }

  Widget _circle(dynamic icon, double size, Color color, bool filled, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: filled ? color : null,
            shape: BoxShape.circle,
            border: filled ? null : Border.all(color: color, width: 1),
          ),
          child: PhosphorIcon(icon, size: size * 0.4, color: filled ? T.ground : color),
        ),
      );
}

/// "Lịch mới: Metformin · 08:00, 20:00 · 1 viên · 30 ngày · Sau ăn" — thẻ UC-41 ở S28.
String scheduleSummary(Map<String, dynamic> s) {
  final verb = switch (s['op']) { 'update' => 'Sửa lịch', 'delete' => 'Xoá lịch', _ => 'Lịch mới' };
  final times = s['alarm_times'] is List ? (s['alarm_times'] as List).join(', ') : null;
  return [
    '$verb: ${s['name'] ?? ''}',
    ?times,
    if (s['dosage_per_time'] != null) '${s['dosage_per_time']}',
    if (s['duration_days'] != null) '${s['duration_days']} ngày',
    if (s['meal_timing'] != null) '${s['meal_timing']}',
  ].join(' · ');
}

/// Route args cho S19 từ một lịch tạo mới: đúng các khoá S19 đọc, cộng số lần/ngày.
/// Trợ lý không nói số ngày thì không có khoá: S19 để trống ô cho người dùng nhập (DFOI-280).
Map<String, dynamic> s19Args(Map<String, dynamic> s) => {
      for (final e in s.entries)
        if (e.key != 'op') e.key: e.value,
      if (s['alarm_times'] is List) 'doses_per_day': (s['alarm_times'] as List).length,
      // Sửa số ngày của một thuốc dài hạn: người dùng vừa nói nó có hạn.
      if (s['duration_days'] != null) 'long_term': false,
    };

// 30 · AI tạo lịch nhắc (Agent CRUD, DFOI-46). Mở từ thẻ UC-41 ở S28 với
// {schedule, said, trace}. Tạo và sửa không lưu ở đây: mở S19 điền sẵn (sửa thì trộn
// vào lịch đang có, giữ tên của lịch) và người dùng bấm lưu ở đó — S19 kiểm dị ứng /
// tương tác trước khi lưu. Xoá hỏi lại rồi gọi MedicationTasks như S19.
class S30 extends StatelessWidget {
  /// Chỉ test truyền vào; app dùng MedicationTasks.
  final Future<List<Map<String, dynamic>>> Function()? fetchPlans;
  final Future<void> Function(String planId)? deletePlan;
  const S30({super.key, this.fetchPlans, this.deletePlan});

  Future<void> _openUpdate(BuildContext context, Map<String, dynamic> s) async {
    Map<String, dynamic>? plan;
    try {
      final plans = await (fetchPlans ?? MedicationTasks.fetchMedications)();
      plan = plans.where((p) => p['id'] == s['id']).firstOrNull;
    } catch (_) {
      return toast('Không tải được lịch thuốc. Thử lại sau.', error: true);
    }
    if (!context.mounted) return;
    if (plan == null) return toast('Không tìm thấy lịch này nữa. Mở danh sách thuốc để kiểm tra.', error: true);
    // Tên trợ lý nghe được có thể khác chữ đã lưu ("metformin"): giữ tên của lịch.
    go(context, 's19', {...plan, ...s19Args(s), 'name': plan['name']});
  }

  Future<void> _delete(BuildContext context, Map<String, dynamic> s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Xoá lịch ${s['name'] ?? ''}?'),
        content: const Text('Lịch và chuông nhắc của thuốc này sẽ bị gỡ.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Huỷ')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Xoá')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await (deletePlan ?? MedicationTasks.deleteMedication)('${s['id']}');
    } catch (_) {
      return toast('Chưa xoá được lịch. Thử lại sau.', error: true);
    }
    toast('Đã xoá lịch ${s['name'] ?? ''}.');
    if (context.mounted) go(context, 's18');
  }
  @override
  Widget build(BuildContext context) {
    final arg = ModalRoute.of(context)?.settings.arguments;
    final m = arg is Map ? arg : const {};
    final s = m['schedule'] is Map<String, dynamic> ? m['schedule'] as Map<String, dynamic> : null;
    final said = m['said'] is String ? m['said'] as String : '';
    final trace = m['trace'] is List ? [for (final t in m['trace'] as List) '$t'] : const <String>[];
    final op = s?['op'];
    final times = s?['alarm_times'] is List ? [for (final t in s!['alarm_times'] as List) '$t'] : const <String>[];
    final detail = [
      if (s?['dosage_per_time'] != null) '${s!['dosage_per_time']}',
      if (s?['meal_timing'] != null) '${s!['meal_timing']}'.toLowerCase(),
    ].join(' · ');
    Widget slotCard(String time) {
      final slot = Slot.of(time);
      return Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: T.shell, borderRadius: BorderRadius.circular(20)),
        child: Row(children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: slot.color, width: 2)),
            child: Center(
              child: Container(
                  width: 12, height: 12, decoration: BoxDecoration(color: slot.color, shape: BoxShape.circle)),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Text('Buổi ${slot.label}', style: serif(16, weight: FontWeight.w600)),
                const SizedBox(width: 8),
                Tag(time.length >= 5 ? time.substring(0, 5) : time),
              ]),
              const SizedBox(height: 4),
              Text('${s!['name'] ?? ''}', style: serif(17, weight: FontWeight.w700)),
              if (detail.isNotEmpty) Text(detail, style: serif(14, color: T.n700)),
            ]),
          ),
        ]),
      );
    }

    return Screen(
      masthead: Masthead(
        kicker: '',
        title: 'Lịch thuốc trợ lý soạn',
        back: true,
        onBack: () => back(context),
      ),
      body: s == null
          ? Panel(
              bg: T.shell,
              child: Text('Chưa có lịch nào được soạn. Hãy nhờ trợ lý, ví dụ: "Nhắc tôi uống Metformin lúc 8 giờ tối".',
                  style: serif(16, color: T.n700, height: 1.5)))
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (said.isNotEmpty) ...[
                  ShellCard(
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Icon(PhosphorIconsRegular.quotes, size: 22, color: T.green),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('Bạn đã nói', style: serif(14, weight: FontWeight.w600, color: T.n700)),
                          const SizedBox(height: 4),
                          Text('"$said"', style: serif(16, italic: true, height: 1.5)),
                        ]),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 16),
                ],
                Row(children: [
                  Text(
                      switch (op) { 'update' => 'Sửa lịch', 'delete' => 'Xoá lịch', _ => 'Lịch mới' },
                      style: serif(20, weight: FontWeight.w600, color: op == 'delete' ? T.red : T.ink)),
                  const Spacer(),
                  if (s['duration_days'] != null) Tag('${s['duration_days']} ngày'),
                ]),
                const SizedBox(height: 10),
                if (times.isEmpty)
                  ShellCard(
                    child: Text('${s['name'] ?? ''}${detail.isEmpty ? '' : ' · $detail'}',
                        style: serif(17, weight: FontWeight.w600)),
                  )
                else
                  for (final t in times) slotCard(t),
                const SizedBox(height: 6),
                Panel(
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Icon(PhosphorIconsRegular.info, size: 20, color: T.green),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                          switch (op) {
                            'delete' => 'Lịch chưa bị xoá. Bấm "Xoá lịch này" để gỡ lịch và chuông nhắc.',
                            'update' => 'Lịch chưa thay đổi. Mở form để xem phần trợ lý đã sửa rồi bấm lưu — app sẽ kiểm dị ứng và tương tác trước khi lưu.',
                            _ => 'Lịch chưa được lưu. Mở form để kiểm tra, sửa nếu cần rồi bấm lưu — app sẽ kiểm dị ứng và tương tác trước khi lưu.',
                          },
                          style: serif(15, height: 1.5)),
                    ),
                  ]),
                ),
                if (trace.isNotEmpty) ...[
                  const SectionLabel('Nhật ký trợ lý'),
                  for (final log in trace)
                    Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(log, style: serif(13, color: T.n700, height: 1.5))),
                ],
                const SizedBox(height: 20),
                if (op == 'delete')
                  PrimaryButton('Xoá lịch này', color: T.red, onTap: () => _delete(context, s))
                else
                  PrimaryButton('Mở form để lưu',
                      icon: PhosphorIconsRegular.checkCircle,
                      onTap: () => op == 'update' ? _openUpdate(context, s) : go(context, 's19', s19Args(s))),
                const SizedBox(height: 8),
                SecondaryButton('Bỏ qua', onTap: () => back(context)),
                const SizedBox(height: 12),
                Text('Lịch do trợ lý AI đề xuất, chỉ để tham khảo. Hãy đối chiếu với đơn thuốc của bạn.',
                    textAlign: TextAlign.center, style: serif(13, color: T.n700, height: 1.45)),
              ],
            ),
    );
  }
}

/// Lý do cho phiếu 👎. "Bỏ qua" chỉ đóng; phiếu 👎 đã lưu từ trước.
class _ReasonSheet extends StatefulWidget {
  final AiChatController chat;
  final AiTurn turn;
  const _ReasonSheet({required this.chat, required this.turn});
  @override
  State<_ReasonSheet> createState() => _ReasonSheetState();
}

class _ReasonSheetState extends State<_ReasonSheet> {
  static const _reasons = [
    ('WRONG', 'Sai thông tin'),
    ('IRRELEVANT', 'Không liên quan'),
    ('UNCLEAR', 'Khó hiểu'),
    ('OTHER', 'Khác'),
  ];
  final _note = TextEditingController();
  String? _picked;
  bool _sending = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final nav = Navigator.of(context);
    setState(() => _sending = true);
    try {
      await widget.chat.setReason(widget.turn, _picked!,
          note: _picked == 'OTHER' ? _note.text : null);
      nav.pop();
      toast('Cảm ơn bạn đã góp ý.');
    } catch (_) {
      toast(_voteError, error: true);
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
          T.pageH, 20, T.pageH, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Câu trả lời chưa ổn ở đâu?', style: serif(20, weight: FontWeight.w600)),
          const SizedBox(height: 14),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final (code, label) in _reasons)
              Chip2(label, selected: _picked == code, onTap: () => setState(() => _picked = code)),
          ]),
          if (_picked == 'OTHER') ...[
            const SizedBox(height: 12),
            TextField(
              key: const Key('s28-reason-note'),
              controller: _note,
              maxLength: 500,
              minLines: 1,
              maxLines: 3,
              style: serif(16),
              decoration: InputDecoration(hintText: 'Ghi chú (không bắt buộc)', hintStyle: serif(16, color: T.n500)),
            ),
          ],
          const SizedBox(height: 16),
          Row(children: [
            Expanded(
              child: GestureDetector(
                key: const Key('s28-reason-skip'),
                onTap: () => Navigator.of(context).pop(),
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Center(child: Text('Bỏ qua', style: serif(14.5, color: T.n700))),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: PrimaryButton('Gửi',
                  key: const Key('s28-reason-send'),
                  color: _picked == null || _sending ? T.n300 : T.green,
                  onTap: _picked == null || _sending ? null : _send),
            ),
          ]),
        ]),
      ),
    );
  }
}
