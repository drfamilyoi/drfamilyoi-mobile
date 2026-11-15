// Huy 13/11: một trang đọc điều khoản dùng chung cho người dùng (S47) và dược sĩ (P41). Toàn bộ điều khoản trong
// một trang cuộn; ô "đã đọc" nằm ở cuối nên chỉ tích được sau khi cuộn hết, rồi đồng ý một lần — không tích từng
// điều khoản.
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../prototype/design.dart';

/// Một mục điều khoản: tiêu đề + nội dung.
typedef TermsSection = (String title, String body);

/// Mở trang đọc điều khoản. Trả về true khi người dùng tích "đã đọc" và bấm đồng ý.
Future<bool> showTermsReader(
  BuildContext context, {
  required String title,
  required String version,
  required List<TermsSection> sections,
  String agreeLabel = 'Đồng ý & tiếp tục',
}) async {
  final agreed = await Navigator.of(context).push<bool>(MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => TermsReaderPage(title: title, version: version, sections: sections, agreeLabel: agreeLabel),
  ));
  return agreed ?? false;
}

class TermsReaderPage extends StatefulWidget {
  final String title, version, agreeLabel;
  final List<TermsSection> sections;
  const TermsReaderPage({
    super.key,
    required this.title,
    required this.version,
    required this.sections,
    this.agreeLabel = 'Đồng ý & tiếp tục',
  });
  @override
  State<TermsReaderPage> createState() => _TermsReaderPageState();
}

class _TermsReaderPageState extends State<TermsReaderPage> {
  bool _read = false;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: T.ground,
        body: SafeArea(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(height: 4, color: T.ink),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 12, 12),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    microLabel('BẢN ${widget.version.toUpperCase()}', color: T.green, size: 9.5),
                    const SizedBox(height: 6),
                    Text(widget.title, style: serif(21, weight: FontWeight.w600)),
                  ]),
                ),
                IconButton(
                  key: const ValueKey('terms-close'),
                  onPressed: () => Navigator.of(context).pop(false),
                  icon: const PhosphorIcon(PhosphorIconsDuotone.x, size: 22, color: T.n700),
                ),
              ]),
            ),
            Container(height: 1, color: T.n300),
            Expanded(
              child: ListView(
                key: const ValueKey('terms-scroll'),
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
                children: [
                  for (final (i, (heading, body)) in widget.sections.indexed) ...[
                    Text('${i + 1}. $heading', style: serif(15.5, weight: FontWeight.w600, height: 1.35)),
                    const SizedBox(height: 6),
                    Text(body, style: serif(13.5, color: T.n800, height: 1.65)),
                    const SizedBox(height: 18),
                  ],
                  const SizedBox(height: 6),
                  Container(height: 1, color: T.n300),
                  const SizedBox(height: 14),
                  // Ô "đã đọc" ở cuối trang cuộn: chỉ chạm được khi đã đọc tới đây.
                  InkWell(
                    key: const ValueKey('terms-read'),
                    onTap: () => setState(() => _read = !_read),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        PhosphorIcon(_read ? PhosphorIconsDuotone.checkSquare : PhosphorIconsDuotone.square,
                            size: 24, color: _read ? T.green : T.n500),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text('Tôi đã đọc và đồng ý toàn bộ điều khoản trên.',
                              style: serif(14.5, weight: FontWeight.w600, height: 1.4)),
                        ),
                      ]),
                    ),
                  ),
                  const SizedBox(height: 14),
                  PrimaryButton(widget.agreeLabel,
                      key: const ValueKey('terms-agree'),
                      color: _read ? T.green : T.n400,
                      onTap: _read ? () => Navigator.of(context).pop(true) : null),
                ],
              ),
            ),
          ]),
        ),
      );
}
