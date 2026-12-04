import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../config/theme.dart';

/// Slowly drifting colour orbs behind hero screens (welcome, login, celebrations).
/// Caps orb diameter to 900px to avoid excessive GPU overdraw on 1440p+ monitors
/// and pauses automatically when reduced motion / disabled animations are active.
class AuroraBackground extends StatefulWidget {
  final Widget child;
  final List<Color>? colors;
  const AuroraBackground({super.key, required this.child, this.colors});

  @override
  State<AuroraBackground> createState() => _AuroraBackgroundState();
}

class _AuroraBackgroundState extends State<AuroraBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(seconds: 18));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disable = MediaQuery.disableAnimationsOf(context);
    if (disable) {
      if (_c.isAnimating) _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final rawColors = widget.colors;
    final palette = (rawColors == null || rawColors.isEmpty)
        ? [brand.primary, brand.secondary, AppTheme.hot]
        : rawColors;
    return Stack(children: [
      const Positioned.fill(child: ColoredBox(color: AppTheme.background)),
      Positioned.fill(
        child: RepaintBoundary(
          child: AnimatedBuilder(
            animation: _c,
            builder: (context, _) {
              final t = _c.value * 2 * math.pi;
              final size = MediaQuery.sizeOf(context);
              final baseW = math.min(size.width, 900.0);

              Widget orb(
                Color color,
                double r,
                double phase,
                double ax,
                double ay,
                Alignment base,
              ) {
                final clampedR = math.min(r, 900.0);
                final dx = math.sin(t + phase) * ax;
                final dy = math.cos(t + phase) * ay;
                return Align(
                  alignment: Alignment(base.x + dx, base.y + dy),
                  child: Container(
                    width: clampedR,
                    height: clampedR,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          color.withValues(alpha: 0.42),
                          color.withValues(alpha: 0),
                        ],
                      ),
                    ),
                  ),
                );
              }

              return Stack(children: [
                orb(palette[0], baseW * 1.15, 0, 0.35, 0.2, const Alignment(-0.8, -0.8)),
                orb(palette[1 % palette.length], baseW * 1.0, 2, 0.3, 0.25,
                    const Alignment(0.9, -0.2)),
                orb(palette[2 % palette.length], baseW * 0.9, 4, 0.25, 0.2,
                    const Alignment(-0.4, 0.9)),
              ]);
            },
          ),
        ),
      ),
      Positioned.fill(child: widget.child),
    ]);
  }
}
