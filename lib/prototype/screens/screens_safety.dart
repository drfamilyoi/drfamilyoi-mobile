// Group F — An toàn thuốc & Báo thức (screens 23–27).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../features/ai/ai_chat_api.dart';
import '../../features/ai/ai_chat_controller.dart';
import '../../features/ai/medication_check.dart';
import '../../features/rx/medication_tasks.dart';
import '../design.dart';
import 'screens_ai.dart' show aiRichText, showAiLimitDialog;
import '../../features/profile/profile_service.dart' show myGivenName;
import '../../prototype_v2/design.dart' show Slot;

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
      chat: chat,
      ask: () => chat.explain(question),
      onExhausted: (e) {
        if (context.mounted) showAiLimitDialog(context, e.quota);
      },
    ),
  );
}

class _ExplainSheet extends StatefulWidget {
  final String title;
  final AiChatController chat;
  final Future<AiReply> Function() ask;
  final void Function(AiQuotaExhaustedException) onExhausted;
  const _ExplainSheet({required this.title, required this.chat, required this.ask, required this.onExhausted});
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
                    'Nội dung do AI tạo, chỉ để tham khảo — không thay thế tư vấn của dược sĩ hay bác sĩ.',
                    style: serif(11, color: T.n600, height: 1.45),
                  ),
                  if (ok)
                    ListenableBuilder(
                      listenable: widget.chat,
                      builder: (context, _) {
                        if (!widget.chat.historyPending(snap.data!)) {
                          return const Text('Câu trả lời đã được lưu vào lịch sử trò chuyện.');
                        }
                        if (!widget.chat.historySaveFailed) return const Text('Đang lưu vào lịch sử…');
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Câu trả lời chưa lưu vào lịch sử.'),
                            TextButton(onPressed: widget.chat.retryHistorySave, child: const Text('Thử lưu lại')),
                          ],
                        );
                      },
                    ),
                ]);
              },
            ),
          ),
        ),
      );
}

/// Một cảnh báo đã gộp, kèm chuyên luận, nguồn và đường mở giải thích nếu có.
Widget _conflictGroup(
  BuildContext context,
  MedicationCheck check,
  ConflictGroup group,
  AiChatController? chat, {
  bool compact = false,
}) {
  final conflict = group.first;
  final drugs = conflict.drugs.map(check.label).toList();
  final other = switch (conflict.type) {
    'ALLERGY' => conflict.about == null ? 'Dị ứng' : 'Dị ứng ${conflict.about}',
    'DUPLICATE' => 'Cùng hoạt chất: ${conflict.evidence}',
    'INTERACTION' => '',
    _ => conflict.about ?? '',
  };
  final high = group.risk == 'HIGH';
  final tone = high ? T.red : T.amber;
  final curated = group.sources.isNotEmpty;
  final names = conflict.type == 'INTERACTION'
      ? drugs
      : [if (drugs.isNotEmpty) drugs.first, if (other.isNotEmpty) other];
  final references = <Widget>[
    for (final evidence in group.evidence)
      if (conflict.type != 'DUPLICATE' || evidence != conflict.evidence)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            'Chuyên luận ghi: “$evidence”',
            style: serif(14, color: T.n700, height: 1.5),
          ),
        ),
    for (final source in group.sources)
      Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(
          'Nguồn: $source',
          style: serif(13, color: T.n700, height: 1.5),
        ),
      ),
    if (curated)
      Text(
        'Chưa được dược sĩ duyệt',
        style: serif(13, weight: FontWeight.w600),
      ),
  ];
  return Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: ShellCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!compact) ...[
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Tag(
                  high ? 'Mức cao' : 'Cần lưu ý',
                  bg: high ? T.redTint : T.amberTint,
                  fg: tone,
                ),
                Text(
                  curated ? 'Cặp tuyển chọn' : 'Theo chuyên luận',
                  style: serif(13, color: T.n700),
                ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          for (final (index, name) in names.indexed) ...[
            if (index > 0) const SizedBox(height: 3),
            Text(
              name,
              style: serif(
                16,
                weight: index == 0 ? FontWeight.w700 : FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 9),
          Text(
            conflict.message.replaceFirst('⚠ ', ''),
            style: serif(15, height: 1.45),
          ),
          const SizedBox(height: 8),
          Text(
            _adviceFor(conflict),
            style: serif(
              14,
              weight: FontWeight.w600,
              color: tone,
              height: 1.45,
            ),
          ),
          if (references.isNotEmpty)
            if (compact)
              ExpansionTile(
                title: Text(
                  'Căn cứ và nguồn',
                  style: serif(14, weight: FontWeight.w600),
                ),
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(bottom: 4),
                expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                shape: const Border(),
                collapsedShape: const Border(),
                children: references,
              )
            else ...[
              const SizedBox(height: 9),
              ...references,
            ],
          if (chat != null &&
              conflict.type == 'INTERACTION' &&
              conflict.drugs.length > 1)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                key: Key('explain-${conflict.drugs[0]}-${conflict.drugs[1]}'),
                onPressed: () =>
                    explainInteraction(context, drugs[0], drugs[1], chat),
                child: const Text('Giải thích thêm'),
              ),
            ),
        ],
      ),
    ),
  );
}

