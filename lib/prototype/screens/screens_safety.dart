// Group F — An toàn thuốc & Báo thức (screens 23–27).
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../features/ai/ai_chat_api.dart';
import '../../features/ai/medication_check.dart';
import '../../features/rx/medication_tasks.dart';
import '../design.dart';
import 'screens_ai.dart' show aiRichText;

const _adviceCaution = 'Có thể vẫn dùng được nhưng cần theo dõi — hỏi dược sĩ về liều và giờ uống.';

/// Lời khuyên theo mức độ và loại; mức lạ rơi về lời khuyên "cần lưu ý".
String _adviceFor(MedicationConflict c) {
  if (c.risk != 'HIGH') return _adviceCaution;
  return c.type == 'INTERACTION'
      ? 'Không tự dùng chung. Hỏi dược sĩ hoặc bác sĩ trước khi uống tiếp.'
      : 'Không tự dùng thuốc này. Hỏi dược sĩ hoặc bác sĩ trước.';
}

/// Một mục (đã gộp, DFOI-287): hai vế nối bằng mũi tên, dòng cảnh báo, lời khuyên theo mức độ,
/// rồi mọi câu chuyên luận đã khớp và mọi nguồn (cặp tuyển chọn 044).
Widget _conflictGroup(MedicationCheck check, ConflictGroup g) {
  final c = g.first;
  final other = switch (c.type) {
    'INTERACTION' => c.drugs.length > 1 ? check.label(c.drugs[1]) : '',
    'ALLERGY' => c.about == null ? 'Dị ứng' : 'Dị ứng ${c.about}',
    _ => c.about ?? '',
  };
  final tone = g.risk == 'HIGH' ? T.red : T.amber;
  return Container(
    padding: const EdgeInsets.symmetric(vertical: 14),
    decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300, width: 1))),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Flexible(child: Text(c.drugs.isEmpty ? '' : check.label(c.drugs.first), style: serif(15, weight: FontWeight.w600))),
        Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: PhosphorIcon(PhosphorIconsDuotone.arrowsLeftRight, size: 16, color: tone)),
        Flexible(child: Text(other, style: serif(15, weight: FontWeight.w600))),
      ]),
      const SizedBox(height: 6),
      Text(c.message.replaceFirst('⚠ ', ''), style: serif(13.5, color: T.n900, height: 1.5)),
      const SizedBox(height: 4),
      Text(_adviceFor(c), style: serif(12.5, weight: FontWeight.w600, color: tone, height: 1.45)),
      for (final e in g.evidence) ...[
        const SizedBox(height: 4),
        Text('Chuyên luận ghi: “$e”', style: serif(12.5, color: T.n700, italic: true, height: 1.5)),
      ],
      for (final s in g.sources) ...[
        const SizedBox(height: 4),
        Text('Nguồn: $s', style: serif(12, color: T.n700, height: 1.5)),
      ],
    ]),
  );
}

/// Lưu ý thực phẩm (044): không chặn gì, chỉ để đọc.
List<Widget> _foods(MedicationCheck check) => [
      const SectionLabel('THỰC PHẨM CẦN LƯU Ý'),
      const InkRule(bottom: 0),
      for (final c in check.foods)
        Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300, width: 1))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(c.message.replaceFirst('⚠ ', ''), style: serif(13.5, color: T.n900, height: 1.5)),
            if (c.source.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('Nguồn: ${c.source}', style: serif(12, color: T.n700, height: 1.5)),
            ],
          ]),
        ),
    ];

/// S23 sau khi S19 đã lưu ([SavedWithNotes]): không xung đột, chỉ còn lưu ý thực phẩm. Lịch đã
/// lưu nên chỉ có "Xong".
Widget _savedWithNotes(BuildContext context, MedicationCheck check) {
  final name = check.checked.isEmpty ? 'thuốc' : check.checked.first;
  return Screen(
    masthead: Masthead(kicker: 'LƯU Ý · UC-46', title: 'Lưu ý khi dùng thuốc', back: true, onBack: () => back(context)),
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Đã lưu lịch nhắc $name.', style: serif(16, weight: FontWeight.w600)),
            const SizedBox(height: 6),
            Text('Không thấy xung đột với dị ứng, bệnh nền hay các thuốc đang dùng. Còn vài lưu ý khi ăn uống:',
                style: serif(13, color: T.n700, height: 1.5)),
          ]),
        ),
        ..._foods(check),
        const InkRule(top: 10, bottom: 16),
        PrimaryButton('Xong', onTap: () => back(context)),
        const SizedBox(height: 16),
        Text('Lưu ý lấy từ tờ hướng dẫn sử dụng thuốc, chỉ để tham khảo — hỏi bác sĩ/dược sĩ khi cần.',
            style: serif(11, color: T.n600, height: 1.45)),
      ],
    ),
  );
}

