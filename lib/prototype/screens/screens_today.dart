// Group D — Hôm nay & Theo dõi (screens 14–17).
import 'package:flutter/material.dart';
import '../../core/network/page_connection.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/models/daily_tips_model.dart';
import '../../features/auth/auth_service.dart' as auth;
import '../../features/family/family_service.dart' show MemberToday, loadFamilyToday;
import '../../features/profile/profile_service.dart' show initials, profileLive;
import '../../features/rx/medication_tasks.dart';
import '../../screens/daily_tips/daily_tip_card.dart';
import '../../screens/daily_tips/daily_tip_detail_screen.dart';
import '../../screens/daily_tips/daily_tip_repository.dart';
import '../../screens/daily_tips/daily_tip_service.dart';
import '../design.dart';
import '../../features/notifications/inbox_view.dart' show NotificationBell;
import '../customer_tab_activity.dart';

// 14 · Trang chủ · Timeline (Today). App home. Tab: Hôm nay.
class S14 extends StatefulWidget {
  const S14({super.key, this.dailyTipController, this.loadDoses});

  final DailyTipController? dailyTipController;

  /// Chỉ test truyền vào; app đọc [MedicationTasks.fetchToday].
  final Future<List<TodayDose>> Function()? loadDoses;

  @override
  State<S14> createState() => _S14State();
}

