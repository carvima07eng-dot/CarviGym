import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../config/api_config.dart';
import '../services/pending_set_queue.dart';
import 'auth_provider.dart';
import 'boss_provider.dart';
import 'coaching_provider.dart';
import 'gamification_provider.dart';
import 'organization_provider.dart';
import 'program_provider.dart';
import 'progress_provider.dart';
import 'ranking_provider.dart';
import 'stats_provider.dart';
import 'user_provider.dart';
import 'wellness_provider.dart';
import '../models/boss.dart';
import '../models/exercise.dart';
import '../models/gamification.dart';
import '../models/progress.dart';
import '../models/ranking.dart';
import '../models/recovery.dart';
import '../models/routine.dart';
import '../models/stats.dart';
import '../models/wellness.dart';
import '../models/workout.dart';
import '../models/workout_set.dart';
import '../repositories/api_client.dart';
import '../repositories/gamification_repository.dart';
import '../repositories/ranking_repository.dart';
import '../repositories/routine_repository.dart';
import '../repositories/workout_repository.dart';
import '../services/workout_sound_service.dart';

class PlannedExercise {
  final int exerciseId;
  final String name;
  final String muscleGroup;
  final int? targetSets;
  final String? targetReps;
  final double? targetWeight;
  final int restSeconds;
  final String? supersetGroup;
  final String? routineNotes;

  const PlannedExercise({
    required this.exerciseId,
    required this.name,
    required this.muscleGroup,
    this.targetSets,
    this.targetReps,
    this.targetWeight,
    this.restSeconds = 90,
    this.supersetGroup,
    this.routineNotes,
  });

  PlannedExercise copyWith({
    int? exerciseId,
    String? name,
    String? muscleGroup,
    int? targetSets,
    String? targetReps,
    double? targetWeight,
    int? restSeconds,
    String? supersetGroup,
    bool clearSupersetGroup = false,
    String? routineNotes,
    bool clearRoutineNotes = false,
  }) =>
      PlannedExercise(
        exerciseId: exerciseId ?? this.exerciseId,
        name: name ?? this.name,
        muscleGroup: muscleGroup ?? this.muscleGroup,
        targetSets: targetSets ?? this.targetSets,
        targetReps: targetReps ?? this.targetReps,
        targetWeight: targetWeight ?? this.targetWeight,
        restSeconds: restSeconds ?? this.restSeconds,
        supersetGroup:
            clearSupersetGroup ? null : (supersetGroup ?? this.supersetGroup),
        routineNotes:
            clearRoutineNotes ? null : (routineNotes ?? this.routineNotes),
      );

  Map<String, dynamic> toJson() => {
        'exerciseId': exerciseId,
        'name': name,
        'muscleGroup': muscleGroup,
        if (targetSets != null) 'targetSets': targetSets,
        if (targetReps != null) 'targetReps': targetReps,
        if (targetWeight != null) 'targetWeight': targetWeight,
        'restSeconds': restSeconds,
        if (supersetGroup != null && supersetGroup!.isNotEmpty)
          'supersetGroup': supersetGroup,
        if (routineNotes != null && routineNotes!.isNotEmpty)
          'routineNotes': routineNotes,
      };

  factory PlannedExercise.fromJson(Map<String, dynamic> json) =>
      PlannedExercise(
        exerciseId: (json['exerciseId'] as num?)?.toInt() ?? 0,
        name: json['name']?.toString() ?? '',
        muscleGroup: json['muscleGroup']?.toString() ?? '',
        targetSets: (json['targetSets'] as num?)?.toInt(),
        targetReps: json['targetReps']?.toString(),
        targetWeight: (json['targetWeight'] as num?)?.toDouble(),
        restSeconds: (json['restSeconds'] as num?)?.toInt() ?? 90,
        supersetGroup: json['supersetGroup']?.toString(),
        routineNotes: json['routineNotes']?.toString(),
      );
}

/// Lightweight local draft persisted via `SafeStorage` so an active workout
/// preserves its routine plan, rest presets, superset links, swaps, and running
/// rest timer across OS process kills or app restarts.
class ActiveWorkoutDraft {
  final int workoutId;
  final int? routineId;
  final List<PlannedExercise> plan;
  final int? restTimerEndEpochMs;
  final int? restTimerTotalSeconds;

  const ActiveWorkoutDraft({
    required this.workoutId,
    this.routineId,
    this.plan = const [],
    this.restTimerEndEpochMs,
    this.restTimerTotalSeconds,
  });

  static String storageKey(int userId) => 'active_workout_draft_$userId';

  Map<String, dynamic> toJson() => {
        'workoutId': workoutId,
        if (routineId != null) 'routineId': routineId,
        'plan': [for (final p in plan) p.toJson()],
        if (restTimerEndEpochMs != null)
          'restTimerEndEpochMs': restTimerEndEpochMs,
        if (restTimerTotalSeconds != null)
          'restTimerTotalSeconds': restTimerTotalSeconds,
      };

  String encode() => jsonEncode(toJson());

  static ActiveWorkoutDraft? tryDecode(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final map = Map<String, dynamic>.from(decoded);
      final workoutId = (map['workoutId'] as num?)?.toInt();
      if (workoutId == null || workoutId <= 0) return null;
      final plan = (map['plan'] as List?)
              ?.whereType<Map>()
              .map((e) => PlannedExercise.fromJson(Map<String, dynamic>.from(e)))
              .where((p) => p.exerciseId > 0)
              .toList() ??
          const <PlannedExercise>[];
      return ActiveWorkoutDraft(
        workoutId: workoutId,
        routineId: (map['routineId'] as num?)?.toInt(),
        plan: plan,
        restTimerEndEpochMs: (map['restTimerEndEpochMs'] as num?)?.toInt(),
        restTimerTotalSeconds: (map['restTimerTotalSeconds'] as num?)?.toInt(),
      );
    } catch (_) {
      return null;
    }
  }
}

/// Best previous set of an exercise, used for "last time" hints and weight suggestions.
class LastPerformance {
  final double weight;
  final int reps;
  final DateTime date;
  final double? rpe;
  const LastPerformance(this.weight, this.reps, this.date, {this.rpe});
}

/// Historical "Ghost" benchmark for an exercise: highest single-session volume & best 1RM.
class GhostTarget {
  final double bestSessionVolume;
  final double best1RM;
  final DateTime date;
  const GhostTarget({
    required this.bestSessionVolume,
    required this.best1RM,
    required this.date,
  });
}

class WorkoutSession {
  final Workout workout;
  final List<PlannedExercise> plan;

  /// Sets recorded before this workout started, per exercise, oldest first.
  final Map<int, List<ProgressionData>> history;

  /// Rich last-N-sessions history per exercise from `GET /workouts/exercises/history`.
  final Map<int, List<ExerciseSessionHistory>> recentSessions;
  final Set<int> failedHistory;

  /// Null if the baseline snapshot failed to load, so finish() won't report false PRs/badges.
  final List<UserRank>? ranksBefore;
  final Set<String>? badgesBefore;

