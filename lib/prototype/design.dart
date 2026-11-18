// DrFamilyOi — hệ thiết kế v2 "Vỉ thuốc" (token, chữ, thành phần dùng chung). Xem DESIGN.md.
// ponytail: one file for the whole DS; split when a second app needs it.
// Tên class/hàm giữ nguyên từ bản Broadsheet để 40-odd màn không phải đổi lời gọi.
import 'package:flutter/material.dart';
import '../widgets/page_refresh_gesture.dart';
import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:google_fonts/google_fonts.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

/// Token màu. Hai màu thương hiệu lấy từ logo: xanh rừng làm chữ + hành động, đỏ chỉ cho cảnh báo.
class T {
  T._();
  // Brand
  static const ink = Color(0xFF1A391A); // chữ chính = xanh logo, không dùng đen
  static const ground = Color(0xFFEEF1EE); // nền "giấy bạc"
  static const shell = Color(0xFFFFFFFF); // tấm nội dung, ô nhập, sheet
  static const line = Color(0xFFC9D1CB); // viền ô nhập, viền chip
  static const green = Color(0xFF1A391A); // primary
  static const greenHover = Color(0xFF2B5527);
  static const greenTint = Color(0xFFEDF1EB); // đã uống, nút phụ
  static const greenTint2 = Color(0xFFDDE8DA); // avatar fill
  static const greenMid = Color(0xFF4A7343);
  static const greenMid2 = Color(0xFF7D9A76);
  static const greenMid3 = Color(0xFFADC0A7);
  static const red = Color(0xFFC01813); // chỉ cảnh báo
  static const amber = Color(0xFF8A5A12); // CAUTION, khác đỏ
  static const amberTint = Color(0xFFFBF1DF);
  static const redDeep = Color(0xFF9C110D);
  static const redDeeper = Color(0xFF740D0A);
  static const redTint = Color(0xFFFDEEED);
  static const redTint2 = Color(0xFFF9D5D3);
  static const surface = Color(0xFFE7ECE8); // bong bóng tin nhắn đến, ô giữ chỗ
  // Neutral ramp, ngả xanh cho hợp tông
  static const n200 = Color(0xFFE6EBE7);
  static const n300 = Color(0xFFC9D1CB); // đường chia
  static const n400 = Color(0xFFAEB8B1);
  static const n500 = Color(0xFF8C978F); // placeholder, trạng thái tắt
  static const n600 = Color(0xFF6B776F);
  static const n700 = Color(0xFF56635A); // chữ phụ
  static const n800 = Color(0xFF3E4A41);
  static const n900 = Color(0xFF27332B);
  // Dark surfaces (camera, cuộc gọi)
  static const dark1 = Color(0xFF141312);
  static const dark2 = Color(0xFF242220);
  static const dark3 = Color(0xFF2F2C2A);
  static const scrim = Color(0x801A391A); // rgba(26,57,26,.5)
  static const pageH = 20.0; // lề trang
  // Màu cữ — chỉ làm nền ô vỉ / chấm giờ, không bao giờ làm màu chữ.
  static const slotMorning = Color(0xFFF2C14E);
  static const slotNoon = Color(0xFF6FB3E0);
  static const slotAfternoon = Color(0xFFF2A48A);
  static const slotEvening = Color(0xFF5E5BC4);
}

