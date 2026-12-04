import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart';
import '../config/ranks.dart';
import '../config/theme.dart';

/// Front and back body silhouettes with each muscle group tinted by its rank tier.
/// Shapes are drawn on a 200x400 design canvas and scaled to fit.
class BodyMap extends StatelessWidget {
  /// Muscle group code (backend MuscleGroup) -> rank code, e.g. {'CHEST': 'SILVER_3'}.
  final Map<String, String> ranks;
  final String? highlighted;
  final ValueChanged<String>? onMuscleTap;
  final double height;

  /// When given, paints each muscle with this colour instead of its rank (e.g. recovery mode).
  final Map<String, Color>? colors;

  const BodyMap({
    super.key,
    required this.ranks,
    this.highlighted,
    this.onMuscleTap,
    this.height = 300,
    this.colors,
  });

  @override
  Widget build(BuildContext context) => SizedBox(
        height: height,
        child: Row(
          children: [
            Expanded(
              child: _BodyView(
                front: true,
                ranks: ranks,
                colors: colors,
                highlighted: highlighted,
                onTap: onMuscleTap,
              ),
            ),
            Expanded(
              child: _BodyView(
                front: false,
                ranks: ranks,
                colors: colors,
                highlighted: highlighted,
                onTap: onMuscleTap,
              ),
            ),
          ],
        ),
      );
}

class _BodyView extends StatelessWidget {
  final bool front;
  final Map<String, String> ranks;
  final Map<String, Color>? colors;
  final String? highlighted;
  final ValueChanged<String>? onTap;

