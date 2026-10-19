// DFOI-232 · Đặt lịch tư vấn phía bệnh nhân: S55 đặt lịch, S51 lịch hẹn của tôi.
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../features/consultation/booking_api.dart';
import '../../features/consultation/consultation_models.dart';
import '../../features/consultation/consultation_repository.dart';
import '../../features/consultation/consultation_routing.dart';
import '../../features/consultation/consultation_runtime.dart';
import '../../prototype/design.dart';
import 'consultation_views.dart' show consultationChatRoute;

/// Route arg của S55: dược sĩ được chọn ở S31.
class BookingPharmacist {
  final String id, name;
  const BookingPharmacist(this.id, this.name);
}

String _initials(String name) {
  final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
  if (words.isEmpty) return '?';
  return (words.length == 1 ? words.first[0] : '${words.elementAt(words.length - 2)[0]}${words.last[0]}')
      .toUpperCase();
}

const _dow = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];

/// 55 · Đặt lịch tư vấn (UC-57). Khung giờ do máy chủ tính từ lịch trực của dược sĩ;
/// đặt được cả khi dược sĩ đang ngoài ca. Đổi lịch (UC-61) chưa làm.
class S55BookingForm extends StatefulWidget {
  final BookingRepository? repository;
  const S55BookingForm({super.key, this.repository});
  @override
  State<S55BookingForm> createState() => _S55State();
}

