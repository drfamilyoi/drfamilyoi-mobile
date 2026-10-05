// Group G — Trợ lý AI (screens 28–30).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../features/ai/ai_chat_api.dart';
import '../../features/ai/ai_chat_controller.dart';
import '../../features/ai/voice_input.dart';
import '../design.dart';

/// `**đậm**` và gạch đầu dòng `- ` / `* ` của Gemini thành TextSpan. Không phải
/// markdown đầy đủ — đủ cho những gì BE trả.
TextSpan aiRichText(String text) {
  final parts = text.replaceAll(RegExp(r'^[ \t]*[-*] ', multiLine: true), '• ').split('**');
  return TextSpan(children: [
    for (var i = 0; i < parts.length; i++)
      if (parts[i].isNotEmpty)
        TextSpan(text: parts[i], style: i.isOdd ? const TextStyle(fontWeight: FontWeight.w600) : null),
  ]);
}

const _voteError = 'Chưa lưu được đánh giá. Thử lại sau.';

// 28 · Trợ lý AI · chat. Tab: Trợ lý. Nối POST /ai/chat (DFOI-45).
class S28 extends StatefulWidget {
  /// Chỉ test truyền vào; app dùng [aiChat] và [voiceInput].
  final AiChatController? chat;
  final VoiceInput? voice;
  const S28({super.key, this.chat, this.voice});
  @override
  State<S28> createState() => _S28State();
}

