// Group E — Consultation room (UC-PHAR-06/07 · UC 54, 55, 56, 58, 67).
import 'dart:async';
import 'package:flutter/material.dart';
export 'drug_lookup.dart' show P23InCallDrugLookup;
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../features/consultation/consultation_actions.dart';
import '../../features/consultation/consultation_api.dart';
import '../../features/consultation/consultation_chat_controller.dart';
import '../../features/consultation/consultation_typing.dart';
import '../../features/consultation/consultation_chat_widgets.dart';
import '../../features/consultation/consultation_models.dart';
import '../../features/consultation/consultation_repository.dart';
import '../../features/consultation/consultation_routing.dart';
import '../../features/consultation/consultation_runtime.dart';
import '../../features/consultation/consultation_workspace_navigation.dart';
import '../data/backend.dart';
import '../design.dart';

String _hm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

String _initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  return (parts.length == 1 ? parts.first.characters.first : '${parts.first.characters.first}${parts.last.characters.first}')
      .toUpperCase();
}

/// 19 · Phòng tư vấn · chat — the pharmacist's workspace for one accepted consultation
/// (DFOI-29/241, UC-68): chat, EMR / medicines / note tabs, end (DFOI-49).
///
/// Chat chạy trên đúng bộ của bệnh nhân (DFOI-239/240): [ConsultationChatController] vai dược sĩ
/// qua `consultationRepository` — không có client chat thứ hai. Phiên ACTIVE nhắn được kể cả khi
/// ngoài ca trực; COMPLETED chỉ đọc. Kết thúc ca vẫn đi `ConsultationApi.end` (065).
///
/// Route argument: id phiên (p17, push CONSULT_ENDED) hoặc [ConsultationDestination] (nhận ca ở
/// p15, bấm push CONSULTATION_*). Không có thì chỉ hiện lời nhắc, không dữ liệu mẫu.
/// BR-68: text generates no payout and never enters the call queue.
class P19Chat extends StatefulWidget {
  /// RouteObserver của navigator dược sĩ (app.dart). Không có thì coi như luôn hiện.
  final RouteObserver<ModalRoute<dynamic>>? observer;
  // Cho test: mặc định là bộ chung của consultation_runtime.dart.
  final ConsultationChatRepository? repository;
  final ConsultationApi? api;
  final Stream<ConsultationPush>? pushes;
  final Stream<void>? reconnections;
  final Stream<String?>? accounts;
  const P19Chat({
    super.key,
    this.observer,
    this.repository,
    this.api,
    this.pushes,
    this.reconnections,
    this.accounts,
  });
  @override
  State<P19Chat> createState() => _P19ChatState();
}

class _P19ChatState extends State<P19Chat> with WidgetsBindingObserver, RouteAware {
  late final _api = widget.api ?? ConsultationApi();
  final _input = TextEditingController();
  ConsultationChatController? _chat;
  ConsultationDetail? _opened; // chi tiết đi kèm route (p15/push): hiện tên trong lúc tải lượt đầu
  String? _id;
  bool _denied = false; // route mang một đích không phải phòng chat của dược sĩ
  ModalRoute<dynamic>? _route;
  bool _visible = true, _foreground = true;

  @override
  void initState() {
    super.initState();
    _foreground = WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
  }

  void _start(Object? arg) {
    if (arg is ConsultationDestination) {
      if (arg.role != ConsultationRole.pharmacist || arg.kind != ConsultationDestinationKind.chat) {
        _denied = true;
        return;
      }
      _opened = arg.detail;
    }
    final id = workspaceSessionId(arg);
    // Không có Supabase (prototype, test dựng mọi route) thì không gọi mạng.
    if (id == null || (widget.repository == null && !Backend.ready)) return;
    _id = id;
    _chat = ConsultationChatController(
      widget.repository ?? consultationRepository,
      sessionId: id,
      role: ConsultationRole.pharmacist,
      pushes: widget.pushes ?? consultationRouter.events,
      reconnections: widget.reconnections ?? consultationReconnections,
      accounts: widget.accounts ?? consultationRouter.accounts,
      typing: widget.repository == null ? TypingLink.supabase(id, ConsultationRole.pharmacist) : null,
    )..addListener(_changed);
  }

  /// Mở / lộ lại / về foreground: tải ngay và chạy lượt 5 giây; bị che, chạy nền: dừng hết.
  void _visibility() => _chat?.setVisible(_visible && _foreground);

