import '../../features/family/family_refresh.dart';
// Group M — màn hình bổ sung theo danh sách use case (40, 49–53).
// ponytail: một file cho các UC còn thiếu; tách theo nhóm khi file này quá 600 dòng.
import 'package:flutter/material.dart';
import '../../core/network/page_connection.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../features/rx/medication_tasks.dart';
import '../design.dart';
import '../../screens/consultation/booking_views.dart';
import '../../features/ai/ai_chat_controller.dart';
import '../../features/ai/ai_chat_store.dart' show AiChatSession;
import '../../features/auth/auth_service.dart' show authErrorText, supabaseReady;
import '../../features/account/account_security.dart';
import '../../features/subscription/subscription_api.dart' show ddmmyyyy;
import '../../features/profile/profile_service.dart' show initials;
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
  bool _hasLog = false;
  bool _logFailed = false;
  int _logRequest = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final request = ++_logRequest;
    setState(() {
      _loading = true;
      _logFailed = false;
    });
    try {
      final data = await MedicationTasks.fetchDoseLog(days: const [7, 30, null][range]);
      if (!mounted || request != _logRequest) return;
      setState(() {
        _log = data;
        _hasLog = true;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || request != _logRequest) return;
      setState(() {
        _loading = false;
        _logFailed = true;
      });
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
      onRefresh: _load,
      body: !_hasLog && (_logFailed || PageConnection.of(context)?.offline == true)
          ? ConnectionRetry(message: 'Chưa tải được nhật ký uống thuốc.', onRetry: _load)
          : !_hasLog
              ? const Center(child: CircularProgressIndicator())
              : Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Segmented(const ['7 ngày', '30 ngày', 'Tất cả'], selected: range, onTap: (i) {
            if (i == range) return;
            setState(() {
              range = i;
              _hasLog = false;
              _log = [];
            });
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
          if (_logFailed)
            ConnectionRetry(message: 'Chưa cập nhật được nhật ký uống thuốc.', onRetry: _load),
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
  final Future<List<dynamic>> Function()? load;
  final String? Function()? accountId;
  const S52({super.key, this.load, this.accountId});
  @override
  State<S52> createState() => _S52State();
}

class _S52State extends State<S52> with FamilyRefresh<S52> {
  bool get _live => widget.load != null || familyClientAvailable;
  String? get _currentAccount => widget.accountId != null ? widget.accountId!() : familyAccountId;
  @override
  bool get familyPollingEnabled => widget.load != null || super.familyPollingEnabled;
  @override
  void familyChanged() {
    if (_live) setState(() => _load());
  }
  @override
  void familyAccountChanged() {
    if (_live) setState(() => _load(force: true));
  }
  @override
  void familyMembershipChanged() {
    if (_live) setState(() => _load(force: true));
  }
  bool confirmDanger = false;
  List<dynamic>? _data;
  Object? _loadError;
  bool _loading = false;
  int _read = 0;
  String? _loadAccount, _confirmationScope;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant S52 oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_loadAccount != _currentAccount) _load(force: true);
  }

  String _scope(List<dynamic> data) {
    final groups = data[3] as List<FamilyGroup>;
    final joined = data[1] as Map<String, dynamic>?;
    final hosted = data[0] as List<(FamilyRelationshipsModel, UsersModel)>;
    // Changed affected people require fresh consent even if the group ID is unchanged.
    final members = (groups.isNotEmpty ? hosted :
        joined?['members'] as List<(FamilyRelationshipsModel, UsersModel)>? ?? [])
        .map((m) => m.$1.id).toList()..sort();
    return '${groups.firstOrNull?.id ?? joined?['groupId']}|${groups.isNotEmpty ? 'HOST' : 'MEMBER'}|${members.join(',')}';
  }

  void _load({bool force = false}) {
    if (!_live) return;
    final account = _currentAccount;
    if (_loadAccount != account) {
      _data = null;
      _confirmationScope = null;
      confirmDanger = false;
    } else if (_loading && !force) {
      return; // Coalesce slow polling/resume reads; mutations can supersede them.
    }
    _loadAccount = account;
    _loading = true;
    _loadError = null;
    final read = ++_read;
    Future<List<dynamic>>.sync(() => widget.load?.call() ?? _readData()).then((data) {
      if (!mounted || read != _read || account != _currentAccount) return;
      final scope = _scope(data);
      setState(() {
        if (scope != _confirmationScope) confirmDanger = false;
        _confirmationScope = scope;
        _data = data;
        _loading = false;
      });
    }, onError: (Object error, StackTrace stack) {
      if (!mounted || read != _read || account != _currentAccount) return;
      setState(() {
        _loadError = error;
        _loading = false;
        confirmDanger = false;
      });
    });
  }

  Future<List<dynamic>> _readData() async {
    // Lời mời phải thuộc đúng nhóm đang hiện (tg), nên đọc nhóm trước.
    final account = familyAccountId;
    final snapshot = await loadFamilySnapshot();
    final groups = snapshot[3] as List<FamilyGroup>;
    final tid = groups.firstOrNull?.id;
    final r = await Future.wait<dynamic>([
      Future.value(snapshot[0]), Future.value(snapshot[1]),
      tid == null ? Future<FamilyInvitesModel?>.value(null) : getActiveInvite(groupId: tid),
      tid == null ? Future<int?>.value(null) : loadAlertMinutes(tid),
    ]);
    ensureFamilyAccount(account);
    return <dynamic>[r[0], r[1], r[2], groups, r[3]];
  }

  /// 080: mốc báo bỏ liều của nhóm — 15/30/60/90 hoặc tự nhập 10–119 phút.
  Future<void> _pickAlertMinutes(String groupId, int current) async {
    // Huy 13/11: ô "Khác" từng dispose controller ngay khi showDialog trả về, lúc dialog còn đang đóng → màn đỏ.
    // Dialog giờ tự giữ và tự dispose controller của nó.
    final minutes = await showDialog<int>(context: context, builder: (_) => _AlertMinutesDialog(current));
    if (minutes == null || minutes == current) return;
    try {
      await setAlertMinutes(groupId, minutes);
      if (mounted) setState(() => _load());
    } catch (e) {
      if (mounted) toast(authErrorText(e), error: true);
    }
  }

  Future<void> _setSection(FamilyRelationshipsModel rel, List<(FamilyRelationshipsModel, UsersModel)> group) async {
    final account = _currentAccount;
    final picked = await pickMemberSection(context,
        current: memberSection[rel],
        used: {for (final m in group) ?memberSection[m.$1]});
    if (picked == null || account != _currentAccount) return;
    final value = picked.isEmpty ? null : picked;
    if (value == memberSection[rel]) return;
    try {
      await setMemberSection(rel.id, value);
      if (mounted) setState(() => _load(force: true));
    } catch (e) {
      if (mounted) toast(authErrorText(e), error: true);
    }
  }

  Future<void> _removeMember((FamilyRelationshipsModel, UsersModel) m) async {
    final account = _currentAccount;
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
    if (confirm != true || account != _currentAccount) return;
    try {
      await removeFamilyMember(m.$1.id);
      if (mounted) setState(() => _load());
    } catch (e) {
      if (mounted) toast(authErrorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_live) return _renderMock(context);
    final data = _data;
    if (data == null) {
      return Screen(
        key: ValueKey(_loadAccount),
        masthead: const Masthead(kicker: 'NHÓM', title: 'Nhóm gia đình', back: true),
        body: _loadError == null ? const Center(child: CircularProgressIndicator()) :
          Column(children: [
            Text(authErrorText(_loadError!)),
            SecondaryButton('Thử lại', onTap: familyChanged),
          ]),
      );
    }
    final canAct = !_loading && _loadError == null && _loadAccount == _currentAccount;
    final hosted = data[0] as List<(FamilyRelationshipsModel, UsersModel)>;
    final joined = data[1] as Map<String, dynamic>?;
    final invite = data[2] as FamilyInvitesModel?;
    final groups = data[3] as List<FamilyGroup>;
    final alertMinutes = data[4] as int?;
    final hasGroup = groups.isNotEmpty;
    // Không bao giờ gọi disband_family_group() không tham số: nó xoá cả mọi nhóm khác của chủ nhóm.
    final tg = hasGroup
        ? groups.firstWhere((g) => g.id == selectedGroupId, orElse: () => groups.first)
        : null;
    final group = hosted.where((m) => memberGroup[m.$1] == tg?.id).toList();

    // ponytail: If not a host of any group and no invite exists, they can't manage a hosted group.
    // We render what they have.
    final host = hasGroup;

    return Screen(
      key: ValueKey((_loadAccount, tg?.id ?? joined?['groupId'], host)),
      masthead: Masthead(kicker: 'NHÓM · UC-19…25', title: 'Nhóm gia đình', back: true, onBack: () => goRoot(context, 's11')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_loadError != null) ...[
            Text('Không thể cập nhật nhóm. Hãy thử lại trước khi thực hiện thay đổi.', style: serif(13, color: T.red)),
            SecondaryButton('Thử lại', onTap: familyChanged),
            const SizedBox(height: 14),
          ],
          // One family group per person (095): the same heading whether you host it or joined it.
          const SectionLabel('NHÓM GIA ĐÌNH CỦA BẠN'),
          const InkRule(bottom: 4),
          if (host) ...[
            if (!hasGroup) ...[
              Text('Hiện tại bạn chưa phải là chủ nhóm của gia đình nào.', style: serif(14, color: T.n700)),
              const SizedBox(height: 16),
              SecondaryButton('Về Gia đình', onTap: () => goRoot(context, 's11')),
            ] else ...[
              _group(tg!.name, '${tg.memberCount}/${tg.capacity} thành viên', tg.frozen ? 'Đóng băng' : 'Chủ nhóm',
                  tg.frozen ? T.red : T.green, tg.frozen ? T.redTint : T.greenTint),
              const SizedBox(height: 14),
              Text('${tg.memberCount}/${tg.capacity} thành viên · kể cả chủ nhóm', style: serif(13)),
              const SizedBox(height: 14),
              if (invite != null && invite.status == 'pending') ...[
                const SectionLabel('LỜI MỜI ĐANG MỞ · UC-22'),
                const InkRule(bottom: 4),
                HairlineRow(
                  leading: const PhosphorIcon(PhosphorIconsDuotone.link, size: 22, color: T.green),
                  title: 'Mã QR / Liên kết mời',
                  subtitle: 'Mã: ${invite.token} · Hết hạn: ${invite.expiresAt.toString().substring(0, 16)}',
                  trailing: GestureDetector(
                    onTap: !canAct ? null : () async {
                      await revokeInvite(invite.id);
                      setState(() => _load());
                    },
                    child: Text('Thu hồi', style: serif(13, color: T.red, decoration: TextDecoration.underline)),
                  ),
                ),
              ],
              // Members, optionally grouped by section (migration 125). Tap a row to set its section.
              if (group.isNotEmpty) ...[
                const SectionLabel('THÀNH VIÊN'),
                const InkRule(bottom: 4),
                Text('Chạm vào một người để xếp vào nhóm nhỏ như Nhà nội, Nhà ngoại, Người lớn, Trẻ em. '
                    'Không xếp thì mọi người nằm chung một danh sách.',
                    style: serif(13, color: T.n700, height: 1.45)),
                const SizedBox(height: 6),
                for (final (section, people) in groupBySection(group, (m) => memberSection[m.$1])) ...[
                  if (group.any((m) => memberSection[m.$1] != null))
                    Padding(
                      padding: const EdgeInsets.only(top: 10, bottom: 2),
                      child: Text(section.toUpperCase(),
                          style: serif(12, weight: FontWeight.w700, color: T.n600, spacing: 0.6)),
                    ),
                  for (final m in people)
                    HairlineRow(
                      key: ValueKey('member-${m.$1.id}'),
                      leading: Avatar(initials(m.$2.fullName), url: m.$2.avatarUrl),
                      title: m.$2.fullName,
                      subtitle: '${m.$1.relationship ?? 'Thành viên'}'
                          '${memberSection[m.$1] != null ? ' · ${memberSection[m.$1]}' : ''}'
                          '${memberLocked[m.$1] == true ? ' · Tạm khoá' : ''}',
                      onTap: !canAct ? null : () => _setSection(m.$1, group),
                      trailing: IconButton(
                        icon: const PhosphorIcon(PhosphorIconsDuotone.trash, color: T.red, size: 20),
                        tooltip: 'Xóa thành viên',
                        onPressed: !canAct ? null : () => _removeMember(m),
                      ),
                    ),
                ],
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
                  onTap: !canAct ? null : () => _pickAlertMinutes(tg.id, alertMinutes),
                ),
                const SizedBox(height: 14),
              ],
              SecondaryButton('Quyền dùng gói của thành viên', onTap: () => go(context, 's62')),
              const SizedBox(height: 12),
              const SectionLabel('VÙNG NGUY HIỂM · UC-25', color: T.red),
              const InkRule(bottom: 12, color: T.red),
              Panel(
                bg: T.redTint, border: T.red,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Giải tán nhóm sẽ gỡ toàn bộ thành viên và kết thúc quyền lợi dùng chung của họ. Gói đăng ký vẫn thuộc chủ nhóm. Nếu gói có lượt gọi dùng chung, số lượt còn lại vẫn thuộc chủ nhóm. Tài khoản và dữ liệu sức khỏe của mọi người vẫn được giữ.', style: serif(12.5, color: T.redDeep, height: 1.45)),
                  const SizedBox(height: 12),
                  GestureDetector(
                    onTap: !canAct ? null : () => setState(() => confirmDanger = !confirmDanger),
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
                  onTap: confirmDanger && canAct ? () async {
                    final sure = await showDialog<bool>(
                      context: context,
                      builder: (c) => AlertDialog(
                        title: Text('Giải tán nhóm?', style: serif(18, weight: FontWeight.w700)),
                        content: Text('Mọi thành viên bị gỡ khỏi nhóm ngay và không hoàn tác được.',
                            style: serif(14, height: 1.45)),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(c, false),
                              child: Text('Hủy', style: serif(15, color: T.n600))),
                          TextButton(
                              key: const ValueKey('disband-confirm'),
                              onPressed: () => Navigator.pop(c, true),
                              child: Text('Giải tán', style: serif(15, color: T.red, weight: FontWeight.w700))),
                        ],
                      ),
                    );
                    if (sure != true) return;
                    try {
                      await disbandFamilyGroup(tg.id);
                      if (context.mounted) goRoot(context, 's11');
                    } catch (e) {
                      if (context.mounted) toast(authErrorText(e), error: true);
                    }
                  } : null),
            ],
          ] else ...[
            if (joined != null) ...[
              _group(joined['groupName'] as String? ?? 'Nhà ${(joined['caregiver'] as UsersModel).fullName}', 'Chủ nhóm: ${(joined['caregiver'] as UsersModel).fullName}', 'Thành viên', T.green, T.greenTint),
              const SizedBox(height: 14),
              Panel(
                bg: T.greenTint, border: T.green,
                child: Text('Bạn chỉ có thể là thành viên của đúng một nhóm. Muốn tham gia nhóm khác, hãy rời nhóm hiện tại trước.', style: serif(12.5, color: T.n800, height: 1.45)),
              ),
              const SectionLabel('RỜI NHÓM · UC-24', color: T.red),
              const InkRule(bottom: 12, color: T.red),
              Panel(
                bg: T.redTint, border: T.red,
                child: Text('Rời nhóm có hiệu lực ngay sau khi xác nhận. Quyền chăm sóc và quyền lợi dùng chung kết thúc; tài khoản và dữ liệu sức khỏe của bạn được giữ.', style: serif(12.5, color: T.redDeep, height: 1.45)),
              ),
              const SizedBox(height: 14),
              SecondaryButton('Rời nhóm', border: T.red, text: T.red, onTap: !canAct ? null : () async {
                final account = familyAccountId;
                final members = joined['members'] as List<(FamilyRelationshipsModel, UsersModel)>;
                final mine = members.where((m) => m.$2.id == account).firstOrNull;
                if (mine == null) { familyChanged(); return; }
                final ok = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
                  title: const Text('Rời nhóm?'),
                  content: const Text('Bạn sẽ rời nhóm ngay và kết thúc quyền lợi dùng chung. Dữ liệu sức khỏe của bạn vẫn được giữ.'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Hủy')),
                    TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Rời nhóm')),
                  ],
                ));
                if (ok != true || !mounted) return;
                try {
                  ensureFamilyAccount(account);
                  await removeFamilyMember(mine.$1.id);
                  if (context.mounted) goRoot(context, 's11');
                } catch (e) { if (mounted) toast(authErrorText(e), error: true); }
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

  Widget _renderMock(BuildContext context) {
    // ponytail: keeping the static mock here for isolated prototype mode
    return Screen(
      masthead: Masthead(kicker: 'NHÓM · UC-19…25', title: 'Nhóm gia đình', back: true, onBack: () => goRoot(context, 's11')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionLabel('NHÓM GIA ĐÌNH CỦA BẠN'),
          const InkRule(bottom: 4),
          _group('Gia đình bà Lan', '4/6 thành viên', 'Chủ nhóm', T.green, T.greenTint),
          const SizedBox(height: 14),
          SecondaryButton('Giải tán nhóm', border: T.n400, text: T.n500, onTap: null),
        ]
      )
    );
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
  /// Chỉ test truyền vào.
  final Future<AccountSecurity> Function()? load;
  const S53({super.key, this.load});
  @override
  State<S53> createState() => _S53State();
}

class _S53State extends State<S53> {
  bool confirmDelete = false;
  bool _busy = false;
  AccountSecurity? _data;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (widget.load == null && !supabaseReady) {
      setState(() => _data = const AccountSecurity());
      return;
    }
    try {
      final d = await (widget.load ?? loadAccountSecurity)();
      if (mounted) setState(() { _data = d; _failed = false; });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _run(Future<void> Function() action, String done) async {
    setState(() => _busy = true);
    try {
      await action();
      if (!mounted) return;
      toast(done);
      confirmDelete = false;
      await _load();
    } catch (e) {
      if (mounted) toast(authErrorText(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _unlinkGoogle(AccountSecurity d) async {
    if (!d.canUnlinkGoogle) {
      toast('Google đang là cách đăng nhập duy nhất. Hãy đặt mật khẩu trước khi gỡ liên kết.', error: true);
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Gỡ liên kết Google?', style: serif(18, weight: FontWeight.w700)),
        content: Text('Bạn vẫn đăng nhập được bằng email và mật khẩu.', style: serif(14, height: 1.4)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text('Hủy', style: serif(15, color: T.n600))),
          TextButton(onPressed: () => Navigator.pop(c, true), child: Text('Gỡ liên kết', style: serif(15, color: T.red))),
        ],
      ),
    );
    if (ok == true) await _run(() => unlinkIdentity(d.google!), 'Đã gỡ liên kết Google.');
  }

  @override
  Widget build(BuildContext context) {
    final d = _data;
    return Screen(
      masthead: Masthead(
          kicker: 'TÀI KHOẢN · UC-08…12',
          title: 'Tài khoản & bảo mật',
          back: true,
          onBack: () => go(context, 's44')),
      body: d == null
          ? Padding(
              padding: const EdgeInsets.only(top: 40),
              child: Center(
                child: _failed
                    ? Column(children: [
                        Text('Không tải được thông tin tài khoản.', style: serif(15, color: T.n700)),
                        const SizedBox(height: 12),
                        SecondaryButton('Thử lại', onTap: () { setState(() => _failed = false); _load(); }),
                      ])
                    : const CircularProgressIndicator(),
              ),
            )
          : _body(d),
    );
  }

  Widget _body(AccountSecurity d) {
    final phone = d.phone;
    final pending = d.deleteRequestId;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionLabel('ĐĂNG NHẬP'),
        const InkRule(bottom: 4),
        HairlineRow(
            leading: PhosphorIcon(PhosphorIconsDuotone.envelopeSimple, size: 22, color: T.green),
            title: 'Email',
            subtitle: d.email ?? '—'),
        HairlineRow(
            leading: PhosphorIcon(PhosphorIconsDuotone.phone, size: 22, color: T.green),
            title: 'Số điện thoại',
            subtitle: phone == null || phone.isEmpty ? 'Chưa có số điện thoại' : '${displayPhone(phone)} · đã xác thực',
            chevron: true,
            onTap: () => Navigator.of(context).pushNamed('s61',
                arguments: phone == null || phone.isEmpty ? 'add' : null).then((_) => _load())),
        HairlineRow(
            leading: PhosphorIcon(PhosphorIconsDuotone.lockKey, size: 22, color: T.green),
            title: 'Đổi mật khẩu',
            subtitle: 'Mật khẩu đăng nhập bằng email',
            chevron: true,
            onTap: () => go(context, 's45', 'change')),
        HairlineRow(
          leading: PhosphorIcon(PhosphorIconsDuotone.googleLogo, size: 22, color: T.n700),
          title: 'Liên kết Google',
          subtitle: d.google == null ? 'Chưa liên kết' : (d.googleEmail ?? 'Đã liên kết'),
          trailing: d.google == null
              ? null
              : GestureDetector(
                  onTap: _busy ? null : () => _unlinkGoogle(d),
                  child: Text('Gỡ liên kết', style: serif(13, color: T.red, decoration: TextDecoration.underline)),
                ),
        ),
        const SizedBox(height: 12),
        Panel(
          bg: T.greenTint,
          border: T.green,
          child: Text(
              d.google == null
                  ? 'Đăng nhập bằng Google cùng địa chỉ email là tài khoản này tự liên kết với Google.'
                  : 'Gỡ liên kết Google vẫn giữ tài khoản — bạn đăng nhập bằng email và mật khẩu như bình thường.',
              style: serif(12.5, color: T.n800, height: 1.45)),
        ),
        const SectionLabel('THIẾT BỊ ĐĂNG NHẬP'),
        const InkRule(bottom: 4),
        HairlineRow(
            leading: PhosphorIcon(PhosphorIconsDuotone.deviceMobile, size: 22, color: T.green),
            title: 'Thiết bị này',
            subtitle: 'Đang đăng nhập',
            trailing: const Tag('Hiện tại')),
        HairlineRow(
          leading: PhosphorIcon(PhosphorIconsDuotone.signOut, size: 22, color: T.red),
          title: 'Đăng xuất các thiết bị khác',
          subtitle: 'Giữ đăng nhập trên máy này',
          onTap: _busy ? null : () => _run(signOutOtherDevices, 'Đã đăng xuất các thiết bị khác.'),
        ),
        const SectionLabel('XOÁ TÀI KHOẢN · UC-10', color: T.red),
        const InkRule(bottom: 12, color: T.red),
        Panel(
          bg: T.redTint,
          border: T.red,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              PhosphorIcon(PhosphorIconsDuotone.warning, size: 20, color: T.red),
              const SizedBox(width: 10),
              Expanded(child: Text(
                  pending != null
                      ? 'Đã gửi yêu cầu xoá. Tài khoản sẽ bị xoá vào ${d.deleteEffectiveAt == null ? '—' : ddmmyyyy(d.deleteEffectiveAt!.toLocal())}.'
                      : 'Yêu cầu xoá có 30 ngày chờ, sau đó dữ liệu bị xoá vĩnh viễn.',
                  style: serif(13, weight: FontWeight.w600, color: T.redDeep, height: 1.4))),
            ]),
            const SizedBox(height: 8),
            Text('Trong 30 ngày đó bạn có thể huỷ yêu cầu tại đây. Gói dịch vụ đang '
                'hoạt động không được hoàn tiền.',
                style: serif(12.5, color: T.redDeep, height: 1.45)),
            if (pending == null) ...[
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
            ],
          ]),
        ),
        const SizedBox(height: 14),
        if (pending != null)
          SecondaryButton('Huỷ yêu cầu xoá tài khoản',
              onTap: _busy ? null : () => _run(() => cancelAccountDeletion(pending), 'Đã huỷ yêu cầu xoá tài khoản.'))
        else
          SecondaryButton('Gửi yêu cầu xoá tài khoản',
              border: confirmDelete ? T.red : T.n400,
              text: confirmDelete ? T.red : T.n500,
              onTap: confirmDelete && !_busy
                  ? () => _run(requestAccountDeletion, 'Đã gửi yêu cầu xoá tài khoản.')
                  : null),
        const SizedBox(height: 16),
        Center(child: Text('Cần trợ giúp? Gửi khiếu nại trước khi xoá.', style: serif(11.5, color: T.n600))),
      ],
    );
  }
}


/// 080: chọn mốc báo uống trễ — 15/30/60/90 hoặc "Khác" 10–119 phút. Trả số phút, null khi huỷ.
class _AlertMinutesDialog extends StatefulWidget {
  final int current;
  const _AlertMinutesDialog(this.current);
  @override
  State<_AlertMinutesDialog> createState() => _AlertMinutesDialogState();
}

class _AlertMinutesDialogState extends State<_AlertMinutesDialog> {
  late final TextEditingController _custom = TextEditingController(
      text: alertMinutePresets.contains(widget.current) ? '' : '${widget.current}');
  late int _pick = alertMinutePresets.contains(widget.current)
      ? alertMinutePresets.indexOf(widget.current)
      : alertMinutePresets.length; // "Khác"
  bool _bad = false;

  @override
  void dispose() {
    _custom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final other = _pick == alertMinutePresets.length;
    return AlertDialog(
      title: Text('Báo khi uống trễ', style: serif(18, weight: FontWeight.w700)),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Thành viên chưa uống thuốc sau bao nhiêu phút thì báo bạn?', style: serif(14, height: 1.4)),
        const SizedBox(height: 14),
        Segmented([for (final m in alertMinutePresets) '$m', 'Khác'],
            selected: _pick, onTap: (i) => setState(() { _pick = i; _bad = false; })),
        if (other) ...[
          const SizedBox(height: 14),
          UnderlineField('Số phút (10–119)', '45', controller: _custom, keyboardType: TextInputType.number),
        ],
        if (_bad) ...[
          const SizedBox(height: 8),
          Text('Nhập một số từ 10 tới 119.', style: serif(12.5, color: T.red)),
        ],
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text('Hủy', style: serif(15, color: T.n600))),
        TextButton(
          onPressed: () {
            final v = other ? parseAlertMinutes(_custom.text) : alertMinutePresets[_pick];
            if (v == null) {
              setState(() => _bad = true);
            } else {
              Navigator.pop(context, v);
            }
          },
          child: Text('Lưu', style: serif(15, color: T.green, weight: FontWeight.w700)),
        ),
      ],
    );
  }
}

