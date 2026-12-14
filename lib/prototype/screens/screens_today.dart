// Group D — Hôm nay & Theo dõi (screens 14–17).
import 'package:flutter/material.dart';
import '../../core/network/page_connection.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/models/daily_tips_model.dart';
import '../../features/ai/medication_check.dart' show MedicationCheck, MedicationCheckApi;
import '../../features/auth/auth_service.dart' as auth;
import '../../features/family/family_service.dart' show MemberToday, loadFamilyToday;
import '../../features/profile/profile_service.dart' show profileLive, myFullName, myGivenName, refreshMyFullName;
import '../../features/rx/medication_tasks.dart';
import '../../screens/daily_tips/daily_tip_detail_screen.dart';
import '../../screens/daily_tips/daily_tip_repository.dart';
import '../../screens/daily_tips/daily_tip_service.dart';
import '../../screens/vitals_tracking/supabase_vital_reading_repository.dart';
import '../../screens/vitals_tracking/vital_reading.dart';
import '../design.dart';
import '../customer_tab_activity.dart';
import '../../prototype_v2/today.dart';
import '../../prototype_v2/family.dart';
import '../../prototype_v2/design.dart' show Slot;

// 14 · Trang chủ · Timeline (Today). App home. Tab: Hôm nay.
class S14 extends StatefulWidget {
  const S14({super.key, this.dailyTipController, this.loadDoses, this.checkMedications, this.loadVitals});

  final DailyTipController? dailyTipController;

  /// Chỉ test truyền vào; app đọc [MedicationTasks.fetchToday].
  final Future<List<TodayDose>> Function()? loadDoses;

  /// Chỉ test truyền vào; app gọi POST /ai/medication-check `{}` như S24.
  final Future<MedicationCheck> Function()? checkMedications;

  /// Chỉ test truyền vào; app đọc lần ghi `vital_readings` mới nhất hôm nay.
  final Future<VitalReading?> Function()? loadVitals;

  @override
  State<S14> createState() => _S14State();
}