/// Lưu ý thực phẩm (044): không chặn gì, chỉ để đọc.
List<Widget> _foods(MedicationCheck check) => [
      const SizedBox(height: 4),
      ShellCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(PhosphorIconsRegular.forkKnife, size: 22, color: T.green),
            const SizedBox(width: 8),
            Expanded(child: Text('Lưu ý thực phẩm', style: serif(18, weight: FontWeight.w600))),
          ]),
          for (final c in check.foods) ...[
            const SizedBox(height: 10),
            Text(c.message.replaceFirst('⚠ ', ''), style: serif(15, height: 1.5)),
            if (c.source.isNotEmpty) Text('Nguồn: ${c.source}', style: serif(13, color: T.n700, height: 1.5)),
          ],
        ]),
      ),
    ];

Widget _closeHeader(BuildContext context, String title, VoidCallback onClose) => Padding(
      padding: const EdgeInsets.fromLTRB(T.pageH, 12, T.pageH, 8),
      child: Row(children: [
        Expanded(child: Text(title, style: titleStyle)),
        RoundIconButton(PhosphorIconsRegular.x, tooltip: 'Đóng', onTap: onClose),
      ]),
    );

Widget _note(String text) => Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Text(text, style: serif(14, color: T.n700, height: 1.5)),
    );

/// S23 sau khi S19 đã lưu ([SavedWithNotes]): không xung đột, chỉ còn lưu ý thực phẩm. Lịch đã
/// lưu nên chỉ có "Xong".
Widget _savedWithNotes(BuildContext context, MedicationCheck check, [String? what]) {
  final name = what ?? (check.checked.isEmpty ? 'thuốc' : check.checked.first);
  return Screen(
    masthead: _closeHeader(context, 'Lưu ý khi dùng', () => back(context)),
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(PhosphorIconsRegular.checkCircle, size: 26, color: T.green),
            const SizedBox(height: 8),
            Text('Đã lưu lịch nhắc $name.', style: serif(18, weight: FontWeight.w600)),
            const SizedBox(height: 6),
            Text('Không thấy xung đột với dị ứng, bệnh nền hay các thuốc đang dùng. Còn vài lưu ý khi ăn uống:',
                style: serif(15, color: T.n700, height: 1.5)),
          ]),
        ),
        const SizedBox(height: 16),
        ..._foods(check),
        const SizedBox(height: 20),
        PrimaryButton('Xong', onTap: () => back(context)),
        _note('Lưu ý lấy từ tờ hướng dẫn sử dụng thuốc, chỉ để tham khảo — hỏi bác sĩ/dược sĩ khi cần.'),
      ],
    ),
  );
}

