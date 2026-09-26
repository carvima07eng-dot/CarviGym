import 'package:flutter/material.dart';
import '../../config/theme.dart';
import 'pressable.dart';

class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final Gradient? gradient;
  final Color? glow;
  final VoidCallback? onTap;
  final double radius;

  const AppCard({
    super.key, required this.child, this.padding = const EdgeInsets.all(18),
    this.margin = const EdgeInsets.only(bottom: 14), this.gradient, this.glow, this.onTap,
    this.radius = 22,
  });

  @override
  Widget build(BuildContext context) {
    final card = Container(
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(
        color: gradient == null ? AppTheme.card : null,
        gradient: gradient,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: glow?.withValues(alpha: 0.45) ?? AppTheme.border),
        boxShadow: glow == null ? null : [
          BoxShadow(color: glow!.withValues(alpha: 0.22), blurRadius: 28, spreadRadius: -4),
        ],
      ),
      child: child,
    );
    return onTap == null ? card : Pressable(onTap: onTap, pressedScale: 0.98, child: card);
  }
}

class SectionHeader extends StatelessWidget {
  final String title;
  final String? action;
  final VoidCallback? onAction;
  const SectionHeader(this.title, {super.key, this.action, this.onAction});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8, bottom: 12),
    child: Row(children: [
      Expanded(child: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
      if (action != null)
        GestureDetector(onTap: onAction,
          child: Text(action!, style: const TextStyle(color: AppTheme.primary,
            fontWeight: FontWeight.w600, fontSize: 13))),
    ]),
  );
}

class GradientIcon extends StatelessWidget {
  final IconData icon;
  final double size;
  final Gradient gradient;
  const GradientIcon(this.icon, {super.key, this.size = 24, this.gradient = AppTheme.brandGradient});

  @override
  Widget build(BuildContext context) => ShaderMask(
    shaderCallback: (r) => gradient.createShader(r),
    child: Icon(icon, size: size, color: Colors.white),
  );
}

class IconBadge extends StatelessWidget {
  final IconData icon;
  final Gradient gradient;
  final double size;
  const IconBadge(this.icon, {super.key, this.gradient = AppTheme.brandGradient, this.size = 44});

  @override
  Widget build(BuildContext context) => Container(
    width: size, height: size,
    decoration: BoxDecoration(gradient: gradient, borderRadius: BorderRadius.circular(size * 0.32)),
    child: Icon(icon, color: Colors.white, size: size * 0.5),
  );
}
