// Group M — màn hình bổ sung theo danh sách use case (40, 49–53).
// ponytail: một file cho các UC còn thiếu; tách theo nhóm khi file này quá 600 dòng.
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../features/rx/medication_tasks.dart';
import '../design.dart';
import '../../screens/consultation/booking_views.dart';
import '../../features/ai/ai_chat_controller.dart';
import '../../features/ai/ai_chat_store.dart' show AiChatSession;
import '../../features/auth/auth_service.dart' show authErrorText;
import '../../features/profile/profile_service.dart' show profileLive, initials;
import '../../features/family/family_service.dart';
import '../../data/models/users_model.dart';
import '../../data/models/family_invites_model.dart';
import '../../data/models/family_relationships_model.dart';

// 40 · Chỉ số sức khỏe (Track Vitals · UC-30).
class S40 extends StatefulWidget {
  const S40({super.key});
  @override
  State<S40> createState() => _S40State();
}

class _S40State extends State<S40> {
  int metric = 0; // 0 huyết áp, 1 đường huyết

  // (nhãn cột, giá trị 0..1 để vẽ cột, text hiển thị, ngoài ngưỡng?)
  static const _bp = [
    ('T2', 0.52, '128/82', false),
    ('T3', 0.58, '134/86', false),
    ('T4', 0.49, '125/80', false),
    ('T5', 0.86, '158/95', true),
    ('T6', 0.63, '138/88', false),
    ('T7', 0.55, '130/84', false),
    ('CN', 0.60, '136/85', false),
  ];
  static const _bg = [
    ('T2', 0.44, '5.6', false),
    ('T3', 0.51, '6.2', false),
    ('T4', 0.78, '8.9', true),
    ('T5', 0.58, '6.8', false),
    ('T6', 0.47, '5.9', false),
    ('T7', 0.53, '6.4', false),
    ('CN', 0.50, '6.1', false),
  ];

  @override
  Widget build(BuildContext context) {
    final data = metric == 0 ? _bp : _bg;
    final unit = metric == 0 ? 'mmHg' : 'mmol/L';
    return Screen(
      masthead: Masthead(
          kicker: 'CHỈ SỐ · UC-30', title: 'Chỉ số sức khỏe', back: true, onBack: () => go(context, 's07')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Segmented(const ['Huyết áp', 'Đường huyết'], selected: metric, onTap: (i) => setState(() => metric = i)),
          const SectionLabel('7 NGÀY GẦN NHẤT'),
          const InkRule(bottom: 14),
          SizedBox(
            height: 168,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final (label, v, text, hot) in data)
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Text(text,
                            style: serif(10, weight: FontWeight.w600, color: hot ? T.red : T.n600)),
                        const SizedBox(height: 5),
                        Container(
                          height: 108 * v,
                          margin: const EdgeInsets.symmetric(horizontal: 4),
                          decoration: BoxDecoration(
                            color: hot ? T.red : T.greenMid,
                            border: Border.all(color: hot ? T.redDeep : T.green, width: 1),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(label, style: serif(11, color: T.n700)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const InkRule(top: 12, bottom: 12),
          Row(children: [
            Text('Đơn vị · $unit', style: serif(12, color: T.n600)),
            const Spacer(),
            const Tag('1 lần vượt ngưỡng', bg: T.redTint, fg: T.red),
          ]),
          const SizedBox(height: 16),
          Panel(
            bg: T.redTint,
            border: T.red,
            child: Row(children: [
              PhosphorIcon(PhosphorIconsDuotone.warning, size: 20, color: T.red),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                    metric == 0
                        ? 'Ngày 05/08 huyết áp 158/95 — cao hơn ngưỡng 140/90. Nên hỏi dược sĩ.'
                        : 'Ngày 04/08 đường huyết 8.9 — cao hơn ngưỡng 7.0 sau ăn 2 giờ.',
                    style: serif(12.5, color: T.redDeep, height: 1.45)),
              ),
            ]),
          ),
          const SectionLabel('GHI CHỈ SỐ MỚI'),
          if (metric == 0)
            Row(children: [
              const Expanded(child: UnderlineField('Tâm thu', '130', focused: true)),
              const SizedBox(width: 16),
              const Expanded(child: UnderlineField('Tâm trương', '84')),
            ])
          else
            const UnderlineField('Đường huyết', '6.1', focused: true),
          const SizedBox(height: 20),
          UnderlineField('Thời điểm', 'Hôm nay · 07:15',
              suffix: PhosphorIcon(PhosphorIconsDuotone.clock, size: 20, color: T.n500)),
          const SizedBox(height: 24),
          PrimaryButton('Lưu chỉ số', onTap: () => go(context, 's07')),
          const SizedBox(height: 10),
          GhostButton('Gặp dược sĩ về chỉ số này', onTap: () => go(context, 's31')),
        ],
      ),
    );
  }
}

// 49 · Nhật ký uống thuốc (View Medication Log · UC-36).
class S49 extends StatefulWidget {
  const S49({super.key});
  @override
  State<S49> createState() => _S49State();
}

