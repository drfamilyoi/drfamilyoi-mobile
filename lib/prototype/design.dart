// DrFamilyOi — token, kiểu chữ và thành phần dùng chung. Xem DESIGN.md.
// ponytail: one file for the whole DS; split when a second app needs it.
// Tên class/hàm giữ nguyên từ bản Broadsheet để 40-odd màn không phải đổi lời gọi.
import 'package:flutter/material.dart';
import '../widgets/page_refresh_gesture.dart';
import 'package:flutter/rendering.dart' show OverflowBoxFit, RenderProxyBox;
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

/// DrFamily clinical palette and shared component dimensions.
class T {
  T._();

  static const ink = Color(0xFF17324D);
  // Nền sáng ngả bạc hà của vai người dùng. Dược sĩ có bảng riêng (RolePalette.pharmacist).
  static const ground = Color(0xFFF5FAF8);
  static const shell = Color(0xFFFFFFFF);
  static const line = Color(0xFFCBD5E1);
  static const surface = Color(0xFFF1F5F9);

  // Xanh ngọc: nút chính của người dùng.
  static const green = Color(0xFF087F6B);
  static const greenHover = Color(0xFF066555);
  static const emerald = Color(0xFF034A3E);
  static const greenTint = Color(0xFFE6F4EF);
  static const greenTint2 = Color(0xFFD2EBE3);
  // Hai đầu gradient nền: bạc hà → xanh trời nhạt.
  static const mintWash = Color(0xFFE1F4EC);
  static const skyWash = Color(0xFFEDF6FC);
  static const greenMid = Color(0xFF16845B);
  static const greenMid2 = Color(0xFF70AD98);
  static const greenMid3 = Color(0xFFA3CDBF);

  static const teal = Color(0xFF16A6A1);
  static const tealInk = Color(0xFF0B6D6D);
  static const info = Color(0xFF3985C8);
  static const infoInk = Color(0xFF236799);
  static const infoTint = Color(0xFFDCEFFA);
  static const warning = Color(0xFFE5A23B);
  static const amber = Color(0xFF8A5712);
  static const amberTint = Color(0xFFFFF4E0);
  static const error = Color(0xFFD94F52);
  // Risk text is darker than the accent to keep it readable on tinted surfaces.
  static const red = Color(0xFFA52F39);
  static const redDeep = Color(0xFF87232D);
  static const redDeeper = Color(0xFF6E1D27);
  static const redTint = Color(0xFFFDEDEE);
  static const redTint2 = Color(0xFFF8D8DA);

  static const n200 = Color(0xFFE2E8F0);
  static const n300 = line;
  static const n400 = Color(0xFFBAC5D3);
  static const n500 = Color(0xFF8795A7);
  // Đậm hơn slate-500 một chút: ≥ 4.5:1 cả trên hai đầu gradient của hai vai và trên nền n200.
  static const n600 = Color(0xFF586980);
  static const n700 = Color(0xFF53647B);
  static const n800 = Color(0xFF3B4C63);
  static const n900 = Color(0xFF25374B);

  static const dark1 = Color(0xFF0E1B29);
  static const dark2 = Color(0xFF17283A);
  static const dark3 = Color(0xFF21364A);
  static const scrim = Color(0x8017324D);

  static const pageH = 20.0;
  static const smallRadius = 8.0;
  static const buttonRadius = 10.0;
  static const cardRadius = 12.0;
  static const dialogRadius = 16.0;

  static const titleSize = 24.0;
  static const sectionSize = 18.0;
  static const cardTitleSize = 16.0;
  static const bodySize = 14.0;
  static const secondarySize = 12.0;

  // Dose periods are informational. The time and period labels carry the meaning.
  static const slotMorning = infoTint;
  static const slotNoon = Color(0xFFA4CFEB);
  static const slotAfternoon = greenTint2;
  static const slotEvening = ink;
}

