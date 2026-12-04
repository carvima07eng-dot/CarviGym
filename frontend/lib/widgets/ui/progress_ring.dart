import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../config/theme.dart';

class ProgressRing extends StatelessWidget {
  final double value; // 0..1
  final double size;
  final double stroke;
  final Gradient? gradient;
  final Widget? child;

  const ProgressRing({
    super.key,
    required this.value,
    this.size = 120,
    this.stroke = 12,
    this.gradient,
    this.child,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveGradient = gradient ?? BrandTheme.of(context).brandGradient;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value.clamp(0.0, 1.0)),
      duration: const Duration(milliseconds: 1100),
      curve: Curves.easeOutCubic,
      builder: (_, v, __) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _RingPainter(v, stroke, effectiveGradient),
          child: Center(child: child),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double value;
  final double stroke;
  final Gradient gradient;
  _RingPainter(this.value, this.stroke, this.gradient);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final arcRect = rect.deflate(stroke / 2);
    canvas.drawArc(
      arcRect,
      0,
      math.pi * 2,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = AppTheme.surface,
    );
    if (value <= 0) return;
    final colors =
        gradient.colors.length >= 2 ? gradient.colors : AppTheme.brandGradient.colors;
    canvas.drawArc(
      arcRect,
      -math.pi / 2,
      math.pi * 2 * value,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..shader = SweepGradient(
          colors: colors,
          startAngle: 0,
          endAngle: math.pi * 2,
          transform: const GradientRotation(-math.pi / 2),
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.value != value || old.stroke != stroke || old.gradient != gradient;
}

class AnimatedCount extends StatelessWidget {
  final double value;
  final int decimals;
  final TextStyle style;
  final String suffix;
  const AnimatedCount(
    this.value, {
    super.key,
    this.decimals = 0,
    required this.style,
    this.suffix = '',
  });

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: value),
        duration: const Duration(milliseconds: 1000),
        curve: Curves.easeOutCubic,
        builder: (_, v, __) => Text('${v.toStringAsFixed(decimals)}$suffix', style: style),
      );
}
