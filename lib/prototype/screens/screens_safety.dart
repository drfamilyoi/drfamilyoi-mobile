// Group F — An toàn thuốc & Báo thức (screens 23–27).
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../features/ai/ai_chat_api.dart';
import '../../features/ai/medication_check.dart';
import '../design.dart';
import 'screens_ai.dart' show aiRichText;

/// Một xung đột: hai vế nối bằng mũi tên, dòng cảnh báo, rồi nguyên câu chuyên luận đã khớp.
Widget _conflict(MedicationCheck check, MedicationConflict c) {
  final other = switch (c.type) {
    'INTERACTION' => c.drugs.length > 1 ? check.label(c.drugs[1]) : '',
    'ALLERGY' => c.about == null ? 'Dị ứng' : 'Dị ứng ${c.about}',
    _ => c.about ?? '',
  };
  final tone = c.risk == 'HIGH' ? T.red : T.amber;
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
      if (c.evidence.isNotEmpty) ...[
        const SizedBox(height: 4),
        Text('Chuyên luận ghi: “${c.evidence}”', style: serif(12.5, color: T.n700, italic: true, height: 1.5)),
      ],
    ]),
  );
}

// 23 · Cảnh báo xung đột (Conflict alert) — red masthead. Nối POST /ai/medication-check
// (DFOI-42, DFOI-60): S19 mở màn này kèm MedicationCheck khi thuốc sắp lưu có xung đột
// (checkBeforeSaving). pop(true) = vẫn lưu, pop(false) = huỷ.
class S23 extends StatelessWidget {
  const S23({super.key});
  @override
  Widget build(BuildContext context) {
    final arg = ModalRoute.of(context)?.settings.arguments;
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
            for (final c in check.conflicts) _conflict(check, c),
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
          Text('Cảnh báo dựa trên chuyên luận trong dữ liệu thuốc của DrFamilyOi, chỉ để tham khảo — quyết định cuối cùng thuộc về bác sĩ/dược sĩ.',
              style: serif(11, color: T.n600, height: 1.45)),
        ],
      ),
    );
  }
}

/// "Metformin 500mg" → "MET": nhãn cột của ma trận S24.
String _code(String name) {
  final letters = name.replaceAll(RegExp(r'[^A-Za-zÀ-ỹ]'), '');
  return (letters.length <= 3 ? letters : letters.substring(0, 3)).toUpperCase();
}

// 24 · Tương tác đa thuốc (Interactions) — ma trận các thuốc đang dùng. Nối
// POST /ai/medication-check không kèm tên (DFOI-60): BE kiểm mọi cặp thuốc đang
// dùng, cùng dị ứng và bệnh nền trong hồ sơ.
class S24 extends StatefulWidget {
  /// Chỉ test truyền vào.
  final MedicationCheckApi? api;
  const S24({super.key, this.api});
  @override
  State<S24> createState() => _S24State();
}

class _S24State extends State<S24> {
  late final _api = widget.api ?? MedicationCheckApi();
  late Future<MedicationCheck> _check = _api.check();

