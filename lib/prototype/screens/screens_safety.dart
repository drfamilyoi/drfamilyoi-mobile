// Group F — An toàn thuốc & Báo thức (screens 23–27).
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../features/rx/medication_tasks.dart';
import '../design.dart';

// 23 · Cảnh báo xung đột (Conflict alert) — red masthead.
class S23 extends StatelessWidget {
  const S23({super.key});
  @override
  Widget build(BuildContext context) {
    return Screen(
      masthead: Masthead(
        kicker: 'CẢNH BÁO · RAG AI · UC-46',
        title: 'Xung đột với tiền sử dị ứng',
        back: true,
        onBack: () => go(context, 's22'),
        accent: true,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Panel(
            bg: T.redTint,
            border: T.red,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Tag('Mức độ cao', bg: T.red, fg: T.ground),
                  const SizedBox(width: 10),
                  Text('Không nên dùng', style: serif(13, weight: FontWeight.w600, color: T.redDeep)),
                ]),
                const SizedBox(height: 12),
                Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                  Flexible(child: Text('Amoxicillin 500mg', style: serif(16, weight: FontWeight.w600, color: T.redDeeper))),
                  Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: PhosphorIcon(PhosphorIconsDuotone.arrowsLeftRight, size: 18, color: T.redDeeper)),
                  Flexible(child: Text('Dị ứng Penicillin', style: serif(16, weight: FontWeight.w600, color: T.redDeeper))),
                ]),
              ],
            ),
          ),
          const SectionLabel('AI GIẢI THÍCH', color: T.green),
          Text('Amoxicillin và Penicillin cùng chứa vòng beta-lactam. Người dị ứng Penicillin có nguy cơ phản ứng chéo 5–10%, có thể từ nổi mề đay đến sốc phản vệ.',
              style: serif(14.5, color: T.n900, height: 1.6)),
          const SizedBox(height: 10),
          Text('Cân nhắc nhóm kháng sinh khác (macrolid như Azithromycin) sau khi hỏi dược sĩ hoặc bác sĩ kê đơn.',
              style: serif(14.5, color: T.n900, height: 1.6)),
          const SectionLabel('TRÍCH DẪN NGUỒN'),
          const InkRule(bottom: 10),
          Text('Dược thư Quốc gia — Amoxicillin, tr. 214 · Chống chỉ định.', style: serif(12.5, color: T.n800, height: 1.5)),
          const SizedBox(height: 4),
          Text('health_profile.allergies[0] = Penicillin · Cao', style: serif(12.5, color: T.red, height: 1.5)),
          const InkRule(top: 10, bottom: 16),
          PrimaryButton('Hỏi dược sĩ ngay', onTap: () => go(context, 's31')),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: SecondaryButton('Xem tương tác khác', onTap: () => go(context, 's24'))),
            const SizedBox(width: 12),
            Expanded(child: SecondaryButton('Vẫn lưu đơn', border: T.red, text: T.red, onTap: () => go(context, 's18'))),
          ]),
          const SizedBox(height: 16),
          Text('Cảnh báo do AI tạo, tham khảo — quyết định cuối cùng thuộc về bác sĩ/dược sĩ.', style: serif(11, color: T.n600, height: 1.45)),
        ],
      ),
    );
  }
}

