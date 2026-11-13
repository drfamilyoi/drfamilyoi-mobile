// Group F — An toàn thuốc & Báo thức (screens 23–27).
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../features/ai/ai_chat_api.dart';
import '../../features/ai/ai_chat_controller.dart';
import '../../features/ai/medication_check.dart';
import '../../features/rx/medication_tasks.dart';
import '../design.dart';
import 'screens_ai.dart' show aiRichText, showAiLimitDialog;

const _adviceCaution = 'Có thể vẫn dùng được nhưng cần theo dõi — hỏi dược sĩ về liều và giờ uống.';

/// Lời khuyên theo mức độ và loại; mức lạ rơi về lời khuyên "cần lưu ý".
String _adviceFor(MedicationConflict c) {
  if (c.risk != 'HIGH') return _adviceCaution;
  return c.type == 'INTERACTION'
      ? 'Không tự dùng chung. Hỏi dược sĩ hoặc bác sĩ trước khi uống tiếp.'
      : 'Không tự dùng thuốc này. Hỏi dược sĩ hoặc bác sĩ trước.';
}

/// Câu hỏi cố định của "Giải thích thêm" cho một cặp tương tác (DFOI-318).
String explainPairQuestion(String a, String b) =>
    'Giải thích thêm về tương tác giữa $a và $b: vì sao hai thuốc này tương tác, '
    'nguy cơ cụ thể là gì và mình nên làm gì?';

/// "Giải thích thêm" (DFOI-318, AC14/AC15): hỏi trợ lý về một cặp, tính 1 tin nhắn, câu trả lời
/// hiện trong sheet và vào lịch sử trò chuyện. Hết lượt thì đóng sheet, hiện hộp thoại hết lượt;
/// kết quả kiểm tra bên dưới giữ nguyên.
Future<void> explainInteraction(BuildContext context, String a, String b, AiChatController chat) {
  final question = explainPairQuestion(a, b);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: T.ground,
    builder: (_) => _ExplainSheet(
      title: '$a – $b',
      ask: () => chat.explain(question),
      onExhausted: (e) {
        if (context.mounted) showAiLimitDialog(context, e.quota);
      },
    ),
  );
}

class _ExplainSheet extends StatefulWidget {
  final String title;
  final Future<AiReply> Function() ask;
  final void Function(AiQuotaExhaustedException) onExhausted;
  const _ExplainSheet({required this.title, required this.ask, required this.onExhausted});
  @override
  State<_ExplainSheet> createState() => _ExplainSheetState();
}

class _ExplainSheetState extends State<_ExplainSheet> {
  late Future<AiReply> _answer;

  @override
  void initState() {
    super.initState();
    _start();
  }

  /// Hỏi (lại). Hết lượt thì đóng sheet và để màn dưới hiện hộp thoại hết lượt (AC15).
  void _start() {
    final answer = widget.ask();
    _answer = answer;
    answer.then((_) {}, onError: (Object e) {
      if (e is! AiQuotaExhaustedException || !mounted || !identical(answer, _answer)) return;
      Navigator.of(context).pop();
      widget.onExhausted(e);
    });
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.8),
          child: SingleChildScrollView(
            key: const Key('explain-sheet'),
            padding: const EdgeInsets.fromLTRB(T.pageH, 20, T.pageH, 20),
            child: FutureBuilder<AiReply>(
              future: _answer,
              builder: (context, snap) {
                final done = snap.connectionState == ConnectionState.done;
                final ok = done && !snap.hasError;
                return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  microLabel('GIẢI THÍCH THÊM · TRỢ LÝ AI', color: T.green, size: 9.5),
                  const SizedBox(height: 6),
                  Text(widget.title, style: serif(16, weight: FontWeight.w600)),
                  const SizedBox(height: 12),
                  if (!done)
                    Text('Đang hỏi trợ lý…', style: serif(14, color: T.n600, italic: true))
                  else if (snap.hasError) ...[
                    Text('${snap.error}', style: serif(14, color: T.red, height: 1.5)),
                    const SizedBox(height: 10),
                    GhostButton('Thử lại', onTap: () => setState(_start)),
                  ] else
                    Text.rich(aiRichText(snap.data!.reply), style: serif(14, color: T.n900, height: 1.6)),
                  const InkRule(top: 12, bottom: 8),
                  Text(
                      ok
                          ? 'Nội dung do AI tạo, chỉ để tham khảo — không thay thế tư vấn của dược sĩ hay bác sĩ. '
                              'Câu trả lời đã được lưu vào lịch sử trò chuyện.'
                          : 'Nội dung do AI tạo, chỉ để tham khảo — không thay thế tư vấn của dược sĩ hay bác sĩ.',
                      style: serif(11, color: T.n600, height: 1.45)),
                ]);
              },
            ),
          ),
        ),
      );
}

