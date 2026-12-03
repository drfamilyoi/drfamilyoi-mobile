import '../features/consultation/consultation_attention.dart';
import '../features/consultation/consultation_runtime.dart' show consultationAttention;
// DrFamilyOi Dược sĩ — dùng chung token và kiểu chữ với app người dùng.
// Tên cũ (serif, microLabel, InkHeader…)
// giữ nguyên để các màn không phải đổi lời gọi.
// ponytail: one file for the whole DS; split when a second app needs it.
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'tab_shell.dart';
import 'setup_tour.dart';
import '../prototype/design.dart' show sentenceCase;
import '../prototype/design.dart' as clinical
    show ClinicalArt, ClinicalBackdrop, ClinicalIllustration, T, serif;
export '../prototype/design.dart' show ClinicalArt;
import '../widgets/page_refresh_gesture.dart';
import '../mode_switch.dart' show leaveToUserApp;

/// Tên token cũ của giao diện dược sĩ, tham chiếu bảng màu chung.
class T {
  T._();
  // Chữ, nền
  static const ink = clinical.T.ink; // chữ chính = xanh logo
  // Bảng màu riêng của vai dược sĩ (xanh chàm). Chữ, khoảng cách, bo góc, icon dùng chung.
  static const ground = Color(0xFFF5F7FC); // = RolePalette.pharmacist.ground, nền xanh xám rất nhạt
  static const shell = clinical.T.shell; // thẻ, ô nhập, sheet
  static const line = clinical.T.line; // viền ô nhập
  static const surface = clinical.T.surface;
  static const videoInk = clinical.T.dark1; // màn gọi video vẫn tối
  // Thương hiệu
  static const primary = Color(0xFF304A78); // = RolePalette.pharmacist.primary, xanh chàm
  static const primaryHover = Color(0xFF253B61);
  static const deep = clinical.T.ink; // chữ trên nền nhạt
  static const accent = Color(0xFFB7C5E2); // chữ nhấn trên nền tối
  static const accentHover = Color(0xFFD5DDEE);
  static const tint = Color(0xFFE8EDF7);
  static const tint2 = Color(0xFFD5DDEE);
  // Cảnh báo
  static const red = clinical.T.red;
  static const redDeep = clinical.T.redDeep;
  static const redDeepest = clinical.T.redDeeper;
  static const redTint = clinical.T.redTint;
  static const reminder = clinical.T.error; // icon cảnh báo trên video tối
  static const amber = clinical.T.amber;
  static const amberTint = clinical.T.amberTint;
  // Trạng thái trực (BR-59): trong ca xanh, ngoài ca đỏ.
  static const green = clinical.T.greenMid;
  static const greenDeep = clinical.T.greenHover;
  static const greenTint = clinical.T.greenTint;
  // Xám ngả xanh
  static const n100 = ground;
  static const n200 = clinical.T.n200;
  static const n300 = clinical.T.n300; // đường chia
  static const n400 = clinical.T.n400;
  static const n500 = clinical.T.n500;
  static const n600 = clinical.T.n600;
  static const n700 = clinical.T.n700; // chữ phụ
  static const n800 = clinical.T.n800;
  static const n900 = clinical.T.n900;
  // Chữ trên nền tối (màn gọi, thanh tab nổi)
  static const onInk = Color(0xFFF3F2F2);
  static const onInk82 = Color(0xD1F3F2F2);
  static const onInk78 = Color(0xC7F3F2F2);
  static const onInk70 = Color(0xB3F3F2F2);
  static const onInk60 = Color(0x99F3F2F2);
  static const onInk45 = Color(0x73F3F2F2);
  static const onInk30 = Color(0x4DF3F2F2);
  static const onInk22 = Color(0x38F3F2F2);
  static const onInk14 = Color(0x24F3F2F2);
  static const scrim = clinical.T.scrim;

  static const pageH = 16.0; // lề ngang của trang

  /// Thanh tab nổi: cao 64, cách đáy 12.
  static const navHeight = 64.0;
  static const navGap = 12.0;

  /// Khoảng chừa dưới thân trang để thanh tab nổi không che nội dung.
  static double navClearance(BuildContext context) =>
      navHeight + navGap + MediaQuery.paddingOf(context).bottom + 16;
}