  void _changed() {
    final chat = _chat;
    if (chat != null && _input.text != chat.draft) {
      _input.value = TextEditingValue(
        text: chat.draft,
        selection: TextSelection.collapsed(offset: chat.draft.length),
      );
    }
    if (mounted) setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != _route && route != null) {
      widget.observer?.unsubscribe(this);
      if (_route == null) _start(route.settings.arguments);
      _route = route;
      _visible = route.isCurrent;
      widget.observer?.subscribe(this, route);
    }
    _visibility();
  }

  @override
  void didPush() {
    _visible = true;
    _visibility();
  }

  @override
  void didPopNext() {
    _visible = true;
    _visibility();
  }

  @override
  void didPushNext() {
    _visible = false;
    _visibility();
  }

  @override
  void didPop() {
    _visible = false;
    _visibility();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _visibility();
  }

  @override
  void dispose() {
    widget.observer?.unsubscribe(this);
    WidgetsBinding.instance.removeObserver(this);
    _chat?.dispose();
    _input.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final chat = _chat;
    // Đang có lượt tải chạy thì controller xếp tin vào hàng, gửi ngay khi lượt đó xong.
    if (chat == null || !chat.canSend) return;
    chat.setDraft(_input.text);
    await chat.send();
  }

  Future<void> _end() async {
    final id = _id;
    if (id == null) return;
    final ended = await confirmEndConsultation(context, _api, id);
    if (ended == null || ended.status != 'COMPLETED') return;
    // Máy chủ đã xác nhận: khoá ô nhắn ngay, rồi vẫn tải lại (lượt tải lỗi cũng không mở lại).
    _chat?.markCompleted(endedAt: ended.endedAt);
    unawaited(_chat?.refresh());
  }

  Widget _tab(String label, String to, {bool sides = false}) => Expanded(
        child: GestureDetector(
          onTap: () => go(context, to, _id),
          behavior: HitTestBehavior.opaque,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 9),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              border: sides
                  ? const Border(left: BorderSide(color: T.onInk22), right: BorderSide(color: T.onInk22))
                  : null,
            ),
            child: microLabel(label, color: T.accent, size: 10.5, track: 0.11),
          ),
        ),
      );

  Widget _request(ConsultationSession s) => Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
        decoration: const BoxDecoration(color: T.tint, border: Border(left: BorderSide(color: T.primary, width: 3))),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            microLabel('Yêu cầu tư vấn', color: T.primary, size: 9.5, track: 0.14),
            const SizedBox(height: 4),
            Text(s.topic, style: serif(13.5, weight: FontWeight.w600, color: T.deep)),
            if ((s.requestNote ?? '').isNotEmpty) ...[
              const SizedBox(height: 3),
              Text(s.requestNote!, style: serif(12.5, height: 1.45, color: T.deep)),
            ],
          ],
        ),
      );

  Widget _center(String text, {VoidCallback? retry}) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(text, textAlign: TextAlign.center, style: serif(13, color: T.n700)),
            if (retry != null) ...[
              const SizedBox(height: 10),
              GestureDetector(onTap: retry, child: const Chip2('Thử lại', size: 12)),
            ],
          ]),
        ),
      );

  String _footer(ConsultationChatController? chat) {
    final current = chat?.current;
    if (chat == null) return 'Chưa mở phiên nào.';
    if (current == null) return chat.loading ? 'Đang tải phiên tư vấn…' : 'Chưa tải được phiên tư vấn.';
    return current.session.status == ConsultationStatus.completed
        ? 'Phiên đã kết thúc. Chỉ xem lại, không nhắn thêm được.'
        : 'Phiên không nhận tin nhắn mới.';
  }

  @override
  Widget build(BuildContext context) {
    final chat = _chat;
    final loaded = chat?.current?.session;
    // Trạng thái chỉ lấy từ máy chủ; chi tiết đi kèm route chỉ để hiện tên trong lúc tải.
    final s = loaded ?? (chat?.accountValid == false ? null : _opened?.session);
    final active = chat?.canCompose ?? false;
    final items = chat?.items ?? const <ConsultationChatItem>[];
    final status = loaded == null
        ? ''
        : switch (loaded.status) {
            ConsultationStatus.active => 'Đang tư vấn',
            ConsultationStatus.completed =>
              'Đã kết thúc${loaded.endedAt == null ? '' : ' lúc ${_hm(loaded.endedAt!.toLocal())}'}',
            _ => 'Không nhận tin nhắn mới',
          };
    final Widget body;
    if (_denied) {
      body = _center('Không có quyền mở cuộc tư vấn này.');
    } else if (chat == null) {
      body = _center('Mở từ một ca đã nhận (Hàng đợi hoặc Yêu cầu tư vấn) để nhắn tin.');
    } else if (loaded == null && chat.loading) {
      body = const Center(child: CircularProgressIndicator(color: T.primary));
    } else if (loaded == null) {
      body = _center(chat.error?.message ?? ConsultationApi.busy, retry: chat.accountValid ? chat.refresh : null);
    } else {
      body = ListView.builder(
        // Đảo chiều: tin mới nhất luôn ở đáy, bàn phím mở lên không che nó.
        reverse: true,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
        itemCount: items.length + 1,
        itemBuilder: (context, index) {
          if (index == items.length) return _request(loaded);
          final item = items[items.length - 1 - index];
          return ConsultationMessageBubble(
            item: item,
            own: item.senderId == chat.repository.accountId,
            onRetry: () => chat.retry(item.id),
          );
        },
      );
    }
    return Scaffold(
      backgroundColor: T.ground,
      body: Column(
        children: [
          Container(
            color: T.ink,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const StatusBar(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 11),
                  child: Row(
                    children: [
                      GestureDetector(
                        onTap: () => back(context),
                        child: Container(
                          width: 26,
                          height: 26,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                              border: Border.all(color: T.onInk45), borderRadius: BorderRadius.circular(2)),
                          child: const PhosphorIcon(PhosphorIconsDuotone.arrowLeft, size: 14, color: T.onInk),
                        ),
                      ),
                      const SizedBox(width: 11),
                      Avatar(_initials(s?.patientName ?? ''), size: 34, fill: T.primary, border: T.accent, text: T.onInk),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(s?.patientName ?? '',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: serif(15, weight: FontWeight.w600, height: 1.1, color: T.onInk)),
                            const SizedBox(height: 2),
                            microLabel(status, color: active ? T.accent : T.onInk60, size: 10.5, track: 0.1),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      GestureDetector(
                        onTap: () => go(context, 'p22', _id),
                        child: Container(
                          width: 34,
                          height: 34,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: T.primary, borderRadius: BorderRadius.circular(2)),
                          child: const PhosphorIcon(PhosphorIconsDuotone.videoCamera, size: 16, color: T.ground),
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  decoration: const BoxDecoration(border: Border(top: BorderSide(color: T.onInk22))),
                  child: Row(children: [
                    _tab('EMR', 'p20'),
                    _tab('Thuốc đang dùng', 'p21', sides: true),
                    _tab('Ghi chú', 'p24'),
                  ]),
                ),
                Container(height: 3, color: T.primary),
              ],
            ),
          ),
          // Lỗi khi đã có lịch sử: giữ tin trên màn, báo ở dải trên cùng.
          if (chat?.error != null && loaded != null)
            Container(
              width: double.infinity,
              color: T.redTint,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(chat!.error!.message, style: serif(12, color: T.redDeepest)),
            ),
          Expanded(child: body),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
            child: Wrap(spacing: 7, runSpacing: 7, children: [
              GestureDetector(onTap: () => go(context, 'p23'), child: const Chip2('Tra dược thư', size: 11.5)),
              if (active) GestureDetector(onTap: _end, child: const Chip2('Kết thúc ca', size: 11.5)),
            ]),
          ),
          if (chat?.validation != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(chat!.validation!, style: serif(12, color: T.red)),
            ),
          if (chat?.peerTyping == true)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Text('Bệnh nhân đang nhập…', style: serif(12, color: T.n700)),
            ),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            decoration: const BoxDecoration(color: T.ground, border: Border(top: BorderSide(color: T.ink))),
            child: SafeArea(
              top: false,
              child: active
                  ? Row(children: [
                      Expanded(
                        child: TextField(
                          key: const ValueKey('consultation-message-input'),
                          controller: _input,
                          onChanged: chat!.setDraft,
                          minLines: 1,
                          maxLines: 4,
                          maxLength: 4000,
                          textInputAction: TextInputAction.send,
                          onEditingComplete: () {}, // giữ bàn phím mở sau khi gửi
                          onSubmitted: (_) => _send(),
                          style: serif(14),
                          decoration: InputDecoration(
                              hintText: 'Nhập câu trả lời…', counterText: '', hintStyle: serif(14, color: T.n600)),
                        ),
                      ),
                      const SizedBox(width: 10),
                      GestureDetector(
                        key: const ValueKey('consultation-message-send'),
                        onTap: _send,
                        child: Container(
                          width: 38,
                          height: 38,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                              color: chat.canSend ? T.primary : T.n600, borderRadius: BorderRadius.circular(2)),
                          child: const PhosphorIcon(PhosphorIconsDuotone.paperPlaneRight, size: 17, color: T.ground),
                        ),
                      ),
                    ])
                  : Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Text(_footer(chat), style: serif(13, color: T.n700)),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

typedef EmrLoader = Future<Map<String, dynamic>> Function(String sessionId);

Future<Map<String, dynamic>> _defaultEmr(String sessionId) => ConsultationApi().emr(sessionId);

/// Mở p20/p21 từ một phiên thật (route argument là id phiên): tải hồ sơ thật một lần; không có id
/// (prototype tap-through) thì vẫn là dữ liệu mẫu. 403 = hết quyền xem (DFOI-28 AC3).
class _EmrGate extends StatefulWidget {
  final String sessionId;
  final EmrLoader load;
  final Widget Function(Map<String, dynamic> emr) builder;
  const _EmrGate({required this.sessionId, required this.load, required this.builder});
  @override
  State<_EmrGate> createState() => _EmrGateState();
}

class _EmrGateState extends State<_EmrGate> {
  late Future<Map<String, dynamic>> _f = widget.load(widget.sessionId);

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>>(
        future: _f,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()));
          }
          final err = snap.error;
          if (err != null) {
            final ended = err is ConsultationException && err.status == 403;
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(ended ? ConsultationApi.emrEnded : (err is ConsultationException ? err.message : ConsultationApi.busy),
                  style: serif(14, color: ended ? T.n700 : T.red, height: 1.45)),
              if (!ended) ...[
                const SizedBox(height: 12),
                Btn('Thử lại', pad: 12, size: 13, onTap: () {
                  final next = widget.load(widget.sessionId);
                  setState(() {
                    _f = next;
                  });
                }),
              ],
            ]);
          }
          return widget.builder(snap.data ?? const {});
        },
      );
}

