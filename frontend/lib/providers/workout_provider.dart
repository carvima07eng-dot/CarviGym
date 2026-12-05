import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
import '../repositories/gamification_repository.dart';
import '../repositories/ranking_repository.dart';
import '../repositories/stats_repository.dart';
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

  const PlannedExercise({
    required this.exerciseId,
    required this.name,
    required this.muscleGroup,
    this.targetSets,
    this.targetReps,
    this.targetWeight,
    this.restSeconds = 90,
  });
}

/// Best previous set of an exercise, used for "last time" hints and weight suggestions.
class LastPerformance {
  final double weight;
  final int reps;
  final DateTime date;
  const LastPerformance(this.weight, this.reps, this.date);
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
  /// Null if the baseline snapshot failed to load, so finish() won't report false PRs/badges.
  final List<UserRank>? ranksBefore;
  final Set<String>? badgesBefore;
  /// Optional readiness score (0..100) for auto-regulating progressive overload.
  final int? readinessScore;
  /// True when the user's Deload Shield is active, reducing target load safely.
  final bool deloadShieldActive;

  const WorkoutSession({
    required this.workout,
    required this.plan,
    required this.history,
    required this.ranksBefore,
    required this.badgesBefore,
    this.readinessScore,
    this.deloadShieldActive = false,
  });

  WorkoutSession copyWith({
    Workout? workout,
    List<PlannedExercise>? plan,
    Map<int, List<ProgressionData>>? history,
    int? readinessScore,
    bool? deloadShieldActive,
  }) =>
      WorkoutSession(
        workout: workout ?? this.workout,
        plan: plan ?? this.plan,
        history: history ?? this.history,
        ranksBefore: ranksBefore,
        badgesBefore: badgesBefore,
        readinessScore: readinessScore ?? this.readinessScore,
        deloadShieldActive: deloadShieldActive ?? this.deloadShieldActive,
      );

  List<WorkoutSet> setsFor(int exerciseId) =>
      workout.sets.where((s) => s.exerciseId == exerciseId).toList();

  double bestBefore(int exerciseId) => (history[exerciseId] ?? const [])
      .fold(0.0, (m, p) => p.estimated1RM > m ? p.estimated1RM : m);

  /// Best historical session volume + 1RM for Ghost Mode racing.
  GhostTarget? ghostTarget(int exerciseId) {
    final h = history[exerciseId];
    if (h == null || h.isEmpty) return null;
    final volumeByDay = <String, ({double vol, double best1rm, DateTime date})>{};
    for (final p in h) {
      final d = DateTime.tryParse(p.date);
      if (d == null) continue;
      final key = '${d.year}-${d.month}-${d.day}';
      final prev = volumeByDay[key];
      final setVol = p.weight * p.reps;
      if (prev == null) {
        volumeByDay[key] = (vol: setVol, best1rm: p.estimated1RM, date: d);
      } else {
        volumeByDay[key] = (
          vol: prev.vol + setVol,
          best1rm: p.estimated1RM > prev.best1rm ? p.estimated1RM : prev.best1rm,
          date: prev.date,
        );
      }
    }
    if (volumeByDay.isEmpty) return null;
    final best = volumeByDay.values.reduce((a, b) => a.vol >= b.vol ? a : b);
    if (best.vol <= 0) return null;
    return GhostTarget(bestSessionVolume: best.vol, best1RM: best.best1rm, date: best.date);
  }

  double currentExerciseVolume(int exerciseId) =>
      setsFor(exerciseId).fold(0.0, (sum, s) => sum + s.weight * s.reps);

  LastPerformance? lastPerformance(int exerciseId) {
    final h = history[exerciseId];
    if (h == null || h.isEmpty) return null;
    final lastDay = DateTime.tryParse(h.last.date);
    if (lastDay == null) return null;
    final sameDay = h.where((p) {
      final d = DateTime.tryParse(p.date);
      return d != null &&
          d.year == lastDay.year &&
          d.month == lastDay.month &&
          d.day == lastDay.day;
    }).toList();
    if (sameDay.isEmpty) return null;
    final top = sameDay.reduce((a, b) =>
        a.weight > b.weight || (a.weight == b.weight && a.reps >= b.reps) ? a : b);
    return LastPerformance(top.weight, top.reps, lastDay);
  }

