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

  Widget _group(String title, List<Widget> rows) => Padding(
        padding: const EdgeInsets.only(bottom: 22),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Semantics(
              header: true,
              child: Text(title, style: serif(14, color: T.n700, weight: FontWeight.w600)),
            ),
          ),
          Material(
            color: T.shell,
            borderRadius: BorderRadius.circular(T.cardRadius),
            clipBehavior: Clip.antiAlias,
            child: Column(children: [
              for (final (index, row) in rows.indexed) ...[
                if (index > 0) const Divider(height: 1, indent: 16, endIndent: 16, color: T.n200),
                row,
              ],
            ]),
          ),
        ]),
      );

  Widget _link(
    IconData icon,
    String title,
    VoidCallback onTap, {
    String? subtitle,
    String? value,
  }) =>
      ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        minLeadingWidth: 22,
        leading: Icon(icon, size: 22, color: T.ink),
        title: Text(title, style: serif(16, weight: FontWeight.w600)),
        subtitle: subtitle == null ? null : Text(subtitle, style: serif(14, color: T.n700, height: 1.4)),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          if (value != null) ...[
            Text(value, style: serif(13, color: T.n700)),
            const SizedBox(width: 8),
          ],
          const Icon(PhosphorIconsRegular.caretRight, size: 16, color: T.n700),
        ]),
        onTap: onTap,
      );

  Widget _switch(String title, bool value, ValueChanged<bool> onChanged, {String? subtitle}) =>
      SwitchListTile.adaptive(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        title: Text(title, style: serif(16, weight: FontWeight.w600)),
        subtitle: subtitle == null ? null : Text(subtitle, style: serif(14, color: T.n700, height: 1.4)),
        activeThumbColor: T.shell,
        activeTrackColor: T.green,
        value: value,
        onChanged: onChanged,
      );

  @override
  Widget build(BuildContext context) {
    return Screen(
      bottomSafeArea: true,
      padding: const EdgeInsets.fromLTRB(T.pageH, 20, T.pageH, 20),
      masthead: ColoredBox(
        color: T.shell,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            child: Row(children: [
              IconButton(
                tooltip: 'Quay lại',
                icon: const Icon(PhosphorIconsRegular.caretLeft, size: 22, color: T.ink),
                onPressed: () => Navigator.of(context).canPop() ? back(context) : goRoot(context, 's07'),
              ),
              const SizedBox(width: 4),
              Expanded(child: Text('Cài đặt', style: serif(18, weight: FontWeight.w600))),
              const ClinicalIllustration(ClinicalArt.family, size: 38),
              const SizedBox(width: 8),
            ]),
          ),
          const Divider(height: 1, color: T.n200),
        ]),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _group('Tài khoản', [
            _link(PhosphorIconsRegular.shieldCheck, 'Tài khoản & bảo mật', () => go(context, 's53')),
            _link(PhosphorIconsRegular.creditCard, 'Gói dịch vụ', () => go(context, 's39')),
          ]),
          _group('Nhắc thuốc & thông báo', [
            _link(
              PhosphorIconsRegular.alarm,
              'Nhắc lại báo thức',
              () => go(context, 's56'),
              subtitle: 'Khoảng cách và số lần nhắc lại.',
            ),
            _switch(
              'Nhắc thuốc từ máy chủ',
              prefs.medicationReminders,
              (value) => setPrefs(prefs.copyWith(medicationReminders: value)),
              subtitle: 'Gồm báo đã uống của người thân. Báo thức trên máy vẫn hoạt động.',
            ),
            _switch(
              'Tin nhắn tư vấn',
              prefs.consultationMessages,
              (value) => setPrefs(prefs.copyWith(consultationMessages: value)),
              subtitle: 'Nhắc khi còn tin nhắn dược sĩ chưa đọc.',
            ),
            _switch('Khuyến mãi', prefs.promotions, (value) => setPrefs(prefs.copyWith(promotions: value))),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
              title: Text('Thông báo hệ thống', style: serif(16, weight: FontWeight.w600)),
              subtitle: Text('Luôn bật cho bảo mật, gói dịch vụ và trạng thái tư vấn.',
                  style: serif(14, color: T.n700, height: 1.4)),
              trailing: const Icon(PhosphorIconsRegular.lockSimple, size: 18, color: T.n700),
            ),
          ]),
          const _LockScreenAlarmRows(),
          _group('Ứng dụng', [
            ValueListenableBuilder<TextSize>(
              valueListenable: textSize,
              builder: (_, size, _) => KeyedSubtree(
                key: const ValueKey('s44-text-size'),
                child: _link(PhosphorIconsRegular.textAa, 'Cỡ chữ', () => _pickTextSize(context), value: size.label),
              ),
            ),
            ValueListenableBuilder<bool>(
              valueListenable: assistiveTouch,
              builder: (_, on, _) => _switch(
                'Nút trợ lý nổi',
                on,
                (value) => setAssistiveTouch(value),
                subtitle: 'Mở nhanh cuộc trò chuyện với trợ lý.',
              ),
            ),
            _link(PhosphorIconsRegular.slidersHorizontal, 'Quyền ứng dụng', () => go(context, 's06')),
          ]),
          _group('Hỗ trợ & điều khoản', [
            _link(PhosphorIconsRegular.chatCircleText, 'Khiếu nại', () => go(context, 's42')),
            _link(PhosphorIconsRegular.fileText, 'Điều khoản & quyền riêng tư', () => go(context, 's47')),
          ]),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              style: TextButton.styleFrom(foregroundColor: T.ink, minimumSize: const Size(48, 48)),
              onPressed: () => confirmSignOutEverywhere(context, message: 'Đã đăng xuất.'),
              child: Text('Đăng xuất', style: serif(T.bodySize, color: T.ink, weight: FontWeight.w600)),
            ),
          ),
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
                child: Text('08:00\nAmlodipin 5 mg\nUống 1 viên sau ăn sáng.',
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
    if (_s.fullScreen && _s.popup == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: ShellCard(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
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
        ]),
      ),
    );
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
    final form = GlobalKey<FormState>();
    var input = '${_s.minutes}';
    final minutes = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Khoảng cách nhắc lại'),
        content: Form(
          key: form,
          child: TextFormField(
            initialValue: input,
            autofocus: true,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Số phút', helperText: 'Từ 1 đến 60 phút'),
            onChanged: (value) => input = value,
            validator: (value) {
              final minutes = int.tryParse(value?.trim() ?? '');
              return minutes == null || minutes < 1 || minutes > 60 ? 'Nhập từ 1 đến 60 phút.' : null;
            },
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Huỷ')),
          FilledButton(
            onPressed: () {
              if (form.currentState?.validate() == true) Navigator.pop(ctx, int.parse(input.trim()));
            },
            child: const Text('Lưu'),
          ),
        ],
      ),
    );
    if (minutes != null && mounted) _save(_with(minutes: minutes));
  }

  Widget _radio(String label, bool selected, VoidCallback onTap, {String? detail}) => ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(selected ? PhosphorIconsFill.radioButton : PhosphorIconsRegular.circle,
            size: 22, color: selected ? T.green : T.n500),
        title: Text(label, style: serif(15)),
        subtitle: detail == null ? null : Text(detail),
        selected: selected,
        enabled: _s.enabled,
        onTap: _s.enabled ? onTap : null,
      );

  @override
  Widget build(BuildContext context) {
    final custom = !_intervals.contains(_s.minutes);
    final last = _s.lastRingAfterMinutes;
    final late = doseLateAfter.inMinutes;
    return Screen(
      masthead: const Masthead(kicker: '', title: 'Nhắc lại', back: true),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ShellCard(
            child: SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              secondary: const ClinicalGlyph(PhosphorIconsRegular.alarm),
              title: Text('Nhắc lại báo thức', style: serif(16, weight: FontWeight.w700)),
              subtitle: Text(_s.enabled ? 'Có nút "${_s.label}" khi chuông reo.' : 'Tắt nút nhắc lại khi chuông reo.'),
              value: _s.enabled,
              onChanged: (on) => _save(_with(enabled: on)),
            ),
          ),
          const SectionLabel('KHOẢNG CÁCH'),
          ShellCard(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Column(children: [
              for (final m in _intervals) _radio('$m phút', _s.minutes == m, () => _save(_with(minutes: m))),
              _radio('Tuỳ chỉnh', custom, _custom, detail: custom ? '${_s.minutes} phút' : null),
            ]),
          ),
          const SectionLabel('SỐ LẦN'),
          ShellCard(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Column(children: [
              for (final r in _repeats)
                _radio(r == 0 ? 'Không giới hạn' : '$r lần', _s.repeat == r, () => _save(_with(repeat: r))),
            ]),
          ),
          const SizedBox(height: 16),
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
        body: ClinicalBackdrop(child: SafeArea(child: Column(children: [
          Masthead(kicker: 'THÔNG BÁO · DFOI-361', title: 'Thông báo', back: true,
              onBack: () => Navigator.of(context).maybePop()),
          Expanded(child: NotificationInboxBody.live(open: (i) => openPushData(i.data, fromInbox: true))),
        ]))),
      );
}