/// Be Vietnam Pro, số thẳng cột. Tên `serif` giữ lại cho các màn cũ.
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
    clinical.serif(size, weight: weight, height: height, spacing: spacing,
        color: color, italic: italic, decoration: decoration);

/// Nhãn nhỏ đầu khối: chữ thường đầu câu, không giãn cách (tên cũ: micro-label in hoa).
Widget microLabel(String text,
        {Color color = T.n700, double size = 13, double track = 0}) =>
    Text(sentenceCase(text),
        style: serif(size < 13 ? 13 : size, weight: FontWeight.w600, color: color, height: 1.25));

/// Nút tròn trắng 48px ở đầu màn (quay lại, đóng): đủ vùng chạm tối thiểu.
class RoundIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final Color fill;
  const RoundIconButton(this.icon, {super.key, required this.tooltip, this.onTap, this.fill = T.shell});
  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: Material(
          color: fill,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(width: 48, height: 48, child: Icon(icon, size: 22, color: T.ink)),
          ),
        ),
      );
}

/// Thẻ trắng bo tròn — khối nội dung chính của v2.
class ShellCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final double radius;
  final Color color;
  const ShellCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.radius = clinical.T.cardRadius, this.color = T.shell});
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: padding,
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(radius)),
        // Như ShellCard bên người dùng: cho ListTile/InkWell một Material nằm trên nền thẻ.
        child: Material(type: MaterialType.transparency, textStyle: DefaultTextStyle.of(context).style, child: child),
      );
}

/// Shared reading width for the pharmacist tabs, including on tablets.
class PharmTabContent extends StatelessWidget {
  final Widget child;
  const PharmTabContent({super.key, required this.child});

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: SizedBox(width: double.infinity, child: child),
        ),
      );
}

/// Gives the illustration a bounded share of the panel while text can wrap.
class PharmIllustratedContent extends StatelessWidget {
  final clinical.ClinicalArt art;
  final Widget child;
  final double size;

  const PharmIllustratedContent({
    super.key,
    required this.art,
    required this.child,
    this.size = 88,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final scaledSize = size / MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6);
          final extent = math.min(scaledSize, constraints.maxWidth * .3);
          return Row(
            children: [
              Expanded(child: child),
              const SizedBox(width: 8),
              clinical.ClinicalIllustration(art, size: extent),
            ],
          );
        },
      );
}

/// Navigation row for pharmacist panels. Pass no action for read-only information.
class PharmLinkRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;

  const PharmLinkRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.transparent,
        child: ListTile(
          contentPadding: EdgeInsets.zero,
          minLeadingWidth: 20,
          minVerticalPadding: 10,
          horizontalTitleGap: 12,
          leading: ExcludeSemantics(child: Icon(icon, size: 20, color: T.primary)),
          title: Text(title, style: serif(14, weight: FontWeight.w600)),
          subtitle: subtitle == null
              ? null
              : Text(subtitle!, style: serif(13, color: T.n700, height: 1.4)),
          trailing: onTap == null
              ? null
              : const ExcludeSemantics(
                  child: Icon(PhosphorIconsRegular.caretRight, size: 16, color: T.n700),
                ),
          onTap: onTap,
        ),
      );
}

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

