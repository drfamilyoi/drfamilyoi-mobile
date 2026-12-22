// Group E — Đơn thuốc & OCR (screens 18–22).
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/ui/paged_list.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart' show openAppSettings;
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../features/rx/ocr_service.dart';
import '../../features/rx/prescription_image_source.dart';
import '../../features/rx/prescription_ocr_progress.dart';
import '../../features/profile/profile_service.dart' show initials;
import '../../features/ai/ai_chat_api.dart' show AiChatException;
import '../../features/ai/medication_check.dart';
import '../../features/auth/auth_service.dart' as auth;
import '../../features/family/family_service.dart' show MedicationOwner, loadEditableMembers;
import '../../features/rx/drug_suggest.dart';
import '../../features/rx/meal_schedule.dart';
import '../../features/rx/medication_draft.dart';
import '../../core/request_id.dart';
import '../../features/rx/medication_tasks.dart';
import '../../features/rx/ocr_confidence.dart';
import '../../screens/drug_dictionary/drug_dictionary_repository.dart';
import '../design.dart';
import '../customer_tab_activity.dart';
import '../../prototype_v2/design.dart' show Slot;
import '../../prototype_v2/today.dart' show showAssistant;

// 18 · Đơn thuốc của tôi (Prescriptions). Tab: Thuốc.
class S18 extends StatefulWidget {
  final Future<List<Map<String, dynamic>>> Function()? load;
  final VoidCallback? onOpenToday;
  const S18({super.key, this.load, this.onOpenToday});
  @override
  State<S18> createState() => _S18State();
}

class _S18State extends State<S18> with CustomerTabRefresh<S18> {
  @override
  Future<void> refreshTab() => _load();
  List<Map<String, dynamic>> _meds = [];
  bool _loading = true;
  int _visibleCount = PagedSliverList.pageSize;
  int _loadSequence = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// S19 quay về bằng pop, nên S18 tự tải lại thay vì để S19 đẩy thêm một S18 mới.
  Future<void> _openS19([Map<String, dynamic>? med]) async {
    final result = await Navigator.of(context).pushNamed(
      's19',
      arguments: med == null ? null : {...med, 'from_cabinet': true},
    );
    if (!mounted) return;
    final action = result is Map ? result['cabinet_action'] : null;
    if (med != null && action is MedicationCloseAction) {
      final id = med['id'];
      setState(() {
        _meds = [
          for (final item in _meds)
            if (item['id'] != id)
              item
            else if (action == MedicationCloseAction.finish)
              {
                ...item,
                'status': 'COMPLETED',
                'tracking_ended_at': DateTime.now(),
              },
        ];
        if (action == MedicationCloseAction.finish) {
          _filter = 2;
          _visibleCount = _pageSize;
        }
      });
    }
    await _load();
  }

  Future<void> _load() async {
    final sequence = ++_loadSequence;
    try {
      final data = await (widget.load ?? MedicationTasks.fetchMedications)();
      if (!mounted || sequence != _loadSequence) return;
      setState(() {
        _meds = data;
        _loading = false;
        _failed = false;
      });
    } catch (_) {
      // Lỗi tải phải hiện ra (DFOI-320); đã có danh sách cũ thì giữ nó.
      if (!mounted || sequence != _loadSequence) return;
      setState(() {
        _loading = false;
        _failed = _meds.isEmpty;
      });
    }
  }

  bool _failed = false;
  int _filter = 0; // 0 đang dùng · 1 sắp hết · 2 đã kết thúc
  bool _onlyPrescription = false;
  String _query = '';

  /// Tủ từ 8 thuốc trở lên thì có ô tìm (DFOI-470).
  static const searchFrom = 8;

  /// "Đã kết thúc" chỉ tăng: hiện 20 thuốc kết thúc gần nhất, "Xem thêm" mới mở tiếp.
  static const endedPage = 20;

  int get _pageSize => _filter == 2 ? endedPage : PagedSliverList.pageSize;

  static bool _ended(Map<String, dynamic> med) =>
      MedicationTasks.trackingEnded(med);

  static DateTime? _endDate(Map<String, dynamic> med) =>
      med['tracking_ended_at'] as DateTime? ?? med['end_date'] as DateTime?;

  static bool _low(Map<String, dynamic> m) => !MedicationTasks.isRestocked((m['stock_quantity'] as num?) ?? 0);

  List<Map<String, dynamic>> _inFilter(int filter) {
    final base = switch (filter) {
      1 => [
        for (final m in _meds)
          if (!_ended(m) && _low(m)) m,
      ],
      2 =>
        [
          for (final m in _meds)
            if (_ended(m)) m,
        ]..sort(
          (a, b) =>
              (_endDate(b) ?? DateTime(0)).compareTo(_endDate(a) ?? DateTime(0)),
        ),
      _ => [
        for (final m in _meds)
          if (!_ended(m)) m,
      ],
    };
    if (!_onlyPrescription) return base;
    return [
      for (final m in base)
        if (m['prescription_locked'] == true) m,
    ];
  }

  List<Map<String, dynamic>> get _shown {
    final q = foldVietnamese(_query);
    final list = _inFilter(_filter);
    return q.isEmpty ? list : [for (final m in list) if (foldVietnamese('${m['name'] ?? ''}').contains(q)) m];
  }

  Future<void> _scan() => showPrescriptionSource(context);

  static String _fmt(num n) => n == n.roundToDouble() ? n.toInt().toString() : n.toString().replaceAll('.', ',');

