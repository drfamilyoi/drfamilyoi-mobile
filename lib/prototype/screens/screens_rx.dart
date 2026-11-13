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
import '../../features/rx/drug_suggest.dart';
import '../../features/rx/meal_schedule.dart';
import '../../features/rx/medication_draft.dart';
import '../../features/rx/medication_tasks.dart';
import '../../screens/drug_dictionary/drug_dictionary_repository.dart';
import '../design.dart';
import '../customer_tab_activity.dart';

// 18 · Đơn thuốc của tôi (Prescriptions). Tab: Thuốc.
class S18 extends StatefulWidget {
  final Future<List<Map<String, dynamic>>> Function()? load;
  const S18({super.key, this.load});
  @override
  State<S18> createState() => _S18State();
}

class _S18State extends State<S18> with CustomerTabRefresh<S18> {
  @override
  Future<void> refreshTab() => _load();
  List<Map<String, dynamic>> _meds = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// S19 quay về bằng pop, nên S18 tự tải lại thay vì để S19 đẩy thêm một S18 mới.
  Future<void> _openS19([Map<String, dynamic>? med]) async {
    await Navigator.of(context).pushNamed('s19', arguments: med);
    if (mounted) _load();
  }

  Future<void> _load() async {
    try {
      final data = await (widget.load ?? MedicationTasks.fetchMedications)();
      if (mounted) setState(() { _meds = data; _loading = false; });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Widget _tile(BuildContext c, dynamic icon, String label, String sub, {required bool filled, required VoidCallback onTap}) =>
      Expanded(
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: filled ? T.green : null,
              border: Border.all(color: filled ? T.green : T.ink, width: 1),
              borderRadius: BorderRadius.circular(2),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PhosphorIcon(icon, size: 30, color: filled ? T.ground : T.green),
                const SizedBox(height: 30),
                Text(label, style: serif(15.5, weight: FontWeight.w600, color: filled ? T.ground : T.ink)),
                const SizedBox(height: 4),
                Text(sub, style: serif(10.5, weight: FontWeight.w600, spacing: 1, color: filled ? T.greenMid3 : T.n600)),
              ],
            ),
          ),
        ),
      );

  Widget _rx(BuildContext c, Map<String, dynamic> med, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300, width: 1))),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Expanded(child: Text(med['name'] ?? '', style: serif(16, weight: FontWeight.w600))),
                GestureDetector(
                  onTap: () => _openS19(med),
                  child: PhosphorIcon(PhosphorIconsDuotone.pencilSimple, size: 18, color: T.n600),
                ),
              ]),
              const SizedBox(height: 4),
              Text('${med['form'] ?? ''} · ${med['dosage_per_time'] ?? ''} · ${med['doses_per_day'] ?? 0}x/ngày', style: serif(12, color: T.n600)),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Screen(
      tab: 's18',
      onRefresh: refreshPage,
      masthead: Masthead(kicker: 'THUỐC · UC-32', title: 'Đơn thuốc của tôi', trailing: '${_meds.length} đơn'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 🐴 ponytail: native camera, no fake S20 screen
                _tile(context, PhosphorIconsDuotone.scan, 'Chụp đơn thuốc', 'OCR · UC-37', filled: true,
                    onTap: () => pickPrescription(context, ImageSource.camera)),
                const SizedBox(width: 12),
                _tile(context, PhosphorIconsDuotone.plusCircle, 'Thêm thủ công', 'NHẬP TAY', filled: false, onTap: () => _openS19()),
              ],
            ),
          ),
          const SizedBox(height: 10),
          GestureDetector(
            onTap: () => pickPrescription(context, ImageSource.gallery),
            child: Text('Chọn ảnh đơn thuốc có sẵn trong máy',
                style: serif(13, color: T.ink, decoration: TextDecoration.underline)),
          ),
          const SectionLabel('ĐANG DÙNG'),
          if (_loading)
            const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()))
          else if (_meds.isEmpty)
            Padding(padding: const EdgeInsets.symmetric(vertical: 20), child: Text('Chưa có đơn thuốc nào.', style: serif(14, color: T.n600)))
          else
            for (final med in _meds) _rx(context, med, () => _openS19(med)),
          const SectionLabel('CÔNG CỤ'),
          // ponytail: mở trực tiếp S25 để phát chuông và hiển thị màn hình báo thức
          HairlineRow(leading: PhosphorIcon(PhosphorIconsDuotone.bellRinging, size: 22, color: T.green), title: 'Thử chuông báo thức', subtitle: 'Phát thử chuông báo thức offline · UC-38', chevron: true, onTap: () {
            final firstMed = _meds.isNotEmpty ? _meds.first : null;
            go(context, 's25', {
              'drug_name': firstMed?['name'] ?? 'Paracetamol 500mg',
              'dose_info': '${firstMed?['dosage_per_time'] ?? '1 viên'} · ${firstMed?['meal_timing'] ?? 'Sau ăn'}',
              'plan_id': firstMed?['id'] ?? '',
              'stock_quantity': firstMed?['stock_quantity'] ?? 10,
              'test': true,
            });
          }),
          HairlineRow(leading: PhosphorIcon(PhosphorIconsDuotone.listChecks, size: 22, color: T.green), title: 'Tương tác đa thuốc', chevron: true, onTap: () => go(context, 's24')),
          HairlineRow(leading: PhosphorIcon(PhosphorIconsDuotone.sparkle, size: 22, color: T.green), title: 'AI giải thích đơn', subtitle: 'Từng thuốc đang dùng · UC-43', chevron: true, onTap: () => go(context, 's27')),
          HairlineRow(leading: PhosphorIcon(PhosphorIconsDuotone.clockCounterClockwise, size: 22, color: T.green), title: 'Nhật ký uống thuốc', subtitle: 'Liều đã uống / bỏ lỡ · UC-36', chevron: true, onTap: () => go(context, 's49')),
          HairlineRow(leading: PhosphorIcon(PhosphorIconsDuotone.bellRinging, size: 22, color: T.green), title: 'Nhắc mua thêm thuốc', chevron: true, onTap: () => go(context, 's26')),
          HairlineRow(leading: PhosphorIcon(PhosphorIconsDuotone.magnifyingGlass, size: 22, color: T.green), title: 'Tra cứu dược thư', chevron: true, onTap: () => go(context, 's36')),
        ],
      ),
    );
  }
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
  static ({List<String> times, List<Meal> meals}) mealSlots(Set<Meal> meals, MealTimes times, int offset) {
    final sorted = [...meals]..sort((a, b) => a.index.compareTo(b.index));
    return (times: [for (final m in sorted) mealSlotTime(m, times, offset)], meals: sorted);
  }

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
        border: InputBorder.none,
        contentPadding: EdgeInsets.zero,
        hintText: hint,
        hintStyle: serif(14.5, color: T.n500),
        suffixText: suffix,
        suffixStyle: serif(14.5, color: T.n600),
      );

  @override
  State<_S19Field> createState() => _S19FieldState();
}

