import '../features/consultation/consultation_attention.dart';
import '../features/consultation/consultation_runtime.dart' show consultationAttention;
// An Dược Dược sĩ — Broadsheet design system, pharmacist edition.
// Same tokens/type as the patient app; the load-bearing difference is the ink
// chrome (#201e1d bars, inverted text) and the deep-cyan primary #0e4c5c.
// ponytail: one file for the whole DS; split when a second app needs it.
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'tab_shell.dart';
import '../widgets/page_refresh_gesture.dart';

/// Design tokens from the handoff's Broadsheet system (pharmacist palette).
class T {
  T._();
  // Chrome & page
  static const ink = Color(0xFF201E1D); // top bar, tab bar, --color-text
  static const ground = Color(0xFFF3F2F2); // --color-bg
  static const surface = Color(0xFFEAE9E9);
  static const videoInk = Color(0xFF141312); // call screen
  // Brand
  static const primary = Color(0xFF0E4C5C);
  static const primaryHover = Color(0xFF166B80);
  static const deep = Color(0xFF0A3844); // offer bg, text on tint
  static const accent = Color(0xFF7FC4D8); // on dark
  static const accentHover = Color(0xFFA9D9E6);
  static const tint = Color(0xFFE6EEF0);
  static const tint2 = Color(0xFFCFE0E5);
  // Alert
  static const red = Color(0xFFC01813);
  static const redDeep = Color(0xFF9C110D);
  static const redDeepest = Color(0xFF740D0A);
  static const redTint = Color(0xFFFDEEED);
  static const reminder = Color(0xFFE2756F); // warning icon on dark video
  // Duty status (BR-59): On Duty green, Off Duty red.
  static const green = Color(0xFF1E7A4B);
  static const greenDeep = Color(0xFF145733);
  static const greenTint = Color(0xFFE7F2EB);
  // Neutral ramp
  static const n100 = Color(0xFFF8F4F4);
  static const n200 = Color(0xFFEAE7E7);
  static const n300 = Color(0xFFD7D3D3); // hairline, grid gutter
  static const n400 = Color(0xFFBAB6B6); // resting field underline
  static const n500 = Color(0xFF9B9797);
  static const n600 = Color(0xFF7D7979);
  static const n700 = Color(0xFF605D5D); // labels, secondary copy
  static const n800 = Color(0xFF444141);
  static const n900 = Color(0xFF2D2B2B);
  // Inverted text steps on ink (rgba(243,242,242,x))
  static const onInk = Color(0xFFF3F2F2);
  static const onInk82 = Color(0xD1F3F2F2);
  static const onInk78 = Color(0xC7F3F2F2);
  static const onInk70 = Color(0xB3F3F2F2);
  static const onInk60 = Color(0x99F3F2F2);
  static const onInk45 = Color(0x73F3F2F2);
  static const onInk30 = Color(0x4DF3F2F2);
  static const onInk22 = Color(0x38F3F2F2);
  static const onInk14 = Color(0x24F3F2F2);
  static const scrim = Color(0x8C201E1D); // rgba(32,30,29,.55)

  static const pageH = 20.0; // page horizontal padding
}

/// Source Serif 4 — the app uses this serif everywhere, no sans.
TextStyle serif(
  double size, {
  FontWeight weight = FontWeight.w400,
  double? height,
  double? spacing,
  Color color = T.ink,
  bool italic = false,
  TextDecoration? decoration,
  bool tabular = false,
}) =>
    GoogleFonts.sourceSerif4(
      fontSize: size,
      fontWeight: weight,
      height: height,
      letterSpacing: spacing,
      color: color,
      fontStyle: italic ? FontStyle.italic : FontStyle.normal,
      decoration: decoration,
      decorationColor: color,
      fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
    );

/// Uppercase letterspaced micro-label (kickers, section headers, pills).
Widget microLabel(String text,
        {Color color = T.n700, double size = 9.5, double track = 0.18}) =>
    Text(text.toUpperCase(),
        style: serif(size,
            weight: FontWeight.w600, color: color, spacing: size * track));

// ---------------------------------------------------------------------------
// Chrome.

/// Chừa chỗ cho thanh trạng thái thật của máy, tô bằng màu của khung bọc
/// ngoài. `dark` = nền tối, nên icon hệ thống chuyển sang màu sáng.
class StatusBar extends StatelessWidget {
  final bool dark;
  const StatusBar({super.key, this.dark = true});
  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
        child: SizedBox(height: MediaQuery.paddingOf(context).top),
      );
}

