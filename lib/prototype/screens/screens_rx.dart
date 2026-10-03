// Group E — Đơn thuốc & OCR (screens 18–22).
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../features/rx/ocr_service.dart';
import '../../features/rx/medication_tasks.dart';
import '../design.dart';

// 18 · Đơn thuốc của tôi (Prescriptions). Tab: Thuốc.
class S18 extends StatefulWidget {
  const S18({super.key});
  @override
  State<S18> createState() => _S18State();
}

class _S18State extends State<S18> {
  List<Map<String, dynamic>> _meds = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final data = await MedicationTasks.fetchMedications();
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
                  onTap: () => go(c, 's19', med),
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
      masthead: Masthead(kicker: 'THUỐC · UC-32', title: 'Đơn thuốc của tôi', trailing: '${_meds.length} đơn'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _tile(context, PhosphorIconsDuotone.scan, 'Chụp đơn thuốc', 'OCR · UC-37', filled: true, onTap: () async {
                  // 🐴 ponytail: native camera, no fake S20 screen
                  final picker = ImagePicker();
                  final picked = await picker.pickImage(source: ImageSource.camera);
                  if (picked != null && context.mounted) go(context, 's21', File(picked.path));
                }),
                const SizedBox(width: 12),
                _tile(context, PhosphorIconsDuotone.plusCircle, 'Thêm thủ công', 'NHẬP TAY', filled: false, onTap: () => go(context, 's19')),
              ],
            ),
          ),
          const SectionLabel('ĐANG DÙNG'),
          if (_loading)
            const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()))
          else if (_meds.isEmpty)
            Padding(padding: const EdgeInsets.symmetric(vertical: 20), child: Text('Chưa có đơn thuốc nào.', style: serif(14, color: T.n600)))
          else
            for (final med in _meds) _rx(context, med, () => go(context, 's19', med)),
          const SectionLabel('CÔNG CỤ'),
          // ponytail: mở trực tiếp S25 để phát chuông và hiển thị màn hình báo thức
          HairlineRow(leading: PhosphorIcon(PhosphorIconsDuotone.bellRinging, size: 22, color: T.green), title: 'Thử chuông báo thức', subtitle: 'Phát thử chuông báo thức offline · UC-38', chevron: true, onTap: () {
            go(context, 's25', {'drug_name': 'Paracetamol 500mg', 'time': 'Ngay bây giờ', 'dose_info': '1 viên · Sau ăn'});
          }),
          HairlineRow(leading: PhosphorIcon(PhosphorIconsDuotone.listChecks, size: 22, color: T.green), title: 'Tương tác đa thuốc', chevron: true, onTap: () => go(context, 's24')),
          HairlineRow(leading: PhosphorIcon(PhosphorIconsDuotone.clockCounterClockwise, size: 22, color: T.green), title: 'Nhật ký uống thuốc', subtitle: 'Liều đã uống / bỏ lỡ · UC-36', chevron: true, onTap: () => go(context, 's49')),
          HairlineRow(leading: PhosphorIcon(PhosphorIconsDuotone.bellRinging, size: 22, color: T.green), title: 'Nhắc mua thêm thuốc', chevron: true, onTap: () => go(context, 's26')),
          HairlineRow(leading: PhosphorIcon(PhosphorIconsDuotone.magnifyingGlass, size: 22, color: T.green), title: 'Tra cứu dược thư', chevron: true, onTap: () => go(context, 's36')),
        ],
      ),
    );
  }
}

// 19 · Thêm thuốc thủ công.
class S19 extends StatefulWidget {
  const S19({super.key});
  @override
  State<S19> createState() => _S19State();
}

