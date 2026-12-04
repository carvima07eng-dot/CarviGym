import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';

/// Immutable 3D vector in right-handed Y-up world space (+X right, +Y up, +Z front).
class Vec3 {
  final double x;
  final double y;
  final double z;

  const Vec3(this.x, this.y, this.z);

  static const Vec3 zero = Vec3(0, 0, 0);
  static const Vec3 unitX = Vec3(1, 0, 0);
  static const Vec3 unitY = Vec3(0, 1, 0);
  static const Vec3 unitZ = Vec3(0, 0, 1);

  Vec3 operator +(Vec3 other) => Vec3(x + other.x, y + other.y, z + other.z);
  Vec3 operator -(Vec3 other) => Vec3(x - other.x, y - other.y, z - other.z);
  Vec3 operator -() => Vec3(-x, -y, -z);
  Vec3 operator *(double s) => Vec3(x * s, y * s, z * s);
  Vec3 operator /(double s) => Vec3(x / s, y / s, z / s);

  double dot(Vec3 other) => x * other.x + y * other.y + z * other.z;

  Vec3 cross(Vec3 other) => Vec3(
        y * other.z - z * other.y,
        z * other.x - x * other.z,
        x * other.y - y * other.x,
      );

  double get lengthSquared => x * x + y * y + z * z;
  double get length => math.sqrt(lengthSquared);

  bool get isFinite => x.isFinite && y.isFinite && z.isFinite;

  Vec3 normalized() {
    final len = length;
    if (len < 1e-9 || !len.isFinite) return Vec3.zero;
    final inv = 1.0 / len;
    return Vec3(x * inv, y * inv, z * inv);
  }

  Vec3 lerp(Vec3 other, double t) => Vec3(
        x + (other.x - x) * t,
        y + (other.y - y) * t,
        z + (other.z - z) * t,
      );

  double distanceTo(Vec3 other) => (this - other).length;

  Vec3 rotateX(double rad) {
    final c = math.cos(rad);
    final s = math.sin(rad);
    return Vec3(x, y * c - z * s, y * s + z * c);
  }

  Vec3 rotateY(double rad) {
    final c = math.cos(rad);
    final s = math.sin(rad);
    return Vec3(x * c + z * s, y, -x * s + z * c);
  }

  Vec3 rotateZ(double rad) {
    final c = math.cos(rad);
    final s = math.sin(rad);
    return Vec3(x * c - y * s, x * s + y * c, z);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Vec3 && x == other.x && y == other.y && z == other.z;

  @override
  int get hashCode => Object.hash(x, y, z);

  @override
  String toString() =>
      'Vec3(${x.toStringAsFixed(3)}, ${y.toStringAsFixed(3)}, ${z.toStringAsFixed(3)})';
}

/// Column-major 4x4 affine/projective transform matrix for pure-Dart 3D math.
class Mat4 {
  final Float64List m;

  Mat4._(this.m);

  factory Mat4.identity() {
    final d = Float64List(16);
    d[0] = 1;
    d[5] = 1;
    d[10] = 1;
    d[15] = 1;
    return Mat4._(d);
  }

  factory Mat4.translation(double tx, double ty, double tz) {
    final d = Float64List(16);
    d[0] = 1;
    d[5] = 1;
    d[10] = 1;
    d[12] = tx;
    d[13] = ty;
    d[14] = tz;
    d[15] = 1;
    return Mat4._(d);
  }

  factory Mat4.scale(double sx, double sy, double sz) {
    final d = Float64List(16);
    d[0] = sx;
    d[5] = sy;
    d[10] = sz;
    d[15] = 1;
    return Mat4._(d);
  }

  factory Mat4.rotationX(double rad) {
    final c = math.cos(rad);
    final s = math.sin(rad);
    final d = Float64List(16);
    d[0] = 1;
    d[5] = c;
    d[6] = s;
    d[9] = -s;
    d[10] = c;
    d[15] = 1;
    return Mat4._(d);
  }

  factory Mat4.rotationY(double rad) {
    final c = math.cos(rad);
    final s = math.sin(rad);
    final d = Float64List(16);
    d[0] = c;
    d[2] = -s;
    d[5] = 1;
    d[8] = s;
    d[10] = c;
    d[15] = 1;
    return Mat4._(d);
  }

  factory Mat4.rotationZ(double rad) {
    final c = math.cos(rad);
    final s = math.sin(rad);
    final d = Float64List(16);
    d[0] = c;
    d[1] = s;
    d[4] = -s;
    d[5] = c;
    d[10] = 1;
    d[15] = 1;
    return Mat4._(d);
  }

  factory Mat4.fromEulerXYZ(double rx, double ry, double rz) =>
      Mat4.rotationZ(rz) * Mat4.rotationY(ry) * Mat4.rotationX(rx);

