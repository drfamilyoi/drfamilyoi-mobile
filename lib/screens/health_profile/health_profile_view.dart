import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/auth/auth_service.dart' show supabaseReady;
import '../../prototype/design.dart' show toast;
import '../health_report/health_report_export_screen.dart';
import 'bloc/health_record_controller.dart';
import 'health_record.dart';
import 'health_record_repository.dart';

const _paper = Color(0xFFF7F3EA);
const _ink = Color(0xFF22211F);
const _green = Color(0xFF1A391A);
const _line = Color(0xFFD7D3CD);
const _muted = Color(0xFF6B6862);
const _red = Color(0xFF9C110D);
const _redTint = Color(0xFFFDE5E3);
const _amber = Color(0xFF9A6700);
const _orange = Color(0xFFB45309);
const _obesityOne = Color(0xFFC2410C);
const _obesityTwo = Color(0xFFB91C1C);
const _obesityThree = Color(0xFF7F1D1D);
const _bloodTypes = <String>['A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-'];

class HealthProfileView extends StatefulWidget {
  final HealthRecordRepository? repository;

  const HealthProfileView({super.key, this.repository});

  @override
  State<HealthProfileView> createState() => _HealthProfileViewState();
}

class _HealthProfileViewState extends State<HealthProfileView> {
  late final HealthRecordController controller;

  @override
  void initState() {
    super.initState();
    controller = HealthRecordController(widget.repository ?? _appRepository())
      ..addListener(_refresh)
      ..load();
  }

  @override
  void dispose() {
    controller
      ..removeListener(_refresh)
      ..dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _paper,
      appBar: AppBar(
        backgroundColor: _paper,
        foregroundColor: _ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: Navigator.of(context).canPop()
            ? IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: () => Navigator.of(context).pop(),
              )
            : null,
        titleSpacing: Navigator.of(context).canPop() ? 0 : 20,
        title: const Text(
          'Hồ sơ sức khỏe',
          style: TextStyle(
            color: _ink,
            fontSize: 23,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      body: _body(),
    );
  }

  Widget _body() {
    if (controller.loading) {
      return const Center(child: CircularProgressIndicator(color: _green));
    }
    if (controller.error != null && controller.record.id == null) {
      return _ErrorState(message: controller.error!, onRetry: controller.load);
    }

    final record = controller.record;
    return Stack(
      children: [
        RefreshIndicator(
          color: _green,
          onRefresh: controller.load,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 36),
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const _SectionLabel('CHỈ SỐ CƠ BẢN'),
                  TextButton.icon(
                    key: const Key('edit-vitals'),
                    onPressed: controller.saving ? null : _editVitals,
                    icon: const Icon(Icons.edit_outlined, size: 17),
                    label: const Text('Chỉnh sửa'),
                    style: TextButton.styleFrom(foregroundColor: _green),
                  ),
                ],
              ),
              _VitalsGrid(record: record),
              const SizedBox(height: 26),
              _EntrySection(
                title: 'TIỀN SỬ DỊ ỨNG',
                emptyText: 'Chưa có ghi nhận dị ứng.',
                entries: record.allergies,
                allergy: true,
                onEdit: (index) => _editEntry(allergy: true, index: index),
                onDelete: (index) => _deleteEntry(allergy: true, index: index),
              ),
              const SizedBox(height: 26),
              _EntrySection(
                title: 'BỆNH MÃN TÍNH',
                emptyText: 'Chưa có ghi nhận bệnh mãn tính.',
                entries: record.chronicConditions,
                allergy: false,
                onEdit: (index) => _editEntry(allergy: false, index: index),
                onDelete: (index) => _deleteEntry(allergy: false, index: index),
              ),
              const SizedBox(height: 28),
              if (controller.error != null) ...[
                const SizedBox(height: 16),
                Text(
                  controller.error!,
                  key: const Key('save-error'),
                  style: const TextStyle(color: _red, height: 1.4),
                ),
              ],
              const SizedBox(height: 22),
              FilledButton.icon(
                key: const Key('add-record'),
                onPressed: controller.saving ? null : () => _editEntry(),
                icon: const Icon(Icons.add),
                label: const Text('Thêm bản ghi sức khỏe'),
                style: FilledButton.styleFrom(
                  backgroundColor: _green,
                  foregroundColor: _paper,
                  minimumSize: const Size.fromHeight(52),
                  shape: const RoundedRectangleBorder(),
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                key: const Key('export-health-report'),
                onPressed: controller.saving
                    ? null
                    : () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => HealthReportExportScreen(
                            record: controller.record,
                          ),
                        ),
                      ),
                icon: const Icon(Icons.picture_as_pdf_outlined),
                label: const Text('Xuất báo cáo sức khỏe'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: _green,
                  minimumSize: const Size.fromHeight(52),
                  side: const BorderSide(color: _green),
                  shape: const RoundedRectangleBorder(),
                ),
              ),
            ],
          ),
        ),
        if (controller.saving)
          const Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: LinearProgressIndicator(color: _green),
          ),
      ],
    );
  }

  Future<void> _editVitals() async {
    final result = await showModalBottomSheet<_VitalsValue>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _paper,
      builder: (_) => _VitalsEditor(record: controller.record),
    );
    if (result == null) return;
    final saved = await controller.saveVitals(
      bloodType: result.bloodType,
      heightCm: result.heightCm,
      weightKg: result.weightKg,
    );
    if (saved && mounted) _showSaved();
  }

  Future<void> _editEntry({bool allergy = true, int? index}) async {
    final source = allergy
        ? controller.record.allergies
        : controller.record.chronicConditions;
    final result = await showModalBottomSheet<_EntryValue>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _paper,
      builder: (_) => _EntryEditor(
        initialAllergy: allergy,
        entry: index == null ? null : source[index],
        editing: index != null,
      ),
    );
    if (result == null) return;
    final saved = await controller.saveEntry(
      allergy: result.allergy,
      index: index,
      entry: result.entry,
    );
    if (saved && mounted) _showSaved();
  }

  Future<void> _deleteEntry({required bool allergy, required int index}) async {
    final entry = (allergy
        ? controller.record.allergies
        : controller.record.chronicConditions)[index];
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: _paper,
        title: const Text('Xóa bản ghi?'),
        content: Text('“${entry.name}” sẽ bị xóa khỏi hồ sơ sức khỏe.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            key: const Key('confirm-delete'),
            style: FilledButton.styleFrom(backgroundColor: _red),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final saved = await controller.removeEntry(allergy: allergy, index: index);
    if (saved && mounted) _showSaved();
  }

  void _showSaved() => toast('Đã cập nhật hồ sơ sức khỏe.');
}