  static double _roundLoad(double raw) {
    if (raw <= 0) return 0.0;
    final step = raw >= 20 ? 2.5 : 0.5;
    return (raw / step).round() * step;
  }

  /// Auto-regulated progressive overload:
  /// - Mirrors the last completed set if already working on the exercise.
  /// - Scales load back (-15%) when Deload Shield is active.
  /// - Auto-regulates when Readiness is low (<55 holds load; <40 trims -5%).
  /// - Never adds +1 kg to 0 kg bodyweight exercises (adds +1 rep instead).
  ({double weight, int reps})? suggestion(
    int exerciseId, {
    int? readinessScore,
    bool? deloadShieldActive,
  }) {
    final done = setsFor(exerciseId);
    if (done.isNotEmpty) return (weight: done.last.weight, reps: done.last.reps);
    final last = lastPerformance(exerciseId);
    if (last == null) return null;

    final effectiveDeload = deloadShieldActive ?? this.deloadShieldActive;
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

    if (last.weight <= 0) {
      return (weight: 0.0, reps: last.reps + 1);
    }
    if (last.reps >= 8) {
      final step = last.weight >= 20 ? 2.5 : 1.0;
      return (weight: last.weight + step, reps: last.reps);
    }
    return (weight: last.weight, reps: last.reps + 1);
  }

  /// A set is a PR when its estimated 1RM beats every earlier set of that exercise.
  bool isPR(WorkoutSet set) {
    final e1rm = set.estimated1RM ?? 0;
    if (e1rm <= 0) return false;
    final earlier = setsFor(set.exerciseId)
        .where((s) => s.id < set.id)
        .fold(0.0, (m, s) => (s.estimated1RM ?? 0) > m ? s.estimated1RM! : m);
    final before = bestBefore(set.exerciseId);
    return e1rm > before && e1rm > earlier && before > 0;
  }