  /// Standard right-handed look-at view matrix (camera looks down -Z in view space).
  factory Mat4.lookAt(Vec3 eye, Vec3 target, Vec3 worldUp) {
    final f = (target - eye).normalized();
    final r = f.cross(worldUp).normalized();
    final u = r.cross(f);
    final d = Float64List(16);
    d[0] = r.x;
    d[4] = r.y;
    d[8] = r.z;
    d[12] = -r.dot(eye);

    d[1] = u.x;
    d[5] = u.y;
    d[9] = u.z;
    d[13] = -u.dot(eye);

    d[2] = -f.x;
    d[6] = -f.y;
    d[10] = -f.z;
    d[14] = f.dot(eye);

    d[15] = 1.0;
    return Mat4._(d);
  }

  Mat4 operator *(Mat4 other) {
    final a = m;
    final b = other.m;
    final out = Float64List(16);
    for (var col = 0; col < 4; col++) {
      final c4 = col * 4;
      final b0 = b[c4];
      final b1 = b[c4 + 1];
      final b2 = b[c4 + 2];
      final b3 = b[c4 + 3];
      out[c4] = a[0] * b0 + a[4] * b1 + a[8] * b2 + a[12] * b3;
      out[c4 + 1] = a[1] * b0 + a[5] * b1 + a[9] * b2 + a[13] * b3;
      out[c4 + 2] = a[2] * b0 + a[6] * b1 + a[10] * b2 + a[14] * b3;
      out[c4 + 3] = a[3] * b0 + a[7] * b1 + a[11] * b2 + a[15] * b3;
    }
    return Mat4._(out);
  }

  /// Transforms a 3D point (applies rotation, scale, and translation).
  Vec3 transformPoint(Vec3 p) {
    final x = m[0] * p.x + m[4] * p.y + m[8] * p.z + m[12];
    final y = m[1] * p.x + m[5] * p.y + m[9] * p.z + m[13];
    final z = m[2] * p.x + m[6] * p.y + m[10] * p.z + m[14];
    final w = m[3] * p.x + m[7] * p.y + m[11] * p.z + m[15];
    if (w != 0.0 && w != 1.0) {
      final invW = 1.0 / w;
      return Vec3(x * invW, y * invW, z * invW);
    }
    return Vec3(x, y, z);
  }

  /// Transforms a 3D direction/normal (linear 3x3 only, ignores translation).
  Vec3 transformDirection(Vec3 v) => Vec3(
        m[0] * v.x + m[4] * v.y + m[8] * v.z,
        m[1] * v.x + m[5] * v.y + m[9] * v.z,
        m[2] * v.x + m[6] * v.y + m[10] * v.z,
      );
}

/// Screen-space projection result of a 3D world point.
class ProjectedPoint {
  final Offset screen;
  final double depth;
  final double scale;

  const ProjectedPoint({
    required this.screen,
    required this.depth,
    required this.scale,
  });
}

/// Perspective orbit camera with pitch clamping `[-0.55, 0.55]` radians.
class Camera3D {
  static const double minPitch = -0.55;
  static const double maxPitch = 0.55;
  static const double minDistance = 2.0;
  static const double maxDistance = 9.0;

  final double yaw;
  final double pitch;
  final double distance;
  final double fovRadians;
  final Vec3 target;

  final Vec3 position;
  final Vec3 forward;
  final Vec3 right;
  final Vec3 up;

  Camera3D._({
    required this.yaw,
    required this.pitch,
    required this.distance,
    required this.fovRadians,
    required this.target,
    required this.position,
    required this.forward,
    required this.right,
    required this.up,
  });

  factory Camera3D({
    double yaw = 0.0,
    double pitch = 0.08,
    double distance = 4.25,
    double fovRadians = 0.62,
    Vec3 target = const Vec3(0, 0.02, 0),
  }) {
    final safeYaw = yaw.isFinite ? yaw : 0.0;
    final safePitch = (pitch.isFinite ? pitch : 0.08).clamp(minPitch, maxPitch).toDouble();
    final safeDist = (distance.isFinite ? distance : 4.25).clamp(minDistance, maxDistance).toDouble();
    final safeFov = (fovRadians.isFinite ? fovRadians : 0.62).clamp(0.25, 1.45).toDouble();
    final safeTarget = target.isFinite ? target : const Vec3(0, 0.02, 0);
    final cosP = math.cos(safePitch);
    final sinP = math.sin(safePitch);
    final sinY = math.sin(safeYaw);
    final cosY = math.cos(safeYaw);

    final pos = Vec3(
      safeTarget.x + safeDist * sinY * cosP,
      safeTarget.y + safeDist * sinP,
      safeTarget.z + safeDist * cosY * cosP,
    );
    final fwd = (safeTarget - pos).normalized();
    final rgt = fwd.cross(Vec3.unitY).normalized();
    final upVec = rgt.cross(fwd).normalized();

    return Camera3D._(
      yaw: safeYaw,
      pitch: safePitch,
      distance: safeDist,
      fovRadians: safeFov,
      target: safeTarget,
      position: pos,
      forward: fwd,
      right: rgt,
      up: upVec,
    );
  }

