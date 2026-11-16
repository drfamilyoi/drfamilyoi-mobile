// In-app text size (S44 → Ứng dụng → Cỡ chữ). Multiplies the phone's own font
// scale, so a user who already enlarged text in Android settings keeps it and
// can go one step bigger or smaller inside DrFamilyOi only.
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum TextSize {
  small('Nhỏ', 0.9),
  normal('Vừa', 1.0),
  large('Lớn', 1.15);

  const TextSize(this.label, this.factor);
  final String label;
  final double factor;
}

final textSize = ValueNotifier<TextSize>(TextSize.normal);
const _prefKey = 'text_size_v1';

Future<void> loadTextSize() async {
  try {
    final name = (await SharedPreferences.getInstance()).getString(_prefKey);
    textSize.value = TextSize.values.firstWhere((s) => s.name == name, orElse: () => TextSize.normal);
  } catch (_) {} // unreadable prefs: keep the default size
}

Future<void> setTextSize(TextSize size) async {
  textSize.value = size;
  try {
    await (await SharedPreferences.getInstance()).setString(_prefKey, size.name);
  } catch (_) {} // not saved: the choice only lasts until the app restarts
}

/// Put in `MaterialApp.builder`, above the Navigator, so every route rescales.
class TextSizeLayer extends StatefulWidget {
  final Widget child;
  const TextSizeLayer({super.key, required this.child});
  @override
  State<TextSizeLayer> createState() => _TextSizeLayerState();
}

class _TextSizeLayerState extends State<TextSizeLayer> {
  @override
  void initState() {
    super.initState();
    loadTextSize();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<TextSize>(
        valueListenable: textSize,
        builder: (context, size, child) {
          if (size == TextSize.normal) return child!;
          final system = MediaQuery.textScalerOf(context);
          return MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: _Scaled(system, size.factor)),
            child: child!,
          );
        },
        child: widget.child,
      );
}

class _Scaled extends TextScaler {
  final TextScaler base;
  final double factor;
  const _Scaled(this.base, this.factor);

  @override
  double scale(double fontSize) => base.scale(fontSize) * factor;

  @override
  // ignore: deprecated_member_use
  double get textScaleFactor => base.textScaleFactor * factor;

  @override
  bool operator ==(Object other) => other is _Scaled && other.base == base && other.factor == factor;

  @override
  int get hashCode => Object.hash(base, factor);
}
