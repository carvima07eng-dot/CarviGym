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

      expect(MuscleMeshBuilder.baseFaceCount, inInclusiveRange(450, 780));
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

      // Structural occlusion: tapping front obsidian pelvis or shin at yaw=0 must hit obsidian (null),
      // NOT pierce through to posterior GLUTES/CALVES and NOT be swallowed by lower ABS!
      final frontPelvisScreen = frontCam.project(const Vec3(0.05, -0.11, 0.077), viewport)!.screen;
      final frontShinScreen = frontCam.project(const Vec3(0.125, -0.75, 0.045), viewport)!.screen;
      expect(
        renderer.hitTestScene(point: frontPelvisScreen, faces: faces, camera: frontCam, viewport: viewport),
        isNull,
        reason: 'Tapping front obsidian pelvis must hit obsidian (null), not GLUTES or ABS',
      );
      expect(
        renderer.hitTestScene(point: frontShinScreen, faces: faces, camera: frontCam, viewport: viewport),
        isNull,
        reason: 'Tapping front obsidian shin must hit obsidian (null), not CALVES',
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

      // Glutes on bench press must rest on/above bench top (ExerciseRig3D.benchTopY), not poke through bottom!
      var minGluteY = double.infinity;
      for (final f in bpFrame.faces) {
        if (f.muscleGroup == 'GLUTES') {
          for (final v in f.vertices) {
            if (v.y < minGluteY) minGluteY = v.y;
          }
        }
      }
      expect(minGluteY, greaterThanOrEqualTo(ExerciseRig3D.benchTopY - 0.015),
          reason:
              'Athlete glutes should rest on top of bench pad (${ExerciseRig3D.benchTopY}), not sink through it');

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

    testWidgets('dynamic exercise switch on shared Key re-frames cleanly and settles under pumpAndSettle',
        (tester) async {
      const sharedKey = ValueKey('dynamic_demo_3d');
      for (final disableAnims in const [false, true]) {
        for (final name in const ['Flexiones', 'Press Banca', 'Dominadas', 'Sentadilla']) {
          await tester.pumpWidget(_wrapTestApp(
            SizedBox(
              width: 360,
              child: ExerciseDemo3D(
                key: sharedKey,
                exerciseName: name,
                height: 300,
                autoPlay: false,
              ),
            ),
            disableAnimations: disableAnims,
          ));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull,
              reason: 'Failed switching to "$name" (disableAnimations=$disableAnims)');
        }
        // Also verify compact FormScanner PiP viewport (220x234) and extreme narrow 180px @ 1.25x render with zero overflow.
        await tester.pumpWidget(_wrapTestApp(
          const SizedBox(
            width: 220,
            child: ExerciseDemo3D(
              key: sharedKey,
              exerciseName: 'Press Militar',
              height: 234,
              autoPlay: false,
              showControls: false,
            ),
          ),
          disableAnimations: disableAnims,
        ));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: MediaQuery(
              data: MediaQueryData(
                size: const Size(360, 640),
                textScaler: const TextScaler.linear(1.25),
                disableAnimations: disableAnims,
              ),
              child: const Scaffold(
                body: Center(
                  child: SizedBox(
                    width: 180,
                    child: ExerciseDemo3D(
                      key: sharedKey,
                      exerciseName: 'Sentadilla',
                      height: 234,
                      autoPlay: false,
                      showControls: false,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      // Multi-finger pinch zoom followed by staggered single-finger lift must settle cleanly with zero error.
      await tester.pumpWidget(_wrapTestApp(
        const SizedBox(
          width: 360,
          child: ExerciseDemo3D(
            exerciseName: 'Press Banca',
            height: 300,
            autoPlay: false,
          ),
        ),
      ));
      await tester.pumpAndSettle();
      final center = tester.getCenter(find.byType(ExerciseDemo3D));
      final p1 = await tester.startGesture(center + const Offset(-30, 0), pointer: 20);
      final p2 = await tester.startGesture(center + const Offset(30, 0), pointer: 21);
      await tester.pump();
      await p1.moveBy(const Offset(-20, 0));
      await p2.moveBy(const Offset(20, 0));
      await tester.pump();
      await p2.up();
      await p1.moveBy(const Offset(15, 0)); // staggered lift should not whip orbit
      await p1.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  // =========================================================================
  // 6. Wave 6A Flagship 3D Engine Invariants (PBR, 2-Bone IK, Contact, Arcs, Perf)
  // =========================================================================
  group('Wave 6A flagship 3D engine invariants', () {
    test('zero bone-stretch invariant (< 1.5%) across ALL 15 exercises at rep = 0.0, 0.5, 1.0', () {
      var maxStretchPct = 0.0;
      const sampleTs = [0.0, 0.20, 0.22, 0.45, 0.48, 0.72, 0.96];

      void checkBone(String label, double actual, double expected) {
        final stretchPct = ((actual - expected).abs() / expected) * 100.0;
        if (stretchPct > maxStretchPct) maxStretchPct = stretchPct;
        expect(
          stretchPct,
          lessThan(1.5),
          reason: '$label stretched ${stretchPct.toStringAsFixed(2)}% '
              '(actual=${actual.toStringAsFixed(4)}, expected=$expected)',
        );
      }

      for (final type in ExerciseAnimationType.values) {
        for (final t in sampleTs) {
          final pose = ExerciseRig3D.buildFrame(type, t).pose;
          checkBone(
            '${type.name} t=$t L-upperArm',
            pose.leftShoulder.distanceTo(pose.leftElbow),
            ExerciseRig3D.upperArmLength,
          );
          checkBone(
            '${type.name} t=$t R-upperArm',
            pose.rightShoulder.distanceTo(pose.rightElbow),
            ExerciseRig3D.upperArmLength,
          );
          checkBone(
            '${type.name} t=$t L-forearm',
            pose.leftElbow.distanceTo(pose.leftHand),
            ExerciseRig3D.forearmLength,
          );
          checkBone(
            '${type.name} t=$t R-forearm',
            pose.rightElbow.distanceTo(pose.rightHand),
            ExerciseRig3D.forearmLength,
          );
          checkBone(
            '${type.name} t=$t L-thigh',
            pose.leftHip.distanceTo(pose.leftKnee),
            ExerciseRig3D.thighLength,
          );
          checkBone(
            '${type.name} t=$t R-thigh',
            pose.rightHip.distanceTo(pose.rightKnee),
            ExerciseRig3D.thighLength,
          );
          checkBone(
            '${type.name} t=$t L-shin',
            pose.leftKnee.distanceTo(pose.leftAnkle),
            ExerciseRig3D.shinLength,
          );
          checkBone(
            '${type.name} t=$t R-shin',
            pose.rightKnee.distanceTo(pose.rightAnkle),
            ExerciseRig3D.shinLength,
          );
        }
      }

      // Rear foot on lunge & plantarflexion foot on calfRaise maintain exact 0.145 radius.
      for (final t in sampleTs) {
        final lungePose = ExerciseRig3D.buildFrame(ExerciseAnimationType.lunge, t).pose;
        checkBone(
          'lunge t=$t R-foot',
          lungePose.rightAnkle.distanceTo(lungePose.rightToe),
          0.145,
        );
        final calfPose = ExerciseRig3D.buildFrame(ExerciseAnimationType.calfRaise, t).pose;
        checkBone(
          'calfRaise t=$t L-foot',
          calfPose.leftAnkle.distanceTo(calfPose.leftToe),
          0.145,
        );
      }

      expect(maxStretchPct, lessThan(1.5));
    });

    test('exact contact & zero floor/body clipping across benchPress, deadlift, pushUp, bicepCurl, pullUp, lateralRaise', () {
      // 1. Bench Press: upper back & glutes sit flush on ExerciseRig3D.benchTopY (-0.48).
      final bp = ExerciseRig3D.buildFrame(ExerciseAnimationType.benchPress, 0.48);
      final backBot = bp.pose.chestCenter.y - 0.132;
      expect(backBot, closeTo(ExerciseRig3D.benchTopY, 0.008));
      var minGluteY = double.infinity;
      for (final f in bp.faces) {
        if (f.muscleGroup == 'GLUTES') {
          for (final v in f.vertices) {
            if (v.y < minGluteY) minGluteY = v.y;
          }
        }
      }
      expect(minGluteY, greaterThanOrEqualTo(ExerciseRig3D.benchTopY - 0.015));
      expect(minGluteY, lessThanOrEqualTo(ExerciseRig3D.benchTopY + 0.030));

      // 2. Deadlift at bottom (rep = 1.0, t = 0.48): 20kg bumper rim (r=0.172) rests flush on floorY (-1.00).
      final dl = ExerciseRig3D.buildFrame(ExerciseAnimationType.deadlift, 0.48);
      final dlBarY = (dl.pose.leftHand.y + dl.pose.rightHand.y) * 0.5;
      expect(dlBarY - 0.172, closeTo(ExerciseRig3D.floorY, 0.006));

      // 3. Push-Up: chest clears floor across full ROM and hands stay 100% locked (zero slide).
      final puTop = ExerciseRig3D.buildFrame(ExerciseAnimationType.pushUp, 0.0);
      final puBot = ExerciseRig3D.buildFrame(ExerciseAnimationType.pushUp, 0.48);
      expect(puTop.pose.leftHand.distanceTo(puBot.pose.leftHand), lessThan(1e-4),
          reason: 'Push-up hands must stay locked on floor without sliding');
      expect(puBot.pose.chestCenter.y - 0.132, greaterThan(ExerciseRig3D.floorY),
          reason: 'Push-up chest must clear floor at bottom of rep');

      // 4. Bicep Curl: inner hex dumbbell bells (hand.x - 0.150) clear lateral thigh (0.115 + 0.096 = 0.211).
      for (final t in const [0.0, 0.20, 0.45]) {
        final curl = ExerciseRig3D.buildFrame(ExerciseAnimationType.bicepCurl, t);
        final innerBellX = curl.pose.leftHand.x - 0.150;
        const outerThighX = 0.115 + 0.096;
        expect(innerBellX, greaterThan(outerThighX),
            reason: 'Bicep curl dumbbell inner bell clipped thigh at t=$t');
      }

      // 5. Pull-Up: head clears overhead bar (y=1.04, z=0) by >= 0.134 & feet clear floorY (-1.00) across full ROM.
      for (var step = 0; step <= 20; step++) {
        final pu = ExerciseRig3D.buildFrame(ExerciseAnimationType.pullUp, step / 40.0);
        final dy = pu.pose.head.y - 1.04;
        final dz = pu.pose.head.z;
        final yzDist = math.sqrt(dy * dy + dz * dz);
        expect(yzDist, greaterThanOrEqualTo(0.134),
            reason: 'Pull-up head clipped overhead bar at step=$step (dist=$yzDist)');
        expect(pu.pose.leftToe.y - 0.036, greaterThan(ExerciseRig3D.floorY + 0.05),
            reason: 'Pull-up feet dipped into floor at step=$step');
      }

      // 6. Overhead Press: bar clears face across full ROM (rep = 0..1) without chin/forehead collision.
      for (var step = 0; step <= 20; step++) {
        final ohp = ExerciseRig3D.buildFrame(ExerciseAnimationType.overheadPress, step / 40.0);
        final bar = ohp.pose.leftHand.lerp(ohp.pose.rightHand, 0.5);
        final dy = bar.y - ohp.pose.head.y;
        final dz = bar.z - ohp.pose.head.z;
        final yzDist = math.sqrt(dy * dy + dz * dz);
        expect(yzDist, greaterThanOrEqualTo(0.112),
            reason: 'Overhead press bar clipped head at step=$step (dist=$yzDist)');
      }

      // 7. Lunge: rear knee hovers cleanly above floorY at peak depth (t=0.48).
      final lungeBot = ExerciseRig3D.buildFrame(ExerciseAnimationType.lunge, 0.48);
      expect(lungeBot.pose.rightKnee.y - 0.062, greaterThan(ExerciseRig3D.floorY),
          reason: 'Lunge rear knee clipped floor at peak depth');

      // 8. Leg Extension & Leg Curl seat/bench alignment.
      final legExtStart = ExerciseRig3D.buildFrame(ExerciseAnimationType.legExtension, 0.0);
      expect(legExtStart.pose.leftKnee.z, greaterThan(0.36),
          reason: 'Leg extension knees must sit cleanly forward of seat edge (+0.34)');
      final legCurlStart = ExerciseRig3D.buildFrame(ExerciseAnimationType.legCurl, 0.0);
      expect(legCurlStart.pose.leftKnee.z, closeTo(-0.58, 0.02),
          reason: 'Leg curl knees should align with bench -Z edge (-0.58)');

      // 9. Lateral Raise: BICEPS sector normal stays continuous across rep = 0..1 (no UV snap at 0.62).
      Vec3? prevBiNormal;
      for (var step = 0; step <= 20; step++) {
        final lr = ExerciseRig3D.buildFrame(ExerciseAnimationType.lateralRaise, step / 40.0);
        var sum = Vec3.zero;
        for (final face in lr.faces) {
          if (face.muscleGroup == 'BICEPS') sum = sum + face.normal;
        }
        final avgN = sum.normalized();
        if (prevBiNormal != null) {
          expect(avgN.dot(prevBiNormal), greaterThan(0.85),
              reason: 'Lateral raise BICEPS frame snapped at step=$step');
        }
        prevBiNormal = avgN;
      }
    });

    test('all 15 exercises produce 16 finite 3D trajectory path samples with non-zero ROM travel', () {
      for (final type in ExerciseAnimationType.values) {
        final path = ExerciseRig3D.trajectoryPath(type);
        expect(path.length, 16, reason: '${type.name} must produce 16 trajectory samples');
        for (final pt in path) {
          expect(pt.isFinite, isTrue, reason: '${type.name} has non-finite trajectory sample');
        }
        var totalArcLen = 0.0;
        for (var i = 1; i < path.length; i++) {
          totalArcLen += path[i - 1].distanceTo(path[i]);
        }
        expect(totalArcLen, greaterThan(0.08),
            reason: '${type.name} trajectory has insufficient ROM travel ($totalArcLen)');
      }
    });

    test('Studio PBR shading preserves crevice AO, chrome reflections, and highlight rolloff gradient', () {
      const verts = [
        Vec3(-0.2, -0.2, 0.2),
        Vec3(0.2, -0.2, 0.2),
        Vec3(0.2, 0.2, 0.2),
        Vec3(-0.2, 0.2, 0.2),
      ];
      final openFace = MeshFace3D(vertices: verts, baseColor: const Color(0xFF445577), ao: 1.0);
      final creviceFace = MeshFace3D(vertices: verts, baseColor: const Color(0xFF445577), ao: 0.55);
      final openCol = ShadingRig3D.studio.shadeFace(
        face: openFace,
        worldNormal: Vec3.unitZ,
        viewDir: Vec3.unitZ,
        worldKeyDir: const Vec3(0.46, 0.64, 0.61),
        worldFillDir: const Vec3(-0.76, 0.16, 0.63),
      );
      final creviceCol = ShadingRig3D.studio.shadeFace(
        face: creviceFace,
        worldNormal: Vec3.unitZ,
        viewDir: Vec3.unitZ,
        worldKeyDir: const Vec3(0.46, 0.64, 0.61),
        worldFillDir: const Vec3(-0.76, 0.16, 0.63),
      );
      expect(creviceCol.b, lessThan(openCol.b), reason: 'Baked crevice AO should darken recesses');

      // Bright selected cyan muscle retains 3D gradient between shadow and lit crest (no flat clipping).
      final selectedCyan = MeshFace3D(
        vertices: verts,
        baseColor: AppTheme.accent,
        emissiveColor: AppTheme.accent,
        emissiveIntensity: 0.90,
        metallic: 0.26,
        roughness: 0.24,
      );
      final shadowAngle = ShadingRig3D.studio.shadeFace(
        face: selectedCyan,
        worldNormal: const Vec3(-0.5, -0.3, 0.8),
        viewDir: Vec3.unitZ,
        worldKeyDir: const Vec3(0.46, 0.64, 0.61),
        worldFillDir: const Vec3(-0.76, 0.16, 0.63),
      );
      final litCrest = ShadingRig3D.studio.shadeFace(
        face: selectedCyan,
        worldNormal: const Vec3(0.25, 0.35, 0.90).normalized(),
        viewDir: Vec3.unitZ,
        worldKeyDir: const Vec3(0.46, 0.64, 0.61),
        worldFillDir: const Vec3(-0.76, 0.16, 0.63),
      );
      expect(shadowAngle.g, lessThan(litCrest.g - 0.08),
          reason: 'Selected cyan muscle must retain sculpted 3D gradient instead of clipping flat');
    });

    test('60-frame offscreen rasterization budget holds for 7-tier Ranks + X-Ray AND ExerciseDemo3D + trajectory guide', () {
      const renderer = Renderer3D();
      const viewport = Size(340, 380);

      // 1. Worst-case 7-tier Ranks heatmap on upgraded ~688-face anatomy mesh (solid + 3-path X-Ray).
      final worstCaseRanksColors = <String, Color>{
        'CHEST': AnatomyViewer3D.rankColorFor('Leyenda'),
        'BACK': AnatomyViewer3D.rankColorFor('Maestro'),
        'LATS': AnatomyViewer3D.rankColorFor('Diamante'),
        'QUADS': AnatomyViewer3D.rankColorFor('Platino'),
        'SHOULDERS': AnatomyViewer3D.rankColorFor('Oro'),
        'BICEPS': AnatomyViewer3D.rankColorFor('Plata'),
        'CALVES': AnatomyViewer3D.rankColorFor('Bronce'),
        'ABS': AnatomyViewer3D.rankColorFor('Diamante'),
        'GLUTES': AnatomyViewer3D.rankColorFor('Maestro'),
        'HAMSTRINGS': AnatomyViewer3D.rankColorFor('Oro'),
      };
      final worstCaseRanksInten = <String, double>{
        'CHEST': AnatomyViewer3D.rankIntensityFor('Leyenda'),
        'BACK': AnatomyViewer3D.rankIntensityFor('Maestro'),
        'LATS': AnatomyViewer3D.rankIntensityFor('Diamante'),
        'QUADS': AnatomyViewer3D.rankIntensityFor('Platino'),
        'SHOULDERS': AnatomyViewer3D.rankIntensityFor('Oro'),
        'BICEPS': AnatomyViewer3D.rankIntensityFor('Plata'),
        'CALVES': AnatomyViewer3D.rankIntensityFor('Bronce'),
        'ABS': AnatomyViewer3D.rankIntensityFor('Diamante'),
        'GLUTES': AnatomyViewer3D.rankIntensityFor('Maestro'),
        'HAMSTRINGS': AnatomyViewer3D.rankIntensityFor('Oro'),
      };
      final anatomyFaces = MuscleMeshBuilder.build(
        muscleColors: worstCaseRanksColors,
        muscleIntensity: worstCaseRanksInten,
        selectedMuscle: 'CHEST',
      );

      final swAnatomy = Stopwatch()..start();
      for (var f = 0; f < 60; f++) {
        final xray = f >= 30;
        final cam = Camera3D(yaw: (f / 60) * math.pi * 2, pitch: 0.10, distance: 4.25);
        final rec = ui.PictureRecorder();
        final c = Canvas(rec);
        renderer.paintHoloPedestal(
          c,
          viewport,
          cam,
          shadowAnchors: const [Vec3(0.132, -1.04, 0.036), Vec3(-0.132, -1.04, 0.036)],
        );
        final sorted = renderer.prepareFaces(
          faces: anatomyFaces,
          camera: cam,
          viewport: viewport,
          xrayMode: xray,
        );
        renderer.paintFaces(c, viewport, sorted, xrayMode: xray);
        rec.endRecording().dispose();
      }
      swAnatomy.stop();
      expect(swAnatomy.elapsedMilliseconds, lessThan(2200),
          reason: '60 frames of 7-tier Ranks + X-Ray anatomy took ${swAnatomy.elapsedMilliseconds}ms');

      // 2. 60 frames of ExerciseDemo3D benchPress + trajectory guide + dynamic contact shadows.
      final trajPath = ExerciseRig3D.trajectoryPath(ExerciseAnimationType.benchPress);
      final swDemo = Stopwatch()..start();
      for (var f = 0; f < 60; f++) {
        final t = f / 60.0;
        final frame = ExerciseRig3D.buildFrame(ExerciseAnimationType.benchPress, t);
        final cam = Camera3D(
          yaw: 0.85 + 0.01 * f,
          pitch: 0.18,
          distance: 4.05,
          target: const Vec3(0, -0.44, 0),
        );
        final rec = ui.PictureRecorder();
        final c = Canvas(rec);
        renderer.paintHoloPedestal(
          c,
          viewport,
          cam,
          floorY: ExerciseRig3D.floorY,
          pulse: frame.contraction,
          shadowAnchors: ExerciseRig3D.shadowAnchors(frame.pose, ExerciseAnimationType.benchPress),
        );
        final sorted = renderer.prepareFaces(faces: frame.faces, camera: cam, viewport: viewport);
        renderer.paintFaces(c, viewport, sorted);
        Renderer3D.paintTrajectoryGuide(
          c,
          viewport,
          cam,
          pathPoints: trajPath,
          repProgress: frame.repProgress,
          isConcentric: frame.phase == ExercisePhase.concentric,
          forwardOnConcentric: ExerciseRig3D.startsConcentric(ExerciseAnimationType.benchPress),
          isPaused: frame.phase == ExercisePhase.pause,
          phaseColor: AppTheme.accent,
        );
        rec.endRecording().dispose();
      }
      swDemo.stop();
      expect(swDemo.elapsedMilliseconds, lessThan(2500),
          reason: '60 frames of benchPress + trajectory guide took ${swDemo.elapsedMilliseconds}ms');
    });

    test('cyber-visor stays visible in front of cranium across all pitch angles (-0.55..+0.55)', () {
      const renderer = Renderer3D();
      const viewport = Size(360, 420);
      final faces = MuscleMeshBuilder.build(accentColor: AppTheme.accent);
      final visorFaces = faces.where((f) => f.muscleGroup == null && f.castHalo && f.emissiveIntensity > 0.5).toList();
      expect(visorFaces.length, 4, reason: 'Expected 4-quad wrap-around cyber-visor');

      for (final pitch in const [-0.55, 0.08, 0.35, 0.55]) {
        for (final yaw in const [0.0, 0.40, -0.40]) {
          final cam = Camera3D(yaw: yaw, pitch: pitch, distance: 4.25);
          final sorted = renderer.prepareFaces(faces: faces, camera: cam, viewport: viewport);
          // Front-most face at the projected center of the front-facing visor quad must be the visor itself!
          final frontVisor = visorFaces.firstWhere((vf) => vf.centroid.x > 0 && vf.centroid.z > 0.06);
          final pt = cam.project(frontVisor.centroid, viewport)!.screen;
          ProjectedFace3D? topHit;
          for (var i = sorted.length - 1; i >= 0; i--) {
            final poly = HitPolygon3D(
              muscleGroup: sorted[i].face.muscleGroup,
              points: sorted[i].screenPoints,
              depth: sorted[i].depth,
            );
            if (poly.contains(pt)) {
              topHit = sorted[i];
              break;
            }
          }
          expect(topHit, isNotNull);
          expect(
            topHit!.face.castHalo && topHit.face.emissiveIntensity > 0.5,
            isTrue,
            reason: 'Cranium swallowed cyber-visor at yaw=$yaw, pitch=$pitch',
          );
        }
      }
    });

    test('batched muscle striations do NOT bleed over closer occluding geometry (pixel check)', () async {
      const renderer = Renderer3D();
      const viewport = Size(160, 160);
      final cam = Camera3D(yaw: 0.0, pitch: 0.0, distance: 3.5, target: Vec3.zero);

      // Active glowing cyan muscle quad at z = 0.0, covered centrally by a dark obsidian quad at z = 0.35.
      final backActiveMuscle = MeshFace3D(
        vertices: const [
          Vec3(-0.6, -0.6, 0.0),
          Vec3(0.6, -0.6, 0.0),
          Vec3(0.6, 0.6, 0.0),
          Vec3(-0.6, 0.6, 0.0),
        ],
        baseColor: AppTheme.accent,
        emissiveColor: AppTheme.accent,
        emissiveIntensity: 0.90,
        muscleGroup: 'CHEST',
      );
      final frontDarkOccluder = MeshFace3D(
        vertices: const [
          Vec3(-0.45, -0.45, 0.35),
          Vec3(0.45, -0.45, 0.35),
          Vec3(0.45, 0.45, 0.35),
          Vec3(-0.45, 0.45, 0.35),
        ],
        baseColor: const Color(0xFF0A0C14),
        metallic: 0.0,
        roughness: 0.95,
      );

      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec);
      final sorted = renderer.prepareFaces(
        faces: [backActiveMuscle, frontDarkOccluder],
        camera: cam,
        viewport: viewport,
      );
      renderer.paintFaces(canvas, viewport, sorted);
      final pic = rec.endRecording();
      final img = await pic.toImage(160, 160);
      final bytes = (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();
      img.dispose();
      pic.dispose();

      // Sample interior of the dark occluder (center 50x50px): no bright cyan striation pixels may bleed!
      var maxGreenInOccluder = 0;
      for (var y = 55; y < 105; y++) {
        for (var x = 55; x < 105; x++) {
          final idx = (y * 160 + x) * 4;
          final g = bytes[idx + 1];
          if (g > maxGreenInOccluder) maxGreenInOccluder = g;
        }
      }
      expect(
        maxGreenInOccluder,
        lessThan(65),
        reason: 'Striations from occluded rear muscle bled bright cyan (g=$maxGreenInOccluder) onto dark occluder',
      );
    });

    test('Studio PBR metallic chrome horizon band & upward pedestal bounce behave accurately', () {
      const chromeVerts = [
        Vec3(-0.1, -0.1, 0.0),
        Vec3(0.1, -0.1, 0.0),
        Vec3(0.1, 0.1, 0.0),
        Vec3(-0.1, 0.1, 0.0),
      ];
      final chromeFace = MeshFace3D(
        vertices: chromeVerts,
        baseColor: const Color(0xFFD2DCED),
        metallic: 0.92,
        roughness: 0.12,
      );
      // Horizon reflection band peaks around R.y ≈ +0.20 vs reflecting dark floor R.y ≈ -0.80.
      final skyFacingChrome = ShadingRig3D.studio.shadeFace(
        face: chromeFace,
        worldNormal: const Vec3(0.0, 0.12, 0.99).normalized(),
        viewDir: Vec3.unitZ,
        worldKeyDir: const Vec3(0.0, 0.0, -1.0), // isolate env reflection from key specular
        worldFillDir: const Vec3(0.0, 0.0, -1.0),
      );
      final floorFacingChrome = ShadingRig3D.studio.shadeFace(
        face: chromeFace,
        worldNormal: const Vec3(0.0, -0.45, 0.89).normalized(),
        viewDir: Vec3.unitZ,
        worldKeyDir: const Vec3(0.0, 0.0, -1.0),
        worldFillDir: const Vec3(0.0, 0.0, -1.0),
      );
      expect(skyFacingChrome.b, greaterThan(floorFacingChrome.b + 0.10),
          reason: 'Metallic chrome horizon band should gleam brighter toward studio sky than floor');

      // Upward holo-pedestal bounce illuminates downward-facing boots near floorY more than high faces.
      final lowBootFace = MeshFace3D(
        vertices: const [
          Vec3(-0.1, -1.0, 0.0),
          Vec3(0.1, -1.0, 0.0),
          Vec3(0.1, -1.0, 0.1),
          Vec3(-0.1, -1.0, 0.1),
        ],
        baseColor: const Color(0xFF1A1E30),
        metallic: 0.2,
        roughness: 0.7,
      );
      final highFace = MeshFace3D(
        vertices: const [
          Vec3(-0.1, 0.5, 0.0),
          Vec3(0.1, 0.5, 0.0),
          Vec3(0.1, 0.5, 0.1),
          Vec3(-0.1, 0.5, 0.1),
        ],
        baseColor: const Color(0xFF1A1E30),
        metallic: 0.2,
        roughness: 0.7,
      );
      final bootLit = ShadingRig3D.studio.shadeFace(
        face: lowBootFace,
        worldNormal: -Vec3.unitY,
        viewDir: Vec3.unitZ,
        worldKeyDir: Vec3.unitY,
        worldFillDir: Vec3.unitY,
      );
      final highLit = ShadingRig3D.studio.shadeFace(
        face: highFace,
        worldNormal: -Vec3.unitY,
        viewDir: Vec3.unitZ,
        worldKeyDir: Vec3.unitY,
        worldFillDir: Vec3.unitY,
      );
      expect(bootLit.g, greaterThan(highLit.g + 0.06),
          reason: 'Pedestal upward cyan bounce should softly light downward-facing boot soles/calves');

      // Selected low-tier muscle carries isSelected=true so blur-cap prioritization never evicts it.
      final rankedFaces = MuscleMeshBuilder.build(
        muscleColors: {
          'CHEST': AnatomyViewer3D.rankColorFor('Leyenda'),
          'BACK': AnatomyViewer3D.rankColorFor('Maestro'),
          'CALVES': AnatomyViewer3D.rankColorFor('Bronce'),
        },
        muscleIntensity: {
          'CHEST': AnatomyViewer3D.rankIntensityFor('Leyenda'),
          'BACK': AnatomyViewer3D.rankIntensityFor('Maestro'),
          'CALVES': AnatomyViewer3D.rankIntensityFor('Bronce'),
        },
        selectedMuscle: 'CALVES',
      );
      expect(
        rankedFaces.where((f) => f.muscleGroup == 'CALVES').every((f) => f.isSelected),
        isTrue,
      );
    });

    test('zero shoe floor clipping across all 15 exercises, continuous legCurl/legExtension rollers & clear benchPress thighs', () {
      // 1. No vertex of ANY exercise frame may plunge below floorY (-1.00) by more than 4mm!
      for (final type in ExerciseAnimationType.values) {
        for (final t in const [0.0, 0.20, 0.48, 0.75]) {
          final frame = ExerciseRig3D.buildFrame(type, t);
          var minY = double.infinity;
          for (final f in frame.faces) {
            for (final v in f.vertices) {
              if (v.y < minY) minY = v.y;
            }
          }
          expect(
            minY,
            greaterThanOrEqualTo(ExerciseRig3D.floorY - 0.004),
            reason: '${type.name} at t=$t clipped floorY (${ExerciseRig3D.floorY}): minY=$minY',
          );
        }
      }

      // 2. Push-up toes point forward (+Z relative to ankle), not backwards!
      final pushUp = ExerciseRig3D.buildFrame(ExerciseAnimationType.pushUp, 0.0);
      expect(pushUp.pose.leftToe.z, greaterThan(pushUp.pose.leftAnkle.z),
          reason: 'Push-up toes must point forward (+Z) under balls of feet');

      // 3. Bench press thighs straddle cleanly outside/above bench pad (no thigh-bench penetration).
      final bp = ExerciseRig3D.buildFrame(ExerciseAnimationType.benchPress, 0.48);
      final midThighL = bp.pose.leftHip.lerp(bp.pose.leftKnee, 0.5);
      expect(midThighL.x > 0.175 || midThighL.y - 0.08 > ExerciseRig3D.benchTopY, isTrue,
          reason: 'Bench press mid-thigh clipped into bench pad: $midThighL');

      // 4. Leg Curl animated foam roller stays continuously behind the Achilles across full curl (no 180° flip at rep > 0.71!).
      Vec3? prevRollerPos;
      for (var step = 0; step <= 20; step++) {
        final f = ExerciseRig3D.buildFrame(ExerciseAnimationType.legCurl, step / 40.0);
        // Find glowing neon roller end-caps (emissiveIntensity == 0.62, muscleGroup == null).
        final rollerCaps = f.faces
            .where((face) => face.muscleGroup == null && (face.emissiveIntensity - 0.62).abs() < 0.01)
            .toList();
        expect(rollerCaps, isNotEmpty);
        var center = Vec3.zero;
        for (final c in rollerCaps) {
          center = center + c.centroid;
        }
        center = center / rollerCaps.length.toDouble();
        if (prevRollerPos != null) {
          expect(
            center.distanceTo(prevRollerPos),
            lessThan(0.09),
            reason: 'Leg curl roller jumped/flipped abruptly at step=$step '
                '(dist=${center.distanceTo(prevRollerPos).toStringAsFixed(3)})',
          );
        }
        // Coaxial knee-to-roller lever radius must remain constant across the entire curl sweep.
        final kneeMid = f.pose.leftKnee.lerp(f.pose.rightKnee, 0.5);
        final rollerProjYZ = Vec3(0, center.y, center.z);
        final kneeProjYZ = Vec3(0, kneeMid.y, kneeMid.z);
        expect(rollerProjYZ.distanceTo(kneeProjYZ), closeTo(0.399, 0.015),
            reason: 'Leg curl lever arm stretched at step=$step');
        prevRollerPos = center;
      }

      // 5. Leg Extension foam roller stays continuously anterior to shins with constant coaxial lever length.
      Vec3? prevExtRoller;
      for (var step = 0; step <= 20; step++) {
        final f = ExerciseRig3D.buildFrame(ExerciseAnimationType.legExtension, step / 40.0);
        final rollerCaps = f.faces
            .where((face) => face.muscleGroup == null && (face.emissiveIntensity - 0.62).abs() < 0.01)
            .toList();
        expect(rollerCaps, isNotEmpty);
        var center = Vec3.zero;
        for (final c in rollerCaps) {
          center = center + c.centroid;
        }
        center = center / rollerCaps.length.toDouble();
        if (prevExtRoller != null) {
          expect(center.distanceTo(prevExtRoller), lessThan(0.09),
              reason: 'Leg extension roller jumped at step=$step');
        }
        final kneeMid = f.pose.leftKnee.lerp(f.pose.rightKnee, 0.5);
        final rollerProjYZ = Vec3(0, center.y, center.z);
        final kneeProjYZ = Vec3(0, kneeMid.y, kneeMid.z);
        expect(rollerProjYZ.distanceTo(kneeProjYZ), closeTo(0.390, 0.015),
            reason: 'Leg extension lever arm stretched at step=$step');
        prevExtRoller = center;
      }
    });
  });
}
