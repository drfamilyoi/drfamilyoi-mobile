import '../features/consultation/consultation_attention.dart';
import '../features/consultation/consultation_runtime.dart' show consultationAttention;
// DrFamilyOi prototype — Broadsheet design system (tokens, type, primitives).
// ponytail: one file for the whole DS; split when a second app needs it.
import 'package:flutter/material.dart';
import '../widgets/page_refresh_gesture.dart';
import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:google_fonts/google_fonts.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

/// Design tokens from the handoff's Broadsheet system.
class T {
  T._();
  // Brand
  static const ink = Color(0xFF201E1D); // text
  static const ground = Color(0xFFF3F2F2); // page
  static const green = Color(0xFF1A391A); // primary
  static const greenHover = Color(0xFF2B5527);
  static const greenTint = Color(0xFFEDF1EB);
  static const greenTint2 = Color(0xFFD5DFD1); // avatar fill
  static const greenMid = Color(0xFF4A7343);
  static const greenMid2 = Color(0xFF7D9A76);
  static const greenMid3 = Color(0xFFADC0A7);
  static const red = Color(0xFFC01813); // accent
  static const amber = Color(0xFFB7791F); // CAUTION, distinct from HIGH red
  static const redDeep = Color(0xFF9C110D);
  static const redDeeper = Color(0xFF740D0A);
  static const redTint = Color(0xFFFDEEED);
  static const redTint2 = Color(0xFFF9D5D3);
  static const surface = Color(0xFFEAE9E9); // incoming bubbles, placeholders
  // Neutral ramp
  static const n200 = Color(0xFFEAE7E7);
  static const n300 = Color(0xFFD7D3D3); // hairline
  static const n400 = Color(0xFFBAB6B6);
  static const n500 = Color(0xFF9B9797);
  static const n600 = Color(0xFF7D7979);
  static const n700 = Color(0xFF605D5D);
  static const n800 = Color(0xFF444141);
  static const n900 = Color(0xFF2D2B2B);
  // Dark surfaces
  static const dark1 = Color(0xFF141312);
  static const dark2 = Color(0xFF242220);
  static const dark3 = Color(0xFF2F2C2A);
  static const scrim = Color(0x73201E1D); // rgba(32,30,29,.45)
  static const pageH = 20.0; // page horizontal padding
}

/// Source Serif 4 text — the app uses this serif everywhere, no sans.
TextStyle serif(
  double size, {
  FontWeight weight = FontWeight.w400,
  double? height,
  double? spacing,
  Color color = T.ink,
  bool italic = false,
  TextDecoration? decoration,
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
    );

/// Uppercase letterspaced micro-label (kickers, section headers, tags).
Widget microLabel(String text, {Color color = T.n700, double size = 10.5}) => Text(
      text.toUpperCase(),
      style: serif(size, weight: FontWeight.w600, color: color, spacing: size * 0.16),
    );

/// Masthead title (23px signature).
TextStyle get titleStyle => serif(23, weight: FontWeight.w600, height: 1.06, spacing: -0.28);

// ---------------------------------------------------------------------------
// The newspaper masthead: status bar → 4px ink bar → kicker+title → 1px rule.
class Masthead extends StatelessWidget {
  final String kicker;
  final String title;
  final bool back;
  final VoidCallback? onBack;
  final String? trailing;
  final bool accent; // screen 23: red masthead
  /// Nút icon bên phải tiêu đề (S28: lịch sử, cuộc mới).
  final List<Widget> actions;
  final bool fitTitle;
  const Masthead({
    super.key,
    required this.kicker,
    required this.title,
    this.back = false,
    this.onBack,
    this.trailing,
    this.accent = false,
    this.actions = const [],
    this.fitTitle = false,
  });

  @override
  Widget build(BuildContext context) {
    final bar = accent ? T.red : T.ink;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (accent) Container(height: 4, color: bar),
        Padding(
          padding: const EdgeInsets.fromLTRB(T.pageH, 14, T.pageH, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (back)
                GestureDetector(
                  onTap: onBack ?? () => Navigator.of(context).maybePop(),
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: PhosphorIcon(PhosphorIconsDuotone.arrowLeft, size: 22, color: T.ink),
                  ),
                ),
              // Huy 12/11: không hiện dòng nhỏ phía trên tiêu đề ở mọi màn người dùng ("DƯỢC SĨ", "NHÓM · UC-20"…).
              // [kicker] giữ lại cho dễ tra màn trong code, không vẽ ra; [trailing] (trạng thái) vẫn hiện.
              if (trailing != null) ...[
                Align(
                  alignment: Alignment.centerRight,
                  child: microLabel(trailing!, color: T.n600),
                ),
                const SizedBox(height: 7),
              ],
              if (actions.isEmpty)
                Text(title, style: titleStyle)
              else
                Row(children: [
                  Expanded(child: fitTitle
                      ? FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(title, style: titleStyle),
                        )
                      : Text(title, style: titleStyle)),
                  ...actions,
                ]),
            ],
          ),
        ),
        Container(height: 1, color: bar),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Bottom 5-tab bar + gesture indicator.