/// The ink top bar: status row → 23px title → 3px cyan rule. [kicker] is kept for code lookup only (not drawn).
class PharmTopBar extends StatelessWidget {
  final String kicker;
  final String title;
  final bool back;
  final VoidCallback? onBack;
  final String? trailing;
  const PharmTopBar({
    super.key,
    required this.kicker,
    required this.title,
    this.back = false,
    this.onBack,
    this.trailing,
  });
  @override
  Widget build(BuildContext context) => Container(
        color: T.ink,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const StatusBar(),
            Padding(
              padding: const EdgeInsets.fromLTRB(T.pageH, 9, T.pageH, 13),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (back) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 2, right: 10),
                      child: GestureDetector(
                        onTap: onBack ?? () => Navigator.of(context).maybePop(),
                        // Huy 12/11: chỉ mũi tên, không khung vuông.
                        behavior: HitTestBehavior.opaque,
                        child: const SizedBox(
                          width: 28,
                          height: 28,
                          child: Center(
                            child: PhosphorIcon(PhosphorIconsDuotone.arrowLeft,
                                size: 20, color: T.onInk),
                          ),
                        ),
                      ),
                    ),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Huy 12/11: không hiện dòng nhỏ màu xanh trên tiêu đề (mã UC, "EMR", "Consultation note"…) ở
                        // mọi màn dược sĩ. [kicker] giữ lại cho dễ tra màn trong code, không vẽ ra.
                        Text(title,
                            style: serif(23,
                                weight: FontWeight.w600,
                                height: 1.06,
                                spacing: -0.28,
                                color: T.onInk)),
                      ],
                    ),
                  ),
                  if (trailing != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 3, left: 10),
                      child: microLabel(trailing!,
                          color: T.onInk60, size: 10.5, track: 0.1),
                    ),
                ],
              ),
            ),
            Container(height: 3, color: T.primary),
          ],
        ),
      );
}

/// Header of a screen that draws its own ink chrome (11, 12, 19, 29).
/// `rule` is the 3px underline colour.
class InkHeader extends StatelessWidget {
  final Widget child;
  final Color rule;
  const InkHeader({super.key, required this.child, this.rule = T.primary});
  @override
  Widget build(BuildContext context) => Container(
        color: T.ink,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const StatusBar(),
            child,
            Container(height: 3, color: rule),
          ],
        ),
      );
}

/// The five destinations, in tab order.
const kTabs = <(dynamic, String, String)>[
  (PhosphorIconsDuotone.broadcast, 'Ca trực', 'p11'),
  (PhosphorIconsDuotone.queue, 'Hàng đợi', 'p17'),
  (PhosphorIconsDuotone.calendarCheck, 'Lịch hẹn', 'p46'),
  (PhosphorIconsDuotone.coins, 'Thu nhập', 'p29'),
  (PhosphorIconsDuotone.userCircle, 'Tôi', 'p07'),
];

/// Ink bottom tab bar + home indicator. `active` is a route id from [kTabs].
class PharmTabBar extends StatelessWidget {
  final ConsultationAttentionController? attention;
  final String active;
  const PharmTabBar({super.key, required this.active, this.attention});
  @override
  Widget build(BuildContext context) => Container(
        color: T.ink,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(height: 1, color: T.onInk22),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                children: [
                  for (final (icon, label, route) in kTabs)
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: route == active ? null : () => goTab(context, route),
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(0, 9, 0, 6),
                          decoration: BoxDecoration(
                            border: Border(
                              top: BorderSide(
                                  width: 2,
                                  color: route == active
                                      ? T.accent
                                      : Colors.transparent),
                            ),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (route == 'p11' || route == 'p17' || route == 'p46')
                                ConsultationAttentionIcon(controller: attention ?? consultationAttention, pharmacist: true, appointmentOnly: route == 'p46',
                                  child: PhosphorIcon(icon, size: 19, color: route == active ? T.accent : const Color(0x94F3F2F2)))
                              else PhosphorIcon(icon,
                                  size: 19,
                                  color: route == active
                                      ? T.accent
                                      : const Color(0x94F3F2F2)),
                              const SizedBox(height: 4),
                              Text(label.toUpperCase(),
                                  style: serif(10.5,
                                      weight: FontWeight.w600,
                                      spacing: 1.16,
                                      color: route == active
                                          ? T.accent
                                          : const Color(0x94F3F2F2))),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            SizedBox(height: MediaQuery.paddingOf(context).bottom),
          ],
        ),
      );
}

// ---------------------------------------------------------------------------
/// Page scaffold: fixed chrome → scrolling body → pinned footer → bottom chrome.
class PScreen extends StatelessWidget {
  final Future<void> Function()? onRefresh;
  final Widget? top;
  final Widget body;
  final Widget? footer; // the design's `margin-top:auto` block
  final Widget? bottom; // PharmTabBar
  final EdgeInsets padding;
  final Color bg;
  const PScreen({
    super.key,
    this.onRefresh,
    this.top,
    required this.body,
    this.footer,
    this.bottom,
    this.padding = const EdgeInsets.fromLTRB(T.pageH, 16, T.pageH, 16),
    this.bg = T.ground,
  });
  @override
  Widget build(BuildContext context) => onRefresh == null
      ? _screen(context)
      : PageRefreshGesture(
          builder: (refreshKey, scrollController) =>
              _screen(context, refreshKey: refreshKey, scrollController: scrollController),
        );