// 23 · Cảnh báo xung đột (Conflict alert) — red masthead. Nối POST /ai/medication-check
// (DFOI-42, DFOI-60): S19 mở màn này kèm MedicationCheck khi thuốc sắp lưu có xung đột
// (checkBeforeSaving). pop(true) = vẫn lưu, pop(false) = huỷ. Lưu xong mà còn lưu ý thực
// phẩm (044) thì S19 mở lại màn này với SavedWithNotes, chỉ để đọc.
class S23 extends StatelessWidget {
  const S23({super.key});
  @override
  Widget build(BuildContext context) {
    final arg = ModalRoute.of(context)?.settings.arguments;
    if (arg is SavedWithNotes) return _savedWithNotes(context, arg.check);
    final hasCheck = arg is MedicationCheck;
    final check = arg is MedicationCheck ? arg : const MedicationCheck();
    final high = check.risk == 'HIGH';
    final tone = high ? T.red : T.amber;
    final name = check.checked.isEmpty ? '' : check.checked.first;
    return Screen(
      masthead: Masthead(
        kicker: 'CẢNH BÁO · UC-46',
        title: check.conflicts.any((c) => c.type == 'ALLERGY') ? 'Xung đột với tiền sử dị ứng' : 'Cần lưu ý trước khi dùng',
        back: true,
        onBack: () => Navigator.of(context).pop(false),
        accent: true,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!hasCheck)
            Text('Chưa có kết quả kiểm tra.', style: serif(14, color: T.n700))
          else
            Panel(
              bg: high ? T.redTint : T.surface,
              border: tone,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Tag(high ? 'Mức độ cao' : 'Cần lưu ý', bg: tone, fg: T.ground),
                  const SizedBox(width: 10),
                  Flexible(
                      child: Text(high ? 'Không nên dùng khi chưa hỏi dược sĩ' : 'Hỏi dược sĩ trước khi dùng',
                          style: serif(13, weight: FontWeight.w600, color: high ? T.redDeep : tone))),
                ]),
                const SizedBox(height: 12),
                Text(name, style: serif(16, weight: FontWeight.w600, color: high ? T.redDeeper : T.ink)),
              ]),
            ),
          if (hasCheck) ...[
            const SectionLabel('VÌ SAO'),
            const InkRule(bottom: 0),
            for (final g in groupConflicts(check.conflicts)) _conflictGroup(check, g),
            if (check.foods.isNotEmpty) ..._foods(check),
          ],
          if (check.unverified.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('Chưa đối chiếu được với dữ liệu thuốc: ${check.unverified.join(', ')}.',
                style: serif(12.5, color: T.n700, height: 1.5)),
          ],
          if (check.uncheckedProfile.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(uncheckedNote(check.uncheckedProfile), style: serif(12.5, color: T.n700, height: 1.5)),
          ],
          const InkRule(top: 10, bottom: 16),
          if (!hasCheck) ...[
            PrimaryButton('Xem tương tác đa thuốc', onTap: () => go(context, 's24')),
            const SizedBox(height: 12),
            SecondaryButton('Hỏi dược sĩ ngay', onTap: () => go(context, 's31')),
          ] else ...[
            PrimaryButton('Hỏi dược sĩ ngay', onTap: () => go(context, 's31')),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: SecondaryButton('Huỷ', onTap: () => Navigator.of(context).pop(false))),
              const SizedBox(width: 12),
              Expanded(
                  child: SecondaryButton('Vẫn lưu',
                      border: T.red, text: T.red, onTap: () => Navigator.of(context).pop(true))),
            ]),
          ],
          const SizedBox(height: 16),
          Text('Cảnh báo dựa trên chuyên luận và tờ hướng dẫn sử dụng thuốc trong dữ liệu của DrFamilyOi, chỉ để tham khảo — quyết định cuối cùng thuộc về bác sĩ/dược sĩ.',
              style: serif(11, color: T.n600, height: 1.45)),
        ],
      ),
    );
  }
}