class _S14State extends State<S14> with WidgetsBindingObserver, CustomerTabRefresh<S14> {
  @override
  Future<void> refreshTab() => Future.wait([
    _loadDoses(), _loadVitals(), _dailyTipController.load(quiet: true), refreshMyFullName(),
  ]);
  late final DailyTipController _dailyTipController;
  late final bool _ownsDailyTipController;
  List<TodayDose>? _doses;
  bool _dosesFailed = false;
  int _doseRead = 0;
  MedicationCheck? _check;
  bool _vitalsKnown = false;
  VitalReading? _vital;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    MedicationTasks.doseRefresh.addListener(_loadDoses);
    _ownsDailyTipController = widget.dailyTipController == null;
    _dailyTipController = widget.dailyTipController ?? _createDailyTipController();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _dailyTipController.load();
      if (mounted) _loadDoses();
      if (mounted) _loadVitals();
      if (mounted) _loadCheck();
    });
    myFullName.addListener(_nameChanged);
    refreshMyFullName();
  }

  void _nameChanged() {
    if (mounted) setState(() {});
  }

  /// Không chạy theo nhịp 5 s của tab (BE trên Render): lúc mở và khi kéo làm mới.
  /// Lỗi thì không hiện gì — S14 không bao giờ nói "an toàn".
  Future<void> _loadCheck() async {
    final check = widget.checkMedications ?? (auth.supabaseReady ? MedicationCheckApi().check : null);
    if (check == null) return;
    try {
      final result = await check();
      if (mounted) setState(() => _check = result);
    } catch (_) {}
  }

  Future<void> _loadVitals() async {
    final load = widget.loadVitals ??
        (auth.supabaseReady
            ? () async {
                final now = DateTime.now();
                final rows = await SupabaseVitalReadingRepository(Supabase.instance.client)
                    .load(from: DateTime(now.year, now.month, now.day), to: now);
                return rows.isEmpty ? null : rows.first; // mới nhất trước
              }
            : null);
    if (load == null) return;
    try {
      final vital = await load();
      if (mounted) setState(() { _vital = vital; _vitalsKnown = true; });
    } catch (_) {
      if (mounted) setState(() => _vitalsKnown = false);
    }
  }

  Future<void> _loadDoses() async {
    final read = ++_doseRead;
    final load = widget.loadDoses ??
        (auth.supabaseReady ? MedicationTasks.fetchToday : () async => <TodayDose>[]);
    try {
      final doses = await load();
      if (mounted && read == _doseRead) setState(() { _doses = doses; _dosesFailed = false; });
    } catch (_) {
      if (mounted && read == _doseRead) setState(() => _dosesFailed = _doses == null);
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
    MedicationTasks.doseRefresh.removeListener(_loadDoses);
    myFullName.removeListener(_nameChanged);
    if (_ownsDailyTipController) _dailyTipController.dispose();
    super.dispose();
  }

  /// Tên gọi là chữ cuối của users.full_name (tên đặt ở Hồ sơ): "Nguyễn Thị Lan" → "Lan".
  String get _name => myGivenName();

  String get _greeting {
    final h = DateTime.now().hour;
    final part = h < 11 ? 'buổi sáng' : h < 14 ? 'buổi trưa' : h < 18 ? 'buổi chiều' : 'buổi tối';
    return _name.isEmpty ? 'Chào $part' : 'Chào $part, $_name';
  }

  void _openTip() {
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
  }

  @override
  Widget build(BuildContext context) => TodayV2(
        doses: _doses,
        failed: _dosesFailed,
        greeting: _greeting,
        name: _name,
        onRetry: () {
          setState(() => _dosesFailed = false);
          _loadDoses();
        },
        onMark: _markTaken,
        onRefresh: () => Future.wait([refreshPage(), _loadCheck()]),
        tips: _dailyTipController,
        onOpenTip: _openTip,
        check: _check,
        vitalsKnown: _vitalsKnown,
        vitalToday: _vital,
      );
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
  final _recorded = <TodayDose>[];
  final _errors = <TodayDose, String>{};

  /// Trạng thái đồng bộ của các liều trong _recorded. Lỗi được hiển thị riêng.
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
              scheduledDate: d.date,
            );
    () async {
      var all = true;
      // Lần lượt, không song song: mỗi liều đọc rồi trừ cùng một số tồn nếu chung thuốc.
      for (final d in widget.doses) {
        try {
          if (!await record(d)) all = false;
          _recorded.add(d);
        } on DoseNotApplied catch (e) {
          _errors[d] = e.message;
        } catch (_) {
          _errors[d] = 'Chưa lưu được liều này. Hãy kiểm tra lại trong Hôm nay.';
        }
      }
      if (_errors.isNotEmpty) MedicationTasks.doseRefresh.value++;
      if (mounted) setState(() => _synced = all);
    }();
  }

  Future<void> _apply(Future<void> Function(TodayDose) action, String done) async {
    setState(() => _busy = true);
    try {
      for (final d in _recorded.toList()) {
        try {
          await action(d);
        } on DoseNotApplied catch (e) {
          _errors[d] = e.message;
          MedicationTasks.doseRefresh.value++;
        }
        _recorded.remove(d);
      }
      if (_errors.isNotEmpty) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      toast(done);
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      toast('Chưa ghi được — cần có mạng.', error: true);
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final doses = _recorded;
    final single = widget.doses.length == 1;
    final first = widget.doses.first;
    final late = classifyDose(
          status: DoseStatus.taken,
          scheduledDate: first.date,
          scheduledTime: first.time,
          takenAt: _takenAt.toUtc().toIso8601String(),
        ) ==
        DoseOutcome.late;
    final at = '${_takenAt.hour.toString().padLeft(2, '0')}:${_takenAt.minute.toString().padLeft(2, '0')}';
    final slot = Slot.of(first.time);
    final name = myGivenName();
    final (syncText, syncColor, syncIcon) = switch (_synced) {
      null => ('Đang lưu…', T.n700, PhosphorIconsRegular.circleNotch),
      true => ('Đã lưu', T.green, PhosphorIconsRegular.cloudCheck),
      false => ('Chờ đồng bộ khi có mạng', T.amber, PhosphorIconsRegular.cloudSlash),
    };
    void close() => Navigator.of(context).pop();
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          Expanded(child: GestureDetector(onTap: close, behavior: HitTestBehavior.opaque, child: Container())),
          Container(
            width: double.infinity,
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .9),
            decoration: const BoxDecoration(
              color: T.ground,
              borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
            ),
            child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(T.pageH, 10, T.pageH, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                        child: Container(
                            width: 40,
                            height: 4,
                            decoration: BoxDecoration(color: T.n300, borderRadius: BorderRadius.circular(2)))),
                    const SizedBox(height: 10),
                    Row(children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: T.shell,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: T.n200),
                        ),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(PhosphorIconsRegular.checkCircle, size: 16, color: T.green),
                          const SizedBox(width: 6),
                          Text('Vỉ thuốc ${slot.label.toLowerCase()}', style: serif(13, weight: FontWeight.w600)),
                        ]),
                      ),
                      const Spacer(),
                      RoundIconButton(PhosphorIconsRegular.x, tooltip: 'Đóng', onTap: close),
                    ]),
                    const SizedBox(height: 12),
                    if (_synced == null)
                      Text(syncText, style: serif(16, color: syncColor))
                    else if (_errors.isNotEmpty)
                      ShellCard(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('Có liều chưa cập nhật được', style: serif(18, weight: FontWeight.w600, color: T.red)),
                          for (final entry in _errors.entries)
                            Text('${entry.key.name} · ${entry.value}', style: serif(15, color: T.n700)),
                        ]),
                      )
                    else
                      ShellCard(
                        radius: 28,
                        padding: const EdgeInsets.fromLTRB(16, 20, 16, 20),
                        child: Column(children: [
                          Wrap(spacing: 12, runSpacing: 12, alignment: WrapAlignment.center, children: [
                            // Names are listed once, in "Chi tiết liều vừa ghi" below (Fu, 18/11/2026).
                            for (final _ in doses.take(4))
                              Container(
                                width: 52,
                                height: 60,
                                decoration: BoxDecoration(color: T.greenTint, borderRadius: BorderRadius.circular(14)),
                                child: const Icon(PhosphorIconsBold.check, size: 24, color: T.green),
                              ),
                          ]),
                          const SizedBox(height: 14),
                          Tag('Đã ghi nhận ${doses.length} liều'),
                          const SizedBox(height: 10),
                          Text(name.isEmpty ? 'Tuyệt vời!' : 'Tuyệt vời, $name ơi!',
                              textAlign: TextAlign.center, style: serif(26, weight: FontWeight.w700, height: 1.2)),
                          const SizedBox(height: 6),
                          Text(
                              'Bạn đã uống buổi ${slot.label.toLowerCase()} (${first.time}) '
                              '${late ? 'trễ hơn lịch, lần sau cố gắng đúng giờ nhé.' : 'đúng giờ.'}',
                              textAlign: TextAlign.center,
                              style: serif(15, color: T.n700, height: 1.45)),
                        ]),
                      ),
                    if (_synced != null && doses.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      ShellCard(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Row(children: [
                            const Icon(PhosphorIconsRegular.firstAidKit, size: 22, color: T.green),
                            const SizedBox(width: 8),
                            Expanded(child: Text('Chi tiết liều vừa ghi', style: serif(17, weight: FontWeight.w600))),
                            Text(at, style: serif(14, color: late ? T.red : T.n700)),
                          ]),
                          const SizedBox(height: 4),
                          for (final (i, d) in doses.indexed)
                            Container(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              decoration: BoxDecoration(
                                  border: i < doses.length - 1
                                      ? const Border(bottom: BorderSide(color: T.n200))
                                      : null),
                              child: Row(children: [
                                Container(
                                  width: 36,
                                  height: 36,
                                  decoration: const BoxDecoration(color: T.greenTint, shape: BoxShape.circle),
                                  child: const Icon(PhosphorIconsRegular.pill, size: 18, color: T.green),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                    Text(d.name, style: serif(16, weight: FontWeight.w600)),
                                    if (d.meta.isNotEmpty) Text(d.meta, style: serif(14, color: T.n700)),
                                  ]),
                                ),
                                Tag(d.time),
                              ]),
                            ),
                          const SizedBox(height: 4),
                          Row(children: [
                            Icon(syncIcon, size: 18, color: syncColor),
                            const SizedBox(width: 6),
                            Text(syncText, style: serif(14, weight: FontWeight.w600, color: syncColor)),
                          ]),
                        ]),
                      ),
                      const SizedBox(height: 8),
                      Text(_synced == true
                          ? 'Chủ nhóm gia đình có thể xem cập nhật này.'
                          : 'Chủ nhóm gia đình sẽ thấy cập nhật sau khi đồng bộ.',
                          style: serif(14, color: T.n700, height: 1.45)),
                    ],
                    const SizedBox(height: 16),
                    PrimaryButton('Về trang Hôm nay', icon: PhosphorIconsRegular.house, onTap: close),
                    const SizedBox(height: 10),
                    // Hoàn tác / bỏ qua sửa bản ghi vừa tạo — đang ghi thì chờ.
                    if (_synced != null && doses.isNotEmpty)
                      Row(children: [
                        Expanded(
                          child: SecondaryButton(_busy ? 'Đang ghi…' : 'Ghi nhầm? Hoàn tác',
                              icon: PhosphorIconsRegular.arrowCounterClockwise,
                              onTap: _busy
                                  ? null
                                  : () => _apply(
                                        widget.undoTaken ?? MedicationTasks.undoDoseTaken,
                                        single ? 'Đã hoàn tác liều ${first.name}' : 'Đã hoàn tác ${doses.length} liều',
                                      )),
                        ),
                        if (single && !_busy) ...[
                          const SizedBox(width: 8),
                          Expanded(
                            child: SecondaryButton('Bỏ qua liều này',
                                border: T.red,
                                onTap: () => _apply(
                                      widget.recordSkipped ?? MedicationTasks.markDoseSkipped,
                                      'Đã bỏ qua liều ${first.name}',
                                    )),
                          ),
                        ],
                      ]),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// 16 · Hôm nay của cả nhà (UC-26 lịch thuốc gộp, UC-27 tuân thủ, UC-39 cảnh báo bỏ liều).