class _S28State extends State<S28> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  AiChatController get _chat => widget.chat ?? aiChat;
  VoiceInput get _voice => widget.voice ?? voiceInput;

  bool _listening = false;
  String? _micError;

  /// Chữ đã có trong ô trước khi bấm mic — giọng nói nối tiếp vào sau.
  String _before = '';

  @override
  void initState() {
    super.initState();
    _chat.addListener(_toEnd);
    _chat.load();
  }

  @override
  void dispose() {
    if (_listening) _voice.stop();
    _chat.removeListener(_toEnd);
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _toggleMic() async {
    if (_listening) {
      await _voice.stop();
      if (mounted) setState(() => _listening = false);
      return;
    }
    if (_chat.sending) return;
    _before = _input.text.trim();
    setState(() {
      _listening = true;
      _micError = null;
    });
    final ok = await _voice.start(
      onWords: (words) {
        _input.text = _before.isEmpty ? words : '$_before $words';
        _input.selection = TextSelection.collapsed(offset: _input.text.length);
      },
      onDone: () {
        if (mounted) setState(() => _listening = false);
      },
    );
    if (!ok && mounted) {
      setState(() {
        _listening = false;
        _micError = 'Không dùng được micro. Hãy cho phép DrFamilyOi dùng micro trong Cài đặt của máy.';
      });
    }
  }

  void _toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.animateTo(_scroll.position.maxScrollExtent,
              duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
        }
      });

  void _send() {
    if (_chat.sending || _input.text.trim().isEmpty) return;
    if (_listening) {
      _voice.stop();
      setState(() => _listening = false);
    }
    _chat.send(_input.text);
    _input.clear();
  }

  Widget _incoming(Widget child, {Color? edge}) => Align(
        alignment: Alignment.centerLeft,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 300),
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          decoration: BoxDecoration(
            color: T.surface,
            borderRadius: BorderRadius.circular(2),
            border: edge == null ? null : Border(left: BorderSide(color: edge, width: 3)),
          ),
          child: child,
        ),
      );

  Widget _outgoing(AiTurn t, {required bool last}) => Align(
        alignment: Alignment.centerRight,
        child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Container(
            constraints: const BoxConstraints(maxWidth: 300),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: T.green, borderRadius: BorderRadius.circular(2)),
            child: Text(t.text, style: serif(14, color: T.ground, height: 1.5)),
          ),
          if (t.error != null) ...[
            const SizedBox(height: 6),
            Text(t.error!, textAlign: TextAlign.right, style: serif(12.5, color: T.red, height: 1.4)),
            if (last && _chat.canRetry)
              GestureDetector(
                onTap: _chat.retry,
                child: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('Thử lại', style: serif(13, weight: FontWeight.w600, color: T.green)),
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
        ? (fill ? PhosphorIconsFill.thumbsUp : PhosphorIconsDuotone.thumbsUp)
        : (fill ? PhosphorIconsFill.thumbsDown : PhosphorIconsDuotone.thumbsDown);
    return GestureDetector(
      key: id == null ? null : Key('s28-${up ? 'up' : 'down'}-$id'),
      behavior: HitTestBehavior.opaque,
      onTap: busy ? null : () => _vote(t, up ? 'up' : 'down'),
      child: PhosphorIcon(icon, size: 18, color: color),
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
        backgroundColor: T.ground,
        builder: (_) => _ReasonSheet(chat: _chat, turn: t),
      );

  /// UC-41 · lịch nhắc trợ lý đã soạn (DFOI-46). Chưa lưu gì: S30 → S19 mới lưu.
  Widget _scheduleCard(AiReply r, String said) => Container(
        key: const Key('s28-schedule'),
        decoration: const BoxDecoration(border: Border(left: BorderSide(color: T.green, width: 3))),
        padding: const EdgeInsets.only(left: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          microLabel('TÁC VỤ TRỢ LÝ · UC-41', color: T.green, size: 9.5),
          const SizedBox(height: 6),
          Text(scheduleSummary(r.schedule!), style: serif(14, height: 1.5)),
          const SizedBox(height: 8),
          GestureDetector(
              onTap: () => go(context, 's30', {'schedule': r.schedule, 'said': said, 'trace': r.trace}),
              child: Text('Xem & xác nhận →', style: serif(13.5, weight: FontWeight.w600, color: T.green))),
        ]),
      );

  /// [said] là câu người dùng ngay trước — S30 hiện lại ở "Bạn đã nói".
  Widget _answer(AiTurn t, {String said = ''}) {
    final r = t.reply!;
    final (Color? edge, String? label) = switch (r.risk) {
      'HIGH' => (T.red, 'NGUY CƠ CAO'),
      'CAUTION' => (T.amber, 'CẦN THẬN TRỌNG'),
      _ => (null, null),
    };
    return _incoming(
      edge: edge,
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          microLabel('TRỢ LÝ', color: T.green, size: 9.5),
          if (label != null) ...[
            const SizedBox(width: 8),
            Text(label, style: serif(9.5, weight: FontWeight.w700, color: edge!, spacing: 1.5)),
          ],
        ]),
        const SizedBox(height: 6),
        Text.rich(aiRichText(r.reply), style: serif(14, height: 1.5)),
        if (r.citations.isNotEmpty) ...[
          const SizedBox(height: 8),
          // ponytail: chưa bấm được — S36 chưa nối dữ liệu thật.
          Text('NGUỒN · ${r.citations.map((c) => c.label).join(' · ')}',
              style: serif(11.5, color: T.n600, height: 1.4)),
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
        const InkRule(bottom: 8, color: T.n300),
        // UC-45 · đánh giá câu trả lời của AI (DFOI-223).
        Row(children: [
          Expanded(child: Text('Câu trả lời có hữu ích?', style: serif(11.5, color: T.n600))),
          const SizedBox(width: 8),
          _thumb(t, up: true),
          const SizedBox(width: 14),
          _thumb(t, up: false),
          const SizedBox(width: 14),
          GestureDetector(
            onTap: () {
              Clipboard.setData(ClipboardData(text: r.reply));
              toast('Đã chép câu trả lời.');
            },
            child: PhosphorIcon(PhosphorIconsDuotone.copySimple, size: 18, color: T.n500),
          ),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: T.ground,
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          const Masthead(kicker: 'TRỢ LÝ · UC-43', title: 'Trợ lý DrFamilyOi', trailing: 'GEMINI'),
          // UC-44 · lối vào lịch sử + cuộc mới. Ghim ngoài ListView: hội thoại dài
          // tự cuộn xuống cuối thì nút vẫn còn đó.
          ListenableBuilder(
            listenable: _chat,
            builder: (context, _) => Padding(
              padding: const EdgeInsets.fromLTRB(T.pageH, 14, T.pageH, 0),
              child: Column(children: [
                Row(children: [
                  Expanded(
                    child: GestureDetector(
                      onTap: () => go(context, 's50'),
                      behavior: HitTestBehavior.opaque,
                      child: Row(children: [
                        PhosphorIcon(PhosphorIconsDuotone.clockCounterClockwise, size: 18, color: T.n700),
                        const SizedBox(width: 8),
                        Expanded(
                            child: Text(
                                _chat.sessionCount == 0
                                    ? 'Lịch sử trò chuyện'
                                    : 'Lịch sử trò chuyện · ${_chat.sessionCount} phiên',
                                style: serif(13, color: T.n700))),
                        PhosphorIcon(PhosphorIconsDuotone.caretRight, size: 15, color: T.n500),
                      ]),
                    ),
                  ),
                  const SizedBox(width: 12),
                  GestureDetector(
                    key: const Key('s28-new'),
                    onTap: _chat.sending ? null : _chat.newSession,
                    behavior: HitTestBehavior.opaque,
                    child: Text('+ Mới',
                        style: serif(13, weight: FontWeight.w600, color: _chat.sending ? T.n400 : T.green)),
                  ),
                ]),
                const InkRule(top: 10, bottom: 0, color: T.n300),
              ]),
            ),
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: _chat,
              builder: (context, _) {
                final turns = _chat.turns;
                return ListView(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(T.pageH, 16, T.pageH, 16),
                  children: [
                    // Lời chào cố định, không gửi lên BE.
                    _incoming(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      microLabel('TRỢ LÝ', color: T.green, size: 9.5),
                      const SizedBox(height: 6),
                      Text('Chào bạn! Em có thể giải thích thuốc, kiểm tra tương tác và dị ứng theo hồ sơ của bạn, hoặc soạn lịch nhắc uống thuốc. Bạn cần gì ạ?',
                          style: serif(14, height: 1.5)),
                      const SizedBox(height: 8),
                      // UC-43 · DFOI-57: giải thích các thuốc đang dùng (S27).
                      GestureDetector(
                          key: const Key('s28-explain'),
                          onTap: () => go(context, 's27'),
                          child: Text('Giải thích các thuốc bạn đang dùng →',
                              style: serif(13.5, weight: FontWeight.w600, color: T.green))),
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
                          style: serif(13.5, color: T.n600, italic: true, height: 1.4))),
                    ],
                  ],
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(T.pageH, 0, T.pageH, 10),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const InkRule(bottom: 12),
              ListenableBuilder(
                listenable: _chat,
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
                      style: serif(14),
                      decoration: InputDecoration(
                        hintText: 'Hỏi trợ lý…',
                        hintStyle: serif(14, color: T.n500),
                        counterText: '',
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(2), borderSide: const BorderSide(color: T.n400)),
                        enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(2), borderSide: const BorderSide(color: T.n400)),
                        focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(2), borderSide: const BorderSide(color: T.green)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  GestureDetector(
                    key: const Key('s28-send'),
                    onTap: _send,
                    child: Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(color: _chat.sending ? T.n400 : T.green, shape: BoxShape.circle),
                      child: PhosphorIcon(PhosphorIconsDuotone.paperPlaneRight, size: 20, color: T.ground),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Giọng nói (AC2): bấm để nghe, bấm lại để dừng. S29 vẫn là prototype.
                  GestureDetector(
                    key: const Key('s28-mic'),
                    onTap: _toggleMic,
                    child: Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: _listening ? T.green : null,
                        border: Border.all(color: T.green),
                        shape: BoxShape.circle,
                      ),
                      child: PhosphorIcon(_listening ? PhosphorIconsDuotone.stop : PhosphorIconsDuotone.microphone,
                          size: 20, color: _listening ? T.ground : T.green),
                    ),
                  ),
                ]),
              ),
              if (_listening || _micError != null) ...[
                const SizedBox(height: 8),
                Text(_listening ? 'Đang nghe… nói xong bấm lại nút mic.' : _micError!,
                    style: serif(12.5, color: _listening ? T.green : T.red, height: 1.4)),
              ],
              const SizedBox(height: 8),
              Text('Trợ lý không thay thế dược sĩ hay bác sĩ.', style: serif(11.5, color: T.n600)),
            ]),
          ),
        ]),
      ),
    );
  }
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
Map<String, dynamic> s19Args(Map<String, dynamic> s) => {
      for (final e in s.entries)
        if (e.key != 'op') e.key: e.value,
      if (s['alarm_times'] is List) 'doses_per_day': (s['alarm_times'] as List).length,
    };

