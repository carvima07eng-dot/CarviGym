import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../config/theme.dart';

/// Slowly drifting colour orbs behind hero screens (welcome, login, celebrations).
class AuroraBackground extends StatefulWidget {
  final Widget child;
  final List<Color> colors;
  const AuroraBackground({super.key, required this.child,
    this.colors = const [AppTheme.primary, AppTheme.accent, AppTheme.hot]});

  @override
  State<AuroraBackground> createState() => _AuroraBackgroundState();
}

class _AuroraBackgroundState extends State<AuroraBackground> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(seconds: 18))..repeat();

  @override
  void dispose() { _c.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => Stack(children: [
    const Positioned.fill(child: ColoredBox(color: AppTheme.background)),
    Positioned.fill(child: AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = _c.value * 2 * math.pi;
        final size = MediaQuery.of(context).size;
        Widget orb(Color color, double r, double phase, double ax, double ay, Alignment base) {
          final dx = math.sin(t + phase) * ax;
          final dy = math.cos(t * 0.8 + phase) * ay;
          return Align(
            alignment: Alignment(base.x + dx, base.y + dy),
            child: Container(width: r, height: r,
              decoration: BoxDecoration(shape: BoxShape.circle,
                gradient: RadialGradient(colors: [color.withValues(alpha: 0.42), color.withValues(alpha: 0)]))),
          );
        }
        final w = size.width;
        return Stack(children: [
          orb(widget.colors[0], w * 1.3, 0, 0.35, 0.2, const Alignment(-0.8, -0.8)),
          orb(widget.colors[1], w * 1.1, 2, 0.3, 0.25, const Alignment(0.9, -0.2)),
          orb(widget.colors[2 % widget.colors.length], w * 1.0, 4, 0.25, 0.2, const Alignment(-0.4, 0.9)),
        ]);
      },
    )),
    Positioned.fill(child: widget.child),
  ]);
}
