import '../../features/family/family_refresh.dart';
// Group M — màn hình bổ sung theo danh sách use case (40, 49–53).
// ponytail: một file cho các UC còn thiếu; tách theo nhóm khi file này quá 600 dòng.
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import '../../core/network/page_connection.dart';
import '../../core/ui/paged_list.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../features/rx/medication_tasks.dart';
import '../../screens/health_profile/health_record.dart';
import '../../screens/health_report/health_report_export_screen.dart';
import '../design.dart';
import '../../screens/consultation/booking_views.dart';
import '../../features/ai/ai_chat_controller.dart';
import '../../features/ai/ai_chat_store.dart' show AiChatSession, AiChatStore;
import '../../features/auth/auth_service.dart' show authErrorText, supabaseReady;
import '../../features/account/account_security.dart';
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
  final Future<DoseDayPage> Function({
    int? days,
    String? before,
    bool problemsOnly,
  })?
  loadDays;
  final Future<List<Map<String, dynamic>>> Function(String date)? loadDay;
  final Future<DoseLogSummary> Function({int? days})? loadSummary;

  /// Chỉ test truyền vào: hôm nay theo giờ Việt Nam.
  final DateTime? today;
  const S49({
    super.key,
    this.loadDays,
    this.loadDay,
    this.loadSummary,
    this.today,
  });
  @override
  State<S49> createState() => _S49State();
}

class _S49State extends State<S49> {
  static const _ranges = [7, 30, null];
  int range = 0;
  bool _problemsOnly = false;
  List<DoseDay> _days = [];
  String? _next;
  bool _loadingMore = false;
  String? _moreError;
  bool _loading = true;
  bool _hasLog = false;
  bool _logFailed = false;

  /// Ngày đang mở, liều đã tải của từng ngày, ngày tải liều lỗi (DFOI-467).
  final _open = <String>{};
  final _rows = <String, List<Map<String, dynamic>>>{};
  final _rowsFailed = <String>{};
  DoseLogSummary? _summary;
  bool _loadingSummary = true;
  bool _summaryFailed = false;
  int _logRequest = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<DoseDayPage> _fetchDays({String? before}) =>
      (widget.loadDays ?? MedicationTasks.fetchDoseLogDays)(
        days: _ranges[range],
        before: before,
        problemsOnly: _problemsOnly,
      );

  /// Hôm nay và hôm qua (giờ Việt Nam) mở sẵn, ngày cũ hơn chạm mới mở.
  List<String> get _recent {
    final t =
        widget.today ?? DateTime.now().toUtc().add(const Duration(hours: 7));
    final f = DateFormat('yyyy-MM-dd');
    return [f.format(t), f.format(DateTime(t.year, t.month, t.day - 1))];
  }

  Future<void> _load() async {
    final request = ++_logRequest;
    setState(() {
      _loading = true;
      _loadingMore = false;
      _moreError = null;
      _logFailed = false;
      _loadingSummary = true;
      _summaryFailed = false;
    });
    await Future.wait([
      _loadLog(request),
      _loadSummary(request, _ranges[range]),
    ]);
  }

  Future<void> _loadLog(int request) async {
    try {
      final page = await _fetchDays();
      if (!mounted || request != _logRequest) return;
      final recent = _recent;
      setState(() {
        _days = page.days;
        _next = page.next;
        _hasLog = true;
        _loading = false;
        _rows.clear();
        _rowsFailed.clear();
        _open
          ..clear()
          ..addAll([
            for (final d in page.days)
              if (recent.contains(d.date)) d.date,
          ]);
      });
      for (final date in _open) {
        _loadDay(date);
      }
    } catch (_) {
      if (!mounted || request != _logRequest) return;
      setState(() {
        _loading = false;
        _logFailed = true;
      });
    }
  }

  Future<void> _loadMore() async {
    final cursor = _next;
    if (cursor == null || _loading || _loadingMore || _logFailed) return;
    final request = _logRequest;
    setState(() {
      _loadingMore = true;
      _moreError = null;
    });
    try {
      final page = await _fetchDays(before: cursor);
      if (!mounted || request != _logRequest) return;
      if (page.next == cursor) {
        throw StateError('Dose log cursor did not advance');
      }
      setState(() {
        _days = [..._days, ...page.days];
        _next = page.next;
      });
    } catch (_) {
      if (mounted && request == _logRequest) {
        setState(() => _moreError = 'Chưa tải được thêm ngày.');
      }
    } finally {
      if (mounted && request == _logRequest) {
        setState(() => _loadingMore = false);
      }
    }
  }

  Future<void> _loadDay(String date) async {
    final request = _logRequest;
    setState(() => _rowsFailed.remove(date));
    try {
      final rows = await (widget.loadDay ?? MedicationTasks.fetchDoseLogDay)(
        date,
      );
      if (!mounted || request != _logRequest) return;
      setState(() => _rows[date] = rows);
    } catch (_) {
      if (mounted && request == _logRequest) {
        setState(() => _rowsFailed.add(date));
      }
    }
  }

  void _toggle(String date) {
    final opening = !_open.contains(date);
    setState(() => opening ? _open.add(date) : _open.remove(date));
    if (opening && !_rows.containsKey(date)) _loadDay(date);
  }