/// Theme Material cho cả app: widget Material (TextButton, TextField, AlertDialog,
/// bottom sheet…) cũng theo v2 mà không phải sửa từng màn.
ThemeData appTheme() {
  final text = GoogleFonts.beVietnamProTextTheme().apply(bodyColor: T.ink, displayColor: T.ink);
  final pill = WidgetStatePropertyAll<OutlinedBorder>(const StadiumBorder());
  const minSize = WidgetStatePropertyAll(Size(48, 48));
  final label = WidgetStatePropertyAll(serif(16, weight: FontWeight.w600));
  OutlineInputBorder box(Color c) =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: c));
  return ThemeData(
    useMaterial3: true,
    scaffoldBackgroundColor: T.ground,
    textTheme: text,
    colorScheme: ColorScheme.fromSeed(
      seedColor: T.green,
      primary: T.green,
      onPrimary: T.shell,
      secondary: T.greenHover,
      surface: T.ground,
      onSurface: T.ink,
      error: T.red,
      outline: T.line,
    ),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(
          shape: pill, minimumSize: minSize, textStyle: label, foregroundColor: const WidgetStatePropertyAll(T.green)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        shape: pill,
        minimumSize: const WidgetStatePropertyAll(Size(48, 52)),
        textStyle: label,
        backgroundColor: const WidgetStatePropertyAll(T.green),
        foregroundColor: const WidgetStatePropertyAll(T.shell),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ButtonStyle(
        shape: pill,
        minimumSize: const WidgetStatePropertyAll(Size(48, 52)),
        textStyle: label,
        elevation: const WidgetStatePropertyAll(0),
        backgroundColor: const WidgetStatePropertyAll(T.green),
        foregroundColor: const WidgetStatePropertyAll(T.shell),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: ButtonStyle(
        shape: pill,
        minimumSize: const WidgetStatePropertyAll(Size(48, 52)),
        textStyle: label,
        foregroundColor: const WidgetStatePropertyAll(T.green),
        side: const WidgetStatePropertyAll(BorderSide(color: T.line)),
      ),
    ),
    // Chỉ một `border` chung: ô nào tự đặt `border: InputBorder.none` (ô nằm trong khung v2
    // của riêng nó) thì không bị theme vẽ thêm viền. Màu viền lấy từ colorScheme.outline / primary.
    inputDecorationTheme: InputDecorationTheme(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      hintStyle: serif(16, color: T.n500),
      labelStyle: serif(16, color: T.n700),
      border: box(T.line),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: T.shell,
      modalBackgroundColor: T.shell,
      showDragHandle: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: T.shell,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      titleTextStyle: serif(20, weight: FontWeight.w600),
      contentTextStyle: serif(16, color: T.n700, height: 1.5),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: T.green, linearTrackColor: T.n300),
    // Every snackbar floats (toast() and the screens that call showSnackBar directly), so the Scaffold that
    // shows it decides where it sits: low on plain screens, above the tab bar on TabShell (tabBarSnackBars).
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      insetPadding: EdgeInsets.fromLTRB(T.pageH, 0, T.pageH, _snackBarBottomGapNoTabBar),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: const WidgetStatePropertyAll(T.shell),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? T.green : T.n300),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? T.green : T.shell),
      side: const BorderSide(color: T.line, width: 1.5),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
    ),
    dividerTheme: const DividerThemeData(color: T.n200, thickness: 1, space: 1),
  );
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
}) =>
    GoogleFonts.beVietnamPro(
      fontSize: size,
      fontWeight: weight,
      height: height,
      letterSpacing: spacing,
      color: color,
      fontStyle: italic ? FontStyle.italic : FontStyle.normal,
      decoration: decoration,
      decorationColor: color,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

// Mã màn / UC / DFOI là để tra ngược trong code, không hiện cho người dùng.
final _codes = RegExp(r'\s*[·•]\s*(UC|DFOI)-[\w/…\-–]+|\s*\((UC|DFOI)-[^)]*\)|^(UC|DFOI)-[\w/…\-–]+\s*[·•]?\s*');
final _acronyms = RegExp(r'\b(ai|ocr|pdf|qr|sms|otp|vat|emr|fcm|rag|id|ok|bmi|hiv|sos|vnpay|momo|payos|vietqr)\b');

/// Nhãn nhỏ: chữ thường đầu câu, không giãn cách, không in hoa (DESIGN.md).
String sentenceCase(String text) {
  final t = text.replaceAll(_codes, '').trim();
  if (t.isEmpty || t != t.toUpperCase()) return t; // đã viết thường thì giữ nguyên
  final lower = t.toLowerCase().replaceAllMapped(_acronyms, (m) => m[0]!.toUpperCase());
  return lower[0].toUpperCase() + lower.substring(1);
}

/// Nhãn nhỏ đầu khối (tên cũ: micro-label in hoa).
Widget microLabel(String text, {Color color = T.n700, double size = 13}) => Text(
      sentenceCase(text),
      style: serif(size < 13 ? 13 : size, weight: FontWeight.w600, color: color, height: 1.25),
    );

/// Tiêu đề màn: 28/34 đậm.
TextStyle get titleStyle => serif(28, weight: FontWeight.w700, height: 34 / 28);

/// Nút tròn trắng 48px (quay lại, đóng, hành động ở đầu màn).
class RoundIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final String tooltip;
  final Color fill;
  final Color color;
  const RoundIconButton(this.icon,
      {super.key, this.onTap, required this.tooltip, this.fill = T.shell, this.color = T.ink});
  @override
  Widget build(BuildContext context) => Material(
        color: fill,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Tooltip(
            message: tooltip,
            child: SizedBox(width: 48, height: 48, child: Icon(icon, size: 22, color: color)),
          ),
        ),
      );
}

