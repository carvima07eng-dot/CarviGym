import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../config/ranks.dart';
import '../../config/theme.dart';

/// Hexagonal tier emblem with the division numeral, e.g. a silver hexagon with "III".
class RankEmblem extends StatelessWidget {
  final String rankCode;
  final double size;
  final bool glow;
  final bool locked;

  const RankEmblem(this.rankCode, {super.key, this.size = 48, this.glow = true, this.locked = false});

  /// WCAG AA compliant foreground color for tier emblems based on the metallic gradient stops.
  static Color foregroundFor(TierStyle style) => pickOnGradient(style.colors);

  @override
  Widget build(BuildContext context) {
    final info = RankInfo.of(rankCode);
    final style = info.style;
    final foreground = foregroundFor(style);
    final isDarkFg = foreground == AppTheme.background;
    final numeralShadow = Shadow(
      color: isDarkFg
          ? Colors.white.withValues(alpha: 0.28)
          : Colors.black.withValues(alpha: 0.45),
      offset: Offset(0, isDarkFg ? 0.6 : 1.0),
      blurRadius: isDarkFg ? 1.0 : 2.5,
    );
    return SizedBox(
      width: size, height: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: glow && !locked
            ? [BoxShadow(color: style.glow.withValues(alpha: 0.45), blurRadius: size * 0.45)]
            : null,
        ),
        child: CustomPaint(
          painter: _HexPainter(
            locked ? const [AppTheme.cardHigh, AppTheme.surface] : style.colors,
            glossy: !locked,
          ),
          child: Center(child: locked
            ? Icon(Icons.lock, size: size * 0.36, color: AppTheme.textSecondary)
            : info.division == 0
              ? Icon(
                  info.tier == RankTier.elite ? Icons.auto_awesome : Icons.diamond,
                  size: size * 0.42,
                  color: foreground,
                  shadows: [numeralShadow],
                )
              : Text(
                  info.numeral,
                  style: AppTheme.display(size * 0.36, color: foreground).copyWith(
                    shadows: [numeralShadow],
                  ),
                )),
        ),
      ),
    );
  }
}

class _HexPainter extends CustomPainter {
  final List<Color> colors;
  final bool glossy;
  _HexPainter(this.colors, {this.glossy = true});

  Path _hex(Rect r) {
    final c = r.center;
    final radius = r.shortestSide / 2;
    final path = Path();
    for (var i = 0; i < 6; i++) {
      final a = math.pi / 3 * i - math.pi / 2;
      final p = Offset(c.dx + radius * math.cos(a), c.dy + radius * math.sin(a));
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    return path..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final outer = Offset.zero & size;
    canvas.drawPath(_hex(outer), Paint()
      ..shader = LinearGradient(colors: colors, begin: Alignment.topLeft, end: Alignment.bottomRight)
          .createShader(outer));
    final inner = outer.deflate(size.width * 0.12);
    canvas.drawPath(_hex(inner), Paint()
      ..shader = LinearGradient(
          colors: [colors.last.withValues(alpha: 0.95), colors.first.withValues(alpha: 0.75)],
          begin: Alignment.topLeft, end: Alignment.bottomRight)
          .createShader(inner));
    // Top-left shine on unlocked metallic tiers
    if (glossy) {
      canvas.drawPath(_hex(inner), Paint()
        ..shader = LinearGradient(
            colors: [Colors.white.withValues(alpha: 0.35), Colors.transparent],
            begin: Alignment.topLeft, end: Alignment.center)
            .createShader(inner));
    }
  }

  @override
  bool shouldRepaint(_HexPainter old) => old.colors != colors || old.glossy != glossy;
}

/// Horizontal bar showing progress from the current rank to the next one.
class RankProgressBar extends StatelessWidget {
  final String rankCode;
  final int points;
  const RankProgressBar({super.key, required this.rankCode, required this.points});

  @override
  Widget build(BuildContext context) {
    final info = RankInfo.of(rankCode);
    final next = info.next;
    final progress = next == null ? 1.0
        : ((points - info.minPoints) / (next.minPoints - info.minPoints)).clamp(0.0, 1.0);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: progress),
        duration: const Duration(milliseconds: 900), curve: Curves.easeOutCubic,
        builder: (_, v, __) => ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Stack(children: [
            Container(height: 8, color: AppTheme.surface),
            FractionallySizedBox(widthFactor: v, child: Container(height: 8,
              decoration: BoxDecoration(gradient: info.style.gradient))),
          ]),
        ),
      ),
      const SizedBox(height: 6),
      Text(next == null ? 'Rango máximo alcanzado'
          : '$points / ${next.minPoints} pts · siguiente: ${next.label}',
        style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
    ]);
  }
}
