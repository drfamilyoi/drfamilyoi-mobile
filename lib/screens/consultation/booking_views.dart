// DFOI-232 · Đặt lịch tư vấn phía bệnh nhân: S55 đặt lịch, S51 lịch hẹn của tôi.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../core/network/page_connection.dart';
import 'package:intl/intl.dart';
import '../../features/consultation/booking_api.dart';
import '../../features/consultation/booking_outcome.dart';
import '../../features/consultation/call_quota.dart';
import '../../features/consultation/consultation_account_scope.dart';
import '../../features/consultation/consultation_api.dart';
import '../../features/consultation/consultation_attachments.dart';
import '../../features/consultation/consultation_checkout_api.dart';
import '../../features/consultation/consultation_eligibility.dart';
import '../../features/consultation/consultation_history.dart';
import '../../features/consultation/consultation_models.dart';
import '../../features/consultation/consultation_names.dart';
import '../../features/consultation/consultation_repository.dart';
import '../../features/consultation/consultation_routing.dart';
import '../../features/consultation/consultation_runtime.dart';
import '../../features/subscription/subscription_api.dart' show vnd;
import '../../prototype/design.dart';
import 'booking_change.dart';
import 'consultation_payment_view.dart';
import 'consultation_views.dart' show consultationChatRoute;

/// Route arg của S55: dược sĩ được chọn ở S31.
class BookingPharmacist {
  final String id, name;
  final String? avatarUrl;
  // ponytail: unused since 082; kept so the existing call sites compile.
  final bool requireCoverage;
  const BookingPharmacist(this.id, this.name, {this.requireCoverage = false, this.avatarUrl});
}

String _initials(String name) {
  final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
  if (words.isEmpty) return '?';
  return (words.length == 1
          ? words.first[0]
          : '${words.elementAt(words.length - 2)[0]}${words.last[0]}')
      .toUpperCase();
}

const _dow = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];

/// 55 · Đặt lịch tư vấn (UC-57). Khung giờ do máy chủ tính từ lịch trực của dược sĩ;
/// đặt được cả khi dược sĩ đang ngoài ca. Đổi lịch (UC-61) chưa làm.
class S55BookingForm extends StatefulWidget {
  final BookingRepository? repository;
  // ponytail: unused since 082; kept so the existing call sites compile.
  final ConsultationEligibilityReader? eligibility;
  final String? Function()? accountId;

  /// Chỉ test truyền vào.
  final ConsultationCheckoutApi? checkout;

  /// Chỉ test truyền vào. 106: còn lượt thì đặt lịch trừ lượt, không thanh toán.
  final Future<CallQuota> Function()? quota;
  const S55BookingForm({
    super.key,
    this.repository,
    this.eligibility,
    this.accountId,
    this.checkout,
    this.quota,
  });
  @override
  State<S55BookingForm> createState() => _S55State();
}