  /// Optional readiness score (0..100) for auto-regulating progressive overload.
  final int? readinessScore;

  /// True when the user's Deload Shield is active, reducing target load safely.
  final bool deloadShieldActive;

  /// True when the user's active mesocycle day is a scheduled deload session.
  final bool isDeloadDay;

  /// Optional target RPE from the active mesocycle session.
  final double? targetRpe;

  const WorkoutSession({
    required this.workout,
    required this.plan,
    required this.history,
    this.recentSessions = const {},
    this.failedHistory = const {},
    required this.ranksBefore,
    required this.badgesBefore,
    this.readinessScore,
    this.deloadShieldActive = false,
    this.isDeloadDay = false,
    this.targetRpe,
  });

  WorkoutSession copyWith({
    Workout? workout,
    List<PlannedExercise>? plan,
    Map<int, List<ProgressionData>>? history,
    Map<int, List<ExerciseSessionHistory>>? recentSessions,
    Set<int>? failedHistory,
    List<UserRank>? ranksBefore,
    Set<String>? badgesBefore,
    int? readinessScore,
    bool? deloadShieldActive,
    bool? isDeloadDay,
    double? targetRpe,
  }) =>
      WorkoutSession(
        workout: workout ?? this.workout,
        plan: plan ?? this.plan,
        history: history ?? this.history,
        recentSessions: recentSessions ?? this.recentSessions,
        failedHistory: failedHistory ?? this.failedHistory,
        ranksBefore: ranksBefore ?? this.ranksBefore,
        badgesBefore: badgesBefore ?? this.badgesBefore,
        readinessScore: readinessScore ?? this.readinessScore,
        deloadShieldActive: deloadShieldActive ?? this.deloadShieldActive,
        isDeloadDay: isDeloadDay ?? this.isDeloadDay,
        targetRpe: targetRpe ?? this.targetRpe,
      );

  /// All logged sets (including warmups) for [exerciseId].
  List<WorkoutSet> setsFor(int exerciseId) =>
      workout.sets.where((s) => s.exerciseId == exerciseId).toList();

  /// Only effective working sets (`NORMAL`, `DROPSET`, `FAILURE`) for [exerciseId].
  List<WorkoutSet> workingSetsFor(int exerciseId) =>
      workout.sets.where((s) => s.exerciseId == exerciseId && s.isWorking).toList();

  /// Total volume of working sets across the active workout (warmups excluded).
  double get workingVolume => workout.sets
      .where((s) => s.isWorking)
      .fold(0.0, (sum, s) => sum + s.weight * s.reps);

  int get workingSetsCount => workout.sets.where((s) => s.isWorking).length;

  int get warmupSetsCount => workout.sets.where((s) => !s.isWorking).length;

  /// Count of logged working sets grouped by muscle group for live 3D telemetry.
  Map<String, int> get workedMuscleSetCounts {
    final counts = <String, int>{};
    for (final s in workout.sets) {
      if (!s.isWorking || s.muscleGroup.trim().isEmpty) continue;
      counts[s.muscleGroup] = (counts[s.muscleGroup] ?? 0) + 1;
    }
    return counts;
  }

  List<ExerciseSessionHistory> sessionsFor(int exerciseId) =>
      recentSessions[exerciseId] ?? const [];

  ExerciseSessionHistory? latestSession(int exerciseId) {
    final list = recentSessions[exerciseId];
    return (list != null && list.isNotEmpty) ? list.first : null;
  }

  double bestBefore(int exerciseId) {
    var best = (history[exerciseId] ?? const <ProgressionData>[])
        .fold(0.0, (m, p) => p.estimated1RM > m ? p.estimated1RM : m);
    for (final sess in recentSessions[exerciseId] ?? const <ExerciseSessionHistory>[]) {
      final b = sess.records?.best1RM ?? sess.bestWorking1RM ?? 0.0;
      if (b > best) best = b;
    }
    return best;
  }

  /// Best historical session volume + 1RM for Ghost Mode racing.
  GhostTarget? ghostTarget(int exerciseId) {
    final records = latestSession(exerciseId)?.records;
    if (records != null && records.ghostVolume > 0 && records.ghostDate != null) {
      return GhostTarget(
        bestSessionVolume: records.ghostVolume,
        best1RM: records.ghostBest1RM,
        date: records.ghostDate!,
      );
    }

    // Older servers only supply per-session totals.
    final sessions = sessionsFor(exerciseId).where((s) => s.workingVolume > 0);
    if (sessions.isNotEmpty) {
      final best = sessions.reduce(
        (a, b) => a.workingVolume >= b.workingVolume ? a : b,
      );
      return GhostTarget(
        bestSessionVolume: best.workingVolume,
        best1RM: best.bestWorking1RM ?? 0.0,
        date: best.date ?? DateTime.now(),
      );
    }

    // Progression snapshots may lack workout IDs. Never merge unrelated sets
    // based on their calendar day, even when timestamps are close.
    final byWorkout = <Object, GhostTarget>{};
    for (final p in history[exerciseId] ?? const <ProgressionData>[]) {
      final date = DateTime.tryParse(p.date);
      if (date == null) continue;
      final key = p.workoutId ?? p;
      final previous = byWorkout[key];
      final best = previous?.best1RM ?? 0;
      final load = p.weight > 0 ? p.weight : 1.0;
      byWorkout[key] = GhostTarget(
        bestSessionVolume: (previous?.bestSessionVolume ?? 0) + load * p.reps,
        best1RM: best > p.estimated1RM ? best : p.estimated1RM,
        date: date,
      );
    }
    final targets = byWorkout.values.where((g) => g.bestSessionVolume > 0);
    if (targets.isEmpty) return null;
    return targets.reduce(
      (a, b) => a.bestSessionVolume >= b.bestSessionVolume ? a : b,
    );
  }

  /// Working volume accumulated for [exerciseId] in the current session (warmups excluded).
  double currentExerciseVolume(int exerciseId) =>
      workingSetsFor(exerciseId).fold(0.0, (sum, s) {
        final load = s.weight > 0 ? s.weight : 1.0;
        return sum + load * s.reps;
      });

  LastPerformance? lastPerformance(int exerciseId) {
    for (final session in sessionsFor(exerciseId)) {
      final top = session.topWorkingSet;
      if (top == null) continue;
      return LastPerformance(
        top.weight,
        top.reps,
        session.date ?? DateTime.now(),
        rpe: top.rpe,
      );
    }

    final h = history[exerciseId];
    if (h == null || h.isEmpty) return null;
    final date = DateTime.tryParse(h.last.date);
    if (date == null) return null;
    final id = h.last.workoutId;
    final top = id == null
        ? h.last
        : h.where((p) => p.workoutId == id).reduce((a, b) =>
            a.weight > b.weight || (a.weight == b.weight && a.reps >= b.reps) ? a : b);
    return LastPerformance(top.weight, top.reps, date);
  }

