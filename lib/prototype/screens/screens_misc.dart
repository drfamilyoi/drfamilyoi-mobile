// Groups I–L — Dược thư, Ví, Báo cáo, Hỗ trợ & Cài đặt (36–39, 41–44).
// Screen 40 (Chỉ số theo dõi / Vitals) removed per requirement.
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../design.dart';
import '../../features/notifications/inbox_view.dart';
import '../../features/notifications/preferences.dart';
import '../../features/auth/push_notification_service.dart' show openPushData;
export '../../screens/drug_dictionary/user_drug_screens.dart';
export '../../features/subscription/subscription_screens.dart' show S38, S39;
export '../../features/consultation/complaint_screen.dart' show S42;
import '../../mode_switch.dart' show confirmSignOutEverywhere;
import '../../features/ai/assistive_touch.dart' show assistiveTouch, setAssistiveTouch;
import '../../features/rx/medication_tasks.dart' show MedicationTasks, SnoozeSettings, doseLateAfter;
import '../../features/settings/text_size.dart';

// 44 · Cài đặt (Settings). Tab: Tôi. (No vitals entry per requirement.)
class S44 extends StatefulWidget {
  const S44({super.key});
  @override
  State<S44> createState() => _S44State();
}

class _S44State extends State<S44> with NotificationPrefsState<S44> {
  @override
  void prefsToast(String message, {bool error = false}) => toast(message, error: error);

  @override
  Widget build(BuildContext context) {
    return Screen(
      tab: 's07',
      masthead: Masthead(kicker: '', title: 'Cài đặt', back: true, onBack: () => go(context, 's07')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionLabel('Thông báo tuỳ chọn'),
          const ToggleRow(title: 'Báo thức uống thuốc', rationale: 'Chạy cả khi không có mạng.', value: true),
          const _LockScreenAlarmRows(),
          HairlineRow(title: 'Nhắc lại khi báo thức reo', subtitle: 'Khoảng cách và số lần nhắc lại', chevron: true, onTap: () => go(context, 's56')),
          const ToggleRow(title: 'Cảnh báo bỏ liều cho chủ nhóm', rationale: 'Báo nếu thành viên bỏ liều sau 30 phút.', value: true),
          ToggleRow(title: 'Nhắc uống thuốc từ máy chủ', rationale: 'Gồm cả "Đã uống" của người thân. Báo thức trên máy vẫn reo khi tắt mục này.',
              value: prefs.medicationReminders, onChanged: (v) => setPrefs(prefs.copyWith(medicationReminders: v))),
          ToggleRow(title: 'Tin nhắn tư vấn không bắt buộc', rationale: 'Nhắc đọc tin nhắn dược sĩ chưa xem.',
              value: prefs.consultationMessages, onChanged: (v) => setPrefs(prefs.copyWith(consultationMessages: v))),
          ToggleRow(title: 'Khuyến mãi', value: prefs.promotions,
              onChanged: (v) => setPrefs(prefs.copyWith(promotions: v))),
          const SectionLabel('Thông báo bắt buộc'),
          const ToggleRow(title: 'Thông báo hệ thống', rationale: 'Thông báo quan trọng từ DrFamilyOi, không thể tắt.',
              value: true, locked: true),
          const InkRule(bottom: 12),
          Panel(
            bg: T.greenTint,
            border: T.green,
            child: Text('Thông báo bảo mật, trạng thái gói dịch vụ và trạng thái phiên tư vấn luôn được gửi '
                'và không thể tắt.',
                style: serif(12.5, color: T.n800, height: 1.45)),
          ),
          const SectionLabel('Ứng dụng'),
          ValueListenableBuilder<bool>(
            valueListenable: assistiveTouch,
            builder: (context, on, _) => GestureDetector(
              onTap: () => setAssistiveTouch(!on),
              child: ToggleRow(
                title: 'Nút trợ lý nổi',
                rationale: 'Nút kéo thả được như AssistiveTouch, chạm để mở cuộc trò chuyện mới với trợ lý AI.',
                value: on,
              ),
            ),
          ),
          ValueListenableBuilder<TextSize>(
            valueListenable: textSize,
            builder: (context, size, _) => HairlineRow(
              key: const ValueKey('s44-text-size'),
              title: 'Cỡ chữ',
              trailing: Text(size.label, style: serif(13, color: T.n600)),
              chevron: true,
              onTap: () => _pickTextSize(context),
            ),
          ),
          HairlineRow(title: 'Khiếu nại', chevron: true, onTap: () => go(context, 's42')),
          HairlineRow(title: 'Quyền ứng dụng', chevron: true, onTap: () => go(context, 's06')),
          const SectionLabel('Tài khoản'),
          HairlineRow(title: 'Gói dịch vụ', chevron: true, onTap: () => go(context, 's39')),
          HairlineRow(title: 'Tài khoản & bảo mật', subtitle: 'Mật khẩu, Google, xuất/xoá dữ liệu', chevron: true, onTap: () => go(context, 's53')),
          HairlineRow(title: 'Điều khoản & quyền riêng tư', chevron: true, onTap: () => go(context, 's47')),
          const SizedBox(height: 24),
          // UC-09 · đăng xuất, thu hồi phiên và access token. Chung một hàm
          // với nút đăng xuất bên chế độ dược sĩ — xem mode_switch.dart.
          SecondaryButton('Đăng xuất', border: T.red, text: T.red,
              onTap: () => confirmSignOutEverywhere(context, message: 'Đã đăng xuất.')),
        ],
      ),
    );
  }
}

