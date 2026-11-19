// Group E — Đơn thuốc & OCR (screens 18–22).
import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart' show openAppSettings;
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../features/rx/ocr_service.dart';
import '../../features/ai/ai_chat_api.dart' show AiChatException;
import '../../features/ai/medication_check.dart';
import '../../features/auth/auth_service.dart' as auth;
import '../../features/family/family_service.dart' show MedicationOwner, loadEditableMembers;
import '../../features/rx/drug_suggest.dart';
import '../../features/rx/featured_medication.dart';
import '../../features/rx/meal_schedule.dart';
import '../../features/rx/medication_draft.dart';
import '../../features/rx/medication_tasks.dart';
import '../../features/rx/ocr_confidence.dart';
import '../../screens/drug_dictionary/drug_dictionary_repository.dart';
import '../design.dart';
import '../customer_tab_activity.dart';
import '../../prototype_v2/design.dart' show Slot;
import '../../prototype_v2/today.dart' show showAssistant;
import '../../features/notifications/inbox_view.dart' show NotificationBell;

// 18 · Đơn thuốc của tôi (Prescriptions). Tab: Thuốc.
class S18 extends StatefulWidget {
  final Future<List<Map<String, dynamic>>> Function()? load;

  /// Current-medicines check for "Về …" (tests inject it). Default: the same BE call S14 makes.
  final Future<MedicationCheck> Function()? checkMedications;
  const S18({super.key, this.load, this.checkMedications});
  @override
  State<S18> createState() => _S18State();
}

class _S18State extends State<S18> with CustomerTabRefresh<S18> {
  @override
  Future<void> refreshTab() => _load();
  List<Map<String, dynamic>> _meds = [];
  MedicationCheck? _check;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
    _loadCheck();
  }

  /// S19 quay về bằng pop, nên S18 tự tải lại thay vì để S19 đẩy thêm một S18 mới.
  Future<void> _openS19([Map<String, dynamic>? med]) async {
    await Navigator.of(context).pushNamed('s19', arguments: med);
    if (mounted) {
      _load();
      _loadCheck();
    }
  }

  /// Not on the 5 s tab beat (the BE sleeps on Render): on open and after editing a medicine.
  /// Failure shows nothing extra: "Về …" falls back to long-term / doses.
  Future<void> _loadCheck() async {
    final check = widget.checkMedications ?? (auth.supabaseReady ? MedicationCheckApi().check : null);
    if (check == null) return;
    try {
      final result = await check();
      if (mounted) setState(() => _check = result);
    } catch (_) {}
  }

  Future<void> _load() async {
    try {
      final data = await (widget.load ?? MedicationTasks.fetchMedications)();
      if (mounted) setState(() { _meds = data; _loading = false; _failed = false; });
    } catch (_) {
      // Lỗi tải phải hiện ra (DFOI-320); đã có danh sách cũ thì giữ nó.
      if (mounted) setState(() { _loading = false; _failed = _meds.isEmpty; });
    }
  }

  bool _failed = false;
  int _filter = 0; // 0 đang dùng · 1 sắp hết · 2 đã kết thúc

  /// Hết đợt từ ngày sau end_date. Theo end_date chứ không theo duration_days: đợt dài hơn 365 ngày
  /// fetchMedications để duration_days null. Thuốc INACTIVE (đã ngừng tay) không bao giờ tới đây.
  static bool _ended(Map<String, dynamic> m) {
    final end = m['end_date'] as DateTime?;
    if (m['long_term'] == true || end == null) return false;
    final today = DateTime.now();
    return end.isBefore(DateTime(today.year, today.month, today.day));
  }

  static bool _low(Map<String, dynamic> m) => !MedicationTasks.isRestocked((m['stock_quantity'] as num?) ?? 0);

  List<Map<String, dynamic>> get _shown => switch (_filter) {
        1 => [for (final m in _meds) if (!_ended(m) && _low(m)) m],
        2 => [for (final m in _meds) if (_ended(m)) m],
        _ => [for (final m in _meds) if (!_ended(m)) m],
      };

  /// "Sáng · 07:00" khi một cữ, "Trưa 11:30 · Tối 20:00" khi nhiều cữ.
  static String _times(List<String> times) {
    final hm = [for (final t in times) t.length >= 5 ? t.substring(0, 5) : t]..sort();
    if (hm.length == 1) return '${Slot.of(hm.first).label} · ${hm.first}';
    return hm.map((t) => '${Slot.of(t).label} $t').join(' · ');
  }

  static String _fmt(num n) => n == n.roundToDouble() ? n.toInt().toString() : n.toString().replaceAll('.', ',');

  /// "Còn 3 ngày · tới 27/10" (tính cả hôm nay), "Dài hạn", "Kết thúc 20/10"; không rõ ngày thì null.
  static String? _course(Map<String, dynamic> m) {
    if (m['long_term'] == true) return 'Dài hạn';
    final end = m['end_date'] as DateTime?;
    if (end == null) return null;
    final now = DateTime.now();
    final left = DateTime(end.year, end.month, end.day).difference(DateTime(now.year, now.month, now.day)).inDays + 1;
    final dm = '${end.day.toString().padLeft(2, '0')}/${end.month.toString().padLeft(2, '0')}';
    return left <= 0 ? 'Kết thúc $dm' : 'Còn $left ngày · tới $dm';
  }

  Widget _rx(Map<String, dynamic> med) {
    final times = (med['alarm_times'] as List?)?.cast<String>() ?? const <String>[];
    final stock = (med['stock_quantity'] as num?) ?? 0;
    final perDay = ((med['amount'] as num?) ?? 1) * ((med['doses_per_day'] as num?) ?? 1);
    final daysLeft = perDay <= 0 ? 0 : (stock / perDay).floor();
    final meal = (med['meal_timing'] as String?)?.toLowerCase();
    final meta = [med['dosage_per_time'], meal].where((e) => e != null && '$e'.isNotEmpty).join(' · ');
    return InkWell(
      onTap: () => _openS19(med),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(med['name'] ?? '', style: serif(17, weight: FontWeight.w600, height: 24 / 17)),
              if (meta.isNotEmpty) Text(meta, style: serif(14, color: T.n700, height: 20 / 14)),
              if (times.isNotEmpty) ...[
                const SizedBox(height: 4),
                Row(children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(color: Slot.of(times.first).color, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 6),
                  Flexible(child: Text(_times(times), style: serif(14, color: T.n700, height: 20 / 14))),
                ]),
              ],
              // DFOI-320: số còn lại và hạn của đợt luôn hiện, không chỉ khi sắp hết.
              const SizedBox(height: 8),
              Text(stock <= 0 ? 'Đã hết thuốc' : 'Còn ${_fmt(stock)} ${med['unit'] ?? 'viên'} · đủ $daysLeft ngày',
                  style: serif(14, weight: FontWeight.w600, color: stock <= 0 ? T.red : T.ink)),
              if (_course(med) case final course?) Text(course, style: serif(14, color: T.n700, height: 20 / 14)),
              if (_low(med)) ...[
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: LinearProgressIndicator(
                    value: (daysLeft / 7).clamp(0, 1).toDouble(), // đầy = còn đủ một tuần
                    minHeight: 4,
                    color: stock <= 0 ? T.red : T.green,
                    backgroundColor: T.n200,
                  ),
                ),
              ],
            ]),
          ),
          const SizedBox(width: 8),
          const Icon(PhosphorIconsRegular.caretRight, size: 20, color: T.n700),
        ]),
      ),
    );
  }

  Widget _message(String text, {Widget? action}) => Panel(
        bg: T.shell,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(text, style: serif(16, color: T.n700, height: 1.5)),
          if (action != null) ...[const SizedBox(height: 12), action],
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final shown = _shown;
    final heading = switch (_filter) {
      1 => '${shown.length} thuốc sắp hết',
      2 => '${shown.length} thuốc đã kết thúc',
      _ => '${shown.length} thuốc đang dùng',
    };
    Widget tool(IconData icon, String title, VoidCallback onTap, {bool last = false}) => HairlineRow(
          leading: Icon(icon, size: 22, color: T.green),
          title: title,
          chevron: true,
          divider: !last,
          onTap: onTap,
        );
    return Screen(
      tab: 's18',
      onRefresh: refreshPage,
      masthead: Masthead(
        kicker: '',
        title: 'Thuốc',
        actions: [RoundIconButton(PhosphorIconsRegular.plus, tooltip: 'Thêm thuốc', onTap: () => _openS19()), NotificationBell(onTap: () => Navigator.of(context).pushNamed('s59'))],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            for (final (i, label) in const ['Đang dùng', 'Sắp hết', 'Đã kết thúc'].indexed) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(child: _FilterPill(label, selected: _filter == i, onTap: () => setState(() => _filter = i))),
            ],
          ]),
          const SizedBox(height: 16),
          ShellCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: HairlineRow(
              leading: const Icon(PhosphorIconsRegular.scan, size: 24, color: T.green),
              title: 'Quét đơn thuốc',
              subtitle: 'Thêm từ ảnh đơn thuốc của bạn',
              chevron: true,
              divider: false,
              onTap: () => showPrescriptionSource(context),
            ),
          ),
          SectionLabel(heading),
          if (_loading)
            const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator(color: T.green)))
          else if (_failed)
            _message('Chưa tải được danh sách thuốc. Kiểm tra mạng rồi thử lại.',
                action: SecondaryButton('Thử lại', onTap: () {
                  setState(() { _loading = true; _failed = false; });
                  _load();
                }))
          else if (shown.isEmpty)
            _message(
              switch (_filter) {
                1 => 'Không có thuốc nào sắp hết.',
                2 => 'Chưa có thuốc nào đã kết thúc.',
                _ => 'Chưa có thuốc nào. Thêm thuốc hoặc quét đơn để bắt đầu.',
              },
              action: _filter == 0
                  ? PrimaryButton('Thêm thuốc', icon: PhosphorIconsRegular.plus, onTap: () => _openS19())
                  : null,
            )
          else
            ShellCard(
              padding: EdgeInsets.zero,
              child: Column(children: [
                for (final (i, med) in shown.indexed) ...[
                  if (i > 0) const Divider(height: 1, thickness: 1, indent: 16, endIndent: 16, color: T.n200),
                  _rx(med),
                ],
              ]),
            ),
          if (featuredMedication([for (final m in _meds) if (!_ended(m)) m], _check) case final featured?) ...[
            SectionLabel('Về ${featured.med['name']}'),
            Panel(
              child: HairlineRow(
                leading: const Icon(PhosphorIconsRegular.chatCircleText, size: 24, color: T.green),
                title: 'Hỏi trợ lý',
                subtitle: featured.warned ? 'Có lưu ý khi dùng cùng thuốc khác' : 'Thuốc này dùng thế nào?',
                chevron: true,
                divider: false,
                onTap: () => showAssistant(context),
              ),
            ),
          ],
          // Công cụ cũ của S18 không có trong mẫu; giữ để không mất lối vào S24/S27/S49/S36.
          // Thử chuông chuyển sang S56 (DFOI-320).
          const SectionLabel('Công cụ'),
          ShellCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Column(children: [
              tool(PhosphorIconsRegular.listChecks, 'Kiểm tra tương tác', () => go(context, 's24')),
              tool(PhosphorIconsRegular.sparkle, 'AI giải thích đơn', () => go(context, 's27')),
              tool(PhosphorIconsRegular.clockCounterClockwise, 'Nhật ký uống thuốc', () => go(context, 's49')),
              tool(PhosphorIconsRegular.magnifyingGlass, 'Tra cứu dược thư', () => go(context, 's36'), last: true),
            ]),
          ),
        ],
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _FilterPill(this.label, {required this.selected, required this.onTap});
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: selected ? T.greenTint : T.shell,
          shape: StadiumBorder(side: BorderSide(color: selected ? T.green : Colors.transparent)),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: 44),
              alignment: Alignment.center,
              child: Text(label, style: serif(15, weight: FontWeight.w600)),
            ),
          ),
        ),
      );
}

// 19 · Thêm thuốc thủ công.

/// Giờ nhắc mặc định theo số lần/ngày của S19.
abstract final class S19Times {
  /// Tên lưu khi chọn từ dược thư. "Amlobest" + "5mg" → "Amlobest 5mg": nhiều biệt dược
  /// không ghi hàm lượng trong tên, mất nó thì danh sách thuốc không phân biệt được 5 với 10 mg.
  /// Tên đã có số ("Amlo-Denk 10") hoặc hàm lượng dài (mô tả hoạt chất) thì giữ nguyên.
  static String pickedName(String name, String? strength) {
    final n = name.trim();
    final st = strength?.trim() ?? '';
    if (st.isEmpty || st.length > 12 || RegExp(r'\d').hasMatch(n)) return n;
    return '$n $st';
  }

