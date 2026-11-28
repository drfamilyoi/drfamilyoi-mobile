import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../features/consultation/consultation_workspace_navigation.dart';
import '../../features/orders/prescription_purchase.dart';
import '../../prototype/design.dart' show PrimaryButton;
import '../../screens/orders/prescription_purchase.dart'
    show StoredPrescriptionPhoto;
import '../design.dart';

class PrescriptionReviewDetail extends StatefulWidget {
  const PrescriptionReviewDetail({
    super.key,
    required this.request,
    required this.api,
    Future<void> Function(BuildContext, String)? openChat,
    bool openChatOnEntry = false,
  }) : _standalone = openChat != null || openChatOnEntry;
  final PrescriptionRequest request;
  final PrescriptionPurchaseApi api;

  // Route builders already on the navigator can retain the old arguments during hot reload.
  final bool _standalone;

  @override
  State<PrescriptionReviewDetail> createState() => _ReviewPrescriptionState();
}

class _ReviewPrescriptionState extends State<PrescriptionReviewDetail> {
  late final _decisions = [
    for (final line in widget.request.lines) line.classification,
  ];
  bool get _editable =>
      !widget.request.reviewed ||
      (widget.request.quoteDeliveryFeeVnd == null &&
          widget.request.lines.any((line) => line.classification != 'ETC'));
  bool get _hasOnlineLines => _decisions.contains('OTC');
  late final _note = TextEditingController(text: widget.request.reviewNote);
  late final _deliveryFee = TextEditingController(
    text: widget.request.quoteDeliveryFeeVnd?.toString() ?? '',
  );
  late final _prices = [
    for (final line in widget.request.lines)
      TextEditingController(text: line.unitPriceVnd?.toString()),
  ];
  late final _packaging = [
    for (final line in widget.request.lines)
      TextEditingController(text: line.packaging),
  ];
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    _deliveryFee.dispose();
    for (final controller in [..._prices, ..._packaging]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _finish({bool release = false}) async {
    if (_busy) return;
    if (!release && _decisions.contains(null)) {
      setState(() => _error = 'Chọn cách mua cho từng thuốc.');
      return;
    }
    if (!release && _decisions.isEmpty && _note.text.trim().isEmpty) {
      setState(() => _error = 'Nhập lời nhắn hướng dẫn người dùng.');
      return;
    }
    final fee = !release && _hasOnlineLines
        ? int.tryParse(_deliveryFee.text.trim())
        : 0;
    if (fee == null || fee < 0 || fee > 1000000) {
      setState(() => _error = 'Nhập phí giao hàng từ 0 đến 1.000.000 ₫.');
      return;
    }
    final lines = <PrescriptionReviewLine>[];
    if (!release) {
      for (final (index, decision) in _decisions.indexed) {
        final online = decision == 'OTC';
        final price = online ? int.tryParse(_prices[index].text.trim()) : null;
        final packaging = online ? _packaging[index].text.trim() : null;
        if (online &&
            (price == null ||
                price < 1 ||
                price > 100000000 ||
                packaging!.isEmpty ||
                packaging.length > 250)) {
          setState(
            () => _error =
                'Điền quy cách và đơn giá hợp lệ cho ${widget.request.lines[index].name}.',
          );
          return;
        }
        lines.add((
          classification: decision!,
          packaging: packaging,
          unitPriceVnd: price,
        ));
      }
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (release) {
        await widget.api.release(widget.request.id);
      } else {
        await widget.api.review(
          widget.request.id,
          lines,
          _note.text.trim(),
          deliveryFeeVnd: fee,
        );
      }
      if (!mounted) return;
      notify(
        context,
        release ? 'Đã trả toa về hàng đợi.' : 'Đã gửi kết quả cho người dùng.',
      );
      Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Chưa cập nhật được toa. Vui lòng thử lại.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmRelease() async {
    final release = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Trả toa về hàng đợi?'),
        content: const Text(
          'Dược sĩ khác có thể tiếp nhận và kiểm tra toa này.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Tiếp tục xem'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Trả toa'),
          ),
        ],
      ),
    );
    if (release == true && mounted) await _finish(release: true);
  }

