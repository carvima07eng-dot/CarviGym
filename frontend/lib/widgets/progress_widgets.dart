import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../config/leagues.dart';
import '../config/theme.dart';

/// Shield-shaped badge of a weekly league.
class LeagueEmblem extends StatelessWidget {
  final String league;
  final double size;
  final bool glow;
  final bool locked;
  const LeagueEmblem(
    this.league, {
    super.key,
    this.size = 56,
    this.glow = true,
    this.locked = false,
  });

  @override
  Widget build(BuildContext context) {
    final style = leagueStyle(league);
    final colors = locked ? const [AppTheme.cardHigh, AppTheme.surface] : style.colors;
    return SizedBox(
      width: size,
      height: size * 1.12,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: glow && !locked
              ? [BoxShadow(color: style.glow.withValues(alpha: 0.45), blurRadius: size * 0.5)]
              : null,
        ),
        child: CustomPaint(
          painter: _ShieldPainter(colors),
          child: Padding(
            padding: EdgeInsets.only(bottom: size * 0.12),
            child: Center(
              child: Icon(
                locked ? Icons.lock_rounded : style.icon,
                size: size * 0.42,
                color: locked ? AppTheme.textMuted : Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ShieldPainter extends CustomPainter {
  final List<Color> colors;
  _ShieldPainter(this.colors);

  Path _shield(Rect r) {
    final w = r.width, h = r.height;
    final corner = w * 0.14;
    return Path()
      ..moveTo(r.left + corner, r.top)
      ..lineTo(r.right - corner, r.top)
      ..quadraticBezierTo(r.right, r.top, r.right, r.top + corner)
      ..lineTo(r.right, r.top + h * 0.5)
      ..quadraticBezierTo(r.right, r.top + h * 0.78, r.left + w / 2, r.bottom)
      ..quadraticBezierTo(r.left, r.top + h * 0.78, r.left, r.top + h * 0.5)
      ..lineTo(r.left, r.top + corner)
      ..quadraticBezierTo(r.left, r.top, r.left + corner, r.top)
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final outer = Offset.zero & size;
    canvas.drawPath(
      _shield(outer),
      Paint()
        ..shader = LinearGradient(
          colors: colors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ).createShader(outer),
    );
    final inner = outer.deflate(size.width * 0.1);
    canvas.drawPath(
      _shield(inner),
      Paint()
        ..shader = LinearGradient(
          colors: [colors.last.withValues(alpha: 0.95), colors.first.withValues(alpha: 0.8)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ).createShader(inner),
    );
    canvas.drawPath(
      _shield(inner),
      Paint()
        ..shader = LinearGradient(
          colors: [Colors.white.withValues(alpha: 0.32), Colors.transparent],
          begin: Alignment.topLeft,
          end: Alignment.center,
        ).createShader(inner),
    );
  }

  @override
  bool shouldRepaint(_ShieldPainter old) => !listEquals(old.colors, colors);
}

/// Circular level badge with a gradient rim.
class LevelBadge extends StatelessWidget {
  final int level;
  final double size;
  const LevelBadge(this.level, {super.key, this.size = 52});

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final safeSize = size.isFinite ? math.max(0.0, size) : 52.0;
    final labelSize = math.max(10.0, safeSize * 0.19);
    final numberSize = math.max(16.0, safeSize * 0.42);
    return Container(
      width: safeSize,
      height: safeSize,
      padding: EdgeInsets.all(safeSize * 0.06),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: brand.brandGradient,
        boxShadow: [
          BoxShadow(
            color: brand.primary.withValues(alpha: 0.45),
            blurRadius: safeSize * 0.4,
          ),
        ],
      ),
      child: Container(
        decoration: const BoxDecoration(shape: BoxShape.circle, color: AppTheme.surface),
        alignment: Alignment.center,
        padding: EdgeInsets.all(safeSize * 0.12),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'NIV',
                maxLines: 1,
                style: AppTheme.label.copyWith(fontSize: labelSize, height: 1.05),
              ),
              Text(
                '$level',
                maxLines: 1,
                style: AppTheme.display(numberSize).copyWith(height: 1.0),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Animated XP bar with a moving sheen (honors reduced motion).
class XpBar extends StatelessWidget {
  final double fraction;
  final double from;
  final double height;
  const XpBar(this.fraction, {super.key, this.from = 0, this.height = 10});

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final safeFrom = from.isFinite ? from.clamp(0.0, 1.0) : 0.0;
    final safeFraction = fraction.isFinite ? fraction.clamp(0.0, 1.0) : 0.0;
    final safeHeight = height.isFinite ? height.clamp(0.0, 64.0) : 10.0;

    Widget fill = Container(
      decoration: BoxDecoration(
        gradient: brand.brandGradient,
        borderRadius: BorderRadius.circular(safeHeight),
      ),
    );
    if (!disableAnimations && safeFraction > 0.0) {
      fill = fill
          .animate(onPlay: (c) => c.repeat())
          .shimmer(
            duration: 2200.ms,
            delay: 800.ms,
            color: Colors.white.withValues(alpha: 0.45),
          );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(safeHeight),
      child: SizedBox(
        width: double.infinity,
        height: safeHeight,
        child: Stack(fit: StackFit.expand, children: [
          const ColoredBox(color: AppTheme.cardHigh),
          TweenAnimationBuilder<double>(
            tween: Tween(
              begin: disableAnimations ? safeFraction : safeFrom,
              end: safeFraction,
            ),
            duration: disableAnimations
                ? Duration.zero
                : const Duration(milliseconds: 1200),
            curve: Curves.easeOutCubic,
            child: fill,
            builder: (_, v, child) => FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: v,
              child: child,
            ),
          ),
        ]),
      ),
    );
  }
}