/// Đầu màn dùng tiêu đề và nút quay lại theo hệ thiết kế chung.
/// `kicker` (mã màn, UC) không còn vẽ ra.
class PharmTopBar extends StatelessWidget {
  final String kicker;
  final String title;
  final bool back;
  final VoidCallback? onBack;
  final String? trailing;
  final Widget? action;
  const PharmTopBar({
    super.key,
    required this.kicker,
    required this.title,
    this.back = false,
    this.onBack,
    this.trailing,
    this.action,
  });
  @override
  Widget build(BuildContext context) => Container(
    color: T.ground,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const StatusBar(dark: false),
        Padding(
          padding: const EdgeInsets.fromLTRB(T.pageH, 12, T.pageH, 8),
          child: Row(
            children: [
              if (back) ...[
                RoundIconButton(
                  PhosphorIconsRegular.arrowLeft,
                  tooltip: 'Quay lại',
                  onTap: onBack ?? () => Navigator.of(context).maybePop(),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Text(
                  title,
                  style: serif(
                    clinical.T.titleSize,
                    weight: FontWeight.w600,
                    height: 1.25,
                  ),
                ),
              ),
              ?action,
              if (trailing != null)
                Padding(
                  padding: const EdgeInsets.only(left: 10),
                  child: Text(
                    sentenceCase(trailing!),
                    style: serif(14, weight: FontWeight.w600, color: T.n700),
                  ),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Khối đầu màn tự vẽ (11, 29, 47): nền giấy bạc, không còn thanh mực và vạch dưới.
class InkHeader extends StatelessWidget {
  final Widget child;
  final Color rule;
  const InkHeader({super.key, required this.child, this.rule = T.primary});
  @override
  Widget build(BuildContext context) => Container(
        color: T.ground,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const StatusBar(dark: false),
            child,
          ],
        ),
      );
}

/// The five destinations, in tab order.
const kTabs = <(IconData, IconData, String, String)>[
  (PhosphorIconsRegular.broadcast, PhosphorIconsFill.broadcast, 'Ca trực', 'p11'),
  (PhosphorIconsRegular.queue, PhosphorIconsFill.queue, 'Hàng đợi', 'p17'),
  (PhosphorIconsRegular.calendarCheck, PhosphorIconsFill.calendarCheck, 'Lịch hẹn', 'p46'),
  (PhosphorIconsRegular.coins, PhosphorIconsFill.coins, 'Thu nhập', 'p29'),
  (PhosphorIconsRegular.userCircle, PhosphorIconsFill.userCircle, 'Tôi', 'p07'),
];

/// Thanh tab nổi v2 (giống thanh của app người dùng): viên thuốc xanh logo cách đáy
/// 12px, tab đang chọn là viên nang sáng có chữ, tab khác chỉ có icon. `active` là
/// route trong [kTabs]. Ca trực, Hàng đợi, Lịch hẹn mang chấm đỏ khi có việc chờ.
class PharmTabBar extends StatelessWidget {
  final ConsultationAttentionController? attention;
  final String active;
  const PharmTabBar({super.key, required this.active, this.attention});
  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final setup = PharmacistSetup.of(context);
    const tourTabs = {
      'p17': PharmacistSetupStep.queue,
      'p46': PharmacistSetupStep.appointments,
      'p29': PharmacistSetupStep.earnings,
      'p07': PharmacistSetupStep.profile,
    };
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, T.navGap + MediaQuery.paddingOf(context).bottom),
      child: Container(
        height: T.navHeight,
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: T.shell,
          borderRadius: BorderRadius.circular(clinical.T.dialogRadius),
          border: Border.all(color: T.n200),
          boxShadow: const [BoxShadow(color: Color(0x0D17324D), blurRadius: 12, offset: Offset(0, 4))],
        ),
        child: LayoutBuilder(builder: (context, box) {
          final wide = (box.maxWidth - 4 * 48).clamp(0.0, 136.0);
          final narrow = (box.maxWidth - wide) / 4;
          // Đổi tab giữa chừng hoạt ảnh thì tổng bề rộng lệch vài phần pixel: cắt thay vì báo tràn.
          return ClipRect(
            child: OverflowBox(
              maxWidth: double.infinity,
              alignment: Alignment.centerLeft,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                for (final (icon, filled, label, route) in kTabs)
                  Semantics(
                    key: switch (tourTabs[route]) {
                      final PharmacistSetupStep step => setup?.anchor(step),
                      null => null,
                    },
                    button: true,
                    selected: route == active,
                    label: label,
                    excludeSemantics: true,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: route == active ? null : () {
                        goTab(context, route);
                        final step = tourTabs[route];
                        if (step != null) setup?.tap(step);
                      },
                      child: AnimatedContainer(
                        duration: still ? Duration.zero : const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        width: route == active ? wide : narrow,
                        height: double.infinity,
                        decoration: BoxDecoration(
                          color: route == active ? clinical.T.infoTint : Colors.transparent,
                          borderRadius: BorderRadius.circular(clinical.T.buttonRadius),
                        ),
                        child: ClipRect(
                          child: OverflowBox(
                            minWidth: 0,
                            maxWidth: double.infinity,
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              _icon(route, route == active ? filled : icon),
                              if (route == active) ...[
                                const SizedBox(width: 6),
                                Text(label, style: serif(13, weight: FontWeight.w600)),
                              ],
                            ]),
                          ),
                        ),
                      ),
                    ),
                  ),
              ]),
            ),
          );
        }),
      ),
    );
  }

  Widget _icon(String route, IconData icon) {
    final glyph = Icon(icon, size: 24, color: route == active ? T.ink : T.n700);
    return route == 'p11' || route == 'p17' || route == 'p46'
        ? ConsultationAttentionIcon(
            controller: attention ?? consultationAttention,
            pharmacist: true,
            appointmentOnly: route == 'p46',
            child: glyph)
        : glyph;
  }
}