  /// Giờ cữ theo bữa (081), sắp theo giờ, bữa đi cặp. Giờ ăn đã đúng thứ tự (validateMealTimes)
  /// nên thứ tự bữa cũng là thứ tự giờ.
  static ({List<String> times, List<Meal> meals}) mealSlots(Set<Meal> meals, MealTimes times, int offset) =>
      slotsForMeals(meals, times, offset);

  static List<String> _defaultTimes(int count) => switch (count) {
        1 => ['08:00'],
        2 => ['08:00', '20:00'],
        3 => ['08:00', '14:00', '20:00'],
        4 => ['07:00', '12:00', '17:00', '21:00'],
        5 => ['07:00', '10:30', '14:00', '17:30', '21:00'],
        6 => ['06:00', '09:00', '12:00', '15:00', '18:00', '21:00'],
        _ => ['08:00', '20:00'],
      };

  /// Đổi số lần/ngày mà không vứt giờ người dùng đã chỉnh: bớt thì bỏ giờ muộn nhất,
  /// thêm thì lấy giờ (mặc định của mức mới, hoặc giờ tròn 06–22h) cách xa các giờ
  /// đang có nhất — 07:30 + 19:45 thêm một cữ thành 14:00, không phải 08:00.
  static List<String> resize(List<String> current, int count) {
    final times = [...current]..sort();
    while (times.length > count) {
      times.removeLast();
    }
    int minutes(String t) {
      final p = t.split(':');
      return (int.tryParse(p[0]) ?? 0) * 60 + (p.length > 1 ? int.tryParse(p[1]) ?? 0 : 0);
    }
    final candidates = [
      ..._defaultTimes(count),
      for (var h = 6; h <= 22; h++) '${h.toString().padLeft(2, '0')}:00',
    ];
    while (times.length < count) {
      int gap(String c) {
        if (times.isEmpty) return 0;
        return times.map((t) {
          final d = (minutes(t) - minutes(c)).abs();
          return d > 720 ? 1440 - d : d;
        }).reduce((a, b) => a < b ? a : b);
      }
      final free = candidates.where((c) => !times.contains(c)).toList();
      // Danh sách trống: lấy giờ mặc định đầu tiên; còn lại: giờ xa nhất, hoà thì giờ mặc định trước.
      final pick = times.isEmpty ? free.first : free.reduce((a, b) => gap(b) > gap(a) ? b : a);
      times.add(pick);
    }
    return times..sort();
  }
}

/// Một ô theo cặp của S19: nhãn, rồi một dòng cao 48 có gạch chân. Ô gõ, dropdown và ô chọn
/// ngày đứng cạnh nhau đều qua đây nên chữ và gạch chân thẳng hàng — trước đây mỗi loại một
/// chiều cao và một gạch chân riêng. Gạch chân đậm lên khi đang gõ trong ô, như UnderlineField.
class _S19Field extends StatefulWidget {
  const _S19Field(this.label, {required this.child});
  final String label;
  final Widget child;

  /// Ô gõ bên trong không tự vẽ gạch chân hay đệm: khung lo phần đó.
  static InputDecoration input({String? hint, String? suffix}) => InputDecoration(
        isDense: true,
        filled: false,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        contentPadding: EdgeInsets.zero,
        hintText: hint,
        hintStyle: serif(16, color: T.n500),
        suffixText: suffix,
        suffixStyle: serif(16, color: T.n700),
      );

  @override
  State<_S19Field> createState() => _S19FieldState();
}

class _S19FieldState extends State<_S19Field> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(widget.label, style: serif(16, weight: FontWeight.w600)),
        const SizedBox(height: 8),
        Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onFocusChange: (f) => setState(() => _focused = f),
          child: Container(
            height: 56,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            alignment: Alignment.centerLeft,
            decoration: BoxDecoration(
              color: T.shell,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _focused ? T.ink : T.line, width: _focused ? 1.5 : 1),
            ),
            child: widget.child,
          ),
        ),
      ]);
}

class S19 extends StatefulWidget {
  static const mealOptions = ['Sau ăn', 'Trước ăn', 'Trong khi ăn', 'Trước khi ngủ', 'Không phụ thuộc bữa ăn'];
  const S19({super.key, this.searchDrugs, this.loadMealTimes, this.loadOwners, this.check});

  /// Chỉ test truyền vào; app đọc [loadEditableMembers].
  final Future<List<MedicationOwner>> Function()? loadOwners;

  /// Chỉ test truyền vào; app gọi [checkBeforeSaving]. Trả null = không lưu.
  final Future<MedicationCheck?> Function(String name, String? patientId)? check;

  /// Chỉ test truyền vào; app tra `search_drug_dictionary` (DFOI-50).
  final DrugPageSearch? searchDrugs;

  /// Chỉ test truyền vào; app đọc giờ ăn ở health_profiles (081).
  final Future<MealTimes> Function()? loadMealTimes;
  @override
  State<S19> createState() => _S19State();
}

class _S19State extends State<S19> {
  int doses = 2;
  // Báo thức sớm là một lần chuông toàn màn hình nữa: mặc định tắt, người dùng tự bật.
  bool remindBefore = false;
  bool offlineAlarm = true;
  bool _saving = false;
  bool _initialized = false;
  final _nameCtrl = TextEditingController();
  // Tra dược thư khi gõ tên. Chọn một dòng thì gắn commercial_drug_id; sửa tên sau đó
  // là bỏ liên kết (tên không còn là biệt dược đó nữa).
  String? _drugId;
  DrugSuggestion? _picked;
  String _pickedName = '';
  List<DrugSuggestion> _suggestions = [];
  bool _searchedEmpty = false;
  bool _searchFailed = false;
  bool _searching = false;
  Timer? _debounce;
  int _searchSeq = 0;
  late final DrugSuggester _suggester = DrugSuggester(widget.searchDrugs ?? _defaultSearch);
  DrugDictionaryRepository? _repo;
  final _doseCtrl = TextEditingController(text: '1');
  /// Số còn lại, cùng đơn vị với liều. Để trống khi thêm mới = đủ cho cả liệu trình.
  final _stockCtrl = TextEditingController();
  /// Số ngày uống, gõ tự do (DFOI-280). Thêm mới không điền sẵn: số ngày là của đơn thuốc,
  /// không phải của app — trước đây mặc định 30 nên thuốc kháng sinh 7 ngày reo cả tháng.
  final _durationCtrl = TextEditingController();
  String _unit = 'viên';
  bool _longTerm = false;
  DateTime _startDate = DateUtils.dateOnly(DateTime.now());
  String _selectedForm = 'Viên nén';
  String _selectedMeal = 'Sau ăn';
  List<String> _alarmTimes = ['08:00', '20:00'];
  // 081: giờ nhắc theo bữa ăn là mặc định; giờ tự chọn cho thuốc có giờ riêng (8 tiếng/lần, trước khi ngủ, lúc đói).
  bool _mealMode = true;
  Set<Meal> _meals = {Meal.breakfast, Meal.dinner};
  MealTimes _mealTimes = MealTimes.defaults;

  int get _mealOffset => mealOffsetFor(_selectedMeal) ?? 0;
  int _mealRead = 0; // đổi người giữa chừng: kết quả đọc cũ không đè giờ ăn của người mới
  /// Null = thuốc của chính mình.
  String? _ownerId;
  String? _ownerName;
  List<MedicationOwner> _owners = const [];
  ({List<String> times, List<Meal> meals}) get _mealSlots => S19Times.mealSlots(_meals, _mealTimes, _mealOffset);

  @override
  void initState() {
    super.initState();
    _reloadMealTimes();
  }

  /// Không đọc được (mất mạng) thì dùng giờ mặc định; lần đổi giờ ăn sau ở S57 sẽ dời lại cho đúng.
  Future<void> _reloadMealTimes() async {
    final owner = _ownerId, read = ++_mealRead;
    final load = widget.loadMealTimes ?? (auth.supabaseReady ? () => loadMealTimes(patientId: owner) : null);
    if (load == null) return;
    try {
      final t = await load();
      if (mounted && read == _mealRead) setState(() => _mealTimes = t);
    } catch (_) {}
  }

  /// Mở từ S13 thì đã biết thuốc của ai. Thêm mới mà là chủ nhóm thì hỏi "Thuốc của".
  void _initOwner(Object? arg) {
    final map = arg is Map ? arg : const {};
    final owner = map['patient_id']?.toString();
    if (owner != null && owner != (auth.supabaseReady ? auth.currentUser?.id : null)) {
      _ownerId = owner;
      _ownerName = map['patient_name']?.toString();
      _reloadMealTimes();
    } else if (map['id'] == null) {
      _loadOwners();
    }
  }

  Future<void> _loadOwners() async {
    final load = widget.loadOwners ?? (auth.supabaseReady ? loadEditableMembers : null);
    if (load == null) return;
    try {
      final owners = await load();
      if (mounted) setState(() => _owners = owners);
    } catch (_) {} // không đọc được thì vẫn thêm thuốc cho chính mình như thường
  }

  void _setOwner(String? id) {
    setState(() {
      _ownerId = id;
      _ownerName = id == null ? null : _owners.firstWhere((o) => o.id == id).name;
    });
    _reloadMealTimes();
  }

  void _setMealMode(bool on) {
    if (on == _mealMode) return;
    if (on && mealOffsetFor(_selectedMeal) == null) {
      toast('Lịch này cần giờ tự chọn');
      return;
    }
    setState(() {
      if (on) {
        _meals = defaultMeals(doses).toSet();
        doses = _meals.length;
      } else {
        // Sang giờ tự chọn bắt đầu từ chính các giờ đang thấy.
        _alarmTimes = [..._mealSlots.times];
        doses = _alarmTimes.length;
      }
      _mealMode = on;
    });
  }

  void _toggleMeal(Meal m) {
    if (_meals.contains(m) && _meals.length == 1) return;
    setState(() {
      _meals = _meals.contains(m) ? (_meals.toSet()..remove(m)) : (_meals.toSet()..add(m));
      doses = _meals.length;
    });
  }

  void _setMealTiming(String v) {
    setState(() => _selectedMeal = v);
    // Trước khi ngủ / không phụ thuộc bữa ăn: không có bữa nào để bám theo.
    if (_mealMode && mealOffsetFor(v) == null) {
      setState(() {
        _alarmTimes = [..._mealSlots.times];
        doses = _alarmTimes.length;
        _mealMode = false;
      });
      toast('Lịch này cần giờ tự chọn');
    }
  }