enum ClinicalArt {
  medication('assets/images/medication_still_life.png'),
  nextDose('assets/images/next_dose_hand.webp'),
  medicationWarning('assets/images/medication_warning_still_life.webp'),
  meal('assets/images/meal_still_life.png'),
  consultation('assets/images/consultation_still_life.png'),
  // Logo DrFamilyOi, bản nền trong suốt (logo.png có nền trắng đặc).
  assistant('assets/images/logo_transparent.png'),
  family('assets/images/family_still_life.png'),
  familyInvite('assets/images/family_invite_still_life.png'),
  dictionary('assets/images/drug_dictionary_still_life.png'),
  appointments('assets/images/appointments_still_life.png'),
  vitals('assets/images/vitals_still_life.png'),
  receipt('assets/images/receipt_still_life.png'),
  report('assets/images/health_report_still_life.webp'),
  inbox('assets/images/notification_inbox_still_life.webp'),
  pharmacistDuty('assets/images/pharmacist/duty.webp'),
  pharmacistQueue('assets/images/pharmacist/queue.webp'),
  pharmacistAppointments('assets/images/pharmacist/appointments.webp'),
  pharmacistEarnings('assets/images/pharmacist/earnings.webp'),
  pharmacistProfile('assets/images/pharmacist/profile.webp'),
  pharmacistSettings('assets/images/pharmacist/settings.webp'),
  pharmacistInbox('assets/images/pharmacist/notifications.webp'),
  address('assets/images/address_still_life.webp'),
  doseLog('assets/images/dose_log_still_life.png');

  final String asset;
  const ClinicalArt(this.asset);
}

class ClinicalIllustration extends StatelessWidget {
  final ClinicalArt art;
  final double size;
  const ClinicalIllustration(this.art, {super.key, this.size = 80});

  @override
  Widget build(BuildContext context) => Image.asset(
        art.asset,
        width: size,
        height: size,
        fit: BoxFit.contain,
        excludeFromSemantics: true,
      );
}

/// Màu theo vai. Hai vai dùng chung chữ, khoảng cách, bo góc và icon; chỉ bảng màu
/// và nền khác nhau. App người dùng và chế độ dược sĩ là hai MaterialApp, mỗi bên gắn
/// một bảng qua [appTheme], nên widget dùng chung đọc màu bằng [RolePalette.of].
@immutable
class RolePalette extends ThemeExtension<RolePalette> {
  final Color primary;
  final Color primaryHover;
  final Color tint;
  final Color tint2;
  final Color ground;
  final Color washFrom;
  final Color washTo;
  final Color waveA;
  final Color waveB;

  const RolePalette({
    required this.primary,
    required this.primaryHover,
    required this.tint,
    required this.tint2,
    required this.ground,
    required this.washFrom,
    required this.washTo,
    required this.waveA,
    required this.waveB,
  });

  /// Người dùng: xanh ngọc, nền bạc hà → xanh trời nhạt.
  static const user = RolePalette(
    primary: T.green,
    primaryHover: T.greenHover,
    tint: T.greenTint,
    tint2: T.greenTint2,
    ground: T.ground,
    washFrom: T.mintWash,
    washTo: T.skyWash,
    waveA: Color(0x66CBEBDD),
    waveB: Color(0x5CC8E3F4),
  );

  /// Dược sĩ: xanh chàm, nền xanh xám → tím xám nhạt.
  static const pharmacist = RolePalette(
    primary: Color(0xFF304A78),
    primaryHover: Color(0xFF253B61),
    tint: Color(0xFFE8EDF7),
    tint2: Color(0xFFD5DDEE),
    ground: Color(0xFFF5F7FC),
    washFrom: Color(0xFFE5EDF8),
    washTo: Color(0xFFF0EDF7),
    waveA: Color(0x5CCFDAEE),
    waveB: Color(0x52DCD5EC),
  );

  static RolePalette of(BuildContext context) => Theme.of(context).extension<RolePalette>() ?? user;

  @override
  RolePalette copyWith() => this;