  @override
  Widget build(BuildContext context) {
    final request = widget.request;
    final pane = PopScope(
      canPop: !_busy,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(T.pageH, 14, T.pageH, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _summary(request),
                  if (request.imagePath case final path?) ...[
                    const SizedBox(height: 12),
                    _surface(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'Ảnh toa gốc',
                            style: serif(15, weight: FontWeight.w700),
                          ),
                          const SizedBox(height: 8),
                          StoredPrescriptionPhoto(api: widget.api, path: path),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  _heading('Thuốc trong toa'),
                  if (request.lines.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        'Toa chưa có danh sách thuốc.',
                        style: serif(14, color: T.n700),
                      ),
                    ),
                  for (var index = 0; index < request.lines.length; index++)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: _line(index),
                    ),
                  const SizedBox(height: 20),
                  if (_editable ||
                      request.reviewNote != null ||
                      (request.quoteDeliveryFeeVnd != null && _hasOnlineLines))
                    _responseSection(request),
                  if (!request.reviewed)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: _busy ? null : _confirmRelease,
                        child: const Text('Trả toa về hàng đợi'),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (_editable)
            DecoratedBox(
              decoration: const BoxDecoration(
                color: T.shell,
                border: Border(top: BorderSide(color: T.line)),
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(T.pageH, 10, T.pageH, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_error != null) ...[
                        Semantics(
                          liveRegion: true,
                          child: Text(_error!, style: serif(13, color: T.red)),
                        ),
                        const SizedBox(height: 8),
                      ],
                      PrimaryButton(
                        _busy ? 'Đang xử lý…' : 'Gửi kết quả',
                        onTap: _busy ? null : _finish,
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    if (!widget._standalone) return pane;
    return Scaffold(
      backgroundColor: T.ground,
      body: Column(
        children: [
          PharmTopBar(
            kicker: '',
            title: 'Kiểm tra toa thuốc',
            back: true,
            action: IconButton(
              tooltip: 'Mở phiên tư vấn',
              icon: const Icon(Icons.chat_bubble_outline),
              onPressed: _busy
                  ? null
                  : () => openPharmacistWorkspace(
                      Navigator.of(context),
                      request.sessionId,
                      routes: pharmacistWorkspaceRoutes,
                      prescription: PrescriptionReviewDetail(
                        request: request,
                        api: widget.api,
                      ),
                    ),
            ),
          ),
          Expanded(child: pane),
        ],
      ),
    );
  }

  Widget _heading(String title) => Semantics(
    header: true,
    child: Text(title, style: serif(18, weight: FontWeight.w700)),
  );

  Widget _surface({required Widget child}) => Card(
    margin: EdgeInsets.zero,
    color: T.shell,
    elevation: 0,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: const BorderSide(color: T.line),
    ),
    child: Padding(padding: const EdgeInsets.all(14), child: child),
  );

  Widget _summary(PrescriptionRequest request) {
    final count = request.lines.length;
    final decided = _decisions.where((value) => value != null).length;
    return _surface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _editable ? 'Kiểm tra toa' : request.statusLabel,
            style: serif(17, weight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            'Gửi lúc ${DateFormat('HH:mm, dd/MM/yyyy').format(request.createdAt)}',
            style: serif(14, color: T.n700),
          ),
          if (count > 0) ...[
            const SizedBox(height: 6),
            Text(
              _editable
                  ? '$decided/$count thuốc đã chọn cách mua'
                  : '$count thuốc trong toa',
              style: serif(13, color: T.n700),
            ),
          ],
        ],
      ),
    );
  }