// 30 · AI tạo lịch nhắc (Agent CRUD, DFOI-46). Mở từ thẻ UC-41 ở S28 với
// {schedule, said, trace}. Màn này không lưu gì: lịch mới mở S19 điền sẵn và người
// dùng bấm lưu ở đó; sửa và xoá làm trong danh sách thuốc (S18). Câu "app sẽ kiểm dị
// ứng" chỉ thêm lại khi S19 thật gọi checkBeforeSaving (sau khi nhánh dfoi-41 vào dev).
class S30 extends StatelessWidget {
  const S30({super.key});
  @override
  Widget build(BuildContext context) {
    final arg = ModalRoute.of(context)?.settings.arguments;
    final m = arg is Map ? arg : const {};
    final s = m['schedule'] is Map<String, dynamic> ? m['schedule'] as Map<String, dynamic> : null;
    final said = m['said'] is String ? m['said'] as String : '';
    final trace = m['trace'] is List ? [for (final t in m['trace'] as List) '$t'] : const <String>[];
    Widget field(String k, String v, {Color color = T.ink}) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300, width: 1))),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text(k, style: serif(13, color: T.n700)),
            const SizedBox(width: 12),
            Flexible(child: Text(v, textAlign: TextAlign.right, style: serif(14, weight: FontWeight.w600, color: color))),
          ]),
        );
    final op = s?['op'];
    return Screen(
      masthead: Masthead(kicker: 'TRỢ LÝ · UC-41', title: 'AI tạo lịch nhắc', back: true, onBack: () => back(context)),
      body: s == null
          ? Text('Chưa có lịch nào được soạn. Hãy nhờ trợ lý, ví dụ: "Nhắc tôi uống Metformin lúc 8 giờ tối".',
              style: serif(14, color: T.n700, height: 1.5))
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (said.isNotEmpty) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    color: T.surface,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      microLabel('BẠN ĐÃ NÓI', color: T.n600, size: 9.5),
                      const SizedBox(height: 6),
                      Text('"$said"', style: serif(14.5, italic: true, height: 1.5)),
                    ]),
                  ),
                  const SizedBox(height: 20),
                ],
                Container(
                  decoration: BoxDecoration(border: Border.all(color: T.ink, width: 1)),
                  child: Column(children: [
                    Container(
                        width: double.infinity,
                        color: T.green,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        child: microLabel('AI ĐÃ TRÍCH XUẤT', color: T.ground, size: 9.5)),
                    field('Hành động', switch (op) { 'update' => 'Sửa lịch', 'delete' => 'Xoá lịch', _ => 'Tạo lịch mới' },
                        color: op == 'delete' ? T.red : T.green),
                    field('Thuốc', '${s['name'] ?? ''}'),
                    if (s['form'] != null) field('Dạng', '${s['form']}'),
                    if (s['dosage_per_time'] != null) field('Liều', '${s['dosage_per_time']}'),
                    if (s['alarm_times'] is List) field('Giờ', (s['alarm_times'] as List).join(', ')),
                    if (s['duration_days'] != null) field('Số ngày', '${s['duration_days']}'),
                    if (s['meal_timing'] != null) field('Bữa ăn', '${s['meal_timing']}'),
                  ]),
                ),
                const SizedBox(height: 16),
                Panel(
                  bg: T.greenTint,
                  border: T.green,
                  child: Text(
                      op == 'create'
                          ? 'Lịch chưa được lưu. Mở form để kiểm tra, sửa nếu cần rồi bấm lưu.'
                          : 'Lịch chưa thay đổi. Mở danh sách thuốc, chọn lịch ${s['name'] ?? ''} để ${op == 'delete' ? 'xoá' : 'sửa'}.',
                      style: serif(13, color: T.n800, height: 1.5)),
                ),
                if (trace.isNotEmpty) ...[
                  const SectionLabel('NHẬT KÝ AGENT'),
                  for (final log in trace)
                    Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(log, style: serif(10.5, color: T.n700, height: 1.5))),
                ],
                const SizedBox(height: 20),
                if (op == 'create')
                  PrimaryButton('Mở form để lưu', onTap: () => go(context, 's19', s19Args(s)))
                else
                  PrimaryButton('Mở danh sách thuốc', onTap: () => go(context, 's18')),
                const SizedBox(height: 6),
                GhostButton('Bỏ qua', onTap: () => back(context)),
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
          Text('Câu trả lời chưa ổn ở đâu?', style: serif(16, weight: FontWeight.w600)),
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
              style: serif(14),
              decoration: InputDecoration(hintText: 'Ghi chú (không bắt buộc)', hintStyle: serif(14, color: T.n500)),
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