class _S19FieldState extends State<_S19Field> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(widget.label, style: serif(11, weight: FontWeight.w600, color: T.n600)),
        Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onFocusChange: (f) => setState(() => _focused = f),
          child: Container(
            height: 48,
            alignment: Alignment.centerLeft,
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: _focused ? T.ink : T.n400, width: _focused ? 1.5 : 1)),
            ),
            child: widget.child,
          ),
        ),
      ]);
}

class S19 extends StatefulWidget {
  static const mealOptions = ['Sau ăn', 'Trước ăn', 'Trong khi ăn', 'Trước khi ngủ', 'Không phụ thuộc bữa ăn'];
  const S19({super.key, this.searchDrugs, this.loadMealTimes});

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
  ({List<String> times, List<Meal> meals}) get _mealSlots => S19Times.mealSlots(_meals, _mealTimes, _mealOffset);

  @override
  void initState() {
    super.initState();
    _reloadMealTimes();
  }

  /// Không đọc được (mất mạng) thì dùng giờ mặc định; lần đổi giờ ăn sau ở S57 sẽ dời lại cho đúng.
  Future<void> _reloadMealTimes() async {
    final load = widget.loadMealTimes ?? (auth.supabaseReady ? loadMealTimes : null);
    if (load == null) return;
    try {
      final t = await load();
      if (mounted) setState(() => _mealTimes = t);
    } catch (_) {}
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
      const SectionLabel('UỐNG VÀO BỮA'),
      Row(children: [
        for (final m in Meal.values)
          Expanded(
            child: GestureDetector(
              onTap: () => _toggleMeal(m),
              child: Container(
                height: 40,
                margin: EdgeInsets.only(right: m != Meal.dinner ? 6 : 0),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: _meals.contains(m) ? T.green : null,
                  border: Border.all(color: _meals.contains(m) ? T.green : T.n400),
                  borderRadius: BorderRadius.circular(2),
                ),
                child: Text(m.label,
                    style: serif(15, weight: FontWeight.w600, color: _meals.contains(m) ? T.ground : T.ink)),
              ),
            ),
          ),
      ]),
      const SizedBox(height: 8),
      const SectionLabel('GIỜ UỐNG'),
      for (var i = 0; i < slots.times.length; i++)
        Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300))),
          child: Text('${slots.times[i]} · $relation bữa ${slots.meals[i].noun}',
              style: serif(17, weight: FontWeight.w600, color: T.green)),
        ),
      GestureDetector(
        onTap: () async {
          await Navigator.of(context).pushNamed('s57');
          _reloadMealTimes();
        },
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text('Giờ ăn của bạn: $_mealTimes — Đổi',
              style: serif(12.5, color: T.green, decoration: TextDecoration.underline)),
        ),
      ),
    ];
  }

  static const _formOptions = ['Viên nén', 'Viên nang', 'Gói bột', 'Siro / Dung dịch', 'Thuốc tiêm', 'Thuốc bôi / nhỏ giọt'];
  /// Chặn gõ nhầm (100 thay vì 1,0), không phải giới hạn y khoa.
  static const _maxPerDose = {'viên': 10, 'gói': 5, 'ml': 100, 'UI': 300, 'giọt': 50, 'lần': 10};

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
  static const int _minDosesPerDay = 1;
  static const int _maxDosesPerDay = 6;

  void _syncDefaultTimes(int count) {
    final clamped = count.clamp(_minDosesPerDay, _maxDosesPerDay);
    setState(() {
      doses = clamped;
      _alarmTimes = S19Times.resize(_alarmTimes, clamped);
    });
  }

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
  /// [saved] = true báo cho màn gọi (S22 đánh dấu dòng OCR) rằng thuốc đã lưu thật.
  void _leave([bool saved = false]) {
    final nav = Navigator.of(context);
    nav.canPop() ? nav.pop(saved) : goRoot(context, 's18');
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      final arg = ModalRoute.of(context)?.settings.arguments;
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
        if (arg['id'] != null && stock is num) _stockCtrl.text = fmtQty(stock);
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
              .map((e) => e.toString().trim())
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
    if (name.isEmpty) {
      toast('Vui lòng nhập tên thuốc');
      return;
    }
    final amount = parseQty(_doseCtrl.text);
    final maxPerDose = _maxPerDose[_unit] ?? 20;
    if (amount == null || amount <= 0 || amount > maxPerDose) {
      toast('Liều mỗi lần không hợp lệ (lớn hơn 0, tối đa $maxPerDose $_unit)');
      return;
    }
    final days = _durationDays;
    if (!_longTerm && days == null) {
      toast('Nhập số ngày uống từ 1 đến ${MedicationTasks.maxDurationDays}, hoặc chọn Dài hạn');
      return;
    }
    final stockText = _stockCtrl.text.trim();
    final stock = stockText.isEmpty ? _suggestedStock : parseQty(stockText);
    if (stock == null || stock < 0) {
      toast('Số còn lại không hợp lệ');
      return;
    }
    // 081: theo bữa thì giờ nhắc suy từ giờ ăn, bữa của từng cữ đi kèm.
    final mealSlots = _mealMode ? _mealSlots : null;
    final times = mealSlots?.times ?? _alarmTimes;
    final count = mealSlots?.times.length ?? doses;
    if (times.isEmpty) {
      toast('Vui lòng chọn ít nhất 1 giờ nhắc');
      return;
    }
    if (count < _minDosesPerDay || count > _maxDosesPerDay || times.length > _maxDosesPerDay) {
      toast('Tối đa $_maxDosesPerDay lần uống/ngày để đảm bảo an toàn y tế');
      return;
    }

    setState(() => _saving = true);
    try {
      final arg = ModalRoute.of(context)?.settings.arguments;
      // S30 mở S19 với lịch trợ lý soạn sẵn: có map nhưng chưa có id = vẫn là thêm mới.
      final edit = arg is Map<String, dynamic> && arg['id'] != null;
      final id = edit ? arg['id'] : null;
      final dosageText = Dosage(amount, _unit, _selectedForm).perTime;
      // DFOI-42 / DFOI-60: dị ứng, bệnh nền, tương tác trước khi lưu; có xung đột thì S23 hỏi.
      final check = await checkBeforeSaving(context, name);
      if (check == null || !mounted) return;

      if (edit) {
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
          stockQuantity: stock,
          startDate: _startDate,
          longTerm: _longTerm,
          commercialDrugId: _drugId,
          scheduleMode: _mealMode ? 'MEAL' : 'CUSTOM',
          mealOffsetMinutes: _mealMode ? _mealOffset : null,
          slotMeals: mealSlots?.meals,
        );
      } else {
        await MedicationTasks.saveMedication(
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
        );
      }
      if (mounted) {
        toastSaved(check, name);
        // Lưu ý thực phẩm (044) chưa ai thấy: S23 cho đọc, lịch đã lưu rồi. Chỉ khi thêm mới — sửa
        // giờ uống Warfarin không cần đọc lại. Thay S19 để back không về form đã lưu (lưu trùng).
        final notes = edit ? null : notesAfterSave(check);
        notes == null
            ? _leave(true)
            : Navigator.of(context).pushReplacementNamed('s23', arguments: notes, result: true);
      }
    } catch (_) {
      // Không còn "lưu offline" giả: thuốc chưa lên server thì nói thẳng, form giữ nguyên.
      toast('Chưa lưu được — kiểm tra kết nối mạng rồi thử lại.', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final route = ModalRoute.of(context)?.settings.arguments;
    final edit = route is Map<String, dynamic> && route['id'] != null;

    return Screen(
      masthead: Masthead(
          kicker: edit ? 'SỬA LỊCH · UC-34' : 'NHẬP TAY · UC-33',
          title: edit ? 'Sửa lịch nhắc' : 'Thêm thuốc',
          back: true,
          onBack: _leave),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          UnderlineField('Tên thuốc', '',
              focused: true, controller: _nameCtrl,
              suffix: _searching
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : PhosphorIcon(
                      _drugId != null ? PhosphorIconsDuotone.checkCircle : PhosphorIconsDuotone.magnifyingGlass,
                      size: 18,
                      color: _drugId != null ? T.green : T.n500)),
          if (_drugId != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                _picked == null
                    ? 'Đã liên kết dược thư'
                    : ['Trong dược thư', _picked!.ingredient, _picked!.strength].whereType<String>().join(' · '),
                style: serif(12, color: T.green, height: 1.35),
              ),
            )
          else if (_suggestions.isNotEmpty) ...[
            const SizedBox(height: 4),
            for (final e in _suggestions) _drugLine(e),
          ] else if (_searchedEmpty || _searchFailed)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                  _searchFailed
                      ? 'Chưa tra được dược thư (kiểm tra mạng) — vẫn lưu được với tên bạn nhập.'
                      : 'Không thấy trong dược thư — vẫn lưu được với tên bạn nhập.',
                  style: serif(12, color: T.n600, height: 1.35)),
            ),
          const SizedBox(height: 16),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: _S19Field(
                'DẠNG THUỐC',
                child: DropdownButton<String>(
                  value: _formOptions.contains(_selectedForm) ? _selectedForm : _formOptions.first,
                  isExpanded: true,
                  isDense: true,
                  underline: const SizedBox.shrink(),
                  items: _formOptions.map((f) => DropdownMenuItem(value: f, child: Text(f, style: serif(14.5)))).toList(),
                  onChanged: (v) => setState(() {
                    _selectedForm = v!;
                    if (!_units.contains(_unit)) _unit = _units.first;
                  }),
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              // Đơn vị nằm trong cùng ô, chung một gạch chân với số.
              child: _S19Field(
                'LIỀU MỖI LẦN',
                child: Row(children: [
                  Expanded(
                    child: TextFormField(
                      controller: _doseCtrl,
                      // Nửa viên, 2,5 ml: cho nhập số thập phân (dấu phẩy hay dấu chấm đều được).
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      style: serif(14.5),
                      decoration: _S19Field.input(),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (_units.length > 1)
                    DropdownButton<String>(
                      value: _unit,
                      isDense: true,
                      underline: const SizedBox.shrink(),
                      items: _units.map((u) => DropdownMenuItem(value: u, child: Text(u, style: serif(14.5)))).toList(),
                      onChanged: (v) => setState(() => _unit = v!),
                    )
                  else
                    Text(_unit, style: serif(14.5, color: T.n700)),
                ]),
              ),
            ),
          ]),
          const SizedBox(height: 16),
          Segmented(const ['Theo bữa ăn', 'Giờ tự chọn'],
              selected: _mealMode ? 0 : 1, onTap: (i) => _setMealMode(i == 0)),
          const SizedBox(height: 4),
          if (_mealMode) ..._mealSection() else ...[
          // Một chỗ chọn số lần (trước đây: nút −/+, dãy số 1–6 và "+ Thêm giờ" cùng làm một việc),
          // một dòng cho mỗi giờ uống.
          const SectionLabel('SỐ LẦN MỖI NGÀY'),
          Row(children: [
            for (var n = _minDosesPerDay; n <= _maxDosesPerDay; n++)
              Expanded(
                child: GestureDetector(
                  onTap: () => _syncDefaultTimes(n),
                  child: Container(
                    height: 40,
                    margin: EdgeInsets.only(right: n < _maxDosesPerDay ? 6 : 0),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: doses == n ? T.green : null,
                      border: Border.all(color: doses == n ? T.green : T.n400),
                      borderRadius: BorderRadius.circular(2),
                    ),
                    child: Text('$n', style: serif(15, weight: FontWeight.w600, color: doses == n ? T.ground : T.ink)),
                  ),
                ),
              ),
          ]),
          const SizedBox(height: 8),
          const SectionLabel('GIỜ UỐNG'),
          for (var i = 0; i < _alarmTimes.length; i++)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 6),
              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300))),
              child: Row(children: [
                SizedBox(width: 64, child: Text(_partOfDay(_alarmTimes[i]), style: serif(13, color: T.n600))),
                Expanded(
                  child: GestureDetector(
                    onTap: () => _editTime(i),
                    behavior: HitTestBehavior.opaque,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(children: [
                        Text(_alarmTimes[i], style: serif(20, weight: FontWeight.w600, color: T.green)),
                        const SizedBox(width: 8),
                        PhosphorIcon(PhosphorIconsDuotone.pencilSimple, size: 16, color: T.n500),
                      ]),
                    ),
                  ),
                ),
                if (_alarmTimes.length > 1)
                  Semantics(
                    label: 'Bỏ lần uống ${_alarmTimes[i]}',
                    button: true,
                    child: GestureDetector(
                      onTap: () => _removeTime(i),
                      behavior: HitTestBehavior.opaque,
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: PhosphorIcon(PhosphorIconsDuotone.x, size: 16, color: T.n500),
                      ),
                    ),
                  ),
              ]),
            ),
          if (_selectedMeal == 'Trước khi ngủ' &&
              _alarmTimes.any((t) => (int.tryParse(t.split(':').first) ?? 0) >= 5 && (int.tryParse(t.split(':').first) ?? 0) < 18))
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                  'Bữa ăn đang là "Trước khi ngủ" nhưng có lần uống lúc '
                  '${_alarmTimes.firstWhere((t) => (int.tryParse(t.split(':').first) ?? 0) >= 5 && (int.tryParse(t.split(':').first) ?? 0) < 18)} — kiểm tra lại.',
                  style: serif(12, color: T.red, height: 1.4)),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('Chạm vào giờ để đổi. Muốn thêm lần uống thì chọn số lần ở trên.',
                style: serif(11.5, color: T.n600, height: 1.45)),
          ),
          ],
          const SizedBox(height: 16),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: _S19Field(
                'SỐ NGÀY UỐNG',
                // Dài hạn thay ô bằng chữ; bỏ chọn thì số đã gõ vẫn còn trong ô.
                child: _longTerm
                    ? Text('Không giới hạn', style: serif(14.5, color: T.n600))
                    : TextFormField(
                        controller: _durationCtrl,
                        keyboardType: TextInputType.number,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(3)],
                        style: serif(14.5),
                        decoration: _S19Field.input(hint: 'VD: 7', suffix: 'ngày'),
                        onChanged: (_) => setState(() {}),
                      ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: _S19Field(
                'BỮA ĂN',
                child: DropdownButton<String>(
                  value: S19.mealOptions.contains(_selectedMeal) ? _selectedMeal : S19.mealOptions.first,
                  isExpanded: true,
                  isDense: true,
                  underline: const SizedBox.shrink(),
                  items: S19.mealOptions.map((m) => DropdownMenuItem(value: m, child: Text(m, style: serif(14.5)))).toList(),
                  onChanged: (v) => _setMealTiming(v!),
                ),
              ),
            ),
          ]),
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(children: [
              // Huyết áp, tiểu đường: uống tới khi bác sĩ cho ngừng, chuông không tự tắt.
              Chip2('Dài hạn', selected: _longTerm, onTap: () => setState(() => _longTerm = !_longTerm)),
              const SizedBox(width: 12),
              Expanded(child: Text(_durationNote.$1, style: serif(11.5, color: _durationNote.$2, height: 1.45))),
            ]),
          ),
          const SizedBox(height: 16),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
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
                  'BẮT ĐẦU',
                  child: Row(children: [
                    Expanded(child: Text(_fmtDate(_startDate), style: serif(14.5))),
                    PhosphorIcon(PhosphorIconsDuotone.calendarBlank, size: 18, color: T.n600),
                  ]),
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: _S19Field(
                'HIỆN CÓ ($_unit)',
                child: TextFormField(
                  controller: _stockCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  style: serif(14.5),
                  decoration: _S19Field.input(hint: _suggestedStock == null ? null : fmtQty(_suggestedStock!)),
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ),
          ]),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              _stockCtrl.text.trim().isNotEmpty
                  ? 'Dùng để nhắc mua thêm khi sắp hết.'
                  : _suggestedStock == null
                      ? 'Để trống: tính đủ cho cả liệu trình khi đã có số ngày uống. Dùng để nhắc mua thêm.'
                      : 'Để trống: tính đủ cho ${_longTerm ? '30 ngày' : 'cả liệu trình'} (${fmtQty(_suggestedStock!)} $_unit). Dùng để nhắc mua thêm.',
              style: serif(11.5, color: T.n600, height: 1.45),
            ),
          ),
          const SizedBox(height: 20),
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
              child: ToggleRow(title: 'Báo thức sớm 5 phút', rationale: 'Thêm một lần chuông 5 phút trước mỗi cữ.', value: remindBefore),
            ),
          // Hai nút thử chuông chỉ cho dev: người dùng không cần, và nút "khoá máy để test" lạc chỗ.
          if (kDebugMode) ...[
          SecondaryButton('Thử chuông báo thức ngay', border: T.green, text: T.green, onTap: () {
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
          SecondaryButton('Thử báo thức sau 5 giây (khoá máy để test)', border: T.ink, text: T.ink, onTap: () async {
            final testName = _nameCtrl.text.trim().isNotEmpty ? _nameCtrl.text.trim() : 'Thuốc mẫu';
            await MedicationTasks.scheduleTestAlarm(testName, delaySeconds: 5,
                dose: '${_doseCtrl.text} $_unit', note: _selectedMeal);
            toast('Đã hẹn chuông sau 5 giây! Hãy bấm nút nguồn khoá máy ngay.');
          }),
          ],
          const SizedBox(height: 16),
          _saving
              ? const Center(child: CircularProgressIndicator())
              : PrimaryButton(edit ? 'Lưu thay đổi' : 'Lưu lịch nhắc', onTap: _save),
          if (edit) ...[
            const SizedBox(height: 10),
            SecondaryButton('Ngừng thuốc này', border: T.red, text: T.red, onTap: () async {
              final confirm = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: Text('Ngừng thuốc này?', style: serif(18, weight: FontWeight.w600)),
                  content: Text('Báo thức của thuốc này sẽ tắt và thuốc rời khỏi danh sách đang dùng. Nhật ký các liều đã uống vẫn được giữ.', style: serif(14)),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Huỷ')),
                    TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text('Ngừng', style: TextStyle(color: T.red))),
                  ],
                ),
              );
              if (confirm != true || !mounted) return;
              try {
                final arg = ModalRoute.of(context)?.settings.arguments;
                final id = arg is Map ? arg['id']?.toString() : null;
                if (id != null) {
                  await MedicationTasks.deleteMedication(id);
                  if (mounted) {
                    toast('Đã ngừng thuốc');
                    _leave();
                  }
                }
              } catch (_) {
                toast('Chưa ngừng được — kiểm tra kết nối mạng rồi thử lại.', error: true);
              }
            }),
            const SizedBox(height: 10),
            Text('Ngừng thuốc không xoá nhật ký liều đã ghi trước đó (UC-35).',
                style: serif(11.5, color: T.n600, height: 1.45)),
          ],
        ],
      ),
    );
  }
}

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
    Widget step(String label, String meta, int state) {
      // 0 done, 1 running, 2 pending
      Widget icon;
      if (state == 0) {
        icon = PhosphorIcon(PhosphorIconsDuotone.checkCircle, size: 20, color: T.green);
      } else if (state == 1) {
        icon = PhosphorIcon(PhosphorIconsDuotone.circleNotch, size: 20, color: T.green);
      } else {
        icon = PhosphorIcon(PhosphorIconsDuotone.circle, size: 20, color: T.n400);
      }
      return Opacity(
        opacity: state == 2 ? 0.5 : 1,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: state == 1 ? T.ink : T.n300, width: 1))),
          child: Row(children: [
            icon,
            const SizedBox(width: 12),
            Expanded(child: Text(label, style: serif(14.5, weight: state == 1 ? FontWeight.w700 : FontWeight.w400))),
            Text(meta, style: serif(12, color: T.n600)),
          ]),
        ),
      );
    }

    final arg = ModalRoute.of(context)?.settings.arguments;
    final file = arg is File ? arg : null;

    return Screen(
      masthead: Masthead(kicker: 'OCR · UC-37', title: failure == null ? 'AI đang xử lý' : 'Không đọc được đơn',
          back: true, onBack: () => go(context, 's18')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            height: 172,
            width: double.infinity,
            decoration: BoxDecoration(color: T.surface, border: Border.all(color: T.n300, width: 1)),
            child: Stack(children: [
              if (file != null)
                Positioned.fill(
                  child: Image.file(file, fit: BoxFit.cover),
                ),
              Positioned(top: 10, left: 12, child: microLabel('ẢNH ĐƠN THUỐC', color: file != null ? T.ground : T.n600, size: 9.5)),
            ]),
          ),
          const SizedBox(height: 16),
          // Đã lỗi thì thanh tiến trình và các bước không còn nghĩa gì: chỉ còn màn dự phòng.
          if (failure == null) ...[
            Stack(children: [
              Container(height: 3, color: T.n300),
              FractionallySizedBox(widthFactor: step2 == 0 ? 1.0 : (step1 == 0 ? 0.5 : 0.2), child: Container(height: 3, color: T.green)),
            ]),
            const SizedBox(height: 8),
            step('Nhận diện văn bản (Gemini)', '', step1),
            step('Tách dòng thuốc & Liều lượng', '', step2),
            step('Đối chiếu dược thư', '', 2),
          ] else ...[
            Panel(
              bg: T.redTint,
              border: T.red,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Không nhận dạng được đơn thuốc. Vui lòng thử lại.',
                    style: serif(15, weight: FontWeight.w600, color: T.redDeep, height: 1.35)),
                const SizedBox(height: 6),
                Text(failure!.message, style: serif(13, color: T.redDeep, height: 1.4)),
              ]),
            ),
            const SizedBox(height: 14),
            microLabel('MẸO CHỤP ẢNH'),
            const SizedBox(height: 6),
            for (final tip in const [
              'Đủ sáng, không loá đèn flash.',
              'Trải phẳng tờ đơn, chụp thẳng từ trên xuống.',
              'Cả tờ đơn nằm trong khung, chữ rõ nét.',
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text('•  $tip', style: serif(13, color: T.n700, height: 1.4)),
              ),
            const SizedBox(height: 16),
            PrimaryButton('Chụp lại', onTap: () => pickPrescription(context, ImageSource.camera, replace: true)),
            const SizedBox(height: 8),
            SecondaryButton('Chọn ảnh khác', onTap: () => pickPrescription(context, ImageSource.gallery, replace: true)),
            const SizedBox(height: 8),
            // Không đọc được thì không lưu gì: người dùng tự nhập ở S19.
            GhostButton('Nhập tay', onTap: () => goReplace(context, 's19')),
          ],
          const SizedBox(height: 12),
          Text('Ảnh chỉ dùng để đọc đơn thuốc và không được lưu lại.', style: serif(12, color: T.n600, height: 1.45)),
        ],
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
  const S22({super.key, this.checkAll, this.save, this.loadMeds, this.loadMealTimes});

  /// Chỉ test truyền vào; app gọi `POST /ai/medication-check` với `names`.
  final Future<MedicationCheck> Function(List<String> names)? checkAll;

  /// Chỉ test truyền vào; app lưu như S19 (OcrDraft.save).
  final Future<void> Function(OcrDraft draft, MealTimes times)? save;

  /// Chỉ test truyền vào; app đọc tủ thuốc để nhận ra thuốc đã có.
  final Future<List<Map<String, dynamic>>> Function()? loadMeds;

  /// Chỉ test truyền vào; app đọc giờ ăn ở health_profiles (081).
  final Future<MealTimes> Function()? loadMealTimes;

  @override
  State<S22> createState() => _S22State();
}