String? _str(Object? v) {
  final t = v == null ? '' : '$v'.trim();
  return t.isEmpty ? null : t;
}

/// Mảng dị ứng/bệnh nền: mỗi phần tử là chuỗi hoặc `{name, severity}` (hai bản app ghi hai dạng).
List<String> _labels(Object? v) => [
      for (final e in (v is List ? v : const []))
        if (e is Map) ...[
          if (_str(e['name'] ?? e['label']) != null)
            [_str(e['name'] ?? e['label']), _str(e['severity'])].whereType<String>().join(' · '),
        ] else if (_str(e) != null)
          _str(e)!,
    ];

String _vnTime(Object? v) {
  final d = v is String ? DateTime.tryParse(v)?.toLocal() : null;
  if (d == null) return '';
  String p(int n) => n.toString().padLeft(2, '0');
  return '${p(d.hour)}:${p(d.minute)} ${p(d.day)}/${p(d.month)}/${d.year}';
}

String _gender(String? g) => switch (g?.toLowerCase()) {
      'm' || 'male' || 'nam' => 'Nam',
      'f' || 'female' || 'nu' || 'nữ' => 'Nữ',
      _ => g ?? '',
    };

String _num(Object? n) => n is num ? (n == n.roundToDouble() ? n.toInt().toString() : n.toString()) : '$n';

