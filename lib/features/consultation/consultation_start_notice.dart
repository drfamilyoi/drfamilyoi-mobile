// Phản hồi 04/12: khi dược sĩ nhận ca, cả hai bên vào phiên và thấy một hộp thoại nói đang tư vấn với ai.
// ponytail: nhớ theo phiên trong bộ nhớ (một lần mỗi lần chạy app) + acceptedAt trong 3 phút; mở lại phiên cũ không hiện.
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../prototype/design.dart';
import 'consultation_models.dart';
import 'consultation_names.dart';

final _announced = <String>{};

@visibleForTesting
void resetConsultationStartNotices() => _announced.clear();

bool shouldAnnounceStart(ConsultationSession s, DateTime now) {
  final at = s.acceptedAt;
  return s.status == ConsultationStatus.active &&
      !s.autoVoice &&
      at != null &&
      now.difference(at).abs() < const Duration(minutes: 3) &&
      !_announced.contains(s.id);
}

Future<void> announceConsultationStart(
  BuildContext context,
  ConsultationSession s, {
  required bool asPharmacist,
}) async {
  if (!_announced.add(s.id)) return;
  final who = asPharmacist
      ? 'Bạn đang tư vấn cho ${patientTitle(s.patientName)}.'
      : 'Bạn đang được ${pharmacistTitle(s.pharmacistName)} tư vấn.';
  final topic = s.topic.trim();
  await showDialog<void>(
    context: context,
    builder: (dialog) => AlertDialog(
      key: const ValueKey('consultation-start-notice'),
      icon: const PhosphorIcon(PhosphorIconsDuotone.chatsCircle, size: 40, color: T.green),
      title: const Text('Bạn đang trong phiên tư vấn', textAlign: TextAlign.center),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(who, textAlign: TextAlign.center, style: serif(16, weight: FontWeight.w600, height: 1.4)),
          if (topic.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('Chủ đề: $topic', textAlign: TextAlign.center, style: serif(14, color: T.n700)),
          ],
        ],
      ),
      actions: [
        FilledButton(
          key: const ValueKey('consultation-start-ok'),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          onPressed: () => Navigator.of(dialog).pop(),
          child: const Text('Bắt đầu'),
        ),
      ],
    ),
  );
}
