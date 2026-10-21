import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'auth_provider.dart';
import '../models/exercise.dart';
import '../models/gamification.dart';
import '../models/progress.dart';
import '../models/ranking.dart';
import '../models/routine.dart';
import '../models/stats.dart';
import '../models/workout.dart';
import '../models/workout_set.dart';
import '../repositories/gamification_repository.dart';
import '../repositories/ranking_repository.dart';
import '../repositories/stats_repository.dart';
import '../repositories/workout_repository.dart';

class PlannedExercise {
  final int exerciseId;
  final String name;
  final String muscleGroup;
  final int? targetSets;
  final String? targetReps;
  final double? targetWeight;
  final int restSeconds;

  const PlannedExercise({required this.exerciseId, required this.name, required this.muscleGroup,
    this.targetSets, this.targetReps, this.targetWeight, this.restSeconds = 90});
}

/// Best previous set of an exercise, used for "last time" hints and weight suggestions.
class LastPerformance {
  final double weight;
  final int reps;
  final DateTime date;
  const LastPerformance(this.weight, this.reps, this.date);
}

class WorkoutSession {
  final Workout workout;
  final List<PlannedExercise> plan;
  /// Sets recorded before this workout started, per exercise, oldest first.
  final Map<int, List<ProgressionData>> history;
  final List<UserRank> ranksBefore;
  final Set<String> badgesBefore;

  const WorkoutSession({required this.workout, required this.plan, required this.history,
    required this.ranksBefore, required this.badgesBefore});

  WorkoutSession copyWith({Workout? workout, List<PlannedExercise>? plan,
      Map<int, List<ProgressionData>>? history}) => WorkoutSession(
    workout: workout ?? this.workout, plan: plan ?? this.plan, history: history ?? this.history,
    ranksBefore: ranksBefore, badgesBefore: badgesBefore);

  List<WorkoutSet> setsFor(int exerciseId) =>
      workout.sets.where((s) => s.exerciseId == exerciseId).toList();

  double bestBefore(int exerciseId) => (history[exerciseId] ?? const [])
      .fold(0.0, (m, p) => p.estimated1RM > m ? p.estimated1RM : m);

  LastPerformance? lastPerformance(int exerciseId) {
    final h = history[exerciseId];
    if (h == null || h.isEmpty) return null;
    final lastDay = DateTime.parse(h.last.date);
    final sameDay = h.where((p) {
      final d = DateTime.parse(p.date);
      return d.year == lastDay.year && d.month == lastDay.month && d.day == lastDay.day;
    });
    final top = sameDay.reduce((a, b) =>
        a.weight > b.weight || (a.weight == b.weight && a.reps >= b.reps) ? a : b);
    return LastPerformance(top.weight, top.reps, lastDay);
  }

  /// Progressive overload: add load once reps are high enough, otherwise add a rep.
  ({double weight, int reps})? suggestion(int exerciseId) {
    final done = setsFor(exerciseId);
    if (done.isNotEmpty) return (weight: done.last.weight, reps: done.last.reps);
    final last = lastPerformance(exerciseId);
    if (last == null) return null;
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
    final earlier = setsFor(set.exerciseId).where((s) => s.id < set.id)
        .fold(0.0, (m, s) => (s.estimated1RM ?? 0) > m ? s.estimated1RM! : m);
    final before = bestBefore(set.exerciseId);
    return e1rm > before && e1rm > earlier && before > 0;
  }

