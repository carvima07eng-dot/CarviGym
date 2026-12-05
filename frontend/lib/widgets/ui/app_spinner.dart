import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../config/theme.dart';

/// Custom-painted obsidian gradient sweep spinner with rounded caps.
///
/// Uses ZERO `CircularProgressIndicator` widgets internally and renders a
/// crisp static `0.72` arc with zero running tickers whenever
/// `MediaQuery.disableAnimationsOf(context)` is `true`.
class AppSpinner extends StatefulWidget {
  final double size;
  final double strokeWidth;
  final Color? color;
  final List<Color>? colors;
  final Color? trackColor;
  final Duration period;
  final String? semanticLabel;

  const AppSpinner({
    super.key,
    this.size = 24,
    this.strokeWidth = 2.6,
    this.color,
    this.colors,
    this.trackColor,
    this.period = const Duration(milliseconds: 950),
    this.semanticLabel,
  });

  @override
  State<AppSpinner> createState() => _AppSpinnerState();
}

class _AppSpinnerState extends State<AppSpinner>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  bool _animationsDisabled = false;

  static const Duration _defaultPeriod = Duration(milliseconds: 950);
  static const double _sweepFraction = 0.72;

  Duration get _safePeriod =>
      widget.period > Duration.zero ? widget.period : _defaultPeriod;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disabled = MediaQuery.disableAnimationsOf(context);
    if (disabled) {
      _animationsDisabled = true;
      _controller?.stop();
    } else {
      _animationsDisabled = false;
      _controller ??= AnimationController(
        vsync: this,
        duration: _safePeriod,
      );
      if (!_controller!.isAnimating) {
        _controller!.repeat();
      }
    }
  }

  @override
  void didUpdateWidget(covariant AppSpinner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.period != widget.period && _controller != null) {
      _controller!.duration = _safePeriod;
      if (!_animationsDisabled) {
        _controller!.repeat();
      }
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  List<Color> _resolveArcColors(BrandTheme brand) {
    if (widget.colors != null && widget.colors!.isNotEmpty) {
      final first = widget.colors!.first;
      return [
        first.withValues(alpha: 0.08),
        ...widget.colors!,
      ];
    }
    if (widget.color != null) {
      final c = widget.color!;
      return [
        c.withValues(alpha: 0.10),
        c.withValues(alpha: 0.55),
        c,
      ];
    }
    return [
      brand.primary.withValues(alpha: 0.08),
      brand.primary,
      brand.secondary,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final safeSize = widget.size.isFinite ? math.max(0.0, widget.size) : 24.0;
    final safeStroke = widget.strokeWidth.isFinite
        ? math.max(0.0, widget.strokeWidth)
        : 2.6;
    final arcColors = _resolveArcColors(brand);
    final effectiveTrack = widget.trackColor ??
        (widget.color ?? brand.primary).withValues(alpha: 0.16);

    Widget paintSpinner(double progress) {
      return SizedBox(
        width: safeSize,
        height: safeSize,
        child: CustomPaint(
          painter: _AppSpinnerPainter(
            angle: -math.pi / 2 + progress * math.pi * 2,
            sweepFraction: _sweepFraction,
            strokeWidth: safeStroke,
            colors: arcColors,
            trackColor: effectiveTrack,
          ),
        ),
      );
    }

    final Widget spinner = (_animationsDisabled || _controller == null)
        ? paintSpinner(0.0)
        : AnimatedBuilder(
            animation: _controller!,
            builder: (_, __) => paintSpinner(_controller!.value),
          );

    return Semantics(
      label: widget.semanticLabel ?? 'Cargando',
      child: spinner,
    );
  }
}

class _AppSpinnerPainter extends CustomPainter {
  final double angle;
  final double sweepFraction;
  final double strokeWidth;
  final List<Color> colors;
  final Color trackColor;

  const _AppSpinnerPainter({
    required this.angle,
    required this.sweepFraction,
    required this.strokeWidth,
    required this.colors,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0 || strokeWidth <= 0) return;
    final minSide = math.min(size.width, size.height);
    final maxStroke = minSide * 0.45;
    if (maxStroke <= 0) return;
    final effectiveStroke = math.min(strokeWidth, maxStroke);
    final radius = (minSide - effectiveStroke) / 2;
    if (radius <= 0) return;

    final center = Offset(size.width / 2, size.height / 2);
    final rect = Rect.fromCircle(center: center, radius: radius);

    // Subtle recessed track ring
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = effectiveStroke
        ..color = trackColor,
    );

    final sweepAngle = math.pi * 2 * sweepFraction.clamp(0.05, 0.95);
    // Center the SweepGradient wrap seam in the middle of the open gap so round
    // caps never cross the 0 / 2*pi discontinuity at any size/stroke ratio.
    final pad = (math.pi * 2 - sweepAngle) * 0.5;
    final endAngle = pad + sweepAngle;

    final arcPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = effectiveStroke
      ..strokeCap = StrokeCap.round
      ..shader = SweepGradient(
        colors: colors,
        startAngle: pad,
        endAngle: endAngle,
        tileMode: TileMode.clamp,
        transform: GradientRotation(angle - pad),
      ).createShader(Rect.fromCircle(center: center, radius: minSide / 2));

    canvas.drawArc(rect, angle, sweepAngle, false, arcPaint);
  }

  @override
  bool shouldRepaint(_AppSpinnerPainter oldDelegate) =>
      oldDelegate.angle != angle ||
      oldDelegate.sweepFraction != sweepFraction ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.trackColor != trackColor ||
      !listEquals(oldDelegate.colors, colors);
}