/// Một mục (đã gộp, DFOI-287): hai vế nối bằng mũi tên, dòng cảnh báo, lời khuyên theo mức độ,
/// rồi mọi câu chuyên luận đã khớp và mọi nguồn (cặp tuyển chọn 044). Cặp tương tác thuốc–thuốc
/// có thêm "Giải thích thêm" khi có [chat] (DFOI-318).
Widget _conflictGroup(BuildContext context, MedicationCheck check, ConflictGroup g, AiChatController? chat) {
  final c = g.first;
  final other = switch (c.type) {
    'INTERACTION' => c.drugs.length > 1 ? check.label(c.drugs[1]) : '',
    'ALLERGY' => c.about == null ? 'Dị ứng' : 'Dị ứng ${c.about}',
    'DUPLICATE' => 'Cùng hoạt chất: ${c.evidence}',
    _ => c.about ?? '',
  };
  final tone = g.risk == 'HIGH' ? T.red : T.amber;
  return Container(
    padding: const EdgeInsets.symmetric(vertical: 14),
    decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300, width: 1))),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Flexible(child: Text(c.drugs.isEmpty ? '' : check.label(c.drugs.first), style: serif(15, weight: FontWeight.w600))),
        Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: PhosphorIcon(PhosphorIconsDuotone.arrowsLeftRight, size: 16, color: tone)),
        Flexible(child: Text(other, style: serif(15, weight: FontWeight.w600))),
      ]),
      const SizedBox(height: 6),
      Text(c.message.replaceFirst('⚠ ', ''), style: serif(13.5, color: T.n900, height: 1.5)),
      const SizedBox(height: 4),
      Text(_adviceFor(c), style: serif(12.5, weight: FontWeight.w600, color: tone, height: 1.45)),
      for (final e in g.evidence) ...[
        const SizedBox(height: 4),
        Text('Chuyên luận ghi: “$e”', style: serif(12.5, color: T.n700, italic: true, height: 1.5)),
      ],
      for (final s in g.sources) ...[
        const SizedBox(height: 4),
        Text('Nguồn: $s', style: serif(12, color: T.n700, height: 1.5)),
      ],
      if (chat != null && c.type == 'INTERACTION' && c.drugs.length > 1) ...[
        const SizedBox(height: 8),
        GestureDetector(
          key: Key('explain-${c.drugs[0]}-${c.drugs[1]}'),
          behavior: HitTestBehavior.opaque,
          onTap: () => explainInteraction(context, check.label(c.drugs[0]), check.label(c.drugs[1]), chat),
          child: Text('Giải thích thêm →', style: serif(13, weight: FontWeight.w600, color: T.green)),
        ),
      ],
    ]),
  );
}

/// Lưu ý thực phẩm (044): không chặn gì, chỉ để đọc.
List<Widget> _foods(MedicationCheck check) => [
      const SectionLabel('THỰC PHẨM CẦN LƯU Ý'),
      const InkRule(bottom: 0),
      for (final c in check.foods)
        Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300, width: 1))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(c.message.replaceFirst('⚠ ', ''), style: serif(13.5, color: T.n900, height: 1.5)),
            if (c.source.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('Nguồn: ${c.source}', style: serif(12, color: T.n700, height: 1.5)),
            ],
          ]),
        ),
    ];

/// S23 sau khi S19 đã lưu ([SavedWithNotes]): không xung đột, chỉ còn lưu ý thực phẩm. Lịch đã
/// lưu nên chỉ có "Xong".
Widget _savedWithNotes(BuildContext context, MedicationCheck check, [String? what]) {
  final name = what ?? (check.checked.isEmpty ? 'thuốc' : check.checked.first);
  return Screen(
    masthead: Masthead(kicker: 'LƯU Ý · UC-46', title: 'Lưu ý khi dùng thuốc', back: true, onBack: () => back(context)),
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Đã lưu lịch nhắc $name.', style: serif(16, weight: FontWeight.w600)),
            const SizedBox(height: 6),
            Text('Không thấy xung đột với dị ứng, bệnh nền hay các thuốc đang dùng. Còn vài lưu ý khi ăn uống:',
                style: serif(13, color: T.n700, height: 1.5)),
          ]),
        ),
        ..._foods(check),
        const InkRule(top: 10, bottom: 16),
        PrimaryButton('Xong', onTap: () => back(context)),
        const SizedBox(height: 16),
        Text('Lưu ý lấy từ tờ hướng dẫn sử dụng thuốc, chỉ để tham khảo — hỏi bác sĩ/dược sĩ khi cần.',
            style: serif(11, color: T.n600, height: 1.45)),
      ],
    ),
  );
}

