// Pháo hoa + giấy màu chúc mừng (p06 · đã xác thực hành nghề). Vẽ tay bằng CustomPainter, không thêm
// package. Chạy một lượt rồi dừng (pumpAndSettle trong test vẫn kết thúc), và không chạy khi máy bật
// "giảm chuyển động".
import 'dart:math' as math;

import 'package:flutter/material.dart';

class Fireworks extends StatefulWidget {
  final Duration duration;
  final List<Color> colors;
  const Fireworks({
    super.key,
    this.duration = const Duration(milliseconds: 4600),
    this.colors = const [
      Color(0xFFFFD166),
      Color(0xFF7BE0AD),
      Color(0xFFFF8FA3),
      Color(0xFF8EC5FF),
      Color(0xFFFFFFFF),
      Color(0xFFC3A6FF),
    ],
  });

  @override
  State<Fireworks> createState() => _FireworksState();
}

class _Burst {
  final Offset center; // tỉ lệ 0..1 của khung
  final double start; // 0..1 trên dòng thời gian
  final Color color;
  final List<(double angle, double speed)> sparks;
  const _Burst(this.center, this.start, this.color, this.sparks);
}

class _Confetti {
  final double x, delay, speed, sway, phase, spin, size;
  final Color color;
  const _Confetti(this.x, this.delay, this.speed, this.sway, this.phase, this.spin, this.size, this.color);
}

class _FireworksState extends State<Fireworks> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: widget.duration);
  late final List<_Burst> _bursts;
  late final List<_Confetti> _confetti;

  @override
  void initState() {
    super.initState();
    final r = math.Random(7);
    final colors = widget.colors;
    const centers = [
      Offset(.28, .22), Offset(.74, .16), Offset(.52, .32), Offset(.18, .40),
      Offset(.82, .36), Offset(.40, .12), Offset(.64, .26),
    ];
    _bursts = [
      for (var i = 0; i < centers.length; i++)
        _Burst(
          centers[i],
          .04 + i * .085,
          colors[i % colors.length],
          [
            for (var k = 0; k < 30; k++)
              (k / 30 * math.pi * 2 + r.nextDouble() * .2, .55 + r.nextDouble() * .45),
          ],
        ),
    ];
    _confetti = [
      for (var i = 0; i < 70; i++)
        _Confetti(
          r.nextDouble(),
          r.nextDouble() * .45,
          .55 + r.nextDouble() * .6,
          10 + r.nextDouble() * 22,
          r.nextDouble() * math.pi * 2,
          2 + r.nextDouble() * 6,
          5 + r.nextDouble() * 5,
          colors[r.nextInt(colors.length)],
        ),
    ];
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.maybeDisableAnimationsOf(context) == true) {
      _c.value = 1;
    } else if (!_c.isAnimating && _c.value == 0) {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: ExcludeSemantics(
          child: RepaintBoundary(
            child: AnimatedBuilder(
              animation: _c,
              builder: (context, _) => _c.value >= 1
                  ? const SizedBox.expand()
                  : CustomPaint(
                      size: Size.infinite,
                      painter: _FireworksPainter(_c.value, _bursts, _confetti),
                    ),
            ),
          ),
        ),
      );
}

class _FireworksPainter extends CustomPainter {
  final double t;
  final List<_Burst> bursts;
  final List<_Confetti> confetti;
  _FireworksPainter(this.t, this.bursts, this.confetti);

  static const _rise = .07; // thời gian quả pháo bay lên
  static const _life = .30; // thời gian một chùm tàn

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..strokeCap = StrokeCap.round;
    final reach = size.shortestSide * .26;

    for (final b in bursts) {
      final center = Offset(b.center.dx * size.width, b.center.dy * size.height);
      // Quả pháo bay lên từ đáy.
      final riseStart = b.start - _rise;
      if (t >= riseStart && t < b.start) {
        final k = Curves.easeOut.transform((t - riseStart) / _rise);
        final from = Offset(center.dx, size.height * .95);
        final head = Offset.lerp(from, center, k)!;
        paint
          ..color = b.color.withValues(alpha: .9)
          ..strokeWidth = 2.4;
        canvas.drawLine(Offset.lerp(from, center, (k - .25).clamp(0, 1))!, head, paint);
        continue;
      }
      final local = (t - b.start) / _life;
      if (local < 0 || local > 1) continue;
      final spread = Curves.easeOutCubic.transform(local);
      final fade = (1 - local).clamp(0.0, 1.0);
      final gravity = local * local * reach * .55;
      // Chớp sáng lúc nổ.
      if (local < .18) {
        paint
          ..color = Colors.white.withValues(alpha: (1 - local / .18) * .55)
          ..style = PaintingStyle.fill;
        canvas.drawCircle(center, 10 + 30 * local, paint);
      }
      for (final (angle, speed) in b.sparks) {
        final dir = Offset(math.cos(angle), math.sin(angle));
        final head = center + dir * (reach * speed * spread) + Offset(0, gravity);
        final tail = center + dir * (reach * speed * (spread * .72)) + Offset(0, gravity * .8);
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2 * fade + .6
          ..color = b.color.withValues(alpha: fade);
        canvas.drawLine(tail, head, paint);
        // Đốm lấp lánh ở đầu tia.
        if ((angle * 10).floor().isEven) {
          paint
            ..style = PaintingStyle.fill
            ..color = Colors.white.withValues(alpha: fade * .85);
          canvas.drawCircle(head, 1.5, paint);
        }
      }
    }

    // Giấy màu rơi.
    for (final c in confetti) {
      final local = (t - c.delay) / (1 - c.delay);
      if (local <= 0) continue;
      final y = -20 + local * c.speed * (size.height + 40);
      if (y > size.height + 20) continue;
      final x = c.x * size.width + math.sin(c.phase + local * 9) * c.sway;
      final fade = local > .8 ? (1 - local) / .2 : 1.0;
      paint
        ..style = PaintingStyle.fill
        ..color = c.color.withValues(alpha: fade.clamp(0.0, 1.0));
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(c.phase + local * c.spin);
      // Lật quanh trục ngang: chiều cao co giãn như tờ giấy xoay.
      final h = c.size * .5 * (0.35 + 0.65 * math.cos(local * c.spin * 3).abs());
      canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: c.size, height: h),
              const Radius.circular(1.5)),
          paint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_FireworksPainter old) => old.t != t;
}
