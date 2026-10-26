// DrFamilyOi prototype v2 "Vỉ thuốc" — token + thanh điều hướng nổi. Xem DESIGN.md.
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../features/consultation/consultation_attention.dart';
import '../features/consultation/consultation_runtime.dart' show consultationAttention;
import '../prototype/design.dart' show T;

class T2 {
  T2._();
  // Hai màu logo: xanh làm chữ + hành động, đỏ chỉ cho cảnh báo.
  static const forest = T.green;
  static const forestHover = T.greenHover;
  static const forestMid = T.greenMid;
  static const forestTint = T.greenTint;
  static const alert = T.red;
  static const alertTint = T.redTint;
  static const caution = Color(0xFF8A5A12);
  static const cautionTint = Color(0xFFFBF1DF);
  static const foil = Color(0xFFEEF1EE);
  static const shell = Color(0xFFFFFFFF);
  static const muted = Color(0xFF56635A);
  static const faint = Color(0xFF8C978F); // placeholder, trạng thái tắt — không cho chữ cần đọc
  static const line = Color(0xFFC9D1CB);

  static const navHeight = 64.0;
  static const navGap = 12.0;

  /// Khoảng trống cuối nội dung cuộn để mục cuối không nằm dưới thanh nổi.
  static double navClearance(BuildContext context) => navHeight + navGap + MediaQuery.paddingOf(context).bottom + 16;
}

/// Cữ trong ngày, theo giờ hẹn của liều (giờ VN).
enum Slot {
  sang('Sáng', Color(0xFFF2C14E)),
  trua('Trưa', Color(0xFF6FB3E0)),
  chieu('Chiều', Color(0xFFF2A48A)),
  toi('Tối', Color(0xFF5E5BC4));

  const Slot(this.label, this.color);
  final String label;
  final Color color;

  /// Biểu tượng trên ô tô màu cữ: `forest` đủ tương phản trừ ô Tối.
  Color get onColor => this == toi ? T2.shell : T2.forest;

  static Slot of(String hhmm) {
    final h = int.tryParse(hhmm.split(':').first) ?? 0;
    if (h >= 5 && h < 10) return sang;
    if (h >= 10 && h < 14) return trua;
    if (h >= 14 && h < 18) return chieu;
    return toi;
  }
}

/// Be Vietnam Pro — một họ chữ cho cả v2, số luôn thẳng cột.
TextStyle vn(
  double size, {
  FontWeight weight = FontWeight.w400,
  double? height,
  double? spacing,
  Color color = T2.forest,
}) => GoogleFonts.beVietnamPro(
  fontSize: size,
  fontWeight: weight,
  height: height == null ? null : height / size,
  letterSpacing: spacing,
  color: color,
  fontFeatures: const [FontFeature.tabularFigures()],
);

/// Nút viên thuốc nền xanh — hành động chính.
class PillButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final bool outlined;
  const PillButton(this.label, {super.key, this.onTap, this.outlined = false});
  @override
  Widget build(BuildContext context) => Material(
    color: outlined ? Colors.transparent : T2.forest,
    shape: StadiumBorder(side: outlined ? const BorderSide(color: T2.forest) : BorderSide.none),
    child: InkWell(
      customBorder: const StadiumBorder(),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40, minWidth: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Center(
            widthFactor: 1,
            child: Text(
              label,
              style: vn(14, weight: FontWeight.w600, color: outlined ? T2.forest : T2.shell),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Thanh điều hướng nổi, 5 tab. Tab đang chọn là "viên nang" sáng có nhãn chữ.
class FloatingTabBar extends StatelessWidget {
  static const tabs = [
    (PhosphorIconsRegular.house, PhosphorIconsFill.house, 'Hôm nay'),
    (PhosphorIconsRegular.pill, PhosphorIconsFill.pill, 'Thuốc'),
    (PhosphorIconsRegular.usersThree, PhosphorIconsFill.usersThree, 'Gia đình'),
    (PhosphorIconsRegular.firstAidKit, PhosphorIconsFill.firstAidKit, 'Dược sĩ'),
    (PhosphorIconsRegular.userCircle, PhosphorIconsFill.userCircle, 'Tôi'),
  ];
  static const pharmacistTab = 3;

  final int active;
  final ValueChanged<int> onTap;
  final ConsultationAttentionController? attention;
  const FloatingTabBar({super.key, required this.active, required this.onTap, this.attention});

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, T2.navGap + MediaQuery.paddingOf(context).bottom),
      child: Material(
        type: MaterialType.transparency,
        child: Container(
          height: T2.navHeight,
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: T2.forest,
            borderRadius: BorderRadius.circular(T2.navHeight / 2),
            boxShadow: [BoxShadow(color: T2.forest.withValues(alpha: .25), blurRadius: 24, offset: const Offset(0, 8))],
          ),
          child: LayoutBuilder(
            builder: (context, box) {
              final wide = (box.maxWidth - 4 * 48).clamp(0.0, 136.0);
              final narrow = (box.maxWidth - wide) / 4;
              // Đổi tab giữa chừng hoạt ảnh thì tổng bề rộng lệch vài phần pixel: cắt thay vì báo tràn.
              return ClipRect(
                child: OverflowBox(
                  maxWidth: double.infinity,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final (i, (icon, filled, label)) in tabs.indexed)
                        Semantics(
                          button: true,
                          selected: i == active,
                          label: label,
                          excludeSemantics: true,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => onTap(i),
                            child: AnimatedContainer(
                              duration: still ? Duration.zero : const Duration(milliseconds: 220),
                              curve: Curves.easeOutCubic,
                              width: i == active ? wide : narrow,
                              height: double.infinity,
                              decoration: BoxDecoration(
                                color: i == active ? T2.foil : T2.foil.withValues(alpha: 0),
                                borderRadius: BorderRadius.circular(26),
                              ),
                              child: ClipRect(
                                child: OverflowBox(
                                  minWidth: 0,
                                  maxWidth: double.infinity,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      _icon(i, i == active ? filled : icon),
                                      if (i == active) ...[
                                        const SizedBox(width: 6),
                                        Text(label, style: vn(13, weight: FontWeight.w600)),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _icon(int i, IconData icon) {
    final glyph = Icon(icon, size: 24, color: i == active ? T2.forest : T2.shell.withValues(alpha: .60));
    return i == pharmacistTab
        ? ConsultationAttentionIcon(controller: attention ?? consultationAttention, child: glyph)
        : glyph;
  }
}