  Camera3D copyWith({
    double? yaw,
    double? pitch,
    double? distance,
    double? fovRadians,
    Vec3? target,
  }) =>
      Camera3D(
        yaw: yaw ?? this.yaw,
        pitch: pitch ?? this.pitch,
        distance: distance ?? this.distance,
        fovRadians: fovRadians ?? this.fovRadians,
        target: target ?? this.target,
      );

  Mat4 get viewMatrix => Mat4.lookAt(position, target, Vec3.unitY);

  /// Computes focal length in logical pixels for a given viewport.
  double focalLength(Size viewport) {
    final baseDim = math.min(viewport.height, viewport.width * 1.22);
    return (baseDim * 0.5) / math.tan(fovRadians * 0.5);
  }

  /// Projects a 3D world point to 2D Canvas coordinates.
  /// Returns `null` if the point lies behind the near clip plane.
  ProjectedPoint? project(Vec3 worldPoint, Size viewport) {
    if (viewport.width <= 0 || viewport.height <= 0) return null;
    final rel = worldPoint - position;
    final depth = rel.dot(forward);
    if (depth <= 0.15 || !depth.isFinite) return null;

    final vx = rel.dot(right);
    final vy = rel.dot(up);
    final focal = focalLength(viewport);
    final invZ = focal / depth;
    final sx = viewport.width * 0.5 + vx * invZ;
    final sy = viewport.height * 0.5 - vy * invZ;
    if (!sx.isFinite || !sy.isFinite) return null;

    return ProjectedPoint(
      screen: Offset(sx, sy),
      depth: depth,
      scale: invZ,
    );
  }
}

/// Computes unit outward surface normal for a CCW 3- or 4-vertex polygon.
Vec3 computeFaceNormal(List<Vec3> vertices) {
  if (vertices.length < 3) return Vec3.unitZ;
  final e1 = vertices[1] - vertices[0];
  final e2 = vertices[2] - vertices[0];
  var n = e1.cross(e2);
  if (n.lengthSquared < 1e-12 && vertices.length >= 4) {
    n = (vertices[2] - vertices[0]).cross(vertices[3] - vertices[0]);
  }
  return n.normalized();
}

/// Computes centroid (average position) of polygon vertices.
Vec3 computeFaceCentroid(List<Vec3> vertices) {
  if (vertices.isEmpty) return Vec3.zero;
  var sx = 0.0;
  var sy = 0.0;
  var sz = 0.0;
  for (final v in vertices) {
    sx += v.x;
    sy += v.y;
    sz += v.z;
  }
  final inv = 1.0 / vertices.length;
  return Vec3(sx * inv, sy * inv, sz * inv);
}

/// A 3D shaded polygon face (triangle or quad) with PBR-inspired Phong & emissive params.
class MeshFace3D {
  final List<Vec3> vertices;
  final Vec3 normal;
  final Vec3 centroid;
  final Color baseColor;
  final Color emissiveColor;
  final double emissiveIntensity;
  final String? muscleGroup;
  final double metallic;
  final double roughness;
  final bool doubleSided;
  final bool castHalo;
  final int sortKey;

  MeshFace3D({
    required this.vertices,
    Vec3? normal,
    Vec3? centroid,
    required this.baseColor,
    this.emissiveColor = const Color(0x00000000),
    this.emissiveIntensity = 0.0,
    this.muscleGroup,
    this.metallic = 0.18,
    this.roughness = 0.36,
    this.doubleSided = false,
    this.castHalo = false,
    this.sortKey = 0,
  })  : assert(vertices.length == 3 || vertices.length == 4,
            'MeshFace3D supports triangles (3) or quads (4)'),
        normal = normal ?? computeFaceNormal(vertices),
        centroid = centroid ?? computeFaceCentroid(vertices);

  MeshFace3D copyWith({
    List<Vec3>? vertices,
    Vec3? normal,
    Vec3? centroid,
    Color? baseColor,
    Color? emissiveColor,
    double? emissiveIntensity,
    String? muscleGroup,
    double? metallic,
    double? roughness,
    bool? doubleSided,
    bool? castHalo,
    int? sortKey,
  }) {
    final nextVerts = vertices ?? this.vertices;
    return MeshFace3D(
      vertices: nextVerts,
      normal: normal ?? (vertices != null ? computeFaceNormal(nextVerts) : this.normal),
      centroid: centroid ?? (vertices != null ? computeFaceCentroid(nextVerts) : this.centroid),
      baseColor: baseColor ?? this.baseColor,
      emissiveColor: emissiveColor ?? this.emissiveColor,
      emissiveIntensity: emissiveIntensity ?? this.emissiveIntensity,
      muscleGroup: muscleGroup ?? this.muscleGroup,
      metallic: metallic ?? this.metallic,
      roughness: roughness ?? this.roughness,
      doubleSided: doubleSided ?? this.doubleSided,
      castHalo: castHalo ?? this.castHalo,
      sortKey: sortKey ?? this.sortKey,
    );
  }
}

/// Studio dual-light + Fresnel rim + Blinn-Phong specular shader.
class ShadingRig3D {
  /// Cool-white key light direction in camera-view space (upper front-right).
  final Vec3 keyViewDir;

