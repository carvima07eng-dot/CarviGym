import 'package:flutter/material.dart';
import '../../config/theme.dart';
import 'pressable.dart';

class GradientButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool loading;
  final Gradient gradient;
  final double height;

  const GradientButton({
    super.key, required this.label, this.icon, this.onPressed, this.loading = false,
    this.gradient = AppTheme.brandGradient, this.height = 56,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !loading;
    return Pressable(
      onTap: enabled ? onPressed : null,
      child: AnimatedOpacity(
        opacity: enabled ? 1 : 0.55,
        duration: const Duration(milliseconds: 200),
        child: Container(
          height: height,
          decoration: BoxDecoration(
            gradient: gradient,
            borderRadius: BorderRadius.circular(18),
            boxShadow: [BoxShadow(color: AppTheme.primary.withValues(alpha: enabled ? 0.35 : 0),
              blurRadius: 24, offset: const Offset(0, 10))],
          ),
          alignment: Alignment.center,
          child: loading
            ? const SizedBox(width: 22, height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
            : Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: FittedBox(fit: BoxFit.scaleDown, child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (icon != null) ...[Icon(icon, color: Colors.white, size: 22), const SizedBox(width: 10)],
                  Text(label, style: const TextStyle(color: Colors.white, fontSize: 16,
                    fontWeight: FontWeight.w700, letterSpacing: 0.3)),
                ])),
              ),
        ),
      ),
    );
  }
}
