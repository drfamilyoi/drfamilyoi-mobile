// Ca chờ tư vấn, dùng chung cho yêu cầu trả phí (p15) và yêu cầu dùng lượt / miễn phí
// (PlanCallInbox). Thẻ trong danh sách chỉ để quét mắt và có một nút "Xem chi tiết";
// bản tóm tắt mới có "Nhận tư vấn" — đó là thao tác duy nhất nhận ca và mở trò chuyện.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../features/consultation/consultation_models.dart' show RequestDeclarations;
import '../../features/consultation/consultation_names.dart';
import '../data/patient_brief.dart';
import '../design.dart';

/// Kết quả của bản tóm tắt.
enum RequestDecision { accept, reject }

/// Những gì một ca chờ cho dược sĩ biết trước khi nhận.
class WaitingRequest {
  final String id;
  final String patientName;
  final String? patientAvatarUrl;
  final String? topic;
  final String? note;
  final int waitingSeconds;
  final DateTime? waitingObservedAt;
  final RequestDeclarations declarations;

  /// Số ảnh toa / tệp đính kèm khi đã biết sẵn (yêu cầu dùng lượt).
  final int? attachmentCount;

  /// Yêu cầu trả phí tự tải tệp: widget đếm (thẻ) và widget xem ảnh (bản tóm tắt).
  final Widget Function(Widget Function(int count) label)? attachmentCounter;
  final Widget? attachmentGallery;

  /// Nhãn hình thức, ví dụ "Miễn phí" hoặc "Trừ 1 lượt của gói".
  final String? mode;

  /// Dòng nhắc ở cuối bản tóm tắt.
  final String? footnote;

  final Future<PatientBrief?>? brief;

  const WaitingRequest({
    required this.id,
    required this.patientName,
    this.patientAvatarUrl,
    this.topic,
    this.note,
    required this.waitingSeconds,
    this.waitingObservedAt,
    this.declarations = const RequestDeclarations(),
    this.attachmentCount,
    this.attachmentCounter,
    this.attachmentGallery,
    this.mode,
    this.footnote,
    this.brief,
  });

  int get waitingNow {
    final observedAt = waitingObservedAt;
    if (observedAt == null) return waitingSeconds;
    final elapsed = DateTime.now().difference(observedAt).inSeconds;
    return waitingSeconds + (elapsed < 0 ? 0 : elapsed);
  }
  String get topicText => (topic?.trim().isNotEmpty ?? false) ? topic!.trim() : 'Chưa nêu chủ đề';
}

class _WaitingTime extends StatefulWidget {
  final WaitingRequest request;
  final TextStyle style;
  const _WaitingTime(this.request, this.style);

  @override
  State<_WaitingTime> createState() => _WaitingTimeState();
}

class _WaitingTimeState extends State<_WaitingTime> {
  late int _seconds = widget.request.waitingNow;
  late int _base = _seconds;
  int _baseTick = 0;
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    // Preserve the server's elapsed time while updating the display between queue reads.
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      setState(() => _seconds = _base + timer.tick - _baseTick);
    });
  }

  @override
  void didUpdateWidget(covariant _WaitingTime oldWidget) {
    super.didUpdateWidget(oldWidget);
    final now = widget.request.waitingNow;
    if (oldWidget.request.id != widget.request.id || now > _seconds) {
      _base = _seconds = now;
      _baseTick = _timer.tick;
    }
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text(
        '${_seconds ~/ 60} phút ${_seconds % 60} giây',
        style: widget.style,
      );
}

String _initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  final picked = parts.length == 1 ? parts : [parts[parts.length - 2], parts.last];
  return picked.map((p) => String.fromCharCode(p.runes.first)).join().toUpperCase();
}

String _filesText(int count) => count == 0 ? 'Không có' : 'Có, $count tệp';