  /// Rim/fill light direction in camera-view space (lower back-left).
  final Vec3 fillViewDir;

  final Color keyColor;
  final Color rimColor;
  final Color secondaryRimColor;
  final Color ambientObsidian;
  final double rimExponent;

  const ShadingRig3D({
    this.keyViewDir = const Vec3(0.46, 0.64, 0.61),
    this.fillViewDir = const Vec3(-0.68, 0.24, -0.69),
    this.keyColor = const Color(0xFFF3F7FF),
    this.rimColor = const Color(0xFF00D9FF),
    this.secondaryRimColor = const Color(0xFF7C5CFF),
    this.ambientObsidian = const Color(0xFF141524),
    this.rimExponent = 2.4,
  });

  static const ShadingRig3D studio = ShadingRig3D();

  /// Computes final lit RGB color with all channels strictly clamped to `[0.0, 1.0]`.
  Color shadeFace({
    required MeshFace3D face,
    required Vec3 worldNormal,
    required Vec3 viewDir,
    required Vec3 worldKeyDir,
    required Vec3 worldFillDir,
    Vec3? cameraRight,
    Color? accentRimOverride,
    double alphaMultiplier = 1.0,
  }) {
    final n = worldNormal.normalized();
    final v = viewDir.normalized();
    final lKey = worldKeyDir.normalized();
    final lFill = worldFillDir.normalized();

    // Diffuse key + soft wrap lighting so muscles stay sculptural in shadow.
    final rawKeyDot = n.dot(lKey);
    final keyDiff = math.max(0.0, rawKeyDot) * 0.82 +
        math.max(0.0, (rawKeyDot + 0.35) / 1.35) * 0.16;

    // Secondary cool fill light.
    final fillDiff = math.max(0.0, n.dot(lFill)) * 0.34;

    // Hemispheric obsidian ambient (slightly lifted facing upward).
    final hemi = 0.20 + 0.12 * (n.y * 0.5 + 0.5);

    // Blinn-Phong specular highlight.
    final halfVec = (lKey + v).normalized();
    final ndoth = math.max(0.0, n.dot(halfVec));
    final rough = (face.roughness.isFinite ? face.roughness : 0.36).clamp(0.05, 1.0);
    final metal = (face.metallic.isFinite ? face.metallic : 0.18).clamp(0.0, 1.0);
    final shininess = 10.0 + (1.0 - rough) * 62.0;
    final specStrength = (0.26 + 0.56 * (1.0 - rough)) * (0.75 + 0.45 * metal);
    final spec = math.pow(ndoth, shininess).toDouble() * specStrength;

    // Fresnel edge rim light: pow(1 - |N·V|, 2.4).
    final ndotv = n.dot(v).abs().clamp(0.0, 1.0);
    final rimFactor = math.pow(1.0 - ndotv, rimExponent).toDouble();

    final baseR = face.baseColor.r;
    final baseG = face.baseColor.g;
    final baseB = face.baseColor.b;

    final specTintR = 1.0 * (1.0 - metal * 0.55) + baseR * (metal * 0.55);
    final specTintG = 1.0 * (1.0 - metal * 0.55) + baseG * (metal * 0.55);
    final specTintB = 1.0 * (1.0 - metal * 0.55) + baseB * (metal * 0.55);

    final emissive = (face.emissiveIntensity.isFinite ? face.emissiveIntensity : 0.0).clamp(0.0, 1.0);
    final effRim = accentRimOverride ??
        (emissive > 0.12 ? face.emissiveColor : rimColor);
    final rimAxis = (cameraRight != null && cameraRight.isFinite) ? cameraRight : Vec3.unitX;
    final rimBlend = (n.dot(rimAxis) * 0.5 + 0.5).clamp(0.0, 1.0);
    final rimR = effRim.r * rimBlend + secondaryRimColor.r * (1.0 - rimBlend);
    final rimG = effRim.g * rimBlend + secondaryRimColor.g * (1.0 - rimBlend);
    final rimB = effRim.b * rimBlend + secondaryRimColor.b * (1.0 - rimBlend);

    final rimBoost = 0.42 + emissive * 0.52;

    final r = baseR * (hemi + keyDiff * keyColor.r) +
        ambientObsidian.r * 0.18 +
        baseR * fillDiff * secondaryRimColor.r * 0.65 +
        spec * specTintR * keyColor.r +
        rimFactor * rimR * rimBoost +
        face.emissiveColor.r * emissive * (0.38 + 0.32 * keyDiff);

    final g = baseG * (hemi + keyDiff * keyColor.g) +
        ambientObsidian.g * 0.18 +
        baseG * fillDiff * secondaryRimColor.g * 0.65 +
        spec * specTintG * keyColor.g +
        rimFactor * rimG * rimBoost +
        face.emissiveColor.g * emissive * (0.38 + 0.32 * keyDiff);

    final b = baseB * (hemi + keyDiff * keyColor.b) +
        ambientObsidian.b * 0.18 +
        baseB * fillDiff * secondaryRimColor.b * 0.65 +
        spec * specTintB * keyColor.b +
        rimFactor * rimB * rimBoost +
        face.emissiveColor.b * emissive * (0.38 + 0.32 * keyDiff);

    final safeAlphaMult = alphaMultiplier.isFinite ? alphaMultiplier : 1.0;
    final alpha = (face.baseColor.a * safeAlphaMult).clamp(0.0, 1.0);
    return Color.from(
      alpha: alpha,
      red: r.isFinite ? r.clamp(0.0, 1.0) : 0.0,
      green: g.isFinite ? g.clamp(0.0, 1.0) : 0.0,
      blue: b.isFinite ? b.clamp(0.0, 1.0) : 0.0,
    );
  }
}

/// Screen-space polygon retained after projection for occlusion-aware 3D muscle hit testing.
///
/// Structural body faces carry `muscleGroup == null` so they properly occlude posterior muscles
/// when testing taps from the front/side.
class HitPolygon3D {
  final String? muscleGroup;
  final List<Offset> points;
  final double depth;
  final Rect bounds;