class _S19State extends State<S19> {
  int doses = 2;
  bool remindBefore = true;
  bool offlineAlarm = true;
  bool _saving = false;
  bool _initialized = false;
  final _nameCtrl = TextEditingController();
  final _formCtrl = TextEditingController(text: 'Viên nén');
  final _dosageCtrl = TextEditingController(text: '1 viên');
  final _daysCtrl = TextEditingController(text: '30');
  final _mealCtrl = TextEditingController(text: 'Sau ăn');
  List<String> _alarmTimes = ['07:00', '19:00'];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      final arg = ModalRoute.of(context)?.settings.arguments;
      if (arg is Map<String, dynamic>) {
        // Editing existing medication
        _nameCtrl.text = arg['name']?.toString() ?? '';
        _formCtrl.text = arg['form']?.toString() ?? 'Viên nén';
        _dosageCtrl.text = arg['dosage_per_time']?.toString() ?? '1 viên';
        doses = int.tryParse(arg['doses_per_day']?.toString() ?? '2') ?? 2;
        _daysCtrl.text = '${arg['duration_days'] ?? 30}';
        _mealCtrl.text = arg['meal_timing']?.toString() ?? 'Sau ăn';
        offlineAlarm = arg['offline_alarm'] as bool? ?? true;
        if (arg['alarm_times'] != null && arg['alarm_times'] is List && (arg['alarm_times'] as List).isNotEmpty) {
          _alarmTimes = List<String>.from(arg['alarm_times']);
        }
      }
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _formCtrl.dispose();
    _dosageCtrl.dispose();
    _daysCtrl.dispose();
    _mealCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      toast('Vui lòng nhập tên thuốc');
      return;
    }
    setState(() => _saving = true);
    try {
      final arg = ModalRoute.of(context)?.settings.arguments;
      final edit = arg is Map<String, dynamic>;
      final id = edit ? arg['id'] : null;

      if (edit) {
        await MedicationTasks.updateMedication(
          id: id,
          name: name,
          form: _formCtrl.text.trim(),
          dosagePerTime: _dosageCtrl.text.trim(),
          dosesPerDay: doses,
          alarmTimes: _alarmTimes,
          durationDays: int.tryParse(_daysCtrl.text.trim()) ?? 30,
          mealTiming: _mealCtrl.text.trim(),
          remindBefore: remindBefore,
          offlineAlarm: offlineAlarm,
        );
      } else {
        await MedicationTasks.saveMedication(
          name: name,
          form: _formCtrl.text.trim(),
          dosagePerTime: _dosageCtrl.text.trim(),
          dosesPerDay: doses,
          alarmTimes: _alarmTimes,
          durationDays: int.tryParse(_daysCtrl.text.trim()) ?? 30,
          mealTiming: _mealCtrl.text.trim(),
          remindBefore: remindBefore,
          offlineAlarm: offlineAlarm,
        );
      }
      if (mounted) {
        toast('Đã lưu lịch nhắc thuốc');
        go(context, 's18');
      }
    } catch (e) {
      toast('Lỗi: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final edit = ModalRoute.of(context)?.settings.arguments is Map<String, dynamic>;
    Widget stepBtn(dynamic i, bool filled, VoidCallback onTap) => GestureDetector(
          onTap: onTap,
          child: Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: filled ? T.green : null,
              border: Border.all(color: filled ? T.green : T.ink, width: 1),
              borderRadius: BorderRadius.circular(2),
            ),
            child: PhosphorIcon(i, size: 18, color: filled ? T.ground : T.ink),
          ),
        );
    return Screen(
      masthead: Masthead(
          kicker: edit ? 'SỬA LỊCH · UC-34' : 'NHẬP TAY · UC-33',
          title: edit ? 'Sửa lịch nhắc' : 'Thêm thuốc',
          back: true,
          onBack: () => go(context, 's18')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          UnderlineField('Tên thuốc', '',
              focused: true, controller: _nameCtrl,
              suffix: PhosphorIcon(PhosphorIconsDuotone.magnifyingGlass, size: 18, color: T.n500)),
          const SizedBox(height: 20),
          Row(children: [
            Expanded(child: UnderlineField('Dạng', '', controller: _formCtrl)),
            const SizedBox(width: 16),
            Expanded(child: UnderlineField('Liều mỗi lần', '', controller: _dosageCtrl)),
          ]),
          const SectionLabel('SỐ LẦN / NGÀY'),
          Row(children: [
            stepBtn(PhosphorIconsDuotone.minus, false, () => setState(() => doses = doses > 1 ? doses - 1 : 1)),
            SizedBox(width: 56, child: Center(child: Text('$doses', style: serif(24, weight: FontWeight.w600)))),
            stepBtn(PhosphorIconsDuotone.plus, true, () => setState(() => doses++)),
          ]),
          const SectionLabel('GIỜ NHẮC'),
          Wrap(spacing: 10, runSpacing: 10, children: [
            for (var i = 0; i < _alarmTimes.length; i++)
              GestureDetector(
                onLongPress: () => setState(() => _alarmTimes.removeAt(i)),
                child: Chip2(_alarmTimes[i], selected: true),
              ),
            GestureDetector(
              onTap: () async {
                final t = await showTimePicker(context: context, initialTime: TimeOfDay.now());
                if (t != null) setState(() => _alarmTimes.add('${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}'));
              },
              child: Chip2('+ giờ', dashed: true),
            ),
          ]),
          const SizedBox(height: 20),
          Row(children: [
            Expanded(child: UnderlineField('Số ngày', '', controller: _daysCtrl, keyboardType: TextInputType.number)),
            const SizedBox(width: 16),
            Expanded(child: UnderlineField('Bữa', '', controller: _mealCtrl)),
          ]),
          const SizedBox(height: 22),
          GestureDetector(
            onTap: () => setState(() => remindBefore = !remindBefore),
            child: ToggleRow(title: 'Nhắc trước 10 phút', value: remindBefore),
          ),
          GestureDetector(
            onTap: () => setState(() => offlineAlarm = !offlineAlarm),
            child: ToggleRow(title: 'Báo thức chạy offline', rationale: 'Vẫn kêu khi không có mạng.', value: offlineAlarm),
          ),
          // ponytail: mở trực tiếp màn hình S25, S25 tự quản lý chuông looping và dừng chuông
          SecondaryButton('Thử chuông báo thức ngay', border: T.green, text: T.green, onTap: () {
            final testName = _nameCtrl.text.trim().isNotEmpty ? _nameCtrl.text.trim() : 'Thuốc mẫu';
            final now = DateTime.now();
            go(context, 's25', {
              'drug_name': testName,
              'time': '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}',
              'dose_info': '${_dosageCtrl.text.trim()} · ${_mealCtrl.text.trim()}',
            });
          }),
          const SizedBox(height: 10),
          SecondaryButton('Thử báo thức sau 5 giây (khoá máy để test)', border: T.ink, text: T.ink, onTap: () async {
            final testName = _nameCtrl.text.trim().isNotEmpty ? _nameCtrl.text.trim() : 'Thuốc mẫu';
            await MedicationTasks.scheduleTestAlarm(testName, delaySeconds: 5);
            toast('Đã hẹn chuông sau 5 giây! Hãy bấm nút nguồn khoá máy ngay.');
          }),
          const SizedBox(height: 16),
          _saving
              ? const Center(child: CircularProgressIndicator())
              : PrimaryButton(edit ? 'Lưu thay đổi' : 'Lưu lịch nhắc', onTap: _save),
          if (edit) ...[
            const SizedBox(height: 10),
            SecondaryButton('Xoá lịch nhắc này', border: T.red, text: T.red, onTap: () async {
              final confirm = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: Text('Xác nhận xoá', style: serif(18, weight: FontWeight.w600)),
                  content: Text('Bạn có chắc chắn muốn xoá lịch nhắc thuốc này không?', style: serif(14)),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Huỷ')),
                    TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text('Xoá', style: TextStyle(color: T.red))),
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
                    toast('Đã xoá lịch nhắc thành công');
                    go(context, 's18');
                  }
                }
              } catch (e) {
                toast('Lỗi khi xoá: $e');
              }
            }),
            const SizedBox(height: 10),
            Text('Xoá lịch nhắc không xoá nhật ký liều đã ghi trước đó (UC-35).',
                style: serif(11.5, color: T.n600, height: 1.45)),
          ],
        ],
      ),
    );
  }
}