/// Một dòng có nhãn: nhãn trái, giá trị phải. Cỡ chữ lớn hoặc khung hẹp thì nhãn nằm trên
/// giá trị. Không ghép nhiều thông tin bằng dấu chấm giữa.
class _Field extends StatelessWidget {
  final String label;
  final Widget value;
  const _Field(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    final labelText = Text(label, style: serif(13, color: T.n700, height: 1.4));
    final valueText = DefaultTextStyle.merge(style: serif(13.5, weight: FontWeight.w600, height: 1.4), child: value);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: LayoutBuilder(builder: (context, constraints) {
        final stacked = constraints.maxWidth < 280 || MediaQuery.textScalerOf(context).scale(13) > 13 * 1.3;
        if (stacked) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [labelText, const SizedBox(height: 2), valueText],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 120, child: labelText),
            const SizedBox(width: 8),
            Expanded(child: valueText),
          ],
        );
      }),
    );
  }
}

/// Tên đầy đủ + "32 tuổi, Nam" (178). Không biết tuổi/giới thì chỉ còn tên.
class _Who extends StatelessWidget {
  final WaitingRequest request;
  final double avatar;
  const _Who(this.request, {this.avatar = 44});
  @override
  Widget build(BuildContext context) {
    final r = request;
    final requester = r.declarations.requesterName;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Avatar(_initials(r.patientName), size: avatar, url: r.patientAvatarUrl),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(patientTitle(r.patientName), style: serif(16, weight: FontWeight.w700, height: 1.3)),
              FutureBuilder<PatientBrief?>(
                future: r.brief,
                builder: (_, snap) => switch (snap.data?.label) {
                  final label? => Text(label, style: serif(14, color: T.n700)),
                  null => const SizedBox.shrink(),
                },
              ),
              if (requester != null)
                Text('Hỏi hộ bởi $requester', style: serif(13, color: T.n700)),
            ],
          ),
        ),
      ],
    );
  }
}

/// Thẻ ca chờ: chủ đề, câu hỏi tóm tắt, thời gian chờ, ảnh toa. Một nút "Xem chi tiết".
class WaitingRequestCard extends StatelessWidget {
  final WaitingRequest request;
  final Key detailKey;
  final bool busy;
  final VoidCallback? onDetail;
  const WaitingRequestCard({
    super.key,
    required this.request,
    required this.detailKey,
    required this.onDetail,
    this.busy = false,
  });

  @override
  Widget build(BuildContext context) {
    final r = request;
    final note = r.note?.trim();
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      decoration: BoxDecoration(
        color: T.shell,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: T.n200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Who(r),
          const SizedBox(height: 12),
          Text(r.topicText, style: serif(16, weight: FontWeight.w700, height: 1.35)),
          const SizedBox(height: 4),
          Text(
            (note?.isNotEmpty ?? false) ? note! : 'Chưa có câu hỏi chi tiết',
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: serif(14, height: 1.5, color: (note?.isNotEmpty ?? false) ? T.n800 : T.n600),
          ),
          const SizedBox(height: 10),
          const Divider(height: 1, color: T.n200),
          const SizedBox(height: 4),
          _Field(
            'Thời gian chờ',
            _WaitingTime(r, serif(13.5, weight: FontWeight.w600, color: T.amber, tabular: true)),
          ),
          if (r.attachmentCount case final count?)
            _Field('Ảnh toa, tệp', Text(_filesText(count)))
          else if (r.attachmentCounter case final counter?)
            counter((count) => _Field('Ảnh toa, tệp', Text(_filesText(count)))),
          if (r.mode case final mode?) _Field('Hình thức', Text(mode)),
          if (r.declarations.allergies case final a?) _Field('Dị ứng', Text(a)),
          const SizedBox(height: 10),
          Btn.outline(
            busy ? 'Đang xử lý…' : 'Xem chi tiết',
            key: detailKey,
            busy: busy,
            onTap: onDetail,
          ),
        ],
      ),
    );
  }
}

/// Bản tóm tắt trước khi nhận. Trả [RequestDecision.accept] khi bấm "Nhận tư vấn".
Future<RequestDecision?> showWaitingRequestSummary(
  BuildContext context,
  WaitingRequest request, {
  required Key acceptKey,
  required Key rejectKey,
  bool canAccept = true,
  String? cannotAcceptReason,
}) =>
    showModalBottomSheet<RequestDecision>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: T.shell,
      builder: (context) => _Summary(
        request: request,
        acceptKey: acceptKey,
        rejectKey: rejectKey,
        canAccept: canAccept,
        cannotAcceptReason: cannotAcceptReason,
      ),
    );

