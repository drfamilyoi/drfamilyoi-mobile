import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../features/orders/cart.dart';
import '../../features/orders/prescription_purchase.dart';
import '../../features/rx/ocr_service.dart';
import '../../features/subscription/subscription_api.dart' show vnd;
import '../../prototype/design.dart';
import '../consultation/consultation_views.dart'
    show openPatientConsultationChat;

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
  });
  final PrescriptionPurchaseApi api;
  final OpenPrescriptionChat openChat;
  final String? requestId;

  @override
  State<PrescriptionRequestsPage> createState() =>
      _PrescriptionRequestsPageState();
}

class _PrescriptionRequestsPageState extends State<PrescriptionRequestsPage> {
  late Future<List<PrescriptionRequest>> _requests = widget.api.list(
    queue: false,
  );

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
    return Screen(
      masthead: const Masthead(kicker: '', title: 'Toa đã gửi', back: true),
      onRefresh: _reload,
      bottomSafeArea: true,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FutureBuilder(
            future: _requests,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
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
              return ShellCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    for (final request in requests)
                      ListTile(
                        leading: const Icon(Icons.receipt_long_outlined),
                        title: Text(
                          DateFormat(
                            'dd/MM/yyyy HH:mm',
                          ).format(request.createdAt),
                        ),
                        subtitle: Text(request.statusLabel),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _openRequest(request),
                      ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class PrescriptionComposePage extends StatefulWidget {
  const PrescriptionComposePage({
    super.key,
    this.api = const PrescriptionPurchaseApi(),
    this.pickImage,
    this.readPrescription,
  });
  final PrescriptionPurchaseApi api;
  final Future<XFile?> Function(ImageSource)? pickImage;
  final Future<OcrResult> Function(File)? readPrescription;

  @override
  State<PrescriptionComposePage> createState() => _PrescriptionComposeState();
}

class _DraftLine {
  _DraftLine({
    String name = '',
    String details = '',
    this.startsExpanded = false,
  }) : name = TextEditingController(text: name),
       details = TextEditingController(text: details);

  final TextEditingController name, details;
  final bool startsExpanded;
  void dispose() {
    name.dispose();
    details.dispose();
  }
}

class _PrescriptionComposeState extends State<PrescriptionComposePage> {
  final _lines = <_DraftLine>[];
  XFile? _photo;
  String? _requestId, _contentType, _message, _error;
  bool _reading = false, _sending = false, _uploadStarted = false;
  bool get _busy => _reading || _sending;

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

  Future<void> _pick(ImageSource source) async {
    if (_busy) return;
    setState(() {
      _reading = true;
      _error = null;
    });
    try {
      final picker =
          widget.pickImage ??
          (source) => ImagePicker().pickImage(
            source: source,
            maxWidth: 2400,
            maxHeight: 3200,
            imageQuality: 90,
          );
      final photo = await picker(source);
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
      final type = switch (bytes.toList()) {
        [255, 216, 255, ...] => 'image/jpeg',
        [137, 80, 78, 71, 13, 10, 26, 10] => 'image/png',
        _ => null,
      };
      if (!mounted) return;
      if (type == null) {
        setState(() => _error = 'Vui lòng chọn ảnh JPG hoặc PNG.');
        return;
      }
      final oldPhoto = _photo;
      final oldLines = _lines.toList();
      setState(() {
        _photo = photo;
        _contentType = type;
        _requestId = widget.api.createRequestId();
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
        final read =
            widget.readPrescription ?? OcrService().analyzePrescription;
        final result = await read(File(photo.path));
        if (!mounted) return;
        setState(() {
          for (final drug in result.drugs.take(
            PrescriptionPurchaseApi.maxLines,
          )) {
            _lines.add(
              _DraftLine(
                name: _truncate(drug.name, 250),
                details: _truncate(
                  [
                    drug.dosage,
                    drug.instructions,
                  ].where((text) => text.trim().isNotEmpty).join('\n'),
                  500,
                ),
              ),
            );
          }
          if (result.drugs.length > PrescriptionPurchaseApi.maxLines) {
            _message =
                'Hiển thị 50 dòng đầu. Dược sĩ vẫn nhận được toàn bộ ảnh toa.';
          }
        });
      } catch (_) {
        if (mounted) {
          setState(
            () => _message =
                'Chưa đọc được chữ trên ảnh. Bạn vẫn có thể gửi ảnh để dược sĩ xem.',
          );
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Không mở được ảnh. Vui lòng thử lại.');
      }
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  String _truncate(String text, int max) =>
      text.length <= max ? text : text.substring(0, max);

  Future<void> _send() async {
    final photo = _photo;
    if (photo == null || _busy) return;
    if (_lines.any(
      (line) =>
          line.name.text.trim().isEmpty && line.details.text.trim().isNotEmpty,
    )) {
      setState(() => _error = 'Nhập tên cho những dòng có thông tin thuốc.');
      return;
    }
    FocusScope.of(context).unfocus();
    final lines = [
      for (final line in _lines)
        if (line.name.text.trim().isNotEmpty)
          PrescriptionLine(
            name: line.name.text.trim(),
            details: line.details.text.trim(),
          ),
    ];
    setState(() {
      _sending = true;
      _uploadStarted = true;
      _error = null;
    });
    try {
      await widget.api.upload(
        _requestId!,
        await photo.readAsBytes(),
        _contentType!,
      );
      await widget.api.submit(_requestId!, lines);
      _deleteTempPhoto(photo);
      _photo = null;
      if (!mounted) return;
      toast('Đã gửi toa cho dược sĩ.');
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => PrescriptionRequestsPage(api: widget.api),
        ),
      );
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Chưa gửi được toa. Vui lòng thử lại.');
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _removeLine(_DraftLine line) {
    setState(() => _lines.remove(line));
    WidgetsBinding.instance.addPostFrameCallback((_) => line.dispose());
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_sending,
    child: Screen(
      masthead: Masthead(
        kicker: '',
        title: 'Gửi toa thuốc',
        back: true,
        actions: [
          IconButton(
            tooltip: 'Toa đã gửi',
            onPressed: _sending
                ? null
                : () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => PrescriptionRequestsPage(api: widget.api),
                    ),
                  ),
            icon: const Icon(Icons.history),
          ),
        ],
      ),
      bottomSafeArea: true,
      footer: _photo == null || _reading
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
                if (!_uploadStarted) ...[
                  const SizedBox(height: 12),
                  if (_photo == null) ...[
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
                  ] else
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () => _pick(ImageSource.camera),
                          child: const Text('Chụp lại'),
                        ),
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () => _pick(ImageSource.gallery),
                          child: const Text('Đổi ảnh'),
                        ),
                      ],
                    ),
                ],
              ],
            ),
          ),
          if (_reading) ...[
            const SizedBox(height: 16),
            const LinearProgressIndicator(),
            const SizedBox(height: 8),
            const Text('Đang đọc ảnh toa thuốc…'),
          ],
          if (_photo == null && _error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: serif(14, color: T.red)),
          ],
          if (_photo != null && !_reading) ...[
            const SizedBox(height: 22),
            Text('Thuốc trong toa', style: serif(18, weight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(
              _message ?? 'Chạm vào dòng thuốc nếu cần chỉnh thông tin.',
              style: serif(14, color: T.n700),
            ),
            const SizedBox(height: 12),
            for (final line in _lines)
              Padding(
                key: ObjectKey(line),
                padding: const EdgeInsets.only(bottom: 10),
                child: _PrescriptionDraftRow(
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

class _PrescriptionDraftRow extends StatefulWidget {
  const _PrescriptionDraftRow({
    required this.line,
    required this.enabled,
    required this.onRemove,
  });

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
    return ShellCard(
      padding: EdgeInsets.zero,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ListenableBuilder(
          listenable: Listenable.merge([line.name, line.details]),
          builder: (context, _) {
            final name = line.name.text.trim();
            final details = line.details.text.trim();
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
              subtitle: _expanded || details.isEmpty
                  ? null
                  : Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(details, style: serif(14, color: T.n700)),
                    ),
              children: [
                const Divider(height: 16, color: T.n200),
                const SizedBox(height: 4),
                TextField(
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
                TextField(
                  controller: line.details,
                  enabled: enabled,
                  maxLength: 500,
                  minLines: 2,
                  maxLines: 5,
                  decoration: const InputDecoration(
                    labelText: 'Thông tin ghi trên toa',
                    counterText: '',
                  ),
                ),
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
  const PrescriptionPhoto({super.key, required this.image, this.height = 160});
  final ImageProvider image;
  final double height;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Phóng to ảnh toa thuốc',
    child: InkWell(
      onTap: () => showDialog<void>(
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
      ),
      child: Center(
        child: SizedBox(height: height, child: _image()),
      ),
    ),
  );

  Widget _image() => Image(
    image: image,
    semanticLabel: 'Ảnh toa thuốc',
    fit: BoxFit.contain,
    errorBuilder: (_, _, _) =>
        const Center(child: Text('Chưa tải được ảnh toa.')),
  );
}

class StoredPrescriptionPhoto extends StatefulWidget {
  const StoredPrescriptionPhoto({
    super.key,
    required this.api,
    required this.path,
  });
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
      return PrescriptionPhoto(image: NetworkImage(snapshot.data!));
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
  bool _openingChat = false;
  String? _cartError;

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
    );
    if (!added || _cartError != null) {
      setState(() => _cartError = added ? null : 'Giỏ thuốc đã đầy.');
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
              PrimaryButton(
                'Mở giỏ thuốc',
                onTap: () async {
                  await Navigator.of(context).pushNamed('s65');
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

  Future<void> _reload() async {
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
      if (mounted) toast('Chưa tải lại được toa thuốc.', error: true);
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

  @override
  Widget build(BuildContext context) {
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
          for (final (index, line) in request.lines.indexed)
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
                        _ => 'Chưa xác định được thuốc',
                      }, style: serif(14, color: T.n700))
                    else if (line.details case final details?
                        when details.trim().isNotEmpty)
                      Text(details, style: serif(14, color: T.n700)),
                    if (request.reviewed &&
                        line.canAddToCart &&
                        line.unitPriceVnd != null) ...[
                      const SizedBox(height: 6),
                      if (line.packaging case final packaging?)
                        Text(packaging, style: serif(14, color: T.n700)),
                      Text(
                        vnd(line.unitPriceVnd!),
                        style: serif(16, weight: FontWeight.w700),
                      ),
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
        ],
        if (request.reviewed &&
            request.lines.any((line) => line.classification == 'ETC') &&
            request.pharmacy != null) ...[
          const SizedBox(height: 12),
          ShellCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  request.pharmacy!.name,
                  style: serif(16, weight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  request.pharmacy!.address,
                  style: serif(14, color: T.n700),
                ),
              ],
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