  @override
  RolePalette lerp(RolePalette? other, double t) => t < .5 || other == null ? this : other;
}

/// Nền gradient theo vai, kèm hai vệt cong mờ ở chân màn hình. Chỉ dùng cho nền
/// trang; danh sách và biểu mẫu nằm trên thẻ trắng phía trên.
class ClinicalBackdrop extends StatelessWidget {
  final Widget child;
  final bool dark;
  /// Đầu gradient phía trên. Để trống thì lấy theo vai ([RolePalette.washFrom]).
  final Color? tint;
  const ClinicalBackdrop({super.key, required this.child, this.dark = false, this.tint});

  @override
  Widget build(BuildContext context) {
    final role = RolePalette.of(context);
    final gradient = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: dark
          ? const [T.emerald, Color(0xFF073F36), Color(0xFF083234)]
          : [tint ?? role.washFrom, role.ground, role.washTo],
      stops: const [0, 0.47, 1],
    );
    return DecoratedBox(
      decoration: BoxDecoration(gradient: gradient),
      child: _BackdropAnchor(
        gradient: gradient,
        child: CustomPaint(painter: _ClinicalWaves(dark, role), child: child),
      ),
    );
  }
}

/// Đánh dấu khung của [ClinicalBackdrop] để [BackdropFill] tìm lại gradient và vị trí của nó.
class _BackdropAnchor extends SingleChildRenderObjectWidget {
  final Gradient gradient;
  const _BackdropAnchor({required this.gradient, super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderBackdropAnchor(gradient);

  @override
  void updateRenderObject(BuildContext context, _RenderBackdropAnchor renderObject) =>
      renderObject.gradient = gradient;
}

class _RenderBackdropAnchor extends RenderProxyBox {
  Gradient gradient;
  _RenderBackdropAnchor(this.gradient);
}

/// Tô đúng phần gradient của [ClinicalBackdrop] nằm sau widget này. Dùng cho thanh ghim: nội dung
/// cuộn khuất bên dưới mà thanh không thành một dải màu khác nền. Sóng ở mép dưới không được tô.
class BackdropFill extends SingleChildRenderObjectWidget {
  const BackdropFill({super.key, super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderBackdropFill();
}

class _RenderBackdropFill extends RenderProxyBox {
  @override
  void paint(PaintingContext context, Offset offset) {
    RenderObject? node = parent;
    while (node != null && node is! _RenderBackdropAnchor) {
      node = node.parent;
    }
    if (node is _RenderBackdropAnchor) {
      final origin = localToGlobal(Offset.zero, ancestor: node);
      context.canvas.drawRect(
        offset & size,
        Paint()..shader = node.gradient.createShader((offset - origin) & node.size),
      );
    }
    super.paint(context, offset);
  }
}

class _ClinicalWaves extends CustomPainter {
  final bool dark;
  final RolePalette role;
  const _ClinicalWaves(this.dark, this.role);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final mist = Path()
      ..moveTo(0, h * .90)
      ..cubicTo(w * .35, h * .92, w * .56, h * .73, w, h * .82)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    final blue = Path()
      ..moveTo(0, h * .96)
      ..cubicTo(w * .43, h * .98, w * .74, h * .81, w, h * .90)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(mist, Paint()..color = dark ? const Color(0x2D16845B) : role.waveA);
    canvas.drawPath(blue, Paint()..color = dark ? const Color(0x3216A6A1) : role.waveB);
  }

  @override
  bool shouldRepaint(covariant _ClinicalWaves oldDelegate) =>
      oldDelegate.dark != dark || oldDelegate.role != role;
}

/// Theme Material cho cả app: widget Material (TextButton, TextField, AlertDialog,
/// bottom sheet…) cũng theo v2 mà không phải sửa từng màn.
ThemeData appTheme({RolePalette role = RolePalette.user}) {
  final primary = role.primary;
  final baseText = ThemeData(fontFamily: 'Be Vietnam Pro').textTheme.apply(bodyColor: T.ink, displayColor: T.ink);
  final text = baseText.copyWith(
    headlineSmall: serif(T.titleSize, weight: FontWeight.w600),
    titleLarge: serif(T.sectionSize, weight: FontWeight.w600),
    titleMedium: serif(T.cardTitleSize, weight: FontWeight.w500),
    bodyMedium: serif(T.bodySize),
    bodySmall: serif(T.secondarySize, color: T.n700),
    labelLarge: serif(T.bodySize, weight: FontWeight.w600),
  );
  const controlShape = RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(T.buttonRadius)));
  const control = WidgetStatePropertyAll<OutlinedBorder>(controlShape);
  const minSize = WidgetStatePropertyAll(Size(48, 48));
  final label = WidgetStatePropertyAll(serif(T.bodySize, weight: FontWeight.w600));
  WidgetStateProperty<Color> controlColor(Color enabled, Color disabled) =>
      WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.disabled) ? disabled : enabled);
  OutlineInputBorder box(Color c) =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(T.buttonRadius), borderSide: BorderSide(color: c));
  return ThemeData(
    useMaterial3: true,
    extensions: [role],
    fontFamily: 'Be Vietnam Pro',
    scaffoldBackgroundColor: role.ground,
    textTheme: text,
    colorScheme: ColorScheme.fromSeed(
      seedColor: primary,
      primary: primary,
      onPrimary: T.shell,
      secondary: T.tealInk,
      secondaryContainer: T.infoTint,
      onSecondaryContainer: T.ink,
      primaryContainer: role.tint,
      onPrimaryContainer: role.primaryHover,
      surface: role.ground,
      onSurface: T.ink,
      error: T.red,
      outline: T.line,
    ),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(
          // Nút chữ hay nằm thẳng trên nền gradient: dùng sắc đậm của màu vai để chữ đủ tương phản.
          shape: control, minimumSize: minSize, textStyle: label, foregroundColor: controlColor(role.primaryHover, T.n600)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        shape: control,
        minimumSize: const WidgetStatePropertyAll(Size(48, 52)),
        textStyle: label,
        backgroundColor: controlColor(primary, T.n200),
        foregroundColor: controlColor(T.shell, T.n700),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ButtonStyle(
        shape: control,
        minimumSize: const WidgetStatePropertyAll(Size(48, 52)),
        textStyle: label,
        elevation: const WidgetStatePropertyAll(0),
        backgroundColor: controlColor(primary, T.n200),
        foregroundColor: controlColor(T.shell, T.n700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: ButtonStyle(
        shape: control,
        minimumSize: const WidgetStatePropertyAll(Size(48, 52)),
        textStyle: label,
        foregroundColor: controlColor(role.primaryHover, T.n600),
        side: const WidgetStatePropertyAll(BorderSide(color: T.line)),
      ),
    ),
    // Chỉ một `border` chung: ô nào tự đặt `border: InputBorder.none` (ô nằm trong khung v2
    // của riêng nó) thì không bị theme vẽ thêm viền. Màu viền lấy từ colorScheme.outline / primary.
    inputDecorationTheme: InputDecorationTheme(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      hintStyle: serif(T.bodySize, color: T.n700),
      labelStyle: serif(T.bodySize, color: T.n700),
      border: box(T.line),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: T.shell,
      modalBackgroundColor: T.shell,
      surfaceTintColor: Colors.transparent,
      modalBarrierColor: T.scrim,
      dragHandleColor: T.n400,
      showDragHandle: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: T.shell,
      barrierColor: T.scrim,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      constraints: const BoxConstraints(minWidth: 280, maxWidth: 440),
      actionsPadding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
      titleTextStyle: serif(19, weight: FontWeight.w700, height: 1.3),
      contentTextStyle: serif(14, color: T.n700, height: 1.5),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: primary, linearTrackColor: T.n300),
    // Every snackbar floats (toast() and the screens that call showSnackBar directly), so the Scaffold that
    // shows it decides where it sits: low on plain screens, above the tab bar on TabShell (tabBarSnackBars).
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      insetPadding: EdgeInsets.fromLTRB(T.pageH, 0, T.pageH, _snackBarBottomGapNoTabBar),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: const WidgetStatePropertyAll(T.shell),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? primary : T.n300),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? primary : T.shell),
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
    TextStyle(
      fontFamily: 'Be Vietnam Pro',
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

/// Tiêu đề màn dùng cỡ 24 và độ đậm semibold.
TextStyle get titleStyle => serif(T.titleSize, weight: FontWeight.w600, height: 1.25);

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
  final List<Widget>? _slivers;
  final Widget? footer;
  final String? tab; // route của tab nếu đây là màn gốc
  final EdgeInsets padding;
  final bool bottomSafeArea;
  final Color? backdropTint;
  const Screen({
    super.key,
    this.onRefresh,
    required this.masthead,
    required this.body,
    this.footer,
    this.tab,
    this.padding = const EdgeInsets.fromLTRB(T.pageH, 8, T.pageH, 28),
    this.bottomSafeArea = false,
    this.backdropTint,
  }) : _slivers = null;

  /// Long lists share the page viewport and refresh slot. Put page actions in
  /// [masthead] or [footer] so they remain reachable while scrolling.
  const Screen.slivers({
    super.key,
    this.onRefresh,
    required this.masthead,
    required List<Widget> slivers,
    this.footer,
    this.tab,
    this.padding = const EdgeInsets.fromLTRB(T.pageH, 8, T.pageH, 28),
    this.bottomSafeArea = false,
    this.backdropTint,
  }) : body = const SizedBox.shrink(),
       _slivers = slivers;

  @override
  Widget build(BuildContext context) => onRefresh == null
      ? _screen(context)
      : PageRefreshGesture(
          builder: (refreshKey, controller) =>
              _screen(context, refreshKey: refreshKey, controller: controller),
        );
  Widget _screen(
    BuildContext context, {
    GlobalKey<RefreshIndicatorState>? refreshKey,
    ScrollController? controller,
  }) {
    final pad = tab == null
        ? padding
        : padding.copyWith(bottom: navClearance(context));
    final physics = onRefresh == null
        ? null
        : const AlwaysScrollableScrollPhysics();
    final scrollView = _slivers == null
        ? SingleChildScrollView(
            controller: controller,
            physics: physics,
            padding: pad,
            child: body,
          )
        : CustomScrollView(
            controller: controller,
            physics: physics,
            slivers: [
              SliverPadding(
                padding: pad,
                sliver: SliverMainAxisGroup(slivers: _slivers),
              ),
            ],
          );
    return Scaffold(
      backgroundColor: RolePalette.of(context).ground,
      body: ClinicalBackdrop(
        tint: backdropTint,
        child: SafeArea(
          bottom: bottomSafeArea,
          child: Column(
            children: [
              masthead,
              Expanded(
                child: onRefresh == null
                    ? scrollView
                    : RefreshIndicator(
                        key: refreshKey,
                        onRefresh: onRefresh!,
                        color: RolePalette.of(context).primary,
                        backgroundColor: T.shell,
                        semanticsLabel: 'Làm mới trang',
                        triggerMode: RefreshIndicatorTriggerMode.anywhere,
                        child: SizedBox.expand(child: scrollView),
                      ),
              ),
              ?footer,
            ],
          ),
        ),
      ),
    );
  }
}

/// Decorative icon for a clinical action or state. Its label sits beside it.
class ClinicalGlyph extends StatelessWidget {
  final IconData icon;
  /// Để trống thì lấy màu theo vai.
  final Color? tint;
  final Color? ink;
  final double size;

  const ClinicalGlyph(this.icon, {
    super.key,
    this.tint,
    this.ink,
    this.size = 40,
  });

  @override
  Widget build(BuildContext context) {
    final role = RolePalette.of(context);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: tint ?? role.tint, borderRadius: BorderRadius.circular(T.smallRadius)),
      child: Icon(icon, size: size * .52, color: ink ?? role.primaryHover),
    );
  }
}

