import 'dart:async';
import 'dart:convert';
import 'package:carvigym/config/ranks.dart';
import 'package:carvigym/config/router.dart';
import 'package:carvigym/config/theme.dart';
import 'package:carvigym/features/anatomy3d/anatomy3d.dart';
import 'package:carvigym/models/auth.dart';
import 'package:carvigym/models/body_measurement.dart';
import 'package:carvigym/models/organization.dart';
import 'package:carvigym/models/program.dart';
import 'package:carvigym/models/stats.dart';
import 'package:carvigym/providers/auth_provider.dart';
import 'package:carvigym/providers/exercise_provider.dart';
import 'package:carvigym/providers/organization_provider.dart';
import 'package:carvigym/providers/program_provider.dart';
import 'package:carvigym/providers/ranking_provider.dart';
import 'package:carvigym/providers/routine_provider.dart';
import 'package:carvigym/providers/social_provider.dart';
import 'package:carvigym/providers/stats_provider.dart';
import 'package:carvigym/providers/wellness_provider.dart';
import 'package:carvigym/providers/workout_provider.dart';
import 'package:carvigym/repositories/api_client.dart';
import 'package:carvigym/repositories/auth_repository.dart';
import 'package:carvigym/repositories/coaching_repository.dart';
import 'package:carvigym/repositories/organization_repository.dart';
import 'package:carvigym/repositories/program_repository.dart';
import 'package:carvigym/repositories/social_repository.dart';
import 'package:carvigym/repositories/stats_repository.dart';
import 'package:carvigym/repositories/wellness_repository.dart';
import 'package:carvigym/screens/anatomy/anatomy_studio_screen.dart';
import 'package:carvigym/screens/home/home_screen.dart';
import 'package:carvigym/screens/program/mesocycle_planner_screen.dart';
import 'package:carvigym/widgets/charts/strength_standards_card.dart';
import 'package:carvigym/widgets/charts/workout_heatmap.dart';
import 'package:carvigym/widgets/ui/ui.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class _RecordingAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];
  final ResponseBody Function(RequestOptions options) responder;
  _RecordingAdapter(this.responder);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return responder(options);
  }

  @override
  void close({bool force = false}) {}
}

class _AsyncRecordingAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];
  final Future<ResponseBody> Function(RequestOptions options) responder;
  _AsyncRecordingAdapter(this.responder);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requests.add(options);
    return responder(options);
  }

  @override
  void close({bool force = false}) {}
}

Dio _makeAsyncDio(_AsyncRecordingAdapter adapter) =>
    Dio(BaseOptions(baseUrl: 'http://localhost:8080/api'))
      ..httpClientAdapter = adapter;

ResponseBody _json(Object body, [int status = 200]) => ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

ResponseBody _plain(String body, [int status = 200]) => ResponseBody.fromString(
      body,
      status,
      headers: {
        Headers.contentTypeHeader: ['text/html; charset=utf-8'],
      },
    );

ResponseBody _noContent() => ResponseBody.fromString('', 204);

Dio _makeDio(_RecordingAdapter adapter) =>
    Dio(BaseOptions(baseUrl: 'http://localhost:8080/api'))
      ..httpClientAdapter = adapter;

Map<String, dynamic> _postJson(int id, String content) => {
      'id': id,
      'authorId': 1,
      'authorUsername': 'carvima',
      'authorDisplayName': 'Carlos',
      'postType': 'GENERAL',
      'content': content,
      'visibility': 'PUBLIC',
      'likesCount': 2,
      'commentsCount': 1,
      'likedByMe': false,
      'createdAt': '2026-12-04T10:00:00',
    };

Map<String, dynamic> _workoutSummaryJson(int id, double volume) => {
      'id': id,
      'startedAt': '2026-12-04T08:00:00',
      'finishedAt': '2026-12-04T09:00:00',
      'durationMinutes': 60,
      'totalVolume': volume,
      'totalSets': 16,
      'exerciseCount': 5,
    };

Map<String, dynamic> _commentJson(int id, String text) => {
      'id': id,
      'authorId': 1,
      'authorUsername': 'carvima',
      'authorDisplayName': 'Carlos',
      'content': text,
      'createdAt': '2026-12-04T10:05:00',
    };