  Widget _responseSection(PrescriptionRequest request) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _heading(_editable ? 'Phản hồi cho người dùng' : 'Thông tin đã gửi'),
      const SizedBox(height: 8),
      _surface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_hasOnlineLines) ...[
              if (_editable)
                TextField(
                  key: const ValueKey('rx-quote-delivery'),
                  controller: _deliveryFee,
                  enabled: !_busy,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Phí giao hàng (₫)',
                    helperText: 'Nhập 0 nếu giao miễn phí.',
                  ),
                )
              else if (request.quoteDeliveryFeeVnd case final fee?)
                Text(
                  'Phí giao hàng: ${vnd(fee)}',
                  style: serif(14, weight: FontWeight.w600),
                ),
              if (_editable || request.reviewNote != null)
                const SizedBox(height: 12),
            ],
            if (_editable)
              TextField(
                controller: _note,
                enabled: !_busy,
                maxLength: 1000,
                minLines: 2,
                maxLines: 5,
                decoration: InputDecoration(
                  labelText: _decisions.isEmpty
                      ? 'Lời nhắn cho người dùng'
                      : 'Lời nhắn (không bắt buộc)',
                  alignLabelWithHint: true,
                ),
              )
            else if (request.reviewNote case final note?)
              Text(note, style: serif(14, height: 1.45)),
          ],
        ),
      ),
    ],
  );

  Widget _quoteFields(int index) {
    final packaging = TextField(
      key: ValueKey('rx-quote-packaging-$index'),
      controller: _packaging[index],
      enabled: !_busy,
      maxLength: 250,
      decoration: const InputDecoration(
        counterText: '',
        labelText: 'Quy cách bán',
        hintText: 'Ví dụ: Hộp 10 vỉ',
      ),
    );
    final price = TextField(
      key: ValueKey('rx-quote-price-$index'),
      controller: _prices[index],
      enabled: !_busy,
      keyboardType: TextInputType.number,
      decoration: const InputDecoration(labelText: 'Đơn giá (₫)'),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context);
        if (constraints.maxWidth >= 340 && scale.scale(16) <= 19) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 3, child: packaging),
              const SizedBox(width: 12),
              Expanded(flex: 2, child: price),
            ],
          );
        }
        return Column(children: [packaging, const SizedBox(height: 10), price]);
      },
    );
  }

  Widget _line(int index) {
    final request = widget.request;
    final line = request.lines[index];
    final counterOnly = line.classification == 'ETC';
    final decision = counterOnly ? 'ETC' : _decisions[index];
    return _surface(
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
          if (line.details case final details? when details.trim().isNotEmpty)
            Text(details, style: serif(14, color: T.n700)),
          const SizedBox(height: 8),
          if (!_editable || counterOnly)
            Align(
              alignment: Alignment.centerLeft,
              child: decision == 'OTC'
                  ? const Pill('Mua online', bg: T.greenTint, fg: T.greenDeep)
                  : Pill.neutral(switch (decision) {
                      'ETC' => 'Mua tại quầy',
                      _ => 'Chưa xác nhận cách mua',
                    }),
            )
          else
            Wrap(
              spacing: 8,
              children: [
                for (final (value, label) in [
                  ('OTC', 'Mua online'),
                  ('ETC', 'Mua tại quầy'),
                ])
                  ChoiceChip(
                    label: Text(label),
                    materialTapTargetSize: MaterialTapTargetSize.padded,
                    selected: decision == value,
                    onSelected: _busy
                        ? null
                        : (_) => setState(() {
                            _decisions[index] = value;
                            _error = null;
                          }),
                  ),
              ],
            ),
          if (decision == 'OTC' && _editable) ...[
            const Divider(height: 22, color: T.line),
            _quoteFields(index),
          ] else if (line.unitPriceVnd case final amount?
              when !counterOnly) ...[
            const SizedBox(height: 6),
            if (line.packaging case final packaging?)
              Text(packaging, style: serif(14, color: T.n700)),
            Text(vnd(amount), style: serif(15, weight: FontWeight.w700)),
          ],
        ],
      ),
    );
  }
}