  Widget _rx(Map<String, dynamic> med) {
    final stock = (med['stock_quantity'] as num?) ?? 0;
    final perDay =
        ((med['amount'] as num?) ?? 1) * ((med['doses_per_day'] as num?) ?? 1);
    final end = _endDate(med);
    final ended = _ended(med);
    final days = perDay > 0 ? (stock / perDay).floor() : null;
    final low = !ended && _low(med);
    final fromPrescription = med['prescription_locked'] == true;
    final stockLabel = ended
        ? end == null
              ? 'Đã kết thúc'
              : 'Kết thúc ngày ${end.day}/${end.month}/${end.year}'
        : stock <= 0
        ? 'Đã hết thuốc'
        : 'Còn ${_fmt(stock)} ${med['unit'] ?? 'viên'}';
    return InkWell(
      borderRadius: BorderRadius.circular(T.cardRadius),
      onTap: () => _openS19(med),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        child: Row(
          children: [
            ClinicalGlyph(
              ended ? PhosphorIconsRegular.archive : PhosphorIconsRegular.pill,
              tint: low ? T.amberTint : ended ? T.surface : T.infoTint,
              ink: low ? T.amber : ended ? T.n700 : T.infoInk,
              size: 44,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(med['name'] ?? '', style: serif(16, weight: FontWeight.w700, height: 1.35)),
                  const SizedBox(height: 4),
                  Text(
                    stockLabel,
                    style: serif(14, color: low ? T.amber : T.n700, height: 1.4),
                  ),
                  if (!ended && stock > 0 && days != null && days > 0)
                    Text('Đủ khoảng $days ngày', style: serif(13, color: T.n700, height: 1.4)),
                  if (fromPrescription || (low && stock > 0)) ...[
                    const SizedBox(height: 5),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        if (fromPrescription)
                          const Tag('Theo đơn quét', bg: T.infoTint, fg: T.infoInk),
                        if (low && stock > 0)
                          const Tag('Sắp hết', bg: T.amberTint, fg: T.amber),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            const ExcludeSemantics(
              child: PhosphorIcon(PhosphorIconsRegular.caretRight, size: 18, color: T.n600),
            ),
          ],
        ),
      ),
    );
  }

  Widget _message(String text, {Widget? action}) => ShellCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(text, style: serif(16, color: T.n700, height: 1.5)),
          if (action != null) ...[const SizedBox(height: 12), action],
        ]),
      );

  Future<void> _showTools() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheet) {
      Widget tool(IconData icon, String title, VoidCallback open) =>
          ClinicalChoiceRow(
            icon: icon,
            title: title,
            onTap: () {
              Navigator.pop(sheet);
              open();
            },
          );
      return ClinicalChoiceSheet(
        title: 'Công cụ',
        children: [
          if (_meds.isNotEmpty)
            tool(
              PhosphorIconsRegular.chatCircleText,
              'Hỏi trợ lý',
              () => showAssistant(context),
            ),
          tool(
            PhosphorIconsRegular.listChecks,
            'Kiểm tra tương tác',
            () => go(context, 's24'),
          ),
          tool(
            PhosphorIconsRegular.sparkle,
            'AI giải thích đơn',
            () => go(context, 's27'),
          ),
          tool(
            PhosphorIconsRegular.clockCounterClockwise,
            'Nhật ký uống thuốc',
            () => go(context, 's49'),
          ),
          tool(
            PhosphorIconsRegular.magnifyingGlass,
            'Tra cứu dược thư',
            () => go(context, 's36'),
          ),
        ],
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final shown = _shown;
    final count = _visibleCount.clamp(0, shown.length);
    return Screen.slivers(
      tab: 's18',
      onRefresh: refreshPage,
      masthead: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Masthead(
            kicker: '',
            title: 'Thuốc của tôi',
            actions: [
              RoundIconButton(
                PhosphorIconsRegular.dotsThree,
                tooltip: 'Công cụ',
                onTap: _showTools,
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(T.pageH, 4, T.pageH, 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: () => _openS19(),
                  icon: const Icon(PhosphorIconsRegular.plus, size: 18),
                  label: const Text('Thêm thuốc'),
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    foregroundColor: T.infoInk,
                    backgroundColor: T.shell,
                    side: const BorderSide(color: T.n300),
                  ),
                  onPressed: _scan,
                  icon: const Icon(PhosphorIconsRegular.scan, size: 18),
                  label: const Text('Quét đơn thuốc'),
                ),
              ],
            ),
          ),
        ],
      ),
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _MedicineShopBanner(),
              const SizedBox(height: 12),
              ShellCard(
                color: T.infoTint,
                padding: EdgeInsets.zero,
                child: InkWell(
                  borderRadius: BorderRadius.circular(T.cardRadius),
                  onTap: widget.onOpenToday ?? () => go(context, 's14'),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
                    child: Row(
                      children: [
                        const ExcludeSemantics(
                          child: ClinicalIllustration(ClinicalArt.medication, size: 54),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Lịch uống hôm nay',
                            style: serif(16, weight: FontWeight.w700, color: T.infoInk),
                          ),
                        ),
                        const SizedBox(width: 8),
                        const ExcludeSemantics(
                          child: Icon(PhosphorIconsRegular.caretRight, size: 18, color: T.infoInk),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        // Cuộn xuống thì "Tủ thuốc" + ba nút lọc ghim lại ở đầu, danh sách trôi bên dưới.
        PinnedHeaderSliver(
          child: ColoredBox(
            key: const ValueKey('s18-cabinet-header'),
            color: T.ground,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SectionLabel(
                    'Tủ thuốc',
                    trailing: Semantics(
                      button: true,
                      selected: _onlyPrescription,
                      child: Material(
                        color: _onlyPrescription ? T.infoTint : T.shell,
                        shape: StadiumBorder(
                          side: BorderSide(color: _onlyPrescription ? T.info : T.n300),
                        ),
                        child: InkWell(
                          key: const ValueKey('s18-filter-prescription'),
                          customBorder: const StadiumBorder(),
                          onTap: () => setState(() {
                            _onlyPrescription = !_onlyPrescription;
                            _visibleCount = _pageSize;
                          }),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                PhosphorIcon(
                                  _onlyPrescription
                                      ? PhosphorIconsBold.check
                                      : PhosphorIconsRegular.scan,
                                  size: 16,
                                  color: _onlyPrescription ? T.infoInk : T.n700,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'Theo đơn',
                                  style: serif(
                                    14,
                                    weight: FontWeight.w600,
                                    height: 1.3,
                                    color: _onlyPrescription ? T.infoInk : T.n800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      for (final (i, label) in const [
                        'Đang dùng',
                        'Sắp hết',
                        'Đã kết thúc',
                      ].indexed) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Expanded(
                          child: _FilterPill(
                            label,
                            selected: _filter == i,
                            onTap: () => setState(() {
                              if (_filter != i) {
                                _filter = i;
                                _visibleCount = _pageSize;
                              }
                            }),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_meds.length >= searchFrom) ...[
                TextField(
                  key: const ValueKey('s18-search'),
                  onChanged: (v) => setState(() {
                    _query = v;
                    _visibleCount = _pageSize;
                  }),
                  decoration: const InputDecoration(
                    hintText: 'Tìm thuốc trong tủ',
                    prefixIcon: Icon(PhosphorIconsRegular.magnifyingGlass, size: 20),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (_loading)
                const Padding(
                  padding: EdgeInsets.all(20),
                  child: Center(
                    child: CircularProgressIndicator(color: T.green),
                  ),
                )
              else if (_failed)
                _message(
                  'Chưa tải được danh sách thuốc. Kiểm tra mạng rồi thử lại.',
                  action: SecondaryButton(
                    'Thử lại',
                    onTap: () {
                      setState(() {
                        _loading = true;
                        _failed = false;
                      });
                      _load();
                    },
                  ),
                )
              else if (shown.isEmpty && _query.trim().isNotEmpty)
                _message('Không có thuốc nào khớp "${_query.trim()}".')
              else if (shown.isEmpty)
                _message(
                  _onlyPrescription
                      ? switch (_filter) {
                          1 => 'Không có thuốc theo đơn nào sắp hết.',
                          2 => 'Chưa có thuốc theo đơn nào đã kết thúc.',
                          _ => 'Chưa có thuốc nào thêm từ đơn.',
                        }
                      : switch (_filter) {
                          1 => 'Không có thuốc nào sắp hết.',
                          2 => 'Chưa có thuốc nào đã kết thúc.',
                          _ =>
                            'Chưa có thuốc nào. Thêm thuốc hoặc quét đơn để bắt đầu.',
                        },
                  action: _onlyPrescription
                      ? TextButton(
                          onPressed: () => setState(() {
                            _onlyPrescription = false;
                            _visibleCount = _pageSize;
                          }),
                          child: const Text('Xem tất cả thuốc'),
                        )
                      : _filter == 0
                      ? null
                      : TextButton(
                          onPressed: () => setState(() {
                            _filter = 0;
                            _visibleCount = _pageSize;
                          }),
                          child: const Text('Về thuốc đang dùng'),
                        ),
                ),
            ],
          ),
        ),
        if (!_loading && !_failed && count > 0)
          PagedSliverList(
            itemCount: count,
            itemBuilder: (_, index) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: ShellCard(
                padding: EdgeInsets.zero,
                child: _rx(shown[index]),
              ),
            ),
            footer: _filter == 2
                ? count < shown.length
                    ? TextButton(
                        onPressed: () => setState(() => _visibleCount += endedPage),
                        child: Text('Xem thêm thuốc đã kết thúc (còn ${shown.length - count})'),
                      )
                    : null
                : PageContinuation(
                    key: ValueKey('$_filter-$_onlyPrescription'),
                    hasMore: count < shown.length,
                    loading: false,
                    onLoad: () async =>
                        setState(() => _visibleCount += PagedSliverList.pageSize),
                  ),
          ),
      ],
    );
  }
}

class _MedicineShopBanner extends StatelessWidget {
  const _MedicineShopBanner();

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 460),
      child: Material(
        color: T.infoTint,
        borderRadius: BorderRadius.circular(T.cardRadius),
        clipBehavior: Clip.antiAlias,
        child: AspectRatio(
          aspectRatio: 1672 / 941,
          child: Ink.image(
            image: const AssetImage('assets/images/shop_banner.webp'),
            fit: BoxFit.cover,
            child: Semantics(
              label: 'Mua thuốc ngay',
              child: InkWell(
                key: const ValueKey('s18-shop-banner'),
                highlightColor: T.green.withValues(alpha: .15),
                splashColor: T.green.withValues(alpha: .22),
                onTap: () => go(context, 's63'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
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
          color: selected ? T.infoTint : T.shell,
          shape: StadiumBorder(side: BorderSide(color: selected ? T.info : T.n300)),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
              child: Text(label, textAlign: TextAlign.center,
                  style: serif(14, weight: FontWeight.w600, color: selected ? T.infoInk : T.n800)),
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
              borderRadius: BorderRadius.circular(T.cardRadius),
              border: Border.all(color: _focused ? T.ink : T.line, width: _focused ? 1.5 : 1),
            ),
            child: widget.child,
          ),
        ),
      ]);
}

class _MedicationOwnerCard extends StatelessWidget {
  const _MedicationOwnerCard({
    required this.name,
    this.avatarUrl,
    this.relationship,
  });

  final String name;
  final String? avatarUrl;
  final String? relationship;

  @override
  Widget build(BuildContext context) {
    final relation = relationship?.trim() ?? '';
    return ShellCard(
      key: const ValueKey('s19-member-owner'),
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          ExcludeSemantics(child: Avatar(initials(name), size: 44, url: avatarUrl)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Thuốc của', style: serif(13, color: T.n700)),
                const SizedBox(height: 3),
                Text(name, style: serif(16, weight: FontWeight.w700, height: 1.35)),
                if (relation.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(relation, style: serif(14, color: T.n700)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class S19 extends StatefulWidget {
  static const mealOptions = [
    'Sau ăn',
    'Trước ăn',
    'Trong khi ăn',
    'Trước khi ngủ',
    'Không phụ thuộc bữa ăn',
  ];
  const S19({
    super.key,
    this.searchDrugs,
    this.loadMealTimes,
    this.loadOwners,
    this.check,
    this.canRemove,
    this.closeMedication,
    this.savePrescriptionAlarm,
  });

  final Future<bool> Function(String id)? canRemove;
  final Future<void> Function(String id, MedicationCloseAction action)?
  closeMedication;

  /// Chỉ test truyền vào; app gọi [MedicationTasks.updatePrescriptionAlarm].
  final Future<void> Function({
    required String id,
    required bool offlineAlarm,
    required bool remindBefore,
  })? savePrescriptionAlarm;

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
  /// One request id per set of form values: retrying the same values after a lost response finds the
  /// plan already saved; any edit is a new save, never the old plan returned as if it were the new one.
  final _saveRequestIds = <String, String>{};
  Map<String, String>? _originalSlots;
  final Map<String, Meal> _originalMeals = {};
  int _originalOffset = 0;
  bool _checkingActions = false;
  bool _closing = false;
  bool _editingName = false;
  bool _editingCourse = false;
  bool _initialized = false;
  /// 184: thuốc theo toa dược sĩ đã xác nhận — tên, liều, cách dùng, số lần/ngày, số ngày chỉ xem; máy chủ cũng giữ.
  bool _locked = false;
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
  String? _ownerAvatarUrl;
  String? _ownerRelationship;
  List<MedicationOwner> _owners = const [];
  /// Giờ người dùng chọn cho từng buổi. Buổi chưa chọn = giờ ăn ± độ lệch (giờ ăn là mốc), kéo vào khung buổi.
  /// Đổi giờ ăn ở S57 thì máy chủ dời cả cữ đã chọn cùng một khoảng (202).
  final Map<Meal, String> _slotTimes = {};

  ({List<String> times, List<Meal> meals}) get _mealSlots {
    final s = S19Times.mealSlots(_meals, _mealTimes, _mealOffset);
    return (times: [for (var i = 0; i < s.meals.length; i++) _slotTimes[s.meals[i]] ?? s.times[i]],
        meals: s.meals);
  }

  Future<void> _editMealTime(Meal m, String current) async {
    final p = current.split(':');
    final t = await showTimePicker(
        context: context, initialTime: TimeOfDay(hour: int.parse(p[0]), minute: int.parse(p[1])));
    if (!mounted || t == null) return;
    final value = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    final error = mealSlotError(m, value, _mealTimes, _mealOffset);
    if (error != null) {
      toast(error, error: true);
      return;
    }
    setState(() => _slotTimes[m] = value);
  }

  @override
  void initState() {
    super.initState();
    _reloadMealTimes();
  }

  /// Dùng giờ mặc định nếu không đọc được hồ sơ.
  Future<void> _reloadMealTimes() async {
    final owner = _ownerId, read = ++_mealRead;
    final load = widget.loadMealTimes ?? (auth.supabaseReady ? () => loadMealTimes(patientId: owner) : null);
    if (load == null) return;
    try {
      final t = await load();
      if (mounted && read == _mealRead) setState(() => _mealTimes = t);
    } catch (_) {}
  }

  Future<void> _changeMealTimes() async {
    final change = await Navigator.of(context).pushNamed('s57');
    if (!mounted || change is! MealTimeChange) return;
    // Chỉ áp dụng thay đổi do chính S57 vừa lưu. Không nhận lịch mới từ
    // thiết bị khác làm mốc vì như vậy sẽ bỏ qua MEDICATION_SCHEDULE_CHANGED.
    final (:from, :to) = change;
    setState(() {
      _mealRead++;
      _mealTimes = to;
      _slotTimes.updateAll((m, time) => from.of(m) == to.of(m)
          ? time
          : adjustedMealSlot(m, time, mealShift(m, from, to), to, _mealOffset));
      final original = _originalSlots;
      if (original == null) return;
      _originalSlots = original.map((id, time) {
        final m = _originalMeals[id];
        if (m == null || from.of(m) == to.of(m)) return MapEntry(id, time);
        final moved = adjustedMealSlot(m, time, mealShift(m, from, to), to, _originalOffset);
        return MapEntry(id, '$moved:00');
      });
    });
  }

  /// Mở từ S13 thì đã biết thuốc của ai. Thêm mới mà là chủ nhóm thì hỏi "Thuốc của".
  void _initOwner(Object? arg) {
    final map = arg is Map ? arg : const {};
    final owner = map['patient_id']?.toString();
    if (owner != null && owner != (auth.supabaseReady ? auth.currentUser?.id : null)) {
      _ownerId = owner;
      _ownerName = map['patient_name']?.toString();
      _ownerAvatarUrl = map['patient_avatar_url']?.toString();
      _ownerRelationship = map['patient_relationship']?.toString();
      _reloadMealTimes();
    } else if (map['id'] == null && !map.containsKey('patient_id')) {
      // patient_id given (S21/S22 for "Tôi"): the person was chosen before the scan, never asked again.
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
      if (id != _ownerId) _slotTimes.clear();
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
    // Đổi trước ↔ sau ăn: dời giờ đã chọn của từng buổi theo độ lệch mới.
    final offset = mealOffsetFor(v);
    if (offset != null && offset != _mealOffset) {
      // Không thể uống trước bữa sáng 04:00 trong khung bắt đầu lúc 04:00.
      if (_mealMode) {
        final error = mealScheduleError(slotsForMeals(_meals, _mealTimes, offset), _mealTimes, offset);
        if (error != null) {
          toast(error, error: true);
          return;
        }
      }
      final shift = offset - _mealOffset;
      _slotTimes.updateAll((m, time) => adjustedMealSlot(m, time, shift, _mealTimes, offset));
    }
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

  Widget _lock(Widget child) => _locked ? IgnorePointer(child: Opacity(opacity: 0.55, child: child)) : child;

  /// Giờ từng buổi theo bữa: giờ ăn là mốc, chạm để đổi trong khung buổi (S19 thường và thuốc theo toa).
  List<Widget> _mealSlotRows(({List<String> times, List<Meal> meals}) slots, String relation) => [
      for (var i = 0; i < slots.times.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Material(
          color: T.shell,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(T.cardRadius), side: const BorderSide(color: T.line)),
          child: InkWell(
            borderRadius: BorderRadius.circular(T.cardRadius),
            // Giờ ăn là mốc gợi ý; giờ cụ thể của từng buổi chỉnh được trong khung buổi.
            onTap: () => _editMealTime(slots.meals[i], slots.times[i]),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(children: [
                Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(color: Slot.of(slots.times[i]).color, shape: BoxShape.circle)),
                const SizedBox(width: 10),
                Expanded(
                    child: Text('${slots.times[i]} · $relation bữa ${slots.meals[i].noun}',
                        style: serif(17, weight: FontWeight.w600))),
                const PhosphorIcon(PhosphorIconsRegular.pencilSimple, size: 20, color: T.ink),
              ]),
            ),
          ),
        )),
      Text('Chạm để đổi giờ: sáng 04:00–10:00, trưa đến 15:00, tối sau 15:00.', style: serif(14, color: T.n700)),
      ];

  /// Thuốc theo toa: số buổi theo đơn, người dùng chỉ chọn uống trước hay sau bữa ăn.
  List<Widget> _rxMealTiming() => [
        Text('Uống trước hay sau ăn', style: serif(16, weight: FontWeight.w600)),
        const SizedBox(height: 8),
        Segmented(const ['Trước ăn', 'Sau ăn'],
            key: const ValueKey('s19-rx-meal-timing'),
            selected: const ['Trước ăn', 'Sau ăn'].indexOf(_selectedMeal),
            onTap: (i) => _setMealTiming(i == 0 ? 'Trước ăn' : 'Sau ăn')),
      ];

  List<Widget> _mealSection() {
    final slots = _mealSlots;
    final relation = switch (_mealOffset) { < 0 => 'trước', 0 => 'trong', _ => 'sau' };
    return [
      Text('Uống vào bữa', style: serif(16, weight: FontWeight.w600)),
      const SizedBox(height: 8),
      _lock(Wrap(spacing: 8, runSpacing: 8, children: [
        for (final m in Meal.values) Chip2(m.label, selected: _meals.contains(m), onTap: () => _toggleMeal(m)),
      ])),
      const SizedBox(height: 16),
      Text('Giờ đã chọn', style: serif(16, weight: FontWeight.w600)),
      const SizedBox(height: 8),
      ..._mealSlotRows(slots, relation),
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
            onPressed: _saving ? null : _changeMealTimes,
            icon: const PhosphorIcon(PhosphorIconsRegular.forkKnife, size: 18),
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
      _editingCourse = arg is! Map<String, dynamic> || arg['id'] == null;
      _initOwner(arg);
      if (arg is Map<String, dynamic>) {
        _locked = arg['id'] != null && arg['dose_locked'] == true;
        // Keep the IDs and unrounded times that accompanied the displayed plan.
        final slots = arg['schedule_slots'];
        if (slots is Map) _originalSlots = Map<String, String>.unmodifiable(slots);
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
      } else if (a['id'] != null || presetTimes || a['schedule_mode'] == 'CUSTOM') {
        _mealMode = false;
      } else {
        _mealMode = mealOffsetFor(_selectedMeal) != null && doses <= Meal.values.length;
        _meals = defaultMeals(doses).toSet();
      }
      if (_mealMode) {
        // Giờ đã lưu của từng buổi là giờ người dùng chọn: không tính lại từ giờ ăn.
        _originalOffset = _mealOffset;
        final times = a['alarm_times'] as List? ?? const [], codes = a['alarm_meals'] as List? ?? const [];
        for (var i = 0; i < times.length && i < codes.length; i++) {
          final m = Meal.fromCode(codes[i]?.toString());
          if (m == null) continue;
          final time = MedicationTasks.hhmm('${times[i]}');
          _slotTimes[m] = time;
          for (final slot in _originalSlots?.entries ?? const <MapEntry<String, String>>[]) {
            if (MedicationTasks.hhmm(slot.value) == time && !_originalMeals.containsKey(slot.key)) {
              _originalMeals[slot.key] = m;
              break;
            }
          }
        }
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
    final timingError = mealSlots == null ? null : mealScheduleError(mealSlots, _mealTimes, _mealOffset);
    final error = timingError ?? medicationError(
        name: name, amount: amount, unit: _unit, longTerm: _longTerm, days: days, stock: stock, times: times, count: count);
    if (error != null) {
      if (!_longTerm && days == null) setState(() => _editingCourse = true);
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
      final Map<String, String> savedSlots;
      if (edit) {
        planId = '$id';
        final original = _originalSlots;
        if (original == null) throw const MedicationScheduleChanged();
        savedSlots = await MedicationTasks.updateMedication(
          previousSlots: original,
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
          previousStock: arg['stock_quantity'] as num?,
          startDate: _startDate,
          longTerm: _longTerm,
          commercialDrugId: _drugId,
          scheduleMode: _mealMode ? 'MEAL' : 'CUSTOM',
          mealOffsetMinutes: _mealMode ? _mealOffset : null,
          slotMeals: mealSlots?.meals,
          patientId: _ownerId,
          locked: _locked,
        );
      } else {
        final row = await MedicationTasks.saveMedication(
          requestId: _saveRequestIds.putIfAbsent(
              [name, _selectedForm, dosageText, count, times, days, _selectedMeal, remindBefore, offlineAlarm, stock,
                _startDate.toIso8601String(), _longTerm, _drugId, _mealMode, _mealOffset,
                mealSlots?.meals.map((m) => m.code).toList(), _ownerId].join('|'),
              newRequestId),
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
        savedSlots = row['schedule_slots'] as Map<String, String>;
      }
      final plan = <String, dynamic>{
        'schedule_slots': savedSlots,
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
    } on MedicationScheduleChanged {
      toast('Lịch uống đã thay đổi. Hãy mở lại thuốc để xem lịch mới trước khi sửa.', error: true,
          duration: const Duration(seconds: 6));
    } on PrescriptionMedicationLocked {
      toast('Thuốc được xác nhận từ đơn thuốc đã quét nên không thể chỉnh sửa.', error: true,
          duration: const Duration(seconds: 6));
    } on DuplicateMedication catch (e) {
      toast(e.message, error: true, duration: const Duration(seconds: 6));
    } catch (_) {
      // Không còn "lưu offline" giả: thuốc chưa lên server thì nói thẳng, form giữ nguyên.
      toast('Chưa lưu được — kiểm tra kết nối mạng rồi thử lại.', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _showTrackingActions(Map<String, dynamic> plan) async {
    if (_saving || _closing || _checkingActions) return;
    final id = plan['id'].toString();
    final name = plan['name']?.toString() ?? 'Thuốc này';
    final ended = MedicationTasks.trackingEnded(plan);
    var canRemove = false;
    var failed = false;
    setState(() => _checkingActions = true);
    try {
      canRemove =
          await (widget.canRemove ?? MedicationTasks.canRemoveMedication)(
            id,
          ).timeout(const Duration(seconds: 8));
    } catch (_) {
      failed = true;
    } finally {
      if (mounted) setState(() => _checkingActions = false);
    }
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    final action = await showModalBottomSheet<MedicationCloseAction>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheet) => ClinicalChoiceSheet(
        title: 'Quản lý thuốc',
        description: failed
            ? 'Chưa kiểm tra được lịch sử. Mở lại menu để thử lại.'
            : ended && !canRemove
            ? 'Thuốc đã kết thúc. Bạn vẫn có thể xem các liều đã ghi trong nhật ký.'
            : null,
        children: [
          if (!ended)
            ClinicalChoiceRow(
              icon: PhosphorIconsRegular.archive,
              title: 'Kết thúc theo dõi',
              description: 'Dừng nhắc và giữ lịch sử uống thuốc.',
              onTap: () => Navigator.pop(sheet, MedicationCloseAction.finish),
            ),
          if (canRemove)
            ClinicalChoiceRow(
              icon: PhosphorIconsRegular.trash,
              title: 'Xoá khỏi tủ thuốc',
              description: 'Dùng khi thêm nhầm thuốc chưa có lịch sử.',
              onTap: () => Navigator.pop(sheet, MedicationCloseAction.remove),
            ),
        ],
      ),
    );
    if (!mounted || action == null || _saving || _closing) return;
    final removing = action == MedicationCloseAction.remove;
    final confirmed = await showClinicalConfirmation(
      context,
      ClinicalConfirmation(
        title: removing ? 'Xoá khỏi tủ thuốc?' : 'Kết thúc theo dõi?',
        message: removing
            ? '“$name” sẽ rời tủ thuốc và các lịch nhắc của thuốc sẽ được gỡ.'
            : 'Các lịch nhắc của “$name” sẽ dừng. Lịch sử uống thuốc vẫn được giữ trong nhật ký.',
        confirmLabel: removing ? 'Xoá thuốc' : 'Kết thúc theo dõi',
        cancelLabel: 'Quay lại',
        destructive: removing,
        confirmKey: const ValueKey('s19-confirm-tracking-action'),
      ),
    );
    if (!mounted || confirmed != true || _saving || _closing) return;
    setState(() => _closing = true);
    try {
      await (widget.closeMedication ?? MedicationTasks.closeMedication)(
        id,
        action,
      );
      if (!mounted) return;
      toast(removing ? 'Đã xoá thuốc khỏi tủ.' : 'Đã kết thúc theo dõi thuốc.');
      _leave({'cabinet_action': action});
    } on MedicationHasHistory {
      if (mounted)
        toast(
          'Thuốc đã có lịch sử uống. Bạn có thể kết thúc theo dõi.',
          error: true,
        );
    } catch (_) {
      if (mounted)
        toast('Chưa cập nhật được tủ thuốc. Vui lòng thử lại.', error: true);
    } finally {
      if (mounted) setState(() => _closing = false);
    }
  }

  Widget _closedMedication(Map<String, dynamic> plan) => Screen(
    masthead: const Masthead(kicker: '', title: 'Chi tiết thuốc', back: true),
    body: ShellCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Tag('Đã kết thúc'),
          const SizedBox(height: 10),
          Text(
            '${plan['name'] ?? 'Thuốc'}',
            style: serif(20, weight: FontWeight.w700),
          ),
          if (plan['dosage_per_time'] case final String dose
              when dose.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(dose, style: serif(15, color: T.n700)),
          ],
          if (plan['tracking_ended_at'] case final DateTime end) ...[
            const SizedBox(height: 4),
            Text(
              'Kết thúc ngày ${end.day}/${end.month}/${end.year}',
              style: serif(14, color: T.n700),
            ),
          ],
          const SizedBox(height: 12),
          Text(
            'Đã dừng nhắc uống. Bạn vẫn có thể xem lịch sử trong nhật ký uống thuốc.',
            style: serif(14, color: T.n700, height: 1.45),
          ),
        ],
      ),
    ),
  );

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

  Future<void> _saveLockedAlarm(Map<String, dynamic> plan) async {
    if (_saving || _closing) return;
    setState(() => _saving = true);
    try {
      final id = plan['id'].toString();
      if (widget.savePrescriptionAlarm case final save?) {
        await save(
          id: id,
          offlineAlarm: offlineAlarm,
          remindBefore: remindBefore,
        );
      } else {
        final name = _nameCtrl.text.trim().isEmpty
            ? '${plan['name'] ?? 'Thuốc'}'
            : _nameCtrl.text.trim();
        final amount = parseQty(_doseCtrl.text) ?? 1;
        final stock = parseQty(_stockCtrl.text) ?? (plan['stock_quantity'] as num?) ?? 0;
        final endDate = MedicationTasks.endDateFor(
          _startDate,
          _durationDays ?? MedicationTasks.maxDurationDays,
          longTerm: _longTerm,
        );
        final slots = _mealMode ? _mealSlots : null;
        if (slots != null) {
          final error = mealScheduleError(slots, _mealTimes, _mealOffset);
          if (error != null) {
            toast(error, error: true);
            return;
          }
          // 202: giờ từng buổi + trước/sau ăn lưu qua save_medication_schedule; máy chủ giữ nguyên tên,
          // liều, tồn kho, ngày và số buổi của đơn quét (trigger 201).
          final saved = await MedicationTasks.updateMedication(
            previousSlots: _originalSlots ?? const {},
            id: id,
            name: name,
            form: _selectedForm,
            dosagePerTime: Dosage(amount, _unit, _selectedForm).perTime,
            dosesPerDay: slots.times.length,
            alarmTimes: slots.times,
            durationDays: _durationDays ?? 0,
            mealTiming: _selectedMeal,
            remindBefore: remindBefore,
            offlineAlarm: offlineAlarm,
            stockQuantity: stock,
            previousStock: plan['stock_quantity'] as num?,
            startDate: _startDate,
            longTerm: _longTerm,
            commercialDrugId: _drugId,
            scheduleMode: 'MEAL',
            mealOffsetMinutes: _mealOffset,
            slotMeals: slots.meals,
            patientId: _ownerId,
            locked: true,
          );
          if (!mounted) return;
          toast('Đã cập nhật giờ uống.');
          _leave({
            ...plan,
            'offline_alarm': offlineAlarm,
            'remind_before': remindBefore,
            'meal_timing': _selectedMeal,
            'alarm_times': [...slots.times],
            'alarm_meals': [for (final m in slots.meals) m.code],
            'schedule_slots': saved,
          });
          return;
        }
        await MedicationTasks.updatePrescriptionAlarm(
          id: id,
          name: name,
          dosagePerTime: '${fmtQty(amount)} $_unit',
          mealTiming: _selectedMeal,
          startDate: _startDate,
          endDate: endDate,
          stockQuantity: stock,
          previousSlots: _originalSlots ?? const {},
          offlineAlarm: offlineAlarm,
          remindBefore: remindBefore,
          patientId: _ownerId,
        );
      }
      if (!mounted) return;
      toast('Đã cập nhật báo thức.');
      _leave({
        ...plan,
        'offline_alarm': offlineAlarm,
        'remind_before': remindBefore,
      });
    } on MedicationScheduleChanged {
      if (mounted) toast('Lịch uống đã thay đổi. Hãy mở lại thuốc để xem lịch mới trước khi sửa.', error: true);
    } on PrescriptionMedicationLocked {
      if (mounted) toast('Không thể đổi buổi uống của thuốc theo toa.', error: true);
    } catch (_) {
      if (mounted) toast('Chưa lưu được báo thức — kiểm tra kết nối mạng rồi thử lại.', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _lockedPrescriptionMedication(Map<String, dynamic> plan, {required bool cabinet}) {
    final slots = _mealMode ? _mealSlots : null;
    final relation = switch (_mealOffset) { < 0 => 'trước', 0 => 'trong', _ => 'sau' };
    final doseAmount = fmtQty(parseQty(_doseCtrl.text) ?? 1);
    final stockText = _stockCtrl.text.trim();
    final durationText = _longTerm
        ? 'Dài hạn'
        : _durationDays == null
            ? '—'
            : '$_durationDays ngày, từ ${_dmy(_startDate)}';
    final endNote = !_longTerm && _durationDays != null
        ? 'Uống tới hết ngày ${_dmy(MedicationTasks.endDateFor(_startDate, _durationDays!))}.'
        : _longTerm
            ? 'Không có ngày kết thúc — nhắc tới khi bạn ngừng thuốc.'
            : null;

    Widget row(String label, String value) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 120,
                child: Text(label, style: serif(14, color: T.n700)),
              ),
              Expanded(
                child: Text(value, style: serif(15, weight: FontWeight.w600, height: 1.35)),
              ),
            ],
          ),
        );

    final screen = Screen(
      masthead: Masthead(
        kicker: '',
        title: 'Chi tiết thuốc',
        actions: [
          if (cabinet && _checkingActions)
            const SizedBox.square(
              dimension: 48,
              child: Padding(
                padding: EdgeInsets.all(14),
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  semanticsLabel: 'Đang kiểm tra lịch sử',
                ),
              ),
            )
          else if (cabinet)
            RoundIconButton(
              PhosphorIconsRegular.dotsThree,
              key: const ValueKey('s19-tracking-actions'),
              tooltip: 'Quản lý thuốc',
              onTap: _saving || _closing ? null : () => _showTrackingActions(plan),
            ),
          RoundIconButton(
            PhosphorIconsRegular.x,
            tooltip: 'Đóng',
            onTap: _closing ? null : () => _leave(),
          ),
        ],
      ),
      bottomSafeArea: true,
      footer: Container(
        padding: const EdgeInsets.fromLTRB(T.pageH, 12, T.pageH, 8),
        decoration: const BoxDecoration(
          color: T.shell,
          border: Border(top: BorderSide(color: T.n200)),
        ),
        child: _saving || _closing
            ? const SizedBox(
                height: 52,
                child: Center(child: CircularProgressIndicator()),
              )
            : PrimaryButton(_mealMode ? 'Lưu' : 'Lưu báo thức', onTap: () => _saveLockedAlarm(plan)),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_ownerId != null) ...[
            _MedicationOwnerCard(
              name: _ownerName ?? 'Thành viên',
              avatarUrl: _ownerAvatarUrl,
              relationship: _ownerRelationship,
            ),
            const SizedBox(height: 16),
          ],
          Padding(
            key: const ValueKey('s19-prescription-locked'),
            padding: const EdgeInsets.only(bottom: 12),
            child: Panel(
              bg: T.infoTint,
              border: T.info,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const PhosphorIcon(PhosphorIconsRegular.lockSimple, size: 18, color: T.infoInk),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Thuốc được xác nhận từ đơn thuốc đã quét nên không thể chỉnh sửa thông tin thuốc. '
                      'Bạn vẫn chọn được uống trước hay sau ăn, giờ của từng buổi và chuông báo thức.',
                      style: serif(14, color: T.infoInk, height: 1.45),
                    ),
                  ),
                ],
              ),
            ),
          ),
          ShellCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Tag('Theo đơn quét', bg: T.infoTint, fg: T.infoInk),
                const SizedBox(height: 10),
                Text(
                  _nameCtrl.text.isEmpty ? '${plan['name'] ?? 'Thuốc'}' : _nameCtrl.text,
                  style: serif(T.titleSize, weight: FontWeight.w700, height: 1.25),
                ),
                const SizedBox(height: 16),
                row('Dạng thuốc', _selectedForm),
                row('Liều mỗi lần', '$doseAmount $_unit'),
                row('Hướng dẫn dùng', _selectedMeal),
                row('Hiện có', stockText.isEmpty ? '—' : '$stockText $_unit'),
                row('Thời gian dùng', durationText),
                if (endNote != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(endNote, style: serif(13, color: T.n700, height: 1.4)),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text('Giờ uống', style: serif(T.sectionSize, weight: FontWeight.w600)),
          const SizedBox(height: 10),
          if (slots != null) ...[
            // Giờ ăn là mốc; giờ từng buổi và trước/sau ăn chỉnh được, số buổi giữ theo đơn (202).
            if (mealOffsetFor(_selectedMeal) != null) ...[..._rxMealTiming(), const SizedBox(height: 12)],
            ..._mealSlotRows(slots, relation),
          ] else ...[
            for (final t in _alarmTimes)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                decoration: BoxDecoration(
                  color: T.shell,
                  borderRadius: BorderRadius.circular(T.cardRadius),
                  border: Border.all(color: T.line),
                ),
                child: Row(
                  children: [
                    const ClinicalGlyph(PhosphorIconsRegular.clock, tint: T.infoTint, ink: T.infoInk, size: 32),
                    const SizedBox(width: 10),
                    Expanded(child: Text(_partOfDay(t), style: serif(16))),
                    Text(t, style: serif(18, color: T.emerald, weight: FontWeight.w600)),
                  ],
                ),
              ),
          ],
          const SizedBox(height: 16),
          ShellCard(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              children: [
                GestureDetector(
                  onTap: _saving ? null : () => setState(() => offlineAlarm = !offlineAlarm),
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
                    onTap: _saving ? null : () => setState(() => remindBefore = !remindBefore),
                    child: ToggleRow(
                      title: 'Báo thức sớm 5 phút',
                      rationale: 'Thêm một lần chuông 5 phút trước mỗi buổi.',
                      value: remindBefore,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    return PopScope(canPop: !_closing, child: screen);
  }

  @override
  Widget build(BuildContext context) {
    final route = ModalRoute.of(context)?.settings.arguments;
    final edit = route is Map<String, dynamic> && route['id'] != null;
    if (edit && route['tracking_ended_at'] != null) {
      return _closedMedication(route);
    }
    final cabinet = edit && route['from_cabinet'] == true;
    if (edit && route['prescription_locked'] == true) {
      return _lockedPrescriptionMedication(route, cabinet: cabinet);
    }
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
          icon: const PhosphorIcon(PhosphorIconsRegular.caretDown, size: 18, color: T.n700),
          items: [for (final v in items) DropdownMenuItem(value: v, child: Text('$v', style: serif(16)))],
          onChanged: (v) => onChanged(v as V),
        );
    Widget note(String text, {Color color = T.n700}) => Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(text, style: serif(14, color: color, height: 1.45)),
        );

    final stockField = _S19Field(
      'Hiện có ($_unit)',
      child: TextFormField(
        controller: _stockCtrl,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        style: serif(16),
        decoration: _S19Field.input(hint: _suggestedStock == null ? null : fmtQty(_suggestedStock!)),
        onChanged: (_) => setState(() {}),
      ),
    );
    final saveButton = _saving || _closing
        ? const SizedBox(
            height: 52,
            child: Center(child: CircularProgressIndicator()),
          )
        : PrimaryButton(edit ? 'Lưu thay đổi' : 'Lưu thuốc', onTap: _save);

    final screen = Screen(
      masthead: Masthead(
        kicker: '',
        title: edit || ocrReview ? 'Sửa thuốc' : 'Thêm thuốc',
        actions: [
          if (cabinet && _checkingActions)
            const SizedBox.square(
              dimension: 48,
              child: Padding(
                padding: EdgeInsets.all(14),
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  semanticsLabel: 'Đang kiểm tra lịch sử',
                ),
              ),
            )
          else if (cabinet)
            RoundIconButton(
              PhosphorIconsRegular.dotsThree,
              key: const ValueKey('s19-tracking-actions'),
              tooltip: 'Quản lý thuốc',
              onTap: _saving || _closing
                  ? null
                  : () => _showTrackingActions(route),
            )
          else
            const ClinicalIllustration(ClinicalArt.medication, size: 44),
          RoundIconButton(
            PhosphorIconsRegular.x,
            tooltip: 'Đóng',
            onTap: _closing ? null : () => _leave(),
          ),
        ],
      ),
      bottomSafeArea: true,
      footer: Container(
        padding: const EdgeInsets.fromLTRB(T.pageH, 12, T.pageH, 8),
        decoration: const BoxDecoration(
          color: T.shell,
          border: Border(top: BorderSide(color: T.n200)),
        ),
        child: saveButton,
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
                icon: const PhosphorIcon(PhosphorIconsRegular.caretDown, size: 18, color: T.n700),
                items: [
                  DropdownMenuItem(value: null, child: Text('Tôi', style: serif(16))),
                  for (final o in _owners) DropdownMenuItem(value: o.id, child: Text(o.name, style: serif(16))),
                ],
                onChanged: _setOwner,
              ),
            ),
            const SizedBox(height: 16),
          ] else if (_ownerId != null) ...[
            _MedicationOwnerCard(
              name: _ownerName ?? 'Thành viên',
              avatarUrl: _ownerAvatarUrl,
              relationship: _ownerRelationship,
            ),
            const SizedBox(height: 16),
          ],
          if (edit && !_editingName)
            Row(children: [
              Expanded(child: Text(_nameCtrl.text.isEmpty ? 'Tên thuốc' : _nameCtrl.text,
                  style: serif(T.titleSize, weight: FontWeight.w600, height: 1.25))),
              if (!_locked)
                RoundIconButton(PhosphorIconsRegular.pencilSimple, tooltip: 'Sửa tên thuốc',
                    onTap: () => setState(() => _editingName = true)),
            ])
          else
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
          const SectionLabel('Liều và cách dùng'),
          if (_locked)
            Padding(
              key: const ValueKey('s19-dose-locked'),
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                  'Thuốc theo toa, liều đã được dược sĩ xác nhận: liều, số lần mỗi ngày và số ngày không sửa được. '
                  'Bạn vẫn chọn được trước hay sau ăn, giờ của từng buổi, chuông và số thuốc còn lại.',
                  style: serif(14, color: T.green, height: 1.45)),
            ),
          _lock(Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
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
                'Liều mỗi lần',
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
          ])),
          const SizedBox(height: 16),
          if (_locked && _mealMode) ..._rxMealTiming() else
            _lock(_S19Field(
              'Hướng dẫn dùng',
              child: dropdown<String>(S19.mealOptions.contains(_selectedMeal) ? _selectedMeal : S19.mealOptions.first,
                  S19.mealOptions, (v) => _setMealTiming(v)),
            )),
          const SizedBox(height: 24),
          stockField,
          if (_stockCtrl.text.trim().isEmpty)
            note(_suggestedStock == null
                ? 'Để trống để tính theo liệu trình.'
                : 'Để trống sẽ lưu ${fmtQty(_suggestedStock!)} $_unit.'),
          const SizedBox(height: 24),
          Text('Giờ uống', style: serif(T.sectionSize, weight: FontWeight.w600)),
          const SizedBox(height: 12),
          // 081: theo bữa ăn là mặc định; giờ tự chọn cho thuốc có giờ riêng.
          // Thuốc theo toa giữ lịch theo bữa của đơn: không chuyển sang giờ tự chọn.
          if (!_locked) ...[
            Segmented(const ['Theo bữa ăn', 'Giờ tự chọn'],
                selected: _mealMode ? 0 : 1, onTap: (i) => _setMealMode(i == 0)),
            const SizedBox(height: 12),
          ],
          if (_mealMode) ..._mealSection() else ...[
          for (var i = 0; i < _alarmTimes.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Material(
                color: T.shell,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(T.cardRadius), side: const BorderSide(color: T.line)),
                child: InkWell(
                  borderRadius: BorderRadius.circular(T.cardRadius),
                  onTap: () => _editTime(i),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(16, _alarmTimes.length == 1 ? 14 : 6, 4, _alarmTimes.length == 1 ? 14 : 6),
                    child: Row(children: [
                      const ClinicalGlyph(PhosphorIconsRegular.clock, tint: T.infoTint, ink: T.infoInk, size: 32),
                      const SizedBox(width: 10),
                      Expanded(child: Text(_partOfDay(_alarmTimes[i]), style: serif(16))),
                      Text(_alarmTimes[i], style: serif(18, color: T.emerald, weight: FontWeight.w600)),
                      const SizedBox(width: 8),
                      const PhosphorIcon(PhosphorIconsRegular.pencilSimple, size: 20, color: T.ink),
                      if (_alarmTimes.length > 1 && !_locked)
                        IconButton(
                          tooltip: 'Bỏ lần uống ${_alarmTimes[i]}',
                          onPressed: () => _removeTime(i),
                          icon: const PhosphorIcon(PhosphorIconsRegular.x, size: 18, color: T.n700),
                        )
                      else
                        const SizedBox(width: 12),
                    ]),
                  ),
                ),
              ),
            ),
          if (_alarmTimes.length < _maxDosesPerDay && !_locked)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _addTime,
                icon: const PhosphorIcon(PhosphorIconsRegular.plus, size: 18),
                label: const Text('Thêm giờ khác'),
              ),
            ),
          ],
          if (bedtimeClash != null)
            note('Hướng dẫn dùng là "Trước khi ngủ" nhưng có lần uống lúc $bedtimeClash — kiểm tra lại.',
                color: T.red),
          const SizedBox(height: 20),
          ShellCard(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('Thời gian dùng', style: serif(17, weight: FontWeight.w600)),
                subtitle: _editingCourse ? null : Text(
                  _longTerm ? 'Dài hạn' : _durationDays == null
                      ? 'Nhập số ngày theo đơn'
                      : '$_durationDays ngày · từ ${_dmy(_startDate)}',
                  style: serif(14, color: T.n700),
                ),
                trailing: _locked
                    ? null
                    : PhosphorIcon(_editingCourse ? PhosphorIconsRegular.caretUp : PhosphorIconsRegular.caretDown),
                onTap: _locked ? null : () => setState(() => _editingCourse = !_editingCourse),
              ),
            ),
          if (_editingCourse) ...[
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
                    firstDate: _startDate.isBefore(today.subtract(const Duration(days: 365)))
                        ? _startDate : today.subtract(const Duration(days: 365)),
                    lastDate: _startDate.isAfter(today.add(const Duration(days: 365)))
                        ? _startDate : today.add(const Duration(days: 365)),
                  );
                  if (picked != null) setState(() => _startDate = DateUtils.dateOnly(picked));
                },
                child: _S19Field(
                  'Bắt đầu',
                  child: Row(children: [
                    Expanded(child: Text(_fmtDate(_startDate), style: serif(16))),
                    const PhosphorIcon(PhosphorIconsRegular.calendarBlank, size: 20, color: T.n700),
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
          ],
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
        ],
      ),
    );
    return PopScope(canPop: !_closing, child: screen);
  }
}