// 24 · Tương tác đa thuốc (Interactions) — 5×5 matrix.
class S24 extends StatelessWidget {
  const S24({super.key});
  @override
  Widget build(BuildContext context) {
    const codes = ['MET', 'AML', 'INS', 'ATO', 'AMX'];
    // 0 diagonal, 1 safe, 2 attention
    const grid = [
      [0, 1, 1, 1, 2],
      [1, 0, 1, 1, 1],
      [1, 1, 0, 1, 1],
      [1, 1, 1, 0, 1],
      [2, 1, 1, 1, 0],
    ];
    Color cell(int v) => v == 0 ? T.n200 : (v == 1 ? T.greenTint : T.redTint2);
    Widget legendSwatch(Color c, String l) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 11, height: 11, color: c),
          const SizedBox(width: 6),
          Text(l, style: serif(11, color: T.n700)),
        ]);
    Widget detail(String pair, String consequence) => Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300, width: 1))),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Expanded(child: Text(pair, style: serif(15, weight: FontWeight.w600))),
                Tag('Trung bình', bg: T.redTint, fg: T.red),
              ]),
              const SizedBox(height: 6),
              Text(consequence, style: serif(13, color: T.n800, height: 1.5)),
            ],
          ),
        );
    return Screen(
      masthead: Masthead(kicker: 'TƯƠNG TÁC · UC-46', title: 'Tương tác đa thuốc', back: true, onBack: () => go(context, 's18'), trailing: '5 THUỐC'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const SizedBox(width: 44),
            for (final c in codes)
              Expanded(child: Center(child: Text(c, style: serif(10, weight: FontWeight.w600, color: T.n700)))),
          ]),
          const SizedBox(height: 6),
          for (var r = 0; r < 5; r++)
            Row(children: [
              SizedBox(width: 44, child: Text(codes[r], style: serif(11, weight: FontWeight.w600, color: T.n700))),
              for (var c = 0; c < 5; c++)
                Expanded(child: Container(height: 26, margin: const EdgeInsets.all(1.5), color: cell(grid[r][c]))),
            ]),
          const SizedBox(height: 16),
          Wrap(spacing: 16, runSpacing: 8, children: [
            legendSwatch(T.greenTint, 'An toàn'),
            legendSwatch(T.redTint2, 'Cần lưu ý'),
            legendSwatch(T.n200, 'Cùng thuốc'),
          ]),
          const SectionLabel('CHI TIẾT'),
          const InkRule(bottom: 4),
          detail('Metformin ⟷ Amoxicillin', 'Có thể tăng nhẹ nguy cơ toan lactic. Theo dõi và uống đủ nước; báo dược sĩ nếu mệt bất thường.'),
          detail('Atorvastatin ⟷ Amoxicillin', 'Ít tương tác đáng kể. Uống cách nhau 2 giờ nếu thấy khó chịu tiêu hóa.'),
          const SizedBox(height: 20),
          PrimaryButton('Nhờ dược sĩ xem lại đơn', onTap: () => go(context, 's31')),
        ],
      ),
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
    final map = arg is Map ? Map<String, dynamic>.from(arg) : null;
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
    final map = arg is Map ? Map<String, dynamic>.from(arg) : null;
    final time = map?['time']?.toString() ?? '19:00';
    final drugName = map?['drug_name']?.toString() ?? map?['name']?.toString() ?? 'Metformin 500mg';
    final doseInfo = map?['dose_info']?.toString() ??
        '${map?['dosage_per_time'] ?? '1 viên'} · ${map?['meal_timing'] ?? 'sau ăn tối'}';
    final payload = map?['payload']?.toString() ?? '';
    var doseId = map?['dose_id']?.toString() ?? '';
    if (doseId.isEmpty && payload.startsWith('dose_')) {
      final parts = payload.split('__');
      if (parts.isNotEmpty) {
        doseId = parts[0].replaceFirst('dose_', '');
      }
    }
    final planId = map?['plan_id']?.toString() ?? map?['id']?.toString() ?? '';
    final stock = (map?['stock_quantity'] as num?)?.toInt() ?? 10;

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
                MedicationTasks.isS25Open = false;
                final match = RegExp(r'\d+').firstMatch(doseInfo);
                final doseQty = match != null ? int.tryParse(match.group(0)!) ?? 1 : 1;
                await MedicationTasks.markDoseTaken(doseId, planId, drugName, stock, doseQuantity: doseQty);
                if (context.mounted) {
                  toast('Đã ghi nhận uống thuốc');
                  goRoot(context, 's14');
                }
              }),
              const SizedBox(height: 12),
              SecondaryButton('Nhắc lại sau 5 phút', border: const Color(0x55FFFFFF), text: T.ground, onTap: () async {
                await MedicationTasks.stopAlarmAudio();
                MedicationTasks.isS25Open = false;
                final snooze = DateTime.now().add(const Duration(minutes: 5));
                await MedicationTasks.scheduleDoseAlarm(
                  DateTime.now().millisecondsSinceEpoch % 2147483647,
                  drugName,
                  snooze.hour,
                  snooze.minute,
                  planId: planId,
                  remainingStock: stock,
                );
                if (context.mounted) {
                  toast('Sẽ nhắc lại sau 5 phút');
                  goRoot(context, 's14');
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
    final ctrl = TextEditingController(text: '${med['stock_quantity'] ?? 0}');
    final updated = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Cập nhật số viên: ${med['name']}', style: serif(16, weight: FontWeight.w600)),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Số viên còn lại', border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Huỷ')),
          TextButton(
            onPressed: () async {
              final val = int.tryParse(ctrl.text.trim());
              if (val != null) {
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
    final stock = med['stock_quantity'] as int? ?? 0;
    final perDay = med['doses_per_day'] as int? ?? 1;
    final daysLeft = perDay > 0 ? (stock / perDay).ceil() : stock;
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
              Text('$stock viên · $perDay lần/ngày', style: serif(12, color: T.n600)),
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

// 27 · AI giải thích đơn (AI explainer).
class S27 extends StatelessWidget {
  const S27({super.key});
  @override
  Widget build(BuildContext context) {
    Widget drug(String name, String cls, String forWhat, String how, String note) => Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300, width: 1))),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Text(name, style: serif(16, weight: FontWeight.w600)),
                const SizedBox(width: 10),
                Tag(cls),
              ]),
              const SizedBox(height: 8),
              _line('Để làm gì', forWhat),
              _line('Cách dùng', how),
              _line('Lưu ý', note, color: T.redDeep),
            ],
          ),
        );
    return Screen(
      masthead: Masthead(kicker: 'GIẢI THÍCH ĐƠN · UC-43', title: 'AI giải thích đơn', back: true, onBack: () => go(context, 's18')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Panel(
            bg: T.greenTint,
            border: T.green,
            child: Row(children: [
              PhosphorIcon(PhosphorIconsDuotone.sparkle, size: 20, color: T.green),
              const SizedBox(width: 10),
              Expanded(child: Text('Giải thích cho đơn "ĐTĐ + Tăng huyết áp" · BV Chợ Rẫy.', style: serif(13, color: T.n800, height: 1.45))),
            ]),
          ),
          const SizedBox(height: 4),
          drug('Metformin 500mg', 'Hạ đường huyết', 'Kiểm soát đường huyết trong ĐTĐ type 2.', 'Uống sau ăn, 2 lần/ngày.', 'Có thể gây khó chịu dạ dày lúc đầu.'),
          drug('Amlodipine 5mg', 'Hạ huyết áp', 'Kiểm soát huyết áp cao.', 'Uống 1 lần vào buổi sáng.', 'Có thể gây phù chân nhẹ.'),
          drug('Atorvastatin 20mg', 'Hạ mỡ máu', 'Giảm cholesterol, phòng biến chứng tim mạch.', 'Uống buổi tối.', 'Báo bác sĩ nếu đau cơ bất thường.'),
          const InkRule(top: 10, bottom: 10),
          Text('Nội dung do AI tạo, tham khảo — không thay tư vấn dược sĩ.', style: serif(11, color: T.n600, height: 1.45)),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(child: PrimaryButton('Hỏi thêm AI', onTap: () => go(context, 's28'))),
            const SizedBox(width: 12),
            Expanded(child: SecondaryButton('Xuất PDF cho mẹ', onTap: () => go(context, 's41'))),
          ]),
        ],
      ),
    );
  }

  static Widget _line(String label, String value, {Color color = T.n900}) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: RichText(
          text: TextSpan(style: serif(13.5, color: color, height: 1.5), children: [
            TextSpan(text: '$label — ', style: serif(13.5, weight: FontWeight.w700, color: color, height: 1.5)),
            TextSpan(text: value),
          ]),
        ),
      );
}
