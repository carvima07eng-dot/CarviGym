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

/// A 3D shaded polygon face (triangle or quad) with PBR-inspired Phong, AO & emissive params.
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
  final double ao;
  final bool doubleSided;
  final bool castHalo;
  final bool isSelected;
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
    this.ao = 1.0,
    this.doubleSided = false,
    this.castHalo = false,
    this.isSelected = false,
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
    double? ao,
    bool? doubleSided,
    bool? castHalo,
    bool? isSelected,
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
      ao: ao ?? this.ao,
      doubleSided: doubleSided ?? this.doubleSided,
      castHalo: castHalo ?? this.castHalo,
      isSelected: isSelected ?? this.isSelected,
      sortKey: sortKey ?? this.sortKey,
    );
  }
}

/// Studio PBR dual-light + Fresnel rim + dual-lobe specular + chrome horizon shader.
class ShadingRig3D {
  /// Cool-white key light direction in camera-view space (upper front-right).
  final Vec3 keyViewDir;

  /// Secondary cool violet fill light direction in camera-view space (front-left).
  final Vec3 fillViewDir;

  final Color keyColor;
  final Color rimColor;
  final Color secondaryRimColor;
  final Color ambientObsidian;
  final double rimExponent;

  const ShadingRig3D({
    this.keyViewDir = const Vec3(0.46, 0.64, 0.61),
    this.fillViewDir = const Vec3(-0.76, 0.16, 0.63),
    this.keyColor = const Color(0xFFF3F7FF),
    this.rimColor = const Color(0xFF00D9FF),
    this.secondaryRimColor = const Color(0xFF7C5CFF),
    this.ambientObsidian = const Color(0xFF141524),
    this.rimExponent = 2.4,
  });

  static const ShadingRig3D studio = ShadingRig3D();

  /// Soft perceptual highlight rolloff preventing flat channel clipping on bright muscles.
  static double _rolloff(double c) {
    if (!c.isFinite || c <= 0.0) return 0.0;
    if (c > 0.78) {
      final excess = c - 0.78;
      c = 0.78 + excess / (1.0 + 1.8 * excess);
    }
    return c.clamp(0.0, 1.0);
  }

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

    final ao = (face.ao.isFinite ? face.ao : 1.0).clamp(0.15, 1.0);
    final rough = (face.roughness.isFinite ? face.roughness : 0.36).clamp(0.05, 1.0);
    final metal = (face.metallic.isFinite ? face.metallic : 0.18).clamp(0.0, 1.0);

    // Energy-conserving metallic diffuse attenuation.
    final diffAlbedoScale = 1.0 - metal * 0.70;

    // Diffuse key + soft wrap lighting modulated by baked crevice AO.
    final rawKeyDot = n.dot(lKey);
    final rawKeyDiff = math.max(0.0, rawKeyDot) * 0.82 +
        math.max(0.0, (rawKeyDot + 0.35) / 1.35) * 0.16;
    final keyDiff = rawKeyDiff * ao;

    // Secondary front-left cool violet fill light.
    final fillDiff = math.max(0.0, n.dot(lFill)) * 0.42 * ao;

    // Hemispheric obsidian ambient modulated by crevice AO.
    final hemi = (0.20 + 0.12 * (n.y * 0.5 + 0.5)) * ao;

    // Dual-lobe Blinn-Phong specular (broad satin sheen + tight clearcoat crest).
    final halfVec = (lKey + v).normalized();
    final ndoth = math.max(0.0, n.dot(halfVec));
    final specBroad = math.pow(ndoth, 10.0).toDouble() *
        (0.12 + 0.20 * (1.0 - rough)) *
        (0.65 + 0.55 * metal);
    final specTight = math.pow(ndoth, 68.0).toDouble() *
        (0.26 + 0.64 * (1.0 - rough)) *
        (0.75 + 0.55 * metal);
    final spec = (specBroad + specTight) * (0.45 + 0.55 * ao);

    // Fresnel edge rim light: pow(1 - |N·V|, rimExponent) modulated by AO.
    final ndotv = n.dot(v).abs().clamp(0.0, 1.0);
    final rimFactor = math.pow(1.0 - ndotv, rimExponent).toDouble();

    final baseR = face.baseColor.r;
    final baseG = face.baseColor.g;
    final baseB = face.baseColor.b;

    final specTintR = 1.0 * (1.0 - metal * 0.55) + baseR * (metal * 0.55);
    final specTintG = 1.0 * (1.0 - metal * 0.55) + baseG * (metal * 0.55);
    final specTintB = 1.0 * (1.0 - metal * 0.55) + baseB * (metal * 0.55);

