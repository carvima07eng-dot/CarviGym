import 'package:carvigym/features/form_coach/pose_analyzer.dart';
import 'package:carvigym/features/workout/exercise_swap_service.dart';
import 'package:carvigym/models/boss.dart';
import 'package:carvigym/models/exercise.dart';
import 'package:carvigym/models/recovery.dart';
import 'package:carvigym/models/stats.dart';
import 'package:carvigym/models/user.dart';
import 'package:carvigym/models/workout.dart';
import 'package:carvigym/models/workout_set.dart';
import 'package:carvigym/providers/workout_provider.dart';
import 'package:carvigym/screens/profile/athlete_card_screen.dart';
import 'package:carvigym/widgets/workout/plate_calculator_sheet.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('FormAnalyzer & SyntheticPoseGenerator', () {
    test('detects exercise profiles in Spanish and English', () {
      expect(FormProfile.detect('Sentadilla con barra'), FormProfile.squat);
      expect(FormProfile.detect('Peso muerto rumano'), FormProfile.deadlift);
      expect(FormProfile.detect('Press de banca plano'), FormProfile.press);
      expect(FormProfile.detect('Curl de bíceps con mancuernas'), FormProfile.curl);
      expect(FormProfile.detect('Fondos en paralelas'), FormProfile.pushupDip);
      expect(FormProfile.detect('Jalón al pecho'), FormProfile.pull);
      expect(FormProfile.detect('Ejercicio raro', muscleGroup: 'QUADRICEPS'), FormProfile.squat);
    });

    test('computes exact joint angles', () {
      const a = PosePoint(0.5, 0.2);
      const b = PosePoint(0.5, 0.5);
      const c = PosePoint(0.8, 0.5);
      expect(FormAnalyzer.angleDegrees(a, b, c), closeTo(90.0, 0.01));
    });

    test('counts verified squat reps and estimates VBT velocity & RIR', () {
      final analyzer = FormAnalyzer(profile: FormProfile.squat);
      late FormAnalysisSnapshot snap;
      for (double t = 0.0; t <= 8.5; t += 0.05) {
        final frame = SyntheticPoseGenerator.generate(
          profile: FormProfile.squat,
          elapsedSeconds: t,
          simulateFlaw: false,
        );
        snap = analyzer.processFrame(frame);
      }
      expect(snap.reps, greaterThanOrEqualTo(2));
      expect(snap.formScore, greaterThanOrEqualTo(85));
      expect(snap.verified, isTrue);
      expect(snap.avgVelocity, greaterThan(0.15));
      expect(snap.estimatedRir, isNotNull);
      expect(snap.barPath, isNotEmpty);

      final result = analyzer.buildResult();
      expect(result.verified, isTrue);
      expect(result.reps, snap.reps);
    });

    test('detects shallow depth and torso flaws when simulating poor technique', () {
      final analyzer = FormAnalyzer(profile: FormProfile.squat);
      late FormAnalysisSnapshot snap;
      for (double t = 0.0; t <= 8.5; t += 0.05) {
        final frame = SyntheticPoseGenerator.generate(
          profile: FormProfile.squat,
          elapsedSeconds: t,
          simulateFlaw: true,
        );
        snap = analyzer.processFrame(frame);
      }
      expect(snap.reps, greaterThanOrEqualTo(2));
      expect(snap.formScore, lessThan(85));
      expect(snap.verified, isFalse);
    });

    test('works cleanly across all 6 synthetic profiles', () {
      for (final profile in FormProfile.values) {
        final analyzer = FormAnalyzer(profile: profile);
        late FormAnalysisSnapshot snap;
        for (double t = 0.0; t <= 6.0; t += 0.05) {
          snap = analyzer.processFrame(
            SyntheticPoseGenerator.generate(profile: profile, elapsedSeconds: t),
          );
        }
        expect(snap.reps, greaterThanOrEqualTo(1), reason: 'profile ${profile.name} should count reps');
      }
    });
  });

  group('ExerciseSwapService ("Máquina Ocupada")', () {
    final catalog = [
      Exercise(id: 1, name: 'Press de banca con barra', muscleGroup: 'CHEST', category: 'COMPOUND'),
      Exercise(id: 2, name: 'Press de pecho con mancuernas', muscleGroup: 'CHEST', category: 'COMPOUND'),
      Exercise(id: 3, name: 'Cruce en polea', muscleGroup: 'CHEST', category: 'ISOLATION'),
      Exercise(id: 4, name: 'Fondos en paralelas', muscleGroup: 'CHEST', category: 'COMPOUND'),
      Exercise(id: 5, name: 'Sentadilla con barra', muscleGroup: 'QUADRICEPS', category: 'COMPOUND'),
    ];

    test('matches same muscle group and converts barbell load to dumbbell & bodyweight', () {
      final candidates = ExerciseSwapService.findCandidates(
        currentName: 'Press de banca con barra',
        currentMuscleGroup: 'CHEST',
        catalog: catalog,
        excludeIds: {1},
        currentWeight: 80.0,
      );
      expect(candidates.length, 3);
      expect(candidates.any((c) => c.exercise.id == 5), isFalse);

      final db = candidates.firstWhere((c) => c.exercise.id == 2);
      expect(db.equipment, EquipmentType.dumbbell);
      expect(db.suggestedWeight, 32.0); // 80 * 0.40 = 32 kg/mano

      final dips = candidates.firstWhere((c) => c.exercise.id == 4);
      expect(dips.equipment, EquipmentType.bodyweight);
      expect(dips.suggestedWeight, 0.0);
    });
  });

  group('PlateBreakdown calculator', () {
    test('calculates standard Olympic plates per side', () {
      final p100 = PlateBreakdown.calculate(100.0);
      expect(p100.platesPerSide, [25.0, 15.0]);
      expect(p100.achievedWeight, 100.0);
      expect(p100.remainder, 0.0);

      final p875 = PlateBreakdown.calculate(87.5);
      expect(p875.platesPerSide, [25.0, 5.0, 2.5, 1.25]);
      expect(p875.achievedWeight, 87.5);

      final empty = PlateBreakdown.calculate(20.0);
      expect(empty.platesPerSide, isEmpty);
      expect(empty.achievedWeight, 20.0);

      final ez = PlateBreakdown.calculate(30.0, barWeight: 10.0);
      expect(ez.platesPerSide, [10.0]);
    });
  });

  group('Ghost Mode, Boss & Biomechanics models', () {
    test('WorkoutSession.ghostTarget picks the highest historical single-session volume', () {
      final session = WorkoutSession(
        workout: Workout(id: 10, userId: 1, sets: [
          WorkoutSet(id: 1, exerciseId: 1, exerciseName: 'Press', setNumber: 1, weight: 80, reps: 10),
        ]),
        plan: const [],
        history: {
          1: [
            // Same day, separate workouts. The second session crosses midnight.
            ProgressionData(workoutId: 7, date: '2026-10-10T10:00:00', weight: 70, reps: 10, estimated1RM: 93.3),
            ProgressionData(workoutId: 7, date: '2026-10-10T10:05:00', weight: 70, reps: 10, estimated1RM: 93.3),
            ProgressionData(workoutId: 8, date: '2026-10-10T23:55:00', weight: 80, reps: 8, estimated1RM: 101.3),
            ProgressionData(workoutId: 8, date: '2026-10-10T23:59:00', weight: 80, reps: 8, estimated1RM: 101.3),
            ProgressionData(workoutId: 8, date: '2026-10-11T00:02:00', weight: 80, reps: 8, estimated1RM: 101.3),
          ],
        },
        ranksBefore: null,
        badgesBefore: null,
      );

      final ghost = session.ghostTarget(1);
      expect(ghost, isNotNull);
      expect(ghost!.bestSessionVolume, 1920.0);
      expect(ghost.best1RM, closeTo(101.3, 0.01));
      expect(session.currentExerciseVolume(1), 800.0);
    });

    test('parses BossFight, BiomechanicsReport and AthleteRatings cleanly', () {
      final boss = BossFight.fromJson({
        'id': 1,
        'weekStart': '2026-11-23',
        'name': 'Titán de Hierro',
        'title': 'El Coloso del Press',
        'theme': 'FIRE',
        'maxHp': 50000,
        'currentHp': 35000,
        'hpPercent': 70.0,
        'defeated': false,
        'rewardXp': 250,
        'totalContributors': 4,
        'myDamage': 4200,
        'leaderboard': [
          {'userId': 1, 'username': 'ana', 'totalDamage': 4200, 'hits': 2, 'criticalHits': 1, 'sharePercent': 28.0, 'me': true},
        ],
        'recentHits': [],
      });
      expect(boss.hpFraction, closeTo(0.7, 0.001));
      expect(boss.leaderboard.first.me, isTrue);

      final rec = Recovery.fromJson({
        'overall': 75,
        'muscles': [],
        'biomechanics': {
          'pushSets': 18,
          'pullSets': 9,
          'pushPullRatio': 2.0,
          'upperSets': 27,
          'lowerSets': 12,
          'upperLowerRatio': 2.25,
          'setsLast7Days': 42,
          'balanceScore': 82,
          'alerts': ['Añade remo'],
          'deloadRecommended': false,
          'deloadShieldActive': true,
          'deloadShieldUntil': '2026-12-02',
          'deloadCooldownDays': 0,
        },
      });
      expect(rec.biomechanics?.deloadShieldActive, isTrue);
      expect(rec.biomechanics?.alerts.length, 1);

      final ratings = AthleteRatings.compute(
        user: UserProfile(id: 1, username: 'ana', createdAt: '', totalWorkouts: 25, fitnessGoal: 'STRENGTH'),
        ranks: const [],
        prs: [
          PersonalRecord(
            exerciseId: 1, exerciseName: 'Press', muscleGroup: 'CHEST',
            best1RM: 120, maxWeight: 100, maxReps: 6, verified: true, bestFormScore: 95,
          ),
        ],
        recovery: rec,
      );
      expect(ratings.ovr, inInclusiveRange(50, 99));
      expect(ratings.verifiedPrs, 1);
      expect(ratings.archetype, 'TITÁN DE FUERZA');
    });
  });
}