  @override
  Widget build(BuildContext context) {
    Widget legendSwatch(Color c, String l) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 11, height: 11, color: c),
          const SizedBox(width: 6),
          Text(l, style: serif(11, color: T.n700)),
        ]);
    return FutureBuilder<MedicationCheck>(
      future: _check,
      builder: (context, snap) {
        final check = snap.data;
        final names = check?.checked ?? const <String>[];
        Color cell(int r, int c) {
          if (r == c) return T.n200;
          if (check!.unverified.contains(names[r]) || check.unverified.contains(names[c])) return T.n300;
          return check.interactionBetween(names[r], names[c]) == null ? T.greenTint : T.redTint2;
        }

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
                Row(children: [
                  const SizedBox(width: 110),
                  for (final n in names)
                    Expanded(child: Center(child: Text(_code(n), style: serif(10, weight: FontWeight.w600, color: T.n700)))),
                ]),
                const SizedBox(height: 6),
                for (var r = 0; r < names.length; r++)
                  Row(children: [
                    SizedBox(
                        width: 110,
                        child: Text(names[r],
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: serif(11, weight: FontWeight.w600, color: T.n700))),
                    for (var c = 0; c < names.length; c++)
                      Expanded(child: Container(height: 26, margin: const EdgeInsets.all(1.5), color: cell(r, c))),
                  ]),
                const SizedBox(height: 16),
                Wrap(spacing: 16, runSpacing: 8, children: [
                  legendSwatch(T.greenTint, 'Không thấy trong dữ liệu'),
                  legendSwatch(T.redTint2, 'Cần lưu ý'),
                  legendSwatch(T.n300, 'Chưa kiểm được'),
                  legendSwatch(T.n200, 'Cùng thuốc'),
                ]),
                const SectionLabel('CHI TIẾT'),
                const InkRule(bottom: 0),
                if (check!.conflicts.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    // Không xanh: chỉ đối chiếu được những gì chuyên luận ghi (05/10 bắt được
                    // 8/25 cặp tương tác kinh điển), nên "không thấy" không phải "an toàn".
                    child: Panel(
                      bg: T.surface,
                      border: T.n400,
                      child: Text(
                          'Không thấy tương tác hay xung đột nào trong dữ liệu chuyên luận của các thuốc này — '
                          'chưa đủ để kết luận là an toàn. Dùng nhiều thuốc cùng lúc thì hãy nhờ dược sĩ xem lại.',
                          style: serif(13, color: T.n800, height: 1.5)),
                    ),
                  ),
                for (final c in check.conflicts) _conflict(check, c),
                if (check.unverified.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text('Chưa đối chiếu được với dữ liệu thuốc: ${check.unverified.join(', ')}.',
                      style: serif(12.5, color: T.n700, height: 1.5)),
                ],
                if (check.uncheckedProfile.isNotEmpty) ...[
                  const SizedBox(height: 6),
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

// 25 · Báo thức offline (Offline alarm) — full-bleed green.
class S25 extends StatelessWidget {
  const S25({super.key});
  @override
  Widget build(BuildContext context) {
    Widget chip(String t) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(border: Border.all(color: const Color(0x33FFFFFF)), borderRadius: BorderRadius.circular(2)),
          child: Text(t, style: serif(11, weight: FontWeight.w600, color: T.greenMid3, spacing: 0.8)),
        );
    return Scaffold(
      backgroundColor: T.green,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [

              const Spacer(flex: 2),
              microLabel('BÁO THỨC OFFLINE · UC-38', color: T.greenMid3),
              const SizedBox(height: 20),
              Text('19:00', style: serif(64, weight: FontWeight.w600, height: 0.9, spacing: -2, color: T.ground)),
              const SizedBox(height: 20),
              Container(height: 1, color: const Color(0x33FFFFFF)),
              const SizedBox(height: 20),
              Text('Đã đến giờ uống thuốc', style: serif(15, color: T.greenMid3)),
              const SizedBox(height: 8),
              Text('Metformin 500mg', style: serif(30, weight: FontWeight.w600, color: T.ground, height: 1.06)),
              const SizedBox(height: 6),
              Text('1 viên · sau ăn tối', style: serif(15, color: T.greenTint2)),
              const SizedBox(height: 20),
              Row(children: [chip('KHÔNG CÓ MẠNG'), const SizedBox(width: 10), chip('LOCAL NOTIFICATION')]),
              const Spacer(flex: 3),
              PrimaryButton('Tôi đã uống', color: T.ground, textColor: T.green, onTap: () => go(context, 's15')),
              const SizedBox(height: 12),
              SecondaryButton('Nhắc lại sau 10 phút', border: const Color(0x55FFFFFF), text: T.ground, onTap: () => go(context, 's14')),
              const SizedBox(height: 16),
              Text('Chủ nhóm gia đình sẽ được báo nếu bạn không xác nhận sau 30 phút.', style: serif(11.5, color: T.greenMid3, height: 1.45)),
              const SizedBox(height: 12),

            ],
          ),
        ),
      ),
    );
  }
}

// 26 · Nhắc mua thêm thuốc (Refill).
class S26 extends StatelessWidget {
  const S26({super.key});
  @override
  Widget build(BuildContext context) {
    Widget drug(String name, String days, Color daysColor, double fill, Color barColor, Color track, String stock) => Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300, width: 1))),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Expanded(child: Text(name, style: serif(15.5, weight: FontWeight.w600))),
                Text(days, style: serif(13, weight: FontWeight.w600, color: daysColor)),
              ]),
              const SizedBox(height: 8),
              Stack(children: [
                Container(height: 4, color: track),
                FractionallySizedBox(widthFactor: fill, child: Container(height: 4, color: barColor)),
              ]),
              const SizedBox(height: 6),
              Text(stock, style: serif(12, color: T.n600)),
            ],
          ),
        );
    return Screen(
      masthead: Masthead(kicker: 'NHẮC MUA THÊM · UC-40', title: 'Nhắc mua thêm thuốc', back: true, onBack: () => go(context, 's18')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          drug('Insulin Mixtard', 'Còn 3 ngày', T.red, 0.12, T.red, T.redTint2, '3 viên · 1 lần/ngày'),
          drug('Metformin 500mg', 'Còn 6 ngày', T.redDeep, 0.25, T.redDeep, T.n200, '12 viên · 2 lần/ngày'),
          drug('Amlodipine 5mg', 'Còn 18 ngày', T.green, 0.6, T.green, T.n200, '18 viên · 1 lần/ngày'),
          drug('Atorvastatin 20mg', 'Còn 21 ngày', T.green, 0.7, T.green, T.n200, '21 viên · 1 lần/ngày'),
          const SizedBox(height: 20),
          const ToggleRow(title: 'Nhắc trước khi hết', rationale: '3 ngày trước khi hết thuốc.', value: true),
          const SizedBox(height: 20),
          PrimaryButton('Tìm nhà thuốc gần đây', onTap: () => go(context, 's36')),
          const SizedBox(height: 6),
          GhostButton('Cập nhật số viên còn lại'),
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
  const S27({super.key, this.api});
  @override
  State<S27> createState() => _S27State();
}

class _S27State extends State<S27> {
  late final _api = widget.api ?? AiChatApi();
  late Future<AiReply> _reply = _ask();

  Future<AiReply> _ask() => _api.send(const [AiTurn.user(explainQuestion)]);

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