/// Cả đơn S22 có xung đột: chưa thuốc nào được lưu. HIGH (dị ứng, tương tác nặng) thì phải bỏ chọn
/// hoặc sửa thuốc đó; chỉ khi mọi xung đột là CAUTION mới có "Vẫn lưu cả lô".
Widget _batch(BuildContext context, BatchConflicts b, AiChatController? chat) {
  final check = b.check;
  final high = check.risk == 'HIGH';
  final involved = b.involved;
  void pop(BatchDecision d) => Navigator.of(context).pop(d);
  return Screen(
    masthead: _closeHeader(context, 'Xung đột', () => pop(BatchDecision.edit)),
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(color: high ? T.redTint : T.amberTint, borderRadius: BorderRadius.circular(T.cardRadius)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Icon(PhosphorIconsRegular.warningCircle, size: 28, color: high ? T.red : T.amber),
              const ClinicalIllustration(ClinicalArt.medication, size: 48),
            ]),
            const SizedBox(height: 10),
            Text('Chưa lưu thuốc nào', style: serif(19, weight: FontWeight.w700, height: 1.3)),
            const SizedBox(height: 6),
            Text(
                involved.isEmpty
                    ? 'Đơn này có xung đột với hồ sơ hoặc các thuốc đang dùng.'
                    : 'Thuốc dính xung đột: ${involved.join(', ')}.',
                style: serif(15, color: T.n800, height: 1.5)),
          ]),
        ),
        const SizedBox(height: 16),
        for (final g in groupConflicts(check.conflicts)) _conflictGroup(context, check, g, chat),
        if (check.foods.isNotEmpty) ..._foods(check),
        if (check.unverified.isNotEmpty)
          _note('Chưa đối chiếu được với dữ liệu thuốc: ${check.unverified.join(', ')}.'),
        if (check.uncheckedProfile.isNotEmpty) _note(uncheckedNote(check.uncheckedProfile)),
        const SizedBox(height: 20),
        // Always offer a way out: when no conflict names a drug of the batch (the server matched it by active
        // ingredient), S22 unticks the whole batch, so a HIGH conflict never reopens this screen on every save.
        PrimaryButton(involved.isEmpty ? 'Bỏ chọn cả lô' : 'Bỏ chọn thuốc xung đột',
            onTap: () => pop(BatchDecision.untick)),
        const SizedBox(height: 10),
        SecondaryButton('Quay lại chỉnh sửa', onTap: () => pop(BatchDecision.edit)),
        const SizedBox(height: 10),
        SecondaryButton('Hỏi dược sĩ', onTap: () => go(context, 's31')),
        if (!high) GhostButton('Vẫn lưu cả lô', text: T.red, onTap: () => pop(BatchDecision.saveAnyway)),
        _note('Cảnh báo dựa trên chuyên luận và tờ hướng dẫn sử dụng thuốc trong dữ liệu của DrFamilyOi, chỉ để tham khảo — '
            'quyết định cuối cùng thuộc về bác sĩ/dược sĩ.'),
      ],
    ),
  );
}