/// The route owner may also build this directly when it needs to track dismissal.
class ClinicalConfirmation extends StatelessWidget {
  const ClinicalConfirmation({
    super.key,
    required this.title,
    required this.message,
    required this.confirmLabel,
    this.cancelLabel = 'Hủy',
    this.icon = PhosphorIconsRegular.warningCircle,
    this.destructive = false,
    this.confirmKey,
    this.media,
  });

  final String title;
  final String message;
  /// Hiện trên [message], ví dụ ảnh toa để đối chiếu.
  final Widget? media;
  final String confirmLabel;
  final String cancelLabel;
  final IconData icon;
  final bool destructive;
  final Key? confirmKey;

  @override
  Widget build(BuildContext context) => AlertDialog(
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 20),
        titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
        contentPadding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
        actionsPadding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
        actionsOverflowButtonSpacing: 8,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClinicalGlyph(icon, tint: destructive ? T.redTint : null,
                ink: destructive ? T.red : null),
            const SizedBox(height: 12),
            Semantics(header: true, child: Text(title)),
          ],
        ),
        content: media == null
            ? Text(message)
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [media!, const SizedBox(height: 12), Text(message)],
              ),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(context, false),
            child: Text(cancelLabel),
          ),
          FilledButton(
            key: confirmKey,
            style: FilledButton.styleFrom(
              backgroundColor: destructive ? T.red : null,
              minimumSize: const Size(48, 48),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            ),
            onPressed: () => Navigator.pop(context, true),
            child: Text(confirmLabel, textAlign: TextAlign.center),
          ),
        ],
      );
}

