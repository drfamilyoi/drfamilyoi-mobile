// S35 · Kết thúc & đánh giá (UC-73 kết thúc, UC-75 đánh giá, DFOI-49). Mở sau khi phiên vừa
// kết thúc — từ S33 khi bệnh nhân bấm Kết thúc, hoặc từ push CONSULT_ENDED khi dược sĩ kết thúc.
// Route argument: id phiên. Bỏ qua thì phiên vẫn chưa đánh giá, không lỗi (AC7).
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../pharmacist/data/backend.dart';
import '../../prototype/design.dart';
import 'consultation_actions.dart';
import 'consultation_api.dart';

String _duration(ConsultSession s) {
  final from = s.acceptedAt, to = s.endedAt;
  if (from == null || to == null) return '—';
  final secs = to.difference(from).inSeconds;
  return secs < 60 ? '$secs giây' : '${secs ~/ 60} phút ${secs % 60} giây';
}

class S35 extends StatefulWidget {
  const S35({super.key});
  @override
  State<S35> createState() => _S35State();
}

class _S35State extends State<S35> {
  final _api = ConsultationApi();
  final _comment = TextEditingController();
  String? _id;
  ConsultSession? _session;
  String? _error;
  int _stars = 0;
  bool _sending = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final arg = ModalRoute.of(context)?.settings.arguments;
    if (_id == null && arg is String && Backend.ready) {
      _id = arg;
      _load();
    }
  }

  Future<void> _load() async {
    try {
      final session = await _api.session(_id!);
      if (mounted) {
        setState(() {
          _session = session;
          _error = null;
        });
      }
    } on ConsultationException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _submit() async {
    if (_stars == 0) return;
    if (_id == null) {
      goRoot(context, 's14');
      return;
    }
    setState(() => _sending = true);
    try {
      await _api.rate(_id!, _stars, _comment.text.trim().isEmpty ? null : _comment.text.trim());
      if (!mounted) return;
      snack(context, cons016);
      goRoot(context, 's14');
    } on ConsultationException catch (e) {
      if (!mounted) return;
      snack(context, e.message);
      _load(); // đã đánh giá ở máy khác, hoặc phiên chưa xong: hiện đúng trạng thái
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Widget _row(String k, String v, {Color color = T.ink}) => Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300, width: 1))),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text(k, style: serif(13, color: T.n700)),
          const SizedBox(width: 12),
          Flexible(
              child: Text(v, textAlign: TextAlign.right, style: serif(14, weight: FontWeight.w600, color: color))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final s = _session;
    final loading = _id != null && s == null && _error == null;
    final failed = _id != null && s == null && _error != null;
    final rated = s?.rating;
    final completed = _id == null || s?.status == 'COMPLETED';
    return Screen(
      masthead: Masthead(
          kicker: 'KẾT THÚC · UC-73/75',
          title: 'Kết thúc phiên tư vấn',
          back: true,
          onBack: () => goRoot(context, 's14')),
      body: loading
          ? const Padding(padding: EdgeInsets.only(top: 40), child: Center(child: CircularProgressIndicator()))
          : failed
          ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_error!, style: serif(13.5, color: T.red)),
              const SizedBox(height: 12),
              TextButton(
                  onPressed: () {
                    setState(() => _error = null);
                    _load();
                  },
                  child: Text('Thử lại', style: serif(13.5, color: T.green))),
            ])
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_error != null) Text(_error!, style: serif(13.5, color: T.red)),
                _row('Dược sĩ', s?.pharmacistName ?? 'DS. Hoàng Mai'),
                _row('Chủ đề', s?.topic ?? 'Tương tác thuốc'),
                _row('Thời lượng', s == null ? '11 phút 20 giây' : _duration(s)),
                if (_id == null) _row('Chi phí', 'Thuộc gói Gold Health', color: T.green),
                if (rated != null) ...[
                  const SectionLabel('BẠN ĐÃ ĐÁNH GIÁ'),
                  Text('★' * rated + '☆' * (5 - rated), style: serif(22, color: T.green)),
                ] else if (!completed) ...[
                  const SizedBox(height: 16),
                  Text('Chỉ đánh giá được sau khi phiên tư vấn kết thúc.', style: serif(13.5, color: T.n700)),
                ] else ...[
                  const SectionLabel('BẠN ĐÁNH GIÁ PHIÊN NÀY'),
                  Row(children: [
                    for (var i = 1; i <= 5; i++)
                      GestureDetector(
                        onTap: () => setState(() => _stars = i),
                        child: Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: PhosphorIcon(i <= _stars ? PhosphorIconsFill.star : PhosphorIconsDuotone.star,
                              size: 33, color: i <= _stars ? T.green : T.n400),
                        ),
                      ),
                    const SizedBox(width: 8),
                    Text(_stars == 0 ? 'Chạm để chấm' : '$_stars/5', style: serif(13, color: T.n700)),
                  ]),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _comment,
                    minLines: 2,
                    maxLines: 5,
                    maxLength: 1000,
                    style: serif(14),
                    decoration: InputDecoration(
                      hintText: 'Thêm nhận xét (không bắt buộc)…',
                      hintStyle: serif(13.5, color: T.n500),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  PrimaryButton(_sending ? 'Đang gửi…' : 'Gửi đánh giá',
                      color: _stars == 0 ? T.n400 : T.green, onTap: _stars == 0 || _sending ? null : _submit),
                  const SizedBox(height: 8),
                  Center(
                    child: TextButton(
                        onPressed: () => goRoot(context, 's14'),
                        child: Text('Bỏ qua', style: serif(13, color: T.n700))),
                  ),
                ],
                const SizedBox(height: 8),
                Center(
                  child: GestureDetector(
                    onTap: () => go(context, 's42', _id),
                    child: Text('Có vấn đề? Gửi khiếu nại',
                        style: serif(12.5, color: T.red, decoration: TextDecoration.underline)),
                  ),
                ),
              ],
            ),
    );
  }
}
