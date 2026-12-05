import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:carvigym/config/theme.dart';
import 'package:carvigym/features/form_coach/camera_pose_feed_io.dart';
import 'package:carvigym/features/form_coach/pose_analyzer.dart';
import 'package:carvigym/features/form_coach/spotter_voice_listener.dart';
import 'package:carvigym/features/form_coach/voice_coach.dart';
import 'package:carvigym/repositories/coach_repository.dart';
import 'package:carvigym/screens/form_coach/form_scanner_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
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

class _OfflineCoachRepo extends CoachRepository {
  _OfflineCoachRepo() : super(Dio());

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
    throw DioException(
      requestOptions: RequestOptions(path: '/coach/spotter-chat'),
    );
  }
}

class _FakeCameraSession implements CameraPoseSessionAdapter {
  final CameraDescription description;
  final ValueNotifier<CameraValue> _notifier;
  final Object? initError;
  final Object? streamError;
  final Future<void>? initGate;
  final List<String> events;

  void Function(CameraFrameBuffer frame)? onFrameCallback;
  bool disposed = false;
  bool previewMounted = false;

  _FakeCameraSession({
    required this.description,
    required this.events,
    this.initError,
    this.streamError,
    this.initGate,
    DeviceOrientation orientation = DeviceOrientation.portraitUp,
  }) : _notifier = ValueNotifier<CameraValue>(
          CameraValue(
            isInitialized: false,
            errorDescription: null,
            previewSize: const Size(640, 480),
            isRecordingVideo: false,
            isTakingPicture: false,
            isStreamingImages: false,
            isRecordingPaused: false,
            flashMode: FlashMode.off,
            exposureMode: ExposureMode.auto,
            focusMode: FocusMode.auto,
            exposurePointSupported: false,
            focusPointSupported: false,
            deviceOrientation: orientation,
            description: description,
          ),
        );

  @override
  ValueListenable<CameraValue> get valueListenable => _notifier;

  @override
  CameraValue get value => _notifier.value;

  @override
  Future<void> initialize() async {
    events.add('init');
    if (initGate != null) {
      await initGate;
    }
    if (initError != null) throw initError!;
    _notifier.value = _notifier.value.copyWith(isInitialized: true);
  }

  @override
  Future<void> startImageStream(
    void Function(CameraFrameBuffer frame) onFrame,
  ) async {
    events.add('startStream');
    if (streamError != null) throw streamError!;
    onFrameCallback = onFrame;
    _notifier.value = _notifier.value.copyWith(isStreamingImages: true);
  }

  @override
  Future<void> stopImageStream() async {
    events.add('stopStream');
    onFrameCallback = null;
    _notifier.value = _notifier.value.copyWith(isStreamingImages: false);
  }

  @override
  Future<void> dispose() async {
    events.add(previewMounted ? 'dispose_while_mounted' : 'dispose_after_unmount');
    disposed = true;
    _notifier.dispose();
  }

  @override
  Widget buildPreview() {
    return _PreviewLifecycleProbe(
      onMountChanged: (mounted) {
        previewMounted = mounted;
        events.add(mounted ? 'preview_mounted' : 'preview_unmounted');
      },
    );
  }
}

class _PreviewLifecycleProbe extends StatefulWidget {
  final ValueChanged<bool> onMountChanged;
  const _PreviewLifecycleProbe({required this.onMountChanged});

  @override
  State<_PreviewLifecycleProbe> createState() => _PreviewLifecycleProbeState();
}

class _PreviewLifecycleProbeState extends State<_PreviewLifecycleProbe> {
  @override
  void initState() {
    super.initState();
    widget.onMountChanged(true);
  }

