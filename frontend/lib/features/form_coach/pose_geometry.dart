import 'dart:math' as math;
import 'dart:ui';

enum JointId {
  nose,
  leftShoulder,
  rightShoulder,
  leftElbow,
  rightElbow,
  leftWrist,
  rightWrist,
  leftHip,
  rightHip,
  leftKnee,
  rightKnee,
  leftAnkle,
  rightAnkle,
}

class PosePoint {
  final double x;
  final double y;
  final double likelihood;

  const PosePoint(this.x, this.y, {this.likelihood = 1.0});

  Offset toOffset() => Offset(x, y);
}

/// Pure-Dart isotropic coordinate & camera FOV projection utilities.
class PoseProjection {
  const PoseProjection._();

  /// Projects normalized `[0..1]` image coordinates into orientation-invariant
  /// isotropic space scaled by `maxDim = max(imageWidth, imageHeight)`.
  ///
  /// Both X and Y share identical pixel scale `(1 / maxDim)`, eliminating the
  /// ±16°–31° angle distortion caused by portrait camera frames (`480x640`,
  /// `720x1280`). When dimensions are omitted or non-positive, returns [point]
  /// unchanged (square 1:1 space).
  static PosePoint toIsotropic(
    PosePoint point,
    double? imageWidth,
    double? imageHeight,
  ) {
    if (imageWidth == null ||
        imageHeight == null ||
        imageWidth <= 0 ||
        imageHeight <= 0) {
      return point;
    }
    final maxDim = math.max(imageWidth, imageHeight);
    return PosePoint(
      point.x * (imageWidth / maxDim),
      point.y * (imageHeight / maxDim),
      likelihood: point.likelihood,
    );
  }

  /// Maps normalized `[0..1]` ImageAnalysis coordinates into normalized
  /// CameraPreview coordinates via center-crop FOV alignment.
  ///
  /// When an Android OEM delivers e.g. 4:3 ImageAnalysis alongside a 16:9
  /// Preview (or vice versa), the narrower/shorter stream center-crops the
  /// shared sensor FOV. Applying this transform before `BoxFit.cover` keeps the
  /// skeleton locked 1:1 onto the athlete across any viewport aspect ratio.
  static Offset analysisToPreviewNormalized({
    required double nx,
    required double ny,
    required double imageWidth,
    required double imageHeight,
    required double previewWidth,
    required double previewHeight,
  }) {
    if (imageWidth <= 0 ||
        imageHeight <= 0 ||
        previewWidth <= 0 ||
        previewHeight <= 0) {
      return Offset(nx, ny);
    }
    final rImg = imageWidth / imageHeight;
    final rPrev = previewWidth / previewHeight;
    if ((rImg - rPrev).abs() <= 1e-4) {
      return Offset(nx, ny);
    }
    if (rImg > rPrev) {
      // Analysis is wider than Preview -> Preview center-crops horizontally.
      return Offset((nx - 0.5) * (rImg / rPrev) + 0.5, ny);
    } else {
      // Analysis is taller/narrower than Preview -> Preview center-crops vertically.
      return Offset(nx, (ny - 0.5) * (rPrev / rImg) + 0.5);
    }
  }

  /// Projects normalized `[0..1]` pose coordinates onto the rendered viewport
  /// using exact `Preview ↔ ImageAnalysis` center-crop FOV mapping followed by
  /// `BoxFit.cover` projection matching `CameraPreview`.
  static Offset projectToViewport({
    required double nx,
    required double ny,
    required Size viewSize,
    required bool isLiveCamera,
    double? imageWidth,
    double? imageHeight,
    double? previewWidth,
    double? previewHeight,
  }) {
    if (!isLiveCamera ||
        imageWidth == null ||
        imageHeight == null ||
        imageWidth <= 0 ||
        imageHeight <= 0) {
      return Offset(nx * viewSize.width, ny * viewSize.height);
    }

    final targetW =
        (previewWidth != null && previewWidth > 0) ? previewWidth : imageWidth;
    final targetH =
        (previewHeight != null && previewHeight > 0) ? previewHeight : imageHeight;

    final prevNorm = analysisToPreviewNormalized(
      nx: nx,
      ny: ny,
      imageWidth: imageWidth,
      imageHeight: imageHeight,
      previewWidth: targetW,
      previewHeight: targetH,
    );

    final scale = math.max(viewSize.width / targetW, viewSize.height / targetH);
    final scaledW = targetW * scale;
    final scaledH = targetH * scale;
    final dx = (viewSize.width - scaledW) * 0.5;
    final dy = (viewSize.height - scaledH) * 0.5;
    return Offset(prevNorm.dx * scaledW + dx, prevNorm.dy * scaledH + dy);
  }
}

class _JointFilterState {
  double x;
  double y;
  int timestampMs;

  _JointFilterState(this.x, this.y, this.timestampMs);
}

/// Velocity-adaptive per-joint landmark smoother (One-Euro inspired EMA).
///
/// Uses low alpha (`0.25`) during near-static posture to remove ML Kit jitter,
/// scales up to `0.65` during rapid athletic movement to avoid lag, and resets
/// any joint that has been missing for more than `300 ms`.
class LandmarkSmoother {
  static const double minAlpha = 0.25;
  static const double maxAlpha = 0.65;
  static const int maxGapMs = 300;

  final Map<JointId, _JointFilterState> _states = {};

  void reset() => _states.clear();

  Map<JointId, PosePoint> smooth({
    required Map<JointId, PosePoint> rawJoints,
    required int timestampMs,
    double? imageWidth,
    double? imageHeight,
  }) {
    // Drop stale joint states that vanished for > 300 ms
    _states.removeWhere(
      (id, state) =>
          !rawJoints.containsKey(id) && (timestampMs - state.timestampMs) > maxGapMs,
    );

    final hasDims = imageWidth != null &&
        imageHeight != null &&
        imageWidth > 0 &&
        imageHeight > 0;
    final maxDim = hasDims ? math.max(imageWidth, imageHeight) : 1.0;
    final xScale = hasDims ? imageWidth / maxDim : 1.0;
    final yScale = hasDims ? imageHeight / maxDim : 1.0;

    final out = <JointId, PosePoint>{};
    rawJoints.forEach((id, pt) {
      final prev = _states[id];
      if (prev == null) {
        _states[id] = _JointFilterState(pt.x, pt.y, timestampMs);
        out[id] = pt;
        return;
      }

      final dtMs = timestampMs - prev.timestampMs;
      if (dtMs <= 0 || dtMs > maxGapMs) {
        prev
          ..x = pt.x
          ..y = pt.y
          ..timestampMs = timestampMs;
        out[id] = pt;
        return;
      }

      final dxIso = (pt.x - prev.x) * xScale;
      final dyIso = (pt.y - prev.y) * yScale;
      final distIso = math.sqrt(dxIso * dxIso + dyIso * dyIso);
      final speedIsoPerSec = distIso / (dtMs / 1000.0);

      // Map speed [0.04 .. 0.75] iso/sec linearly to alpha [0.25 .. 0.65]
      final t = ((speedIsoPerSec - 0.04) / 0.71).clamp(0.0, 1.0);
      final alpha = minAlpha + t * (maxAlpha - minAlpha);

      final sx = prev.x + alpha * (pt.x - prev.x);
      final sy = prev.y + alpha * (pt.y - prev.y);
      prev
        ..x = sx
        ..y = sy
        ..timestampMs = timestampMs;
      out[id] = PosePoint(sx, sy, likelihood: pt.likelihood);
    });
    return out;
  }
}
