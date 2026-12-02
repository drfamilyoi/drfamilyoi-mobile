import 'package:flutter/material.dart';
import '../../core/network/page_connection.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/auth/auth_service.dart' show supabaseReady;
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../prototype/design.dart' show T, ClinicalArt, ClinicalBackdrop, ClinicalConfirmation, ClinicalGlyph, ClinicalIllustration, ClinicalSpotlight, Masthead, ShellCard, Tag, sentenceCase, serif, showClinicalConfirmation, toast;
import '../health_report/health_report_export_screen.dart';
import 'bloc/health_record_controller.dart';
import 'health_record.dart';
import 'health_record_repository.dart';

// Màu lấy từ token v2 (prototype/design.dart).
const _paper = T.ground;
const _ink = T.ink;
const _green = T.green;
const _line = T.n200;
const _muted = T.n700;
const _red = T.red;
const _redTint = T.redTint;
const _bmiUnderweight = Color(0xFF2F91C8);
const _bmiNormal = Color(0xFF69A85E);
const _bmiOverweight = Color(0xFFD4B126);
const _bmiObesityOne = Color(0xFFE9852E);
const _bmiObesityTwo = Color(0xFFD95B48);
const _bmiObesityThree = Color(0xFFB93434);
const _bloodTypes = <String>['A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-'];

class HealthProfileView extends StatefulWidget {
  final HealthRecordRepository? repository;
  final bool openEntryOnLoad;

  const HealthProfileView({super.key, this.repository, this.openEntryOnLoad = false});

  @override
  State<HealthProfileView> createState() => _HealthProfileViewState();
}

class _HealthProfileViewState extends State<HealthProfileView> {
  late final HealthRecordController controller;
  late bool _openEntryPending = widget.openEntryOnLoad;

  @override
  void initState() {
    super.initState();
    controller = HealthRecordController(widget.repository ?? _appRepository());
    controller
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
    if (!mounted) return;
    setState(() {});
    if (_openEntryPending && !controller.loading && controller.error == null) {
      _openEntryPending = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _editEntry();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _paper,
      body: ClinicalBackdrop(child: SafeArea(
        child: Column(children: [
          Masthead(kicker: '', title: 'Hồ sơ sức khỏe', back: Navigator.of(context).canPop()),
          Expanded(child: _body()),
        ]),
      )),
    );
  }