/// S21's route argument: the picked photo and whose cabinet the prescription is for (null = mine).
typedef RxScanPhoto = ({File photo, MedicationOwner? owner});

/// S22's route argument: what S21 read, and the same owner.
typedef RxScanResult = ({OcrResult result, MedicationOwner? owner});

/// Bottom sheet: take a photo of the prescription or pick one from the gallery.
/// Shared by S18, the Today tab (v2) and S22 "Chụp lại đơn khác": S21 needs the picked image as its
/// route argument, so no entry point may open S21 directly.
/// A host or deputy is first asked whose prescription it is ([forOwner] skips the question: S22 rescans
/// for the same person). [loadOwners] is for tests; the app reads [loadEditableMembers].
Future<void> showPrescriptionSource(
  BuildContext context, {
  ({MedicationOwner? owner})? forOwner,
  Future<List<MedicationOwner>> Function()? loadOwners,
}) async {
  var chosen = forOwner;
  if (chosen == null) {
    final load = loadOwners ?? (auth.supabaseReady ? loadEditableMembers : null);
    var members = const <MedicationOwner>[];
    try {
      // ponytail: 4 s ceiling — a slow network scans for "Tôi" rather than hang before any sheet shows.
      members = await load?.call().timeout(const Duration(seconds: 4)) ?? const [];
    } catch (_) {} // không đọc được thì quét cho chính mình, như S19
    if (!context.mounted) return;
    chosen = members.isEmpty ? (owner: null) : await choosePrescriptionOwner(context, members);
    if (chosen == null || !context.mounted) return;
  }
  final owner = chosen.owner;
  final source = await choosePrescriptionImageSource(
    context,
    title: owner == null ? 'Quét đơn thuốc' : 'Quét đơn thuốc cho ${owner.name}',
  );
  if (source == null || !context.mounted) return;
  final photo = await _pickPrescriptionPhoto(context, source);
  if (photo == null) return;
  if (!context.mounted) {
    _deletePrescriptionPhoto(photo);
    return;
  }
  go(context, 's21', (photo: photo, owner: owner));
}