  static double _roundLoad(double raw) {
    if (raw <= 0) return 0.0;
    final step = raw >= 20 ? 2.5 : 0.5;
    return (raw / step).round() * step;
  }

  /// Auto-regulated progressive overload (working sets only — warmups never skew targets!):
  /// - Mirrors the last completed WORKING set if already working on the exercise.
  /// - Scales load back (-15%) when Deload Shield or mesocycle deload day is active.
  /// - Auto-regulates when Readiness is low (<55 holds load; <40 trims -5%) or last RPE >= 9.5.
  /// - Never adds +1 kg to 0 kg bodyweight exercises (adds +1 rep instead).
  ({double weight, int reps})? suggestion(
    int exerciseId, {
    int? readinessScore,
    bool? deloadShieldActive,
  }) {
    final done = workingSetsFor(exerciseId);
    if (done.isNotEmpty) return (weight: done.last.weight, reps: done.last.reps);
    final last = lastPerformance(exerciseId);
    if (last == null) return null;

    final effectiveDeload =
        (deloadShieldActive ?? this.deloadShieldActive) || isDeloadDay;
    final effectiveReadiness = readinessScore ?? this.readinessScore;

    if (effectiveDeload) {
      if (last.weight <= 0) {
        return (weight: 0.0, reps: last.reps > 2 ? last.reps - 1 : last.reps);
      }
      return (weight: _roundLoad(last.weight * 0.85), reps: last.reps);
    }

    if (effectiveReadiness != null && effectiveReadiness < 55) {
      if (last.weight <= 0) {
        return (weight: 0.0, reps: last.reps);
      }
      if (effectiveReadiness < 40) {
        return (weight: _roundLoad(last.weight * 0.95), reps: last.reps);
      }
      return (weight: last.weight, reps: last.reps);
    }

    if (last.rpe != null && last.rpe! >= 9.5) {
      return (weight: last.weight, reps: last.reps);
    }

    if (last.weight <= 0) {
      return (weight: 0.0, reps: last.reps + 1);
    }
    if (last.reps >= 8) {
      final step = last.weight >= 20 ? 2.5 : 1.0;
      return (weight: last.weight + step, reps: last.reps);
    }
    return (weight: last.weight, reps: last.reps + 1);
  }

  /// A working set is a PR when its estimated 1RM beats every earlier working set of that exercise.
  /// Warmup sets are NEVER counted as PRs.
  bool isPR(WorkoutSet set) {
    if (!set.isWorking) return false;
    final e1rm = set.estimated1RM ?? 0;
    if (e1rm <= 0) return false;
    final earlier = workingSetsFor(set.exerciseId)
        .where((s) => s.id < set.id)
        .fold(0.0, (m, s) => (s.estimated1RM ?? 0) > m ? s.estimated1RM! : m);
    final before = bestBefore(set.exerciseId);
    // First ever working set with a valid performance score is a PR.
    if (before <= 0) return e1rm > earlier;
    return e1rm > before && e1rm > earlier;
  }

  List<PlannedExercise> get orderedExercises {
    final ids = plan.map((p) => p.exerciseId).toSet();
    final extra = <PlannedExercise>[];
    for (final s in workout.sets) {
      if (ids.add(s.exerciseId)) {
        extra.add(
          PlannedExercise(
            exerciseId: s.exerciseId,
            name: s.exerciseName,
            muscleGroup: s.muscleGroup,
            supersetGroup: s.supersetGroup,
          ),
        );
      }
    }
    return [...plan, ...extra];
  }
}

class PersonalRecordHit {
  final String exerciseName;
  final double oneRM;
  final double previous;
  final double weight;
  final int reps;
  final bool verified;
  final int? formScore;
  const PersonalRecordHit(
    this.exerciseName,
    this.oneRM,
    this.previous,
    this.weight,
    this.reps, {
    this.verified = false,
    this.formScore,
  });
}

class RankChange {
  final String muscle;
  final String? from;
  final String to;
  final int pointsGained;
  const RankChange(this.muscle, this.from, this.to, this.pointsGained);
}

class WorkoutResult {
  final Workout workout;
  final List<PersonalRecordHit> records;
  final List<RankChange> rankChanges;
  final List<Badge> newBadges;
  final int streak;
  final XpAward? xp;
  final BossHit? bossHit;
  const WorkoutResult({
    required this.workout,
    required this.records,
    required this.rankChanges,
    required this.newBadges,
    required this.streak,
    this.xp,
    this.bossHit,
  });
}

final Expando<List<int?>> _lastActiveDraftUserIds =
    Expando<List<int?>>('lastActiveDraftUserIds');

final activeWorkoutProvider =
    StateNotifierProvider<ActiveWorkoutNotifier, AsyncValue<WorkoutSession?>>(
        (ref) {
  final userId = ref.watch(currentUserIdProvider);
  final slot = _lastActiveDraftUserIds[ref.container] ??= <int?>[null];
  if (userId == null && slot[0] != null) {
    final prevUid = slot[0]!;
    slot[0] = null;
    unawaited(
      ref
          .read(secureStorageProvider)
          .delete(key: ActiveWorkoutDraft.storageKey(prevUid)),
    );
  } else if (userId != null) {
    slot[0] = userId;
  }
  return ActiveWorkoutNotifier(ref, loggedIn: userId != null, userId: userId);
});

class ActiveWorkoutNotifier extends StateNotifier<AsyncValue<WorkoutSession?>> {
  final Ref _ref;
  final int? _userId;
  int _generation = 0;
  Future<void>? _startInFlight;
  PendingSetQueue? _queue;
  bool _closing = false;
  int _setMutationsInFlight = 0;

  void _assertSetMutationAllowed() {
    if (_closing || session == null) {
      throw StateError('No hay ningún entrenamiento activo');
    }
  }

  ActiveWorkoutNotifier(this._ref, {required bool loggedIn, int? userId})
      : _userId = userId,
        super(loggedIn ? const AsyncValue.loading() : const AsyncValue.data(null)) {
    if (loggedIn) _loadActive();
  }

  WorkoutRepository get _workouts => _ref.read(workoutRepositoryProvider);
  WorkoutSession? get session => state.valueOrNull;

  int? get _effectiveUserId => _userId ?? _ref.read(currentUserIdProvider);

  Future<void> _persistDraft(WorkoutSession s) async {
    final uid = _effectiveUserId;
    if (uid == null) return;
    try {
      final timerNotifier = _ref.read(restTimerProvider.notifier);
      final timerState = _ref.read(restTimerProvider);
      final draft = ActiveWorkoutDraft(
        workoutId: s.workout.id,
        routineId: s.workout.routineId,
        plan: s.plan,
        restTimerEndEpochMs: timerState.active ? timerNotifier.endEpochMs : null,
        restTimerTotalSeconds: timerState.active ? timerState.total : null,
      );
      await _ref
          .read(secureStorageProvider)
          .write(key: ActiveWorkoutDraft.storageKey(uid), value: draft.encode());
    } catch (_) {
      // Never block workout logging if local storage is unavailable.
    }
  }