  Widget _screen(BuildContext context, {
    GlobalKey<RefreshIndicatorState>? refreshKey,
    ScrollController? scrollController,
  }) {
    final screen = Scaffold(
        backgroundColor: bg,
        // `top` vẽ thanh trạng thái của chính nó (StatusBar) để nền tràn lên
        // dưới icon hệ thống; tab bar cũng vậy ở cạnh dưới.
        body: SafeArea(
          top: top == null,
          bottom: bottom == null,
          child: Column(
            children: [
              ?top,
              Expanded(
                child: onRefresh == null
                    ? SingleChildScrollView(padding: padding, child: body)
                    : RefreshIndicator(
                        key: refreshKey,
                        onRefresh: onRefresh!,
                        color: T.primary,
                        backgroundColor: T.ground,
                        semanticsLabel: 'Làm mới trang',
                        triggerMode: RefreshIndicatorTriggerMode.anywhere,
                        child: SizedBox.expand(
                          child: SingleChildScrollView(
                            controller: scrollController,
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: padding,
                            child: body,
                          ),
                        ),
                      ),
              ),
              if (footer != null)
                Padding(
                  padding: EdgeInsets.fromLTRB(
                      padding.left, 0, padding.right, padding.bottom),
                  child: footer!,
                ),
                if (bottom != null &&
                    !(bottom is PharmTabBar &&
                        PharmacistTabScope.maybeOf(context)?.fixedNavigation == true))
                  bottom!,
            ],
          ),
        ),
      );
    // Không có `top` thì cũng không có StatusBar: nền sáng tràn lên, icon phải
    // tối, không thì giữ icon trắng của màn header đen trước đó.
    return top != null
        ? screen
        : AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle.dark, child: screen);
  }
}

// ---------------------------------------------------------------------------
// Buttons. Radius 2px everywhere.

class Btn extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final Color bg;
  final Color fg;
  final Color? border;
  final double pad;
  final double size;
  final bool caps;
  final dynamic icon;

  /// Đang gửi: nút mờ đi, hiện spinner, và không nhận chạm nữa.
  final bool busy;

  /// Chưa đủ điều kiện bấm (thiếu trường bắt buộc, chưa tick chữ ký…).
  final bool enabled;

  const Btn(
    this.label, {
    super.key,
    this.onTap,
    this.bg = T.primary,
    this.fg = T.ground,
    this.border,
    this.pad = 14,
    this.size = 14.5,
    this.caps = false,
    this.icon,
    this.busy = false,
    this.enabled = true,
  });

  /// Outlined ghost: transparent, 1px ink, uppercase 13px.
  const Btn.outline(String label,
      {Key? key,
      VoidCallback? onTap,
      Color color = T.ink,
      double pad = 12,
      double size = 13,
      bool caps = true,
      dynamic icon,
      bool busy = false,
      bool enabled = true})
      : this(label,
            key: key,
            onTap: onTap,
            bg: Colors.transparent,
            fg: color,
            border: color,
            pad: pad,
            size: size,
            caps: caps,
            icon: icon,
            busy: busy,
            enabled: enabled);

  bool get _live => enabled && !busy && onTap != null;

  @override
  Widget build(BuildContext context) {
    final on = _live;
    return GestureDetector(
      onTap: on ? onTap : null,
      child: Opacity(
        opacity: on ? 1 : 0.42,
        child: Container(
          width: double.infinity,
          padding: EdgeInsets.symmetric(vertical: pad),
          decoration: BoxDecoration(
            color: bg,
            border: border == null ? null : Border.all(color: border!),
            borderRadius: BorderRadius.circular(2),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (busy) ...[
                SizedBox(
                  width: 15,
                  height: 15,
                  child: CircularProgressIndicator(
                      strokeWidth: 1.8, valueColor: AlwaysStoppedAnimation(fg)),
                ),
                const SizedBox(width: 9),
              ] else if (icon != null) ...[
                PhosphorIcon(icon, size: 18, color: fg),
                const SizedBox(width: 8),
              ],
              // ponytail: Flexible so a long Vietnamese label wraps like the
              // CSS button does instead of overflowing the row.
              Flexible(
                child: Text(caps ? label.toUpperCase() : label,
                    textAlign: TextAlign.center,
                    style: serif(size,
                        weight: FontWeight.w600,
                        color: fg,
                        spacing: caps ? size * 0.05 : size * 0.04)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Underlined text button (Đăng xuất, Rút hết…).
class LinkBtn extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final Color color;
  final double size;
  const LinkBtn(this.label,
      {super.key, this.onTap, this.color = T.primary, this.size = 13});
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Text(label,
            style: serif(size, color: color, decoration: TextDecoration.underline)),
      );
}

// ---------------------------------------------------------------------------
// Rows & sections.

/// Section label over a 1px ink rule (the newspaper section head).
class SectionHead extends StatelessWidget {
  final String label;
  final Widget? trailing;
  final Color color;
  final double top;
  const SectionHead(this.label,
      {super.key, this.trailing, this.color = T.n700, this.top = 0});
  @override
  Widget build(BuildContext context) => Container(
        margin: EdgeInsets.only(top: top),
        padding: const EdgeInsets.only(bottom: 7),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: T.ink)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(child: microLabel(label, color: color)),
            ?trailing,
          ],
        ),
      );
}

/// `space-between` row with a hairline bottom: label left, value right.
class KV extends StatelessWidget {
  final String k;
  final Widget v;
  final double size;
  final FontWeight weight;
  final Color kColor;
  final double pad;
  final BorderSide bottom;
  final VoidCallback? onTap;
  const KV(
    this.k,
    this.v, {
    super.key,
    this.size = 14,
    this.weight = FontWeight.w400,
    this.kColor = T.n700,
    this.pad = 10,
    this.bottom = const BorderSide(color: T.n300),
    this.onTap,
  });

  /// Money total: 2px ink rule, 16px/600.
  static KV total(String k, Widget v) => KV(k, v,
      size: 16,
      weight: FontWeight.w600,
      kColor: T.ink,
      pad: 11,
      bottom: const BorderSide(color: T.ink, width: 2));

  @override
  Widget build(BuildContext context) {
    final row = Container(
      padding: EdgeInsets.symmetric(vertical: pad),
      decoration: BoxDecoration(border: Border(bottom: bottom)),
      child: Row(
        children: [
          Expanded(child: Text(k, style: serif(size, weight: weight, color: kColor))),
          const SizedBox(width: 12),
          v,
        ],
      ),
    );
    return onTap == null
        ? row
        : GestureDetector(onTap: onTap, behavior: HitTestBehavior.opaque, child: row);
  }
}

/// Money / value text, tabular.
/// 1284000 → "1.284.000 đ". Số tiền luôn đến từ dữ liệu, app không tự đặt giá.
String vnd(int amount) {
  final s = amount.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write('.');
    b.write(s[i]);
  }
  return '$b đ';
}

Widget money(String s, {Color color = T.ink, double size = 14, FontWeight w = FontWeight.w400}) =>
    Text(s, style: serif(size, weight: w, color: color, tabular: true));

/// Full-width nav row: label + arrow-right.
class NavRow extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final Color color;
  final Color arrow;
  final dynamic icon;
  const NavRow(this.label,
      {super.key,
      this.onTap,
      this.color = T.ink,
      this.arrow = T.primary,
      this.icon = PhosphorIconsDuotone.arrowRight});
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: T.n300)),
          ),
          child: Row(
            children: [
              Expanded(child: Text(label, style: serif(14.5, color: color))),
              PhosphorIcon(icon, size: 17, color: arrow),
            ],
          ),
        ),
      );
}