// 24 · Tương tác đa thuốc (Interactions) — tóm tắt theo mức độ, rồi chi tiết theo nhóm. Nối
// POST /ai/medication-check không kèm tên (DFOI-60): BE kiểm mọi cặp thuốc đang
// dùng, cùng dị ứng và bệnh nền trong hồ sơ. Cảnh báo trùng được gộp (DFOI-287).
class S24 extends StatefulWidget {
  /// Chỉ test truyền vào.
  final MedicationCheckApi? api;
  const S24({super.key, this.api});
  @override
  State<S24> createState() => _S24State();
}

class _S24State extends State<S24> {
  late final _api = widget.api ?? MedicationCheckApi();
  late Future<MedicationCheck> _check = _api.check();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<MedicationCheck>(
      future: _check,
      builder: (context, snap) {
        final check = snap.data;
        final names = check?.checked ?? const <String>[];
        final groups = check == null ? const <ConflictGroup>[] : groupConflicts(check.conflicts);
        final high = groups.where((g) => g.risk == 'HIGH').toList();
        final caution = groups.where((g) => g.risk != 'HIGH').toList();
        final allUnverified = names.isNotEmpty && names.every((n) => check!.unverified.contains(n));

        List<Widget> section(String label, Color color, List<ConflictGroup> list) => [
              SectionLabel(label, color: color),
              InkRule(bottom: 0, color: color),
              for (final g in list) _conflictGroup(check!, g),
            ];

        return Screen(
          masthead: Masthead(
              kicker: 'TƯƠNG TÁC · UC-46',
              title: 'Tương tác đa thuốc',
              back: true,
              onBack: () => back(context),
              trailing: check == null ? null : '${names.length} THUỐC'),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (snap.connectionState != ConnectionState.done)
                Text('Đang kiểm tra các thuốc đang dùng…', style: serif(14, color: T.n600, italic: true))
              else if (snap.hasError) ...[
                Text('${snap.error}', style: serif(14, color: T.red, height: 1.5)),
                const SizedBox(height: 10),
                GhostButton('Thử lại', onTap: () => setState(() {
                      _check = _api.check();
                    })),
              ] else if (names.isEmpty)
                Text('Chưa có thuốc nào trong lịch. Thêm thuốc ở mục Thuốc của tôi để kiểm tra tương tác.',
                    style: serif(14, color: T.n700, height: 1.5))
              else ...[
                // 1 · Tóm tắt theo mức độ.
                if (groups.isEmpty)
                  // Không xanh: chỉ đối chiếu được những gì chuyên luận ghi (05/10 bắt được 8/25 cặp
                  // tương tác kinh điển), nên "không thấy" không phải "an toàn".
                  Panel(
                    bg: T.surface,
                    border: T.n400,
                    child: Text(
                        allUnverified
                            ? 'Chưa kiểm được thuốc nào: không tra được các thuốc này trong dữ liệu. '
                                'Hãy nhờ dược sĩ xem lại.'
                            : 'Không thấy tương tác hay xung đột nào trong dữ liệu chuyên luận của các thuốc đã kiểm — '
                                'chưa đủ để kết luận là an toàn. Dùng nhiều thuốc cùng lúc thì hãy nhờ dược sĩ xem lại.',
                        style: serif(13, color: T.n800, height: 1.5)),
                  )
                else
                  Panel(
                    bg: high.isNotEmpty ? T.redTint : T.surface,
                    border: high.isNotEmpty ? T.red : T.amber,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${high.length} mức cao · ${caution.length} cần lưu ý',
                          style: serif(16, weight: FontWeight.w600, color: high.isNotEmpty ? T.redDeep : T.ink)),
                    ]),
                  ),
                // 2 · Thuốc đã kiểm.
                const SectionLabel('ĐÃ KIỂM'),
                const InkRule(bottom: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final n in names)
                    check!.unverified.contains(n) ? Tag('$n · chưa kiểm', bg: T.n200, fg: T.n700) : Tag(n),
                ]),
                if (check!.unverified.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text('Chưa đối chiếu được với dữ liệu thuốc: ${check.unverified.join(', ')}.',
                      style: serif(12.5, color: T.n700, height: 1.5)),
                ],
                // 3 · Chi tiết, nặng trước.
                if (high.isNotEmpty) ...section('MỨC CAO', T.red, high),
                if (caution.isNotEmpty) ...section('CẦN LƯU Ý', T.amber, caution),
                if (check.uncheckedProfile.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(uncheckedNote(check.uncheckedProfile), style: serif(12.5, color: T.n700, height: 1.5)),
                ],
              ],
              const SizedBox(height: 20),
              PrimaryButton('Nhờ dược sĩ xem lại đơn', onTap: () => go(context, 's31')),
            ],
          ),
        );
      },
    );
  }
}