const _noData = 'Chưa có dữ liệu';
Widget _empty() => Text(_noData, style: serif(13, color: T.n700));

/// 20 · EMR · hồ sơ bệnh nhân — read-only, scoped to the active session only
/// (UC 71, BR-34: access is revoked when the session ends).
class P20PatientRecord extends StatelessWidget {
  /// Thay được trong test; mặc định gọi BE (`ConsultationApi.emr`).
  final EmrLoader loadEmr;
  const P20PatientRecord({super.key, this.loadEmr = _defaultEmr});

  Widget _sample() => gap(15, [
          Container(
            padding: const EdgeInsets.only(bottom: 14),
            decoration:
                const BoxDecoration(border: Border(bottom: BorderSide(color: T.ink))),
            child: Row(
              children: [
                const Avatar('NL', size: 52, border: null),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Nguyễn Thị Lan',
                          style: serif(18, weight: FontWeight.w600)),
                      const SizedBox(height: 3),
                      microLabel('Nữ · 68 tuổi · O+ · #AD-10482',
                          size: 11.5, track: 0.09),
                    ],
                  ),
                ),
              ],
            ),
          ),
          cellGrid([
            statCell('Huyết áp', '148/92',
                sub: '3 ngày trước', subColor: T.redDeep, valueSize: 19),
            statCell('HbA1c', '7.4', unit: '%', sub: 'Tháng 6', valueSize: 19),
            statCell('eGFR', '62', sub: 'Giảm nhẹ', valueSize: 19),
          ]),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              microLabel('Dị ứng · phải kiểm tra trước khi khuyên', color: T.red),
              const SizedBox(height: 8),
              chips(const [
                Chip2('Penicillin · Cao', bg: T.redTint, fg: T.redDeepest),
                Chip2('Aspirin · Trung bình', bg: T.redTint, fg: T.redDeep),
                Chip2('Tôm cua · Cao', bg: T.redTint, fg: T.redDeepest),
              ]),
            ],
          ),
          Column(
            children: [
              const SectionHead('Bệnh lý nền'),
              KV('Đái tháo đường type 2', Text('Từ 2016', style: serif(14, color: T.n700)),
                  kColor: T.ink),
              KV('Tăng huyết áp độ 1', Text('Từ 2021', style: serif(14, color: T.n700)),
                  kColor: T.ink),
              KV('Suy thận mạn giai đoạn 2',
                  Text('Từ 2024', style: serif(14, color: T.n700)),
                  kColor: T.ink),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHead('Tuân thủ 30 ngày'),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 11),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    RichText(
                      text: TextSpan(
                        text: '86',
                        style: serif(32,
                            weight: FontWeight.w600, height: 1, color: T.primary),
                        children: [
                          TextSpan(
                              text: '%',
                              style: serif(14,
                                  weight: FontWeight.w600, color: T.primary)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text('Bỏ 12 liều, hầu hết là liều tối của Metformin.',
                          style: serif(12.5, height: 1.45, color: T.n700)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ]);

  Widget _real(Map<String, dynamic> emr) {
    final pt = (emr['patient'] as Map?)?.cast<String, dynamic>() ?? const {};
    final dob = pt['date_of_birth'] is String ? DateTime.tryParse(pt['date_of_birth'] as String) : null;
    String? age;
    if (dob != null) {
      final n = DateTime.now();
      final birthday = n.month > dob.month || (n.month == dob.month && n.day >= dob.day);
      age = '${n.year - dob.year - (birthday ? 0 : 1)} tuổi';
    }
    final name = _str(pt['full_name']) ?? 'Bệnh nhân';
    final body = [
      if (_str(pt['gender']) != null) _gender(_str(pt['gender'])),
      age,
      _str(pt['blood_type']),
      if (pt['height_cm'] != null) '${_num(pt['height_cm'])} cm',
      if (pt['weight_kg'] != null) '${_num(pt['weight_kg'])} kg',
    ].whereType<String>().join(' · ');
    final allergies = _labels(emr['allergies']);
    final chronic = _labels(emr['chronic_conditions']);
    final vitals = [
      for (final v in (emr['vitals'] is List ? emr['vitals'] as List : const []))
        if (v is Map) v.cast<String, dynamic>(),
    ];
    return gap(15, [
      Container(
        padding: const EdgeInsets.only(bottom: 14),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.ink))),
        child: Row(children: [
          Avatar(_initials(name), size: 52, border: null),
          const SizedBox(width: 13),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, style: serif(18, weight: FontWeight.w600)),
              const SizedBox(height: 3),
              microLabel(body.isEmpty ? _noData : body, size: 11.5, track: 0.09),
            ]),
          ),
        ]),
      ),
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        microLabel('Dị ứng · phải kiểm tra trước khi khuyên', color: T.red),
        const SizedBox(height: 8),
        allergies.isEmpty
            ? _empty()
            : chips([for (final a in allergies) Chip2(a, bg: T.redTint, fg: T.redDeepest)]),
      ]),
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SectionHead('Bệnh lý nền'),
        if (chronic.isEmpty)
          Padding(padding: const EdgeInsets.only(top: 9), child: _empty())
        else
          for (final c in chronic) KV(c, const SizedBox.shrink(), kColor: T.ink),
      ]),
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SectionHead('Chỉ số mới nhất'),
        if (vitals.isEmpty)
          Padding(padding: const EdgeInsets.only(top: 9), child: _empty())
        else
          for (final v in vitals) _vital(v),
      ]),
    ]);
  }

  static const _contexts = {
    'fasting': 'Lúc đói',
    'two_hours_after_meal': 'Sau ăn 2 giờ',
    'random': 'Ngẫu nhiên',
  };

  Widget _vital(Map<String, dynamic> v) {
    final bp = v['metric_type'] == 'blood_pressure';
    final value = bp
        ? (v['systolic'] != null && v['diastolic'] != null ? '${_num(v['systolic'])}/${_num(v['diastolic'])} mmHg' : _noData)
        : (v['glucose_value'] != null ? '${_num(v['glucose_value'])} mmol/L' : _noData);
    final extra = [
      if (bp && v['heart_rate'] != null) 'Nhịp tim ${_num(v['heart_rate'])} bpm',
      if (!bp && _str(v['glucose_context']) != null) _contexts[v['glucose_context']] ?? '${v['glucose_context']}',
      if (!bp && v['insulin_units'] != null) 'Insulin ${_num(v['insulin_units'])} đơn vị',
      _vnTime(v['measured_at']),
    ].where((e) => e.isNotEmpty).join(' · ');
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        microLabel(bp ? 'Huyết áp' : (v['metric_type'] == 'blood_glucose' ? 'Đường huyết' : '${v['metric_type']}'),
            size: 10, track: 0.13),
        const SizedBox(height: 2),
        Text(value, style: serif(15, weight: FontWeight.w600)),
        if (extra.isNotEmpty) Text(extra, style: serif(11.5, color: T.n700, height: 1.4)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final arg = ModalRoute.of(context)?.settings.arguments;
    final sid = arg is String ? arg : null;
    return PScreen(
        top: PharmTopBar(
          kicker: 'EMR · UC-PHAR-06',
          title: 'Hồ sơ bệnh nhân',
          back: true,
          onBack: () => back(context),
          trailing: 'Chỉ đọc',
        ),
        body: sid == null ? _sample() : _EmrGate(sessionId: sid, load: loadEmr, builder: _real),
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Btn(sid == null ? 'Xem 4 thuốc đang dùng' : 'Xem thuốc đang dùng',
                      pad: 13, size: 13, onTap: () => go(context, 'p21', sid)),
                ),
                const SizedBox(width: 9),
                GestureDetector(
                  onTap: () => back(context),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
                    decoration: BoxDecoration(
                        border: Border.all(color: T.ink),
                        borderRadius: BorderRadius.circular(2)),
                    child: Text('Về chat', style: serif(13)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
                sid == null
                    ? 'Bạn chỉ xem được EMR trong thời gian ca mở và 24 giờ sau khi kết thúc. Mọi lần mở đều được ghi nhật ký.'
                    : 'Bạn chỉ xem được EMR khi phiên còn mở. Mọi lần mở đều được ghi nhật ký.',
                style: serif(11, height: 1.5, color: T.n700)),
          ],
        ),
      );
  }
}

