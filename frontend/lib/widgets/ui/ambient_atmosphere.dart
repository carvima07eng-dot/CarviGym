import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../config/theme.dart';

/// Zero-ticker atmospheric dual-radial ambient glow tinted by [BrandTheme].
///
/// Designed to sit full-bleed behind `SafeArea` and scroll views without
/// allocating any animation tickers or blocking hit-testing.
///
/// Can be used either as a wrapper (`HeroAtmosphere(child: ...)`) or standalone
/// inside a `Stack` (`const Positioned.fill(child: HeroAtmosphere())`).
class HeroAtmosphere extends StatelessWidget {
  final Widget? child;
  final double height;
  final double intensity;
  final Color? primaryColor;
  final Color? secondaryColor;

  const HeroAtmosphere({
    super.key,
    this.child,
    this.height = 340,
    this.intensity = 1.0,
    this.primaryColor,
    this.secondaryColor,
  });

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final safeHeight = height.isFinite ? math.max(0.0, height) : 340.0;
    final safeIntensity = intensity.isFinite ? intensity.clamp(0.0, 1.5) : 1.0;
    final primary = primaryColor ?? brand.primary;
    final secondary = secondaryColor ?? brand.secondary;

    final glowLayer = IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          isComplex: true,
          willChange: false,
          painter: _HeroAtmospherePainter(
            primary: primary,
            secondary: secondary,
            glowHeight: safeHeight,
            intensity: safeIntensity,
          ),
          child: const SizedBox.expand(),
        ),
      ),
    );

    if (child == null) {
      return glowLayer;
    }

    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(child: glowLayer),
        child!,
      ],
    );
  }
}

class _HeroAtmospherePainter extends CustomPainter {
  final Color primary;
  final Color secondary;
  final double glowHeight;
  final double intensity;

  const _HeroAtmospherePainter({
    required this.primary,
    required this.secondary,
    required this.glowHeight,
    required this.intensity,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0 || glowHeight <= 0 || intensity <= 0) {
      return;
    }

    final effectiveHeight = math.min(size.height, glowHeight);
    final primaryAlpha = (0.22 * intensity).clamp(0.0, 1.0);
    final secondaryAlpha = (0.14 * intensity).clamp(0.0, 1.0);

    // Top-left primary ambient bloom
    final leftCenter = Offset(size.width * 0.14, effectiveHeight * 0.12);
    final leftRadius = math.max(size.width * 0.72, effectiveHeight * 0.92);
    final leftRect = Rect.fromCircle(center: leftCenter, radius: leftRadius);
    canvas.drawRect(
      Offset.zero & Size(size.width, math.min(size.height, effectiveHeight * 1.45)),
      Paint()
        ..shader = RadialGradient(
          colors: [
            primary.withValues(alpha: primaryAlpha),
            primary.withValues(alpha: primaryAlpha * 0.30),
            Colors.transparent,
          ],
          stops: const [0.0, 0.45, 1.0],
        ).createShader(leftRect),
    );

    // Top-right secondary ambient bloom
    final rightCenter = Offset(size.width * 0.88, effectiveHeight * 0.10);
    final rightRadius = math.max(size.width * 0.62, effectiveHeight * 0.85);
    final rightRect = Rect.fromCircle(center: rightCenter, radius: rightRadius);
    canvas.drawRect(
      Offset.zero & Size(size.width, math.min(size.height, effectiveHeight * 1.45)),
      Paint()
        ..shader = RadialGradient(
          colors: [
            secondary.withValues(alpha: secondaryAlpha),
            secondary.withValues(alpha: secondaryAlpha * 0.28),
            Colors.transparent,
          ],
          stops: const [0.0, 0.48, 1.0],
        ).createShader(rightRect),
    );

    // Subtle top obsidian highlight veil to unify the dual blooms
    final topVeilRect = Offset.zero & Size(size.width, math.min(size.height, 96));
    canvas.drawRect(
      topVeilRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: (0.03 * intensity).clamp(0.0, 1.0)),
            Colors.transparent,
          ],
        ).createShader(topVeilRect),
    );
  }

  @override
  bool shouldRepaint(_HeroAtmospherePainter oldDelegate) =>
      oldDelegate.primary != primary ||
      oldDelegate.secondary != secondary ||
      oldDelegate.glowHeight != glowHeight ||
      oldDelegate.intensity != intensity;
}