  HitPolygon3D({
    required this.muscleGroup,
    required this.points,
    required this.depth,
  }) : bounds = _computeBounds(points);

  static Rect _computeBounds(List<Offset> pts) {
    if (pts.isEmpty) return Rect.zero;
    var minX = pts[0].dx;
    var maxX = pts[0].dx;
    var minY = pts[0].dy;
    var maxY = pts[0].dy;
    for (var i = 1; i < pts.length; i++) {
      final p = pts[i];
      if (p.dx < minX) minX = p.dx;
      if (p.dx > maxX) maxX = p.dx;
      if (p.dy < minY) minY = p.dy;
      if (p.dy > maxY) maxY = p.dy;
    }
    return Rect.fromLTRB(minX, minY, maxX, maxY);
  }

  /// Exact 2D point-in-polygon test with watertight shared-edge/vertex boundary handling.
  bool contains(Offset p) {
    if (points.length < 3) return false;
    const eps = 0.75;
    if (p.dx < bounds.left - eps ||
        p.dx > bounds.right + eps ||
        p.dy < bounds.top - eps ||
        p.dy > bounds.bottom + eps) {
      return false;
    }
    var inside = false;
    for (var i = 0, j = points.length - 1; i < points.length; j = i++) {
      final pi = points[i];
      final pj = points[j];
      // Treat taps directly on a shared polygon seam/vertex as hitting this front-most face.
      if (_distSqToSegment(p, pj, pi) <= eps * eps) return true;
      if ((pi.dy > p.dy) != (pj.dy > p.dy)) {
        final denom = pj.dy - pi.dy;
        if (denom.abs() > 1e-12 &&
            p.dx < (pj.dx - pi.dx) * (p.dy - pi.dy) / denom + pi.dx) {
          inside = !inside;
        }
      }
    }
    return inside;
  }

  static double _distSqToSegment(Offset p, Offset a, Offset b) {
    final abx = b.dx - a.dx;
    final aby = b.dy - a.dy;
    final lenSq = abx * abx + aby * aby;
    if (lenSq < 1e-12) {
      final dx = p.dx - a.dx;
      final dy = p.dy - a.dy;
      return dx * dx + dy * dy;
    }
    final t = (((p.dx - a.dx) * abx + (p.dy - a.dy) * aby) / lenSq).clamp(0.0, 1.0);
    final projX = a.dx + abx * t;
    final projY = a.dy + aby * t;
    final dx = p.dx - projX;
    final dy = p.dy - projY;
    return dx * dx + dy * dy;
  }

  /// Distance squared from [p] to polygon center (for small-slop seam recovery).
  double distanceSquaredToCenter(Offset p) {
    final c = bounds.center;
    final dx = p.dx - c.dx;
    final dy = p.dy - c.dy;
    return dx * dx + dy * dy;
  }
}

/// Projected, culled, shaded, and Z-sorted face ready for rasterization.
class ProjectedFace3D {
  final MeshFace3D face;
  final List<Offset> screenPoints;
  final double depth;
  final Color shadedColor;
  final int originalIndex;