class _S55State extends State<S55BookingForm> {
  BookingRepository get _repo => widget.repository ?? bookingRepository;
  final _topic = TextEditingController(), _note = TextEditingController();
  BookingPharmacist? _target;
  BookingSlots? _slots;
  String? _day, _error;
  BookingSlot? _slot;
  ConsultationFailure? _failure;
  bool _loading = false, _sending = false;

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
    _topic.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final slots = await _repo.slots(_target!.id);
      if (!mounted) return;
      setState(() {
        _slots = slots;
        _slot = null;
        // Câu "khung vừa có người đặt" phải còn sau khi tải lại khung giờ.
        if (_failure?.code != 4101) _failure = null;
        // Giữ ngày đang chọn nếu còn khung, không thì nhảy tới ngày đầu tiên còn trống.
        if (!slots.days.containsKey(_day)) {
          _day = _week(slots.serverNow).where(slots.days.containsKey).firstOrNull;
        }
      });
    } on ConsultationFailure catch (e) {
      if (mounted) setState(() => _failure = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Hôm nay + 6 ngày theo giờ VN, khoá `yyyy-MM-dd` như máy chủ gửi.
  List<String> _week(DateTime serverNow) {
    final today = bookingVn(serverNow);
    return [
      for (var i = 0; i < 7; i++)
        DateFormat('yyyy-MM-dd').format(DateTime.utc(today.year, today.month, today.day + i)),
    ];
  }

  Future<void> _submit() async {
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
    });
    if (invalid != null) return;
    setState(() => _sending = true);
    try {
      await _repo.create(_target!.id, _slot!.startsAt, topic, note.isEmpty ? null : note);
      if (!mounted) return;
      toast('Đã gửi yêu cầu đặt lịch');
      Navigator.of(context).pushReplacementNamed('s51');
    } on ConsultationFailure catch (e) {
      if (!mounted) return;
      setState(() => _failure = e);
      if (e.code == 4101) await _load();
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final target = _target, slots = _slots;
    final failure = _failure;
    return Screen(
      masthead: const Masthead(kicker: 'ĐẶT LỊCH · UC-57', title: 'Đặt lịch tư vấn', back: true),
      body: target == null
          ? Text('Chọn dược sĩ ở mục Gặp dược sĩ để đặt lịch.', style: serif(14))
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Avatar(_initials(target.name), size: 46),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(target.name, style: serif(17, weight: FontWeight.w600)),
                      const SizedBox(height: 3),
                      Text(
                        slots == null ? 'Đang tải khung giờ…' : 'Mỗi lịch hẹn ${slots.slotMinutes} phút',
                        style: serif(12.5, color: T.n700),
                      ),
                    ]),
                  ),
                  const Tag('Gold'),
                ]),
                if (_loading) const Padding(padding: EdgeInsets.only(top: 16), child: LinearProgressIndicator()),
                if (slots != null) ..._picker(slots),
                if (slots == null && failure != null) ...[
                  const SizedBox(height: 16),
                  Text(bookingError(failure), style: serif(13, color: T.red)),
                  TextButton(onPressed: _loading ? null : _load, child: const Text('Thử lại')),
                ],
                const SectionLabel('CHỦ ĐỀ'),
                UnderlineField('Bạn muốn hỏi gì?', 'Ví dụ: Liều dùng Insulin', controller: _topic),
                const SizedBox(height: 18),
                UnderlineField('Ghi chú cho dược sĩ (không bắt buộc)', 'Thuốc đang dùng, triệu chứng…', controller: _note),
                const SizedBox(height: 20),
                Panel(
                  bg: T.redTint,
                  border: T.red,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    microLabel('LỊCH HẸN CẦN GÓI GOLD', color: T.red, size: 9.5),
                    const SizedBox(height: 6),
                    Text(
                        'Nếu gói hết hạn trước giờ hẹn, lịch này sẽ bị tự động huỷ, khung giờ được trả lại và '
                        'cả hai bên nhận thông báo. Mua lại Gold không khôi phục lịch đã huỷ.',
                        style: serif(12.5, color: T.redDeep, height: 1.45)),
                  ]),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: serif(13, color: T.red)),
                ],
                if (slots != null && failure != null) ...[
                  const SizedBox(height: 12),
                  Text(bookingError(failure), style: serif(13, color: T.red)),
                  if (failure.code == 4002)
                    TextButton(
                      onPressed: () => Navigator.of(context).pushNamed('s39'),
                      child: const Text('Xem các gói dịch vụ'),
                    )
                  else if (!const {4101, 4102}.contains(failure.code))
                    TextButton(onPressed: _sending ? null : _submit, child: const Text('Thử lại')),
                ],
                const SizedBox(height: 16),
                PrimaryButton(_sending ? 'Đang gửi…' : 'Gửi yêu cầu đặt lịch',
                    onTap: _sending || slots == null ? null : _submit),
                const SizedBox(height: 10),
                Text('Dược sĩ có thể chấp nhận hoặc từ chối yêu cầu. Bạn sẽ nhận thông báo khi có phản hồi.',
                    style: serif(11.5, color: T.n600, height: 1.45)),
              ],
            ),
    );
  }

  List<Widget> _picker(BookingSlots slots) {
    final daySlots = slots.days[_day] ?? const <BookingSlot>[];
    return [
      const SectionLabel('NGÀY'),
      SizedBox(
        height: 68,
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
      const SectionLabel('KHUNG GIỜ TRỐNG'),
      const InkRule(bottom: 12),
      if (_day == null)
        Text('Dược sĩ chưa có khung giờ trống trong 7 ngày tới.', style: serif(13, color: T.n700))
      else
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final s in daySlots)
              SizedBox(
                width: 78,
                child: Chip2(bookingHour(s.start),
                    key: ValueKey('slot-${s.startsAt}'),
                    selected: identical(s, _slot),
                    onTap: () => setState(() => _slot = s)),
              ),
          ],
        ),
    ];
  }

  Widget _dayCell(String key, bool open) {
    final date = DateTime.parse(key), on = key == _day;
    return GestureDetector(
      key: ValueKey('day-$key'),
      onTap: open ? () => setState(() {
        _day = key;
        _slot = null;
      }) : null,
      child: Opacity(
        opacity: open ? 1 : 0.4,
        child: Container(
          width: 60,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on ? T.green : Colors.transparent,
            border: Border.all(color: on ? T.green : T.n400, width: 1),
            borderRadius: BorderRadius.circular(2),
          ),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Text(_dow[date.weekday - 1],
                style: serif(11.5, weight: FontWeight.w600, color: on ? T.greenTint2 : T.n600)),
            const SizedBox(height: 4),
            Text(DateFormat('dd/MM').format(date),
                style: serif(14, weight: FontWeight.w600, color: on ? T.ground : T.ink)),
          ]),
        ),
      ),
    );
  }
}

/// 51 · Lịch hẹn của tôi (UC-74). Đổi lịch (UC-61) và huỷ (UC-62) chưa làm.
class S51Bookings extends StatefulWidget {
  final BookingRepository? repository;
  final ConsultationRepository? consultations;
  const S51Bookings({super.key, this.repository, this.consultations});
  @override
  State<S51Bookings> createState() => _S51State();
}