/// The whole S22 prescription has conflicts (DFOI-343): nothing is saved yet. A HIGH conflict
/// (allergy, severe interaction) must be unticked or fixed; "Vẫn lưu cả lô" only shows when every
/// conflict is CAUTION.
Widget _batch(BuildContext context, BatchConflicts b, AiChatController? chat) {
  final check = b.check;
  final high = check.risk == 'HIGH';
  final tone = high ? T.red : T.amber;
  final involved = b.involved;
  void pop(BatchDecision d) => Navigator.of(context).pop(d);
  return Screen(
    masthead: Masthead(
      kicker: 'CẢNH BÁO · UC-46',
      title: 'Xung đột trong đơn thuốc',
      back: true,
      onBack: () => pop(BatchDecision.edit),
      accent: true,
    ),
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Panel(
          bg: high ? T.redTint : T.surface,
          border: tone,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Tag(high ? 'Mức độ cao' : 'Cần lưu ý', bg: tone, fg: T.ground),
              const SizedBox(width: 10),
              Flexible(child: Text('Chưa lưu thuốc nào', style: serif(13, weight: FontWeight.w600, color: high ? T.redDeep : tone))),
            ]),
            const SizedBox(height: 12),
            Text(
                involved.isEmpty
                    ? 'Đơn này có xung đột với hồ sơ hoặc các thuốc đang dùng.'
                    : 'Thuốc dính xung đột: ${involved.join(', ')}.',
                style: serif(15, weight: FontWeight.w600, color: high ? T.redDeeper : T.ink, height: 1.4)),
          ]),
        ),
        const SectionLabel('VÌ SAO'),
        const InkRule(bottom: 0),
        for (final g in groupConflicts(check.conflicts)) _conflictGroup(context, check, g, chat),
        if (check.foods.isNotEmpty) ..._foods(check),
        if (check.unverified.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text('Chưa đối chiếu được với dữ liệu thuốc: ${check.unverified.join(', ')}.',
              style: serif(12.5, color: T.n700, height: 1.5)),
        ],
        if (check.uncheckedProfile.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(uncheckedNote(check.uncheckedProfile), style: serif(12.5, color: T.n700, height: 1.5)),
        ],
        const InkRule(top: 10, bottom: 16),
        if (involved.isNotEmpty) ...[
          PrimaryButton('Bỏ chọn thuốc xung đột', onTap: () => pop(BatchDecision.untick)),
          const SizedBox(height: 12),
        ],
        SecondaryButton('Quay lại chỉnh sửa', onTap: () => pop(BatchDecision.edit)),
        const SizedBox(height: 12),
        SecondaryButton('Hỏi dược sĩ ngay', onTap: () => go(context, 's31')),
        if (!high) ...[
          const SizedBox(height: 12),
          SecondaryButton('Vẫn lưu cả lô', border: T.red, text: T.red, onTap: () => pop(BatchDecision.saveAnyway)),
        ],
        const SizedBox(height: 16),
        Text('Cảnh báo dựa trên chuyên luận và tờ hướng dẫn sử dụng thuốc trong dữ liệu của DrFamilyOi, chỉ để tham khảo — quyết định cuối cùng thuộc về bác sĩ/dược sĩ.',
            style: serif(11, color: T.n600, height: 1.45)),
      ],
    ),
  );
}

// 23 · Cảnh báo xung đột (Conflict alert) — red masthead. Nối POST /ai/medication-check
// (DFOI-42, DFOI-60): S19 mở màn này kèm MedicationCheck khi thuốc sắp lưu có xung đột
// (checkBeforeSaving). pop(true) = vẫn lưu, pop(false) = huỷ. Lưu xong mà còn lưu ý thực
// phẩm (044) thì S19 mở lại màn này với SavedWithNotes, chỉ để đọc.
// S22 (DFOI-343) mở với BatchConflicts cho cả đơn, trả BatchDecision.
class S23 extends StatelessWidget {
  /// Chỉ test truyền vào; app dùng [aiChat].
  final AiChatController? chat;
  const S23({super.key, this.chat});
  @override
  Widget build(BuildContext context) {
    final arg = ModalRoute.of(context)?.settings.arguments;
    if (arg is SavedWithNotes) return _savedWithNotes(context, arg.check, arg.what);
    if (arg is BatchConflicts) return _batch(context, arg, chat ?? aiChat);
    final hasCheck = arg is MedicationCheck;
    final check = arg is MedicationCheck ? arg : const MedicationCheck();
    final high = check.risk == 'HIGH';
    final tone = high ? T.red : T.amber;
    final name = check.checked.isEmpty ? '' : check.checked.first;
    return Screen(
      masthead: Masthead(
        kicker: 'CẢNH BÁO · UC-46',
        title: check.conflicts.any((c) => c.type == 'ALLERGY') ? 'Xung đột với tiền sử dị ứng' : 'Cần lưu ý trước khi dùng',
        back: true,
        onBack: () => Navigator.of(context).pop(false),
        accent: true,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!hasCheck)
            Text('Chưa có kết quả kiểm tra.', style: serif(14, color: T.n700))
          else
            Panel(
              bg: high ? T.redTint : T.surface,
              border: tone,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Tag(high ? 'Mức độ cao' : 'Cần lưu ý', bg: tone, fg: T.ground),
                  const SizedBox(width: 10),
                  Flexible(
                      child: Text(high ? 'Không nên dùng khi chưa hỏi dược sĩ' : 'Hỏi dược sĩ trước khi dùng',
                          style: serif(13, weight: FontWeight.w600, color: high ? T.redDeep : tone))),
                ]),
                const SizedBox(height: 12),
                Text(name, style: serif(16, weight: FontWeight.w600, color: high ? T.redDeeper : T.ink)),
              ]),
            ),
          if (hasCheck) ...[
            const SectionLabel('VÌ SAO'),
            const InkRule(bottom: 0),
            for (final g in groupConflicts(check.conflicts)) _conflictGroup(context, check, g, chat ?? aiChat),
            if (check.foods.isNotEmpty) ..._foods(check),
          ],
          if (check.unverified.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('Chưa đối chiếu được với dữ liệu thuốc: ${check.unverified.join(', ')}.',
                style: serif(12.5, color: T.n700, height: 1.5)),
          ],
          if (check.uncheckedProfile.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(uncheckedNote(check.uncheckedProfile), style: serif(12.5, color: T.n700, height: 1.5)),
          ],
          const InkRule(top: 10, bottom: 16),
          if (!hasCheck) ...[
            PrimaryButton('Xem tương tác đa thuốc', onTap: () => go(context, 's24')),
            const SizedBox(height: 12),
            SecondaryButton('Hỏi dược sĩ ngay', onTap: () => go(context, 's31')),
          ] else ...[
            PrimaryButton('Hỏi dược sĩ ngay', onTap: () => go(context, 's31')),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: SecondaryButton('Huỷ', onTap: () => Navigator.of(context).pop(false))),
              const SizedBox(width: 12),
              Expanded(
                  child: SecondaryButton('Vẫn lưu',
                      border: T.red, text: T.red, onTap: () => Navigator.of(context).pop(true))),
            ]),
          ],
          const SizedBox(height: 16),
          Text('Cảnh báo dựa trên chuyên luận và tờ hướng dẫn sử dụng thuốc trong dữ liệu của DrFamilyOi, chỉ để tham khảo — quyết định cuối cùng thuộc về bác sĩ/dược sĩ.',
              style: serif(11, color: T.n600, height: 1.45)),
        ],
      ),
    );
  }
}