// 23 · Cảnh báo xung đột (Conflict alert). Nối POST /ai/medication-check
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
    final allergy = check.conflicts.any((c) => c.type == 'ALLERGY');
    final name = check.checked.isEmpty ? '' : check.checked.first;
    return Screen(
      masthead: _closeHeader(context, 'Xung đột', () => Navigator.of(context).pop(false)),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!hasCheck)
            Panel(bg: T.shell, child: Text('Chưa có kết quả kiểm tra.', style: serif(16, color: T.n700)))
          else
            ClinicalSpotlight(
              tint: high ? T.redTint2 : T.amberTint,
              padding: const EdgeInsets.all(20),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  ClinicalGlyph(PhosphorIconsRegular.warningCircle,
                      tint: high ? T.redTint : T.amberTint, ink: high ? T.red : T.amber, size: 48),
                  const ClinicalIllustration(ClinicalArt.medication, size: 48),
                ]),
                const SizedBox(height: 10),
                Text(allergy ? 'Thuốc này xung đột với tiền sử dị ứng' : 'Các thuốc này có thể tương tác',
                    style: serif(20, weight: FontWeight.w600, height: 1.3, color: high ? T.redDeep : T.amber)),
                const SizedBox(height: 6),
                Text(
                    high
                        ? '$name: không nên dùng khi chưa hỏi dược sĩ.'
                        : '$name: hỏi dược sĩ trước khi dùng.',
                    style: serif(15, color: T.n800, height: 1.5)),
              ]),
            ),
          if (hasCheck) ...[
            const SizedBox(height: 16),
            for (final g in groupConflicts(check.conflicts)) _conflictGroup(context, check, g, chat ?? aiChat),
            if (check.foods.isNotEmpty) ..._foods(check),
          ],
          if (check.unverified.isNotEmpty)
            _note('Chưa đối chiếu được với dữ liệu thuốc: ${check.unverified.join(', ')}.'),
          if (check.uncheckedProfile.isNotEmpty) _note(uncheckedNote(check.uncheckedProfile)),
          const SizedBox(height: 20),
          if (!hasCheck) ...[
            PrimaryButton('Xem tương tác đa thuốc', onTap: () => go(context, 's24')),
            const SizedBox(height: 10),
            SecondaryButton('Hỏi dược sĩ', onTap: () => go(context, 's31')),
          ] else ...[
            PrimaryButton('Hỏi dược sĩ', onTap: () => go(context, 's31')),
            const SizedBox(height: 10),
            SecondaryButton('Huỷ, không lưu', onTap: () => Navigator.of(context).pop(false)),
            GhostButton('Vẫn lưu', text: T.red, onTap: () => Navigator.of(context).pop(true)),
          ],
          _note('Cảnh báo dựa trên chuyên luận và tờ hướng dẫn sử dụng thuốc trong dữ liệu của DrFamilyOi, chỉ để tham khảo — '
              'quyết định cuối cùng thuộc về bác sĩ/dược sĩ.'),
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

  Widget _summary(MedicationCheck check, int high, int caution) {
    final names = check.checked;
    final allUnverified =
        names.isNotEmpty && names.every(check.unverified.contains);
    final text = names.isEmpty
        ? 'Chưa có thuốc nào trong lịch. Thêm thuốc ở mục Thuốc của tôi để kiểm tra tương tác.'
        : allUnverified
        ? 'Chưa kiểm được thuốc nào: không tra được các thuốc này trong dữ liệu. Hãy nhờ dược sĩ xem lại.'
        : 'Không thấy tương tác hay xung đột trong dữ liệu chuyên luận của các thuốc đã kiểm. '
              'Kết quả này chưa đủ để kết luận là an toàn.';
    final hasWarnings = high + caution > 0;
    final tone = high > 0
        ? T.redDeep
        : caution > 0
        ? T.amber
        : T.ink;
    return ClinicalSpotlight(
      tint: high > 0
          ? T.redTint
          : caution > 0
          ? T.amberTint
          : T.infoTint,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Kết quả kiểm tra',
                  style: serif(18, weight: FontWeight.w700),
                ),
                if (names.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Text(
                    '${names.length} thuốc',
                    style: serif(14, color: T.n700),
                  ),
                ],
                const SizedBox(height: 8),
                if (hasWarnings) ...[
                  if (high > 0)
                    Text(
                      '$high mức cao',
                      style: serif(15, color: tone, weight: FontWeight.w700),
                    ),
                  if (caution > 0)
                    Text(
                      '$caution cần lưu ý',
                      style: serif(15, color: T.amber, weight: FontWeight.w600),
                    ),
                ] else
                  Text(text, style: serif(14, color: T.n800, height: 1.45)),
                if (check.unverified.isNotEmpty && (!allUnverified || hasWarnings)) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Chưa đối chiếu được ${check.unverified.length} thuốc.',
                    style: serif(13, color: T.n700, height: 1.45),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
          ClinicalIllustration(
            hasWarnings
                ? ClinicalArt.medicationWarning
                : ClinicalArt.medication,
            size: 60,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Screen(
    backdropTint: T.infoTint,
    masthead: Masthead(
      kicker: '',
      title: 'Tương tác thuốc',
      back: true,
      onBack: () => back(context),
    ),
    body: FutureBuilder<MedicationCheck>(
      future: _check,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return ShellCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Đang kiểm tra các thuốc đang dùng…',
                  style: serif(14, color: T.n700),
                ),
                const SizedBox(height: 12),
                const LinearProgressIndicator(),
              ],
            ),
          );
        }
        if (snap.hasError) {
          return ShellCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  liveRegion: true,
                  child: Text(
                    '${snap.error}',
                    style: serif(14, color: T.red, height: 1.5),
                  ),
                ),
                const SizedBox(height: 10),
                SecondaryButton(
                  'Thử lại',
                  onTap: () {
                    final result = _api.check();
                    setState(() {
                      _check = result;
                    });
                  },
                ),
              ],
            ),
          );
        }

        final check = snap.data!;
        final groups = groupConflicts(check.conflicts);
        final high = groups.where((group) => group.risk == 'HIGH').toList();
        final caution = groups.where((group) => group.risk != 'HIGH').toList();
        final chat = widget.chat ?? aiChat;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _summary(check, high.length, caution.length),
            for (final (title, list, color) in [
              ('Mức cao', high, T.redDeep),
              ('Cần lưu ý', caution, T.amber),
            ])
              if (list.isNotEmpty) ...[
                SectionLabel(title, color: color),
                for (final group in list)
                  _conflictGroup(context, check, group, chat, compact: true),
              ],
            if (check.foods.isNotEmpty) ..._foods(check),
            if (check.uncheckedProfile.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                uncheckedNote(check.uncheckedProfile),
                style: serif(13, color: T.n700, height: 1.45),
              ),
            ],
            const SizedBox(height: 16),
            PrimaryButton(
              'Nhờ dược sĩ xem lại đơn',
              onTap: () => go(context, 's31'),
            ),
          ],
        );
      },
    ),
  );
}