  Future<ActiveWorkoutDraft?> _readDraft() async {
    final uid = _effectiveUserId;
    if (uid == null) return null;
    try {
      final raw = await _ref
          .read(secureStorageProvider)
          .read(key: ActiveWorkoutDraft.storageKey(uid));
      return ActiveWorkoutDraft.tryDecode(raw);
    } catch (_) {
      return null;
    }
  }

  Future<void> _clearDraft([int? explicitUid]) async {
    final uid = explicitUid ?? _effectiveUserId;
    if (uid == null) return;
    try {
      await _ref
          .read(secureStorageProvider)
          .delete(key: ActiveWorkoutDraft.storageKey(uid));
    } catch (_) {}
  }

  /// Syncs the current rest timer countdown into the persisted active-workout draft.
  Future<void> syncDraftRestTimer() async {
    final s = session;
    if (s == null) return;
    await _persistDraft(s);
  }

  static List<PlannedExercise> _planFromRoutine(Routine routine) => [
        for (final e in routine.exercises)
          PlannedExercise(
            exerciseId: e.exerciseId,
            name: e.exerciseName,
            muscleGroup: e.muscleGroup,
            targetSets: e.targetSets,
            targetReps: e.targetReps,
            targetWeight: e.targetWeight,
            restSeconds: e.restSeconds,
            supersetGroup: e.supersetGroup,
            routineNotes: e.notes,
          ),
      ];

  Future<void> _loadActive() async {
    final gen = ++_generation;
    try {
      final active = await _workouts.getActiveWorkout();
      if (!mounted || gen != _generation) return;
      if (active == null) {
        await _clearDraft();
        if (!mounted || gen != _generation) return;
        state = const AsyncValue.data(null);
        return;
      }

      var restoredPlan = <PlannedExercise>[];
      final draft = await _readDraft();
      if (!mounted || gen != _generation) return;
      if (draft != null && draft.workoutId == active.id) {
        restoredPlan = draft.plan;
        if (draft.restTimerEndEpochMs != null) {
          _ref.read(restTimerProvider.notifier).restore(
                totalSeconds: draft.restTimerTotalSeconds ?? 90,
                endEpochMs: draft.restTimerEndEpochMs!,
              );
        }
      }
      if (restoredPlan.isEmpty && active.routineId != null) {
        try {
          final routine = await _ref
              .read(routineRepositoryProvider)
              .getRoutine(active.routineId!)
              .timeout(const Duration(seconds: 4));
          if (!mounted || gen != _generation) return;
          restoredPlan = _planFromRoutine(routine);
        } catch (_) {
          // Offline or deleted routine: fall back gracefully to logged sets.
        }
      }

      final normalized = _withSets(active, active.sets);
      final initial = WorkoutSession(
        workout: normalized,
        plan: restoredPlan,
        history: const {},
        recentSessions: const {},
        ranksBefore: null,
        badgesBefore: null,
      );
      state = AsyncValue.data(initial);
      unawaited(_restorePendingSets());
      unawaited(_persistDraft(initial));
      unawaited(_hydrateSession(gen, initial));
    } catch (e, st) {
      if (mounted && gen == _generation) {
        state = AsyncValue.error(e, st);
      }
    }
  }

  void refresh() => _loadActive();

  Future<void> _hydrateSession(int gen, WorkoutSession initial) async {
    final ranking = _ref.read(rankingRepositoryProvider);
    final gamification = _ref.read(gamificationRepositoryProvider);
    final loggedIn = _effectiveUserId != null;

    Future<WellnessOverview?> loadWellness() async {
      final cached = _ref.read(wellnessOverviewProvider).valueOrNull;
      if (cached != null) return cached;
      if (!loggedIn) return null;
      try {
        return await _ref
            .read(wellnessOverviewProvider.future)
            .timeout(const Duration(seconds: 3));
      } catch (_) {
        return null;
      }
    }

    Future<Recovery?> loadRecovery() async {
      final cached = _ref.read(recoveryProvider).valueOrNull;
      if (cached != null) return cached;
      if (!loggedIn) return null;
      try {
        return await _ref
            .read(recoveryProvider.future)
            .timeout(const Duration(seconds: 3));
      } catch (_) {
        return null;
      }
    }

    Future<({bool isDeload, double? targetRpe})> loadMesocycleContext() async {
      final cached = _ref.read(activeProgramProvider).valueOrNull;
      final nextDay = cached?.nextDay;
      if (nextDay != null) {
        return (
          isDeload: nextDay.isDeload,
          targetRpe: nextDay.intensityRpeTarget > 0
              ? nextDay.intensityRpeTarget
              : null,
        );
      }
      return (isDeload: false, targetRpe: null);
    }

    final ids = initial.orderedExercises.map((e) => e.exerciseId).toList();
    unawaited(_loadRecentHistory(initial, ids));
    final results = await Future.wait<Object?>([
      ranking
          .getMyRanks()
          .timeout(const Duration(seconds: 3))
          .then<List<UserRank>?>((v) => v)
          .catchError((_) => null),
      gamification
          .getBadges()
          .timeout(const Duration(seconds: 3))
          .then<List<Badge>?>((v) => v)
          .catchError((_) => null),
      loadWellness(),
      loadRecovery(),
      loadMesocycleContext(),
    ]);
    if (!mounted || gen != _generation) return;

    final current = session;
    if (current == null || current.workout.id != initial.workout.id) return;

    final ranksBefore = results[0] as List<UserRank>?;
    final badgesList = results[1] as List<Badge>?;
    final wellness = results[2] as WellnessOverview?;
    final recovery = results[3] as Recovery?;
    final meso = results[4] as ({bool isDeload, double? targetRpe});

    final readinessScore =
        wellness?.today.readinessScore ?? recovery?.suggestion?.readiness;
    final deloadShieldActive =
        recovery?.biomechanics?.deloadShieldActive ?? false;

    state = AsyncValue.data(
      current.copyWith(
        ranksBefore: ranksBefore ?? current.ranksBefore,
        badgesBefore: badgesList == null
            ? current.badgesBefore
            : {for (final b in badgesList) if (b.unlocked) b.code},
        readinessScore: readinessScore ?? current.readinessScore,
        deloadShieldActive: deloadShieldActive || current.deloadShieldActive,
        isDeloadDay: meso.isDeload || current.isDeloadDay,
        targetRpe: meso.targetRpe ?? current.targetRpe,
      ),
    );
  }

