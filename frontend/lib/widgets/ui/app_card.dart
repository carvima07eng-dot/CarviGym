import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../config/theme.dart';
import 'pressable.dart';

/// Visual elevation and obsidian glass treatment for [AppCard].
enum AppCardVariant {
  /// Default elevated obsidian card with subtle top-edge specular hairline.
  standard,

  /// Translucent obsidian glass surface with heightened specular sheen.
  glass,

  /// Flagship hero surface tinted with [BrandTheme.heroGradient] and glow.
  hero,

  /// Quiet low-contrast surface for secondary groups and nested tiles.
  subtle,
}

class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final Gradient? gradient;
  final Color? glow;
  final VoidCallback? onTap;
  final double radius;
  final AppCardVariant variant;
  final bool highlight;
  final Color? borderColor;

  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.margin = const EdgeInsets.only(bottom: 14),
    this.gradient,
    this.glow,
    this.onTap,
    this.radius = 22,
    this.variant = AppCardVariant.standard,
    this.highlight = false,
    this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final isElevatedGlow = glow != null || highlight || variant == AppCardVariant.hero;
    final effectiveGlow = glow ?? brand.primary;
    final borderWidth = isElevatedGlow ? 1.2 : 1.0;

    final LinearGradient borderGradient;
    if (borderColor != null) {
      borderGradient = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          borderColor!.withValues(alpha: 0.55),
          borderColor!.withValues(alpha: 0.14),
        ],
      );
    } else if (isElevatedGlow) {
      final topTint = Color.lerp(Colors.white, effectiveGlow, 0.72) ?? effectiveGlow;
      borderGradient = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          topTint.withValues(alpha: variant == AppCardVariant.hero ? 0.62 : 0.52),
          effectiveGlow.withValues(alpha: 0.14),
        ],
      );
    } else {
      final (topAlpha, bottomAlpha) = switch (variant) {
        AppCardVariant.glass => (0.14, 0.03),
        AppCardVariant.subtle => (0.07, 0.015),
        AppCardVariant.standard || AppCardVariant.hero => (0.10, 0.02),
      };
      borderGradient = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.white.withValues(alpha: topAlpha),
          Colors.white.withValues(alpha: bottomAlpha),
        ],
      );
    }

    final Gradient? effectiveSurfaceGradient;
    final Color? effectiveSurfaceColor;
    if (gradient != null) {
      effectiveSurfaceGradient = gradient;
      effectiveSurfaceColor = null;
    } else {
      switch (variant) {
        case AppCardVariant.standard:
          effectiveSurfaceGradient = const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF1F1F33), AppTheme.card],
          );
          effectiveSurfaceColor = null;
        case AppCardVariant.glass:
          effectiveSurfaceGradient = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              AppTheme.cardHigh.withValues(alpha: 0.80),
              AppTheme.card.withValues(alpha: 0.66),
              AppTheme.surface.withValues(alpha: 0.78),
            ],
          );
          effectiveSurfaceColor = null;
        case AppCardVariant.hero:
          effectiveSurfaceGradient = brand.heroGradient;
          effectiveSurfaceColor = null;
        case AppCardVariant.subtle:
          effectiveSurfaceGradient = null;
          effectiveSurfaceColor = AppTheme.surface.withValues(alpha: 0.88);
      }
    }

    final List<BoxShadow>? shadows;
    if (isElevatedGlow) {
      shadows = [
        BoxShadow(
          color: effectiveGlow.withValues(
            alpha: variant == AppCardVariant.hero ? 0.28 : 0.22,
          ),
          blurRadius: variant == AppCardVariant.hero ? 32 : 28,
          spreadRadius: -4,
          offset: const Offset(0, 8),
        ),
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.36),
          blurRadius: 20,
          offset: const Offset(0, 10),
        ),
      ];
    } else if (variant == AppCardVariant.glass) {
      shadows = [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.30),
          blurRadius: 22,
          offset: const Offset(0, 10),
        ),
      ];
    } else if (variant == AppCardVariant.standard) {
      shadows = [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.22),
          blurRadius: 16,
          offset: const Offset(0, 6),
        ),
      ];
    } else {
      shadows = null;
    }

    final card = Container(
      margin: margin,
      decoration: BoxDecoration(
        color: effectiveSurfaceColor,
        gradient: effectiveSurfaceGradient,
        borderRadius: BorderRadius.circular(radius),
        boxShadow: shadows,
      ),
      child: CustomPaint(
        foregroundPainter: _SpecularBorderPainter(
          radius: radius,
          strokeWidth: borderWidth,
          gradient: borderGradient,
        ),
        child: Padding(
          padding: padding,
          child: child,
        ),
      ),
    );

    return onTap == null
        ? card
        : Pressable(onTap: onTap, pressedScale: 0.98, child: card);
  }
}