// ---------------------------------------------------------------------------
/// Page scaffold: fixed chrome → scrolling body → pinned footer → bottom chrome.
class PScreen extends StatelessWidget {
  final Future<void> Function()? onRefresh;
  final Widget? top;
  final Widget body;
  final List<Widget>? slivers;
  final Widget? footer; // the design's `margin-top:auto` block
  final Widget? bottom; // PharmTabBar
  final EdgeInsets padding;
  final Color bg;
  const PScreen({
    super.key,
    this.onRefresh,
    this.top,
    this.body = const SizedBox.shrink(),
    this.slivers,
    this.footer,
    this.bottom,
    this.padding = const EdgeInsets.fromLTRB(T.pageH, 12, T.pageH, 20),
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
    final tabs = bottom is PharmTabBar;
    final shellBar = tabs && PharmacistTabScope.maybeOf(context)?.fixedNavigation == true;
    // Thanh tab nổi đè lên thân trang: chừa chỗ dưới để cuộn hết nội dung.
    final padding = tabs && footer == null
        ? this.padding.copyWith(bottom: this.padding.bottom + T.navClearance(context))
        : this.padding;
    final physics = onRefresh == null ? null : const AlwaysScrollableScrollPhysics();
    final Widget scrollView = slivers == null
        ? SingleChildScrollView(
            controller: scrollController, physics: physics, padding: padding, child: body,
          )
        : CustomScrollView(
            controller: scrollController,
            physics: physics,
            slivers: [
              SliverPadding(
                padding: padding,
                sliver: SliverMainAxisGroup(slivers: slivers!),
              ),
            ],
          );
    // The top and bottom bars manage their own safe area.
    final pageBody = SafeArea(
      top: top == null,
      bottom: bottom == null,
      child: Stack(
        children: [
          Column(
            children: [
              ?top,
              Expanded(
                child: onRefresh == null
                    ? scrollView
                    : RefreshIndicator(
                        key: refreshKey,
                        onRefresh: onRefresh!,
                        color: T.primary,
                        backgroundColor: T.ground,
                        semanticsLabel: 'Làm mới trang',
                        triggerMode: RefreshIndicatorTriggerMode.anywhere,
                        child: SizedBox.expand(child: scrollView),
                      ),
              ),
              if (footer != null)
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    padding.left, 0, padding.right,
                    tabs ? padding.bottom + T.navClearance(context) : padding.bottom,
                  ),
                  child: footer!,
                ),
              if (bottom != null && !tabs) bottom!,
            ],
          ),
          if (tabs && !shellBar)
            Positioned(left: 0, right: 0, bottom: 0, child: bottom!),
        ],
      ),
    );
    final screen = Scaffold(
      backgroundColor: bg,
      body: bg == T.ground ? clinical.ClinicalBackdrop(child: pageBody) : pageBody,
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
// Nút: viên thuốc (stadium) cao ~52px, chữ 16/600, không in hoa.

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
    this.pad = 15,
    this.size = clinical.T.bodySize,
    this.caps = false,
    this.icon,
    this.busy = false,
    this.enabled = true,
  });

  /// Nút phụ: nền trắng với viền nhẹ, nền đỏ nhạt cho cảnh báo.
  const Btn.outline(String label,
      {Key? key,
      VoidCallback? onTap,
      Color color = T.ink,
      double pad = 15,
      double size = clinical.T.bodySize,
      bool caps = false,
      dynamic icon,
      bool busy = false,
      bool enabled = true})
      : this(label,
            key: key,
            onTap: onTap,
            bg: color == T.red || color == T.redDeep || color == T.redDeepest ? T.redTint : T.shell,
            fg: color,
            border: T.line,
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
            borderRadius: BorderRadius.circular(clinical.T.buttonRadius),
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
                icon is IconData ? Icon(icon as IconData, size: 20, color: fg) : PhosphorIcon(icon, size: 20, color: fg),
                const SizedBox(width: 8),
              ],
              // ponytail: Flexible so a long Vietnamese label wraps like the
              // CSS button does instead of overflowing the row.
              Flexible(
                child: Text(label,
                    textAlign: TextAlign.center,
                    style: serif(size, weight: FontWeight.w600, color: fg, height: 1.25)),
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
      {super.key, this.onTap, this.color = T.primary, this.size = 15});
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Text(label,
            style: serif(size, weight: FontWeight.w600, color: color, decoration: TextDecoration.underline)),
      );
}