/// Asks how long to take a drug when the prescription does not say; pops a function that applies the
/// choice (a day count or long-term) to a draft.
class _OcrDaysDialog extends StatefulWidget {
  final String message;
  const _OcrDaysDialog({required this.message});
  @override
  State<_OcrDaysDialog> createState() => _OcrDaysDialogState();
}

class _OcrDaysDialogState extends State<_OcrDaysDialog> {
  final _days = TextEditingController();
  bool _longTerm = false;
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

class _S22State extends State<S22> {
  List<OcrDrug> _drugs = const [];
  List<OcrDraft> _drafts = const [];
  final _saved = <int>{};
  final _ticked = <int>{};
  final _confirmedLow = <int>{}; // dòng độ tin cậy thấp người dùng đã xác nhận tên
  final _failed = <int>{}; // lỗi mạng lúc lưu: còn tick, bấm lưu lại là thử lại
  final _flagged = <int>{}; // vừa bị bỏ chọn vì xung đột, hoặc sai luật S19
  final _errors = <int, String>{};
  // dòng → thuốc cùng tên đang dùng: không lưu thêm, chạm để sửa thuốc cũ.
  final _existing = <int, Map<String, dynamic>>{};
  MealTimes _mealTimes = MealTimes.defaults;
  bool _initialized = false;
  bool _opening = false; // chạm đúp nhanh không mở hai S19
  bool _saving = false;