// ---------------------------------------------------------------------------
// Đầu màn v2: nút quay lại tròn + tiêu đề lớn. Không kicker, không thanh mực.
class Masthead extends StatelessWidget {
  final String kicker; // giữ cho lời gọi cũ; không hiện
  final String title;
  final bool back;
  final VoidCallback? onBack;
  final String? trailing;
  final bool accent; // S23: tiêu đề màu cảnh báo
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
    final style = titleStyle.copyWith(color: accent ? T.red : T.ink);
    final heading = fitTitle
        ? FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(title, style: style))
        : Text(title, style: style);
    return Padding(
      padding: const EdgeInsets.fromLTRB(T.pageH, 12, T.pageH, 8),
      // Full width: with an empty title (S39) the column held only the back button, shrank to it,
      // and Screen's column centred it (Fu 18/11).
      child: SizedBox(
        width: double.infinity,
        child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (back)
            Padding(
              padding: EdgeInsets.only(bottom: title.isEmpty ? 0 : 12),
              child: RoundIconButton(PhosphorIconsRegular.arrowLeft,
                  tooltip: 'Quay lại', onTap: onBack ?? () => Navigator.of(context).maybePop()),
            ),
          // An empty title (S39) keeps only the back button.
          if (title.isNotEmpty || trailing != null || actions.isNotEmpty)
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: heading),
              if (trailing != null)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Text(sentenceCase(trailing!), style: serif(14, weight: FontWeight.w600, color: T.n700)),
                ),
              for (final a in actions) Padding(padding: const EdgeInsets.only(left: 8), child: a),
            ],
          ),
        ],
      ),
      ),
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

/// Khoảng trống cuối màn gốc để mục cuối không nằm dưới thanh điều hướng nổi:
/// 64 (thanh) + 12 (cách đáy) + 16 + vùng an toàn.
double navClearance(BuildContext context) => 92 + MediaQuery.paddingOf(context).bottom;

/// Bottom gap of [toast] while the floating tab bar is on screen: the bar is 64 tall and 12 above the
/// safe area, so 88 keeps a 12 gap above it. Scaffold already lifts floating snackbars over the system
/// inset, so no safe-area term. Screens without the bar keep the low position so the toast does not
/// cover their bottom action buttons.
const double snackBarBottomGap = 88;
const double _snackBarBottomGapNoTabBar = 24;

/// Wraps the TabShell Scaffold: snackbars shown there sit [snackBarBottomGap] up, just above the floating
/// tab bar, instead of on top of it. The position is decided by the Scaffold that shows the snackbar, not
/// when it is created, so a toast fired on a child screen right before pop() still lands above the bar.
Widget tabBarSnackBars(BuildContext context, Widget child) {
  final theme = Theme.of(context);
  return Theme(
    data: theme.copyWith(
      snackBarTheme: theme.snackBarTheme.copyWith(
        behavior: SnackBarBehavior.floating,
        insetPadding: const EdgeInsets.fromLTRB(T.pageH, 0, T.pageH, snackBarBottomGap),
      ),
    ),
    child: child,
  );
}