  List<Widget> _mealSection() {
    final slots = _mealSlots;
    final relation = switch (_mealOffset) { < 0 => 'trước', 0 => 'trong', _ => 'sau' };
    return [
      Text('Uống vào bữa', style: serif(16, weight: FontWeight.w600)),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final m in Meal.values) Chip2(m.label, selected: _meals.contains(m), onTap: () => _toggleMeal(m)),
      ]),
      const SizedBox(height: 16),
      Text('Giờ đã chọn', style: serif(16, weight: FontWeight.w600)),
      const SizedBox(height: 8),
      for (var i = 0; i < slots.times.length; i++)
        Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
              color: T.shell, borderRadius: BorderRadius.circular(14), border: Border.all(color: T.line)),
          child: Row(children: [
            Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: Slot.of(slots.times[i]).color, shape: BoxShape.circle)),
            const SizedBox(width: 10),
            Expanded(
                child: Text('${slots.times[i]} · $relation bữa ${slots.meals[i].noun}',
                    style: serif(17, weight: FontWeight.w600))),
          ]),
        ),
      // Giờ ăn của thành viên do chính họ đổi: S57 chỉ sửa giờ ăn của người đang đăng nhập.
      if (_ownerId != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text('Giờ ăn của ${_ownerName ?? 'thành viên'}: $_mealTimes', style: serif(15, color: T.n700)),
        )
      else
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () async {
              await Navigator.of(context).pushNamed('s57');
              _reloadMealTimes();
            },
            icon: const Icon(PhosphorIconsRegular.forkKnife, size: 18),
            label: Text('Giờ ăn của bạn: $_mealTimes — Đổi'),
          ),
        ),
    ];
  }

  static const _formOptions = ['Viên nén', 'Viên nang', 'Gói bột', 'Siro / Dung dịch', 'Thuốc tiêm', 'Thuốc bôi / nhỏ giọt'];

  List<String> get _units => unitsByForm[_selectedForm] ?? const ['viên'];

  num get _amount => parseQty(_doseCtrl.text) ?? 0;

  /// Số ngày trong ô nếu hợp lệ (1–365), không thì null.
  int? get _durationDays {
    final d = int.tryParse(_durationCtrl.text.trim());
    return d != null && d >= 1 && d <= MedicationTasks.maxDurationDays ? d : null;
  }

  /// Số còn lại gợi ý: đủ cả liệu trình (dài hạn: 30 ngày). Chưa có số ngày thì chưa gợi ý.
  num? get _suggestedStock {
    final days = _longTerm ? 30 : _durationDays;
    return days == null ? null : _amount * doses * days;
  }

  static String _dmy(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  static String _fmtDate(DateTime d) {
    final today = DateUtils.dateOnly(DateTime.now());
    if (DateUtils.isSameDay(d, today)) return 'Hôm nay';
    return _dmy(d);
  }

  /// Dòng dưới ô số ngày: ngày uống cuối cùng tính từ ngày bắt đầu, để người dùng đối chiếu
  /// với đơn ("uống 7 ngày" từ 21/10 là tới hết 27/10).
  (String, Color) get _durationNote {
    if (_longTerm) return ('Không có ngày kết thúc — nhắc tới khi bạn ngừng thuốc.', T.n600);
    final days = _durationDays;
    if (days != null) {
      return ('Uống tới hết ngày ${_dmy(MedicationTasks.endDateFor(_startDate, days))}.', T.n600);
    }
    if (_durationCtrl.text.trim().isEmpty) {
      return ('Nhập số ngày theo đơn. Thuốc uống lâu dài (huyết áp, tiểu đường) thì chọn Dài hạn.', T.n600);
    }
    return ('Số ngày uống từ 1 đến ${MedicationTasks.maxDurationDays}.', T.red);
  }
  static const int _minDosesPerDay = minDosesPerDay;
  static const int _maxDosesPerDay = maxDosesPerDay;

  void _onNameChanged() {
    final text = _nameCtrl.text.trim();
    if (_drugId != null && text == _pickedName) return;
    if (_drugId != null) setState(() { _drugId = null; _picked = null; });
    _debounce?.cancel();
    if (text.runes.length < 2) {
      _searchSeq++; // bỏ kết quả đang chờ của chuỗi dài hơn
      if (_suggestions.isNotEmpty || _searchedEmpty || _searchFailed || _searching) {
        setState(() { _suggestions = []; _searchedEmpty = false; _searchFailed = false; _searching = false; });
      }
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 250), () => _search(text));
  }

  Future<DrugPage> _defaultSearch(String q, int limit) async {
    if (!auth.supabaseReady) return const DrugPage([], 0, 0);
    _repo ??= SupabaseDrugDictionaryRepository();
    return _repo!.search(q, limit: limit);
  }

  Future<void> _search(String q) async {
    final seq = ++_searchSeq;
    if (!_searching) setState(() => _searching = true);
    final result = await _suggester.suggest(q);
    // Gõ tiếp trong lúc chờ: bỏ kết quả của chuỗi cũ.
    if (!mounted || seq != _searchSeq || _drugId != null) return;
    setState(() {
      _searching = false;
      _suggestions = result.items;
      _searchFailed = result.failed;
      _searchedEmpty = !result.failed && result.items.isEmpty;
    });
  }

  void _pick(DrugSuggestion e) {
    _debounce?.cancel();
    _searchSeq++;
    _drugId = e.id;
    _picked = e;
    _pickedName = S19Times.pickedName(e.name, e.strength);
    _nameCtrl.text = _pickedName;
    final form = formFromDosageForm(e.dosageForm);
    setState(() {
      _suggestions = [];
      _searchedEmpty = false;
      _searchFailed = false;
      _searching = false;
      if (form != null) {
        _selectedForm = form;
        if (!_units.contains(_unit)) _unit = _units.first;
      }
    });
    FocusScope.of(context).unfocus();
  }

  Widget _drugLine(DrugSuggestion e) {
    final sub = [
      if (e.details.isNotEmpty) e.details,
      if (e.variants > 1) '${e.variants} nơi sản xuất',
    ].join(' · ');
    return GestureDetector(
      onTap: () => _pick(e),
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(e.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: serif(14.5, weight: FontWeight.w600)),
          if (sub.isNotEmpty) ...[
            const SizedBox(height: 2),
            // Hàm lượng thuốc phối hợp có thể dài cả câu ("Amoxicillin (dưới dạng …) 875mg; …").
            Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: serif(12, color: T.n600, height: 1.35)),
          ],
        ]),
      ),
    );
  }

  /// Buổi của một giờ uống, để danh sách giờ đọc như lời dặn: "Sáng 08:00", "Tối 20:00".
  static String _partOfDay(String time) {
    final h = int.tryParse(time.split(':').first) ?? 0;
    if (h >= 4 && h < 10) return 'Sáng';
    if (h >= 10 && h < 13) return 'Trưa';
    if (h >= 13 && h < 18) return 'Chiều';
    if (h >= 18 && h < 22) return 'Tối';
    return 'Đêm';
  }

  Future<void> _editTime(int i) async {
    final parts = _alarmTimes[i].split(':');
    final cur = TimeOfDay(hour: int.tryParse(parts[0]) ?? 8, minute: parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0);
    final t = await showTimePicker(context: context, initialTime: cur);
    if (t == null) return;
    final timeStr = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    if (timeStr != _alarmTimes[i] && _alarmTimes.contains(timeStr)) {
      toast('Đã có lần uống lúc $timeStr');
      return;
    }
    setState(() {
      _alarmTimes[i] = timeStr;
      _alarmTimes.sort();
    });
  }

  void _removeTime(int i) {
    if (_alarmTimes.length <= 1) return;
    setState(() {
      _alarmTimes.removeAt(i);
      doses = _alarmTimes.length;
    });
  }

  /// Rời S19 về màn đã mở nó (S18, S30); mở thẳng (không có gì dưới) thì về S18.
  /// [saved] is the plan just written (same keys as [MedicationTasks.fetchMedications], with its `id`), so
  /// the caller knows the drug is really saved and can reopen it for editing (S22 OCR rows). Null = closed
  /// without saving.
  void _leave([Map<String, dynamic>? saved]) {
    final nav = Navigator.of(context);
    nav.canPop() ? nav.pop(saved) : goRoot(context, 's18');
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      final arg = ModalRoute.of(context)?.settings.arguments;
      _initOwner(arg);
      if (arg is Map<String, dynamic>) {
        _nameCtrl.text = arg['name']?.toString() ?? '';
        _drugId = arg['commercial_drug_id']?.toString();
        if (_drugId != null) _pickedName = _nameCtrl.text.trim();
        _selectedForm = arg['form']?.toString() ?? 'Viên nén';
        if (!unitsByForm.containsKey(_selectedForm)) _selectedForm = 'Viên nén';
        // dosage_per_time thắng 'amount': S30 trộn liều mới của trợ lý lên plan cũ.
        final dose = Dosage.parse('${arg['dosage_per_time'] ?? '1'} ($_selectedForm)');
        _doseCtrl.text = fmtQty(dose.amount);
        _unit = _units.contains(dose.unit) ? dose.unit : _units.first;
        _longTerm = arg['long_term'] == true;
        final start = arg['start_date'];
        if (start is DateTime) _startDate = DateUtils.dateOnly(start);
        if (start is String) _startDate = DateUtils.dateOnly(DateTime.tryParse(start) ?? _startDate);
        final stock = arg['stock_quantity'];
        // Saved plan, or the total printed on a prescription read by OCR (S22): fill "Số còn lại".
        if ((arg['id'] != null || arg['ocr_review'] == true) && stock is num) _stockCtrl.text = fmtQty(stock);
        remindBefore = arg['remind_before'] as bool? ?? false;
        final parsedDoses = int.tryParse(arg['doses_per_day']?.toString() ?? '2') ?? 2;
        doses = parsedDoses.clamp(_minDosesPerDay, _maxDosesPerDay);
        // OCR, trợ lý AI chỉ gửi khi đọc được số ngày; không có thì ô để trống cho người dùng nhập.
        final days = arg['duration_days'];
        final parsed = days is int ? days : int.tryParse(days?.toString() ?? '');
        if (parsed != null && parsed >= 1 && parsed <= MedicationTasks.maxDurationDays) _durationCtrl.text = '$parsed';
        _selectedMeal = arg['meal_timing']?.toString() ?? 'Sau ăn';
        offlineAlarm = arg['offline_alarm'] as bool? ?? true;
        if (arg['alarm_times'] is List && (arg['alarm_times'] as List).isNotEmpty) {
          final rawTimes = (arg['alarm_times'] as List)
              .map((e) => MedicationTasks.hhmm(e.toString()))
              .where((s) => s.isNotEmpty)
              .toSet()
              .toList();
          rawTimes.sort();
          _alarmTimes = rawTimes.take(_maxDosesPerDay).toList();
          doses = _alarmTimes.isEmpty ? 1 : _alarmTimes.length.clamp(_minDosesPerDay, _maxDosesPerDay);
        }
      }
      // 081: thuốc đã lưu theo bữa mở lại theo bữa; thuốc đã lưu giờ tự chọn, hoặc trợ lý AI / OCR
      // gửi sẵn giờ, giữ nguyên giờ đó. Thêm mới thì theo bữa nếu cách uống bám bữa ăn được.
      final a = arg is Map<String, dynamic> ? arg : const <String, dynamic>{};
      final meals = {
        for (final c in a['alarm_meals'] as List? ?? const []) Meal.fromCode(c?.toString()),
      }.whereType<Meal>().toSet();
      final presetTimes = a['alarm_times'] is List && (a['alarm_times'] as List).isNotEmpty;
      if (a['schedule_mode'] == 'MEAL' && meals.isNotEmpty && mealOffsetFor(_selectedMeal) != null) {
        _mealMode = true;
        _meals = meals;
      } else if (a['id'] != null || presetTimes) {
        _mealMode = false;
      } else {
        _mealMode = mealOffsetFor(_selectedMeal) != null && doses <= Meal.values.length;
        _meals = defaultMeals(doses).toSet();
      }
      if (_mealMode) {
        doses = _meals.length;
      } else if (_alarmTimes.length != doses) {
        // Số lần/ngày đến mà không kèm giờ (đơn mới đè lên thuốc cũ ở S22): đủ giờ cho đúng số cữ.
        _alarmTimes = S19Times.resize(_alarmTimes, doses);
      }
      // Sau khi điền form từ arguments: mở thuốc đã lưu không tự tra tên của chính nó.
      _nameCtrl.addListener(_onNameChanged);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _nameCtrl.removeListener(_onNameChanged);
    _nameCtrl.dispose();
    _doseCtrl.dispose();
    _stockCtrl.dispose();
    _durationCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    final amount = parseQty(_doseCtrl.text);
    final days = _durationDays;
    final stockText = _stockCtrl.text.trim();
    final stock = stockText.isEmpty ? _suggestedStock : parseQty(stockText);
    // 081: theo bữa thì giờ nhắc suy từ giờ ăn, bữa của từng cữ đi kèm.
    final mealSlots = _mealMode ? _mealSlots : null;
    final times = mealSlots?.times ?? _alarmTimes;
    final count = mealSlots?.times.length ?? doses;
    final error = medicationError(
        name: name, amount: amount, unit: _unit, longTerm: _longTerm, days: days, stock: stock, times: times, count: count);
    if (error != null) {
      toast(error);
      return;
    }

    setState(() => _saving = true);
    try {
      final arg = ModalRoute.of(context)?.settings.arguments;
      // S30 mở S19 với lịch trợ lý soạn sẵn: có map nhưng chưa có id = vẫn là thêm mới.
      final edit = arg is Map<String, dynamic> && arg['id'] != null;
      final id = edit ? arg['id'] : null;
      final dosageText = Dosage(amount!, _unit, _selectedForm).perTime;
      // DFOI-42 / DFOI-60: dị ứng, bệnh nền, tương tác trước khi lưu; có xung đột thì S23 hỏi.
      final check = widget.check != null
          ? await widget.check!(name, _ownerId)
          : await checkBeforeSaving(context, name, patientId: _ownerId);
      if (check == null || !mounted) return;

      String planId;
      if (edit) {
        planId = '$id';
        await MedicationTasks.updateMedication(
          id: id,
          name: name,
          form: _selectedForm,
          dosagePerTime: dosageText,
          dosesPerDay: count,
          alarmTimes: times,
          // Dài hạn: số ngày không dùng tới, end_date là 9999-12-31.
          durationDays: days ?? 0,
          mealTiming: _selectedMeal,
          remindBefore: remindBefore,
          offlineAlarm: offlineAlarm,
          stockQuantity: stock!,
          startDate: _startDate,
          longTerm: _longTerm,
          commercialDrugId: _drugId,
          scheduleMode: _mealMode ? 'MEAL' : 'CUSTOM',
          mealOffsetMinutes: _mealMode ? _mealOffset : null,
          slotMeals: mealSlots?.meals,
          patientId: _ownerId,
        );
      } else {
        final row = await MedicationTasks.saveMedication(
          name: name,
          form: _selectedForm,
          dosagePerTime: dosageText,
          dosesPerDay: count,
          alarmTimes: times,
          durationDays: days ?? 0,
          mealTiming: _selectedMeal,
          remindBefore: remindBefore,
          offlineAlarm: offlineAlarm,
          stockQuantity: stock,
          startDate: _startDate,
          longTerm: _longTerm,
          commercialDrugId: _drugId,
          scheduleMode: _mealMode ? 'MEAL' : 'CUSTOM',
          mealOffsetMinutes: _mealMode ? _mealOffset : null,
          slotMeals: mealSlots?.meals,
          patientId: _ownerId,
        );
        planId = '${row['id']}';
      }
      final plan = <String, dynamic>{
        'id': planId,
        if (_ownerId != null) ...{'patient_id': _ownerId, 'patient_name': _ownerName},
        'name': name,
        'commercial_drug_id': _drugId,
        'dosage_per_time': dosageText,
        'amount': amount,
        'unit': _unit,
        'form': _selectedForm,
        'doses_per_day': count,
        'duration_days': _longTerm ? null : days,
        'long_term': _longTerm,
        'start_date': _startDate,
        'meal_timing': _selectedMeal,
        'offline_alarm': offlineAlarm,
        'remind_before': remindBefore,
        'alarm_times': [...times],
        'schedule_mode': _mealMode ? 'MEAL' : 'CUSTOM',
        'alarm_meals': [for (final m in mealSlots?.meals ?? const <Meal>[]) m.code],
        'stock_quantity': stock,
      };
      if (mounted) {
        toastSaved(check, name);
        // Lưu ý thực phẩm (044) chưa ai thấy: S23 cho đọc, lịch đã lưu rồi. Chỉ khi thêm mới — sửa
        // giờ uống Warfarin không cần đọc lại. Thay S19 để back không về form đã lưu (lưu trùng).
        final notes = edit ? null : notesAfterSave(check);
        notes == null
            ? _leave(plan)
            : Navigator.of(context).pushReplacementNamed('s23', arguments: notes, result: plan);
      }
    } catch (_) {
      // Không còn "lưu offline" giả: thuốc chưa lên server thì nói thẳng, form giữ nguyên.
      toast('Chưa lưu được — kiểm tra kết nối mạng rồi thử lại.', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Giờ mặc định khi chọn một buổi ở S19 (mẫu v2).
  static const _slotDefaults = {Slot.sang: '07:00', Slot.trua: '11:30', Slot.chieu: '17:00', Slot.toi: '20:00'};

  void _toggleSlot(Slot slot) {
    final inSlot = [for (final t in _alarmTimes) if (Slot.of(t) == slot) t];
    if (inSlot.isNotEmpty) {
      if (inSlot.length == _alarmTimes.length) {
        toast('Cần ít nhất một giờ uống');
        return;
      }
      setState(() {
        _alarmTimes.removeWhere(inSlot.contains);
        doses = _alarmTimes.length;
      });
      return;
    }
    if (_alarmTimes.length >= _maxDosesPerDay) {
      toast('Tối đa $_maxDosesPerDay lần uống mỗi ngày');
      return;
    }
    setState(() {
      _alarmTimes = [..._alarmTimes, _slotDefaults[slot]!]..sort();
      doses = _alarmTimes.length;
    });
  }

  Future<void> _addTime() async {
    if (_alarmTimes.length >= _maxDosesPerDay) {
      toast('Tối đa $_maxDosesPerDay lần uống mỗi ngày');
      return;
    }
    final t = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 9, minute: 0));
    if (t == null) return;
    final timeStr = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    if (_alarmTimes.contains(timeStr)) {
      toast('Đã có lần uống lúc $timeStr');
      return;
    }
    setState(() {
      _alarmTimes = [..._alarmTimes, timeStr]..sort();
      doses = _alarmTimes.length;
    });
  }

  @override
  Widget build(BuildContext context) {
    final route = ModalRoute.of(context)?.settings.arguments;
    final edit = route is Map<String, dynamic> && route['id'] != null;
    // A drug read from a prescription (S22) is edited here before it goes into the cabinet: the user tapped
    // "sửa" on it, so the screen says so even though saving creates the plan.
    final ocrReview = route is Map<String, dynamic> && route['ocr_review'] == true;
    int h(String t) => int.tryParse(t.split(':').first) ?? 0;
    final bedtimeClash = _selectedMeal == 'Trước khi ngủ'
        ? _alarmTimes.where((t) => h(t) >= 5 && h(t) < 18).firstOrNull
        : null;
    Widget dropdown<V>(V value, List<V> items, ValueChanged<V> onChanged) => DropdownButton<V>(
          value: value,
          isExpanded: true,
          isDense: true,
          underline: const SizedBox.shrink(),
          icon: const Icon(PhosphorIconsRegular.caretDown, size: 18, color: T.n700),
          items: [for (final v in items) DropdownMenuItem(value: v, child: Text('$v', style: serif(16)))],
          onChanged: (v) => onChanged(v as V),
        );
    Widget note(String text, {Color color = T.n700}) => Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(text, style: serif(14, color: color, height: 1.45)),
        );

    return Screen(
      masthead: Masthead(
        kicker: '',
        title: edit || ocrReview ? 'Sửa thuốc' : 'Thêm thuốc',
        actions: [RoundIconButton(PhosphorIconsRegular.x, tooltip: 'Đóng', onTap: () => _leave())],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_owners.isNotEmpty) ...[
            _S19Field(
              'Thuốc của',
              child: DropdownButton<String?>(
                key: const Key('s19-owner'),
                value: _ownerId,
                isExpanded: true,
                isDense: true,
                underline: const SizedBox.shrink(),
                icon: const Icon(PhosphorIconsRegular.caretDown, size: 18, color: T.n700),
                items: [
                  DropdownMenuItem(value: null, child: Text('Tôi', style: serif(16))),
                  for (final o in _owners) DropdownMenuItem(value: o.id, child: Text(o.name, style: serif(16))),
                ],
                onChanged: _setOwner,
              ),
            ),
            const SizedBox(height: 16),
          ] else if (_ownerId != null) ...[
            Align(alignment: Alignment.centerLeft, child: Tag('Thuốc của ${_ownerName ?? 'thành viên'}')),
            const SizedBox(height: 16),
          ],
          UnderlineField('Tên thuốc', 'Nhập hoặc tìm trong dược thư',
              focused: true,
              controller: _nameCtrl,
              suffix: _searching
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : Icon(_drugId != null ? PhosphorIconsFill.checkCircle : PhosphorIconsRegular.magnifyingGlass,
                      size: 20, color: _drugId != null ? T.green : T.n500)),
          if (_drugId != null)
            note(
                _picked == null
                    ? 'Đã liên kết dược thư'
                    : ['Trong dược thư', _picked!.ingredient, _picked!.strength].whereType<String>().join(' · '),
                color: T.green)
          else if (_suggestions.isNotEmpty) ...[
            const SizedBox(height: 8),
            ShellCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Column(children: [for (final e in _suggestions) _drugLine(e)]),
            ),
          ] else if (_searchedEmpty || _searchFailed)
            note(_searchFailed
                ? 'Chưa tra được dược thư (kiểm tra mạng) — vẫn lưu được với tên bạn nhập.'
                : 'Không thấy trong dược thư — vẫn lưu được với tên bạn nhập.'),
          const SizedBox(height: 16),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: _S19Field(
                'Dạng thuốc',
                child: dropdown<String>(_formOptions.contains(_selectedForm) ? _selectedForm : _formOptions.first,
                    _formOptions, (v) => setState(() {
                      _selectedForm = v;
                      if (!_units.contains(_unit)) _unit = _units.first;
                    })),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              // Đơn vị nằm trong cùng ô với số.
              child: _S19Field(
                'Liều dùng mỗi buổi',
                child: Row(children: [
                  Expanded(
                    child: TextFormField(
                      controller: _doseCtrl,
                      // Nửa viên, 2,5 ml: cho nhập số thập phân (dấu phẩy hay dấu chấm đều được).
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      style: serif(16),
                      decoration: _S19Field.input(),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 6),
                  if (_units.length > 1)
                    SizedBox(width: 64, child: dropdown<String>(_unit, _units, (v) => setState(() => _unit = v)))
                  else
                    Text(_unit, style: serif(16, color: T.n700)),
                ]),
              ),
            ),
          ]),
          const SizedBox(height: 16),
          _S19Field(
            'Hướng dẫn dùng',
            child: dropdown<String>(S19.mealOptions.contains(_selectedMeal) ? _selectedMeal : S19.mealOptions.first,
                S19.mealOptions, (v) => _setMealTiming(v)),
          ),
          const SizedBox(height: 24),
          Text('Giờ uống', style: serif(20, weight: FontWeight.w600)),
          const SizedBox(height: 12),
          // 081: theo bữa ăn là mặc định; giờ tự chọn cho thuốc có giờ riêng.
          Segmented(const ['Theo bữa ăn', 'Giờ tự chọn'],
              selected: _mealMode ? 0 : 1, onTap: (i) => _setMealMode(i == 0)),
          const SizedBox(height: 12),
          if (_mealMode) ..._mealSection() else ...[
          Text('Chọn buổi, rồi chỉnh giờ theo đơn thuốc của bạn.', style: serif(14, color: T.n700)),
          const SizedBox(height: 12),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 2.6,
            children: [
              for (final slot in Slot.values)
                Builder(builder: (context) {
                  final on = _alarmTimes.any((t) => Slot.of(t) == slot);
                  final shown = _alarmTimes.where((t) => Slot.of(t) == slot).firstOrNull ?? _slotDefaults[slot]!;
                  return Semantics(
                    button: true,
                    selected: on,
                    label: 'Buổi ${slot.label}, $shown',
                    excludeSemantics: true,
                    child: Material(
                      color: on ? T.greenTint : T.n200,
                      shape: StadiumBorder(side: BorderSide(color: on ? T.green : Colors.transparent, width: 1.5)),
                      child: InkWell(
                        customBorder: const StadiumBorder(),
                        onTap: () => _toggleSlot(slot),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Row(children: [
                            Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(color: slot.color, shape: BoxShape.circle)),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(slot.label, style: serif(16, weight: FontWeight.w600)),
                                    Text(shown, style: serif(14, color: T.n700)),
                                  ]),
                            ),
                            Icon(on ? PhosphorIconsRegular.checkCircle : PhosphorIconsRegular.circle,
                                size: 24, color: on ? T.green : T.n700),
                          ]),
                        ),
                      ),
                    ),
                  );
                }),
            ],
          ),
          const SizedBox(height: 20),
          Text('Giờ đã chọn', style: serif(16, weight: FontWeight.w600)),
          const SizedBox(height: 8),
          for (var i = 0; i < _alarmTimes.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Material(
                color: T.shell,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14), side: const BorderSide(color: T.line)),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => _editTime(i),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 4, 6),
                    child: Row(children: [
                      Expanded(child: Text(_partOfDay(_alarmTimes[i]), style: serif(16))),
                      Text(_alarmTimes[i], style: serif(20, weight: FontWeight.w700)),
                      const SizedBox(width: 8),
                      const Icon(PhosphorIconsRegular.pencilSimple, size: 20, color: T.ink),
                      if (_alarmTimes.length > 1)
                        IconButton(
                          tooltip: 'Bỏ lần uống ${_alarmTimes[i]}',
                          onPressed: () => _removeTime(i),
                          icon: const Icon(PhosphorIconsRegular.x, size: 18, color: T.n700),
                        )
                      else
                        const SizedBox(width: 12),
                    ]),
                  ),
                ),
              ),
            ),
          if (_alarmTimes.length < _maxDosesPerDay)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _addTime,
                icon: const Icon(PhosphorIconsRegular.plus, size: 18),
                label: const Text('Thêm giờ khác'),
              ),
            ),
          ],
          if (bedtimeClash != null)
            note('Hướng dẫn dùng là "Trước khi ngủ" nhưng có lần uống lúc $bedtimeClash — kiểm tra lại.',
                color: T.red),
          const SizedBox(height: 20),
          Text('Thời gian dùng', style: serif(20, weight: FontWeight.w600)),
          const SizedBox(height: 12),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: _S19Field(
                'Số ngày uống',
                // Dài hạn thay ô bằng chữ; bỏ chọn thì số đã gõ vẫn còn trong ô.
                child: _longTerm
                    ? Text('Không giới hạn', style: serif(16, color: T.n700))
                    : TextFormField(
                        controller: _durationCtrl,
                        keyboardType: TextInputType.number,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(3)],
                        style: serif(16),
                        decoration: _S19Field.input(hint: 'VD: 7', suffix: 'ngày'),
                        onChanged: (_) => setState(() {}),
                      ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              // Cả nhãn lẫn ô đều mở lịch, không chỉ dòng chữ.
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () async {
                  final today = DateUtils.dateOnly(DateTime.now());
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _startDate,
                    // Thuốc đã uống từ trước (ghi lại cho đúng) hoặc bắt đầu tuần sau.
                    firstDate: today.subtract(const Duration(days: 365)),
                    lastDate: today.add(const Duration(days: 365)),
                  );
                  if (picked != null) setState(() => _startDate = DateUtils.dateOnly(picked));
                },
                child: _S19Field(
                  'Bắt đầu',
                  child: Row(children: [
                    Expanded(child: Text(_fmtDate(_startDate), style: serif(16))),
                    const Icon(PhosphorIconsRegular.calendarBlank, size: 20, color: T.n700),
                  ]),
                ),
              ),
            ),
          ]),
          const SizedBox(height: 10),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            // Huyết áp, tiểu đường: uống tới khi bác sĩ cho ngừng, chuông không tự tắt.
            Chip2('Dài hạn', selected: _longTerm, onTap: () => setState(() => _longTerm = !_longTerm)),
            const SizedBox(width: 12),
            Expanded(child: Text(_durationNote.$1, style: serif(14, color: _durationNote.$2, height: 1.45))),
          ]),
          const SizedBox(height: 16),
          _S19Field(
            'Hiện có ($_unit)',
            child: TextFormField(
              controller: _stockCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              style: serif(16),
              decoration: _S19Field.input(hint: _suggestedStock == null ? null : fmtQty(_suggestedStock!)),
              onChanged: (_) => setState(() {}),
            ),
          ),
          note(_stockCtrl.text.trim().isNotEmpty
              ? 'Dùng để nhắc mua thêm khi sắp hết.'
              : _suggestedStock == null
                  ? 'Để trống: tính đủ cho cả liệu trình khi đã có số ngày uống. Dùng để nhắc mua thêm.'
                  : 'Để trống: tính đủ cho ${_longTerm ? '30 ngày' : 'cả liệu trình'} (${fmtQty(_suggestedStock!)} $_unit). Dùng để nhắc mua thêm.'),
          const SizedBox(height: 16),
          ShellCard(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(children: [
              GestureDetector(
                onTap: () => setState(() => offlineAlarm = !offlineAlarm),
                child: ToggleRow(
                  title: 'Chuông báo thức',
                  rationale: offlineAlarm
                      ? 'Reo to đúng giờ, cả khi không có mạng.'
                      : 'Đã tắt: không có chuông, chỉ còn thông báo nhắc khi có mạng.',
                  value: offlineAlarm,
                ),
              ),
              if (offlineAlarm)
                GestureDetector(
                  onTap: () => setState(() => remindBefore = !remindBefore),
                  child: ToggleRow(
                      title: 'Báo thức sớm 5 phút',
                      rationale: 'Thêm một lần chuông 5 phút trước mỗi buổi.',
                      value: remindBefore),
                ),
            ]),
          ),
          const SizedBox(height: 16),
          Panel(
            child: HairlineRow(
              leading: const Icon(PhosphorIconsRegular.chatCircleText, size: 24, color: T.green),
              title: 'Hỏi trợ lý',
              subtitle: 'Soạn lịch giúp tôi',
              chevron: true,
              divider: false,
              onTap: () => showAssistant(context),
            ),
          ),
          // Hai nút thử chuông chỉ cho dev: người dùng không cần, và nút "khoá máy để test" lạc chỗ.
          if (kDebugMode) ...[
            const SizedBox(height: 16),
            SecondaryButton('Thử chuông báo thức ngay', onTap: () {
              final testName = _nameCtrl.text.trim().isNotEmpty ? _nameCtrl.text.trim() : 'Thuốc mẫu';
              final now = DateTime.now();
              final arg = ModalRoute.of(context)?.settings.arguments;
              final planId = arg is Map ? arg['id']?.toString() ?? '' : '';
              final stock = arg is Map ? (arg['stock_quantity'] as num?)?.toInt() ?? 10 : 10;
              go(context, 's25', {
                'drug_name': testName,
                'time': '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}',
                'dose_info': '${_doseCtrl.text} $_unit · $_selectedMeal',
                'plan_id': planId,
                'stock_quantity': stock,
                'test': true,
              });
            }),
            const SizedBox(height: 10),
            SecondaryButton('Thử báo thức sau 5 giây (khoá máy để test)', onTap: () async {
              final testName = _nameCtrl.text.trim().isNotEmpty ? _nameCtrl.text.trim() : 'Thuốc mẫu';
              await MedicationTasks.scheduleTestAlarm(testName,
                  delaySeconds: 5, dose: '${_doseCtrl.text} $_unit', note: _selectedMeal);
              toast('Đã hẹn chuông sau 5 giây! Hãy bấm nút nguồn khoá máy ngay.');
            }),
          ],
          const SizedBox(height: 24),
          _saving
              ? const Center(child: CircularProgressIndicator())
              : PrimaryButton(edit ? 'Lưu thay đổi' : 'Lưu thuốc', onTap: _save),
          // The "Ngừng thuốc này" (stop medication) button was removed from the medication tab (Fu, 18/11/2026).
        ],
      ),
    );
  }
}