// 25 · Nhắc uống thuốc (Offline alarm). Một màn cho mọi liều đang reo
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
  final _rejected = <String, String>{};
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

  List<AlarmDose> get _pending => [for (final d in _doses) if (!_done.containsKey(d.payload) && !_rejected.containsKey(d.payload)) d];

  void _onIncoming() => _merge(MedicationTasks.incomingAlarm.value.split('\n'));

  void _merge(Iterable<String> payloads) {
    final have = {for (final d in _doses) d.payload};
    final fresh = payloads.where((p) => p.isNotEmpty && !have.contains(p));
    if (fresh.isEmpty || !mounted) return;
    setState(() => _doses = MedicationTasks.alarmDoses([...have, ...fresh].join('\n')));
    _loadSnooze();
  }

  bool _waitingForDoseSync = false;
  String get _doseTakenMessage => _waitingForDoseSync ? 'Đã ghi nhận trên máy, chờ đồng bộ' : 'Đã ghi nhận uống thuốc';

  Future<void> _record(List<AlarmDose> doses, {bool skip = false}) async {
    if (_busy.isNotEmpty || doses.isEmpty || _finished) return;
    setState(() => _busy.addAll(doses.map((d) => d.payload)));
    var refresh = false;
    for (final d in doses) {
      try {
        if (!_test) {
          if (skip) {
            await MedicationTasks.skipAlarmDose(d);
          } else if (!await MedicationTasks.takeAlarmDose(d)) {
            _waitingForDoseSync = true;
          }
        }
        _done[d.payload] = skip ? DoseStatus.skipped : DoseStatus.taken;
      } on DoseNotApplied catch (e) {
        _rejected[d.payload] = e.message;
        refresh = true;
      } catch (_) {
        toast(skip ? 'Cần có mạng để bỏ qua liều này' : 'Chưa ghi được liều này. Hãy thử lại.', error: true);
      }
    }
    if (refresh) MedicationTasks.doseRefresh.value++;
    if (!mounted) return;
    setState(() => _busy.clear());
    // Leave refused doses visible until dismissed. Never acknowledge a new
    // alarm that arrived while the previous batch was being written.
    if (_pending.isEmpty && _rejected.isEmpty) {
      await _close(skip && !_waitingForDoseSync ? 'Đã ghi nhận' : _doseTakenMessage, _done.keys);
    }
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
    await _close(_snooze.label.replaceFirst('Nhắc lại', 'Sẽ nhắc lại'), [..._done.keys, ..._rejected.keys]);
  }

  /// Chuông chỉ tắt cho các liều [handled]. Có liều reo đến mà màn chưa kịp thấy thì ở lại
  /// và hiện thêm liều đó, không đóng màn trong lúc chuông còn kêu.
  Future<void> _close(String? message, Iterable<String> handled) async {
    final rest = await MedicationTasks.resolveAlarm(handled.toList());
    final have = {for (final d in _doses) d.payload};
    if (rest.any((p) => !have.contains(p))) {
      _merge(rest);
      return;
    }
    if (message == null && _pending.isNotEmpty) return;
    _finished = true;
    if (!mounted) return;
    if (message != null) toast(message);
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      goRoot(context, 's14');
    }
  }

  Widget _row(AlarmDose d) {
    final status = _done[d.payload];
    final rejection = _rejected[d.payload];
    final busy = _busy.contains(d.payload);
    final enabled = status == null && rejection == null && _busy.isEmpty;
    final taken = status == DoseStatus.taken;
    final skipped = status == DoseStatus.skipped;
    final slot = Slot.of(d.time.isNotEmpty ? d.time : _time);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
      decoration: BoxDecoration(
        color: taken ? T.greenTint : T.shell,
        borderRadius: BorderRadius.circular(T.cardRadius),
        border: Border.all(color: taken ? Colors.transparent : T.n200),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Chấm cữ một cột riêng: tên dài xuống dòng vẫn thẳng hàng sau chấm.
          Padding(
            padding: const EdgeInsets.only(top: 8, right: 10),
            child: Container(
              key: const ValueKey('alarm-dot'),
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: skipped ? T.n400 : slot.color, shape: BoxShape.circle),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(d.name,
                    style: serif(18, weight: FontWeight.w600, height: 1.3, color: skipped ? T.n500 : T.ink)),
                if (d.meta.isNotEmpty)
                  Text(d.meta, style: serif(15, color: T.n700, height: 1.4)),
                if (rejection != null)
                  Text(rejection, style: serif(14, color: T.red))
                else if (skipped)
                  Text('Đã bỏ qua', style: serif(14, color: T.n700))
                else if (status == null)
                  TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      padding: EdgeInsets.zero,
                      alignment: Alignment.centerLeft,
                      foregroundColor: T.n700,
                    ),
                    onPressed: enabled ? () => _record([d], skip: true) : null,
                    child: const Text('Bỏ qua'),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Semantics(
            container: true,
            button: true,
            enabled: enabled,
            label: rejection != null
                ? 'Chưa cập nhật được ${d.name}'
                : taken ? 'Đã uống ${d.name}' : 'Đánh dấu đã uống ${d.name}',
            child: GestureDetector(
              onTap: enabled ? () => _record([d]) : null,
              child: Container(
                width: 48,
                height: 56,
                decoration: BoxDecoration(
                  color: taken ? T.greenMid3 : T.shell,
                  borderRadius: BorderRadius.circular(T.cardRadius),
                  border: Border.all(color: taken ? Colors.transparent : T.line, width: 1.5),
                ),
                child: busy
                    ? const Padding(padding: EdgeInsets.all(14), child: CircularProgressIndicator(strokeWidth: 2))
                    : rejection != null
                        ? const Icon(PhosphorIconsRegular.warning, size: 22, color: T.red)
                        : taken
                            ? const Icon(PhosphorIconsBold.check, size: 22, color: T.green)
                            : skipped
                                ? const Icon(PhosphorIconsBold.minus, size: 20, color: T.n500)
                                : const Icon(PhosphorIconsRegular.checkCircle, size: 24, color: T.green),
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
    final slot = Slot.of(_time);
    final name = myGivenName();
    return Scaffold(
      backgroundColor: T.ground,
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.dark,
        child: ClinicalBackdrop(
          child: SafeArea(
            bottom: false,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(T.pageH, 8, T.pageH, 4),
                  child: Row(
                    children: [
                      const Icon(PhosphorIconsRegular.alarm, size: 22, color: T.green),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text('Nhắc uống thuốc', style: serif(20, weight: FontWeight.w700)),
                      ),
                      RoundIconButton(PhosphorIconsRegular.x,
                          tooltip: 'Đóng', onTap: () => Navigator.of(context).maybePop()),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(T.pageH, 12, T.pageH, 12),
                    children: [
                      ShellCard(
                        color: T.greenTint,
                        radius: T.dialogRadius,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Tag('Buổi ${slot.label.toLowerCase()}', bg: T.shell, fg: T.greenHover),
                                      const SizedBox(height: 6),
                                      Text(_time, style: serif(52, weight: FontWeight.w700, height: 1.05)),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                const ClinicalIllustration(ClinicalArt.medication, size: 68),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Text(
                              name.isEmpty ? 'Đến giờ uống thuốc' : 'Đến giờ uống thuốc, $name ơi!',
                              style: serif(22, weight: FontWeight.w700, height: 1.25),
                            ),
                            const SizedBox(height: 4),
                            Text(alarmHeadline(_doses), style: serif(15, color: T.n700, height: 1.4)),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      const SectionLabel('Thuốc cần uống'),
                      for (final d in _doses) _row(d),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.fromLTRB(T.pageH, 12, T.pageH, 12),
                  decoration: const BoxDecoration(
                    color: T.shell,
                    border: Border(top: BorderSide(color: T.n200)),
                  ),
                  child: SafeArea(
                    top: false,
                    child: Column(
                      children: [
                        if (pending.isEmpty && _rejected.isNotEmpty)
                          PrimaryButton('Đóng chuông',
                              onTap: () => _close(null, [..._done.keys, ..._rejected.keys]))
                        else
                          PrimaryButton(pending.length > 1 ? 'Tôi đã uống tất cả' : 'Tôi đã uống',
                              icon: PhosphorIconsRegular.checkCircle,
                              onTap: pending.isEmpty || _busy.isNotEmpty ? null : () => _record(pending)),
                        if (pending.isNotEmpty && _snooze.enabled && _snooze.canSnooze) ...[
                          const SizedBox(height: 8),
                          SecondaryButton(_snooze.label,
                              icon: PhosphorIconsRegular.alarm,
                              onTap: pending.isEmpty || _busy.isNotEmpty ? null : _snoozeNow),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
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
    final form = GlobalKey<FormState>();
    var input = fmtQty((med['stock_quantity'] as num?) ?? 0);
    final quantity = await showDialog<num>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: const Text('Cập nhật số lượng'),
        content: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${med['name']}', style: serif(15, weight: FontWeight.w600)),
              const SizedBox(height: 12),
              TextFormField(
                initialValue: input,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: 'Số còn lại ($unit)'),
                onChanged: (value) => input = value,
                validator: (value) {
                  final qty = parseQty(value ?? '');
                  return qty == null || !qty.isFinite || qty < 0 ? 'Nhập số lượng từ 0 trở lên.' : null;
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Huỷ')),
          FilledButton(
            onPressed: () {
              if (form.currentState?.validate() == true) Navigator.pop(dialogContext, parseQty(input));
            },
            child: const Text('Lưu'),
          ),
        ],
      ),
    );
    if (quantity == null || !mounted) return;
    try {
      await MedicationTasks.updateStockQuantity(med['id'], quantity);
      if (mounted) {
        toast('Đã cập nhật số lượng thuốc');
        _load();
      }
    } catch (_) {
      if (mounted) toast('Chưa cập nhật được số lượng thuốc.', error: true);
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
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: ShellCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('${med['name'] ?? ''}', style: serif(17, weight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text('Còn khoảng $daysLeft ngày', style: serif(14, weight: FontWeight.w600, color: barColor)),
            const SizedBox(height: 10),
            LinearProgressIndicator(
              value: fill,
              color: barColor,
              backgroundColor: T.n200,
              minHeight: 4,
              borderRadius: BorderRadius.circular(8),
            ),
            const SizedBox(height: 10),
            Text('Số lượng còn lại: ${fmtQty(stock)} $unit', style: serif(14, color: T.n700)),
            const SizedBox(height: 4),
            Text('Mỗi ngày: ${fmtQty(perDayUse)} $unit', style: serif(14, color: T.n700)),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () => _showUpdateDialog(med),
                icon: const Icon(PhosphorIconsRegular.pencilSimple, size: 16),
                label: const Text('Cập nhật số lượng'),
              ),
            ),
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
            const ClinicalPageIntro(
              title: 'Không có thuốc nào cần nhắc.',
              description: 'Thuốc sắp hết sẽ xuất hiện ở đây cùng số lượng còn lại.',
              art: ClinicalArt.medication,
            )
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
      backdropTint: T.infoTint,
      masthead: Masthead(kicker: '', title: 'AI giải thích đơn', back: true, onBack: () => back(context)),
      body: FutureBuilder<AiReply>(
        future: _reply,
        builder: (context, snap) {
          final r = snap.data;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClinicalSpotlight(
                tint: T.infoTint,
                child: Row(children: [
                  Expanded(child: Text('Giải thích các thuốc đang có trong lịch nhắc của bạn.',
                      style: serif(15, weight: FontWeight.w600, height: 1.45))),
                  const SizedBox(width: 12),
                  const ClinicalIllustration(ClinicalArt.assistant, size: 60),
                ]),
              ),
              const SizedBox(height: 14),
              if (snap.connectionState != ConnectionState.done) ...[
                const LinearProgressIndicator(),
                const SizedBox(height: 8),
                Text('Đang tra dữ liệu thuốc…', style: serif(14, color: T.n700)),
              ]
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
                ShellCard(child: Text.rich(aiRichText(r.reply), style: serif(15, color: T.n900, height: 1.6))),
                if (r.citations.isNotEmpty) ...[
                  const SectionLabel('Nguồn tham khảo'),
                  ShellCard(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                    child: Column(children: [
                      for (final (index, c) in r.citations.indexed)
                        HairlineRow(
                          leading: const Icon(PhosphorIconsRegular.bookOpen, size: 18, color: T.infoInk),
                          title: c.label,
                          divider: index < r.citations.length - 1,
                        ),
                    ]),
                  ),
                ],
              ],
              const InkRule(top: 10, bottom: 10),
              // AC3: luôn hiện, kể cả lúc đang tải hay lỗi.
              Text('Nội dung do AI tạo, chỉ để tham khảo — không thay thế tư vấn của dược sĩ hay bác sĩ.',
                  style: serif(11, color: T.n600, height: 1.45)),
              const SizedBox(height: 16),
              PrimaryButton('Hỏi thêm AI', onTap: () => go(context, 's28')),
              if (r?.askPharmacist ?? false) ...[
                const SizedBox(height: 8),
                SecondaryButton('Gặp dược sĩ', onTap: () => go(context, 's31')),
              ],
            ],
          );
        },
      ),
    );
  }
}