/// Cỡ chữ: three steps on top of the phone's own font size, with a live preview.
void _pickTextSize(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: T.shell,
      builder: (sheet) => SafeArea(
        child: ValueListenableBuilder<TextSize>(
          valueListenable: textSize,
          builder: (sheet, current, _) => Padding(
            padding: const EdgeInsets.fromLTRB(T.pageH, 0, T.pageH, 16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Cỡ chữ', style: serif(20, weight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text('Áp dụng cho toàn bộ ứng dụng, cộng thêm cỡ chữ của điện thoại.',
                  style: serif(14, color: T.n700, height: 1.4)),
              const SizedBox(height: 12),
              Row(children: [
                for (final (i, s) in TextSize.values.indexed) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: Semantics(
                      button: true,
                      selected: s == current,
                      child: Material(
                        key: ValueKey('text-size-${s.name}'),
                        color: s == current ? T.green : T.n200,
                        shape: const StadiumBorder(),
                        child: InkWell(
                          customBorder: const StadiumBorder(),
                          onTap: () => setTextSize(s),
                          child: SizedBox(
                            height: 48,
                            child: Center(
                              child: Text(s.label,
                                  style: serif(15 * s.factor,
                                      weight: FontWeight.w600, color: s == current ? T.shell : T.ink)),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ]),
              const SizedBox(height: 16),
              Panel(
                bg: T.greenTint,
                child: Text('08:00 · Amlodipin 5 mg — uống 1 viên sau ăn sáng.',
                    style: serif(15, color: T.n800, height: 1.45)),
              ),
            ]),
          ),
        ),
      ),
    );

// Thiếu thì chuông vẫn kêu nhưng màn chuông không hiện trên màn hình khoá (DFOI-314). Android 14+
// cần quyền hiện toàn màn hình; ColorOS (OPPO/OnePlus/realme) cần thêm quyền bật lên khi ở dưới nền
// và "Màn hình khoá" + "Biểu ngữ" trong Thông báo, và khoá app trong Đa nhiệm (không khoá thì xoá app
// khỏi Đa nhiệm là mất hết báo thức). Hai mục đầu đọc được nên chỉ hiện khi đang tắt; hai mục sau
// không API nào đọc được nên luôn hiện trên ColorOS. Xem lại mỗi lần quay về từ Cài đặt.
class _LockScreenAlarmRows extends StatefulWidget {
  const _LockScreenAlarmRows();
  @override
  State<_LockScreenAlarmRows> createState() => _LockScreenAlarmRowsState();
}

class _LockScreenAlarmRowsState extends State<_LockScreenAlarmRows> with WidgetsBindingObserver {
  ({bool fullScreen, bool? popup}) _s = (fullScreen: true, popup: null);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    final s = await MedicationTasks.lockScreenAlarm();
    if (mounted) setState(() => _s = s);
  }

  // [page] null: không có trang cài đặt nào mở được, dòng chỉ để đọc.
  Widget _row(String title, String subtitle, String? page, {bool off = true}) => HairlineRow(
        leading: PhosphorIcon(off ? PhosphorIconsDuotone.warning : PhosphorIconsDuotone.lockSimple,
            size: 20, color: off ? T.red : T.n700),
        title: title,
        subtitle: subtitle,
        trailing: off ? const Tag('Chưa bật', bg: T.redTint, fg: T.red) : null,
        chevron: page != null,
        onTap: page == null ? null : () => MedicationTasks.openAlarmSettings(page),
      );

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (!_s.fullScreen)
        _row('Hiện chuông trên màn hình khoá', 'Đang tắt: chuông vẫn kêu nhưng phải mở khoá mới thấy thuốc. '
            'Bấm để mở Cài đặt, rồi bật "Cho phép thông báo toàn màn hình".', 'full_screen'),
      if (_s.popup == false)
        _row('Cho phép hiện màn chuông', 'Đang tắt: máy giấu màn chuông sau màn hình khoá. Bấm để mở Cài đặt → Quyền → '
            'Quyền truy cập ứng dụng đặc biệt, rồi bật "Hiển thị ứng dụng bật lên trong khi ở dưới nền".', 'popup'),
      if (_s.popup != null)
        _row('Thông báo trên màn hình khoá', 'Trong Thông báo, đánh dấu cả "Màn hình khoá" và "Biểu ngữ". '
            'Máy OPPO không cho app tự kiểm tra mục này.', 'notifications', off: false),
      if (_s.popup != null)
        _row('Khoá DrFamilyOi trong Đa nhiệm', 'Trên OPPO, xoá app khỏi Đa nhiệm là xoá luôn mọi báo thức '
            'tới khi mở lại app. Mở Đa nhiệm, bấm ••• trên thẻ DrFamilyOi rồi chọn "Khóa".', null, off: false),
    ]);
  }
}

