import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:carvigym/config/exercise_cues.dart';
import 'package:carvigym/config/theme.dart';
import 'package:carvigym/features/anatomy3d/anatomy3d.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _wrapTestApp(
  Widget child, {
  bool disableAnimations = false,
}) {
  return MaterialApp(
    theme: AppTheme.darkTheme,
    home: MediaQuery(
      data: MediaQueryData(
        size: const Size(400, 800),
        disableAnimations: disableAnimations,
      ),
      child: Scaffold(
        body: Center(child: child),
      ),
    ),
  );
}

void main() {
  WidgetController.hitTestWarningShouldBeFatal = true;

  // =========================================================================
  // 1. 3D Math, Projection, Phong+Rim Shading & Z-Sorting Core Tests
  // =========================================================================
  group('math3d core', () {
    test('Vec3 arithmetic, dot, cross, normalized, and rotations', () {
      const a = Vec3(1, 2, 3);
      const b = Vec3(4, -5, 6);
      expect(a + b, const Vec3(5, -3, 9));
      expect(a - b, const Vec3(-3, 7, -3));
      expect(-a, const Vec3(-1, -2, -3));
      expect(a * 2, const Vec3(2, 4, 6));
      expect(a.dot(b), 1 * 4 + 2 * -5 + 3 * 6);
      expect(Vec3.unitX.cross(Vec3.unitY), Vec3.unitZ);
      expect(Vec3.zero.normalized(), Vec3.zero);

      final rotY = Vec3.unitZ.rotateY(math.pi / 2);
      expect(rotY.x, closeTo(1.0, 1e-6));
      expect(rotY.y, closeTo(0.0, 1e-6));
      expect(rotY.z, closeTo(0.0, 1e-6));

      final rotX = Vec3.unitY.rotateX(math.pi / 2);
      expect(rotX.x, closeTo(0.0, 1e-6));
      expect(rotX.y, closeTo(0.0, 1e-6));
      expect(rotX.z, closeTo(1.0, 1e-6));

      final rotZ = Vec3.unitX.rotateZ(math.pi / 2);
      expect(rotZ.x, closeTo(0.0, 1e-6));
      expect(rotZ.y, closeTo(1.0, 1e-6));
      expect(rotZ.z, closeTo(0.0, 1e-6));
    });

    test('Mat4 transforms, multiplication, and point vs direction semantics', () {
      final t = Mat4.translation(2, 3, -4);
      final r = Mat4.rotationY(math.pi / 2);
      final s = Mat4.scale(2, 2, 2);
      final m = t * r * s;

      final p = m.transformPoint(const Vec3(0, 0, 1));
      // scale -> (0,0,2), rotateY(pi/2) -> (2,0,0), translate -> (4,3,-4)
      expect(p.x, closeTo(4.0, 1e-6));
      expect(p.y, closeTo(3.0, 1e-6));
      expect(p.z, closeTo(-4.0, 1e-6));

      // transformDirection ignores translation
      final dir = t.transformDirection(Vec3.unitZ);
      expect(dir, Vec3.unitZ);
    });

    test('Camera3D clamps pitch to [-0.55, 0.55] and projects perspective accurately', () {
      final high = Camera3D(pitch: 2.5, distance: 0.2);
      expect(high.pitch, Camera3D.maxPitch);
      expect(high.distance, Camera3D.minDistance);

      final low = Camera3D(pitch: -3.0, distance: 50.0);
      expect(low.pitch, Camera3D.minPitch);
      expect(low.distance, Camera3D.maxDistance);

      final frontCam = Camera3D(yaw: 0.0, pitch: 0.0, distance: 4.0, target: Vec3.zero);
      const viewport = Size(400, 400);
      final nearPt = frontCam.project(const Vec3(0.5, 0, 1.0), viewport)!;
      final farPt = frontCam.project(const Vec3(0.5, 0, -1.0), viewport)!;
      expect(nearPt.depth, lessThan(farPt.depth));
      // Perspective foreshortening: closer point projects further from center X
      expect(nearPt.screen.dx - 200, greaterThan(farPt.screen.dx - 200));

      // Point behind camera returns null
      expect(frontCam.project(const Vec3(0, 0, 6.0), viewport), isNull);
      // Zero viewport returns null
      expect(frontCam.project(Vec3.zero, Size.zero), isNull);

      // At yaw = pi, -Z is closer to camera than +Z
      final backCam = Camera3D(yaw: math.pi, pitch: 0.0, distance: 4.0, target: Vec3.zero);
      final backPt = backCam.project(const Vec3(0, 0, -1.0), viewport)!;
      final frontPt = backCam.project(const Vec3(0, 0, 1.0), viewport)!;
      expect(backPt.depth, lessThan(frontPt.depth));
    });

    test('Normal computation, Phong+Rim lighting clamping [0,1], and deterministic Z-sorting', () {
      final quad = MeshFace3D(
        vertices: const [
          Vec3(-1, -1, 1),
          Vec3(1, -1, 1),
          Vec3(1, 1, 1),
          Vec3(-1, 1, 1),
        ],
        baseColor: Colors.white,
        emissiveColor: Colors.white,
        emissiveIntensity: 1.0,
        metallic: 1.0,
        roughness: 0.05,
      );
      expect(quad.normal.z, closeTo(1.0, 1e-6));

      // Extreme emissive + specular lighting strictly clamps RGB channels to [0, 1].
      final shaded = ShadingRig3D.studio.shadeFace(
        face: quad,
        worldNormal: Vec3.unitZ,
        viewDir: Vec3.unitZ,
        worldKeyDir: Vec3.unitZ,
        worldFillDir: Vec3.unitZ,
      );
      expect(shaded.r, inInclusiveRange(0.0, 1.0));
      expect(shaded.g, inInclusiveRange(0.0, 1.0));
      expect(shaded.b, inInclusiveRange(0.0, 1.0));
      expect(shaded.a, inInclusiveRange(0.0, 1.0));

      // Grazing Fresnel rim highlight brightens dark obsidian edge compared to flat unlit angle.
      final darkFace = MeshFace3D(
        vertices: quad.vertices,
        baseColor: const Color(0xFF151828),
        roughness: 0.8,
      );
      final centerCol = ShadingRig3D.studio.shadeFace(
        face: darkFace,
        worldNormal: Vec3.unitZ,
        viewDir: Vec3.unitZ,
        worldKeyDir: -Vec3.unitZ,
        worldFillDir: -Vec3.unitZ,
      );
      final rimEdgeCol = ShadingRig3D.studio.shadeFace(
        face: darkFace,
        worldNormal: Vec3.unitX,
        viewDir: Vec3.unitZ,
        worldKeyDir: -Vec3.unitZ,
        worldFillDir: -Vec3.unitZ,
      );
      expect(rimEdgeCol.b, greaterThan(centerCol.b));

      // Deterministic Z-sorting: farther faces come BEFORE closer faces (Painter's algorithm).
      const renderer = Renderer3D();
      final cam = Camera3D(yaw: 0, pitch: 0, distance: 5.0, target: Vec3.zero);
      final faceNear = MeshFace3D(
        vertices: const [
          Vec3(-0.2, -0.2, 1.0),
          Vec3(0.2, -0.2, 1.0),
          Vec3(0.2, 0.2, 1.0),
        ],
        baseColor: Colors.cyan,
        muscleGroup: 'CHEST',
      );
      final faceFarA = MeshFace3D(
        vertices: const [
          Vec3(-0.2, -0.2, -0.5),
          Vec3(0.2, -0.2, -0.5),
          Vec3(0.2, 0.2, -0.5),
        ],
        baseColor: Colors.purple,
        muscleGroup: 'BACK',
        sortKey: 1,
      );
      final faceFarB = MeshFace3D(
        vertices: const [
          Vec3(-0.2, -0.2, -0.5),
          Vec3(0.2, -0.2, -0.5),
          Vec3(0.2, 0.2, -0.5),
        ],
        baseColor: Colors.orange,
        muscleGroup: 'LATS',
        sortKey: 2,
      );

      final sorted1 = renderer.prepareFaces(
        faces: [faceNear, faceFarB, faceFarA],
        camera: cam,
        viewport: const Size(300, 300),
      );
      final sorted2 = renderer.prepareFaces(
        faces: [faceNear, faceFarB, faceFarA],
        camera: cam,
        viewport: const Size(300, 300),
      );

      expect(sorted1.length, 3);
      expect(sorted1[0].face.muscleGroup, 'BACK'); // farthest, sortKey 1
      expect(sorted1[1].face.muscleGroup, 'LATS'); // equal depth, sortKey 2
      expect(sorted1[2].face.muscleGroup, 'CHEST'); // closest drawn last
      expect(
        sorted1.map((f) => f.face.muscleGroup).toList(),
        sorted2.map((f) => f.face.muscleGroup).toList(),
      );
    });

    test('Camera3D, ShadingRig3D, and MuscleMeshBuilder safely sanitize NaN/infinite inputs', () {
      final nanCam = Camera3D(
        yaw: double.nan,
        pitch: double.nan,
        distance: double.nan,
        fovRadians: double.nan,
      );
      expect(nanCam.yaw.isFinite, isTrue);
      expect(nanCam.pitch.isFinite, isTrue);
      expect(nanCam.distance.isFinite, isTrue);
      expect(nanCam.position.isFinite, isTrue);
      expect(nanCam.project(Vec3.zero, const Size(300, 300)), isNotNull);

      final nanFaces = MuscleMeshBuilder.build(
        breathPhase: double.nan,
        muscleIntensity: const {'CHEST': double.nan},
      );
      for (final f in nanFaces) {
        expect(f.normal.isFinite, isTrue);
        expect(f.emissiveIntensity.isFinite, isTrue);
        for (final v in f.vertices) {
          expect(v.isFinite, isTrue);
        }
      }

      // NaN in recovery map should also sanitize cleanly without throwing or NaN intensity
      final recWidget = AnatomyViewer3D.recovery(const {'CHEST': double.nan, 'LATS': 25.0});
      expect(recWidget.muscleIntensity['CHEST']!.isFinite, isTrue);
      expect(recWidget.pulsingMuscles.contains('LATS'), isTrue);
    });

    test('Renderer3D paints batched neon halos, holo-pedestal & X-ray onto real Canvas cleanly and fast', () async {
      const renderer = Renderer3D();
      const viewport = Size(320, 360);
      final allLitColors = {
        for (final mg in AnatomyMuscleGroups.all) mg: AppTheme.accent,
      };
      final allLitIntensity = {
        for (final mg in AnatomyMuscleGroups.all) mg: 0.92,
      };
      final faces = MuscleMeshBuilder.build(
        muscleColors: allLitColors,
        muscleIntensity: allLitIntensity,
        selectedMuscle: 'CHEST',
      );

      // Render a full frame into a real offscreen image and confirm non-empty neon-lit pixels.
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      final cam = Camera3D(yaw: 0.35, pitch: 0.12, distance: 4.25);
      renderer.paintHoloPedestal(canvas, viewport, cam);
      final sorted = renderer.prepareFaces(faces: faces, camera: cam, viewport: viewport);
      final hits = renderer.paintFaces(canvas, viewport, sorted);
      final picture = recorder.endRecording();
      final image = await picture.toImage(viewport.width.toInt(), viewport.height.toInt());
      final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      picture.dispose();

      expect(hits, isNotEmpty);
      expect(bytes, isNotNull);
      var litPixels = 0;
      final data = bytes!.buffer.asUint8List();
      for (var i = 3; i < data.length; i += 4) {
        if (data[i] > 10) litPixels++;
      }
      expect(litPixels, greaterThan(4000), reason: '3D mannequin should render substantial shaded coverage');

      // Also verify X-Ray paint path produces valid pixels without throwing.
      final xrRecorder = ui.PictureRecorder();
      final xrCanvas = Canvas(xrRecorder);
      final xrSorted = renderer.prepareFaces(
        faces: faces,
        camera: cam,
        viewport: viewport,
        xrayMode: true,
      );
      renderer.paintFaces(xrCanvas, viewport, xrSorted, xrayMode: true);
      final xrPic = xrRecorder.endRecording();
      xrPic.dispose();

      // Measure 60 consecutive 360-degree frames (prepare + Canvas command recording with batched blur).
      final sw = Stopwatch()..start();
      for (var frame = 0; frame < 60; frame++) {
        final fCam = Camera3D(yaw: (frame / 60) * math.pi * 2, pitch: 0.10, distance: 4.25);
        final rec = ui.PictureRecorder();
        final c = Canvas(rec);
        renderer.paintHoloPedestal(c, viewport, fCam);
        final s = renderer.prepareFaces(faces: faces, camera: fCam, viewport: viewport);
        renderer.paintFaces(c, viewport, s);
        rec.endRecording().dispose();
      }
      sw.stop();
      // 60 frames of geometry + batched paint recording should easily finish well under 1.5s even in debug VM.
      expect(sw.elapsedMilliseconds, lessThan(1500),
          reason: '60 frames took ${sw.elapsedMilliseconds}ms');
    });
  });

  // =========================================================================
  // 2. Sculpted 3D Anatomical Muscle Mesh & 3D Screen-Space Hit Testing
  // =========================================================================
  group('MuscleMeshBuilder', () {
    test('generates all 15 CarviGym muscle groups with finite non-degenerate faces', () {
      final faces = MuscleMeshBuilder.build(
        muscleColors: const {'CHEST': Colors.cyan, 'QUADRICEPS': Colors.green},
        selectedMuscle: 'CHEST',
        breathPhase: math.pi / 2,
      );

      expect(MuscleMeshBuilder.baseFaceCount, inInclusiveRange(280, 480));
      expect(faces.length, MuscleMeshBuilder.baseFaceCount);

      final foundGroups = <String>{};
      for (final f in faces) {
        expect(f.vertices.length, anyOf(3, 4));
        for (final v in f.vertices) {
          expect(v.isFinite, isTrue, reason: 'Non-finite vertex in ${f.muscleGroup}');
        }
        expect(f.normal.isFinite, isTrue);
        expect(f.normal.length, closeTo(1.0, 0.02),
            reason: 'Degenerate face normal in ${f.muscleGroup}');
        if (f.muscleGroup != null) foundGroups.add(f.muscleGroup!);
      }

      for (final requiredMuscle in AnatomyMuscleGroups.all) {
        expect(foundGroups.contains(requiredMuscle), isTrue,
            reason: 'Missing 3D muscle group: $requiredMuscle');
        expect(AnatomyMuscleGroups.label(requiredMuscle), isNotEmpty);
      }
      expect(AnatomyMuscleGroups.normalize('QUADRICEPS'), 'QUADS');
    });

    test('3D screen-space hit-testing accurately hits front at yaw=0 and back at yaw=pi', () {
      const renderer = Renderer3D();
      const viewport = Size(360, 420);
      final faces = MuscleMeshBuilder.build();

      // Front view (yaw = 0)
      final frontCam = Camera3D(yaw: 0.0, pitch: 0.06, distance: 4.25);
      final chestScreen = frontCam.project(const Vec3(0.10, 0.425, 0.205), viewport)!.screen;
      final absScreen = frontCam.project(const Vec3(0.05, 0.14, 0.168), viewport)!.screen;
      final quadsScreen = frontCam.project(const Vec3(0.12, -0.31, 0.154), viewport)!.screen;

      expect(
        renderer.hitTestScene(point: chestScreen, faces: faces, camera: frontCam, viewport: viewport),
        'CHEST',
      );
      expect(
        renderer.hitTestScene(point: absScreen, faces: faces, camera: frontCam, viewport: viewport),
        'ABS',
      );
      expect(
        renderer.hitTestScene(point: quadsScreen, faces: faces, camera: frontCam, viewport: viewport),
        'QUADS',
      );
      // Outside silhouette misses cleanly
      expect(
        renderer.hitTestScene(point: const Offset(4, 4), faces: faces, camera: frontCam, viewport: viewport),
        isNull,
      );

      // Additional front muscles
      final shouldersScreen = frontCam.project(const Vec3(0.268, 0.525, 0.088), viewport)!.screen;
      final bicepsScreen = frontCam.project(const Vec3(0.292, 0.325, 0.105), viewport)!.screen;
      final forearmsScreen = frontCam.project(const Vec3(0.326, 0.055, 0.064), viewport)!.screen;
      final coreScreen = frontCam.project(const Vec3(0.145, 0.155, 0.100), viewport)!.screen;
      expect(renderer.hitTestScene(point: shouldersScreen, faces: faces, camera: frontCam, viewport: viewport), 'SHOULDERS');
      expect(renderer.hitTestScene(point: bicepsScreen, faces: faces, camera: frontCam, viewport: viewport), 'BICEPS');
      expect(renderer.hitTestScene(point: forearmsScreen, faces: faces, camera: frontCam, viewport: viewport), 'FOREARMS');
      expect(renderer.hitTestScene(point: coreScreen, faces: faces, camera: frontCam, viewport: viewport), 'CORE');

      // Back view (yaw = pi)
      final backCam = Camera3D(yaw: math.pi, pitch: 0.06, distance: 4.25);
      final latsScreen = backCam.project(const Vec3(0.158, 0.312, -0.174), viewport)!.screen;
      final glutesScreen = backCam.project(const Vec3(0.098, -0.11, -0.204), viewport)!.screen;
      final hamsScreen = backCam.project(const Vec3(0.118, -0.345, -0.146), viewport)!.screen;
      final trapsScreen = backCam.project(const Vec3(0.072, 0.555, -0.145), viewport)!.screen;
      final backScreen = backCam.project(const Vec3(0.060, 0.348, -0.178), viewport)!.screen;
      final lowerBackScreen = backCam.project(const Vec3(0.054, 0.105, -0.164), viewport)!.screen;
      final tricepsScreen = backCam.project(const Vec3(0.294, 0.335, -0.110), viewport)!.screen;
      final calvesScreen = backCam.project(const Vec3(0.122, -0.715, -0.134), viewport)!.screen;

      expect(renderer.hitTestScene(point: latsScreen, faces: faces, camera: backCam, viewport: viewport), 'LATS');
      expect(renderer.hitTestScene(point: glutesScreen, faces: faces, camera: backCam, viewport: viewport), 'GLUTES');
      expect(renderer.hitTestScene(point: hamsScreen, faces: faces, camera: backCam, viewport: viewport), 'HAMSTRINGS');
      expect(renderer.hitTestScene(point: trapsScreen, faces: faces, camera: backCam, viewport: viewport), 'TRAPS');
      expect(renderer.hitTestScene(point: backScreen, faces: faces, camera: backCam, viewport: viewport), 'BACK');
      expect(renderer.hitTestScene(point: lowerBackScreen, faces: faces, camera: backCam, viewport: viewport), 'LOWER_BACK');
      expect(renderer.hitTestScene(point: tricepsScreen, faces: faces, camera: backCam, viewport: viewport), 'TRICEPS');
      expect(renderer.hitTestScene(point: calvesScreen, faces: faces, camera: backCam, viewport: viewport), 'CALVES');

      // Side profile view (yaw = pi/2)
      final sideCam = Camera3D(yaw: math.pi / 2, pitch: 0.06, distance: 4.25);
      final sideShoulder = sideCam.project(const Vec3(0.354, 0.525, 0.001), viewport)!.screen;
      final sideForearm = sideCam.project(const Vec3(0.380, 0.055, 0.010), viewport)!.screen;
      expect(renderer.hitTestScene(point: sideShoulder, faces: faces, camera: sideCam, viewport: viewport), 'SHOULDERS');
      expect(renderer.hitTestScene(point: sideForearm, faces: faces, camera: sideCam, viewport: viewport), 'FOREARMS');

      // Structural occlusion: tapping front obsidian pelvis or shin at yaw=0 must NOT hit posterior GLUTES/CALVES!
      final frontPelvisScreen = frontCam.project(const Vec3(0.05, -0.11, 0.077), viewport)!.screen;
      final frontShinScreen = frontCam.project(const Vec3(0.125, -0.75, 0.045), viewport)!.screen;
      expect(
        renderer.hitTestScene(point: frontPelvisScreen, faces: faces, camera: frontCam, viewport: viewport),
        isNot('GLUTES'),
        reason: 'Tapping front obsidian pelvis must not pierce through torso to hit posterior GLUTES',
      );
      expect(
        renderer.hitTestScene(point: frontShinScreen, faces: faces, camera: frontCam, viewport: viewport),
        isNot('CALVES'),
        reason: 'Tapping front obsidian shin must not pierce through shin to hit posterior CALVES',
      );

      // Front upper traps collar crest should be visible & hittable from front view too
      final frontTrapsScreen = frontCam.project(const Vec3(0.11, 0.645, 0.035), viewport)!.screen;
      expect(
        renderer.hitTestScene(point: frontTrapsScreen, faces: faces, camera: frontCam, viewport: viewport),
        'TRAPS',
      );
    });
  });

  // =========================================================================
  // 3. 3D Articulated Exercise Rig & Spanish/English Catalog Detection
  // =========================================================================
  group('ExerciseRig3D & ExerciseAnimationType', () {
    test('detect routes Spanish and English exercise names across all 15 animations', () {
      final cases = <String, ExerciseAnimationType>{
        'Sentadilla': ExerciseAnimationType.squat,
        'Barbell Back Squat': ExerciseAnimationType.squat,
        'Press Banca': ExerciseAnimationType.benchPress,
        'Incline Dumbbell Bench Press': ExerciseAnimationType.benchPress,
        'Peso Muerto Rumano': ExerciseAnimationType.deadlift,
        'Romanian Deadlift': ExerciseAnimationType.deadlift,
        'Press Militar': ExerciseAnimationType.overheadPress,
        'Standing Overhead Press': ExerciseAnimationType.overheadPress,
        'Dominadas': ExerciseAnimationType.pullUp,
        'Jalón al Pecho': ExerciseAnimationType.pullUp,
        'Wide-Grip Pullups': ExerciseAnimationType.pullUp,
        'Remo con Barra': ExerciseAnimationType.barbellRow,
        'Bent Over Barbell Row': ExerciseAnimationType.barbellRow,
        'Curl con Barra': ExerciseAnimationType.bicepCurl,
        'Hammer Curls': ExerciseAnimationType.bicepCurl,
        'Press Francés': ExerciseAnimationType.tricepExtension,
        'Triceps Pushdown': ExerciseAnimationType.tricepExtension,
        'Flexiones': ExerciseAnimationType.pushUp,
        'Push-Ups': ExerciseAnimationType.pushUp,
        'Zancadas': ExerciseAnimationType.lunge,
        'Sentadilla Búlgara': ExerciseAnimationType.lunge,
        'Dumbbell Lunges': ExerciseAnimationType.lunge,
        'Elevaciones Laterales': ExerciseAnimationType.lateralRaise,
        'Side Lateral Raise': ExerciseAnimationType.lateralRaise,
        'Curl Femoral Tumbado': ExerciseAnimationType.legCurl,
        'Seated Leg Curl': ExerciseAnimationType.legCurl,
        'Extensiones de Cuádriceps': ExerciseAnimationType.legExtension,
        'Leg Extensions': ExerciseAnimationType.legExtension,
        'Crunch en Máquina': ExerciseAnimationType.corePlankCrunch,
        'Plancha': ExerciseAnimationType.corePlankCrunch,
        'Elevación de Gemelos de Pie': ExerciseAnimationType.calfRaise,
        'Standing Calf Raises': ExerciseAnimationType.calfRaise,
      };

      for (final entry in cases.entries) {
        expect(
          ExerciseAnimationType.detect(entry.key),
          entry.value,
          reason: 'Misclassified "${entry.key}"',
        );
      }

      // Muscle group fallback for unknown names
      expect(
        ExerciseAnimationType.detect('Movimiento Secreto', muscleGroup: 'LATS'),
        ExerciseAnimationType.pullUp,
      );
      expect(
        ExerciseAnimationType.detect('Custom Move', muscleGroup: 'QUADRICEPS'),
        ExerciseAnimationType.squat,
      );

      // Every single seeded CarviGym exercise in exerciseCues routes cleanly
      final coveredTypes = <ExerciseAnimationType>{};
      for (final name in exerciseCues.keys) {
        final detected = ExerciseAnimationType.detect(name);
        coveredTypes.add(detected);
      }
      expect(coveredTypes.length, greaterThanOrEqualTo(14),
          reason: 'Expected seeded catalog to cover at least 14 distinct 3D animations');

      // Tricky disambiguation cases (must not be hijacked by broad substrings)
      expect(ExerciseAnimationType.detect('Reverse Fly'), ExerciseAnimationType.lateralRaise);
      expect(ExerciseAnimationType.detect('Rear Delt Flyes'), ExerciseAnimationType.lateralRaise);
      expect(ExerciseAnimationType.detect('Close-Grip Lat Pulldown'), ExerciseAnimationType.pullUp);
      expect(ExerciseAnimationType.detect('Close Grip Barbell Row'), ExerciseAnimationType.barbellRow);
      expect(ExerciseAnimationType.detect('Flexión de Bíceps'), ExerciseAnimationType.bicepCurl);
      expect(ExerciseAnimationType.detect('Close-Grip Bench Press'), ExerciseAnimationType.tricepExtension);
    });

    test('produces finite 3D faces + equipment across t in {0, 0.25, 0.5, 0.75, 1.0} for all 15 animations', () {
      const phases = [0.0, 0.25, 0.5, 0.75, 1.0, -0.25, 2.5, double.nan];

      for (final type in ExerciseAnimationType.values) {
        ExerciseFrame3D? frameStart;
        ExerciseFrame3D? frameMid;

        for (final t in phases) {
          final frame = ExerciseRig3D.buildFrame(type, t);
          if (t == 0.0) frameStart = frame;
          if (t == 0.5) frameMid = frame;

          expect(frame.faces.length, greaterThan(120),
              reason: '${type.name} at t=$t has too few sculpted faces');
          expect(frame.contraction, inInclusiveRange(0.0, 1.0));
          expect(frame.phase.label, isNotEmpty);

          for (final face in frame.faces) {
            expect(face.vertices.length, anyOf(3, 4));
            for (final v in face.vertices) {
              expect(v.isFinite, isTrue, reason: 'Non-finite vertex in ${type.name} at t=$t');
            }
            expect(face.normal.isFinite, isTrue);
            expect(face.normal.length, closeTo(1.0, 0.03),
                reason: 'Degenerate normal in ${type.name} at t=$t');
          }
        }

        // Verify skeleton actually moves between start (t=0) and peak (t=0.5)
        final startP = frameStart!.pose;
        final midP = frameMid!.pose;
        final totalDisplacement = startP.pelvis.distanceTo(midP.pelvis) +
            startP.leftHand.distanceTo(midP.leftHand) +
            startP.leftAnkle.distanceTo(midP.leftAnkle) +
            startP.head.distanceTo(midP.head);
        expect(totalDisplacement, greaterThan(0.08),
            reason: '${type.name} appears static between t=0.0 and t=0.5');
      }

      // Equipment props add geometry beyond bodyweight baseline
      final pushUpCount = ExerciseRig3D.buildFrame(ExerciseAnimationType.pushUp, 0.5).faces.length;
      final benchCount = ExerciseRig3D.buildFrame(ExerciseAnimationType.benchPress, 0.5).faces.length;
      final pullUpCount = ExerciseRig3D.buildFrame(ExerciseAnimationType.pullUp, 0.5).faces.length;
      final curlCount = ExerciseRig3D.buildFrame(ExerciseAnimationType.bicepCurl, 0.5).faces.length;
      expect(benchCount, greaterThan(pushUpCount));
      expect(pullUpCount, greaterThan(pushUpCount));
      expect(curlCount, greaterThan(pushUpCount));
    });

    test('benchPress Z-order keeps athlete chest visible above bench pad at 3/4 camera, deadlift reaches floor, legCurl calves do not flip', () {
      const renderer = Renderer3D();
      const viewport = Size(360, 320);
      final cam = Camera3D(
        yaw: 0.62,
        pitch: 0.18,
        distance: 4.45,
        target: const Vec3(0, -0.06, 0),
      );

      // 1. Bench press: chest & torso must NOT be painted over by the bench pad across 3/4 and profile views!
      final bpFrame = ExerciseRig3D.buildFrame(ExerciseAnimationType.benchPress, 0.0);
      for (final testCam in [
        cam,
        Camera3D(yaw: -0.62, pitch: 0.18, distance: 4.45, target: const Vec3(0, -0.06, 0)),
      ]) {
        final bpSorted = renderer.prepareFaces(faces: bpFrame.faces, camera: testCam, viewport: viewport);
        final chestScreen = testCam.project(bpFrame.pose.chestCenter + const Vec3(0, 0.10, 0), viewport)!.screen;
        final hits = renderer.extractHitPolygons(bpSorted);
        expect(Renderer3D.hitTestPolygons(chestScreen, hits), 'CHEST',
            reason: 'Bench pad must not sort in front of athlete chest at yaw=${testCam.yaw}');
      }
      // Side profile (yaw=1.52): athlete's raised upper arm sits in front of chest; mid-torso stays visible above bench!
      final profileCam = Camera3D(yaw: 1.52, pitch: 0.10, distance: 4.45, target: const Vec3(0, -0.06, 0));
      final profileHits = renderer.extractHitPolygons(
        renderer.prepareFaces(faces: bpFrame.faces, camera: profileCam, viewport: viewport),
      );
      final profileMidScreen = profileCam.project(bpFrame.pose.torsoMid + const Vec3(0, 0.08, 0), viewport)!.screen;
      expect(Renderer3D.hitTestPolygons(profileMidScreen, profileHits), isNotNull,
          reason: 'Bench pad must not occlude athlete torso from profile view');

      // Glutes on bench press must rest on/above bench top (-0.34), not poke through bottom!
      var minGluteY = double.infinity;
      for (final f in bpFrame.faces) {
        if (f.muscleGroup == 'GLUTES') {
          for (final v in f.vertices) {
            if (v.y < minGluteY) minGluteY = v.y;
          }
        }
      }
      expect(minGluteY, greaterThanOrEqualTo(-0.355),
          reason: 'Athlete glutes should rest on top of bench pad (-0.34), not sink through it');

      // 2. Deadlift at peak bottom (t=0.5): hands/barbell descend near floor (plates near floorY = -1.00)
      final dlBottom = ExerciseRig3D.buildFrame(ExerciseAnimationType.deadlift, 0.5);
      final barY = (dlBottom.pose.leftHand.y + dlBottom.pose.rightHand.y) * 0.5;
      expect(barY, lessThan(-0.70),
          reason: 'Deadlift bar at bottom of rep should descend near shin/floor height, got $barY');

      // 3. Leg curl: CALVES normal must stay smoothly continuous (no 180° flip when shin crosses vertical)
      Vec3? prevCalfNormalSum;
      for (var step = 0; step <= 20; step++) {
        final t = step / 40.0; // 0.0 -> 0.5 concentric curl from straight to 125°
        final f = ExerciseRig3D.buildFrame(ExerciseAnimationType.legCurl, t);
        var sum = Vec3.zero;
        for (final face in f.faces) {
          if (face.muscleGroup == 'CALVES') sum = sum + face.normal;
        }
        final avgN = sum.normalized();
        if (prevCalfNormalSum != null) {
          expect(avgN.dot(prevCalfNormalSum), greaterThan(0.75),
              reason: 'CALVES sector flipped abruptly at legCurl t=$t');
        }
        prevCalfNormalSum = avgN;
      }

      // 4. Tricep extension dumbbells must not snap 90° between lockout (t=0) and start of bend (t=0.05)
      final tri0 = ExerciseRig3D.buildFrame(ExerciseAnimationType.tricepExtension, 0.0);
      final tri1 = ExerciseRig3D.buildFrame(ExerciseAnimationType.tricepExtension, 0.05);
      final triSpanX0 = tri0.faces.where((f) => f.muscleGroup == null).expand((f) => f.vertices).map((v) => v.x).reduce(math.max);
      final triSpanX1 = tri1.faces.where((f) => f.muscleGroup == null).expand((f) => f.vertices).map((v) => v.x).reduce(math.max);
      expect((triSpanX1 - triSpanX0).abs(), lessThan(0.06),
          reason: 'Dumbbell orientation should stay continuous across tricep lockout');
    });
  });

  // =========================================================================
  // 4. AnatomyViewer3D Widget Tests
  // =========================================================================
  group('AnatomyViewer3D widget', () {
    testWidgets('supports drag orbit, presets, X-Ray, and 3D muscle tap callbacks', (tester) async {
      String? tappedMuscle;
      await tester.pumpWidget(_wrapTestApp(
        SizedBox(
          width: 360,
          child: AnatomyViewer3D(
            height: 360,
            muscleColors: const {
              'CHEST': AppTheme.accent,
              'LATS': AppTheme.primary,
            },
            onMuscleTap: (m) => tappedMuscle = m,
          ),
        ),
      ));
      await tester.pumpAndSettle();

      // Controls present
      expect(find.text('Frente'), findsOneWidget);
      expect(find.text('Espalda'), findsOneWidget);
      expect(find.text('360°'), findsOneWidget);
      expect(find.text('Rayos X'), findsOneWidget);

      // Tap right on the projected CHEST location at front view (yaw = 0)
      final viewerBox = tester.getRect(find.byType(AnatomyViewer3D));
      final frontCam = Camera3D(yaw: 0.0, pitch: 0.08, distance: 4.25);
      final chestLocal = frontCam.project(
        const Vec3(0.10, 0.425, 0.205),
        viewerBox.size,
      )!.screen;
      await tester.tapAt(viewerBox.topLeft + chestLocal);
      await tester.pump();
      expect(tappedMuscle, 'CHEST');

      // Switch to Espalda (back) preset and settle transition
      await tester.tap(find.text('Espalda'));
      await tester.pumpAndSettle();

      // Tap projected LATS location at back view (yaw = pi)
      tappedMuscle = null;
      final backCam = Camera3D(yaw: math.pi, pitch: 0.08, distance: 4.25);
      final latsLocal = backCam.project(
        const Vec3(0.158, 0.312, -0.174),
        viewerBox.size,
      )!.screen;
      await tester.tapAt(viewerBox.topLeft + latsLocal);
      await tester.pump();
      expect(tappedMuscle, 'LATS');

      // Drag orbit + toggle Rayos X + toggle 360° turntable & clean unmount
      await tester.drag(find.byType(AnatomyViewer3D), const Offset(80, -20));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.text('Rayos X'));
      await tester.pump();
      await tester.tap(find.text('360°'));
      await tester.pump(const Duration(milliseconds: 120));
      await tester.tap(find.text('360°'));
      await tester.pump();
      await tester.tap(find.text('Frente'));
      await tester.pumpAndSettle();

      // Restart 360° and tap Frente -> tapping Frente must pause autoRotate and settle cleanly!
      await tester.tap(find.text('360°'));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(find.text('Frente'));
      await tester.pumpAndSettle();

      // Restart 360° and unmount directly to guarantee zero Ticker leak
      await tester.tap(find.text('360°'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpWidget(_wrapTestApp(const SizedBox.shrink()));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('Recovery, Ranks, and Target factories + disableAnimations settle cleanly', (tester) async {
      // Recovery color thresholds
      expect(AnatomyViewer3D.recoveryColorFor(85), AppTheme.success);
      expect(AnatomyViewer3D.recoveryColorFor(70), AppTheme.accent);
      expect(AnatomyViewer3D.recoveryColorFor(48), AppTheme.warning);
      expect(AnatomyViewer3D.recoveryColorFor(25), AppTheme.error);

      // Ranks palette across Spanish + backend codes
      expect(AnatomyViewer3D.rankColorFor('Bronce'), isNot(AnatomyViewer3D.rankColorFor('Oro')));
      expect(AnatomyViewer3D.rankColorFor('Diamante'), isNot(AnatomyViewer3D.rankColorFor('Leyenda')));
      expect(AnatomyViewer3D.rankColorFor('Maestro'), isNot(AnatomyViewer3D.rankColorFor('Plata')));
      expect(AnatomyViewer3D.rankColorFor('PLATINUM_2'), AnatomyViewer3D.rankColorFor('Platino'));

      // Even with autoRotate: true, disableAnimations=true must settle immediately!
      await tester.pumpWidget(_wrapTestApp(
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnatomyViewer3D.recovery(
              const {'CHEST': 92, 'BACK': 68, 'QUADRICEPS': 45, 'BICEPS': 20},
              height: 180,
              autoRotate: true,
              compact: true,
            ),
            AnatomyViewer3D.ranks(
              const {'CHEST': 'Oro', 'LATS': 'Diamante', 'ABS': 'Leyenda'},
              height: 180,
              compact: true,
            ),
            AnatomyViewer3D.target(
              primaryMuscle: 'LATS',
              secondaryMuscles: const ['BICEPS', 'BACK'],
              height: 180,
              compact: true,
            ),
          ],
        ),
        disableAnimations: true,
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('zero overflow at narrow 360x640 phone and 1280x800 desktop viewports', (tester) async {
      for (final screenSize in const [Size(360, 640), Size(1280, 800)]) {
        tester.view.physicalSize = screenSize;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(16),
                child: AnatomyViewer3D.recovery(
                  const {'CHEST': 88, 'ABS': 64, 'QUADS': 48, 'GLUTES': 22},
                  selectedMuscle: 'CORE',
                  height: 340,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull,
            reason: 'Overflow or error at $screenSize');
      }
    });

    testWidgets('supports multi-pointer pinch zoom and mouse wheel zoom without spin inertia', (tester) async {
      await tester.pumpWidget(_wrapTestApp(
        const SizedBox(
          width: 360,
          child: AnatomyViewer3D(height: 340),
        ),
      ));
      await tester.pumpAndSettle();

      final box = tester.getRect(find.byType(AnatomyViewer3D));
      final center = box.center;

      // Mouse wheel scroll zoom in & out
      final testPointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(testPointer.hover(center));
      await tester.sendEventToBinding(testPointer.scroll(const Offset(0, -120)));
      await tester.pump();
      await tester.sendEventToBinding(testPointer.scroll(const Offset(0, 120)));
      await tester.pump();

      // Multi-finger pinch zoom (2 pointers moving apart, then released -> must settle immediately)
      final g1 = await tester.startGesture(center + const Offset(-30, 0), pointer: 10);
      final g2 = await tester.startGesture(center + const Offset(30, 0), pointer: 11);
      await tester.pump();
      await g1.moveBy(const Offset(-25, 0));
      await g2.moveBy(const Offset(25, 0));
      await tester.pump();
      await g1.up();
      await g2.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  // =========================================================================
  // 5. ExerciseDemo3D Widget Tests
  // =========================================================================
  group('ExerciseDemo3D widget', () {
    testWidgets('supports play/pause, speed cycle, camera presets, X-ray toggle, drag orbit & clean dispose', (tester) async {
      await tester.pumpWidget(_wrapTestApp(
        const SizedBox(
          width: 360,
          child: ExerciseDemo3D(
            exerciseName: 'Press Banca',
            height: 320,
            autoPlay: true,
          ),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 100));

      // Playing initially -> pause icon visible, speed 1× visible, target muscle Pecho visible
      expect(find.byIcon(Icons.pause_rounded), findsOneWidget);
      expect(find.text('1×'), findsOneWidget);
      expect(find.text('Pecho'), findsOneWidget);
      expect(find.text('3/4'), findsOneWidget);
      expect(find.text('Perfil'), findsOneWidget);
      expect(find.text('Frente'), findsOneWidget);
      expect(find.text('Rayos X'), findsOneWidget);

      // Toggle Pause -> Play icon
      await tester.tap(find.byIcon(Icons.pause_rounded));
      await tester.pump();
      expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);

      // Cycle speed: 1× -> 1.5× -> 0.5× -> 1×
      await tester.tap(find.text('1×'));
      await tester.pump();
      expect(find.text('1.5×'), findsOneWidget);

      await tester.tap(find.text('1.5×'));
      await tester.pump();
      expect(find.text('0.5×'), findsOneWidget);

      await tester.tap(find.text('0.5×'));
      await tester.pump();
      expect(find.text('1×'), findsOneWidget);

      // Resume playback, test camera presets, X-Ray, and drag orbit
      await tester.tap(find.byIcon(Icons.play_arrow_rounded));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(find.text('Perfil'));
      await tester.pump();
      await tester.tap(find.text('Frente'));
      await tester.pump();
      await tester.tap(find.text('Rayos X'));
      await tester.pump();
      await tester.drag(find.byType(ExerciseDemo3D), const Offset(-70, 25));
      await tester.pump(const Duration(milliseconds: 80));

      // Unmount while playing -> must dispose AnimationController cleanly with zero leaks!
      await tester.pumpWidget(_wrapTestApp(const SizedBox.shrink()));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('zero overflow at narrow 360x640 phone and 1280x800 desktop viewports', (tester) async {
      for (final screenSize in const [Size(360, 640), Size(1280, 800)]) {
        tester.view.physicalSize = screenSize;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: const Scaffold(
              body: Padding(
                padding: EdgeInsets.all(16),
                child: ExerciseDemo3D(
                  exerciseName: 'Peso Muerto Convencional',
                  height: 300,
                  autoPlay: false,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull,
            reason: 'Overflow or error in ExerciseDemo3D at $screenSize');
      }
    });

    testWidgets('respects disableAnimations, matches initialYaw preset, and handles wheel/pinch zoom', (tester) async {
      await tester.pumpWidget(_wrapTestApp(
        const SizedBox(
          width: 360,
          child: ExerciseDemo3D(
            exerciseName: 'Dominadas',
            height: 300,
            autoPlay: true,
            initialYaw: 0.0,
          ),
        ),
        disableAnimations: true,
      ));
      // Even with autoPlay: true, disableAnimations: true must settle immediately!
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
      expect(find.text('Dorsales'), findsOneWidget);

      final center = tester.getCenter(find.byType(ExerciseDemo3D));
      final mouse = TestPointer(2, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(mouse.hover(center));
      await tester.sendEventToBinding(mouse.scroll(const Offset(0, -100)));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });
}
