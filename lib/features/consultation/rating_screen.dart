// S35 · Kết thúc & đánh giá (UC-73 kết thúc, UC-75 đánh giá, DFOI-49). Mở sau khi phiên vừa
// kết thúc — từ S33 khi bệnh nhân bấm Kết thúc, hoặc từ push CONSULT_ENDED khi dược sĩ kết thúc.
// Route argument: id phiên. Bỏ qua thì phiên vẫn chưa đánh giá, không lỗi (AC7).
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../prototype/design.dart';
import 'consultation_account_scope.dart';
import 'consultation_runtime.dart';
import 'consultation_actions.dart';
import 'consultation_api.dart';

String? _duration(ConsultSession s) {
  final from = s.acceptedAt, to = s.endedAt;
  if (from == null || to == null) return null;
  final secs = to.difference(from).inSeconds;
  if (secs < 0) return null;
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
        _session?.canRate != true ||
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

  Widget _summary(ConsultSession session, bool completed) {
    final duration = _duration(session);
    final endedAt = session.endedAt;
    return ClinicalSpotlight(
      tint: T.infoTint,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      completed
                          ? 'Đã hoàn thành buổi tư vấn'
                          : 'Phiên tư vấn chưa kết thúc',
                      style: serif(18, weight: FontWeight.w700, height: 1.3),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      session.pharmacistName,
                      style: serif(16, weight: FontWeight.w600),
                    ),
                    if (session.topic.trim().isNotEmpty)
                      Text(session.topic, style: serif(14, color: T.n700)),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              const ClinicalIllustration(ClinicalArt.consultation, size: 82),
            ],
          ),
          if (endedAt != null || duration != null) ...[
            const SizedBox(height: 12),
            const Divider(height: 1, color: T.n200),
            const SizedBox(height: 10),
            if (endedAt != null)
              Text(
                'Kết thúc lúc ${DateFormat('HH:mm dd/MM/yyyy').format(endedAt.toLocal())}',
                style: serif(14, color: T.n700, height: 1.45),
              ),
            if (duration != null)
              Text(
                'Thời lượng $duration',
                style: serif(14, color: T.n700, height: 1.45),
              ),
          ],
        ],
      ),
    );
  }

  Widget _starButtons(int selected, {required bool editable}) => Wrap(
    children: [
      for (var i = 1; i <= 5; i++)
        if (editable)
          Semantics(
            label: '$i sao',
            child: IconButton(
              isSelected: i <= selected,
              icon: Icon(
                i <= selected
                    ? PhosphorIconsFill.star
                    : PhosphorIconsRegular.star,
                size: 26,
                color: i <= selected ? T.amber : T.n600,
              ),
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              onPressed: _sending ? null : () => setState(() => _stars = i),
            ),
          )
        else
          ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Icon(
                i <= selected
                    ? PhosphorIconsFill.star
                    : PhosphorIconsRegular.star,
                size: 22,
                color: i <= selected ? T.amber : T.n600,
              ),
            ),
          ),
    ],
  );

  Widget _review(int? rated) => ShellCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          rated == null ? 'Đánh giá buổi tư vấn' : 'Bạn đã đánh giá phiên này',
          style: serif(17, weight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        if (rated != null) ...[
          _starButtons(rated, editable: false),
          const SizedBox(height: 6),
          Text('$rated/5 sao', style: serif(14, color: T.n700)),
        ] else ...[
          _starButtons(_stars, editable: true),
          const SizedBox(height: 8),
          TextField(
            controller: _comment,
            enabled: !_sending,
            minLines: 2,
            maxLines: 5,
            maxLength: 1000,
            style: serif(15),
            decoration: const InputDecoration(
              labelText: 'Nhận xét (không bắt buộc)',
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 6),
          PrimaryButton(
            _sending ? 'Đang gửi…' : 'Gửi đánh giá',
            onTap: _stars == 0 || _sending ? null : _submit,
          ),
        ],
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final session = _session;
    final completed = session?.status == 'COMPLETED';
    return PopScope(
      canPop: !_sending && Navigator.of(context).canPop(),
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && !_sending) _return();
      },
      child: Screen(
        bottomSafeArea: true,
        masthead: Masthead(
          kicker: '',
          title: 'Phiếu tư vấn',
          back: true,
          onBack: _sending ? () {} : _return,
        ),
        body: _loading
            ? const Padding(
                padding: EdgeInsets.only(top: 40),
                child: Center(child: CircularProgressIndicator()),
              )
            : session == null
            ? ShellCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _error ?? 'Chưa tải được phiên tư vấn.',
                      style: serif(15, color: T.n700),
                    ),
                    if (_id != null)
                      TextButton(
                        onPressed: _load,
                        child: const Text('Thử lại'),
                      ),
                    TextButton(
                      onPressed: _return,
                      child: const Text('Quay lại'),
                    ),
                  ],
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _summary(session, completed),
                  if (completed && (session.canRate || session.rating != null)) ...[
                    const SizedBox(height: 12),
                    _review(session.rating),
                  ] else if (completed) ...[
                    const SizedBox(height: 12),
                    const Text('Phiên này chưa đủ điều kiện đánh giá. Bạn vẫn có thể gửi khiếu nại.'),
                  ],
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    alignment: WrapAlignment.spaceBetween,
                    children: [
                      TextButton(
                        onPressed: _sending ? null : _return,
                        child: Text(
                          session.canRate
                              ? 'Bỏ qua'
                              : 'Đóng',
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _sending
                            ? null
                            : () => go(context, 's42', _id),
                        icon: const Icon(PhosphorIconsRegular.flag, size: 17),
                        label: const Text('Gửi khiếu nại'),
                      ),
                    ],
                  ),
                ],
              ),
      ),
    );
  }
}