  const ProjectedFace3D({
    required this.face,
    required this.screenPoints,
    required this.depth,
    required this.shadedColor,
    required this.originalIndex,
  });
}

/// Pure-Flutter Canvas 3D renderer with Painter's Z-sorting, backface culling,
/// studio Phong+Rim lighting, volumetric neon glow, X-Ray wireframe, and holo-pedestal.
class Renderer3D {
  final ShadingRig3D shadingRig;

  const Renderer3D({this.shadingRig = ShadingRig3D.studio});

  /// Transforms camera-space light directions into world space so 360° orbiting
  /// always keeps the viewed surface dramatically lit.
  Vec3 _viewToWorldDir(Camera3D camera, Vec3 viewDir) {
    // Camera forward points into scene (-Z in view space), so +Z view is -camera.forward.
    final v = viewDir.normalized();
    return (camera.right * v.x + camera.up * v.y - camera.forward * v.z).normalized();
  }

  /// Projects, backface-culls, shades, and deterministically Z-sorts faces back-to-front.
  List<ProjectedFace3D> prepareFaces({
    required List<MeshFace3D> faces,
    required Camera3D camera,
    required Size viewport,
    bool xrayMode = false,
    Color? accentRimColor,
  }) {
    if (viewport.width <= 0 || viewport.height <= 0 || faces.isEmpty) {
      return const [];
    }

    final worldKeyDir = _viewToWorldDir(camera, shadingRig.keyViewDir);
    final worldFillDir = _viewToWorldDir(camera, shadingRig.fillViewDir);

    final out = <ProjectedFace3D>[];
    for (var i = 0; i < faces.length; i++) {
      final face = faces[i];
      final viewDir = (camera.position - face.centroid).normalized();
      var n = face.normal;
      final facing = n.dot(viewDir);

      // Backface culling for closed solids (skipped in X-Ray mode for holographic depth).
      if (!xrayMode) {
        if (!face.doubleSided && facing <= -0.02) continue;
      }
      if (facing < 0) n = -n;

      final pts = <Offset>[];
      var depthSum = 0.0;
      var clipped = false;
      for (final v in face.vertices) {
        final proj = camera.project(v, viewport);
        if (proj == null) {
          clipped = true;
          break;
        }
        pts.add(proj.screen);
        depthSum += proj.depth;
      }
      if (clipped || pts.length < 3) continue;

      final avgDepth = depthSum / pts.length;
      final isActiveMuscle = face.muscleGroup != null && face.emissiveIntensity > 0.15;
      final alphaMult = xrayMode ? (isActiveMuscle ? 0.86 : 0.26) : 1.0;

      final litColor = shadingRig.shadeFace(
        face: face,
        worldNormal: n,
        viewDir: viewDir,
        worldKeyDir: worldKeyDir,
        worldFillDir: worldFillDir,
        cameraRight: camera.right,
        accentRimOverride: accentRimColor,
        alphaMultiplier: alphaMult,
      );

      out.add(ProjectedFace3D(
        face: face,
        screenPoints: pts,
        depth: avgDepth,
        shadedColor: litColor,
        originalIndex: i,
      ));
    }

    // Deterministic Painter's algorithm sort: back-to-front (largest depth first).
    out.sort((a, b) {
      final dz = b.depth.compareTo(a.depth);
      if (dz != 0) return dz;
      final kb = a.face.sortKey.compareTo(b.face.sortKey);
      if (kb != 0) return kb;
      return a.originalIndex.compareTo(b.originalIndex);
    });

    return out;
  }

  /// Extracts front-to-back projected polygons (including structural occluders)
  /// for exact, occlusion-aware 3D tap selection.
  List<HitPolygon3D> extractHitPolygons(List<ProjectedFace3D> sortedFaces) {
    final hits = <HitPolygon3D>[];
    // Iterate in reverse (closest-to-camera first).
    for (var i = sortedFaces.length - 1; i >= 0; i--) {
      final pf = sortedFaces[i];
      hits.add(HitPolygon3D(
        muscleGroup: pf.face.muscleGroup,
        points: pf.screenPoints,
        depth: pf.depth,
      ));
    }
    return hits;
  }

  /// Convenience headless hit-test helper (projects + returns front-most muscle at [point]).
  String? hitTestScene({
    required Offset point,
    required List<MeshFace3D> faces,
    required Camera3D camera,
    required Size viewport,
  }) {
    final projected = prepareFaces(
      faces: faces,
      camera: camera,
      viewport: viewport,
    );
    return hitTestPolygons(point, extractHitPolygons(projected));
  }