/// Timeline / checklist row: icon + title + subtitle (screens 05, 18, 35).
class StepRow extends StatelessWidget {
  final dynamic icon;
  final Color iconColor;
  final String title;
  final String? subtitle;
  final Color titleColor;
  final Color subColor;
  final bool last;
  const StepRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.iconColor = T.primary,
    this.titleColor = T.ink,
    this.subColor = T.n700,
    this.last = false,
  });
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 11),
        decoration: BoxDecoration(
          border: Border(
              bottom: last ? BorderSide.none : const BorderSide(color: T.n300)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PhosphorIcon(icon, size: 19, color: iconColor),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: serif(14, weight: FontWeight.w600, color: titleColor)),
                  if (subtitle != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(subtitle!, style: serif(11.5, color: subColor)),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
}

/// Toggle row: title + rationale + 44 × 24 track.
class ToggleRow extends StatelessWidget {
  final String title;
  final String? rationale;
  final bool value;
  final bool topRule;

  /// BR-54: mandatory categories render locked instead of switchable.
  final bool locked;
  const ToggleRow(this.title,
      {super.key,
      this.rationale,
      required this.value,
      this.topRule = false,
      this.locked = false,
      this.onChanged});

  /// Không có `onChanged` thì hàng chỉ để đọc — đúng hành vi prototype cũ.
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          border: Border(
            top: topRule ? const BorderSide(color: T.n300) : BorderSide.none,
            bottom: topRule ? BorderSide.none : const BorderSide(color: T.n300),
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: serif(14.5, weight: FontWeight.w600)),
                  if (rationale != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(rationale!, style: serif(11.5, color: T.n700)),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            if (locked)
              Row(mainAxisSize: MainAxisSize.min, children: [
                microLabel('Bắt buộc', color: T.n600, size: 9.5, track: 0.12),
                const SizedBox(width: 6),
                const PhosphorIcon(PhosphorIconsDuotone.lockSimple, size: 17, color: T.n500),
              ])
            else
              Toggle(value, onChanged: onChanged),
          ],
        ),
      );
}

class Toggle extends StatelessWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;
  const Toggle(this.value, {super.key, this.onChanged});
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onChanged == null ? null : () => onChanged!(!value),
        child: _track(),
      );

  Widget _track() => Container(
        width: 44,
        height: 24,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: value ? T.primary : T.n300,
          borderRadius: BorderRadius.circular(13),
        ),
        child: Align(
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            width: 20,
            height: 20,
            decoration: const BoxDecoration(
              color: T.ground,
              shape: BoxShape.circle,
            ),
          ),
        ),
      );
}

// ---------------------------------------------------------------------------
// Small parts.

/// Circular avatar with initials.
class Avatar extends StatelessWidget {
  final String initials;
  final double size;
  final Color fill;
  final Color? border;
  final Color text;

  /// `users.avatar_url`. Không có, hoặc tải hỏng, thì vẽ chữ tắt.
  final String? url;
  const Avatar(this.initials,
      {super.key,
      this.size = 40,
      this.fill = T.tint2,
      this.border = T.primary,
      this.text = T.deep,
      this.url});

  @override
  Widget build(BuildContext context) {
    final fallback = initials.trim().isEmpty || initials == '?'
        ? Icon(Icons.person_outline, size: size * .58, color: text)
        : Text(initials, style: serif(size * .32, weight: FontWeight.w600, color: text));
    final image = Uri.tryParse(url?.trim() ?? '');
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: fill,
        shape: BoxShape.circle,
        border: border == null ? null : Border.all(color: border!),
      ),
      child: image == null || image.scheme != 'https' || image.host.isEmpty
          ? fallback
          : Image.network(image.toString(),
              width: size,
              height: size,
              fit: BoxFit.cover,
              frameBuilder: (_, child, frame, sync) => sync || frame != null ? child : fallback,
              errorBuilder: (_, _, _) => fallback),
    );
  }
}

