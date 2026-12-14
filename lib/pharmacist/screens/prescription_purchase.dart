import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../features/consultation/consultation_workspace_navigation.dart';
import '../../features/orders/order_api.dart' show deliveryFeeError;
import '../../features/orders/prescription_purchase.dart';
import '../../features/orders/prescription_rx.dart';
import '../../prototype/design.dart'
    show ClinicalConfirmation, PrimaryButton, showClinicalConfirmation;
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
      !widget.request.cancelled &&
      (!widget.request.reviewed ||
          (widget.request.quoteDeliveryFeeVnd == null &&
              widget.request.lines.any((line) => line.classification != 'ETC')));
  final _form = GlobalKey<FormState>();
  bool get _hasCounterLines => _decisions.contains('ETC');
  bool get _hasOnlineLines => _decisions.contains('OTC');
  late final _note = TextEditingController(text: widget.request.reviewNote);
  late final _deliveryFee = TextEditingController(
    text: widget.request.quoteDeliveryFeeVnd?.toString() ?? '',
  );
  late final _counterAddress = TextEditingController(text: _initialAddress);
  late final _prices = [
    for (final line in widget.request.lines)
      TextEditingController(text: line.unitPriceVnd?.toString()),
  ];
  // 186: quy cách cũ ngoài [saleUnits] (Vỉ, Hộp) phải chọn lại.
  late final _packaging = <String?>[
    for (final line in widget.request.lines)
      saleUnits.contains(line.packaging) ? line.packaging : null,
  ];
  // 184: dược sĩ đối chiếu liều với ảnh toa và xác nhận từng dòng bán; sai thì sửa cho khớp toa.
  late final _rx = [
    for (final line in widget.request.lines) RxControllers(line.rx ?? const Rx()),
  ];
  final _rxOpen = <int>{};
  late final _rxConfirmed = [for (final _ in widget.request.lines) false];

  bool _rxChanged(int index) =>
      _rx[index].value != (widget.request.lines[index].rx ?? const Rx());
  String get _initialAddress =>
      widget.request.counterAddress ?? widget.request.pharmacy?.address ?? '';
  bool _busy = false;
  bool _confirming = false;
  bool _confirmingExit = false;
  String? _error;

  bool get _dirty {
    final request = widget.request;
    return _editable &&
        (_note.text != (request.reviewNote ?? '') ||
            _counterAddress.text != _initialAddress ||
            _deliveryFee.text !=
                (request.quoteDeliveryFeeVnd?.toString() ?? '') ||
            request.lines.indexed.any((entry) {
              final (index, line) = entry;
              return _decisions[index] != line.classification ||
                  _packaging[index] != line.packaging ||
                  _prices[index].text != (line.unitPriceVnd?.toString() ?? '') ||
                  _rxChanged(index) ||
                  _rxConfirmed[index];
            }));
  }

  void _draftChanged(String _) => setState(() => _error = null);

  Future<void> _confirmDiscard() async {
    if (_busy || !_dirty || _confirming || _confirmingExit) return;
    final navigator = Navigator.of(context);
    _confirmingExit = true;
    try {
      final discard = await showClinicalConfirmation(
        context,
        const ClinicalConfirmation(
          title: 'Bỏ phần đã nhập?',
          message: 'Đơn vị, giá và nội dung chưa gửi trong toa sẽ bị mất.',
          confirmLabel: 'Bỏ phần đã nhập',
          cancelLabel: 'Ở lại',
          destructive: true,
        ),
      );
      if (discard == true && mounted) navigator.pop();
    } finally {
      _confirmingExit = false;
    }
  }

  Future<bool> _confirmReview(
    List<PrescriptionReviewLine> lines,
    int fee,
  ) async {
    final summary = [
      'Kiểm tra lại từng thuốc, liều và đơn vị so với ảnh đơn thuốc trước khi gửi cho người dùng.',
      for (final (index, line) in lines.indexed)
        '${widget.request.lines[index].productName ?? widget.request.lines[index].name}\n'
            '${switch (line.classification) {
              'OTC' => '${vnd(line.unitPriceVnd!)}/${line.packaging!.toLowerCase()}',
              'ETC' => 'Mua tại quầy, ${line.packaging}',
              _ => 'Không bán',
            }}'
            '${line.classification == 'NONE' || _rx[index].value.summary.isEmpty ? '' : '\nLiều: ${_rx[index].value.summary}'}'
            '${line.rx == null ? '' : ' (đã sửa theo toa)'}',
      if (_hasOnlineLines) 'Phí giao hàng: ${vnd(fee)}',
      if (_hasCounterLines) 'Địa chỉ nhà thuốc: ${_counterAddress.text.trim()}',
      if (_note.text.trim().isNotEmpty) 'Lời nhắn: ${_note.text.trim()}',
      if (!widget.request.reviewed)
        'Sau khi gửi, phiên tư vấn sẽ kết thúc và cuộc trò chuyện chuyển sang chỉ đọc.',
    ];
    final confirmed = await showClinicalConfirmation(
      context,
      ClinicalConfirmation(
        title: 'Kiểm tra lại với đơn thuốc',
        message: summary.join('\n\n'),
        media: switch (widget.request.imagePath) {
          final path? => StoredPrescriptionPhoto(api: widget.api, path: path, fullScreen: true),
          null => null,
        },
        confirmLabel: widget.request.reviewed
            ? 'Gửi kết quả'
            : 'Gửi kết quả và kết thúc tư vấn',
        cancelLabel: 'Chỉnh sửa',
      ),
    );
    return confirmed == true;
  }

  @override
  void dispose() {
    _note.dispose();
    _deliveryFee.dispose();
    _counterAddress.dispose();
    for (final controller in _prices) {
      controller.dispose();
    }
    for (final controller in _rx) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _finish({bool release = false}) async {
    if (_busy || _confirming || _confirmingExit) return;
    if (!release) {
      final invalidFields = _form.currentState!.validateGranularly();
      if (invalidFields.isNotEmpty) {
        final fieldContext = invalidFields.first.context;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (fieldContext.mounted) {
            Scrollable.ensureVisible(
              fieldContext,
              alignment: 0.2,
              duration: const Duration(milliseconds: 200),
            );
          }
        });
        return;
      }
      final rxProblem = [
        for (final index in _rxOpen)
          if (_decisions[index] != 'NONE') _rx[index].error,
      ].nonNulls.firstOrNull;
      if (rxProblem != null) {
        setState(() => _error = rxProblem);
        return;
      }
    }
    final fee = !release && _hasOnlineLines
        ? int.parse(_deliveryFee.text.trim())
        : 0;
    final lines = <PrescriptionReviewLine>[
      if (!release)
        for (final (index, decision) in _decisions.indexed)
          (
            classification: decision!,
            packaging: _packaging[index],
            unitPriceVnd: decision == 'OTC'
                ? int.parse(_prices[index].text.trim())
                : null,
            rx: decision != 'NONE' && _rxChanged(index) ? _rx[index].value : null,
            rxConfirmed: decision != 'NONE' && _rxConfirmed[index],
          ),
    ];
    if (!release) {
      FocusScope.of(context).unfocus();
      _confirming = true;
      try {
        if (!await _confirmReview(lines, fee) || !mounted) return;
      } finally {
        _confirming = false;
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
          counterAddress: _hasCounterLines ? _counterAddress.text.trim() : null,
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
      canPop: !_busy && !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmDiscard();
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(T.pageH, 14, T.pageH, 16),
              child: Form(
                key: _form,
                autovalidateMode: AutovalidateMode.onUserInteractionIfError,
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
                            StoredPrescriptionPhoto(
                              api: widget.api,
                              path: path,
                              fullScreen: true,
                            ),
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
                        request.counterAddress != null ||
                        (request.quoteDeliveryFeeVnd != null &&
                            _hasOnlineLines))
                      _responseSection(request),
                    if (!request.reviewed && !request.cancelled)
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
          if (request.forMemberName case final member?) ...[
            const SizedBox(height: 4),
            Text('Người dùng thuốc: $member (mua hộ)', style: serif(14, weight: FontWeight.w600)),
          ],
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
                TextFormField(
                  key: const ValueKey('rx-quote-delivery'),
                  validator: deliveryFeeError,
                  controller: _deliveryFee,
                  onChanged: _draftChanged,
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
            if (_hasCounterLines && _editable) ...[
              TextFormField(
                key: const ValueKey('rx-counter-address'),
                controller: _counterAddress,
                onChanged: _draftChanged,
                enabled: !_busy,
                minLines: 1,
                maxLines: 3,
                maxLength: 500,
                textCapitalization: TextCapitalization.sentences,
                validator: (value) => (value ?? '').trim().isEmpty
                    ? 'Nhập địa chỉ nhà thuốc.'
                    : null,
                decoration: const InputDecoration(
                  labelText: 'Địa chỉ nhà thuốc',
                  hintText: 'Số nhà, đường, phường/xã, tỉnh/thành phố',
                ),
              ),
              const SizedBox(height: 12),
            ] else if (request.counterAddress case final address?) ...[
              Text(
                'Địa chỉ nhà thuốc',
                style: serif(14, weight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(address, style: serif(14, height: 1.45)),
              const SizedBox(height: 12),
            ],
            if (_editable)
              TextFormField(
                key: const ValueKey('rx-note'),
                controller: _note,
                onChanged: _draftChanged,
                validator: (value) {
                  if ((value ?? '').trim().isNotEmpty) return null;
                  if (_decisions.contains('NONE')) {
                    return 'Ghi lý do không bán cho người dùng.';
                  }
                  return _decisions.isEmpty
                      ? 'Nhập lời nhắn hướng dẫn người dùng.'
                      : null;
                },
                enabled: !_busy,
                maxLength: 1000,
                minLines: 2,
                maxLines: 5,
                decoration: InputDecoration(
                  labelText: _decisions.isEmpty || _decisions.contains('NONE')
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

  String? _amountError(String? value, int min, int max, String message) {
    final amount = int.tryParse(value?.trim() ?? '');
    return amount == null || amount < min || amount > max ? message : null;
  }

  Widget _quoteFields(int index, {required bool online}) {
    final packaging = DropdownButtonFormField<String>(
      key: ValueKey('rx-quote-packaging-$index'),
      isExpanded: true,
      initialValue: _packaging[index],
      decoration: const InputDecoration(labelText: 'Đơn vị'),
      items: [
        for (final unit in saleUnits)
          DropdownMenuItem(
            value: unit,
            child: Text(unit, overflow: TextOverflow.ellipsis),
          ),
      ],
      validator: (value) =>
          value == null || value.trim().isEmpty ? 'Chọn đơn vị thuốc.' : null,
      onChanged: _busy
          ? null
          : (value) => setState(() {
              _packaging[index] = value;
              _error = null;
            }),
    );
    if (!online) return packaging;
    final price = TextFormField(
      key: ValueKey('rx-quote-price-$index'),
      controller: _prices[index],
      onChanged: _draftChanged,
      enabled: !_busy,
      keyboardType: TextInputType.number,
      validator: (value) => _amountError(
        value,
        1,
        100000000,
        'Nhập đơn giá từ 1 đến 100.000.000 ₫.',
      ),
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
    // Trước khi báo giá, máy chủ trả ETC cho dòng chỉ bán tại quầy (DTO 160/181).
    final counterOnly = line.classification == 'ETC';
    final decision = _decisions[index];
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
          if (line.rx case final rx?
              when (!rx.isEmpty || rx.uncertain) && !_rxOpen.contains(index))
            RxFacts(rx, original: line.rxOriginal, reason: line.rxReason)
          else if (line.details case final details? when details.trim().isNotEmpty)
            Text(details, style: serif(14, color: T.n700)),
          if (_editable && decision != 'NONE') _rxConfirm(index),
          const SizedBox(height: 8),
          if (!_editable)
            Align(
              alignment: Alignment.centerLeft,
              child: decision == 'OTC'
                  ? const Pill('Mua online', bg: T.greenTint, fg: T.greenDeep)
                  : Pill.neutral(switch (decision) {
                      'ETC' => 'Mua tại quầy',
                      'NONE' => 'Không bán',
                      _ => 'Chưa xác nhận cách mua',
                    }),
            )
          else
            FormField<String>(
              initialValue: decision,
              validator: (value) =>
                  value == null ? 'Chọn cách mua thuốc.' : null,
              builder: (field) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final (value, label) in [
                        if (!counterOnly) ('OTC', 'Mua online'),
                        ('ETC', 'Mua tại quầy'),
                        ('NONE', 'Không bán'),
                      ])
                        ChoiceChip(
                          label: Text(label),
                          materialTapTargetSize: MaterialTapTargetSize.padded,
                          selected: decision == value,
                          onSelected: _busy
                              ? null
                              : (_) {
                                  field.didChange(value);
                                  setState(() {
                                    _decisions[index] = value;
                                    _error = null;
                                  });
                                },
                        ),
                    ],
                  ),
                  if (field.errorText case final error?)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(error, style: serif(12, color: T.red)),
                    ),
                ],
              ),
            ),
          if (_editable && decision != 'NONE') ...[
            const Divider(height: 22, color: T.line),
            _quoteFields(index, online: decision == 'OTC'),
          ] else if (!_editable) ...[
            if (line.packaging case final unit?)
              Text('Đơn vị: $unit', style: serif(14, color: T.n700)),
            if (line.unitPriceVnd case final amount? when !counterOnly)
              Text(vnd(amount), style: serif(15, weight: FontWeight.w700)),
          ],
        ],
      ),
    );
  }

  /// 184: người dùng không sửa liều; dược sĩ đối chiếu với ảnh toa ở đầu màn rồi xác nhận. Máy đọc sai thì sửa
  /// cho khớp toa (không cần lý do). Gửi báo giá xong là khoá.
  Widget _rxConfirm(int index) {
    final hasDose = !(widget.request.lines[index].rx?.isEmpty ?? true);
    return FormField<bool>(
      validator: (_) => _rxConfirmed[index]
          ? null
          : 'Đối chiếu liều với ảnh toa rồi đánh dấu xác nhận.',
      builder: (field) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_rxOpen.contains(index)) ...[
            const SizedBox(height: 8),
            Text(
              'Ghi đúng như trên ảnh toa ở đầu màn.',
              style: serif(13, color: T.n700),
            ),
            const SizedBox(height: 8),
            RxFieldsEditor(
              rx: _rx[index],
              keyPrefix: 'rx-review-$index',
              enabled: !_busy,
            ),
          ] else
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: ValueKey('rx-edit-$index'),
                onPressed: _busy ? null : () => setState(() => _rxOpen.add(index)),
                icon: const Icon(Icons.edit_outlined),
                label: Text(hasDose ? 'Liều chưa đúng toa? Sửa' : 'Ghi liều theo toa'),
              ),
            ),
          CheckboxListTile(
            key: ValueKey('rx-confirm-$index'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _rxConfirmed[index],
            onChanged: _busy
                ? null
                : (value) {
                    field.didChange(value);
                    setState(() {
                      _rxConfirmed[index] = value ?? false;
                      _error = null;
                    });
                  },
            title: Text('Liều đúng với toa', style: serif(15, weight: FontWeight.w600)),
          ),
          if (field.errorText case final error?)
            Text(error, style: serif(12, color: T.red)),
        ],
      ),
    );
  }
}
