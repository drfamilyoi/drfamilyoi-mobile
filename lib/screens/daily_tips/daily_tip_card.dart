import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../prototype/design.dart';
import 'daily_tip_service.dart';

class DailyTipCard extends StatelessWidget {
  const DailyTipCard({
    super.key,
    required this.controller,
    required this.onOpen,
  });

  final DailyTipController controller;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => switch (controller.status) {
        DailyTipStatus.loading => const _TipMessage(
          key: Key('daily-tip-loading'),
          message: 'Đang tải mẹo sức khỏe…',
        ),
        DailyTipStatus.success => _AvailableTip(
          title: controller.tip!.title,
          onTap: onOpen,
        ),
        DailyTipStatus.empty => const _TipMessage(
          key: Key('daily-tip-empty'),
          message: 'Hiện chưa có mẹo sức khỏe.',
        ),
        DailyTipStatus.error => _ErrorTip(onRetry: controller.load),
      },
    );
  }
}

class _AvailableTip extends StatelessWidget {
  const _AvailableTip({required this.title, required this.onTap});
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Mở mẹo sức khỏe hôm nay: $title',
      child: InkWell(
        key: const Key('daily-tip-card'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    microLabel('MẸO SỨC KHỎE HÔM NAY', color: T.green),
                    const SizedBox(height: 6),
                    Text(
                      title,
                      style: serif(17, weight: FontWeight.w600, height: 1.2),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              PhosphorIcon(
                PhosphorIconsDuotone.arrowRight,
                size: 18,
                color: T.green,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TipMessage extends StatelessWidget {
  const _TipMessage({super.key, required this.message});
  final String message;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      microLabel('MẸO SỨC KHỎE HÔM NAY', color: T.green),
      const SizedBox(height: 6),
      Text(message, style: serif(14, color: T.n700)),
    ],
  );
}

class _ErrorTip extends StatelessWidget {
  const _ErrorTip({required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Column(
    key: const Key('daily-tip-error'),
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      microLabel('MẸO SỨC KHỎE HÔM NAY', color: T.green),
      const SizedBox(height: 6),
      Text(
        'Không thể tải mẹo hôm nay. Vui lòng kiểm tra kết nối.',
        style: serif(14, color: T.n700, height: 1.35),
      ),
      const SizedBox(height: 8),
      InkWell(
        key: const Key('daily-tip-retry'),
        onTap: onRetry,
        child: Text(
          'Thử lại',
          style: serif(
            13.5,
            color: T.green,
            weight: FontWeight.w600,
            decoration: TextDecoration.underline,
          ),
        ),
      ),
    ],
  );
}