// ---------------------------------------------------------------------------
// Rows & sections.

/// Tiêu đề khối 20/600 (tên cũ: nhãn trên vạch mực).
class SectionHead extends StatelessWidget {
  final String label;
  final Widget? trailing;
  final Color color;
  final double top;
  const SectionHead(this.label,
      {super.key, this.trailing, this.color = T.ink, this.top = 0});
  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(top: top + 4, bottom: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Text(sentenceCase(label),
                  style: serif(20, weight: FontWeight.w600, height: 1.3, color: color == T.n700 ? T.ink : color)),
            ),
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
    this.size = 15,
    this.weight = FontWeight.w400,
    this.kColor = T.n700,
    this.pad = 12,
    this.bottom = const BorderSide(color: T.n200),
    this.onTap,
  });

  /// Money total: 2px ink rule, 16px/600.
  static KV total(String k, Widget v) => KV(k, v,
      size: 16,
      weight: FontWeight.w600,
      kColor: T.ink,
      pad: 11,
      bottom: const BorderSide(color: T.ink, width: 1.5));

  @override
  Widget build(BuildContext context) {
    final row = Container(
      padding: EdgeInsets.symmetric(vertical: pad),
      decoration: BoxDecoration(border: Border(bottom: bottom)),
      // The label keeps its natural width (capped at 60% so a long label wraps
      // instead of overflowing); the value takes the rest and wraps on the
      // right. A long value such as a licence number no longer squeezes the
      // label to one character per line.
      child: LayoutBuilder(
        builder: (context, c) => Row(
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: c.maxWidth * 0.6),
              child: Text(k, style: serif(size, weight: weight, color: kColor)),
            ),
            const SizedBox(width: 12),
            Expanded(child: Align(alignment: Alignment.centerRight, child: v)),
          ],
        ),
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
  final String? sub;
  final VoidCallback? onTap;
  final Color color;
  final Color arrow;
  final dynamic icon;
  const NavRow(this.label,
      {super.key,
      this.sub,
      this.onTap,
      this.color = T.ink,
      this.arrow = T.n700,
      this.icon = PhosphorIconsRegular.caretRight});
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: T.n200)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: serif(16, weight: FontWeight.w600, color: color)),
                    if (sub case final details?) ...[
                      const SizedBox(height: 4),
                      Text(details, style: serif(13, color: T.n700, height: 1.45)),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              icon is IconData ? Icon(icon as IconData, size: 20, color: arrow) : PhosphorIcon(icon, size: 20, color: arrow),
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
              bottom: last ? BorderSide.none : const BorderSide(color: T.n200)),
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
                      style: serif(16, weight: FontWeight.w600, color: titleColor)),
                  if (subtitle != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(subtitle!, style: serif(14, color: subColor, height: 1.4)),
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
            top: topRule ? const BorderSide(color: T.n200) : BorderSide.none,
            bottom: topRule ? BorderSide.none : const BorderSide(color: T.n200),
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: serif(16, weight: FontWeight.w600)),
                  if (rationale != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(rationale!, style: serif(14, color: T.n700, height: 1.4)),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            if (locked)
              Row(mainAxisSize: MainAxisSize.min, children: [
                microLabel('Bắt buộc', color: T.n600),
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
        width: 52,
        height: 32,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: value ? T.primary : T.n300,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Align(
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            width: 26,
            height: 26,
            decoration: const BoxDecoration(
              color: T.shell,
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
      this.border,
      this.text = T.ink,
      this.url});

  @override
  Widget build(BuildContext context) {
    final fallback = initials.trim().isEmpty || initials == '?'
        ? Icon(Icons.person_outline, size: size * .58, color: text)
        // Chữ viết tắt trang trí, đã có tên đầy đủ bên cạnh: giữ cỡ theo vòng tròn, không phóng
        // theo cỡ chữ hệ thống (phóng lên là bị xén).
        : Text(initials, textScaler: TextScaler.noScaling, maxLines: 1, overflow: TextOverflow.clip,
            style: serif(size * 0.4, weight: FontWeight.w700, color: text));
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
              // Giải mã đúng cỡ vẽ, không phải nguyên ảnh 2200 px.
              cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).round(),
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
      {super.key, this.bg = T.tint, this.fg = T.ink, this.size = 13});
  const Pill.alert(String text, {Key? key})
      : this(text, key: key, bg: T.redTint, fg: T.redDeep);
  const Pill.neutral(String text, {Key? key})
      : this(text, key: key, bg: T.n200, fg: T.n800);
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(clinical.T.smallRadius)),
        child: Text(sentenceCase(text),
            style: serif(size < 13 ? 13 : size, weight: FontWeight.w600, color: fg, height: 16 / 13)),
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
      this.size = 15,
      this.onTap});
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final border = dashed ? T.n400 : (selected || bg != null ? Colors.transparent : T.line);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 40),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: bg ?? (selected ? T.primary : T.shell),
          border: Border.all(color: border),
          borderRadius: BorderRadius.circular(clinical.T.smallRadius),
        ),
        child: Text(text,
            style: serif(size,
                weight: FontWeight.w600,
                color: fg ?? (selected ? T.shell : T.ink))),
      ),
    );
  }
}