class _Summary extends StatelessWidget {
  final WaitingRequest request;
  final Key acceptKey, rejectKey;
  final bool canAccept;
  final String? cannotAcceptReason;
  const _Summary({
    required this.request,
    required this.acceptKey,
    required this.rejectKey,
    required this.canAccept,
    this.cannotAcceptReason,
  });

  Widget _group(String title, List<Widget> children) => Padding(
        padding: const EdgeInsets.only(top: 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            microLabel(title),
            const SizedBox(height: 6),
            ...children,
          ],
        ),
      );

  /// Thiếu thông tin thì ghi rõ "Chưa khai báo" bằng nhãn hổ phách, không để trống.
  Widget _declared(String? value) => value == null
      ? const Align(alignment: Alignment.centerLeft, child: Pill('Chưa khai báo', bg: T.amberTint, fg: T.amber))
      : Text(value, style: serif(14, height: 1.5, color: T.n800));

  @override
  Widget build(BuildContext context) {
    final r = request;
    final d = r.declarations;
    final note = r.note?.trim();
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .9),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 8, 0),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: Text('Tóm tắt yêu cầu', style: serif(19, weight: FontWeight.w700)),
                      ),
                      Text('Đọc trước, rồi nhận tư vấn để mở trò chuyện',
                          style: serif(13, color: T.n700, height: 1.4)),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Đóng',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const PhosphorIcon(PhosphorIconsRegular.x, color: T.n700),
                ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _group('Người cần tư vấn', [
                    _Who(r, avatar: 48),
                  ]),
                  const SizedBox(height: 14),
                  const Divider(height: 1, color: T.n200),
                  _group('Câu hỏi', [
                    Text(r.topicText, style: serif(15, weight: FontWeight.w600, height: 1.4)),
                    const SizedBox(height: 4),
                    if (note?.isNotEmpty ?? false)
                      Text(note!, style: serif(14, height: 1.55, color: T.n800))
                    else
                      Text('Chưa có câu hỏi chi tiết', style: serif(14, color: T.n600)),
                  ]),
                  _group('Dị ứng', [_declared(d.allergies)]),
                  _group('Thuốc đang dùng', [_declared(d.medications)]),
                  _group('Bệnh nền liên quan', [_declared(d.conditions)]),
                  const SizedBox(height: 14),
                  const Divider(height: 1, color: T.n200),
                  const SizedBox(height: 8),
                  _Field('Thời gian chờ', _WaitingTime(r, serif(13.5, weight: FontWeight.w600, tabular: true))),
                  if (r.attachmentCount case final count?) ...[
                    _Field('Ảnh toa, tệp', Text(_filesText(count))),
                    if (count > 0) Text('Xem được sau khi nhận tư vấn.', style: serif(13, color: T.n700)),
                  ],
                  if (r.mode case final mode?) _Field('Hình thức', Text(mode)),
                  ?r.attachmentGallery,
                  footnote(r.footnote == null
                      ? 'Hồ sơ đầy đủ của người bệnh mở sau khi nhận tư vấn.'
                      : '${r.footnote} Hồ sơ đầy đủ của người bệnh mở sau khi nhận tư vấn.'),
                ],
              ),
            ),
          ),
          const Divider(height: 1, color: T.n200),
          Padding(
            padding: EdgeInsets.fromLTRB(20, 12, 20, 12 + MediaQuery.paddingOf(context).bottom),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!canAccept && cannotAcceptReason != null) ...[
                  Text(cannotAcceptReason!, style: serif(13, color: T.amber, weight: FontWeight.w600)),
                  const SizedBox(height: 8),
                ],
                Btn(
                  'Nhận tư vấn',
                  key: acceptKey,
                  onTap: canAccept ? () => Navigator.of(context).pop(RequestDecision.accept) : null,
                ),
                const SizedBox(height: 4),
                TextButton(
                  key: rejectKey,
                  style: TextButton.styleFrom(foregroundColor: T.red, minimumSize: const Size(48, 48)),
                  onPressed: () => Navigator.of(context).pop(RequestDecision.reject),
                  child: const Text('Từ chối yêu cầu'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
