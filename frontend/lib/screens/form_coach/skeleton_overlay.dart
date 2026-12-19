part of 'form_scanner_screen.dart';

/// High-performance Pro Biomechanical HUD Skeleton & Bar-Path Painter (v4.0).
///
/// Features:
/// - Renders smoothed `snapshot.smoothedJoints` in 100% lockstep with bar-path.
/// - Segment bones color-coded by biomechanical severity (emerald / amber / crimson).
/// - Translucent protractor joint stress arc (`canvas.drawArc`) at the primary
///   working joint with a dashed target-depth tick.
/// - Velocity-colored neon bar-path ribbon (`PathSample` cyan/emerald -> amber -> crimson)
///   + subtle dashed vertical plumb reference line at `x0` + Rep 1 ghost overlay.
/// - Zero `MaskFilter.blur` and hoisted reusable `Paint` objects.
class _SkeletonOverlayPainter extends CustomPainter {
  final ValueListenable<PoseFrame?> frameListenable;
  final ValueListenable<FormAnalysisSnapshot?> snapshotListenable;
  final FormProfile profile;
  final bool isLiveCamera;
  final Color brandPrimary;

  // Hoisted reusable Paint objects (zero per-frame allocations)
  final Paint _underStrokePaint = Paint()
    ..strokeWidth = 8.5
    ..strokeCap = StrokeCap.round;

  final Paint _bonePaint = Paint()
    ..strokeWidth = 3.4
    ..strokeCap = StrokeCap.round;

  final Paint _barGlowPaint = Paint()..strokeCap = StrokeCap.round;
  final Paint _barPathPaint = Paint()..strokeCap = StrokeCap.round;

  final Paint _ghostPathPaint = Paint()
    ..color = Colors.white.withValues(alpha: 0.22)
    ..strokeWidth = 2.0
    ..strokeCap = StrokeCap.round;

  final Paint _plumbPaint = Paint()
    ..color = AppTheme.accent.withValues(alpha: 0.28)
    ..strokeWidth = 1.2
    ..strokeCap = StrokeCap.round;

  final Paint _arcFillPaint = Paint()..style = PaintingStyle.fill;
  final Paint _arcStrokePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.0
    ..strokeCap = StrokeCap.round;
  final Paint _targetTickPaint = Paint()
    ..color = Colors.white.withValues(alpha: 0.72)
    ..strokeWidth = 1.5
    ..strokeCap = StrokeCap.round;

  final Paint _headFillPaint = Paint()
    ..color = AppTheme.accent.withValues(alpha: 0.16)
    ..style = PaintingStyle.fill;

  final Paint _headStrokePaint = Paint()
    ..color = AppTheme.accent
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.2;

  final Paint _jointHaloPaint = Paint();
  final Paint _jointCorePaint = Paint();
  final Paint _jointCenterPaint = Paint()..color = Colors.white;

  final Paint _pillBgPaint = Paint()
    ..color = Colors.black.withValues(alpha: 0.76);

  final Paint _pillBorderPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.2;

  int? _cachedAngleDeg;
  TextPainter? _cachedTextPainter;
  double? _lastStableSweepSign;

  _SkeletonOverlayPainter({
    required this.frameListenable,
    required this.snapshotListenable,
    required this.profile,
    required this.isLiveCamera,
    required this.brandPrimary,
  }) : super(repaint: Listenable.merge([frameListenable, snapshotListenable]));

  static const _bones = <(JointId, JointId)>[
    (JointId.leftShoulder, JointId.rightShoulder),
    (JointId.leftShoulder, JointId.leftElbow),
    (JointId.leftElbow, JointId.leftWrist),
    (JointId.rightShoulder, JointId.rightElbow),
    (JointId.rightElbow, JointId.rightWrist),
    (JointId.leftShoulder, JointId.leftHip),
    (JointId.rightShoulder, JointId.rightHip),
    (JointId.leftHip, JointId.rightHip),
    (JointId.leftHip, JointId.leftKnee),
    (JointId.leftKnee, JointId.leftAnkle),
    (JointId.rightHip, JointId.rightKnee),
    (JointId.rightKnee, JointId.rightAnkle),
  ];

  static Color _colorForSeverity(CueSeverity sev) => switch (sev) {
        CueSeverity.good => AppTheme.success,
        CueSeverity.warn => AppTheme.warning,
        CueSeverity.error => AppTheme.error,
      };

  static CueSeverity _worstSeverity(CueSeverity a, CueSeverity b) {
    if (a == CueSeverity.error || b == CueSeverity.error) {
      return CueSeverity.error;
    }
    if (a == CueSeverity.warn || b == CueSeverity.warn) {
      return CueSeverity.warn;
    }
    return CueSeverity.good;
  }