// DFOI-311: liều hôm nay của mọi thành viên trong các nhóm mình làm chủ; push bỏ liều mở màn này.
// Màn con: không có thanh điều hướng.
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

  void _open(MemberToday m) => go(context, 's13', {
        'id': m.id,
        'name': m.name,
        'relationship': m.relationship,
        if (m.avatarUrl != null) 'avatarUrl': m.avatarUrl!,
      });

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return Screen(
      onRefresh: () async {
        final next = _load();
        setState(() => _future = next);
        await next;
      },
      masthead: const Masthead(kicker: '', title: 'Cả nhà hôm nay', back: true),
      body: FutureBuilder<List<MemberToday>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: 56),
              child: Center(child: CircularProgressIndicator(color: T.green)),
            );
          }
          if (snap.hasError) {
            return Panel(
              bg: T.shell,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(auth.authErrorText(snap.error!), style: serif(16, color: T.n700, height: 1.5)),
                const SizedBox(height: 12),
                SecondaryButton('Thử lại', onTap: () => setState(() => _future = _load())),
              ]),
            );
          }
          final members = snap.data!;
          if (members.isEmpty) {
            return const ClinicalPageIntro(
              title: 'Chưa có thành viên',
              description: 'Khi có thành viên trong nhóm, lịch uống thuốc của họ sẽ xuất hiện ở đây.',
              art: ClinicalArt.family,
            );
          }
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FamilyRings(members: members, now: now, onOpen: _open),
            const SizedBox(height: 16),
            FamilyTodayCard(members: members, now: now, onOpen: _open),
          ]);
        },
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