HealthRecordRepository _appRepository() {
  if (!supabaseReady) return const _UnavailableHealthRecordRepository();
  return SupabaseHealthRecordRepository(Supabase.instance.client);
}

class _UnavailableHealthRecordRepository implements HealthRecordRepository {
  const _UnavailableHealthRecordRepository();

  @override
  Future<HealthRecord?> load() => Future.error(
    StateError(
      'Chưa cấu hình Supabase. Chạy ứng dụng với '
      '--dart-define-from-file=env.json.',
    ),
  );

  @override
  Future<HealthRecord> save(HealthRecord record) =>
      Future.error(StateError('Chưa cấu hình Supabase.'));
}

class _VitalsGrid extends StatelessWidget {
  final HealthRecord record;

  const _VitalsGrid({required this.record});

  @override
  Widget build(BuildContext context) {
    final bmiStatus = record.bmiStatus;
    final bmiColor = bmiStatus == null ? _ink : _bmiColor(bmiStatus);

    return Column(
      children: [
        Container(
          color: _line,
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: _Stat(
                      label: 'NHÓM MÁU',
                      value: record.bloodType ?? '—',
                      color: _green,
                    ),
                  ),
                  const SizedBox(width: 1),
                  Expanded(
                    child: _Stat(
                      label: 'CHIỀU CAO',
                      value: _number(record.heightCm),
                      unit: record.heightCm == null ? '' : 'cm',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 1),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: _Stat(
                        label: 'CÂN NẶNG',
                        value: _number(record.weightKg),
                        unit: record.weightKg == null ? '' : 'kg',
                      ),
                    ),
                    const SizedBox(width: 1),
                    Expanded(
                      child: _Stat(
                        label: 'BMI',
                        value: record.bmi?.toStringAsFixed(1) ?? '—',
                        color: bmiColor,
                        badge: bmiStatus?.label,
                        badgeColor: bmiColor,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _BmiRangeBar(bmi: record.bmi, status: bmiStatus, statusColor: bmiColor),
      ],
    );
  }

  static Color _bmiColor(BmiStatus status) => switch (status) {
    BmiStatus.underweight => _amber,
    BmiStatus.normal => _green,
    BmiStatus.overweight => _orange,
    BmiStatus.obesityClassI => _obesityOne,
    BmiStatus.obesityClassII => _obesityTwo,
    BmiStatus.obesityClassIII => _obesityThree,
  };

  static String _number(double? value) {
    if (value == null) return '—';
    return value == value.roundToDouble()
        ? value.toStringAsFixed(0)
        : value.toStringAsFixed(1);
  }
}

class _BmiRangeBar extends StatelessWidget {
  final double? bmi;
  final BmiStatus? status;
  final Color statusColor;

  const _BmiRangeBar({
    required this.bmi,
    required this.status,
    required this.statusColor,
  });

  @override
  Widget build(BuildContext context) {
    final value = bmi;
    final position = value == null ? null : _positionFor(value);
    final statusLabel = status?.label ?? 'Chưa có dữ liệu';

    return Semantics(
      key: const Key('bmi-range-bar'),
      label: value == null
          ? 'Chưa có dữ liệu BMI'
          : 'BMI ${value.toStringAsFixed(1)}, $statusLabel',
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        decoration: BoxDecoration(
          color: _paper,
          border: Border.all(color: _line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'MỨC BMI',
                    style: TextStyle(
                      color: _muted,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.2,
                    ),
                  ),
                ),
                Text(
                  value == null ? '—' : value.toStringAsFixed(1),
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 9),
            LayoutBuilder(
              builder: (context, constraints) {
                const labelWidth = 116.0;
                final markerCenter = position == null
                    ? constraints.maxWidth / 2
                    : constraints.maxWidth * position;
                final markerLeft = (markerCenter - 11).clamp(
                  0.0,
                  constraints.maxWidth - 22,
                );
                final labelLeft = (markerCenter - labelWidth / 2).clamp(
                  0.0,
                  constraints.maxWidth - labelWidth,
                );
                return SizedBox(
                  height: 55,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned(
                        left: 0,
                        right: 0,
                        top: 15,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: const Row(
                            children: [
                              _BmiRangeSegment(Color(0xFFB91C1C)),
                              _BmiRangeSegment(Color(0xFFEA580C)),
                              _BmiRangeSegment(Color(0xFFF2C94C)),
                              _BmiRangeSegment(Color(0xFF3F8F55), flex: 2),
                              _BmiRangeSegment(Color(0xFFF2C94C)),
                              _BmiRangeSegment(Color(0xFFEA580C)),
                              _BmiRangeSegment(Color(0xFFB91C1C)),
                            ],
                          ),
                        ),
                      ),
                      if (position != null)
                        Positioned(
                          key: const Key('bmi-range-marker'),
                          left: markerLeft,
                          top: 0,
                          child: const Icon(
                            Icons.arrow_drop_down,
                            size: 22,
                            color: _ink,
                          ),
                        ),
                      Positioned(
                        left: labelLeft,
                        top: 33,
                        width: labelWidth,
                        child: Text(
                          statusLabel,
                          key: const Key('bmi-range-status'),
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          style: TextStyle(
                            color: statusColor,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  static double _positionFor(double value) {
    if (value < 18.5) {
      return ((value.clamp(12, 18.5) - 12) / 6.5) * 0.375;
    }
    if (value < 25) {
      return 0.375 + ((value - 18.5) / 6.5) * 0.25;
    }
    if (value < 30) return 0.625 + ((value - 25) / 5) * 0.125;
    if (value < 35) return 0.75 + ((value - 30) / 5) * 0.083;
    if (value < 40) return 0.833 + ((value - 35) / 5) * 0.067;
    return 0.9 + ((value.clamp(40, 50) - 40) / 10) * 0.1;
  }
}

class _BmiRangeSegment extends StatelessWidget {
  final Color color;
  final int flex;

  const _BmiRangeSegment(this.color, {this.flex = 1});

  @override
  Widget build(BuildContext context) => Expanded(
    flex: flex,
    child: ColoredBox(color: color, child: const SizedBox(height: 11)),
  );
}

class _Stat extends StatelessWidget {
  final String label;
  final String value;
  final String unit;
  final Color color;
  final String? badge;
  final Color? badgeColor;

  const _Stat({
    required this.label,
    required this.value,
    this.unit = '',
    this.color = _ink,
    this.badge,
    this.badgeColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      color: _paper,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: _muted,
              fontSize: 9.5,
              letterSpacing: 1.25,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 7),
          RichText(
            text: TextSpan(
              children: [
                TextSpan(
                  text: value,
                  style: TextStyle(
                    color: color,
                    fontSize: 25,
                    height: 1.1,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                TextSpan(
                  text: unit.isEmpty ? '' : ' $unit',
                  style: const TextStyle(color: _muted, fontSize: 12),
                ),
              ],
            ),
          ),
          if (badge != null) ...[
            const SizedBox(height: 9),
            Semantics(
              label: 'Phân loại BMI người lớn: $badge',
              child: Container(
                key: const Key('bmi-status'),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: (badgeColor ?? color).withValues(alpha: 0.1),
                  border: Border.all(
                    color: (badgeColor ?? color).withValues(alpha: 0.32),
                  ),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: badgeColor ?? color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        badge!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: badgeColor ?? color,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _EntrySection extends StatelessWidget {
  final String title;
  final String emptyText;
  final List<MedicalEntry> entries;
  final bool allergy;
  final ValueChanged<int> onEdit;
  final ValueChanged<int> onDelete;

  const _EntrySection({
    required this.title,
    required this.emptyText,
    required this.entries,
    required this.allergy,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionLabel(
          '$title · ${entries.length}',
          color: allergy ? _red : _green,
        ),
        const SizedBox(height: 10),
        if (entries.isEmpty)
          Text(emptyText, style: const TextStyle(color: _muted, fontSize: 13))
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final item in entries.indexed)
                InputChip(
                  key: Key('${allergy ? 'allergy' : 'chronic'}-${item.$1}'),
                  label: Text(
                    item.$2.severity == null
                        ? item.$2.name
                        : '${item.$2.name} · ${item.$2.severity}',
                  ),
                  backgroundColor: allergy ? _redTint : const Color(0xFFE4ECE0),
                  side: BorderSide.none,
                  deleteIcon: const Icon(Icons.close, size: 17),
                  deleteIconColor: allergy ? _red : _green,
                  onPressed: () => onEdit(item.$1),
                  onDeleted: () => onDelete(item.$1),
                ),
            ],
          ),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String text;
  final Color color;

  const _SectionLabel(this.text, {this.color = _ink});

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        color: color,
        fontSize: 10.5,
        letterSpacing: 1.25,
        fontWeight: FontWeight.w700,
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  final String message;
  final Future<void> Function() onRetry;

  const _ErrorState({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.health_and_safety_outlined,
              size: 44,
              color: _green,
            ),
            const SizedBox(height: 14),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            OutlinedButton(
              key: const Key('retry-load'),
              onPressed: onRetry,
              child: const Text('Thử lại'),
            ),
          ],
        ),
      ),
    );
  }
}

class _VitalsValue {
  final String? bloodType;
  final double? heightCm;
  final double? weightKg;

  const _VitalsValue({this.bloodType, this.heightCm, this.weightKg});
}

class _VitalsEditor extends StatefulWidget {
  final HealthRecord record;

  const _VitalsEditor({required this.record});

  @override
  State<_VitalsEditor> createState() => _VitalsEditorState();
}

class _VitalsEditorState extends State<_VitalsEditor> {
  final formKey = GlobalKey<FormState>();
  late String bloodType;
  late final TextEditingController height;
  late final TextEditingController weight;

  @override
  void initState() {
    super.initState();
    final initialBloodType = widget.record.bloodType?.trim().toUpperCase();
    bloodType = _bloodTypes.contains(initialBloodType) ? initialBloodType! : '';
    height = TextEditingController(text: _initial(widget.record.heightCm));
    weight = TextEditingController(text: _initial(widget.record.weightKg));
  }

  @override
  void dispose() {
    height.dispose();
    weight.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          22,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Chỉnh sửa chỉ số',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 20),
              DropdownButtonFormField<String>(
                key: const Key('blood-type-field'),
                initialValue: bloodType,
                decoration: const InputDecoration(labelText: 'Nhóm máu'),
                isExpanded: true,
                items: [
                  const DropdownMenuItem(
                    value: '',
                    child: Text('Chưa xác định'),
                  ),
                  for (final type in _bloodTypes)
                    DropdownMenuItem(value: type, child: Text(type)),
                ],
                onChanged: (value) => setState(() => bloodType = value ?? ''),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _numberField(height, 'Chiều cao (cm)', 30, 300),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _numberField(weight, 'Cân nặng (kg)', 1, 500),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              FilledButton(
                key: const Key('save-vitals'),
                onPressed: () {
                  if (!formKey.currentState!.validate()) return;
                  Navigator.pop(
                    context,
                    _VitalsValue(
                      bloodType: _nullable(bloodType),
                      heightCm: _parseNumber(height.text),
                      weightKg: _parseNumber(weight.text),
                    ),
                  );
                },
                style: FilledButton.styleFrom(
                  backgroundColor: _green,
                  minimumSize: const Size.fromHeight(50),
                ),
                child: const Text('Lưu chỉ số'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _numberField(
    TextEditingController controller,
    String label,
    double min,
    double max,
  ) {
    return TextFormField(
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
      decoration: InputDecoration(labelText: label),
      validator: (value) {
        final text = value?.trim().replaceAll(',', '.') ?? '';
        if (text.isEmpty) return null;
        final number = double.tryParse(text);
        if (number == null || number < min || number > max) {
          return 'Từ ${min.toInt()} đến ${max.toInt()}.';
        }
        return null;
      },
    );
  }

  static String _initial(double? value) {
    if (value == null) return '';
    return value == value.roundToDouble()
        ? value.toStringAsFixed(0)
        : value.toString();
  }

  static String? _nullable(String value) {
    final text = value.trim();
    return text.isEmpty ? null : text;
  }

  static double? _parseNumber(String value) {
    return double.tryParse(value.trim().replaceAll(',', '.'));
  }
}

class _EntryValue {
  final bool allergy;
  final MedicalEntry entry;

  const _EntryValue({required this.allergy, required this.entry});
}

class _EntryEditor extends StatefulWidget {
  final bool initialAllergy;
  final MedicalEntry? entry;
  final bool editing;

  const _EntryEditor({
    required this.initialAllergy,
    required this.entry,
    required this.editing,
  });

  @override
  State<_EntryEditor> createState() => _EntryEditorState();
}

class _EntryEditorState extends State<_EntryEditor> {
  final formKey = GlobalKey<FormState>();
  late bool allergy;
  late String severity;
  late final TextEditingController name;

  @override
  void initState() {
    super.initState();
    allergy = widget.initialAllergy;
    severity = widget.entry?.severity ?? 'Cao';
    name = TextEditingController(text: widget.entry?.name ?? '');
  }

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          22,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.editing ? 'Chỉnh sửa bản ghi' : 'Thêm bản ghi',
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 18),
              if (!widget.editing)
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: true, label: Text('Dị ứng')),
                    ButtonSegment(value: false, label: Text('Bệnh mãn tính')),
                  ],
                  selected: {allergy},
                  onSelectionChanged: (value) =>
                      setState(() => allergy = value.first),
                  style: SegmentedButton.styleFrom(
                    selectedBackgroundColor: _green,
                    selectedForegroundColor: _paper,
                  ),
                ),
              const SizedBox(height: 18),
              TextFormField(
                key: const Key('entry-name-field'),
                controller: name,
                autofocus: !widget.editing,
                decoration: InputDecoration(
                  labelText: allergy ? 'Hoạt chất / tác nhân' : 'Bệnh mãn tính',
                ),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Vui lòng nhập tên bản ghi.'
                    : null,
              ),
              if (allergy) ...[
                const SizedBox(height: 18),
                const _SectionLabel('MỨC ĐỘ', color: _red),
                RadioGroup<String>(
                  groupValue: severity,
                  onChanged: (next) => setState(() => severity = next!),
                  child: Column(
                    children: [
                      for (final value in const ['Nhẹ', 'Trung bình', 'Cao'])
                        RadioListTile<String>(
                          contentPadding: EdgeInsets.zero,
                          title: Text(value),
                          value: value,
                          activeColor: _red,
                        ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 18),
              FilledButton(
                key: const Key('save-entry'),
                onPressed: () {
                  if (!formKey.currentState!.validate()) return;
                  Navigator.pop(
                    context,
                    _EntryValue(
                      allergy: allergy,
                      entry: MedicalEntry(
                        name: name.text.trim(),
                        severity: allergy ? severity : null,
                      ),
                    ),
                  );
                },
                style: FilledButton.styleFrom(
                  backgroundColor: _green,
                  minimumSize: const Size.fromHeight(50),
                ),
                child: const Text('Lưu vào hồ sơ'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