class _S49State extends State<S49> {
  int range = 0;
  List<Map<String, dynamic>> _log = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!_loading) setState(() => _loading = true);
    try {
      final data = await MedicationTasks.fetchDoseLog(days: const [7, 30, null][range]);
      if (mounted) setState(() { _log = data; _loading = false; });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  static DoseOutcome _outcomeOf(Map<String, dynamic> d) =>
      d['outcome'] as DoseOutcome? ?? DoseOutcome.upcoming;

  @override
  Widget build(BuildContext context) {
    int count(DoseOutcome o) => _log.where((d) => _outcomeOf(d) == o).length;
    final onTime = count(DoseOutcome.onTime);
    final late = count(DoseOutcome.late);
    // Bỏ qua (SKIPPED) cũng là một liều không uống.
    final missed = count(DoseOutcome.missed) + count(DoseOutcome.skipped);
    // Liều chưa tới hạn không tính: sáng nay chưa tới cữ tối thì tỉ lệ không được tụt.
    final total = onTime + late + missed;
    // Tuân thủ = đã uống (đúng giờ hoặc trễ) / số liều đã tới hạn.
    final adherence = total > 0 ? (((onTime + late) / total) * 100).round() : 0;
    String share(int v) => total == 0 ? '—' : '${(v * 100 / total).round()}% tổng liều';

    Widget entry(Map<String, dynamic> d, bool last) {
      final outcome = _outcomeOf(d);
      final (label, bg, fg) = switch (outcome) {
        DoseOutcome.onTime => ('Đúng giờ', T.greenTint, T.green),
        DoseOutcome.late => ('Trễ', T.amberTint, T.amber),
        DoseOutcome.missed => ('Bỏ liều', T.redTint, T.red),
        DoseOutcome.skipped => ('Bỏ qua', T.redTint, T.red),
        DoseOutcome.upcoming => ('Chưa tới giờ', T.n200, T.n700),
      };
      final drugName = (d['medications'] as Map?)?['name'] ?? '';
      final scheduledAt = d['scheduled_at'] as String? ?? '';
      // 🐴 ponytail: parse just the date/time portions we need
      final day = scheduledAt.length >= 10 ? scheduledAt.substring(5, 10).split('-').reversed.join('/') : '';
      final time = scheduledAt.length >= 16 ? scheduledAt.substring(11, 16) : '';
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(border: last ? null : const Border(bottom: BorderSide(color: T.n200))),
        child: Row(children: [
          Container(
            width: 52,
            padding: const EdgeInsets.symmetric(vertical: 6),
            decoration: BoxDecoration(color: T.ground, borderRadius: BorderRadius.circular(12)),
            child: Column(children: [
              Text(day, style: serif(14, weight: FontWeight.w700)),
              if (time.isNotEmpty) Text(time, style: serif(12, color: T.n700)),
            ]),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text('$drugName', style: serif(16, weight: FontWeight.w600))),
          const SizedBox(width: 8),
          Tag(label, bg: bg, fg: fg),
        ]),
      );
    }

    Widget tile(String label, int value, Color fg, Color bg) => Expanded(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(width: 8, height: 8, decoration: BoxDecoration(color: fg, shape: BoxShape.circle)),
                const SizedBox(width: 6),
                Text(label, style: serif(13, weight: FontWeight.w600, color: fg)),
              ]),
              const SizedBox(height: 4),
              Text('$value', style: serif(24, weight: FontWeight.w700, color: fg, height: 1.1)),
              Text(share(value), style: serif(12, color: fg)),
            ]),
          ),
        );

    return Screen(
      masthead: Masthead(kicker: '', title: 'Lịch sử tuân thủ', back: true, onBack: () => back(context)),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Segmented(const ['7 ngày', '30 ngày', 'Tất cả'], selected: range, onTap: (i) {
            if (i == range) return;
            setState(() => range = i);
            _load();
          }),
          const SizedBox(height: 16),
          ShellCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                SizedBox(
                  width: 96,
                  height: 96,
                  child: Stack(alignment: Alignment.center, children: [
                    SizedBox.expand(
                      child: CircularProgressIndicator(
                        value: total == 0 ? 0 : adherence / 100,
                        strokeWidth: 8,
                        color: adherence < 80 ? T.red : T.green,
                        backgroundColor: T.n200,
                      ),
                    ),
                    Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(total == 0 ? '—' : '$adherence%', style: serif(24, weight: FontWeight.w700)),
                      Text('đã uống', style: serif(12, color: T.n700)),
                    ]),
                  ]),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(
                        total == 0
                            ? 'Chưa có liều nào tới hạn'
                            : adherence >= 90
                                ? 'Uống thuốc rất đều'
                                : adherence >= 80
                                    ? 'Khá đều, cố thêm chút nữa'
                                    : 'Hay quên liều, cần nhắc thêm',
                        style: serif(17, weight: FontWeight.w600, height: 1.3)),
                    const SizedBox(height: 4),
                    Text('$total liều đã tới hạn trong kỳ này', style: serif(14, color: T.n700)),
                  ]),
                ),
              ]),
              const SizedBox(height: 16),
              Row(children: [
                tile('Đúng giờ', onTime, T.green, T.greenTint),
                const SizedBox(width: 8),
                tile('Trễ', late, T.amber, T.amberTint),
                const SizedBox(width: 8),
                tile('Bỏ liều', missed, T.red, T.redTint),
              ]),
            ]),
          ),
          const SectionLabel('Lịch sử liều'),
          if (_loading)
            const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()))
          else if (_log.isEmpty)
            Panel(bg: T.shell, child: Text('Chưa có lịch sử uống thuốc.', style: serif(16, color: T.n700)))
          else
            ShellCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Column(children: [
                for (final (i, d) in _log.indexed) entry(d, i == _log.length - 1),
              ]),
            ),
          const SizedBox(height: 20),
          PrimaryButton('Xuất báo cáo PDF', icon: PhosphorIconsRegular.filePdf, onTap: () => go(context, 's09')),
        ],
      ),
    );
  }
}