  List<PlannedExercise> get orderedExercises {
    final ids = plan.map((p) => p.exerciseId).toSet();
    final extra = <PlannedExercise>[];
    for (final s in workout.sets) {
      if (ids.add(s.exerciseId)) {
        extra.add(PlannedExercise(
            exerciseId: s.exerciseId, name: s.exerciseName, muscleGroup: s.muscleGroup));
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

final activeWorkoutProvider =
    StateNotifierProvider<ActiveWorkoutNotifier, AsyncValue<WorkoutSession?>>((ref) {
  final userId = ref.watch(currentUserIdProvider);
  return ActiveWorkoutNotifier(ref, loggedIn: userId != null);
});

class ActiveWorkoutNotifier extends StateNotifier<AsyncValue<WorkoutSession?>> {
  final Ref _ref;
  ActiveWorkoutNotifier(this._ref, {required bool loggedIn})
      : super(loggedIn ? const AsyncValue.loading() : const AsyncValue.data(null)) {
    if (loggedIn) _loadActive();
  }

  WorkoutRepository get _workouts => _ref.read(workoutRepositoryProvider);
  WorkoutSession? get session => state.valueOrNull;

  Future<void> _loadActive() async {
    try {
      final active = await _workouts.getActiveWorkout();
      if (!mounted) return;
      final built = active == null
          ? null
          : await _buildSession(_withSets(active, active.sets), const []);
      if (!mounted) return;
      state = AsyncValue.data(built);
    } catch (e, st) {
      if (mounted) state = AsyncValue.error(e, st);
    }
  }

  void refresh() => _loadActive();

  Future<WorkoutSession> _buildSession(Workout workout, List<PlannedExercise> plan) async {
    final ranking = _ref.read(rankingRepositoryProvider);
    final gamification = _ref.read(gamificationRepositoryProvider);
    final loggedIn = _ref.read(currentUserIdProvider) != null;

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

    final results = await Future.wait<Object?>([
      ranking.getMyRanks().then<List<UserRank>?>((v) => v).catchError((_) => null),
      gamification.getBadges().then<List<Badge>?>((v) => v).catchError((_) => null),
      loadWellness(),
      loadRecovery(),
    ]);
    final ranksBefore = results[0] as List<UserRank>?;
    final badgesList = results[1] as List<Badge>?;
    final wellness = results[2] as WellnessOverview?;
    final recovery = results[3] as Recovery?;

    final readinessScore = wellness?.today.readinessScore ?? recovery?.suggestion?.readiness;
    final deloadShieldActive = recovery?.biomechanics?.deloadShieldActive ?? false;

    final session = WorkoutSession(
      workout: workout,
      plan: plan,
      history: const {},
      ranksBefore: ranksBefore,
      badgesBefore: badgesList == null
          ? null
          : {for (final b in badgesList) if (b.unlocked) b.code},
      readinessScore: readinessScore,
      deloadShieldActive: deloadShieldActive,
    );
    final ids = session.orderedExercises.map((e) => e.exerciseId);
    return session.copyWith(history: await _loadHistory(ids, workout));
  }

  Future<Map<int, List<ProgressionData>>> _loadHistory(
      Iterable<int> ids, Workout workout) async {
    final stats = _ref.read(statsRepositoryProvider);
    final started =
        (workout.startedAt != null ? DateTime.tryParse(workout.startedAt!) : null) ??
            DateTime.now();
    final entries = await Future.wait(ids.map((id) async {
      try {
        final all = await stats.getProgression(id);
        return MapEntry(
          id,
          all.where((p) {
            final dt = DateTime.tryParse(p.date);
            return dt != null && dt.isBefore(started);
          }).toList(),
        );
      } catch (_) {
        return MapEntry(id, <ProgressionData>[]);
      }
    }));
    return Map.fromEntries(entries);
  }

  /// Starts a workout, optionally following a saved [routine], an ad-hoc [plan], or explicit [routineId].
  Future<void> start({Routine? routine, List<PlannedExercise>? plan, int? routineId}) async {
    state = const AsyncValue.loading();
    try {
      final workout = await _workouts.startWorkout(
        isLive: true,
        routineId: routineId ?? routine?.id,
      );
      if (!mounted) return;
      plan ??= [
        for (final e in routine?.exercises ?? const <RoutineExercise>[])
          PlannedExercise(
            exerciseId: e.exerciseId,
            name: e.exerciseName,
            muscleGroup: e.muscleGroup,
            targetSets: e.targetSets,
            targetReps: e.targetReps,
            targetWeight: e.targetWeight,
            restSeconds: e.restSeconds,
          ),
      ];
      final built = await _buildSession(workout, plan);
      if (!mounted) return;
      state = AsyncValue.data(built);
    } catch (e, st) {
      if (mounted) state = AsyncValue.error(e, st);
    }
  }

  Future<void> addExercise(Exercise e) async {
    final s = session;
    if (s == null || s.orderedExercises.any((p) => p.exerciseId == e.id)) return;
    final plan = [
      ...s.plan,
      PlannedExercise(exerciseId: e.id, name: e.name, muscleGroup: e.muscleGroup)
    ];
    state = AsyncValue.data(s.copyWith(plan: plan));
    final loaded = await _loadHistory([e.id], s.workout);
    if (!mounted) return;
    final current = session;
    if (current != null && current.workout.id == s.workout.id) {
      state = AsyncValue.data(current.copyWith(history: {...current.history, ...loaded}));
    }
  }

  void removeExercise(int exerciseId) {
    final s = session;
    if (s == null || s.setsFor(exerciseId).isNotEmpty) return;
    state = AsyncValue.data(
        s.copyWith(plan: s.plan.where((p) => p.exerciseId != exerciseId).toList()));
  }

  /// Replaces an exercise in-place ("Máquina Ocupada") while preserving target sets/reps/rest.
  Future<void> replaceExercise(int oldExerciseId, Exercise replacement,
      {double? suggestedWeight}) async {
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
      restSeconds: oldPlan?.restSeconds ?? 90,
    );

    final updatedPlan = [...s.plan];
    if (!hasSets && idx >= 0) {
      updatedPlan[idx] = nextPlanned;
    } else {
      updatedPlan.add(nextPlanned);
    }

    state = AsyncValue.data(s.copyWith(plan: updatedPlan));
    final loaded = await _loadHistory([replacement.id], s.workout);
    if (!mounted) return;
    final current = session;
    if (current != null && current.workout.id == s.workout.id) {
      state = AsyncValue.data(current.copyWith(history: {...current.history, ...loaded}));
    }
  }

  /// Returns the stored set, or throws with the API error.
  Future<WorkoutSet> addSet(WorkoutSetRequest request) async {
    final s = session;
    if (s == null) throw StateError('No hay ningún entrenamiento activo');
    final newSet = await _workouts.addSet(s.workout.id, request);
    if (mounted) {
      final current = session ?? s;
      state = AsyncValue.data(current.copyWith(
          workout: _withSets(current.workout, [...current.workout.sets, newSet])));
    }
    return newSet;
  }

  Future<void> deleteSet(int setId) async {
    final s = session;
    if (s == null) return;
    await _workouts.deleteSet(s.workout.id, setId);
    if (!mounted) return;
    final current = session;
    if (current == null || current.workout.id != s.workout.id) return;
    state = AsyncValue.data(current.copyWith(
        workout: _withSets(
            current.workout, current.workout.sets.where((x) => x.id != setId).toList())));
  }

  Future<void> discard() async {
    final s = session;
    if (s == null) return;
    await _workouts.discardWorkout(s.workout.id);
    _ref.read(restTimerProvider.notifier).stop();
    if (mounted) state = const AsyncValue.data(null);
  }

  Future<WorkoutResult> finish() async {
    final s = session;
    if (s == null) throw StateError('No hay ningún entrenamiento activo');
    final (finished, xp, bossHit) = await _workouts.finishWorkout(s.workout.id);
    _ref.read(restTimerProvider.notifier).stop();
    final ranking = _ref.read(rankingRepositoryProvider);
    final gamification = _ref.read(gamificationRepositoryProvider);
    final after = await Future.wait([
      ranking.getMyRanks().catchError((_) => <UserRank>[]),
      gamification.getBadges().catchError((_) => <Badge>[]),
      gamification.getStreak().then<Object?>((v) => v).catchError((_) => null),
    ]);
    if (mounted) state = const AsyncValue.data(null);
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
      ..invalidate(wallboardProvider)
      ..invalidate(departmentLeaderboardProvider)
      ..invalidate(orgChallengesProvider)
      ..invalidate(coachingRosterProvider)
      ..invalidate(clientDossierProvider)
      ..invalidate(myCoachingPlanProvider);

    final records = <PersonalRecordHit>[];
    for (final ex in s.orderedExercises) {
      final sets = s.setsFor(ex.exerciseId);
      if (sets.isEmpty) continue;
      final top =
          sets.reduce((a, b) => (a.estimated1RM ?? 0) >= (b.estimated1RM ?? 0) ? a : b);
      final before = s.bestBefore(ex.exerciseId);
      if (before > 0 && (top.estimated1RM ?? 0) > before) {
        records.add(PersonalRecordHit(
          ex.name,
          top.estimated1RM!,
          before,
          top.weight,
          top.reps,
          verified: top.verified,
          formScore: top.formScore,
        ));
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
          changes.add(RankChange(r.muscleGroup, prev?.currentRank, r.currentRank,
              r.rankPoints - (prev?.rankPoints ?? 0)));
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

  Workout _withSets(Workout w, List<WorkoutSet> sets) => Workout(
        id: w.id,
        userId: w.userId,
        startedAt: w.startedAt,
        finishedAt: w.finishedAt,
        notes: w.notes,
        isLive: w.isLive,
        durationMinutes: w.durationMinutes,
        totalVolume: sets.fold(0.0, (sum, s) => sum + s.weight * s.reps),
        routineId: w.routineId,
        routineName: w.routineName,
        sets: sets,
      );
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

class PaginatedWorkoutHistoryNotifier extends StateNotifier<PaginatedHistoryState> {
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
      state = state.copyWith(isLoading: true, loadingMore: false, clearError: true);
    } else if (state.loadingMore) {
      state = state.copyWith(loadingMore: false, clearError: true);
    }
    await _loadPage(0, reset: true);
  }

  Future<void> loadMore() async {
    if (!_loggedIn || !mounted) return;
    if (!state.hasMore || state.loadingMore || state.isLoading || _refreshing) return;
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

final restTimerProvider = StateNotifierProvider<RestTimerNotifier, RestTimerState>((ref) {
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
        ((_endTime!.difference(now).inMilliseconds / 1000).ceil() + seconds).clamp(1, 600);
    _endTime = now.add(Duration(seconds: remaining));
    state = RestTimerState(remaining > state.total ? remaining : state.total, remaining);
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