// 25 · Báo thức offline (Offline alarm) — full-bleed green.
class S25 extends StatefulWidget {
  const S25({super.key});

  @override
  State<S25> createState() => _S25State();
}

class _S25State extends State<S25> {
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    // didChangeDependencies is the first safe place to read ModalRoute arguments.
    // initState() always returns null from ModalRoute.of(context).
    final arg = ModalRoute.of(context)?.settings.arguments;
    final map = arg is Map<String, dynamic> ? arg : null;
    final drugName = map?['drug_name']?.toString() ?? 'Thuốc uống';
    final payload  = map?['payload']?.toString()  ?? '';
    // Start FGS: if alarm was triggered natively, FGS is already playing and
    // startAlarm() restarts it cleanly. If S25 was opened manually (test button),
    // this is the primary audio trigger.
    MedicationTasks.startAlarmAudio(drugName: drugName, payload: payload);
  }

  @override
  void dispose() {
    MedicationTasks.isS25Open = false;
    // Stop FGS regardless of how S25 was dismissed (back, "Tôi đã uống", snooze).
    MedicationTasks.stopAlarmAudio();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final arg = ModalRoute.of(context)?.settings.arguments;
    final map = arg is Map<String, dynamic> ? arg : null;
    final time = map?['time']?.toString() ?? '19:00';
    final drugName = map?['drug_name']?.toString() ?? map?['name']?.toString() ?? 'Metformin 500mg';
    final doseInfo = map?['dose_info']?.toString() ??
        '${map?['dosage_per_time'] ?? '1 viên'} · ${map?['meal_timing'] ?? 'sau ăn tối'}';
    final doseId = map?['dose_id']?.toString() ?? '';
    final planId = map?['plan_id']?.toString() ?? map?['id']?.toString() ?? '';
    final stock = (map?['stock_quantity'] as num?)?.toInt() ?? 10;
    // Cữ nào đang reo (từ payload chuông) — để ghi đúng cữ, không phải cữ đầu tiên.
    final scheduleId = map?['schedule_id']?.toString() ?? '';
    final scheduledTime = map?['scheduled_time']?.toString() ?? '';
    // Nút thử chuông ở S18/S19: không ghi nhật ký, không trừ kho.
    final isTest = map?['test'] == true;

    Widget chip(String t) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(border: Border.all(color: const Color(0x33FFFFFF)), borderRadius: BorderRadius.circular(2)),
          child: Text(t, style: serif(11, weight: FontWeight.w600, color: T.greenMid3, spacing: 0.8)),
        );
    return Scaffold(
      backgroundColor: T.green,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Spacer(flex: 2),
              microLabel('BÁO THỨC OFFLINE · UC-38', color: T.greenMid3),
              const SizedBox(height: 20),
              Text(time, style: serif(64, weight: FontWeight.w600, height: 0.9, spacing: -2, color: T.ground)),
              const SizedBox(height: 20),
              Container(height: 1, color: const Color(0x33FFFFFF)),
              const SizedBox(height: 20),
              Text('Đã đến giờ uống thuốc', style: serif(15, color: T.greenMid3)),
              const SizedBox(height: 8),
              Text(drugName, style: serif(30, weight: FontWeight.w600, color: T.ground, height: 1.06)),
              const SizedBox(height: 6),
              Text(doseInfo, style: serif(15, color: T.greenTint2)),
              const SizedBox(height: 20),
              Row(children: [chip('KHÔNG CÓ MẠNG'), const SizedBox(width: 10), chip('LOCAL NOTIFICATION')]),
              const Spacer(flex: 3),
              PrimaryButton('Tôi đã uống', color: T.ground, textColor: T.green, onTap: () async {
                await MedicationTasks.stopAlarmAudio();
                // "1,5 viên · Sau ăn" → 1.5
                final doseQty = Dosage.parse(doseInfo.split('·').first).amount;
                if (!isTest) {
                  await MedicationTasks.markDoseTaken(doseId, planId, drugName, stock,
                      doseQuantity: doseQty, scheduleId: scheduleId, scheduledTime: scheduledTime);
                }
                if (context.mounted) {
                  toast('Đã ghi nhận uống thuốc');
                  if (Navigator.of(context).canPop()) {
                    Navigator.of(context).pop();
                  } else {
                    goRoot(context, 's14');
                  }
                }
              }),
              const SizedBox(height: 12),
              SecondaryButton('Nhắc lại sau 5 phút', border: const Color(0x55FFFFFF), text: T.ground, onTap: () async {
                await MedicationTasks.stopAlarmAudio();
                final snooze = DateTime.now().add(const Duration(minutes: 5));
                await MedicationTasks.scheduleDoseAlarm(
                  DateTime.now().millisecondsSinceEpoch % 2147483647,
                  drugName,
                  snooze.hour,
                  snooze.minute,
                  planId: isTest ? '' : planId,
                  remainingStock: stock,
                  scheduleId: isTest ? '' : scheduleId,
                  doseTime: scheduledTime.isEmpty ? null : scheduledTime,
                );
                if (context.mounted) {
                  toast('Sẽ nhắc lại sau 5 phút');
                  if (Navigator.of(context).canPop()) {
                    Navigator.of(context).pop();
                  } else {
                    goRoot(context, 's14');
                  }
                }
              }),
              const SizedBox(height: 16),
              Text('Chủ nhóm gia đình sẽ được báo nếu bạn không xác nhận sau 30 phút.', style: serif(11.5, color: T.greenMid3, height: 1.45)),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }
}