class _SpecularBorderPainter extends CustomPainter {
  final double radius;
  final double strokeWidth;
  final Gradient gradient;

  const _SpecularBorderPainter({
    required this.radius,
    required this.strokeWidth,
    required this.gradient,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0 || strokeWidth <= 0) return;
    final rect = Offset.zero & size;
    final inset = strokeWidth / 2;
    final innerW = math.max(0.0, size.width - strokeWidth);
    final innerH = math.max(0.0, size.height - strokeWidth);
    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(inset, inset, innerW, innerH),
      Radius.circular(math.max(0.0, radius - inset)),
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..shader = gradient.createShader(rect);
    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(_SpecularBorderPainter oldDelegate) =>
      oldDelegate.radius != radius ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.gradient != gradient;
}

class SectionHeader extends StatelessWidget {
  final String title;
  final String? action;
  final VoidCallback? onAction;
  final String? subtitle;
  final IconData? icon;

  const SectionHeader(
    this.title, {
    super.key,
    this.action,
    this.onAction,
    this.subtitle,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 18, color: brand.primary),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 17.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.25,
                    height: 1.2,
                    color: AppTheme.textPrimary,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: AppTheme.textSecondary,
                      height: 1.25,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (action != null && onAction != null) ...[
            const SizedBox(width: 10),
            Pressable(
              onTap: onAction,
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 10),
                decoration: BoxDecoration(
                  color: brand.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: brand.primary.withValues(alpha: 0.25),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      action!,
                      style: TextStyle(
                        color: brand.primary,
                        fontWeight: FontWeight.w600,
                        fontSize: 12.5,
                        letterSpacing: 0.1,
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 16,
                      color: brand.primary,
                    ),
                  ],
                ),
              ),
            ),
          ] else if (action != null) ...[
            const SizedBox(width: 10),
            Text(
              action!,
              style: const TextStyle(
                color: AppTheme.textSecondary,
                fontWeight: FontWeight.w500,
                fontSize: 12.5,
                letterSpacing: 0.1,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class GradientIcon extends StatelessWidget {
  final IconData icon;
  final double size;
  final Gradient? gradient;
  const GradientIcon(this.icon, {super.key, this.size = 24, this.gradient});

  @override
  Widget build(BuildContext context) {
    final effectiveGradient = gradient ?? BrandTheme.of(context).brandGradient;
    return ShaderMask(
      shaderCallback: (r) => effectiveGradient.createShader(r),
      child: Icon(icon, size: size, color: Colors.white),
    );
  }
}

class IconBadge extends StatelessWidget {
  final IconData icon;
  final Gradient? gradient;
  final double size;
  const IconBadge(this.icon, {super.key, this.gradient, this.size = 44});

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final effectiveGradient = gradient ?? brand.brandGradient;
    final foreground = gradient == null
        ? brand.onBrandGradient
        : pickOnGradient(gradient!.colors);
    final glowColor = gradient == null
        ? brand.primary
        : (gradient!.colors.isNotEmpty ? gradient!.colors.first : brand.primary);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: effectiveGradient,
        borderRadius: BorderRadius.circular(size * 0.32),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.18),
          width: 0.8,
        ),
        boxShadow: [
          BoxShadow(
            color: glowColor.withValues(alpha: 0.28),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Icon(icon, color: foreground, size: size * 0.5),
    );
  }
}