// 🐴 Ponytail: Xoá S20 (màn hình giả lập khung camera) vì YAGNI. Dùng thẳng native ImagePicker là đủ.

/// Ảnh toa từ camera hoặc thư viện (DFOI-314) → S21. Cỡ ảnh như picker.dart: đủ nét để đọc, gửi lên
/// BE (DFOI-41) nhanh và dưới mức 8 MB. Thư viện mở bộ chọn ảnh của hệ thống, không xin quyền đọc cả
/// thư viện.
Future<File?> _pickPrescriptionPhoto(
  BuildContext context,
  ImageSource source,
) async {
  final XFile? picked;
  try {
    picked = await ImagePicker().pickImage(
      source: source,
      maxWidth: 2200,
      imageQuality: 85,
    );
  } on PlatformException catch (e) {
    if (!context.mounted) return null;
    if (e.code != 'camera_access_denied') {
      toast('Không mở được ảnh. Vui lòng thử lại.', error: true);
      return null;
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(
          'Chưa có quyền dùng camera',
          style: serif(18, weight: FontWeight.w600),
        ),
        content: Text(
          'Bật quyền Camera cho DrFamilyOi trong Cài đặt, hoặc chọn ảnh đơn thuốc có sẵn trong máy. (OCR_004)',
          style: serif(14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Để sau'),
          ),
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
    return null;
  }
  return picked == null ? null : File(picked.path);
}

void _deletePrescriptionPhoto(File? file) {
  // ImagePicker supplies a cache copy. The original stays in Photos.
  try {
    file?.deleteSync();
  } on FileSystemException catch (_) {}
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
  MealTimes _original = MealTimes.defaults;
  MealTimes _times = MealTimes.defaults;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final load = widget.load ?? (auth.supabaseReady ? loadMealTimes : null);
    load?.call().then((t) {
      if (mounted) setState(() => _original = _times = t);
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
    final change = (from: _original, to: _times);
    setState(() => _saving = true);
    try {
      final moved = await (widget.save ?? saveMealTimes)(change.to);
      // Chuông nằm trên máy: hẹn lại theo giờ mới. Máy khác hẹn lại lúc mở app.
      if (widget.save == null) await MedicationTasks.resyncAlarms();
      toast('Đã cập nhật giờ ăn · $moved lịch đổi theo');
      if (mounted) Navigator.of(context).maybePop(change);
    } on MealTimeConflict {
      toast('Không thể xếp giờ uống trong đúng buổi. Hãy chọn lại giờ ăn.', error: true);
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
        ClinicalSpotlight(
          tint: T.infoTint,
          child: Row(children: [
            Expanded(
              child: Text(
                'Đổi giờ ăn thì giờ uống dời theo, trong giới hạn của từng buổi và đúng trước hoặc sau ăn. '
                'Các giờ tự chọn giữ nguyên.',
                style: serif(T.bodySize, color: T.ink, height: 1.5),
              ),
            ),
            const SizedBox(width: 8),
            Image.asset('assets/images/meal_still_life.png',
                width: 92, height: 82, fit: BoxFit.contain, excludeFromSemantics: true),
          ]),
        ),
        const SizedBox(height: 16),
        ShellCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(children: [
            for (final m in Meal.values)
              HairlineRow(
                leading: ClinicalGlyph(switch (m) {
                  Meal.breakfast => PhosphorIconsRegular.sunHorizon,
                  Meal.lunch => PhosphorIconsRegular.sun,
                  Meal.dinner => PhosphorIconsRegular.moon,
                }),
                title: 'Bữa ${m.noun}',
                trailing: Text(_times.of(m), style: serif(18, weight: FontWeight.w600, color: T.emerald)),
                chevron: true,
                divider: m != Meal.dinner,
                onTap: _saving ? null : () => _pick(m),
              ),
          ]),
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
  const S21({super.key, this.pickPhoto, this.readPrescription});

  final Future<File?> Function(ImageSource source)? pickPhoto;
  final Future<OcrResult> Function(File photo)? readPrescription;

  @override
  State<S21> createState() => _S21State();
}

class _S21State extends State<S21> {
  OcrFailure? _failure;
  File? _file;
  MedicationOwner? _owner; // null = đơn của chính mình
  Completer<void>? _photoChoice;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final arg = ModalRoute.of(context)?.settings.arguments;
    if (arg is RxScanPhoto) {
      _file = arg.photo;
      _owner = arg.owner;
    } else {
      _file = arg is File ? arg : null;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _processOcr();
    });
  }

  @override
  void dispose() {
    _deletePrescriptionPhoto(_file);
    super.dispose();
  }

  Future<void> _processOcr() async {
    final file = _file;
    OcrResult? result;
    OcrFailure? failure;
    try {
      if (file == null) throw OcrFailure.unreadable;
      final read = widget.readPrescription ?? OcrService().analyzePrescription;
      result = await read(file);
    } catch (e) {
      failure = e is OcrFailure ? e : OcrFailure.service;
    }
    // Let the user finish choosing before accepting this scan's result.
    while (_photoChoice != null) {
      await _photoChoice!.future;
      if (!mounted || !identical(file, _file)) return;
    }
    if (!mounted || !identical(file, _file)) return;
    if (ModalRoute.of(context)?.isCurrent != true) return;

    if (result != null) {
      goRoot(context, 's14');
      go(context, 's18');
      go(context, 's22', (result: result, owner: _owner));
    } else {
      setState(() => _failure = failure);
    }
  }

  Future<void> _changePhoto() async {
    if (_photoChoice != null) return;
    final choice = Completer<void>();
    setState(() => _photoChoice = choice);
    try {
      final source = await choosePrescriptionImageSource(
        context,
        title: 'Đổi ảnh toa thuốc',
      );
      if (source == null || !mounted) return;
      final photo =
          await (widget.pickPhoto?.call(source) ??
              _pickPrescriptionPhoto(context, source));
      if (photo == null) return;
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) {
        _deletePrescriptionPhoto(photo);
        return;
      }
      final previous = _file;
      setState(() {
        _file = photo;
        _failure = null;
      });
      if (previous?.path != photo.path) _deletePrescriptionPhoto(previous);
      unawaited(_processOcr());
    } catch (_) {
      if (mounted) toast('Không mở được ảnh. Vui lòng thử lại.', error: true);
    } finally {
      if (mounted) setState(() => _photoChoice = null);
      choice.complete();
    }
  }

  Widget _changePhotoButton() => PrimaryButton(
    'Đổi ảnh',
    key: const ValueKey('s21-change-photo'),
    icon: PhosphorIconsRegular.image,
    onTap: _photoChoice == null ? _changePhoto : null,
  );

  static const _photoNote =
      'Bản sao ảnh trong app được xóa khi bạn rời màn quét.';

  void _close() {
    if (Navigator.of(context).canPop()) {
      back(context);
    } else {
      go(context, 's18');
    }
  }

  @override
  Widget build(BuildContext context) {
    final failure = _failure;
    if (failure == null) {
      return PrescriptionOcrProgress(
        file: _file,
        description:
            'Bạn sẽ xem lại tên thuốc, liều và lịch uống trước khi lưu.',
        footnote: _photoNote,
        onClose: _close,
        footer: _changePhotoButton(),
      );
    }
    return Scaffold(
      backgroundColor: T.ground,
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.dark,
        child: ClinicalBackdrop(
          child: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(T.pageH, 8, T.pageH, 8),
                  child: Row(
                    children: [
                      RoundIconButton(
                        PhosphorIconsRegular.x,
                        tooltip: 'Đóng',
                        onTap: _close,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Không đọc được đơn',
                          style: serif(
                            20,
                            weight: FontWeight.w700,
                            color: T.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(T.pageH, 8, T.pageH, 24),
                    children: [
                      PrescriptionOcrPreview(file: _file, scanning: false),
                      const SizedBox(height: 16),
                      ClinicalSpotlight(
                        tint: T.amberTint,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Không nhận dạng được đơn thuốc. Vui lòng thử lại.',
                              style: serif(
                                16,
                                weight: FontWeight.w700,
                                height: 1.35,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              failure.message,
                              style: serif(14, color: T.n700, height: 1.45),
                            ),
                          ],
                        ),
                      ),
                      const SectionLabel('Mẹo chụp ảnh'),
                      ShellCard(
                        child: Column(
                          children: [
                            for (final tip in const [
                              'Chụp nơi đủ sáng, tránh loá.',
                              'Trải phẳng tờ đơn và chụp thẳng từ trên xuống.',
                              'Để cả tờ đơn trong khung và giữ chữ rõ nét.',
                            ])
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 4,
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const PhosphorIcon(
                                      PhosphorIconsRegular.check,
                                      size: 17,
                                      color: T.green,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        tip,
                                        style: serif(
                                          14,
                                          color: T.n700,
                                          height: 1.4,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          // patient_id present (even null = mine): S19 does not ask "Thuốc của" again.
                          onPressed: () => goReplace(context, 's19', <String, dynamic>{
                            'patient_id': _owner?.id,
                            'patient_name': ?_owner?.name,
                          }),
                          child: const Text('Nhập tay'),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        _photoNote,
                        style: serif(13, color: T.n700, height: 1.45),
                      ),
                    ],
                  ),
                ),
                DecoratedBox(
                  decoration: const BoxDecoration(
                    color: T.shell,
                    border: Border(top: BorderSide(color: T.n200)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      T.pageH,
                      10,
                      T.pageH,
                      12,
                    ),
                    child: _changePhotoButton(),
                  ),
                ),
              ],
            ),
          ),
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
    scrollable: true,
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

/// Changes the course for one OCR row.
class _DaysChip extends StatelessWidget {
  final OcrDraft draft;
  final VoidCallback? onTap;
  const _DaysChip({required this.draft, this.onTap});

  @override
  Widget build(BuildContext context) {
    final label = draft.longTerm
        ? 'Dài hạn'
        : draft.days != null
        ? '${draft.days} ngày'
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
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const PhosphorIcon(
                    PhosphorIconsRegular.calendarBlank,
                    size: 16,
                    color: T.green,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      label,
                      style: serif(14, weight: FontWeight.w600, color: T.green),
                    ),
                  ),
                  if (draft.hasDuration) ...[
                    const SizedBox(width: 6),
                    const PhosphorIcon(
                      PhosphorIconsRegular.pencilSimple,
                      size: 14,
                      color: T.green,
                    ),
                  ],
                ],
              ),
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
  OcrResult? _result;
  MedicationOwner? _owner; // null = đơn của chính mình

  /// S19 opened from here always knows whose drug it is: key present, even null = mine (no "Thuốc của" picker).
  Map<String, dynamic> get _ownerArgs => {'patient_id': _owner?.id, 'patient_name': ?_owner?.name};

  /// The cabinet this prescription goes into.
  Future<List<Map<String, dynamic>>> Function()? get _medsLoad =>
      widget.loadMeds ??
      (auth.supabaseReady ? () => MedicationTasks.fetchMedications(patientId: _owner?.id) : null);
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
    final arg = ModalRoute.of(context)?.settings.arguments;
    if (arg is RxScanResult) _owner = arg.owner;
    final result = _result = arg is RxScanResult ? arg.result : arg as OcrResult?;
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


  /// Giờ ăn và tủ thuốc. Không đọc được thì giờ ăn mặc định và không nhận ra thuốc trùng —
  /// BE vẫn báo trùng hoạt chất lúc kiểm.
  Future<void> _loadContext() async {
    final owner = _owner?.id;
    final mealLoad = widget.loadMealTimes ?? (auth.supabaseReady ? () => loadMealTimes(patientId: owner) : null);
    final medsLoad = _medsLoad;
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
    if (m['status'] == 'COMPLETED') return false;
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
        arguments: <String, dynamic>{
          ...(existing != null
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
                }),
          ..._ownerArgs,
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
    final load = _medsLoad;
    try {
      final meds = load == null ? const <Map<String, dynamic>>[] : await load();
      plan = meds.where((m) => '${m['id']}' == '$id').firstOrNull ?? cached;
    } catch (_) {}
    if (!mounted) {
      _opening = false;
      return;
    }
    final result = await Navigator.of(context).pushNamed('s19', arguments: {...plan, ..._ownerArgs});
    _opening = false;
    if (result is Map<String, dynamic> && mounted) setState(() => _savedPlans[i] = result);
  }

  static List<String> _mealSchedule(Iterable<Meal> meals, String timing) {
    if (timing == 'Trước khi ngủ') return meals.isEmpty ? [] : [timing];
    return [
      for (final meal in meals)
        switch (timing) {
          'Sau ăn' || 'Trước ăn' => '$timing ${meal.label.toLowerCase()}',
          'Trong khi ăn' => 'Trong bữa ${meal.label.toLowerCase()}',
          _ => meal.label,
        },
    ];
  }

  static List<String> _planSchedule(Map<String, dynamic> plan) {
    final meals = [
      for (final code in plan['alarm_meals'] as List? ?? const [])
        Meal.fromCode('$code'),
    ].whereType<Meal>();
    if (plan['schedule_mode'] == 'MEAL' && meals.isNotEmpty) {
      return _mealSchedule(meals, '${plan['meal_timing'] ?? ''}');
    }
    return [
      for (final time in plan['alarm_times'] as List? ?? const [])
        MedicationTasks.hhmm('$time'),
    ];
  }

  /// The cabinet's plan with what the new prescription says laid over it: dose, schedule (the old
  /// times go, or S19 would keep them), and a course counted from today when the prescription gives one.
  Map<String, dynamic> _renewal(Map<String, dynamic> existing, int i) {
    final d = _drugs[i], draft = _drafts[i];
    final dosage = d.dosage.trim();
    final schedule = ocrScheduleArgs(d.instructions);
    final newSchedule = schedule.containsKey('doses_per_day') || schedule.containsKey('alarm_meals');
    // Toa đã khoá giữ cả liều, ngày và các buổi gốc khi quét lại cùng thuốc.
    if (existing['dose_locked'] == true || existing['prescription_locked'] == true) return existing;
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
      final ok = await showClinicalConfirmation(
        context,
        ClinicalConfirmation(
          title: 'Kiểm tra lại tên thuốc',
          message: 'AI đọc "${_drugs[i].name}" chưa chắc (${_score(i).percent}%). '
              '${_score(i).reasons.take(2).map((reason) => '$reason. ').join()}'
              'Đối chiếu tên và liều với ảnh đơn trước khi chọn.',
          confirmLabel: 'Tôi đã kiểm tra tên thuốc này',
          cancelLabel: 'Huỷ',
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
          '${noDays.length} thuốc chưa có số ngày. Lựa chọn này dùng cho cả ${noDays.length} thuốc.');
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
            : 'Thuốc này thiếu ${_drafts[i].blocker}, không thể lưu từ đơn quét. Vui lòng chụp lại đơn rõ hơn.',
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
        check = await (widget.checkAll ?? (List<String> n) => MedicationCheckApi().checkAll(n, patientId: _owner?.id))(names);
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
          toast('Đã bỏ chọn ${drop.map((i) => _drugs[i].name).join(', ')} do có xung đột thuốc.');
        }
        if (decision != BatchDecision.saveAnyway) return;
      }
      final saved = <int>[];
      final plans = <int, Map<String, dynamic>>{};
      final duplicates = <int, String>{}; // DFOI-487: the server refused it, the rest still save
      for (final i in rows) {
        try {
          if (widget.save != null) {
            final id = await widget.save!(_drafts[i], _mealTimes);
            plans[i] = _drafts[i].asPlan(id?.toString(), _mealTimes);
          } else {
            plans[i] = await _drafts[i].save(_mealTimes, patientId: _owner?.id);
          }
          saved.add(i);
        } on DuplicateMedication catch (e) {
          duplicates[i] = e.message;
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
        _ticked.removeAll(duplicates.keys);
        _flagged.addAll(duplicates.keys);
        _errors.addAll(duplicates);
      });
      final failed = rows.where(_failed.contains).toList();
      if (duplicates.isNotEmpty) {
        toast(
            'Đã lưu ${saved.length}/${rows.length} thuốc. Không lưu '
            '${duplicates.keys.map((i) => _drugs[i].name).join(', ')}: đã có trong tủ thuốc đang dùng. (MED_017)',
            error: true,
            duration: const Duration(seconds: 6));
      } else if (failed.isNotEmpty) {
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
      if (mounted && saved.isNotEmpty && duplicates.isEmpty && failed.isEmpty) {
        final nav = Navigator.of(context);
        if (nav.canPop()) nav.pop();
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Rời màn khi còn dòng đã tick mà chưa lưu: hỏi trước. Dòng không tick là đã chủ ý bỏ.
  Future<bool> _confirmLeave() async {
    final n = _pending.length;
    if (n == 0) return true;
    final leave = await showClinicalConfirmation(
      context,
      ClinicalConfirmation(
        title: 'Còn $n thuốc chưa lưu',
        message: 'Nếu thoát bây giờ, bạn sẽ cần quét lại đơn để lưu các thuốc này.',
        confirmLabel: 'Bỏ',
        cancelLabel: 'Ở lại',
        destructive: true,
      ),
    );
    return leave == true;
  }

  Widget _field(String label, Widget value) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: serif(12, color: T.n700, weight: FontWeight.w600),
        ),
        const SizedBox(height: 3),
        value,
      ],
    ),
  );

  Widget _drugCard(int i) {
    final drug = _drugs[i], draft = _drafts[i];
    final saved = _saved.contains(i), existing = _existing.containsKey(i);
    final score = _score(i);
    final course = draft.course;
    final courseNote = course?.message;
    final plan = saved ? _savedPlans[i] : null;
    final canEdit = !saved && existing;
    final low = _low(i) && !_confirmedLow.contains(i) && !saved && !existing;
    final missing = draft.missing;
    final failed = _failed.contains(i);
    final warning =
        low ||
        _flagged.contains(i) ||
        failed ||
        (!saved && !existing && missing != null);
    final (status, tint, ink) = saved
        ? ('Đã lưu', T.greenTint, T.greenHover)
        : existing
        ? ('Đã có trong tủ thuốc', T.infoTint, T.infoInk)
        : failed
        ? ('Chưa lưu được', T.amberTint, T.amber)
        : missing != null
        ? ('Thiếu $missing', T.amberTint, T.amber)
        : low
        ? ('Cần kiểm tra', T.amberTint, T.amber)
        : ('', T.ground, T.n700);
    final canTick = _eligible(i) && !_saving;
    final dose = plan == null
        ? drug.dosage.trim()
        : '${plan['dosage_per_time'] ?? ''}'.trim();
    final schedule = plan == null
        ? _mealSchedule(draft.meals, draft.mealTiming)
        : _planSchedule(plan);
    final duration = plan != null
        ? plan['long_term'] == true
              ? 'Dài hạn'
              : plan['duration_days'] == null
              ? null
              : '${plan['duration_days']} ngày'
        : draft.longTerm
        ? 'Dài hạn'
        : draft.days == null
        ? null
        : '${draft.days} ngày';
    final canChangeDays = !saved && !existing && draft.dose != null && !draft.hasDuration;
    final valueStyle = serif(14, height: 1.4);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: T.shell,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(T.dialogRadius),
          side: BorderSide(color: warning ? T.warning : T.n200),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: canEdit && !_saving ? () => _review(i) : null,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 12, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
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
                          semanticLabel: 'Chọn ${drug.name}',
                          value: _ticked.contains(i),
                          onChanged: canTick
                              ? (value) => _toggle(i, value == true)
                              : null,
                          activeColor: T.green,
                        ),
                      ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              plan == null
                                  ? drug.name
                                  : '${plan['name'] ?? drug.name}',
                              style: serif(
                                16,
                                weight: FontWeight.w700,
                                height: 1.35,
                              ),
                            ),
                            if (status.isNotEmpty) ...[
                              const SizedBox(height: 5),
                              Tag(status, bg: tint, fg: ink),
                            ],
                          ],
                        ),
                      ),
                    ),
                    if (canEdit)
                      IconButton(
                        tooltip: existing && !saved
                            ? 'Cập nhật ${drug.name}'
                            : 'Chỉnh sửa ${drug.name}',
                        onPressed: _saving ? null : () => _review(i),
                        icon: const PhosphorIcon(
                          PhosphorIconsRegular.pencilSimple,
                          color: T.green,
                          size: 20,
                        ),
                      ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Divider(height: 12, color: T.n200),
                      _field(
                        'Liều mỗi lần',
                        Text(
                          dose.isEmpty || dose == 'Xem ảnh'
                              ? 'Chưa xác định'
                              : dose,
                          style: valueStyle,
                        ),
                      ),
                      _field(
                        plan == null ? 'Lịch nhắc đề xuất' : 'Lịch nhắc',
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (schedule.isEmpty)
                              Text('Chưa xác định', style: valueStyle),
                            for (final slot in schedule)
                              Text(slot, style: valueStyle),
                          ],
                        ),
                      ),
                      if (canChangeDays)
                        _field(
                          'Thời hạn',
                          _DaysChip(
                            draft: draft,
                            onTap: _saving ? null : () => _changeDays(i),
                          ),
                        )
                      else if (duration != null)
                        _field('Thời hạn', Text(duration, style: valueStyle)),
                      if (!saved && !existing) ...[
                        _field(
                          'Độ tin cậy',
                          Tag('${score.percent}%',
                              bg: score.low ? T.redTint : score.medium ? T.amberTint : T.greenTint,
                              fg: score.low ? T.redDeep : score.medium ? T.amber : T.green),
                        ),
                        if (score.reasons.isNotEmpty)
                          Text(score.reasons.join(' · '), style: serif(13, color: T.n700, height: 1.4)),
                        if (courseNote != null) ...[
                          const SizedBox(height: 8),
                          Panel(
                            bg: (course?.balance ?? 0) < 0 ? T.redTint : T.amberTint,
                            child: Text(courseNote, style: serif(13, height: 1.4)),
                          ),
                        ],
                      ],
                      if (plan == null && draft.durationInferred)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text('Tính theo số viên trong đơn', style: serif(12, color: T.n700)),
                        ),
                      if (low) ...[
                        const SizedBox(height: 10),
                        Panel(
                          bg: T.amberTint,
                          child: Text(
                            'Kiểm tra lại tên thuốc và liều trên đơn gốc trước khi chọn.',
                            style: serif(13, color: T.amber, height: 1.4),
                          ),
                        ),
                      ],
                      if (failed || _errors[i] != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          _errors[i] ?? 'Bấm lưu để thử lại.',
                          style: serif(13, color: T.redDeep, height: 1.4),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    final drugs = _drugs;
    final pending = _pending.length;
    final savedCount = _saved.length;
    final selectable = _selectable;
    final allTicked =
        selectable.isNotEmpty && selectable.every(_ticked.contains);
    final partiallyTicked = !allTicked && selectable.any(_ticked.contains);
    final selectionLabel = selectable.length == drugs.length
        ? 'Chọn tất cả'
        : 'Chọn thuốc đủ điều kiện';
    final reviewCount = [
      for (var i = 0; i < drugs.length; i++)
        if (!_saved.contains(i) &&
            !_existing.containsKey(i) &&
            (_drafts[i].missing != null ||
                (_low(i) && !_confirmedLow.contains(i)) ||
                _flagged.contains(i)))
          i,
    ].length;

    final screen = Scaffold(
      backgroundColor: T.ground,
      body: ClinicalBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(T.pageH, 8, T.pageH, 0),
                child: Row(
                  children: [
                    RoundIconButton(
                      PhosphorIconsRegular.arrowLeft,
                      tooltip: 'Quay lại',
                      onTap: () => back(context),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Xác nhận kết quả',
                            style: serif(24, weight: FontWeight.w700),
                          ),
                          if (_owner case final owner?)
                            Text(
                              'Đơn thuốc của ${owner.name}',
                              key: const ValueKey('s22-owner'),
                              style: serif(15, color: T.n700, height: 1.35),
                            ),
                        ],
                      ),
                    ),
                    if (result != null)
                      PopupMenuButton<bool>(
                        tooltip: 'Tùy chọn quét đơn',
                        enabled: !_saving,
                        icon: const PhosphorIcon(
                          PhosphorIconsRegular.dotsThree,
                          size: 24,
                        ),
                        itemBuilder: (_) => const [
                          PopupMenuItem(
                            value: true,
                            child: Text('Chụp lại đơn khác'),
                          ),
                        ],
                        onSelected: (_) async {
                          if (await _confirmLeave() && context.mounted) {
                            await showPrescriptionSource(context, forOwner: (owner: _owner));
                          }
                        },
                      ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(T.pageH, 16, T.pageH, 16),
                  children: [
                    if (result == null)
                      Panel(
                        bg: T.shell,
                        child: Text(
                          'Không có dữ liệu đơn thuốc.',
                          style: serif(16, color: T.n700),
                        ),
                      )
                    else ...[
                      ClinicalSpotlight(
                        tint: T.infoTint,
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    drugs.isEmpty
                                        ? 'Chưa tìm thấy thuốc'
                                        : 'Đã trích xuất ${drugs.length} loại thuốc',
                                    style: serif(
                                      18,
                                      weight: FontWeight.w700,
                                      height: 1.3,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Đối chiếu với đơn gốc trước khi lưu.',
                                    style: serif(
                                      14,
                                      color: T.n700,
                                      height: 1.4,
                                    ),
                                  ),
                                  if (result.sourceInfo.trim().isNotEmpty) ...[
                                    const SizedBox(height: 4),
                                    Text(
                                      result.sourceInfo,
                                      style: serif(12, color: T.n700),
                                    ),
                                  ],
                                  if (reviewCount > 0) ...[
                                    const SizedBox(height: 8),
                                    Tag(
                                      '$reviewCount thuốc cần kiểm tra',
                                      bg: T.amberTint,
                                      fg: T.amber,
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            const ClinicalIllustration(
                              ClinicalArt.medication,
                              size: 56,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Panel(
                        key: const ValueKey('s22-prescription-lock-notice'),
                        bg: T.infoTint,
                        border: T.info,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const PhosphorIcon(
                              PhosphorIconsRegular.info,
                              size: 18,
                              color: T.infoInk,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Thuốc được trích xuất từ đơn sẽ giữ nguyên theo kết quả quét và không thể chỉnh sửa lại. Vui lòng kiểm tra kỹ thông tin trước khi lưu.',
                                style: serif(14, color: T.infoInk, height: 1.45),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (drugs.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        ShellCard(
                          padding: const EdgeInsets.fromLTRB(4, 6, 12, 6),
                          child: Row(
                            children: [
                              Checkbox(
                                semanticLabel: selectionLabel,
                                tristate: true,
                                value: partiallyTicked ? null : allTicked,
                                onChanged: selectable.isEmpty || _saving
                                    ? null
                                    : (_) => _toggleAll(!allTicked),
                                activeColor: T.green,
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      selectionLabel,
                                      style: serif(15, weight: FontWeight.w600),
                                    ),
                                    Text(
                                      savedCount == 0
                                          ? 'Đã chọn $pending/${drugs.length}'
                                          : 'Đã lưu $savedCount · Đã chọn $pending/${drugs.length - savedCount}',
                                      style: serif(13, color: T.n700),
                                    ),
                                    if (_saved.isNotEmpty)
                                      Text('Đã lưu ${_saved.length}/${drugs.length}',
                                          style: serif(13, color: T.green)),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      for (var i = 0; i < drugs.length; i++) _drugCard(i),
                      if (drugs.isNotEmpty)
                        Panel(
                          child: HairlineRow(
                            leading: const PhosphorIcon(
                              PhosphorIconsRegular.sparkle,
                              size: 24,
                              color: T.green,
                            ),
                            title: 'AI giải thích đơn',
                            subtitle:
                                'Công dụng và cách phối hợp các thuốc này',
                            chevron: true,
                            divider: false,
                            onTap: () => go(context, 's27'),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
              if (_saved.length < drugs.length)
                Container(
                  padding: const EdgeInsets.fromLTRB(T.pageH, 12, T.pageH, 12),
                  decoration: const BoxDecoration(
                    color: T.shell,
                    border: Border(top: BorderSide(color: T.n200)),
                  ),
                  child: PrimaryButton(
                    _saving
                        ? 'Đang kiểm tra…'
                        : 'Xác nhận & lưu ($pending)',
                    icon: PhosphorIconsRegular.checkCircle,
                    onTap: pending == 0 || _saving ? null : _saveSelected,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    return PopScope(
      canPop: pending == 0 && !_saving,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || _saving) return;
        if (await _confirmLeave() && context.mounted)
          Navigator.of(context).pop();
      },
      child: screen,
    );
  }
}