/// 21 · Thuốc đang dùng — current meds + interaction summary.
class P21CurrentMeds extends StatelessWidget {
  /// Thay được trong test; mặc định gọi BE (`ConsultationApi.emr`).
  final EmrLoader loadEmr;
  const P21CurrentMeds({super.key, this.loadEmr = _defaultEmr});

  Widget _med(String name, Widget badge, String regimen,
          {String? note, Color noteColor = T.n700, bool isNew = false, bool first = false}) =>
      Container(
        padding: const EdgeInsets.symmetric(vertical: 13),
        decoration: BoxDecoration(
          border: Border(
            top: first ? const BorderSide(color: T.ink) : BorderSide.none,
            bottom: const BorderSide(color: T.n300),
          ),
        ),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(width: 4, color: isNew ? T.red : T.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                            child: Text(name,
                                style: serif(15.5, weight: FontWeight.w600))),
                        const SizedBox(width: 8),
                        badge,
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(regimen, style: serif(12.5, color: T.n700)),
                    if (note != null) ...[
                      const SizedBox(height: 4),
                      Text(note, style: serif(12, color: noteColor, height: 1.4)),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      );

  Widget _sample() => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _med('Amlodipin 5 mg', const Pill.alert('Mới thêm'),
                '1 viên · sáng sau ăn · từ 03.08',
                note: 'Theo dõi hạ huyết áp thế đứng — bệnh nhân 68 tuổi.',
                noteColor: T.redDeepest,
                isNew: true,
                first: true),
            _med('Metformin 850 mg',
                Text('Tuân thủ 74%', style: serif(11, color: T.n700)),
                '2 viên · sáng & tối sau ăn · từ 2016',
                note: 'eGFR 62 — vẫn dùng được, không cần giảm liều.'),
            _med('Aspirin 81 mg',
                Text('Tuân thủ 95%', style: serif(11, color: T.n700)),
                '1 viên · sáng sau ăn · từ 2021',
                note:
                    'Hồ sơ ghi dị ứng Aspirin mức trung bình — cần xác nhận lại với bệnh nhân.',
                noteColor: T.redDeepest),
            _med('Atorvastatin 20 mg',
                Text('Tuân thủ 88%', style: serif(11, color: T.n700)),
                '1 viên · tối · từ 2022'),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(13),
              decoration:
                  BoxDecoration(color: T.tint, border: Border.all(color: T.primary)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  microLabel('Kiểm tra tương tác · 6 cặp',
                      color: T.deep, size: 10, track: 0.16),
                  const SizedBox(height: 9),
                  _pair('Amlodipin × Metformin', 'Cần theo dõi', bold: true),
                  const SizedBox(height: 6),
                  _pair('Aspirin × Atorvastatin', 'Không đáng kể'),
                  const SizedBox(height: 6),
                  _pair('4 cặp còn lại', 'Không đáng kể'),
                ],
              ),
            ),
          ],
        );

  Widget _real(Map<String, dynamic> emr) {
    final meds = [
      for (final m in (emr['medications'] is List ? emr['medications'] as List : const []))
        if (m is Map) m.cast<String, dynamic>(),
    ];
    if (meds.isEmpty) return Padding(padding: const EdgeInsets.only(top: 6), child: _empty());
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (var i = 0; i < meds.length; i++)
        () {
          final m = meds[i];
          final times = [for (final t in (m['times'] is List ? m['times'] as List : const [])) '$t'];
          final regimen = [
            _str(m['dosage']),
            if (times.isNotEmpty) times.join(', '),
          ].whereType<String>().join(' · ');
          return _med(_str(m['name']) ?? 'Thuốc', const SizedBox.shrink(), regimen.isEmpty ? _noData : regimen,
              note: _str(m['instructions']), first: i == 0);
        }(),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final arg = ModalRoute.of(context)?.settings.arguments;
    final sid = arg is String ? arg : null;
    return PScreen(

        top: PharmTopBar(
          kicker: 'Current meds · UC-PHAR-06',
          title: 'Thuốc đang dùng',
          back: true,
          onBack: () => back(context),
          trailing: sid == null ? '4 thuốc' : null,
        ),
        body: sid == null ? _sample() : _EmrGate(sessionId: sid, load: loadEmr, builder: _real),
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Btn('Viết lời khuyên',
                      pad: 13, size: 13, onTap: () => go(context, 'p25')),
                ),
                const SizedBox(width: 9),
                GestureDetector(
                  onTap: () => go(context, 'p23'),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
                    decoration: BoxDecoration(
                        border: Border.all(color: T.ink),
                        borderRadius: BorderRadius.circular(2)),
                    child: Text('Tra dược thư', style: serif(13)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 9),
            Text(
                'Danh sách do bệnh nhân và OCR đơn thuốc tạo ra — không phải hồ sơ kê đơn chính thức của bệnh viện.',
                style: serif(11, height: 1.5, color: T.n700)),
          ],
        ),
    );
  }

  static Widget _pair(String k, String v, {bool bold = false}) => Row(
        children: [
          Expanded(child: Text(k, style: serif(13, color: T.deep))),
          Text(v,
              style: serif(13,
                  weight: bold ? FontWeight.w600 : FontWeight.w400, color: T.deep)),
        ],
      );
}