// 50 · Lịch sử trò chuyện AI (View AI Chat History · UC-44).
class S50 extends StatefulWidget {
  /// Chỉ test truyền vào; app dùng [aiChat].
  final AiChatController? chat;
  const S50({super.key, this.chat});
  @override
  State<S50> createState() => _S50State();
}

class _S50State extends State<S50> {
  AiChatController get _chat => widget.chat ?? aiChat;
  /// null = đang tải. Xoá thì bớt tại chỗ, không tải lại — khỏi nháy vòng quay.
  List<AiChatSession>? _list;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  void _reload() {
    setState(() {
      _list = null;
      _failed = false;
    });
    _fetch();
  }

  Future<void> _fetch() async {
    try {
      final all = await _chat.sessions();
      if (mounted) setState(() => _list = all);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<bool> _confirm(String question) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(question, style: serif(18, weight: FontWeight.w700)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text('Huỷ', style: serif(15, color: T.n600))),
          TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text('Xoá', style: serif(15, color: T.red, weight: FontWeight.w700))),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _open(AiChatSession s) async {
    if (s.id == _chat.sessionId) {
      goRoot(context, 's28'); // đang mở rồi, khỏi nạp lại
      return;
    }
    if (await _chat.open(s.id, title: s.title)) {
      if (mounted) goRoot(context, 's28');
    } else {
      toast('Không mở được cuộc trò chuyện. Thử lại sau.', error: true);
    }
  }

  Future<bool> _delete(String id) async {
    if (!await _confirm('Xoá cuộc trò chuyện này?')) return false;
    try {
      await _chat.deleteSession(id);
      return true; // onDismissed bớt dòng khỏi _list
    } catch (_) {
      toast('Không xoá được. Thử lại sau.', error: true);
      return false;
    }
  }

  Future<void> _deleteAll() async {
    if (!await _confirm('Xoá toàn bộ lịch sử trò chuyện?')) return;
    try {
      await _chat.deleteAll();
      if (mounted) setState(() => _list = []);
    } catch (_) {
      toast('Không xoá được. Thử lại sau.', error: true);
    }
  }

  static String _two(int n) => n.toString().padLeft(2, '0');

  Widget _row(AiChatSession s) {
    final d = s.updatedAt;
    final current = s.id == _chat.sessionId;
    return Dismissible(
      key: Key('s50-${s.id}'),
      direction: DismissDirection.endToStart,
      confirmDismiss: (_) => _delete(s.id),
      onDismissed: (_) => setState(() => _list?.removeWhere((x) => x.id == s.id)),
      background: Container(
        color: T.red,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 16),
        child: PhosphorIcon(PhosphorIconsDuotone.trash, size: 20, color: T.ground),
      ),
      child: GestureDetector(
        onTap: () => _open(s),
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: EdgeInsets.fromLTRB(current ? 10 : 0, 13, 0, 13),
          decoration: BoxDecoration(
            color: T.ground,
            border: Border(
              left: current ? const BorderSide(color: T.green, width: 3) : BorderSide.none,
              bottom: const BorderSide(color: T.n300, width: 1),
            ),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (current) ...[
              microLabel('ĐANG MỞ', color: T.green, size: 9.5),
              const SizedBox(height: 4),
            ],
            Row(children: [
              Expanded(
                  child: Text(s.title,
                      style: serif(15.5, weight: FontWeight.w600, height: 1.25, color: current ? T.green : T.ink))),
              const SizedBox(width: 8),
              Text('${s.messageCount} tin', style: serif(11.5, color: T.n600)),
            ]),
            const SizedBox(height: 3),
            Text('${_two(d.day)}/${_two(d.month)} · ${_two(d.hour)}:${_two(d.minute)}',
                style: serif(11.5, color: T.n600)),
            if (s.preview != null) ...[
              const SizedBox(height: 6),
              Text(s.preview!,
                  style: serif(12.5, color: T.n800, height: 1.45), maxLines: 2, overflow: TextOverflow.ellipsis),
            ],
          ]),
        ),
      ),
    );
  }

  List<Widget> _groups(List<AiChatSession> all) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final weekAgo = now.subtract(const Duration(days: 7));
    bool isToday(DateTime d) => DateTime(d.year, d.month, d.day) == today;
    final groups = <(String, List<AiChatSession>)>[
      ('HÔM NAY', [for (final s in all) if (isToday(s.updatedAt)) s]),
      ('TUẦN NÀY', [for (final s in all) if (!isToday(s.updatedAt) && s.updatedAt.isAfter(weekAgo)) s]),
      ('CŨ HƠN', [for (final s in all) if (!isToday(s.updatedAt) && !s.updatedAt.isAfter(weekAgo)) s]),
    ];
    return [
      for (final g in groups)
        if (g.$2.isNotEmpty) ...[
          SectionLabel(g.$1),
          const InkRule(bottom: 4),
          for (final s in g.$2) _row(s),
        ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Screen(
      masthead: Masthead(
          kicker: 'TRỢ LÝ · UC-44', title: 'Lịch sử trò chuyện', back: true,
          // Mở từ "Tôi" hay nút nổi thì lùi về đó; chỉ khi là màn gốc mới mở sheet Trợ lý.
          onBack: () => Navigator.of(context).canPop() ? back(context) : goRoot(context, 's28')),
      body: Builder(
        builder: (context) {
          if (_failed) {
            return Padding(
              padding: const EdgeInsets.only(top: 24),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Không tải được lịch sử trò chuyện.', style: serif(13.5, color: T.red, height: 1.4)),
                GestureDetector(
                  onTap: _reload,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text('Thử lại', style: serif(13, weight: FontWeight.w600, color: T.green)),
                  ),
                ),
              ]),
            );
          }
          final all = _list;
          if (all == null) {
            return const Padding(
              padding: EdgeInsets.only(top: 40),
              child: Center(child: CircularProgressIndicator(color: T.green, strokeWidth: 2)),
            );
          }
          if (all.isEmpty) {
            return Padding(
              padding: const EdgeInsets.only(top: 24),
              child: Text('Chưa có cuộc trò chuyện nào.', style: serif(13.5, color: T.n600)),
            );
          }
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ..._groups(all),
            const SizedBox(height: 20),
            GhostButton('Xoá toàn bộ lịch sử', text: T.red, onTap: _deleteAll),
          ]);
        },
      ),
    );
  }
}