// 24 · Tương tác đa thuốc (Interactions) — tóm tắt theo mức độ, rồi chi tiết theo nhóm. Nối
// POST /ai/medication-check không kèm tên (DFOI-60): BE kiểm mọi cặp thuốc đang
// dùng, cùng dị ứng và bệnh nền trong hồ sơ. Cảnh báo trùng được gộp (DFOI-287).
class S24 extends StatefulWidget {
  /// Chỉ test truyền vào.
  final MedicationCheckApi? api;
  final AiChatController? chat;
  const S24({super.key, this.api, this.chat});
  @override
  State<S24> createState() => _S24State();
}

class _S24State extends State<S24> {
  late final _api = widget.api ?? MedicationCheckApi();
  late Future<MedicationCheck> _check = _api.check();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<MedicationCheck>(
      future: _check,
      builder: (context, snap) {
        final check = snap.data;
        final names = check?.checked ?? const <String>[];
        final groups = check == null ? const <ConflictGroup>[] : groupConflicts(check.conflicts);
        final high = groups.where((g) => g.risk == 'HIGH').toList();
        final caution = groups.where((g) => g.risk != 'HIGH').toList();
        final allUnverified = names.isNotEmpty && names.every((n) => check!.unverified.contains(n));

        List<Widget> section(String label, Color color, List<ConflictGroup> list) => [
              SectionLabel(label, color: color),
              InkRule(bottom: 0, color: color),
              for (final g in list) _conflictGroup(context, check!, g, widget.chat ?? aiChat),
            ];

        return Screen(
          masthead: Masthead(
              kicker: 'TƯƠNG TÁC · UC-46',
              title: 'Tương tác đa thuốc',
              back: true,
              onBack: () => back(context),
              trailing: check == null ? null : '${names.length} THUỐC'),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (snap.connectionState != ConnectionState.done)
                Text('Đang kiểm tra các thuốc đang dùng…', style: serif(14, color: T.n600, italic: true))
              else if (snap.hasError) ...[
                Text('${snap.error}', style: serif(14, color: T.red, height: 1.5)),
                const SizedBox(height: 10),
                GhostButton('Thử lại', onTap: () => setState(() {
                      _check = _api.check();
                    })),
              ] else if (names.isEmpty)
                Text('Chưa có thuốc nào trong lịch. Thêm thuốc ở mục Thuốc của tôi để kiểm tra tương tác.',
                    style: serif(14, color: T.n700, height: 1.5))
              else ...[
                // 1 · Tóm tắt theo mức độ.
                if (groups.isEmpty)
                  // Không xanh: chỉ đối chiếu được những gì chuyên luận ghi (05/10 bắt được 8/25 cặp
                  // tương tác kinh điển), nên "không thấy" không phải "an toàn".
                  Panel(
                    bg: T.surface,
                    border: T.n400,
                    child: Text(
                        allUnverified
                            ? 'Chưa kiểm được thuốc nào: không tra được các thuốc này trong dữ liệu. '
                                'Hãy nhờ dược sĩ xem lại.'
                            : 'Không thấy tương tác hay xung đột nào trong dữ liệu chuyên luận của các thuốc đã kiểm — '
                                'chưa đủ để kết luận là an toàn. Dùng nhiều thuốc cùng lúc thì hãy nhờ dược sĩ xem lại.',
                        style: serif(13, color: T.n800, height: 1.5)),
                  )
                else
                  Panel(
                    bg: high.isNotEmpty ? T.redTint : T.surface,
                    border: high.isNotEmpty ? T.red : T.amber,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${high.length} mức cao · ${caution.length} cần lưu ý',
                          style: serif(16, weight: FontWeight.w600, color: high.isNotEmpty ? T.redDeep : T.ink)),
                    ]),
                  ),
                // 2 · Thuốc đã kiểm.
                const SectionLabel('ĐÃ KIỂM'),
                const InkRule(bottom: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final n in names)
                    check!.unverified.contains(n) ? Tag('$n · chưa kiểm', bg: T.n200, fg: T.n700) : Tag(n),
                ]),
                if (check!.unverified.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text('Chưa đối chiếu được với dữ liệu thuốc: ${check.unverified.join(', ')}.',
                      style: serif(12.5, color: T.n700, height: 1.5)),
                ],
                // 3 · Chi tiết, nặng trước.
                if (high.isNotEmpty) ...section('MỨC CAO', T.red, high),
                if (caution.isNotEmpty) ...section('CẦN LƯU Ý', T.amber, caution),
                if (check.uncheckedProfile.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(uncheckedNote(check.uncheckedProfile), style: serif(12.5, color: T.n700, height: 1.5)),
                ],
              ],
              const SizedBox(height: 20),
              PrimaryButton('Nhờ dược sĩ xem lại đơn', onTap: () => go(context, 's31')),
            ],
          ),
        );
      },
    );
  }
}

