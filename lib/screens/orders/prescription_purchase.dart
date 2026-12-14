import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../features/family/family_service.dart' show hostMembers;
import '../../features/orders/cart.dart';
import '../../features/orders/prescription_purchase.dart';
import '../../features/orders/prescription_rx.dart';
import '../../features/rx/ocr_service.dart';
import '../../features/rx/prescription_image_source.dart';
import '../../features/rx/prescription_ocr_progress.dart';
import '../../features/subscription/subscription_api.dart' show vnd;
import '../../prototype/design.dart';
import '../consultation/consultation_views.dart'
    show openPatientConsultationChat;
import 'cart_button.dart';

typedef OpenPrescriptionChat =
    Future<void> Function(
      BuildContext context,
      String sessionId, {
      Widget? prescription,
    });

class PrescriptionRequestsPage extends StatefulWidget {
  const PrescriptionRequestsPage({
    super.key,
    this.api = const PrescriptionPurchaseApi(),
    this.openChat = openPatientConsultationChat,
    this.requestId,
    this.embedded = false,
    this.masthead,
    this.intro,
  });
  final PrescriptionPurchaseApi api;
  final OpenPrescriptionChat openChat;
  final String? requestId;
  final bool embedded;
  final Widget? masthead;
  final Widget? intro;

  @override
  State<PrescriptionRequestsPage> createState() =>
      _PrescriptionRequestsPageState();
}

class _PrescriptionRequestsPageState extends State<PrescriptionRequestsPage> {
  late Future<List<PrescriptionRequest>> _requests = widget.api.list(
    queue: false,
  );

  // DFOI-488: the result push is sent by the orders-routing cron (up to a minute after the pharmacist
  // answers) and never reaches onMessage while the app is in the background. So: reload on resume, and
  // ask again every 10 s while a request still waits for the pharmacist.
  AppLifecycleListener? _life;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    if (widget.requestId == null) {
      prescriptionPurchaseResultPushes.addListener(_refreshOnResult);
      _life = AppLifecycleListener(onResume: _refreshQuietly);
      _poll = Timer.periodic(resultPollInterval, (_) async {
        final waiting = await _requests.then((all) => all.any((r) => !r.settled), onError: (_) => false);
        if (waiting) _refreshQuietly();
      });
    }
  }

  @override
  void dispose() {
    prescriptionPurchaseResultPushes.removeListener(_refreshOnResult);
    _life?.dispose();
    _poll?.cancel();
    super.dispose();
  }

  void _refreshOnResult() {
    if (prescriptionPurchaseResultPushes.value != null) _reload();
  }

  /// Poll / resume: swap the list in only when it loaded, so a network blip does not replace the list
  /// with the retry button.
  Future<void> _refreshQuietly() async {
    try {
      final fresh = await widget.api.list(queue: false);
      if (mounted) setState(() { _requests = Future.value(fresh); });
    } catch (_) {}
  }

  Future<void> _reload() async {
    setState(() {
      _requests = widget.api.list(queue: false);
    });
    try {
      await _requests;
    } catch (_) {
      // The FutureBuilder displays the error and retry action.
    }
  }

  Future<void> _openRequest(PrescriptionRequest request) async {
    final sessionId = request.sessionId;
    final pane = _PrescriptionResult(
      request: request,
      api: widget.api,
      openChat: widget.openChat,
      embedded: sessionId != null,
    );
    try {
      if (sessionId != null) {
        await widget.openChat(context, sessionId, prescription: pane);
      } else {
        await Navigator.of(
          context,
        ).push(MaterialPageRoute<void>(builder: (_) => pane));
      }
      if (mounted) await _reload();
    } catch (_) {
      if (mounted) toast('Chưa mở được phiên tư vấn toa thuốc.', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.requestId case final id?) {
      return FutureBuilder(
        future: _requests,
        builder: (context, snapshot) {
          final request = snapshot.data
              ?.where((item) => item.id == id)
              .firstOrNull;
          if (request != null) {
            return _PrescriptionResult(
              request: request,
              api: widget.api,
              openChat: widget.openChat,
            );
          }
          return Screen(
            masthead: const Masthead(
              kicker: '',
              title: 'Kết quả toa thuốc',
              back: true,
            ),
            body: snapshot.connectionState == ConnectionState.waiting
                ? const LinearProgressIndicator()
                : SecondaryButton(
                    'Không tải được toa. Thử lại',
                    onTap: _reload,
                  ),
          );
        },
      );
    }
    final history = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.intro case final intro?) ...[
          intro,
          const SizedBox(height: 12),
        ],
        FutureBuilder(
          future: _requests,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting &&
                !snapshot.hasData) {
              return const LinearProgressIndicator();
            }
            if (snapshot.hasError) {
              return SecondaryButton(
                'Không tải được toa. Thử lại',
                onTap: _reload,
              );
            }
            final requests = snapshot.data!;
            if (requests.isEmpty) {
              return Text(
                'Bạn chưa gửi toa nào.',
                style: serif(14, color: T.n700),
              );
            }
            return Column(
              children: [
                for (final request in requests)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: ShellCard(
                      padding: EdgeInsets.zero,
                      child: ListTile(
                        key: ValueKey('prescription-request-${request.id}'),
                        leading: const Icon(
                          PhosphorIconsRegular.receipt,
                          color: T.green,
                        ),
                        title: Text(
                          'Toa ngày ${DateFormat('dd/MM/yyyy').format(request.createdAt)}',
                          style: serif(15, weight: FontWeight.w700),
                        ),
                        subtitle: Padding(
                          padding: const EdgeInsets.only(top: 5),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                request.statusLabel,
                                style: serif(
                                  14,
                                  weight: FontWeight.w600,
                                  color: request.reviewed ? T.green : T.ink,
                                ),
                              ),
                              Text(
                                '${DateFormat('HH:mm').format(request.createdAt)}'
                                ' · ${_requestContents(request)}',
                                style: serif(13, color: T.n700),
                              ),
                            ],
                          ),
                        ),
                        trailing: const Icon(
                          PhosphorIconsRegular.caretRight,
                          color: T.n600,
                          size: 18,
                        ),
                        onTap: () => _openRequest(request),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
    if (widget.embedded) {
      return RefreshIndicator(
        onRefresh: _reload,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(T.pageH, 8, T.pageH, 24),
          children: [history],
        ),
      );
    }
    return Screen(
      masthead:
          widget.masthead ??
          const Masthead(kicker: '', title: 'Lịch sử toa thuốc', back: true),
      onRefresh: _reload,
      bottomSafeArea: true,
      body: history,
    );
  }

  String _requestContents(PrescriptionRequest request) {
    final count = request.drugCount ?? request.lines.length;
    return count > 0 ? '$count dòng thuốc' : 'Ảnh toa thuốc';
  }
}

