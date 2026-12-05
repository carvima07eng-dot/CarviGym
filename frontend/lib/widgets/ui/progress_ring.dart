import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../config/theme.dart';
import 'animated_counter.dart';

/// Apple Watch / Whoop-grade circular progress ring with seamless 12-o'clock
/// sweep gradient, recessed obsidian track, soft outer bloom, specular
/// leading-tip dot, live [BrandTheme] integration, and reduced-motion support.
class ProgressRing extends StatelessWidget {
  final double value; // 0..1
  final double size;
  final double stroke;
  final Gradient? gradient;
  final List<Color>? colors;
  final Color? color;
  final Color? trackColor;
  final Duration duration;
  final bool showGlowDot;
  final Widget? child;

  const ProgressRing({
    super.key,
    required this.value,
    this.size = 120,
    this.stroke = 12,
    this.gradient,
    this.colors,
    this.color,
    this.trackColor,
    this.duration = const Duration(milliseconds: 600),
    this.showGlowDot = true,
    this.child,
  });

  List<Color> _resolveColors(BrandTheme brand) {
    if (colors != null && colors!.isNotEmpty) {
      if (colors!.length >= 2) return colors!;
      final single = colors!.first;
      return [single, Color.lerp(single, Colors.white, 0.28) ?? single];
    }
    if (gradient != null && gradient!.colors.isNotEmpty) {
      if (gradient!.colors.length >= 2) return gradient!.colors;
      final single = gradient!.colors.first;
      return [single, Color.lerp(single, Colors.white, 0.28) ?? single];
    }
    if (color != null) {
      return [color!, Color.lerp(color!, Colors.white, 0.28) ?? color!];
    }
    final brandColors = brand.brandGradient.colors;
    if (brandColors.length >= 2) return brandColors;
    return [brand.primary, brand.secondary];
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final safeValue = value.isFinite ? value.clamp(0.0, 1.0) : 0.0;
    final safeSize = size.isFinite ? math.max(0.0, size) : 0.0;
    final safeStroke = stroke.isFinite ? math.max(0.0, stroke) : 0.0;
    final safeDuration = duration < Duration.zero ? Duration.zero : duration;
    final resolvedColors = _resolveColors(brand);
    final effectiveTrack = trackColor ?? AppTheme.surface;

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(
        begin: disableAnimations ? safeValue : 0.0,
        end: safeValue,
      ),
      duration: disableAnimations ? Duration.zero : safeDuration,
      curve: Curves.easeOutCubic,
      builder: (_, v, __) => SizedBox(
        width: safeSize,
        height: safeSize,
        child: CustomPaint(
          painter: _RingPainter(
            value: v,
            stroke: safeStroke,
            colors: resolvedColors,
            trackColor: effectiveTrack,
            showGlowDot: showGlowDot,
          ),
          child: child == null
              ? null
              : Padding(
                  padding: EdgeInsets.all(
                    math.min(safeSize / 2, safeStroke + 4.0),
                  ),
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: child,
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double value;
  final double stroke;
  final List<Color> colors;
  final Color trackColor;
  final bool showGlowDot;

  const _RingPainter({
    required this.value,
    required this.stroke,
    required this.colors,
    required this.trackColor,
    required this.showGlowDot,
  });

  static Color _sampleColor(List<Color> stops, double t) {
    if (stops.length == 1) return stops.first;
    final clamped = t.clamp(0.0, 1.0);
    final scaled = clamped * (stops.length - 1);
    final idx = scaled.floor().clamp(0, stops.length - 2);
    final localT = scaled - idx;
    return Color.lerp(stops[idx], stops[idx + 1], localT) ?? stops[idx];
  }

  static List<Color> _sampleRange(List<Color> stops, double startT, double endT) {
    const steps = 8;
    return List<Color>.generate(steps + 1, (i) {
      final t = startT + (endT - startT) * (i / steps);
      return _sampleColor(stops, t);
    });
  }

  void _drawSemicircleCap(
    Canvas canvas, {
    required Offset capCenter,
    required double capRadius,
    required double startAngle,
    required Color color,
    required double overlapRad,
    MaskFilter? maskFilter,
    double alphaScale = 1.0,
  }) {
    if (capRadius <= 0) return;
    final c = alphaScale >= 0.999
        ? color
        : color.withValues(alpha: (color.a * alphaScale).clamp(0.0, 1.0));
    final paint = Paint()
      ..style = PaintingStyle.fill
      ..color = c;
    if (maskFilter != null) {
      paint.maskFilter = maskFilter;
    }
    canvas.drawArc(
      Rect.fromCircle(center: capCenter, radius: capRadius),
      startAngle - overlapRad,
      math.pi + overlapRad * 2,
      false,
      paint,
    );
  }

  void _drawButtGradientArc(
    Canvas canvas, {
    required Rect arcRect,
    required Rect shaderRect,
    required double startAngle,
    required double sweepAngle,
    required List<Color> arcColors,
    required double strokeWidth,
    MaskFilter? maskFilter,
    double alphaScale = 1.0,
  }) {
    if (sweepAngle <= 0.0001) return;
    final shadedColors = alphaScale >= 0.999
        ? arcColors
        : [
            for (final c in arcColors)
              c.withValues(alpha: (c.a * alphaScale).clamp(0.0, 1.0)),
          ];
    // Butt-cap arc segments are always <= pi + 0.02 rad, so padding the shader
    // by 0.5 rad guarantees [0.5, 3.66] stays strictly inside (0, 2*pi) with
    // zero possibility of touching Skia's 0/2*pi SweepGradient wrap seam.
    const pad = 0.5;
    final endAngle = math.min(
      math.pi * 2 - 0.05,
      math.max(pad + 0.005, pad + sweepAngle),
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.butt
      ..shader = SweepGradient(
        colors: shadedColors,
        startAngle: pad,
        endAngle: endAngle,
        tileMode: TileMode.clamp,
        transform: GradientRotation(startAngle - pad),
      ).createShader(shaderRect);
    if (maskFilter != null) {
      paint.maskFilter = maskFilter;
    }
    canvas.drawArc(arcRect, startAngle, sweepAngle, false, paint);
  }

  void _drawRingPass(
    Canvas canvas, {
    required Rect arcRect,
    required Rect shaderRect,
    required Offset center,
    required double radius,
    required double sweep,
    required double strokeWidth,
    required bool drawOverlapShadow,
    required bool antiAliasOverlap,
    MaskFilter? maskFilter,
    double alphaScale = 1.0,
  }) {
    final capRadius = strokeWidth / 2;
    final startCenter = Offset(center.dx, center.dy - radius);
    final headAngle = -math.pi / 2 + sweep;
    final headCenter = Offset(
      center.dx + radius * math.cos(headAngle),
      center.dy + radius * math.sin(headAngle),
    );
    final capOverlap = antiAliasOverlap ? 0.06 : 0.0;

    // 1. Solid start round cap at 12 o'clock (zero SweepGradient wrap seam at ANY stroke/size ratio)
    _drawSemicircleCap(
      canvas,
      capCenter: startCenter,
      capRadius: capRadius,
      startAngle: math.pi / 2,
      color: colors.first,
      overlapRad: capOverlap,
      maskFilter: maskFilter,
      alphaScale: alphaScale,
    );

    if (sweep <= math.pi) {
      _drawButtGradientArc(
        canvas,
        arcRect: arcRect,
        shaderRect: shaderRect,
        startAngle: -math.pi / 2,
        sweepAngle: sweep,
        arcColors: colors,
        strokeWidth: strokeWidth,
        maskFilter: maskFilter,
        alphaScale: alphaScale,
      );
    } else {
      // Split sweeps > 180° into two seamless butt-cap halves meeting cleanly
      // at halfSweep — zero internal round-cap bulge and zero bloom hotspot!
      final halfSweep = sweep * 0.5;
      final joinOverlap = antiAliasOverlap ? 0.008 : 0.0;
      final firstEndT = ((halfSweep + joinOverlap) / sweep).clamp(0.0, 1.0);
      _drawButtGradientArc(
        canvas,
        arcRect: arcRect,
        shaderRect: shaderRect,
        startAngle: -math.pi / 2,
        sweepAngle: halfSweep + joinOverlap,
        arcColors: _sampleRange(colors, 0.0, firstEndT),
        strokeWidth: strokeWidth,
        maskFilter: maskFilter,
        alphaScale: alphaScale,
      );

      if (drawOverlapShadow) {
        canvas.drawCircle(
          headCenter,
          strokeWidth * 0.54,
          Paint()
            ..color = Colors.black.withValues(alpha: 0.34)
            ..maskFilter = MaskFilter.blur(
              BlurStyle.normal,
              math.max(2.0, strokeWidth * 0.35),
            ),
        );
      }

      _drawButtGradientArc(
        canvas,
        arcRect: arcRect,
        shaderRect: shaderRect,
        startAngle: -math.pi / 2 + halfSweep,
        sweepAngle: sweep - halfSweep,
        arcColors: _sampleRange(colors, 0.5, 1.0),
        strokeWidth: strokeWidth,
        maskFilter: maskFilter,
        alphaScale: alphaScale,
      );
    }

    // 2. Solid forward leading round cap at arc head
    _drawSemicircleCap(
      canvas,
      capCenter: headCenter,
      capRadius: capRadius,
      startAngle: headAngle,
      color: colors.last,
      overlapRad: capOverlap,
      maskFilter: maskFilter,
      alphaScale: alphaScale,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final minSide = math.min(size.width, size.height);
    final effectiveStroke = stroke.clamp(0.0, minSide);
    if (effectiveStroke <= 0) return;

    final radius = (minSide - effectiveStroke) / 2;
    if (radius <= 0) return;

    final center = Offset(size.width / 2, size.height / 2);
    final shaderRect = Rect.fromCircle(center: center, radius: minSide / 2);
    final arcRect = Rect.fromCircle(center: center, radius: radius);

    // 1. Recessed obsidian track + subtle specular outer/inner hairlines
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = effectiveStroke
        ..color = trackColor,
    );
    final outerHairlineRadius = radius + effectiveStroke / 2 - 0.4;
    if (outerHairlineRadius > 0) {
      canvas.drawCircle(
        center,
        outerHairlineRadius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8
          ..color = Colors.white.withValues(alpha: 0.07),
      );
    }
    final innerHairlineRadius = radius - effectiveStroke / 2 + 0.5;
    if (innerHairlineRadius > 0.5) {
      canvas.drawCircle(
        center,
        innerHairlineRadius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0
          ..color = Colors.black.withValues(alpha: 0.35),
      );
    }

    final clamped = value.isFinite ? value.clamp(0.0, 1.0) : 0.0;
    if (clamped <= 0.0001 || colors.isEmpty) return;

    final sweep = math.pi * 2 * clamped;
    final halfStroke = effectiveStroke / 2;
    final capAngle = halfStroke >= radius
        ? math.pi / 2
        : math.asin((halfStroke / radius).clamp(0.0, 1.0));
    final nearClosed = sweep > math.pi * 2 - capAngle * 2.5;

    // 2. Soft outer bloom/glow under the active arc (zero overlap double-blending)
    _drawRingPass(
      canvas,
      arcRect: arcRect,
      shaderRect: shaderRect,
      center: center,
      radius: radius,
      sweep: sweep,
      strokeWidth: effectiveStroke * 1.15,
      drawOverlapShadow: false,
      antiAliasOverlap: false,
      maskFilter: MaskFilter.blur(
        BlurStyle.normal,
        math.max(2.5, effectiveStroke * 0.55),
      ),
      alphaScale: 0.34,
    );

    // 3. Sharp seamless active gradient arc
    _drawRingPass(
      canvas,
      arcRect: arcRect,
      shaderRect: shaderRect,
      center: center,
      radius: radius,
      sweep: sweep,
      strokeWidth: effectiveStroke,
      drawOverlapShadow: nearClosed,
      antiAliasOverlap: true,
    );

    // 4. Specular leading-tip dot at the arc head when progress > 0.02
    if (showGlowDot && clamped > 0.02) {
      final headAngle = -math.pi / 2 + sweep;
      final headCenter = Offset(
        center.dx + radius * math.cos(headAngle),
        center.dy + radius * math.sin(headAngle),
      );
      final tipColor = colors.last;
      canvas.drawCircle(
        headCenter,
        math.max(2.0, effectiveStroke * 0.42),
        Paint()
          ..color = tipColor.withValues(alpha: 0.65)
          ..maskFilter = MaskFilter.blur(
            BlurStyle.normal,
            math.max(2.0, effectiveStroke * 0.35),
          ),
      );
      canvas.drawCircle(
        headCenter,
        math.max(1.4, effectiveStroke * 0.24),
        Paint()..color = Colors.white.withValues(alpha: 0.92),
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.value != value ||
      old.stroke != stroke ||
      old.trackColor != trackColor ||
      old.showGlowDot != showGlowDot ||
      !listEquals(old.colors, colors);
}

/// Legacy numeric count-up helper delegating to [AnimatedCounter] for
/// tabular figures (`FontFeature.tabularFigures()`) and reduced-motion safety.
class AnimatedCount extends StatelessWidget {
  final double value;
  final int decimals;
  final TextStyle style;
  final String suffix;
  final Duration duration;

  const AnimatedCount(
    this.value, {
    super.key,
    this.decimals = 0,
    required this.style,
    this.suffix = '',
    this.duration = const Duration(milliseconds: 1000),
  });

  @override
  Widget build(BuildContext context) => AnimatedCounter(
        value: value,
        decimals: decimals,
        style: style,
        suffix: suffix,
        duration: duration,
      );
}