// Tab order is owned by TabShell in app.dart; this just renders index `active`.
class BottomTabBar extends StatelessWidget {
  final ConsultationAttentionController? attention;
  final int active; // index into kTabRoutes
  final ValueChanged<int> onTap;
  const BottomTabBar({super.key, required this.active, required this.onTap, this.attention});
  @override
  Widget build(BuildContext context) {
    final tabs = [
      (PhosphorIconsDuotone.house, 'Hôm nay'),
      (PhosphorIconsDuotone.pill, 'Thuốc'),
      (PhosphorIconsDuotone.firstAidKit, 'Dược sĩ'),
      (PhosphorIconsDuotone.sparkle, 'Trợ lý'),
      (PhosphorIconsDuotone.usersThree, 'Gia đình'),
      (PhosphorIconsDuotone.userCircle, 'Tôi'),
    ];
    return Container(
      decoration: const BoxDecoration(
        color: T.ground,
        border: Border(top: BorderSide(color: T.ink, width: 1)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (i, (icon, label)) in tabs.indexed)
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onTap(i),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (i == 2) ConsultationAttentionIcon(controller: attention ?? consultationAttention, child: PhosphorIcon(icon, size: 22, color: i == active ? T.green : T.n500)) else PhosphorIcon(icon, size: 22, color: i == active ? T.green : T.n500),
                          const SizedBox(height: 4),
                          Text(label.toUpperCase(),
                              textAlign: TextAlign.center,
                              style: serif(10.5,
                                  weight: FontWeight.w600,
                                  spacing: 1.15,
                                  color: i == active ? T.green : T.n500)),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      )),
    );
  }
}



// ponytail: full-bleed a row to screen width past Screen's T.pageH side padding.
// Container.margin can't be negative (debug assert), so overflow the parent instead.
// deferToChild: without it the box takes constraints.biggest = infinite height in a scroll view.
Widget bleed(BuildContext context, Widget child) => Transform.translate(
      offset: const Offset(-T.pageH, 0),
      child: OverflowBox(
        fit: OverflowBoxFit.deferToChild,
        maxWidth: double.infinity,
        alignment: Alignment.centerLeft,
        child: SizedBox(width: MediaQuery.sizeOf(context).width, child: child),
      ),
    );

// ---------------------------------------------------------------------------
// Page scaffold: fixed masthead + scrolling body + optional bottom tab bar.
class Screen extends StatelessWidget {
  final Future<void> Function()? onRefresh;
  final Widget masthead;
  final Widget body;
  // ponytail: kept so the 40-odd screens don't need touching; the bar now lives in TabShell.
  final String? tab; // route of the tab this screen belongs to (unused here)
  final EdgeInsets padding;
  final bool bottomSafeArea;
  const Screen({
    super.key,
    this.onRefresh,
    required this.masthead,
    required this.body,
    this.tab,
    this.padding = const EdgeInsets.fromLTRB(T.pageH, 16, T.pageH, 28),
    this.bottomSafeArea = false,
  });
  @override
  Widget build(BuildContext context) => onRefresh == null ? _screen(context)
      : PageRefreshGesture(builder: (refreshKey, controller) =>
          _screen(context, refreshKey: refreshKey, controller: controller));
  Widget _screen(BuildContext context, {
    GlobalKey<RefreshIndicatorState>? refreshKey, ScrollController? controller,
  }) {
    return Scaffold(
      backgroundColor: T.ground,
      body: SafeArea(
        bottom: bottomSafeArea,
        child: Column(
          children: [
            masthead,
            Expanded(
              child: onRefresh == null ? SingleChildScrollView(padding: padding, child: body)
                  : RefreshIndicator(
                      key: refreshKey, onRefresh: onRefresh!,
                      color: T.green, backgroundColor: T.ground,
                      semanticsLabel: 'Làm mới trang',
                      triggerMode: RefreshIndicatorTriggerMode.anywhere,
                      child: SizedBox.expand(child: SingleChildScrollView(
                        controller: controller,
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: padding, child: body,
                      )),
                    ),
            ),
],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Buttons.
class PrimaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final Color color;
  final Color textColor;
  const PrimaryButton(this.label, {super.key, this.onTap, this.color = T.green, this.textColor = T.ground});
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2)),
          child: Center(
            child: Text(label,
                style: serif(14.5, weight: FontWeight.w600, color: textColor, spacing: 0.6)),
          ),
        ),
      );
}

class SecondaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final Color border;
  final Color text;
  const SecondaryButton(this.label, {super.key, this.onTap, this.border = T.ink, this.text = T.ink});
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            border: Border.all(color: border, width: 1),
            borderRadius: BorderRadius.circular(2),
          ),
          child: Center(
            child: Text(label, style: serif(13.5, color: text)),
          ),
        ),
      );
}

class GhostButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final Color text;
  const GhostButton(this.label, {super.key, this.onTap, this.text = T.n700});
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Center(child: Text(label, style: serif(13.5, color: text))),
        ),
      );
}

// ---------------------------------------------------------------------------
// Hairline list row: title + optional subtitle on left, trailing on right.
class HairlineRow extends StatelessWidget {
  final Widget? leading;
  final String? title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool highlight; // tinted full-bleed
  final bool chevron;
  const HairlineRow({
    super.key,
    this.leading,
    this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.highlight = false,
    this.chevron = false,
  });
  @override
  Widget build(BuildContext context) {
    final row = Container(
      padding: EdgeInsets.fromLTRB(highlight ? T.pageH : 0, 12, highlight ? T.pageH : 0, 12),
      decoration: BoxDecoration(
        color: highlight ? T.greenTint : null,
        border: Border(
          bottom: BorderSide(color: highlight ? T.ink : T.n300, width: 1),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 12)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null)
                  Text(title!, style: serif(15.5, weight: FontWeight.w600, height: 1.2)),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(subtitle!, style: serif(12.5, color: T.n700, height: 1.45)),
                ],
              ],
            ),
          ),
          ?trailing,
          if (chevron) ...[
            const SizedBox(width: 6),
            PhosphorIcon(PhosphorIconsDuotone.caretRight, size: 16, color: T.n500),
          ],
        ],
      ),
    );
    final content = highlight ? bleed(context, row) : row;
    return onTap == null
        ? content
        : GestureDetector(onTap: onTap, behavior: HitTestBehavior.opaque, child: content);
  }
}

/// Section micro-label with top spacing.
class SectionLabel extends StatelessWidget {
  final String text;
  final Color color;
  final Widget? trailing;
  const SectionLabel(this.text, {super.key, this.color = T.n700, this.trailing});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 22, bottom: 8),
        child: Row(
          children: [
            Expanded(child: microLabel(text, color: color)),
            ?trailing,
          ],
        ),
      );
}

/// 1px ink rule.
class InkRule extends StatelessWidget {
  final double top;
  final double bottom;
  final Color color;
  const InkRule({super.key, this.top = 0, this.bottom = 0, this.color = T.ink});
  @override
  Widget build(BuildContext context) =>
      Padding(padding: EdgeInsets.only(top: top, bottom: bottom), child: Container(height: 1, color: color));
}

/// Circular avatar with initials.
class Avatar extends StatelessWidget {
  final String initials;
  final double size;
  final Color fill;
  final Color border;
  final Color text;
  final String? url;
  const Avatar(this.initials,
      {super.key, this.size = 42, this.fill = T.greenTint2, this.border = T.greenMid3, this.text = T.green, this.url});
  @override
  Widget build(BuildContext context) {
    final fallback = initials.trim().isEmpty || initials == '?'
        ? Icon(Icons.person_outline, size: size * .58, color: text)
        : Text(initials, style: serif(size * .34, weight: FontWeight.w600, color: text));
    final image = Uri.tryParse(url?.trim() ?? '');
    return Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: fill,
          shape: BoxShape.circle,
          border: Border.all(color: border, width: 1),
        ),
        child: image != null && image.scheme == 'https' && image.host.isNotEmpty
            ? Image.network(image.toString(), width: size, height: size, fit: BoxFit.cover,
                frameBuilder: (_, child, frame, sync) => sync || frame != null ? child : fallback,
                errorBuilder: (_, _, _) => fallback)
            : fallback,
      );
  }
}