class _S51State extends State<S51Bookings> {
  BookingRepository get _repo => widget.repository ?? bookingRepository;
  int _tab = 0; // 0 = sắp tới, 1 = đã đóng
  BookingList? _list;
  ConsultationFailure? _failure;
  String? _joining;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await _repo.list();
      if (!mounted) return;
      setState(() {
        _list = list;
        _failure = null;
      });
    } on ConsultationFailure catch (e) {
      if (mounted) setState(() => _failure = e);
    }
  }

  bool _upcoming(Booking b, DateTime now) =>
      (b.status == BookingStatus.requested || b.status == BookingStatus.confirmed) && b.endsAt.isAfter(now);

  Future<void> _join(Booking b) async {
    setState(() {
      _joining = b.id;
      _failure = null;
    });
    try {
      final sessionId = await _repo.join(b.id);
      final detail = await (widget.consultations ?? consultationRepository).detail(sessionId);
      if (!mounted) return;
      final destination = ConsultationDestination(ConsultationRole.patient, ConsultationDestinationKind.chat, detail);
      // Như ConsultationRequestView: handler của app (lộ lại chat sẵn có) trước, không có thì đẩy route.
      final handler = consultationDestinationHandlers[(destination.role, destination.kind)];
      if (handler != null && await handler(destination)) return;
      if (mounted) Navigator.of(context).pushNamed(consultationChatRoute, arguments: destination);
    } on ConsultationFailure catch (e) {
      if (!mounted) return;
      setState(() => _failure = e);
      _load();
    } finally {
      if (mounted) setState(() => _joining = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = _list, failure = _failure;
    final now = list?.serverNow ?? DateTime.now();
    final upcoming = [...?list?.items.where((b) => _upcoming(b, now))];
    final closed = [...?list?.items.where((b) => !_upcoming(b, now))].reversed.toList();
    final shown = _tab == 0 ? upcoming : closed;
    return Scaffold(
      backgroundColor: T.ground,
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          Masthead(
              kicker: 'TƯ VẤN · UC-74',
              title: 'Lịch hẹn của tôi',
              back: true,
              trailing: '${upcoming.length} SẮP TỚI'),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(T.pageH, 16, T.pageH, 28),
                children: [
                  Segmented(const ['Sắp tới', 'Đã đóng'], selected: _tab, onTap: (i) => setState(() => _tab = i)),
                  if (failure != null) ...[
                    const SizedBox(height: 14),
                    Text(bookingError(failure), style: serif(13, color: T.red)),
                    TextButton(onPressed: _load, child: const Text('Thử lại')),
                  ],
                  if (list == null && failure == null)
                    const Padding(padding: EdgeInsets.only(top: 24), child: Center(child: CircularProgressIndicator())),
                  if (list != null && shown.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 24),
                      child: Text(_tab == 0 ? 'Chưa có lịch hẹn sắp tới.' : 'Chưa có lịch hẹn đã đóng.',
                          style: serif(13.5, color: T.n700)),
                    ),
                  if (shown.isNotEmpty) const SizedBox(height: 8),
                  for (final b in shown) _row(b),
                ],
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _row(Booking b) {
    final confirmed = b.status == BookingStatus.confirmed;
    final bad = b.status == BookingStatus.rejected || b.status == BookingStatus.cancelled;
    return Container(
      key: ValueKey('booking-${b.id}'),
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300, width: 1))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Avatar(_initials(b.pharmacistName), size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(b.pharmacistName, style: serif(15.5, weight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text(bookingTime(b.startsAt), style: serif(13, color: T.ink)),
              const SizedBox(height: 3),
              Text(b.topic, style: serif(12, color: T.n700)),
              if (bad && (b.rejectReason ?? '').isNotEmpty) ...[
                const SizedBox(height: 3),
                Text('Lý do: ${b.rejectReason}', style: serif(12, color: T.red)),
              ],
            ]),
          ),
          Tag(bookingStatusLabel(b.status),
              bg: confirmed ? T.greenTint : bad ? T.redTint : T.n200,
              fg: confirmed ? T.green : bad ? T.red : T.n600),
        ]),
        if (b.canJoin) ...[
          const SizedBox(height: 12),
          GestureDetector(
            onTap: _joining == null ? () => _join(b) : null,
            child: Text(_joining == b.id ? 'Đang vào phiên…' : 'Vào phiên',
                style: serif(13, weight: FontWeight.w600, color: T.green)),
          ),
        ],
      ]),
    );
  }
}