/// Bottom sheet: take a photo of the prescription or pick one from the gallery, then [pickPrescription].
/// Shared by S18, the Today tab (v2) and S22 "Chụp lại đơn khác": S21 needs the picked image as its
/// route argument, so no entry point may open S21 directly.
Future<void> showPrescriptionSource(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      backgroundColor: T.shell,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(T.pageH, 20, T.pageH, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Quét đơn thuốc', style: serif(20, weight: FontWeight.w600)),
            const SizedBox(height: 12),
            HairlineRow(
              leading: const Icon(PhosphorIconsRegular.camera, size: 24, color: T.green),
              title: 'Chụp ảnh đơn thuốc',
              chevron: true,
              onTap: () {
                Navigator.of(sheet).pop();
                pickPrescription(context, ImageSource.camera);
              },
            ),
            HairlineRow(
              leading: const Icon(PhosphorIconsRegular.image, size: 24, color: T.green),
              title: 'Chọn ảnh có sẵn trong máy',
              chevron: true,
              onTap: () {
                Navigator.of(sheet).pop();
                pickPrescription(context, ImageSource.gallery);
              },
            ),
          ]),
        ),
      ),
    );

// 🐴 Ponytail: Xoá S20 (màn hình giả lập khung camera) vì YAGNI. Dùng thẳng native ImagePicker là đủ.


