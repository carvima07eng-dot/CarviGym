import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../config/theme.dart';

/// Bespoke zero-asset obsidian vector illustration presets for empty & error states.
enum EmptyScene {
  workoutBarbell,
  chartCurve,
  communityPulse,
  trophyArena,
  routinePlan,
  searchLens,
  networkOffline,
}

/// Crisp zero-asset vector [CustomPainter] illustration tinted by [BrandTheme].
class EmptyStateIllustration extends StatelessWidget {
  final EmptyScene scene;
  final double size;
  final Color? primaryColor;
  final Color? secondaryColor;

  const EmptyStateIllustration({
    super.key,
    required this.scene,
    this.size = 116,
    this.primaryColor,
    this.secondaryColor,
  });

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final safeSize = size.isFinite ? math.max(32.0, size) : 116.0;
    final isOffline = scene == EmptyScene.networkOffline;
    final primary = primaryColor ?? (isOffline ? AppTheme.error : brand.primary);
    final secondary = secondaryColor ??
        (isOffline ? AppTheme.warning : brand.secondary);

    return ExcludeSemantics(
      child: RepaintBoundary(
        child: SizedBox(
          width: safeSize,
          height: safeSize,
          child: CustomPaint(
            painter: _EmptyScenePainter(
              scene: scene,
              primary: primary,
              secondary: secondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyScenePainter extends CustomPainter {
  final EmptyScene scene;
  final Color primary;
  final Color secondary;

  const _EmptyScenePainter({
    required this.scene,
    required this.primary,
    required this.secondary,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final c = Offset(w / 2, h / 2);
    final r = math.min(w, h) / 2;

    // 1. Ambient outer radial halo
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(
          colors: [
            primary.withValues(alpha: 0.24),
            secondary.withValues(alpha: 0.08),
            Colors.transparent,
          ],
          stops: const [0.0, 0.58, 1.0],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );

    // 2. Subtle orbital ring
    canvas.drawCircle(
      c,
      r * 0.86,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = Colors.white.withValues(alpha: 0.08),
    );

    // 3. Recessed obsidian glass disc with specular rim
    final discRadius = r * 0.70;
    final discRect = Rect.fromCircle(center: c, radius: discRadius);
    canvas.drawCircle(
      c,
      discRadius,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF25253D), AppTheme.card, AppTheme.surface],
        ).createShader(discRect),
    );
    canvas.drawCircle(
      c,
      discRadius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.15
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.22),
            primary.withValues(alpha: 0.24),
            Colors.white.withValues(alpha: 0.04),
          ],
        ).createShader(discRect),
    );

    // 4. Micro accent starlight dots around the rim
    final dotPaintPrimary = Paint()..color = primary.withValues(alpha: 0.72);
    final dotPaintSecondary = Paint()..color = secondary.withValues(alpha: 0.70);
    canvas.drawCircle(Offset(c.dx - r * 0.78, c.dy - r * 0.36), r * 0.032, dotPaintPrimary);
    canvas.drawCircle(Offset(c.dx + r * 0.74, c.dy - r * 0.44), r * 0.026, dotPaintSecondary);
    canvas.drawCircle(Offset(c.dx + r * 0.68, c.dy + r * 0.52), r * 0.022, dotPaintPrimary);

    final accentShader = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [primary, secondary],
    ).createShader(discRect);

    switch (scene) {
      case EmptyScene.workoutBarbell:
        _paintBarbell(canvas, c, discRadius, accentShader);
      case EmptyScene.chartCurve:
        _paintChartCurve(canvas, c, discRadius, accentShader);
      case EmptyScene.communityPulse:
        _paintCommunityPulse(canvas, c, discRadius, accentShader);
      case EmptyScene.trophyArena:
        _paintTrophyArena(canvas, c, discRadius, accentShader);
      case EmptyScene.routinePlan:
        _paintRoutinePlan(canvas, c, discRadius, accentShader);
      case EmptyScene.searchLens:
        _paintSearchLens(canvas, c, discRadius, accentShader);
      case EmptyScene.networkOffline:
        _paintNetworkOffline(canvas, c, discRadius, accentShader);
    }
  }

  void _paintBarbell(Canvas canvas, Offset c, double r, Shader shader) {
    final stroke = math.max(2.0, r * 0.085);
    // Shaft
    canvas.drawLine(
      Offset(c.dx - r * 0.58, c.dy),
      Offset(c.dx + r * 0.58, c.dy),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.85)
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round,
    );

    final plateFill = Paint()..shader = shader;
    final plateInner = Paint()..color = AppTheme.cardHigh;
    final plateRim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = Colors.white.withValues(alpha: 0.24);

    void drawPlate(double xOffset, double width, double height, {bool inner = false}) {
      final rect = Rect.fromCenter(
        center: Offset(c.dx + xOffset, c.dy),
        width: width,
        height: height,
      );
      final rr = RRect.fromRectAndRadius(rect, Radius.circular(width * 0.45));
      canvas.drawRRect(rr, inner ? plateInner : plateFill);
      canvas.drawRRect(rr, plateRim);
    }

