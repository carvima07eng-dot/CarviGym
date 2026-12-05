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

class AppCard extends StatefulWidget {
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
  final bool haptic;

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
    this.haptic = true,
  });

  @override
  State<AppCard> createState() => _AppCardState();
}

class _AppCardState extends State<AppCard> {
  bool _hovered = false;
  bool _focused = false;

  @override
  void didUpdateWidget(covariant AppCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onTap == null && (_hovered || _focused)) {
      _hovered = false;
      _focused = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final interactive = widget.onTap != null;
    final activeHighlight = interactive && (_hovered || _focused);
    final isElevatedGlow =
        widget.glow != null || widget.highlight || widget.variant == AppCardVariant.hero;
    final effectiveGlow = widget.glow ?? brand.primary;
    final borderWidth = isElevatedGlow ? 1.2 : 1.0;

    final safeRadius = widget.radius.isFinite ? math.max(0.0, widget.radius) : 0.0;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final baseTopAlpha = widget.borderColor != null
        ? 0.55
        : isElevatedGlow
            ? (widget.variant == AppCardVariant.hero ? 0.62 : 0.52)
            : switch (widget.variant) {
                AppCardVariant.glass => 0.14,
                AppCardVariant.subtle => 0.07,
                AppCardVariant.standard || AppCardVariant.hero => 0.10,
              };
    final baseBottomAlpha = widget.borderColor != null || isElevatedGlow
        ? 0.14
        : switch (widget.variant) {
            AppCardVariant.glass => 0.03,
            AppCardVariant.subtle => 0.015,
            AppCardVariant.standard || AppCardVariant.hero => 0.02,
          };

    LinearGradient resolveBorderGradient(double hoverT) {
      if (widget.borderColor != null) {
        final topAlpha = baseTopAlpha + (0.72 - baseTopAlpha) * hoverT;
        final bottomAlpha = baseBottomAlpha + (0.26 - baseBottomAlpha) * hoverT;
        return LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            widget.borderColor!.withValues(alpha: topAlpha),
            widget.borderColor!.withValues(alpha: bottomAlpha),
          ],
        );
      }
      if (isElevatedGlow) {
        final topTint = Color.lerp(Colors.white, effectiveGlow, 0.72) ?? effectiveGlow;
        final hoverTop = math.min(0.84, baseTopAlpha + 0.16);
        final topAlpha = baseTopAlpha + (hoverTop - baseTopAlpha) * hoverT;
        final bottomAlpha = baseBottomAlpha + (0.26 - baseBottomAlpha) * hoverT;
        return LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            topTint.withValues(alpha: topAlpha),
            effectiveGlow.withValues(alpha: bottomAlpha),
          ],
        );
      }
      final restTop = Colors.white.withValues(alpha: baseTopAlpha);
      final activeTop = (Color.lerp(Colors.white, brand.primary, 0.22) ?? Colors.white)
          .withValues(alpha: math.min(0.32, baseTopAlpha + 0.14));
      final restBottom = Colors.white.withValues(alpha: baseBottomAlpha);
      final activeBottom = brand.primary.withValues(alpha: 0.18);
      return LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color.lerp(restTop, activeTop, hoverT) ?? restTop,
          Color.lerp(restBottom, activeBottom, hoverT) ?? restBottom,
        ],
      );
    }

    final Gradient? effectiveSurfaceGradient;
    final Color? effectiveSurfaceColor;
    if (widget.gradient != null) {
      effectiveSurfaceGradient = widget.gradient;
      effectiveSurfaceColor = null;
    } else {
      switch (widget.variant) {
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
            alpha: widget.variant == AppCardVariant.hero ? 0.28 : 0.22,
          ),
          blurRadius: widget.variant == AppCardVariant.hero ? 32 : 28,
          spreadRadius: -4,
          offset: const Offset(0, 8),
        ),
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.36),
          blurRadius: 20,
          offset: const Offset(0, 10),
        ),
      ];
    } else if (widget.variant == AppCardVariant.glass) {
      shadows = [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.30),
          blurRadius: 22,
          offset: const Offset(0, 10),
        ),
      ];
    } else if (widget.variant == AppCardVariant.standard) {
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

    final borderRadius = BorderRadius.circular(safeRadius);

    Widget surface = Container(
      decoration: BoxDecoration(
        color: effectiveSurfaceColor,
        gradient: effectiveSurfaceGradient,
        borderRadius: borderRadius,
        boxShadow: shadows,
      ),
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(
          begin: activeHighlight ? 1.0 : 0.0,
          end: activeHighlight ? 1.0 : 0.0,
        ),
        duration:
            disableAnimations ? Duration.zero : const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        child: Padding(
          padding: widget.padding,
          child: widget.child,
        ),
        builder: (_, hoverT, child) => CustomPaint(
          foregroundPainter: _SpecularBorderPainter(
            radius: safeRadius,
            strokeWidth: borderWidth,
            gradient: resolveBorderGradient(hoverT),
          ),
          child: child,
        ),
      ),
    );

    if (interactive) {
      surface = Pressable(
        onTap: widget.onTap,
        haptic: widget.haptic,
        pressedScale: 0.98,
        borderRadius: borderRadius,
        onHoverChanged: (v) {
          if (_hovered != v) setState(() => _hovered = v);
        },
        onFocusChanged: (v) {
          if (_focused != v) setState(() => _focused = v);
        },
        child: surface,
      );
    }

    if (widget.margin == EdgeInsets.zero) {
      return surface;
    }
    return Padding(padding: widget.margin, child: surface);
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
  final bool haptic;

  const SectionHeader(
    this.title, {
    super.key,
    this.action,
    this.onAction,
    this.subtitle,
    this.icon,
    this.haptic = true,
  });

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final actionTone = brand.primaryText;
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 18, color: actionTone),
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
            Flexible(
              flex: 0,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 168),
                child: Pressable(
                  onTap: onAction,
                  haptic: haptic,
                  borderRadius: BorderRadius.circular(10),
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
                        Flexible(
                          child: Text(
                            action!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: actionTone,
                              fontWeight: FontWeight.w600,
                              fontSize: 12.5,
                              letterSpacing: 0.1,
                            ),
                          ),
                        ),
                        const SizedBox(width: 2),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 16,
                          color: actionTone,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ] else if (action != null) ...[
            const SizedBox(width: 10),
            Flexible(
              flex: 0,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 168),
                child: Text(
                  action!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppTheme.textSecondary,
                    fontWeight: FontWeight.w500,
                    fontSize: 12.5,
                    letterSpacing: 0.1,
                  ),
                ),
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