class _S14State extends State<S14> with WidgetsBindingObserver, CustomerTabRefresh<S14> {
  @override
  Future<void> refreshTab() => Future.wait([
    _loadDoses(), _dailyTipController.load(quiet: true),
  ]);
  late final DailyTipController _dailyTipController;
  late final bool _ownsDailyTipController;
  List<TodayDose>? _doses;
  bool _dosesFailed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ownsDailyTipController = widget.dailyTipController == null;
    _dailyTipController = widget.dailyTipController ?? _createDailyTipController();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _dailyTipController.load();
      if (mounted) _loadDoses();
    });
  }

  Future<void> _loadDoses() async {
    final load = widget.loadDoses ??
        (auth.supabaseReady ? MedicationTasks.fetchToday : () async => <TodayDose>[]);
    try {
      final doses = await load();
      if (mounted) setState(() { _doses = doses; _dosesFailed = false; });
    } catch (_) {
      if (mounted) setState(() => _dosesFailed = _doses == null);
    }
  }

  Future<void> _markTaken(List<TodayDose> doses) async {
    await showS15(context, doses);
    if (mounted) _loadDoses();
  }

  DailyTipController _createDailyTipController() {
    final DailyTipRepository repository = auth.supabaseReady
        ? SupabaseDailyTipRepository(Supabase.instance.client)
        : const _UnavailableDailyTipRepository();
    return DailyTipController(
      DailyTipService(
        repository: repository,
        cache: SharedPreferencesDailyTipCache(),
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && tabVisible) {
      _dailyTipController.onAppResumed();
      // Chuông S25 ghi liều khi app ở nền; quay lại thì timeline phải theo kịp.
      _loadDoses();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_ownsDailyTipController) _dailyTipController.dispose();
    super.dispose();
  }

  /// [showTime] = false cho dòng thứ hai trở đi của một nhóm cùng giờ.
  Widget _dose(BuildContext context, TodayDose dose, DateTime now, {bool showTime = true}) {
    final outcome = dose.outcomeAt(now);
    final due = dose.canMarkAt(now);
    final overdue = due && outcome == DoseOutcome.missed;
    Widget right;
    if (dose.isTaken) {
      right = Row(mainAxisSize: MainAxisSize.min, children: [
        PhosphorIcon(PhosphorIconsDuotone.checkCircle, size: 18, color: T.green),
        const SizedBox(width: 6),
        Text(outcome == DoseOutcome.late ? 'Đã uống · trễ' : 'Đã uống',
            style: serif(12.5, color: T.green, weight: FontWeight.w600)),
      ]);
    } else if (dose.isSkipped) {
      right = Text('Đã bỏ qua', style: serif(12.5, color: T.n500));
    } else if (due) {
      right = GestureDetector(
        onTap: () => _markTaken([dose]),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(color: T.green, borderRadius: BorderRadius.circular(2)),
          child: Text('Đã uống', style: serif(12.5, weight: FontWeight.w600, color: T.ground)),
        ),
      );
    } else {
      right = Text('Chưa đến', style: serif(12.5, color: T.n500));
    }
    final row = Container(
      padding: EdgeInsets.fromLTRB(due ? T.pageH : 0, 12, due ? T.pageH : 0, 12),
      decoration: BoxDecoration(
        color: due ? (overdue ? T.redTint : T.greenTint) : null,
        border: Border(bottom: BorderSide(color: due ? T.ink : T.n300, width: 1)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 46,
            child: Text(showTime ? dose.time : '',
                style: serif(14, weight: FontWeight.w600, color: overdue ? T.red : (due ? T.green : T.n700), spacing: 0.2)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(dose.name, style: serif(15, weight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(overdue ? '${dose.meta} · quá giờ' : dose.meta,
                    style: serif(12, color: overdue ? T.red : T.n700)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          right,
        ],
      ),
    );
    return due ? bleed(context, row) : row;
  }

  /// Đầu nhóm khi nhiều thuốc cùng giờ còn chờ uống: một nút ghi cả nhóm.
  Widget _groupHeader(BuildContext context, String time, List<TodayDose> markable) {
    final overdue = markable.any((d) => d.outcomeAt(DateTime.now()) == DoseOutcome.missed);
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 2),
      child: Row(children: [
        Expanded(
          child: microLabel('$time · ${markable.length} THUỐC CHƯA UỐNG', color: overdue ? T.red : T.green),
        ),
        GestureDetector(
          onTap: () => _markTaken(markable),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(border: Border.all(color: T.green), borderRadius: BorderRadius.circular(2)),
            child: Text('Uống cả ${markable.length}', style: serif(12.5, weight: FontWeight.w600, color: T.green)),
          ),
        ),
      ]),
    );
  }

  /// Gộp các cữ cùng giờ (RPC đã sắp theo giờ). Nhóm có từ hai thuốc còn chờ thì có
  /// đầu nhóm "Uống cả N"; giờ chỉ in ở dòng đầu nhóm.
  List<Widget> _doseGroups(BuildContext context, List<TodayDose> doses, DateTime now) {
    final groups = <String, List<TodayDose>>{};
    for (final d in doses) {
      groups.putIfAbsent(d.time, () => []).add(d);
    }
    return [
      for (final MapEntry(key: time, value: group) in groups.entries) ...[
        if (group.where((d) => d.canMarkAt(now)).length >= 2)
          _groupHeader(context, time, group.where((d) => d.canMarkAt(now)).toList()),
        for (var i = 0; i < group.length; i++) _dose(context, group[i], now, showTime: i == 0),
      ],
    ];
  }

  static const _weekdays = ['THỨ HAI', 'THỨ BA', 'THỨ TƯ', 'THỨ NĂM', 'THỨ SÁU', 'THỨ BẢY', 'CHỦ NHẬT'];

  String get _greeting {
    final user = auth.supabaseReady ? Supabase.instance.client.auth.currentUser : null;
    final name = user?.userMetadata?['full_name']?.toString().trim() ?? '';
    // Tên gọi là chữ cuối: "Nguyễn Thị Lan" → "Lan".
    return name.isEmpty ? 'Chào bạn' : 'Chào ${name.split(RegExp(r'\s+')).last}';
  }

  List<Widget> _timeline(BuildContext context, DateTime now) {
    final doses = _doses;
    if (doses == null) {
      return [
        if (_dosesFailed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Row(children: [
              Expanded(child: Text('Chưa tải được lịch hôm nay.', style: serif(14, color: T.n600))),
              GestureDetector(
                onTap: () {
                  setState(() => _dosesFailed = false);
                  _loadDoses();
                },
                child: Text('Thử lại',
                    style: serif(14, weight: FontWeight.w600, color: T.green, decoration: TextDecoration.underline)),
              ),
            ]),
          )
        else
          const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator())),
      ];
    }
    if (doses.isEmpty) {
      return [
        GestureDetector(
          onTap: () => go(context, 's18'),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text('Hôm nay không có liều nào. Thêm thuốc ở mục Đơn thuốc.',
                style: serif(14, color: T.n600, height: 1.45)),
          ),
        ),
      ];
    }
    // Tuân thủ hôm nay: đã uống / số cữ đã tới hạn — cữ chưa tới giờ không kéo tỉ lệ xuống.
    final settled = doses.where((d) => d.outcomeAt(now) != DoseOutcome.upcoming).toList();
    final taken = settled.where((d) => d.isTaken).length;
    final ratio = settled.isEmpty ? 1.0 : taken / settled.length;
    return [
      Row(children: [
        Text(settled.isEmpty ? 'Chưa tới cữ nào' : '${(ratio * 100).round()}% tuân thủ',
            style: serif(13, weight: FontWeight.w600, color: ratio < 1 ? T.red : T.green)),
      ]),
      const SizedBox(height: 8),
      Stack(children: [
        Container(height: 3, color: T.n300),
        FractionallySizedBox(widthFactor: settled.isEmpty ? 0 : ratio, child: Container(height: 3, color: T.green)),
      ]),
      const SizedBox(height: 8),
      ..._doseGroups(context, doses, now),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final doses = _doses;
    return Screen(
      tab: 's14',
      onRefresh: refreshPage,
      masthead: Masthead(
        kicker: 'HÔM NAY · ${_weekdays[now.weekday - 1]} '
            '${now.day.toString().padLeft(2, '0')}.${now.month.toString().padLeft(2, '0')}',
        title: _greeting,
        trailing: doses == null || doses.isEmpty
            ? null
            : '${doses.where((d) => d.isTaken).length}/${doses.length} LIỀU',
        actions: [NotificationBell(onTap: () => go(context, 's59'))],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: () => go(context, 's23'),
            child: Panel(
              bg: T.redTint,
              border: T.red,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Expanded(child: microLabel('CẢNH BÁO XUNG ĐỘT · UC-46', color: T.red)),
                    PhosphorIcon(PhosphorIconsDuotone.arrowRight, size: 18, color: T.red),
                  ]),
                  const SizedBox(height: 6),
                  Text('Amoxicillin vừa thêm có thể xung đột với dị ứng Penicillin của bạn.',
                      style: serif(13.5, color: T.redDeep, height: 1.45)),
                ],
              ),
            ),
          ),
          const SectionLabel('TIMELINE HÔM NAY', trailing: null),
          ..._timeline(context, now),
          const InkRule(top: 20, bottom: 4),
          HairlineRow(
            leading: PhosphorIcon(PhosphorIconsDuotone.heartbeat, size: 22, color: T.green),
            title: 'Ghi chỉ số hôm nay',
            subtitle: 'Huyết áp · đường huyết — chưa ghi hôm nay',
            chevron: true,
            onTap: () => go(context, 's40'),
          ),
          const SizedBox(height: 16),
          DailyTipCard(
            controller: _dailyTipController,
            onOpen: () {
              final tip = _dailyTipController.tip;
              if (tip == null) return;
              Navigator.of(context).push(
                ConnectedMaterialPageRoute<void>(
                  offlineMessage: 'Bạn vẫn có thể đọc mẹo sức khỏe đã tải.',
                  builder: (_) => DailyTipDetailScreen(
                    tip: tip,
                    displayDate: _dailyTipController.displayDate,
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

// 15 · Ghi nhận đã uống — bottom sheet over scrim. Mở ra là ghi ngay các liều được
// chọn (một liều, hoặc cả nhóm cùng giờ từ "Uống cả N"), sheet báo kết quả.
// "Ghi nhầm? Hoàn tác" trả cữ về chưa uống; "Bỏ qua liều này" (chỉ khi một liều)
// đổi thành SKIPPED.
Future<void> showS15(BuildContext context, List<TodayDose> doses) => Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: false,
        barrierColor: T.scrim,
        pageBuilder: (_, _, _) => ConnectedPage(
          offlineMessage: 'Bạn vẫn có thể ghi nhận liều thuốc trên máy.',
          child: S15(doses: doses),
        ),
      ),
    );

class S15 extends StatefulWidget {
  final List<TodayDose> doses;

  /// Chỉ test truyền vào; app ghi bằng [MedicationTasks].
  final Future<bool> Function(TodayDose)? recordTaken;
  final Future<void> Function(TodayDose)? recordSkipped;
  final Future<void> Function(TodayDose)? undoTaken;

  const S15({super.key, required this.doses, this.recordTaken, this.recordSkipped, this.undoTaken});

  @override
  State<S15> createState() => _S15State();
}

class _S15State extends State<S15> {
  final _takenAt = DateTime.now();

  /// null = đang ghi; true = đã lên server hết; false = có liều xếp hàng offline.
  bool? _synced;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final record = widget.recordTaken ??
        (d) => MedicationTasks.markDoseTaken(
              d.logId ?? '',
              '',
              d.name,
              0,
              doseQuantity: d.quantity,
              scheduleId: d.scheduleId,
              scheduledTime: d.time,
            );
    () async {
      var all = true;
      // Lần lượt, không song song: mỗi liều đọc rồi trừ cùng một số tồn nếu chung thuốc.
      for (final d in widget.doses) {
        if (!await record(d)) all = false;
      }
      if (mounted) setState(() => _synced = all);
    }();
  }

  Future<void> _apply(Future<void> Function(TodayDose) action, String done) async {
    setState(() => _busy = true);
    try {
      for (final d in widget.doses) {
        await action(d);
      }
      toast(done);
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      toast('Chưa ghi được — cần có mạng.', error: true);
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _row(String k, String v, {Color color = T.ink}) => Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300, width: 1))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(k, style: serif(13, color: T.n700)),
          const SizedBox(width: 16),
          Expanded(child: Text(v, textAlign: TextAlign.right, style: serif(14, weight: FontWeight.w600, color: color))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final doses = widget.doses;
    final single = doses.length == 1;
    final first = doses.first;
    final late = classifyDose(
          status: DoseStatus.taken,
          scheduledDate: first.date,
          scheduledTime: first.time,
          takenAt: _takenAt.toUtc().toIso8601String(),
        ) ==
        DoseOutcome.late;
    final at = '${_takenAt.hour.toString().padLeft(2, '0')}:${_takenAt.minute.toString().padLeft(2, '0')}';
    final (syncText, syncColor) = switch (_synced) {
      null => ('Đang lưu…', T.n700),
      true => ('Đã lưu', T.green),
      false => ('Đã lưu offline · tự động sync', T.n700),
    };
    void close() => Navigator.of(context).pop();
    Widget link(String text, Color color, VoidCallback onTap) => GestureDetector(
          onTap: _busy ? null : onTap,
          child: Text(text, style: serif(13, color: color, decoration: TextDecoration.underline)),
        );
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          Expanded(child: GestureDetector(onTap: close, behavior: HitTestBehavior.opaque, child: Container())),
          Container(
            width: double.infinity,
            decoration: const BoxDecoration(color: T.ground, border: Border(top: BorderSide(color: T.green, width: 4))),
            padding: const EdgeInsets.fromLTRB(T.pageH, 12, T.pageH, 28),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(child: Container(width: 46, height: 4, decoration: BoxDecoration(color: T.n300, borderRadius: BorderRadius.circular(2)))),
                  const SizedBox(height: 20),
                  Center(child: Container(width: 56, height: 56, decoration: const BoxDecoration(color: T.green, shape: BoxShape.circle), child: PhosphorIcon(PhosphorIconsDuotone.checkCircle, size: 32, color: T.ground))),
                  const SizedBox(height: 16),
                  Center(child: microLabel('ĐÃ GHI NHẬN LIỀU · UC-36', color: T.green)),
                  const SizedBox(height: 8),
                  Center(
                    child: Text(single ? 'Đã ghi nhận liều ${first.name}' : 'Đã ghi nhận ${doses.length} liều',
                        textAlign: TextAlign.center, style: serif(24, weight: FontWeight.w600, height: 1.2)),
                  ),
                  const SizedBox(height: 20),
                  if (single)
                    _row('Liều', first.meta.isEmpty ? '—' : first.meta)
                  else
                    for (final d in doses) _row(d.name, d.meta.isEmpty ? '—' : d.meta),
                  _row('Giờ theo lịch', first.time),
                  _row('Ghi nhận lúc', '$at · ${late ? 'trễ' : 'đúng giờ'}', color: late ? T.red : T.green),
                  _row('Đồng bộ', syncText, color: syncColor),
                  const SizedBox(height: 12),
                  Text('Chủ nhóm gia đình sẽ thấy cập nhật này trong vài giây (UC-26).', style: serif(12, color: T.n600, height: 1.45)),
                  const SizedBox(height: 20),
                  PrimaryButton('Xong', onTap: close),
                  const SizedBox(height: 10),
                  // Hoàn tác / bỏ qua sửa bản ghi vừa tạo — đang ghi thì chờ.
                  if (_synced != null)
                    Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      link(_busy ? 'Đang ghi…' : 'Ghi nhầm? Hoàn tác', T.n700, () => _apply(
                            widget.undoTaken ?? MedicationTasks.undoDoseTaken,
                            single ? 'Đã hoàn tác liều ${first.name}' : 'Đã hoàn tác ${doses.length} liều',
                          )),
                      if (single && !_busy) ...[
                        const SizedBox(width: 20),
                        link('Bỏ qua liều này', T.red, () => _apply(
                              widget.recordSkipped ?? MedicationTasks.markDoseSkipped,
                              'Đã bỏ qua liều ${first.name}',
                            )),
                      ],
                    ]),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Một dòng của S16: "Mẹ · bỏ Insulin 12:00 (+1) · 1 liều uống trễ · 2 liều chờ".
String memberDaySummary(MemberToday m, DateTime now) {
  final rel = m.relationship;
  if (m.locked) return '$rel · bị khoá do vượt hạn mức gói';
  final doses = m.doses;
  if (doses == null) return '$rel · chưa tải được lịch hôm nay';
  if (doses.isEmpty) return '$rel · hôm nay không có liều nào';
  final outcomes = [for (final d in doses) d.outcomeAt(now)];
  int count(DoseOutcome o) => outcomes.where((x) => x == o).length;
  final missed = [for (var i = 0; i < doses.length; i++) if (outcomes[i] == DoseOutcome.missed) doses[i]];
  final parts = [
    if (missed.isNotEmpty)
      'bỏ ${missed.last.name} ${missed.last.time}${missed.length > 1 ? ' (+${missed.length - 1})' : ''}',
    if (count(DoseOutcome.late) > 0) '${count(DoseOutcome.late)} liều uống trễ',
    if (count(DoseOutcome.skipped) > 0) '${count(DoseOutcome.skipped)} liều bỏ qua',
    if (count(DoseOutcome.upcoming) > 0) '${count(DoseOutcome.upcoming)} liều chờ',
  ];
  return [rel, if (parts.isEmpty) 'đã uống đủ' else ...parts].join(' · ');
}

// 16 · Tổng quan nhóm gia đình (UC-26 lịch thuốc gộp, UC-27 tuân thủ, UC-39 cảnh báo bỏ liều). Tab: Hôm nay.
// DFOI-311: liều hôm nay của mọi thành viên trong các nhóm mình làm chủ; push bỏ liều mở màn này.
class S16 extends StatefulWidget {
  const S16({super.key, this.loadMembers});

  /// Chỉ test truyền vào; app đọc [loadFamilyToday].
  final Future<List<MemberToday>> Function()? loadMembers;

  @override
  State<S16> createState() => _S16State();
}

class _S16State extends State<S16> {
  late Future<List<MemberToday>> _future = _load();

  Future<List<MemberToday>> _load() =>
      (widget.loadMembers ?? (profileLive ? loadFamilyToday : () async => <MemberToday>[]))();

  Widget _member(BuildContext context, MemberToday m, DateTime now) {
    final doses = m.doses;
    final missed = doses?.any((d) => d.outcomeAt(now) == DoseOutcome.missed) ?? false;
    return Opacity(
      opacity: m.locked ? 0.5 : 1,
      child: HairlineRow(
        leading: Avatar(initials(m.name), url: m.avatarUrl),
        title: m.name,
        subtitle: memberDaySummary(m, now),
        trailing: doses == null || doses.isEmpty
            ? null
            : Text('${doses.where((d) => d.isTaken).length}/${doses.length}',
                style: serif(15.5, weight: FontWeight.w700, color: missed ? T.red : T.green)),
        chevron: !m.locked,
        onTap: m.locked
            ? null
            : () => go(context, 's13', {
                'id': m.id,
                'name': m.name,
                if (m.avatarUrl != null) 'avatarUrl': m.avatarUrl!,
              }),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return Screen(
      tab: 's14',
      masthead: const Masthead(kicker: 'NHÓM · UC-26/27', title: 'Tổng quan nhóm'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Segmented(const ['Của tôi', 'Nhóm gia đình'], selected: 1, onTap: (i) { if (i == 0) goRoot(context, 's14'); }),
          FutureBuilder<List<MemberToday>>(
            future: _future,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 56),
                  child: Center(child: CircularProgressIndicator(color: T.green)),
                );
              }
              if (snap.hasError) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 40),
                  child: Column(children: [
                    Text(auth.authErrorText(snap.error!), textAlign: TextAlign.center, style: serif(13.5, color: T.red, height: 1.45)),
                    const SizedBox(height: 18),
                    SecondaryButton('Thử lại', onTap: () => setState(() => _future = _load())),
                  ]),
                );
              }
              final members = snap.data!;
              if (members.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 40),
                  child: Text('Nhóm bạn làm chủ chưa có thành viên nào.', style: serif(14, color: T.n700)),
                );
              }
              return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SectionLabel('LIỀU HÔM NAY · ${members.length} THÀNH VIÊN'),
                const InkRule(bottom: 4),
                for (final m in members) _member(context, m, now),
              ]);
            },
          ),
        ],
      ),
    );
  }
}

class _UnavailableDailyTipRepository implements DailyTipRepository {
  const _UnavailableDailyTipRepository();

  @override
  Future<List<DailyTipsModel>> fetchActiveTips() {
    throw StateError('Supabase is not configured.');
  }
}