// 51 · Lịch hẹn của tôi (UC-74) — màn thật ở consultation/booking_views.dart (DFOI-232).
class S51 extends S51Bookings {
  const S51({super.key});
}

// 52 · Nhóm gia đình (UC-19 tạo, 21/22 mời & thu hồi, 23 tham gia, 24 rời, 25 giải tán).
class S52 extends StatefulWidget {
  const S52({super.key});
  @override
  State<S52> createState() => _S52State();
}

class _S52State extends State<S52> {
  int role = 0; // 0 = chủ nhóm, 1 = thành viên
  bool confirmDanger = false;
  bool _roleSet = false;
  Future<dynamic>? _future;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    if (!profileLive) return;
    // Lời mời phải thuộc đúng nhóm đang hiện (tg), nên đọc nhóm trước.
    _future = () async {
      final groups = await loadMyGroups();
      final tid = groups.isEmpty
          ? null
          : groups.firstWhere((g) => g.id == selectedGroupId, orElse: () => groups.first).id;
      final r = await Future.wait<dynamic>([
        loadMyFamily(),
        loadJoinedGroup(),
        tid == null ? Future<FamilyInvitesModel?>.value(null) : getActiveInvite(groupId: tid),
        tid == null ? Future<int?>.value(null) : loadAlertMinutes(tid),
      ]);
      return <dynamic>[r[0], r[1], r[2], groups, r[3]];
    }();
  }

  /// 080: mốc báo bỏ liều của nhóm — 15/30/60/90 hoặc tự nhập 10–119 phút.
  Future<void> _pickAlertMinutes(String groupId, int current) async {
    final custom = TextEditingController(text: alertMinutePresets.contains(current) ? '' : '$current');
    var pick = alertMinutePresets.indexOf(current);
    if (pick < 0) pick = alertMinutePresets.length; // "Khác"
    var bad = false;
    final minutes = await showDialog<int>(
      context: context,
      builder: (c) => StatefulBuilder(builder: (c, setDialog) {
        final other = pick == alertMinutePresets.length;
        return AlertDialog(
          title: Text('Báo khi uống trễ', style: serif(18, weight: FontWeight.w700)),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Thành viên chưa uống thuốc sau bao nhiêu phút thì báo bạn?', style: serif(14, height: 1.4)),
            const SizedBox(height: 14),
            Segmented([for (final m in alertMinutePresets) '$m', 'Khác'],
                selected: pick, onTap: (i) => setDialog(() { pick = i; bad = false; })),
            if (other) ...[
              const SizedBox(height: 14),
              UnderlineField('Số phút (10–119)', '45', controller: custom, keyboardType: TextInputType.number),
            ],
            if (bad) ...[
              const SizedBox(height: 8),
              Text('Nhập một số từ 10 tới 119.', style: serif(12.5, color: T.red)),
            ],
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: Text('Hủy', style: serif(15, color: T.n600))),
            TextButton(
              onPressed: () {
                final v = other ? parseAlertMinutes(custom.text) : alertMinutePresets[pick];
                if (v == null) {
                  setDialog(() => bad = true);
                } else {
                  Navigator.pop(c, v);
                }
              },
              child: Text('Lưu', style: serif(15, color: T.green, weight: FontWeight.w700)),
            ),
          ],
        );
      }),
    );
    custom.dispose();
    if (minutes == null || minutes == current) return;
    try {
      await setAlertMinutes(groupId, minutes);
      if (mounted) setState(() => _load());
    } catch (e) {
      if (mounted) toast(authErrorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!profileLive) return _renderMock(context);

    return FutureBuilder(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Screen(masthead: Masthead(kicker: 'NHÓM', title: 'Nhóm gia đình', back: true), body: Center(child: CircularProgressIndicator()));
        }
        if (snap.hasError) return Screen(masthead: const Masthead(kicker: 'NHÓM', title: 'Lỗi', back: true), body: Center(child: Text(authErrorText(snap.error!))));

        final data = snap.data as List;
        final hosted = data[0] as List<(FamilyRelationshipsModel, UsersModel)>;
        final joined = data[1] as Map<String, dynamic>?;
        final invite = data[2] as FamilyInvitesModel?;
        final groups = data[3] as List<FamilyGroup>;
        final alertMinutes = data[4] as int?;
        final hasGroup = groups.isNotEmpty;
        // Chọn "nhóm tham gia" ở S11 (selectedGroupId == null) thì mở thẳng tab thành viên.
        if (!_roleSet) {
          _roleSet = true;
          if (selectedGroupId == null && joined != null) role = 1;
        }
        // Không bao giờ gọi disband_family_group() không tham số: nó xoá cả mọi nhóm khác của chủ nhóm.
        final tg = hasGroup
            ? groups.firstWhere((g) => g.id == selectedGroupId, orElse: () => groups.first)
            : null;
        final group = hosted.where((m) => memberGroup[m.$1] == tg?.id).toList();
        final locked = group.where((m) => memberLocked[m.$1] == true).toList();
        
        // ponytail: If not a host of any group and no invite exists, they can't manage a hosted group.
        // We render what they have.
        final host = role == 0;

        return Screen(
          masthead: Masthead(kicker: 'NHÓM · UC-19…25', title: 'Nhóm gia đình', back: true, onBack: () => goRoot(context, 's11')),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Segmented(const ['Nhóm tôi làm chủ', 'Nhóm tôi tham gia'],
                  selected: role,
                  onTap: (i) => setState(() { role = i; confirmDanger = false; })),
              if (host) ...[
                const SectionLabel('NHÓM BẠN LÀM CHỦ · UC-19'),
                const InkRule(bottom: 4),
                if (!hasGroup) ...[
                  Text('Hiện tại bạn chưa phải là chủ nhóm của gia đình nào.', style: serif(14, color: T.n700)),
                  const SizedBox(height: 16),
                  PrimaryButton('Tạo nhóm mới', onTap: () => go(context, 's12')),
                ] else ...[
                  _group(tg!.name, '${group.length + 1}/${tg.capacity} người', tg.frozen ? 'Đóng băng' : 'Đang hoạt động',
                      tg.frozen ? T.red : T.green, tg.frozen ? T.redTint : T.greenTint),
                  const SizedBox(height: 14),
                  Panel(
                    bg: tg.frozen || locked.isNotEmpty ? T.redTint : T.greenTint,
                    border: tg.frozen || locked.isNotEmpty ? T.red : T.green,
                    child: Text(
                        tg.frozen
                            ? 'Nhóm này đang đóng băng vì gói của bạn đã hết hạn hoặc bị huỷ. Gia hạn gói để mở lại nhóm.'
                            : locked.isEmpty
                                ? 'Nhóm tối đa ${tg.capacity} người kể cả chủ nhóm.'
                                : '${locked.length} thành viên đang tạm khoá vì nhóm vượt hạn mức gói hiện tại. '
                                    'Bạn không xem được lịch thuốc của họ cho tới khi gia hạn gói hoặc bớt thành viên.',
                        style: serif(12.5,
                            color: tg.frozen || locked.isNotEmpty ? T.redDeep : T.n800, height: 1.45)),
                  ),
                  const SizedBox(height: 14),
                  if (invite != null && invite.status == 'pending') ...[
                    const SectionLabel('LỜI MỜI ĐANG MỞ · UC-22'),
                    const InkRule(bottom: 4),
                    HairlineRow(
                      leading: const PhosphorIcon(PhosphorIconsDuotone.link, size: 22, color: T.green),
                      title: 'Mã QR / Liên kết mời',
                      subtitle: 'Mã: ${invite.token} · Hết hạn: ${invite.expiresAt.toString().substring(0, 16)}',
                      trailing: GestureDetector(
                        onTap: () async {
                          await revokeInvite(invite.id);
                          setState(() => _load());
                        },
                        child: Text('Thu hồi', style: serif(13, color: T.red, decoration: TextDecoration.underline)),
                      ),
                    ),
                  ],
                  // --- Yêu cầu rời nhóm: chủ nhóm duyệt/từ chối tại đây (chuyển từ S11) ---
                  if (group.any((m) => m.$1.leaveRequested == true)) ...[
                    const SectionLabel('YÊU CẦU RỜI NHÓM', color: Color(0xFFE65100)),
                    const InkRule(bottom: 4, color: Color(0xFFE65100)),
                    for (final m in group.where((m) => m.$1.leaveRequested == true))
                      HairlineRow(
                        leading: Avatar(initials(m.$2.fullName)),
                        title: m.$2.fullName,
                        subtitle: '${m.$1.relationship ?? 'Thành viên'} · Xin rời nhóm',
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const PhosphorIcon(PhosphorIconsDuotone.check, color: T.green, size: 22),
                              tooltip: 'Chấp nhận',
                              onPressed: () async {
                                final confirm = await showDialog<bool>(
                                  context: context,
                                  builder: (c) => AlertDialog(
                                    title: Text('Chấp nhận rời nhóm', style: serif(18, weight: FontWeight.w700)),
                                    content: Text('Xác nhận cho ${m.$2.fullName} rời khỏi nhóm gia đình?', style: serif(15)),
                                    actions: [
                                      TextButton(onPressed: () => Navigator.pop(c, false), child: Text('Hủy', style: serif(15, color: T.n600))),
                                      TextButton(onPressed: () => Navigator.pop(c, true), child: Text('Chấp nhận', style: serif(15, color: T.green, weight: FontWeight.w700))),
                                    ],
                                  ),
                                );
                                if (confirm != true) return;
                                await removeFamilyMember(m.$1.id);
                                if (context.mounted) setState(() => _load());
                              },
                            ),
                            IconButton(
                              icon: const PhosphorIcon(PhosphorIconsDuotone.x, color: T.red, size: 22),
                              tooltip: 'Từ chối',
                              onPressed: () async {
                                final confirm = await showDialog<bool>(
                                  context: context,
                                  builder: (c) => AlertDialog(
                                    title: Text('Từ chối yêu cầu', style: serif(18, weight: FontWeight.w700)),
                                    content: Text('Từ chối yêu cầu rời nhóm của ${m.$2.fullName}?', style: serif(15)),
                                    actions: [
                                      TextButton(onPressed: () => Navigator.pop(c, false), child: Text('Hủy', style: serif(15, color: T.n600))),
                                      TextButton(onPressed: () => Navigator.pop(c, true), child: Text('Từ chối', style: serif(15, color: T.red, weight: FontWeight.w700))),
                                    ],
                                  ),
                                );
                                if (confirm != true) return;
                                await rejectLeaveRequest(m.$1.id);
                                if (context.mounted) setState(() => _load());
                              },
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 14),
                  ],
                  // --- Quản lý thành viên: xóa với dialog xác nhận ---
                  if (group.where((m) => m.$1.leaveRequested != true).isNotEmpty) ...[
                    const SectionLabel('THÀNH VIÊN'),
                    const InkRule(bottom: 4),
                    for (final m in group.where((m) => m.$1.leaveRequested != true))
                      HairlineRow(
                        leading: Avatar(initials(m.$2.fullName)),
                        title: m.$2.fullName,
                        subtitle: '${m.$1.relationship ?? 'Thành viên'}${memberLocked[m.$1] == true ? ' · Tạm khoá' : ''}',
                        trailing: IconButton(
                          icon: const PhosphorIcon(PhosphorIconsDuotone.trash, color: T.red, size: 20),
                          tooltip: 'Xóa thành viên',
                          onPressed: () async {
                            final confirm = await showDialog<bool>(
                              context: context,
                              builder: (c) => AlertDialog(
                                title: Text('Xác nhận xóa', style: serif(18, weight: FontWeight.w700)),
                                content: Text('Bạn có chắc chắn muốn xóa ${m.$2.fullName} khỏi nhóm gia đình?', style: serif(15)),
                                actions: [
                                  TextButton(onPressed: () => Navigator.pop(c, false), child: Text('Hủy', style: serif(15, color: T.n600))),
                                  TextButton(onPressed: () => Navigator.pop(c, true), child: Text('Xóa', style: serif(15, color: T.red, weight: FontWeight.w700))),
                                ],
                              ),
                            );
                            if (confirm != true) return;
                            try {
                              await removeFamilyMember(m.$1.id);
                              if (context.mounted) setState(() => _load());
                            } catch (e) {
                              if (context.mounted) {
                                toast(authErrorText(e), error: true);
                              }
                            }
                          },
                        ),
                      ),
                    const SizedBox(height: 14),
                  ],
                  if (alertMinutes != null) ...[
                    const SectionLabel('BÁO KHI UỐNG TRỄ'),
                    const InkRule(bottom: 4),
                    HairlineRow(
                      leading: const PhosphorIcon(PhosphorIconsDuotone.bellRinging, size: 22, color: T.green),
                      title: 'Sau $alertMinutes phút',
                      subtitle: 'Thành viên chưa uống quá mốc này thì bạn nhận thông báo bỏ liều',
                      chevron: true,
                      onTap: () => _pickAlertMinutes(tg.id, alertMinutes),
                    ),
                    const SizedBox(height: 14),
                  ],
                  const SectionLabel('VÙNG NGUY HIỂM · UC-25', color: T.red),
                  const InkRule(bottom: 12, color: T.red),
                  Panel(
                    bg: T.redTint, border: T.red,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Giải tán nhóm sẽ gỡ toàn bộ thành viên. Dữ liệu thuốc của từng người vẫn nằm trong tài khoản của họ.', style: serif(12.5, color: T.redDeep, height: 1.45)),
                      const SizedBox(height: 12),
                      GestureDetector(
                        onTap: () => setState(() => confirmDanger = !confirmDanger),
                        behavior: HitTestBehavior.opaque,
                        child: Row(children: [
                          PhosphorIcon(confirmDanger ? PhosphorIconsDuotone.checkSquare : PhosphorIconsDuotone.square, size: 20, color: T.red),
                          const SizedBox(width: 9),
                          Expanded(child: Text('Tôi hiểu và muốn giải tán nhóm', style: serif(13, color: T.redDeep))),
                        ]),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 14),
                  SecondaryButton('Giải tán nhóm',
                      border: confirmDanger ? T.red : T.n400,
                      text: confirmDanger ? T.red : T.n500,
                      onTap: confirmDanger ? () async {
                        try {
                          final del = await Supabase.instance.client
                              .from('family_groups')
                              .delete()
                              .eq('id', tg.id)
                              .select('id');
                          if (del.isEmpty) throw Exception('Không giải tán được nhóm. (Bạn không có quyền hoặc nhóm đã bị xoá)');
                          selectedGroupId = null;
                          if (context.mounted) goRoot(context, 's11');
                        } catch (e) {
                          if (context.mounted) toast(authErrorText(e), error: true);
                        }
                      } : null),
                ],
              ] else ...[
                const SectionLabel('NHÓM BẠN ĐANG THAM GIA'),
                const InkRule(bottom: 4),
                if (joined != null) ...[
                  _group(joined['groupName'] as String? ?? 'Nhà ${(joined['caregiver'] as UsersModel).fullName}', 'Chủ nhóm: ${(joined['caregiver'] as UsersModel).fullName}', 'Thành viên', T.green, T.greenTint),
                  const SizedBox(height: 14),
                  Panel(
                    bg: T.greenTint, border: T.green,
                    child: Text('Bạn chỉ có thể là thành viên của đúng một nhóm. Muốn tham gia nhóm khác, hãy rời nhóm hiện tại trước.', style: serif(12.5, color: T.n800, height: 1.45)),
                  ),
                  const SectionLabel('RỜI NHÓM · UC-24', color: T.red),
                  const InkRule(bottom: 12, color: T.red),
                  if (!joinedLocked(joined)) Panel(
                    bg: T.redTint, border: T.red,
                    child: Text('Gửi yêu cầu rời nhóm. Chủ nhóm sẽ duyệt và bạn sẽ mất quyền xem lịch thuốc sau đó.', style: serif(12.5, color: T.redDeep, height: 1.45)),
                  ),
                  const SizedBox(height: 14),
                  Builder(builder: (context) {
                    final currentUserId = Supabase.instance.client.auth.currentUser?.id;
                    final membersList = joined['members'] as List<(FamilyRelationshipsModel, UsersModel)>;
                    final myMembership = membersList.firstWhere((m) => m.$2.id == currentUserId);
                    final isPending = myMembership.$1.leaveRequested == true; // fix nullable boolean

                    if (memberLocked[myMembership.$1] == true) {
                      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Panel(
                          bg: T.redTint, border: T.red,
                          child: Text('Nhóm đang tạm khoá vì gói của chủ nhóm đã hết hạn hoặc nhóm vượt hạn mức. '
                              'Chủ nhóm tạm thời không xem được lịch thuốc của bạn. Bạn có thể rời nhóm ngay.',
                              style: serif(12.5, color: T.redDeep, height: 1.45)),
                        ),
                        const SizedBox(height: 12),
                        SecondaryButton('Rời nhóm ngay', border: T.red, text: T.red, onTap: () async {
                          try {
                            await removeFamilyMember(myMembership.$1.id);
                            if (!mounted) return;
                            toast('Đã rời nhóm.');
                            setState(() => _load());
                          } catch (e) {
                            if (context.mounted) toast(authErrorText(e), error: true);
                          }
                        }),
                      ]);
                    }
                    return SecondaryButton(isPending ? 'Đang chờ duyệt rời nhóm...' : 'Gửi yêu cầu rời nhóm',
                        border: isPending ? T.n400 : T.red, 
                        text: isPending ? T.n500 : T.red, 
                        onTap: isPending ? null : () async {
                          try {
                            await requestLeaveFamilyMember(myMembership.$1.id);
                            setState(() => _load());
                            if (context.mounted) {
                              toast('Đã gửi yêu cầu rời nhóm.');
                            }
                          } catch (e) {
                            if (context.mounted) {
                              toast(authErrorText(e), error: true);
                            }
                          }
                        });
                  }),
                ] else ...[
                  Text('Bạn chưa tham gia nhóm nào.', style: serif(14, color: T.n700)),
                  const SizedBox(height: 16),
                  SecondaryButton('Tham gia bằng mã mời', onTap: () => go(context, 's99')),
                ]
              ],
            ],
          ),
        );
      }
    );
  }

  Widget _renderMock(BuildContext context) {
    // ponytail: keeping the static mock here for isolated prototype mode
    final host = role == 0;
    return Screen(
      masthead: Masthead(kicker: 'NHÓM · UC-19…25', title: 'Nhóm gia đình', back: true, onBack: () => goRoot(context, 's11')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Segmented(const ['Nhóm tôi làm chủ', 'Nhóm tôi tham gia'],
              selected: role, onTap: (i) => setState(() { role = i; confirmDanger = false; })),
          if (host) ...[
            const SectionLabel('NHÓM BẠN LÀM CHỦ · UC-19'),
            const InkRule(bottom: 4),
            _group('Gia đình bà Lan', 'Tạo 12/05/2026 · 4/7 người', 'Đang hoạt động', T.green, T.greenTint),
            _group('Nhà Quận 3', 'Tạo 02/07/2026 · 6 người', 'Đóng băng', T.red, T.redTint),
            const SizedBox(height: 14),
            SecondaryButton('Giải tán nhóm', border: confirmDanger ? T.red : T.n400, text: confirmDanger ? T.red : T.n500, onTap: null),
          ] else ...[
            const SectionLabel('NHÓM BẠN ĐANG THAM GIA'),
            const InkRule(bottom: 4),
            _group('Nhà anh Hùng', 'Chủ nhóm: Trần Văn Hùng', 'Thành viên', T.green, T.greenTint),
          ],
        ]
      )
    );
  }

  bool joinedLocked(Map<String, dynamic> joined) {
    final uid = Supabase.instance.client.auth.currentUser?.id;
    final ms = joined['members'] as List<(FamilyRelationshipsModel, UsersModel)>;
    return ms.any((m) => m.$2.id == uid && memberLocked[m.$1] == true);
  }

  Widget _group(String name, String meta, String status, Color fg, Color bg) => HairlineRow(
        leading: Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: bg, border: Border.all(color: fg, width: 1)),
          child: PhosphorIcon(PhosphorIconsDuotone.usersThree, size: 24, color: fg),
        ),
        title: name,
        subtitle: meta,
        trailing: Tag(status, bg: bg, fg: fg),
      );
}