class PrescriptionComposePage extends StatefulWidget {
  const PrescriptionComposePage({
    super.key,
    this.api = const PrescriptionPurchaseApi(),
    this.pickImage,
    this.readPrescription,
    this.returnOnSent = false,
    this.members,
  });
  final PrescriptionPurchaseApi api;

  /// Test truyền vào; app đọc [hostMembers] (rỗng khi không làm chủ nhóm nào).
  final Future<List<({String id, String name})>> Function()? members;
  final Future<XFile?> Function(ImageSource)? pickImage;
  final Future<OcrResult> Function(File)? readPrescription;
  final bool returnOnSent;

  @override
  State<PrescriptionComposePage> createState() => _PrescriptionComposeState();
}

class _DraftLine {
  _DraftLine({String name = '', Rx rx = const Rx(), this.startsExpanded = false})
    : name = TextEditingController(text: name),
      rx = RxControllers(rx);

  final TextEditingController name;

  /// DFOI-496: mỗi trường của toa một ô.
  final RxControllers rx;
  final bool startsExpanded;
  void dispose() {
    name.dispose();
    rx.dispose();
  }
}

class _PrescriptionComposeState extends State<PrescriptionComposePage> {
  final _lines = <_DraftLine>[];
  XFile? _photo;
  String? _requestId, _contentType, _message, _error;
  bool _reading = false, _sending = false, _picking = false;
  bool _submitAttempted = false, _checkingSubmission = false;
  int _readVersion = 0;

  List<({String id, String name})> _members = const [];
  String? _forMember; // 187: null = toa của tôi

  @override
  void initState() {
    super.initState();
    (widget.members ?? hostMembers)().then((m) {
      if (mounted) setState(() => _members = m);
    }, onError: (Object _) {});
  }

  bool get _canChangePhoto => !_sending && !_picking && !_checkingSubmission;
  bool get _busy => _reading || !_canChangePhoto;