  List<PlannedExercise> get orderedExercises {
    final ids = plan.map((p) => p.exerciseId).toSet();
    final extra = <PlannedExercise>[];
    for (final s in workout.sets) {
      if (ids.add(s.exerciseId)) {
        extra.add(PlannedExercise(exerciseId: s.exerciseId, name: s.exerciseName, muscleGroup: s.muscleGroup));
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
  const PersonalRecordHit(this.exerciseName, this.oneRM, this.previous, this.weight, this.reps);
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
  const WorkoutResult({required this.workout, required this.records, required this.rankChanges,
    required this.newBadges, required this.streak, this.xp});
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
      // The API only fills totalVolume once a workout is finished
      state = AsyncValue.data(active == null ? null
          : await _buildSession(_withSets(active, active.sets), const []));
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  void refresh() => _loadActive();

  Future<WorkoutSession> _buildSession(Workout workout, List<PlannedExercise> plan) async {
    final ranking = _ref.read(rankingRepositoryProvider);
    final gamification = _ref.read(gamificationRepositoryProvider);
    final results = await Future.wait([
      ranking.getMyRanks().catchError((_) => <UserRank>[]),
      gamification.getBadges().catchError((_) => <Badge>[]),
    ]);
    final session = WorkoutSession(
      workout: workout, plan: plan, history: const {},
      ranksBefore: results[0] as List<UserRank>,
      badgesBefore: {for (final b in results[1] as List<Badge>) if (b.unlocked) b.code},
    );
    final ids = session.orderedExercises.map((e) => e.exerciseId);
    return session.copyWith(history: await _loadHistory(ids, workout));
  }

  Future<Map<int, List<ProgressionData>>> _loadHistory(Iterable<int> ids, Workout workout) async {
    final stats = _ref.read(statsRepositoryProvider);
    final started = workout.startedAt != null ? DateTime.parse(workout.startedAt!) : DateTime.now();
    final entries = await Future.wait(ids.map((id) async {
      try {
        final all = await stats.getProgression(id);
        return MapEntry(id, all.where((p) => DateTime.parse(p.date).isBefore(started)).toList());
      } catch (_) {
        return MapEntry(id, <ProgressionData>[]);
      }
    }));
    return Map.fromEntries(entries);
  }

  /// Starts a workout, optionally following a saved [routine] or an ad-hoc [plan].
  Future<void> start({Routine? routine, List<PlannedExercise>? plan}) async {
    state = const AsyncValue.loading();
    try {
      final workout = await _workouts.startWorkout(isLive: true);
      plan ??= [
        for (final e in routine?.exercises ?? const <RoutineExercise>[])
          PlannedExercise(exerciseId: e.exerciseId, name: e.exerciseName, muscleGroup: e.muscleGroup,
            targetSets: e.targetSets, targetReps: e.targetReps, targetWeight: e.targetWeight,
            restSeconds: e.restSeconds),
      ];
      state = AsyncValue.data(await _buildSession(workout, plan));
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> addExercise(Exercise e) async {
    final s = session;
    if (s == null || s.orderedExercises.any((p) => p.exerciseId == e.id)) return;
    final plan = [...s.plan, PlannedExercise(exerciseId: e.id, name: e.name, muscleGroup: e.muscleGroup)];
    state = AsyncValue.data(s.copyWith(plan: plan));
    final loaded = await _loadHistory([e.id], s.workout);
    final current = session;
    if (current != null) {
      state = AsyncValue.data(current.copyWith(history: {...current.history, ...loaded}));
    }
  }

  void removeExercise(int exerciseId) {
    final s = session;
    if (s == null || s.setsFor(exerciseId).isNotEmpty) return;
    state = AsyncValue.data(s.copyWith(plan: s.plan.where((p) => p.exerciseId != exerciseId).toList()));
  }

  /// Returns the stored set, or throws with the API error.
  Future<WorkoutSet> addSet(WorkoutSetRequest request) async {
    final s = session!;
    final newSet = await _workouts.addSet(s.workout.id, request);
    final current = session ?? s;
    state = AsyncValue.data(current.copyWith(workout: _withSets(current.workout, [...current.workout.sets, newSet])));
    return newSet;
  }

  Future<void> deleteSet(int setId) async {
    final s = session;
    if (s == null) return;
    await _workouts.deleteSet(s.workout.id, setId);
    state = AsyncValue.data(s.copyWith(
      workout: _withSets(s.workout, s.workout.sets.where((x) => x.id != setId).toList())));
  }

  Future<void> discard() async {
    final s = session;
    if (s == null) return;
    await _workouts.discardWorkout(s.workout.id);
    state = const AsyncValue.data(null);
  }

  Future<WorkoutResult> finish() async {
    final s = session!;
    final (finished, xp) = await _workouts.finishWorkout(s.workout.id);
    final ranking = _ref.read(rankingRepositoryProvider);
    final gamification = _ref.read(gamificationRepositoryProvider);
    final after = await Future.wait([
      ranking.getMyRanks().catchError((_) => <UserRank>[]),
      gamification.getBadges().catchError((_) => <Badge>[]),
      gamification.getStreak().then<Object?>((v) => v).catchError((_) => null),
    ]);
    state = const AsyncValue.data(null);

    final records = <PersonalRecordHit>[];
    for (final ex in s.orderedExercises) {
      final sets = s.setsFor(ex.exerciseId);
      if (sets.isEmpty) continue;
      final top = sets.reduce((a, b) => (a.estimated1RM ?? 0) >= (b.estimated1RM ?? 0) ? a : b);
      final before = s.bestBefore(ex.exerciseId);
      if (before > 0 && (top.estimated1RM ?? 0) > before) {
        records.add(PersonalRecordHit(ex.name, top.estimated1RM!, before, top.weight, top.reps));
      }
    }

    final beforeRanks = {for (final r in s.ranksBefore) r.muscleGroup: r};
    final changes = <RankChange>[];
    for (final r in after[0] as List<UserRank>) {
      final prev = beforeRanks[r.muscleGroup];
      if (prev == null || prev.currentRank != r.currentRank || prev.rankPoints != r.rankPoints) {
        changes.add(RankChange(r.muscleGroup, prev?.currentRank, r.currentRank,
          r.rankPoints - (prev?.rankPoints ?? 0)));
      }
    }
    changes.sort((a, b) => b.pointsGained.compareTo(a.pointsGained));

    final newBadges = (after[1] as List<Badge>)
        .where((b) => b.unlocked && !s.badgesBefore.contains(b.code)).toList();

    return WorkoutResult(
      workout: finished, records: records, rankChanges: changes, newBadges: newBadges,
      streak: (after[2] as Streak?)?.currentStreak ?? 0, xp: xp);
  }

  Workout _withSets(Workout w, List<WorkoutSet> sets) => Workout(
    id: w.id, userId: w.userId, startedAt: w.startedAt, finishedAt: w.finishedAt, notes: w.notes,
    isLive: w.isLive, durationMinutes: w.durationMinutes,
    totalVolume: sets.fold(0.0, (sum, s) => sum + s.weight * s.reps), sets: sets);
}

final workoutHistoryProvider = FutureProvider.family<List<WorkoutSummary>, int>((ref, page) async {
  ref.watch(currentUserIdProvider);
  final result = await ref.read(workoutRepositoryProvider).getHistory(page: page);
  return result.content;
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

final restTimerProvider = StateNotifierProvider<RestTimerNotifier, RestTimerState>(
    (ref) => RestTimerNotifier());

class RestTimerNotifier extends StateNotifier<RestTimerState> {
  Timer? _timer;
  RestTimerNotifier() : super(const RestTimerState(0, 0));

  void start(int seconds) {
    _timer?.cancel();
    state = RestTimerState(seconds, seconds);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      final next = state.remaining - 1;
      if (next <= 0) {
        stop();
        HapticFeedback.heavyImpact();
        SystemSound.play(SystemSoundType.alert);
      } else {
        state = RestTimerState(state.total, next);
      }
    });
  }

  void add(int seconds) {
    if (!state.active) return;
    final remaining = (state.remaining + seconds).clamp(1, 600);
    state = RestTimerState(remaining > state.total ? remaining : state.total, remaining);
  }

  void stop() {
    _timer?.cancel();
    state = const RestTimerState(0, 0);
  }

  @override
  void dispose() { _timer?.cancel(); super.dispose(); }
}
