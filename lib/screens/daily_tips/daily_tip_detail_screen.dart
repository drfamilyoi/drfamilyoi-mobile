import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../data/models/daily_tips_model.dart';
import '../../prototype/design.dart';

class DailyTipDetailScreen extends StatelessWidget {
  const DailyTipDetailScreen({
    super.key,
    required this.tip,
    required this.displayDate,
  });

  final DailyTipsModel tip;
  final DateTime displayDate;

  @override
  Widget build(BuildContext context) {
    final imageUrl = tip.imageUrl?.trim();
    return Screen(
      masthead: const Masthead(
        kicker: 'MẸO SỨC KHỎE HÔM NAY',
        title: 'Góc sức khỏe',
        back: true,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            DateFormat('dd.MM.yyyy').format(displayDate),
            style: serif(11.5, color: T.n600),
          ),
          const SizedBox(height: 12),
          Text(
            tip.title,
            key: const Key('daily-tip-detail-title'),
            style: serif(
              29,
              weight: FontWeight.w600,
              height: 1.06,
              spacing: -0.4,
            ),
          ),
          if (imageUrl != null && imageUrl.isNotEmpty) ...[
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: SizedBox(
                key: const Key('daily-tip-image'),
                height: 190,
                width: double.infinity,
                child: Image.network(
                  imageUrl,
                  fit: BoxFit.cover,
                  loadingBuilder: (context, child, progress) => progress == null
                      ? child
                      : Container(
                          color: T.surface,
                          alignment: Alignment.center,
                          child: const CircularProgressIndicator(
                            color: T.green,
                          ),
                        ),
                  errorBuilder: (context, error, stackTrace) => Container(
                    color: T.surface,
                    alignment: Alignment.center,
                    child: PhosphorIcon(
                      PhosphorIconsDuotone.imageBroken,
                      size: 38,
                      color: T.n500,
                    ),
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          Text(
            tip.content,
            key: const Key('daily-tip-detail-content'),
            style: serif(14.5, color: T.n900, height: 1.6),
          ),
          const InkRule(top: 20, bottom: 10),
          Text(
            'Nội dung mang tính tham khảo và không thay thế tư vấn y tế từ bác sĩ hoặc dược sĩ.',
            style: serif(11, color: T.n600, height: 1.45),
          ),
        ],
      ),
    );
  }
}
