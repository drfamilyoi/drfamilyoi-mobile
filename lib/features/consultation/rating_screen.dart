// S35 · Kết thúc & đánh giá (UC-73 kết thúc, UC-75 đánh giá, DFOI-49). Mở sau khi phiên vừa
// kết thúc — từ S33 khi bệnh nhân bấm Kết thúc, hoặc từ push CONSULT_ENDED khi dược sĩ kết thúc.
// Route argument: id phiên. Bỏ qua thì phiên vẫn chưa đánh giá, không lỗi (AC7).
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../prototype/design.dart';
import 'consultation_account_scope.dart';
import 'consultation_runtime.dart';
import 'consultation_actions.dart';
import 'consultation_api.dart';

String _duration(ConsultSession s) {
  final from = s.acceptedAt, to = s.endedAt;
  if (from == null || to == null) return '—';
  final secs = to.difference(from).inSeconds;
  if (secs < 0) return '—';
  return secs < 60 ? '$secs giây' : '${secs ~/ 60} phút ${secs % 60} giây';
}

class S35 extends StatefulWidget {
  final ConsultationApi? api;
  final String? Function()? accountId;
  const S35({super.key, this.api, this.accountId});
  @override
  State<S35> createState() => _S35State();
}

class _S35State extends State<S35>
    with ConsultationAccountScope<S35>, WidgetsBindingObserver {
  ConsultationApi get _api => widget.api ?? consultationWorkspaceApi;
  @override
  String? get currentAccountId =>
      (widget.accountId ?? () => consultationRepository.accountId)();
  final _comment = TextEditingController();
  String? _id;
  ConsultSession? _session;
  String? _error;
  int _stars = 0;
  bool _sending = false;
  bool _initialized = false, _loading = false;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void accountChanged() {
    setState(() {
      _session = null;
      _stars = 0;
      _comment.clear();
      _sending = false;
    });
    if (_id != null) _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      syncAccount();
      if (_id != null) _load();
    }
  }

  /// true = saved; false/null = dismissed. Cold entries have a safe s51 fallback.
  void _return([bool saved = false]) {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop(saved);
    } else {
      navigator.pushReplacementNamed('s51');
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final arg = ModalRoute.of(context)?.settings.arguments;
    if (!_initialized) {
      _initialized = true;
      if (arg is String &&
          RegExp(
            r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
          ).hasMatch(arg)) {
        _id = arg;
        _load();
      } else {
        _error =
            'Không tìm thấy phiên tư vấn để đánh giá. Hãy mở lại từ Tư vấn của tôi.';
      }
    }
  }

  Future<void> _load() async {
    final ticket = accountTicket, request = ++_request;
    setState(() {
      _loading = true;
      _session = null;
      _error = null;
    });
    try {
      final session = await _api.session(_id!);
      if (ownsTicket(ticket) && request == _request) {
        if (session.id != _id ||
            (currentAccountId != null &&
                session.patientId != currentAccountId)) {
          throw const ConsultationException(
            403,
            'Bạn không có quyền với phiên tư vấn này.',
          );
        }
        setState(() {
          _session = session;
          _error = null;
        });
      }
    } on ConsultationException catch (e) {
      if (ownsTicket(ticket) && request == _request) {
        setState(() => _error = e.message);
      }
    } catch (_) {
      if (ownsTicket(ticket) && request == _request) {
        setState(
          () => _error = 'Chưa tải được phiên tư vấn. Vui lòng thử lại.',
        );
      }
    } finally {
      if (ownsTicket(ticket) && request == _request) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _submit() async {
    syncAccount();
    if (_stars == 0 ||
        _sending ||
        _loading ||
        _session?.status != 'COMPLETED' ||
        _session?.rating != null ||
        _id == null) {
      return;
    }
    final ticket = accountTicket;
    setState(() => _sending = true);
    try {
      await _api.rate(
        _id!,
        _stars,
        _comment.text.trim().isEmpty ? null : _comment.text.trim(),
      );
      if (!mounted || !ownsTicket(ticket)) return;
      snack(context, cons016);
      _return(true);
    } on ConsultationException catch (e) {
      if (!mounted || !ownsTicket(ticket)) return;
      snack(context, e.message);
      _load(); // đã đánh giá ở máy khác, hoặc phiên chưa xong: hiện đúng trạng thái
    } catch (_) {
      if (!mounted || !ownsTicket(ticket)) return;
      snack(context, 'Chưa gửi được đánh giá. Vui lòng thử lại.');
      _load();
    } finally {
      if (ownsTicket(ticket)) setState(() => _sending = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _comment.dispose();
    super.dispose();
  }

  Widget _row(String k, String v, {Color color = T.ink, bool last = false}) => Container(
    padding: const EdgeInsets.symmetric(vertical: 12),
    decoration: BoxDecoration(
      border: last ? null : const Border(bottom: BorderSide(color: T.n200, width: 1)),
    ),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(k, style: serif(15, color: T.n700)),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            v,
            textAlign: TextAlign.right,
            style: serif(16, weight: FontWeight.w600, color: color),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final s = _session;
    final loading = _loading;
    final failed = s == null && _error != null;
    final rated = s?.rating;
    final completed = s?.status == 'COMPLETED';
    Widget star(int i, {required bool on, double size = 40}) => Icon(
          on ? PhosphorIconsFill.star : PhosphorIconsRegular.star,
          size: size,
          color: on ? T.green : T.n400,
        );
    return PopScope(
      canPop: Navigator.of(context).canPop(),
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _return();
      },
      child: Screen(
        masthead: Masthead(
          kicker: '',
          title: 'Phiếu tư vấn',
          back: true,
          onBack: _return,
        ),
        body: loading
            ? const Padding(
                padding: EdgeInsets.only(top: 40),
                child: Center(child: CircularProgressIndicator()),
              )
            : failed
            ? Panel(
                bg: T.redTint,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_error!, style: serif(16, color: T.red)),
                    const SizedBox(height: 8),
                    Row(children: [
                      if (_id != null)
                        TextButton(
                          onPressed: () {
                            setState(() => _error = null);
                            _load();
                          },
                          child: const Text('Thử lại'),
                        ),
                      TextButton(onPressed: _return, child: const Text('Quay lại')),
                    ]),
                  ],
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(_error!, style: serif(15, color: T.red)),
                    ),
                  ShellCard(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Row(children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: const BoxDecoration(color: T.greenTint, shape: BoxShape.circle),
                          child: Icon(completed ? PhosphorIconsRegular.checkCircle : PhosphorIconsRegular.clock,
                              size: 24, color: T.green),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(completed ? 'Đã hoàn thành buổi tư vấn' : 'Phiên tư vấn chưa kết thúc',
                              style: serif(18, weight: FontWeight.w600)),
                        ),
                      ]),
                      const SizedBox(height: 8),
                      _row('Dược sĩ', s?.pharmacistName ?? '—'),
                      _row('Chủ đề', s?.topic ?? '—'),
                      _row('Thời lượng', s == null ? '—' : _duration(s), last: true),
                    ]),
                  ),
                  const SizedBox(height: 16),
                  if (rated != null)
                    ShellCard(
                      child: Column(children: [
                        Text('Bạn đã đánh giá phiên này', style: serif(17, weight: FontWeight.w600)),
                        const SizedBox(height: 10),
                        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                          for (var i = 1; i <= 5; i++) star(i, on: i <= rated, size: 32),
                        ]),
                      ]),
                    )
                  else if (!completed)
                    Panel(
                      bg: T.shell,
                      child: Text('Chỉ đánh giá được sau khi phiên tư vấn kết thúc.',
                          style: serif(16, color: T.n700)),
                    )
                  else
                    ShellCard(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Text('Đánh giá buổi tư vấn với ${s?.pharmacistName ?? 'dược sĩ'}',
                            textAlign: TextAlign.center, style: serif(18, weight: FontWeight.w600)),
                        const SizedBox(height: 4),
                        Text('Ý kiến của bạn giúp dược sĩ hỗ trợ tốt hơn.',
                            textAlign: TextAlign.center, style: serif(14, color: T.n700)),
                        const SizedBox(height: 12),
                        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                          for (var i = 1; i <= 5; i++)
                            Semantics(
                              button: true,
                              label: '$i sao',
                              child: GestureDetector(
                                onTap: () => setState(() => _stars = i),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 4),
                                  child: star(i, on: i <= _stars),
                                ),
                              ),
                            ),
                        ]),
                        const SizedBox(height: 6),
                        Text(_stars == 0 ? 'Chạm để chấm' : '$_stars/5',
                            textAlign: TextAlign.center, style: serif(14, color: T.n700)),
                        const SizedBox(height: 16),
                        TextField(
                          controller: _comment,
                          minLines: 2,
                          maxLines: 5,
                          maxLength: 1000,
                          style: serif(16),
                          decoration: InputDecoration(
                            hintText: 'Thêm nhận xét (không bắt buộc)…',
                            hintStyle: serif(16, color: T.n500),
                          ),
                        ),
                        const SizedBox(height: 8),
                        PrimaryButton(
                          _sending ? 'Đang gửi…' : 'Gửi đánh giá',
                          color: _stars == 0 ? T.n400 : T.green,
                          onTap: _stars == 0 || _sending ? null : _submit,
                        ),
                      ]),
                    ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      if (completed && rated == null)
                        Expanded(
                          child: TextButton(
                            onPressed: _return,
                            child: Text(
                              'Bỏ qua',
                              textAlign: TextAlign.center,
                              style: serif(15, color: T.n700),
                            ),
                          ),
                        ),
                      Expanded(
                        flex: 2,
                        child: TextButton(
                          onPressed: () => go(context, 's42', _id),
                          style: TextButton.styleFrom(
                            alignment: Alignment.centerRight,
                          ),
                          child: Text(
                            'Có vấn đề? Gửi khiếu nại',
                            textAlign: TextAlign.right,
                            style: serif(
                              15,
                              color: T.red,
                              decoration: TextDecoration.none,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
      ),
    );
  }
}