// 🐴 Ponytail: Xoá S20 (màn hình giả lập khung camera) vì YAGNI. Dùng thẳng native ImagePicker là đủ.


// 21 · AI đang xử lý (OCR pipeline).
class S21 extends StatefulWidget {
  const S21({super.key});
  @override
  State<S21> createState() => _S21State();
}

class _S21State extends State<S21> {
  int step1 = 1;
  int step2 = 2;
  String? error;

  @override
  void initState() {
    super.initState();
    _processOcr();
  }

  Future<void> _processOcr() async {
    final file = ModalRoute.of(context)?.settings.arguments as File?;
    try {
      if (file == null) throw Exception('No image provided');
      setState(() { step1 = 1; step2 = 1; });
      
      final result = await OcrService().analyzePrescription(file);

      setState(() { step1 = 0; step2 = 0; });
      
      if (!mounted) return;
      goRoot(context, 's14'); // pop out of full screen stack
      go(context, 's18');
      go(context, 's22', result);
    } catch (e) {
      setState(() {
        step1 = 2;
        step2 = 2;
        error = e.toString();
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

    final file = ModalRoute.of(context)?.settings.arguments as File?;

    return Screen(
      masthead: Masthead(kicker: 'OCR · UC-37', title: 'AI đang xử lý', back: true, onBack: () => go(context, 's18')),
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
              Center(child: Container(height: 2, color: T.green)),
              Positioned(top: 10, left: 12, child: microLabel('ẢNH ĐÃ CHỤP', color: file != null ? T.ground : T.n600, size: 9.5)),
            ]),
          ),
          const SizedBox(height: 16),
          Stack(children: [
            Container(height: 3, color: T.n300),
            FractionallySizedBox(widthFactor: step2 == 0 ? 1.0 : (step1 == 0 ? 0.5 : 0.2), child: Container(height: 3, color: T.green)),
          ]),
          const SizedBox(height: 8),
          step('Nhận diện văn bản (Gemini)', '', step1),
          step('Tách dòng thuốc & Liều lượng', '', step2),
          step('Đối chiếu dược thư', '', 2),
          if (error != null) ...[
            const SizedBox(height: 16),
            Text(error!, style: serif(13, color: T.red)),
          ],
          const SizedBox(height: 12),
          Text('Ảnh gốc được giữ lại để đối chiếu khi cần.', style: serif(12, color: T.n600, height: 1.45)),
        ],
      ),
    );
  }
}