/// Uppercase status pill (Đã tải · Còn thiếu · Tạm giữ…).
class Pill extends StatelessWidget {
  final String text;
  final Color bg;
  final Color fg;
  final double size;
  const Pill(this.text,
      {super.key, this.bg = T.tint, this.fg = T.deep, this.size = 10});
  const Pill.alert(String text, {Key? key})
      : this(text, key: key, bg: T.redTint, fg: T.redDeep);
  const Pill.neutral(String text, {Key? key})
      : this(text, key: key, bg: T.n200, fg: T.n800);
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        color: bg,
        child: microLabel(text, color: fg, size: size, track: 0.1),
      );
}

/// Chip: selected (tint + cyan border), plain (n300 border) or dashed (+ Thêm).
class Chip2 extends StatelessWidget {
  final String text;
  final bool selected;
  final bool dashed;
  final Color? bg;
  final Color? fg;
  final double size;
  const Chip2(this.text,
      {super.key,
      this.selected = false,
      this.dashed = false,
      this.bg,
      this.fg,
      this.size = 12.5,
      this.onTap});
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final border = dashed
        ? T.n400
        : selected
            ? T.primary
            : (bg != null ? Colors.transparent : T.n300);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: bg ?? (selected ? T.tint : Colors.transparent),
          border: Border.all(color: border),
          borderRadius: BorderRadius.circular(2),
        ),
        child: Text(text,
            style: serif(size,
                weight: selected ? FontWeight.w600 : FontWeight.w400,
                color: fg ?? (selected ? T.deep : T.n700))),
      ),
    );
  }
}

/// Wrapping chip set, 7px gap.
Widget chips(List<Widget> items) =>
    Wrap(spacing: 7, runSpacing: 7, children: items);

/// Info / warning panel: tinted block with a leading icon.
class Panel extends StatelessWidget {
  final String text;
  final dynamic icon;
  final Color bg;
  final Color fg;
  final Color iconColor;
  final Widget? child;
  final Border? border;
  const Panel(
    this.text, {
    super.key,
    this.icon = PhosphorIconsDuotone.info,
    this.bg = T.tint,
    this.fg = T.deep,
    Color? iconColor,
    this.child,
    this.border,
  }) : iconColor = iconColor ?? fg;
  const Panel.alert(String text,
      {Key? key, dynamic icon = PhosphorIconsDuotone.warning, Widget? child})
      : this(text,
            key: key,
            icon: icon,
            bg: T.redTint,
            fg: T.redDeepest,
            iconColor: T.red,
            child: child);
  const Panel.neutral(String text,
      {Key? key, dynamic icon = PhosphorIconsDuotone.info, Widget? child})
      : this(text, key: key, bg: T.n200, fg: T.n800, child: child);
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
        decoration: BoxDecoration(color: bg, border: border),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PhosphorIcon(icon, size: 18, color: iconColor),
            const SizedBox(width: 10),
            Expanded(
              child: child ??
                  Text(text, style: serif(12, height: 1.5, color: fg)),
            ),
          ],
        ),
      );
}

/// Body copy.
Widget body(String text,
        {double size = 13.5, Color color = T.n800, double height = 1.55}) =>
    Text(text, style: serif(size, color: color, height: height));

/// Footer note above a 1px hairline.
Widget footnote(String text) => Container(
      padding: const EdgeInsets.only(top: 11),
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: T.n300))),
      child: Text(text, style: serif(11.5, color: T.n700, height: 1.55)),
    );

/// Underlined field: micro-label over a value on a rule.
/// `focused` uses the 1.5px ink underline, otherwise 1px n400.
class Field extends StatefulWidget {
  final String label;
  final String value;
  final bool focused;
  final Widget? suffix;
  final Color valueColor;
  final double size;
  final Color rule;
  final double? height;

  /// Cấp controller là biến trường tĩnh thành ô nhập thật. Không có controller
  /// thì `Field` giữ nguyên hành vi prototype: chỉ hiển thị `value`.
  final TextEditingController? controller;
  final String? hint;
  final ValueChanged<String>? onChanged;
  final bool obscure;
  final TextInputType? keyboardType;
  final int maxLines;
  final bool readOnly;

  /// Thông báo lỗi dưới gạch chân; gạch chân chuyển đỏ khi có lỗi.
  final String? error;
  final String? helper;

  const Field(
    this.label,
    this.value, {
    super.key,
    this.focused = false,
    this.suffix,
    this.valueColor = T.ink,
    this.size = 16.5,
    this.rule = T.n400,
    this.height,
    this.controller,
    this.hint,
    this.onChanged,
    this.obscure = false,
    this.keyboardType,
    this.maxLines = 1,
    this.readOnly = false,
    this.error,
    this.helper,
  });

  /// Ô nhập. `value` trở thành placeholder khi controller còn rỗng.
  const Field.input(
    String label, {
    Key? key,
    required TextEditingController controller,
    String hint = '',
    ValueChanged<String>? onChanged,
    bool obscure = false,
    TextInputType? keyboardType,
    int maxLines = 1,
    bool readOnly = false,
    String? error,
    String? helper,
    Widget? suffix,
    double size = 16.5,
    double? height,
  }) : this(
          label,
          '',
          key: key,
          controller: controller,
          hint: hint,
          onChanged: onChanged,
          obscure: obscure,
          keyboardType: keyboardType,
          maxLines: maxLines,
          readOnly: readOnly,
          error: error,
          helper: helper,
          suffix: suffix,
          size: size,
          height: height,
        );

