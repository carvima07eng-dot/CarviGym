import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../config/theme.dart';

/// Smoothly animates numeric KPI transitions with crisp tabular figures
/// (`FontFeature.tabularFigures()`) so digits never jitter horizontally.
class AnimatedCounter extends StatelessWidget {
  final double value;
  final double? begin;
  final int decimals;
  final String Function(double value)? formatter;
  final String prefix;
  final String suffix;
  final TextStyle? style;
  final Duration duration;
  final Curve curve;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;

  const AnimatedCounter({
    super.key,
    required this.value,
    this.begin,
    this.decimals = 0,
    this.formatter,
    this.prefix = '',
    this.suffix = '',
    this.style,
    this.duration = const Duration(milliseconds: 850),
    this.curve = Curves.easeOutCubic,
    this.textAlign,
    this.maxLines = 1,
    this.overflow,
  });

  @override
  Widget build(BuildContext context) {
    final safeEnd = value.isFinite ? value : 0.0;
    final safeBegin = (begin != null && begin!.isFinite) ? begin! : 0.0;
    final safeDecimals = decimals.clamp(0, 20);
    final safeDuration = duration < Duration.zero ? Duration.zero : duration;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    final baseStyle = style ?? DefaultTextStyle.of(context).style;
    final mergedFeatures = <FontFeature>[
      ...?baseStyle.fontFeatures,
      const FontFeature.tabularFigures(),
    ];
    final tabularStyle = baseStyle.copyWith(fontFeatures: mergedFeatures);

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: safeBegin, end: safeEnd),
      duration: disableAnimations ? Duration.zero : safeDuration,
      curve: curve,
      builder: (_, current, __) {
        String formatted;
        if (formatter != null) {
          formatted = formatter!(current);
        } else {
          formatted = current.toStringAsFixed(safeDecimals);
          if (formatted.startsWith('-') && double.tryParse(formatted) == 0.0) {
            formatted = formatted.substring(1);
          }
        }
        return Text(
          '$prefix$formatted$suffix',
          style: tabularStyle,
          textAlign: textAlign,
          maxLines: maxLines,
          overflow: overflow,
        );
      },
    );
  }
}

/// Sleek rounded gradient progress bar tinted by [BrandTheme.of(context)]
/// with an optional specular glowing tip dot.
class AnimatedProgressBar extends StatelessWidget {
  final double value;
  final double height;
  final Gradient? gradient;
  final Color? color;
  final Color? trackColor;
  final bool showGlowDot;
  final double? borderRadius;
  final Duration duration;
  final Curve curve;
  final String? semanticLabel;

  const AnimatedProgressBar({
    super.key,
    required this.value,
    this.height = 8,
    this.gradient,
    this.color,
    this.trackColor,
    this.showGlowDot = true,
    this.borderRadius,
    this.duration = const Duration(milliseconds: 750),
    this.curve = Curves.easeOutCubic,
    this.semanticLabel,
  });

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final safeValue = value.isFinite ? value.clamp(0.0, 1.0) : 0.0;
    final safeDuration = duration < Duration.zero ? Duration.zero : duration;
    final effectiveHeight = height.clamp(3.0, 28.0);
    final radius = borderRadius ?? effectiveHeight / 2;

    final Gradient effectiveGradient;
    final Color glowColor;
    if (gradient != null) {
      effectiveGradient = gradient!;
      glowColor =
          gradient!.colors.isNotEmpty ? gradient!.colors.last : brand.primary;
    } else if (color != null) {
      final bright = Color.lerp(color!, Colors.white, 0.28) ?? color!;
      effectiveGradient = LinearGradient(
        colors: [color!, bright],
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
      );
      glowColor = color!;
    } else {
      effectiveGradient = brand.brandGradient;
      glowColor = brand.secondary;
    }

    return Semantics(
      label: semanticLabel,
      value: '${(safeValue * 100).round()}%',
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0.0, end: safeValue),
        duration: disableAnimations ? Duration.zero : safeDuration,
        curve: curve,
        builder: (_, animatedValue, __) {
          return LayoutBuilder(
            builder: (_, constraints) {
              final maxWidth = constraints.maxWidth.isFinite
                  ? constraints.maxWidth
                  : 160.0;
              final fillWidth = (maxWidth * animatedValue).clamp(0.0, maxWidth);
              final dotSize = math.min(effectiveHeight + 3.0, 14.0);
              final trackBoxHeight = math.max(effectiveHeight, dotSize);
              final dotLeft = (fillWidth - dotSize * 0.5)
                  .clamp(0.0, math.max(0.0, maxWidth - dotSize))
                  .toDouble();

              return SizedBox(
                width: maxWidth,
                height: trackBoxHeight,
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.centerLeft,
                  children: [
                    // Recessed obsidian track
                    Container(
                      width: maxWidth,
                      height: effectiveHeight,
                      decoration: BoxDecoration(
                        color: trackColor ?? AppTheme.surface,
                        borderRadius: BorderRadius.circular(radius),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.06),
                          width: 0.8,
                        ),
                      ),
                    ),
                    // Animated gradient fill
                    if (fillWidth > 0)
                      Container(
                        width: fillWidth,
                        height: effectiveHeight,
                        decoration: BoxDecoration(
                          gradient: effectiveGradient,
                          borderRadius: BorderRadius.circular(radius),
                          boxShadow: [
                            BoxShadow(
                              color: glowColor.withValues(alpha: 0.36),
                              blurRadius: 10,
                              offset: const Offset(0, 1),
                            ),
                          ],
                        ),
                      ),
                    // Specular glowing tip dot
                    if (showGlowDot && animatedValue > 0.02 && maxWidth >= dotSize)
                      Positioned(
                        left: dotLeft,
                        child: Container(
                          width: dotSize,
                          height: dotSize,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white,
                            border: Border.all(
                              color: glowColor,
                              width: 2,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: glowColor.withValues(alpha: 0.75),
                                blurRadius: 10,
                                spreadRadius: 1,
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}