// 56 · Nhắc lại khi báo thức reo (Snooze). Một cài đặt chung cho mọi thuốc, như "Snooze" của
// đồng hồ báo thức: bật/tắt, khoảng cách, số lần. Lưu ở native (AlarmPlayer) để màn chuông
// đọc được cả khi app đã tắt.
class S56 extends StatefulWidget {
  const S56({super.key, this.testAlarm});

  /// Chỉ test truyền vào; app gọi [MedicationTasks.scheduleTestAlarm].
  final Future<void> Function()? testAlarm;
  @override
  State<S56> createState() => _S56State();
}

class _S56State extends State<S56> {
  static const _intervals = [5, 10, 15, 30];
  static const _repeats = [3, 5, 0];
  SnoozeSettings _s = const SnoozeSettings();

  @override
  void initState() {
    super.initState();
    MedicationTasks.snoozeSettings().then((s) {
      if (mounted) setState(() => _s = s);
    });
  }

  void _save(SnoozeSettings s) {
    setState(() => _s = s);
    MedicationTasks.setSnoozeSettings(s);
  }

  SnoozeSettings _with({bool? enabled, int? minutes, int? repeat}) =>
      SnoozeSettings(enabled: enabled ?? _s.enabled, minutes: minutes ?? _s.minutes, repeat: repeat ?? _s.repeat);