  Future<void> _loadRecentHistory(WorkoutSession initial, List<int> ids) async {
    if (ids.isEmpty) return;
    final gen = _generation;
    Map<int, List<ExerciseSessionHistory>>? loaded;
    try {
      loaded = await _workouts
          .getBatchExerciseHistory(ids, sessions: 3)
          .timeout(const Duration(seconds: 8));
    } catch (_) {
      // Retain already loaded exercises and let the athlete retry this batch.
    }
    if (!mounted || gen != _generation) return;
    final current = session;
    if (current == null || current.workout.id != initial.workout.id) return;
    final failed = {...current.failedHistory}..removeAll(ids);
    if (loaded == null) failed.addAll(ids);
    state = AsyncValue.data(current.copyWith(
      recentSessions: {...current.recentSessions, ...?loaded},
      failedHistory: failed,
    ));
  }

  Future<void> retryHistory() async {
    final current = session;
    if (current == null || current.failedHistory.isEmpty) return;
    final ids = current.failedHistory.toList();
    state = AsyncValue.data(current.copyWith(failedHistory: const {}));
    await _loadRecentHistory(current, ids);
  }

  /// Starts a workout, optionally following a saved [routine], an ad-hoc [plan], or explicit [routineId].
  ///
  /// Single-flight guarded so rapid taps never issue duplicate `POST /workouts` calls.
  /// Emits the active workout UI immediately after `POST /workouts` succeeds and hydrates
  /// batch 3-session history + baseline stats without blocking initial cockpit rendering.
  Future<void> start({
    Routine? routine,
    List<PlannedExercise>? plan,
    int? routineId,
  }) {
    if (_startInFlight != null) return _startInFlight!;
    final future = _startInternal(
      routine: routine,
      plan: plan,
      routineId: routineId,
    );
    _startInFlight = future;
    future.whenComplete(() {
      if (identical(_startInFlight, future)) {
        _startInFlight = null;
      }
    });
    return future;
  }

  Future<void> _startInternal({
    Routine? routine,
    List<PlannedExercise>? plan,
    int? routineId,
  }) async {
    final gen = ++_generation;
    state = const AsyncValue.loading();
    try {
      final workout = await _workouts.startWorkout(
        isLive: true,
        routineId: routineId ?? routine?.id,
      );
      if (!mounted || gen != _generation) return;
      final resolvedPlan = plan ??
          (routine != null
              ? _planFromRoutine(routine)
              : const <PlannedExercise>[]);
      final initial = WorkoutSession(
        workout: _withSets(workout, workout.sets),
        plan: resolvedPlan,
        history: const {},
        recentSessions: const {},
        ranksBefore: null,
        badgesBefore: null,
      );
      // Emit active workout cockpit immediately so slow history/stats never freeze the screen.
      state = AsyncValue.data(initial);
      await _persistDraft(initial);
      if (!mounted || gen != _generation) return;
      unawaited(_hydrateSession(gen, initial));
    } catch (e, st) {
      if (mounted && gen == _generation) {
        state = AsyncValue.error(e, st);
      }
    }
  }

  Future<void> addExercise(Exercise e) async {
    final s = session;
    if (s == null || s.orderedExercises.any((p) => p.exerciseId == e.id)) {
      return;
    }
    final updatedPlan = [
      ...s.plan,
      PlannedExercise(
        exerciseId: e.id,
        name: e.name,
        muscleGroup: e.muscleGroup,
        restSeconds: e.defaultRestSeconds ?? 90,
      ),
    ];
    final nextSession = s.copyWith(plan: updatedPlan);
    state = AsyncValue.data(nextSession);
    unawaited(_persistDraft(nextSession));

    await _loadRecentHistory(s, [e.id]);
  }

  void removeExercise(int exerciseId) {
    final s = session;
    if (s == null || s.setsFor(exerciseId).isNotEmpty) return;
    final nextSession = s.copyWith(
      plan: s.plan.where((p) => p.exerciseId != exerciseId).toList(),
    );
    state = AsyncValue.data(nextSession);
    unawaited(_persistDraft(nextSession));
  }

  /// Updates the per-exercise rest timer preset (`0` = Off) and persists it in the draft.
  void setExerciseRestSeconds(int exerciseId, int seconds) {
    final s = session;
    if (s == null) return;
    final clamped = seconds.clamp(0, 600);
    final idx = s.plan.indexWhere((p) => p.exerciseId == exerciseId);
    final updatedPlan = [...s.plan];
    if (idx >= 0) {
      updatedPlan[idx] = updatedPlan[idx].copyWith(restSeconds: clamped);
    } else {
      final ex = s.orderedExercises.cast<PlannedExercise?>().firstWhere(
            (e) => e?.exerciseId == exerciseId,
            orElse: () => null,
          );
      if (ex == null) return;
      updatedPlan.add(ex.copyWith(restSeconds: clamped));
    }
    final nextSession = s.copyWith(plan: updatedPlan);
    state = AsyncValue.data(nextSession);
    unawaited(_persistDraft(nextSession));
  }

  /// Assigns or clears a superset group (`A`, `B`, `C`, `D`) on a planned exercise.
  void setSupersetGroup(int exerciseId, String? group) {
    final s = session;
    if (s == null) return;
    final normalized =
        (group == null || group.trim().isEmpty) ? null : group.trim().toUpperCase();
    final idx = s.plan.indexWhere((p) => p.exerciseId == exerciseId);
    final updatedPlan = [...s.plan];
    if (idx >= 0) {
      updatedPlan[idx] = updatedPlan[idx].copyWith(
        supersetGroup: normalized,
        clearSupersetGroup: normalized == null,
      );
    } else {
      final ex = s.orderedExercises.cast<PlannedExercise?>().firstWhere(
            (e) => e?.exerciseId == exerciseId,
            orElse: () => null,
          );
      if (ex == null) return;
      updatedPlan.add(
        ex.copyWith(
          supersetGroup: normalized,
          clearSupersetGroup: normalized == null,
        ),
      );
    }
    final nextSession = s.copyWith(plan: updatedPlan);
    state = AsyncValue.data(nextSession);
    unawaited(_persistDraft(nextSession));
  }

  /// Replaces an exercise ("Máquina Ocupada") while preserving target sets/reps/rest/superset.
  /// When [oldExerciseId] already has logged sets, inserts [replacement] immediately after it
  /// (`idx + 1`) so logged sets stay intact without corrupting the old exercise block.
  Future<void> replaceExercise(
    int oldExerciseId,
    Exercise replacement, {
    double? suggestedWeight,
  }) async {
    final s = session;
    if (s == null || replacement.id == oldExerciseId) return;
    if (s.orderedExercises.any((p) => p.exerciseId == replacement.id)) return;

    final hasSets = s.setsFor(oldExerciseId).isNotEmpty;
    final idx = s.plan.indexWhere((p) => p.exerciseId == oldExerciseId);
    final oldPlan = idx >= 0 ? s.plan[idx] : null;
    final nextPlanned = PlannedExercise(
      exerciseId: replacement.id,
      name: replacement.name,
      muscleGroup: replacement.muscleGroup,
      targetSets: oldPlan?.targetSets,
      targetReps: oldPlan?.targetReps,
      targetWeight: suggestedWeight ?? oldPlan?.targetWeight,
      restSeconds: oldPlan?.restSeconds ?? replacement.defaultRestSeconds ?? 90,
      supersetGroup: oldPlan?.supersetGroup,
      routineNotes: oldPlan?.routineNotes,
    );

    final updatedPlan = [...s.plan];
    if (!hasSets && idx >= 0) {
      updatedPlan[idx] = nextPlanned;
    } else if (idx >= 0) {
      updatedPlan.insert(idx + 1, nextPlanned);
    } else if (hasSets) {
      final existing = s.orderedExercises.cast<PlannedExercise?>().firstWhere(
            (e) => e?.exerciseId == oldExerciseId,
            orElse: () => null,
          );
      if (existing != null) updatedPlan.add(existing);
      updatedPlan.add(nextPlanned);
    } else {
      updatedPlan.add(nextPlanned);
    }

    final nextSession = s.copyWith(plan: updatedPlan);
    state = AsyncValue.data(nextSession);
    unawaited(_persistDraft(nextSession));

    await _loadRecentHistory(s, [replacement.id]);
  }