  /// Returns front-most visible muscle group code at [point], or `null` if occluded by
  /// a structural body surface (head/pelvis/shin/etc.) or outside the silhouette.
  static String? hitTestPolygons(Offset point, List<HitPolygon3D> frontToBackPolys) {
    for (final poly in frontToBackPolys) {
      if (poly.contains(point)) {
        // Front-most visible face decides: if structural (`null`), it occludes muscles behind it.
        return poly.muscleGroup;
      }
    }
    // Slight 4px tolerance on outer silhouette edges for tappable muscle polygons.
    String? bestMuscle;
    var bestDistSq = 16.0;
    for (final poly in frontToBackPolys) {
      final mg = poly.muscleGroup;
      if (mg == null) continue;
      if (!poly.bounds.inflate(4.0).contains(point)) continue;
      final dSq = poly.distanceSquaredToCenter(point);
      if (dSq < bestDistSq) {
        bestDistSq = dSq;
        bestMuscle = mg;
      }
    }
    return bestMuscle;
  }

  /// Paints the 3D rotating perspective holo-pedestal & floor reflection grid.
  void paintHoloPedestal(
    Canvas canvas,
    Size size,
    Camera3D camera, {
    double floorY = -1.04,
    Color accentColor = const Color(0xFF00D9FF),
    Color secondaryColor = const Color(0xFF7C5CFF),
    double pulse = 0.0,
  }) {
    final centerProj = camera.project(Vec3(0, floorY, 0), size);
    if (centerProj == null) return;

    // Soft radial floor reflection glow beneath the mannequin's feet.
    final glowRadius = (centerProj.scale * 0.92).clamp(24.0, size.width * 0.48);
    final glowRect = Rect.fromCenter(
      center: centerProj.screen,
      width: glowRadius * 2.1,
      height: glowRadius * (0.55 + 0.55 * camera.pitch.abs()),
    );
    final glowPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          accentColor.withValues(alpha: 0.24 + 0.08 * pulse),
          secondaryColor.withValues(alpha: 0.12),
          Colors.transparent,
        ],
        stops: const [0.0, 0.55, 1.0],
      ).createShader(glowRect);
    canvas.drawOval(glowRect, glowPaint);

    // Subtle 3D perspective grid lines on the holo floor.
    final gridPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85
      ..color = secondaryColor.withValues(alpha: 0.18);
    const gridExtent = 0.92;
    const gridSteps = 4;
    for (var i = -gridSteps; i <= gridSteps; i++) {
      final coord = (i / gridSteps) * gridExtent;
      final a1 = camera.project(Vec3(coord, floorY, -gridExtent), size);
      final a2 = camera.project(Vec3(coord, floorY, gridExtent), size);
      if (a1 != null && a2 != null) {
        canvas.drawLine(a1.screen, a2.screen, gridPaint);
      }
      final b1 = camera.project(Vec3(-gridExtent, floorY, coord), size);
      final b2 = camera.project(Vec3(gridExtent, floorY, coord), size);
      if (b1 != null && b2 != null) {
        canvas.drawLine(b1.screen, b2.screen, gridPaint);
      }
    }