    // Procedural studio-horizon chrome reflection band for metallic surfaces (metal > 0.45).
    var envR = 0.0;
    var envG = 0.0;
    var envB = 0.0;
    if (metal > 0.45) {
      final metalFactor = ((metal - 0.45) / 0.55).clamp(0.0, 1.0) * (1.0 - rough * 0.60);
      final signedNdotv = n.dot(v);
      final reflN = signedNdotv >= 0.0 ? n : -n;
      final reflY = (2.0 * ndotv * reflN.y - v.y).clamp(-1.0, 1.0);
      final tSky = ((reflY + 0.08) / 0.52).clamp(0.0, 1.0);
      final skySmooth = tSky * tSky * (3.0 - 2.0 * tSky);
      final bandDist = ((reflY - 0.20).abs() / 0.24).clamp(0.0, 1.0);
      final bandGlow = 1.0 - bandDist * bandDist * (3.0 - 2.0 * bandDist);
      final envStrength = (0.14 + 0.48 * skySmooth + 0.34 * bandGlow) * metalFactor * ao;
      envR = envStrength * (0.58 * keyColor.r + 0.42 * baseR);
      envG = envStrength * (0.60 * keyColor.g + 0.40 * baseG);
      envB = envStrength * (0.66 * keyColor.b + 0.34 * baseB);
    }

    final emissive =
        (face.emissiveIntensity.isFinite ? face.emissiveIntensity : 0.0).clamp(0.0, 1.0);
    final effRim = accentRimOverride ??
        (emissive > 0.12 ? face.emissiveColor : rimColor);
    final rimAxis = (cameraRight != null && cameraRight.isFinite) ? cameraRight : Vec3.unitX;
    final rimBlend = (n.dot(rimAxis) * 0.5 + 0.5).clamp(0.0, 1.0);
    final rimR = effRim.r * rimBlend + secondaryRimColor.r * (1.0 - rimBlend);
    final rimG = effRim.g * rimBlend + secondaryRimColor.g * (1.0 - rimBlend);
    final rimB = effRim.b * rimBlend + secondaryRimColor.b * (1.0 - rimBlend);

    final rimBoost = (0.42 + emissive * 0.52) * ao;

    // Upward holo-pedestal bounce light grounding boots, calves, and lower surfaces.
    final cy = face.centroid.y.isFinite ? face.centroid.y : 0.0;
    final upBounce =
        math.max(0.0, -n.y) * ((0.2 - cy).clamp(0.0, 1.2) / 1.2) * 0.20;

    // Tempered emissive floor preserves 3D gradient & crisp white specular crests.
    final emissiveGain = emissive * (0.26 + 0.26 * keyDiff);

    final rawR = baseR * diffAlbedoScale * (hemi + keyDiff * keyColor.r) +
        ambientObsidian.r * 0.18 * ao +
        baseR * diffAlbedoScale * fillDiff * secondaryRimColor.r * 0.65 +
        spec * specTintR * keyColor.r +
        envR +
        rimFactor * rimR * rimBoost +
        upBounce * effRim.r +
        face.emissiveColor.r * emissiveGain;

    final rawG = baseG * diffAlbedoScale * (hemi + keyDiff * keyColor.g) +
        ambientObsidian.g * 0.18 * ao +
        baseG * diffAlbedoScale * fillDiff * secondaryRimColor.g * 0.65 +
        spec * specTintG * keyColor.g +
        envG +
        rimFactor * rimG * rimBoost +
        upBounce * effRim.g +
        face.emissiveColor.g * emissiveGain;

    final rawB = baseB * diffAlbedoScale * (hemi + keyDiff * keyColor.b) +
        ambientObsidian.b * 0.18 * ao +
        baseB * diffAlbedoScale * fillDiff * secondaryRimColor.b * 0.65 +
        spec * specTintB * keyColor.b +
        envB +
        rimFactor * rimB * rimBoost +
        upBounce * effRim.b +
        face.emissiveColor.b * emissiveGain;

    final safeAlphaMult = alphaMultiplier.isFinite ? alphaMultiplier : 1.0;
    final alpha = (face.baseColor.a * safeAlphaMult).clamp(0.0, 1.0);
    return Color.from(
      alpha: alpha,
      red: _rolloff(rawR),
      green: _rolloff(rawG),
      blue: _rolloff(rawB),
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
  final double ndotv;
  final bool isBackfacing;

  const ProjectedFace3D({
    required this.face,
    required this.screenPoints,
    required this.depth,
    required this.shadedColor,
    required this.originalIndex,
    this.ndotv = 1.0,
    this.isBackfacing = false,
  });
}

/// Pure-Flutter Canvas 3D renderer with Painter's Z-sorting, backface culling,
/// studio PBR+Rim lighting, volumetric neon glow, muscle striations, 3-path X-Ray,
/// grounded holo-pedestal, and 3D motion trajectory guide.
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
      final isBackfacing = facing < 0.0;

      // Strict backface culling for closed solids (skipped in X-Ray mode for holographic depth).
      if (!xrayMode) {
        if (!face.doubleSided && facing <= 0.0) continue;
      }
      if (isBackfacing) n = -n;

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
      final ndotv = n.dot(viewDir).abs().clamp(0.0, 1.0);
      final isActiveMuscle = face.muscleGroup != null && face.emissiveIntensity > 0.15;

      final double alphaMult;
      if (xrayMode) {
        if (isActiveMuscle) {
          alphaMult = isBackfacing ? 0.34 : 0.86;
        } else if (isBackfacing) {
          alphaMult = 0.08;
        } else {
          final rimFactor = math.pow(1.0 - ndotv, shadingRig.rimExponent).toDouble();
          alphaMult = 0.18 + 0.22 * rimFactor;
        }
      } else {
        alphaMult = 1.0;
      }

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
        ndotv: ndotv,
        isBackfacing: isBackfacing,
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