Future<bool?> showClinicalConfirmation(BuildContext context, ClinicalConfirmation confirmation) =>
    showDialog<bool>(context: context, builder: (_) => confirmation);

/// Header and scrollable rows for compact modal choices.
class ClinicalChoiceSheet extends StatelessWidget {
  const ClinicalChoiceSheet({
    super.key,
    required this.title,
    this.description,
    this.canClose = true,
    required this.children,
  });

  final String title;
  final String? description;
  final bool canClose;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        title,
                        style: serif(19, weight: FontWeight.w700),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Đóng',
                    onPressed: canClose
                        ? () => Navigator.of(context).pop()
                        : null,
                    icon: const PhosphorIcon(PhosphorIconsRegular.x),
                  ),
                ],
              ),
              if (description case final text?) ...[
                Text(text, style: serif(14, color: T.n700, height: 1.45)),
                const SizedBox(height: 10),
              ],
              ...children,
            ],
          ),
        ),
      ),
    ),
  );
}

class ClinicalChoiceRow extends StatelessWidget {
  const ClinicalChoiceRow({
    super.key,
    required this.icon,
    required this.title,
    this.description,
    required this.onTap,
    this.selected,
  });

  final IconData icon;
  final String title;
  final String? description;
  final VoidCallback onTap;
  final bool? selected;

