// Group E — Đơn thuốc & OCR (screens 18–22).
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../features/rx/ocr_service.dart';
import '../../features/ai/medication_check.dart';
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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _checkBatteryOptimization(context);
    });
  }

  Future<void> _checkBatteryOptimization(BuildContext context) async {
    final canExact = await MedicationTasks.canScheduleExactAlarms();
    if (!canExact && context.mounted) {
      await MedicationTasks.requestExactAlarmPermission();
    }
    final ignored = await MedicationTasks.isBatteryOptimizationIgnored();
    if (!ignored && context.mounted) {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Tối ưu pin & Báo thức', style: serif(17, weight: FontWeight.w600)),
          content: Text(
            'Để chuông báo thức uống thuốc luôn reo chính xác ngay cả khi tắt ứng dụng hoặc màn hình khoá, vui lòng cho phép DrFamilyOi chạy ngầm không hạn chế pin.',
            style: serif(13.5, height: 1.4),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('Để sau', style: serif(13.5, color: T.n600)),
            ),
            TextButton(
              onPressed: () async {
                Navigator.pop(ctx);
                await MedicationTasks.openAutoLaunchSettings();
              },
              child: Text('Tự khởi chạy (OPPO)', style: serif(13.5, color: const Color(0xFF1976D2))),
            ),
            TextButton(
              onPressed: () async {
                Navigator.pop(ctx);
                await MedicationTasks.requestIgnoreBatteryOptimization();
              },
              child: Text('Cho phép ngay', style: serif(13.5, weight: FontWeight.w600, color: T.green)),
            ),
          ],
        ),
      );
    }
  }

  Future<void> _pickPrescriptionImage(BuildContext context) async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: T.ground,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(8))),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: PhosphorIcon(PhosphorIconsDuotone.camera, size: 24, color: T.green),
              title: Text('Chụp ảnh đơn thuốc', style: serif(15, weight: FontWeight.w600)),
              subtitle: Text('Sử dụng camera của thiết bị', style: serif(12, color: T.n600)),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
            ListTile(
              leading: PhosphorIcon(PhosphorIconsDuotone.image, size: 24, color: T.green),
              title: Text('Chọn từ thư viện ảnh', style: serif(15, weight: FontWeight.w600)),
              subtitle: Text('Tải ảnh đơn thuốc có sẵn trong máy', style: serif(12, color: T.n600)),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null) return;
    final picker = ImagePicker();
    final picked = await picker.pickImage(source: source);
    if (picked != null && context.mounted) {
      go(context, 's21', File(picked.path));
    }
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
                _tile(context, PhosphorIconsDuotone.scan, 'Chụp đơn thuốc', 'OCR · UC-37', filled: true, onTap: () => _pickPrescriptionImage(context)),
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
            final firstMed = _meds.isNotEmpty ? _meds.first : null;
            go(context, 's25', {
              'drug_name': firstMed?['name'] ?? 'Paracetamol 500mg',
              'time': 'Ngay bây giờ',
              'dose_info': '${firstMed?['dosage_per_time'] ?? '1 viên'} · ${firstMed?['meal_timing'] ?? 'Sau ăn'}',
              'plan_id': firstMed?['id'] ?? '',
              'stock_quantity': firstMed?['stock_quantity'] ?? 10,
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
  final _doseCtrl = TextEditingController(text: '1');
  String _selectedForm = 'Viên nén';
  String _selectedMeal = 'Sau ăn';
  int _selectedDuration = 30;
  List<String> _alarmTimes = ['08:00', '20:00'];

  static const _formOptions = ['Viên nén', 'Viên nang', 'Gói bột', 'Siro / Dung dịch', 'Thuốc tiêm', 'Thuốc bôi / nhỏ giọt'];
  static const _mealOptions = ['Sau ăn', 'Trước ăn', 'Trong khi ăn', 'Trước khi ngủ', 'Không phụ thuộc bữa ăn'];
  static const int _minDosesPerDay = 1;
  static const int _maxDosesPerDay = 6;
  final _durationCtrl = TextEditingController(text: '30');

  void _syncDefaultTimes(int count) {
    final clamped = count.clamp(_minDosesPerDay, 10);
    setState(() {
      doses = clamped;
      int offsetMinutes = 0;
      if (_selectedMeal == 'Trước ăn') offsetMinutes = -30;
      else if (_selectedMeal == 'Trong khi ăn') offsetMinutes = -15;

      String shift(String timeStr) {
        final parts = timeStr.split(':');
        var h = int.parse(parts[0]);
        var m = int.parse(parts[1]) + offsetMinutes;
        if (m < 0) { m += 60; h -= 1; } 
        else if (m >= 60) { m -= 60; h += 1; }
        return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
      }

      var times = switch (clamped) {
        1 => [shift('07:30')],
        2 => [shift('07:30'), shift('19:00')],
        3 => [shift('07:30'), shift('12:00'), shift('19:00')],
        4 => [shift('07:30'), shift('12:00'), shift('15:30'), shift('19:00')],
        5 => [shift('07:30'), shift('12:00'), shift('15:30'), shift('19:00'), shift('23:00')],
        6 => [shift('06:00'), shift('09:00'), shift('12:00'), shift('15:00'), shift('19:00'), shift('23:00')],
        _ => List.generate(clamped, (i) => '${(6 + i).toString().padLeft(2, '0')}:00'),
      };

      if (_selectedMeal == 'Trước khi ngủ') {
        if (clamped == 1) times = ['22:00'];
        else times[times.length - 1] = '22:00';
      }
      
      _alarmTimes = times;
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      final arg = ModalRoute.of(context)?.settings.arguments;
      if (arg is Map<String, dynamic>) {
        _nameCtrl.text = arg['name']?.toString() ?? '';
        _selectedForm = arg['form']?.toString() ?? 'Viên nén';
        final dPerTime = arg['dosage_per_time']?.toString() ?? '1';
        _doseCtrl.text = RegExp(r'\d+').firstMatch(dPerTime)?.group(0) ?? '1';
        final parsedDoses = int.tryParse(arg['doses_per_day']?.toString() ?? '2') ?? 2;
        doses = parsedDoses.clamp(_minDosesPerDay, 10);
        _selectedDuration = arg['duration_days'] is int ? arg['duration_days'] : int.tryParse(arg['duration_days']?.toString() ?? '30') ?? 30;
        _durationCtrl.text = _selectedDuration.toString();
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
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _doseCtrl.dispose();
    _durationCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      toast('Vui lòng nhập tên thuốc');
      return;
    }
    final count = int.tryParse(_doseCtrl.text.trim()) ?? 1;
    if (count <= 0 || count > 20) {
      toast('Liều mỗi lần không hợp lệ (1 - 20)');
      return;
    }
    if (_alarmTimes.isEmpty) {
      toast('Vui lòng chọn ít nhất 1 giờ nhắc');
      return;
    }
    if (doses < _minDosesPerDay || doses > 10 || _alarmTimes.length > 10) {
      toast('Tối đa 10 lần uống/ngày để đảm bảo an toàn y tế');
      return;
    }
    
    _selectedDuration = int.tryParse(_durationCtrl.text.trim()) ?? 30;
    if (_selectedDuration <= 0) _selectedDuration = 30;

    setState(() => _saving = true);
    try {
      final arg = ModalRoute.of(context)?.settings.arguments;
      // S30 mở S19 với lịch trợ lý soạn sẵn: có map nhưng chưa có id = vẫn là thêm mới.
      final edit = arg is Map<String, dynamic> && arg['id'] != null;
      final id = edit ? arg['id'] : null;
      final dosageText = '$count viên';
      // DFOI-42 / DFOI-60: dị ứng, bệnh nền, tương tác trước khi lưu; có xung đột thì S23 hỏi.
      if (!await checkBeforeSaving(context, name)) return;
      if (!mounted) return;

      if (edit && id.isNotEmpty) {
        await MedicationTasks.updateMedication(
          id: id,
          name: name,
          form: _selectedForm,
          dosagePerTime: dosageText,
          dosesPerDay: doses,
          alarmTimes: _alarmTimes,
          durationDays: _selectedDuration,
          mealTiming: _selectedMeal,
          remindBefore: remindBefore,
          offlineAlarm: offlineAlarm,
        );
      } else {
        await MedicationTasks.saveMedication(
          name: name,
          form: _selectedForm,
          dosagePerTime: dosageText,
          dosesPerDay: doses,
          alarmTimes: _alarmTimes,
          durationDays: _selectedDuration,
          mealTiming: _selectedMeal,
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
    final route = ModalRoute.of(context)?.settings.arguments;
    final edit = route is Map<String, dynamic> && route['id'] != null;
    final parsedCount = int.tryParse(_doseCtrl.text.trim()) ?? 1;
    final isDangerousDose = parsedCount > 5;

    Widget numberGrid(int currentValue, Function(int) onChanged, {int max = 10, bool showMore = false}) {
      final rows = <Widget>[];
      final totalItems = showMore ? max + 1 : max;
      final columns = 5;
      
      for (int i = 0; i < totalItems; i += columns) {
        final rowChildren = <Widget>[];
        for (int j = 0; j < columns; j++) {
          final index = i + j;
          if (index < totalItems) {
            final isMoreBtn = showMore && index == totalItems - 1;
            final val = index + 1;
            final isSelected = !isMoreBtn ? (currentValue == val) : (currentValue > max);
            
            rowChildren.add(
              Expanded(
                child: GestureDetector(
                  onTap: () async {
                    if (isMoreBtn) {
                      final ctrl = TextEditingController(text: '$currentValue');
                      final res = await showDialog<int>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: Text('Nhập số lượng', style: serif(16, weight: FontWeight.w600)),
                          content: TextField(
                            controller: ctrl,
                            keyboardType: TextInputType.number,
                            autofocus: true,
                            decoration: const InputDecoration(border: UnderlineInputBorder()),
                          ),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Huỷ')),
                            TextButton(
                              onPressed: () => Navigator.pop(ctx, int.tryParse(ctrl.text.trim())), 
                              child: Text('Xong', style: TextStyle(color: T.green))
                            ),
                          ],
                        ),
                      );
                      if (res != null && res > 0) onChanged(res.clamp(1, 20));
                    } else {
                      onChanged(val);
                    }
                  },
                  child: Container(
                    height: 40,
                    margin: EdgeInsets.only(right: j < columns - 1 ? 6 : 0, bottom: 6),
                    decoration: BoxDecoration(
                      color: isSelected ? T.green : T.ground,
                      border: Border.all(color: isSelected ? T.green : T.n400),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Center(
                      child: Text(
                        isMoreBtn ? (currentValue > max ? '$currentValue' : '...') : '$val', 
                        style: serif(14, weight: FontWeight.w600, color: isSelected ? T.ground : T.ink)
                      )
                    ),
                  ),
                ),
              )
            );
          } else {
             rowChildren.add(Expanded(child: Container(margin: const EdgeInsets.only(right: 6))));
          }
        }
        rows.add(Row(children: rowChildren));
      }
      return Column(children: rows);
    }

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
          const SizedBox(height: 16),
          Text('DẠNG THUỐC', style: serif(11, weight: FontWeight.w600, color: T.n600)),
          DropdownButton<String>(
            value: _formOptions.contains(_selectedForm) ? _selectedForm : _formOptions.first,
            isExpanded: true,
            underline: Container(height: 1, color: T.n400),
            items: _formOptions.map((f) => DropdownMenuItem(value: f, child: Text(f, style: serif(14.5)))).toList(),
            onChanged: (v) => setState(() => _selectedForm = v!),
          ),
          const SizedBox(height: 16),
          const SectionLabel('LIỀU MỖI LẦN'),
          numberGrid(int.tryParse(_doseCtrl.text) ?? 1, (val) => setState(() => _doseCtrl.text = val.toString()), max: 9, showMore: true),
          if (isDangerousDose)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('Cảnh báo an toàn y tế: Liều lượng trên 5 mỗi lần là bất thường.',
                  style: serif(12, color: T.red, weight: FontWeight.w600)),
            ),
          const SizedBox(height: 16),
          const SectionLabel('SỐ LẦN / NGÀY'),
          numberGrid(doses, (val) => _syncDefaultTimes(val), max: 10, showMore: false),
          const SizedBox(height: 16),
          const SectionLabel('GIỜ NHẮC (BẤM SỬA / CHẠM × ĐỂ XOÁ)'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (var i = 0; i < _alarmTimes.length; i++)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: T.greenTint,
                  border: Border.all(color: T.green),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  GestureDetector(
                    onTap: () async {
                      final parts = _alarmTimes[i].split(':');
                      final cur = TimeOfDay(hour: int.tryParse(parts[0]) ?? 8, minute: parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0);
                      final t = await showTimePicker(context: context, initialTime: cur);
                      if (t != null) {
                        setState(() => _alarmTimes[i] = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}');
                      }
                    },
                    child: Text(_alarmTimes[i], style: serif(14, weight: FontWeight.w600, color: T.green)),
                  ),
                  const SizedBox(width: 6),
                  GestureDetector(
                    onTap: () {
                      if (_alarmTimes.length <= 1) {
                        toast('Cần ít nhất 1 giờ nhắc uống thuốc');
                        return;
                      }
                      setState(() {
                        _alarmTimes.removeAt(i);
                        doses = _alarmTimes.length;
                      });
                    },
                    child: PhosphorIcon(PhosphorIconsDuotone.x, size: 14, color: T.red),
                  ),
                ]),
              ),
            GestureDetector(
              onTap: () async {
                if (_alarmTimes.length >= 10) {
                  toast('Tối đa 10 lần uống mỗi ngày để đảm bảo an toàn y tế');
                  return;
                }
                final t = await showTimePicker(context: context, initialTime: TimeOfDay.now());
                if (t != null) {
                  final timeStr = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
                  if (_alarmTimes.contains(timeStr)) {
                    toast('Giờ nhắc $timeStr đã tồn tại');
                    return;
                  }
                  setState(() {
                    _alarmTimes.add(timeStr);
                    _alarmTimes.sort();
                    doses = _alarmTimes.length;
                  });
                }
              },
              child: Chip2('+ Thêm giờ', dashed: true),
            ),
          ]),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('SỐ NGÀY UỐNG', style: serif(11, weight: FontWeight.w600, color: T.n600)),
                TextFormField(
                  controller: _durationCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(border: UnderlineInputBorder()),
                  onChanged: (_) => setState(() {}),
                ),
              ]),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('LƯU Ý THỜI ĐIỂM DÙNG THUỐC', style: serif(11, weight: FontWeight.w600, color: T.n600)),
                DropdownButton<String>(
                  value: _mealOptions.contains(_selectedMeal) ? _selectedMeal : _mealOptions.first,
                  isExpanded: true,
                  underline: Container(height: 1, color: T.n400),
                  items: _mealOptions.map((m) => DropdownMenuItem(value: m, child: Text(m, style: serif(14.5)))).toList(),
                  onChanged: (v) {
                    setState(() {
                      _selectedMeal = v!;
                      _syncDefaultTimes(doses);
                    });
                  },
                ),
              ]),
            ),
          ]),
          const SizedBox(height: 20),
          GestureDetector(
            onTap: () => setState(() => remindBefore = !remindBefore),
            child: ToggleRow(title: 'Nhắc trước 5 phút', value: remindBefore),
          ),
          GestureDetector(
            onTap: () => setState(() => offlineAlarm = !offlineAlarm),
            child: ToggleRow(title: 'Báo thức chạy offline', rationale: 'Vẫn kêu khi không có mạng.', value: offlineAlarm),
          ),
          SecondaryButton('Thử chuông báo thức ngay', border: T.green, text: T.green, onTap: () {
            final testName = _nameCtrl.text.trim().isNotEmpty ? _nameCtrl.text.trim() : 'Thuốc mẫu';
            final now = DateTime.now();
            final arg = ModalRoute.of(context)?.settings.arguments;
            final planId = arg is Map ? arg['id']?.toString() ?? '' : '';
            final stock = arg is Map ? (arg['stock_quantity'] as num?)?.toInt() ?? 10 : 10;
            final doseVal = _doseCtrl.text.trim().isNotEmpty ? _doseCtrl.text.trim() : '1';
            go(context, 's25', <String, dynamic>{
              'drug_name': testName,
              'time': '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}',
              'dose_info': '$doseVal viên · $_selectedMeal',
              'plan_id': planId,
              'stock_quantity': stock,
            });
          }),
          const SizedBox(height: 10),
          SecondaryButton('Thử báo thức sau 5 giây (khoá máy để test)', border: T.ink, text: T.ink, onTap: () async {
            final testName = _nameCtrl.text.trim().isNotEmpty ? _nameCtrl.text.trim() : 'Thuốc mẫu';
            final arg = ModalRoute.of(context)?.settings.arguments;
            final planId = arg is Map ? arg['id']?.toString() ?? '' : '';
            final stock = arg is Map ? (arg['stock_quantity'] as num?)?.toInt() ?? 10 : 10;
            await MedicationTasks.scheduleTestAlarm(testName, delaySeconds: 5, planId: planId, remainingStock: stock);
            toast('Đã hẹn chuông sau 5 giây! Hãy bấm nút nguồn khoá máy ngay.');
          }),
          const SizedBox(height: 10),
          SecondaryButton('Bật Tự khởi chạy khi đóng app (OPPO / ColorOS)', border: const Color(0xFF1976D2), text: const Color(0xFF1976D2), onTap: () async {
            await MedicationTasks.openAutoLaunchSettings();
            toast('Vui lòng bật "Tự khởi chạy" (Auto-launch) cho DrFamilyOi');
          }),
          const SizedBox(height: 16),
          _saving
              ? const Center(child: CircularProgressIndicator())
              : PrimaryButton(edit ? 'Lưu thay đổi' : 'Lưu lịch nhắc', onTap: _save),
          if (edit) ...[
            const SizedBox(height: 10),
            SecondaryButton('Xoá lịch nhắc này', border: T.red, text: T.red, onTap: () async {
              final arg = ModalRoute.of(context)?.settings.arguments;
              final id = arg is Map ? arg['id']?.toString() : null;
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
                if (id != null) {
                  await MedicationTasks.deleteMedication(id);
                  if (context.mounted) {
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
    // ModalRoute.of không gọi được trong initState: đợi frame đầu.
    WidgetsBinding.instance.addPostFrameCallback((_) => _processOcr());
  }

  Future<void> _processOcr() async {
    final arg = ModalRoute.of(context)?.settings.arguments;
    final file = arg is File ? arg : null;
    if (file == null) return;
    try {
      setState(() { step1 = 1; step2 = 1; });
      
      final result = await OcrService().analyzePrescription(file);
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

    final arg = ModalRoute.of(context)?.settings.arguments;
    final file = arg is File ? arg : null;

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
class S22 extends StatefulWidget {
  const S22({super.key});
  @override
  State<S22> createState() => _S22State();
}

class _S22State extends State<S22> {
  List<OcrDrug> _drugs = [];
  String _sourceInfo = '';
  bool _initialized = false;
  bool _saving = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      final result = ModalRoute.of(context)?.settings.arguments as OcrResult?;
      if (result != null) {
        _drugs = List<OcrDrug>.from(result.drugs);
        _sourceInfo = result.sourceInfo;
      }
    }
  }

  Future<void> _editDrug(int index) async {
    final d = _drugs[index];
    final nameCtrl = TextEditingController(text: d.name);
    final doseCtrl = TextEditingController(text: d.dosage);
    final instCtrl = TextEditingController(text: d.instructions);

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Sửa thông tin thuốc', style: serif(17, weight: FontWeight.w600)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Tên thuốc', border: UnderlineInputBorder()),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: doseCtrl,
                decoration: const InputDecoration(labelText: 'Liều mỗi lần (VD: 1 viên, 500mg)', border: UnderlineInputBorder()),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: instCtrl,
                decoration: const InputDecoration(labelText: 'Hướng dẫn / Cách uống', border: UnderlineInputBorder()),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Huỷ'),
          ),
          TextButton(
            onPressed: () {
              if (nameCtrl.text.trim().isEmpty) {
                toast('Tên thuốc không được để trống');
                return;
              }
              Navigator.pop(ctx, true);
            },
            child: Text('Lưu', style: TextStyle(color: T.green, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (saved == true && mounted) {
      setState(() {
        _drugs[index] = d.copyWith(
          name: nameCtrl.text.trim(),
          dosage: doseCtrl.text.trim().isNotEmpty ? doseCtrl.text.trim() : '1 viên',
          instructions: instCtrl.text.trim().isNotEmpty ? instCtrl.text.trim() : 'Sau ăn',
          confidence: 1.0,
          isLowConfidence: false,
        );
      });
      toast('Đã cập nhật dòng thuốc');
    }
  }

  void _addNewDrug() {
    setState(() {
      _drugs.add(OcrDrug(
        name: 'Thuốc mới',
        dosage: '1 viên',
        instructions: 'Sau ăn',
        confidence: 1.0,
        isLowConfidence: false,
      ));
    });
    _editDrug(_drugs.length - 1);
  }

  void _removeDrug(int index) {
    setState(() {
      _drugs.removeAt(index);
    });
    toast('Đã xoá thuốc khỏi danh sách');
  }

  Widget _drugWidget(int index) {
    final d = _drugs[index];
    final low = d.isLowConfidence || d.confidence < 0.8;
    final confPercent = (d.confidence * 100).toInt();
    final confText = '$confPercent%';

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
            child: InkWell(
              onTap: () => _editDrug(index),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Expanded(
                      child: Text(
                        d.name,
                        style: serif(15.5, weight: FontWeight.w600, color: low ? T.redDeep : T.ink),
                      ),
                    ),
                    const SizedBox(width: 6),
                    PhosphorIcon(
                      PhosphorIconsDuotone.pencilSimple,
                      size: 16,
                      color: low ? T.red : T.green,
                    ),
                  ]),
                  const SizedBox(height: 4),
                  Text(
                    '${d.dosage} · ${d.instructions}',
                    style: serif(12.5, color: low ? T.redDeep : T.n700),
                  ),
                  if (low) ...[
                    const SizedBox(height: 4),
                    Text(
                      '⚠️ Cần kiểm tra lại: độ tin cậy trích xuất < 80%',
                      style: serif(11, color: T.red, italic: true),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Tag(confText, bg: low ? T.redTint2 : T.greenTint, fg: low ? T.redDeeper : T.green),
              const SizedBox(height: 10),
              GestureDetector(
                onTap: () => _removeDrug(index),
                child: PhosphorIcon(PhosphorIconsDuotone.trash, size: 16, color: T.n500),
              ),
            ],
          ),
        ],
      ),
    );
    return low ? bleed(context, row) : row;
  }

  @override
  Widget build(BuildContext context) {
    return Screen(
      masthead: Masthead(
        kicker: 'DUYỆT OCR · UC-37',
        title: 'Xác nhận kết quả',
        back: true,
        onBack: () => back(context),
        trailing: '${_drugs.length} THUỐC',
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_drugs.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: Text('Không có dữ liệu thuốc nào được trích xuất.', style: serif(14, color: T.n600)),
              ),
            )
          else
            for (var i = 0; i < _drugs.length; i++) _drugWidget(i),

          const SizedBox(height: 12),
          GhostButton('+ Thêm thuốc vào đơn', onTap: _addNewDrug),
          const InkRule(top: 14, bottom: 10),
          Text(
            'Nguồn: ${_sourceInfo.isNotEmpty ? _sourceInfo : "ML Kit On-device"} · Bấm vào từng dòng để chỉnh sửa',
            style: serif(11.5, color: T.n600),
          ),
          const SizedBox(height: 20),
          _saving
              ? const Center(child: CircularProgressIndicator())
              : PrimaryButton('Lưu & kiểm tra an toàn', onTap: () async {
                  if (_drugs.isEmpty) {
                    toast('Không có dữ liệu thuốc để lưu.');
                    return;
                  }
                  setState(() => _saving = true);
                  try {
                    for (final d in _drugs) {
                      await MedicationTasks.saveMedication(
                        name: d.name,
                        form: 'Viên nén',
                        dosagePerTime: d.dosage.isNotEmpty && d.dosage != 'Xem ảnh' ? d.dosage : '1 viên',
                        dosesPerDay: 2,
                        alarmTimes: const ['08:00', '20:00'],
                        durationDays: 7,
                        mealTiming: d.instructions.isNotEmpty ? d.instructions : 'Sau ăn',
                        remindBefore: true,
                        offlineAlarm: true,
                      );
                    }
                    toast('Đã lưu ${_drugs.length} thuốc vào lịch & báo thức.');
                    if (context.mounted) {
                      goRoot(context, 's14');
                      go(context, 's18');
                    }
                  } catch (e) {
                    toast('Lỗi khi lưu đơn: $e', error: true);
                  } finally {
                    if (mounted) setState(() => _saving = false);
                  }
                }),
          const SizedBox(height: 10),
        ],
      ),
    );
  }
}