final _tabBarOwners = <Object>{};

/// Called by the tab shell whenever its route is (or stops being) the visible one.
void setTabBarShowing(Object owner, bool showing) =>
    showing ? _tabBarOwners.add(owner) : _tabBarOwners.remove(owner);
bool get tabBarShowing => _tabBarOwners.isNotEmpty;

// ---------------------------------------------------------------------------
// Khung trang: đầu màn cố định + thân cuộn. Màn gốc của tab truyền `tab` để chừa
// chỗ cho thanh nổi; màn con không có thanh điều hướng.
class Screen extends StatelessWidget {
  final Future<void> Function()? onRefresh;
  final Widget masthead;
  final Widget body;
  final String? tab; // route của tab nếu đây là màn gốc
  final EdgeInsets padding;
  final bool bottomSafeArea;
  const Screen({
    super.key,
    this.onRefresh,
    required this.masthead,
    required this.body,
    this.tab,
    this.padding = const EdgeInsets.fromLTRB(T.pageH, 8, T.pageH, 28),
    this.bottomSafeArea = false,
  });
  @override
  Widget build(BuildContext context) => onRefresh == null ? _screen(context)
      : PageRefreshGesture(builder: (refreshKey, controller) =>
          _screen(context, refreshKey: refreshKey, controller: controller));
  Widget _screen(BuildContext context, {
    GlobalKey<RefreshIndicatorState>? refreshKey, ScrollController? controller,
  }) {
    final pad = tab == null ? padding : padding.copyWith(bottom: navClearance(context));
    return Scaffold(
      backgroundColor: T.ground,
      body: SafeArea(
        bottom: bottomSafeArea,
        child: Column(
          children: [
            masthead,
            Expanded(
              child: onRefresh == null ? SingleChildScrollView(padding: pad, child: body)
                  : RefreshIndicator(
                      key: refreshKey, onRefresh: onRefresh!,
                      color: T.green, backgroundColor: T.shell,
                      semanticsLabel: 'Làm mới trang',
                      triggerMode: RefreshIndicatorTriggerMode.anywhere,
                      child: SizedBox.expand(child: SingleChildScrollView(
                        controller: controller,
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: pad, child: body,
                      )),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tấm trắng bo 20 — khối nội dung đặt trên nền bạc.
class ShellCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final Color color;
  final double radius;
  const ShellCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.color = T.shell, this.radius = 20});
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: padding,
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(radius)),
        child: child,
      );
}

// ---------------------------------------------------------------------------
// Nút: viên thuốc (stadium), cao tối thiểu 52.
class _Pill extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final Color fill;
  final Color text;
  final Color? border;
  final IconData? icon;
  /// false: the pill hugs its label and its text starts at the left (Fu 18/11, S39 plan cards).
  final bool expand;
  const _Pill(this.label,
      {this.onTap, required this.fill, required this.text, this.border, this.icon, this.expand = true});
  // Mũi tên "đi tiếp" đứng sau chữ như mẫu ("Đăng nhập →"); icon khác đứng trước.
  bool get _trailing => icon == PhosphorIconsRegular.arrowRight;
  @override
  Widget build(BuildContext context) => Material(
        color: fill,
        shape: StadiumBorder(side: border == null ? BorderSide.none : BorderSide(color: border!)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Container(
            width: expand ? double.infinity : null,
            constraints: const BoxConstraints(minHeight: 52),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            alignment: expand ? Alignment.center : null,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (icon != null && !_trailing) ...[Icon(icon, size: 20, color: text), const SizedBox(width: 8)],
              Flexible(
                child: Text(label,
                    textAlign: expand ? TextAlign.center : TextAlign.start, style: serif(16, weight: FontWeight.w600, color: text, height: 1.3)),
              ),
              if (icon != null && _trailing) ...[const SizedBox(width: 8), Icon(icon, size: 20, color: text)],
            ]),
          ),
        ),
      );
}

class PrimaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final Color color;
  final Color textColor;
  final IconData? icon;
  final bool expand;
  const PrimaryButton(this.label,
      {super.key, this.onTap, this.color = T.green, this.textColor = T.shell, this.icon, this.expand = true});
  @override
  Widget build(BuildContext context) =>
      _Pill(label, onTap: onTap, fill: color, text: textColor, icon: icon, expand: expand);
}

/// Nút phụ: nền xanh nhạt, không viền. Truyền màu đỏ thì thành nút cảnh báo.
class SecondaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final Color border;
  final Color text;
  final IconData? icon;
  final bool expand;
  const SecondaryButton(this.label,
      {super.key, this.onTap, this.border = T.ink, this.text = T.ink, this.icon, this.expand = true});
  @override
  Widget build(BuildContext context) {
    final danger = border == T.red || text == T.red;
    return _Pill(label,
        onTap: onTap,
        fill: danger ? T.redTint : T.greenTint,
        text: danger ? T.red : T.green,
        border: danger ? T.red : null,
        icon: icon,
        expand: expand);
  }
}

class GhostButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final Color text;
  final IconData? icon;
  const GhostButton(this.label, {super.key, this.onTap, this.text = T.green, this.icon});
  @override
  Widget build(BuildContext context) => _Pill(label, onTap: onTap, fill: Colors.transparent, text: text == T.n700 ? T.green : text, icon: icon);
}

// ---------------------------------------------------------------------------
// Dòng danh sách: tiêu đề + phụ đề, phần đuôi bên phải. Ngăn cách bằng đường mảnh.
class HairlineRow extends StatelessWidget {
  final Widget? leading;
  final String? title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool highlight; // nền xanh nhạt bo góc
  final bool chevron;
  final bool divider; // tắt ở dòng cuối của một thẻ
  const HairlineRow({
    super.key,
    this.leading,
    this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.highlight = false,
    this.chevron = false,
    this.divider = true,
  });
  @override
  Widget build(BuildContext context) {
    final row = Container(
      constraints: const BoxConstraints(minHeight: 56),
      padding: EdgeInsets.symmetric(horizontal: highlight ? 14 : 0, vertical: 12),
      decoration: highlight
          ? BoxDecoration(color: T.greenTint, borderRadius: BorderRadius.circular(14))
          : BoxDecoration(border: divider ? const Border(bottom: BorderSide(color: T.n200, width: 1)) : null),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 12)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null)
                  Text(sentenceCase(title!), style: serif(16, weight: FontWeight.w600, height: 22 / 16)),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(subtitle!.replaceAll(_codes, ''), style: serif(14, color: T.n700, height: 20 / 14)),
                ],
              ],
            ),
          ),
          ?trailing,
          if (chevron) ...[
            const SizedBox(width: 8),
            const Icon(PhosphorIconsRegular.caretRight, size: 20, color: T.n700),
          ],
        ],
      ),
    );
    return onTap == null
        ? row
        : InkWell(onTap: onTap, borderRadius: BorderRadius.circular(14), child: row);
  }
}

/// Tiêu đề khối 20/26.
class SectionLabel extends StatelessWidget {
  final String text;
  final Color color;
  final Widget? trailing;
  const SectionLabel(this.text, {super.key, this.color = T.ink, this.trailing});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 24, bottom: 10),
        child: Row(
          children: [
            Expanded(
              child: Text(sentenceCase(text),
                  style: serif(20, weight: FontWeight.w600, height: 26 / 20, color: color == T.n700 ? T.ink : color)),
            ),
            ?trailing,
          ],
        ),
      );
}

