import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart';
import '../config/ranks.dart';
import '../config/theme.dart';

/// Front and back sculpted 2D anatomical body silhouettes with all 15 CarviGym muscle
/// groups tinted by rank tier or recovery color, with desktop hover highlighting.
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

class _BodyView extends StatefulWidget {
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
  State<_BodyView> createState() => _BodyViewState();
}

class _BodyViewState extends State<_BodyView> {
  String? _hovered;

  String? _hitMuscle(
    Offset localPosition,
    double scale,
    double dx,
    List<_Muscle> muscles,
  ) {
    if (scale <= 0) return null;
    final p = Offset(
      (localPosition.dx - dx) / scale,
      localPosition.dy / scale,
    );
    for (final m in muscles.reversed) {
      if (m.path.contains(p)) return m.code;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final viewLabel = widget.front ? 'FRONTAL' : 'POSTERIOR';
    final semanticLabel = widget.front
        ? 'Mapa anatómico 2D frontal'
        : 'Mapa anatómico 2D posterior';
    return Semantics(
      label: semanticLabel,
      hint: widget.onTap != null
          ? 'Toca un grupo muscular para inspeccionarlo'
          : null,
      button: widget.onTap != null,
      child: Column(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, c) {
                final scale = (c.maxHeight / 400).clamp(0.0, c.maxWidth / 200);
                final dx = (c.maxWidth - 200 * scale) / 2;
                final muscles = widget.front ? _frontMuscles : _backMuscles;
                return MouseRegion(
                  cursor: widget.onTap != null
                      ? SystemMouseCursors.click
                      : MouseCursor.defer,
                  onHover: (event) {
                    final hit = _hitMuscle(event.localPosition, scale, dx, muscles);
                    if (hit != _hovered) {
                      setState(() => _hovered = hit);
                    }
                  },
                  onExit: (_) {
                    if (_hovered != null) {
                      setState(() => _hovered = null);
                    }
                  },
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: widget.onTap == null
                        ? null
                        : (d) {
                            final hit = _hitMuscle(d.localPosition, scale, dx, muscles);
                            if (hit != null) {
                              AppTheme.tap();
                              widget.onTap!(hit);
                            }
                          },
                    child: CustomPaint(
                      size: Size(c.maxWidth, c.maxHeight),
                      painter: _BodyPainter(
                        muscles: muscles,
                        ranks: widget.ranks,
                        colors: widget.colors,
                        highlighted: widget.highlighted,
                        hovered: _hovered,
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
  final String? hovered;
  final double scale;
  final double dx;

  _BodyPainter({
    required this.muscles,
    required this.ranks,
    this.colors,
    this.highlighted,
    this.hovered,
    required this.scale,
    required this.dx,
  });

  static const _untrained = Color(0xFF2C2C46);

  static T? _lookupMuscle<T>(Map<String, T>? map, String code) {
    if (map == null) return null;
    final direct = map[code];
    if (direct != null) return direct;
    final norm = code.trim().toUpperCase();
    if (norm == 'QUADRICEPS') return map['QUADS'] ?? map['QUADRICEPS'];
    if (norm == 'QUADS') return map['QUADRICEPS'] ?? map['QUADS'];
    if (norm == 'LOWER_BACK') return map['LOWER_BACK'] ?? map['BACK'];
    return map[norm];
  }

  static bool _matchesCode(String? target, String code) {
    if (target == null) return false;
    final t = target.trim().toUpperCase();
    final c = code.trim().toUpperCase();
    if (t == c) return true;
    if (t == 'QUADS' && c == 'QUADRICEPS') return true;
    if (t == 'QUADRICEPS' && c == 'QUADS') return true;
    return false;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (scale <= 0 || size.isEmpty) return;
    canvas.save();
    canvas.translate(dx, 0);
    canvas.scale(scale);

    // Sculpted athletic silhouette with subtle metallic rim depth.
    final base = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF252740), Color(0xFF1A1C30)],
      ).createShader(const Rect.fromLTWH(20, 4, 160, 392));
    canvas.drawPath(_silhouette, base);
    canvas.drawPath(
      _silhouette,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = AppTheme.border.withValues(alpha: 0.7),
    );

    final outline = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeJoin = StrokeJoin.round
      ..color = AppTheme.background;

    for (final m in muscles) {
      final rank = _lookupMuscle(ranks, m.code);
      final color = _lookupMuscle(colors, m.code);
      final bounds = m.path.getBounds();
      final isHighlighted = _matchesCode(highlighted, m.code);
      final isHovered = _matchesCode(hovered, m.code);
      final fill = Paint();
      if (colors != null) {
        final baseCol = color ?? _untrained;
        fill.shader = LinearGradient(
          colors: [
            Color.lerp(baseCol, Colors.white, isHovered ? 0.30 : 0.18)!,
            baseCol,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ).createShader(bounds);
      } else if (rank == null) {
        fill.color = isHovered ? Color.lerp(_untrained, Colors.white, 0.16)! : _untrained;
      } else {
        fill.shader = RankInfo.of(rank).style.gradient.createShader(bounds);
      }

      if (isHighlighted || isHovered) {
        canvas.drawPath(
          m.path,
          Paint()
            ..color = (isHighlighted ? Colors.white : AppTheme.accent)
                .withValues(alpha: isHighlighted ? 0.38 : 0.28)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
        );
      }
      canvas.drawPath(m.path, fill);
      canvas.drawPath(m.path, outline);

      if (isHovered || isHighlighted) {
        canvas.drawPath(
          m.path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = isHighlighted ? 1.8 : 1.35
            ..strokeJoin = StrokeJoin.round
            ..color = isHighlighted
                ? Colors.white.withValues(alpha: 0.85)
                : AppTheme.accent.withValues(alpha: 0.80),
        );
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BodyPainter old) =>
      !mapEquals(old.ranks, ranks) ||
      !mapEquals(old.colors, colors) ||
      old.highlighted != highlighted ||
      old.hovered != hovered ||
      old.scale != scale ||
      old.dx != dx ||
      old.muscles != muscles;
}

// ---------------------------------------------------------------------------
// Sculpted Multi-Cubic-Bezier Geometry (200 x 400 design space, centred on x = 100)

Path _mirror(Path p) => p.transform(
      (Matrix4.identity()
            ..translateByDouble(200, 0, 0, 1)
            ..scaleByDouble(-1, 1, 1, 1))
          .storage,
    );

Path _pair(Path left) => Path()
  ..addPath(left, Offset.zero)
  ..addPath(_mirror(left), Offset.zero);

/// Sculpted heroic-proportioned athletic full-body outline built as ONE continuous
/// symmetric closed cubic-Bezier contour (eliminating any vertical midline stroke seam).
final Path _silhouette = () {
  const start = Offset(100, 8);
  // Left half cubic segments (c1, c2, end) from crown (100, 8) to inner-thigh apex (100, 212).
  const leftCubics = <(Offset, Offset, Offset)>[
    // Cranium crown -> jawline -> athletic neck
    (Offset(84, 8), Offset(79, 20), Offset(80, 34)),
    (Offset(81, 44), Offset(87, 52), Offset(91, 55)),
    (Offset(90, 62), Offset(88, 66), Offset(82, 70)),
    // Trapezius slope -> rounded deltoid cap -> upper arm & forearm -> closed fist
    (Offset(71, 73), Offset(57, 77), Offset(50, 88)),
    (Offset(44, 98), Offset(43, 114), Offset(41, 134)),
    (Offset(38, 152), Offset(34, 172), Offset(37, 192)),
    (Offset(36, 201), Offset(39, 212), Offset(46, 213)),
    (Offset(52, 213), Offset(54, 202), Offset(53, 192)),
    (Offset(57, 174), Offset(60, 156), Offset(61, 140)),
    (Offset(65, 132), Offset(68, 118), Offset(70, 108)),
    // V-taper lats -> chiseled waist -> iliac hip -> vastus lateralis sweep -> knee -> calf -> boot
    (Offset(71, 128), Offset(72, 154), Offset(76, 174)),
    (Offset(72, 192), Offset(68, 224), Offset(72, 258)),
    (Offset(75, 278), Offset(77, 294), Offset(77, 306)),
    (Offset(72, 324), Offset(71, 346), Offset(76, 368)),
    (Offset(77, 376), Offset(72, 386), Offset(73, 392)),
    (Offset(76, 396), Offset(91, 396), Offset(95, 391)),
    (Offset(96, 384), Offset(93, 374), Offset(93, 366)),
    (Offset(96, 344), Offset(97, 322), Offset(95, 304)),
    (Offset(98, 286), Offset(100, 250), Offset(100, 212)),
  ];

  Offset mirrorX(Offset p) => Offset(200.0 - p.dx, p.dy);

  final path = Path()..moveTo(start.dx, start.dy);
  for (final (c1, c2, end) in leftCubics) {
    path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, end.dx, end.dy);
  }
  for (var i = leftCubics.length - 1; i >= 0; i--) {
    final (c1, c2, _) = leftCubics[i];
    final prev = i == 0 ? start : leftCubics[i - 1].$3;
    final mc1 = mirrorX(c2);
    final mc2 = mirrorX(c1);
    final mEnd = mirrorX(prev);
    path.cubicTo(mc1.dx, mc1.dy, mc2.dx, mc2.dy, mEnd.dx, mEnd.dy);
  }
  path.close();
  return path;
}();

final List<_Muscle> _frontMuscles = [
  _Muscle(
    'TRAPS',
    _pair(
      Path()
        ..moveTo(91, 58)
        ..cubicTo(86, 65, 76, 71, 69, 76)
        ..cubicTo(77, 77, 86, 76, 93, 74)
        ..close(),
    ),
  ),
  _Muscle(
    'SHOULDERS',
    _pair(
      Path()
        ..moveTo(72, 76)
        ..cubicTo(57, 76, 48, 86, 48, 99)
        ..cubicTo(50, 108, 60, 109, 69, 103)
        ..cubicTo(73, 95, 75, 84, 72, 76)
        ..close(),
    ),
  ),
  _Muscle(
    'CHEST',
    _pair(
      Path()
        ..moveTo(99, 78)
        ..cubicTo(90, 77, 80, 78, 73, 83)
        ..cubicTo(68, 91, 70, 104, 76, 111)
        ..cubicTo(84, 116, 94, 115, 99, 111)
        ..close(),
    ),
  ),
  _Muscle(
    'BICEPS',
    _pair(
      Path()
        ..moveTo(50, 105)
        ..cubicTo(44, 116, 44, 134, 48, 146)
        ..cubicTo(54, 147, 60, 142, 62, 132)
        ..cubicTo(64, 120, 62, 109, 57, 104)
        ..close(),
    ),
  ),
  _Muscle(
    'FOREARMS',
    _pair(
      Path()
        ..moveTo(46, 148)
        ..cubicTo(39, 162, 37, 178, 40, 193)
        ..lineTo(50, 193)
        ..cubicTo(56, 178, 59, 163, 57, 148)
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
      ..addRRect(RRect.fromLTRBR(89, 148, 99, 161, const Radius.circular(4)))
      ..addRRect(RRect.fromLTRBR(101, 148, 111, 161, const Radius.circular(4)))
      ..addRRect(RRect.fromLTRBR(91, 164, 109, 185, const Radius.circular(8))),
  ),
  _Muscle(
    'CORE',
    _pair(
      Path()
        ..moveTo(86, 115)
        ..cubicTo(81, 112, 75, 112, 72, 116)
        ..cubicTo(71, 138, 73, 162, 79, 179)
        ..lineTo(88, 185)
        ..cubicTo(86, 162, 86, 136, 86, 115)
        ..close(),
    ),
  ),
  _Muscle(
    'QUADRICEPS',
    _pair(
      Path()
        ..moveTo(76, 196)
        ..cubicTo(68, 224, 69, 260, 77, 293)
        ..cubicTo(83, 297, 92, 296, 96, 289)
        ..cubicTo(100, 260, 100, 226, 98, 200)
        ..close(),
    ),
  ),
  _Muscle(
    'CALVES',
    _pair(
      Path()
        ..moveTo(77, 312)
        ..cubicTo(72, 330, 73, 352, 79, 369)
        ..lineTo(89, 369)
        ..cubicTo(94, 352, 95, 330, 91, 312)
        ..close(),
    ),
  ),
];

final List<_Muscle> _backMuscles = [
  _Muscle(
    'TRAPS',
    Path()
      ..moveTo(100, 56)
      ..cubicTo(88, 66, 76, 72, 71, 78)
      ..cubicTo(84, 88, 92, 104, 100, 124)
      ..cubicTo(108, 104, 116, 88, 129, 78)
      ..cubicTo(124, 72, 112, 66, 100, 56)
      ..close(),
  ),
  _Muscle(
    'SHOULDERS',
    _pair(
      Path()
        ..moveTo(72, 76)
        ..cubicTo(57, 76, 48, 86, 48, 99)
        ..cubicTo(50, 108, 60, 109, 69, 103)
        ..cubicTo(73, 95, 75, 84, 72, 76)
        ..close(),
    ),
  ),
  _Muscle(
    'LATS',
    _pair(
      Path()
        ..moveTo(94, 106)
        ..cubicTo(86, 96, 77, 92, 71, 96)
        ..cubicTo(68, 116, 72, 136, 80, 146)
        ..lineTo(85, 146)
        ..cubicTo(85, 136, 85, 124, 86, 115)
        ..close(),
    ),
  ),
  _Muscle(
    'BACK',
    _pair(
      Path()
        ..moveTo(99, 104)
        ..cubicTo(93, 104, 88, 108, 86, 116)
        ..cubicTo(86, 128, 87, 138, 90, 146)
        ..lineTo(99, 146)
        ..close(),
    ),
  ),
  _Muscle(
    'LOWER_BACK',
    _pair(
      Path()
        ..moveTo(99, 148)
        ..lineTo(86, 148)
        ..cubicTo(84, 160, 85, 174, 90, 184)
        ..lineTo(99, 184)
        ..close(),
    ),
  ),
  _Muscle(
    'TRICEPS',
    _pair(
      Path()
        ..moveTo(50, 104)
        ..cubicTo(44, 116, 43, 134, 48, 146)
        ..cubicTo(55, 147, 61, 142, 62, 130)
        ..cubicTo(64, 118, 61, 108, 56, 103)
        ..close(),
    ),
  ),
  _Muscle(
    'FOREARMS',
    _pair(
      Path()
        ..moveTo(46, 148)
        ..cubicTo(39, 162, 37, 178, 40, 193)
        ..lineTo(50, 193)
        ..cubicTo(56, 178, 59, 163, 57, 148)
        ..close(),
    ),
  ),
  _Muscle(
    'GLUTES',
    _pair(
      Path()
        ..moveTo(99, 186)
        ..cubicTo(88, 184, 77, 188, 74, 199)
        ..cubicTo(73, 212, 81, 221, 93, 220)
        ..cubicTo(97, 218, 99, 212, 99, 204)
        ..close(),
    ),
  ),
  _Muscle(
    'HAMSTRINGS',
    _pair(
      Path()
        ..moveTo(76, 220)
        ..cubicTo(70, 246, 72, 272, 78, 293)
        ..lineTo(95, 293)
        ..cubicTo(99, 270, 99, 244, 97, 220)
        ..close(),
    ),
  ),
  _Muscle(
    'CALVES',
    _pair(
      Path()
        ..moveTo(77, 310)
        ..cubicTo(71, 326, 72, 348, 79, 366)
        ..cubicTo(83, 371, 89, 371, 91, 364)
        ..cubicTo(96, 346, 97, 326, 92, 310)
        ..close(),
    ),
  ),
];