    // Concentric glowing 3D holo rings.
    const radii = [0.46, 0.74, 0.98];
    const segs = 36;
    for (var rIdx = 0; rIdx < radii.length; rIdx++) {
      final rad = radii[rIdx];
      final path = Path();
      var started = false;
      for (var s = 0; s <= segs; s++) {
        final ang = (s / segs) * math.pi * 2;
        final p = camera.project(
          Vec3(math.cos(ang) * rad, floorY, math.sin(ang) * rad),
          size,
        );
        if (p == null) continue;
        if (!started) {
          path.moveTo(p.screen.dx, p.screen.dy);
          started = true;
        } else {
          path.lineTo(p.screen.dx, p.screen.dy);
        }
      }
      if (!started) continue;
      final ringAlpha = rIdx == 1
          ? 0.42 + 0.12 * pulse
          : (rIdx == 0 ? 0.28 : 0.20);
      final ringColor = rIdx == 1 ? accentColor : secondaryColor;
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = rIdx == 1 ? 1.4 : 0.95
          ..color = ringColor.withValues(alpha: ringAlpha),
      );
    }

    // 12 radial holo calibration ticks rotating with the pedestal.
    final tickPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..color = accentColor.withValues(alpha: 0.34);
    for (var i = 0; i < 12; i++) {
      final ang = (i / 12) * math.pi * 2;
      final inner = camera.project(
        Vec3(math.cos(ang) * 0.74, floorY, math.sin(ang) * 0.74),
        size,
      );
      final outer = camera.project(
        Vec3(math.cos(ang) * 0.86, floorY, math.sin(ang) * 0.86),
        size,
      );
      if (inner != null && outer != null) {
        canvas.drawLine(inner.screen, outer.screen, tickPaint);
      }
    }
  }

  /// Renders sorted 3D faces onto [canvas] with batched volumetric neon glow halos
  /// and optional X-Ray wireframe. Returns front-to-back [HitPolygon3D] list for 3D tap hit testing.
  List<HitPolygon3D> paintFaces(
    Canvas canvas,
    Size size,
    List<ProjectedFace3D> sortedFaces, {
    bool xrayMode = false,
    Color wireColor = const Color(0xFF00D9FF),
  }) {
    // Batch halo polygons by quantized (RGB, intensity bucket) so MaskFilter.blur executes
    // only once per unique neon color (~1-6 calls/frame) instead of once per face (~360 calls/frame).
    final outerHaloBatches = <int, ({Color color, Path path})>{};
    final surfaceBloomBatches = <int, ({Color color, Path path})>{};

    for (final pf in sortedFaces) {
      if (!pf.face.castHalo) continue;
      final inten = pf.face.emissiveIntensity;
      if (!inten.isFinite || inten < 0.35) continue;

      final rgb = pf.face.emissiveColor.toARGB32() & 0x00FFFFFF;
      final bucket = ((inten * 5).round().clamp(1, 5));
      final key = (rgb << 4) | bucket;

      final outerAlpha = (inten * 0.30).clamp(0.0, 0.34);
      final outerEntry = outerHaloBatches.putIfAbsent(
        key,
        () => (
          color: pf.face.emissiveColor.withValues(alpha: outerAlpha),
          path: Path(),
        ),
      );
      _addPolygonToPath(outerEntry.path, pf.screenPoints);

      // High-intensity / selected muscles also receive a subtle post-fill volumetric bloom
      // so torso muscles (CHEST, ABS, BACK, LATS) cast neon light onto adjacent obsidian surfaces.
      if (inten >= 0.55) {
        final bloomAlpha = ((inten - 0.35) * 0.28).clamp(0.0, 0.22);
        final bloomEntry = surfaceBloomBatches.putIfAbsent(
          key,
          () => (
            color: pf.face.emissiveColor.withValues(alpha: bloomAlpha),
            path: Path(),
          ),
        );
        _addPolygonToPath(bloomEntry.path, pf.screenPoints);
      }
    }

    // Pass 1: Batched soft outer neon silhouette halo behind the mannequin.
    if (outerHaloBatches.isNotEmpty) {
      final haloPaint = Paint()
        ..style = PaintingStyle.fill
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10);
      for (final entry in outerHaloBatches.values) {
        haloPaint.color = entry.color;
        canvas.drawPath(entry.path, haloPaint);
      }
    }

    // Pass 2: Shaded solid faces + anti-seam hairline + optional X-Ray holographic wireframe.
    final fillPaint = Paint()..style = PaintingStyle.fill;
    final seamPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.55
      ..strokeJoin = StrokeJoin.round;
    final wirePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85
      ..strokeJoin = StrokeJoin.round;

    for (final pf in sortedFaces) {
      final path = _polygonPath(pf.screenPoints);
      fillPaint.color = pf.shadedColor;
      canvas.drawPath(path, fillPaint);

      if (xrayMode) {
        final isActive = pf.face.muscleGroup != null && pf.face.emissiveIntensity > 0.2;
        wirePaint.color = isActive
            ? pf.face.emissiveColor.withValues(alpha: 0.85)
            : wireColor.withValues(alpha: 0.36);
        canvas.drawPath(path, wirePaint);
      } else {
        // Hairline stroke in same shaded tone eliminates sub-pixel polygon seam cracks.
        seamPaint.color = pf.shadedColor;
        canvas.drawPath(path, seamPaint);

        // Crisp neon rim contour on strongly highlighted / selected muscle facets.
        if (pf.face.castHalo && pf.face.emissiveIntensity >= 0.72) {
          wirePaint.color = pf.face.emissiveColor.withValues(alpha: 0.34);
          canvas.drawPath(path, wirePaint);
        }
      }
    }

    // Pass 3: Batched volumetric outer-edge neon bloom over adjacent dark obsidian surfaces.
    if (surfaceBloomBatches.isNotEmpty) {
      final bloomPaint = Paint()
        ..style = PaintingStyle.fill
        ..maskFilter = const MaskFilter.blur(BlurStyle.outer, 7);
      for (final entry in surfaceBloomBatches.values) {
        bloomPaint.color = entry.color;
        canvas.drawPath(entry.path, bloomPaint);
      }
    }

    return extractHitPolygons(sortedFaces);
  }

  static void _addPolygonToPath(Path path, List<Offset> pts) {
    path.moveTo(pts[0].dx, pts[0].dy);
    for (var i = 1; i < pts.length; i++) {
      path.lineTo(pts[i].dx, pts[i].dy);
    }
    path.close();
  }

  static Path _polygonPath(List<Offset> pts) {
    final path = Path();
    _addPolygonToPath(path, pts);
    return path;
  }
}