    // Outer & inner Olympic plates
    drawPlate(-r * 0.42, r * 0.14, r * 0.54);
    drawPlate(-r * 0.27, r * 0.12, r * 0.38, inner: true);
    drawPlate(r * 0.42, r * 0.14, r * 0.54);
    drawPlate(r * 0.27, r * 0.12, r * 0.38, inner: true);

    // Subtle kinetic arc above bar
    canvas.drawArc(
      Rect.fromCenter(center: Offset(c.dx, c.dy - r * 0.12), width: r * 0.72, height: r * 0.52),
      -math.pi * 0.78,
      math.pi * 0.56,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round
        ..color = secondary.withValues(alpha: 0.55),
    );
  }

  void _paintChartCurve(Canvas canvas, Offset c, double r, Shader shader) {
    final left = c.dx - r * 0.48;
    final right = c.dx + r * 0.48;
    final bottom = c.dy + r * 0.36;
    final top = c.dy - r * 0.36;

    // Subtle horizontal guide lines
    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.10)
      ..strokeWidth = 1.0;
    for (var i = 0; i < 3; i++) {
      final y = bottom - (bottom - top) * (i / 2);
      canvas.drawLine(Offset(left, y), Offset(right, y), gridPaint);
    }

    final p0 = Offset(left, bottom - r * 0.10);
    final p1 = Offset(c.dx - r * 0.12, bottom - r * 0.32);
    final p2 = Offset(c.dx + r * 0.14, c.dy + r * 0.02);
    final p3 = Offset(right, top + r * 0.04);

    final curve = Path()
      ..moveTo(p0.dx, p0.dy)
      ..cubicTo(
        left + r * 0.18,
        p0.dy,
        p1.dx - r * 0.12,
        p1.dy,
        p1.dx,
        p1.dy,
      )
      ..cubicTo(
        p1.dx + r * 0.14,
        p1.dy,
        p2.dx - r * 0.12,
        p2.dy,
        p2.dx,
        p2.dy,
      )
      ..cubicTo(
        p2.dx + r * 0.16,
        p2.dy,
        p3.dx - r * 0.12,
        p3.dy,
        p3.dx,
        p3.dy,
      );

    // Area fill under curve
    final area = Path.from(curve)
      ..lineTo(right, bottom)
      ..lineTo(left, bottom)
      ..close();
    canvas.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            primary.withValues(alpha: 0.30),
            secondary.withValues(alpha: 0.04),
          ],
        ).createShader(Rect.fromLTRB(left, top, right, bottom)),
    );

    canvas.drawPath(
      curve,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(2.2, r * 0.075)
        ..strokeCap = StrokeCap.round
        ..shader = shader,
    );

    // Peak beacon dot
    canvas.drawCircle(p3, r * 0.11, Paint()..color = secondary.withValues(alpha: 0.32));
    canvas.drawCircle(p3, r * 0.06, Paint()..color = Colors.white);
  }

  void _paintCommunityPulse(Canvas canvas, Offset c, double r, Shader shader) {
    // Connecting pulse wave arc
    final pulse = Path()
      ..moveTo(c.dx - r * 0.44, c.dy + r * 0.24)
      ..quadraticBezierTo(c.dx, c.dy - r * 0.18, c.dx + r * 0.44, c.dy + r * 0.24);
    canvas.drawPath(
      pulse,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round
        ..shader = shader,
    );

    // Left & right athlete nodes
    final leftNode = Offset(c.dx - r * 0.28, c.dy - r * 0.10);
    final rightNode = Offset(c.dx + r * 0.28, c.dy - r * 0.10);
    final centerNode = Offset(c.dx, c.dy - r * 0.22);

    canvas.drawCircle(leftNode, r * 0.14, Paint()..color = primary.withValues(alpha: 0.32));
    canvas.drawCircle(
      leftNode,
      r * 0.14,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = primary,
    );

    canvas.drawCircle(rightNode, r * 0.14, Paint()..color = secondary.withValues(alpha: 0.28));
    canvas.drawCircle(
      rightNode,
      r * 0.14,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = secondary,
    );

    // Featured center athlete silhouette
    canvas.drawCircle(centerNode, r * 0.17, Paint()..shader = shader);
    final shoulders = Path()
      ..moveTo(c.dx - r * 0.26, c.dy + r * 0.28)
      ..quadraticBezierTo(c.dx, c.dy + r * 0.02, c.dx + r * 0.26, c.dy + r * 0.28);
    canvas.drawPath(
      shoulders,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(2.4, r * 0.085)
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(alpha: 0.90),
    );
  }

  void _paintTrophyArena(Canvas canvas, Offset c, double r, Shader shader) {
    final stroke = math.max(2.0, r * 0.068);
    // Chalice handles
    final handlePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = secondary.withValues(alpha: 0.78);
    canvas.drawArc(
      Rect.fromCenter(center: Offset(c.dx - r * 0.30, c.dy - r * 0.14), width: r * 0.28, height: r * 0.30),
      math.pi * 0.55,
      math.pi * 0.95,
      false,
      handlePaint,
    );
    canvas.drawArc(
      Rect.fromCenter(center: Offset(c.dx + r * 0.30, c.dy - r * 0.14), width: r * 0.28, height: r * 0.30),
      -math.pi * 0.50,
      math.pi * 0.95,
      false,
      handlePaint,
    );

    // Cup bowl
    final cup = Path()
      ..moveTo(c.dx - r * 0.30, c.dy - r * 0.34)
      ..lineTo(c.dx + r * 0.30, c.dy - r * 0.34)
      ..quadraticBezierTo(c.dx + r * 0.28, c.dy + r * 0.12, c.dx, c.dy + r * 0.16)
      ..quadraticBezierTo(c.dx - r * 0.28, c.dy + r * 0.12, c.dx - r * 0.30, c.dy - r * 0.34)
      ..close();
    canvas.drawPath(cup, Paint()..shader = shader);
    canvas.drawPath(
      cup,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = Colors.white.withValues(alpha: 0.26),
    );

    // Stem & pedestal
    canvas.drawLine(
      Offset(c.dx, c.dy + r * 0.16),
      Offset(c.dx, c.dy + r * 0.34),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.85)
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(c.dx, c.dy + r * 0.38), width: r * 0.44, height: r * 0.11),
        Radius.circular(r * 0.05),
      ),
      Paint()..color = Colors.white.withValues(alpha: 0.88),
    );
  }

  void _paintRoutinePlan(Canvas canvas, Offset c, double r, Shader shader) {
    final cardRect = Rect.fromCenter(center: c, width: r * 0.82, height: r * 0.96);
    final rr = RRect.fromRectAndRadius(cardRect, Radius.circular(r * 0.16));
    canvas.drawRRect(rr, Paint()..color = AppTheme.cardHigh);
    canvas.drawRRect(
      rr,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3
        ..shader = shader,
    );

    final rowYs = [c.dy - r * 0.24, c.dy, c.dy + r * 0.24];
    for (var i = 0; i < rowYs.length; i++) {
      final y = rowYs[i];
      final checkCenter = Offset(c.dx - r * 0.22, y);
      canvas.drawCircle(
        checkCenter,
        r * 0.065,
        Paint()..color = i == 0 ? secondary : primary.withValues(alpha: 0.65),
      );
      canvas.drawLine(
        Offset(c.dx - r * 0.08, y),
        Offset(c.dx + (i == 1 ? r * 0.18 : r * 0.27), y),
        Paint()
          ..color = Colors.white.withValues(alpha: i == 0 ? 0.88 : 0.45)
          ..strokeWidth = math.max(2.0, r * 0.065)
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  void _paintSearchLens(Canvas canvas, Offset c, double r, Shader shader) {
    final lensCenter = Offset(c.dx - r * 0.08, c.dy - r * 0.08);
    final lensRadius = r * 0.34;
    final stroke = math.max(2.4, r * 0.085);

    // Handle
    canvas.drawLine(
      Offset(lensCenter.dx + lensRadius * 0.72, lensCenter.dy + lensRadius * 0.72),
      Offset(c.dx + r * 0.44, c.dy + r * 0.44),
      Paint()
        ..shader = shader
        ..strokeWidth = stroke * 1.2
        ..strokeCap = StrokeCap.round,
    );

    // Glass fill + gradient bezel
    canvas.drawCircle(
      lensCenter,
      lensRadius,
      Paint()..color = primary.withValues(alpha: 0.14),
    );
    canvas.drawCircle(
      lensCenter,
      lensRadius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..shader = shader,
    );

    // Subtle specular arc inside lens
    canvas.drawArc(
      Rect.fromCircle(center: lensCenter, radius: lensRadius * 0.66),
      -math.pi * 0.82,
      math.pi * 0.42,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(alpha: 0.65),
    );
  }

  void _paintNetworkOffline(Canvas canvas, Offset c, double r, Shader shader) {
    final stroke = math.max(2.2, r * 0.075);
    final origin = Offset(c.dx, c.dy + r * 0.26);

    // Concentric signal arcs
    for (final factor in const [0.56, 0.38]) {
      canvas.drawArc(
        Rect.fromCircle(center: origin, radius: r * factor),
        -math.pi * 0.78,
        math.pi * 0.56,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round
          ..color = Colors.white.withValues(alpha: 0.35),
      );
    }

    // Center beacon dot
    canvas.drawCircle(origin, r * 0.075, Paint()..shader = shader);

    // Diagonal offline slash
    canvas.drawLine(
      Offset(c.dx - r * 0.36, c.dy - r * 0.34),
      Offset(c.dx + r * 0.36, c.dy + r * 0.34),
      Paint()
        ..shader = shader
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_EmptyScenePainter oldDelegate) =>
      oldDelegate.scene != scene ||
      oldDelegate.primary != primary ||
      oldDelegate.secondary != secondary;
}