// 26 · Nhắc mua thêm thuốc (Refill).
class S26 extends StatefulWidget {
  const S26({super.key});
  @override
  State<S26> createState() => _S26State();
}

class _S26State extends State<S26> {
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final data = await MedicationTasks.fetchRefillStatus();
      if (mounted) setState(() { _items = data; _loading = false; });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _showUpdateDialog(Map<String, dynamic> med) async {
    final unit = med['unit']?.toString() ?? 'viên';
    final ctrl = TextEditingController(text: fmtQty((med['stock_quantity'] as num?) ?? 0));
    final updated = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Cập nhật số còn lại: ${med['name']}', style: serif(16, weight: FontWeight.w600)),
        content: TextField(
          controller: ctrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: 'Số còn lại ($unit)', border: const OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Huỷ')),
          TextButton(
            onPressed: () async {
              final val = parseQty(ctrl.text);
              if (val != null && val >= 0) {
                await MedicationTasks.updateStockQuantity(med['id'], val);
                if (ctx.mounted) Navigator.pop(ctx, true);
              }
            },
            child: const Text('Lưu'),
          ),
        ],
      ),
    );
    if (updated == true) {
      toast('Đã cập nhật số lượng thuốc');
      _load();
    }
  }

  Widget _drug(Map<String, dynamic> med) {
    final stock = (med['stock_quantity'] as num?) ?? 0;
    final perDay = med['doses_per_day'] as int? ?? 1;
    final amount = (med['amount'] as num?) ?? 1;
    final unit = med['unit']?.toString() ?? 'viên';
    // Mỗi ngày dùng hết amount × số lần: 2 viên/lần × 2 lần là 4 viên/ngày, không phải 2.
    final perDayUse = amount * perDay;
    final daysLeft = perDayUse > 0 ? (stock / perDayUse).floor() : stock.floor();
    final fill = (daysLeft / 30).clamp(0.0, 1.0);
    final urgent = daysLeft <= 5;
    final barColor = urgent ? T.red : T.green;
    return GestureDetector(
      onTap: () => _showUpdateDialog(med),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300, width: 1))),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(child: Text(med['name'] ?? '', style: serif(15.5, weight: FontWeight.w600))),
              Text('Còn $daysLeft ngày', style: serif(13, weight: FontWeight.w600, color: urgent ? T.red : T.green)),
            ]),
            const SizedBox(height: 8),
            Stack(children: [
              Container(height: 4, color: T.n200),
              FractionallySizedBox(widthFactor: fill, child: Container(height: 4, color: barColor)),
            ]),
            const SizedBox(height: 6),
            Row(children: [
              Text('${fmtQty(stock)} $unit · ${fmtQty(amount)} $unit × $perDay lần/ngày', style: serif(12, color: T.n600)),
              const Spacer(),
              Text('Chạm để sửa', style: serif(11, color: T.green, weight: FontWeight.w600)),
            ]),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Screen(
      masthead: Masthead(kicker: 'NHẮC MUA THÊM · UC-40', title: 'Nhắc mua thêm thuốc', back: true, onBack: () => go(context, 's18')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_loading)
            const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()))
          else if (_items.isEmpty)
            Padding(padding: const EdgeInsets.symmetric(vertical: 20), child: Text('Không có thuốc nào cần nhắc.', style: serif(14, color: T.n600)))
          else
            for (final med in _items) _drug(med),
          const SizedBox(height: 20),
          const ToggleRow(title: 'Nhắc trước khi hết', rationale: '3 ngày trước khi hết thuốc.', value: true),
          const SizedBox(height: 20),
          PrimaryButton('Tìm nhà thuốc gần đây', onTap: () => go(context, 's36')),
          const SizedBox(height: 6),
          GhostButton(
            'Cập nhật số viên còn lại',
            onTap: () {
              if (_items.isNotEmpty) {
                _showUpdateDialog(_items.first);
              } else {
                toast('Không có thuốc nào để cập nhật');
              }
            },
          ),
        ],
      ),
    );
  }
}