  void _deleteTempPhoto(XFile? file) {
    final path = file?.path;
    if (path == null || path.isEmpty) return;
    final lower = path.toLowerCase();
    if (!lower.contains('/cache/') && !lower.contains('\\cache\\') && !lower.contains('/tmp/')) {
      return;
    }
    try {
      final f = File(path);
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
  }

  @override
  void dispose() {
    _deleteTempPhoto(_photo);
    for (final line in _lines) {
      line.dispose();
    }
    super.dispose();
  }

  Future<void> _changePhoto() async {
    if (!_canChangePhoto) return;
    if (_submitAttempted) {
      setState(() {
        _checkingSubmission = true;
        _error = null;
      });
      try {
        final requests = await widget.api.list(queue: false);
        if (!mounted) return;
        if (requests.any((request) => request.id == _requestId)) {
          toast('Toa này đã được gửi cho dược sĩ.');
          _openHistory();
          return;
        }
      } catch (_) {
        if (mounted) {
          setState(
            () => _error =
                'Chưa kiểm tra được toa đã gửi. Hãy thử lại trước khi đổi ảnh.',
          );
        }
        return;
      } finally {
        if (mounted) setState(() => _checkingSubmission = false);
      }
    }
    if (!mounted) return;
    final source = await choosePrescriptionImageSource(
      context,
      title: 'Đổi ảnh toa thuốc',
    );
    if (mounted && source != null) await _pick(source);
  }

  Future<void> _pick(ImageSource source) async {
    if (!_canChangePhoto) return;
    setState(() {
      _picking = true;
      _error = null;
    });
    XFile? photo;
    String? type;
    try {
      final picker =
          widget.pickImage ??
          (source) => ImagePicker().pickImage(
            source: source,
            maxWidth: 2400,
            maxHeight: 3200,
            imageQuality: 90,
          );
      photo = await picker(source);
      if (photo == null || !mounted) return;
      if (await photo.length() > PrescriptionPurchaseApi.maxPhotoBytes) {
        if (mounted) {
          setState(
            () => _error = 'Ảnh tối đa 10 MB. Vui lòng chọn ảnh nhỏ hơn.',
          );
        }
        return;
      }

      final bytes = await photo.openRead(0, 8).first;
      type = switch (bytes.toList()) {
        [255, 216, 255, ...] => 'image/jpeg',
        [137, 80, 78, 71, 13, 10, 26, 10] => 'image/png',
        _ => null,
      };
      if (!mounted) return;
      if (type == null) {
        setState(() => _error = 'Vui lòng chọn ảnh JPG hoặc PNG.');
        return;
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Không mở được ảnh. Vui lòng thử lại.');
      }
      return;
    } finally {
      if (mounted) setState(() => _picking = false);
    }
    await _readPhoto(photo, type);
  }

  Future<void> _readPhoto(XFile photo, String contentType) async {
    final version = ++_readVersion;
    final oldPhoto = _photo;
    final oldLines = _lines.toList();
    setState(() {
      _photo = photo;
      _contentType = contentType;
      _requestId = widget.api.createRequestId();
      _submitAttempted = false;
      _reading = true;
      _lines.clear();
      _message = null;
    });
    if (oldPhoto != null && oldPhoto.path != photo.path) {
      _deleteTempPhoto(oldPhoto);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final line in oldLines) {
        line.dispose();
      }
    });
    try {
      final read = widget.readPrescription ?? OcrService().analyzePrescription;
      final result = await read(File(photo.path));
      if (!mounted || version != _readVersion) return;
      setState(() {
        for (final drug in result.drugs.take(
          PrescriptionPurchaseApi.maxLines,
        )) {
          _lines.add(
            _DraftLine(name: _truncate(drug.name, 250), rx: Rx.fromOcr(drug)),
          );
        }
        if (result.drugs.length > PrescriptionPurchaseApi.maxLines) {
          _message =
              'Hiển thị 50 dòng đầu. Dược sĩ vẫn nhận được toàn bộ ảnh toa.';
        }
      });
    } catch (_) {
      if (!mounted || version != _readVersion) return;
      setState(
        () => _message =
            'Chưa đọc được chữ trên ảnh. Bạn vẫn có thể đổi ảnh hoặc gửi ảnh hiện tại.',
      );
    } finally {
      if (mounted && version == _readVersion) setState(() => _reading = false);
    }
  }

  String _truncate(String text, int max) =>
      text.length <= max ? text : text.substring(0, max);

  Future<void> _send() async {
    final photo = _photo;
    if (photo == null || _busy) return;
    for (final line in _lines) {
      final name = line.name.text.trim();
      if (name.isEmpty && !line.rx.value.isEmpty) {
        setState(() => _error = 'Nhập tên cho những dòng có thông tin thuốc.');
        return;
      }
    }
    FocusScope.of(context).unfocus();
    final lines = [
      for (final line in _lines)
        if (line.name.text.trim().isNotEmpty)
          PrescriptionLine(
            name: line.name.text.trim(),
            // App cũ chỉ đọc "details": gửi kèm bản tóm tắt.
            details: _truncate(line.rx.value.summary, 500),
            // 184: người dùng không sửa liều. Máy đọc ra liều sai luật thì không gửi liều; dược sĩ ghi theo ảnh toa.
            rx: line.rx.error == null ? line.rx.value : null,
          ),
    ];
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await widget.api.upload(
        _requestId!,
        await photo.readAsBytes(),
        _contentType!,
      );
      if (!mounted) return;
      _submitAttempted = true;
      await widget.api.submit(_requestId!, lines, forMemberId: _forMember);
      _deleteTempPhoto(photo);
      _photo = null;
      if (!mounted) return;
      toast('Đã gửi toa cho dược sĩ.');
      _openHistory();
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = _submitAttempted
              ? 'Chưa xác nhận được toa đã gửi. Bạn có thể thử lại hoặc đổi ảnh.'
              : 'Chưa gửi được toa. Vui lòng thử lại.',
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _openHistory() {
    if (widget.returnOnSent) {
      Navigator.of(context).pop(true);
      return;
    }
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => PrescriptionRequestsPage(api: widget.api),
      ),
    );
  }

  void _removeLine(_DraftLine line) {
    setState(() => _lines.remove(line));
    WidgetsBinding.instance.addPostFrameCallback((_) => line.dispose());
  }

  @override
  Widget build(BuildContext context) {
    final photo = _photo;
    if (_reading && photo != null) {
      return PrescriptionOcrProgress(
        file: File(photo.path),
        description:
            'Bạn sẽ đối chiếu tên thuốc và liều với toa trước khi gửi cho dược sĩ.',
        onClose: () => Navigator.of(context).maybePop(),
        footer: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_error case final error?) ...[
              Semantics(
                liveRegion: true,
                child: Text(error, style: serif(14, color: T.shell)),
              ),
              const SizedBox(height: 8),
            ],
            PrimaryButton(
              'Đổi ảnh',
              key: const ValueKey('rx-change-photo'),
              icon: Icons.image_outlined,
              onTap: _canChangePhoto ? _changePhoto : null,
            ),
          ],
        ),
      );
    }
    return PopScope(
      canPop: !_sending,
      child: Screen(
        masthead: Masthead(kicker: '', title: 'Gửi toa thuốc', back: true),
        bottomSafeArea: true,
        footer: _photo == null
            ? null
            : DecoratedBox(
                decoration: const BoxDecoration(
                  color: T.shell,
                  border: Border(top: BorderSide(color: T.n200)),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(T.pageH, 12, T.pageH, 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_error case final error?) ...[
                        Text(error, style: serif(14, color: T.red)),
                        const SizedBox(height: 8),
                      ],
                      SecondaryButton(
                        _checkingSubmission ? 'Đang kiểm tra toa…' : 'Đổi ảnh',
                        key: const ValueKey('rx-change-photo'),
                        icon: Icons.image_outlined,
                        onTap: _canChangePhoto ? _changePhoto : null,
                      ),
                      const SizedBox(height: 8),
                      PrimaryButton(
                        _sending ? 'Đang gửi toa…' : 'Gửi dược sĩ miễn phí',
                        onTap: _busy ? null : _send,
                      ),
                    ],
                  ),
                ),
              ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_members.isNotEmpty) ...[
              ShellCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Toa của ai?', style: serif(18, weight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    Text(
                      'Mua hộ người thân: dược sĩ xem hồ sơ sức khoẻ của người đó, thuốc vào lịch uống của họ.',
                      style: serif(14, color: T.n700),
                    ),
                    const SizedBox(height: 10),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      Chip2('Tôi', key: const ValueKey('rx-for-me'), selected: _forMember == null,
                          onTap: _sending ? null : () => setState(() => _forMember = null)),
                      for (final m in _members)
                        Chip2(m.name, key: ValueKey('rx-for-${m.id}'), selected: _forMember == m.id,
                            onTap: _sending ? null : () => setState(() => _forMember = m.id)),
                    ]),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],
            ShellCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Ảnh toa thuốc',
                    style: serif(18, weight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  if (_photo case final photo?)
                    PrescriptionPhoto(
                      image: FileImage(File(photo.path)),
                      height: 112,
                    )
                  else
                    Text(
                      'Chụp rõ cả trang toa. JPG hoặc PNG, tối đa 10 MB.',
                      style: serif(14, color: T.n700),
                    ),
                  if (_photo == null) ...[
                    const SizedBox(height: 12),
                    PrimaryButton(
                      'Chụp ảnh toa thuốc',
                      icon: Icons.photo_camera_outlined,
                      onTap: _busy ? null : () => _pick(ImageSource.camera),
                    ),
                    const SizedBox(height: 8),
                    SecondaryButton(
                      'Chọn từ thư viện',
                      icon: Icons.photo_library_outlined,
                      onTap: _busy ? null : () => _pick(ImageSource.gallery),
                    ),
                  ],
                ],
              ),
            ),
            if (_photo == null && _error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: serif(14, color: T.red)),
            ],
            if (_photo != null) ...[
              const SizedBox(height: 22),
              Text(
                'Thuốc trong toa',
                style: serif(18, weight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Text(
                _message ?? 'Kiểm tra tên thuốc. Liều dùng do dược sĩ đối chiếu với ảnh toa và xác nhận.',
                style: serif(14, color: T.n700),
              ),
              const SizedBox(height: 12),
              for (final (index, line) in _lines.indexed)
                Padding(
                  key: ObjectKey(line),
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _PrescriptionDraftRow(
                    index: index,
                    line: line,
                    enabled: !_sending,
                    onRemove: () => _removeLine(line),
                  ),
                ),
              if (_lines.length < PrescriptionPurchaseApi.maxLines)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _sending
                        ? null
                        : () => setState(
                            () => _lines.add(_DraftLine(startsExpanded: true)),
                          ),
                    icon: const Icon(Icons.add),
                    label: const Text('Thêm dòng thuốc'),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PrescriptionDraftRow extends StatefulWidget {
  const _PrescriptionDraftRow({
    required this.index,
    required this.line,
    required this.enabled,
    required this.onRemove,
  });

  final int index;
  final _DraftLine line;
  final bool enabled;
  final VoidCallback onRemove;

  @override
  State<_PrescriptionDraftRow> createState() => _PrescriptionDraftRowState();
}

class _PrescriptionDraftRowState extends State<_PrescriptionDraftRow> {
  late bool _expanded = widget.line.startsExpanded;

  @override
  Widget build(BuildContext context) {
    final line = widget.line;
    final enabled = widget.enabled;
    final index = widget.index;
    return ShellCard(
      padding: EdgeInsets.zero,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ListenableBuilder(
          listenable: Listenable.merge([line.name, line.rx.listenable]),
          builder: (context, _) {
            final name = line.name.text.trim();
            final summary = line.rx.value.summary;
            final uncertain = line.rx.uncertain;
            return ExpansionTile(
              enabled: enabled,
              initiallyExpanded: line.startsExpanded,
              onExpansionChanged: (expanded) =>
                  setState(() => _expanded = expanded),
              maintainState: true,
              tilePadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 4,
              ),
              childrenPadding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
              title: Text(
                name.isEmpty ? 'Thuốc chưa có tên' : name,
                style: serif(16, weight: FontWeight.w700),
              ),
              subtitle: _expanded || (summary.isEmpty && !uncertain)
                  ? null
                  : Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (uncertain)
                            Text(
                              'Cần kiểm tra lại với ảnh toa',
                              key: ValueKey('rx-draft-uncertain-$index'),
                              style: serif(13, weight: FontWeight.w600, color: T.amber),
                            ),
                          if (summary.isNotEmpty)
                            Text(
                              summary,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: serif(14, color: T.n700),
                            ),
                        ],
                      ),
                    ),
              children: [
                const Divider(height: 16, color: T.n200),
                const SizedBox(height: 4),
                TextField(
                  key: ValueKey('rx-draft-name-$index'),
                  controller: line.name,
                  enabled: enabled,
                  maxLength: 250,
                  minLines: 1,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Tên thuốc',
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 16),
                Text('Liều máy đọc từ toa', style: serif(14, weight: FontWeight.w700)),
                const SizedBox(height: 2),
                // 184: chỉ để xem. Dược sĩ đối chiếu với ảnh toa, sửa nếu máy đọc sai và xác nhận.
                Text(
                  'Dược sĩ sẽ đối chiếu với ảnh toa và xác nhận liều. Bạn không cần sửa.',
                  key: ValueKey('rx-draft-confirm-$index'),
                  style: serif(13, color: T.n700),
                ),
                const SizedBox(height: 8),
                if (line.rx.value.isEmpty)
                  Text('Máy chưa đọc được liều.', style: serif(14, color: T.n700))
                else
                  RxFacts(line.rx.value, key: ValueKey('rx-draft-facts-$index')),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: enabled ? widget.onRemove : null,
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Bỏ dòng thuốc'),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class PrescriptionPhoto extends StatelessWidget {
  const PrescriptionPhoto({
    super.key,
    required this.image,
    this.height = 160,
    this.fullScreen = false,
  });

  final ImageProvider image;
  final double height;
  final bool fullScreen;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Phóng to ảnh toa thuốc',
    child: InkWell(
      onTap: () => fullScreen ? _expand(context) : _openDialog(context),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Center(
            child: SizedBox(height: height, child: _image()),
          ),
          if (fullScreen)
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: ExcludeSemantics(
                  child: Text(
                    'Xem toàn màn hình',
                    style: serif(14, weight: FontWeight.w600, color: T.green),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );

  Future<void> _openDialog(BuildContext context) => showDialog<void>(
    context: context,
    builder: (context) => Dialog(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: IconButton(
              tooltip: 'Đóng ảnh',
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.pop(context),
            ),
          ),
          Flexible(child: InteractiveViewer(maxScale: 5, child: _image())),
        ],
      ),
    ),
  );

  Future<void> _expand(BuildContext context) =>
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (context) => Scaffold(
            backgroundColor: Colors.black,
            appBar: AppBar(
              backgroundColor: Colors.black,
              foregroundColor: Colors.white,
              title: const Text('Ảnh toa gốc'),
              leading: const CloseButton(),
            ),
            body: SafeArea(
              top: false,
              child: InteractiveViewer(
                maxScale: 5,
                child: Center(child: _image(textColor: Colors.white)),
              ),
            ),
          ),
        ),
      );

  Widget _image({Color? textColor}) => Image(
    image: image,
    semanticLabel: 'Ảnh toa thuốc',
    fit: BoxFit.contain,
    errorBuilder: (_, _, _) => Center(
      child: Text('Chưa tải được ảnh toa.', style: TextStyle(color: textColor)),
    ),
  );
}

class StoredPrescriptionPhoto extends StatefulWidget {
  const StoredPrescriptionPhoto({
    super.key,
    required this.api,
    required this.path,
    this.fullScreen = false,
  });
  final bool fullScreen;
  final PrescriptionPurchaseApi api;
  final String path;

  @override
  State<StoredPrescriptionPhoto> createState() =>
      _StoredPrescriptionPhotoState();
}

class _StoredPrescriptionPhotoState extends State<StoredPrescriptionPhoto> {
  late Future<String> _url = widget.api.photoUrl(widget.path);

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _url,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) {
        return const LinearProgressIndicator();
      }
      if (snapshot.hasError) {
        return SecondaryButton(
          'Tải lại ảnh toa',
          onTap: () {
            setState(() {
              _url = widget.api.photoUrl(widget.path);
            });
          },
        );
      }
      return PrescriptionPhoto(
        image: NetworkImage(snapshot.data!),
        fullScreen: widget.fullScreen,
      );
    },
  );
}