// 25 · Nhắc uống thuốc (Offline alarm) — full-bleed green. Một màn cho mọi liều đang reo
// (DFOI-278): liều đến sau gộp vào đây, từng thuốc có đã uống / bỏ qua (DFOI-312).
class S25 extends StatefulWidget {
  const S25({super.key});

  @override
  State<S25> createState() => _S25State();
}

class _S25State extends State<S25> {
  bool _started = false;
  bool _finished = false;
  bool _test = false;
  String _time = '';
  List<AlarmDose> _doses = const [];
  final _done = <String, String>{}; // payload → DoseStatus.taken | skipped
  final _busy = <String>{};
  SnoozeSettings _snooze = const SnoozeSettings();
  ModalRoute<dynamic>? _route;
  bool _snoozing = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _route = ModalRoute.of(context);
    // didChangeDependencies is the first safe place to read ModalRoute arguments.
    final arg = _route?.settings.arguments;
    final map = arg is Map ? arg : null;
    final drugName = map?['drug_name']?.toString() ?? map?['name']?.toString() ?? 'Metformin 500mg';
    var payload = map?['payload']?.toString() ?? '';
    // Nút thử chuông ở S18/S19 (và thẻ mẫu ở S14): không ghi nhật ký, không trừ kho.
    _test = map?['test'] == true || payload.isEmpty;
    if (payload.isEmpty) {
      final info = (map?['dose_info']?.toString() ?? '1 viên · Sau ăn').split('·');
      payload = MedicationTasks.testPayload(drugName,
          dose: info.first.trim(), note: info.length > 1 ? info[1].trim() : '');
    }
    _doses = MedicationTasks.alarmDoses(payload, fallbackName: drugName);
    _time = map?['time']?.toString() ?? (_doses.isNotEmpty && _doses.first.time.isNotEmpty ? _doses.first.time : _now());
    // Chuông thật đã reo từ native; nút thử thì S25 tự phát.
    if (_test) MedicationTasks.startAlarmAudio(drugName: drugName, payload: payload);
    MedicationTasks.isS25Open = true;
    MedicationTasks.s25Instance = this;
    MedicationTasks.setAlarmScreenOpen(true);
    MedicationTasks.incomingAlarm.addListener(_onIncoming);
    MedicationTasks.hardwareSnooze.addListener(_onHardwareSnooze);
    _loadSnooze();
  }

  static String _now() {
    final n = DateTime.now();
    return '${n.hour.toString().padLeft(2, '0')}:${n.minute.toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    MedicationTasks.incomingAlarm.removeListener(_onIncoming);
    MedicationTasks.hardwareSnooze.removeListener(_onHardwareSnooze);
    // A newer S25 may already be open (this one was replaced at startup): leave its flags alone.
    if (MedicationTasks.s25Instance == this) {
      MedicationTasks.s25Instance = null;
      MedicationTasks.isS25Open = false;
      MedicationTasks.setAlarmScreenOpen(false);
    }
    // Rời màn mà chưa xử lý (back): tắt chuông của các liều trên màn này, như trước đây.
    // Liều reo đến sau mà màn chưa thấy thì vẫn kêu. Taken off the stack by a navigation (S01 →
    // S14 at startup) is not leaving it: the alarm keeps ringing and S25 opens again.
    if (!_finished && !MedicationTasks.wasS25Removed(_route)) {
      MedicationTasks.resolveAlarm(_doses.map((d) => d.payload));
    }
    super.dispose();
  }

  Future<void> _loadSnooze() async {
    final s = await MedicationTasks.snoozeSettings(_pending.map((d) => d.payload));
    if (mounted) setState(() => _snooze = s);
  }

  List<AlarmDose> get _pending => [for (final d in _doses) if (!_done.containsKey(d.payload)) d];

  void _onIncoming() => _merge(MedicationTasks.incomingAlarm.value.split('\n'));

  void _merge(Iterable<String> payloads) {
    final have = {for (final d in _doses) d.payload};
    final fresh = payloads.where((p) => p.isNotEmpty && !have.contains(p));
    if (fresh.isEmpty || !mounted) return;
    setState(() => _doses = MedicationTasks.alarmDoses([...have, ...fresh].join('\n')));
    _loadSnooze();
  }

  Future<void> _take(AlarmDose d) async {
    if (_busy.contains(d.payload) || _done.containsKey(d.payload)) return;
    setState(() => _busy.add(d.payload));
    if (!_test) await MedicationTasks.takeAlarmDose(d);
    if (!mounted) return;
    setState(() {
      _busy.remove(d.payload);
      _done[d.payload] = DoseStatus.taken;
    });
    if (_pending.isEmpty) await _close('Đã ghi nhận uống thuốc', _doses.map((d) => d.payload));
  }

  Future<void> _skip(AlarmDose d) async {
    if (_busy.contains(d.payload) || _done.containsKey(d.payload)) return;
    setState(() => _busy.add(d.payload));
    try {
      if (!_test) await MedicationTasks.skipAlarmDose(d);
      if (!mounted) return;
      setState(() => _done[d.payload] = DoseStatus.skipped);
    } catch (_) {
      toast('Cần có mạng để bỏ qua liều này', error: true);
    } finally {
      if (mounted) setState(() => _busy.remove(d.payload));
    }
    if (mounted && _pending.isEmpty) await _close('Đã ghi nhận', _doses.map((d) => d.payload));
  }

  Future<void> _takeAll() async {
    final pending = _pending;
    setState(() => _busy.addAll(pending.map((d) => d.payload)));
    for (final d in pending) {
      if (!_test) await MedicationTasks.takeAlarmDose(d);
      _done[d.payload] = DoseStatus.taken;
    }
    if (!mounted) return;
    setState(() => _busy.clear());
    await _close('Đã ghi nhận uống thuốc', _doses.map((d) => d.payload));
  }

  /// Volume/power button (DFOI-395): only when the snooze button itself would be usable;
  /// otherwise the alarm keeps ringing, as on the native ring screen.
  void _onHardwareSnooze() {
    if (_finished || !mounted || MedicationTasks.s25Instance != this) return;
    if (_snoozing || !_snooze.enabled || !_snooze.canSnooze || _pending.isEmpty || _busy.isNotEmpty) return;
    _snoozing = true;
    _snoozeNow().whenComplete(() => _snoozing = false);
  }

  Future<void> _snoozeNow() async {
    if (!await MedicationTasks.snoozeAlarm(_pending.map((d) => d.payload))) {
      toast('Đã hết lượt nhắc lại', error: true);
      _loadSnooze();
      return;
    }
    await _close(_snooze.label.replaceFirst('Nhắc lại', 'Sẽ nhắc lại'), _done.keys);
  }

  /// Chuông chỉ tắt cho các liều [handled]. Có liều reo đến mà màn chưa kịp thấy thì ở lại
  /// và hiện thêm liều đó, không đóng màn trong lúc chuông còn kêu.
  Future<void> _close(String message, Iterable<String> handled) async {
    final rest = await MedicationTasks.resolveAlarm(handled.toList());
    final have = {for (final d in _doses) d.payload};
    if (rest.any((p) => !have.contains(p))) {
      _merge(rest);
      return;
    }
    _finished = true;
    if (!mounted) return;
    toast(message);
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      goRoot(context, 's14');
    }
  }

  Widget _row(AlarmDose d) {
    final status = _done[d.payload];
    final busy = _busy.contains(d.payload);
    final dim = status == DoseStatus.skipped;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0x33FFFFFF)))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Dấu chấm một cột riêng: tên dài xuống dòng vẫn thẳng hàng sau dấu chấm.
          SizedBox(width: 22, child: Text('•', style: serif(20, weight: FontWeight.w600, color: dim ? T.greenMid3 : T.ground, height: 1.15))),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(d.name, style: serif(18, weight: FontWeight.w600, color: dim ? T.greenMid3 : T.ground, height: 1.3)),
                if (d.meta.isNotEmpty || status == null) const SizedBox(height: 4),
                Wrap(spacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  if (d.dose.isNotEmpty || d.note.isNotEmpty)
                    Text.rich(TextSpan(children: [
                      if (d.dose.isNotEmpty) TextSpan(text: d.dose, style: serif(14, weight: FontWeight.w600, color: dim ? T.greenMid3 : T.ground)),
                      if (d.dose.isNotEmpty && d.note.isNotEmpty) TextSpan(text: ' · ', style: serif(14, color: T.greenMid3)),
                      if (d.note.isNotEmpty) TextSpan(text: d.note.toLowerCase(), style: serif(14, color: T.greenMid3)),
                    ])),
                  if (status == DoseStatus.skipped)
                    Text('Đã bỏ qua', style: serif(13, color: T.greenMid3))
                  else if (status == null)
                    GestureDetector(
                      onTap: busy ? null : () => _skip(d),
                      child: Text('Bỏ qua', style: serif(13, color: T.greenMid3, decoration: TextDecoration.underline)),
                    ),
                ]),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Semantics(
            button: true,
            label: status == DoseStatus.taken ? 'Đã uống ${d.name}' : 'Đánh dấu đã uống ${d.name}',
            child: GestureDetector(
              onTap: busy || status != null ? null : () => _take(d),
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: status == DoseStatus.taken ? T.ground : Colors.transparent,
                  border: Border.all(color: status == DoseStatus.taken ? T.ground : const Color(0x88FFFFFF), width: 1.5),
                ),
                child: busy
                    ? const Padding(padding: EdgeInsets.all(8), child: CircularProgressIndicator(strokeWidth: 2, color: T.ground))
                    : status == DoseStatus.taken
                        ? PhosphorIcon(PhosphorIconsBold.check, size: 18, color: T.green)
                        : status == DoseStatus.skipped
                            ? PhosphorIcon(PhosphorIconsBold.minus, size: 18, color: T.greenMid3)
                            : null,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pending = _pending;
    return Scaffold(
      backgroundColor: T.green,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 28),
              microLabel('Nhắc uống thuốc', color: T.greenMid3),
              const SizedBox(height: 12),
              Text(_time, style: serif(64, weight: FontWeight.w600, height: 0.95, spacing: -2, color: T.ground)),
              const SizedBox(height: 18),
              Container(height: 1, color: const Color(0x33FFFFFF)),
              const SizedBox(height: 18),
              Text('Đã đến giờ uống thuốc', style: serif(15, color: T.greenMid3)),
              const SizedBox(height: 6),
              Text(alarmHeadline(_doses), style: serif(28, weight: FontWeight.w600, color: T.ground, height: 1.1)),
              const SizedBox(height: 14),
              Container(height: 1, color: const Color(0x33FFFFFF)),
              Expanded(child: ListView(padding: EdgeInsets.zero, children: [for (final d in _doses) _row(d)])),
              const SizedBox(height: 16),
              PrimaryButton(pending.length > 1 ? 'Tôi đã uống tất cả' : 'Tôi đã uống', color: T.ground, textColor: T.green,
                  onTap: pending.isEmpty || _busy.isNotEmpty ? null : _takeAll),
              if (_snooze.enabled && _snooze.canSnooze) ...[
                const SizedBox(height: 12),
                SecondaryButton(_snooze.label, border: const Color(0x55FFFFFF), text: T.ground,
                    onTap: pending.isEmpty || _busy.isNotEmpty ? null : _snoozeNow),
              ],
              const SizedBox(height: 14),
              Text('Chạm vào ô tròn để đánh dấu từng thuốc. Người nhà sẽ được báo nếu bạn không uống sau 30 phút.',
                  style: serif(11.5, color: T.greenMid3, height: 1.45)),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }
}