/// Câu S27 gửi trợ lý. BE tự thêm các thuốc đang dùng vào lượt tra đầu và đưa lịch
/// (liều, giờ, bữa ăn) vào prompt; prompt có luật "giải thích lần lượt từng thuốc".
const explainQuestion = 'Giải thích giúp mình từng thuốc mình đang dùng: thuốc để làm gì và cách dùng theo lịch.';

// 27 · AI giải thích đơn (DFOI-57). Một câu hỏi cố định tới POST /ai/chat; không vào
// lịch sử trò chuyện. "Hỏi thêm AI" mở S28 cho câu hỏi tiếp.
class S27 extends StatefulWidget {
  /// Chỉ test truyền vào.
  final AiChatApi? api;
  const S27({super.key, this.api});
  @override
  State<S27> createState() => _S27State();
}

class _S27State extends State<S27> {
  late final _api = widget.api ?? AiChatApi();
  late Future<AiReply> _reply = _ask();

  Future<AiReply> _ask() => _api.send(const [AiTurn.user(explainQuestion)]);

  @override
  Widget build(BuildContext context) {
    return Screen(
      masthead: Masthead(kicker: 'GIẢI THÍCH ĐƠN · UC-43', title: 'AI giải thích đơn', back: true, onBack: () => back(context)),
      body: FutureBuilder<AiReply>(
        future: _reply,
        builder: (context, snap) {
          final r = snap.data;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Panel(
                bg: T.greenTint,
                border: T.green,
                child: Row(children: [
                  PhosphorIcon(PhosphorIconsDuotone.sparkle, size: 20, color: T.green),
                  const SizedBox(width: 10),
                  Expanded(
                      child: Text('Giải thích các thuốc đang có trong lịch nhắc của bạn.',
                          style: serif(13, color: T.n800, height: 1.45))),
                ]),
              ),
              const SizedBox(height: 14),
              if (snap.connectionState != ConnectionState.done)
                Text('Đang tra dữ liệu thuốc…', style: serif(14, color: T.n600, italic: true))
              else if (snap.hasError) ...[
                Text('${snap.error}', style: serif(14, color: T.red, height: 1.5)),
                const SizedBox(height: 10),
                GhostButton('Thử lại', onTap: () => setState(() {
                  _reply = _ask();
                })),
              ] else ...[
                if (r!.risk != 'NONE') ...[
                  Tag(r.risk == 'HIGH' ? 'Nguy cơ cao' : 'Cần thận trọng', bg: r.risk == 'HIGH' ? T.red : T.amber, fg: T.ground),
                  const SizedBox(height: 10),
                ],
                Text.rich(aiRichText(r.reply), style: serif(14.5, color: T.n900, height: 1.6)),
                if (r.citations.isNotEmpty) ...[
                  const SectionLabel('TRÍCH DẪN NGUỒN'),
                  const InkRule(bottom: 10),
                  for (final c in r.citations)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(c.label, style: serif(12.5, color: T.n800, height: 1.5)),
                    ),
                ],
              ],
              const InkRule(top: 10, bottom: 10),
              // AC3: luôn hiện, kể cả lúc đang tải hay lỗi.
              Text('Nội dung do AI tạo, chỉ để tham khảo — không thay thế tư vấn của dược sĩ hay bác sĩ.',
                  style: serif(11, color: T.n600, height: 1.45)),
              const SizedBox(height: 16),
              Row(children: [
                Expanded(child: PrimaryButton('Hỏi thêm AI', onTap: () => go(context, 's28'))),
                if (r?.askPharmacist ?? false) ...[
                  const SizedBox(width: 12),
                  Expanded(child: SecondaryButton('Gặp dược sĩ', onTap: () => go(context, 's31'))),
                ],
              ]),
            ],
          );
        },
      ),
    );
  }
}