// 53 · Tài khoản & bảo mật (UC-08 đổi mật khẩu, 21 gỡ Google, 12 xuất dữ liệu, 11 xoá tài khoản).
class S53 extends StatefulWidget {
  const S53({super.key});
  @override
  State<S53> createState() => _S53State();
}

class _S53State extends State<S53> {
  bool confirmDelete = false;
  @override
  Widget build(BuildContext context) {
    return Screen(
      masthead: Masthead(
          kicker: 'TÀI KHOẢN · UC-08…12',
          title: 'Tài khoản & bảo mật',
          back: true,
          onBack: () => go(context, 's44')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionLabel('ĐĂNG NHẬP'),
          const InkRule(bottom: 4),
          HairlineRow(
              leading: PhosphorIcon(PhosphorIconsDuotone.phone, size: 22, color: T.green),
              title: 'Số điện thoại',
              subtitle: '+84 912 345 678 · đã xác thực',
              trailing: const Tag('Chính')),
          HairlineRow(
              leading: PhosphorIcon(PhosphorIconsDuotone.lockKey, size: 22, color: T.green),
              title: 'Đổi mật khẩu',
              subtitle: 'Lần đổi gần nhất: 12/06/2026',
              chevron: true,
              onTap: () => go(context, 's45', 'change')),
          HairlineRow(
            leading: PhosphorIcon(PhosphorIconsDuotone.googleLogo, size: 22, color: T.n700),
            title: 'Liên kết Google',
            subtitle: 'lan.nguyen@gmail.com',
            trailing: GestureDetector(
              onTap: () => go(context, 's53'),
              child: Text('Gỡ liên kết', style: serif(13, color: T.red, decoration: TextDecoration.underline)),
            ),
          ),
          const SizedBox(height: 12),
          Panel(
            bg: T.greenTint,
            border: T.green,
            child: Text('Gỡ liên kết Google vẫn giữ tài khoản — bạn đăng nhập bằng số điện thoại '
                'và mật khẩu như bình thường.',
                style: serif(12.5, color: T.n800, height: 1.45)),
          ),
          const SectionLabel('PHIÊN ĐANG HOẠT ĐỘNG'),
          const InkRule(bottom: 4),
          HairlineRow(
              title: 'Samsung Galaxy A54',
              subtitle: 'TP.HCM · thiết bị này',
              trailing: const Tag('Hiện tại')),
          HairlineRow(
            title: 'iPad của Hùng',
            subtitle: 'Hà Nội · hoạt động 2 ngày trước',
            trailing: GestureDetector(
              onTap: () => go(context, 's53'),
              child: Text('Đăng xuất', style: serif(13, color: T.red, decoration: TextDecoration.underline)),
            ),
          ),
          const SectionLabel('DỮ LIỆU CÁ NHÂN · UC-11'),
          const InkRule(bottom: 4),
          HairlineRow(
              leading: PhosphorIcon(PhosphorIconsDuotone.downloadSimple, size: 22, color: T.green),
              title: 'Yêu cầu xuất dữ liệu',
              subtitle: 'Hồ sơ, đơn thuốc, nhật ký, hội thoại — gửi qua email trong 48 giờ.',
              chevron: true,
              onTap: () => go(context, 's41')),
          HairlineRow(
              leading: PhosphorIcon(PhosphorIconsDuotone.fileArrowDown, size: 22, color: T.n700),
              title: 'Yêu cầu gần nhất',
              subtitle: '20/07/2026 · đã gửi · hết hạn tải sau 7 ngày',
              trailing: const Tag('Đã xong', bg: T.n200, fg: T.n700)),
          const SectionLabel('XOÁ TÀI KHOẢN · UC-10', color: T.red),
          const InkRule(bottom: 12, color: T.red),
          Panel(
            bg: T.redTint,
            border: T.red,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                PhosphorIcon(PhosphorIconsDuotone.warning, size: 20, color: T.red),
                const SizedBox(width: 10),
                Expanded(child: Text('Tài khoản bị khoá ngay, dữ liệu xoá vĩnh viễn sau 30 ngày.',
                    style: serif(13, weight: FontWeight.w600, color: T.redDeep, height: 1.4))),
              ]),
              const SizedBox(height: 8),
              Text('Trong 30 ngày đó bạn có thể đăng nhập lại để huỷ yêu cầu. Gói dịch vụ đang '
                  'hoạt động sẽ dừng và không được hoàn tiền.',
                  style: serif(12.5, color: T.redDeep, height: 1.45)),
              const SizedBox(height: 12),
              GestureDetector(
                onTap: () => setState(() => confirmDelete = !confirmDelete),
                behavior: HitTestBehavior.opaque,
                child: Row(children: [
                  PhosphorIcon(confirmDelete ? PhosphorIconsDuotone.checkSquare : PhosphorIconsDuotone.square,
                      size: 20, color: T.red),
                  const SizedBox(width: 9),
                  Expanded(child: Text('Tôi hiểu và muốn xoá tài khoản', style: serif(13, color: T.redDeep))),
                ]),
              ),
            ]),
          ),
          const SizedBox(height: 14),
          SecondaryButton('Gửi yêu cầu xoá tài khoản',
              border: confirmDelete ? T.red : T.n400,
              text: confirmDelete ? T.red : T.n500,
              onTap: confirmDelete ? () => goRoot(context, 's02') : null),
          const SizedBox(height: 16),
          Center(child: Text('Cần trợ giúp? Gửi khiếu nại trước khi xoá.', style: serif(11.5, color: T.n600))),
        ],
      ),
    );
  }
}