// 22 · Xác nhận kết quả OCR (OCR review).
class S22 extends StatelessWidget {
  const S22({super.key});
  @override
  Widget build(BuildContext context) {
    final result = ModalRoute.of(context)?.settings.arguments as OcrResult?;
    
    Widget drugWidget(OcrDrug d) {
      final low = d.isLowConfidence || d.confidence < 0.8;
      final confText = '${(d.confidence * 100).toInt()}%';
      final row = Container(
          padding: EdgeInsets.fromLTRB(low ? T.pageH : 0, 12, low ? T.pageH : 0, 12),
          decoration: BoxDecoration(
            color: low ? T.redTint : null,
            border: Border(bottom: BorderSide(color: low ? T.red : T.n300, width: 1)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Text(d.name, style: serif(15.5, weight: FontWeight.w600, color: low ? T.redDeep : T.ink)),
                      if (low) ...[const SizedBox(width: 6), PhosphorIcon(PhosphorIconsDuotone.pencilSimple, size: 15, color: T.red)],
                    ]),
                    const SizedBox(height: 3),
                    Text('${d.dosage} · ${d.instructions}', style: serif(12.5, color: low ? T.redDeep : T.n700)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Tag(confText, bg: low ? T.redTint2 : T.greenTint, fg: low ? T.redDeeper : T.green),
            ],
          ),
        );
      return low ? bleed(context, row) : row;
    }

    return Screen(
      masthead: Masthead(kicker: 'DUYỆT OCR · UC-37', title: 'Xác nhận kết quả', back: true, onBack: () => back(context), trailing: 'AI TRÍCH XUẤT'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (result == null)
            const Center(child: Text('Không có dữ liệu'))
          else
            for (final d in result.drugs) drugWidget(d),
            
          const InkRule(top: 16, bottom: 10),
          Text('Nguồn: ${result?.sourceInfo ?? ""}', style: serif(11.5, color: T.n600)),
          const SizedBox(height: 20),
          PrimaryButton('Lưu & kiểm tra an toàn', onTap: () {
            toast('Đã lưu ${result?.drugs.length ?? 0} thuốc vào lịch.');
            back(context);
          }),
          const SizedBox(height: 6),
          Center(child: GestureDetector(onTap: () => go(context, 's19'), child: Text('Sửa thủ công từng dòng', style: serif(13, color: T.ink, decoration: TextDecoration.underline)))),
        ],
      ),
    );
  }
}
