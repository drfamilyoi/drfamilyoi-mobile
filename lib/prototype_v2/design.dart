// DrFamilyOi prototype v2 "Vỉ thuốc" — token + thanh điều hướng nổi. Xem DESIGN.md.
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../features/consultation/consultation_attention.dart';
import '../features/consultation/consultation_runtime.dart' show consultationAttention;
import '../prototype/design.dart' show T, serif;

class T2 {
  T2._();
  // Alias để các màn lịch uống dùng chung bảng màu DrFamily.
  static const forest = T.green;
  static const forestHover = T.greenHover;
  static const forestMid = T.greenMid;
  static const forestTint = T.greenTint;
  static const alert = T.red;
  static const alertTint = T.redTint;
  static const caution = T.amber;
  static const cautionTint = T.amberTint;
  static const foil = T.ground;
  static const shell = T.shell;
  static const muted = T.n700;
  static const faint = T.n500; // placeholder, trạng thái tắt — không cho chữ cần đọc
  static const line = T.line;

  static const navHeight = 64.0;
  static const navGap = 12.0;

  /// Khoảng trống cuối nội dung cuộn để mục cuối không nằm dưới thanh nổi.
  static double navClearance(BuildContext context) => navHeight + navGap + MediaQuery.paddingOf(context).bottom + 16;
}

/// Cữ trong ngày, theo giờ hẹn của liều (giờ VN).
enum Slot {
  sang('Sáng', T.slotMorning),
  trua('Trưa', T.slotNoon),
  chieu('Chiều', T.slotAfternoon),
  toi('Tối', T.slotEvening);

  const Slot(this.label, this.color);
  final String label;
  final Color color;

  /// Màu biểu tượng trên nền từng cữ.
  Color get onColor => this == toi ? T.shell : T.ink;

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
  Color color = T.ink,
}) => serif(size, weight: weight, height: height == null ? null : height / size, spacing: spacing, color: color);

/// Nút viên thuốc nền xanh — hành động chính.
class PillButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final bool outlined;
  const PillButton(this.label, {super.key, this.onTap, this.outlined = false});
  @override
  Widget build(BuildContext context) => Material(
    color: outlined ? Colors.transparent : T2.forest,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(T.buttonRadius),
      side: outlined ? const BorderSide(color: T2.forest) : BorderSide.none,
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(T.buttonRadius),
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
            gradient: const LinearGradient(colors: [T.emerald, T.greenHover]),
            borderRadius: BorderRadius.circular(T2.navHeight / 2),
            boxShadow: const [BoxShadow(color: Color(0x29034A37), blurRadius: 14, offset: Offset(0, 5))],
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
                                color: i == active ? T.shell : Colors.transparent,
                                borderRadius: BorderRadius.circular(T2.navHeight / 2),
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
    final glyph = Icon(icon, size: 24, color: i == active ? T.emerald : T.greenTint);
    return i == pharmacistTab
        ? ConsultationAttentionIcon(controller: attention ?? consultationAttention, child: glyph)
        : glyph;
  }
}