  @override
  Widget build(BuildContext context) => ListTile(
    minTileHeight: 56,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(T.smallRadius),
    ),
    selected: selected ?? false,
    selectedTileColor: RolePalette.of(context).tint,
    contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    leading: ExcludeSemantics(child: ClinicalGlyph(icon, size: 36)),
    title: Text(title, style: serif(15, weight: FontWeight.w600)),
    subtitle: description == null
        ? null
        : Text(description!, style: serif(13, color: T.n700)),
    trailing: selected == null
        ? const ExcludeSemantics(
            child: PhosphorIcon(
              PhosphorIconsRegular.caretRight,
              size: 16,
              color: T.n700,
            ),
          )
        : selected!
        ? ExcludeSemantics(
            child: PhosphorIcon(
              PhosphorIconsRegular.check,
              size: 20,
              color: RolePalette.of(context).primaryHover,
            ),
          )
        : const SizedBox(width: 20),
    onTap: onTap,
  );
}

/// Small, adaptive header for pages where a single illustration explains the purpose.
class ClinicalPageIntro extends StatelessWidget {
  const ClinicalPageIntro({
    super.key,
    required this.title,
    required this.description,
    this.art,
    this.icon = PhosphorIconsRegular.info,
  });

  final String title;
  final String description;
  final ClinicalArt? art;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final visual = art == null ? ClinicalGlyph(icon, size: 44) : ClinicalIllustration(art!, size: 100);
    final copy = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: serif(18, weight: FontWeight.w700, height: 1.3)),
        const SizedBox(height: 6),
        Text(description, style: serif(14, color: T.n700, height: 1.5)),
      ],
    );
    return ClinicalSpotlight(
      child: LayoutBuilder(builder: (context, constraints) {
        if (constraints.maxWidth < 285 || MediaQuery.textScalerOf(context).scale(14) > 19) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [visual, const SizedBox(height: 12), copy],
          );
        }
        return Row(children: [Expanded(child: copy), const SizedBox(width: 12), visual]);
      }),
    );
  }
}