/// Ảnh toa từ camera hoặc thư viện (DFOI-314) → S21. Cỡ ảnh như picker.dart: đủ nét để đọc, gửi lên
/// BE (DFOI-41) nhanh và dưới mức 8 MB. Thư viện mở bộ chọn ảnh của hệ thống, không xin quyền đọc cả
/// thư viện. [replace]: từ màn dự phòng của S21, ảnh mới thay cho S21 cũ.
Future<void> pickPrescription(BuildContext context, ImageSource source, {bool replace = false}) async {
  final XFile? picked;
  try {
    picked = await ImagePicker().pickImage(source: source, maxWidth: 2200, imageQuality: 85);
  } on PlatformException catch (e) {
    if (!context.mounted) return;
    if (e.code != 'camera_access_denied') {
      toast('Không mở được ảnh. Vui lòng thử lại.', error: true);
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Chưa có quyền dùng camera', style: serif(18, weight: FontWeight.w600)),
        content: Text('Bật quyền Camera cho DrFamilyOi trong Cài đặt, hoặc chọn ảnh đơn thuốc có sẵn trong máy. (OCR_004)',
            style: serif(14)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Để sau')),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              openAppSettings();
            },
            child: const Text('Mở Cài đặt'),
          ),
        ],
      ),
    );
    return;
  }
  if (picked == null || !context.mounted) return;
  (replace ? goReplace : go)(context, 's21', File(picked.path));
}

// 57 · Giờ ăn của bạn (081). Đặt một lần; lưu xong mọi thuốc theo bữa ăn dời giờ theo, thuốc giờ tự chọn giữ nguyên.
class S57 extends StatefulWidget {
  const S57({super.key, this.load, this.save});

  /// Chỉ test truyền vào; app đọc [loadMealTimes] và lưu bằng [saveMealTimes].
  final Future<MealTimes> Function()? load;
  final Future<int> Function(MealTimes)? save;

  @override
  State<S57> createState() => _S57State();
}

class _S57State extends State<S57> {
  MealTimes _times = MealTimes.defaults;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final load = widget.load ?? (auth.supabaseReady ? loadMealTimes : null);
    load?.call().then((t) {
      if (mounted) setState(() => _times = t);
    }).catchError((_) {}); // mất mạng: hiện giờ mặc định, lưu lại vẫn được
  }

  Future<void> _pick(Meal m) async {
    final p = _times.of(m).split(':');
    final t = await showTimePicker(
        context: context, initialTime: TimeOfDay(hour: int.parse(p[0]), minute: int.parse(p[1])));
    if (t == null) return;
    final s = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    setState(() => _times = MealTimes(m == Meal.breakfast ? s : _times.breakfast, m == Meal.lunch ? s : _times.lunch,
        m == Meal.dinner ? s : _times.dinner));
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final moved = await (widget.save ?? saveMealTimes)(_times);
      // Chuông nằm trên máy: hẹn lại theo giờ mới. Máy khác hẹn lại lúc mở app.
      if (widget.save == null) await MedicationTasks.resyncAlarms();
      toast('Đã cập nhật giờ ăn · $moved lịch đổi theo');
      if (mounted) Navigator.of(context).maybePop(true);
    } catch (_) {
      toast('Chưa lưu được — kiểm tra kết nối mạng rồi thử lại.', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final error = validateMealTimes(_times);
    return Screen(
      masthead: const Masthead(kicker: 'GIỜ ĂN', title: 'Giờ ăn của bạn', back: true),
      body: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Thuốc nhắc theo bữa ăn lấy giờ từ đây. Đổi giờ ăn thì các lịch đó dời theo; lịch giờ tự chọn giữ nguyên.',
            style: serif(13, color: T.n700, height: 1.45)),
        const SizedBox(height: 12),
        for (final m in Meal.values)
          HairlineRow(
            title: 'Bữa ${m.noun}',
            trailing: Text(_times.of(m), style: serif(20, weight: FontWeight.w600, color: T.green)),
            onTap: () => _pick(m),
          ),
        if (error != null) ...[
          const SizedBox(height: 10),
          Text(error, style: serif(12.5, color: T.red, height: 1.4)),
        ],
        const SizedBox(height: 20),
        PrimaryButton(_saving ? 'Đang lưu…' : 'Lưu', onTap: error != null || _saving ? null : _save),
      ]),
    );
  }
}

// 21 · AI đang xử lý (OCR pipeline). Không đọc được thì ở lại đây với màn dự phòng (DFOI-313).
class S21 extends StatefulWidget {
  const S21({super.key});
  @override
  State<S21> createState() => _S21State();
}

class _S21State extends State<S21> {
  int step1 = 1;
  int step2 = 2;
  OcrFailure? failure;
  File? _file;

  @override
  void initState() {
    super.initState();
    // ModalRoute.of không gọi được trong initState: đợi frame đầu.
    WidgetsBinding.instance.addPostFrameCallback((_) => _processOcr());
  }

  @override
  void dispose() {
    // Ảnh chỉ để đọc toa (DFOI-314): rời S21 là xoá. Chỉ [pickPrescription] mở S21, nên đây luôn là
    // bản sao ImagePicker đặt trong cache của app, không phải ảnh gốc trong thư viện.
    try {
      _file?.deleteSync();
    } on FileSystemException catch (_) {}
    super.dispose();
  }