  Future<void> _custom() async {
    final ctrl = TextEditingController(text: '${_s.minutes}');
    final minutes = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Nhắc lại sau bao nhiêu phút?', style: serif(16, weight: FontWeight.w600)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(suffixText: 'phút', helperText: 'Từ 1 đến 60 phút'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Huỷ')),
          TextButton(
            onPressed: () {
              final m = int.tryParse(ctrl.text.trim());
              if (m != null && m >= 1 && m <= 60) Navigator.pop(ctx, m);
            },
            child: const Text('Lưu'),
          ),
        ],
      ),
    );
    if (minutes != null) _save(_with(minutes: minutes));
  }

  Widget _radio(String label, bool selected, VoidCallback onTap) => Opacity(
        opacity: _s.enabled ? 1 : 0.45,
        child: InkWell(
          onTap: _s.enabled ? onTap : null,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 14),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300, width: 1))),
            child: Row(children: [
              PhosphorIcon(selected ? PhosphorIconsFill.radioButton : PhosphorIconsRegular.circle,
                  size: 22, color: selected ? T.green : T.n500),
              const SizedBox(width: 14),
              Expanded(child: Text(label, style: serif(15))),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final custom = !_intervals.contains(_s.minutes);
    final last = _s.lastRingAfterMinutes;
    final late = doseLateAfter.inMinutes;
    return Screen(
      tab: 's07',
      masthead: Masthead(kicker: 'BÁO THỨC · UC-38', title: 'Nhắc lại', back: true, onBack: () => back(context)),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: () => _save(_with(enabled: !_s.enabled)),
            child: ToggleRow(
              title: _s.enabled ? 'Bật' : 'Tắt',
              rationale: _s.enabled ? 'Màn báo thức có nút "${_s.label}".' : 'Màn báo thức không có nút nhắc lại.',
              value: _s.enabled,
            ),
          ),
          const SectionLabel('KHOẢNG CÁCH'),
          for (final m in _intervals) _radio('$m phút', _s.minutes == m, () => _save(_with(minutes: m))),
          _radio(custom ? 'Tuỳ chỉnh · ${_s.minutes} phút' : 'Tuỳ chỉnh', custom, _custom),
          const SectionLabel('SỐ LẦN'),
          for (final r in _repeats)
            _radio(r == 0 ? 'Không giới hạn' : '$r lần', _s.repeat == r, () => _save(_with(repeat: r))),
          const SizedBox(height: 20),
          // Job missed-doses (DFOI-294) tính từ giờ hẹn, không từ lần nhắc lại cuối.
          Panel(
            bg: last == null || last >= late ? T.ground : T.greenTint,
            border: last == null || last >= late ? T.amber : T.green,
            child: Text(
              'Nhắc lại không dời giờ báo người nhà: $late phút sau giờ hẹn mà bạn chưa đánh dấu uống thì '
              'chủ nhóm gia đình được báo bỏ liều. Uống muộn hơn vẫn ghi được, tính là uống trễ.'
              '${last == null || last >= late ? '\n\nVới cài đặt này, chuông còn nhắc sau mốc $late phút đó.' : ''}',
              style: serif(12.5, color: T.n800, height: 1.45),
            ),
          ),
          // DFOI-320: chuyển từ S18; hẹn chuông native thật, không phải S25 với thuốc giả.
          const SectionLabel('THỬ CHUÔNG'),
          HairlineRow(
            title: 'Thử chuông báo thức',
            subtitle: 'Reo sau 5 giây. Khoá máy để xem màn chuông.',
            chevron: true,
            divider: false,
            onTap: () async {
              await (widget.testAlarm ?? () => MedicationTasks.scheduleTestAlarm('Thuốc mẫu'))();
              toast('Đã hẹn chuông thử sau 5 giây');
            },
          ),
        ],
      ),
    );
  }
}

// 59 · Hộp thư thông báo (DFOI-361). Không dùng Screen: thân hộp thư tự cuộn.
class S59Inbox extends StatelessWidget {
  const S59Inbox({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: T.ground,
        body: SafeArea(child: Column(children: [
          Masthead(kicker: 'THÔNG BÁO · DFOI-361', title: 'Thông báo', back: true,
              onBack: () => Navigator.of(context).maybePop()),
          Expanded(child: NotificationInboxBody.live(open: (i) => openPushData(i.data, fromInbox: true))),
        ])),
      );
}
