import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/auth/auth_service.dart' as auth;
import '../../prototype/design.dart';
import 'dashboard_controller.dart';
import 'dashboard_repository.dart';
import 'fake_dashboard_repository.dart';
import 'medication_timeline.dart';
import 'supabase_dashboard_repository.dart';

class DashboardView extends StatefulWidget {
  final DashboardRepository? repository;
  final DateTime Function()? now;

  const DashboardView({super.key, this.repository, this.now});

  @override
  State<DashboardView> createState() => _DashboardViewState();
}

class _DashboardViewState extends State<DashboardView> {
  late final DashboardController controller;
  String? _shownActionError;

  @override
  void initState() {
    super.initState();
    final repository =
        widget.repository ??
        (auth.supabaseReady
            ? SupabaseDashboardRepository(Supabase.instance.client)
            : FakeDashboardRepository.demo(now: widget.now));
    controller = DashboardController(repository, now: widget.now)
      ..addListener(_showActionError);
    controller.load();
  }

  void _showActionError() {
    final message = controller.actionError;
    if (!mounted || message == null || message == _shownActionError) return;
    _shownActionError = message;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Không thể ghi nhận: $message'),
          action: SnackBarAction(
            label: 'Tải lại',
            onPressed: controller.refresh,
          ),
        ),
      );
    });
  }

  @override
  void dispose() {
    controller
      ..removeListener(_showActionError)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    builder: (context, _) {
      final selected = controller.selectedPatient;
      final taken = controller.doses
          .where(
            (dose) =>
                dose.stateAt(controller.now()) == MedicationDoseState.taken,
          )
          .length;
      return Scaffold(
        backgroundColor: T.ground,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Masthead(
                kicker: _dateLabel(controller.now()),
                title: selected == null
                    ? 'Lịch thuốc hôm nay'
                    : 'Chào ${_shortName(selected.displayName)}',
                trailing: controller.loading
                    ? null
                    : '$taken/${controller.doses.length} LIỀU',
              ),
              Expanded(child: _body()),
            ],
          ),
        ),
      );
    },
  );

  Widget _body() {
    if (controller.loading) {
      return const Center(
        key: Key('dashboard-loading'),
        child: CircularProgressIndicator(color: T.green),
      );
    }
    if (controller.loadError != null) {
      return _ErrorState(
        message: controller.loadError!,
        onRetry: controller.load,
      );
    }
    return RefreshIndicator(
      key: const Key('dashboard-refresh'),
      color: T.green,
      onRefresh: controller.refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(T.pageH, 16, T.pageH, 28),
        children: [
          if (controller.patients.length > 1) _patientSelector(),
          if (controller.patients.length > 1) const SizedBox(height: 18),
          _accessNote(),
          const SectionLabel('LỊCH UỐNG THUỐC HÔM NAY'),
          if (controller.doses.isEmpty)
            const _EmptyState()
          else
            for (final (index, dose) in controller.doses.indexed)
              _DoseStep(
                key: Key('dose-${dose.scheduleId}'),
                dose: dose,
                state: dose.stateAt(controller.now()),
                isLast: index == controller.doses.length - 1,
                saving: controller.isSaving(dose.scheduleId),
                onTaken: () => controller.markTaken(dose),
              ),
        ],
      ),
    );
  }

  Widget _patientSelector() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      microLabel('ĐANG XEM LỊCH CỦA'),
      const SizedBox(height: 7),
      Container(
        key: const Key('patient-selector'),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          border: Border.all(color: T.ink),
          borderRadius: BorderRadius.circular(2),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            value: controller.selectedPatient!.id,
            isExpanded: true,
            icon: const PhosphorIcon(PhosphorIconsDuotone.caretDown, size: 18),
            items: [
              for (final patient in controller.patients)
                DropdownMenuItem(
                  value: patient.id,
                  child: Text(
                    patient.isSelf
                        ? '${patient.displayName} · Tôi'
                        : '${patient.displayName} · ${patient.relationship}',
                    style: serif(14.5, weight: FontWeight.w600),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (id) {
              if (id != null) controller.selectPatient(id);
            },
          ),
        ),
      ),
    ],
  );

  Widget _accessNote() {
    final editable = controller.selectedPatient?.canEdit ?? false;
    return Container(
      key: Key(editable ? 'editable-access' : 'view-only-access'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: editable ? T.greenTint : T.surface,
        border: Border.all(color: editable ? T.greenMid3 : T.n400),
      ),
      child: Row(
        children: [
          PhosphorIcon(
            editable
                ? PhosphorIconsDuotone.checkCircle
                : PhosphorIconsDuotone.eye,
            size: 19,
            color: editable ? T.green : T.n700,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              editable
                  ? 'Bạn có thể ghi nhận các liều đến giờ.'
                  : 'Bạn chỉ có quyền xem lịch thuốc của người này.',
              style: serif(12.5, color: editable ? T.green : T.n700),
            ),
          ),
        ],
      ),
    );
  }

  String _shortName(String fullName) {
    final parts = fullName.trim().split(RegExp(r'\s+'));
    return parts.isEmpty ? fullName : parts.last;
  }

  String _dateLabel(DateTime date) {
    const weekdays = [
      'THỨ HAI',
      'THỨ BA',
      'THỨ TƯ',
      'THỨ NĂM',
      'THỨ SÁU',
      'THỨ BẢY',
      'CHỦ NHẬT',
    ];
    return 'HÔM NAY · ${weekdays[date.weekday - 1]} '
        '${date.day.toString().padLeft(2, '0')}.${date.month.toString().padLeft(2, '0')}';
  }
}

