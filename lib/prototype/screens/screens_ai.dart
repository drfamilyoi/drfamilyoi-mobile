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
      scrollable: true,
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
  final _composerFocus = FocusNode();
  final _scroll = ScrollController();
  AiChatController get _chat => widget.chat ?? aiChat;
  VoiceInput get _voice => widget.voice ?? voiceInput;

  bool _listening = false;
  bool _startingMic = false;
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
    _composerFocus.dispose();
    _scroll.dispose();
    _level.dispose();
    super.dispose();
  }

  Future<void> _toggleMic() async {
    if (_listening) {
      if (_startingMic) _session++;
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
      _startingMic = true;
      _micError = null;
    });
    final ok = await _voice.start(
      onWords: (words) {
        if (!mounted || session != _session) return;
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
    if (!mounted || session != _session) return;
    _startingMic = false;
    if (!ok) {
      setState(() {
        _listening = false;
        _micError = 'Không dùng được micro. Kiểm tra quyền micro và nhận dạng giọng nói trong Cài đặt.';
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

  Widget _incoming(Widget child) => Align(
        alignment: Alignment.centerLeft,
        child: Container(
          width: double.infinity,
          constraints: const BoxConstraints(maxWidth: 640),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: T.shell.withValues(alpha: .92),
            borderRadius: BorderRadius.circular(T.cardRadius),
            border: Border.all(color: T.n200),
          ),
          child: child,
        ),
      );

  Widget _emptyConversation(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 32),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text('Bạn muốn hỏi gì về thuốc?',
                style: serif(T.titleSize, weight: FontWeight.w600, height: 1.25))),
            const SizedBox(width: 12),
            const ClinicalIllustration(ClinicalArt.assistant, size: 56),
          ]),
          const SizedBox(height: 20),
          ShellCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: Column(children: [
          HairlineRow(
            leading: const ClinicalGlyph(PhosphorIconsRegular.pill),
            key: const Key('s28-explain'),
            title: 'Giải thích các thuốc đang dùng',
            chevron: true,
            onTap: () => go(context, 's27'),
          ),
          HairlineRow(
            leading: const ClinicalGlyph(PhosphorIconsRegular.chatCircleText, tint: T.infoTint, ink: T.infoInk),
            title: 'Thuốc này có tác dụng phụ gì?',
            trailing: const Icon(PhosphorIconsRegular.arrowUpLeft, size: 18, color: T.n700),
            divider: false,
            onTap: () {
              const question = 'Thuốc này có tác dụng phụ gì?';
              _input.value = const TextEditingValue(
                text: question,
                selection: TextSelection.collapsed(offset: question.length),
              );
              _composerFocus.requestFocus();
            },
          ),
            ]),
          ),
        ]),
      );

  Widget _outgoing(AiTurn t, {required bool last}) => Align(
        alignment: Alignment.centerRight,
        child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Container(
            constraints: const BoxConstraints(maxWidth: 300),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: const BoxDecoration(
              color: T.emerald,
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(T.cardRadius),
                topRight: Radius.circular(T.cardRadius),
                bottomLeft: Radius.circular(T.cardRadius),
                bottomRight: Radius.circular(6),
              ),
            ),
            child: Text(t.text, style: serif(T.bodySize, color: T.shell, height: 1.5)),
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
    final color = busy ? T.n300 : mine ? (up ? T.greenHover : T.infoInk) : T.n500;
    final fill = mine && !busy;
    final icon = up
        ? (fill ? PhosphorIconsFill.thumbsUp : PhosphorIconsRegular.thumbsUp)
        : (fill ? PhosphorIconsFill.thumbsDown : PhosphorIconsRegular.thumbsDown);
    return IconButton(
      key: id == null ? null : Key('s28-${up ? 'up' : 'down'}-$id'),
      tooltip: up ? 'Hữu ích' : 'Chưa hữu ích',
      onPressed: busy ? null : () => _vote(t, up ? 'up' : 'down'),
      icon: Icon(icon, size: 19, color: color),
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
        decoration: BoxDecoration(color: T.shell, borderRadius: BorderRadius.circular(T.cardRadius)),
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
    final risk = switch (r.risk) {
      'HIGH' => (label: 'Nguy cơ cao', icon: PhosphorIconsRegular.warningCircle, tint: T.redTint, ink: T.redDeep),
      'CAUTION' => (label: 'Cần thận trọng', icon: PhosphorIconsRegular.warning, tint: T.amberTint, ink: T.amber),
      _ => null,
    };
    return _incoming(
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (risk != null) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(color: risk.tint, borderRadius: BorderRadius.circular(T.smallRadius)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(risk.icon, size: 16, color: risk.ink),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(risk.label, style: serif(13, color: risk.ink, weight: FontWeight.w700, height: 1.35)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
        if (typing)
          _Typewriter(
            key: ObjectKey(r),
            text: r.reply,
            style: serif(T.bodySize, height: 1.55),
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
          Text.rich(aiRichText(r.reply), style: serif(T.bodySize, height: 1.55)),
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
        Wrap(children: [
          _thumb(t, up: true),
          _thumb(t, up: false),
          IconButton(
            tooltip: 'Chép câu trả lời',
            onPressed: () {
              Clipboard.setData(ClipboardData(text: r.reply));
              toast('Đã chép câu trả lời.');
            },
            icon: const Icon(PhosphorIconsRegular.copySimple, size: 19, color: T.n700),
          ),
        ]),
        ],
      ]),
    );
  }

  Future<void> _showQuota(AiQuota quota) => showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          scrollable: true,
          title: const Text('Hạn mức trò chuyện'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final line in aiQuotaLines(quota))
                Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(line)),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('Đóng')),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    return PageRefreshGesture(
      scrollController: _scroll,
      builder: (refreshKey, controller) => Scaffold(
      backgroundColor: T.shell,
      body: ClinicalBackdrop(
        child: SafeArea(
        bottom: true,
        child: Column(children: [
          // UC-44 · lối vào lịch sử + cuộc mới, ghim trên title bar: hội thoại dài
          // tự cuộn xuống cuối thì nút vẫn còn đó.
          ListenableBuilder(
            listenable: _chat,
            builder: (context, _) => Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(T.pageH, 12, T.pageH, 0),
                child: Row(children: [
                  if (Navigator.of(context).canPop() || ModalRoute.of(context)?.settings.name == 's28') ...[
                    IconButton(
                      key: const Key('s28-close'),
                      icon: const Icon(PhosphorIconsRegular.caretLeft, size: 22),
                      tooltip: 'Quay lại',
                      onPressed: () {
                        final navigator = Navigator.of(context);
                        if (navigator.canPop()) {
                          navigator.maybePop();
                        } else {
                          goRoot(context, 's14');
                        }
                      },
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Trợ lý', style: serif(18, weight: FontWeight.w600)),
                      // Phiên đang mở — mở từ S50, phiên nạp lúc vào app, hay cuộc mới.
                      if (_chat.sessionTitle != null) Text(
                        _chat.sessionTitle ?? '',
                        key: const Key('s28-title'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: serif(13, color: T.n700),
                      ),
                    ]),
                  ),
                  IconButton(
                    key: const Key('s28-history'),
                    icon: const Icon(PhosphorIconsRegular.clockCounterClockwise, size: 22),
                    tooltip: 'Lịch sử trò chuyện',
                    onPressed: () {
                      if (_listening) _toggleMic();
                      _composerFocus.unfocus();
                      go(context, 's50', 'fromAssistant');
                    },
                  ),
                  if (_chat.quota case final quota? when aiQuotaLines(quota).isNotEmpty)
                    IconButton(
                      tooltip: 'Hạn mức trò chuyện',
                      icon: const Icon(PhosphorIconsRegular.info, size: 20),
                      onPressed: () => _showQuota(quota),
                    ),
                  IconButton(
                    key: const Key('s28-new'),
                    icon: const Icon(PhosphorIconsRegular.notePencil, size: 22),
                    tooltip: 'Cuộc trò chuyện mới',
                    onPressed: _chat.sending ? null : _chat.newSession,
                  ),
                ]),
              ),
              const SizedBox(height: 6),
              const Divider(height: 1),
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
                        if (turns.isEmpty && !_chat.sending) _emptyConversation(context),
                        for (var i = 0; i < turns.length; i++) ...[
                          const SizedBox(height: 11),
                          if (turns[i].reply != null)
                            _answer(turns[i], said: i > 0 ? turns[i - 1].text : '')
                          else
                            _outgoing(turns[i], last: i == turns.length - 1),
                        ],
                        if (_chat.sending) ...[
                          const SizedBox(height: 11),
                          _incoming(Text(_chat.rerouting ? AiChatApi.rerouting : 'Đang tra dữ liệu thuốc…',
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
              ListenableBuilder(
                listenable: Listenable.merge([_chat, _input]),
                builder: (context, _) => Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: T.shell,
                    border: Border.all(color: T.line),
                    borderRadius: BorderRadius.circular(T.cardRadius),
                  ),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Expanded(
                    child: TextField(
                      controller: _input,
                      focusNode: _composerFocus,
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
                        hintText: 'Nhập câu hỏi của bạn',
                        hintStyle: serif(16, color: T.n700),
                        counterText: '',
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                        // Có chữ thì nút chính thành nút gửi; mic nhỏ ở đây để vẫn nói lại được.
                        suffixIcon: _listening || !_hasText
                            ? null
                            : IconButton(
                                key: const Key('s28-mic'),
                                tooltip: 'Nhập bằng giọng nói',
                                onPressed: _chat.sending ? null : _toggleMic,
                                icon: const Icon(PhosphorIconsRegular.microphone, size: 22, color: T.green),
                              ),
                        border: InputBorder.none,
                      ),
                    ),
                  ),
                  if (_listening)
                    Tooltip(
                      message: 'Dừng nghe',
                      child: GestureDetector(
                        key: const Key('s28-mic'),
                        onTap: _toggleMic,
                        child: _MicWave(level: _level),
                      ),
                    )
                  else if (_hasText)
                    IconButton.filled(
                      key: const Key('s28-send'),
                      tooltip: 'Gửi câu hỏi',
                      style: IconButton.styleFrom(backgroundColor: T.green, foregroundColor: T.shell),
                      onPressed: _chat.sending ? null : _send,
                      icon: const Icon(PhosphorIconsRegular.arrowUp, size: 22),
                    )
                  else
                    IconButton(
                      key: const Key('s28-mic'),
                      tooltip: 'Nhập bằng giọng nói',
                      onPressed: _chat.sending ? null : _toggleMic,
                      icon: const Icon(PhosphorIconsRegular.microphone, size: 22, color: T.green),
                    ),
                  ]),
                ),
              ),
              // Không có dòng này thì bị từ chối quyền micro là im lặng (DFOI-45 AC2).
              if (_listening || _micError != null) ...[
                const SizedBox(height: 8),
                Text(_listening ? 'Đang nghe… nói xong bấm sóng âm để dừng.' : _micError!,
                    style: serif(14, color: _listening ? T.tealInk : T.amber, height: 1.4)),
              ],
              const SizedBox(height: 8),
              Text('Trợ lý không thay thế dược sĩ hay bác sĩ.', style: serif(13, color: T.n700)),
            ]),
          ),
        ]),
        ),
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
    final ok = await showClinicalConfirmation(
      context,
      ClinicalConfirmation(
        title: 'Xoá lịch ${s['name'] ?? ''}?',
        message: 'Lịch uống và chuông nhắc của thuốc này sẽ bị gỡ.',
        confirmLabel: 'Xoá',
        cancelLabel: 'Huỷ',
        destructive: true,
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
        decoration: BoxDecoration(color: T.shell, borderRadius: BorderRadius.circular(T.cardRadius)),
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
          ClinicalSpotlight(
            tint: T.infoTint,
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
            child: Row(children: [
              Expanded(child: Text('Câu trả lời chưa ổn ở đâu?',
                  style: serif(20, weight: FontWeight.w600, height: 1.3))),
              Image.asset('assets/images/medication_still_life.png',
                  width: 74, height: 68, fit: BoxFit.contain, excludeFromSemantics: true),
            ]),
          ),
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