  @override
  State<Field> createState() => _FieldState();
}

class _FieldState extends State<Field> {
  final _node = FocusNode();
  bool _hidden = true;

  @override
  void initState() {
    super.initState();
    _node.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasError = widget.error != null;
    // Prototype dùng `focused` để vẽ ô đang được chọn; ô nhập thật thì lấy
    // trạng thái từ FocusNode.
    final lit = widget.controller == null ? widget.focused : _node.hasFocus;
    final ruleColor = hasError ? T.red : (lit ? T.ink : widget.rule);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        microLabel(widget.label,
            size: 9.5, track: 0.16, color: hasError ? T.redDeep : T.n700),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.only(bottom: 7),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(color: ruleColor, width: lit || hasError ? 1.5 : 1),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(child: _content()),
              if (widget.obscure && widget.controller != null)
                GestureDetector(
                  onTap: () => setState(() => _hidden = !_hidden),
                  child: PhosphorIcon(
                      _hidden
                          ? PhosphorIconsDuotone.eye
                          : PhosphorIconsDuotone.eyeSlash,
                      size: 17,
                      color: T.n700),
                )
              else
                ?widget.suffix,
            ],
          ),
        ),
        if (hasError)
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Text(widget.error!,
                style: serif(11.5, color: T.redDeep, height: 1.35)),
          )
        else if (widget.helper != null)
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Text(widget.helper!,
                style: serif(11.5, color: T.n700, height: 1.35)),
          ),
      ],
    );
  }

  Widget _content() {
    final style =
        serif(widget.size, color: widget.valueColor, height: widget.height);
    if (widget.controller == null) {
      return Text(widget.value, style: style);
    }
    return TextField(
      controller: widget.controller,
      focusNode: _node,
      onChanged: widget.onChanged,
      obscureText: widget.obscure && _hidden,
      keyboardType: widget.keyboardType,
      maxLines: widget.obscure ? 1 : widget.maxLines,
      readOnly: widget.readOnly,
      style: style,
      cursorColor: T.primary,
      cursorWidth: 1.5,
      decoration: InputDecoration(
        isDense: true,
        border: InputBorder.none,
        contentPadding: EdgeInsets.zero,
        hintText: widget.hint,
        hintStyle: serif(widget.size, color: T.n500, height: widget.height),
      ),
    );
  }
}

/// Grid of cells with 1px n300 gutters showing through (stat strips).
Widget cellGrid(List<Widget> cells, {int cols = 3}) {
  final rows = <Widget>[];
  for (var i = 0; i < cells.length; i += cols) {
    final slice = cells.sublist(i, math.min(i + cols, cells.length));
    final children = <Widget>[];
    for (var j = 0; j < slice.length; j++) {
      if (j > 0) children.add(Container(width: 1, color: T.n300));
      children.add(Expanded(child: Container(color: T.ground, child: slice[j])));
    }
    // pad a short last row so cells keep their width
    for (var j = slice.length; j < cols; j++) {
      children.add(Container(width: 1, color: T.n300));
      children.add(Expanded(child: Container(color: T.ground)));
    }
    if (rows.isNotEmpty) rows.add(Container(height: 1, color: T.n300));
    rows.add(IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: children)));
  }
  return Container(color: T.n300, child: Column(children: rows));
}

/// One cell of [cellGrid]: micro-label over a big value, optional delta line.
Widget statCell(String label, String value,
        {String? unit,
        String? sub,
        Color valueColor = T.ink,
        Color subColor = T.n700,
        double valueSize = 21,
        EdgeInsets pad = const EdgeInsets.symmetric(horizontal: 12, vertical: 11)}) =>
    Padding(
      padding: pad,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          microLabel(label, size: 9, track: 0.13),
          const SizedBox(height: 2),
          unit == null
              ? Text(value,
                  style: serif(valueSize,
                      weight: FontWeight.w600, height: 1.2, color: valueColor, tabular: true))
              : RichText(
                  text: TextSpan(
                    text: value,
                    style: serif(valueSize,
                        weight: FontWeight.w600, height: 1.2, color: valueColor, tabular: true),
                    children: [
                      TextSpan(text: unit, style: serif(valueSize * 0.5, color: T.n700)),
                    ],
                  ),
                ),
          if (sub != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(sub, style: serif(11, color: subColor)),
            ),
        ],
      ),
    );

/// Vertical bar chart (screens 14, 29). Heights are in logical px.
Widget barChart(List<(String, double, Color)> bars,
        {double height = 130, Color? activeLabel}) =>
    SizedBox(
      height: height + 20,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final (label, h, color) in bars) ...[
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(height: h, color: color),
                  const SizedBox(height: 6),
                  Text(label,
                      style: serif(10.5,
                          color: color == T.primary && activeLabel != null
                              ? activeLabel
                              : T.n700,
                          weight: color == T.primary && activeLabel != null
                              ? FontWeight.w600
                              : FontWeight.w400)),
                ],
              ),
            ),
            if (label != bars.last.$1) const SizedBox(width: 9),
          ],
        ],
      ),
    );

/// Three-segment progress bar for the registration wizard.
Widget steps(int done, {int of = 3}) => Row(
      children: [
        for (var i = 0; i < of; i++) ...[
          if (i > 0) const SizedBox(width: 5),
          Expanded(child: Container(height: 3, color: i < done ? T.primary : T.n300)),
        ],
      ],
    );