/// A small tag / pill.
class Tag extends StatelessWidget {
  final String text;
  final Color bg;
  final Color fg;
  final bool upper;
  final FontWeight weight;
  final double size;
  const Tag(this.text,
      {super.key,
      this.bg = T.greenTint,
      this.fg = T.green,
      this.upper = true,
      this.weight = FontWeight.w600,
      this.size = 9.5});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(2)),
        child: Text(upper ? text.toUpperCase() : text,
            style: serif(size, weight: weight, color: fg, spacing: upper ? 1.2 : 0.2)),
      );
}

/// A selectable chip (segmented / choice).
class Chip2 extends StatelessWidget {
  final String text;
  final bool selected;
  final VoidCallback? onTap;
  final bool dashed;
  const Chip2(this.text, {super.key, this.selected = false, this.onTap, this.dashed = false});
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: selected ? T.greenTint : Colors.transparent,
            border: Border.all(color: selected ? T.green : T.n400, width: 1),
            borderRadius: BorderRadius.circular(2),
          ),
          child: Text(text,
              style: serif(13, weight: selected ? FontWeight.w600 : FontWeight.w400, color: selected ? T.green : T.n700)),
        ),
      );
}

/// On/off toggle pill (static presentation).
class Toggle extends StatelessWidget {
  final bool value;
  const Toggle(this.value, {super.key});
  @override
  Widget build(BuildContext context) => Container(
        width: 40,
        height: 22,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(color: value ? T.green : T.n300, borderRadius: BorderRadius.circular(12)),
        child: Align(
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(width: 18, height: 18, decoration: const BoxDecoration(color: T.ground, shape: BoxShape.circle)),
        ),
      );
}

/// Toggle row: title + rationale + toggle.
class ToggleRow extends StatelessWidget {
  final String title;
  final String? rationale;
  final bool value;
  final Widget? leadingNum;
  /// Không có thì hàng chỉ để đọc, như prototype cũ.
  final ValueChanged<bool>? onChanged;
  /// Loại bắt buộc (DFOI-361): luôn bật, có khoá, không bấm được.
  final bool locked;
  const ToggleRow({super.key, required this.title, this.rationale, required this.value, this.leadingNum,
      this.onChanged, this.locked = false});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 13),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300, width: 1))),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (leadingNum != null) ...[leadingNum!, const SizedBox(width: 12)],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Flexible(child: Text(title, style: serif(15, weight: FontWeight.w600, height: 1.25))),
                    if (locked) ...[
                      const SizedBox(width: 6),
                      const PhosphorIcon(PhosphorIconsDuotone.lock, size: 15, color: T.n500),
                    ],
                  ]),
                  if (rationale != null) ...[
                    const SizedBox(height: 3),
                    Text(rationale!, style: serif(12.5, color: T.n700, height: 1.45)),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: locked
                  ? const Opacity(opacity: 0.5, child: Toggle(true))
                  : GestureDetector(
                      onTap: onChanged == null ? null : () => onChanged!(!value),
                      behavior: HitTestBehavior.opaque,
                      child: Toggle(value)),
            ),
          ],
        ),
      );
}

/// Alert / info panel with a colored left border.
class Panel extends StatelessWidget {
  final Widget child;
  final Color bg;
  final Color border;
  const Panel({super.key, required this.child, this.bg = T.greenTint, this.border = T.green});
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
        decoration: BoxDecoration(
          color: bg,
          border: Border(left: BorderSide(color: border, width: 4)),
        ),
        child: child,
      );
}

