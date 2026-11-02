// DFOI-340 · đề nghị đổi giá tư vấn (p53) và lịch sử đề nghị (p54).
// Giá mới chỉ áp dụng cho lượt thanh toán tạo SAU khi Admin duyệt (086).
import 'package:flutter/material.dart';
import '../../prototype/design.dart' show Tag;
import '../data/backend.dart';
import '../data/pharmacist_repo.dart';
import '../data/rules.dart';
import '../design.dart';

class P53FeeChange extends StatefulWidget {
  /// Chỉ test truyền vào.
  final Future<int?> Function()? currentFee;
  final Future<void> Function(int fee, String reason)? submit;
  const P53FeeChange({super.key, this.currentFee, this.submit});
  @override
  State<P53FeeChange> createState() => _P53FeeChangeState();
}

class _P53FeeChangeState extends State<P53FeeChange> {
  final _fee = TextEditingController();
  final _reason = TextEditingController();
  int? _current;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    (widget.currentFee ?? PharmacistRepo.myFee)().then((v) {
      if (mounted) setState(() => _current = v);
    }).catchError((_) {});
  }

  @override
  void dispose() {
    _fee.dispose();
    _reason.dispose();
    super.dispose();
  }

  String? get _feeProblem {
    final fee = parseFee(_fee.text);
    return feeError(fee) ?? (fee == _current ? 'Giá mới trùng giá hiện tại.' : null);
  }

  bool get _reasonOk => _reason.text.trim().length >= 20 && _reason.text.trim().length <= 500;

  Future<void> _send() async {
    setState(() { _busy = true; _error = null; });
    try {
      await (widget.submit ?? PharmacistRepo.requestFeeChange)(parseFee(_fee.text)!, _reason.text);
      if (!mounted) return;
      notify(context, 'Đã gửi đề nghị. Admin sẽ xem xét và báo kết quả.');
      Navigator.of(context).maybePop(true);
    } on PharmError catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fee = parseFee(_fee.text);
    final preview = _current != null && fee != null && _feeProblem == null
        ? '${vnd(_current!)} → ${vnd(fee)} (${changePercentText(_current!, fee)})'
        : null;
    return PScreen(
      top: PharmTopBar(kicker: 'Pricing · DFOI-340', title: 'Đề nghị đổi giá', back: true,
          onBack: () => Navigator.of(context).maybePop()),
      padding: const EdgeInsets.fromLTRB(T.pageH, 18, T.pageH, 16),
      body: gap(15, [
        KV('Giá hiện tại', Text(_current == null ? '—' : vnd(_current!), style: serif(13.5)), size: 13.5, kColor: T.ink, pad: 10),
        Field.input('Giá mới (₫/phiên)', key: const Key('fee-new'), controller: _fee, hint: '60000',
            keyboardType: TextInputType.number, onChanged: (_) => setState(() {}),
            error: _fee.text.isEmpty ? null : _feeProblem),
        if (preview != null) Text(preview, style: serif(14, weight: FontWeight.w600)),
        if (fee != null && _feeProblem == null)
          Text('Bạn nhận 70%: ${vnd(takeHomeVnd(fee))} / phiên', style: serif(12.5, color: T.n700)),
        Field.input('Lý do (20–500 ký tự)', controller: _reason, hint: 'Đã tư vấn 120 phiên, đánh giá 4.9…',
            maxLines: 4, onChanged: (_) => setState(() {}),
            error: _reason.text.isNotEmpty && !_reasonOk ? 'Lý do cần từ 20 đến 500 ký tự.' : null),
        const Panel('Giá mới chỉ áp dụng cho lượt thanh toán sau khi Admin duyệt. Phiên đã thanh toán giữ giá cũ.'),
      ]),
      footer: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ErrorNote(_error),
        Btn('Gửi đề nghị', busy: _busy, enabled: _feeProblem == null && _reasonOk && _current != null, onTap: _send),
      ]),
    );
  }
}

class P54FeeHistory extends StatefulWidget {
  final Future<List<FeeChangeRequest>> Function()? load;
  const P54FeeHistory({super.key, this.load});
  @override
  State<P54FeeHistory> createState() => _P54FeeHistoryState();
}

class _P54FeeHistoryState extends State<P54FeeHistory> {
  late Future<List<FeeChangeRequest>> _rows = (widget.load ?? PharmacistRepo.feeRequests)();

  Future<void> _reload() async => setState(() => _rows = (widget.load ?? PharmacistRepo.feeRequests)());

  @override
  Widget build(BuildContext context) => PScreen(
        onRefresh: _reload,
        top: PharmTopBar(kicker: 'Pricing · DFOI-340', title: 'Lịch sử đề nghị giá', back: true,
            onBack: () => Navigator.of(context).maybePop()),
        padding: const EdgeInsets.fromLTRB(T.pageH, 18, T.pageH, 16),
        body: FutureBuilder<List<FeeChangeRequest>>(
          future: _rows,
          builder: (context, snap) {
            if (snap.hasError) {
              return Column(children: [
                const ErrorNote('Không tải được lịch sử.'),
                Btn('Thử lại', onTap: _reload),
              ]);
            }
            final rows = snap.data;
            if (rows == null) return const Center(child: CircularProgressIndicator());
            if (rows.isEmpty) return Text('Chưa có đề nghị nào.', style: serif(13.5, color: T.n700));
            return gap(14, [
              for (final r in rows)
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text('${vnd(r.currentFeeVnd)} → ${vnd(r.requestedFeeVnd)}',
                        style: serif(15, weight: FontWeight.w600))),
                    Tag(r.statusLabel),
                  ]),
                  const SizedBox(height: 4),
                  Text(r.reason, style: serif(12.5, color: T.n700)),
                  if (r.adminReason != null)
                    Text('Admin: ${r.adminReason}', style: serif(12.5, color: T.red)),
                ]),
            ]);
          },
        ),
      );
}