// 26 · Nhắc mua thêm thuốc (Refill).
class S26 extends StatefulWidget {
  const S26({super.key});
  @override
  State<S26> createState() => _S26State();
}

class _S26State extends State<S26> {
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final data = await MedicationTasks.fetchRefillStatus();
      if (mounted) setState(() { _items = data; _loading = false; });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _showUpdateDialog(Map<String, dynamic> med) async {
    final unit = med['unit']?.toString() ?? 'viên';
    final ctrl = TextEditingController(text: fmtQty((med['stock_quantity'] as num?) ?? 0));
    final updated = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Cập nhật số còn lại: ${med['name']}', style: serif(16, weight: FontWeight.w600)),
        content: TextField(
          controller: ctrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: 'Số còn lại ($unit)', border: const OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Huỷ')),
          TextButton(
            onPressed: () async {
              final val = parseQty(ctrl.text);
              if (val != null && val >= 0) {
                await MedicationTasks.updateStockQuantity(med['id'], val);
                if (ctx.mounted) Navigator.pop(ctx, true);
              }
            },
            child: const Text('Lưu'),
          ),
        ],
      ),
    );
    if (updated == true) {
      toast('Đã cập nhật số lượng thuốc');
      _load();
    }
  }

  Widget _drug(Map<String, dynamic> med) {
    final stock = (med['stock_quantity'] as num?) ?? 0;
    final perDay = med['doses_per_day'] as int? ?? 1;
    final amount = (med['amount'] as num?) ?? 1;
    final unit = med['unit']?.toString() ?? 'viên';
    // Mỗi ngày dùng hết amount × số lần: 2 viên/lần × 2 lần là 4 viên/ngày, không phải 2.
    final perDayUse = amount * perDay;
    final daysLeft = perDayUse > 0 ? (stock / perDayUse).floor() : stock.floor();
    final fill = (daysLeft / 30).clamp(0.0, 1.0);
    final urgent = daysLeft <= 5;
    final barColor = urgent ? T.red : T.green;
    return GestureDetector(
      onTap: () => _showUpdateDialog(med),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300, width: 1))),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(child: Text(med['name'] ?? '', style: serif(15.5, weight: FontWeight.w600))),
              Text('Còn $daysLeft ngày', style: serif(13, weight: FontWeight.w600, color: urgent ? T.red : T.green)),
            ]),
            const SizedBox(height: 8),
            Stack(children: [
              Container(height: 4, color: T.n200),
              FractionallySizedBox(widthFactor: fill, child: Container(height: 4, color: barColor)),
            ]),
            const SizedBox(height: 6),
            Row(children: [
              Text('${fmtQty(stock)} $unit · ${fmtQty(amount)} $unit × $perDay lần/ngày', style: serif(12, color: T.n600)),
              const Spacer(),
              Text('Chạm để sửa', style: serif(11, color: T.green, weight: FontWeight.w600)),
            ]),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Screen(
      masthead: Masthead(kicker: 'NHẮC MUA THÊM · UC-40', title: 'Nhắc mua thêm thuốc', back: true, onBack: () => go(context, 's18')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_loading)
            const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()))
          else if (_items.isEmpty)
            Padding(padding: const EdgeInsets.symmetric(vertical: 20), child: Text('Không có thuốc nào cần nhắc.', style: serif(14, color: T.n600)))
          else
            for (final med in _items) _drug(med),
          const SizedBox(height: 20),
          const ToggleRow(title: 'Nhắc trước khi hết', rationale: '3 ngày trước khi hết thuốc.', value: true),
          const SizedBox(height: 20),
          PrimaryButton('Tìm nhà thuốc gần đây', onTap: () => go(context, 's36')),
          const SizedBox(height: 6),
          GhostButton(
            'Cập nhật số viên còn lại',
            onTap: () {
              if (_items.isNotEmpty) {
                _showUpdateDialog(_items.first);
              } else {
                toast('Không có thuốc nào để cập nhật');
              }
            },
          ),
        ],
      ),
    );
  }
}