  PendingSetQueue get setQueue {
    final workout = session!.workout;
    if (_queue?.workout.id == workout.id &&
        _queue?.workout.startedAt == workout.startedAt) {
      return _queue!;
    }
    _queue?.dispose();
    final server = ApiConfig.baseUrl;
    return _queue = PendingSetQueue(
      workout: workout,
      storage: _ref.read(secureStorageProvider),
      server: server,
      isCurrent: () => mounted && !_closing && server == ApiConfig.baseUrl &&
          (_userId == null || _userId == workout.userId) &&
          session?.workout.id == workout.id &&
          session?.workout.startedAt == workout.startedAt,
      send: (id, request) => _workouts.addSet(id, request),
      onSaved: (saved) {
        final current = session!;
        // A restart may already have loaded the set whose response was lost.
        if (current.workout.sets.any((s) => s.id == saved.id)) return;
        state = AsyncValue.data(current.copyWith(
          workout: _withSets(current.workout, [...current.workout.sets, saved]),
        ));
      },
    );
  }

  Future<void> _restorePendingSets() async {
    final queue = setQueue;
    await queue.restore();
    await queue.retry();
  }

  Future<WorkoutSet?> addSet(WorkoutSetRequest request) async {
    _assertSetMutationAllowed();
    return setQueue.submit(request);
  }

  Future<T> _closeWorkout<T>(Future<T> Function() action) async {
    if (_closing || _setMutationsInFlight > 0 || setQueue.busy || setQueue.hasPending) {
      throw const SetSyncException('Sincroniza las series pendientes antes de terminar.');
    }
    _closing = true;
    try {
      final result = await action();
      _queue?.dispose();
      _queue = null;
      return result;
    } finally {
      _closing = false;
    }
  }

  @override
  void dispose() {
    _queue?.dispose();
    _queue = null;
    super.dispose();
  }

  /// Edits an already-logged set via `PUT /workouts/{id}/sets/{setId}` and updates local state.
  Future<WorkoutSet> updateSet(
    int setId,
    WorkoutSetUpdateRequest request,
  ) async {
    final s = session;
    if (s == null || _closing) {
      throw StateError('No hay ningún entrenamiento activo');
    }
    _setMutationsInFlight++;
    try {
      final updated = await _workouts.updateSet(s.workout.id, setId, request);
      if (!mounted) return updated;
      final current = session;
      if (current == null || current.workout.id != s.workout.id || _closing) return updated;
      final nextSets = [
        for (final existing in current.workout.sets)
          if (existing.id == setId) updated else existing,
      ];
      state = AsyncValue.data(
        current.copyWith(workout: _withSets(current.workout, nextSets)),
      );
      return updated;
    } finally {
      _setMutationsInFlight--;
    }
  }

  /// Deletes a logged set and returns `true` iff it was actually removed from the active session.
  Future<bool> deleteSet(int setId) async {
    final s = session;
    if (s == null || _closing) return false;
    _setMutationsInFlight++;
    try {
      await _workouts.deleteSet(s.workout.id, setId);
      if (!mounted) return false;
      final current = session;
      if (current == null || current.workout.id != s.workout.id || _closing) return false;
      final filtered = current.workout.sets.where((x) => x.id != setId).toList();
      final removed = filtered.length != current.workout.sets.length;
      if (removed) {
        state = AsyncValue.data(
          current.copyWith(workout: _withSets(current.workout, filtered)),
        );
      }
      return removed;
    } finally {
      _setMutationsInFlight--;
    }
  }

  Future<void> discard() async {
    final s = session;
    if (s == null) return;
    if (_closing || _setMutationsInFlight > 0 || setQueue.hasPending || setQueue.busy) {
      throw const SetSyncException('Sincroniza las series pendientes antes de descartar.');
    }
    final gen = ++_generation;
    try {
      await _closeWorkout(() => _workouts.discardWorkout(s.workout.id));
    } catch (e) {
      await _recoverClosedSessionIfServerNoLongerActive(s.workout.id, gen);
      rethrow;
    }
    _ref.read(restTimerProvider.notifier).stop();
    await _clearDraft();
    if (mounted && gen == _generation) {
      state = const AsyncValue.data(null);
    }
  }

  /// Local-only escape hatch for broken network / stuck outbox. The server session
  /// may still exist and should be discarded later when connectivity returns.
  /// Blocked while the outbox has unsynced/busy items; force path only when no pending.
  Future<void> abandonLocally() async {
    final s = session;
    if (s == null) return;
    if (_closing || _setMutationsInFlight > 0) {
      throw const SetSyncException(
        'Espera a que termine la operación en curso antes de cerrar localmente.',
      );
    }
    final q = _queue;
    if (q != null && q.workout.id == s.workout.id && (q.busy || q.hasPending)) {
      throw const SetSyncException(
        'Sincroniza o resuelve las series pendientes antes de cerrar localmente.',
      );
    }
    final gen = ++_generation;
    if (q != null && q.workout.id == s.workout.id) {
      // No pending items at this point; force only clears inert local residue.
      await q.clear(force: true);
      q.dispose();
      _queue = null;
    }
    _ref.read(restTimerProvider.notifier).stop();
    await _clearDraft();
    if (mounted && gen == _generation) {
      state = const AsyncValue.data(null);
    }
  }

  Future<void> _recoverClosedSessionIfServerNoLongerActive(int workoutId, int gen) async {
    try {
      final active = await _workouts.getActiveWorkout();
      final stillActive = active != null && active.id == workoutId;
      if (stillActive) return;
    } catch (_) {
      return;
    }
    final q = _queue;
    if (q != null && q.workout.id == workoutId && !q.hasPending) {
      q.dispose();
      _queue = null;
    }
    _ref.read(restTimerProvider.notifier).stop();
    await _clearDraft();
    if (mounted && _generation == gen) {
      state = const AsyncValue.data(null);
    }
  }

