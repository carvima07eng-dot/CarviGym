import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:carvigym/config/theme.dart';
import 'package:carvigym/features/form_coach/pose_analyzer.dart';
import 'package:carvigym/features/form_coach/spotter_voice_listener.dart';
import 'package:carvigym/features/form_coach/voice_coach.dart';
import 'package:carvigym/features/form_coach/yuv_nv21_converter.dart';
import 'package:carvigym/providers/workout_provider.dart';
import 'package:carvigym/repositories/coach_repository.dart';
import 'package:carvigym/screens/form_coach/form_scanner_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:speech_to_text/speech_to_text.dart';

Future<void> _loadFonts() async {
  final families = {
    'Poppins': ['Regular', 'Medium', 'SemiBold', 'Bold'],
    'BarlowCondensed': ['SemiBold', 'Bold', 'ExtraBold'],
  };
  for (final entry in families.entries) {
    final loader = FontLoader(entry.key);
    for (final weight in entry.value) {
      final bytes =
          File('assets/fonts/${entry.key}-$weight.ttf').readAsBytesSync();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  }
}

class _FailingCoachRepo extends CoachRepository {
  _FailingCoachRepo() : super(Dio());

  @override
  Future<({String reply, String source, String? suggestedAction})> spotterChat({
    required String question,
    required String exerciseName,
    required String profile,
    int? reps,
    int? formScore,
    double? primaryAngle,
    double? secondaryAngle,
    double? minAngleReached,
    double? currentVelocity,
    double? avgVelocity,
    double? velocityLossPct,
    int? estimatedRir,
    List<String> recentIssues = const [],
    List<String> recentExchanges = const [],
    CancelToken? cancelToken,
    Duration receiveTimeout = const Duration(milliseconds: 4500),
  }) async {
    throw DioException(requestOptions: RequestOptions(path: '/coach/spotter-chat'));
  }
}

/// Helper: creates normalized PosePoints from physical pixel coordinates inside
/// an image of dimensions `(w, h)`.
PosePoint _px(double xPx, double yPx, double w, double h,
    {double likelihood = 0.95}) {
  return PosePoint(xPx / w, yPx / h, likelihood: likelihood);
}

/// Builds a portrait/landscape frame where a 3-point angle (a-b-c) has an exact
/// physical angle in pixel space, tilted at 45° so naive non-isotropic math
/// suffers maximal aspect-ratio distortion.
PoseFrame _pixelSpaceSquatFrame({
  required double imgW,
  required double imgH,
  required double kneeAngleDeg,
  double torsoLeanDeg = 20.0,
  int timestampMs = 0,
  double hipVerticalShiftPx = 0.0,
}) {
  final cx = imgW * 0.5;
  final cy = imgH * 0.65;
  final segLen = imgW * 0.28; // physical segment length in pixels

  // Lower leg tilted 30° from vertical so both X and Y contribute heavily
  const shinTiltRad = 30.0 * math.pi / 180.0;
  final kneeX = cx;
  final kneeY = cy + hipVerticalShiftPx * 0.1;
  final ankleX = kneeX - segLen * math.sin(shinTiltRad);
  final ankleY = kneeY + segLen * math.cos(shinTiltRad);

  // Thigh vector rotated by kneeAngleDeg from knee->ankle vector
  final shinAngle = math.atan2(ankleY - kneeY, ankleX - kneeX);
  final thighAngle = shinAngle - kneeAngleDeg * math.pi / 180.0;
  final hipX = kneeX + segLen * math.cos(thighAngle);
  final hipY = kneeY + segLen * math.sin(thighAngle);

  final torsoRad = torsoLeanDeg * math.pi / 180.0;
  final torsoLen = imgW * 0.34;
  final shoulderX = hipX + torsoLen * math.sin(torsoRad);
  final shoulderY = hipY - torsoLen * math.cos(torsoRad);

  return PoseFrame(
    timestampMs: timestampMs,
    imageWidth: imgW,
    imageHeight: imgH,
    joints: {
      JointId.leftShoulder: _px(shoulderX, shoulderY, imgW, imgH),
      JointId.leftHip: _px(hipX, hipY, imgW, imgH),
      JointId.leftKnee: _px(kneeX, kneeY, imgW, imgH),
      JointId.leftAnkle: _px(ankleX, ankleY, imgW, imgH),
      JointId.leftElbow: _px(shoulderX, shoulderY + 40, imgW, imgH),
      JointId.leftWrist: _px(shoulderX + 20, shoulderY + 20, imgW, imgH),
    },
  );
}

/// Builds a curl/press/pushup frame with exact physical elbow angle in pixel space.
PoseFrame _pixelSpaceArmFrame({
  required double imgW,
  required double imgH,
  required double elbowAngleDeg,
  required int timestampMs,
  double torsoLeanDeg = 0.0,
  double upperArmTiltDeg = 35.0,
}) {
  final shX = imgW * 0.48;
  final shY = imgH * 0.35;
  final segLen = imgW * 0.25;
  final torsoLen = imgW * 0.36;
  final torsoRad = torsoLeanDeg * math.pi / 180.0;
  final hipX = shX - torsoLen * math.sin(torsoRad);
  final hipY = shY + torsoLen * math.cos(torsoRad);

  final upperArmRad = upperArmTiltDeg * math.pi / 180.0;
  final elbowX = shX + segLen * math.sin(upperArmRad);
  final elbowY = shY + segLen * math.cos(upperArmRad);

  final toShoulderAngle = math.atan2(shY - elbowY, shX - elbowX);
  final toWristAngle = toShoulderAngle + elbowAngleDeg * math.pi / 180.0;
  final wristX = elbowX + segLen * math.cos(toWristAngle);
  final wristY = elbowY + segLen * math.sin(toWristAngle);

  final ankleX = hipX - torsoLen * math.sin(torsoRad);
  final ankleY = hipY + torsoLen * math.cos(torsoRad);

  return PoseFrame(
    timestampMs: timestampMs,
    imageWidth: imgW,
    imageHeight: imgH,
    joints: {
      JointId.leftShoulder: _px(shX, shY, imgW, imgH),
      JointId.leftElbow: _px(elbowX, elbowY, imgW, imgH),
      JointId.leftWrist: _px(wristX, wristY, imgW, imgH),
      JointId.leftHip: _px(hipX, hipY, imgW, imgH),
      JointId.leftKnee: _px((hipX + ankleX) * 0.5, (hipY + ankleY) * 0.5, imgW, imgH),
      JointId.leftAnkle: _px(ankleX, ankleY, imgW, imgH),
    },
  );
}

void main() {
  setUpAll(() async {
    await _loadFonts();
  });

  group('1. Isotropic Portrait Aspect-Ratio Math (480x640 & 720x1280)', () {
    for (final dims in const [(480.0, 640.0), (720.0, 1280.0)]) {
      final w = dims.$1;
      final h = dims.$2;
      final label = '${w.toInt()}x${h.toInt()}';

      test('computes exact squat knee angle & torso lean in portrait $label', () {
        final analyzer = FormAnalyzer(profile: FormProfile.squat);
        final frame = _pixelSpaceSquatFrame(
          imgW: w,
          imgH: h,
          kneeAngleDeg: 90.0,
          torsoLeanDeg: 45.0,
          timestampMs: 0,
        );
        final snap = analyzer.processFrame(frame);
        expect(snap.primaryAngle, closeTo(90.0, 0.5));
        expect(snap.secondaryAngle, closeTo(45.0, 0.5));
      });

      test('computes exact elbow angle for press, curl, and pushup in portrait $label', () {
        for (final profile in const [
          FormProfile.press,
          FormProfile.curl,
          FormProfile.pushupDip,
        ]) {
          final analyzer = FormAnalyzer(profile: profile);
          final frame = _pixelSpaceArmFrame(
            imgW: w,
            imgH: h,
            elbowAngleDeg: 90.0,
            torsoLeanDeg: profile == FormProfile.pushupDip ? 70.0 : 0.0,
            timestampMs: 0,
          );
          final snap = analyzer.processFrame(frame);
          expect(
            snap.primaryAngle,
            closeTo(90.0, 0.5),
            reason: '${profile.name} in $label must preserve exact 90°',
          );
        }
      });
    }

    test('VBT velocity is invariant across 1:1 (640x640), 3:4 (480x640), and 9:16 (720x1280)', () {
      double runRepVelocity(double imgW, double imgH) {
        final analyzer = FormAnalyzer(profile: FormProfile.squat);
        late FormAnalysisSnapshot snap;
        // Generate an identical physical squat in pixel space (scaled to imgW)
        const steps = 48; // 2.4 seconds at 50ms
        for (int i = 0; i <= steps; i++) {
          final t = i / steps;
          final d = (1.0 - math.cos(t * 2 * math.pi)) * 0.5;
          final kneeDeg = 172.0 - 84.0 * d;
          final cx = imgW * 0.5;
          final torsoPx = imgW * 0.34;
          final hipPx = imgH * 0.50 + torsoPx * 0.70 * d;
          final kneePx = hipPx + torsoPx * 0.75 * (1.0 - 0.5 * d);
          final anklePx = kneePx + torsoPx * 0.75;
          // Construct exact knee angle while preserving exact vertical hip travel = 0.70 * torsoPx
          final shinLen = torsoPx * 0.75;
          final thighLen = torsoPx * 0.75;
          final rad = kneeDeg * math.pi / 180.0;
          final kneeX = cx + thighLen * math.sin((math.pi - rad) * 0.5);
          final hipX = kneeX - thighLen * math.sin(math.pi - rad);
          final hipY = hipPx;
          final kneeY = hipY + thighLen * math.cos(math.pi - rad);
          final ankleX = kneeX;
          final ankleY = kneeY + shinLen;
          final shX = hipX;
          final shY = hipY - torsoPx;

          snap = analyzer.processFrame(PoseFrame(
            timestampMs: i * 50,
            imageWidth: imgW,
            imageHeight: imgH,
            joints: {
              JointId.leftShoulder: _px(shX, shY, imgW, imgH),
              JointId.leftHip: _px(hipX, hipY, imgW, imgH),
              JointId.leftKnee: _px(kneeX, kneeY, imgW, imgH),
              JointId.leftAnkle: _px(ankleX, ankleY, imgW, imgH),
            },
          ));
          expect(anklePx, greaterThan(0));
        }
        expect(snap.reps, 1);
        return snap.currentVelocity;
      }

      final vSquare = runRepVelocity(640, 640);
      final v34 = runRepVelocity(480, 640);
      final v916 = runRepVelocity(720, 1280);

      expect(v34, closeTo(vSquare, 0.02));
      expect(v916, closeTo(vSquare, 0.02));
    });
  });

  group('2. Preview ↔ ImageAnalysis Center-Crop FOV Projection & NV21 Helpers', () {
    test('maps 4:3 ImageAnalysis into 9:16 Preview on 3:4 viewport accurately', () {
      // Portrait 4:3 analysis (480x640, r=0.75) vs 9:16 preview (720x1280, r=0.5625)
      // on a 600x800 (3:4) viewport where CameraPreview BoxFit.cover crops top/bottom by 133.33px.
      const view = Size(600, 800);
      final center = PoseProjection.projectToViewport(
        nx: 0.5,
        ny: 0.5,
        viewSize: view,
        isLiveCamera: true,
        imageWidth: 480,
        imageHeight: 640,
        previewWidth: 720,
        previewHeight: 1280,
      );
      expect(center.dx, closeTo(300.0, 0.01));
      expect(center.dy, closeTo(400.0, 0.01));

      // Top center of sensor (nx=0.5, ny=0.0) aligns with top of 9:16 preview (-133.33px)
      final topCenter = PoseProjection.projectToViewport(
        nx: 0.5,
        ny: 0.0,
        viewSize: view,
        isLiveCamera: true,
        imageWidth: 480,
        imageHeight: 640,
        previewWidth: 720,
        previewHeight: 1280,
      );
      expect(topCenter.dx, closeTo(300.0, 0.01));
      expect(topCenter.dy, closeTo(-133.33, 0.1));

      // Left edge of 9:16 preview inside 4:3 sensor is nx = 0.5 - 0.5*(0.5625/0.75) = 0.125
      final leftEdgeOfPreview = PoseProjection.projectToViewport(
        nx: 0.125,
        ny: 0.5,
        viewSize: view,
        isLiveCamera: true,
        imageWidth: 480,
        imageHeight: 640,
        previewWidth: 720,
        previewHeight: 1280,
      );
      expect(leftEdgeOfPreview.dx, closeTo(0.0, 0.01));
      expect(leftEdgeOfPreview.dy, closeTo(400.0, 0.01));
    });

    test('maps landscape 4:3 ImageAnalysis into 16:9 Preview vertically', () {
      final norm = PoseProjection.analysisToPreviewNormalized(
        nx: 0.25,
        ny: 0.125,
        imageWidth: 640,
        imageHeight: 480,
        previewWidth: 1280,
        previewHeight: 720,
      );
      expect(norm.dx, closeTo(0.25, 1e-4));
      // 16:9 crops 4:3 vertically: (0.125 - 0.5) * (1.7778 / 1.3333) + 0.5 = 0.0
      expect(norm.dy, closeTo(0.0, 1e-4));
    });

    test('NV21 converter reuses scratchBuffer in-place and stripNv21RowPadding removes row padding', () {
      final yBytes = Uint8List.fromList([
        10, 11, 12, 13, 99, 99,
        20, 21, 22, 23, 99, 99,
      ]);
      final uBytes = Uint8List.fromList([100, 0, 102, 0]);
      final vBytes = Uint8List.fromList([200, 0, 202, 0]);
      final scratch = Uint8List(12);

      final out = packYuv420PlanesToNv21(
        width: 4,
        height: 2,
        yBytes: yBytes,
        yRowStride: 6,
        yPixelStride: 1,
        uBytes: uBytes,
        uRowStride: 4,
        uPixelStride: 2,
        vBytes: vBytes,
        vRowStride: 4,
        vPixelStride: 2,
        scratchBuffer: scratch,
      );
      expect(identical(out, scratch), isTrue);
      expect(out, [10, 11, 12, 13, 20, 21, 22, 23, 200, 100, 202, 102]);

      // Padded 1-plane NV21: 4x2 with bytesPerRow=6 (2 padding bytes/row on Y and VU)
      final paddedNv21 = Uint8List.fromList([
        1, 2, 3, 4, 88, 88,
        5, 6, 7, 8, 88, 88,
        210, 110, 212, 112, 88, 88,
      ]);
      final stripped = stripNv21RowPadding(
        width: 4,
        height: 2,
        bytes: paddedNv21,
        bytesPerRow: 6,
        scratchBuffer: scratch,
      );
      expect(identical(stripped, scratch), isTrue);
      expect(stripped, [1, 2, 3, 4, 5, 6, 7, 8, 210, 110, 212, 112]);
    });
  });

  group('3. Anti-Glitch, Timeout, Polarity, Routing, Side Fallback & Front View', () {
    test('rejects 1-frame knee-angle glitch spike without entering rep or counting', () {
      final analyzer = FormAnalyzer(profile: FormProfile.squat);
      var snap = analyzer.processFrame(_pixelSpaceSquatFrame(
        imgW: 480,
        imgH: 640,
        kneeAngleDeg: 175.0,
        timestampMs: 0,
      ));
      expect(snap.phase, RepPhase.ready);

      // Single 1-frame glitch to 65°
      snap = analyzer.processFrame(_pixelSpaceSquatFrame(
        imgW: 480,
        imgH: 640,
        kneeAngleDeg: 65.0,
        timestampMs: 70,
      ));
      expect(snap.phase, RepPhase.ready);
      expect(snap.reps, 0);

      // Immediately returns to 175°
      for (int i = 2; i <= 5; i++) {
        snap = analyzer.processFrame(_pixelSpaceSquatFrame(
          imgW: 480,
          imgH: 640,
          kneeAngleDeg: 175.0,
          timestampMs: i * 70,
        ));
      }
      expect(snap.phase, RepPhase.ready);
      expect(snap.reps, 0);
    });

    test('recovers cleanly from stuck concentric phase after > 12s max active-rep timeout', () {
      final analyzer = FormAnalyzer(profile: FormProfile.squat);
      int ts = 0;
      void feedAngle(double deg, int frames, {int dtMs = 70}) {
        for (int i = 0; i < frames; i++) {
          ts += dtMs;
          analyzer.processFrame(_pixelSpaceSquatFrame(
            imgW: 480,
            imgH: 640,
            kneeAngleDeg: deg,
            timestampMs: ts,
          ));
        }
      }

      feedAngle(172, 3);
      feedAngle(120, 4);
      feedAngle(85, 4);
      // Rise partially into concentric (~125°) and stall there without ever locking out
      feedAngle(125, 4);
      var snap = analyzer.processFrame(_pixelSpaceSquatFrame(
        imgW: 480,
        imgH: 640,
        kneeAngleDeg: 125.0,
        timestampMs: ts + 70,
      ));
      expect(snap.phase, RepPhase.concentric);

      // Keep feeding stalled concentric frames past 12s (without >3s inter-frame gaps)
      for (int i = 0; i < 200; i++) {
        ts += 70;
        snap = analyzer.processFrame(_pixelSpaceSquatFrame(
          imgW: 480,
          imgH: 640,
          kneeAngleDeg: 125.0,
          timestampMs: ts,
        ));
        if (snap.phase == RepPhase.ready) break;
      }
      expect(snap.phase, RepPhase.ready);
      expect(snap.reps, 0);
    });

    test('onPoseLost cancels active phase and clears barPath while preserving completed reps', () {
      final analyzer = FormAnalyzer(profile: FormProfile.squat);
      late FormAnalysisSnapshot snap;
      for (double t = 0.0; t <= 3.5; t += 0.05) {
        snap = analyzer.processFrame(
          SyntheticPoseGenerator.generate(profile: FormProfile.squat, elapsedSeconds: t),
        );
      }
      final repsBefore = snap.reps;
      expect(repsBefore, greaterThanOrEqualTo(1));
      expect(snap.barPath, isNotEmpty);

      analyzer.onPoseLost();
      final after = analyzer.processFrame(_pixelSpaceSquatFrame(
        imgW: 480,
        imgH: 640,
        kneeAngleDeg: 175.0,
        timestampMs: 4000,
      ));
      expect(after.reps, repsBefore);
      expect(after.phase, RepPhase.ready);
      expect(after.barPath.length, 1);
    });

    test('curl & pull concentricDecreasesAngle polarity does NOT penalize explosive curls as fast eccentric', () {
      expect(FormProfile.curl.concentricDecreasesAngle, isTrue);
      expect(FormProfile.pull.concentricDecreasesAngle, isTrue);
      expect(FormProfile.squat.concentricDecreasesAngle, isFalse);
      expect(FormProfile.deadlift.concentricDecreasesAngle, isFalse);
      expect(FormProfile.press.concentricDecreasesAngle, isFalse);
      expect(FormProfile.pushupDip.concentricDecreasesAngle, isFalse);

      final analyzer = FormAnalyzer(profile: FormProfile.curl);
      int ts = 0;
      late FormAnalysisSnapshot snap;

      // Start extended with tucked elbows (upperArmTiltDeg = 5°)
      for (int i = 0; i < 4; i++) {
        ts += 50;
        snap = analyzer.processFrame(_pixelSpaceArmFrame(
          imgW: 480,
          imgH: 640,
          elbowAngleDeg: 165,
          upperArmTiltDeg: 5.0,
          timestampMs: ts,
        ));
      }
      // Explosive concentric curl up in 250ms (5 frames * 50ms -> fast lift is GOOD!)
      for (final deg in [125.0, 95.0, 68.0, 58.0, 55.0]) {
        ts += 50;
        snap = analyzer.processFrame(_pixelSpaceArmFrame(
          imgW: 480,
          imgH: 640,
          elbowAngleDeg: deg,
          upperArmTiltDeg: 5.0,
          timestampMs: ts,
        ));
      }
      // Controlled slow eccentric lowering over 1000ms (20 frames)
      for (int i = 1; i <= 20; i++) {
        ts += 50;
        final deg = 55.0 + (110.0 * i / 20.0);
        snap = analyzer.processFrame(_pixelSpaceArmFrame(
          imgW: 480,
          imgH: 640,
          elbowAngleDeg: deg,
          upperArmTiltDeg: 5.0,
          timestampMs: ts,
        ));
      }
      expect(snap.reps, 1);
      expect(snap.formScore, greaterThanOrEqualTo(90));
      expect(
        snap.recentIssues.any((s) => s.toLowerCase().contains('bajada')),
        isFalse,
      );

      // Now do a controlled curl up (900ms) followed by a fast dropped lowering (250ms) -> MUST flag fast eccentric!
      final dropAnalyzer = FormAnalyzer(profile: FormProfile.curl);
      ts = 0;
      for (int i = 0; i < 4; i++) {
        ts += 50;
        dropAnalyzer.processFrame(_pixelSpaceArmFrame(
          imgW: 480,
          imgH: 640,
          elbowAngleDeg: 165,
          upperArmTiltDeg: 5.0,
          timestampMs: ts,
        ));
      }
      for (int i = 1; i <= 18; i++) {
        ts += 50;
        final deg = 165.0 - (110.0 * i / 18.0);
        dropAnalyzer.processFrame(_pixelSpaceArmFrame(
          imgW: 480,
          imgH: 640,
          elbowAngleDeg: deg,
          upperArmTiltDeg: 5.0,
          timestampMs: ts,
        ));
      }
      late FormAnalysisSnapshot dropSnap;
      for (final deg in [85.0, 125.0, 155.0, 165.0, 165.0, 165.0, 165.0]) {
        ts += 50;
        dropSnap = dropAnalyzer.processFrame(_pixelSpaceArmFrame(
          imgW: 480,
          imgH: 640,
          elbowAngleDeg: deg,
          upperArmTiltDeg: 5.0,
          timestampMs: ts,
        ));
      }
      expect(dropSnap.reps, 1);
      expect(
        dropSnap.recentIssues.any((s) => s.toLowerCase().contains('bajada')),
        isTrue,
      );
    });

    test('FormProfile.detect routes Leg Curl, Leg Extension, and Leg Press BEFORE curl/press', () {
      expect(FormProfile.detect('Leg Curl'), FormProfile.legCurl);
      expect(FormProfile.detect('Curl femoral tumbado'), FormProfile.legCurl);
      expect(FormProfile.detect('Seated Leg Curl'), FormProfile.legCurl);
      expect(FormProfile.detect('Leg Extension'), FormProfile.legExtension);
      expect(FormProfile.detect('Extensión de cuádriceps'), FormProfile.legExtension);
      expect(FormProfile.detect('Leg Press'), FormProfile.squat);
      expect(FormProfile.detect('Prensa inclinada'), FormProfile.squat);

      // Upper-body exercises still route correctly
      expect(FormProfile.detect('Curl de bíceps barra Z'), FormProfile.curl);
      expect(FormProfile.detect('Press de banca'), FormProfile.press);
      expect(FormProfile.detect('Extensión de tríceps en polea'), FormProfile.press);
    });

    test('missing-ankle left side immediately falls back to complete right side & uses hysteresis', () {
      final analyzer = FormAnalyzer(profile: FormProfile.squat);
      // Left has higher shoulder/hip/knee confidence (0.98) but NO ankle; right has all 4 joints (0.75)
      final frame = PoseFrame(
        timestampMs: 0,
        joints: const {
          JointId.leftShoulder: PosePoint(0.50, 0.25, likelihood: 0.98),
          JointId.leftHip: PosePoint(0.50, 0.50, likelihood: 0.98),
          JointId.leftKnee: PosePoint(0.52, 0.70, likelihood: 0.98),
          // leftAnkle intentionally missing!
          JointId.rightShoulder: PosePoint(0.50, 0.25, likelihood: 0.75),
          JointId.rightHip: PosePoint(0.50, 0.50, likelihood: 0.75),
          JointId.rightKnee: PosePoint(0.50, 0.70, likelihood: 0.75),
          JointId.rightAnkle: PosePoint(0.70, 0.70, likelihood: 0.75), // 90° right knee
        },
      );
      // Missing-ankle left side immediately falls back to complete right side
      final snap = analyzer.processFrame(frame);
      expect(snap.activeSideIsLeft, isFalse);
      expect(snap.primaryAngle, closeTo(90.0, 0.5));
      expect(snap.cue.cueKey, isNot('framing_legs'));

      // Hysteresis: when both sides are complete, 2 frames of higher left score do NOT flicker;
      // 4 consecutive frames switch smoothly back to left.
      PoseFrame bothComplete({required double leftLik, required double rightLik, required int ts}) =>
          PoseFrame(
            timestampMs: ts,
            joints: {
              JointId.leftShoulder: PosePoint(0.50, 0.25, likelihood: leftLik),
              JointId.leftHip: PosePoint(0.50, 0.50, likelihood: leftLik),
              JointId.leftKnee: PosePoint(0.50, 0.70, likelihood: leftLik),
              JointId.leftAnkle: PosePoint(0.50, 0.90, likelihood: leftLik),
              JointId.rightShoulder: PosePoint(0.50, 0.25, likelihood: rightLik),
              JointId.rightHip: PosePoint(0.50, 0.50, likelihood: rightLik),
              JointId.rightKnee: PosePoint(0.50, 0.70, likelihood: rightLik),
              JointId.rightAnkle: PosePoint(0.50, 0.90, likelihood: rightLik),
            },
          );

      var hSnap = analyzer.processFrame(bothComplete(leftLik: 0.95, rightLik: 0.75, ts: 50));
      expect(hSnap.activeSideIsLeft, isFalse); // frame 1 of 4
      hSnap = analyzer.processFrame(bothComplete(leftLik: 0.95, rightLik: 0.75, ts: 100));
      expect(hSnap.activeSideIsLeft, isFalse); // frame 2 of 4
      hSnap = analyzer.processFrame(bothComplete(leftLik: 0.95, rightLik: 0.75, ts: 150));
      expect(hSnap.activeSideIsLeft, isFalse); // frame 3 of 4
      hSnap = analyzer.processFrame(bothComplete(leftLik: 0.95, rightLik: 0.75, ts: 200));
      expect(hSnap.activeSideIsLeft, isTrue); // frame 4 -> cleanly switches!
    });

    test('detects straight-on front view on sagittal exercises with non-blocking warn cue', () {
      final analyzer = FormAnalyzer(profile: FormProfile.squat);
      // Wide shoulder span (0.30..0.70 -> 0.40) vs torso height (0.24) => ratio 1.67 > 0.52
      final frontFrame = PoseFrame(
        timestampMs: 0,
        joints: const {
          JointId.leftShoulder: PosePoint(0.30, 0.24),
          JointId.rightShoulder: PosePoint(0.70, 0.24),
          JointId.leftHip: PosePoint(0.38, 0.48),
          JointId.rightHip: PosePoint(0.62, 0.48),
          JointId.leftKnee: PosePoint(0.38, 0.70),
          JointId.rightKnee: PosePoint(0.62, 0.70),
          JointId.leftAnkle: PosePoint(0.38, 0.90),
          JointId.rightAnkle: PosePoint(0.62, 0.90),
        },
      );
      final snap = analyzer.processFrame(frontFrame);
      expect(snap.isFrontViewWarning, isTrue);
      expect(snap.cue.severity, CueSeverity.warn);
      expect(snap.cue.message.toLowerCase(), contains('perfil'));
      expect(snap.primaryAngle, greaterThan(165.0)); // non-blocking: still measures angle!
    });

    test('all 6 SyntheticPoseGenerator profiles produce verified clean reps AND penalized flaw reps', () {
      for (final profile in FormProfile.values) {
        final cleanAnalyzer = FormAnalyzer(profile: profile, shuffleSeed: 42);
        late FormAnalysisSnapshot cleanSnap;
        for (double t = 0.0; t <= 9.0; t += 0.05) {
          cleanSnap = cleanAnalyzer.processFrame(
            SyntheticPoseGenerator.generate(
              profile: profile,
              elapsedSeconds: t,
              simulateFlaw: false,
            ),
          );
        }
        expect(
          cleanSnap.reps,
          greaterThanOrEqualTo(2),
          reason: '${profile.name} clean should count >= 2 reps',
        );
        expect(
          cleanSnap.verified,
          isTrue,
          reason: '${profile.name} clean should be verified (score=${cleanSnap.formScore})',
        );

        final flawAnalyzer = FormAnalyzer(profile: profile, shuffleSeed: 42);
        late FormAnalysisSnapshot flawSnap;
        for (double t = 0.0; t <= 9.0; t += 0.05) {
          flawSnap = flawAnalyzer.processFrame(
            SyntheticPoseGenerator.generate(
              profile: profile,
              elapsedSeconds: t,
              simulateFlaw: true,
            ),
          );
        }
        expect(
          flawSnap.reps,
          greaterThanOrEqualTo(2),
          reason: '${profile.name} flaw should still count >= 2 reps',
        );
        expect(
          flawSnap.formScore,
          lessThan(85),
          reason: '${profile.name} flaw must penalize formScore below 85',
        );
        expect(flawSnap.verified, isFalse);
      }
    });

    test('allows Bench Press J-curve without false drift penalty and bent-over row static torso lean', () {
      // 1. Supine Bench Press with horizontal J-curve drift of 0.16 (would fail OHP 0.11 limit)
      final benchAnalyzer = FormAnalyzer(
        profile: FormProfile.press,
        exerciseName: 'Press de banca con barra',
      );
      int ts = 0;
      late FormAnalysisSnapshot benchSnap;
      for (int i = 0; i <= 50; i++) {
        ts += 50;
        final d = (1.0 - math.cos((i / 50) * 2 * math.pi)) * 0.5;
        // Supine body along X axis: hip at (0.30, 0.60), shoulder at (0.55, 0.60) -> torsoLean = 90°
        const sh = PosePoint(0.55, 0.60);
        const hip = PosePoint(0.30, 0.60);
        final elbow = PosePoint(0.55 - 0.12 * d, 0.45 + 0.18 * d);
        final wrist = PosePoint(0.55 - 0.15 * d, 0.30 + 0.16 * d);
        benchSnap = benchAnalyzer.processFrame(PoseFrame(
          timestampMs: ts,
          joints: {
            JointId.leftShoulder: sh,
            JointId.leftHip: hip,
            JointId.leftElbow: elbow,
            JointId.leftWrist: wrist,
          },
        ));
      }
      expect(benchSnap.reps, 1);
      expect(benchSnap.formScore, greaterThanOrEqualTo(90));

      // 2. Bent-over barbell row holding steady 55° torso lean (0° swing!)
      final rowAnalyzer = FormAnalyzer(
        profile: FormProfile.pull,
        exerciseName: 'Remo con barra',
      );
      ts = 0;
      late FormAnalysisSnapshot rowSnap;
      for (int i = 0; i <= 50; i++) {
        ts += 50;
        final d = (1.0 - math.cos((i / 50) * 2 * math.pi)) * 0.5;
        // Fixed 55° forward lean: dx=0.20, dy=0.14 -> atan2(0.20, 0.14) = 55°
        const hip = PosePoint(0.38, 0.54);
        const sh = PosePoint(0.58, 0.40);
        final elbow = PosePoint(0.58 - 0.14 * d, 0.54 - 0.08 * d);
        final wrist = PosePoint(0.58, 0.68 - 0.14 * d);
        rowSnap = rowAnalyzer.processFrame(PoseFrame(
          timestampMs: ts,
          joints: {
            JointId.leftShoulder: sh,
            JointId.leftHip: hip,
            JointId.leftElbow: elbow,
            JointId.leftWrist: wrist,
          },
        ));
      }
      expect(rowSnap.reps, 1);
      expect(rowSnap.formScore, greaterThanOrEqualTo(90));

      // 3. Vertical dips with bent legs (shoulder-hip-ankle ~ 115°) must NOT flag pushup hip sag
      final dipAnalyzer = FormAnalyzer(
        profile: FormProfile.pushupDip,
        exerciseName: 'Fondos en paralelas',
      );
      ts = 0;
      late FormAnalysisSnapshot dipSnap;
      for (int i = 0; i <= 50; i++) {
        ts += 50;
        final d = (1.0 - math.cos((i / 50) * 2 * math.pi)) * 0.5;
        final shY = 0.30 + 0.14 * d;
        final sh = PosePoint(0.50, shY);
        final hip = PosePoint(0.51, shY + 0.22); // near-vertical torso (lean ~ 3°)
        final ankle = PosePoint(0.38, shY + 0.34); // crossed/bent legs behind -> hip angle ~125° < 150°
        const wrist = PosePoint(0.50, 0.52);
        final elbow = PosePoint(0.50 - 0.13 * d, 0.41 + 0.04 * d);
        dipSnap = dipAnalyzer.processFrame(PoseFrame(
          timestampMs: ts,
          joints: {
            JointId.leftShoulder: sh,
            JointId.leftHip: hip,
            JointId.leftAnkle: ankle,
            JointId.leftElbow: elbow,
            JointId.leftWrist: wrist,
          },
        ));
      }
      expect(dipSnap.reps, 1);
      expect(dipSnap.formScore, greaterThanOrEqualTo(90));
    });

    test('outlier-resistant VBT baseline prevents a single fast glitch rep from falsely claiming high fatigue', () {
      final analyzer = FormAnalyzer(profile: FormProfile.squat);
      int ts = 0;

      FormAnalysisSnapshot runSquatRep({required int concentricStepMs}) {
        late FormAnalysisSnapshot snap;
        // Descent (16 frames * 50ms = 800ms)
        for (int i = 0; i <= 16; i++) {
          ts += 50;
          final d = i / 16.0;
          final hipY = 0.48 + 0.20 * d;
          snap = analyzer.processFrame(PoseFrame(
            timestampMs: ts,
            joints: {
              JointId.leftShoulder: PosePoint(0.50, hipY - 0.24),
              JointId.leftHip: PosePoint(0.50 - 0.12 * d, hipY),
              JointId.leftKnee: PosePoint(0.52 + 0.08 * d, 0.66 + 0.02 * d),
              JointId.leftAnkle: const PosePoint(0.52, 0.86),
            },
          ));
        }
        // Concentric ascent at specified speed
        for (int i = 1; i <= 16; i++) {
          ts += concentricStepMs;
          final d = 1.0 - (i / 16.0);
          final hipY = 0.48 + 0.20 * d;
          snap = analyzer.processFrame(PoseFrame(
            timestampMs: ts,
            joints: {
              JointId.leftShoulder: PosePoint(0.50, hipY - 0.24),
              JointId.leftHip: PosePoint(0.50 - 0.12 * d, hipY),
              JointId.leftKnee: PosePoint(0.52 + 0.08 * d, 0.66 + 0.02 * d),
              JointId.leftAnkle: const PosePoint(0.52, 0.86),
            },
          ));
        }
        return snap;
      }

      // Rep 1: abnormally fast outlier ascent (16*15ms = 240ms)
      runSquatRep(concentricStepMs: 15);
      // Reps 2, 3, 4: identical steady working reps (16*45ms = 720ms)
      runSquatRep(concentricStepMs: 45);
      runSquatRep(concentricStepMs: 45);
      final rep4 = runSquatRep(concentricStepMs: 45);

      expect(rep4.reps, 4);
      // With 2nd-fastest baseline, Rep 4 vs steady Rep 2/3 has ~0% loss (NOT ~60% vs outlier Rep 1!)
      expect(rep4.velocityLossPct, lessThan(12.0));
      expect(rep4.estimatedRir, greaterThanOrEqualTo(3));
    });

    test('tracks lastRepMinAngle and recent3RepAvgMinAngle separately from all-time session min', () {
      final analyzer = FormAnalyzer(profile: FormProfile.squat);
      double t = 0.0;
      // 1 deep clean rep
      while (analyzer.buildResult().reps < 1 && t < 5.0) {
        t += 0.05;
        analyzer.processFrame(SyntheticPoseGenerator.generate(
          profile: FormProfile.squat,
          elapsedSeconds: t,
          simulateFlaw: false,
        ));
      }
      final afterDeep = analyzer.processFrame(SyntheticPoseGenerator.generate(
        profile: FormProfile.squat,
        elapsedSeconds: t + 0.05,
        simulateFlaw: false,
      ));
      final deepMin = afterDeep.lastRepMinAngle!;
      expect(deepMin, lessThan(95.0));

      // 3 shallow reps
      late FormAnalysisSnapshot afterShallow;
      while (analyzer.buildResult().reps < 4 && t < 20.0) {
        t += 0.05;
        afterShallow = analyzer.processFrame(SyntheticPoseGenerator.generate(
          profile: FormProfile.squat,
          elapsedSeconds: t,
          simulateFlaw: true,
        ));
      }
      expect(afterShallow.reps, greaterThanOrEqualTo(4));
      expect(afterShallow.lastRepMinAngle!, greaterThan(102.0));
      expect(afterShallow.recent3RepAvgMinAngle!, greaterThan(102.0));
      expect(afterShallow.minAngleReached, lessThan(95.0));
    });
  });

  group('4. 25-Rep Anti-Repetition Coaching Stress Test & Multi-Set Reset', () {
    test('25 clean squat reps have zero consecutive duplicate milestone phrases and athletic pacing', () {
      final analyzer = FormAnalyzer(profile: FormProfile.squat, shuffleSeed: 7);
      final milestoneTexts = <String>[];
      int midRepSpokenCount = 0;

      // Feed 25 clean reps (period ~2.4s..3.5s -> ~95s total)
      for (double t = 0.0; t <= 105.0; t += 0.05) {
        final snap = analyzer.processFrame(
          SyntheticPoseGenerator.generate(
            profile: FormProfile.squat,
            elapsedSeconds: t,
            simulateFlaw: false,
          ),
        );
        final ev = snap.spokenEvent;
        if (ev != null && ev.speakText != null) {
          if (ev.cueKey.startsWith('depth_good')) {
            midRepSpokenCount++;
          }
          if (ev.cueKey.startsWith('rep_complete_')) {
            final repNum = int.tryParse(ev.cueKey.replaceFirst('rep_complete_', '')) ?? 0;
            if ({5, 8, 10, 12, 15, 20, 25}.contains(repNum)) {
              // Strip leading rep number prefix ("5. ") to compare phrase body directly
              final dotIdx = ev.speakText!.indexOf('. ');
              final body = dotIdx >= 0 ? ev.speakText!.substring(dotIdx + 2) : ev.speakText!;
              milestoneTexts.add(body);
            }
          }
        }
        if (snap.reps >= 25) break;
      }

      expect(analyzer.buildResult().reps, 25);
      // Athletic pacing: depth_good spoken ONLY on Rep 1 (never nagging mid-set)
      expect(midRepSpokenCount, 1);
      expect(milestoneTexts.length, greaterThanOrEqualTo(6));
      for (int i = 1; i < milestoneTexts.length; i++) {
        expect(
          milestoneTexts[i],
          isNot(equals(milestoneTexts[i - 1])),
          reason: 'Milestone phrase $i repeated previous milestone phrase',
        );
      }
      // At least 5 distinct milestone phrases across 7 milestones
      expect(milestoneTexts.toSet().length, greaterThanOrEqualTo(5));
    });

    test('curl and pull emit profile-appropriate depth cues (never squat terminology)', () {
      for (final profile in const [FormProfile.curl, FormProfile.pull]) {
        final analyzer = FormAnalyzer(profile: profile, shuffleSeed: 11);
        final spoken = <String>[];
        for (double t = 0.0; t <= 12.0; t += 0.05) {
          final snap = analyzer.processFrame(
            SyntheticPoseGenerator.generate(
              profile: profile,
              elapsedSeconds: t,
              simulateFlaw: false,
            ),
          );
          if (snap.spokenEvent?.speakText != null) {
            spoken.add(snap.spokenEvent!.speakText!.toLowerCase());
          }
        }
        expect(spoken, isNotEmpty);
        for (final line in spoken) {
          expect(line, isNot(contains('paralelo')));
          expect(line, isNot(contains('sentadilla')));
          expect(line, isNot(contains('profundidad')));
        }
      }
    });

    test('25 flawed reps keep counting 1..25 aloud cleanly after corrective cues hit cap', () {
      final analyzer = FormAnalyzer(profile: FormProfile.squat, shuffleSeed: 99);
      final repAnnouncements = <String>[];
      final postureReminders = <String>[];

      for (double t = 0.0; t <= 105.0; t += 0.05) {
        final snap = analyzer.processFrame(
          SyntheticPoseGenerator.generate(
            profile: FormProfile.squat,
            elapsedSeconds: t,
            simulateFlaw: true,
          ),
        );
        final ev = snap.spokenEvent;
        if (ev != null && ev.speakText != null) {
          if (ev.cueKey.startsWith('posture_')) {
            postureReminders.add(ev.speakText!);
          }
          if (ev.cueKey.startsWith('rep_')) {
            repAnnouncements.add(ev.speakText!);
          }
        }
        if (snap.reps >= 25) break;
      }

      expect(analyzer.buildResult().reps, 25);
      expect(postureReminders.length, lessThanOrEqualTo(2));
      expect(repAnnouncements.length, 25);
      // Verify reps 3..25 are all announced with their rep number
      for (int rep = 3; rep <= 25; rep++) {
        expect(repAnnouncements[rep - 1], startsWith('$rep'));
      }
    });

    test('emits explicit issue-resolution praise when athlete fixes prior rep flaw', () {
      final analyzer = FormAnalyzer(profile: FormProfile.squat, shuffleSeed: 3);
      double t = 0.0;
      // Rep 1: flawed shallow squat
      while (analyzer.buildResult().reps < 1 && t < 6.0) {
        t += 0.05;
        analyzer.processFrame(SyntheticPoseGenerator.generate(
          profile: FormProfile.squat,
          elapsedSeconds: t,
          simulateFlaw: true,
        ));
      }
      expect(analyzer.buildResult().reps, 1);

      // Rep 2: clean deep squat -> must emit explicit praise (not bare "2")
      String? rep2Spoken;
      while (analyzer.buildResult().reps < 2 && t < 12.0) {
        t += 0.05;
        final snap = analyzer.processFrame(SyntheticPoseGenerator.generate(
          profile: FormProfile.squat,
          elapsedSeconds: t,
          simulateFlaw: false,
        ));
        if (snap.reps == 2 && snap.spokenEvent?.speakText != null) {
          rep2Spoken = snap.spokenEvent!.speakText!;
        }
      }
      expect(rep2Spoken, isNotNull);
      expect(rep2Spoken!, startsWith('2. '));
      expect(rep2Spoken.length, greaterThan(10));
    });

    test('stays silent during > 25s rest period and auto-resets to Rep 1 on next set', () {
      final analyzer = FormAnalyzer(profile: FormProfile.squat);
      double t = 0.0;
      while (analyzer.buildResult().reps < 2 && t < 10.0) {
        t += 0.05;
        analyzer.processFrame(SyntheticPoseGenerator.generate(
          profile: FormProfile.squat,
          elapsedSeconds: t,
          simulateFlaw: false,
        ));
      }
      expect(analyzer.buildResult().reps, 2);

      // Stand upright in ready for 26 seconds (200ms cadence -> no >3s gap)
      int restTs = (t * 1000).round();
      final restSpoken = <String>[];
      for (int i = 1; i <= 130; i++) {
        restTs += 200;
        final snap = analyzer.processFrame(_pixelSpaceSquatFrame(
          imgW: 480,
          imgH: 640,
          kneeAngleDeg: 175.0,
          timestampMs: restTs,
        ));
        if (snap.spokenEvent?.speakText != null) {
          restSpoken.add(snap.spokenEvent!.speakText!);
        }
      }
      expect(restSpoken, isEmpty);

      // Start Set 2: one full clean squat must reset set counter and land on Rep 1!
      late FormAnalysisSnapshot set2Snap;
      for (int i = 0; i <= 50; i++) {
        restTs += 50;
        final d = (1.0 - math.cos((i / 50) * 2 * math.pi)) * 0.5;
        set2Snap = analyzer.processFrame(_pixelSpaceSquatFrame(
          imgW: 480,
          imgH: 640,
          kneeAngleDeg: 174.0 - 88.0 * d,
          torsoLeanDeg: 18.0,
          timestampMs: restTs,
        ));
      }
      expect(set2Snap.reps, 1);
    });

    test('markSpokenRejected rolls back cue count & cooldown budget when TTS drops a cue', () {
      final analyzer = FormAnalyzer(profile: FormProfile.squat, shuffleSeed: 5);
      int ts = 0;
      FormCue? firstPostureCue;
      for (double t = 0.0; t <= 4.0; t += 0.05) {
        ts = (t * 1000).round();
        final snap = analyzer.processFrame(SyntheticPoseGenerator.generate(
          profile: FormProfile.squat,
          elapsedSeconds: t,
          simulateFlaw: true,
        ));
        if (snap.spokenEvent != null &&
            snap.spokenEvent!.cueKey.startsWith('posture_')) {
          firstPostureCue = snap.spokenEvent;
          // Simulate VoiceCoach rejecting it because mic was busy
          analyzer.markSpokenRejected(firstPostureCue!);
          break;
        }
      }
      expect(firstPostureCue, isNotNull);

      // Subsequent reps should still be allowed up to 2 full posture reminders
      int acceptedPostureCount = 0;
      for (double t = (ts / 1000.0) + 0.05; t <= 40.0; t += 0.05) {
        final snap = analyzer.processFrame(SyntheticPoseGenerator.generate(
          profile: FormProfile.squat,
          elapsedSeconds: t,
          simulateFlaw: true,
        ));
        if (snap.spokenEvent != null &&
            snap.spokenEvent!.cueKey.startsWith('posture_')) {
          acceptedPostureCount++;
        }
      }
      expect(acceptedPostureCount, 2);
    });
  });

  group('5. SpotterCommandParser, OfflineSpotterBrain, VoiceCoach & Listener', () {
    test('guards destructive commands against questions and parses rest timer commands', () {
      expect(
        SpotterCommandParser.parse('¿Cuándo debo terminar la serie?').type,
        SpotterCommandType.question,
      );
      expect(
        SpotterCommandParser.parse('Cuando debo terminar la serie').type,
        SpotterCommandType.question,
      );
      expect(
        SpotterCommandParser.parse('¿Debo pausar la serie?').type,
        SpotterCommandType.question,
      );
      expect(
        SpotterCommandParser.parse('¿Por qué cambiar a peso muerto?').type,
        SpotterCommandType.question,
      );

      // Rest timer commands
      expect(
        SpotterCommandParser.parse('Para el descanso').type,
        SpotterCommandType.restStop,
      );
      final r90 = SpotterCommandParser.parse('Pon descanso de 90 segundos');
      expect(r90.type, SpotterCommandType.restStart);
      expect(r90.durationSeconds, 90);

      final r2m = SpotterCommandParser.parse('Descanso de 2 minutos');
      expect(r2m.type, SpotterCommandType.restStart);
      expect(r2m.durationSeconds, 120);

      final rHalf = SpotterCommandParser.parse('Pon descanso de minuto y medio');
      expect(rHalf.type, SpotterCommandType.restStart);
      expect(rHalf.durationSeconds, 90);

      final rAdd = SpotterCommandParser.parse('Añade 30 segundos');
      expect(rAdd.type, SpotterCommandType.restAdd);
      expect(rAdd.durationSeconds, 30);
    });

    test('OfflineSpotterBrain resolves bajo-el-peso, muscles, normal-vs-mal, joint pain & 0ms status', () {
      const snap = FormAnalysisSnapshot(
        reps: 6,
        formScore: 76,
        primaryAngle: 164,
        secondaryAngle: 28,
        minAngleReached: 90,
        lastRepMinAngle: 108,
        phase: RepPhase.ready,
        cue: FormCue('ok', CueSeverity.good),
        spokenEvent: null,
        currentVelocity: 0.42,
        avgVelocity: 0.56,
        velocityLossPct: 31.0,
        estimatedRir: 1,
        barPath: [],
        jointStates: {},
        recentIssues: ['Baja un poco más para romper el paralelo'],
      );

      // "¿Bajo el peso?" must answer about weight/load, NOT squat depth degrees!
      final lowerWeight = OfflineSpotterBrain.answer(
        question: '¿Bajo el peso?',
        exerciseName: 'Sentadilla con barra',
        profile: FormProfile.squat,
        snapshot: snap,
        weight: 100.0,
      );
      expect(lowerWeight.reply.toLowerCase(), contains('peso'));
      expect(lowerWeight.reply, contains('90'));
      expect(lowerWeight.reply.toLowerCase(), isNot(contains('grados')));

      // "¿Qué músculos trabajo?" must explain muscles, not be shadowed
      final muscles = OfflineSpotterBrain.answer(
        question: '¿Qué músculos trabajo?',
        exerciseName: 'Sentadilla con barra',
        profile: FormProfile.squat,
        snapshot: snap,
      );
      expect(muscles.reply.toLowerCase(), contains('cuádriceps'));
      expect(muscles.reply.toLowerCase(), contains('glúteo'));

      // "¿Cuándo debo terminar la serie?"
      final whenFinish = OfflineSpotterBrain.answer(
        question: '¿Cuándo debo terminar la serie?',
        exerciseName: 'Sentadilla con barra',
        profile: FormProfile.squat,
        snapshot: snap,
      );
      expect(whenFinish.reply.toLowerCase(), contains('velocidad'));

      // "¿Es normal sentir fatiga?" must NOT match 'mal' inside 'normal'
      final normalQ = OfflineSpotterBrain.answer(
        question: '¿Es normal notar ardor?',
        exerciseName: 'Sentadilla con barra',
        profile: FormProfile.squat,
        snapshot: snap,
      );
      expect(normalQ.reply.toLowerCase(), contains('normal'));

      // Joint-aware pain safety
      for (final pair in const [
        ('¿Me duele la rodilla?', 'rodilla'),
        ('Me duele la zona lumbar', 'lumbar'),
        ('Tengo un pinchazo en el hombro', 'hombro'),
        ('Me duele el codo al doblar', 'codo'),
      ]) {
        expect(OfflineSpotterBrain.isPainQuery(pair.$1), isTrue);
        final res = OfflineSpotterBrain.answer(
          question: pair.$1,
          exerciseName: 'Sentadilla con barra',
          profile: FormProfile.squat,
          snapshot: snap,
        );
        expect(res.suggestedAction, 'PAUSE');
        expect(res.reply.toLowerCase(), contains('detén'));
        expect(res.reply.toLowerCase(), contains(pair.$2));
      }

      // Live 0ms status queries
      expect(OfflineSpotterBrain.isLiveStatusQuery('¿Cuántas reps llevo?'), isTrue);
      expect(OfflineSpotterBrain.isLiveStatusQuery('¿Qué puntuación llevo?'), isTrue);
      expect(OfflineSpotterBrain.isLiveStatusQuery('¿Cuánto descanso queda?'), isTrue);

      final countRes = OfflineSpotterBrain.answer(
        question: '¿Cuántas reps llevo?',
        exerciseName: 'Sentadilla con barra',
        profile: FormProfile.squat,
        snapshot: snap,
      );
      expect(countRes.reply, contains('6'));
      expect(countRes.reply, contains('76'));

      final restRes = OfflineSpotterBrain.answer(
        question: '¿Cuánto descanso queda?',
        exerciseName: 'Sentadilla con barra',
        profile: FormProfile.squat,
        snapshot: snap,
        restRemainingSeconds: 45,
      );
      expect(restRes.reply, contains('45 segundos'));

      // Depth uses lastRepMinAngle (108°), NOT stale session min (90°)
      final depthRes = OfflineSpotterBrain.answer(
        question: '¿Estoy bajando suficiente?',
        exerciseName: 'Sentadilla con barra',
        profile: FormProfile.squat,
        snapshot: snap,
      );
      expect(depthRes.reply, contains('108'));
    });

    test('VoiceCoach decouples muteAutoCues from muteReplies and rejects muted auto cues', () async {
      final voice = VoiceCoach();
      expect(voice.muteAutoCues, isFalse);
      expect(voice.muteReplies, isFalse);

      voice.setMuted(true);
      expect(voice.muted, isTrue);
      expect(voice.muteAutoCues, isTrue);
      expect(voice.muteReplies, isFalse);

      final accepted = await voice.speak('Uno', urgent: true, cueKey: 'rep_1');
      expect(accepted, isFalse);
      await voice.dispose();
    });

    test('SpotterVoiceListener short-circuits cleanly on Windows desktop without native crash', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        final listener = SpotterVoiceListener();
        expect(listener.isPlatformSupported, isFalse);
        final ok = await listener.initialize();
        expect(ok, isFalse);
        await listener.dispose();
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });

  group('6. FormScannerScreen UI, 360px Layout, Standalone Sheet & Rest Timer', () {
    testWidgets('renders without overflow on narrow 360px phone, shows Manos libres, WCAG dark text on verified Aplicar', (tester) async {
      tester.view.physicalSize = const Size(360 * 3, 780 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [coachRepositoryProvider.overrideWithValue(_FailingCoachRepo())],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const FormScannerScreen(
              args: FormScannerArgs(
                exerciseName: 'Sentadilla con barra',
                startInSimulator: true,
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 3));

      expect(find.text('Hablar'), findsOneWidget);
      expect(find.text('Manos libres'), findsOneWidget);
      expect(find.textContaining('Aplicar'), findsOneWidget);
      expect(find.text('Demo · No verificable'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));

      // Verify live-camera (non-simulated) verified neon-green Aplicar button uses dark AppTheme.background foreground
      final liveCtrl = StreamController<PoseFrame>();
      addTearDown(liveCtrl.close);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [coachRepositoryProvider.overrideWithValue(_FailingCoachRepo())],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: FormScannerScreen(
              args: const FormScannerArgs(
                exerciseName: 'Sentadilla con barra',
                startInSimulator: false,
              ),
              debugLivePoseStream: liveCtrl.stream,
            ),
          ),
        ),
      );
      await tester.pump();
      for (double t = 0.0; t <= 3.0; t += 0.05) {
        liveCtrl.add(SyntheticPoseGenerator.generate(
          profile: FormProfile.squat,
          elapsedSeconds: t,
          simulateFlaw: false,
        ));
      }
      await tester.pump();

      final applyBtn = tester.widget<ElevatedButton>(find.byType(ElevatedButton));
      final fg = applyBtn.style?.foregroundColor?.resolve({});
      expect(fg, AppTheme.background);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('standalone FormScannerScreen opens Post-Set Summary Sheet; workout caller pops FormScanResult', (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      // 1. Standalone route (MaterialPageRoute<void> like GoRouter CustomTransitionPage<void>)
      await tester.pumpWidget(
        ProviderScope(
          overrides: [coachRepositoryProvider.overrideWithValue(_FailingCoachRepo())],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Builder(
              builder: (ctx) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.of(ctx).push<void>(
                        MaterialPageRoute<void>(
                          builder: (_) => const FormScannerScreen(
                            args: FormScannerArgs(startInSimulator: true),
                          ),
                        ),
                      );
                    },
                    child: const Text('Abrir standalone'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Abrir standalone'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));

      await tester.tap(find.textContaining('Aplicar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('DIAGNÓSTICO BIOMECÁNICO'), findsOneWidget);
      expect(find.text('Nueva serie'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));

      // 2. ActiveWorkoutScreen caller pattern: Navigator.of(ctx).push<FormScanResult>(MaterialPageRoute(...))
      FormScanResult? poppedResult;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [coachRepositoryProvider.overrideWithValue(_FailingCoachRepo())],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Builder(
              builder: (ctx) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () async {
                      poppedResult = await Navigator.of(ctx).push<FormScanResult>(
                        MaterialPageRoute(
                          builder: (_) => const FormScannerScreen(
                            args: FormScannerArgs(
                              exerciseName: 'Sentadilla con barra',
                              startInSimulator: true,
                            ),
                          ),
                        ),
                      );
                    },
                    child: const Text('Abrir workout'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Abrir workout'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));

      await tester.tap(find.textContaining('Aplicar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(poppedResult, isNotNull);
      expect(poppedResult!.reps, greaterThanOrEqualTo(1));
      // Anti-cheat P0-SEC-1: simulated runs MUST mark isSimulated == true & verified == false
      expect(poppedResult!.isSimulated, isTrue);
      expect(poppedResult!.verified, isFalse);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));

      // 3. Real live-camera frames MUST pop isSimulated == false & verified == true!
      FormScanResult? livePoppedResult;
      final liveStream = StreamController<PoseFrame>();
      addTearDown(liveStream.close);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [coachRepositoryProvider.overrideWithValue(_FailingCoachRepo())],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Builder(
              builder: (ctx) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () async {
                      livePoppedResult = await Navigator.of(ctx).push<FormScanResult>(
                        MaterialPageRoute(
                          builder: (_) => FormScannerScreen(
                            args: const FormScannerArgs(
                              exerciseName: 'Sentadilla con barra',
                              startInSimulator: false,
                            ),
                            debugLivePoseStream: liveStream.stream,
                          ),
                        ),
                      );
                    },
                    child: const Text('Abrir live'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Abrir live'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      for (double t = 0.0; t <= 3.0; t += 0.05) {
        liveStream.add(SyntheticPoseGenerator.generate(
          profile: FormProfile.squat,
          elapsedSeconds: t,
          simulateFlaw: false,
        ));
      }
      await tester.pump();

      await tester.tap(find.textContaining('Aplicar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(livePoppedResult, isNotNull);
      expect(livePoppedResult!.reps, greaterThanOrEqualTo(1));
      expect(livePoppedResult!.isSimulated, isFalse);
      expect(livePoppedResult!.verified, isTrue);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('wires restTimerProvider voice commands and 0ms pain auto-pause cleanly', (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [coachRepositoryProvider.overrideWithValue(_FailingCoachRepo())],
          child: Consumer(
            builder: (context, ref, _) {
              container = ProviderScope.containerOf(context);
              return MaterialApp(
                theme: AppTheme.darkTheme,
                home: const FormScannerScreen(
                  args: FormScannerArgs(
                    exerciseName: 'Sentadilla con barra',
                    weight: 80.0,
                    startInSimulator: true,
                  ),
                ),
              );
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));

      // Send voice command via text input: "pon descanso de 90 segundos"
      await tester.tap(find.byTooltip('Preguntar por texto / chips'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.enterText(find.byType(TextField), 'pon descanso de 90 segundos');
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(container.read(restTimerProvider).active, isTrue);
      expect(container.read(restTimerProvider).remaining, greaterThan(80));
      expect(find.text('+30s'), findsOneWidget);

      // Send pain query -> auto-pauses immediately in 0ms
      await tester.tap(find.byTooltip('Preguntar por texto / chips'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.enterText(find.byType(TextField), 'me duele la rodilla');
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byTooltip('Reanudar'), findsOneWidget);
      expect(find.textContaining('rodilla'), findsWidgets);

      // Stop rest timer cleanly before tear down
      container.read(restTimerProvider.notifier).stop();
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('renders aspect-preserving stage on wide Desktop viewport (1280x720) without overflow', (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [coachRepositoryProvider.overrideWithValue(_FailingCoachRepo())],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const FormScannerScreen(
              args: FormScannerArgs(startInSimulator: true),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 2));

      expect(find.text('SIMULADOR BIOMECÁNICO'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  });

  group('7. Deep Mocked Channel Tests: VoiceCoach, SpotterVoiceListener & Regression Guards', () {
    const ttsChannel = MethodChannel('flutter_tts');
    const sttChannel = MethodChannel('plugin.csdcorp.com/speech_to_text');

    Future<void> sendPlatformEvent(
      MethodChannel channel,
      String method, [
      dynamic arguments,
    ]) async {
      const codec = StandardMethodCodec();
      final data = codec.encodeMethodCall(MethodCall(method, arguments));
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(channel.name, data, (_) {});
    }

    test('VoiceCoach works on Windows when isLanguageAvailable throws MissingPluginException', () async {
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(ttsChannel, (call) async {
        calls.add(call);
        switch (call.method) {
          case 'isLanguageAvailable':
            // Exact flutter_tts 4.2.5 Windows C++ plugin behavior: NotImplemented!
            throw MissingPluginException('Not implemented on Windows');
          case 'setLanguage':
            return call.arguments == 'es-ES' ? 1 : 0;
          case 'setSpeechRate':
          case 'setPitch':
          case 'stop':
          case 'speak':
            return 1;
          default:
            return null;
        }
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(ttsChannel, null);
      });

      final voice = VoiceCoach();
      final accepted = await voice.speak('Uno', urgent: true, cueKey: 'rep_1');
      expect(accepted, isTrue);
      expect(
        calls.any((c) => c.method == 'setLanguage' && c.arguments == 'es-ES'),
        isTrue,
      );
      expect(calls.any((c) => c.method == 'speak'), isTrue);
      await voice.dispose();
    });

    test('VoiceCoach enforces priority lanes, ignores stale pre-start callbacks, rejects 0 return & keeps 250ms drain', () async {
      int speakReturn = 1;
      final spokenTexts = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(ttsChannel, (call) async {
        switch (call.method) {
          case 'isLanguageAvailable':
            return call.arguments == 'es-US';
          case 'setLanguage':
          case 'setSpeechRate':
          case 'setPitch':
          case 'stop':
            return 1;
          case 'speak':
            spokenTexts.add(call.arguments.toString());
            return speakReturn;
          default:
            return null;
        }
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(ttsChannel, null);
      });

      final voice = VoiceCoach();
      final replyFuture = voice.speakReply('Mantén el pecho alto');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(voice.isSpeaking, isTrue);
      expect(voice.activePriority, VoicePriority.conversationReply);

      // Rep count MUST NOT interrupt an active conversational reply
      final repAccepted = await voice.speak(
        '4',
        urgent: true,
        cueKey: 'rep_complete_4',
        priority: VoicePriority.repCount,
      );
      expect(repAccepted, isFalse);

      // Stale pre-start cancel & completion within 140ms MUST NOT prematurely end reply
      await sendPlatformEvent(ttsChannel, 'speak.onCancel', true);
      await sendPlatformEvent(ttsChannel, 'speak.onComplete', true);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(voice.isSpeaking, isTrue);

      // Real start + completion resolves speakReply cleanly
      await sendPlatformEvent(ttsChannel, 'speak.onStart', true);
      await sendPlatformEvent(ttsChannel, 'speak.onComplete', true);
      expect(await replyFuture, isTrue);
      expect(voice.isSpeaking, isFalse);

      // Immediately pausing for mic after TTS completion MUST enforce full 250ms acoustic drain
      final sw = Stopwatch()..start();
      await voice.pauseForListening();
      sw.stop();
      expect(sw.elapsedMilliseconds, greaterThanOrEqualTo(210));
      voice.resumeAfterListening();

      // Native speak returning 0 (rejected) must return false immediately without staying speaking
      speakReturn = 0;
      final rejected = await voice.speak('Cinco', urgent: true, cueKey: 'rep_5');
      expect(rejected, isFalse);
      expect(voice.isSpeaking, isFalse);

      await voice.dispose();
    });

    test('SpotterVoiceListener NEVER calls locales() on Android, uses es-ES, retries error_busy & error_network, and handles hints', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      int localesCallCount = 0;
      int listenCallCount = 0;
      int cancelCallCount = 0;
      final listenArgs = <Map<dynamic, dynamic>>[];
      String? failMode = 'busy_once';

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(sttChannel, (call) async {
        switch (call.method) {
          case 'initialize':
            return true;
          case 'locales':
            localesCallCount++;
            throw StateError('locales() MUST NEVER be invoked on Android!');
          case 'cancel':
            cancelCallCount++;
            return true;
          case 'stop':
            return true;
          case 'listen':
            listenCallCount++;
            final args = Map<dynamic, dynamic>.from(call.arguments as Map);
            listenArgs.add(args);
            if (failMode == 'busy_once') {
              failMode = null;
              // Emit immediate Android error_busy before returning
              scheduleMicrotask(() {
                sendPlatformEvent(
                  sttChannel,
                  'notifyError',
                  jsonEncode({'errorMsg': 'error_busy', 'permanent': true}),
                );
              });
              return false;
            }
            if (failMode == 'network_once') {
              failMode = null;
              scheduleMicrotask(() {
                sendPlatformEvent(
                  sttChannel,
                  'notifyError',
                  jsonEncode({'errorMsg': 'error_network', 'permanent': true}),
                );
              });
              return false;
            }
            if (failMode == 'refuse_start') {
              return false;
            }
            // Normal start: emit listening status
            await sendPlatformEvent(sttChannel, 'notifyStatus', 'listening');
            return true;
          default:
            return null;
        }
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(sttChannel, null);
      });

      final stt = SpeechToText.withMethodChannel();
      final listener = SpotterVoiceListener(stt: stt);

      // 1. error_busy single automatic retry -> startListening awaits retry and succeeds!
      String? deliveredFinal;
      final partials = <String>[];
      final started = await listener.startListening(
        onPartial: partials.add,
        onFinal: (f) => deliveredFinal = f,
      );
      expect(started, isTrue);
      expect(localesCallCount, 0);
      expect(listenCallCount, 2);
      expect(cancelCallCount, greaterThanOrEqualTo(1));
      expect(listenArgs.first['localeId'], 'es-ES');
      expect(listenArgs.first['pauseFor'], 7000);

      // Emit partial speech (triggers changePauseFor(1800ms)), then done without finalResult -> 1000ms fallback
      await sendPlatformEvent(
        sttChannel,
        'textRecognition',
        jsonEncode({
          'resultType': 0,
          'alternates': [
            {'recognizedWords': 'como voy', 'confidence': 0.9},
          ],
        }),
      );
      expect(partials, ['como voy']);
      await sendPlatformEvent(sttChannel, 'notifyStatus', 'notListening');
      // Must NOT clip prematurely at 400ms
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(deliveredFinal, isNull);
      // After 1000ms fallback window, delivers transcript cleanly once
      await Future<void>.delayed(const Duration(milliseconds: 750));
      expect(deliveredFinal, 'como voy');

      // 2. error_network triggers automatic onDevice: true fallback
      failMode = 'network_once';
      final startedOffline = await listener.startListening(
        onPartial: (_) {},
        onFinal: (_) {},
      );
      expect(startedOffline, isTrue);
      expect(listenArgs.last['onDevice'], isTrue);

      // error_no_match invokes inline onStatusHint (NOT onError)
      String? inlineHint;
      String? fatalError;
      final startedHint = await listener.startListening(
        onPartial: (_) {},
        onFinal: (_) {},
        onStatusHint: (h) => inlineHint = h,
        onError: (e) => fatalError = e,
      );
      expect(startedHint, isTrue);
      await sendPlatformEvent(
        sttChannel,
        'notifyError',
        jsonEncode({'errorMsg': 'error_no_match', 'permanent': true}),
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(inlineHint, isNotNull);
      expect(fatalError, isNull);

      // 3. When native listen() refuses to start (isListening == false), startListening returns false cleanly
      failMode = 'refuse_start';
      final refused = await listener.startListening(
        onPartial: (_) {},
        onFinal: (_) {},
      );
      expect(refused, isFalse);
      expect(listener.isListening, isFalse);

      await listener.dispose();
    });

    test('covers mixed-accent FormProfile.detect, horizontal row 2D VBT, vertical-dip feedback & non-double-nag', () {
      // Mixed-accent & spaced variants
      expect(FormProfile.detect('Extensión de cuadriceps'), FormProfile.legExtension);
      expect(FormProfile.detect('Extension de cuádriceps'), FormProfile.legExtension);
      expect(FormProfile.detect('Curl de femoral'), FormProfile.legCurl);
      expect(FormProfile.detect('Pull up lastrado'), FormProfile.pull);
      expect(FormProfile.detect('Chin up supino'), FormProfile.pull);
      expect(FormProfile.detect('Push up explosivo'), FormProfile.pushupDip);

      // Horizontal seated cable row: pure horizontal elbow pull (dy == 0) still computes realistic VBT > 0.25 m/s
      final rowAnalyzer = FormAnalyzer(
        profile: FormProfile.pull,
        exerciseName: 'Remo en polea sentado',
      );
      int ts = 0;
      late FormAnalysisSnapshot rowSnap;
      for (int i = 0; i <= 40; i++) {
        ts += 40;
        final d = (1.0 - math.cos((i / 40) * 2 * math.pi)) * 0.5;
        const sh = PosePoint(0.55, 0.44);
        const hip = PosePoint(0.55, 0.68);
        // Extended arm ~170° -> pulls horizontally back along y=0.50 to ~65° elbow angle
        final elbow = PosePoint(0.73 - 0.28 * d, 0.50);
        final wrist = PosePoint(0.90 - 0.28 * d, 0.52 - 0.04 * d);
        rowSnap = rowAnalyzer.processFrame(PoseFrame(
          timestampMs: ts,
          joints: {
            JointId.leftShoulder: sh,
            JointId.leftHip: hip,
            JointId.leftElbow: elbow,
            JointId.leftWrist: wrist,
          },
        ));
      }
      expect(rowSnap.reps, 1);
      expect(rowSnap.currentVelocity, greaterThan(0.25));

      // Flawed rep that already spoke a mid-rep posture warning does NOT double-nag at lockout
      final nonDoubleNag = FormAnalyzer(profile: FormProfile.squat, shuffleSeed: 5);
      final rep1Events = <FormCue>[];
      for (double t = 0.0; t <= 4.0; t += 0.05) {
        final snap = nonDoubleNag.processFrame(
          SyntheticPoseGenerator.generate(
            profile: FormProfile.squat,
            elapsedSeconds: t,
            simulateFlaw: true,
          ),
        );
        if (snap.spokenEvent != null) {
          rep1Events.add(snap.spokenEvent!);
        }
        if (snap.reps >= 1) break;
      }
      final postureCount =
          rep1Events.where((e) => e.cueKey.startsWith('posture_')).length;
      final lockoutRepEvents =
          rep1Events.where((e) => e.cueKey.startsWith('rep_')).toList();
      expect(postureCount, 1);
      expect(lockoutRepEvents.length, 1);
      expect(lockoutRepEvents.first.speakText, '1');

      // Vertical dip with excessive torso swing (> 22°) emits dip-specific summary (NOT pushup plank/hip-sag!)
      final dipAnalyzer = FormAnalyzer(
        profile: FormProfile.pushupDip,
        exerciseName: 'Fondos en paralelas',
      );
      ts = 0;
      late FormAnalysisSnapshot dipSnap;
      for (int i = 0; i <= 50; i++) {
        ts += 50;
        final d = (1.0 - math.cos((i / 50) * 2 * math.pi)) * 0.5;
        final shY = 0.30 + 0.14 * d;
        // Swing torso from 5° upright to 36° forward lean during the dip
        final sh = PosePoint(0.50 + 0.15 * d, shY);
        final hip = PosePoint(0.50, shY + 0.22);
        const wrist = PosePoint(0.50, 0.52);
        final elbow = PosePoint(0.50 - 0.12 * d, 0.41 + 0.04 * d);
        dipSnap = dipAnalyzer.processFrame(PoseFrame(
          timestampMs: ts,
          joints: {
            JointId.leftShoulder: sh,
            JointId.leftHip: hip,
            JointId.leftElbow: elbow,
            JointId.leftWrist: wrist,
          },
        ));
      }
      expect(dipSnap.reps, 1);
      expect(
        dipSnap.recentIssues.any((s) => s.toLowerCase().contains('fondos')),
        isTrue,
      );
      expect(
        dipSnap.recentIssues.any((s) => s.toLowerCase().contains('cadera')),
        isFalse,
      );
    });

    test('SpotterCommandParser & OfflineSpotterBrain guard unpunctuated STT questions, rest variants & tirón exercise', () {
      // Unpunctuated spoken questions (as emitted by Android SpeechRecognizer)
      expect(
        SpotterCommandParser.parse('Ya puedo terminar la serie').type,
        SpotterCommandType.question,
      );
      expect(
        SpotterCommandParser.parse('Me conviene terminar la serie').type,
        SpotterCommandType.question,
      );
      expect(
        SpotterCommandParser.parse('Mejor terminar la serie o sigo').type,
        SpotterCommandType.question,
      );

      // Natural rest timer phrasing
      final rNatural = SpotterCommandParser.parse('Pon 90 segundos de descanso');
      expect(rNatural.type, SpotterCommandType.restStart);
      expect(rNatural.durationSeconds, 90);

      final rCompound = SpotterCommandParser.parse('Pon descanso de 1 minuto 30');
      expect(rCompound.type, SpotterCommandType.restStart);
      expect(rCompound.durationSeconds, 90);

      // CarviGym's own "Tirón" exercise label must NOT trigger pain auto-pause!
      expect(
        OfflineSpotterBrain.isPainQuery('¿Qué músculos trabajo en el tirón?'),
        isFalse,
      );
      final pullMuscles = OfflineSpotterBrain.answer(
        question: '¿Qué músculos trabajo en el tirón?',
        exerciseName: 'Tirón',
        profile: FormProfile.pull,
        snapshot: null,
      );
      expect(pullMuscles.suggestedAction, isNull);
      expect(pullMuscles.reply.toLowerCase(), contains('dorsal'));

      // Genuine muscle pull ("me dio un tirón en la espalda") STILL triggers pain safety
      expect(
        OfflineSpotterBrain.isPainQuery('Me dio un tirón en la espalda baja'),
        isTrue,
      );
    });

    testWidgets('GoRouter CustomTransitionPage<void> standalone opens Post-Set Summary Sheet & 360px 1.3x textScale has no overflow', (tester) async {
      tester.view.physicalSize = const Size(360 * 3, 780 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (context, _) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => context.push('/form-scanner'),
                  child: const Text('Ir a Spotter'),
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/form-scanner',
            pageBuilder: (_, state) => CustomTransitionPage<void>(
              key: state.pageKey,
              child: const FormScannerScreen(
                args: FormScannerArgs(startInSimulator: true),
              ),
              transitionsBuilder: (_, animation, __, child) =>
                  FadeTransition(opacity: animation, child: child),
            ),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [coachRepositoryProvider.overrideWithValue(_FailingCoachRepo())],
          child: MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 780),
              textScaler: TextScaler.linear(1.3),
            ),
            child: MaterialApp.router(
              theme: AppTheme.darkTheme,
              routerConfig: router,
            ),
          ),
        ),
      );

      await tester.tap(find.text('Ir a Spotter'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));

      await tester.tap(find.textContaining('Aplicar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      // Standalone GoRouter route must show Post-Set Summary Sheet (not silently pop!)
      expect(find.text('DIAGNÓSTICO BIOMECÁNICO'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('0ms pain alert cancels & supersedes an in-flight slow backend spotter-chat request', (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      final slowCompleter = Completer<({String reply, String source, String? suggestedAction})>();
      final slowRepo = _CompleterCoachRepo(slowCompleter.future);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [coachRepositoryProvider.overrideWithValue(slowRepo)],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const FormScannerScreen(
              args: FormScannerArgs(
                exerciseName: 'Sentadilla con barra',
                startInSimulator: true,
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));

      // 1. Send slow backend question
      await tester.tap(find.byTooltip('Preguntar por texto / chips'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.tap(find.text('¿Cómo voy?'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // 2. Immediately send 0ms pain query BEFORE slow backend finishes
      await tester.tap(find.byTooltip('Preguntar por texto / chips'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.enterText(find.byType(TextField), 'me duele la rodilla');
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.textContaining('rodilla'), findsWidgets);
      expect(find.byTooltip('Reanudar'), findsOneWidget);

      // 3. Now resolve the stale slow backend call -> MUST NOT overwrite the knee pain alert!
      slowCompleter.complete((
        reply: 'STALE_BACKEND_REPLY_SHOULD_BE_DROPPED',
        source: 'AI',
        suggestedAction: null,
      ));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.textContaining('STALE_BACKEND_REPLY_SHOULD_BE_DROPPED'), findsNothing);
      expect(find.textContaining('rodilla'), findsWidgets);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  });
}

class _CompleterCoachRepo extends CoachRepository {
  final Future<({String reply, String source, String? suggestedAction})> _future;
  _CompleterCoachRepo(this._future) : super(Dio());

  @override
  Future<({String reply, String source, String? suggestedAction})> spotterChat({
    required String question,
    required String exerciseName,
    required String profile,
    int? reps,
    int? formScore,
    double? primaryAngle,
    double? secondaryAngle,
    double? minAngleReached,
    double? currentVelocity,
    double? avgVelocity,
    double? velocityLossPct,
    int? estimatedRir,
    List<String> recentIssues = const [],
    List<String> recentExchanges = const [],
    CancelToken? cancelToken,
    Duration receiveTimeout = const Duration(milliseconds: 4500),
  }) =>
      _future;
}