/// Wrapping chip set, 7px gap.
Widget chips(List<Widget> items) =>
    Wrap(spacing: 8, runSpacing: 8, children: items);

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
    this.icon = PhosphorIconsRegular.info,
    this.bg = T.tint,
    this.fg = T.ink,
    Color? iconColor,
    this.child,
    this.border,
  }) : iconColor = iconColor ?? fg;
  const Panel.alert(String text,
      {Key? key, dynamic icon = PhosphorIconsRegular.warning, Widget? child})
      : this(text,
            key: key,
            icon: icon,
            bg: T.redTint,
            fg: T.redDeep,
            iconColor: T.red,
            child: child);
  const Panel.neutral(String text,
      {Key? key, dynamic icon = PhosphorIconsRegular.info, Widget? child})
      : this(text, key: key, bg: T.shell, fg: T.n800, child: child);
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        decoration: BoxDecoration(color: bg, border: border, borderRadius: BorderRadius.circular(clinical.T.cardRadius)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            icon is IconData ? Icon(icon as IconData, size: 20, color: iconColor) : PhosphorIcon(icon, size: 20, color: iconColor),
            const SizedBox(width: 10),
            Expanded(
              child: child ??
                  Text(text, style: serif(14, height: 1.5, color: fg)),
            ),
          ],
        ),
      );
}

/// Body copy.
Widget body(String text,
        {double size = 15, Color color = T.n800, double height = 1.5}) =>
    Text(text, style: serif(size, color: color, height: height));