/// A light accent surface for the main action, explanation, or clinical warning.
class ClinicalSpotlight extends StatelessWidget {
  final Widget child;
  /// Để trống thì lấy màu theo vai.
  final Color? tint;
  final EdgeInsets padding;

  const ClinicalSpotlight({
    super.key,
    required this.child,
    this.tint,
    this.padding = const EdgeInsets.all(16),
  });

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: padding,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [T.shell, tint ?? RolePalette.of(context).tint],
          ),
          borderRadius: BorderRadius.circular(T.dialogRadius),
          border: Border.all(color: T.shell),
        ),
        child: child,
      );
}

/// Thẻ có viền nhẹ cho nội dung trên nền trung tính.
class ShellCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final Color color;
  final double radius;
  const ShellCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.color = T.shell, this.radius = T.cardRadius});
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: padding,
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(radius),
            border: color == T.shell ? Border.all(color: T.n200) : null),
        // ListTile/InkWell vẽ nền và gợn sóng lên Material gần nhất; không có lớp này thì nền thẻ che mất
        // (Flutter báo lỗi ở debug). Giữ kiểu chữ đang kế thừa để chữ trong thẻ không đổi.
        child: Material(type: MaterialType.transparency, textStyle: DefaultTextStyle.of(context).style, child: child),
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
  Widget build(BuildContext context) {
    // Không có onTap = đang tắt: nền xám nhạt, chữ/viền xám, đọc là "đã tắt" — mọi nút cùng một kiểu.
    final off = onTap == null;
    final fill = off && this.fill != Colors.transparent && this.fill != T.shell ? T.n200 : this.fill;
    final text = off ? T.n500 : this.text;
    final border = off && this.border != null ? T.n200 : this.border;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(T.buttonRadius),
      side: border == null ? BorderSide.none : BorderSide(color: border),
    );
    return Semantics(
      button: true,
      enabled: !off,
      child: Material(
        color: fill,
        shape: shape,
        child: InkWell(
          customBorder: shape,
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
                    textAlign: expand ? TextAlign.center : TextAlign.start, style: serif(T.bodySize, weight: FontWeight.w600, color: text, height: 1.3)),
              ),
              if (icon != null && _trailing) ...[const SizedBox(width: 8), Icon(icon, size: 20, color: text)],
            ]),
          ),
        ),
      ),
    );
  }
}

class PrimaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  /// Để trống thì lấy màu nút chính theo vai.
  final Color? color;
  final Color textColor;
  final IconData? icon;
  final bool expand;
  const PrimaryButton(this.label,
      {super.key, this.onTap, this.color, this.textColor = T.shell, this.icon, this.expand = true});
  @override
  Widget build(BuildContext context) => _Pill(label,
      onTap: onTap, fill: color ?? RolePalette.of(context).primary, text: textColor, icon: icon, expand: expand);
}