  static String _key(String name) => foldVietnamese(name).replaceAll(RegExp(r'\s+'), '');

  bool _low(int i) => _drugs[i].isLowConfidence || _drugs[i].confidence < 0.8;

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
    for (var i = 0; i < _drugs.length; i++) {
      if (_eligible(i) && _drafts[i].hasDuration && !_low(i)) _ticked.add(i);
    }
    _loadContext();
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
      setState(() {
        for (var i = 0; i < _drugs.length; i++) {
          final m = byName[_key(_drugs[i].name)];
          if (m == null) continue;
          _existing[i] = m;
          _ticked.remove(i);
        }
      });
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
              'name': d.name,
              if (dosage.isNotEmpty && dosage != 'Xem ảnh') 'dosage_per_time': dosage,
              ...ocrScheduleArgs(d.instructions),
              if (_drafts[i].days != null) 'duration_days': _drafts[i].days,
              if (_drafts[i].longTerm) 'long_term': true,
            });
    _opening = false;
    if (saved == true && mounted) {
      setState(() {
        _saved.add(i);
        _ticked.remove(i);
        _failed.remove(i);
        _errors.remove(i);
      });
    }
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
          content: Text('AI đọc "${_drugs[i].name}" chưa chắc. Đối chiếu tên và liều với ảnh đơn trước khi chọn.'),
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
      final apply = await _askDays('${_drafts[i].name}: đơn không ghi số ngày.');
      if (apply == null || !mounted) return;
      _drafts[i] = apply(_drafts[i]);
    }
    setState(() {
      _ticked.add(i);
      _flagged.remove(i);
    });
  }

  Future<OcrDraft Function(OcrDraft)?> _askDays(String message) => showDialog<OcrDraft Function(OcrDraft)>(
        context: context,
        builder: (_) => _OcrDaysDialog(message: message),
      );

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
          setState(() {
            for (final i in rows) {
              if (!involved.contains(_drafts[i].name)) continue;
              _ticked.remove(i);
              _flagged.add(i);
            }
          });
        }
        if (decision != BatchDecision.saveAnyway) return;
      }
      final saved = <int>[];
      for (final i in rows) {
        try {
          await (widget.save ?? (d, t) => d.save(t))(_drafts[i], _mealTimes);
          saved.add(i);
        } catch (_) {
          _failed.add(i);
        }
      }
      if (!mounted) return;
      setState(() {
        _saved.addAll(saved);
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


  Widget _drugRow(int i) {
    final d = _drugs[i];
    final draft = _drafts[i];
    final low = _low(i);
    final saved = _saved.contains(i);
    final existing = _existing.containsKey(i);
    final missing = draft.missing;
    final ticked = _ticked.contains(i);
    final canTick = _eligible(i) && !_saving;
    final red = _flagged.contains(i) || _failed.contains(i) || (low && !saved && !existing);
    final status = saved
        ? ('Đã lưu', T.green)
        : existing
            ? ('Đã có trong tủ thuốc – chạm để cập nhật theo đơn mới', T.n700)
            : missing != null
                ? ('Thiếu $missing – chạm để bổ sung', T.redDeep)
                : _failed.contains(i)
                    ? ('Chưa lưu được – bấm lưu để thử lại', T.redDeep)
                    : ('Chạm để sửa', T.n700);
    final row = InkWell(
      onTap: saved ? null : () => _review(i), // already saved: never saved twice
      child: Container(
        padding: EdgeInsets.fromLTRB(red ? T.pageH - 12 : 0, 8, red ? T.pageH : 0, 12),
        decoration: BoxDecoration(
          color: red ? T.redTint : null,
          border: Border(bottom: BorderSide(color: red ? T.red : T.n300, width: 1)),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          // A disabled Checkbox ignores taps, so the tap would fall through to the row and open S19.
          // Catch it here and explain why the row is locked instead.
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: canTick ? null : () => _explainLocked(i),
            child: Checkbox(
              value: saved || ticked,
              onChanged: canTick ? (v) => _toggle(i, v == true) : null,
              activeColor: T.green,
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Flexible(
                      child: Text(d.name,
                          style: serif(15.5, weight: FontWeight.w600, color: low && !saved ? T.redDeep : T.ink))),
                  if (low && !saved) ...[
                    const SizedBox(width: 6),
                    PhosphorIcon(PhosphorIconsDuotone.pencilSimple, size: 15, color: T.red),
                  ],
                ]),
                const SizedBox(height: 3),
                Text([d.dosage, draft.summary].where((s) => s.trim().isNotEmpty).join(' · '),
                    style: serif(12.5, color: low && !saved ? T.redDeep : T.n700)),
                const SizedBox(height: 4),
                Text(status.$1, style: serif(12, weight: FontWeight.w600, color: status.$2)),
                if (_errors[i] case final e?) ...[
                  const SizedBox(height: 4),
                  Text(e, style: serif(12.5, color: T.redDeep, height: 1.4)),
                ],
                if (low && !saved && !existing) ...[
                  const SizedBox(height: 4),
                  Text('Kiểm tra lại tên thuốc. AI đọc chưa chắc — đối chiếu tên và liều với ảnh đơn.',
                      style: serif(12, color: T.redDeep, height: 1.4)),
                ],
              ]),
            ),
          ),
          const SizedBox(width: 8),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (saved) ...[
                PhosphorIcon(PhosphorIconsDuotone.checkCircle, size: 18, color: T.green),
                const SizedBox(width: 6),
              ],
              Tag('${(d.confidence * 100).toInt()}%', bg: low ? T.redTint2 : T.greenTint, fg: low ? T.redDeeper : T.green),
            ]),
          ),
        ]),
      ),
    );
    return red ? bleed(context, row) : row;
  }

  @override
  Widget build(BuildContext context) {
    final result = ModalRoute.of(context)?.settings.arguments as OcrResult?;
    final drugs = _drugs;
    final pending = _pending.length;
    final selectable = _selectable;
    final allTicked = selectable.isNotEmpty && selectable.every(_ticked.contains);

    final screen = Screen(
      masthead: Masthead(
          kicker: 'DUYỆT OCR · UC-37', title: 'Xác nhận kết quả', back: true, onBack: () => back(context), trailing: 'AI TRÍCH XUẤT'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (result == null)
            const Center(child: Text('Không có dữ liệu'))
          else ...[
            Text('Tick các thuốc đọc đúng rồi lưu một lần. Chạm một thuốc để sửa kỹ.', style: serif(13, color: T.n700)),
            const SizedBox(height: 8),
            Row(children: [
              Checkbox(
                value: allTicked,
                onChanged: selectable.isEmpty || _saving ? null : (v) => _toggleAll(v == true),
                activeColor: T.green,
              ),
              Text('Chọn tất cả', style: serif(14, weight: FontWeight.w600)),
              const Spacer(),
              Text('Đã chọn $pending/${drugs.length}', style: serif(12.5, color: T.n700)),
            ]),
            const InkRule(top: 4, bottom: 0),
            for (var i = 0; i < drugs.length; i++) _drugRow(i),
          ],
          const InkRule(top: 16, bottom: 10),
          Text('Nguồn: ${result?.sourceInfo ?? ""}', style: serif(11.5, color: T.n600)),
          const SizedBox(height: 20),
          // Everything saved: nothing left to confirm, only "Xong".
          if (_saved.length < drugs.length) ...[
            PrimaryButton(_saving ? 'Đang kiểm tra…' : 'Xác nhận & lưu ($pending)',
                color: pending == 0 || _saving ? T.n400 : T.green,
                onTap: pending == 0 || _saving ? null : _saveSelected),
            const SizedBox(height: 12),
          ],
          SecondaryButton('Xong', onTap: _saving ? null : () => back(context)),
          GhostButton('Chụp lại đơn khác', onTap: () async {
            if (_saving) return;
            if (await _confirmLeave() && context.mounted) {
              await pickPrescription(context, ImageSource.camera);
            }
          }),
        ],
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