class _PrescriptionResult extends StatefulWidget {
  const _PrescriptionResult({
    required this.request,
    required this.api,
    required this.openChat,
    this.embedded = false,
  });
  final PrescriptionRequest request;
  final PrescriptionPurchaseApi api;
  final OpenPrescriptionChat openChat;
  final bool embedded;

  @override
  State<_PrescriptionResult> createState() => _PrescriptionResultState();
}

class _PrescriptionResultState extends State<_PrescriptionResult> {
  late var request = widget.request;
  PrescriptionPurchaseApi get api => widget.api;
  bool _openingChat = false, _cancelling = false;
  String? _cartError;

  // DFOI-488: same as the list page — reload on resume, and every 10 s until the pharmacist answers.
  late final AppLifecycleListener _life;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    prescriptionPurchaseResultPushes.addListener(_onResult);
    _life = AppLifecycleListener(onResume: () => _reload(quiet: true));
    if (!request.settled) {
      _poll = Timer.periodic(resultPollInterval, (t) {
        request.settled ? t.cancel() : _reload(quiet: true);
      });
    }
  }

  @override
  void dispose() {
    prescriptionPurchaseResultPushes.removeListener(_onResult);
    _life.dispose();
    _poll?.cancel();
    super.dispose();
  }

  void _onResult() {
    if (prescriptionPurchaseResultPushes.value == request.id) _reload();
  }

  void _addToCart(int index, PrescriptionLine line) {
    if (!cart.acceptsSource(request.id)) {
      setState(
        () => _cartError =
            'Hãy xử lý giỏ hiện tại trước khi thêm thuốc từ toa này.',
      );
      return;
    }
    final added = cart.add(
      '${request.id}:$index',
      line.productName ?? line.name,
      packaging: line.packaging,
      prescriptionId: request.id,
      prescriptionLine: index,
      unitPriceVnd: line.unitPriceVnd,
      quoteDeliveryFeeVnd: request.quoteDeliveryFeeVnd,
      forMemberId: request.forMemberId,
      forMemberName: request.forMemberName,
    );
    if (!added || _cartError != null) {
      setState(() {
        _cartError = added
            ? null
            : cart.quantityOf('${request.id}:$index') >= Cart.maxQuantity
            ? 'Mỗi loại thuốc có thể thêm tối đa ${Cart.maxQuantity} đơn vị.'
            : 'Giỏ đã đủ ${Cart.maxLines} loại thuốc.';
      });
    }
  }

  Widget _cartFooter() => ValueListenableBuilder<List<CartLine>>(
    valueListenable: cart,
    builder: (context, lines, _) {
      final count = lines.fold<int>(
        0,
        (total, line) =>
            total + (line.prescriptionId == request.id ? line.quantity : 0),
      );
      final message =
          _cartError ?? (count == 0 ? null : 'Đã thêm $count sản phẩm vào giỏ');
      return DecoratedBox(
        decoration: const BoxDecoration(
          color: T.shell,
          border: Border(top: BorderSide(color: T.n200)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(T.pageH, 10, T.pageH, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (message != null) ...[
                Semantics(
                  liveRegion: true,
                  child: Text(
                    message,
                    style: serif(
                      14,
                      color: _cartError == null ? T.n700 : T.red,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              CartButton(
                key: const ValueKey('prescription-cart'),
                label: 'Mở giỏ thuốc',
                onReturn: () {
                  if (mounted && _cartError != null) {
                    setState(() => _cartError = null);
                  }
                },
              ),
            ],
          ),
        ),
      );
    },
  );

  /// [quiet]: a background poll or resume — no toast every 10 s while offline.
  Future<void> _reload({bool quiet = false}) async {
    try {
      final requests = await api.list(queue: false);
      if (!mounted) return;
      for (final updated in requests) {
        if (updated.id == request.id) {
          setState(() => request = updated);
          break;
        }
      }
    } catch (_) {
      if (mounted && !quiet) toast('Chưa tải lại được toa thuốc.', error: true);
    }
  }

  Future<void> _openChat(String sessionId) async {
    if (_openingChat) return;
    setState(() => _openingChat = true);
    try {
      await widget.openChat(
        context,
        sessionId,
        prescription: _PrescriptionResult(
          request: request,
          api: api,
          openChat: widget.openChat,
          embedded: true,
        ),
      );
      if (mounted) await _reload();
    } catch (_) {
      if (mounted) toast('Chưa mở được trò chuyện với dược sĩ.', error: true);
    } finally {
      if (mounted) setState(() => _openingChat = false);
    }
  }

  Future<void> _cancel() async {
    final ok = await showClinicalConfirmation(
      context,
      const ClinicalConfirmation(
        title: 'Huỷ toa này?',
        message: 'Dược sĩ sẽ không xem toa này nữa và trò chuyện về toa sẽ đóng. Bạn có thể gửi lại toa sau.',
        confirmLabel: 'Huỷ toa',
        cancelLabel: 'Giữ toa',
        destructive: true,
        confirmKey: ValueKey('rx-cancel-confirm'),
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _cancelling = true);
    try {
      await api.cancel(request.id);
      if (cart.value.firstOrNull?.prescriptionId == request.id) cart.clear();
      if (!mounted) return;
      toast('Đã huỷ toa.');
      await _reload();
    } catch (e) {
      if (mounted) toast(prescriptionCancelError(e), error: true);
    } finally {
      if (mounted) setState(() => _cancelling = false);
    }
  }

  Widget _counterLocation() => ShellCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          request.counterAddress != null
              ? 'Địa chỉ mua tại quầy'
              : request.pharmacy!.name,
          style: serif(16, weight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          request.counterAddress ?? request.pharmacy!.address,
          style: serif(14, color: T.n700),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final counterIndex =
        request.reviewed &&
            (request.counterAddress != null || request.pharmacy != null)
        ? request.lines.indexWhere((line) => line.classification == 'ETC')
        : -1;
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          request.statusLabel,
          style: serif(18, weight: FontWeight.w700, color: T.green),
        ),
        Text(
          DateFormat('dd/MM/yyyy HH:mm').format(request.createdAt),
          style: serif(14, color: T.n700),
        ),
        if (request.forMemberName case final member?)
          Text('Mua hộ: $member', style: serif(14, weight: FontWeight.w600)),
        if (!widget.embedded && request.sessionId != null) ...[
          const SizedBox(height: 12),
          PrimaryButton(
            request.reviewed ? 'Xem lại trò chuyện' : 'Nhắn dược sĩ',
            icon: Icons.chat_bubble_outline,
            onTap: _openingChat ? null : () => _openChat(request.sessionId!),
          ),
        ],
        const SizedBox(height: 12),
        if (request.imagePath case final path?)
          ShellCard(
            child: StoredPrescriptionPhoto(api: api, path: path),
          ),
        if (request.reviewNote case final note?) ...[
          const SizedBox(height: 16),
          ShellCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Lời nhắn của dược sĩ',
                  style: serif(16, weight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(note, style: serif(14)),
              ],
            ),
          ),
        ],
        if (request.lines.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(
            request.reviewed ? 'Kết quả từng thuốc' : 'Danh sách gửi dược sĩ',
            style: serif(18, weight: FontWeight.w700),
          ),
          for (final (index, line) in request.lines.indexed) ...[
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: ShellCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      line.productName ?? line.name,
                      style: serif(16, weight: FontWeight.w700),
                    ),
                    if (line.strength case final strength?
                        when strength.trim().isNotEmpty)
                      Text(strength, style: serif(14, color: T.n700)),
                    if (request.reviewed)
                      Text(switch (line.classification) {
                        'OTC' => 'Có thể mua online',
                        'ETC' => 'Mua tại quầy. Mang theo toa thuốc.',
                        'NONE' => 'Dược sĩ không bán thuốc này. Xem lời nhắn của dược sĩ.',
                        _ => 'Chưa xác định được thuốc',
                      }, style: serif(14, color: T.n700)),
                    // DFOI-496 AC4: liều vẫn hiện sau khi dược sĩ đã xem.
                    if (line.rx case final rx? when !rx.isEmpty)
                      RxFacts(
                        rx,
                        original: line.rxOriginal,
                        reason: line.rxReason,
                        flagUncertain: !request.reviewed,
                      )
                    else if (line.details case final details?
                        when details.trim().isNotEmpty)
                      Text(details, style: serif(14, color: T.n700)),
                    if (request.reviewed &&
                        line.packaging != null &&
                        (!line.canAddToCart || line.unitPriceVnd == null))
                      Text(
                        'Đơn vị: ${line.packaging}',
                        style: serif(14, color: T.n700),
                      ),
                    if (request.reviewed &&
                        line.canAddToCart &&
                        line.unitPriceVnd != null) ...[
                      const SizedBox(height: 6),
                      Text(switch (line.packaging) {
                        final unit? =>
                          '${vnd(line.unitPriceVnd!)}/${unit.toLowerCase()}',
                        null => vnd(line.unitPriceVnd!),
                      }, style: serif(16, weight: FontWeight.w700)),
                    ],
                    if (request.reviewed && line.canAddToCart) ...[
                      const SizedBox(height: 8),
                      SecondaryButton(
                        'Thêm vào giỏ',
                        onTap: () => _addToCart(index, line),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (index == counterIndex) ...[
              const SizedBox(height: 12),
              const Divider(
                key: ValueKey('prescription-counter-divider'),
                height: 1,
                color: T.n200,
              ),
              const SizedBox(height: 12),
              _counterLocation(),
            ],
          ],
        ],
        if (!request.cancelled) ...[
          const SizedBox(height: 24),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const ValueKey('rx-cancel'),
              onPressed: _cancelling ? null : _cancel,
              child: Text('Huỷ toa', style: serif(15, weight: FontWeight.w600, color: T.red)),
            ),
          ),
        ],
      ],
    );
    final footer =
        request.reviewed && request.lines.any((line) => line.canAddToCart)
        ? _cartFooter()
        : null;
    if (widget.embedded) {
      return Column(
        children: [
          Expanded(
            child: RefreshIndicator(
              onRefresh: _reload,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(T.pageH),
                child: body,
              ),
            ),
          ),
          if (footer != null) SafeArea(top: false, child: footer),
        ],
      );
    }
    return Screen(
      masthead: const Masthead(
        kicker: '',
        title: 'Chi tiết toa thuốc',
        back: true,
      ),
      onRefresh: _reload,
      bottomSafeArea: true,
      body: body,
      footer: footer,
    );
  }
}