  Future<void> _processOcr() async {
    final arg = ModalRoute.of(context)?.settings.arguments;
    _file = arg is File ? arg : null;
    try {
      if (_file == null) throw OcrFailure.unreadable;
      setState(() { step1 = 1; step2 = 1; });

      final result = await OcrService().analyzePrescription(_file!);
      if (!mounted) return;

      setState(() { step1 = 0; step2 = 0; });

      goRoot(context, 's14'); // pop out of full screen stack
      go(context, 's18');
      go(context, 's22', result);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        step1 = 2;
        step2 = 2;
        failure = e is OcrFailure ? e : OcrFailure.service;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // 0 xong, 1 đang chạy, 2 chờ
    Widget chip(String label, String status, int state) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
            decoration: BoxDecoration(
              color: state == 0 ? T.greenTint : (state == 1 ? T.amberTint : T.ground),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: state == 0 ? T.greenMid3 : (state == 1 ? T.amber : T.n200)),
            ),
            child: Column(children: [
              Icon(
                  state == 0
                      ? PhosphorIconsRegular.checkCircle
                      : state == 1
                          ? PhosphorIconsRegular.circleNotch
                          : PhosphorIconsRegular.circle,
                  size: 20,
                  color: state == 1 ? T.amber : (state == 0 ? T.green : T.n500)),
              const SizedBox(height: 4),
              Text(label,
                  textAlign: TextAlign.center,
                  style: serif(13, weight: FontWeight.w600, color: state == 1 ? T.amber : T.ink)),
              Text(status, style: serif(12, color: T.n700)),
            ]),
          ),
        );
    String status(int s) => s == 0 ? 'Xong' : (s == 1 ? 'Đang đọc' : 'Chờ');

    final arg = ModalRoute.of(context)?.settings.arguments;
    final file = arg is File ? arg : null;
    final progress = step2 == 0 ? 1.0 : (step1 == 0 ? 0.5 : 0.2);

    return Scaffold(
      backgroundColor: T.ground,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(T.pageH, 8, T.pageH, 24),
          children: [
            Row(children: [
              RoundIconButton(PhosphorIconsRegular.x, tooltip: 'Đóng', onTap: () => go(context, 's18')),
              Expanded(
                child: Column(children: [
                  Text(failure == null ? 'Quét đơn thuốc' : 'Không đọc được đơn',
                      style: serif(18, weight: FontWeight.w600)),
                  Text('Trợ lý AI đọc đơn', style: serif(13, color: T.n700)),
                ]),
              ),
              const SizedBox(width: 48),
            ]),
            const SizedBox(height: 16),
            Container(
              height: 220,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: T.surface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: failure == null ? T.green : T.red, width: 2),
              ),
              child: file != null
                  ? Image.file(file, fit: BoxFit.cover)
                  : const Center(child: Icon(PhosphorIconsRegular.image, size: 40, color: T.n500)),
            ),
            const SizedBox(height: 16),
            // Đã lỗi thì thanh tiến trình và các bước không còn nghĩa gì: chỉ còn màn dự phòng.
            if (failure == null)
              ShellCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: const BoxDecoration(color: T.green, shape: BoxShape.circle),
                      child: const Icon(PhosphorIconsRegular.sparkle, size: 22, color: T.shell),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('AI đang phân tích đơn thuốc…', style: serif(17, weight: FontWeight.w600)),
                        Text('Đối chiếu với dược thư quốc gia', style: serif(14, color: T.green)),
                      ]),
                    ),
                    Text('${(progress * 100).round()}%', style: serif(20, weight: FontWeight.w700)),
                  ]),
                  const SizedBox(height: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(value: progress, minHeight: 6, backgroundColor: T.n200),
                  ),
                  const SizedBox(height: 14),
                  Row(children: [
                    chip('Nhận diện chữ', status(step1), step1),
                    const SizedBox(width: 8),
                    chip('Tách thuốc & liều', status(step2), step2),
                    const SizedBox(width: 8),
                    chip('Đối chiếu dược thư', status(2), 2),
                  ]),
                ]),
              )
            else ...[
              Panel(
                bg: T.redTint,
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Icon(PhosphorIconsRegular.warningCircle, size: 22, color: T.red),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Không nhận dạng được đơn thuốc. Vui lòng thử lại.',
                          style: serif(16, weight: FontWeight.w600, height: 1.35)),
                      const SizedBox(height: 4),
                      Text(failure!.message, style: serif(15, color: T.n700, height: 1.4)),
                    ]),
                  ),
                ]),
              ),
              const SizedBox(height: 16),
              Text('Mẹo chụp ảnh', style: serif(17, weight: FontWeight.w600)),
              const SizedBox(height: 8),
              for (final tip in const [
                'Đủ sáng, không loá đèn flash.',
                'Trải phẳng tờ đơn, chụp thẳng từ trên xuống.',
                'Cả tờ đơn nằm trong khung, chữ rõ nét.',
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Icon(PhosphorIconsRegular.checkCircle, size: 18, color: T.green),
                    const SizedBox(width: 8),
                    Expanded(child: Text(tip, style: serif(15, color: T.n700, height: 1.4))),
                  ]),
                ),
              const SizedBox(height: 16),
              PrimaryButton('Chụp lại',
                  icon: PhosphorIconsRegular.camera,
                  onTap: () => pickPrescription(context, ImageSource.camera, replace: true)),
              const SizedBox(height: 8),
              SecondaryButton('Chọn ảnh khác',
                  icon: PhosphorIconsRegular.image,
                  onTap: () => pickPrescription(context, ImageSource.gallery, replace: true)),
              // Không đọc được thì không lưu gì: người dùng tự nhập ở S19.
              GhostButton('Nhập tay', onTap: () => goReplace(context, 's19')),
            ],
            const SizedBox(height: 16),
            Panel(
              bg: T.shell,
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(PhosphorIconsRegular.lockSimple, size: 20, color: T.n700),
                const SizedBox(width: 10),
                Expanded(
                  child: Text('Ảnh chỉ dùng để đọc đơn thuốc và không được lưu lại. Bạn duyệt lại từng thuốc trước khi lưu.',
                      style: serif(14, color: T.n700, height: 1.45)),
                ),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

// 22 · Xác nhận kết quả OCR (OCR review).
// Chữ OCR là đầu vào không tin được. DFOI-291: không thuốc nào được lưu mà không qua luật kiểm của S19
// và kiểm tra an toàn. DFOI-343: tick các dòng đọc đúng rồi lưu một lần — cả lô qua đúng luật đó
// (medicationError) và một lượt medication-check; có xung đột thì chưa lưu thuốc nào, S23 liệt kê.
// Chạm một dòng vẫn mở S19 để sửa kỹ và lưu riêng dòng đó.
class S22 extends StatefulWidget {
  const S22({super.key, this.checkAll, this.save, this.loadMeds, this.loadMealTimes, this.lookupName});

  /// Chỉ test truyền vào; app gọi `POST /ai/medication-check` với `names`.
  final Future<MedicationCheck> Function(List<String> names)? checkAll;

  /// Chỉ test truyền vào; app lưu như S19 (OcrDraft.save). May return the saved plan id.
  final Future<Object?> Function(OcrDraft draft, MealTimes times)? save;

  /// Chỉ test truyền vào; app đọc tủ thuốc để nhận ra thuốc đã có.
  final Future<List<Map<String, dynamic>>> Function()? loadMeds;

  /// Chỉ test truyền vào; app đọc giờ ăn ở health_profiles (081).
  final Future<MealTimes> Function()? loadMealTimes;

  /// Chỉ test truyền vào; app tra tên trong dược thư ([lookupOcrName]) để tính độ tin cậy.
  final Future<OcrNameLookup> Function(String name)? lookupName;

  @override
  State<S22> createState() => _S22State();
}

/// Asks how long to take a drug when the prescription does not say; pops a function that applies the
/// choice (a day count or long-term) to a draft.
class _OcrDaysDialog extends StatefulWidget {
  final String message;

  /// Current choice of the row being changed, so the dialog opens on it.
  final int? days;
  final bool longTerm;
  const _OcrDaysDialog({required this.message, this.days, this.longTerm = false});
  @override
  State<_OcrDaysDialog> createState() => _OcrDaysDialogState();
}

class _OcrDaysDialogState extends State<_OcrDaysDialog> {
  late final _days = TextEditingController(text: widget.days?.toString() ?? '');
  late bool _longTerm = widget.longTerm;
  String? _error;

  @override
  void dispose() {
    _days.dispose();
    super.dispose();
  }

  void _done() {
    if (_longTerm) return Navigator.pop(context, (OcrDraft d) => d.asLongTerm());
    final n = int.tryParse(_days.text.trim());
    if (n == null || n < 1 || n > MedicationTasks.maxDurationDays) {
      return setState(() => _error = 'Nhập số ngày từ 1 đến ${MedicationTasks.maxDurationDays}.');
    }
    Navigator.pop(context, (OcrDraft d) => d.withDays(n));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Uống mấy ngày?'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(widget.message, style: serif(15, height: 1.4)),
          const SizedBox(height: 12),
          if (_longTerm)
            Text('Không có ngày kết thúc: nhắc tới khi bạn ngừng thuốc.', style: serif(15, color: T.n700, height: 1.4))
          else
            TextField(
              controller: _days,
              autofocus: true,
              keyboardType: TextInputType.number,
              style: serif(16),
              decoration: InputDecoration(labelText: 'Số ngày uống', hintText: 'Ví dụ: 7', errorText: _error),
            ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: Chip2('Dài hạn', selected: _longTerm, onTap: () => setState(() {
                  _longTerm = !_longTerm;
                  _error = null;
                })),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Huỷ')),
          TextButton(onPressed: _done, child: const Text('Xong')),
        ],
      );
}

/// "10 ngày · Đổi" / "Dài hạn · Đổi" / "Chọn số ngày" under an S22 row: changes that row's course only.
class _DaysChip extends StatelessWidget {
  final OcrDraft draft;
  final VoidCallback? onTap;
  const _DaysChip({required this.draft, this.onTap});

  @override
  Widget build(BuildContext context) {
    final label = draft.longTerm
        ? 'Dài hạn · Đổi'
        : draft.days != null
            ? '${draft.days} ngày · Đổi'
            : 'Chọn số ngày';
    return Align(
      alignment: Alignment.centerLeft,
      child: Material(
        color: T.ground,
        shape: const StadiumBorder(side: BorderSide(color: T.n200)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(PhosphorIconsRegular.calendarBlank, size: 16, color: T.green),
                const SizedBox(width: 6),
                Text(label, style: serif(14, weight: FontWeight.w600, color: T.green)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _S22State extends State<S22> {
  List<OcrDrug> _drugs = const [];
  List<OcrDraft> _drafts = const [];
  final _saved = <int>{};
  // row → the plan as saved (S19 or batch), with its id: the card shows what is really in the cabinet and a
  // tap reopens it on S19 for editing. Before this, a saved row kept the S22 draft on screen (an S19 edit of
  // the day count looked ignored) and could not be opened again.
  final _savedPlans = <int, Map<String, dynamic>>{};
  final _ticked = <int>{};
  final _confirmedLow = <int>{}; // dòng độ tin cậy thấp người dùng đã xác nhận tên
  final _failed = <int>{}; // lỗi mạng lúc lưu: còn tick, bấm lưu lại là thử lại
  final _flagged = <int>{}; // vừa bị bỏ chọn vì xung đột, hoặc sai luật S19
  final _errors = <int, String>{};
  // dòng → thuốc cùng tên đang dùng: không lưu thêm, chạm để sửa thuốc cũ.
  final _existing = <int, Map<String, dynamic>>{};
  // row → what the drug dictionary said about its name; missing = not answered yet (or no dictionary).
  final _lookups = <int, OcrNameLookup>{};
  MealTimes _mealTimes = MealTimes.defaults;
  bool _initialized = false;
  bool _opening = false; // chạm đúp nhanh không mở hai S19
  bool _saving = false;

  static String _key(String name) => foldVietnamese(name).replaceAll(RegExp(r'\s+'), '');

  /// Confidence from real signals (dictionary match, digits inside the name, missing dose…), never a
  /// fixed 95%. The row's own score from parsing is a ceiling: a test or a caller may already know it is low.
  OcrScore _score(int i) {
    final s = scoreOcrDrug(_drugs[i], lookup: _lookups[i]);
    return OcrScore(s.value < _drugs[i].confidence ? s.value : _drugs[i].confidence, s.reasons);
  }

  bool _low(int i) => _drugs[i].isLowConfidence || _score(i).low;

  /// Tickable: not saved yet, not already in the cabinet, has a dose and a schedule. A missing day count
  /// does not lock the row: ticking it asks for one.
  bool _eligible(int i) => !_saved.contains(i) && !_existing.containsKey(i) && _drafts[i].blocker == null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final result = ModalRoute.of(context)?.settings.arguments as OcrResult?;
    // Một thuốc đọc ra hai dòng: giữ dòng đầu.
    final seen = <String>{};
    _drugs = [for (final d in result?.drugs ?? const <OcrDrug>[]) if (seen.add(_key(d.name))) d];
    _drafts = [for (final d in _drugs) OcrDraft.of(d)];
    // Nothing is ticked for the user (Fu 18/11): a pre-ticked box tapped "to select it" unticked it instead,
    // so ticking 2 cards showed "Xác nhận & lưu (1)". A box is ticked only by the user's own tap.
    _loadContext();
    _lookupNames();
  }

  DrugDictionaryRepository? _repo;

  /// Looks every name up in the drug dictionary, all at once; each card rescores as its answer comes.
  void _lookupNames() {
    final lookup = widget.lookupName ??
        (auth.supabaseReady
            ? (String name) => lookupOcrName(name, (q, limit) => (_repo ??= SupabaseDrugDictionaryRepository()).search(q, limit: limit))
            : null);
    if (lookup == null) return;
    for (var i = 0; i < _drugs.length; i++) {
      final name = _drugs[i].name;
      lookup(name).then((r) {
        // The user may have picked the dictionary spelling meanwhile: drop an answer for the old name.
        if (mounted && _drugs[i].name == name) setState(() => _lookups[i] = r);
      });
    }
  }

  /// The user picked the dictionary's spelling of a misread name: it is now a registered name.
  void _useSuggestion(int i, String name) {
    setState(() {
      _drugs[i] = _drugs[i].withName(name);
      _drafts[i] = _drafts[i].withName(name);
      _lookups[i] = const OcrNameLookup(1);
      _confirmedLow.remove(i);
    });
  }

  /// Giờ ăn và tủ thuốc. Không đọc được thì giờ ăn mặc định và không nhận ra thuốc trùng —
  /// BE vẫn báo trùng hoạt chất lúc kiểm.
  Future<void> _loadContext() async {
    final mealLoad = widget.loadMealTimes ?? (auth.supabaseReady ? loadMealTimes : null);
    final medsLoad = widget.loadMeds ?? (auth.supabaseReady ? MedicationTasks.fetchMedications : null);
    try {
      if (mealLoad != null) {
        final t = await mealLoad();
        if (mounted) setState(() => _mealTimes = t);
      }
    } catch (_) {}
    try {
      final meds = medsLoad == null ? const <Map<String, dynamic>>[] : await medsLoad();
      final today = DateUtils.dateOnly(DateTime.now());
      final byName = <String, Map<String, dynamic>>{
        for (final m in meds)
          if (_ongoing(m, today)) _key('${m['name']}'): m,
      };
      if (!mounted) return;
      final dropped = <String>[];
      setState(() {
        for (var i = 0; i < _drugs.length; i++) {
          final m = byName[_key(_drugs[i].name)];
          if (m == null) continue;
          _existing[i] = m;
          if (_ticked.remove(i)) dropped.add(_drugs[i].name);
        }
      });
      // The cabinet answered after the user had ticked a drug that is already in it: say why the tick went.
      if (dropped.isNotEmpty) {
        toast('Đã bỏ chọn ${dropped.join(', ')}: thuốc này đã có trong tủ thuốc. Chạm vào thẻ để cập nhật.', error: true);
      }
    } catch (_) {}
  }

  // shortcut: so tên đã bỏ dấu và khoảng trắng — OCR đọc sai một chữ là không nhận ra; BE vẫn bắt trùng hoạt chất.
  static bool _ongoing(Map<String, dynamic> m, DateTime today) {
    if (m['long_term'] == true) return true;
    final start = m['start_date'], days = m['duration_days'];
    if (start is! DateTime || days is! int) return true;
    return DateUtils.dateOnly(start).add(Duration(days: days)).isAfter(today);
  }

  Future<void> _review(int i) async {
    if (_opening || _saving) return;
    if (_saved.contains(i)) return _editSaved(i);
    _opening = true;
    final d = _drugs[i];
    final dosage = d.dosage.trim();
    final existing = _existing[i];
    // Thuốc đã có: mở chính thuốc đó (giữ id, tồn kho) để gia hạn, đổi liều theo đơn mới — không tạo
    // thuốc thứ hai. Đơn mới thắng ở những gì OCR đọc được; chưa đọc được thì giữ của thuốc cũ.
    final saved = await Navigator.of(context).pushNamed('s19',
        arguments: existing != null
            ? _renewal(existing, i)
            : <String, dynamic>{
              'ocr_review': true,
              'name': d.name,
              if (dosage.isNotEmpty && dosage != 'Xem ảnh') 'dosage_per_time': dosage,
              ...ocrScheduleArgs(d.instructions),
              if (_drafts[i].days != null) 'duration_days': _drafts[i].days,
              if (_drafts[i].longTerm) 'long_term': true,
              // The prescription's total ("9 viên") is the stock, not a course-worth computed by S19.
              if (_drafts[i].quantity != null && !_drafts[i].longTerm) 'stock_quantity': _drafts[i].quantity,
            });
    _opening = false;
    if (saved is Map<String, dynamic> && mounted) {
      setState(() {
        _saved.add(i);
        _savedPlans[i] = saved;
        _ticked.remove(i);
        _failed.remove(i);
        _errors.remove(i);
      });
    }
  }

  /// A saved row opens its plan on S19 in edit mode ("Sửa thuốc", same id): never a second "Thêm thuốc"
  /// that would save the drug twice. Reads the plan again first so S19 starts from what the cabinet holds;
  /// offline, it starts from what this screen saved.
  Future<void> _editSaved(int i) async {
    final cached = _savedPlans[i];
    final id = cached?['id'];
    if (cached == null || id == null) return;
    _opening = true;
    var plan = cached;
    final load = widget.loadMeds ?? (auth.supabaseReady ? MedicationTasks.fetchMedications : null);
    try {
      final meds = load == null ? const <Map<String, dynamic>>[] : await load();
      plan = meds.where((m) => '${m['id']}' == '$id').firstOrNull ?? cached;
    } catch (_) {}
    if (!mounted) {
      _opening = false;
      return;
    }
    final result = await Navigator.of(context).pushNamed('s19', arguments: plan);
    _opening = false;
    if (result is Map<String, dynamic> && mounted) setState(() => _savedPlans[i] = result);
  }

  /// "1 viên · Sáng – Tối, sau ăn · 7 ngày" of a saved plan.
  static String _planLine(Map<String, dynamic> p) {
    final meals = [for (final c in p['alarm_meals'] as List? ?? const []) Meal.fromCode('$c')].whereType<Meal>().toList();
    final timing = '${p['meal_timing'] ?? ''}'.toLowerCase();
    final schedule = p['schedule_mode'] == 'MEAL' && meals.isNotEmpty
        ? '${meals.map((m) => m.label).join(' – ')}${timing.isEmpty ? '' : ', $timing'}'
        : [for (final t in p['alarm_times'] as List? ?? const []) MedicationTasks.hhmm('$t')].join(', ');
    final days = p['long_term'] == true
        ? 'Dài hạn'
        : p['duration_days'] != null
            ? '${p['duration_days']} ngày'
            : '';
    return ['${p['dosage_per_time'] ?? ''}', schedule, days].where((s) => s.trim().isNotEmpty).join(' · ');
  }

  /// The cabinet's plan with what the new prescription says laid over it: dose, schedule (the old
  /// times go, or S19 would keep them), and a course counted from today when the prescription gives one.
  Map<String, dynamic> _renewal(Map<String, dynamic> existing, int i) {
    final d = _drugs[i], draft = _drafts[i];
    final dosage = d.dosage.trim();
    final schedule = ocrScheduleArgs(d.instructions);
    final newSchedule = schedule.containsKey('doses_per_day') || schedule.containsKey('alarm_meals');
    return {
      ...existing,
      if (newSchedule) ...{'alarm_times': null, 'alarm_meals': null, 'schedule_mode': null},
      if (dosage.isNotEmpty && dosage != 'Xem ảnh') 'dosage_per_time': dosage,
      ...schedule,
      if (draft.days != null || draft.longTerm) ...{
        'start_date': DateUtils.dateOnly(DateTime.now()),
        'duration_days': draft.days,
        'long_term': draft.longTerm,
      },
    };
  }

  Future<void> _toggle(int i, bool on) async {
    if (!on) return setState(() => _ticked.remove(i));
    if (_low(i) && !_confirmedLow.contains(i)) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Kiểm tra lại tên thuốc'),
          content: Text('AI đọc "${_drugs[i].name}" chưa chắc (${_score(i).percent}%). '
              '${_score(i).reasons.take(2).map((r) => '$r. ').join()}Đối chiếu tên và liều với ảnh đơn trước khi chọn.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Huỷ')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Tôi đã kiểm tra tên thuốc này')),
          ],
        ),
      );
      if (ok != true || !mounted) return;
      _confirmedLow.add(i);
    }
    if (!_drafts[i].hasDuration) {
      final hint = _drafts[i].course;
      final apply = await _askDays(
          '${_drafts[i].name}: đơn không ghi số ngày.${hint?.message == null ? '' : ' ${hint!.message}'}',
          suggested: hint == null || hint.fullDays < 1 ? null : hint.fullDays);
      if (apply == null || !mounted) return;
      _drafts[i] = apply(_drafts[i]);
    }
    setState(() {
      _ticked.add(i);
      _flagged.remove(i);
    });
  }

  Future<OcrDraft Function(OcrDraft)?> _askDays(String message, {OcrDraft? current, int? suggested}) =>
      showDialog<OcrDraft Function(OcrDraft)>(
        context: context,
        builder: (_) =>
            _OcrDaysDialog(message: message, days: current?.days ?? suggested, longTerm: current?.longTerm ?? false),
      );

  /// Changes the day count (or long-term) of this one row only. The prescription may print one course
  /// for the whole visit, or the AI may misread a quantity ("30 viên") as days: the user fixes it here
  /// without opening S19, and the other rows keep their own choice.
  Future<void> _changeDays(int i) async {
    if (_saving || _saved.contains(i) || _existing.containsKey(i)) return;
    final apply = await _askDays('${_drafts[i].name}: uống mấy ngày?', current: _drafts[i]);
    if (apply == null || !mounted) return;
    setState(() {
      _drafts[i] = apply(_drafts[i]);
      _errors.remove(i);
      _flagged.remove(i);
    });
  }

  /// Select all asks once for every row without a day count; a drug that differs is edited by tapping it.
  Future<void> _toggleAll(bool on) async {
    final rows = _selectable;
    if (!on) return setState(() => _ticked.removeAll(rows));
    final noDays = [for (final i in rows) if (!_drafts[i].hasDuration) i];
    if (noDays.isNotEmpty) {
      final apply = await _askDays(
          '${noDays.length} thuốc chưa có số ngày. Lựa chọn này dùng cho cả ${noDays.length}; thuốc nào khác thì chạm vào thuốc đó để sửa.');
      if (apply == null || !mounted) return;
      for (final i in noDays) {
        _drafts[i] = apply(_drafts[i]);
      }
    }
    setState(() => _ticked.addAll(rows));
  }

  void _explainLocked(int i) {
    if (_saved.contains(i) || _saving) return;
    toast(
        _existing.containsKey(i)
            ? 'Thuốc này đã có trong tủ thuốc. Chạm vào thẻ để cập nhật.'
            : 'Thuốc này thiếu ${_drafts[i].blocker}. Chạm vào thẻ để bổ sung.',
        error: true);
  }

  /// "Chọn tất cả" không chọn hộ dòng độ tin cậy thấp chưa xác nhận: dòng đó cần người dùng đọc lại.
  List<int> get _selectable => [
        for (var i = 0; i < _drugs.length; i++)
          if (_eligible(i) && (!_low(i) || _confirmedLow.contains(i))) i,
      ];

  List<int> get _pending => [for (final i in _ticked) if (!_saved.contains(i)) i]..sort();

  Future<void> _saveSelected() async {
    final rows = _pending;
    if (rows.isEmpty || _saving) return;
    final errors = <int, String>{
      for (final i in rows) i: ?_drafts[i].error(_mealTimes),
    };
    if (errors.isNotEmpty) {
      setState(() {
        _errors
          ..clear()
          ..addAll(errors);
        _flagged.addAll(errors.keys);
      });
      toast('${_drugs[errors.keys.first].name}: ${errors.values.first}', error: true);
      return;
    }
    setState(() {
      _saving = true;
      _errors.clear();
    });
    try {
      final names = [for (final i in rows) _drafts[i].name];
      MedicationCheck check;
      try {
        check = await (widget.checkAll ?? MedicationCheckApi().checkAll)(names);
      } on AiChatException {
        check = const MedicationCheck(); // máy chủ bận: vẫn lưu như S19, nhưng nói rõ là chưa kiểm
      }
      if (!mounted) return;
      if (check.conflicts.isNotEmpty) {
        final batch = BatchConflicts(check, names);
        final decision = await Navigator.of(context).pushNamed('s23', arguments: batch);
        if (!mounted) return;
        if (decision == BatchDecision.untick) {
          final involved = batch.involved.toSet();
          // The server may name a conflict by active ingredient only, so no row matches by name. Unticking
          // nothing would bring the same S23 back on every save; untick the whole batch instead.
          final hit = [for (final i in rows) if (involved.contains(_drafts[i].name)) i];
          final drop = hit.isEmpty ? rows : hit;
          setState(() {
            _ticked.removeAll(drop);
            _flagged.addAll(drop);
          });
          toast('Đã bỏ chọn ${drop.map((i) => _drugs[i].name).join(', ')}. Chạm vào thẻ để xem và lưu riêng.');
        }
        if (decision != BatchDecision.saveAnyway) return;
      }
      final saved = <int>[];
      final plans = <int, Map<String, dynamic>>{};
      for (final i in rows) {
        try {
          if (widget.save != null) {
            final id = await widget.save!(_drafts[i], _mealTimes);
            plans[i] = _drafts[i].asPlan(id?.toString(), _mealTimes);
          } else {
            plans[i] = await _drafts[i].save(_mealTimes);
          }
          saved.add(i);
        } catch (_) {
          _failed.add(i);
        }
      }
      if (!mounted) return;
      setState(() {
        _saved.addAll(saved);
        _savedPlans.addAll(plans);
        _ticked.removeAll(saved);
        _failed.removeAll(saved);
      });
      final failed = rows.where(_failed.contains).toList();
      if (failed.isNotEmpty) {
        toast(
            'Đã lưu ${saved.length}/${rows.length} thuốc. Chưa lưu được: '
            '${failed.map((i) => _drugs[i].name).join(', ')} — kiểm tra mạng rồi bấm lưu lại.',
            error: true,
            duration: const Duration(seconds: 6));
      } else if (check.checked.isEmpty) {
        toast('Đã lưu ${saved.length} thuốc. $notCheckedNote', error: true, duration: const Duration(seconds: 6));
      } else {
        toast('Đã lưu ${saved.length} thuốc');
      }
      final notes = saved.isEmpty ? null : notesAfterSave(check);
      if (notes != null && mounted) {
        await Navigator.of(context)
            .pushNamed('s23', arguments: SavedWithNotes(check, what: '${saved.length} thuốc'));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Rời màn khi còn dòng đã tick mà chưa lưu: hỏi trước. Dòng không tick là đã chủ ý bỏ.
  Future<bool> _confirmLeave() async {
    final n = _pending.length;
    if (n == 0) return true;
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Còn $n thuốc chưa lưu'),
        content: const Text('Thoát và bỏ kết quả? Muốn lưu lại phải quét lại đơn.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Ở lại')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Bỏ', style: TextStyle(color: T.red))),
        ],
      ),
    );
    return leave == true;
  }

  Widget _drugCard(int i) {
    final d = _drugs[i];
    final draft = _drafts[i];
    final low = _low(i);
    final score = _score(i);
    final lookup = _lookups[i];
    final course = draft.course;
    final courseNote = course?.message;
    final saved = _saved.contains(i);
    final plan = saved ? _savedPlans[i] : null;
    final existing = _existing.containsKey(i);
    final missing = draft.missing;
    final ticked = _ticked.contains(i);
    final canTick = _eligible(i) && !_saving;
    final daysChip = !saved && !existing && draft.dose != null;
    final red = _flagged.contains(i) || _failed.contains(i) || (low && !saved && !existing);
    final status = saved
        ? (plan?['id'] != null ? 'Đã lưu – chạm để sửa' : 'Đã lưu', T.green)
        : existing
            ? ('Đã có trong tủ thuốc – chạm để cập nhật theo đơn mới', T.n700)
            : missing != null
                ? ('Thiếu $missing – chạm để bổ sung', T.redDeep)
                : _failed.contains(i)
                    ? ('Chưa lưu được – bấm lưu để thử lại', T.redDeep)
                    : ('Chạm để sửa', T.n700);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: T.shell,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: red ? T.red : T.n200, width: red ? 1.5 : 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        // A saved row reopens its saved plan in edit mode (_editSaved), so it is never saved twice.
        onTap: saved && plan?['id'] == null ? null : () => _review(i),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 12, 16, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              // A disabled Checkbox ignores taps, so the tap would fall through to the card and open S19.
              // Catch it here and explain why the row is locked instead.
              // A saved row is not "selected" any more: it shows a plain check, so it is never mistaken for a
              // ticked row that "Xác nhận & lưu (n)" still counts.
              // Saved (here or on S19) looks like a ticked box, same as the rows the batch saves, and is counted
              // in "Đã lưu" (Fu 18/11: rows fixed on S19 showed another icon and were left out of the count).
              if (saved)
                Semantics(
                  label: 'Đã lưu',
                  child: const SizedBox(
                    width: 48,
                    height: 48,
                    child: Icon(PhosphorIconsFill.checkSquare, size: 24, color: T.green),
                  ),
                )
              else
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: canTick ? null : () => _explainLocked(i),
                  child: Checkbox(
                    value: ticked,
                    onChanged: canTick ? (v) => _toggle(i, v == true) : null,
                    activeColor: T.green,
                  ),
                ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(plan != null ? '${plan['name'] ?? d.name}' : d.name,
                        style: serif(19,
                            weight: FontWeight.w700, height: 1.3, color: low && !saved && !existing ? T.redDeep : T.ink)),
                    // Saved: what was really saved (an S19 edit wins over the S22 chip). Not saved: the course
                    // has its own chip below while it can still be changed.
                    Text(
                        plan != null
                            ? _planLine(plan)
                            : [d.dosage, if (daysChip) draft.schedule else draft.summary]
                                .where((s) => s.trim().isNotEmpty)
                                .join(' · '),
                        style: serif(15, color: T.n700, height: 1.4)),
                    if (daysChip) ...[
                      const SizedBox(height: 6),
                      _DaysChip(draft: draft, onTap: _saving ? null : () => _changeDays(i)),
                    ],
                  ]),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: saved ? T.greenTint : (low ? T.redTint : T.ground), shape: BoxShape.circle),
                  child: Icon(saved && plan?['id'] == null ? PhosphorIconsBold.check : PhosphorIconsRegular.pencilSimple,
                      size: 20, color: saved ? T.green : (low ? T.red : T.ink)),
                ),
              ),
            ]),
            const SizedBox(height: 8),
            const Divider(),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Row(children: [
                Text('Độ tin cậy', style: serif(14, color: T.n700)),
                const SizedBox(width: 8),
                Tag('${score.percent}%',
                    bg: low ? T.redTint2 : (score.medium ? T.amberTint : T.greenTint),
                    fg: low ? T.redDeeper : (score.medium ? T.amber : T.green)),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(status.$1,
                      textAlign: TextAlign.end, style: serif(13, weight: FontWeight.w600, color: status.$2)),
                ),
              ]),
            ),
            if (_errors[i] case final e?) ...[
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Text(e, style: serif(14, color: T.redDeep, height: 1.4)),
              ),
            ],
            // Why the score is what it is: the user sees what to check, not just a number.
            if (!saved && !existing && score.reasons.isNotEmpty) ...[
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Text(score.reasons.join(' · '),
                    style: serif(13, color: low ? T.redDeep : T.n700, height: 1.4)),
              ),
            ],
            if (!saved && !existing && lookup?.suggestion != null) ...[
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _saving ? null : () => _useSuggestion(i, lookup!.suggestion!),
                  icon: const Icon(PhosphorIconsRegular.arrowsClockwise, size: 18),
                  label: Text('Dùng tên "${lookup!.suggestion}"'),
                ),
              ),
            ],
            if (low && !saved && !existing) ...[
              const SizedBox(height: 10),
              Panel(
                bg: T.redTint,
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Icon(PhosphorIconsRegular.warning, size: 20, color: T.red),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text('Kiểm tra lại tên thuốc. AI đọc chưa chắc — đối chiếu tên và liều với ảnh đơn.',
                        style: serif(14, color: T.redDeep, height: 1.45)),
                  ),
                ]),
              ),
            ],
            // Total on the prescription against the schedule: "9 viên, 2 viên/ngày × 5 ngày" is 1 viên short.
            if (courseNote != null && !saved && !existing) ...[
              const SizedBox(height: 10),
              Panel(
                bg: (course!.balance ?? 0) < 0 ? T.redTint : T.amberTint,
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(PhosphorIconsRegular.pill, size: 20, color: (course.balance ?? 0) < 0 ? T.red : T.amber),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(courseNote,
                        style: serif(14, color: (course.balance ?? 0) < 0 ? T.redDeep : T.amber, height: 1.45)),
                  ),
                ]),
              ),
            ] else if (course != null && draft.daysFromQuantity && !saved && !existing) ...[
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Text('Số ngày tính từ số lượng trên đơn: ${fmtQty(course.quantity)} viên ÷ ${fmtQty(course.perDay)} viên/ngày.',
                    style: serif(13, color: T.n700, height: 1.4)),
              ),
            ],
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final result = ModalRoute.of(context)?.settings.arguments as OcrResult?;
    final drugs = _drugs;
    final avg = drugs.isEmpty
        ? 0
        : ([for (var i = 0; i < drugs.length; i++) _score(i).value].reduce((a, b) => a + b) / drugs.length * 100).round();
    final savedCount = _saved.length;
    final pending = _pending.length;
    final selectable = _selectable;
    final allTicked = selectable.isNotEmpty && selectable.every(_ticked.contains);

    final screen = Scaffold(
      backgroundColor: T.ground,
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(T.pageH, 8, T.pageH, 0),
            child: Row(children: [
              RoundIconButton(PhosphorIconsRegular.arrowLeft, tooltip: 'Quay lại', onTap: () => back(context)),
              const SizedBox(width: 12),
              Expanded(child: Text('Xác nhận kết quả', style: serif(24, weight: FontWeight.w700))),
            ]),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(T.pageH, 16, T.pageH, 16),
              children: [
                if (result == null)
                  Panel(bg: T.shell, child: Text('Không có dữ liệu đơn thuốc.', style: serif(16, color: T.n700)))
                else ...[
                  ShellCard(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Icon(PhosphorIconsRegular.checkCircle, size: 28, color: T.green),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('Đã trích xuất ${drugs.length} loại thuốc', style: serif(18, weight: FontWeight.w600)),
                            if (savedCount > 0)
                              Text('Đã lưu $savedCount/${drugs.length}', style: serif(14, color: T.green, weight: FontWeight.w600)),
                            if (result.sourceInfo.trim().isNotEmpty)
                              Text(result.sourceInfo, style: serif(14, color: T.n700)),
                          ]),
                        ),
                        Tag('$avg% khớp'),
                      ]),
                      const SizedBox(height: 12),
                      Panel(
                        child: Row(children: [
                          const Icon(PhosphorIconsRegular.lightbulb, size: 20, color: T.green),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text('Tick các thuốc đọc đúng rồi lưu một lần. Chạm một thuốc để sửa kỹ.',
                                style: serif(14, height: 1.45)),
                          ),
                        ]),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 16),
                  Row(children: [
                    Checkbox(
                      value: allTicked,
                      onChanged: selectable.isEmpty || _saving ? null : (v) => _toggleAll(v == true),
                      activeColor: T.green,
                    ),
                    Text('Chọn tất cả', style: serif(16, weight: FontWeight.w600)),
                    const Spacer(),
                    // Saved rows (batch or one by one on S19) count too, so the numbers add up to what is on screen.
                    Text(savedCount > 0 ? 'Đã lưu $savedCount · Đã chọn $pending/${drugs.length - savedCount}' : 'Đã chọn $pending/${drugs.length}',
                        style: serif(14, color: T.n700)),
                  ]),
                  const SizedBox(height: 8),
                  for (var i = 0; i < drugs.length; i++) _drugCard(i),
                  Panel(
                    child: HairlineRow(
                      leading: const Icon(PhosphorIconsRegular.sparkle, size: 24, color: T.green),
                      title: 'AI giải thích đơn',
                      subtitle: 'Công dụng và cách phối hợp các thuốc này',
                      chevron: true,
                      divider: false,
                      onTap: () => go(context, 's27'),
                    ),
                  ),
                ],
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(T.pageH, 12, T.pageH, 12),
            child: Column(children: [
              // Everything saved: nothing left to confirm, only "Xong".
              if (_saved.length < drugs.length) ...[
                PrimaryButton(_saving ? 'Đang kiểm tra…' : 'Xác nhận & lưu ($pending)',
                    icon: PhosphorIconsRegular.checkCircle, onTap: pending == 0 || _saving ? null : _saveSelected),
                const SizedBox(height: 8),
              ],
              SecondaryButton('Xong', onTap: _saving ? null : () => back(context)),
              GhostButton('Chụp lại đơn khác', onTap: () async {
                if (_saving) return;
                if (await _confirmLeave() && context.mounted) {
                  await showPrescriptionSource(context);
                }
              }),
            ]),
          ),
        ]),
      ),
    );
    return PopScope(
      canPop: pending == 0 && !_saving,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || _saving) return;
        if (await _confirmLeave() && context.mounted) Navigator.of(context).pop();
      },
      child: screen,
    );
  }
}
