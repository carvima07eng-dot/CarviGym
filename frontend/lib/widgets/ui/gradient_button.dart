import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../config/theme.dart';
import 'app_spinner.dart';
import 'pressable.dart';

class GradientButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool loading;
  final Gradient? gradient;
  final double height;
  final bool haptic;

  const GradientButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.loading = false,
    this.gradient,
    this.height = 56,
    this.haptic = true,
  });

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final effectiveGradient = gradient ?? brand.brandGradient;
    final foreground = gradient == null
        ? brand.onBrandGradient
        : pickOnGradient(gradient!.colors);
    final shadowColor = gradient == null
        ? brand.primary
        : (gradient!.colors.isNotEmpty ? gradient!.colors.first : brand.primary);
    final enabled = onPressed != null && !loading;
    final safeHeight = height.isFinite ? math.max(0.0, height) : 56.0;
    final borderRadius = BorderRadius.circular(18);

    return Pressable(
      onTap: enabled ? onPressed : null,
      haptic: haptic,
      borderRadius: borderRadius,
      child: AnimatedOpacity(
        opacity: enabled ? 1 : 0.55,
        duration:
            disableAnimations ? Duration.zero : const Duration(milliseconds: 200),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: safeHeight),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              gradient: effectiveGradient,
              borderRadius: borderRadius,
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.22),
                width: 1.0,
              ),
              boxShadow: [
                BoxShadow(
                  color: shadowColor.withValues(alpha: enabled ? 0.35 : 0),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            alignment: Alignment.center,
            child: loading
                ? AppSpinner(
                    size: 22,
                    strokeWidth: 2.5,
                    color: foreground,
                  )
                : FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (icon != null) ...[
                          Icon(icon, color: foreground, size: 22),
                          const SizedBox(width: 10),
                        ],
                        Text(
                          label,
                          style: TextStyle(
                            color: foreground,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