class FindPharmacyButton extends StatelessWidget {
  const FindPharmacyButton({
    super.key,
    this.api = const PrescriptionPurchaseApi(),
  });
  final PrescriptionPurchaseApi api;

  @override
  Widget build(BuildContext context) => SecondaryButton(
    'Tìm nhà thuốc',
    icon: Icons.location_on_outlined,
    onTap: () => Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => _PurchasePharmacies(api: api))),
  );
}

class _PurchasePharmacies extends StatefulWidget {
  const _PurchasePharmacies({required this.api});
  final PrescriptionPurchaseApi api;

  @override
  State<_PurchasePharmacies> createState() => _PurchasePharmaciesState();
}

class _PurchasePharmaciesState extends State<_PurchasePharmacies> {
  late Future<List<PurchasePharmacy>> _pharmacies = widget.api.pharmacies();

  Future<void> _openMaps(String query) async {
    final url = Uri.https('www.google.com', '/maps/search/', {
      'api': '1',
      'query': query,
    });
    try {
      if (await launchUrl(url, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // Keep the directory open if Maps is unavailable.
    }
    if (mounted) toast('Không mở được bản đồ.', error: true);
  }

  @override
  Widget build(BuildContext context) => Screen.slivers(
    masthead: const Masthead(kicker: '', title: 'Tìm nhà thuốc', back: true),
    slivers: [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Mang theo toa hợp lệ để dược sĩ tại quầy kiểm tra.',
                style: serif(14, color: T.n700),
              ),
            ],
          ),
        ),
      ),
      FutureBuilder(
        future: _pharmacies,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const SliverToBoxAdapter(child: LinearProgressIndicator());
          }
          if (snapshot.hasError) {
            return SliverToBoxAdapter(
              child: SecondaryButton(
                'Tải lại danh sách nhà thuốc',
                onTap: () {
                  setState(() {
                    _pharmacies = widget.api.pharmacies();
                  });
                },
              ),
            );
          }
          final pharmacies = snapshot.data!;
          if (pharmacies.isEmpty) {
            return const SliverToBoxAdapter(
              child: Text('Chưa có địa chỉ nhà thuốc đối tác.'),
            );
          }
          return SliverList.builder(
            itemCount: pharmacies.length,
            itemBuilder: (context, index) {
              final pharmacy = pharmacies[index];
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: ShellCard(
                  padding: EdgeInsets.zero,
                  child: ListTile(
                    title: Text(pharmacy.name),
                    subtitle: Text(pharmacy.address),
                    trailing: const Icon(Icons.directions_outlined),
                    onTap: () =>
                        _openMaps('${pharmacy.name}, ${pharmacy.address}'),
                  ),
                ),
              );
            },
          );
        },
      ),
    ],
  );
}