/// Nút phụ có viền, dùng nền cảnh báo khi caller yêu cầu.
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
        fill: danger ? T.redTint : T.shell,
        text: text,
        border: danger ? T.red : (border == T.ink ? T.line : border),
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
  final Widget? titleBadge; // biểu tượng nhỏ ngay sau tiêu đề (vd. vương miện phó nhóm)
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
    this.titleBadge,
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
                if (title != null && titleBadge == null)
                  Text(sentenceCase(title!), style: serif(16, weight: FontWeight.w600, height: 22 / 16))
                else if (title != null)
                  Row(children: [
                    Flexible(
                      child: Text(sentenceCase(title!), style: serif(16, weight: FontWeight.w600, height: 22 / 16)),
                    ),
                    const SizedBox(width: 6),
                    titleBadge!,
                  ]),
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
            const PhosphorIcon(PhosphorIconsRegular.caretRight, size: 20, color: T.n700),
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
                  style: serif(T.sectionSize, weight: FontWeight.w600, height: 1.35, color: color == T.n700 ? T.ink : color)),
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
  final BorderRadius? corners;
  const Avatar(this.initials,
      {super.key, this.size = 44, this.fill = T.greenTint2, this.border = Colors.transparent, this.text = T.green, this.url, this.corners});
  @override
  Widget build(BuildContext context) {
    final fallback = initials.trim().isEmpty || initials == '?'
        ? PhosphorIcon(PhosphorIconsRegular.user, size: size * .58, color: text)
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
          shape: corners == null ? BoxShape.circle : BoxShape.rectangle,
          borderRadius: corners,
          border: Border.all(color: border, width: 1),
        ),
        child: image != null && image.scheme == 'https' && image.host.isNotEmpty
            // Giải mã đúng cỡ vẽ: ảnh tải lên tới 2200 px, giải mã nguyên cỡ là ~20 MB mỗi ảnh (S31 tụt khung).
            // ponytail: chỉ chặn chiều ngang — ảnh ngang hơi mờ ở cỡ nhỏ; cần sắc hơn thì đặt cacheHeight theo tỉ lệ.
            ? Image.network(image.toString(), width: size, height: size, fit: BoxFit.cover,
                cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).round(),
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
  const Tag(this.text, {super.key, this.bg = T.greenTint, this.fg = T.greenHover, this.weight = FontWeight.w600});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(T.smallRadius)),
        child: Text(sentenceCase(text), style: serif(T.secondarySize, weight: weight, color: fg, height: 1.35)),
      );
}

/// Chip chọn: đang chọn nền xanh chữ trắng, chưa chọn nền trắng viền mảnh.
class Chip2 extends StatelessWidget {
  final String text;
  final bool selected;
  final VoidCallback? onTap;
  final bool dashed;
  const Chip2(this.text, {super.key, this.selected = false, this.onTap, this.dashed = false});
  @override
  Widget build(BuildContext context) => Semantics(
        button: onTap != null,
        selected: selected,
        child: Material(
          color: selected ? T.green : T.shell,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(T.smallRadius),
            side: BorderSide(color: selected ? T.green : T.line),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(T.smallRadius),
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: 40),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(text,
                  style: serif(14, weight: FontWeight.w600, color: selected ? T.shell : T.green, height: 1.4)),
            ),
          ),
        ),
      );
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
                      const PhosphorIcon(PhosphorIconsRegular.lockSimple, size: 16, color: T.n700),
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
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(T.cardRadius)),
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
        decoration: BoxDecoration(color: T.shell, borderRadius: BorderRadius.circular(T.smallRadius)),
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
                        borderRadius: BorderRadius.circular(T.smallRadius),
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
              borderRadius: BorderRadius.circular(T.buttonRadius),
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