/// Segmented control (2-3 up). Static selection by index.
class Segmented extends StatelessWidget {
  final List<String> options;
  final int selected;
  final void Function(int)? onTap;
  const Segmented(this.options, {super.key, this.selected = 0, this.onTap});
  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          border: Border.all(color: T.ink, width: 1),
          borderRadius: BorderRadius.circular(2),
        ),
        child: Row(
          children: [
            for (var i = 0; i < options.length; i++)
              Expanded(
                child: GestureDetector(
                  onTap: onTap == null ? null : () => onTap!(i),
                  behavior: HitTestBehavior.opaque,
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    color: i == selected ? T.green : Colors.transparent,
                    child: Center(
                      child: Text(options[i].toUpperCase(),
                          style: serif(12,
                              weight: FontWeight.w600,
                              spacing: 0.6,
                              color: i == selected ? T.ground : T.n700)),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
}

/// A labeled value on an underline (focused = 1.5px ink, idle = 1px n400).
class UnderlineField extends StatelessWidget {
  final String label;
  final String value;
  final bool focused;
  final Widget? prefix;
  final Widget? suffix;
  final Color valueColor;

  /// Non-null turns the field from a mockup label into a real input. The
  /// prototype passes nothing and keeps its flat painted look; the account
  /// screens pass a controller and get the same look that types.
  final TextEditingController? controller;
  final TextInputType? keyboardType;

  const UnderlineField(this.label, this.value,
      {super.key,
      this.focused = false,
      this.prefix,
      this.suffix,
      this.valueColor = T.ink,
      this.controller,
      this.keyboardType});
  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          microLabel(label, color: T.n600, size: 10),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(color: focused ? T.ink : T.n400, width: focused ? 1.5 : 1),
              ),
            ),
            child: Row(
              children: [
                if (prefix != null) ...[prefix!, const SizedBox(width: 8)],
                Expanded(
                  child: controller == null
                      ? Text(value, style: serif(16, color: valueColor))
                      : TextField(
                          controller: controller,
                          keyboardType: keyboardType,
                          style: serif(16, color: valueColor),
                          decoration: InputDecoration(
                            isDense: true,
                            border: InputBorder.none,
                            contentPadding: EdgeInsets.zero,
                            hintText: value,
                            hintStyle: serif(16, color: T.n500),
                          ),
                        ),
                ),
                ?suffix,
              ],
            ),
          ),
        ],
      );
}

/// "hoặc" style divider: hairline — label — hairline.
class LabeledDivider extends StatelessWidget {
  final String label;
  const LabeledDivider(this.label, {super.key});
  @override
  Widget build(BuildContext context) => Row(
        children: [
          const Expanded(child: Divider(color: T.n300, height: 1)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(label, style: serif(12, color: T.n600)),
          ),
          const Expanded(child: Divider(color: T.n300, height: 1)),
        ],
      );
}

/// Step dots for multi-step flows (đăng ký, onboarding).
class StepDots extends StatelessWidget {
  final int step; // 1-based
  final int total;
  const StepDots(this.step, this.total, {super.key});
  @override
  Widget build(BuildContext context) => Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 1; i <= total; i++)
            Container(
              width: i == step ? 20 : 6,
              height: 6,
              margin: const EdgeInsets.symmetric(horizontal: 3),
              decoration: BoxDecoration(
                color: i <= step ? T.green : T.n300,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
        ],
      );
}

// ---------------------------------------------------------------------------
// Navigation helpers.
void go(BuildContext context, String route, [Object? args]) =>
    Navigator.of(context).pushNamed(route, arguments: args);

/// Như [go] nhưng thay màn hiện tại: back ở màn mới không lùi về màn cũ. Cho
/// màn đã hết việc, như S03 sau khi mã đã dùng.
void goReplace(BuildContext context, String route, [Object? args]) =>
    Navigator.of(context).pushReplacementNamed(route, arguments: args);

/// Handed to MaterialApp so [toast] can reach the messenger above the Navigator
/// without a BuildContext. Almost every success path in the app navigates in
/// the same breath (sign in → S14, create account → S06, save → pop), so a
/// snackbar keyed off the *old* screen's context would either fail on an
/// unmounted widget or be torn down with the route it was born in.
final scaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();

/// Success toast. Short-lived by design — anything the user needs to re-read
/// (errors) goes in ErrorNote, not here. Safe to call right before go()/goRoot():
/// the messenger sits above the Navigator, so the toast rides across the route
/// change and shows on the destination screen.
void toast(String message, {bool error = false, Duration duration = const Duration(milliseconds: 2500)}) {
  final m = scaffoldMessengerKey.currentState;
  if (m == null) return; // before the first frame, or in a test without the app
  m
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      backgroundColor: T.dark2,
      duration: duration,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(2))),
      margin: const EdgeInsets.fromLTRB(T.pageH, 0, T.pageH, 24),
      content: Row(children: [
        PhosphorIcon(error ? PhosphorIconsDuotone.warningCircle : PhosphorIconsDuotone.checkCircle, size: 18, color: error ? T.red : T.greenMid3),
        const SizedBox(width: 10),
        Expanded(child: Text(message, style: serif(13.5, color: Colors.white, height: 1.35))),
      ]),
    ));
}

/// ponytail: one string arg is the whole prototype's state. Swap for a model when it isn't.
String? routeArg(BuildContext context) => ModalRoute.of(context)?.settings.arguments as String?;
void goRoot(BuildContext context, String route) =>
    Navigator.of(context).pushNamedAndRemoveUntil(route, (r) => false);
void back(BuildContext context) => Navigator.of(context).maybePop();
