// Huy 13/11: một trang đọc điều khoản dùng chung cho người dùng (S47) và dược sĩ (P41). Toàn bộ điều khoản trong
// một trang cuộn, đồng ý một lần — không tích từng điều khoản.
//
// Fu 16/11: việc xác nhận bị khoá tới khi người đọc thật sự cuộn tới cuối trang (đo bằng vị trí cuộn, không dựa vào
// bố cục). Thanh tiến độ dưới đầu trang và gợi ý "Cuộn xuống để đọc hết" cho biết còn bao nhiêu.
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../prototype/design.dart';

/// Một mục điều khoản: tiêu đề + nội dung.
typedef TermsSection = (String title, String body);

/// Mở trang đọc điều khoản. Trả về true khi người dùng đã cuộn tới cuối và bấm nút xác nhận.
///
/// [requireCheckbox] true (P41): cuối trang có ô "đã đọc và đồng ý" + nút [agreeLabel], cả hai khoá tới khi cuộn
/// hết. false (S47): chỉ có nút [agreeLabel] ("Tôi đã đọc xong"), cũng khoá tới khi cuộn hết; việc tích đồng ý nằm
/// ở màn gọi.
Future<bool> showTermsReader(
  BuildContext context, {
  required String title,
  required String version,
  required List<TermsSection> sections,
  String agreeLabel = 'Đồng ý & tiếp tục',
  bool requireCheckbox = true,
}) async {
  final agreed = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => TermsReaderPage(
        title: title,
        version: version,
        sections: sections,
        agreeLabel: agreeLabel,
        requireCheckbox: requireCheckbox,
      ),
    ),
  );
  return agreed ?? false;
}

class TermsReaderPage extends StatefulWidget {
  final String title, version, agreeLabel;
  final List<TermsSection> sections;
  final bool requireCheckbox;
  const TermsReaderPage({
    super.key,
    required this.title,
    required this.version,
    required this.sections,
    this.agreeLabel = 'Đồng ý & tiếp tục',
    this.requireCheckbox = true,
  });
  @override
  State<TermsReaderPage> createState() => _TermsReaderPageState();
}

class _TermsReaderPageState extends State<TermsReaderPage> {
  /// Slack so a fling that stops a few pixels short of the edge still counts as the end.
  static const _endSlack = 24.0;

  final _scroll = ScrollController();
  bool _reachedEnd = false;
  bool _read = false;
  double _progress = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_track);
    // Short terms on a tall screen never scroll: they are fully visible, so that is the end too.
    WidgetsBinding.instance.addPostFrameCallback((_) => _track());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _track() {
    if (!mounted || !_scroll.hasClients) return;
    final p = _scroll.position;
    final max = p.maxScrollExtent;
    // Once reached, stays reached: scrolling back up to re-read a clause must not lock the button again.
    final reached = _reachedEnd || max <= 0 || p.pixels >= max - _endSlack;
    // Furthest point read, not the current offset: the bar never shrinks when scrolling back up.
    final progress = reached ? 1.0 : (p.pixels / max).clamp(_progress, 1.0);
    if (progress == _progress && reached == _reachedEnd) return;
    setState(() {
      _progress = progress;
      _reachedEnd = reached;
    });
  }

  bool get _canAgree => _reachedEnd && (!widget.requireCheckbox || _read);

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: T.ground,
    body: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(height: 4, color: T.ink),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 12, 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      microLabel('BẢN ${widget.version.toUpperCase()}', color: T.green, size: 9.5),
                      const SizedBox(height: 6),
                      Text(widget.title, style: serif(21, weight: FontWeight.w600)),
                    ],
                  ),
                ),
                IconButton(
                  key: const ValueKey('terms-close'),
                  tooltip: 'Đóng',
                  onPressed: () => Navigator.of(context).pop(false),
                  icon: const PhosphorIcon(PhosphorIconsDuotone.x, size: 22, color: T.n700),
                ),
              ],
            ),
          ),
          // Reading progress doubles as the divider under the header.
          LinearProgressIndicator(
            key: const ValueKey('terms-progress'),
            value: _progress,
            minHeight: 3,
            color: T.green,
            backgroundColor: T.n300,
          ),
          Expanded(
            child: Stack(
              children: [
                // Not a lazy ListView: its extent is an estimate until the last child is built, and the
                // end-of-page gate needs the real one.
                SingleChildScrollView(
                  key: const ValueKey('terms-scroll'),
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (i, (heading, body)) in widget.sections.indexed) ...[
                        Text('${i + 1}. $heading', style: serif(15.5, weight: FontWeight.w600, height: 1.35)),
                        const SizedBox(height: 6),
                        Text(body, style: serif(14.5, color: T.n800, height: 1.65)),
                        const SizedBox(height: 18),
                      ],
                      const SizedBox(height: 6),
                      Container(height: 1, color: T.n300),
                      const SizedBox(height: 14),
                      if (widget.requireCheckbox) ...[
                        _ReadCheck(enabled: _reachedEnd, value: _read, onTap: () => setState(() => _read = !_read)),
                        const SizedBox(height: 14),
                      ],
                      PrimaryButton(
                        widget.agreeLabel,
                        key: const ValueKey('terms-agree'),
                        icon: _canAgree ? PhosphorIconsRegular.check : null,
                        color: _canAgree ? T.green : T.n400,
                        onTap: _canAgree ? () => Navigator.of(context).pop(true) : null,
                      ),
                    ],
                  ),
                ),
                // Hint only, never a shortcut: tapping it does not scroll for the reader.
                Positioned(
                  left: 20,
                  right: 20,
                  bottom: 16,
                  child: IgnorePointer(
                    child: AnimatedOpacity(
                      opacity: _reachedEnd ? 0 : 1,
                      duration: const Duration(milliseconds: 200),
                      child: Center(
                        child: Container(
                          key: const ValueKey('terms-scroll-hint'),
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                          decoration: BoxDecoration(
                            color: T.ink,
                            borderRadius: BorderRadius.circular(999),
                            boxShadow: const [
                              BoxShadow(color: Color(0x33000000), blurRadius: 12, offset: Offset(0, 4)),
                            ],
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(PhosphorIconsRegular.arrowDown, size: 18, color: T.shell),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  'Cuộn xuống để đọc hết điều khoản',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: serif(14, weight: FontWeight.w600, color: T.shell),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// "Đã đọc và đồng ý" at the end of the reader (P41). Locked, with the reason spelled out, until the end is reached.
class _ReadCheck extends StatelessWidget {
  final bool enabled, value;
  final VoidCallback onTap;
  const _ReadCheck({required this.enabled, required this.value, required this.onTap});
  @override
  Widget build(BuildContext context) => Semantics(
    checked: value,
    enabled: enabled,
    child: InkWell(
      key: const ValueKey('terms-read'),
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PhosphorIcon(
              value ? PhosphorIconsDuotone.checkSquare : PhosphorIconsDuotone.square,
              size: 24,
              color: !enabled ? T.n400 : (value ? T.green : T.n500),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Tôi đã đọc và đồng ý toàn bộ điều khoản trên.',
                style: serif(14.5, weight: FontWeight.w600, height: 1.4, color: enabled ? T.ink : T.n500),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