  Future<WorkoutResult> finish({String? notes}) async {
    final s = session;
    if (s == null) throw StateError('No hay ningún entrenamiento activo');
    final gen = ++_generation;
    final (Workout, XpAward?, BossHit?) finishedPayload;
    try {
      finishedPayload = await _closeWorkout(() => _workouts.finishWorkout(
        s.workout.id,
        notes: notes,
      ));
    } catch (e) {
      await _recoverClosedSessionIfServerNoLongerActive(s.workout.id, gen);
      rethrow;
    }
    final finished = finishedPayload.$1;
    final xp = finishedPayload.$2;
    final bossHit = finishedPayload.$3;
    // Clear active session + rest timer + draft IMMEDIATELY once backend finish succeeds.
    _ref.read(restTimerProvider.notifier).stop();
    await _clearDraft();
    if (mounted && gen == _generation) {
      state = const AsyncValue.data(null);
    }

    final ranking = _ref.read(rankingRepositoryProvider);
    final gamification = _ref.read(gamificationRepositoryProvider);
    final after = await Future.wait<Object?>([
      ranking
          .getMyRanks()
          .timeout(const Duration(seconds: 4))
          .catchError((_) => <UserRank>[]),
      gamification
          .getBadges()
          .timeout(const Duration(seconds: 4))
          .catchError((_) => <Badge>[]),
      gamification
          .getStreak()
          .timeout(const Duration(seconds: 4))
          .then<Object?>((v) => v)
          .catchError((_) => null),
    ]);

    if (mounted) {
      _ref
        ..invalidate(myRanksProvider)
        ..invalidate(leaderboardProvider)
        ..invalidate(weeklySummaryProvider)
        ..invalidate(streakProvider)
        ..invalidate(badgesProvider)
        ..invalidate(challengesProvider)
        ..invalidate(myProfileProvider)
        ..invalidate(personalRecordsProvider)
        ..invalidate(weeklyVolumeProvider)
        ..invalidate(muscleDistributionProvider)
        ..invalidate(progressionProvider)
        ..invalidate(wrappedProvider)
        ..invalidate(trainingHeatmapProvider)
        ..invalidate(trainingHeatmapForWeeksProvider)
        ..invalidate(strengthStandardsProvider)
        ..invalidate(workoutHistoryProvider)
        ..invalidate(paginatedWorkoutHistoryProvider)
        ..invalidate(activeProgramProvider)
        ..invalidate(programsProvider)
        ..invalidate(programDetailProvider)
        ..invalidate(progressProvider)
        ..invalidate(leagueProvider)
        ..invalidate(recoveryProvider)
        ..invalidate(currentBossProvider)
        ..invalidate(bossHistoryProvider)
        ..invalidate(wellnessOverviewProvider)
        ..invalidate(myOrganizationsProvider)
        ..invalidate(organizationDetailProvider)
        ..invalidate(b2bDashboardProvider)
        ..invalidate(hrDashboardProvider)
        ..invalidate(wallboardProvider)
        ..invalidate(departmentLeaderboardProvider)
        ..invalidate(orgChallengesProvider)
        ..invalidate(coachingRosterProvider)
        ..invalidate(clientDossierProvider)
        ..invalidate(myCoachingPlanProvider);
    }

    final records = <PersonalRecordHit>[];
    for (final ex in s.orderedExercises) {
      final sets = s.workingSetsFor(ex.exerciseId);
      if (sets.isEmpty) continue;
      final top = sets.reduce(
        (a, b) => (a.estimated1RM ?? 0) >= (b.estimated1RM ?? 0) ? a : b,
      );
      final before = s.bestBefore(ex.exerciseId);
      if (before > 0 && (top.estimated1RM ?? 0) > before) {
        records.add(
          PersonalRecordHit(
            ex.name,
            top.estimated1RM!,
            before,
            top.weight,
            top.reps,
            verified: top.verified,
            formScore: top.formScore,
          ),
        );
      }
    }

    final changes = <RankChange>[];
    if (s.ranksBefore != null) {
      final beforeRanks = {for (final r in s.ranksBefore!) r.muscleGroup: r};
      for (final r in after[0] as List<UserRank>) {
        final prev = beforeRanks[r.muscleGroup];
        if (prev == null ||
            prev.currentRank != r.currentRank ||
            prev.rankPoints != r.rankPoints) {
          changes.add(
            RankChange(
              r.muscleGroup,
              prev?.currentRank,
              r.currentRank,
              r.rankPoints - (prev?.rankPoints ?? 0),
            ),
          );
        }
      }
      changes.sort((a, b) => b.pointsGained.compareTo(a.pointsGained));
    }

    final newBadges = s.badgesBefore == null
        ? const <Badge>[]
        : (after[1] as List<Badge>)
            .where((b) => b.unlocked && !s.badgesBefore!.contains(b.code))
            .toList();

    return WorkoutResult(
      workout: finished,
      records: records,
      rankChanges: changes,
      newBadges: newBadges,
      streak: (after[2] as Streak?)?.currentStreak ?? 0,
      xp: xp,
      bossHit: bossHit,
    );
  }

  Workout _withSets(Workout w, List<WorkoutSet> sets) {
    final working = sets.where((s) => s.isWorking).toList();
    final warmupCount = sets.length - working.length;
    return Workout(
      id: w.id,
      userId: w.userId,
      startedAt: w.startedAt,
      finishedAt: w.finishedAt,
      notes: w.notes,
      isLive: w.isLive,
      durationMinutes: w.durationMinutes,
      totalVolume: working.fold(0.0, (sum, s) => sum + s.weight * s.reps),
      workingSetsCount: working.length,
      warmupSetsCount: warmupCount,
      routineId: w.routineId,
      routineName: w.routineName,
      sets: sets,
    );
  }
}

final workoutHistoryProvider =
    FutureProvider.family<List<WorkoutSummary>, int>((ref, page) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return const [];
  final result = await ref.read(workoutRepositoryProvider).getHistory(page: page);
  return result.content;
});

class PaginatedHistoryState {
  final List<WorkoutSummary> items;
  final int page;
  final bool hasMore;
  final bool isLoading;
  final bool loadingMore;
  final Object? error;

  const PaginatedHistoryState({
    this.items = const [],
    this.page = 0,
    this.hasMore = false,
    this.isLoading = false,
    this.loadingMore = false,
    this.error,
  });

  bool get hasError => error != null;
  bool get isEmpty => !isLoading && items.isEmpty;

  PaginatedHistoryState copyWith({
    List<WorkoutSummary>? items,
    int? page,
    bool? hasMore,
    bool? isLoading,
    bool? loadingMore,
    Object? error,
    bool clearError = false,
  }) =>
      PaginatedHistoryState(
        items: items ?? this.items,
        page: page ?? this.page,
        hasMore: hasMore ?? this.hasMore,
        isLoading: isLoading ?? this.isLoading,
        loadingMore: loadingMore ?? this.loadingMore,
        error: clearError ? null : (error ?? this.error),
      );
}