  static Color _velocityRibbonColor(double speedNorm) {
    final s = speedNorm.clamp(0.0, 1.0);
    if (s >= 0.65) {
      return Color.lerp(AppTheme.success, AppTheme.accent, (s - 0.65) / 0.35)!;
    }
    if (s >= 0.35) {
      return Color.lerp(AppTheme.warning, AppTheme.success, (s - 0.35) / 0.30)!;
    }
    return Color.lerp(AppTheme.error, AppTheme.warning, s / 0.35)!;
  }

  static (JointId, JointId, JointId) _primaryTriplet(
    FormProfile profile,
    bool useLeft,
  ) {
    final sh = useLeft ? JointId.leftShoulder : JointId.rightShoulder;
    final el = useLeft ? JointId.leftElbow : JointId.rightElbow;
    final wr = useLeft ? JointId.leftWrist : JointId.rightWrist;
    final hi = useLeft ? JointId.leftHip : JointId.rightHip;
    final kn = useLeft ? JointId.leftKnee : JointId.rightKnee;
    final an = useLeft ? JointId.leftAnkle : JointId.rightAnkle;

    return switch (profile) {
      FormProfile.squat ||
      FormProfile.legExtension ||
      FormProfile.legCurl =>
        (hi, kn, an),
      FormProfile.deadlift || FormProfile.hipThrust => (sh, hi, kn),
      FormProfile.plankCore => (sh, hi, an),
      FormProfile.lateralRaise => (hi, sh, el),
      FormProfile.press ||
      FormProfile.curl ||
      FormProfile.pushupDip ||
      FormProfile.pull =>
        (sh, el, wr),
    };
  }

  Offset _project(PoseFrame frame, double nx, double ny, Size viewSize) {
    return PoseProjection.projectToViewport(
      nx: nx,
      ny: ny,
      viewSize: viewSize,
      isLiveCamera: isLiveCamera,
      imageWidth: frame.imageWidth,
      imageHeight: frame.imageHeight,
      previewWidth: frame.previewWidth,
      previewHeight: frame.previewHeight,
    );
  }

  void _drawDashedLine(
    Canvas canvas,
    Offset start,
    Offset end,
    Paint paint, {
    double dashLen = 6.0,
    double gapLen = 5.0,
  }) {
    final dx = end.dx - start.dx;
    final dy = end.dy - start.dy;
    final dist = math.sqrt(dx * dx + dy * dy);
    if (dist < 1e-3) return;
    final ux = dx / dist;
    final uy = dy / dist;
    double cursor = 0.0;
    while (cursor < dist) {
      final segEnd = math.min(cursor + dashLen, dist);
      canvas.drawLine(
        Offset(start.dx + ux * cursor, start.dy + uy * cursor),
        Offset(start.dx + ux * segEnd, start.dy + uy * segEnd),
        paint,
      );
      cursor += dashLen + gapLen;
    }
  }