class _S55State extends State<S55BookingForm>
    with ConsultationAccountScope<S55BookingForm>, WidgetsBindingObserver {
  @override
  String? get currentAccountId =>
      (widget.accountId ?? () => consultationRepository.accountId)();
  int _slotRequest = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Nút thanh toán sáng lên khi chủ đề có chữ.
    _topic.addListener(_topicChanged);
  }

  bool _hasTopic = false;
  void _topicChanged() {
    final has = _topic.text.trim().isNotEmpty;
    if (has != _hasTopic && mounted) setState(() => _hasTopic = has);
  }

  @override
  void accountChanged() {
    setState(() {
      _slots = null;
      _quoteFee = null;
      _slot = null;
      _failure = null;
      _sending = false;
      _topic.clear();
      _note.clear();
      _uploads.clear();
      _quota = null;
      _quotaSettled = false;
      _paidOnly = false;
    });
    if (_target != null) _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      syncAccount();
      // DFOI-491: mở lại app ngay sau đó không tải lại (hai request BE mỗi lần). Quay về từ thanh toán có lần tải
      // riêng; khung vừa bị đặt thì máy chủ trả 4101 khi gửi và màn tự tải lại.
      final loadedAt = _loadedAt;
      final stale = loadedAt == null || DateTime.now().difference(loadedAt) >= _reloadAfter;
      if (_target != null && stale) _load();
    }
  }

  static const _reloadAfter = Duration(seconds: 60);
  DateTime? _loadedAt;

  BookingRepository get _repo => widget.repository ?? bookingRepository;
  final _topic = TextEditingController(), _note = TextEditingController();
  // DFOI-335: tệp tải lên ngay khi chọn; gửi chỉ khi mọi tệp đã lên.
  final _uploads = NoteAttachmentUploads();
  bool _showFileBlocker = false;
  BookingPharmacist? _target;
  BookingSlots? _slots;
  ConsultationFee? _quoteFee;
  ConsultationFee? get _fee => _quoteFee ?? _slots?.fee;
  String? _day, _error;
  BookingSlot? _slot;
  ConsultationFailure? _failure;
  bool _loading = false, _sending = false, _slotsUnavailable = false;
  CallQuota? _quota;
  // 4002 là lời của máy chủ: đã hết lượt thì cứ trả phí, kể cả khi lần đọc lại còn nói còn lượt.
  bool _paidOnly = false;
  // Chưa đọc xong số lượt thì chưa biết hiện giá hay "Miễn phí": nút khoá, chưa hiện chỗ đính kèm.
  bool _quotaSettled = false;
  int _quotaRequest = 0;
  bool get _free => _fee?.feeVnd == 0 || (!_paidOnly && _quota?.source == CallSource.groupQuota);

  Future<void> _readQuota() async {
    final ticket = accountTicket, request = ++_quotaRequest;
    try {
      final q = await (widget.quota ?? myCallQuota)();
      if (ownsTicket(ticket) && request == _quotaRequest) {
        setState(() {
          _quota = q;
          _quotaSettled = true;
        });
      }
    } catch (_) {
      // không đọc được thì đi đường trả phí như cũ (vẫn tính là đã xong để không khoá nút)
      if (ownsTicket(ticket) && request == _quotaRequest) {
        setState(() => _quotaSettled = true);
      }
    }
  }

  Future<void> _refresh() async {
    if (_sending) return;
    await _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final arg = ModalRoute.of(context)?.settings.arguments;
    if (_target == null && arg is BookingPharmacist) {
      _target = arg;
      _load();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _topic.dispose();
    _note.dispose();
    _uploads.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    _readQuota();
    final ticket = accountTicket, request = ++_slotRequest;
    setState(() {
      _loading = true;
      _slotsUnavailable = false;
    });
    try {
      // DFOI-491: khung giờ và giá đọc song song (trước đó nối tiếp: hai lượt đi về BE mới hết khung xương).
      // Lỗi của khung giờ vẫn được báo trước; lỗi của giá không thành lỗi "chưa xử lý" khi khung giờ lỗi.
      final quoteRead = _repo is HttpBookingRepository
          ? (widget.checkout ?? consultationCheckoutApi).quote(pharmacistId: _target!.id)
          : null;
      quoteRead?.ignore();
      final slots = await _repo.slots(_target!.id);
      final quote = await quoteRead;
      _loadedAt = DateTime.now();
      if (!ownsTicket(ticket) || request != _slotRequest) return;
      setState(() {
        _slots = slots;
        _quoteFee = quote?.fee;
        // Giữ khung đã chọn nếu vẫn còn trong danh sách vừa tải (vd. chỉ rời màn thanh toán).
        final keep = _slot?.startsAt;
        _slot = keep == null
            ? null
            : slots.days.values
                  .expand((d) => d)
                  .where((s) => s.startsAt == keep)
                  .firstOrNull;
        // Câu "khung vừa có người đặt" phải còn sau khi tải lại khung giờ.
        if (_failure?.code != 4101 && _failure?.code != 4002) _failure = null;
        // Giữ ngày đang chọn nếu còn khung, không thì nhảy tới ngày đầu tiên còn trống.
        if (!slots.days.containsKey(_day)) {
          _day = _week(
            slots.serverNow,
          ).where(slots.days.containsKey).firstOrNull;
        }
      });
    } on ConsultationFailure catch (e) {
      if (ownsTicket(ticket) && request == _slotRequest) {
        setState(() {
          _failure = e;
          _slotsUnavailable = e.status == 0 || e.status >= 500;
        });
      }
    } catch (_) {
      if (ownsTicket(ticket) && request == _slotRequest) {
        setState(() => _slotsUnavailable = true);
      }
    } finally {
      if (ownsTicket(ticket) && request == _slotRequest) {
        setState(() => _loading = false);
      }
    }
  }

  /// Hôm nay + 6 ngày theo giờ VN, khoá `yyyy-MM-dd` như máy chủ gửi.
  List<String> _week(DateTime serverNow) {
    final today = bookingVn(serverNow);
    return [
      for (var i = 0; i < 8; i++)
        DateFormat(
          'yyyy-MM-dd',
        ).format(DateTime.utc(today.year, today.month, today.day + i)),
    ];
  }

  Future<void> _submit() async {
    syncAccount();
    if (_sending) return;
    final ticket = accountTicket;
    final topic = _topic.text.trim(), note = _note.text.trim();
    final invalid = _slot == null
        ? 'Chọn một khung giờ còn trống.'
        : topic.isEmpty
        ? 'Nhập chủ đề bạn muốn hỏi.'
        : topic.length > 200
        ? 'Chủ đề tối đa 200 ký tự.'
        : note.length > 2000
        ? 'Ghi chú tối đa 2000 ký tự.'
        : null;
    setState(() {
      _error = invalid;
      _failure = null;
      _showFileBlocker = _uploads.blocker != null;
    });
    if (invalid != null || _showFileBlocker) return;
    if (_free) {
      setState(() => _sending = true);
      try {
        final repo = _repo;
        if (repo is HttpBookingRepository) {
          await repo.createQuoted(
            _target!.id, _slot!.startsAt, topic, note.isEmpty ? null : note,
            priceVersion: _fee?.priceVersion,
            attachmentIds: _uploads.ids,
          );
        } else {
          await repo.create(
            _target!.id,
            _slot!.startsAt,
            topic,
            note.isEmpty ? null : note,
            attachmentIds: _uploads.ids,
          );
        }
        if (!mounted || !ownsTicket(ticket)) return;
        toast(_fee?.feeVnd == 0 ? 'Đã gửi yêu cầu đặt lịch miễn phí' : 'Đã gửi yêu cầu đặt lịch · giữ 1 lượt');
        Navigator.of(context).pushReplacementNamed('s51');
      } on ConsultationFailure catch (e) {
        if (!mounted || !ownsTicket(ticket)) return;
        setState(() {
          if (e.code == 4002) _paidOnly = true; // vừa hết lượt: lần bấm sau là thanh toán
          _failure = e;
          if (e.status == 0) {
            _error =
                'Không rõ yêu cầu đã gửi được chưa. Kiểm tra Lịch hẹn của tôi trước khi đặt lại.';
            _failure = null;
          }
        });
        if (e.code == 4101 || e.code == 4204) await _load();
      } finally {
        if (ownsTicket(ticket)) setState(() => _sending = false);
      }
      return;
    }
    final fee = _fee;
    if (fee == null) {
      setState(
        () => _error = 'Dược sĩ chưa có giá tư vấn. Hãy chọn dược sĩ khác.',
      );
      return;
    }
    setState(() => _sending = true);
    try {
      final paid = await Navigator.of(context).push<ConsultationPaid>(
        ConnectedMaterialPageRoute(
          offlineMessage: 'Kết nối Internet để thanh toán hoặc kiểm tra giao dịch.',
          builder: (_) => ConsultationPaymentView(
            api: widget.checkout,
            pharmacistId: _target!.id,
            pharmacistName: _target!.name,
            fee: fee,
            topic: topic,
            note: note.isEmpty ? null : note,
            attachmentIds: _uploads.ids,
            startsAt: _slot!.startsAt, // nguyên văn chuỗi của /slots
            slotLabel: bookingTime(_slot!.start),
          ),
        ),
      );
      if (!mounted || !ownsTicket(ticket)) return;
      if (paid?.freeQuote case final freeFee?) {
        setState(() { _quoteFee = freeFee; _sending = false; });
        await _submit();
      } else if (paid != null) {
        toast('Đã thanh toán và gửi yêu cầu đặt lịch');
        Navigator.of(context).pushReplacementNamed('s51');
      } else {
        await _load(); // khung vừa bị đặt, hoặc người dùng rời màn thanh toán
      }
    } finally {
      if (ownsTicket(ticket)) setState(() => _sending = false);
    }
  }

  bool _submitOff(BookingSlots? slots) =>
      _sending ||
      !_quotaSettled ||
      (!_free && _fee == null) ||
      !_hasTopic;

  /// Không có lượt (Miễn phí, hoặc gói đã dùng hết): gợi ý mua gói để đặt lịch bằng lượt.
  Widget _planHint() => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: GestureDetector(
      key: const ValueKey('s55-plan-hint'),
      behavior: HitTestBehavior.opaque,
      onTap: _sending ? null : _openPlans,
      child: ShellCard(
        color: T.greenTint,
        child: Row(
          children: [
            const Icon(PhosphorIconsRegular.crown, size: 24, color: T.green),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Tiết kiệm hơn với gói dịch vụ', style: serif(15, weight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(
                    'Gói trả phí có lượt tư vấn mỗi tháng: đặt lịch bằng lượt, không phải trả từng phiên.',
                    style: serif(13.5, color: T.n700, height: 1.4),
                  ),
                ],
              ),
            ),
            const Icon(PhosphorIconsRegular.caretRight, size: 18, color: T.green),
          ],
        ),
      ),
    ),
  );

  Future<void> _openPlans() async {
    await Navigator.of(context).pushNamed('s39');
    if (!mounted || _target == null) return;
    _paidOnly = false; // vừa mua gói thì đọc lại lượt; còn hết thì 4002 lại bật cờ này
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final target = _target, slots = _slots;
    final failure = _failure;
    return Screen(
      bottomSafeArea: true,
      onRefresh: target == null ? null : _refresh,
      masthead: const Masthead(
        kicker: '',
        title: 'Đặt lịch tư vấn',
        back: true,
      ),
      body: target == null
          ? Text(
              'Chọn dược sĩ ở mục Gặp dược sĩ để đặt lịch.',
              style: serif(14),
            )
          : _loading
          ? _skeleton()
          : _slotsUnavailable
          ? _connectionError()
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ShellCard(
                  child: Row(
                    children: [
                      Avatar(_initials(target.name), size: 72, url: target.avatarUrl),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              pharmacistTitle(target.name),
                              style: serif(19, weight: FontWeight.w700, height: 1.3),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              slots == null ? 'Đang tải khung giờ…' : 'Mỗi lịch hẹn ${slots.slotMinutes} phút',
                              style: serif(14, color: T.n700),
                            ),
                            if (slots != null && (_fee != null || _free))
                              Text(
                                _fee?.feeVnd == 0
                                    ? 'Miễn phí'
                                    : _free
                                    ? 'Dùng lượt gói'
                                    : 'Phí tư vấn: ${vnd(_fee!.feeVnd)}',
                                style: serif(14, color: T.n700),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (_quotaSettled && !_free) _planHint(),
                if (slots != null) ..._picker(slots),
                if (slots == null && failure != null) ...[
                  const SizedBox(height: 16),
                  Text(bookingError(failure), style: serif(15, color: T.red)),
                  TextButton(
                    onPressed: _loading ? null : _load,
                    child: const Text('Thử lại'),
                  ),
                ],
                const SectionLabel('Vấn đề cần tư vấn'),
                UnderlineField(
                  'Bạn muốn hỏi gì?',
                  'Ví dụ: Liều dùng Insulin',
                  controller: _topic,
                ),
                const SizedBox(height: 18),
                UnderlineField(
                  'Ghi chú cho dược sĩ (không bắt buộc)',
                  'Thuốc đang dùng, triệu chứng…',
                  controller: _note,
                ),
                const SizedBox(height: 6),
                // DFOI-495: lịch trả phí, bằng lượt và 0₫ đều gửi kèm tệp.
                if (_quotaSettled)
                  NoteAttachmentPicker(
                    uploads: _uploads,
                    enabled: !_sending,
                    showBlocker: _showFileBlocker,
                  ),
                const SizedBox(height: 20),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: serif(15, color: T.red)),
                ],
                if (slots != null && failure != null) ...[
                  const SizedBox(height: 12),
                  Text(bookingError(failure), style: serif(15, color: T.red)),
                  if (!const {4101, 4102, 4002}.contains(failure.code))
                    TextButton(
                      onPressed: _sending || _loading ? null : _load,
                      child: const Text('Thử lại'),
                    ),
                ],
                const SizedBox(height: 16),
                PrimaryButton(
                  _sending
                      ? 'Đang xử lý…'
                      : !_quotaSettled
                      ? 'Đang tải…'
                      : _fee?.feeVnd == 0
                      ? 'Đặt lịch · Miễn phí'
                      : _free
                      ? 'Đặt lịch · Dùng lượt gói'
                      : _fee == null
                      ? 'Dược sĩ chưa có giá'
                      : 'Thanh toán ${vnd(_fee!.feeVnd)}',
                  onTap: _submitOff(slots) ? null : _submit,
                  color: _submitOff(slots) ? T.n400 : T.green,
                ),
                const SizedBox(height: 10),
                Text(
                  'Dược sĩ có thể chấp nhận hoặc từ chối yêu cầu. Bạn sẽ nhận thông báo khi có phản hồi.',
                  textAlign: TextAlign.center,
                  style: serif(14, color: T.n700, height: 1.45),
                ),
              ],
            ),
    );
  }

  Widget _connectionError() => ConnectionRetry(
    key: const ValueKey('booking-connection-error'),
    retryKey: const ValueKey('booking-connection-retry'),
    failureTitle: 'Không thể kết nối máy chủ',
    message: 'Chưa thể tải lịch tư vấn. Hãy kiểm tra kết nối Internet và thử lại.',
    onRetry: _refresh,
  );

  Widget _skeleton() {
    Widget block(double width, double height, {bool circle = false}) =>
        Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            color: T.n300,
            borderRadius: BorderRadius.circular(circle ? height / 2 : 2),
          ),
        );
    Widget label() => Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 12),
      child: block(112, 10),
    );
    return Semantics(
      key: const ValueKey('booking-form-loading'),
      label: 'Đang tải lịch tư vấn',
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                block(46, 46, circle: true),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      block(double.infinity, 18),
                      const SizedBox(height: 8),
                      block(130, 12),
                    ],
                  ),
                ),
                const SizedBox(width: 14),
                block(40, 18),
              ],
            ),
            label(),
            SizedBox(
              height: 68,
              child: ListView(
                scrollDirection: Axis.horizontal,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  for (var i = 0; i < 7; i++)
                    Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: block(60, 68),
                    ),
                ],
              ),
            ),
            label(),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [for (var i = 0; i < 8; i++) block(78, 34)],
            ),
            label(),
            block(130, 10),
            const SizedBox(height: 12),
            block(double.infinity, 30),
            label(),
            block(double.infinity, 30),
            const SizedBox(height: 20),
            block(double.infinity, 96),
            const SizedBox(height: 16),
            block(double.infinity, 48),
            const SizedBox(height: 10),
            block(double.infinity, 12),
            const SizedBox(height: 6),
            block(190, 12),
          ],
        ),
      ),
    );
  }

  List<Widget> _picker(BookingSlots slots) {
    final daySlots = slots.days[_day] ?? const <BookingSlot>[];
    return [
      const SectionLabel('Thời gian tư vấn'),
      SizedBox(
        height: 68 * MediaQuery.textScalerOf(context).scale(14) / 14,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            for (final key in _week(slots.serverNow))
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: _dayCell(key, slots.days.containsKey(key)),
              ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      Text('Khung giờ trống', style: serif(16, weight: FontWeight.w600)),
      const SizedBox(height: 10),
      if (_day == null)
        Text(
          'Dược sĩ chưa có khung giờ trống trong 8 ngày tới.',
          style: serif(15, color: T.n700),
        )
      else
        LayoutBuilder(
          builder: (context, constraints) {
            const gap = 10.0;
            final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
            final columns = ((constraints.maxWidth + gap) / (84 * scale + gap))
                .floor()
                .clamp(1, 4);
            final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final slot in daySlots)
                  SizedBox(
                    width: width,
                    child: _timeCell(slot),
                  ),
              ],
            );
          },
        ),
    ];
  }

  Widget _timeCell(BookingSlot slot) {
    final selected = identical(slot, _slot);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(T.smallRadius),
      side: BorderSide(color: selected ? T.green : T.n300),
    );
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        key: ValueKey('slot-${slot.startsAt}'),
        color: selected ? T.green : T.shell,
        shape: shape,
        child: InkWell(
          customBorder: shape,
          onTap: () => setState(() => _slot = slot),
          child: Container(
            alignment: Alignment.center,
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            child: Text(
              bookingHour(slot.start),
              textAlign: TextAlign.center,
              style: serif(14, weight: FontWeight.w600, color: selected ? T.shell : T.ink),
            ),
          ),
        ),
      ),
    );
  }

  Widget _dayCell(String key, bool open) {
    final date = DateTime.parse(key), on = key == _day;
    return GestureDetector(
      key: ValueKey('day-$key'),
      onTap: open
          ? () => setState(() {
              _day = key;
              _slot = null;
            })
          : null,
      child: Opacity(
        opacity: open ? 1 : 0.4,
        child: Container(
          width: 60 * MediaQuery.textScalerOf(context).scale(14) / 14,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on ? T.green : T.shell,
            border: Border.all(color: on ? T.green : T.n200, width: 1),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                _dow[date.weekday - 1],
                style: serif(
                  13,
                  weight: FontWeight.w600,
                  color: on ? T.greenTint2 : T.n700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                DateFormat('dd/MM').format(date),
                style: serif(
                  15,
                  weight: FontWeight.w700,
                  color: on ? T.shell : T.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Existing s51 route; completed workspace reads retain the server's 50-session limit.
class S51Bookings extends StatefulWidget {
  final BookingRepository? repository;
  final ConsultationRepository? consultations;
  final ConsultationApi? workspace;
  final String? Function()? accountId;
  final bool showHistory;

  /// Injectable elapsed time for deterministic boundary tests.
  final Duration Function()? elapsed;
  const S51Bookings({
    super.key,
    this.repository,
    this.consultations,
    this.workspace,
    this.accountId,
    this.elapsed,
    this.showHistory = false,
  });
  @override
  State<S51Bookings> createState() => _S51State();
}

class _S51State extends State<S51Bookings>
    with
        ConsultationAccountScope<S51Bookings>,
        WidgetsBindingObserver,
        RouteAware {
  BookingRepository get _repo => widget.repository ?? bookingRepository;
  ConsultationRepository get _consultations =>
      widget.consultations ?? consultationRepository;
  @override
  String? get currentAccountId =>
      (widget.accountId ?? () => _consultations.accountId)();
  final _stopwatch = Stopwatch()..start();
  Duration get _elapsed => widget.elapsed?.call() ?? _stopwatch.elapsed;
  Duration _anchor = Duration.zero;
  DateTime? get _now => _list?.serverNow.add(_elapsed - _anchor);
  int _tab = 0, _request = 0;
  BookingList? _list;
  List<ConsultSession>? _completed;
  ConsultationFailure? _failure;
  String? _historyError, _actionError, _joining, _changing;
  bool _loading = false, _visible = true, _foreground = true;
  Timer? _boundary;
  ModalRoute<dynamic>? _route;

  @override
  void initState() {
    super.initState();
    _tab = widget.showHistory ? 1 : 0;
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (_route != route && route != null) {
      consultationRouteObserver.unsubscribe(this);
      _route = route;
      consultationRouteObserver.subscribe(this, route);
    }
  }

  @override
  void accountChanged() {
    _boundary?.cancel();
    setState(() {
      _list = null;
      _completed = null;
      _failure = null;
      _historyError = null;
      _actionError = null;
      _joining = null;
      _changing = null;
    });
    if (_visible && _foreground) _load();
  }

  @override
  void didPushNext() {
    _visible = false;
    _boundary?.cancel();
  }

  @override
  void didPopNext() {
    _visible = true;
    syncAccount();
    _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _boundary?.cancel();
    if (_foreground && _visible) {
      syncAccount();
      _load();
    }
  }

  @override
  void dispose() {
    _boundary?.cancel();
    _stopwatch.stop();
    WidgetsBinding.instance.removeObserver(this);
    consultationRouteObserver.unsubscribe(this);
    super.dispose();
  }

  Future<void> _load({bool boundaryOnly = false}) async {
    _boundary?.cancel();
    final ticket = accountTicket, request = ++_request;
    bool valid() => ownsTicket(ticket) && request == _request;
    if (!boundaryOnly) setState(() => _loading = true);
    // Each successful section survives a failure in the other section.
    await Future.wait([
      () async {
        try {
          final list = await _repo.list();
          if (!valid()) return;
          final account = ticket.$1;
          // The list includes both roles for this account. S51 only shows its patient bookings.
          if (account != null &&
              list.items.any(
                (b) => b.patientId != account && b.pharmacistId != account,
              )) {
            throw const ConsultationFailure(403, 0);
          }
          final patientBookings = list.items.where(
            (b) => account == null ? b.role == 'PATIENT' : b.patientId == account,
          ).toList();
          setState(() {
            _list = BookingList(patientBookings, list.serverNow);
            _anchor = _elapsed;
            _failure = null;
          });
        } on ConsultationFailure catch (e) {
          if (valid()) setState(() => _failure = e);
        } catch (_) {
          if (valid()) {
            setState(() => _failure = const ConsultationFailure(0, 0));
          }
        }
      }(),
      if (!boundaryOnly)
        () async {
          try {
            final sessions =
                await (widget.workspace ?? consultationWorkspaceApi).mine(
                  'COMPLETED',
                );
            if (!valid()) return;
            final account = ticket.$1;
            setState(() {
              _completed = [
                for (final session in sessions)
                  if (session.status == 'COMPLETED' &&
                      (account == null || session.patientId == account))
                    session,
              ];
              _historyError = null;
            });
          } catch (_) {
            if (valid()) {
              setState(
                () => _historyError = 'Chưa tải được các phiên đã kết thúc.',
              );
            }
          }
        }(),
    ]);
    if (valid()) {
      setState(() => _loading = false);
      _scheduleBoundary();
    }
  }

  void _scheduleBoundary() {
    _boundary?.cancel();
    final now = _now;
    if (!_visible || !_foreground || now == null) return;
    final boundaries = <DateTime>[
      for (final b in _list!.items)
        if (b.status == BookingStatus.confirmed ||
            b.status == BookingStatus.requested) ...[
          b.startsAt.subtract(const Duration(minutes: 5)), // join opens, reschedule closes (D1)
          b.startsAt, // cancel closes (D1)
          b.endsAt,
          if (b.proposal != null) b.proposal!.expiresAt,
        ],
    ].where((t) => t.isAfter(now)).toList()..sort();
    // A stale permission or failed boundary read must recover without a pull.
    if (_list!.items.any(
      (b) =>
          b.status == BookingStatus.confirmed &&
          !b.canJoin &&
          !now.isBefore(b.startsAt.subtract(const Duration(minutes: 5))) &&
          now.isBefore(b.endsAt),
    )) {
      boundaries.add(now.add(const Duration(seconds: 2)));
      boundaries.sort();
    }
    if (boundaries.isNotEmpty) {
      _boundary = Timer(boundaries.first.difference(now), () {
        if (mounted && _visible && _foreground) {
          setState(() {});
          _load(boundaryOnly: true);
        }
      });
    }
  }

  Future<void> _join(Booking booking) async {
    syncAccount();
    if (_joining != null ||
        _now == null ||
        !bookingJoinAllowed(booking, _now!)) {
      return;
    }
    final ticket = accountTicket;
    setState(() {
      _joining = booking.id;
      _actionError = null;
    });
    try {
      final id = await _repo.join(booking.id);
      if (!ownsTicket(ticket)) return;
      await _open(id, ticket);
    } on ConsultationFailure catch (e) {
      if (!ownsTicket(ticket)) return;
      setState(() => _actionError = bookingError(e));
      await _load(); // 409/4104: refresh authority, retaining the refusal message.
    } catch (_) {
      if (ownsTicket(ticket)) {
        setState(
          () => _actionError = 'Chưa mở được phiên tư vấn. Vui lòng thử lại.',
        );
      }
    } finally {
      if (ownsTicket(ticket)) setState(() => _joining = null);
    }
  }

  Future<void> _open(String id, (String?, int) ticket) async {
    final detail = await _consultations.detail(id);
    if (!ownsTicket(ticket)) return;
    if (detail.session.id != id ||
        (currentAccountId != null &&
            detail.session.patientId != currentAccountId)) {
      throw const ConsultationFailure(403, 0);
    }
    if (detail.session.status != ConsultationStatus.active &&
        detail.session.status != ConsultationStatus.completed) {
      throw const ConsultationFailure(409, 4103);
    }
    final destination = ConsultationDestination(
      ConsultationRole.patient,
      ConsultationDestinationKind.chat,
      detail,
    );
    final handler =
        consultationDestinationHandlers[(destination.role, destination.kind)];
    if (handler != null && await handler(destination)) return;
    if (!mounted || !ownsTicket(ticket)) return;
    _visible = false;
    _boundary?.cancel();
    await Navigator.of(
      context,
    ).pushNamed(consultationChatRoute, arguments: destination);
    if (ownsTicket(ticket)) {
      _visible = true;
      await _load();
    }
  }

  Future<void> _openHistory(ConsultationHistoryEntry entry) async {
    final ticket = accountTicket;
    if (!ownsTicket(ticket)) return;
    final id = entry.sessionId;
    if (id == null || _joining != null) return;
    setState(() {
      _joining = entry.id;
      _actionError = null;
    });
    try {
      await _open(id, ticket);
    } on ConsultationFailure catch (e) {
      if (ownsTicket(ticket)) setState(() => _actionError = bookingError(e));
    } catch (_) {
      if (ownsTicket(ticket)) {
        setState(
          () => _actionError = 'Chưa mở được phiên tư vấn. Vui lòng thử lại.',
        );
      }
    } finally {
      if (ownsTicket(ticket)) setState(() => _joining = null);
    }
  }

  /// One cancel/reschedule call for [b], then a reload: the server is the only authority on the new state.
  Future<void> _act(Booking b, Future<Object?> Function() call, String done) async {
    syncAccount();
    if (_joining != null || _changing != null) return;
    final ticket = accountTicket;
    setState(() {
      _changing = b.id;
      _actionError = null;
    });
    try {
      await call();
      if (ownsTicket(ticket)) toast(done);
    } on ConsultationFailure catch (e) {
      if (ownsTicket(ticket)) setState(() => _actionError = bookingError(e));
    } finally {
      if (ownsTicket(ticket)) {
        setState(() => _changing = null);
        await _load();
      }
    }
  }

  Future<void> _cancel(Booking b) async {
    final ticket = accountTicket;
    final requested = b.status == BookingStatus.requested;
    final reason = await askBookingCancel(context,
        title: requested ? 'Rút yêu cầu đặt lịch?' : 'Huỷ lịch hẹn?',
        consequence: bookingCancelConsequence(b),
        reasonRequired: false);
    if (reason == null || !ownsTicket(ticket)) return;
    await _act(b, () => _repo.cancel(b.id, reason: reason), requested ? 'Đã rút yêu cầu' : 'Đã huỷ lịch hẹn');
  }

  Future<void> _reschedule(Booking b) async {
    final ticket = accountTicket;
    final slot = await pickBookingSlot(context, _repo, b);
    if (slot == null || !ownsTicket(ticket)) return;
    await _act(b, () => _repo.reschedule(b.id, slot.startsAt),
        b.status == BookingStatus.requested ? 'Đã đổi giờ, chờ dược sĩ xác nhận' : 'Đã gửi đề nghị đổi giờ');
  }

  Widget? _changeActions(Booking b) {
    final busy = _changing != null || _joining != null;
    final mine = _changing == b.id;
    final p = b.proposal;
    if (p != null) {
      final when = bookingTime(p.startsAt), until = bookingTime(p.expiresAt);
      final fromMe = p.proposedBy == 'PATIENT';
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(
            fromMe
                ? 'Bạn đề nghị chuyển sang $when. Chờ dược sĩ trả lời trước $until; giờ cũ vẫn giữ tới lúc đó.'
                : 'Dược sĩ đề nghị chuyển sang $when. Trả lời trước $until; không trả lời thì giữ giờ cũ.',
            style: serif(13, color: T.n700, height: 1.4)),
        const SizedBox(height: 10),
        if (fromMe)
          SecondaryButton(mine ? 'Đang rút…' : 'Rút đề nghị',
              onTap: busy ? null : () => _act(b, () => _repo.withdrawChange(b.id, proposalId: p.id), 'Đã rút đề nghị đổi giờ'))
        else ...[
          PrimaryButton(mine ? 'Đang gửi…' : 'Đồng ý giờ mới',
              onTap: busy ? null : () => _act(b, () => _repo.answerChange(b.id, proposalId: p.id, accept: true), 'Đã đổi giờ hẹn')),
          const SizedBox(height: 8),
          SecondaryButton('Giữ giờ cũ',
              onTap: busy ? null : () => _act(b, () => _repo.answerChange(b.id, proposalId: p.id, accept: false), 'Đã giữ giờ hẹn cũ')),
        ],
      ]);
    }
    if (!b.canCancel && !b.canReschedule) return null;
    return Row(children: [
      if (b.canReschedule)
        Expanded(child: SecondaryButton('Đổi giờ', onTap: busy ? null : () => _reschedule(b))),
      if (b.canReschedule && b.canCancel) const SizedBox(width: 10),
      if (b.canCancel)
        Expanded(
            child: SecondaryButton(b.status == BookingStatus.requested ? 'Rút yêu cầu' : 'Huỷ lịch',
                border: T.red, text: T.red, onTap: busy ? null : () => _cancel(b))),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final now = _now;
    final completedIds = {
      for (final s in _completed ?? <ConsultSession>[]) s.id,
    };
    final upcoming =
        [
          if (now != null)
            ..._list!.items.where(
              (b) =>
                  bookingUpcoming(b, now) &&
                  !completedIds.contains(b.sessionId),
            ),
        ]..sort((a, b) {
          final order = a.startsAt.compareTo(b.startsAt);
          return order == 0 ? a.id.compareTo(b.id) : order;
        });
    final history = consultationHistoryEntries(
      _list?.items ?? [],
      _completed ?? [],
      now ?? DateTime.fromMillisecondsSinceEpoch(0),
    );
    final groups = <String, List<Widget>>{};
    if (_tab == 0 && now != null) {
      for (final booking in upcoming) {
        (groups[_dateLabel(booking.startsAt)] ??= []).add(
          _bookingRow(booking, now),
        );
      }
    } else if (_tab == 1) {
      for (final entry in history) {
        final date = entry.date;
        final label = date == null ? 'Chưa rõ ngày' : _dateLabel(date);
        (groups[label] ??= []).add(_historyRow(entry));
      }
    }
    final historyTab = _tab == 1;
    final empty =
        !_loading &&
        _list != null &&
        _failure == null &&
        (!historyTab || (_completed != null && _historyError == null)) &&
        groups.isEmpty;
    return Scaffold(
      backgroundColor: T.ground,
      body: ClinicalBackdrop(
        tint: T.infoTint,
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              const Masthead(kicker: '', title: 'Tư vấn của tôi', back: true),
              Padding(
                padding: const EdgeInsets.fromLTRB(T.pageH, 6, T.pageH, 4),
                child: Segmented(
                  const ['Sắp tới', 'Lịch sử'],
                  selected: _tab,
                  onTap: (i) => setState(() => _tab = i),
                ),
              ),
              Expanded(
                child: RefreshIndicator(
                  color: T.green,
                  onRefresh: _load,
                  child: ListView(
                    key: PageStorageKey('consultation-bookings-$_tab'),
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsets.fromLTRB(
                      T.pageH,
                      10,
                      T.pageH,
                      24 + MediaQuery.paddingOf(context).bottom,
                    ),
                    children: [
                      ClinicalSpotlight(
                        tint: T.infoTint,
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    historyTab
                                        ? 'Lịch sử tư vấn'
                                        : 'Lịch hẹn sắp tới',
                                    style: serif(17, weight: FontWeight.w700),
                                  ),
                                  if (empty || groups.isNotEmpty) ...[
                                    const SizedBox(height: 6),
                                    Text(
                                      empty
                                          ? historyTab
                                                ? 'Chưa có lịch sử tư vấn.'
                                                : 'Chưa có lịch hẹn sắp tới.'
                                          : historyTab
                                          ? 'Hiển thị tối đa 50 phiên đã kết thúc gần nhất cùng lịch hẹn đã đóng.'
                                          : '${upcoming.length} lịch hẹn',
                                      style: serif(
                                        13,
                                        color: T.n700,
                                        height: 1.45,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            const ClinicalIllustration(
                              ClinicalArt.appointments,
                              size: 76,
                            ),
                          ],
                        ),
                      ),
                      if (_loading)
                        const Padding(
                          padding: EdgeInsets.only(top: 12),
                          child: LinearProgressIndicator(),
                        ),
                      if (_failure != null)
                        _error(
                          'Chưa tải được lịch hẹn. ${bookingError(_failure!)}',
                        ),
                      if (historyTab && _historyError != null)
                        _error(_historyError!),
                      if (_actionError != null) _error(_actionError!),
                      for (final day in groups.entries) ...[
                        SectionLabel(day.key),
                        for (final (index, card) in day.value.indexed) ...[
                          if (index > 0) const SizedBox(height: 10),
                          card,
                        ],
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _dateLabel(DateTime date) =>
      DateFormat('dd/MM/yyyy').format(bookingVn(date));

  Widget _error(String text) => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(text, style: serif(13, color: T.red)),
        TextButton(
          onPressed: _loading ? null : _load,
          child: const Text('Thử lại'),
        ),
      ],
    ),
  );

  Widget _card({
    required Key key,
    required String name,
    required String time,
    required String topic,
    required String label,
    String? avatarUrl,
    bool confirmed = false,
    bool bad = false,
    String? reason,
    Widget? action,
    String? note,
  }) => ShellCard(
    key: key,
    radius: T.dialogRadius,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            ExcludeSemantics(
              child: Avatar(_initials(name), size: 42, url: avatarUrl),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: serif(16, weight: FontWeight.w700, height: 1.35),
                  ),
                  const SizedBox(height: 4),
                  Tag(
                    label,
                    bg: confirmed
                        ? T.greenTint
                        : bad
                        ? T.redTint
                        : T.n200,
                    fg: confirmed
                        ? T.greenHover
                        : bad
                        ? T.red
                        : T.n600,
                  ),
                ],
              ),
            ),
          ],
        ),
        const Divider(height: 24, color: T.n200),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const ExcludeSemantics(
              child: Icon(
                PhosphorIconsRegular.clock,
                size: 18,
                color: T.infoInk,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(time, style: serif(14, weight: FontWeight.w600)),
            ),
          ],
        ),
        if (topic.trim().isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(topic, style: serif(14, color: T.n700, height: 1.4)),
        ],
        if (reason != null && reason.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text('Lý do: $reason', style: serif(13, color: T.red)),
        ],
        if (note != null) ...[
          const SizedBox(height: 6),
          Text(note, style: serif(13, color: T.n700)),
        ],
        if (action != null) ...[const SizedBox(height: 14), action],
      ],
    ),
  );

  Widget _bookingRow(Booking b, DateTime now) {
    final allowed = bookingJoinAllowed(b, now);
    final before = now.isBefore(
      b.startsAt.subtract(const Duration(minutes: 5)),
    );
    final start = bookingHour(b.startsAt);
    final end = _dateLabel(b.startsAt) == _dateLabel(b.endsAt)
        ? bookingHour(b.endsAt)
        : bookingTime(b.endsAt);
    final Widget? join = b.status != BookingStatus.confirmed
        ? null
        : allowed
        ? PrimaryButton(
            _joining == b.id ? 'Đang vào phiên…' : 'Vào phiên',
            onTap: _joining == null && _changing == null ? () => _join(b) : null,
            color: _joining == null ? T.green : T.n400,
          )
        : Text(
            before
                ? 'Có thể vào phiên từ ${bookingHour(b.startsAt.subtract(const Duration(minutes: 5)))}.'
                : 'Phòng tư vấn chưa khả dụng.',
            style: serif(13, color: T.n700, height: 1.4),
          );
    final changes = _changeActions(b);
    return _card(
      key: ValueKey('booking-${b.id}'),
      name: b.pharmacistName,
      avatarUrl: b.pharmacistAvatarUrl,
      time: '$start – $end',
      topic: b.topic,
      label: bookingLabel(b),
      confirmed: b.status == BookingStatus.confirmed && b.proposal == null,
      note: b.status == BookingStatus.requested ? 'Dược sĩ trả lời trước ${bookingTime(b.expiresAt)}.' : null,
      action: join == null && changes == null
          ? null
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              ?join,
              if (join != null && changes != null) const SizedBox(height: 10),
              ?changes,
            ]),
    );
  }

  Widget _historyRow(ConsultationHistoryEntry entry) {
    final session = entry.session, booking = entry.booking;
    final timeLabel = session == null
        ? 'Giờ hẹn'
        : session.endedAt != null
        ? 'Kết thúc lúc'
        : 'Bắt đầu lúc';
    final notes = [
      if (session != null && booking != null) 'Lịch đã hẹn: ${bookingTime(booking.startsAt)}',
      if (booking != null) ?bookingCancelledByText(booking),
      if (booking != null) ?bookingMoneyOutcome(booking),
    ];
    final rebook = session == null && booking != null && booking.cancelledBy == 'PHARMACIST';
    return _card(
      key: ValueKey('history-${entry.id}'),
      name: session?.pharmacistName ?? booking!.pharmacistName,
      avatarUrl: session?.pharmacistAvatarUrl ?? booking?.pharmacistAvatarUrl,
      time: entry.date == null
          ? 'Chưa có thời điểm kết thúc'
          : '$timeLabel ${bookingHour(entry.date!)}',
      topic: session?.topic ?? booking!.topic,
      label: session != null
          ? 'Đã kết thúc'
          : booking!.status == BookingStatus.confirmed && !booking.closed && !booking.missed
          ? 'Đã qua giờ hẹn'
          : bookingLabel(booking),
      bad:
          booking?.status == BookingStatus.rejected ||
          booking?.status == BookingStatus.cancelled ||
          (session == null && booking?.missed == true),
      reason: booking?.rejectReason,
      note: notes.isEmpty ? null : notes.join('\n'),
      action: entry.sessionId != null
          ? SecondaryButton(
              _joining == entry.id ? 'Đang mở…' : 'Xem phiên tư vấn',
              onTap: _joining == null ? () => _openHistory(entry) : null,
            )
          : rebook
          ? SecondaryButton('Đặt lịch khác',
              onTap: () => Navigator.of(context).pushNamed('s55',
                  arguments: BookingPharmacist(booking.pharmacistId, booking.pharmacistName,
                      avatarUrl: booking.pharmacistAvatarUrl)))
          : null,
    );
  }
}