/// 22 · Gọi video — voice/video consultation (UC 70). The connected duration
/// shown here is what BR-76 turns into payable whole minutes.
class P22VideoCall extends StatelessWidget {
  const P22VideoCall({super.key});

  Widget _ctl(dynamic icon, {VoidCallback? onTap, bool end = false}) =>
      GestureDetector(
        onTap: onTap,
        child: Container(
          width: 52,
          height: 52,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: end ? T.red : const Color(0x29F3F2F2),
            shape: BoxShape.circle,
            border: end ? null : Border.all(color: T.onInk30),
          ),
          child: PhosphorIcon(icon, size: end ? 22 : 20, color: T.onInk),
        ),
      );

  Widget _overlay(Widget child, {EdgeInsets? pad}) => Container(
        color: const Color(0xA8141312),
        padding: pad ?? const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: child,
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: T.videoInk,
        body: Stack(
          children: [
            Positioned.fill(
              child: Container(
                color: T.n800,
                alignment: Alignment.center,
                child: microLabel('Video bệnh nhân',
                    color: const Color(0x80F3F2F2), size: 11, track: 0.18),
              ),
            ),
            SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            _overlay(Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                    width: 7,
                                    height: 7,
                                    decoration: const BoxDecoration(
                                        color: T.red, shape: BoxShape.circle)),
                                const SizedBox(width: 6),
                                microLabel('Đang ghi hình',
                                    color: T.onInk, size: 11, track: 0.1),
                              ],
                            )),
                            const SizedBox(width: 9),
                            _overlay(Text('06:24',
                                style: serif(11,
                                    weight: FontWeight.w600,
                                    spacing: 1.1,
                                    color: T.onInk,
                                    tabular: true))),
                          ],
                        ),
                        const SizedBox(height: 7),
                        // BR-76: only whole connected minutes are payable.
                        Align(
                          alignment: Alignment.centerLeft,
                          child: _overlay(Text('6 phút trọn vẹn · 3.000 đ',
                              style: serif(11,
                                  weight: FontWeight.w600,
                                  color: T.accent,
                                  tabular: true))),
                        ),
                        const SizedBox(height: 10),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 250),
                          child: _overlay(
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                microLabel('Phiên #2846 · UC 70',
                                    color: T.accent, size: 10, track: 0.14),
                                const SizedBox(height: 3),
                                Text('Nguyễn Thị Lan · 68',
                                    style: serif(15,
                                        weight: FontWeight.w600, color: T.onInk)),
                                const SizedBox(height: 2),
                                Text('Dị ứng: Penicillin, Aspirin, tôm cua',
                                    style: serif(11.5, color: const Color(0xBFF3F2F2))),
                              ],
                            ),
                            pad: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Align(
                          alignment: Alignment.centerRight,
                          child: Container(
                            width: 104,
                            height: 150,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: T.deep,
                              border: Border.all(color: const Color(0x59F3F2F2)),
                            ),
                            child: Text('Camera\ncủa bạn',
                                textAlign: TextAlign.center,
                                style: serif(10,
                                    height: 1.4,
                                    spacing: 1.4,
                                    color: T.onInk60)),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
                    child: Column(
                      children: [
                        _overlay(
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const PhosphorIcon(PhosphorIconsDuotone.warning,
                                  size: 17, color: T.reminder),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Text(
                                    'Nhắc: xác nhận lại mức dị ứng Aspirin trước khi kết luận về thuốc chống kết tập tiểu cầu.',
                                    style: serif(12,
                                        height: 1.45,
                                        color: const Color(0xE6F3F2F2))),
                              ),
                            ],
                          ),
                          pad: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            _ctl(PhosphorIconsDuotone.microphone),
                            _ctl(PhosphorIconsDuotone.videoCamera),
                            _ctl(PhosphorIconsDuotone.notePencil,
                                onTap: () => go(context, 'p24')),
                            _ctl(PhosphorIconsDuotone.firstAidKit,
                                onTap: () {
                                  final arg = ModalRoute.of(context)?.settings.arguments;
                                  go(context, 'p20', arg is String ? arg : null);
                                }),
                            _ctl(PhosphorIconsDuotone.phoneX,
                                end: true, onTap: () => go(context, 'p26')),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
}