/// Checkbox + copy (signature / consent rows).
Widget checkRow(String text,
        {bool topRule = false,
        double size = 13,
        bool value = true,
        ValueChanged<bool>? onChanged}) =>
    GestureDetector(
      onTap: onChanged == null ? null : () => onChanged(!value),
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 11),
        decoration: BoxDecoration(
          border:
              Border(top: topRule ? const BorderSide(color: T.n300) : BorderSide.none),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PhosphorIcon(value ? PhosphorIconsDuotone.checkSquare : PhosphorIconsDuotone.square,
                size: 18, color: value ? T.primary : T.n500),
            const SizedBox(width: 9),
            Expanded(child: Text(text, style: serif(size, height: 1.45, color: T.n800))),
          ],
        ),
      ),
    );

/// Six-cell OTP row (screens 34, 38). `active` is the cell awaiting input.
Widget otpRow(List<String> digits, {int active = 0}) => Row(
      children: [
        for (final (i, d) in digits.indexed) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: Container(
              height: 54,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: i == active ? T.tint : null,
                border: Border.all(
                  color: i == active ? T.primary : (d.isEmpty ? T.n300 : T.ink),
                  width: d.isEmpty && i != active ? 1 : 1.5,
                ),
                borderRadius: BorderRadius.circular(2),
              ),
              child: Text(d,
                  style: serif(23, weight: FontWeight.w600, tabular: true)),
            ),
          ),
        ],
      ],
    );

/// Vertical stack with a uniform gap — the designs' `flex column; gap:N`.
Widget gap(double g, List<Widget> children) {
  final out = <Widget>[];
  for (var i = 0; i < children.length; i++) {
    if (i > 0) out.add(SizedBox(height: g));
    out.add(children[i]);
  }
  return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: out);
}

/// Star string for a rating (the prototype sets stars in type).
String stars(int n) => '★' * n + '☆' * (5 - n);

/// On Duty / Off Duty badge (BR-59): green when on duty, red when off.
class DutyBadge extends StatelessWidget {
  final bool onDuty;
  final VoidCallback? onTap;
  const DutyBadge(this.onDuty, {super.key, this.onTap});
  @override
  Widget build(BuildContext context) {
    final dot = Container(
      width: 18,
      height: 18,
      decoration: BoxDecoration(
          color: onDuty ? T.greenDeep : T.redDeepest, shape: BoxShape.circle),
    );
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 5, 5, 5),
        decoration: BoxDecoration(
          color: onDuty ? T.green : T.red,
          borderRadius: BorderRadius.circular(13),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            microLabel(onDuty ? 'Trong ca' : 'Ngoài ca',
                color: T.onInk, size: 10, track: 0.1),
            const SizedBox(width: 7),
            dot,
          ],
        ),
      ),
    );
  }
}

/// Trạng thái trực trên header đen của trang chủ: chấm + chữ, **không bấm
/// được**. Trang chủ chỉ có một điều khiển là nút ở chân màn; badge hình viên
/// thuốc trông như công tắc nên không dùng ở đây. Trong ca thì chấm phát sóng.
class DutyStatus extends StatelessWidget {
  final bool onDuty;
  const DutyStatus(this.onDuty, {super.key});
  @override
  Widget build(BuildContext context) {
    final dot = Container(
      width: 9,
      height: 9,
      decoration: BoxDecoration(
          color: onDuty ? T.green : T.red, shape: BoxShape.circle),
    );
    return Semantics(
      label: onDuty ? 'Đang trong ca' : 'Ngoài ca',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (onDuty) _PulseRing(size: 9, color: T.green, child: dot) else dot,
          const SizedBox(width: 8),
          microLabel(onDuty ? 'Đang trong ca' : 'Ngoài ca',
              color: T.onInk, size: 10, track: 0.19),
        ],
      ),
    );
  }
}

/// Vòng mờ dần khi nở ra quanh [child], lặp mãi. Máy bật "giảm chuyển động"
/// thì đứng yên.
class _PulseRing extends StatefulWidget {
  final Widget child;
  final double size;
  final Color color;
  const _PulseRing({required this.child, required this.size, required this.color});
  @override
  State<_PulseRing> createState() => _PulseRingState();
}

class _PulseRingState extends State<_PulseRing> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          AnimatedBuilder(
            animation: _c,
            builder: (_, _) {
              final t = Curves.easeOutCubic.transform(_c.value);
              return Transform.scale(
                scale: 1 + t * 1.6,
                child: Container(
                  width: widget.size,
                  height: widget.size,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                        color: widget.color.withValues(alpha: 0.8 * (1 - t)), width: 1.5),
                  ),
                ),
              );
            },
          ),
          widget.child,
        ],
      );
}

/// Payout status pill (BR-79): Overdue is always red.
Widget payoutPill(String status) => switch (status) {
      'Đã trả' => const Pill('Đã trả', bg: T.greenTint, fg: T.greenDeep),
      'Quá hạn' => const Pill.alert('Quá hạn'),
      'PENDING_APPROVAL' => const Pill.neutral('Chờ duyệt'),
      _ => const Pill.neutral('Chờ trả'),
    };