/// Section picker for one family member (migration 125). Returns the chosen section, '' for
/// "Chung" (no section), or null when cancelled. [used] lists custom sections already in the group.
Future<String?> pickMemberSection(BuildContext context, {String? current, Set<String> used = const {}}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: T.shell,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (_) => _MemberSectionSheet(current: current, used: used),
  );
}

class _MemberSectionSheet extends StatefulWidget {
  final String? current;
  final Set<String> used;
  const _MemberSectionSheet({this.current, required this.used});
  @override
  State<_MemberSectionSheet> createState() => _MemberSectionSheetState();
}

class _MemberSectionSheetState extends State<_MemberSectionSheet> {
  final _custom = TextEditingController();

  @override
  void dispose() {
    _custom.dispose();
    super.dispose();
  }

  void _pickCustom() {
    final v = _custom.text.trim();
    if (v.isNotEmpty) Navigator.pop(context, v);
  }

  @override
  Widget build(BuildContext context) {
    final options = [
      ...memberSectionPresets,
      for (final s in widget.used) if (!memberSectionPresets.contains(s)) s,
    ];
    return Padding(
      padding: EdgeInsets.fromLTRB(T.pageH, 20, T.pageH, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Xếp vào nhóm nhỏ', style: serif(18, weight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text('Chỉ để danh sách dễ nhìn hơn, không đổi quyền của ai.', style: serif(13, color: T.n700, height: 1.45)),
        const SizedBox(height: 14),
        Wrap(spacing: 8, runSpacing: 8, children: [
          Chip2(memberSectionDefault, selected: widget.current == null, onTap: () => Navigator.pop(context, '')),
          for (final s in options)
            Chip2(s, selected: widget.current == s, onTap: () => Navigator.pop(context, s)),
        ]),
        const SizedBox(height: 14),
        TextField(
          controller: _custom,
          maxLength: memberSectionMaxLength,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _pickCustom(),
          decoration: InputDecoration(
            labelText: 'Tên khác',
            hintText: 'Ví dụ: Nhà chú Tư',
            suffixIcon: IconButton(
              tooltip: 'Lưu',
              icon: const PhosphorIcon(PhosphorIconsDuotone.check, color: T.green),
              onPressed: _pickCustom,
            ),
          ),
        ),
      ]),
    );
  }
}