  const _BodyView({
    required this.front,
    required this.ranks,
    this.colors,
    this.highlighted,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final viewLabel = front ? 'FRONTAL' : 'POSTERIOR';
    final semanticLabel = front
        ? 'Mapa anatómico 2D frontal'
        : 'Mapa anatómico 2D posterior';
    return Semantics(
      label: semanticLabel,
      hint: onTap != null ? 'Toca un grupo muscular para inspeccionarlo' : null,
      button: onTap != null,
      child: Column(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, c) {
                final scale = (c.maxHeight / 400).clamp(0.0, c.maxWidth / 200);
                final dx = (c.maxWidth - 200 * scale) / 2;
                final muscles = front ? _frontMuscles : _backMuscles;
                return MouseRegion(
                  cursor: onTap != null
                      ? SystemMouseCursors.click
                      : MouseCursor.defer,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: onTap == null
                        ? null
                        : (d) {
                            if (scale <= 0) return;
                            final p = Offset(
                              (d.localPosition.dx - dx) / scale,
                              d.localPosition.dy / scale,
                            );
                            for (final m in muscles.reversed) {
                              if (m.path.contains(p)) {
                                AppTheme.tap();
                                onTap!(m.code);
                                return;
                              }
                            }
                          },
                    child: CustomPaint(
                      size: Size(c.maxWidth, c.maxHeight),
                      painter: _BodyPainter(
                        muscles: muscles,
                        ranks: ranks,
                        colors: colors,
                        highlighted: highlighted,
                        scale: scale,
                        dx: dx,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 6),
          Text(
            viewLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.label,
          ),
        ],
      ),
    );
  }
}

class _Muscle {
  final String code;
  final Path path;
  const _Muscle(this.code, this.path);
}

class _BodyPainter extends CustomPainter {
  final List<_Muscle> muscles;
  final Map<String, String> ranks;
  final Map<String, Color>? colors;
  final String? highlighted;
  final double scale;
  final double dx;

  _BodyPainter({
    required this.muscles,
    required this.ranks,
    this.colors,
    this.highlighted,
    required this.scale,
    required this.dx,
  });

  static const _untrained = Color(0xFF2C2C46);

  @override
  void paint(Canvas canvas, Size size) {
    if (scale <= 0 || size.isEmpty) return;
    canvas.save();
    canvas.translate(dx, 0);
    canvas.scale(scale);

    final base = Paint()..color = AppTheme.cardHigh;
    canvas.drawPath(_silhouette, base);

    final outline = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..color = AppTheme.background;
    for (final m in muscles) {
      final rank = ranks[m.code];
      final color = colors?[m.code];
      final bounds = m.path.getBounds();
      final fill = Paint();
      if (colors != null) {
        fill.shader = LinearGradient(
          colors: [
            Color.lerp(color ?? _untrained, Colors.white, 0.18)!,
            color ?? _untrained,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ).createShader(bounds);
      } else if (rank == null) {
        fill.color = _untrained;
      } else {
        fill.shader = RankInfo.of(rank).style.gradient.createShader(bounds);
      }
      if (m.code == highlighted) {
        canvas.drawPath(
          m.path,
          Paint()
            ..color = Colors.white.withValues(alpha: 0.35)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
        );
      }
      canvas.drawPath(m.path, fill);
      canvas.drawPath(m.path, outline);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BodyPainter old) =>
      !mapEquals(old.ranks, ranks) ||
      !mapEquals(old.colors, colors) ||
      old.highlighted != highlighted ||
      old.scale != scale ||
      old.dx != dx ||
      old.muscles != muscles;
}

// ---------------------------------------------------------------------------
// Geometry (200 x 400 design space, body centred on x = 100)

Path _mirror(Path p) => p.transform(
      (Matrix4.identity()
            ..translateByDouble(200, 0, 0, 1)
            ..scaleByDouble(-1, 1, 1, 1))
          .storage,
    );

Path _pair(Path left) => Path()
  ..addPath(left, Offset.zero)
  ..addPath(_mirror(left), Offset.zero);

Path _oval(double cx, double cy, double rx, double ry) => Path()
  ..addOval(
    Rect.fromCenter(center: Offset(cx, cy), width: rx * 2, height: ry * 2),
  );

final Path _silhouette = () {
  final p = Path()
    ..addOval(
      Rect.fromCenter(center: const Offset(100, 30), width: 40, height: 48),
    )
    ..addRRect(RRect.fromLTRBR(90, 48, 110, 72, const Radius.circular(6)))
    // torso
    ..addRRect(RRect.fromLTRBR(70, 70, 130, 200, const Radius.circular(26)));
  final leftLimbs = Path()
    ..addOval(
      Rect.fromCenter(center: const Offset(62, 88), width: 34, height: 30),
    )
    ..addRRect(RRect.fromLTRBR(40, 96, 64, 190, const Radius.circular(12)))
    ..addOval(
      Rect.fromCenter(center: const Offset(44, 200), width: 16, height: 22),
    )
    ..addRRect(RRect.fromLTRBR(74, 190, 100, 300, const Radius.circular(14)))
    ..addRRect(RRect.fromLTRBR(74, 296, 96, 380, const Radius.circular(12)))
    ..addOval(
      Rect.fromCenter(center: const Offset(85, 388), width: 24, height: 12),
    );
  return Path()
    ..addPath(p, Offset.zero)
    ..addPath(_pair(leftLimbs), Offset.zero);
}();

final List<_Muscle> _frontMuscles = [
  _Muscle(
    'TRAPS',
    _pair(
      Path()
        ..moveTo(90, 62)
        ..lineTo(74, 76)
        ..lineTo(92, 74)
        ..close(),
    ),
  ),
  _Muscle('SHOULDERS', _pair(_oval(62, 88, 15, 14))),
  _Muscle(
    'CHEST',
    _pair(
      Path()
        ..moveTo(99, 78)
        ..lineTo(82, 78)
        ..quadraticBezierTo(70, 82, 74, 98)
        ..quadraticBezierTo(80, 114, 99, 112)
        ..close(),
    ),
  ),
  _Muscle('BICEPS', _pair(_oval(52, 124, 9, 20))),
  _Muscle(
    'FOREARMS',
    _pair(
      Path()
        ..moveTo(44, 146)
        ..quadraticBezierTo(38, 170, 42, 190)
        ..lineTo(52, 190)
        ..quadraticBezierTo(58, 168, 56, 146)
        ..close(),
    ),
  ),
  _Muscle(
    'ABS',
    Path()
      ..addRRect(RRect.fromLTRBR(88, 116, 99, 129, const Radius.circular(4)))
      ..addRRect(RRect.fromLTRBR(101, 116, 112, 129, const Radius.circular(4)))
      ..addRRect(RRect.fromLTRBR(88, 132, 99, 145, const Radius.circular(4)))
      ..addRRect(RRect.fromLTRBR(101, 132, 112, 145, const Radius.circular(4)))
      ..addRRect(RRect.fromLTRBR(88, 148, 99, 161, const Radius.circular(4)))
      ..addRRect(RRect.fromLTRBR(101, 148, 112, 161, const Radius.circular(4)))
      ..addRRect(RRect.fromLTRBR(90, 164, 110, 184, const Radius.circular(8))),
  ),
  _Muscle(
    'CORE',
    _pair(
      Path()
        ..moveTo(86, 116)
        ..lineTo(75, 112)
        ..quadraticBezierTo(71, 142, 78, 176)
        ..lineTo(87, 184)
        ..close(),
    ),
  ),
  _Muscle(
    'QUADRICEPS',
    _pair(
      Path()
        ..moveTo(77, 200)
        ..quadraticBezierTo(70, 246, 78, 290)
        ..lineTo(96, 290)
        ..quadraticBezierTo(101, 246, 99, 202)
        ..close(),
    ),
  ),
  _Muscle(
    'CALVES',
    _pair(
      Path()
        ..moveTo(77, 312)
        ..quadraticBezierTo(73, 338, 80, 366)
        ..lineTo(88, 366)
        ..quadraticBezierTo(92, 338, 89, 312)
        ..close(),
    ),
  ),
];

final List<_Muscle> _backMuscles = [
  _Muscle(
    'TRAPS',
    Path()
      ..moveTo(100, 54)
      ..lineTo(76, 76)
      ..quadraticBezierTo(90, 90, 100, 124)
      ..quadraticBezierTo(110, 90, 124, 76)
      ..close(),
  ),
  _Muscle('SHOULDERS', _pair(_oval(62, 88, 15, 14))),
  _Muscle(
    'LATS',
    _pair(
      Path()
        ..moveTo(96, 102)
        ..lineTo(76, 92)
        ..quadraticBezierTo(70, 124, 84, 156)
        ..lineTo(97, 146)
        ..close(),
    ),
  ),
  _Muscle(
    'BACK',
    Path()
      ..addRRect(RRect.fromLTRBR(87, 134, 113, 180, const Radius.circular(10))),
  ),
  _Muscle('TRICEPS', _pair(_oval(52, 122, 9, 21))),
  _Muscle(
    'FOREARMS',
    _pair(
      Path()
        ..moveTo(44, 146)
        ..quadraticBezierTo(38, 170, 42, 190)
        ..lineTo(52, 190)
        ..quadraticBezierTo(58, 168, 56, 146)
        ..close(),
    ),
  ),
  _Muscle('GLUTES', _pair(_oval(88, 198, 13, 15))),
  _Muscle(
    'HAMSTRINGS',
    _pair(
      Path()
        ..moveTo(78, 216)
        ..quadraticBezierTo(72, 254, 79, 290)
        ..lineTo(96, 290)
        ..quadraticBezierTo(100, 254, 98, 216)
        ..close(),
    ),
  ),
  _Muscle('CALVES', _pair(_oval(85, 334, 10, 24))),
];