/// Câu S27 gửi trợ lý. BE tự thêm các thuốc đang dùng vào lượt tra đầu và đưa lịch
/// (liều, giờ, bữa ăn) vào prompt; prompt có luật "giải thích lần lượt từng thuốc".
const explainQuestion = 'Giải thích giúp mình từng thuốc mình đang dùng: thuốc để làm gì và cách dùng theo lịch.';

// 27 · AI giải thích đơn (DFOI-57). Một câu hỏi cố định tới POST /ai/chat; không vào
// lịch sử trò chuyện. "Hỏi thêm AI" mở S28 cho câu hỏi tiếp.
class S27 extends StatefulWidget {
  /// Chỉ test truyền vào.
  final AiChatApi? api;
  final AiChatController? chat;
  const S27({super.key, this.api, this.chat});
  @override
  State<S27> createState() => _S27State();
}

class _S27State extends State<S27> {
  late final _api = widget.api ?? AiChatApi();
  late Future<AiReply> _reply = _ask();

  /// Tính 1 tin nhắn như mọi tin (DFOI-318); hết lượt thì hiện hộp thoại hết lượt.
  Future<AiReply> _ask() async {
    try {
      return await _api.send(const [AiTurn.user(explainQuestion)]);
    } on AiQuotaExhaustedException catch (e) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) showAiLimitDialog(context, e.quota);
      });
      rethrow;
    } finally {
      (widget.chat ?? aiChat).refreshQuota();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Screen(
      masthead: Masthead(kicker: 'GIẢI THÍCH ĐƠN · UC-43', title: 'AI giải thích đơn', back: true, onBack: () => back(context)),
      body: FutureBuilder<AiReply>(
        future: _reply,
        builder: (context, snap) {
          final r = snap.data;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Panel(
                bg: T.greenTint,
                border: T.green,
                child: Row(children: [
                  PhosphorIcon(PhosphorIconsDuotone.sparkle, size: 20, color: T.green),
                  const SizedBox(width: 10),
                  Expanded(
                      child: Text('Giải thích các thuốc đang có trong lịch nhắc của bạn.',
                          style: serif(13, color: T.n800, height: 1.45))),
                ]),
              ),
              const SizedBox(height: 14),
              if (snap.connectionState != ConnectionState.done)
                Text('Đang tra dữ liệu thuốc…', style: serif(14, color: T.n600, italic: true))
              else if (snap.hasError) ...[
                Text('${snap.error}', style: serif(14, color: T.red, height: 1.5)),
                const SizedBox(height: 10),
                GhostButton('Thử lại', onTap: () => setState(() {
                  _reply = _ask();
                })),
              ] else ...[
                if (r!.risk != 'NONE') ...[
                  Tag(r.risk == 'HIGH' ? 'Nguy cơ cao' : 'Cần thận trọng', bg: r.risk == 'HIGH' ? T.red : T.amber, fg: T.ground),
                  const SizedBox(height: 10),
                ],
                Text.rich(aiRichText(r.reply), style: serif(14.5, color: T.n900, height: 1.6)),
                if (r.citations.isNotEmpty) ...[
                  const SectionLabel('TRÍCH DẪN NGUỒN'),
                  const InkRule(bottom: 10),
                  for (final c in r.citations)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(c.label, style: serif(12.5, color: T.n800, height: 1.5)),
                    ),
                ],
              ],
              const InkRule(top: 10, bottom: 10),
              // AC3: luôn hiện, kể cả lúc đang tải hay lỗi.
              Text('Nội dung do AI tạo, chỉ để tham khảo — không thay thế tư vấn của dược sĩ hay bác sĩ.',
                  style: serif(11, color: T.n600, height: 1.45)),
              const SizedBox(height: 16),
              Row(children: [
                Expanded(child: PrimaryButton('Hỏi thêm AI', onTap: () => go(context, 's28'))),
                if (r?.askPharmacist ?? false) ...[
                  const SizedBox(width: 12),
                  Expanded(child: SecondaryButton('Gặp dược sĩ', onTap: () => go(context, 's31'))),
                ],
              ]),
            ],
          );
        },
      ),
    );
  }
}