void main() {
  // =========================================================================
  // 1. Global WCAG Contrast Fixes & RankEmblem Legibility
  // =========================================================================
  group('1. WCAG Theme & RankEmblem contrast fixes', () {
    test('AppTheme darkTheme fixes onError, tabBar unselectedLabelColor & errorSnackBar', () {
      final theme = AppTheme.darkTheme;
      expect(theme.colorScheme.onError, pickOnColor(AppTheme.error));
      expect(theme.colorScheme.onError, AppTheme.background);
      expect(
        contrastRatio(theme.colorScheme.onError, theme.colorScheme.error),
        greaterThanOrEqualTo(6.0),
      );
      expect(theme.tabBarTheme.unselectedLabelColor, AppTheme.textSecondary);

      final bar = errorSnackBar('Error de conexión');
      expect(bar.backgroundColor, AppTheme.error);
      final text = bar.content as Text;
      expect(text.data, 'Error de conexión');
      expect(text.style?.color, AppTheme.background);
      expect(
        contrastRatio(text.style!.color!, bar.backgroundColor!),
        greaterThanOrEqualTo(6.0),
      );
    });

    testWidgets('RankEmblem passes WCAG AA numeral/icon contrast across all tiers', (tester) async {
      const codes = [
        'BRONZE_1',
        'SILVER_2',
        'GOLD_3',
        'PLATINUM_1',
        'DIAMOND',
        'ELITE',
      ];
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Wrap(
              children: [
                for (final code in codes) RankEmblem(code, key: Key('rank_$code')),
                const RankEmblem('BRONZE_1', key: Key('rank_locked'), locked: true),
              ],
            ),
          ),
        ),
      );

      for (final code in codes) {
        final info = RankInfo.of(code);
        final expectedFg = pickOnGradient(info.style.colors);
        final midBg = Color.lerp(info.style.colors.first, info.style.colors.last, 0.5)!;
        expect(
          contrastRatio(expectedFg, midBg),
          greaterThanOrEqualTo(4.5),
          reason: '$code emblem midpoint contrast must pass WCAG AA (>= 4.5:1)',
        );

        final finder = find.byKey(Key('rank_$code'));
        if (info.division == 0) {
          final icon = tester.widget<Icon>(find.descendant(of: finder, matching: find.byType(Icon)));
          expect(icon.color, expectedFg);
        } else {
          final text = tester.widget<Text>(find.descendant(of: finder, matching: find.byType(Text)));
          expect(text.style?.color, expectedFg);
        }
      }

      // Locked emblem renders lock icon cleanly
      expect(
        find.descendant(of: find.byKey(const Key('rank_locked')), matching: find.byIcon(Icons.lock)),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  });

  // =========================================================================
  // 2. 3D Muscle-Code Adapter & AnatomyViewer3D Key Normalization
  // =========================================================================
  group('2. 3D Muscle-Code Adapter & AnatomyViewer3D normalization', () {
    test('AnatomyMuscleGroups.toBackendCode and fromBackendCode map QUADS/LOWER_BACK cleanly', () {
      expect(AnatomyMuscleGroups.toBackendCode('QUADS'), 'QUADRICEPS');
      expect(AnatomyMuscleGroups.toBackendCode('quads'), 'QUADRICEPS');
      expect(AnatomyMuscleGroups.toBackendCode('QUADRICEPS'), 'QUADRICEPS');
      expect(AnatomyMuscleGroups.toBackendCode('LOWER_BACK'), 'BACK');
      expect(AnatomyMuscleGroups.toBackendCode('lower back'), 'BACK');
      expect(AnatomyMuscleGroups.toBackendCode('CHEST'), 'CHEST');
      expect(AnatomyMuscleGroups.toBackendCode('BACK'), 'BACK');
      expect(AnatomyMuscleGroups.toBackendCode('HAMSTRINGS'), 'HAMSTRINGS');

      expect(AnatomyMuscleGroups.fromBackendCode('QUADRICEPS'), 'QUADS');
      expect(AnatomyMuscleGroups.fromBackendCode('quadriceps'), 'QUADS');
      expect(AnatomyMuscleGroups.fromBackendCode('QUADS'), 'QUADS');
      expect(AnatomyMuscleGroups.fromBackendCode('BACK'), 'BACK');
      expect(AnatomyMuscleGroups.fromBackendCode('CHEST'), 'CHEST');
      expect(AnatomyMuscleGroups.fromBackendCode('GLUTES'), 'GLUTES');
    });

    test('AnatomyViewer3D.recovery, .ranks, and .target normalize QUADRICEPS -> QUADS', () {
      final rec = AnatomyViewer3D.recovery(
        const {'QUADRICEPS': 90.0, 'CHEST': 30.0},
        selectedMuscle: 'QUADRICEPS',
      );
      expect(rec.muscleColors['QUADS'], AppTheme.success);
      expect(rec.muscleColors.containsKey('QUADRICEPS'), isFalse);
      expect(rec.pulsingMuscles.contains('CHEST'), isTrue);
      expect(rec.selectedMuscle, 'QUADS');

      final ranks = AnatomyViewer3D.ranks(
        const {'QUADRICEPS': 'GOLD_2', 'BACK': 'ELITE'},
        selectedMuscle: 'QUADRICEPS',
      );
      expect(ranks.muscleColors.containsKey('QUADS'), isTrue);
      expect(ranks.muscleColors.containsKey('BACK'), isTrue);
      expect(ranks.selectedMuscle, 'QUADS');

      final target = AnatomyViewer3D.target(
        primaryMuscle: 'QUADRICEPS',
        secondaryMuscles: const ['GLUTES', 'HAMSTRINGS'],
      );
      expect(target.muscleColors.containsKey('QUADS'), isTrue);
      expect(target.muscleColors.containsKey('GLUTES'), isTrue);
      expect(target.selectedMuscle, 'QUADS');
    });
  });

  // =========================================================================
  // 3. v3.0 Model fromJson Parsers (Full + Empty/Partial Payloads)
  // =========================================================================
  group('3. v3.0 Models fromJson (full & partial/empty safety)', () {
    test('TrainingProgram, ProgramWeek, ProgramDay parse full and empty payloads safely', () {
      final program = TrainingProgram.fromJson({
        'id': 42,
        'userId': 7,
        'organizationId': 3,
        'organizationName': 'Titan Gym',
        'assignedByUserId': 9,
        'assignedByName': 'Coach Ana',
        'name': 'Mesociclo Hipertrofia · 6 sem',
        'description': 'Sobrecarga progresiva',
        'goal': 'HYPERTROPHY',
        'durationWeeks': 6,
        'daysPerWeek': 4,
        'currentWeek': 2,
        'deloadWeek': 6,
        'active': true,
        'startedAt': '2026-11-23',
        'createdAt': '2026-11-23T09:00:00',
        'completedDays': 5,
        'totalDays': 24,
        'adherencePct': 20.8,
        'xpAwarded': 30,
        'nextDay': {
          'id': 106,
          'weekNumber': 2,
          'dayNumber': 2,
          'title': 'Tirón Pesado',
          'focusMuscles': 'BACK, LATS, BICEPS',
          'isDeload': false,
          'intensityRpeTarget': 8.0,
          'volumeMultiplier': 1.05,
          'routineId': 88,
          'routineName': 'Pull A',
          'completed': false,
        },
        'weeks': [
          {
            'weekNumber': 6,
            'isDeload': true,
            'intensityRpeTarget': 6.0,
            'volumeMultiplier': 0.65,
            'completedDays': 0,
            'totalDays': 4,
            'completed': false,
            'days': [
              {
                'id': 121,
                'weekNumber': 6,
                'dayNumber': 1,
                'title': 'Descarga Empuje',
                'focusMuscles': 'CHEST, SHOULDERS',
                'isDeload': true,
                'intensityRpeTarget': 6.0,
                'volumeMultiplier': 0.65,
                'completed': false,
              },
            ],
          },
        ],
        'days': [
          {
            'id': 101,
            'weekNumber': 1,
            'dayNumber': 1,
            'title': 'Empuje',
            'focusMuscles': 'CHEST, TRICEPS',
            'isDeload': false,
            'intensityRpeTarget': 7.5,
            'volumeMultiplier': 1.0,
            'completedWorkoutId': 500,
            'completedAt': '2026-11-23T18:00:00',
            'completed': true,
          },
        ],
      });

      expect(program.id, 42);
      expect(program.isAssignedByCoach, isTrue);
      expect(program.goalLabel, 'Hipertrofia');
      expect(program.deloadWeek, 6);
      expect(program.adherencePct, closeTo(20.8, 0.01));
      expect(program.nextDay?.focusMuscleList, ['BACK', 'LATS', 'BICEPS']);
      expect(program.weeks.single.isDeload, isTrue);
      expect(program.weeks.single.days.single.isDeload, isTrue);
      expect(program.days.single.completedWorkoutId, 500);
      expect(program.xpAwarded, 30);

      final empty = TrainingProgram.fromJson(const {});
      expect(empty.id, 0);
      expect(empty.name, '');
      expect(empty.weeks, isEmpty);
      expect(empty.days, isEmpty);
      expect(empty.nextDay, isNull);
    });

    test('BodyMeasurementOverview parses full, bilateral symmetry, and empty payloads safely', () {
      final overview = BodyMeasurementOverview.fromJson({
        'latest': {
          'id': 12,
          'measuredOn': '2026-12-04',
          'weightKg': 81.2,
          'bodyFatPct': 13.5,
          'chestCm': 106.0,
          'waistCm': 81.0,
          'leftBicepCm': 39.5,
          'rightBicepCm': 40.0,
          'leftThighCm': 60.0,
          'rightThighCm': 60.5,
          'notes': 'En ayunas',
        },
        'baseline': {
          'id': 1,
          'measuredOn': '2026-09-01',
          'weightKg': 84.0,
          'bodyFatPct': 16.0,
          'waistCm': 86.0,
        },
        'deltas': {
          'weightVsBaselineKg': -2.8,
          'weightVsPreviousKg': -0.4,
          'bodyFatVsBaselinePct': -2.5,
          'waistVsBaselineCm': -5.0,
          'chestVsBaselineCm': 2.0,
          'armsAvgVsBaselineCm': 1.2,
          'thighsAvgVsBaselineCm': 1.5,
        },
        'bicepSymmetryPct': 98.75,
        'thighSymmetryPct': 99.17,
        'calfSymmetryPct': 100.0,
        'history': [
          {'id': 1, 'measuredOn': '2026-09-01', 'weightKg': 84},
          {'id': 12, 'measuredOn': '2026-12-04', 'weightKg': 81.2},
        ],
      });

      expect(overview.latest?.weightKg, 81.2);
      expect(overview.latest?.avgBicepCm, closeTo(39.75, 0.001));
      expect(overview.deltas?.waistVsBaselineCm, -5.0);
      expect(overview.bicepSymmetryPct, 98.75);
      expect(overview.history.length, 2);

      final empty = BodyMeasurementOverview.fromJson(const {});
      expect(empty.isEmpty, isTrue);
      expect(empty.latest, isNull);
      expect(empty.deltas, isNull);
      expect(empty.history, isEmpty);
    });

    test('TrainingHeatmap & StrengthStandards parse cleanly and convert to chart items', () {
      final heatmap = TrainingHeatmap.fromJson({
        'weeks': 16,
        'startDate': '2026-08-15',
        'endDate': '2026-12-04',
        'totalWorkouts': 44,
        'totalVolumeKg': 248500.5,
        'activeDays': 42,
        'longestStreakInWindow': 9,
        'bestDayVolumeKg': 12400,
        'days': [
          {
            'date': '2026-12-04',
            'workouts': 1,
            'sets': 18,
            'volumeKg': 8450,
            'intensityLevel': 3,
            'readinessScore': 84,
          },
        ],
      });
      expect(heatmap.weeks, 16);
      expect(heatmap.longestStreakInWindow, 9);
      final dayItem = heatmap.toHeatmapDayItems().single;
      expect(dayItem, isA<HeatmapDayItem>());
      expect(dayItem.dateKey, '2026-12-04');
      expect(dayItem.workoutCount, 1);
      expect(dayItem.totalSets, 18);
      expect(dayItem.intensity, 3);

      final standards = StrengthStandards.fromJson({
        'bodyWeightKg': 80,
        'overallScore': 74,
        'overallTier': 'ADVANCED',
        'powerTotalKg': 460,
        'dotsScore': 315.4,
        'lifts': [
          {
            'liftKey': 'BENCH_PRESS',
            'liftName': 'Press Banca',
            'muscleGroup': 'CHEST',
            'best1RmKg': 120,
            'bodyWeightRatio': 1.5,
            'tier': 'ADVANCED',
            'tierProgressPct': 0.5,
            'nextTierName': 'ELITE',
            'kgToNextTier': 20,
            'verified': true,
          },
        ],
      });
      expect(standards.overallScore, 74);
      expect(standards.dotsScore, closeTo(315.4, 0.01));
      final liftItem = standards.toLiftStandardItems().single;
      expect(liftItem, isA<LiftStandardItem>());
      expect(liftItem.name, 'Press Banca');
      expect(liftItem.estimated1RmKg, 120.0);
      expect(liftItem.verified, isTrue);
      // 0.5% progress must convert to 0.005 (NOT 50%)!
      expect(liftItem.resolvedSegmentProgress, closeTo(0.005, 0.0001));

      expect(TrainingHeatmap.fromJson(const {}).days, isEmpty);
      expect(StrengthStandards.fromJson(const {}).lifts, isEmpty);
    });

    test('ClassRoster, ClassAttendee & GymClassItem.recurrenceGroupId parse full and empty payloads', () {
      final roster = ClassRoster.fromJson({
        'classInfo': {
          'id': 55,
          'title': 'HIIT Metabólico',
          'category': 'HIIT',
          'coachName': 'Laura',
          'startTime': '2026-12-07T09:00:00',
          'durationMinutes': 45,
          'capacity': 16,
          'confirmedCount': 12,
          'waitlistCount': 2,
          'full': false,
          'recurrenceGroupId': 'rec-abc-123',
        },
        'confirmedCount': 10,
        'waitlistCount': 2,
        'attendedCount': 8,
        'noShowCount': 1,
        'attendees': [
          {
            'userId': 22,
            'displayName': 'Elena Ruiz',
            'username': 'elena',
            'status': 'ATTENDED',
            'membershipStatus': 'ACTIVE',
            'bookedAt': '2026-12-05T11:00:00',
            'attendanceMarkedAt': '2026-12-07T09:02:00',
          },
        ],
      });

      expect(roster.classInfo.isRecurring, isTrue);
      expect(roster.classInfo.recurrenceGroupId, 'rec-abc-123');
      expect(roster.attendedCount, 8);
      expect(roster.noShowCount, 1);
      expect(roster.attendees.single.isAttended, isTrue);
      expect(roster.attendees.single.name, 'Elena Ruiz');

      final empty = ClassRoster.fromJson(const {});
      expect(empty.attendees, isEmpty);
      expect(empty.classInfo.isRecurring, isFalse);
    });
  });

  // =========================================================================
  // 4. Repository Endpoints, HTTP Verbs, 204 Handling & Plain-Text Exports
  // =========================================================================
  group('4. v3.0 Repositories exact endpoints & status handling', () {
    test('ProgramRepository + CoachingRepository.assignProgram hit exact backend routes', () async {
      var activeStatus = 204;
      final adapter = _RecordingAdapter((req) {
        if (req.path == '/programs/active') {
          return activeStatus == 204
              ? _noContent()
              : _json({'id': 10, 'name': 'Activo', 'goal': 'STRENGTH', 'active': true});
        }
        if (req.path == '/programs' && req.method == 'GET') {
          return _json([
            {'id': 10, 'name': 'Activo', 'goal': 'STRENGTH', 'active': true},
          ]);
        }
        if (req.method == 'DELETE') return _noContent();
        return _json({'id': 10, 'name': 'Mesociclo', 'goal': 'HYPERTROPHY', 'active': true}, 201);
      });
      final dio = _makeDio(adapter);
      final programRepo = ProgramRepository(dio);
      final coachingRepo = CoachingRepository(dio);

      final gen = await programRepo.generateProgram(
        goal: 'HYPERTROPHY',
        durationWeeks: 8,
        daysPerWeek: 4,
        includeDeloadWeek: true,
      );
      expect(gen.id, 10);
      expect(adapter.requests.last.method, 'POST');
      expect(adapter.requests.last.path, '/programs/generate');
      expect(adapter.requests.last.data['goal'], 'HYPERTROPHY');

      final list = await programRepo.getPrograms();
      expect(list.length, 1);
      expect(adapter.requests.last.path, '/programs');

      // 204 No Content -> null
      expect(await programRepo.getActiveProgram(), isNull);
      expect(adapter.requests.last.path, '/programs/active');

      // 200 OK -> TrainingProgram
      activeStatus = 200;
      final active = await programRepo.getActiveProgram();
      expect(active?.id, 10);

      await programRepo.getProgram(10);
      expect(adapter.requests.last.path, '/programs/10');

      await programRepo.completeDay(10, 77, workoutId: 901);
      expect(adapter.requests.last.method, 'POST');
      expect(adapter.requests.last.path, '/programs/10/days/77/complete');
      expect(adapter.requests.last.data, {'workoutId': 901});

      await programRepo.deleteProgram(10);
      expect(adapter.requests.last.method, 'DELETE');
      expect(adapter.requests.last.path, '/programs/10');

      final assigned = await coachingRepo.assignProgram(
        5,
        33,
        goal: 'POWERBUILDING',
        durationWeeks: 6,
        daysPerWeek: 5,
        coachNote: 'Foco en sentadilla',
      );
      expect(assigned.id, 10);
      expect(adapter.requests.last.method, 'POST');
      expect(adapter.requests.last.path, '/organizations/5/coaching/clients/33/assign-program');
      expect(adapter.requests.last.data['coachNote'], 'Foco en sentadilla');
    });

    test('WellnessRepository, StatsRepository, OrganizationRepository & SocialRepository routes', () async {
      final adapter = _RecordingAdapter((req) {
        if (req.path.endsWith('/export/qr-poster.html')) {
          return _plain('<html><body>QR POSTER</body></html>');
        }
        if (req.path.endsWith('/classes/recurring')) {
          return _json([
            {'id': 1, 'title': 'Cross', 'category': 'HIIT', 'coachName': 'Ana', 'recurrenceGroupId': 'grp1'},
          ], 201);
        }
        if (req.method == 'DELETE' && req.path.startsWith('/social/comments/')) {
          return _noContent();
        }
        if (req.path == '/social/feed/friends') {
          return _json({
            'content': [_postJson(1, 'Amigo')],
            'page': 1,
            'size': 15,
            'totalElements': 1,
            'totalPages': 2,
            'last': true,
          });
        }
        if (req.path.endsWith('/comments')) {
          return _json({
            'content': [_commentJson(9, 'Brutal!')],
            'page': 0,
            'size': 10,
            'totalElements': 1,
            'totalPages': 1,
            'last': true,
          });
        }
        return _json({});
      });
      final dio = _makeDio(adapter);

      // Wellness measurements
      final wellnessRepo = WellnessRepository(dio);
      await wellnessRepo.getMeasurements();
      expect(adapter.requests.last.method, 'GET');
      expect(adapter.requests.last.path, '/wellness/measurements');

      await wellnessRepo.upsertMeasurement(measuredOn: '2026-12-04', weightKg: 80.5, waistCm: 81.0);
      expect(adapter.requests.last.method, 'POST');
      expect(adapter.requests.last.path, '/wellness/measurements');
      expect(adapter.requests.last.data['weightKg'], 80.5);

      await wellnessRepo.deleteMeasurement(12);
      expect(adapter.requests.last.method, 'DELETE');
      expect(adapter.requests.last.path, '/wellness/measurements/12');

      // Stats heatmap & strength standards
      final statsRepo = StatsRepository(dio);
      await statsRepo.getTrainingHeatmap(weeks: 12);
      expect(adapter.requests.last.method, 'GET');
      expect(adapter.requests.last.path, '/stats/heatmap');
      expect(adapter.requests.last.queryParameters['weeks'], 12);

      await statsRepo.getStrengthStandards();
      expect(adapter.requests.last.method, 'GET');
      expect(adapter.requests.last.path, '/stats/strength-standards');

      // Organization recurring classes, roster, attendance, QR wall poster
      final orgRepo = OrganizationRepository(dio);
      final recurring = await orgRepo.createRecurringClasses(
        3,
        title: 'Cross',
        category: 'HIIT',
        coachName: 'Ana',
        startDate: '2026-12-07',
        startTimeOfDay: '18:30',
        daysOfWeek: const [1, 3, 5],
        weeks: 4,
      );
      expect(recurring.single.recurrenceGroupId, 'grp1');
      expect(adapter.requests.last.method, 'POST');
      expect(adapter.requests.last.path, '/organizations/3/classes/recurring');
      expect(adapter.requests.last.data['daysOfWeek'], [1, 3, 5]);

      await orgRepo.getClassRoster(3, 99);
      expect(adapter.requests.last.method, 'GET');
      expect(adapter.requests.last.path, '/organizations/3/classes/99/roster');

      await orgRepo.markClassAttendance(3, 99, userId: 22, attended: true);
      expect(adapter.requests.last.method, 'PUT');
      expect(adapter.requests.last.path, '/organizations/3/classes/99/attendance');
      expect(adapter.requests.last.data, {'userId': 22, 'attended': true});

      final posterHtml = await orgRepo.exportQrPosterHtml(3);
      expect(posterHtml, contains('QR POSTER'));
      expect(adapter.requests.last.method, 'GET');
      expect(adapter.requests.last.path, '/organizations/3/export/qr-poster.html');
      expect(adapter.requests.last.responseType, ResponseType.plain);

      // Social friends feed, paged comments, backwards-compatible getComments & deleteComment
      final socialRepo = SocialRepository(dio);
      final friendsPage = await socialRepo.getFriendsFeed(page: 1, size: 15);
      expect(friendsPage.content.single.content, 'Amigo');
      expect(adapter.requests.last.path, '/social/feed/friends');
      expect(adapter.requests.last.queryParameters, {'page': 1, 'size': 15});

      final pagedComments = await socialRepo.getCommentsPaged(7, page: 0, size: 10);
      expect(pagedComments.content.single.content, 'Brutal!');
      expect(adapter.requests.last.path, '/social/posts/7/comments');
      expect(adapter.requests.last.queryParameters, {'page': 0, 'size': 10});

      final legacyComments = await socialRepo.getComments(7);
      expect(legacyComments.single.id, 9);

      await socialRepo.deleteComment(9);
      expect(adapter.requests.last.method, 'DELETE');
      expect(adapter.requests.last.path, '/social/comments/9');
    });
  });

  // =========================================================================
  // 5. Real Pagination Providers & Logout Null-User Safety
  // =========================================================================
  group('5. Paginated providers, feedProvider(0) sync & logout safety', () {
    test('null currentUserIdProvider makes zero HTTP calls across all v3.0 & paginated providers', () async {
      var httpCalls = 0;
      final adapter = _RecordingAdapter((_) {
        httpCalls++;
        return _json({});
      });
      final dio = _makeDio(adapter);

      final container = ProviderContainer(overrides: [
        currentUserIdProvider.overrideWithValue(null),
        dioProvider.overrideWithValue(dio),
      ]);
      addTearDown(container.dispose);

      expect(await container.read(programsProvider.future), isEmpty);
      expect(await container.read(activeProgramProvider.future), isNull);
      expect((await container.read(bodyMeasurementsProvider.future)).isEmpty, isTrue);
      expect((await container.read(trainingHeatmapProvider.future)).days, isEmpty);
      expect((await container.read(strengthStandardsProvider.future)).lifts, isEmpty);

      final allFeed = container.read(paginatedFeedProvider('all'));
      expect(allFeed.items, isEmpty);
      expect(allFeed.hasMore, isFalse);
      await container.read(paginatedFeedProvider('all').notifier).loadMore();
      await container.read(paginatedFeedProvider('all').notifier).refresh();

      final friendsFeed = container.read(paginatedFeedProvider('friends'));
      expect(friendsFeed.items, isEmpty);
      expect(friendsFeed.hasMore, isFalse);
      await container.read(paginatedFeedProvider('friends').notifier).loadMore();

      final history = container.read(paginatedWorkoutHistoryProvider);
      expect(history.items, isEmpty);
      expect(history.hasMore, isFalse);
      await container.read(paginatedWorkoutHistoryProvider.notifier).loadMore();
      await container.read(paginatedWorkoutHistoryProvider.notifier).refresh();

      final comments = container.read(paginatedCommentsProvider(1));
      expect(comments.items, isEmpty);
      expect(comments.hasMore, isFalse);
      await container.read(paginatedCommentsProvider(1).notifier).loadMore();

      await Future<void>.delayed(Duration.zero);
      expect(httpCalls, 0);
    });

    test('paginatedFeedProvider("all") loads multi-page, deduplicates, and syncs on feedProvider(0) invalidation', () async {
      var page0Fetches = 0;
      final adapter = _RecordingAdapter((req) {
        final page = req.queryParameters['page'] ?? 0;
        if (req.path == '/social/feed' && page == 0) {
          page0Fetches++;
          return _json({
            'content': [
              _postJson(page0Fetches == 1 ? 1 : 99, page0Fetches == 1 ? 'Post 1' : 'Fresh Post'),
              _postJson(2, 'Post 2'),
            ],
            'page': 0,
            'size': 20,
            'totalElements': 3,
            'totalPages': 2,
            'last': false,
          });
        }
        if (req.path == '/social/feed' && page == 1) {
          return _json({
            'content': [
              _postJson(2, 'Post 2 duplicate'), // duplicate must be deduplicated
              _postJson(3, 'Post 3'),
            ],
            'page': 1,
            'size': 20,
            'totalElements': 3,
            'totalPages': 2,
            'last': true,
          });
        }
        return _json({'content': [], 'page': 0, 'size': 20, 'totalElements': 0, 'totalPages': 0, 'last': true});
      });
      final dio = _makeDio(adapter);
      final container = ProviderContainer(overrides: [
        currentUserIdProvider.overrideWithValue(1),
        dioProvider.overrideWithValue(dio),
      ]);
      addTearDown(container.dispose);

      // Keep autoDispose provider alive for the test
      final sub = container.listen(paginatedFeedProvider('all'), (_, __) {});
      addTearDown(sub.close);

      await container.read(feedProvider(0).future);
      await Future<void>.delayed(Duration.zero);

      expect(page0Fetches, 1, reason: 'Initial load must not double-fetch page 0');
      var state = container.read(paginatedFeedProvider('all'));
      expect(state.items.map((p) => p.id).toList(), [1, 2]);
      expect(state.hasMore, isTrue);
      expect(state.loadingMore, isFalse);

      // Load page 1
      await container.read(paginatedFeedProvider('all').notifier).loadMore();
      state = container.read(paginatedFeedProvider('all'));
      expect(state.items.map((p) => p.id).toList(), [1, 2, 3]);
      expect(state.hasMore, isFalse);
      expect(state.loadingMore, isFalse);

      // External call site invalidates feedProvider(0) -> paginatedFeedProvider('all') syncs automatically!
      container.invalidate(feedProvider(0));
      await container.read(feedProvider(0).future);
      await Future<void>.delayed(Duration.zero);

      state = container.read(paginatedFeedProvider('all'));
      expect(page0Fetches, 2);
      expect(state.items.first.id, 99);
      expect(state.items.first.content, 'Fresh Post');
      expect(state.hasMore, isTrue);
    });

    test('paginatedFeedProvider("friends") uses /social/feed/friends and paginates independently', () async {
      final adapter = _RecordingAdapter((req) {
        final page = req.queryParameters['page'] ?? 0;
        expect(req.path, '/social/feed/friends', reason: 'Friends mode must not fetch /social/feed');
        if (page == 0) {
          return _json({
            'content': [_postJson(10, 'Amigo P0')],
            'page': 0,
            'size': 20,
            'totalElements': 2,
            'totalPages': 2,
            'last': false,
          });
        }
        return _json({
          'content': [_postJson(11, 'Amigo P1')],
          'page': 1,
          'size': 20,
          'totalElements': 2,
          'totalPages': 2,
          'last': true,
        });
      });
      final container = ProviderContainer(overrides: [
        currentUserIdProvider.overrideWithValue(1),
        dioProvider.overrideWithValue(_makeDio(adapter)),
      ]);
      addTearDown(container.dispose);

      final sub = container.listen(paginatedFeedProvider('friends'), (_, __) {});
      addTearDown(sub.close);

      await Future<void>.delayed(const Duration(milliseconds: 20));
      var state = container.read(paginatedFeedProvider('friends'));
      expect(state.items.map((p) => p.id).toList(), [10]);
      expect(state.hasMore, isTrue);

      await container.read(paginatedFeedProvider('friends').notifier).loadMore();
      state = container.read(paginatedFeedProvider('friends'));
      expect(state.items.map((p) => p.id).toList(), [10, 11]);
      expect(state.hasMore, isFalse);
    });

    test('paginatedWorkoutHistoryProvider & paginatedCommentsProvider paginate & handle delete/refresh', () async {
      final adapter = _RecordingAdapter((req) {
        final page = req.queryParameters['page'] ?? 0;
        if (req.path == '/workouts') {
          if (page == 0) {
            return _json({
              'content': [_workoutSummaryJson(101, 5000), _workoutSummaryJson(102, 6200)],
              'page': 0,
              'size': 20,
              'totalElements': 3,
              'totalPages': 2,
              'last': false,
            });
          }
          return _json({
            'content': [_workoutSummaryJson(103, 7100)],
            'page': 1,
            'size': 20,
            'totalElements': 3,
            'totalPages': 2,
            'last': true,
          });
        }
        if (req.path == '/social/posts/5/comments') {
          return _json({
            'content': [_commentJson(201, 'Primero'), _commentJson(202, 'Segundo')],
            'page': 0,
            'size': 20,
            'totalElements': 2,
            'totalPages': 1,
            'last': true,
          });
        }
        if (req.method == 'DELETE' && req.path == '/social/comments/201') {
          return _noContent();
        }
        return _json({});
      });
      final container = ProviderContainer(overrides: [
        currentUserIdProvider.overrideWithValue(1),
        dioProvider.overrideWithValue(_makeDio(adapter)),
      ]);
      addTearDown(container.dispose);

      final histSub = container.listen(paginatedWorkoutHistoryProvider, (_, __) {});
      final commSub = container.listen(paginatedCommentsProvider(5), (_, __) {});
      addTearDown(histSub.close);
      addTearDown(commSub.close);

      await Future<void>.delayed(const Duration(milliseconds: 20));
      var hist = container.read(paginatedWorkoutHistoryProvider);
      expect(hist.items.map((w) => w.id).toList(), [101, 102]);
      expect(hist.hasMore, isTrue);

      await container.read(paginatedWorkoutHistoryProvider.notifier).loadMore();
      hist = container.read(paginatedWorkoutHistoryProvider);
      expect(hist.items.map((w) => w.id).toList(), [101, 102, 103]);
      expect(hist.hasMore, isFalse);

      // Refresh resets back to page 0
      await container.read(paginatedWorkoutHistoryProvider.notifier).refresh();
      hist = container.read(paginatedWorkoutHistoryProvider);
      expect(hist.items.map((w) => w.id).toList(), [101, 102]);
      expect(hist.hasMore, isTrue);

      // Comments delete removes item cleanly
      expect(container.read(paginatedCommentsProvider(5)).items.length, 2);
      await container.read(paginatedCommentsProvider(5).notifier).deleteComment(201);
      expect(container.read(paginatedCommentsProvider(5)).items.map((c) => c.id).toList(), [202]);
    });

    test('loadMore() errors preserve existing items and allow clean retry', () async {
      var failPage1 = true;
      final adapter = _RecordingAdapter((req) {
        final page = req.queryParameters['page'] ?? 0;
        if (req.path == '/workouts') {
          if (page == 0) {
            return _json({
              'content': [_workoutSummaryJson(1, 4000)],
              'page': 0,
              'size': 20,
              'totalElements': 2,
              'totalPages': 2,
              'last': false,
            });
          }
          if (failPage1) {
            return _json({'error': 'Temporalmente no disponible'}, 503);
          }
          return _json({
            'content': [_workoutSummaryJson(2, 5000)],
            'page': 1,
            'size': 20,
            'totalElements': 2,
            'totalPages': 2,
            'last': true,
          });
        }
        return _json({});
      });
      final container = ProviderContainer(overrides: [
        currentUserIdProvider.overrideWithValue(1),
        dioProvider.overrideWithValue(_makeDio(adapter)),
      ]);
      addTearDown(container.dispose);

      final sub = container.listen(paginatedWorkoutHistoryProvider, (_, __) {});
      addTearDown(sub.close);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(container.read(paginatedWorkoutHistoryProvider).items.length, 1);

      // Failed page 1 preserves page 0 items & keeps hasMore == true
      await container.read(paginatedWorkoutHistoryProvider.notifier).loadMore();
      var s = container.read(paginatedWorkoutHistoryProvider);
      expect(s.items.map((w) => w.id).toList(), [1]);
      expect(s.hasMore, isTrue);
      expect(s.loadingMore, isFalse);
      expect(s.hasError, isTrue);

      // Retry succeeds and clears error
      failPage1 = false;
      await container.read(paginatedWorkoutHistoryProvider.notifier).loadMore();
      s = container.read(paginatedWorkoutHistoryProvider);
      expect(s.items.map((w) => w.id).toList(), [1, 2]);
      expect(s.hasMore, isFalse);
      expect(s.hasError, isFalse);
    });

    test('ActiveWorkoutNotifier.finish() invalidates paginated history, heatmap, standards & programs', () async {
      var historyCalls = 0;
      var heatmapCalls = 0;
      var standardsCalls = 0;
      var activeProgramCalls = 0;
      var programsCalls = 0;

      final adapter = _RecordingAdapter((req) {
        if (req.path == '/workouts/active') return _noContent();
        if (req.method == 'POST' && req.path == '/workouts') {
          return _json({
            'id': 77,
            'userId': 1,
            'startedAt': '2026-12-04T09:00:00',
            'isLive': true,
            'sets': [],
          }, 201);
        }
        if (req.method == 'PUT' && req.path == '/workouts/77/finish') {
          return _json({
            'id': 77,
            'userId': 1,
            'startedAt': '2026-12-04T09:00:00',
            'finishedAt': '2026-12-04T09:45:00',
            'isLive': false,
            'durationMinutes': 45,
            'totalVolume': 4200,
            'sets': [],
          });
        }
        if (req.path == '/workouts') {
          historyCalls++;
          return _json({
            'content': [_workoutSummaryJson(historyCalls, 4200)],
            'page': 0,
            'size': 20,
            'totalElements': 1,
            'totalPages': 1,
            'last': true,
          });
        }
        if (req.path == '/stats/heatmap') {
          heatmapCalls++;
          return _json({'weeks': 16, 'totalWorkouts': heatmapCalls, 'days': []});
        }
        if (req.path == '/stats/strength-standards') {
          standardsCalls++;
          return _json({'bodyWeightKg': 80, 'overallScore': 50 + standardsCalls, 'overallTier': 'INTERMEDIATE', 'lifts': []});
        }
        if (req.path == '/programs/active') {
          activeProgramCalls++;
          return _json({'id': 1, 'name': 'Mesociclo', 'goal': 'HYPERTROPHY', 'completedDays': activeProgramCalls});
        }
        if (req.path == '/programs') {
          programsCalls++;
          return _json([
            {'id': 1, 'name': 'Mesociclo', 'goal': 'HYPERTROPHY', 'completedDays': programsCalls},
          ]);
        }
        if (req.path == '/rankings/me' || req.path == '/gamification/badges') {
          return _json([]);
        }
        if (req.path == '/gamification/streak') {
          return _json({'currentStreak': 3, 'longestStreak': 5});
        }
        if (req.path == '/wellness/today') {
          return _json({'today': {'date': '2026-12-04', 'readinessScore': 82}, 'meals': [], 'recentDays': []});
        }
        if (req.path == '/stats/recovery') {
          return _json({'overall': 85, 'muscles': []});
        }
        return _json({});
      });

      final container = ProviderContainer(overrides: [
        currentUserIdProvider.overrideWithValue(1),
        dioProvider.overrideWithValue(_makeDio(adapter)),
      ]);
      addTearDown(container.dispose);

      // Keep all target autoDispose providers mounted so invalidations trigger re-fetches
      final subs = [
        container.listen(paginatedWorkoutHistoryProvider, (_, __) {}),
        container.listen(trainingHeatmapProvider, (_, __) {}),
        container.listen(strengthStandardsProvider, (_, __) {}),
        container.listen(activeProgramProvider, (_, __) {}),
        container.listen(programsProvider, (_, __) {}),
      ];
      for (final s in subs) {
        addTearDown(s.close);
      }

      await container.read(trainingHeatmapProvider.future);
      await container.read(strengthStandardsProvider.future);
      await container.read(activeProgramProvider.future);
      await container.read(programsProvider.future);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(historyCalls, 1);
      expect(heatmapCalls, 1);
      expect(standardsCalls, 1);
      expect(activeProgramCalls, 1);
      expect(programsCalls, 1);

      await container.read(activeWorkoutProvider.notifier).start();
      await container.read(activeWorkoutProvider.notifier).finish();

      await container.read(trainingHeatmapProvider.future);
      await container.read(strengthStandardsProvider.future);
      await container.read(activeProgramProvider.future);
      await container.read(programsProvider.future);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(historyCalls, greaterThanOrEqualTo(2));
      expect(heatmapCalls, greaterThanOrEqualTo(2));
      expect(standardsCalls, greaterThanOrEqualTo(2));
      expect(activeProgramCalls, greaterThanOrEqualTo(2));
      expect(programsCalls, greaterThanOrEqualTo(2));
    });

    test('classRosterProvider((orgId, classId)) and programDetailProvider(id) fetch when logged in', () async {
      final adapter = _RecordingAdapter((req) {
        if (req.path == '/organizations/3/classes/99/roster') {
          return _json({
            'classInfo': {'id': 99, 'title': 'Spinning', 'category': 'CARDIO', 'coachName': 'Luis'},
            'confirmedCount': 5,
            'attendedCount': 3,
            'attendees': [],
          });
        }
        if (req.path == '/programs/42') {
          return _json({'id': 42, 'name': 'Fuerza 8w', 'goal': 'STRENGTH'});
        }
        return _json({});
      });
      final container = ProviderContainer(overrides: [
        currentUserIdProvider.overrideWithValue(1),
        dioProvider.overrideWithValue(_makeDio(adapter)),
      ]);
      addTearDown(container.dispose);

      final roster = await container.read(classRosterProvider((3, 99)).future);
      expect(roster.classInfo.title, 'Spinning');
      expect(roster.attendedCount, 3);

      final detail = await container.read(programDetailProvider(42).future);
      expect(detail.name, 'Fuerza 8w');
      expect(detail.goalLabel, 'Fuerza Máxima');
    });
  });

  // =========================================================================
  // 6. Global Ctrl+K Command Palette, Desktop Sidebar & /anatomy + /programs Routes
  // =========================================================================
  group('6. HomeScreen Ctrl+K Command Palette & /anatomy + /programs routes', () {
    Widget buildShellApp(String initialLocation) {
      final router = GoRouter(
        initialLocation: initialLocation,
        routes: [
          ShellRoute(
            builder: (_, __, child) => HomeScreen(child: child),
            routes: [
              GoRoute(path: '/', builder: (_, __) => const Center(child: Text('HomeBody'))),
              GoRoute(path: '/anatomy', builder: (_, __) => const AnatomyStudioScreen()),
              GoRoute(path: '/programs', builder: (_, __) => const MesocyclePlannerScreen()),
            ],
          ),
        ],
      );
      return ProviderScope(
        overrides: [
          currentUserIdProvider.overrideWithValue(null),
          allExercisesProvider.overrideWith((_) async => const []),
          myRoutinesProvider.overrideWith((_) async => const []),
          myRanksProvider.overrideWith((_) async => const []),
        ],
        child: MaterialApp.router(
          theme: AppTheme.darkTheme,
          routerConfig: router,
        ),
      );
    }

    testWidgets('Desktop Sidebar shows Estudio 3D, Mesociclos IA, Ctrl+K pill & global Ctrl+K opens palette', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(buildShellApp('/'));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Estudio 3D'), findsOneWidget);
      expect(find.text('Mesociclos IA'), findsOneWidget);
      expect(find.byKey(const Key('sidebar_command_palette_trigger')), findsOneWidget);
      expect(find.text('Ctrl+K'), findsOneWidget);

      // Trigger global Ctrl+K keyboard shortcut
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();

      expect(find.byType(CommandPaletteDialog), findsOneWidget);

      // Close with Escape
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(CommandPaletteDialog), findsNothing);

      // Tap sidebar search pill -> opens CommandPaletteDialog
      await tester.tap(find.byKey(const Key('sidebar_command_palette_trigger')));
      await tester.pumpAndSettle();
      expect(find.byType(CommandPaletteDialog), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      // Navigate to /anatomy via Desktop Sidebar shortcut
      await tester.tap(find.text('Estudio 3D'));
      await tester.pumpAndSettle();
      expect(find.byType(AnatomyStudioScreen), findsOneWidget);
      expect(find.byType(AnatomyViewer3D), findsOneWidget);

      // Navigate to /programs via Desktop Sidebar shortcut
      await tester.tap(find.text('Mesociclos IA'));
      await tester.pumpAndSettle();
      expect(find.byType(MesocyclePlannerScreen), findsOneWidget);
      expect(find.text('Planificador de Mesociclos IA'), findsOneWidget);

      expect(tester.takeException(), isNull);
    });

    testWidgets('Mobile viewport hides bottom navigation bar cleanly on /anatomy and /programs', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(buildShellApp('/anatomy'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(AnatomyStudioScreen), findsOneWidget);
      expect(find.text('Inicio'), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(buildShellApp('/programs'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(MesocyclePlannerScreen), findsOneWidget);
      expect(find.text('Inicio'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Real routerProvider registers /anatomy and /programs inside HomeScreen ShellRoute', (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final container = ProviderContainer(
        overrides: [
          authStateProvider.overrideWith(
            (ref) => _StaticAuthNotifier(
              ref,
              AuthResponse(
                accessToken: 'tok',
                refreshToken: 'ref',
                userId: 1,
                username: 'carvima',
              ),
            ),
          ),
          activeWorkoutProvider.overrideWith(
            (ref) => ActiveWorkoutNotifier(ref, loggedIn: false),
          ),
          recoveryProvider.overrideWith((_) async => throw StateError('offline')),
          myRanksProvider.overrideWith((_) async => const []),
          activeProgramProvider.overrideWith((_) async => null),
          programsProvider.overrideWith((_) async => const []),
        ],
      );
      addTearDown(container.dispose);

      final router = container.read(routerProvider);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            theme: AppTheme.darkTheme,
            builder: (ctx, child) => MediaQuery(
              data: MediaQuery.of(ctx).copyWith(
                disableAnimations: true,
                textScaler: const TextScaler.linear(1.25),
              ),
              child: child!,
            ),
            routerConfig: router,
          ),
        ),
      );
      await tester.pump();

      router.go('/anatomy');
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byType(AnatomyStudioScreen), findsOneWidget);
      expect(tester.takeException(), isNull);

      router.go('/programs');
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byType(MesocyclePlannerScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  // =========================================================================
  // 7. Adversarial Concurrency, Account Switch, Contract & UX Edge Cases
  // =========================================================================
  group('7. Concurrency races, friends sync, account switch & contract hardening', () {
    test('refresh() vs slow in-flight loadMore() and loadMore() during refresh() never corrupt state', () async {
      final page1Started = Completer<void>();
      final page1Completer = Completer<ResponseBody>();
      final refreshStarted = Completer<void>();
      final refreshCompleter = Completer<ResponseBody>();
      var page0Calls = 0;
      var page1Calls = 0;

      final adapter = _AsyncRecordingAdapter((req) async {
        final page = req.queryParameters['page'] ?? 0;
        if (req.path == '/workouts' && page == 0) {
          page0Calls++;
          if (page0Calls == 1) {
            return _json({
              'content': [_workoutSummaryJson(1, 3000)],
              'page': 0,
              'size': 20,
              'totalElements': 2,
              'totalPages': 2,
              'last': false,
            });
          }
          if (!refreshStarted.isCompleted) refreshStarted.complete();
          return refreshCompleter.future;
        }
        if (req.path == '/workouts' && page == 1) {
          page1Calls++;
          if (!page1Started.isCompleted) page1Started.complete();
          return page1Completer.future;
        }
        return _json({});
      });

      final container = ProviderContainer(overrides: [
        currentUserIdProvider.overrideWithValue(1),
        dioProvider.overrideWithValue(_makeAsyncDio(adapter)),
      ]);
      addTearDown(container.dispose);

      final sub = container.listen(paginatedWorkoutHistoryProvider, (_, __) {});
      addTearDown(sub.close);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(container.read(paginatedWorkoutHistoryProvider).items.map((w) => w.id), [1]);

      // Start slow page 1 loadMore() and wait until the HTTP request actually hits the adapter
      final loadMoreFut = container.read(paginatedWorkoutHistoryProvider.notifier).loadMore();
      await page1Started.future.timeout(const Duration(seconds: 2));
      expect(page1Calls, 1);
      expect(container.read(paginatedWorkoutHistoryProvider).loadingMore, isTrue);

      // Start refresh() while loadMore() is still in flight -> loadingMore must clear immediately!
      final refreshFut = container.read(paginatedWorkoutHistoryProvider.notifier).refresh();
      await refreshStarted.future.timeout(const Duration(seconds: 2));
      expect(container.read(paginatedWorkoutHistoryProvider).loadingMore, isFalse);

      // Attempt another loadMore() WHILE refresh() is in flight -> must be blocked!
      await container.read(paginatedWorkoutHistoryProvider.notifier).loadMore();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(page1Calls, 1, reason: 'loadMore() must be blocked while refresh() is in flight');

      // Complete refresh() FIRST with fresh page 0 ([99]), then slow stale page 1 ([2]) resolves SECOND
      refreshCompleter.complete(_json({
        'content': [_workoutSummaryJson(99, 9900)],
        'page': 0,
        'size': 20,
        'totalElements': 2,
        'totalPages': 2,
        'last': false,
      }));
      await refreshFut;
      expect(container.read(paginatedWorkoutHistoryProvider).items.map((w) => w.id), [99]);

      page1Completer.complete(_json({
        'content': [_workoutSummaryJson(2, 4000)],
        'page': 1,
        'size': 20,
        'totalElements': 2,
        'totalPages': 2,
        'last': true,
      }));
      await loadMoreFut;

      // Stale page 1 MUST have been discarded via _generation!
      final finalState = container.read(paginatedWorkoutHistoryProvider);
      expect(finalState.items.map((w) => w.id), [99]);
      expect(finalState.page, 0);
      expect(finalState.hasMore, isTrue);
      expect(finalState.loadingMore, isFalse);
    });

    test('paginatedFeedProvider("all") discards slow in-flight loadMore() immediately on feedProvider(0) invalidation', () async {
      final page1Started = Completer<void>();
      final slowPage1 = Completer<ResponseBody>();
      final freshPage0Started = Completer<void>();
      final slowFreshPage0 = Completer<ResponseBody>();
      var page0Count = 0;

      final adapter = _AsyncRecordingAdapter((req) async {
        final page = req.queryParameters['page'] ?? 0;
        if (req.path == '/social/feed' && page == 0) {
          page0Count++;
          if (page0Count == 1) {
            return _json({
              'content': [_postJson(1, 'Initial')],
              'page': 0,
              'size': 20,
              'totalElements': 2,
              'totalPages': 2,
              'last': false,
            });
          }
          if (!freshPage0Started.isCompleted) freshPage0Started.complete();
          return slowFreshPage0.future;
        }
        if (req.path == '/social/feed' && page == 1) {
          if (!page1Started.isCompleted) page1Started.complete();
          return slowPage1.future;
        }
        return _json({});
      });

      final container = ProviderContainer(overrides: [
        currentUserIdProvider.overrideWithValue(1),
        dioProvider.overrideWithValue(_makeAsyncDio(adapter)),
      ]);
      addTearDown(container.dispose);

      final sub = container.listen(paginatedFeedProvider('all'), (_, __) {});
      addTearDown(sub.close);
      await container.read(feedProvider(0).future);
      await Future<void>.delayed(Duration.zero);

      // Start slow page 1 and await adapter receipt so it is genuinely in flight
      final loadMoreFut = container.read(paginatedFeedProvider('all').notifier).loadMore();
      await page1Started.future.timeout(const Duration(seconds: 2));
      expect(container.read(paginatedFeedProvider('all')).loadingMore, isTrue);

      // External screen invalidates feedProvider(0) BEFORE page 1 resolves
      container.invalidate(feedProvider(0));
      await freshPage0Started.future.timeout(const Duration(seconds: 2));
      expect(container.read(paginatedFeedProvider('all')).loadingMore, isFalse);

      // Slow page 1 resolves BEFORE fresh page 0 -> MUST be discarded!
      slowPage1.complete(_json({
        'content': [_postJson(2, 'Stale Page 1')],
        'page': 1,
        'size': 20,
        'totalElements': 2,
        'totalPages': 2,
        'last': true,
      }));
      await loadMoreFut;
      expect(container.read(paginatedFeedProvider('all')).items.map((p) => p.id), [1]);

      // Fresh page 0 finally resolves -> clean state!
      slowFreshPage0.complete(_json({
        'content': [_postJson(77, 'Fresh Page 0')],
        'page': 0,
        'size': 20,
        'totalElements': 1,
        'totalPages': 1,
        'last': true,
      }));
      await container.read(feedProvider(0).future);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(paginatedFeedProvider('all')).items.map((p) => p.id), [77]);
    });

    test('paginatedFeedProvider("friends") avoids double-fetch on tab switch and syncs on repeated/failing feedProvider(0) invalidations', () async {
      final allInitialCompleter = Completer<ResponseBody>();
      var allCalls = 0;
      var friendsCalls = 0;
      var failAllNext = false;

      final adapter = _AsyncRecordingAdapter((req) async {
        if (req.path == '/social/feed') {
          allCalls++;
          if (allCalls == 1) return allInitialCompleter.future;
          if (failAllNext) return _json({'error': 'Boom'}, 500);
          return _json({
            'content': [_postJson(100 + allCalls, 'All #$allCalls')],
            'page': 0,
            'size': 20,
            'totalElements': 1,
            'totalPages': 1,
            'last': true,
          });
        }
        if (req.path == '/social/feed/friends') {
          friendsCalls++;
          return _json({
            'content': [_postJson(200 + friendsCalls, 'Friend #$friendsCalls')],
            'page': 0,
            'size': 20,
            'totalElements': 1,
            'totalPages': 1,
            'last': true,
          });
        }
        return _json({});
      });

      final container = ProviderContainer(overrides: [
        currentUserIdProvider.overrideWithValue(1),
        dioProvider.overrideWithValue(_makeAsyncDio(adapter)),
      ]);
      addTearDown(container.dispose);

      // 1. User opens 'all' (feedProvider(0) starts loading), then immediately switches to 'friends'
      final allSub = container.listen(paginatedFeedProvider('all'), (_, __) {});
      final friendsSub = container.listen(paginatedFeedProvider('friends'), (_, __) {});
      addTearDown(friendsSub.close);
      allSub.close();

      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(friendsCalls, 1);

      // 2. feedProvider(0) finishes its initial load -> MUST NOT trigger a spurious 2nd friends fetch!
      allInitialCompleter.complete(_json({
        'content': [_postJson(1, 'All initial')],
        'page': 0,
        'size': 20,
        'totalElements': 1,
        'totalPages': 1,
        'last': true,
      }));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(friendsCalls, 1, reason: 'Completing initial feedProvider(0) load must not double-fetch friends');

      // 3. First external invalidation (even if /social/feed fails with 500!) -> friends MUST refresh!
      failAllNext = true;
      container.invalidate(feedProvider(0));
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(friendsCalls, 2);
      expect(container.read(paginatedFeedProvider('friends')).items.single.id, 202);

      // 4. Second consecutive invalidation while 'all' is still unmounted -> friends MUST refresh again!
      container.invalidate(feedProvider(0));
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(friendsCalls, 3);
      expect(container.read(paginatedFeedProvider('friends')).items.single.id, 203);
    });

    test('paginatedFeedProvider("friends") mounted BEFORE "all" still syncs once feedProvider(0) is invalidated', () async {
      var friendsCalls = 0;
      final adapter = _RecordingAdapter((req) {
        if (req.path == '/social/feed/friends') {
          friendsCalls++;
          return _json({
            'content': [_postJson(300 + friendsCalls, 'Friends #$friendsCalls')],
            'page': 0,
            'size': 20,
            'totalElements': 1,
            'totalPages': 1,
            'last': true,
          });
        }
        return _json({
          'content': [_postJson(1, 'All')],
          'page': 0,
          'size': 20,
          'totalElements': 1,
          'totalPages': 1,
          'last': true,
        });
      });

      final container = ProviderContainer(overrides: [
        currentUserIdProvider.overrideWithValue(1),
        dioProvider.overrideWithValue(_makeDio(adapter)),
      ]);
      addTearDown(container.dispose);

      // Mount 'friends' FIRST (standalone: 0 calls to /social/feed)
      final friendsSub = container.listen(paginatedFeedProvider('friends'), (_, __) {});
      addTearDown(friendsSub.close);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(friendsCalls, 1);
      expect(adapter.requests.where((r) => r.path == '/social/feed'), isEmpty);

      // Later 'all' mounts, then external screen invalidates feedProvider(0)
      final allSub = container.listen(paginatedFeedProvider('all'), (_, __) {});
      addTearDown(allSub.close);
      await container.read(feedProvider(0).future);

      container.invalidate(feedProvider(0));
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(friendsCalls, 2);
      expect(container.read(paginatedFeedProvider('friends')).items.single.id, 302);
    });

    test('account switch (uid 1 -> 2 without intermediate null) leaks zero data across v3.0 & paginated providers', () async {
      final uidProvider = StateProvider<int?>((_) => 1);
      final user1Page1Started = Completer<void>();
      final user1SlowPage1 = Completer<ResponseBody>();

      final adapter = _AsyncRecordingAdapter((req) async {
        // Read active uid at request time to distinguish User 1 vs User 2 payloads
        final page = req.queryParameters['page'] ?? 0;
        if (req.path == '/social/feed' && page == 1) {
          if (!user1Page1Started.isCompleted) user1Page1Started.complete();
          return user1SlowPage1.future;
        }
        final activeUid = req.headers['X-Test-Uid'] as int? ?? 0;
        if (req.path == '/social/feed') {
          return _json({
            'content': [_postJson(activeUid * 100 + 1, 'Feed U$activeUid')],
            'page': 0,
            'size': 20,
            'totalElements': 2,
            'totalPages': 2,
            'last': false,
          });
        }
        if (req.path == '/social/feed/friends') {
          return _json({
            'content': [_postJson(activeUid * 100 + 2, 'Friends U$activeUid')],
            'page': 0,
            'size': 20,
            'totalElements': 1,
            'totalPages': 1,
            'last': true,
          });
        }
        if (req.path == '/workouts') {
          return _json({
            'content': [_workoutSummaryJson(activeUid * 100 + 3, activeUid * 1000.0)],
            'page': 0,
            'size': 20,
            'totalElements': 1,
            'totalPages': 1,
            'last': true,
          });
        }
        if (req.path == '/programs') {
          return _json([
            {'id': activeUid * 10, 'userId': activeUid, 'name': 'Prog U$activeUid', 'goal': 'STRENGTH'},
          ]);
        }
        if (req.path == '/wellness/measurements') {
          return _json({
            'latest': {'id': activeUid, 'measuredOn': '2026-12-04', 'weightKg': 70.0 + activeUid},
            'history': [],
          });
        }
        return _json({});
      });

      final container = ProviderContainer(overrides: [
        currentUserIdProvider.overrideWith((ref) => ref.watch(uidProvider)),
        dioProvider.overrideWith((ref) {
          final d = _makeAsyncDio(adapter);
          d.interceptors.add(InterceptorsWrapper(
            onRequest: (opts, handler) {
              opts.headers['X-Test-Uid'] = ref.read(uidProvider);
              handler.next(opts);
            },
          ));
          return d;
        }),
      ]);
      addTearDown(container.dispose);

      final allSub = container.listen(paginatedFeedProvider('all'), (_, __) {});
      final friendsSub = container.listen(paginatedFeedProvider('friends'), (_, __) {});
      final histSub = container.listen(paginatedWorkoutHistoryProvider, (_, __) {});
      addTearDown(allSub.close);
      addTearDown(friendsSub.close);
      addTearDown(histSub.close);

      await container.read(feedProvider(0).future);
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(container.read(paginatedFeedProvider('all')).items.single.content, 'Feed U1');
      expect(container.read(paginatedFeedProvider('friends')).items.single.content, 'Friends U1');
      expect(container.read(paginatedWorkoutHistoryProvider).items.single.id, 103);
      expect((await container.read(programsProvider.future)).single.name, 'Prog U1');
      expect((await container.read(bodyMeasurementsProvider.future)).latest?.weightKg, 71.0);

      // Start slow User 1 loadMore() and await adapter receipt BEFORE switching to User 2
      final user1LoadMore = container.read(paginatedFeedProvider('all').notifier).loadMore();
      await user1Page1Started.future.timeout(const Duration(seconds: 2));

      // Switch directly from uid 1 -> 2 (NO intermediate null)
      container.read(uidProvider.notifier).state = 2;
      await container.read(feedProvider(0).future);
      await Future<void>.delayed(const Duration(milliseconds: 25));

      // Now User 1's slow page-1 response arrives -> MUST NOT leak into User 2!
      user1SlowPage1.complete(_json({
        'content': [_postJson(999, 'Leaked U1 Post')],
        'page': 1,
        'size': 20,
        'totalElements': 2,
        'totalPages': 2,
        'last': true,
      }));
      await user1LoadMore;
      await Future<void>.delayed(const Duration(milliseconds: 10));

      expect(container.read(paginatedFeedProvider('all')).items.map((p) => p.content), ['Feed U2']);
      expect(container.read(paginatedFeedProvider('friends')).items.map((p) => p.content), ['Friends U2']);
      expect(container.read(paginatedWorkoutHistoryProvider).items.map((w) => w.id), [203]);
      expect((await container.read(programsProvider.future)).single.name, 'Prog U2');
      expect((await container.read(bodyMeasurementsProvider.future)).latest?.weightKg, 72.0);
    });

    test('repository normalization, clearing notes on upsertMeasurement, NaN/invalid date guards & programDetailProvider invalidation', () async {
      var detailCalls = 0;
      final adapter = _RecordingAdapter((req) {
        if (req.path == '/programs/42') {
          detailCalls++;
          return _json({'id': 42, 'name': 'Mesociclo #$detailCalls', 'goal': 'HYPERTROPHY'});
        }
        if (req.path == '/workouts/active') return _noContent();
        if (req.method == 'POST' && req.path == '/workouts') {
          return _json({'id': 5, 'userId': 1, 'startedAt': '2026-12-04T09:00:00', 'isLive': true, 'sets': []}, 201);
        }
        if (req.method == 'PUT' && req.path == '/workouts/5/finish') {
          return _json({'id': 5, 'userId': 1, 'startedAt': '2026-12-04T09:00:00', 'finishedAt': '2026-12-04T09:30:00', 'isLive': false, 'sets': []});
        }
        if (req.path == '/rankings/me' || req.path == '/gamification/badges') return _json([]);
        if (req.path == '/gamification/streak') return _json({'currentStreak': 1, 'longestStreak': 1});
        if (req.path == '/wellness/today') return _json({'today': {'date': '2026-12-04'}, 'meals': [], 'recentDays': []});
        if (req.path == '/stats/recovery') return _json({'overall': 80, 'muscles': []});
        if (req.path.endsWith('/classes/recurring')) return _json([], 201);
        return _json({});
      });
      final dio = _makeDio(adapter);

      // 1. WellnessRepository.upsertMeasurement sends empty notes so backend clears notes to null
      await WellnessRepository(dio).upsertMeasurement(weightKg: 80.0, notes: '   ');
      expect(adapter.requests.last.data.containsKey('notes'), isTrue);
      expect(adapter.requests.last.data['notes'], '');

      // 2. ProgramRepository & CoachingRepository normalize goal case to uppercase enum
      await ProgramRepository(dio).generateProgram(goal: ' hypertrophy ');
      expect(adapter.requests.last.data['goal'], 'HYPERTROPHY');

      await CoachingRepository(dio).assignProgram(1, 2, goal: ' strength ');
      expect(adapter.requests.last.data['goal'], 'STRENGTH');

      // 3. OrganizationRepository trims recurring class date/time/text fields
      await OrganizationRepository(dio).createRecurringClasses(
        1,
        title: '  HIIT  ',
        category: ' HIIT ',
        coachName: ' Ana ',
        startDate: ' 2026-12-07 ',
        startTimeOfDay: ' 18:30 ',
        daysOfWeek: const [1, 3],
      );
      expect(adapter.requests.last.data['title'], 'HIIT');
      expect(adapter.requests.last.data['startDate'], '2026-12-07');
      expect(adapter.requests.last.data['startTimeOfDay'], '18:30');

      // 4. TrainingHeatmap skips invalid dates; LiftStandard guards NaN progress & kgToNext
      const badHeatmap = TrainingHeatmap(days: [
        HeatmapDay(date: 'not-a-date', workouts: 3, volumeKg: 9999),
        HeatmapDay(date: '2026-12-04', workouts: 1, volumeKg: 5000, intensityLevel: 2),
      ]);
      final items = badHeatmap.toHeatmapDayItems();
      expect(items.length, 1);
      expect(items.single.dateKey, '2026-12-04');

      const nanLift = LiftStandard(
        liftKey: 'SQUAT',
        liftName: 'Sentadilla',
        muscleGroup: 'QUADRICEPS',
        tierProgressPct: double.nan,
        kgToNextTier: double.nan,
      );
      final liftItem = nanLift.toLiftStandardItem();
      expect(liftItem.tierProgress, 0.0);
      expect(liftItem.kgToNextTier, isNull);

      // 5. ActiveWorkoutNotifier.finish() also invalidates programDetailProvider(42)
      final container = ProviderContainer(overrides: [
        currentUserIdProvider.overrideWithValue(1),
        dioProvider.overrideWithValue(dio),
      ]);
      addTearDown(container.dispose);
      final detailSub = container.listen(programDetailProvider(42), (_, __) {});
      addTearDown(detailSub.close);
      await container.read(programDetailProvider(42).future);
      expect(detailCalls, 1);

      await container.read(activeWorkoutProvider.notifier).start();
      await container.read(activeWorkoutProvider.notifier).finish();
      await container.read(programDetailProvider(42).future);
      expect(detailCalls, 2);
    });

    testWidgets('HomeScreen Meta+K opens Command Palette and executing search navigates to /programs and /anatomy', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final router = GoRouter(
        initialLocation: '/',
        routes: [
          ShellRoute(
            builder: (_, __, child) => HomeScreen(child: child),
            routes: [
              GoRoute(path: '/', builder: (_, __) => const Center(child: Text('HomeBody'))),
              GoRoute(path: '/anatomy', builder: (_, __) => const AnatomyStudioScreen()),
              GoRoute(path: '/programs', builder: (_, __) => const MesocyclePlannerScreen()),
            ],
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserIdProvider.overrideWithValue(null),
            allExercisesProvider.overrideWith((_) async => const []),
            myRoutinesProvider.overrideWith((_) async => const []),
            myRanksProvider.overrideWith((_) async => const []),
          ],
          child: MaterialApp.router(
            theme: AppTheme.darkTheme,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Trigger with Meta+K (macOS shortcut)
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pumpAndSettle();
      expect(find.byType(CommandPaletteDialog), findsOneWidget);

      // Search 'mesociclos' and press Enter -> navigates to /programs
      await tester.enterText(find.byKey(const Key('command_palette_search_input')), 'mesociclos');
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(MesocyclePlannerScreen), findsOneWidget);

      // Re-open with Ctrl+K, search 'estudio 3d', press Enter -> navigates to /anatomy
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(find.byType(CommandPaletteDialog), findsOneWidget);

      await tester.enterText(find.byKey(const Key('command_palette_search_input')), 'estudio');
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(AnatomyStudioScreen), findsOneWidget);

      expect(tester.takeException(), isNull);
    });

    testWidgets('RankEmblem locked icon uses accessible textSecondary contrast on dark obsidian hex', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(
            body: Center(child: RankEmblem('BRONZE_1', locked: true)),
          ),
        ),
      );
      final lockIcon = tester.widget<Icon>(find.byIcon(Icons.lock));
      expect(lockIcon.color, AppTheme.textSecondary);
      expect(
        contrastRatio(lockIcon.color!, AppTheme.cardHigh),
        greaterThanOrEqualTo(5.0),
      );
      expect(tester.takeException(), isNull);
    });
  });
}

class _StaticAuthNotifier extends AuthNotifier {
  _StaticAuthNotifier(Ref ref, AuthResponse auth)
      : super(ref, _StaticAuthRepo(auth)) {
    state = AsyncValue.data(auth);
  }
}

class _StaticAuthRepo extends AuthRepository {
  final AuthResponse _auth;
  _StaticAuthRepo(this._auth) : super(Dio(), const _NoopSecureStorage());

  @override
  Future<String?> getToken() async => _auth.accessToken;
  @override
  Future<int?> getUserId() async => _auth.userId;
  @override
  Future<String?> getUsername() async => _auth.username;
  @override
  Future<String?> getRefreshToken() async => _auth.refreshToken;
}

class _NoopSecureStorage extends FlutterSecureStorage {
  const _NoopSecureStorage();
  @override
  Future<String?> read({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      null;
}