/// Footer note above a 1px hairline.
Widget footnote(String text) => Container(
      padding: const EdgeInsets.only(top: 12),
      child: Text(text, style: serif(13, color: T.n700, height: 1.5)),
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

  /// Trường bắt buộc: thêm dấu * đỏ sau nhãn.
  final bool required;

  const Field(
    this.label,
    this.value, {
    super.key,
    this.focused = false,
    this.suffix,
    this.valueColor = T.ink,
    this.size = 16,
    this.rule = T.line,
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
    this.required = false,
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
    double size = 16,
    double? height,
    bool required = false,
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
          required: required,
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
        FieldLabel(widget.label, required: widget.required, error: hasError),
        const SizedBox(height: 8),
        Container(
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
          decoration: BoxDecoration(
            color: T.shell,
            borderRadius: BorderRadius.circular(clinical.T.cardRadius),
            border: Border.all(color: ruleColor, width: lit || hasError ? 1.5 : 1),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: _content()),
              if (widget.obscure && widget.controller != null)
                GestureDetector(
                  onTap: () => setState(() => _hidden = !_hidden),
                  child: PhosphorIcon(
                      _hidden
                          ? PhosphorIconsDuotone.eye
                          : PhosphorIconsDuotone.eyeSlash,
                      size: 20,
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
                style: serif(13, color: T.redDeep, height: 1.4)),
          )
        else if (widget.helper != null)
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Text(widget.helper!,
                style: serif(13, color: T.n700, height: 1.4)),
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

/// Nhãn ô nhập 15/600; `required` thêm dấu * đỏ. Dấu * là Text riêng nên
/// `find.text(nhãn)` trong test vẫn khớp đúng nhãn.
class FieldLabel extends StatelessWidget {
  final String label;
  final bool required;
  final bool error;
  const FieldLabel(this.label, {super.key, this.required = false, this.error = false});

  @override
  Widget build(BuildContext context) => Semantics(
        label: required ? '${sentenceCase(label)}, bắt buộc' : null,
        excludeSemantics: required,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Flexible(
              child: Text(sentenceCase(label),
                  style: serif(15, weight: FontWeight.w600, color: error ? T.redDeep : T.ink)),
            ),
            if (required) Text(' *', style: serif(15, weight: FontWeight.w700, color: T.red)),
          ],
        ),
      );
}

/// Dòng chú thích dấu * ở đầu form đăng ký.
class RequiredLegend extends StatelessWidget {
  const RequiredLegend({super.key});
  @override
  Widget build(BuildContext context) => Text.rich(
        TextSpan(children: [
          TextSpan(text: '* ', style: serif(13, weight: FontWeight.w700, color: T.red)),
          const TextSpan(text: 'Thông tin bắt buộc'),
        ]),
        style: serif(13, color: T.n700),
      );
}

/// Ô chọn (mở sheet) cùng dáng với [Field]: nhãn ở trên, hộp trắng viền mảnh, mũi tên xuống.
class PickerField extends StatelessWidget {
  final String label;
  final String? value;
  final String hint;
  final VoidCallback? onTap;
  final bool required;
  final String? error;
  final String? helper;
  const PickerField(this.label,
      {super.key, this.value, this.hint = '', this.onTap, this.required = false, this.error, this.helper});

  @override
  Widget build(BuildContext context) {
    final hasError = error != null;
    final enabled = onTap != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FieldLabel(label, required: required, error: hasError),
        const SizedBox(height: 8),
        Semantics(
          button: true,
          enabled: enabled,
          label: '$label: ${value ?? hint}',
          excludeSemantics: true,
          child: Material(
            color: enabled ? T.shell : T.surface,
            borderRadius: BorderRadius.circular(clinical.T.cardRadius),
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(clinical.T.cardRadius),
              child: Container(
                constraints: const BoxConstraints(minHeight: 52),
                padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(clinical.T.cardRadius),
                  border: Border.all(color: hasError ? T.red : T.line, width: hasError ? 1.5 : 1),
                ),
                child: Row(children: [
                  Expanded(
                    child: Text(value ?? hint,
                        style: serif(16, color: value == null ? T.n500 : (enabled ? T.ink : T.n600))),
                  ),
                  Icon(PhosphorIconsRegular.caretDown, size: 18, color: enabled ? T.n700 : T.n400),
                ]),
              ),
            ),
          ),
        ),
        if (hasError)
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Text(error!, style: serif(13, color: T.redDeep, height: 1.4)),
          )
        else if (helper != null)
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Text(helper!, style: serif(13, color: T.n700, height: 1.4)),
          ),
      ],
    );
  }
}