  /// Paints a yaw-invariant grounded 3D perspective holo-pedestal, circularly clipped
  /// reflection grid, 3D plinth bevel rim, and optional grounded contact shadows.
  void paintHoloPedestal(
    Canvas canvas,
    Size size,
    Camera3D camera, {
    double floorY = -1.04,
    Color accentColor = const Color(0xFF00D9FF),
    Color secondaryColor = const Color(0xFF7C5CFF),
    double pulse = 0.0,
    List<Vec3> shadowAnchors = const [],
  }) {
    if (size.width <= 0 || size.height <= 0) return;
    final centerProj = camera.project(Vec3(0, floorY, 0), size);
    if (centerProj == null) return;

    // Project outer holo ring first so radial floor glow matches exact projected disc bounds
    // across every camera yaw and pitch (100% yaw-invariant).
    const radii = [0.40, 0.64, 0.85];
    const segs = 36;
    final outerRad = radii.last;
    final isSlim = size.height <= 180.0;
    final plinthDrop = isSlim ? 0.012 : 0.022;

    final outerRingPts = <Offset>[];
    final plinthRingPts = <Offset>[];
    var minX = double.infinity;
    var maxX = double.negativeInfinity;
    var minY = double.infinity;
    var maxY = double.negativeInfinity;

    for (var s = 0; s <= segs; s++) {
      final ang = (s / segs) * math.pi * 2;
      final wx = math.cos(ang) * outerRad;
      final wz = math.sin(ang) * outerRad;
      final topPt = camera.project(Vec3(wx, floorY, wz), size);
      if (topPt != null) {
        outerRingPts.add(topPt.screen);
        if (topPt.screen.dx < minX) minX = topPt.screen.dx;
        if (topPt.screen.dx > maxX) maxX = topPt.screen.dx;
        if (topPt.screen.dy < minY) minY = topPt.screen.dy;
        if (topPt.screen.dy > maxY) maxY = topPt.screen.dy;
      }
      final botPt = camera.project(Vec3(wx, floorY - plinthDrop, wz), size);
      if (botPt != null) {
        plinthRingPts.add(botPt.screen);
      }
    }

    // Soft radial floor reflection glow fitted directly to projected outer-ring bounding box.
    final Rect glowRect;
    if (minX.isFinite && maxX > minX + 4.0 && maxY > minY + 2.0) {
      glowRect = Rect.fromLTRB(minX, minY, maxX, maxY);
    } else {
      final fallbackR = (centerProj.scale * outerRad).clamp(20.0, size.width * 0.44);
      glowRect = Rect.fromCenter(
        center: centerProj.screen,
        width: fallbackR * 2.0,
        height: fallbackR * (0.45 + 0.55 * camera.pitch.abs()),
      );
    }
    final glowPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          accentColor.withValues(alpha: 0.24 + 0.08 * pulse),
          secondaryColor.withValues(alpha: 0.12),
          Colors.transparent,
        ],
        stops: const [0.0, 0.58, 1.0],
      ).createShader(glowRect);
    canvas.drawOval(glowRect, glowPaint);

    // Subtle 3D plinth rim ring beneath outer edge for physical turntable depth.
    if (plinthRingPts.length >= 4) {
      final plinthPath = Path()..moveTo(plinthRingPts[0].dx, plinthRingPts[0].dy);
      for (var i = 1; i < plinthRingPts.length; i++) {
        plinthPath.lineTo(plinthRingPts[i].dx, plinthRingPts[i].dy);
      }
      canvas.drawPath(
        plinthPath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = isSlim ? 0.85 : 1.35
          ..color = secondaryColor.withValues(alpha: 0.26),
      );
    }

    // Subtle 3D perspective grid lines cleanly clipped inside the circular holo disc (r = 0.84).
    final gridPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = isSlim ? 0.70 : 0.85
      ..color = secondaryColor.withValues(alpha: 0.18);
    const clipRadSq = 0.84 * 0.84;
    const gridExtent = 0.76;
    const gridSteps = 4;
    for (var i = -gridSteps; i <= gridSteps; i++) {
      final coord = (i / gridSteps) * gridExtent;
      final remSq = clipRadSq - coord * coord;
      if (remSq <= 0.001) continue;
      final halfSpan = math.sqrt(remSq);
      final a1 = camera.project(Vec3(coord, floorY, -halfSpan), size);
      final a2 = camera.project(Vec3(coord, floorY, halfSpan), size);
      if (a1 != null && a2 != null) {
        canvas.drawLine(a1.screen, a2.screen, gridPaint);
      }
      final b1 = camera.project(Vec3(-halfSpan, floorY, coord), size);
      final b2 = camera.project(Vec3(halfSpan, floorY, coord), size);
      if (b1 != null && b2 != null) {
        canvas.drawLine(b1.screen, b2.screen, gridPaint);
      }
    }

    // Concentric glowing 3D holo rings ([0.40, 0.64, 0.85]).
    for (var rIdx = 0; rIdx < radii.length; rIdx++) {
      final path = Path();
      var started = false;
      if (rIdx == radii.length - 1) {
        for (final pt in outerRingPts) {
          if (!started) {
            path.moveTo(pt.dx, pt.dy);
            started = true;
          } else {
            path.lineTo(pt.dx, pt.dy);
          }
        }
      } else {
        final rad = radii[rIdx];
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
      }
      if (!started) continue;
      final ringAlpha = rIdx == 1
          ? 0.44 + 0.12 * pulse
          : (rIdx == 0 ? 0.28 : 0.24);
      final ringColor = rIdx == 1 ? accentColor : secondaryColor;
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = rIdx == 1 ? (isSlim ? 1.1 : 1.4) : (isSlim ? 0.75 : 0.95)
          ..color = ringColor.withValues(alpha: ringAlpha),
      );
    }

    // 12 radial holo calibration ticks neatly nestled between middle & outer rings.
    final tickPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = isSlim ? 0.85 : 1.1
      ..color = accentColor.withValues(alpha: 0.34);
    for (var i = 0; i < 12; i++) {
      final ang = (i / 12) * math.pi * 2;
      final cosA = math.cos(ang);
      final sinA = math.sin(ang);
      final inner = camera.project(Vec3(cosA * 0.64, floorY, sinA * 0.64), size);
      final outer = camera.project(Vec3(cosA * 0.76, floorY, sinA * 0.76), size);
      if (inner != null && outer != null) {
        canvas.drawLine(inner.screen, outer.screen, tickPaint);
      }
    }

    // Grounded soft contact shadow ellipses projected onto `floorY` for boots/equipment.
    // Projected along camera-right & camera-forward XZ axes so ellipse area stays 100% yaw-invariant.
    if (shadowAnchors.isNotEmpty) {
      var camRightXZ = Vec3(camera.right.x, 0.0, camera.right.z).normalized();
      if (camRightXZ.lengthSquared < 0.5) camRightXZ = Vec3.unitX;
      var camFwdXZ = Vec3(camera.forward.x, 0.0, camera.forward.z).normalized();
      if (camFwdXZ.lengthSquared < 0.5) camFwdXZ = Vec3.unitZ;

      for (final anchor in shadowAnchors) {
        if (!anchor.isFinite) continue;
        final heightAbove = math.max(0.0, anchor.y - floorY - 0.12).clamp(0.0, 1.4);
        final shadowRad = 0.135 + heightAbove * 0.085;
        final heightAtten = (1.0 - heightAbove * 0.42).clamp(0.32, 1.0);

        final groundPt = Vec3(anchor.x, floorY, anchor.z);
        final c = camera.project(groundPt, size);
        final pR = camera.project(groundPt + camRightXZ * shadowRad, size);
        final pL = camera.project(groundPt - camRightXZ * shadowRad, size);
        final pF = camera.project(groundPt + camFwdXZ * shadowRad, size);
        final pB = camera.project(groundPt - camFwdXZ * shadowRad, size);
        if (c == null || pR == null || pL == null || pF == null || pB == null) {
          continue;
        }
        final sMinX = math.min(math.min(pR.screen.dx, pL.screen.dx), math.min(pF.screen.dx, pB.screen.dx));
        final sMaxX = math.max(math.max(pR.screen.dx, pL.screen.dx), math.max(pF.screen.dx, pB.screen.dx));
        final sMinY = math.min(math.min(pR.screen.dy, pL.screen.dy), math.min(pF.screen.dy, pB.screen.dy));
        final sMaxY = math.max(math.max(pR.screen.dy, pL.screen.dy), math.max(pF.screen.dy, pB.screen.dy));
        if (sMaxX - sMinX < 2.0 || sMaxY - sMinY < 1.0) continue;

        final shadowRect = Rect.fromLTRB(sMinX, sMinY, sMaxX, sMaxY);
        final shadowPaint = Paint()
          ..shader = RadialGradient(
            colors: [
              const Color(0xFF04050C).withValues(alpha: 0.68 * heightAtten),
              const Color(0xFF04050C).withValues(alpha: 0.24 * heightAtten),
              Colors.transparent,
            ],
            stops: const [0.0, 0.55, 1.0],
          ).createShader(shadowRect);
        canvas.drawOval(shadowRect, shadowPaint);
      }
    }
  }

  /// Renders a 3D motion trajectory arc guide (dashed full-ROM spline, glowing live
  /// progress trail, tangent-aligned directional chevron, and peak-ROM target ring).
  static void paintTrajectoryGuide(
    Canvas canvas,
    Size size,
    Camera3D camera, {
    required List<Vec3> pathPoints,
    required double repProgress,
    required bool isConcentric,
    required Color phaseColor,
    bool forwardOnConcentric = true,
    bool isPaused = false,
  }) {
    if (size.width <= 0 || size.height <= 0 || pathPoints.length < 2) return;
    final scale = (size.height / 310.0).clamp(0.65, 1.15);

    // Project all valid 3D samples preserving indices so near-plane clipping never skews repProgress.
    final projPts = <Offset?>[
      for (final pt in pathPoints) pt.isFinite ? camera.project(pt, size)?.screen : null,
    ];
    var validCount = 0;
    for (final p in projPts) {
      if (p != null) validCount++;
    }
    if (validCount < 2) return;

    // 1. Translucent dashed full-ROM reference guide.
    final dashPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.35 * scale
      ..strokeCap = StrokeCap.round
      ..color = phaseColor.withValues(alpha: 0.26);
    for (var i = 0; i < projPts.length - 1; i++) {
      final a = projPts[i];
      final b = projPts[i + 1];
      if (a == null || b == null) continue;
      final segEnd = Offset.lerp(a, b, 0.62)!;
      canvas.drawLine(a, segEnd, dashPaint);
    }

    // Subtle start-ROM dot & peak-ROM target marker ring.
    if (projPts.first != null) {
      canvas.drawCircle(
        projPts.first!,
        2.1 * scale,
        Paint()..color = phaseColor.withValues(alpha: 0.36),
      );
    }
    if (projPts.last != null) {
      canvas.drawCircle(
        projPts.last!,
        4.4 * scale,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.35 * scale
          ..color = phaseColor.withValues(alpha: 0.58),
      );
    }

    // 2. Evaluate live progress head & tangent directly in 3D world space before projecting.
    final clampedRep = (repProgress.isFinite ? repProgress : 0.0).clamp(0.0, 1.0);
    final scaledIdx = clampedRep * (pathPoints.length - 1);
    final segIdx = scaledIdx.floor().clamp(0, pathPoints.length - 2);
    final segFrac = (scaledIdx - segIdx).clamp(0.0, 1.0);
    final p0 = pathPoints[segIdx];
    final p1 = pathPoints[segIdx + 1];
    if (!p0.isFinite || !p1.isFinite) return;
    final liveWorld = p0.lerp(p1, segFrac);
    final liveProj = camera.project(liveWorld, size);
    if (liveProj == null) return;
    final liveHead = liveProj.screen;

    if (clampedRep > 0.01) {
      final trailPath = Path();
      var trailStarted = false;
      for (var i = 0; i <= segIdx; i++) {
        final pt = projPts[i];
        if (pt == null) {
          trailStarted = false;
          continue;
        }
        if (!trailStarted) {
          trailPath.moveTo(pt.dx, pt.dy);
          trailStarted = true;
        } else {
          trailPath.lineTo(pt.dx, pt.dy);
        }
      }
      if (trailStarted) {
        trailPath.lineTo(liveHead.dx, liveHead.dy);

        // Soft translucent outer glow stroke (zero extra MaskFilter.blur cost).
        canvas.drawPath(
          trailPath,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 4.4 * scale
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..color = phaseColor.withValues(alpha: 0.20),
        );
        canvas.drawPath(
          trailPath,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0 * scale
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..color = Color.lerp(phaseColor, Colors.white, 0.35)!.withValues(alpha: 0.88),
        );
      }
    }

    // 3. Isometric pause beacon OR tangent-aligned 3D directional chevron.
    final coreColor = Color.lerp(phaseColor, Colors.white, 0.55)!.withValues(alpha: 0.95);
    if (isPaused) {
      canvas.drawCircle(
        liveHead,
        6.2 * scale,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6 * scale
          ..color = phaseColor.withValues(alpha: 0.52),
      );
      canvas.drawCircle(liveHead, 3.0 * scale, Paint()..color = coreColor);
      return;
    }

    final pPrev = projPts[segIdx];
    final pNext = projPts[segIdx + 1];
    var tangent = (pPrev != null && pNext != null) ? (pNext - pPrev) : Offset.zero;
    if (tangent.distanceSquared < 2.25) {
      final winA = projPts[math.max(0, segIdx - 1)];
      final winB = projPts[math.min(projPts.length - 1, segIdx + 2)];
      if (winA != null && winB != null) {
        tangent = winB - winA;
      }
    }

    final movingForward = forwardOnConcentric ? isConcentric : !isConcentric;
    if (!movingForward) {
      tangent = Offset(-tangent.dx, -tangent.dy);
    }

    if (tangent.distanceSquared >= 2.25) {
      final invLen = 1.0 / tangent.distance;
      final tx = tangent.dx * invLen;
      final ty = tangent.dy * invLen;
      final px = -ty;
      final py = tx;
      final armLen = 6.8 * scale;
      final spread = 4.2 * scale;
      final tip = Offset(liveHead.dx + tx * 2.2 * scale, liveHead.dy + ty * 2.2 * scale);
      final wingL = Offset(tip.dx - tx * armLen + px * spread, tip.dy - ty * armLen + py * spread);
      final wingR = Offset(tip.dx - tx * armLen - px * spread, tip.dy - ty * armLen - py * spread);

      final chevPath = Path()
        ..moveTo(wingL.dx, wingL.dy)
        ..lineTo(tip.dx, tip.dy)
        ..lineTo(wingR.dx, wingR.dy);
      canvas.drawPath(
        chevPath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.8 * scale
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = phaseColor.withValues(alpha: 0.30),
      );
      canvas.drawPath(
        chevPath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.85 * scale
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = coreColor,
      );
    } else {
      canvas.drawCircle(liveHead, 3.2 * scale, Paint()..color = coreColor);
    }
  }

  /// Renders sorted 3D faces onto [canvas] with capped volumetric neon glow halos,
  /// occlusion-aware batched 3D muscle-fiber striations, grazing rims, and 3-path X-Ray hierarchy.
  /// Returns front-to-back [HitPolygon3D] list for 3D tap hit testing.
  List<HitPolygon3D> paintFaces(
    Canvas canvas,
    Size size,
    List<ProjectedFace3D> sortedFaces, {
    bool xrayMode = false,
    Color wireColor = const Color(0xFF00D9FF),
  }) {
    // Batch halo polygons by RGB (capped to <=4 Pass-1 halos + <=2 Pass-3 blooms = <=6 GPU blur passes).
    // Selected muscles carry priority so they are never evicted in worst-case 7-tier Ranks mode.
    final outerHaloBatches =
        <int, ({Color color, double maxInten, bool hasSelected, Path path})>{};
    final surfaceBloomBatches =
        <int, ({Color color, double maxInten, bool hasSelected, Path path})>{};

    for (final pf in sortedFaces) {
      if (!pf.face.castHalo && !pf.face.isSelected) continue;
      final inten = pf.face.emissiveIntensity;
      if (!inten.isFinite || (!pf.face.isSelected && inten < 0.45)) continue;

      final rgb = pf.face.emissiveColor.toARGB32() & 0x00FFFFFF;
      final outerAlpha = (inten * 0.30).clamp(0.0, 0.34);
      final existingOuter = outerHaloBatches[rgb];
      if (existingOuter == null) {
        final p = Path();
        _addPolygonToPath(p, pf.screenPoints);
        outerHaloBatches[rgb] = (
          color: pf.face.emissiveColor.withValues(alpha: outerAlpha),
          maxInten: inten,
          hasSelected: pf.face.isSelected,
          path: p,
        );
      } else {
        _addPolygonToPath(existingOuter.path, pf.screenPoints);
        final nextSel = existingOuter.hasSelected || pf.face.isSelected;
        if (inten > existingOuter.maxInten || nextSel != existingOuter.hasSelected) {
          outerHaloBatches[rgb] = (
            color: inten > existingOuter.maxInten
                ? pf.face.emissiveColor.withValues(alpha: outerAlpha)
                : existingOuter.color,
            maxInten: math.max(inten, existingOuter.maxInten),
            hasSelected: nextSel,
            path: existingOuter.path,
          );
        }
      }

      // Pass 3 volumetric bloom strictly reserved for high-intensity (>= 0.78) or selected muscles.
      if (inten >= 0.78 || pf.face.isSelected) {
        final bloomAlpha = ((inten - 0.42) * 0.34).clamp(0.08, 0.22);
        final existingBloom = surfaceBloomBatches[rgb];
        if (existingBloom == null) {
          final p = Path();
          _addPolygonToPath(p, pf.screenPoints);
          surfaceBloomBatches[rgb] = (
            color: pf.face.emissiveColor.withValues(alpha: bloomAlpha),
            maxInten: inten,
            hasSelected: pf.face.isSelected,
            path: p,
          );
        } else {
          _addPolygonToPath(existingBloom.path, pf.screenPoints);
          final nextSel = existingBloom.hasSelected || pf.face.isSelected;
          if (inten > existingBloom.maxInten || nextSel != existingBloom.hasSelected) {
            surfaceBloomBatches[rgb] = (
              color: inten > existingBloom.maxInten
                  ? pf.face.emissiveColor.withValues(alpha: bloomAlpha)
                  : existingBloom.color,
              maxInten: math.max(inten, existingBloom.maxInten),
              hasSelected: nextSel,
              path: existingBloom.path,
            );
          }
        }
      }
    }

    // Pass 1: Capped batched soft outer neon silhouette halo behind the mannequin (max 4 blur calls).
    if (outerHaloBatches.isNotEmpty) {
      final outerList = outerHaloBatches.values.toList(growable: false);
      if (outerList.length > 4) {
        outerList.sort((a, b) {
          if (a.hasSelected != b.hasSelected) return a.hasSelected ? -1 : 1;
          return b.maxInten.compareTo(a.maxInten);
        });
      }
      final limit = math.min(outerList.length, 4);
      final haloPaint = Paint()
        ..style = PaintingStyle.fill
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10);
      for (var i = 0; i < limit; i++) {
        haloPaint.color = outerList[i].color;
        canvas.drawPath(outerList[i].path, haloPaint);
      }
    }

    // Pass 2: Shaded solid faces + anti-seam hairline + grazing rims + batched striations / 3-path X-Ray.
    final fillPaint = Paint()..style = PaintingStyle.fill;
    final seamPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.55
      ..strokeJoin = StrokeJoin.round;
    final rimWirePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85
      ..strokeJoin = StrokeJoin.round;

    // 3-path flagship X-Ray accumulators (used only when xrayMode == true).
    Path? xrayBackGhostPath;
    Path? xrayFrontHoloPath;
    Map<int, ({Color color, Path path})>? xrayActivePaths;
    if (xrayMode) {
      xrayBackGhostPath = Path();
      xrayFrontHoloPath = Path();
      xrayActivePaths = <int, ({Color color, Path path})>{};
    }

    // Precompute compact 2D AABBs once for solid-mode occlusion-aware striation culling.
    Float64List? faceBounds;
    if (!xrayMode && sortedFaces.isNotEmpty) {
      faceBounds = _computeFaceBounds(sortedFaces);
    }

    // Batched 3D muscle-fiber striation accumulators (max 3 Paths by emissive color).
    final striationBatches = <int, ({Color color, Path path})>{};
    Path? striationOverflowPath;

    for (var i = 0; i < sortedFaces.length; i++) {
      final pf = sortedFaces[i];
      final path = _polygonPath(pf.screenPoints);
      fillPaint.color = pf.shadedColor;
      canvas.drawPath(path, fillPaint);

      if (xrayMode) {
        final isActive = pf.face.muscleGroup != null && pf.face.emissiveIntensity > 0.15;
        if (pf.isBackfacing) {
          _addPolygonToPath(xrayBackGhostPath!, pf.screenPoints);
        } else if (isActive) {
          final rgb = pf.face.emissiveColor.toARGB32() & 0x00FFFFFF;
          final entry = xrayActivePaths!.putIfAbsent(
            rgb,
            () => (
              color: pf.face.emissiveColor.withValues(alpha: 0.92),
              path: Path(),
            ),
          );
          _addPolygonToPath(entry.path, pf.screenPoints);
        } else {
          _addPolygonToPath(xrayFrontHoloPath!, pf.screenPoints);
        }
      } else {
        // Hairline stroke in same shaded tone eliminates sub-pixel polygon seam cracks.
        seamPaint.color = pf.shadedColor;
        canvas.drawPath(path, seamPaint);

        // Grazing-edge neon rim ONLY on silhouette-grazing active facets (ndotv < 0.40),
        // preventing harsh wireframe lines across front-facing muscle interiors.
        if (pf.face.castHalo && pf.face.emissiveIntensity >= 0.72 && pf.ndotv < 0.40) {
          rimWirePaint.color = pf.face.emissiveColor.withValues(alpha: 0.38);
          canvas.drawPath(path, rimWirePaint);
        }

        // Occlusion-aware batched 3D muscle-fiber striations across active front-facing quads.
        if (pf.face.muscleGroup != null &&
            pf.face.emissiveIntensity >= 0.35 &&
            pf.screenPoints.length == 4 &&
            pf.face.vertices.length == 4 &&
            pf.ndotv > 0.25) {
          final rgb = pf.face.emissiveColor.toARGB32() & 0x00FFFFFF;
          Path targetPath;
          final existing = striationBatches[rgb];
          if (existing != null) {
            targetPath = existing.path;
          } else if (striationBatches.length < 2) {
            final p = Path();
            final tint = Color.lerp(pf.face.emissiveColor, Colors.white, 0.45)!
                .withValues(alpha: 0.28);
            striationBatches[rgb] = (color: tint, path: p);
            targetPath = p;
          } else {
            targetPath = (striationOverflowPath ??= Path());
          }
          _addQuadStriations(
            targetPath,
            pf.screenPoints,
            pf.face.vertices,
            sortedFaces: sortedFaces,
            faceBounds: faceBounds!,
            faceIndex: i,
          );
        }
      }
    }

    if (xrayMode) {
      // 3-path X-Ray depth hierarchy: back ghost -> front holo -> active muscle highlight.
      canvas.drawPath(
        xrayBackGhostPath!,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.55
          ..strokeJoin = StrokeJoin.round
          ..color = wireColor.withValues(alpha: 0.13),
      );
      canvas.drawPath(
        xrayFrontHoloPath!,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.85
          ..strokeJoin = StrokeJoin.round
          ..color = wireColor.withValues(alpha: 0.44),
      );
      final activePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.05
        ..strokeJoin = StrokeJoin.round;
      for (final entry in xrayActivePaths!.values) {
        activePaint.color = entry.color;
        canvas.drawPath(entry.path, activePaint);
      }
    } else {
      // Draw 1–3 batched 3D muscle-fiber striation Paths (zero Z-bleed over foreground geometry).
      if (striationBatches.isNotEmpty || striationOverflowPath != null) {
        final striationPaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.75
          ..strokeCap = StrokeCap.round;
        for (final entry in striationBatches.values) {
          striationPaint.color = entry.color;
          canvas.drawPath(entry.path, striationPaint);
        }
        if (striationOverflowPath != null) {
          striationPaint.color = Colors.white.withValues(alpha: 0.24);
          canvas.drawPath(striationOverflowPath, striationPaint);
        }
      }
    }

    // Pass 3: Capped batched volumetric outer-edge neon bloom (max 2 blur calls).
    if (surfaceBloomBatches.isNotEmpty) {
      final bloomList = surfaceBloomBatches.values.toList(growable: false);
      if (bloomList.length > 2) {
        bloomList.sort((a, b) {
          if (a.hasSelected != b.hasSelected) return a.hasSelected ? -1 : 1;
          return b.maxInten.compareTo(a.maxInten);
        });
      }
      final limit = math.min(bloomList.length, 2);
      final bloomPaint = Paint()
        ..style = PaintingStyle.fill
        ..maskFilter = const MaskFilter.blur(BlurStyle.outer, 7);
      for (var i = 0; i < limit; i++) {
        bloomPaint.color = bloomList[i].color;
        canvas.drawPath(bloomList[i].path, bloomPaint);
      }
    }

    return extractHitPolygons(sortedFaces);
  }

  static Float64List _computeFaceBounds(List<ProjectedFace3D> faces) {
    final bounds = Float64List(faces.length * 4);
    for (var i = 0; i < faces.length; i++) {
      final pts = faces[i].screenPoints;
      var minX = pts[0].dx;
      var maxX = pts[0].dx;
      var minY = pts[0].dy;
      var maxY = pts[0].dy;
      for (var k = 1; k < pts.length; k++) {
        final p = pts[k];
        if (p.dx < minX) minX = p.dx;
        if (p.dx > maxX) maxX = p.dx;
        if (p.dy < minY) minY = p.dy;
        if (p.dy > maxY) maxY = p.dy;
      }
      final base = i * 4;
      bounds[base] = minX;
      bounds[base + 1] = minY;
      bounds[base + 2] = maxX;
      bounds[base + 3] = maxY;
    }
    return bounds;
  }

  static bool _pointInScreenPoly(double px, double py, List<Offset> pts) {
    var inside = false;
    for (var i = 0, j = pts.length - 1; i < pts.length; j = i++) {
      final pi = pts[i];
      final pj = pts[j];
      if ((pi.dy > py) != (pj.dy > py)) {
        final denom = pj.dy - pi.dy;
        if (denom.abs() > 1e-12 &&
            px < (pj.dx - pi.dx) * (py - pi.dy) / denom + pi.dx) {
          inside = !inside;
        }
      }
    }
    return inside;
  }

  static bool _isOccludedByCloserFace(
    double px,
    double py,
    List<ProjectedFace3D> sortedFaces,
    Float64List faceBounds,
    int faceIndex,
  ) {
    final n = sortedFaces.length;
    for (var j = faceIndex + 1; j < n; j++) {
      final b = j * 4;
      if (px < faceBounds[b] ||
          px > faceBounds[b + 2] ||
          py < faceBounds[b + 1] ||
          py > faceBounds[b + 3]) {
        continue;
      }
      if (_pointInScreenPoly(px, py, sortedFaces[j].screenPoints)) {
        return true;
      }
    }
    return false;
  }

  /// Appends 2 inner muscle-fiber striation strokes inset 12% from quad edges along the
  /// quad's camera-invariant 3D longitudinal axis, skipping segments occluded by closer faces.
  static void _addQuadStriations(
    Path path,
    List<Offset> pts,
    List<Vec3> worldVerts, {
    required List<ProjectedFace3D> sortedFaces,
    required Float64List faceBounds,
    required int faceIndex,
  }) {
    final p0 = pts[0];
    final p1 = pts[1];
    final p2 = pts[2];
    final p3 = pts[3];

    final screenSpanASq = ((p1 - p0).distanceSquared + (p2 - p3).distanceSquared) * 0.5;
    final screenSpanBSq = ((p3 - p0).distanceSquared + (p2 - p1).distanceSquared) * 0.5;
    if (math.max(screenSpanASq, screenSpanBSq) < 25.0) return;

    // Determine dominant fiber axis in 3D world space so striations never snap 90° during orbit.
    final wSpanASq =
        (worldVerts[1] - worldVerts[0]).lengthSquared + (worldVerts[2] - worldVerts[3]).lengthSquared;
    final wSpanBSq =
        (worldVerts[3] - worldVerts[0]).lengthSquared + (worldVerts[2] - worldVerts[1]).lengthSquared;
    final alongB = wSpanBSq >= wSpanASq;

    Offset bilerp(double u, double v) {
      final tx = p0.dx + (p1.dx - p0.dx) * u;
      final ty = p0.dy + (p1.dy - p0.dy) * u;
      final bx = p3.dx + (p2.dx - p3.dx) * u;
      final by = p3.dy + (p2.dy - p3.dy) * u;
      return Offset(tx + (bx - tx) * v, ty + (by - ty) * v);
    }

    const lanes = [0.34, 0.66];
    const insetLo = 0.12;
    const insetHi = 0.88;
    for (final lane in lanes) {
      final a = alongB ? bilerp(lane, insetLo) : bilerp(insetLo, lane);
      final b = alongB ? bilerp(lane, insetHi) : bilerp(insetHi, lane);
      final mid = Offset((a.dx + b.dx) * 0.5, (a.dy + b.dy) * 0.5);
      final occA = _isOccludedByCloserFace(a.dx, a.dy, sortedFaces, faceBounds, faceIndex);
      final occM = _isOccludedByCloserFace(mid.dx, mid.dy, sortedFaces, faceBounds, faceIndex);
      final occB = _isOccludedByCloserFace(b.dx, b.dy, sortedFaces, faceBounds, faceIndex);
      if (occA && occM && occB) continue;
      if (!occA && !occM && !occB) {
        path.moveTo(a.dx, a.dy);
        path.lineTo(b.dx, b.dy);
      } else if (!occA && !occM) {
        path.moveTo(a.dx, a.dy);
        path.lineTo(mid.dx, mid.dy);
      } else if (!occM && !occB) {
        path.moveTo(mid.dx, mid.dy);
        path.lineTo(b.dx, b.dy);
      }
    }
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
