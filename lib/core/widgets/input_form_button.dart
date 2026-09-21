import 'package:flutter/material.dart';

class InputFormButton extends StatelessWidget {
  final Function() onClick;
  final String? titleText;
  final Icon? icon;
  final Color? color;
  final Color? textColor;
  final double? cornerRadius;
  final EdgeInsets padding;
  final bool isOutlined;

  const InputFormButton({
    super.key,
    required this.onClick,
    this.titleText,
    this.icon,
    this.color,
    this.textColor,
    this.cornerRadius,
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
    this.isOutlined = false,
  });

  @override
  Widget build(BuildContext context) {
    if (isOutlined) {
      final borderColor = color ?? (Theme.of(context).brightness == Brightness.light ? const Color(0xFF1A1A1A) : Colors.white24);
      return OutlinedButton(
        onPressed: onClick,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(double.maxFinite, 52),
          maximumSize: const Size(double.maxFinite, 52),
          padding: padding,
          side: BorderSide(color: borderColor, width: 1.5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(cornerRadius ?? 12.0),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              icon!,
              const SizedBox(width: 12),
            ],
            Text(
              titleText ?? '',
              style: TextStyle(
                color: color ?? Theme.of(context).textTheme.bodyLarge?.color,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );
    }

    return ElevatedButton(
      onPressed: onClick,
      style: ElevatedButton.styleFrom(
        minimumSize: const Size(double.maxFinite, 52),
        maximumSize: const Size(double.maxFinite, 52),
        padding: padding,
        backgroundColor: color ?? const Color(0xFF1A1A1A),
        foregroundColor: textColor ?? Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(cornerRadius ?? 12.0),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (icon != null) ...[
            icon!,
            const SizedBox(width: 12),
          ],
          if (titleText != null)
            Text(
              titleText!,
              style: TextStyle(
                color: textColor ?? Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
        ],
      ),
    );
  }
}