  TextPainter _anglePainterFor(int degrees) {
    if (_cachedAngleDeg == degrees && _cachedTextPainter != null) {
      return _cachedTextPainter!;
    }
    _cachedAngleDeg = degrees;
    _cachedTextPainter = TextPainter(
      text: TextSpan(
        text: '$degrees°',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w800,
          fontFamily: AppTheme.fontBody,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    return _cachedTextPainter!;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final frame = frameListenable.value;
    if (frame == null) return;
    final snapshot = snapshotListenable.value;

    // Lockstep joints: render smoothed joints when available so skeleton & bar-path never detach
    final joints = (snapshot != null && snapshot.smoothedJoints.isNotEmpty)
        ? snapshot.smoothedJoints
        : frame.joints;

    Offset toPx(PosePoint p) => _project(frame, p.x, p.y, size);

    // 1A. Subtle dashed vertical plumb reference line at rep start x0
    final plumbX = snapshot?.repStartAnchorNormX;
    if (plumbX != null) {
      final topPt = _project(frame, plumbX, 0.16, size);
      final botPt = _project(frame, plumbX, 0.84, size);
      _drawDashedLine(canvas, topPt, botPt, _plumbPaint, dashLen: 5, gapLen: 6);
    }

    // 1B. Faint Rep 1 ghost bar-path overlay for visual consistency comparison
    final ghost = snapshot?.rep1GhostPath ?? const <PathSample>[];
    if ((snapshot?.reps ?? 0) >= 1 && ghost.length >= 2) {
      for (int i = 1; i < ghost.length; i++) {
        final p0 = _project(frame, ghost[i - 1].normPos.dx, ghost[i - 1].normPos.dy, size);
        final p1 = _project(frame, ghost[i].normPos.dx, ghost[i].normPos.dy, size);
        canvas.drawLine(p0, p1, _ghostPathPaint);
      }
    }

    // 1C. Velocity-colored neon bar-path ribbon (cyan/emerald -> amber -> crimson)
    final samples = snapshot?.pathSamples ?? const <PathSample>[];
    if (samples.length >= 2) {
      for (int i = 1; i < samples.length; i++) {
        final t = i / samples.length;
        final s = samples[i];
        final p0 = _project(frame, samples[i - 1].normPos.dx, samples[i - 1].normPos.dy, size);
        final p1 = _project(frame, s.normPos.dx, s.normPos.dy, size);
        final ribbonColor = _velocityRibbonColor(s.speedNorm);
        _barGlowPaint
          ..color = ribbonColor.withValues(alpha: t * 0.28)
          ..strokeWidth = 5.5 + t * 3.0;
        _barPathPaint
          ..color = ribbonColor.withValues(alpha: 0.30 + t * 0.68)
          ..strokeWidth = 2.0 + t * 2.6;
        canvas.drawLine(p0, p1, _barGlowPaint);
        canvas.drawLine(p0, p1, _barPathPaint);
      }
      final tip = samples.last;
      final tipPx = _project(frame, tip.normPos.dx, tip.normPos.dy, size);
      final tipColor = _velocityRibbonColor(tip.speedNorm);
      _jointHaloPaint.color = tipColor.withValues(alpha: 0.38);
      _jointCorePaint.color = tipColor;
      canvas.drawCircle(tipPx, 7.5, _jointHaloPaint);
      canvas.drawCircle(tipPx, 3.8, _jointCorePaint);
    } else {
      final pathPoints = snapshot?.barPath ?? const <Offset>[];
      if (pathPoints.length >= 2) {
        for (int i = 1; i < pathPoints.length; i++) {
          final t = i / pathPoints.length;
          final p0 = _project(frame, pathPoints[i - 1].dx, pathPoints[i - 1].dy, size);
          final p1 = _project(frame, pathPoints[i].dx, pathPoints[i].dy, size);
          _barPathPaint
            ..color = Color.lerp(brandPrimary, AppTheme.accent, t)!
                .withValues(alpha: t * 0.85)
            ..strokeWidth = 2.0 + t * 3.0;
          canvas.drawLine(p0, p1, _barPathPaint);
        }
      }
    }

    // 2. Protractor joint stress arc + dashed target-depth tick at primary working joint
    final states = snapshot?.jointStates ?? const <JointId, CueSeverity>{};
    if (snapshot != null) {
      final useLeft = snapshot.activeSideIsLeft;
      final triplet = _primaryTriplet(profile, useLeft);
      final ptA = joints[triplet.$1];
      final ptV = joints[triplet.$2];
      final ptC = joints[triplet.$3] ??
          (profile == FormProfile.plankCore
              ? joints[useLeft ? JointId.leftKnee : JointId.rightKnee]
              : null);
      if (ptA != null && ptV != null && ptC != null) {
        final pA = toPx(ptA);
        final pV = toPx(ptV);
        final pC = toPx(ptC);
        final angleA = math.atan2(pA.dy - pV.dy, pA.dx - pV.dx);
        final angleC = math.atan2(pC.dy - pV.dy, pC.dx - pV.dx);
        double sweep = angleC - angleA;
        while (sweep > math.pi) {
          sweep -= 2.0 * math.pi;
        }
        while (sweep < -math.pi) {
          sweep += 2.0 * math.pi;
        }
        // Stabilize flexion side near straight-limb lockout (~170°-180°) so 1px
        // jitter across collinearity never flips the protractor arc 180° backwards!
        const stableLimitRad = 170.0 * math.pi / 180.0;
        if (sweep.abs() < stableLimitRad && sweep.abs() > 0.08) {
          _lastStableSweepSign = sweep >= 0 ? 1.0 : -1.0;
        } else if (_lastStableSweepSign != null &&
            ((sweep >= 0 ? 1.0 : -1.0) != _lastStableSweepSign)) {
          sweep = _lastStableSweepSign! * sweep.abs();
        }
        final jointColor = _colorForSeverity(states[triplet.$2] ?? CueSeverity.good);
        const arcRadius = 28.0;
        final arcRect = Rect.fromCircle(center: pV, radius: arcRadius);
        _arcFillPaint.color = jointColor.withValues(alpha: 0.22);
        _arcStrokePaint.color = jointColor.withValues(alpha: 0.88);
        canvas.drawArc(arcRect, angleA, sweep, true, _arcFillPaint);
        canvas.drawArc(arcRect, angleA, sweep, false, _arcStrokePaint);

        // Dashed target-depth tick at profile's target angle
        final targetRad =
            FormAnalyzer.targetDepthAngleFor(profile) * math.pi / 180.0;
        final sign = _lastStableSweepSign ?? (sweep >= 0 ? 1.0 : -1.0);
        final targetAngle = angleA + sign * targetRad;
        final tickStart = Offset(
          pV.dx + (arcRadius - 8.0) * math.cos(targetAngle),
          pV.dy + (arcRadius - 8.0) * math.sin(targetAngle),
        );
        final tickEnd = Offset(
          pV.dx + (arcRadius + 10.0) * math.cos(targetAngle),
          pV.dy + (arcRadius + 10.0) * math.sin(targetAngle),
        );
        _drawDashedLine(
          canvas,
          tickStart,
          tickEnd,
          _targetTickPaint,
          dashLen: 3.5,
          gapLen: 3.0,
        );
      }
    }

    // 3. Draw severity-color-coded skeleton bones (emerald / amber / crimson)
    for (final (aId, bId) in _bones) {
      final a = joints[aId];
      final b = joints[bId];
      if (a == null || b == null) continue;
      final pa = toPx(a);
      final pb = toPx(b);
      final segSev = _worstSeverity(
        states[aId] ?? CueSeverity.good,
        states[bId] ?? CueSeverity.good,
      );
      final segColor = segSev == CueSeverity.good
          ? Color.lerp(AppTheme.success, AppTheme.accent, 0.35)!
          : _colorForSeverity(segSev);
      _underStrokePaint.color = segColor.withValues(alpha: 0.22);
      _bonePaint.color = segColor.withValues(alpha: 0.92);
      canvas.drawLine(pa, pb, _underStrokePaint);
      canvas.drawLine(pa, pb, _bonePaint);
    }

    // Head ring
    final nose = joints[JointId.nose];
    if (nose != null) {
      final center = toPx(nose);
      final radius = math.min(size.width, size.height) * 0.04;
      canvas.drawCircle(center, radius, _headFillPaint);
      canvas.drawCircle(center, radius, _headStrokePaint);
    }

    // 4. Draw color-coded joints
    joints.forEach((id, pt) {
      if (id == JointId.nose) return;
      final pos = toPx(pt);
      final sev = states[id] ?? CueSeverity.good;
      final color = _colorForSeverity(sev);
      _jointHaloPaint.color = color.withValues(alpha: 0.28);
      _jointCorePaint.color = color;
      canvas.drawCircle(pos, 8.5, _jointHaloPaint);
      canvas.drawCircle(pos, 5.2, _jointCorePaint);
      canvas.drawCircle(pos, 2.2, _jointCenterPaint);
    });

    // 5. Draw live angle callout badge anchored to exact tracked primary working joint
    if (snapshot != null) {
      final useLeft = snapshot.activeSideIsLeft;
      final primaryId = _primaryTriplet(profile, useLeft).$2;
      final fallbackId = _primaryTriplet(profile, !useLeft).$2;
      final anchor = joints[primaryId] ?? joints[fallbackId];
      if (anchor != null) {
        final rawPt = toPx(anchor) + const Offset(14, -18);
        final tp = _anglePainterFor(snapshot.primaryAngle.round());
        final clampedX = rawPt.dx
            .clamp(10.0, math.max(10.0, size.width - tp.width - 14.0))
            .toDouble();
        final clampedY = rawPt.dy
            .clamp(10.0, math.max(10.0, size.height - tp.height - 10.0))
            .toDouble();
        final pt = Offset(clampedX, clampedY);

        final badgeColor = _colorForSeverity(states[primaryId] ?? CueSeverity.good);
        _pillBorderPaint.color = badgeColor.withValues(alpha: 0.78);
        final bgRect = RRect.fromRectAndRadius(
          Rect.fromLTWH(pt.dx - 6, pt.dy - 3, tp.width + 12, tp.height + 6),
          const Radius.circular(8),
        );
        canvas.drawRRect(bgRect, _pillBgPaint);
        canvas.drawRRect(bgRect, _pillBorderPaint);
        tp.paint(canvas, pt);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SkeletonOverlayPainter oldDelegate) =>
      oldDelegate.profile != profile ||
      oldDelegate.isLiveCamera != isLiveCamera ||
      oldDelegate.brandPrimary != brandPrimary ||
      oldDelegate.frameListenable != frameListenable ||
      oldDelegate.snapshotListenable != snapshotListenable;
}