  Future<void> _loadSummary(int request, int? days) async {
    try {
      final summary =
          await (widget.loadSummary ?? MedicationTasks.fetchDoseLogSummary)(
            days: days,
          );
      if (!mounted || request != _logRequest) return;
      setState(() {
        _summary = summary;
        _loadingSummary = false;
      });
    } catch (_) {
      if (!mounted || request != _logRequest) return;
      setState(() {
        _summary = null;
        _loadingSummary = false;
        _summaryFailed = true;
      });
    }
  }

  static DoseOutcome _outcomeOf(Map<String, dynamic> d) =>
      d['outcome'] as DoseOutcome? ?? DoseOutcome.upcoming;

  static bool _isProblem(Map<String, dynamic> d) => switch (_outcomeOf(d)) {
    DoseOutcome.late || DoseOutcome.missed || DoseOutcome.skipped => true,
    _ => false,
  };

  static final _dayLabel = DateFormat('dd/MM/yyyy');
  static final _time = DateFormat('HH:mm');

  Widget _entry(Map<String, dynamic> dose) {
    final outcome = _outcomeOf(dose);
    final (label, icon, ink) = switch (outcome) {
      DoseOutcome.onTime => (
        'Đúng giờ',
        PhosphorIconsRegular.check,
        T.greenHover,
      ),
      DoseOutcome.late => ('Uống trễ', PhosphorIconsRegular.clock, T.amber),
      DoseOutcome.missed => ('Bỏ liều', PhosphorIconsRegular.x, T.redDeep),
      DoseOutcome.skipped => ('Bỏ qua', PhosphorIconsRegular.minus, T.n700),
      DoseOutcome.upcoming => (
        'Chưa tới giờ',
        PhosphorIconsRegular.clock,
        T.infoInk,
      ),
    };
    final drug = (dose['medications'] as Map?)?['name']?.toString().trim();
    final scheduled = DateTime.tryParse(dose['scheduled_at']?.toString() ?? '');
    final taken = DateTime.tryParse(dose['taken_at']?.toString() ?? '');
    final time = scheduled == null ? null : _time.format(scheduled);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (time != null) ...[
            Text(
              time,
              semanticsLabel: 'Giờ hẹn $time',
              style: serif(
                14,
                weight: FontWeight.w700,
                color: T.n700,
                height: 1.4,
              ),
            ),
            const SizedBox(width: 14),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  drug == null || drug.isEmpty ? 'Thuốc' : drug,
                  style: serif(15, weight: FontWeight.w600, height: 1.4),
                ),
                if (taken != null &&
                    (outcome == DoseOutcome.onTime ||
                        outcome == DoseOutcome.late))
                  Text(
                    'Đã uống lúc ${_time.format(taken.toUtc().add(const Duration(hours: 7)))}',
                    style: serif(13, color: T.n700, height: 1.4),
                  ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    ExcludeSemantics(child: Icon(icon, size: 15, color: ink)),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        label,
                        style: serif(13, color: ink, weight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _summaryCard(DoseLogSummary summary) {
    final taken = summary.onTime + summary.late;
    final total = taken + summary.notTaken;
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 19;
    return ClinicalSpotlight(
      tint: T.greenTint2,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Liều đã uống',
                      style: serif(14, weight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    if (total == 0)
                      Text(
                        'Chưa có liều tới hạn',
                        style: serif(14, color: T.n700),
                      )
                    else
                      Wrap(
                        spacing: 8,
                        runSpacing: 2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '$taken / $total',
                            style: serif(
                              27,
                              weight: FontWeight.w700,
                              height: 1.2,
                            ),
                          ),
                          Text('liều tới hạn', style: serif(13, color: T.n700)),
                        ],
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              ClinicalIllustration(
                ClinicalArt.doseLog,
                size: largeText ? 56 : 76,
              ),
            ],
          ),
          if (total > 0) ...[
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 9),
              child: Divider(height: 1, color: T.n200),
            ),
            Wrap(
              spacing: 12,
              runSpacing: 6,
              children: [
                Text(
                  '${summary.onTime} đúng giờ',
                  style: serif(13, color: T.greenHover),
                ),
                Text(
                  '${summary.late} uống trễ',
                  style: serif(13, color: T.amber),
                ),
                Text(
                  '${summary.notTaken} không uống',
                  style: serif(13, color: T.n700),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// Một ngày một dòng: "18/11/2026" + "3/4 liều · 1 không uống". Chạm để mở các liều.
  Widget _day(DoseDay day) {
    final open = _open.contains(day.date);
    final taken = day.onTime + day.late;
    final due = taken + day.notTaken;
    final upcoming = day.total - due;
    final recent = _recent;
    final relative = day.date == recent.first
        ? 'Hôm nay'
        : day.date == recent.last
        ? 'Hôm qua'
        : null;
    final line = [
      due == 0 ? '${day.total} liều chưa tới giờ' : '$taken/$due liều',
      if (day.notTaken > 0) '${day.notTaken} không uống',
      if (day.late > 0) '${day.late} trễ',
      if (due > 0 && upcoming > 0) '$upcoming chưa tới giờ',
    ].join(' · ');
    final rows = _rows[day.date];
    final shown = rows == null || !_problemsOnly
        ? rows
        : rows.where(_isProblem).toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: ShellCard(
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              button: true,
              expanded: open,
              child: InkWell(
                key: ValueKey('s49-day-${day.date}'),
                borderRadius: BorderRadius.circular(T.cardRadius),
                onTap: () => _toggle(day.date),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 2,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (relative != null)
                                  Text(
                                    relative,
                                    style: serif(15, weight: FontWeight.w700),
                                  ),
                                Text(
                                  _dayLabel.format(DateTime.parse(day.date)),
                                  style: serif(
                                    relative == null ? 15 : 13,
                                    weight: relative == null
                                        ? FontWeight.w700
                                        : FontWeight.w400,
                                    color: relative == null ? T.ink : T.n700,
                                    height: 1.4,
                                  ),
                                ),
                              ],
                            ),
                            Text(
                              line,
                              style: serif(13, color: T.n700, height: 1.4),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      ExcludeSemantics(
                        child: PhosphorIcon(
                          open
                              ? PhosphorIconsRegular.caretUp
                              : PhosphorIconsRegular.caretDown,
                          size: 18,
                          color: T.n600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (open) ...[
              const Divider(height: 1, color: T.n200),
              if (_rowsFailed.contains(day.date))
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: ConnectionRetry(
                    message: 'Chưa tải được các liều của ngày này.',
                    onRetry: () => _loadDay(day.date),
                  ),
                )
              else if (shown == null)
                const Padding(
                  padding: EdgeInsets.all(14),
                  child: LinearProgressIndicator(
                    semanticsLabel: 'Đang tải các liều',
                  ),
                )
              else if (shown.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Text(
                    'Không có liều để hiển thị.',
                    style: serif(14, color: T.n700),
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Column(
                    children: [
                      for (final (index, row) in shown.indexed) ...[
                        if (index > 0) const Divider(height: 1, color: T.n200),
                        _entry(row),
                      ],
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final logUnavailable =
        _logFailed || (!_hasLog && PageConnection.of(context)?.offline == true);
    final summary = _summary;
    return Screen.slivers(
      masthead: Masthead(
        kicker: '',
        title: 'Nhật ký uống thuốc',
        back: true,
        actions: [
          RoundIconButton(
            PhosphorIconsRegular.filePdf,
            tooltip: 'Xuất báo cáo PDF',
            onTap: () => Navigator.of(context).push(
              ConnectedMaterialPageRoute<void>(
                offlineMessage: 'Kết nối Internet để tải dữ liệu cho báo cáo.',
                builder: (_) =>
                    const HealthReportExportScreen(record: HealthRecord()),
              ),
            ),
          ),
        ],
      ),
      onRefresh: _load,
      bottomSafeArea: true,
      padding: const EdgeInsets.fromLTRB(T.pageH, 8, T.pageH, 20),
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Segmented(
                const ['7 ngày', '30 ngày', 'Tất cả'],
                selected: range,
                onTap: (i) {
                  if (i == range) return;
                  setState(() {
                    range = i;
                    _hasLog = false;
                    _days = [];
                    _next = null;
                    _summary = null;
                  });
                  _load();
                },
              ),
              const SizedBox(height: 16),
              if ((_loading || _loadingSummary) && !logUnavailable)
                const LinearProgressIndicator(
                  semanticsLabel: 'Đang tải nhật ký uống thuốc',
                ),
              if (summary != null)
                _summaryCard(summary)
              else if (_summaryFailed && !logUnavailable)
                ConnectionRetry(
                  message: 'Chưa tải được số liệu uống thuốc.',
                  onRetry: _load,
                ),
              const SizedBox(height: 14),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  Text('Theo ngày', style: serif(17, weight: FontWeight.w700)),
                  FilterChip(
                    label: const Text('Chỉ liều bỏ/trễ'),
                    selected: _problemsOnly,
                    onSelected: (on) {
                      setState(() {
                        _problemsOnly = on;
                        _hasLog = false;
                        _days = [];
                        _next = null;
                      });
                      _load();
                    },
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (logUnavailable)
                ConnectionRetry(
                  message: 'Chưa tải được nhật ký uống thuốc.',
                  onRetry: _load,
                ),
              if (_hasLog && _days.isEmpty && !_loading && !_logFailed)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Text(
                    _problemsOnly
                        ? 'Không có ngày nào bỏ hoặc trễ liều.'
                        : 'Chưa có lịch sử uống thuốc.',
                    style: serif(14, color: T.n700),
                  ),
                ),
            ],
          ),
        ),
        if (_days.isNotEmpty)
          PagedSliverList(
            itemCount: _days.length,
            itemBuilder: (_, index) => _day(_days[index]),
            footer: logUnavailable || _loading
                ? null
                : PageContinuation(
                    key: ValueKey((range, _problemsOnly)),
                    hasMore: _next != null,
                    loading: _loadingMore,
                    error: _moreError,
                    onLoad: _loadMore,
                  ),
          ),
      ],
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
  /// Trang cuối vừa đủ một trang (DFOI-471): hiện "Tải thêm".
  bool _hasMore = false, _loadingMore = false, _failedMore = false;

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
      if (mounted) setState(() { _list = all; _hasMore = all.length == AiChatStore.pageSize; });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _more() async {
    final list = _list;
    if (list == null || list.isEmpty || _loadingMore) return;
    setState(() => _loadingMore = true);
    try {
      final page = await _chat.sessions(before: list.last.updatedAt);
      if (mounted) setState(() { _list = [...?_list, ...page]; _hasMore = page.length == AiChatStore.pageSize; _failedMore = false; });
    } catch (_) {
      if (mounted) setState(() => _failedMore = true);
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<bool> _confirm(String question) async {
    final ok = await showClinicalConfirmation(
      context,
      ClinicalConfirmation(
        title: question,
        message: 'Nội dung đã xóa sẽ không còn trong lịch sử trò chuyện.',
        confirmLabel: 'Xoá',
        cancelLabel: 'Huỷ',
        destructive: true,
      ),
    );
    return ok == true;
  }

  Future<void> _open(AiChatSession s) async {
    if (s.id != _chat.sessionId && !await _chat.open(s.id, title: s.title)) {
      toast('Không mở được cuộc trò chuyện. Thử lại sau.', error: true);
      return;
    }
    if (!mounted) return;
    final navigator = Navigator.of(context);
    if (ModalRoute.of(context)?.settings.arguments == 'fromAssistant' && navigator.canPop()) {
      navigator.pop();
    } else {
      navigator.pushReplacementNamed('s28');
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

  Widget _row(AiChatSession session, {required bool showTime, required bool divider}) {
    final date = session.updatedAt;
    final current = session.id == _chat.sessionId;
    final timestamp = showTime
        ? '${_two(date.hour)}:${_two(date.minute)}'
        : '${_two(date.day)}/${_two(date.month)}/${date.year}';
    final preview = session.preview?.trim();
    final hasPreview = preview != null && preview.isNotEmpty;
    return Dismissible(
      key: Key('s50-${session.id}'),
      direction: DismissDirection.endToStart,
      confirmDismiss: (_) => _delete(session.id),
      onDismissed: (_) => setState(() {
        _list = _list?.where((item) => item.id != session.id).toList();
      }),
      background: Container(
        color: T.redTint,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        child: const Icon(PhosphorIconsRegular.trash, size: 22, color: T.red),
      ),
      child: Semantics(
        button: true,
        selected: current,
        customSemanticsActions: {
          const CustomSemanticsAction(label: 'Xoá cuộc trò chuyện'): () async {
            if (await _delete(session.id) && mounted) {
              setState(() => _list = _list?.where((item) => item.id != session.id).toList());
            }
          },
        },
        child: Material(
          color: current ? T.greenTint : T.shell,
          child: InkWell(
            onTap: () => _open(session),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: T.pageH),
              child: Container(
                constraints: const BoxConstraints(minHeight: 64),
                padding: const EdgeInsets.symmetric(vertical: 14),
                decoration: BoxDecoration(
                  border: divider ? const Border(bottom: BorderSide(color: T.line)) : null,
                ),
                child: Row(children: [
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(
                      session.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: serif(16, weight: FontWeight.w600, height: 1.3),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      hasPreview ? preview : timestamp,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: serif(14, color: T.n700, height: 1.35),
                    ),
                  ])),
                  const SizedBox(width: 16),
                  if (hasPreview) ...[
                    Text(timestamp, style: serif(12, color: T.n700)),
                    const SizedBox(width: 8),
                  ],
                  Icon(current ? PhosphorIconsRegular.check : PhosphorIconsRegular.caretRight,
                      size: 16, color: current ? T.green : T.n700),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _groups(List<AiChatSession> sessions) {
    final today = DateUtils.dateOnly(DateTime.now());
    final recent = DateTime(today.year, today.month, today.day - 7);
    final groups = <String, List<AiChatSession>>{};
    final sorted = [...sessions]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    for (final session in sorted) {
      final day = DateUtils.dateOnly(session.updatedAt);
      final label = DateUtils.isSameDay(day, today)
          ? 'Hôm nay'
          : day.isBefore(recent) ? 'Cũ hơn' : '7 ngày qua';
      (groups[label] ??= []).add(session);
    }
    return [
      for (final entry in groups.entries) ...[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(T.pageH, 22, T.pageH, 8),
            child: Semantics(
              header: true,
              child: Text(entry.key, style: serif(14, weight: FontWeight.w600, color: T.n700)),
            ),
          ),
        ),
        SliverList.builder(
          itemCount: entry.value.length,
          itemBuilder: (_, index) => _row(
            entry.value[index],
            showTime: entry.key == 'Hôm nay',
            divider: index < entry.value.length - 1,
          ),
        ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final sessions = _list;
    return Scaffold(
      backgroundColor: T.shell,
      appBar: AppBar(
        backgroundColor: T.shell,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 0,
        centerTitle: false,
        leading: IconButton(
          tooltip: 'Quay lại',
          icon: const Icon(PhosphorIconsRegular.caretLeft, size: 22),
          onPressed: () => Navigator.of(context).canPop() ? back(context) : goRoot(context, 's28'),
        ),
        title: Text('Lịch sử trò chuyện', style: serif(18, weight: FontWeight.w600)),
        bottom: const PreferredSize(preferredSize: Size.fromHeight(1), child: Divider(height: 1)),
        actions: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 8),
            child: ClinicalIllustration(ClinicalArt.assistant, size: 36),
          ),
          if (sessions != null && sessions.isNotEmpty)
            PopupMenuButton<bool>(
              tooltip: 'Tuỳ chọn lịch sử',
              icon: const Icon(PhosphorIconsRegular.dotsThree, size: 24),
              onSelected: (_) => _deleteAll(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: true,
                  child: Text('Xoá toàn bộ lịch sử', style: serif(15, color: T.red)),
                ),
              ],
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: switch (sessions) {
          _ when _failed => Center(
              child: Padding(
                padding: const EdgeInsets.all(T.pageH),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text('Không tải được lịch sử trò chuyện.', textAlign: TextAlign.center, style: serif(16)),
                  TextButton(onPressed: _reload, child: const Text('Thử lại')),
                ]),
              ),
            ),
          null => const Center(child: CircularProgressIndicator(color: T.green, strokeWidth: 2)),
          [] => Center(
              child: Padding(
                padding: const EdgeInsets.all(T.pageH),
                child: Text('Chưa có cuộc trò chuyện nào.',
                    textAlign: TextAlign.center, style: serif(16, color: T.n700)),
              ),
            ),
          _ => CustomScrollView(slivers: [
              ..._groups(sessions),
              SliverToBoxAdapter(
                child: PageContinuation(
                  key: const ValueKey('s50-more'),
                  hasMore: _hasMore,
                  loading: _loadingMore,
                  onLoad: _more,
                  endLabel: null,
                  error: _failedMore ? 'Chưa tải được trang tiếp theo.' : null,
                ),
              ),
              const SliverPadding(padding: EdgeInsets.only(bottom: 24)),
            ]),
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
  /// The 5 s poll reads quietly: buttons stay usable while it runs (Fu 18/11: actions kept switching off
  /// every few seconds). A changed group or member list still resets the screen when the read lands.
  @override
  void familyPolled() {
    if (_live) _load(quiet: true);
  }
  @override
  void familyAccountChanged() {
    if (_live) setState(() => _load(force: true));
  }
  @override
  void familyMembershipChanged() {
    if (_live) setState(() => _load(force: true));
  }
  List<dynamic>? _data;
  Object? _loadError;
  bool _loading = false;
  bool _quietLoading = false; // the read in flight is a background poll
  int _read = 0;
  String? _loadAccount;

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

  void _load({bool force = false, bool quiet = false}) {
    if (!_live) return;
    final account = _currentAccount;
    if (_loadAccount != account) {
      _data = null;
    } else if (_loading && !force && (quiet || !_quietLoading)) {
      return; // Coalesce slow polling/resume reads; a real reload supersedes a background poll.
    }
    _loadAccount = account;
    _loading = true;
    _quietLoading = quiet;
    // A background poll keeps an earlier error on screen until a read succeeds.
    if (!quiet) _loadError = null;
    final read = ++_read;
    Future<List<dynamic>>.sync(() => widget.load?.call() ?? _readData()).then((data) {
      if (!mounted || read != _read || account != _currentAccount) return;
      setState(() {
        _data = data;
        _loadError = null;
        _loading = false;
        _quietLoading = false;
      });
    }, onError: (Object error, StackTrace stack) {
      if (!mounted || read != _read || account != _currentAccount) return;
      setState(() {
        _loadError = error;
        _loading = false;
        _quietLoading = false;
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

  /// 130 (DFOI-439): host grants or revokes "phó nhóm" for one member, after one confirm.
  Future<void> _toggleDeputy((FamilyRelationshipsModel, UsersModel) m) async {
    final account = _currentAccount;
    final grant = memberDeputy[m.$1] != true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(grant ? 'Đặt ${m.$2.fullName} làm phó nhóm?' : 'Bỏ quyền phó nhóm của ${m.$2.fullName}?',
            style: serif(18, weight: FontWeight.w700)),
        content: Text(grant ? deputyPowersText : 'Người này trở lại là thành viên thường và không còn xem hay sửa thuốc của người khác.',
            style: serif(14, height: 1.45)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text('Hủy', style: serif(15, color: T.n600))),
          TextButton(
              key: const ValueKey('deputy-confirm'),
              onPressed: () => Navigator.pop(c, true),
              child: Text(grant ? 'Đặt phó nhóm' : 'Bỏ quyền', style: serif(15, color: T.green, weight: FontWeight.w700))),
        ],
      ),
    );
    if (ok != true || account != _currentAccount) return;
    try {
      await setMemberDeputy(m.$1.id, grant);
      if (mounted) {
        toast(grant ? 'Đã đặt ${m.$2.fullName} làm phó nhóm.' : 'Đã bỏ quyền phó nhóm.');
        setState(() => _load(force: true));
      }
    } catch (e) {
      if (mounted) toast(authErrorText(e), error: true);
    }
  }

  Future<void> _removeMember((FamilyRelationshipsModel, UsersModel) m) async {
    final account = _currentAccount;
    final confirm = await showClinicalConfirmation(
      context,
      ClinicalConfirmation(
        title: 'Xóa thành viên khỏi nhóm?',
        message: '${m.$2.fullName} sẽ mất quyền truy cập vào nhóm gia đình.',
        confirmLabel: 'Xóa',
        destructive: true,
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

  Future<void> _disband(FamilyGroup tg) async {
    final account = _currentAccount;
    final sure = await showClinicalConfirmation(
      context,
      ClinicalConfirmation(
        title: 'Giải tán nhóm "${tg.name}"?',
        message: 'Mọi thành viên sẽ rời nhóm ngay và không thể hoàn tác.\n\n$disbandWarningText',
        confirmLabel: 'Giải tán',
        confirmKey: const ValueKey('disband-confirm'),
        destructive: true,
      ),
    );
    if (sure != true || !mounted || account != _currentAccount) return;
    try {
      await disbandFamilyGroup(tg.id);
      if (mounted) goRoot(context, 's11');
    } catch (e) {
      if (mounted) toast(authErrorText(e), error: true);
    }
  }

  Future<void> _leaveGroup(Map<String, dynamic> joined) async {
    final account = familyAccountId;
    final members = joined['members'] as List<(FamilyRelationshipsModel, UsersModel)>;
    final mine = members.where((m) => m.$2.id == account).firstOrNull;
    if (mine == null) {
      familyChanged();
      return;
    }
    final ok = await showClinicalConfirmation(
      context,
      ClinicalConfirmation(
        title: 'Rời nhóm?',
        message: 'Bạn sẽ rời nhóm ngay và kết thúc quyền lợi dùng chung. Dữ liệu sức khỏe của bạn vẫn được giữ.',
        confirmLabel: 'Rời nhóm',
        destructive: true,
      ),
    );
    if (ok != true || !mounted) return;
    try {
      ensureFamilyAccount(account);
      await removeFamilyMember(mine.$1.id);
      if (mounted) goRoot(context, 's11');
    } catch (e) {
      if (mounted) toast(authErrorText(e), error: true);
    }
  }

  Future<void> _revoke(FamilyInvitesModel invite) async {
    try {
      await revokeInvite(invite.id);
      if (mounted) setState(() => _load(force: true));
    } catch (e) {
      if (mounted) toast(authErrorText(e), error: true);
    }
  }

  Widget _masthead(BuildContext context) => ColoredBox(
        color: T.shell,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            child: Row(children: [
              IconButton(
                tooltip: 'Quay lại',
                icon: const Icon(PhosphorIconsRegular.caretLeft, size: 22, color: T.ink),
                onPressed: () => Navigator.of(context).canPop() ? back(context) : goRoot(context, 's11'),
              ),
              const SizedBox(width: 4),
              Expanded(child: Text('Nhóm gia đình', style: serif(18, weight: FontWeight.w600))),
            ]),
          ),
          const Divider(height: 1, color: T.n200),
        ]),
      );

  Widget _settingsCard(List<Widget> rows) => Material(
        color: T.shell,
        borderRadius: BorderRadius.circular(T.cardRadius),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows),
        ),
      );

  Widget _summary(String name, String role, String detail, {bool frozen = false}) => ClinicalSpotlight(
        tint: frozen ? T.amberTint : T.greenTint,
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const ClinicalIllustration(ClinicalArt.family, size: 48),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, style: serif(24, weight: FontWeight.w600, height: 1.2)),
            const SizedBox(height: 5),
            Text(detail, style: serif(14, color: T.n700, height: 1.4)),
            const SizedBox(height: 4),
            Row(mainAxisSize: MainAxisSize.min, children: [
              if (role == 'Chủ nhóm' || role == 'Phó nhóm') ...[
                // Chủ nhóm vương miện vàng, phó nhóm vương miện bạc.
                Icon(PhosphorIconsFill.crown,
                    key: ValueKey(role == 'Chủ nhóm' ? 'family-host-crown' : 'family-deputy-crown'),
                    size: 18,
                    color: role == 'Chủ nhóm' ? T.amber : T.n500),
                const SizedBox(width: 6),
              ],
              role == 'Chủ nhóm'
                  ? Tag(role, bg: frozen ? T.shell : T.amberTint, fg: T.amber)
                  : Tag(role, bg: T.shell, fg: T.green),
            ]),
            if (frozen) ...[
              const SizedBox(height: 8),
              Text('Nhóm đang tạm khoá', style: serif(14, color: T.amber, weight: FontWeight.w600)),
            ],
          ])),
        ]),
      );

  Widget _members(List<(FamilyRelationshipsModel, UsersModel)> group, {required bool canAct}) {
    final sectioned = group.any((member) => memberSection[member.$1] != null);
    return _settingsCard([
      for (final (section, people) in groupBySection(group, (member) => memberSection[member.$1])) ...[
        if (sectioned)
          Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 2),
            child: Text(section, style: serif(13, weight: FontWeight.w600, color: T.n700)),
          ),
        for (final (index, member) in people.indexed)
          HairlineRow(
            key: ValueKey('member-${member.$1.id}'),
            leading: Avatar(initials(member.$2.fullName), size: 40, url: member.$2.avatarUrl),
            title: member.$2.fullName,
            subtitle: '${member.$1.relationship ?? 'Thành viên'}'
                '${memberDeputy[member.$1] == true ? ' · Phó nhóm' : ''}'
                '${memberLocked[member.$1] == true ? ' · Tạm khoá' : ''}',
            divider: index < people.length - 1,
            onTap: canAct ? () => _setSection(member.$1, group) : null,
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              if (memberDeputy[member.$1] == true)
                const Icon(PhosphorIconsFill.crown,
                    key: ValueKey('family-deputy-crown'), size: 18, color: T.n500, semanticLabel: 'Phó nhóm'),
              PopupMenuButton<String>(
              tooltip: 'Tuỳ chọn cho ${member.$2.fullName}',
              enabled: canAct,
              icon: const Icon(PhosphorIconsRegular.dotsThree, size: 22, color: T.n700),
              onSelected: (action) {
                switch (action) {
                  case 'section': _setSection(member.$1, group);
                  case 'deputy': _toggleDeputy(member);
                  case 'remove': _removeMember(member);
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'section', child: Text('Xếp vào nhóm nhỏ')),
                PopupMenuItem(
                  key: ValueKey('deputy-${member.$1.id}'),
                  value: 'deputy',
                  child: Text(memberDeputy[member.$1] == true ? 'Bỏ quyền phó nhóm' : 'Đặt làm phó nhóm'),
                ),
                PopupMenuItem(value: 'remove', child: Text('Xóa thành viên', style: serif(15, color: T.red))),
              ],
            ),
            ]),
          ),
      ],
    ]);
  }

  Widget _exitAction(String title, String? detail, VoidCallback? onTap) =>
      Padding(
        padding: const EdgeInsets.only(top: 28),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (detail != null) ...[
            Text(detail, style: serif(14, color: T.n700, height: 1.45)),
            const SizedBox(height: 12),
          ],
          SecondaryButton(title, border: T.n300, text: onTap == null ? T.n500 : T.red, onTap: onTap),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    if (!_live) {
      return Screen(
        masthead: _masthead(context),
        body: _summary('Gia đình bà Lan', 'Chủ nhóm', '4/6 thành viên'),
      );
    }
    final data = _data;
    if (data == null) {
      return Screen(
        key: ValueKey(_loadAccount),
        masthead: _masthead(context),
        body: _loadError == null
            ? const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
            : _settingsCard([
                const SizedBox(height: 12),
                Text(authErrorText(_loadError!), style: serif(15, color: T.n700)),
                SecondaryButton('Thử lại', onTap: familyChanged),
              ]),
      );
    }
    final canAct = (!_loading || _quietLoading) && _loadError == null && _loadAccount == _currentAccount;
    final hosted = data[0] as List<(FamilyRelationshipsModel, UsersModel)>;
    final joined = data[1] as Map<String, dynamic>?;
    final invite = data[2] as FamilyInvitesModel?;
    final groups = data[3] as List<FamilyGroup>;
    final alertMinutes = data[4] as int?;
    final tg = groups.isEmpty ? null : groups.firstWhere((g) => g.id == selectedGroupId, orElse: () => groups.first);
    final group = hosted.where((member) => memberGroup[member.$1] == tg?.id).toList();

    return Screen(
      key: ValueKey((_loadAccount, tg?.id ?? joined?['groupId'], tg != null)),
      masthead: _masthead(context),
      bottomSafeArea: true,
      padding: const EdgeInsets.fromLTRB(T.pageH, 18, T.pageH, 20),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_loadError != null) ...[
            _settingsCard([
              const SizedBox(height: 12),
              Text('Chưa cập nhật được thông tin nhóm.', style: serif(14, color: T.n700)),
              SecondaryButton('Thử lại', onTap: familyChanged),
            ]),
            const SizedBox(height: 14),
          ],
          if (tg != null) ...[
            _summary(tg.name, 'Chủ nhóm', '${tg.memberCount}/${tg.capacity} thành viên', frozen: tg.frozen),
            const SectionLabel('Thiết lập nhóm'),
            _settingsCard([
              if (alertMinutes != null)
                HairlineRow(
                  leading: const Icon(PhosphorIconsRegular.bellRinging, size: 22, color: T.ink),
                  title: 'Cảnh báo bỏ liều',
                  subtitle: 'Sau $alertMinutes phút',
                  chevron: true,
                  onTap: canAct ? () => _pickAlertMinutes(tg.id, alertMinutes) : null,
                ),
              HairlineRow(
                leading: const Icon(PhosphorIconsRegular.creditCard, size: 22, color: T.ink),
                title: 'Quyền dùng gói của thành viên',
                chevron: true,
                divider: false,
                onTap: () => go(context, 's62'),
              ),
            ]),
            if (invite != null && invite.status == 'pending') ...[
              const SectionLabel('Lời mời'),
              _settingsCard([
                HairlineRow(
                  leading: const Icon(PhosphorIconsRegular.link, size: 22, color: T.ink),
                  title: 'Mã mời ${invite.token}',
                  subtitle: 'Hết hạn ${inviteExpiryText(invite.expiresAt)}',
                  divider: false,
                  trailing: TextButton(
                    onPressed: canAct ? () => _revoke(invite) : null,
                    style: TextButton.styleFrom(foregroundColor: T.red),
                    child: const Text('Thu hồi'),
                  ),
                ),
              ]),
            ],
            if (group.isNotEmpty) ...[
              const SectionLabel('Thành viên'),
              _members(group, canAct: canAct),
            ],
            // Cảnh báo giải tán chỉ hiện trong hộp xác nhận, không lặp ở cuối trang.
            _exitAction('Giải tán nhóm', null, canAct ? () => _disband(tg) : null),
          ] else if (joined != null) ...[
            _summary(
              joined['groupName'] as String? ?? 'Nhà ${(joined['caregiver'] as UsersModel).fullName}',
              joined['isDeputy'] == true ? 'Phó nhóm' : 'Thành viên',
              'Chủ nhóm: ${(joined['caregiver'] as UsersModel).fullName}',
            ),
            if (joined['isDeputy'] == true) ...[
              const SizedBox(height: 14),
              Panel(
                key: const ValueKey('deputy-powers'),
                bg: T.shell,
                child: Text('Bạn là phó nhóm. $deputyPowersText', style: serif(14, color: T.n800)),
              ),
              const SizedBox(height: 10),
              SecondaryButton('Mời thành viên', onTap: canAct ? () => go(context, 's12') : null),
            ],
            _exitAction(
              'Rời nhóm',
              'Rời nhóm có hiệu lực ngay sau khi xác nhận. Dữ liệu sức khỏe của bạn vẫn được giữ.',
              canAct ? () => _leaveGroup(joined) : null,
            ),
          ] else
            _settingsCard([
              const SizedBox(height: 14),
              Text('Bạn chưa tham gia nhóm nào.', style: serif(16, color: T.n700)),
              const SizedBox(height: 10),
              SecondaryButton('Tham gia bằng mã mời', onTap: () => go(context, 's99')),
              const SizedBox(height: 10),
            ]),
        ],
      ),
    );
  }
}

// 53 · Tài khoản & bảo mật (UC-08 đổi mật khẩu, 21 gỡ Google). Xuất dữ liệu và xoá tài khoản đã bỏ (18/11/2026).
class S53 extends StatefulWidget {
  /// Chỉ test truyền vào.
  final Future<AccountSecurity> Function()? load;
  const S53({super.key, this.load});
  @override
  State<S53> createState() => _S53State();
}

class _S53State extends State<S53> {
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
    final ok = await showClinicalConfirmation(
      context,
      ClinicalConfirmation(
        title: 'Gỡ liên kết Google?',
        message: 'Sau khi gỡ liên kết, bạn đăng nhập bằng email và mật khẩu.',
        confirmLabel: 'Gỡ liên kết',
        destructive: true,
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
          onBack: () => Navigator.of(context).canPop() ? back(context) : goRoot(context, 's44')),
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

  Future<void> _signOutOtherDevices() async {
    final confirmed = await showClinicalConfirmation(
      context,
      const ClinicalConfirmation(
        title: 'Đăng xuất các thiết bị khác?',
        message: 'Thiết bị này giữ phiên đăng nhập. Trên những thiết bị khác, bạn sẽ cần đăng nhập lại.',
        confirmLabel: 'Đăng xuất',
        destructive: true,
      ),
    );
    if (confirmed == true && mounted && !_busy) {
      await _run(signOutOtherDevices, 'Đã đăng xuất các thiết bị khác.');
    }
  }

  Widget _body(AccountSecurity d) {
    final phone = d.phone;
    final hasPhone = phone != null && phone.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ClinicalPageIntro(
          title: 'Quản lý quyền truy cập',
          description: 'Cập nhật cách đăng nhập và quản lý phiên đang mở trên thiết bị khác.',
          icon: PhosphorIconsRegular.shieldCheck,
        ),
        const SectionLabel('ĐĂNG NHẬP'),
        ShellCard(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Column(children: [
            HairlineRow(
              leading: const ClinicalGlyph(PhosphorIconsRegular.envelopeSimple),
              title: 'Email',
              subtitle: d.email ?? 'Chưa có email',
            ),
            HairlineRow(
              leading: const ClinicalGlyph(PhosphorIconsRegular.phone),
              title: 'Số điện thoại',
              subtitle: hasPhone ? '${displayPhone(phone)}\nĐã xác thực' : 'Chưa có số điện thoại',
              chevron: true,
              onTap: _busy ? null : () => Navigator.of(context).pushNamed('s61',
                  arguments: hasPhone ? null : 'add').then((_) => _load()),
            ),
            HairlineRow(
              leading: const ClinicalGlyph(PhosphorIconsRegular.lockKey),
              title: 'Đổi mật khẩu',
              subtitle: 'Mật khẩu đăng nhập bằng email',
              chevron: true,
              onTap: _busy ? null : () => go(context, 's45', 'change'),
            ),
            HairlineRow(
              leading: const ClinicalGlyph(PhosphorIconsRegular.googleLogo),
              title: 'Liên kết Google',
              subtitle: d.google == null ? 'Chưa liên kết' : (d.googleEmail ?? 'Đã liên kết'),
              divider: false,
            ),
            if (d.google != null)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: _busy ? null : () => _unlinkGoogle(d),
                  child: const Text('Gỡ liên kết'),
                ),
              ),
          ]),
        ),
        if (d.google == null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
            child: Text('Dùng tài khoản Google có cùng địa chỉ email để liên kết.',
                style: serif(13, color: T.n700, height: 1.45)),
          ),
        const SectionLabel('THIẾT BỊ ĐĂNG NHẬP'),
        ShellCard(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Column(children: [
            const HairlineRow(
              leading: ClinicalGlyph(PhosphorIconsRegular.deviceMobile),
              title: 'Thiết bị này',
              subtitle: 'Đang đăng nhập',
            ),
            HairlineRow(
              leading: const ClinicalGlyph(PhosphorIconsRegular.signOut),
              title: 'Đăng xuất các thiết bị khác',
              subtitle: 'Giữ đăng nhập trên máy này',
              chevron: true,
              divider: false,
              onTap: _busy ? null : _signOutOtherDevices,
            ),
          ]),
        ),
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
      scrollable: true,
      title: Text('Báo khi uống trễ', style: serif(18, weight: FontWeight.w700)),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Thành viên chưa uống thuốc sau bao nhiêu phút thì báo bạn?', style: serif(14, height: 1.4)),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var i = 0; i <= alertMinutePresets.length; i++)
              ChoiceChip(
                label: Text(i == alertMinutePresets.length ? 'Khác' : '${alertMinutePresets[i]} phút'),
                selected: _pick == i,
                onSelected: (_) => setState(() { _pick = i; _bad = false; }),
              ),
          ],
        ),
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