  Widget _body() {
    if (controller.record.id == null && PageConnection.of(context)?.offline == true) {
      return Center(child: SingleChildScrollView(
        child: ConnectionRetry(message: 'Chưa tải được hồ sơ sức khỏe.', onRetry: controller.load),
      ));
    }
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
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 36),
            children: [
              ClinicalSpotlight(
                tint: T.greenTint,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const _SectionLabel('Chỉ số cơ bản'),
                        TextButton.icon(
                          key: const Key('edit-vitals'),
                          onPressed: controller.saving ? null : _editVitals,
                          icon: const Icon(PhosphorIconsRegular.pencilSimple, size: 16),
                          label: const Text('Chỉnh sửa'),
                          style: TextButton.styleFrom(
                            foregroundColor: _green,
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                          ),
                        ),
                      ]),
                    ),
                    const ClinicalIllustration(ClinicalArt.doseLog, size: 76),
                  ]),
                  const SizedBox(height: 8),
                  _VitalsGrid(record: record),
                ]),
              ),
              const SizedBox(height: 26),
              _EntrySection(
                title: 'Tiền sử dị ứng',
                emptyText: 'Chưa có ghi nhận dị ứng.',
                entries: record.allergies,
                allergy: true,
                onEdit: (index) => _editEntry(allergy: true, index: index),
                onDelete: (index) => _deleteEntry(allergy: true, index: index),
              ),
              const SizedBox(height: 26),
              _EntrySection(
                title: 'Bệnh mãn tính',
                emptyText: 'Chưa có ghi nhận bệnh mãn tính.',
                entries: record.chronicConditions,
                allergy: false,
                onEdit: (index) => _editEntry(allergy: false, index: index),
                onDelete: (index) => _deleteEntry(allergy: false, index: index),
              ),
              const SizedBox(height: 12),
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
                icon: const Icon(PhosphorIconsRegular.plus),
                label: const Text('Thêm bản ghi sức khỏe'),
                style: FilledButton.styleFrom(
                  backgroundColor: _green,
                  foregroundColor: T.shell,
                  minimumSize: const Size.fromHeight(52),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(T.buttonRadius)),
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                key: const Key('export-health-report'),
                onPressed: controller.saving
                    ? null
                    : () => Navigator.of(context).push(
                        ConnectedMaterialPageRoute<void>(
                          offlineMessage: 'Kết nối Internet để tải dữ liệu mới cho báo cáo hoặc tạo mã QR.',
                          builder: (_) => HealthReportExportScreen(
                            record: controller.record,
                          ),
                        ),
                      ),
                icon: const Icon(PhosphorIconsRegular.filePdf),
                label: const Text('Xuất báo cáo sức khỏe'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: _green,
                  backgroundColor: T.greenTint,
                  minimumSize: const Size.fromHeight(52),
                  side: BorderSide.none,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(T.buttonRadius)),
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
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _paper,
      builder: (_) => _EntryEditor(
        initialAllergy: allergy,
        entry: index == null ? null : source[index],
        editing: index != null,
        save: (allergyEntry, chronicEntry) async {
          final saved = index == null
              ? await controller.addEntries(
                  allergy: allergyEntry,
                  chronic: chronicEntry,
                )
              : await controller.saveEntry(
                  allergy: allergy,
                  index: index,
                  entry: (allergy ? allergyEntry : chronicEntry)!,
                );
          return saved ? null : controller.error ?? 'Chưa lưu được bản ghi.';
        },
      ),
    );
    if (saved == true && mounted) _showSaved();
  }

  Future<void> _deleteEntry({required bool allergy, required int index}) async {
    final entry = (allergy
        ? controller.record.allergies
        : controller.record.chronicConditions)[index];
    final confirmed = await showClinicalConfirmation(
      context,
      ClinicalConfirmation(
        title: 'Xóa bản ghi?',
        message: '“${entry.name}” sẽ bị xóa khỏi hồ sơ sức khỏe.',
        confirmLabel: 'Xóa',
        confirmKey: const Key('confirm-delete'),
        destructive: true,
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
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: _line, borderRadius: BorderRadius.circular(20)),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: _Stat(
                      label: 'Nhóm máu',
                      value: record.bloodType ?? '—',
                      color: _green,
                    ),
                  ),
                  const SizedBox(width: 1),
                  Expanded(
                    child: _Stat(
                      label: 'Chiều cao',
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
                        label: 'Cân nặng',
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
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _BmiRangeBar(bmi: record.bmi, status: bmiStatus),
      ],
    );
  }

  static Color _bmiColor(BmiStatus status) => switch (status) {
    BmiStatus.underweight => _bmiUnderweight,
    BmiStatus.normal => _bmiNormal,
    BmiStatus.overweight => _bmiOverweight,
    BmiStatus.obesityClassI => _bmiObesityOne,
    BmiStatus.obesityClassII => _bmiObesityTwo,
    BmiStatus.obesityClassIII => _bmiObesityThree,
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

  const _BmiRangeBar({
    required this.bmi,
    required this.status,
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
          borderRadius: BorderRadius.circular(T.cardRadius),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Phân loại BMI', style: serif(13, color: _muted, weight: FontWeight.w600)),
            const SizedBox(height: 9),
            LayoutBuilder(
              builder: (context, constraints) {
                final markerCenter = position == null
                    ? constraints.maxWidth / 2
                    : constraints.maxWidth * position;
                final markerLeft = (markerCenter - 11).clamp(
                  0.0,
                  constraints.maxWidth - 22,
                );
                return SizedBox(
                  height: 30,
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
                              _BmiRangeSegment(_bmiUnderweight, flex: 2),
                              _BmiRangeSegment(_bmiNormal, flex: 2),
                              _BmiRangeSegment(_bmiOverweight),
                              _BmiRangeSegment(_bmiObesityOne),
                              _BmiRangeSegment(_bmiObesityTwo),
                              _BmiRangeSegment(_bmiObesityThree),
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
                            PhosphorIconsRegular.caretDown,
                            size: 22,
                            color: _ink,
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
            Text(statusLabel, key: const Key('bmi-range-status'),
                style: serif(13, color: _ink, weight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }

  static double _positionFor(double value) {
    if (value < 18.5) {
      return ((value.clamp(12, 18.5) - 12) / 6.5) * 0.25;
    }
    if (value < 25) {
      return 0.25 + ((value - 18.5) / 6.5) * 0.25;
    }
    if (value < 30) return 0.5 + ((value - 25) / 5) * 0.125;
    if (value < 35) return 0.625 + ((value - 30) / 5) * 0.125;
    if (value < 40) return 0.75 + ((value - 35) / 5) * 0.125;
    return 0.875 + ((value.clamp(40, 50) - 40) / 10) * 0.125;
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

  const _Stat({
    required this.label,
    required this.value,
    this.unit = '',
    this.color = _ink,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      color: T.shell,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: serif(14, weight: FontWeight.w600, color: _muted)),
          const SizedBox(height: 7),
          RichText(
            text: TextSpan(
              children: [
                TextSpan(
                  text: value,
                  style: serif(26, weight: FontWeight.w700, color: color, height: 1.1),
                ),
                TextSpan(
                  text: unit.isEmpty ? '' : ' $unit',
                  style: serif(14, color: _muted),
                ),
              ],
            ),
          ),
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
    final accent = allergy ? _red : _green;
    final tint = allergy ? _redTint : T.greenTint;
    return ShellCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ExcludeSemantics(
                child: ClinicalGlyph(
                  allergy ? PhosphorIconsRegular.warning : PhosphorIconsRegular.heartbeat,
                  size: 32,
                  tint: tint,
                  ink: accent,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(child: _SectionLabel(title, color: allergy ? _red : _ink)),
              if (entries.isNotEmpty) ...[
                const SizedBox(width: 8),
                Semantics(
                  label: '${entries.length} bản ghi',
                  excludeSemantics: true,
                  child: Tag('${entries.length}', bg: tint, fg: accent),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          if (entries.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(emptyText, style: serif(14, color: _muted)),
            )
          else
            for (final (index, entry) in entries.indexed) ...[
              const Divider(height: 1, color: _line),
              Row(
                key: Key('${allergy ? 'allergy' : 'chronic'}-$index'),
                children: [
                  Expanded(
                    child: Material(
                      color: Colors.transparent,
                      child: Semantics(
                        button: true,
                        hint: 'Chỉnh sửa',
                        child: InkWell(
                          onTap: () => onEdit(index),
                          borderRadius: BorderRadius.circular(T.smallRadius),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 48),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                child: Wrap(
                                  spacing: 8,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(entry.name, style: serif(15, weight: FontWeight.w600)),
                                    if (entry.severity case final severity?)
                                      _severityTag(severity),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    icon: const Icon(PhosphorIconsRegular.trash, size: 20),
                    style: IconButton.styleFrom(
                      foregroundColor: _muted,
                      minimumSize: const Size.square(48),
                      visualDensity: VisualDensity.standard,
                    ),
                    tooltip: 'Xóa ${entry.name}',
                    onPressed: () => onDelete(index),
                  ),
                ],
              ),
            ],
        ],
      ),
    );
  }

  Widget _severityTag(String severity) {
    final (background, foreground) = switch (severity) {
      'Cao' => (_redTint, T.redDeep),
      'Trung bình' => (T.amberTint, T.amber),
      _ => (T.ground, _muted),
    };
    return Semantics(
      label: 'Mức độ: $severity',
      excludeSemantics: true,
      child: Tag(severity, bg: background, fg: foreground),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String text;
  final Color color;

  const _SectionLabel(this.text, {this.color = _ink});

  @override
  Widget build(BuildContext context) {
    return Text(sentenceCase(text), style: serif(20, weight: FontWeight.w600, color: color));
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
            const Icon(PhosphorIconsRegular.heartbeat, size: 44, color: _green),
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
      child: SingleChildScrollView(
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
            crossAxisAlignment: CrossAxisAlignment.stretch,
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
              _numberField(height, 'Chiều cao (cm)', 30, 300),
              const SizedBox(height: 12),
              _numberField(weight, 'Cân nặng (kg)', 1, 500),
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

class _EntryEditor extends StatefulWidget {
  final bool initialAllergy;
  final MedicalEntry? entry;
  final bool editing;
  final Future<String?> Function(MedicalEntry?, MedicalEntry?) save;

  const _EntryEditor({
    required this.initialAllergy,
    required this.entry,
    required this.editing,
    required this.save,
  });

  @override
  State<_EntryEditor> createState() => _EntryEditorState();
}

class _EntryEditorState extends State<_EntryEditor> {
  final formKey = GlobalKey<FormState>();
  late bool allergy;
  late String severity;
  late final TextEditingController allergyName;
  late final TextEditingController chronicName;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    allergy = widget.initialAllergy;
    severity = widget.entry?.severity ?? 'Cao';
    allergyName = TextEditingController(
      text: allergy ? widget.entry?.name : null,
    );
    chronicName = TextEditingController(
      text: allergy ? null : widget.entry?.name,
    );
  }

  @override
  void dispose() {
    allergyName.dispose();
    chronicName.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !formKey.currentState!.validate()) return;
    final allergyText = allergyName.text.trim();
    final chronicText = chronicName.text.trim();
    setState(() {
      _saving = true;
      _error = null;
    });
    final error = await widget.save(
      allergyText.isEmpty
          ? null
          : MedicalEntry(name: allergyText, severity: severity),
      chronicText.isEmpty ? null : MedicalEntry(name: chronicText),
    );
    if (!mounted) return;
    if (error == null) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _saving = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_saving,
      child: SafeArea(
        child: SingleChildScrollView(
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
              crossAxisAlignment: CrossAxisAlignment.stretch,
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
                    onSelectionChanged: _saving
                        ? null
                        : (values) {
                            setState(() => allergy = values.first);
                          },
                    style: SegmentedButton.styleFrom(
                      selectedBackgroundColor: _green,
                      selectedForegroundColor: _paper,
                    ),
                  ),
                if (!widget.editing) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Có thể nhập ở cả hai tab rồi lưu một lần.',
                    style: serif(13, color: _muted),
                  ),
                ],
                const SizedBox(height: 18),
                TextFormField(
                  key: const Key('entry-name-field'),
                  controller: allergy ? allergyName : chronicName,
                  readOnly: _saving,
                  autofocus: !widget.editing,
                  decoration: InputDecoration(
                    labelText: allergy
                        ? 'Hoạt chất / tác nhân'
                        : 'Bệnh mãn tính',
                  ),
                  validator: (_) =>
                      allergyName.text.trim().isEmpty &&
                          chronicName.text.trim().isEmpty
                      ? 'Vui lòng nhập tên bản ghi.'
                      : null,
                ),
                if (allergy) ...[
                  const SizedBox(height: 18),
                  const _SectionLabel('MỨC ĐỘ', color: _red),
                  RadioGroup<String>(
                    groupValue: severity,
                    onChanged: (next) {
                      if (!_saving && next != null) {
                        setState(() => severity = next);
                      }
                    },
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
                if (_error case final error?) ...[
                  Text(error, style: const TextStyle(color: _red)),
                  const SizedBox(height: 8),
                ],
                FilledButton(
                  key: const Key('save-entry'),
                  onPressed: _saving ? null : _save,
                  style: FilledButton.styleFrom(
                    backgroundColor: _green,
                    minimumSize: const Size.fromHeight(50),
                  ),
                  child: Text(_saving ? 'Đang lưu…' : 'Lưu vào hồ sơ'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