/// Lưới ô số liệu: mỗi ô là thẻ trắng bo 20, cách nhau 10px.
Widget cellGrid(List<Widget> cells, {int cols = 3}) {
  final rows = <Widget>[];
  for (var i = 0; i < cells.length; i += cols) {
    final slice = cells.sublist(i, math.min(i + cols, cells.length));
    final children = <Widget>[];
    for (var j = 0; j < cols; j++) {
      if (j > 0) children.add(const SizedBox(width: 10));
      children.add(Expanded(
        child: j < slice.length
            ? Container(
                decoration: BoxDecoration(color: T.shell, borderRadius: BorderRadius.circular(clinical.T.cardRadius)),
                child: slice[j])
            : const SizedBox.shrink(),
      ));
    }
    if (rows.isNotEmpty) rows.add(const SizedBox(height: 10));
    rows.add(IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: children)));
  }
  return Column(children: rows);
}

/// One cell of [cellGrid]: micro-label over a big value, optional delta line.
Widget statCell(String label, String value,
        {String? unit,
        String? sub,
        Color valueColor = T.ink,
        Color subColor = T.n700,
        double valueSize = 24,
        EdgeInsets pad = const EdgeInsets.symmetric(horizontal: 14, vertical: 14)}) =>
    Padding(
      padding: pad,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(sentenceCase(label), style: serif(13, color: T.n700, height: 1.3)),
          const SizedBox(height: 4),
          unit == null
              ? Text(value,
                  style: serif(valueSize,
                      weight: FontWeight.w700, height: 1.2, color: valueColor, tabular: true))
              : RichText(
                  text: TextSpan(
                    text: value,
                    style: serif(valueSize,
                        weight: FontWeight.w700, height: 1.2, color: valueColor, tabular: true),
                    children: [
                      TextSpan(text: unit, style: serif(valueSize * 0.5, color: T.n700)),
                    ],
                  ),
                ),
          if (sub != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(sub, style: serif(13, color: subColor)),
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
                  Container(
                      height: h,
                      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(6))),
                  const SizedBox(height: 6),
                  Text(label,
                      style: serif(13,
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
          Expanded(
              child: Container(
                  height: 6,
                  decoration: BoxDecoration(
                      color: i < done ? T.primary : T.n300, borderRadius: BorderRadius.circular(3)))),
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
              Border(top: topRule ? const BorderSide(color: T.n200) : BorderSide.none),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PhosphorIcon(value ? PhosphorIconsDuotone.checkSquare : PhosphorIconsDuotone.square,
                size: 22, color: value ? T.primary : T.n500),
            const SizedBox(width: 10),
            Expanded(child: Text(text, style: serif(size < 15 ? 15 : size, height: 1.45, color: T.n800))),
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
              height: 56,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: T.shell,
                border: Border.all(
                  color: i == active ? T.primary : (d.isEmpty ? T.line : T.ink),
                  width: d.isEmpty && i != active ? 1 : 1.5,
                ),
                borderRadius: BorderRadius.circular(clinical.T.cardRadius),
              ),
              child: Text(d,
                  style: serif(24, weight: FontWeight.w700, tabular: true)),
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
      width: 8,
      height: 8,
      decoration: BoxDecoration(color: onDuty ? T.green : T.n500, shape: BoxShape.circle),
    );
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: onDuty ? T.greenTint : T.surface,
          borderRadius: BorderRadius.circular(clinical.T.smallRadius),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            dot,
            const SizedBox(width: 6),
            Flexible(
              child: Text(onDuty ? 'Trong ca' : 'Ngoài ca',
                  style: serif(13, weight: FontWeight.w600, color: onDuty ? T.ink : T.n700)),
            ),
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
          Flexible(
            child: Text(onDuty ? 'Đang trong ca' : 'Ngoài ca',
                style: serif(14, weight: FontWeight.w600, color: onDuty ? T.ink : T.redDeep)),
          ),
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
      'Đã trả' => const Pill('Đã trả', bg: T.greenTint, fg: T.ink),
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
  leaveToUserApp(Navigator.of(context, rootNavigator: true));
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
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: T.redTint, borderRadius: BorderRadius.circular(clinical.T.cardRadius)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(PhosphorIconsRegular.warningCircle, size: 20, color: T.red),
          const SizedBox(width: 10),
          Expanded(
            child: Text(message!,
                style: serif(14, height: 1.45, color: T.redDeep)),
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
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(clinical.T.cardRadius)),
      duration: const Duration(seconds: 3),
      content: Text(message, style: serif(15, color: T.onInk)),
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