class _DoseStep extends StatelessWidget {
  final MedicationTimelineDose dose;
  final MedicationDoseState state;
  final bool isLast;
  final bool saving;
  final VoidCallback onTaken;

  const _DoseStep({
    super.key,
    required this.dose,
    required this.state,
    required this.isLast,
    required this.saving,
    required this.onTaken,
  });

  @override
  Widget build(BuildContext context) {
    final colors = _stateColors(state);
    final canMark =
        dose.canEdit &&
        state != MedicationDoseState.taken &&
        state != MedicationDoseState.upcoming;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 28,
            child: Column(
              children: [
                Container(
                  margin: const EdgeInsets.only(top: 17),
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    color: colors.$1,
                    shape: BoxShape.circle,
                    border: Border.all(color: colors.$2, width: 2),
                  ),
                ),
                if (!isLast)
                  Expanded(child: Container(width: 1, color: T.n400)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 12),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: T.n300)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      SizedBox(
                        width: 48,
                        child: Text(
                          _time(dose.scheduledAt),
                          style: serif(
                            14,
                            weight: FontWeight.w600,
                            color: T.n700,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          dose.medicineName,
                          style: serif(15.5, weight: FontWeight.w600),
                        ),
                      ),
                      Tag(_label(state), bg: colors.$3, fg: colors.$2),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Padding(
                    padding: const EdgeInsets.only(left: 48),
                    child: Text(
                      [dose.dosage, dose.instructions]
                          .where((text) => text?.trim().isNotEmpty == true)
                          .join(' · '),
                      style: serif(12.5, color: T.n700, height: 1.35),
                    ),
                  ),
                  if (canMark) ...[
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton.icon(
                        key: Key('take-${dose.scheduleId}'),
                        onPressed: saving ? null : onTaken,
                        style: FilledButton.styleFrom(
                          backgroundColor: T.green,
                          foregroundColor: T.ground,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        icon: saving
                            ? const SizedBox.square(
                                dimension: 15,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: T.ground,
                                ),
                              )
                            : const PhosphorIcon(
                                PhosphorIconsDuotone.check,
                                size: 16,
                              ),
                        label: Text(
                          'Tôi đã uống',
                          style: serif(12.5, color: T.ground),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  static String _time(DateTime value) =>
      '${value.hour.toString().padLeft(2, '0')}:'
      '${value.minute.toString().padLeft(2, '0')}';

  static String _label(MedicationDoseState state) => switch (state) {
    MedicationDoseState.taken => 'Đã uống',
    MedicationDoseState.due => 'Đến giờ',
    MedicationDoseState.upcoming => 'Sắp tới',
    MedicationDoseState.missed => 'Đã trễ',
  };

  static (Color, Color, Color) _stateColors(MedicationDoseState state) =>
      switch (state) {
        MedicationDoseState.taken => (T.green, T.green, T.greenTint),
        MedicationDoseState.due => (T.red, T.redDeep, T.redTint),
        MedicationDoseState.upcoming => (T.ground, T.n600, T.surface),
        MedicationDoseState.missed => (T.redDeep, T.redDeep, T.redTint2),
      };
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('dashboard-empty'),
    padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
    decoration: BoxDecoration(border: Border.all(color: T.n300)),
    child: Column(
      children: [
        const PhosphorIcon(
          PhosphorIconsDuotone.calendarCheck,
          size: 34,
          color: T.green,
        ),
        const SizedBox(height: 10),
        Text(
          'Hôm nay chưa có liều thuốc nào.',
          style: serif(15, weight: FontWeight.w600),
        ),
      ],
    ),
  );
}

class _ErrorState extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _ErrorState({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) => Center(
    key: const Key('dashboard-error'),
    child: Padding(
      padding: const EdgeInsets.all(T.pageH),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const PhosphorIcon(
            PhosphorIconsDuotone.warningCircle,
            size: 38,
            color: T.red,
          ),
          const SizedBox(height: 12),
          Text(
            message,
            textAlign: TextAlign.center,
            style: serif(14, height: 1.45),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: 180,
            child: PrimaryButton(
              'Thử lại',
              key: const Key('dashboard-retry'),
              onTap: onRetry,
            ),
          ),
        ],
      ),
    ),
  );
}