  @override
  void dispose() {
    widget.onMountChanged(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      const ColoredBox(key: Key('fake_camera_preview'), color: Colors.black);
}

class _FakePoseDetector implements PoseDetectorAdapter {
  final List<String> events;
  final List<InputImage> receivedImages = [];
  List<Pose> posesToReturn = const [];
  bool throwOnProcess = false;
  bool closed = false;

  _FakePoseDetector({required this.events});

  @override
  Future<List<Pose>> processImage(InputImage inputImage) async {
    receivedImages.add(inputImage);
    if (throwOnProcess) {
      throw StateError('Simulated ML Kit inference error');
    }
    return posesToReturn;
  }

  @override
  Future<void> close() async {
    closed = true;
    events.add('detector_closed');
  }
}

CameraFrameBuffer _dummyAndroidNv21Frame() {
  return CameraFrameBuffer(
    width: 4,
    height: 4,
    rawFormat: 17,
    planes: [
      CameraPlaneBuffer(
        bytes: Uint8List(4 * 4 * 3 ~/ 2),
        bytesPerRow: 4,
        bytesPerPixel: 1,
      ),
    ],
  );
}

CameraFrameBuffer _dummyIosBgraFrame() {
  return CameraFrameBuffer(
    width: 4,
    height: 4,
    rawFormat: 1111970369,
    planes: [
      CameraPlaneBuffer(
        bytes: Uint8List(4 * 4 * 4),
        bytesPerRow: 16,
      ),
    ],
  );
}

void main() {
  setUpAll(() async {
    await _loadFonts();
  });

  group('1. All 11 Kinematic Profiles Routing & Biomechanical Execution', () {
    test('routes all 11 profiles cleanly including Spanish plurals and isolation lifts', () {
      expect(FormProfile.values.length, 11);

      // Fixed plural routing & 5 new profiles
      expect(
        FormProfile.detect('Extensiones de Cuádriceps'),
        FormProfile.legExtension,
      );
      expect(
        FormProfile.detect('Extensión de cuádriceps'),
        FormProfile.legExtension,
      );
      expect(FormProfile.detect('Leg Extension'), FormProfile.legExtension);
      expect(FormProfile.detect('Curl Femoral'), FormProfile.legCurl);
      expect(FormProfile.detect('Curl femoral tumbado'), FormProfile.legCurl);
      expect(FormProfile.detect('Seated Leg Curl'), FormProfile.legCurl);
      expect(FormProfile.detect('Hip Thrust'), FormProfile.hipThrust);
      expect(FormProfile.detect('Puente de glúteo'), FormProfile.hipThrust);
      expect(
        FormProfile.detect('Elevaciones Laterales'),
        FormProfile.lateralRaise,
      );
      expect(FormProfile.detect('Pájaros con mancuernas'), FormProfile.lateralRaise);
      expect(FormProfile.detect('Lateral Raise'), FormProfile.lateralRaise);
      expect(FormProfile.detect('Plancha abdominal'), FormProfile.plankCore);
      expect(FormProfile.detect('Plank'), FormProfile.plankCore);
      expect(FormProfile.detect('Hollow body hold'), FormProfile.plankCore);

      // Original 6 profiles remain accurate
      expect(FormProfile.detect('Sentadilla con barra'), FormProfile.squat);
      expect(FormProfile.detect('Prensa de piernas'), FormProfile.squat);
      expect(FormProfile.detect('Peso muerto convencional'), FormProfile.deadlift);
      expect(FormProfile.detect('Press de banca'), FormProfile.press);
      expect(FormProfile.detect('Press militar'), FormProfile.press);
      expect(FormProfile.detect('Curl de bíceps'), FormProfile.curl);
      expect(FormProfile.detect('Fondos en paralelas'), FormProfile.pushupDip);
      expect(FormProfile.detect('Dominadas pronas'), FormProfile.pull);

      // Muscle group fallbacks
      expect(
        FormProfile.detect('Ejercicio libre', muscleGroup: 'GLUTES'),
        FormProfile.hipThrust,
      );
      expect(
        FormProfile.detect('Ejercicio libre', muscleGroup: 'CORE'),
        FormProfile.plankCore,
      );
    });

    test('all 11 profiles produce verified clean RepReports and penalized flaw sets', () {
      for (final profile in FormProfile.values) {
        final clean = FormAnalyzer(profile: profile, shuffleSeed: 19);
        late FormAnalysisSnapshot cleanSnap;
        for (double t = 0.0; t <= 9.0; t += 0.05) {
          cleanSnap = clean.processFrame(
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
          reason: '${profile.name} clean should verify (score=${cleanSnap.formScore})',
        );
        expect(cleanSnap.repHistory.length, cleanSnap.reps);
        expect(cleanSnap.smoothedJoints, isNotEmpty);
        expect(cleanSnap.pathSamples, isNotEmpty);

        final flaw = FormAnalyzer(profile: profile, shuffleSeed: 19);
        late FormAnalysisSnapshot flawSnap;
        for (double t = 0.0; t <= 9.0; t += 0.05) {
          flawSnap = flaw.processFrame(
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
          reason: '${profile.name} flaw should count >= 2 reps',
        );
        expect(
          flawSnap.formScore,
          lessThan(85),
          reason: '${profile.name} flaw must penalize below 85',
        );
        expect(flawSnap.verified, isFalse);
      }
    });

    test('plankCore stays ready and counts 0 blocks while standing upright', () {
      final analyzer = FormAnalyzer(profile: FormProfile.plankCore);
      late FormAnalysisSnapshot snap;
      for (int i = 0; i < 80; i++) {
        snap = analyzer.processFrame(PoseFrame(
          timestampMs: i * 50,
          joints: const {
            JointId.leftShoulder: PosePoint(0.50, 0.24),
            JointId.leftHip: PosePoint(0.50, 0.48),
            JointId.leftKnee: PosePoint(0.50, 0.68),
            JointId.leftAnkle: PosePoint(0.50, 0.88),
          },
        ));
      }
      expect(snap.phase, RepPhase.ready);
      expect(snap.reps, 0);
    });
  });

  group('2. Verified Kinematic Defect Fixes & v4.0 Telemetry', () {
    test('conventional deadlift floor-start incurs ZERO false fast-eccentric penalty', () {
      final analyzer = FormAnalyzer(
        profile: FormProfile.deadlift,
        exerciseName: 'Peso muerto convencional',
      );
      int ts = 0;
      late FormAnalysisSnapshot snap;

      // Start ALREADY hinged gripping bar on floor (~92° hip angle <= goodBottom 98 + 10)
      PoseFrame deadliftAt(double d, int timestampMs) {
        // d=1 -> bent on floor (~92°), d=0 -> locked out upright (~174°)
        final hipX = 0.50 - 0.14 * d;
        final hipY = 0.48 + 0.08 * d;
        final shX = hipX + 0.17 * d;
        final shY = hipY - 0.24 + 0.15 * d;
        return PoseFrame(
          timestampMs: timestampMs,
          joints: {
            JointId.leftShoulder: PosePoint(shX, shY),
            JointId.leftHip: PosePoint(hipX, hipY),
            JointId.leftKnee: PosePoint(0.52 + 0.04 * d, 0.66 + 0.02 * d),
            JointId.leftAnkle: const PosePoint(0.52, 0.86),
          },
        );
      }

      // 6 frames gripping on floor at d=1.0 (~92°) -> dead-stop floor start!
      for (int i = 0; i < 6; i++) {
        ts += 50;
        snap = analyzer.processFrame(deadliftAt(1.0, ts));
      }
      // Pull explosively to full lockout over 900ms (18 frames)
      for (int i = 1; i <= 18; i++) {
        ts += 50;
        snap = analyzer.processFrame(deadliftAt(1.0 - (i / 18.0), ts));
      }
      for (int i = 0; i < 3; i++) {
        ts += 50;
        snap = analyzer.processFrame(deadliftAt(0.0, ts));
      }

      expect(snap.reps, 1);
      expect(snap.formScore, greaterThanOrEqualTo(94));
      expect(snap.repHistory.single.eccentricSec, 0.0);
      expect(
        snap.recentIssues.any((s) => s.toLowerCase().contains('bajada')),
        isFalse,
      );
    });

    test('press bar-drift deducts ONCE (no -24pt double penalty) with torsoHeightIso limits', () {
      final analyzer = FormAnalyzer(
        profile: FormProfile.press,
        exerciseName: 'Press militar con barra',
      );
      int ts = 0;
      late FormAnalysisSnapshot snap;

      // Full-depth OHP (controlled 160ms cadence -> ~0.64s eccentric, zero fast-eccentric flaw)
      // with horizontal drift = 0.33 * torsoHeightIso (> 0.16 OHP limit)
      for (int i = 0; i <= 50; i++) {
        ts += 160;
        final d = (1.0 - math.cos((i / 50) * 2 * math.pi)) * 0.5;
        const sh = PosePoint(0.48, 0.36);
        const hip = PosePoint(0.48, 0.60); // torsoHeightIso = 0.24
        final elbow = PosePoint(0.50 + 0.11 * d, 0.23 + 0.16 * d);
        final wrist = PosePoint(0.50 + 0.08 * math.sin(d * math.pi), 0.10 + 0.17 * d);
        snap = analyzer.processFrame(PoseFrame(
          timestampMs: ts,
          joints: {
            JointId.leftShoulder: sh,
            JointId.leftHip: hip,
            JointId.leftElbow: elbow,
            JointId.leftWrist: wrist,
          },
        ));
      }

      expect(snap.reps, 1);
      // Single deduplicated penalty: 98 - 14 = 84 (NOT 98 - 24 = 74!)
      expect(snap.formScore, 84);
      expect(snap.repHistory.single.flags.length, 1);
    });

    test('chest-leaning dip (~52° forward lean) does NOT trigger false pushup hip-sag error', () {
      for (final name in const ['Fondos en paralelas', null]) {
        final analyzer = FormAnalyzer(
          profile: FormProfile.pushupDip,
          exerciseName: name,
        );
        int ts = 0;
        late FormAnalysisSnapshot snap;

        for (int i = 0; i <= 50; i++) {
          ts += 50;
          final d = (1.0 - math.cos((i / 50) * 2 * math.pi)) * 0.5;
          final shY = 0.28 + 0.14 * d;
          // Deliberate 52° chest dip forward torso lean: dx=0.17, dy=0.13 -> atan2(0.17,0.13)=52.6° > 45°!
          final sh = PosePoint(0.59, shY);
          final hip = PosePoint(0.42, shY + 0.13);
          // Legs hang vertically underneath hip -> shoulder-hip-ankle angle ~128° (< 150° pushup check)
          final ankle = PosePoint(0.40, shY + 0.38);
          const wrist = PosePoint(0.56, 0.50);
          final elbow = PosePoint(0.56 - 0.14 * d, 0.39 + 0.04 * d);
          snap = analyzer.processFrame(PoseFrame(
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

        expect(snap.reps, 1, reason: 'dip (name=$name) should count 1 rep');
        expect(snap.formScore, greaterThanOrEqualTo(90));
        expect(
          snap.recentIssues.any((s) => s.toLowerCase().contains('cadera')),
          isFalse,
        );
      }
    });

    test('adjustForPause preserves completed reps across a 30-second pause', () {
      final analyzer = FormAnalyzer(profile: FormProfile.squat);
      double t = 0.0;
      late FormAnalysisSnapshot snap;
      while (analyzer.buildResult().reps < 2 && t < 8.0) {
        t += 0.05;
        snap = analyzer.processFrame(SyntheticPoseGenerator.generate(
          profile: FormProfile.squat,
          elapsedSeconds: t,
        ));
      }
      expect(snap.reps, 2);

      // Pause for 30 seconds (> 25s rest auto-reset threshold!) and call adjustForPause(30000)
      analyzer.adjustForPause(30000);
      final resumedBaseSec = t + 30.0;

      // Do 1 more clean squat after resuming -> MUST become Rep 3 (NOT wiped to Rep 1!)
      for (double dt = 0.05; dt <= 4.0; dt += 0.05) {
        final raw = SyntheticPoseGenerator.generate(
          profile: FormProfile.squat,
          elapsedSeconds: dt,
        );
        snap = analyzer.processFrame(PoseFrame(
          timestampMs: ((resumedBaseSec + dt) * 1000).round(),
          joints: raw.joints,
        ));
        if (snap.reps >= 3) break;
      }

      expect(snap.reps, 3);
      expect(snap.repHistory.length, 3);
    });

    test('paused bottom squat preserves concentric VBT velocity and Rep 1 grinding PR triggers MVT cap', () {
      // 1. Paused squat: 1.5s hold at bottom followed by crisp 0.55s ascent
      final pausedAnalyzer = FormAnalyzer(profile: FormProfile.squat);
      int ts = 0;
      PoseFrame squatAt(double d, int timestampMs) {
        final hipY = 0.48 + 0.20 * d;
        return PoseFrame(
          timestampMs: timestampMs,
          joints: {
            JointId.leftShoulder: PosePoint(0.50, hipY - 0.24),
            JointId.leftHip: PosePoint(0.50 - 0.12 * d, hipY),
            JointId.leftKnee: PosePoint(0.52 + 0.08 * d, 0.66 + 0.02 * d),
            JointId.leftAnkle: const PosePoint(0.52, 0.86),
          },
        );
      }

      // Descent (800ms)
      for (int i = 0; i <= 16; i++) {
        ts += 50;
        pausedAnalyzer.processFrame(squatAt(i / 16.0, ts));
      }
      // 1.5s bottom pause (30 frames * 50ms)
      for (int i = 0; i < 30; i++) {
        ts += 50;
        pausedAnalyzer.processFrame(squatAt(1.0, ts));
      }
      // Crisp 0.55s concentric ascent (11 frames * 50ms)
      late FormAnalysisSnapshot pausedSnap;
      for (int i = 1; i <= 11; i++) {
        ts += 50;
        pausedSnap = pausedAnalyzer.processFrame(squatAt(1.0 - (i / 11.0), ts));
      }
      for (int i = 0; i < 3; i++) {
        ts += 50;
        pausedSnap = pausedAnalyzer.processFrame(squatAt(0.0, ts));
      }

      expect(pausedSnap.reps, 1);
      expect(pausedSnap.lastPauseSec, greaterThan(1.0));
      // Concentric VBT must reflect crisp ascent (> 0.50 m/s), NOT collapsed by the 1.5s pause!
      expect(pausedSnap.currentVelocity, greaterThan(0.50));

      // 2. Grinding 1RM PR on Rep 1 (~0.25 m/s <= squat MVT 0.30 * 1.05) -> RIR MUST be 0 (NOT fake RIR 4!)
      final grindAnalyzer = FormAnalyzer(profile: FormProfile.squat);
      ts = 0;
      for (int i = 0; i <= 16; i++) {
        ts += 50;
        grindAnalyzer.processFrame(squatAt(i / 16.0, ts));
      }
      late FormAnalysisSnapshot grindSnap;
      // 1.8s slow grinding ascent (36 frames * 50ms) -> ~0.23 m/s
      for (int i = 1; i <= 36; i++) {
        ts += 50;
        grindSnap = grindAnalyzer.processFrame(squatAt(1.0 - (i / 36.0), ts));
      }
      for (int i = 0; i < 3; i++) {
        ts += 50;
        grindSnap = grindAnalyzer.processFrame(squatAt(0.0, ts));
      }

      expect(grindSnap.reps, 1);
      expect(grindSnap.currentVelocity, lessThanOrEqualTo(0.31));
      expect(grindSnap.estimatedRir, 0);

      // 3. Paused peak curl (0.8s squeeze at peak contraction + 250ms dropped lowering)
      // MUST still detect fast eccentric because lowering timer starts at turnaround!
      final curlAnalyzer = FormAnalyzer(profile: FormProfile.curl);
      ts = 0;
      PoseFrame curlAt(double elbowDeg, int timestampMs) {
        const sh = PosePoint(0.46, 0.32);
        const el = PosePoint(0.46, 0.47);
        final rad = elbowDeg * math.pi / 180.0;
        final toSh = math.atan2(sh.y - el.y, sh.x - el.x);
        final wr = PosePoint(
          el.x + 0.14 * math.cos(toSh + rad),
          el.y + 0.14 * math.sin(toSh + rad),
        );
        return PoseFrame(
          timestampMs: timestampMs,
          joints: {
            JointId.leftShoulder: sh,
            JointId.leftElbow: el,
            JointId.leftWrist: wr,
            JointId.leftHip: const PosePoint(0.46, 0.56),
          },
        );
      }

      for (int i = 0; i < 4; i++) {
        curlAnalyzer.processFrame(curlAt(165, ts += 50));
      }
      // Controlled concentric up over 800ms
      for (int i = 1; i <= 16; i++) {
        curlAnalyzer.processFrame(curlAt(165 - 105 * (i / 16.0), ts += 50));
      }
      // 800ms peak squeeze pause at 60°
      for (int i = 0; i < 16; i++) {
        curlAnalyzer.processFrame(curlAt(60, ts += 50));
      }
      // Fast 250ms uncontrolled drop back to 165°
      late FormAnalysisSnapshot curlSnap;
      for (final deg in const [85.0, 120.0, 152.0, 165.0, 165.0, 165.0]) {
        curlSnap = curlAnalyzer.processFrame(curlAt(deg, ts += 50));
      }
      expect(curlSnap.reps, 1);
      expect(curlSnap.lastPauseSec, greaterThan(0.5));
      expect(
        curlSnap.recentIssues.any((s) => s.toLowerCase().contains('bajada')),
        isTrue,
      );
    });

    test('mid-rep side-switch lock holds active side for 2 missing frames and switches cleanly on 3rd', () {
      final analyzer = FormAnalyzer(profile: FormProfile.squat);
      int ts = 0;

      // Enter eccentric genuinely mid-rep on left side (elapsed 0.0 -> 0.9s, knee ~105°)
      late FormAnalysisSnapshot midSnap;
      for (int i = 0; i <= 18; i++) {
        ts += 50;
        final raw = SyntheticPoseGenerator.generate(
          profile: FormProfile.squat,
          elapsedSeconds: i * 0.05,
        );
        midSnap = analyzer.processFrame(PoseFrame(timestampMs: ts, joints: raw.joints));
      }
      expect(midSnap.phase, RepPhase.eccentric);
      expect(midSnap.activeSideIsLeft, isTrue);

      // Drop left ankle while right side is complete -> frames 1 & 2 stay locked on left
      final base = SyntheticPoseGenerator.generate(
        profile: FormProfile.squat,
        elapsedSeconds: 0.95,
      );
      final missingLeftAnkle = Map<JointId, PosePoint>.from(base.joints)
        ..remove(JointId.leftAnkle);

      var s1 = analyzer.processFrame(
        PoseFrame(timestampMs: ts += 50, joints: missingLeftAnkle),
      );
      expect(s1.activeSideIsLeft, isTrue);

      var s2 = analyzer.processFrame(
        PoseFrame(timestampMs: ts += 50, joints: missingLeftAnkle),
      );
      expect(s2.activeSideIsLeft, isTrue);

      var s3 = analyzer.processFrame(
        PoseFrame(timestampMs: ts += 50, joints: missingLeftAnkle),
      );
      expect(s3.activeSideIsLeft, isFalse);
    });

    test('spatial ROM unracking gate rejects micro-displacement noise spikes', () {
      final analyzer = FormAnalyzer(profile: FormProfile.squat);
      int ts = 0;
      late FormAnalysisSnapshot snap;

      // Stationary bar/shoulder at (0.50, 0.24) — zero vertical travel (< 0.14 * torsoHeightIso)
      // even if noisy ankle/knee briefly bends knee angle to 85° and returns to 175°!
      PoseFrame unrackGlitch(double ankleX, double ankleY, int timestampMs) =>
          PoseFrame(
            timestampMs: timestampMs,
            joints: {
              JointId.leftShoulder: const PosePoint(0.50, 0.24),
              JointId.leftHip: const PosePoint(0.50, 0.48),
              JointId.leftKnee: const PosePoint(0.50, 0.68),
              JointId.leftAnkle: PosePoint(ankleX, ankleY),
            },
          );

      for (int i = 0; i < 5; i++) {
        snap = analyzer.processFrame(unrackGlitch(0.50, 0.88, ts += 50));
      }
      // Noisy ankle kicks horizontally (knee angle 90°) for 800ms while shoulder moves 0.00!
      for (int i = 0; i < 16; i++) {
        snap = analyzer.processFrame(unrackGlitch(0.30, 0.68, ts += 50));
      }
      for (int i = 0; i < 8; i++) {
        snap = analyzer.processFrame(unrackGlitch(0.50, 0.88, ts += 50));
      }

      expect(snap.reps, 0);
    });

    test('computes bilateral L/R symmetry & Rep 1 ghost path accurately', () {
      final analyzer = FormAnalyzer(profile: FormProfile.squat);

      // Both sides >= 0.65 with 15° knee asymmetry (left 90°, right 105°)
      final asymFrame = PoseFrame(
        timestampMs: 0,
        joints: const {
          JointId.leftShoulder: PosePoint(0.40, 0.24, likelihood: 0.90),
          JointId.leftHip: PosePoint(0.40, 0.48, likelihood: 0.90),
          JointId.leftKnee: PosePoint(0.40, 0.68, likelihood: 0.90),
          JointId.leftAnkle: PosePoint(0.60, 0.68, likelihood: 0.90), // 90°
          JointId.rightShoulder: PosePoint(0.60, 0.24, likelihood: 0.90),
          JointId.rightHip: PosePoint(0.60, 0.48, likelihood: 0.90),
          JointId.rightKnee: PosePoint(0.60, 0.68, likelihood: 0.90),
          JointId.rightAnkle: PosePoint(0.793, 0.732, likelihood: 0.90), // ~105°
        },
      );
      final asymSnap = analyzer.processFrame(asymFrame);
      expect(asymSnap.liveSymmetryPct, isNotNull);
      expect(asymSnap.liveSymmetryPct!, inInclusiveRange(68.0, 78.0));
      expect(asymSnap.symmetryBias, greaterThan(0.3));

      // Low confidence on right side (< 0.65) -> liveSymmetryPct MUST be null!
      final singleSide = PoseFrame(
        timestampMs: 50,
        joints: const {
          JointId.leftShoulder: PosePoint(0.40, 0.24, likelihood: 0.90),
          JointId.leftHip: PosePoint(0.40, 0.48, likelihood: 0.90),
          JointId.leftKnee: PosePoint(0.40, 0.68, likelihood: 0.90),
          JointId.leftAnkle: PosePoint(0.40, 0.88, likelihood: 0.90),
          JointId.rightShoulder: PosePoint(0.60, 0.24, likelihood: 0.40),
          JointId.rightHip: PosePoint(0.60, 0.48, likelihood: 0.40),
          JointId.rightKnee: PosePoint(0.60, 0.68, likelihood: 0.40),
          JointId.rightAnkle: PosePoint(0.60, 0.88, likelihood: 0.40),
        },
      );
      final singleSnap = analyzer.processFrame(singleSide);
      expect(singleSnap.liveSymmetryPct, isNull);

      // Run 2 clean reps -> rep1GhostPath populated and repHistory has symmetry & tempo
      analyzer.reset();
      late FormAnalysisSnapshot fullSnap;
      for (double t = 0.0; t <= 6.5; t += 0.05) {
        fullSnap = analyzer.processFrame(
          SyntheticPoseGenerator.generate(profile: FormProfile.squat, elapsedSeconds: t),
        );
      }
      expect(fullSnap.reps, greaterThanOrEqualTo(2));
      expect(fullSnap.rep1GhostPath, isNotEmpty);
      expect(fullSnap.repHistory.first.symmetryPct, greaterThan(95.0));
      expect(fullSnap.avgEccentricSec, greaterThan(0.2));
      expect(fullSnap.avgConcentricSec, greaterThan(0.2));
    });
  });

  group('3. Camera Lifecycle Resilience, Voice TTS/STT Deadlock & Negated Pain', () {
    test('iOS upright BGRA ALWAYS computes InputImageRotation.rotation0deg', () {
      const iosFront = CameraDescription(
        name: 'front',
        lensDirection: CameraLensDirection.front,
        sensorOrientation: 270,
      );
      expect(
        CameraPoseFeed.computeInputImageRotation(
          camera: iosFront,
          deviceOrientation: DeviceOrientation.portraitUp,
          isIOS: true,
          isAndroid: false,
        ),
        InputImageRotation.rotation0deg,
      );
      expect(
        CameraPoseFeed.computeInputImageRotation(
          camera: iosFront,
          deviceOrientation: DeviceOrientation.portraitUp,
          isIOS: false,
          isAndroid: true,
        ),
        InputImageRotation.rotation270deg,
      );
    });

    testWidgets('CameraPoseFeed handles permission denial, empty cameras, and stream-init failure closing detector', (tester) async {
      // 1. Permission denial
      bool? lastAvail;
      String? lastNote;
      final events = <String>[];
      const backCam = CameraDescription(
        name: 'back',
        lensDirection: CameraLensDirection.back,
        sensorOrientation: 90,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: CameraPoseFeed(
            useFrontCamera: false,
            simulatorMode: false,
            onPoseFrame: (_) {},
            onStatusChanged: (avail, note) {
              lastAvail = avail;
              lastNote = note;
            },
            overlayBuilder: (_, __) => const SizedBox.shrink(),
            testHooks: CameraPoseFeedTestHooks(
              forceMobileCameraSupport: true,
              isAndroidOverride: true,
              availableCameras: () async => [backCam],
              createSession: (cam, _, {required enableAudio, required imageFormatGroup}) =>
                  _FakeCameraSession(
                    description: cam,
                    events: events,
                    initError: CameraException('CameraAccessDenied', 'denied'),
                  ),
              createDetector: () => _FakePoseDetector(events: events),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(lastAvail, isFalse);
      expect(lastNote, contains('Permiso de cámara denegado'));

      // 2. Empty camera list
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      await tester.pumpWidget(
        MaterialApp(
          home: CameraPoseFeed(
            useFrontCamera: false,
            simulatorMode: false,
            onPoseFrame: (_) {},
            onStatusChanged: (avail, note) {
              lastAvail = avail;
              lastNote = note;
            },
            overlayBuilder: (_, __) => const SizedBox.shrink(),
            testHooks: CameraPoseFeedTestHooks(
              forceMobileCameraSupport: true,
              isAndroidOverride: true,
              availableCameras: () async => const [],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(lastAvail, isFalse);
      expect(lastNote, contains('Sin cámara detectada'));

      // 3. startImageStream failure MUST close detector (closeDetector: true) & dispose controller
      events.clear();
      late _FakePoseDetector failDet;
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      await tester.pumpWidget(
        MaterialApp(
          home: CameraPoseFeed(
            useFrontCamera: false,
            simulatorMode: false,
            onPoseFrame: (_) {},
            onStatusChanged: (avail, note) {
              lastAvail = avail;
              lastNote = note;
            },
            overlayBuilder: (_, __) => const SizedBox.shrink(),
            testHooks: CameraPoseFeedTestHooks(
              forceMobileCameraSupport: true,
              isAndroidOverride: true,
              availableCameras: () async => [backCam],
              createSession: (cam, _, {required enableAudio, required imageFormatGroup}) =>
                  _FakeCameraSession(
                    description: cam,
                    events: events,
                    streamError: CameraException('streamFailed', 'busy'),
                  ),
              createDetector: () => failDet = _FakePoseDetector(events: events),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(lastAvail, isFalse);
      expect(failDet.closed, isTrue);
      expect(events, contains('detector_closed'));
    });

    testWidgets('CameraPoseFeed ignores inactive, unmounts preview before dispose on paused, reinits on resumed, and trips 12-frame circuit breaker', (tester) async {
      final events = <String>[];
      final statuses = <(bool, String?)>[];
      final sessions = <_FakeCameraSession>[];
      final detectors = <_FakePoseDetector>[];
      const frontCam = CameraDescription(
        name: 'front',
        lensDirection: CameraLensDirection.front,
        sensorOrientation: 270,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: CameraPoseFeed(
            useFrontCamera: true,
            simulatorMode: false,
            onPoseFrame: (_) {},
            onStatusChanged: (avail, note) => statuses.add((avail, note)),
            overlayBuilder: (_, __) => const SizedBox.shrink(),
            testHooks: CameraPoseFeedTestHooks(
              forceMobileCameraSupport: true,
              isAndroidOverride: true,
              isIOSOverride: false,
              minInferenceCooldownMs: 0,
              availableCameras: () async => [frontCam],
              createSession: (cam, _, {required enableAudio, required imageFormatGroup}) {
                final s = _FakeCameraSession(description: cam, events: events);
                sessions.add(s);
                return s;
              },
              createDetector: () {
                final d = _FakePoseDetector(events: events);
                detectors.add(d);
                return d;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(sessions.length, 1);
      expect(find.byKey(const Key('fake_camera_preview')), findsOneWidget);
      expect(statuses.last.$1, isTrue);

      // 1. 12-frame error circuit breaker: silent through 11 errors, warns on 12th!
      detectors.first.throwOnProcess = true;
      for (int i = 1; i <= 11; i++) {
        sessions.first.onFrameCallback!(_dummyAndroidNv21Frame());
        await tester.pump();
      }
      expect(
        statuses.any((s) => (s.$2 ?? '').contains('Reajusta la iluminación')),
        isFalse,
      );
      sessions.first.onFrameCallback!(_dummyAndroidNv21Frame());
      await tester.pump();
      expect(
        statuses.any((s) => (s.$2 ?? '').contains('Reajusta la iluminación')),
        isTrue,
      );

      // 2. AppLifecycleState.inactive MUST NOT tear down camera or close detector!
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(sessions.first.disposed, isFalse);
      expect(detectors.first.closed, isFalse);
      expect(find.byKey(const Key('fake_camera_preview')), findsOneWidget);

      // 3. Active teardown (switching to simulatorMode) MUST unmount preview BEFORE calling dispose()!
      await tester.pumpWidget(
        MaterialApp(
          home: CameraPoseFeed(
            useFrontCamera: true,
            simulatorMode: true,
            onPoseFrame: (_) {},
            onStatusChanged: (avail, note) => statuses.add((avail, note)),
            overlayBuilder: (_, __) => const SizedBox.shrink(),
            testHooks: CameraPoseFeedTestHooks(
              forceMobileCameraSupport: true,
              isAndroidOverride: true,
              isIOSOverride: false,
              minInferenceCooldownMs: 0,
              availableCameras: () async => [frontCam],
              createSession: (cam, _, {required enableAudio, required imageFormatGroup}) {
                final s = _FakeCameraSession(description: cam, events: events);
                sessions.add(s);
                return s;
              },
              createDetector: () {
                final d = _FakePoseDetector(events: events);
                detectors.add(d);
                return d;
              },
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(sessions.first.disposed, isTrue);
      expect(detectors.first.closed, isTrue);
      expect(events, contains('preview_unmounted'));
      expect(events, contains('dispose_after_unmount'));
      expect(events, isNot(contains('dispose_while_mounted')));

      // Switch back to live camera (session 2), then test paused -> resumed lifecycle!
      await tester.pumpWidget(
        MaterialApp(
          home: CameraPoseFeed(
            useFrontCamera: true,
            simulatorMode: false,
            onPoseFrame: (_) {},
            onStatusChanged: (avail, note) => statuses.add((avail, note)),
            overlayBuilder: (_, __) => const SizedBox.shrink(),
            testHooks: CameraPoseFeedTestHooks(
              forceMobileCameraSupport: true,
              isAndroidOverride: true,
              isIOSOverride: false,
              minInferenceCooldownMs: 0,
              availableCameras: () async => [frontCam],
              createSession: (cam, _, {required enableAudio, required imageFormatGroup}) {
                final s = _FakeCameraSession(description: cam, events: events);
                sessions.add(s);
                return s;
              },
              createDetector: () {
                final d = _FakePoseDetector(events: events);
                detectors.add(d);
                return d;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(sessions.length, 2);

      // 4. AppLifecycleState.paused releases controller & closes detector without hanging!
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(sessions[1].disposed, isTrue);
      expect(detectors[1].closed, isTrue);

      // 5. AppLifecycleState.resumed cleanly re-initializes session 3!
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(sessions.length, 3);
      expect(find.byKey(const Key('fake_camera_preview')), findsOneWidget);

      // Also verify iOS upright BGRA passes rotation0deg into ML Kit detector
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 200));
      final iosSessions = <_FakeCameraSession>[];
      final iosDetectors = <_FakePoseDetector>[];
      await tester.pumpWidget(
        MaterialApp(
          home: CameraPoseFeed(
            useFrontCamera: true,
            simulatorMode: false,
            onPoseFrame: (_) {},
            onStatusChanged: (_, __) {},
            overlayBuilder: (_, __) => const SizedBox.shrink(),
            testHooks: CameraPoseFeedTestHooks(
              forceMobileCameraSupport: true,
              isAndroidOverride: false,
              isIOSOverride: true,
              minInferenceCooldownMs: 0,
              availableCameras: () async => [frontCam],
              createSession: (cam, _, {required enableAudio, required imageFormatGroup}) {
                final s = _FakeCameraSession(description: cam, events: events);
                iosSessions.add(s);
                return s;
              },
              createDetector: () {
                final d = _FakePoseDetector(events: events);
                iosDetectors.add(d);
                return d;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      iosSessions.first.onFrameCallback!(_dummyIosBgraFrame());
      await tester.pump();
      expect(iosDetectors.first.receivedImages.length, 1);
      expect(
        iosDetectors.first.receivedImages.first.metadata?.rotation,
        InputImageRotation.rotation0deg,
      );

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 200));
    });

    test('VoiceCoach.dispose clears handlers so late native callbacks never resurrect speaking state', () async {
      const ttsChannel = MethodChannel('flutter_tts');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(ttsChannel, (call) async {
        switch (call.method) {
          case 'isLanguageAvailable':
            return true;
          case 'setLanguage':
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
      expect(await voice.speak('Uno', urgent: true, cueKey: 'rep_1'), isTrue);
      await voice.dispose();

      // Late native speak.onStart after dispose MUST NOT flip isSpeaking back to true!
      const codec = StandardMethodCodec();
      final data = codec.encodeMethodCall(const MethodCall('speak.onStart', true));
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(ttsChannel.name, data, (_) {});
      expect(voice.isSpeaking, isFalse);
    });

    test('empty STT finalResult NEVER permanently mutes VoiceCoach and error_network resets on next session', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      const sttChannel = MethodChannel('plugin.csdcorp.com/speech_to_text');
      final listenArgs = <Map<dynamic, dynamic>>[];
      bool failNetworkOnce = false;

      Future<void> emitStt(String method, dynamic args) async {
        const codec = StandardMethodCodec();
        final data = codec.encodeMethodCall(MethodCall(method, args));
        await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .handlePlatformMessage(sttChannel.name, data, (_) {});
      }

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(sttChannel, (call) async {
        switch (call.method) {
          case 'initialize':
            return true;
          case 'cancel':
          case 'stop':
            return true;
          case 'listen':
            listenArgs.add(Map<dynamic, dynamic>.from(call.arguments as Map));
            if (failNetworkOnce) {
              failNetworkOnce = false;
              scheduleMicrotask(() {
                emitStt(
                  'notifyError',
                  jsonEncode({'errorMsg': 'error_network', 'permanent': true}),
                );
              });
              return false;
            }
            await emitStt('notifyStatus', 'listening');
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
      final voice = VoiceCoach();

      // Case A: Empty finalResult with NO partial MUST invoke onListeningChanged(false) -> resumes VoiceCoach!
      await voice.pauseForListening();
      expect(voice.isPausedForMic, isTrue);

      final listeningStates = <bool>[];
      String? hint;
      await listener.startListening(
        onPartial: (_) {},
        onFinal: (_) {},
        onListeningChanged: (active) {
          listeningStates.add(active);
          if (!active) voice.resumeAfterListening();
        },
        onStatusHint: (h) => hint = h,
      );
      await emitStt(
        'textRecognition',
        jsonEncode({
          'resultType': 2, // finalResult == true
          'alternates': [
            {'recognizedWords': '', 'confidence': 0.0},
          ],
        }),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(listeningStates.last, isFalse);
      expect(voice.isPausedForMic, isFalse);
      expect(hint, isNotNull);

      // Case B: Non-empty partial followed by empty finalResult MUST preserve partial & notify false!
      String? delivered;
      await listener.startListening(
        onPartial: (_) {},
        onFinal: (f) => delivered = f,
        onListeningChanged: listeningStates.add,
      );
      await emitStt(
        'textRecognition',
        jsonEncode({
          'resultType': 0,
          'alternates': [
            {'recognizedWords': 'cuantas reps llevo', 'confidence': 0.9},
          ],
        }),
      );
      await emitStt(
        'textRecognition',
        jsonEncode({
          'resultType': 2,
          'alternates': [
            {'recognizedWords': '', 'confidence': 0.0},
          ],
        }),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(delivered, 'cuantas reps llevo');
      expect(listeningStates.last, isFalse);

      // Case C: Transient error_network uses onDevice:true in-session, then next session resets to onDevice:false!
      failNetworkOnce = true;
      await listener.startListening(onPartial: (_) {}, onFinal: (_) {});
      expect(listenArgs.last['onDevice'], isTrue);
      await emitStt(
        'textRecognition',
        jsonEncode({
          'resultType': 2,
          'alternates': [
            {'recognizedWords': 'como voy', 'confidence': 0.9},
          ],
        }),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // Next session MUST start online again (onDevice: false)!
      await listener.startListening(onPartial: (_) {}, onFinal: (_) {});
      expect(listenArgs.last['onDevice'], isFalse);

      await listener.dispose();
      await voice.dispose();
    });

    test('SpotterCommandParser handles reset variants & Curl Femoral before Curl; negated pain does NOT pause', () {
      // Reset variants
      expect(
        SpotterCommandParser.parse('Reinicia la serie').type,
        SpotterCommandType.reset,
      );
      expect(
        SpotterCommandParser.parse('Nueva serie').type,
        SpotterCommandType.reset,
      );

      // Profile switching (Curl Femoral MUST NOT route to Biceps!)
      final fem = SpotterCommandParser.parse('Cambia a curl femoral');
      expect(fem.type, SpotterCommandType.switchProfile);
      expect(fem.targetProfile, FormProfile.legCurl);

      final quad = SpotterCommandParser.parse('Pon extensiones de cuádriceps');
      expect(quad.type, SpotterCommandType.switchProfile);
      expect(quad.targetProfile, FormProfile.legExtension);

      final ht = SpotterCommandParser.parse('Cambia a hip thrust');
      expect(ht.type, SpotterCommandType.switchProfile);
      expect(ht.targetProfile, FormProfile.hipThrust);

      final lat = SpotterCommandParser.parse('Pon elevaciones laterales');
      expect(lat.type, SpotterCommandType.switchProfile);
      expect(lat.targetProfile, FormProfile.lateralRaise);

      final pl = SpotterCommandParser.parse('Vamos con plancha');
      expect(pl.type, SpotterCommandType.switchProfile);
      expect(pl.targetProfile, FormProfile.plankCore);

      // Negated & preventative Spanish pain phrases MUST NOT trigger PAUSE!
      for (final safePhrase in const [
        'Ya no me duele nada',
        'No me duele la rodilla',
        'Sin dolor ni molestias hoy',
        '¿Cómo evitar dolor lumbar en peso muerto?',
        '¿Cómo prevenir lesión de hombro?',
        'Entrenamiento indoloro y limpio',
      ]) {
        expect(
          OfflineSpotterBrain.isPainQuery(safePhrase),
          isFalse,
          reason: '"$safePhrase" must NOT trigger pain auto-pause',
        );
      }

      // Compound clause with real pain in second clause STILL triggers PAUSE!
      expect(
        OfflineSpotterBrain.isPainQuery(
          'No me duele la rodilla, pero me duele el hombro',
        ),
        isTrue,
      );
    });
  });

  group('4. Anti-Cheat isSimulated, Pro HUD & Report Card @ 360x640 1.25x', () {
    testWidgets('Pro HUD (Live Tempo Pill, Symmetry Bar, Demo Badge) & interactive Report Card render cleanly at 360x640 @ 1.25x', (tester) async {
      tester.view.physicalSize = const Size(360 * 2, 640 * 2);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            coachRepositoryProvider.overrideWithValue(_OfflineCoachRepo()),
          ],
          child: MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 640),
              textScaler: TextScaler.linear(1.25),
            ),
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
        ),
      );
      // Run enough time for >= 2 reps so Rep 1 & Rep 2 chips appear in Report Card
      await tester.pump(const Duration(seconds: 6));

      // Anti-cheat badge + Pro HUD Live Tempo Pill + Bilateral Symmetry Bar visible
      expect(find.byKey(const Key('spotter_demo_unverifiable_badge')), findsOneWidget);
      expect(find.text('Demo · No verificable'), findsOneWidget);
      expect(find.byKey(const Key('spotter_live_tempo_pill')), findsOneWidget);
      expect(find.byKey(const Key('spotter_symmetry_hud_bar')), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Open Post-Set Pro Form Report Card
      await tester.tap(find.textContaining('Aplicar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.byKey(const Key('report_grade_badge')), findsOneWidget);
      expect(find.byKey(const Key('report_demo_warning')), findsOneWidget);
      expect(find.byKey(const Key('report_rep_breakdown')), findsOneWidget);
      expect(find.byKey(const Key('report_rep_chip_1')), findsOneWidget);
      expect(find.byKey(const Key('report_rep_chip_2')), findsOneWidget);
      expect(find.text('DIAGNÓSTICO BIOMECÁNICO'), findsOneWidget);

      // Tap Rep 2 chip -> updates selected rep detail card cleanly
      await tester.tap(find.byKey(const Key('report_rep_chip_2')));
      await tester.pump();
      expect(find.textContaining('Rep 2 ·'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('anti-cheat: simulator returns isSimulated=true, verified=false; live frames return isSimulated=false, verified=true', (tester) async {
      tester.view.physicalSize = const Size(390 * 2, 844 * 2);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);

      // 1. Simulated set
      FormScanResult? simResult;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            coachRepositoryProvider.overrideWithValue(_OfflineCoachRepo()),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Builder(
              builder: (ctx) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () async {
                      simResult = await Navigator.of(ctx).push<FormScanResult>(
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
                    child: const Text('Go Sim'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Go Sim'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      await tester.tap(find.textContaining('Aplicar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(simResult, isNotNull);
      expect(simResult!.reps, greaterThanOrEqualTo(1));
      expect(simResult!.isSimulated, isTrue);
      expect(simResult!.verified, isFalse);
      expect(simResult!.repHistory, isNotEmpty);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 300));

      // 2. Live real-frame set
      FormScanResult? liveResult;
      final liveCtrl = StreamController<PoseFrame>();
      addTearDown(liveCtrl.close);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            coachRepositoryProvider.overrideWithValue(_OfflineCoachRepo()),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Builder(
              builder: (ctx) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () async {
                      liveResult = await Navigator.of(ctx).push<FormScanResult>(
                        MaterialPageRoute(
                          builder: (_) => FormScannerScreen(
                            args: const FormScannerArgs(
                              exerciseName: 'Sentadilla con barra',
                              startInSimulator: false,
                            ),
                            debugLivePoseStream: liveCtrl.stream,
                          ),
                        ),
                      );
                    },
                    child: const Text('Go Live'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Go Live'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      for (double t = 0.0; t <= 3.0; t += 0.05) {
        liveCtrl.add(SyntheticPoseGenerator.generate(
          profile: FormProfile.squat,
          elapsedSeconds: t,
          simulateFlaw: false,
        ));
      }
      await tester.pump();
      expect(find.byKey(const Key('spotter_demo_unverifiable_badge')), findsNothing);

      await tester.tap(find.textContaining('Aplicar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(liveResult, isNotNull);
      expect(liveResult!.reps, greaterThanOrEqualTo(1));
      expect(liveResult!.isSimulated, isFalse);
      expect(liveResult!.verified, isTrue);
      expect(liveResult!.repHistory, isNotEmpty);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 300));
    });
  });

  group('5. Deep Audit Regression Guards (14 FPS Dive-Bomb, Joint Severity, Ghost Hygiene, Unified Pause, Permission Race, Safety Pain)', () {
    test('14 FPS rapid dive-bomb squat is NOT misclassified as dead-stop floor start and still penalizes fast eccentric', () {
      final analyzer = FormAnalyzer(profile: FormProfile.squat);
      int ts = 0;

      PoseFrame squatAtAngle(double kneeDeg, int timestampMs) {
        // Construct hip-knee-ankle geometry with exact kneeDeg and >= 0.14*torso shoulder travel
        final d = ((175.0 - kneeDeg) / 90.0).clamp(0.0, 1.0);
        final hipY = 0.48 + 0.18 * d;
        final hip = PosePoint(0.50, hipY);
        final knee = PosePoint(0.50, hipY + 0.20);
        // Thigh points straight up (-pi/2) from knee; rotate shin by kneeDeg from thigh
        final shinRad = -math.pi * 0.5 + kneeDeg * math.pi / 180.0;
        final ankle = PosePoint(
          knee.x + 0.20 * math.cos(shinRad),
          knee.y + 0.20 * math.sin(shinRad),
        );
        return PoseFrame(
          timestampMs: timestampMs,
          joints: {
            JointId.leftShoulder: PosePoint(0.50, hipY - 0.24),
            JointId.leftHip: hip,
            JointId.leftKnee: knee,
            JointId.leftAnkle: ankle,
          },
        );
      }

      // Stand upright at 172° for 4 frames at 14 FPS (70ms cadence)
      for (int i = 0; i < 4; i++) {
        analyzer.processFrame(squatAtAngle(172.0, ts += 70));
      }
      // Dangerous 210ms dive-bomb drop at 14 FPS: 135° -> 100° -> 85° -> 85°
      for (final deg in const [135.0, 100.0, 85.0, 85.0, 85.0]) {
        analyzer.processFrame(squatAtAngle(deg, ts += 70));
      }
      // Controlled ascent over 840ms back to lockout
      late FormAnalysisSnapshot snap;
      for (int i = 1; i <= 12; i++) {
        snap = analyzer.processFrame(
          squatAtAngle(85.0 + 90.0 * (i / 12.0), ts += 70),
        );
      }
      for (int i = 0; i < 3; i++) {
        snap = analyzer.processFrame(squatAtAngle(172.0, ts += 70));
      }

      expect(snap.reps, 1);
      expect(snap.repHistory.single.eccentricSec, greaterThan(0.0));
      expect(
        snap.recentIssues.any((s) => s.toLowerCase().contains('bajada')),
        isTrue,
        reason: '14 FPS dive-bomb from standing MUST still flag fast eccentric!',
      );
    });

    test('primary joint severity is NOT overwritten on lateralRaise/hipThrust flaws and stays warn during shallow squat', () {
      // 1. Flawed lateralRaise (primaryJoint == leftShoulder == torsoJoint)
      final latAnalyzer = FormAnalyzer(profile: FormProfile.lateralRaise);
      bool sawPrimaryWarnOnLat = false;
      for (double t = 0.0; t <= 4.0; t += 0.05) {
        final snap = latAnalyzer.processFrame(
          SyntheticPoseGenerator.generate(
            profile: FormProfile.lateralRaise,
            elapsedSeconds: t,
            simulateFlaw: true,
          ),
        );
        if (snap.jointStates[JointId.leftShoulder] == CueSeverity.warn ||
            snap.jointStates[JointId.leftShoulder] == CueSeverity.error) {
          sawPrimaryWarnOnLat = true;
        }
      }
      expect(sawPrimaryWarnOnLat, isTrue);

      // 2. Flawed hipThrust (primaryJoint == leftHip == hipJoint)
      final htAnalyzer = FormAnalyzer(profile: FormProfile.hipThrust);
      bool sawPrimaryWarnOnHt = false;
      for (double t = 0.0; t <= 4.0; t += 0.05) {
        final snap = htAnalyzer.processFrame(
          SyntheticPoseGenerator.generate(
            profile: FormProfile.hipThrust,
            elapsedSeconds: t,
            simulateFlaw: true,
          ),
        );
        if (snap.jointStates[JointId.leftHip] == CueSeverity.warn ||
            snap.jointStates[JointId.leftHip] == CueSeverity.error) {
          sawPrimaryWarnOnHt = true;
        }
      }
      expect(sawPrimaryWarnOnHt, isTrue);

      // 3. Shallow squat keeps primaryJoint (leftKnee) at warn across multiple concentric frames!
      final sqAnalyzer = FormAnalyzer(profile: FormProfile.squat);
      int warnFramesInConcentric = 0;
      for (double t = 0.0; t <= 3.0; t += 0.05) {
        final snap = sqAnalyzer.processFrame(
          SyntheticPoseGenerator.generate(
            profile: FormProfile.squat,
            elapsedSeconds: t,
            simulateFlaw: true,
          ),
        );
        if (snap.phase == RepPhase.concentric &&
            snap.jointStates[JointId.leftKnee] == CueSeverity.warn) {
          warnFramesInConcentric++;
        }
      }
      expect(warnFramesInConcentric, greaterThanOrEqualTo(3));
    });

    test('aborted micro-bend does NOT pollute rep1GhostPath, live tempo updates mid-rep, and tucked-shin chest dip avoids hip-sag', () {
      // 1. Aborted micro-bend at x=0.25 followed by real Rep 1 at x=0.65
      final analyzer = FormAnalyzer(profile: FormProfile.squat);
      int ts = 0;
      PoseFrame shiftedSquat(double d, double xOffset, int timestampMs) {
        final raw = SyntheticPoseGenerator.generate(
          profile: FormProfile.squat,
          elapsedSeconds: 0.0,
        );
        final hipY = 0.48 + 0.18 * d;
        final hipX = xOffset - 0.14 * d;
        return PoseFrame(
          timestampMs: timestampMs,
          joints: {
            JointId.leftShoulder: PosePoint(hipX + 0.12 * d, hipY - 0.24 + 0.04 * d),
            JointId.leftHip: PosePoint(hipX, hipY),
            JointId.leftKnee: PosePoint(xOffset + 0.02 + 0.08 * d, 0.66 + 0.02 * d),
            JointId.leftAnkle: PosePoint(xOffset + 0.02, 0.86),
            if (raw.joints[JointId.nose] != null)
              JointId.nose: PosePoint(hipX + 0.12 * d, hipY - 0.32),
          },
        );
      }

      // Micro-bend at x=0.25 (barely crosses startThreshold then returns without reaching partialBottom)
      for (final d in const [0.0, 0.0, 0.35, 0.40, 0.40, 0.20, 0.0, 0.0, 0.0]) {
        analyzer.processFrame(shiftedSquat(d, 0.25, ts += 50));
      }
      expect(analyzer.buildResult().reps, 0);

      // Now do a real Rep 1 at x=0.68 and verify live tempo appears during Rep 1 bottom hold
      bool sawLiveEccAtBottom = false;
      late FormAnalysisSnapshot snap;
      for (int i = 0; i <= 48; i++) {
        final d = (1.0 - math.cos((i / 48) * 2 * math.pi)) * 0.5;
        snap = analyzer.processFrame(shiftedSquat(d, 0.68, ts += 50));
        if (snap.phase == RepPhase.bottom &&
            (snap.lastEccentricSec ?? 0) > 0.2) {
          sawLiveEccAtBottom = true;
        }
      }
      expect(snap.reps, 1);
      expect(sawLiveEccAtBottom, isTrue);
      expect(snap.rep1GhostPath, isNotEmpty);
      expect(
        snap.rep1GhostPath.every((p) => p.normPos.dx > 0.45),
        isTrue,
        reason: 'Aborted micro-bend at x=0.25 must NEVER leak into rep1GhostPath!',
      );

      // 2. Tucked-shin chest dip with exerciseName: null (knee hangs below hip, ankle tucked behind!)
      final dipAnalyzer = FormAnalyzer(profile: FormProfile.pushupDip);
      ts = 0;
      late FormAnalysisSnapshot dipSnap;
      for (int i = 0; i <= 50; i++) {
        ts += 50;
        final d = (1.0 - math.cos((i / 50) * 2 * math.pi)) * 0.5;
        final shY = 0.28 + 0.14 * d;
        final sh = PosePoint(0.59, shY);
        final hip = PosePoint(0.42, shY + 0.13); // 52.6° forward torso lean
        final knee = PosePoint(0.41, shY + 0.33); // vertical thigh directly below hip
        final ankle = PosePoint(0.26, shY + 0.27); // shins folded tightly behind glutes
        const wrist = PosePoint(0.56, 0.50);
        final elbow = PosePoint(0.56 - 0.14 * d, 0.39 + 0.04 * d);
        dipSnap = dipAnalyzer.processFrame(PoseFrame(
          timestampMs: ts,
          joints: {
            JointId.leftShoulder: sh,
            JointId.leftHip: hip,
            JointId.leftKnee: knee,
            JointId.leftAnkle: ankle,
            JointId.leftElbow: elbow,
            JointId.leftWrist: wrist,
          },
        ));
      }
      expect(dipSnap.reps, 1);
      expect(dipSnap.formScore, greaterThanOrEqualTo(90));
    });

    test('FormProfile.detect edge cases, FormScanResult invariant & safety pain span stripping', () {
      // Routing edge cases
      expect(
        FormProfile.detect('Peso muerto rumano (isquiotibiales)'),
        FormProfile.deadlift,
      );
      expect(
        FormProfile.detect('Press de banca con puente'),
        FormProfile.press,
      );
      expect(FormProfile.detect('Quad Extension'), FormProfile.legExtension);

      // Structural anti-cheat invariant on FormScanResult constructor
      const forged = FormScanResult(
        reps: 5,
        formScore: 98,
        avgVelocity: 0.72,
        velocityLossPct: 5.0,
        estimatedRir: 3,
        verified: true,
        feedback: 'Forzado',
        profile: FormProfile.squat,
        isSimulated: true,
      );
      expect(forged.isSimulated, isTrue);
      expect(forged.verified, isFalse);

      // Voice command edge cases
      expect(
        SpotterCommandParser.parse('Pon sentadilla para glúteo').targetProfile,
        FormProfile.squat,
      );
      expect(
        SpotterCommandParser.parse('Cambia a pájaro').targetProfile,
        FormProfile.lateralRaise,
      );

      // Safety false-negatives MUST trigger PAUSE even when same clause mentions negation/indoloro!
      expect(
        OfflineSpotterBrain.isPainQuery(
          'Quiero que el press sea indoloro porque me duele el hombro',
        ),
        isTrue,
      );
      expect(
        OfflineSpotterBrain.isPainQuery(
          'No me duele la rodilla solo siento un pinchazo en el hombro',
        ),
        isTrue,
      );

      // Natural negated/preventative phrasing variants MUST NOT trigger PAUSE!
      for (final safe in const [
        '¿Cómo evitar un dolor de rodilla?',
        '¿Cómo evitar los dolores de espalda?',
        'No tengo molestias hoy',
        'No noto dolor al bajar',
        'Nunca me duele el hombro',
      ]) {
        expect(
          OfflineSpotterBrain.isPainQuery(safe),
          isFalse,
          reason: '"$safe" must NOT trigger pain auto-pause',
        );
      }
    });

    testWidgets('CameraPoseFeed permission popup (inactive->resumed during init) does NOT double-init, and recovers from 12-frame error', (tester) async {
      final events = <String>[];
      final statuses = <(bool, String?)>[];
      final sessions = <_FakeCameraSession>[];
      final detectors = <_FakePoseDetector>[];
      final initGate = Completer<void>();
      const backCam = CameraDescription(
        name: 'back',
        lensDirection: CameraLensDirection.back,
        sensorOrientation: 90,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: CameraPoseFeed(
            useFrontCamera: false,
            simulatorMode: false,
            onPoseFrame: (_) {},
            onStatusChanged: (avail, note) => statuses.add((avail, note)),
            overlayBuilder: (_, __) => const SizedBox.shrink(),
            testHooks: CameraPoseFeedTestHooks(
              forceMobileCameraSupport: true,
              isAndroidOverride: true,
              isIOSOverride: false,
              minInferenceCooldownMs: 0,
              availableCameras: () async => [backCam],
              createSession: (cam, _, {required enableAudio, required imageFormatGroup}) {
                final s = _FakeCameraSession(
                  description: cam,
                  events: events,
                  initGate: initGate.future,
                );
                sessions.add(s);
                return s;
              },
              createDetector: () {
                final d = _FakePoseDetector(events: events);
                detectors.add(d);
                return d;
              },
            ),
          ),
        ),
      );
      await tester.pump();
      expect(sessions.length, 1);

      // Simulate Android permission dialog dismissing (`inactive` -> `resumed`) WHILE init is in flight!
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();

      // Finish permission grant
      initGate.complete();
      await tester.pumpAndSettle();

      // MUST still be the exact same single camera session with zero teardown/double-init!
      expect(sessions.length, 1);
      expect(sessions.first.disposed, isFalse);
      expect(find.byKey(const Key('fake_camera_preview')), findsOneWidget);

      // Trip 12-frame circuit breaker, then recover with a valid 4+ landmark pose
      detectors.first.throwOnProcess = true;
      for (int i = 0; i < 12; i++) {
        sessions.first.onFrameCallback!(_dummyAndroidNv21Frame());
        await tester.pump();
      }
      expect(statuses.last.$2, contains('Reajusta la iluminación'));

      detectors.first.throwOnProcess = false;
      detectors.first.posesToReturn = [
        Pose(landmarks: {
          PoseLandmarkType.leftShoulder: PoseLandmark(
            type: PoseLandmarkType.leftShoulder,
            x: 2,
            y: 1,
            z: 0,
            likelihood: 0.95,
          ),
          PoseLandmarkType.leftHip: PoseLandmark(
            type: PoseLandmarkType.leftHip,
            x: 2,
            y: 2,
            z: 0,
            likelihood: 0.95,
          ),
          PoseLandmarkType.leftKnee: PoseLandmark(
            type: PoseLandmarkType.leftKnee,
            x: 2,
            y: 3,
            z: 0,
            likelihood: 0.95,
          ),
          PoseLandmarkType.leftAnkle: PoseLandmark(
            type: PoseLandmarkType.leftAnkle,
            x: 2,
            y: 3.8,
            z: 0,
            likelihood: 0.95,
          ),
        }),
      ];
      sessions.first.onFrameCallback!(_dummyAndroidNv21Frame());
      await tester.pump();
      expect(statuses.last.$2, 'Cámara IA en vivo activa');

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 200));
    });

    testWidgets('unified pause clock avoids double-shift across manual pause + backgrounding, and Report Card renders cleanly at 360x640 @ 1.8x', (tester) async {
      tester.view.physicalSize = const Size(360 * 2, 640 * 2);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);

      // 1. Live camera stream: manual pause at T=10s + background T=20s..40s + unpause T=45s (35s total > 25s reset)
      int fakeNowMs = 10000;
      final liveCtrl = StreamController<PoseFrame>();
      addTearDown(liveCtrl.close);
      FormScanResult? popped;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            coachRepositoryProvider.overrideWithValue(_OfflineCoachRepo()),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Builder(
              builder: (ctx) => Scaffold(
                body: ElevatedButton(
                  onPressed: () async {
                    popped = await Navigator.of(ctx).push<FormScanResult>(
                      MaterialPageRoute(
                        builder: (_) => FormScannerScreen(
                          args: const FormScannerArgs(
                            exerciseName: 'Sentadilla con barra',
                            startInSimulator: false,
                          ),
                          debugLivePoseStream: liveCtrl.stream,
                          debugNowMs: () => fakeNowMs,
                        ),
                      ),
                    );
                  },
                  child: const Text('Start Live'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Start Live'));
      await tester.pumpAndSettle();

      // Complete Rep 1 at t=10000..13100ms
      for (int step = 0; step <= 62; step++) {
        final raw = SyntheticPoseGenerator.generate(
          profile: FormProfile.squat,
          elapsedSeconds: step * 0.05,
        );
        liveCtrl.add(PoseFrame(
          timestampMs: 10000 + step * 50,
          joints: raw.joints,
        ));
      }
      await tester.pump();
      await tester.pump();
      expect(find.text('Aplicar · 1 ✓'), findsOneWidget);

      // Tap Pause at T=13500ms
      fakeNowMs = 13500;
      await tester.tap(find.byTooltip('Pausar'));
      await tester.pump();

      // Background at T=23500ms, resume at T=43500ms (still manually paused!)
      fakeNowMs = 23500;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      fakeNowMs = 43500;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();

      // Unpause at T=48500ms (total pause = 35s, NOT double-shifted to 55s!)
      fakeNowMs = 48500;
      await tester.tap(find.byTooltip('Reanudar'));
      await tester.pump();

      // Feed Rep 2 at t=48550..51650ms -> MUST increment to Rep 2 (neither wiped nor dropped!)
      for (int step = 0; step <= 62; step++) {
        final raw = SyntheticPoseGenerator.generate(
          profile: FormProfile.squat,
          elapsedSeconds: step * 0.05,
        );
        liveCtrl.add(PoseFrame(
          timestampMs: 48550 + step * 50,
          joints: raw.joints,
        ));
      }
      await tester.pump();
      await tester.pump();
      expect(find.text('Aplicar · 2 ✓'), findsOneWidget);

      await tester.tap(find.text('Aplicar · 2 ✓'));
      await tester.pumpAndSettle();
      expect(popped?.reps, 2);
      expect(popped?.repHistory.length, 2);
      expect(popped?.verified, isTrue);

      // 2. Simulator mode pause + Report Card at extreme accessibility 360x640 @ 1.8x font scale!
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 200));

      int simWallMs = 10000;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            coachRepositoryProvider.overrideWithValue(_OfflineCoachRepo()),
          ],
          child: MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 640),
              textScaler: TextScaler.linear(1.8),
            ),
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: FormScannerScreen(
                args: const FormScannerArgs(
                  exerciseName: 'Sentadilla con barra',
                  startInSimulator: true,
                ),
                debugNowMs: () => simWallMs,
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 3));
      // Pause simulator for 30s wall clock, unpause, and complete Rep 2 cleanly!
      await tester.tap(find.byTooltip('Pausar'));
      await tester.pump();
      simWallMs += 30000;
      await tester.tap(find.byTooltip('Reanudar'));
      await tester.pump(const Duration(seconds: 3));

      await tester.tap(find.textContaining('Aplicar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.byKey(const Key('report_grade_badge')), findsOneWidget);
      expect(find.text('Guardar y cerrar'), findsOneWidget);
      expect(find.byKey(const Key('report_rep_chip_2')), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 500));
    });
  });
}