// ---------------------------------------------------------------------------
// Navigation helpers.
/// Trả về Future để màn gọi có thể `await` rồi tải lại dữ liệu khi quay về.
Future<void> go(BuildContext context, String route, [Object? args]) =>
    Navigator.of(context).pushNamed(route, arguments: args);

/// Như [go] nhưng thay màn hiện tại: back ở màn mới không lùi về màn cũ. Cho
/// màn đã hết việc, như p38 sau khi mã đã dùng.
void goReplace(BuildContext context, String route) =>
    Navigator.of(context).pushReplacementNamed(route);
void goRoot(BuildContext context, String route) =>
    Navigator.of(context).pushNamedAndRemoveUntil(route, (r) => false);

/// Đối số route của [goTab]: `onGenerateRoute` thấy nó thì dựng route không
/// có chuyển cảnh.
const kTabSwitch = #tabSwitch;

/// Như [goRoot] nhưng không trượt màn: header đen và tab bar vẽ y hệt ở cả hai
/// tab, nên đổi tab trông như chỉ thân màn đổi.
void goTab(BuildContext context, String route) {
  final tabs = PharmacistTabScope.maybeOf(context);
  if (tabs != null && pharmacistTabRoutes.contains(route)) {
    tabs.select(route);
    return;
  }
  Navigator.of(context).pushNamedAndRemoveUntil(route, (r) => false, arguments: kTabSwitch);
}
/// Lùi một màn. Hết màn để lùi thì lối ra là rời hẳn chế độ dược sĩ.
///
/// Chế độ dược sĩ là một MaterialApp lồng, nên `maybePop()` ở đây chỉ nói
/// chuyện với Navigator của chính nó. Ở route đầu tiên — mà `enterPharmacistMode`
/// đặt thẳng vào, và mà 33 lời gọi `goRoot` đưa người dùng về — Navigator đó
/// rỗng, `maybePop()` không làm gì cả, và nút back chết câm. Không có tab bar
/// (p03, p05, p49, p50) thì đó là kẹt hẳn trong chế độ dược sĩ.
///
/// Rơi xuống navigator gốc là đúng ngữ nghĩa: lùi khỏi màn đầu của chế độ dược
/// sĩ chính là thoát chế độ dược sĩ. Tài khoản dược sĩ bị khoá trong chế độ này
/// (`lockPharmacistMode`), nên với họ Navigator gốc không còn gì để pop và nút
/// này đứng yên — lối ra là đăng xuất.
void back(BuildContext context) {
  final nested = Navigator.of(context);
  if (nested.canPop()) {
    nested.pop();
    return;
  }
  Navigator.of(context, rootNavigator: true).maybePop();
}

// ---------------------------------------------------------------------------
// Trạng thái async: báo lỗi, ô OTP nhập được.

/// Khối lỗi đỏ đặt ngay trên nút gửi. `null` thì không chiếm chỗ.
class ErrorNote extends StatelessWidget {
  final String? message;
  const ErrorNote(this.message, {super.key});
  @override
  Widget build(BuildContext context) {
    if (message == null) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: T.redTint, border: Border.all(color: T.red)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const PhosphorIcon(PhosphorIconsDuotone.warningCircle, size: 18, color: T.red),
          const SizedBox(width: 9),
          Expanded(
            child: Text(message!,
                style: serif(12.5, height: 1.45, color: T.redDeepest)),
          ),
        ],
      ),
    );
  }
}

/// Toast xác nhận ngắn — dùng cho "Đã lưu", "Đã gửi Admin".
void notify(BuildContext context, String message, {bool bad = false}) {
  ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(
      backgroundColor: bad ? T.redDeep : T.ink,
      behavior: SnackBarBehavior.floating,
      shape: const RoundedRectangleBorder(),
      duration: const Duration(seconds: 3),
      content: Text(message, style: serif(13, color: T.onInk)),
    ));
}

/// Sáu ô OTP nhập được — vẫn dùng đúng hình `otpRow` của prototype, chỉ thêm
/// một TextField trong suốt phía trên để nhận bàn phím.
class OtpInput extends StatefulWidget {
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onCompleted;
  const OtpInput({super.key, this.onChanged, this.onCompleted});
  @override
  State<OtpInput> createState() => _OtpInputState();
}

class _OtpInputState extends State<OtpInput> {
  final _controller = TextEditingController();
  final _node = FocusNode();

  @override
  void dispose() {
    _controller.dispose();
    _node.dispose();
    super.dispose();
  }

  void _onChanged(String raw) {
    final code = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (code != raw) {
      _controller.value = TextEditingValue(
          text: code, selection: TextSelection.collapsed(offset: code.length));
    }
    setState(() {});
    widget.onChanged?.call(code);
    if (code.length == 6) widget.onCompleted?.call(code);
  }

  @override
  Widget build(BuildContext context) {
    final code = _controller.text;
    final digits = [for (var i = 0; i < 6; i++) i < code.length ? code[i] : ''];
    return GestureDetector(
      onTap: () => _node.requestFocus(),
      behavior: HitTestBehavior.opaque,
      child: Stack(
        children: [
          otpRow(digits, active: code.length.clamp(0, 5)),
          Positioned.fill(
            child: Opacity(
              opacity: 0,
              child: TextField(
                controller: _controller,
                focusNode: _node,
                keyboardType: TextInputType.number,
                maxLength: 6,
                showCursor: false,
                onChanged: _onChanged,
                decoration: const InputDecoration(counterText: ''),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