class PaginatedWorkoutHistoryNotifier
    extends StateNotifier<PaginatedHistoryState> {
  static const int _pageSize = 20;

  final Ref _ref;
  final bool _loggedIn;
  int _generation = 0;
  bool _refreshing = false;

  PaginatedWorkoutHistoryNotifier(this._ref, {required bool loggedIn})
      : _loggedIn = loggedIn,
        super(
          loggedIn
              ? const PaginatedHistoryState(isLoading: true)
              : const PaginatedHistoryState(),
        ) {
    if (loggedIn) {
      _loadPage(0, reset: true);
    }
  }

  bool get hasMore => state.hasMore;
  bool get loadingMore => state.loadingMore;

  Future<void> _loadPage(int page, {required bool reset}) async {
    final gen = reset ? ++_generation : _generation;
    if (reset) _refreshing = true;
    try {
      final res = await _ref
          .read(workoutRepositoryProvider)
          .getHistory(page: page, size: _pageSize);
      if (!mounted || gen != _generation) return;
      if (reset) {
        state = PaginatedHistoryState(
          items: List<WorkoutSummary>.unmodifiable(res.content),
          page: res.page,
          hasMore: !res.last,
          isLoading: false,
          loadingMore: false,
        );
      } else {
        final seen = {for (final w in state.items) w.id};
        final merged = <WorkoutSummary>[
          ...state.items,
          for (final w in res.content)
            if (seen.add(w.id)) w,
        ];
        state = state.copyWith(
          items: List<WorkoutSummary>.unmodifiable(merged),
          page: res.page,
          hasMore: !res.last,
          isLoading: false,
          loadingMore: false,
          clearError: true,
        );
      }
    } catch (e) {
      if (!mounted || gen != _generation) return;
      state = state.copyWith(isLoading: false, loadingMore: false, error: e);
    } finally {
      if (reset && gen == _generation) {
        _refreshing = false;
      }
    }
  }

  Future<void> refresh() async {
    if (!_loggedIn || !mounted) return;
    if (state.items.isEmpty) {
      state =
          state.copyWith(isLoading: true, loadingMore: false, clearError: true);
    } else if (state.loadingMore) {
      state = state.copyWith(loadingMore: false, clearError: true);
    }
    await _loadPage(0, reset: true);
  }

  Future<void> loadMore() async {
    if (!_loggedIn || !mounted) return;
    if (!state.hasMore || state.loadingMore || state.isLoading || _refreshing) {
      return;
    }
    state = state.copyWith(loadingMore: true, clearError: true);
    await _loadPage(state.page + 1, reset: false);
  }
}

final paginatedWorkoutHistoryProvider = StateNotifierProvider.autoDispose<
    PaginatedWorkoutHistoryNotifier, PaginatedHistoryState>((ref) {
  final uid = ref.watch(currentUserIdProvider);
  return PaginatedWorkoutHistoryNotifier(ref, loggedIn: uid != null);
});

// ---------------------------------------------------------------------------
// Rest timer

class RestTimerState {
  final int total;
  final int remaining;
  const RestTimerState(this.total, this.remaining);
  bool get active => remaining > 0;
  double get progress => total == 0 ? 0 : remaining / total;
}

final Expando<List<int>> _restTimerListenerCounts =
    Expando<List<int>>('restTimerListenerCounts');

final restTimerProvider =
    StateNotifierProvider<RestTimerNotifier, RestTimerState>((ref) {
  ref.watch(currentUserIdProvider);
  // Persist listener count per ProviderContainer so rebuilding/invalidating
  // restTimerProvider while ActiveWorkoutScreen stays mounted preserves the
  // existing ref.watch subscription count and prevents double-triggering audio.
  final counter = _restTimerListenerCounts[ref.container] ??= <int>[0];
  ref.onAddListener(() => counter[0]++);
  ref.onRemoveListener(() {
    if (counter[0] > 0) counter[0]--;
  });
  ref.onCancel(() => counter[0] = 0);
  return RestTimerNotifier(
    ref,
    () {
      if (counter[0] < 2 || !ref.exists(activeWorkoutProvider)) return false;
      final active = ref.read(activeWorkoutProvider);
      return !active.hasError && active.valueOrNull != null;
    },
  );
});

class RestTimerNotifier extends StateNotifier<RestTimerState> {
  final Ref? _ref;
  final bool Function()? _isHandledByActiveScreen;
  Timer? _timer;
  DateTime? _endTime;
  RestTimerNotifier([this._ref, this._isHandledByActiveScreen])
      : super(const RestTimerState(0, 0));

  int? get endEpochMs => _endTime?.millisecondsSinceEpoch;

  void start(int seconds) {
    _timer?.cancel();
    if (seconds <= 0) {
      _endTime = null;
      state = const RestTimerState(0, 0);
      return;
    }
    _endTime = DateTime.now().add(Duration(seconds: seconds));
    state = RestTimerState(seconds, seconds);
    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) => _tick());
  }

  /// Restores an in-progress rest timer from a persisted draft timestamp.
  void restore({required int totalSeconds, required int endEpochMs}) {
    _timer?.cancel();
    final end = DateTime.fromMillisecondsSinceEpoch(endEpochMs);
    final ms = end.difference(DateTime.now()).inMilliseconds;
    if (ms <= 0) {
      _endTime = null;
      if (mounted) state = const RestTimerState(0, 0);
      return;
    }
    final remaining = (ms / 1000).ceil().clamp(1, 600);
    final total = totalSeconds >= remaining ? totalSeconds : remaining;
    _endTime = end;
    if (mounted) state = RestTimerState(total, remaining);
    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) => _tick());
  }

  void _tick() {
    if (!mounted) return;
    final end = _endTime;
    if (end == null) return;
    final ms = end.difference(DateTime.now()).inMilliseconds;
    if (ms <= 0) {
      final handledByActiveScreen = _isHandledByActiveScreen?.call() ?? false;
      stop();
      if (!mounted || handledByActiveScreen) return;
      final ref = _ref;
      if (ref != null) {
        if (!ref.read(workoutSoundsEnabledProvider)) return;
        final sound = ref.read(workoutSoundServiceProvider);
        if (!sound.enabled) return;
        unawaited(sound.playRestFinished());
      } else {
        if (!WorkoutSoundService.instance.enabled) return;
        unawaited(WorkoutSoundService.instance.playRestFinished());
      }
    } else {
      final rem = (ms / 1000).ceil();
      if (rem != state.remaining) state = RestTimerState(state.total, rem);
    }
  }

  void add(int seconds) {
    if (!state.active || _endTime == null) return;
    final now = DateTime.now();
    final remaining =
        ((_endTime!.difference(now).inMilliseconds / 1000).ceil() + seconds)
            .clamp(1, 600);
    _endTime = now.add(Duration(seconds: remaining));
    state = RestTimerState(
      remaining > state.total ? remaining : state.total,
      remaining,
    );
  }

  void stop() {
    _timer?.cancel();
    _endTime = null;
    if (mounted) state = const RestTimerState(0, 0);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