/// Đường chia mảnh.
class InkRule extends StatelessWidget {
  final double top;
  final double bottom;
  final Color color;
  const InkRule({super.key, this.top = 0, this.bottom = 0, this.color = T.n300});
  @override
  Widget build(BuildContext context) => Padding(
      padding: EdgeInsets.only(top: top, bottom: bottom),
      child: Container(height: 1, color: color == T.ink ? T.n300 : color));
}

/// Ảnh đại diện tròn bằng chữ cái đầu.
class Avatar extends StatelessWidget {
  final String initials;
  final double size;
  final Color fill;
  final Color border;
  final Color text;
  final String? url;
  const Avatar(this.initials,
      {super.key, this.size = 44, this.fill = T.greenTint2, this.border = Colors.transparent, this.text = T.green, this.url});
  @override
  Widget build(BuildContext context) {
    final fallback = initials.trim().isEmpty || initials == '?'
        ? Icon(Icons.person_outline, size: size * .58, color: text)
        : Text(initials, style: serif(size * 0.4, weight: FontWeight.w700, color: text));
    final image = Uri.tryParse(url?.trim() ?? '');
    return Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: fill, shape: BoxShape.circle, border: Border.all(color: border, width: 1)),
        child: image != null && image.scheme == 'https' && image.host.isNotEmpty
            ? Image.network(image.toString(), width: size, height: size, fit: BoxFit.cover,
                frameBuilder: (_, child, frame, sync) => sync || frame != null ? child : fallback,
                errorBuilder: (_, _, _) => fallback)
            : fallback,
      );
  }
}

/// Nhãn nhỏ bo tròn.
class Tag extends StatelessWidget {
  final String text;
  final Color bg;
  final Color fg;
  final FontWeight weight;
  const Tag(this.text, {super.key, this.bg = T.greenTint, this.fg = T.green, this.weight = FontWeight.w600});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
        child: Text(sentenceCase(text), style: serif(13, weight: weight, color: fg, height: 16 / 13)),
      );
}

/// Chip chọn: đang chọn nền xanh chữ trắng, chưa chọn nền trắng viền mảnh.
class Chip2 extends StatelessWidget {
  final String text;
  final bool selected;
  final VoidCallback? onTap;
  final bool dashed;

  /// Fill the given width and centre the text (S55 slot grid). Off: hug the text, as before.
  final bool center;
  const Chip2(this.text, {super.key, this.selected = false, this.onTap, this.dashed = false, this.center = false});
  @override
  Widget build(BuildContext context) {
    final label = Text(text,
        maxLines: center ? 1 : null,
        style: serif(14, weight: FontWeight.w600, color: selected ? T.shell : T.green, height: 1.4));
    return Semantics(
      button: onTap != null,
      selected: selected,
      child: Material(
        color: selected ? T.green : T.shell,
        shape: StadiumBorder(side: BorderSide(color: selected ? T.green : T.line)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 40),
            alignment: center ? Alignment.center : null,
            padding: EdgeInsets.symmetric(horizontal: center ? 4 : 16, vertical: 8),
            // Large text scale in a narrow cell: shrink rather than wrap or clip.
            child: center ? FittedBox(fit: BoxFit.scaleDown, child: label) : label,
          ),
        ),
      ),
    );
  }
}

/// Công tắc (chỉ hiển thị).
class Toggle extends StatelessWidget {
  final bool value;
  const Toggle(this.value, {super.key});
  @override
  Widget build(BuildContext context) => Container(
        width: 48,
        height: 28,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: value ? T.green : T.n300, borderRadius: BorderRadius.circular(14)),
        child: Align(
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(width: 22, height: 22, decoration: const BoxDecoration(color: T.shell, shape: BoxShape.circle)),
        ),
      );
}