/// Ca đang tư vấn của dược sĩ — đầu tab Hàng đợi (p17). Mở lại app vẫn vào lại được phiên ACTIVE
/// (DFOI-29 AC5). Không có Supabase (prototype, test dựng màn) thì không hiện gì.
class ActiveConsultations extends StatefulWidget {
  /// Hiện khi không có ca nào; null thì không hiện gì.
  final String? emptyText;
  const ActiveConsultations({super.key, this.emptyText});
  @override
  State<ActiveConsultations> createState() => _ActiveConsultationsState();
}

class _ActiveConsultationsState extends State<ActiveConsultations> {
  final _api = ConsultationApi();
  List<ConsultSession> _sessions = const [];
  String? _error;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (!Backend.ready) return;
    _load();
    // Ca vừa nhận ở p15 hoặc vừa kết thúc ở phía bệnh nhân hiện ra mà không cần mở lại tab.
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final s = await _api.mine('ACTIVE');
      if (mounted) {
        setState(() {
          _sessions = s;
          _error = null;
        });
      }
    } on ConsultationException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _open(ConsultSession s) async {
    // p19 của phiên này đang mở (dưới màn khác) thì lộ lại, không đẩy bản thứ hai.
    await openPharmacistWorkspace(Navigator.of(context), s.id, routes: pharmacistWorkspaceRoutes);
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return GestureDetector(
        onTap: _load,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Text('Chưa tải được ca đang tư vấn · chạm để thử lại', style: serif(12.5, color: T.red)),
        ),
      );
    }
    if (_sessions.isEmpty) {
      final empty = widget.emptyText;
      return empty == null || !Backend.ready
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Text(empty, style: serif(12.5, color: T.n700)),
            );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          microLabel('Đang tư vấn · ${_sessions.length}', color: T.primary, size: 10, track: 0.14),
          const SizedBox(height: 6),
          for (final s in _sessions)
            GestureDetector(
              onTap: () => _open(s),
              behavior: HitTestBehavior.opaque,
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 11),
                decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300))),
                child: Row(children: [
                  Avatar(_initials(s.patientName), size: 34, fill: T.primary, border: null, text: T.onInk),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(s.patientName, style: serif(14.5, weight: FontWeight.w600)),
                      Text(s.topic, style: serif(12, color: T.n700)),
                    ]),
                  ),
                  const PhosphorIcon(PhosphorIconsDuotone.chatCircleText, size: 18, color: T.primary),
                ]),
              ),
            ),
        ],
      ),
    );
  }
}