/// Dòng công tắc: tiêu đề + lý do + công tắc.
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
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n200, width: 1))),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (leadingNum != null) ...[leadingNum!, const SizedBox(width: 12)],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Flexible(child: Text(title, style: serif(16, weight: FontWeight.w600, height: 22 / 16))),
                    if (locked) ...[
                      const SizedBox(width: 6),
                      const Icon(PhosphorIconsRegular.lockSimple, size: 16, color: T.n700),
                    ],
                  ]),
                  if (rationale != null) ...[
                    const SizedBox(height: 2),
                    Text(rationale!, style: serif(14, color: T.n700, height: 20 / 14)),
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

/// Khung thông báo bo 14. Viền trái cũ thay bằng nền màu.
class Panel extends StatelessWidget {
  final Widget child;
  final Color bg;
  final Color border;
  const Panel({super.key, required this.child, this.bg = T.greenTint, this.border = T.green});
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
        child: child,
      );
}

/// Điều khiển phân đoạn: viên nang trắng, mục chọn là viên xanh.
class Segmented extends StatelessWidget {
  final List<String> options;
  final int selected;
  final void Function(int)? onTap;
  const Segmented(this.options, {super.key, this.selected = 0, this.onTap});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: T.shell, borderRadius: BorderRadius.circular(999)),
        child: Row(
          children: [
            for (var i = 0; i < options.length; i++)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: i == selected,
                  child: GestureDetector(
                    onTap: onTap == null ? null : () => onTap!(i),
                    behavior: HitTestBehavior.opaque,
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 40),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: i == selected ? T.green : Colors.transparent,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(sentenceCase(options[i]),
                          textAlign: TextAlign.center,
                          style: serif(14, weight: FontWeight.w600, color: i == selected ? T.shell : T.n700)),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
}

/// Ô nhập v2: nhãn phía trên, hộp trắng bo 14, viền mảnh; đang nhập thì viền xanh đậm.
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
          Text(sentenceCase(label), style: serif(14, weight: FontWeight.w600, height: 20 / 14)),
          const SizedBox(height: 8),
          Container(
            constraints: const BoxConstraints(minHeight: 52),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: T.shell,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: focused ? T.ink : T.line, width: focused ? 1.5 : 1),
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

/// Đường chia có chữ ở giữa ("hoặc").
class LabeledDivider extends StatelessWidget {
  final String label;
  const LabeledDivider(this.label, {super.key});
  @override
  Widget build(BuildContext context) => Row(
        children: [
          const Expanded(child: Divider(color: T.n300, height: 1)),
          // Not flexible: a loose Flexible leaves its unused share at the end of
          // the row, which pushed short labels like "hoặc" off-centre.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(label, textAlign: TextAlign.center, style: serif(14, color: T.n700)),
          ),
          const Expanded(child: Divider(color: T.n300, height: 1)),
        ],
      );
}

/// Tiến độ nhiều bước (đăng ký, giới thiệu app): "Bước 2/5" + thanh tiến độ.
class StepDots extends StatelessWidget {
  final int step; // 1-based
  final int total;
  final String? label;
  const StepDots(this.step, this.total, {super.key, this.label});
  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // No percentage: "Bước 2/5" plus the bar already says it (Fu, 16/11).
          Text(label == null ? 'Bước $step/$total' : 'Bước $step/$total · $label',
              style: serif(13, weight: FontWeight.w600, color: T.green)),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: step / total,
              minHeight: 6,
              color: T.green,
              backgroundColor: T.n300,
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
      backgroundColor: error ? T.redDeep : T.green,
      duration: duration,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
      content: Row(children: [
        Icon(error ? PhosphorIconsFill.warningCircle : PhosphorIconsFill.checkCircle, size: 20, color: T.shell),
        const SizedBox(width: 10),
        Expanded(child: Text(message, style: serif(15, color: T.shell, height: 1.35))),
      ]),
    ));
}

/// ponytail: one string arg is the whole prototype's state. Swap for a model when it isn't.
String? routeArg(BuildContext context) => ModalRoute.of(context)?.settings.arguments as String?;
void goRoot(BuildContext context, String route) =>
    Navigator.of(context).pushNamedAndRemoveUntil(route, (r) => false);
void back(BuildContext context) => Navigator.of(context).maybePop();
