import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../config/ranks.dart';
import '../../config/theme.dart';
import '../../config/tokens.dart';
import '../../models/workout.dart';
import '../../models/workout_set.dart';
import '../../providers/stats_provider.dart';
import '../../providers/workout_provider.dart';
import '../../repositories/api_client.dart';
import '../../repositories/workout_repository.dart';
import '../../widgets/charts/workout_heatmap.dart';
import '../../widgets/technique_sheet.dart';
import '../../widgets/ui/ui.dart';

class WorkoutHistoryScreen extends ConsumerStatefulWidget {
  const WorkoutHistoryScreen({super.key});

  @override
  ConsumerState<WorkoutHistoryScreen> createState() =>
      _WorkoutHistoryScreenState();
}

class _WorkoutHistoryScreenState extends ConsumerState<WorkoutHistoryScreen> {
  String? _selectedDateKey;
  int _heatmapResetNonce = 0;
  bool _lastOpWasLoadMore = false;
  bool _refreshInFlight = false;

  void _clearDateFilter({bool resetHeatmap = true}) {
    setState(() {
      _selectedDateKey = null;
      if (resetHeatmap) _heatmapResetNonce++;
    });
  }

  void _openDetail(BuildContext context, int workoutId, DateTime? date) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useRootNavigator: true,
      builder: (_) => _WorkoutDetailSheet(workoutId: workoutId, date: date),
    );
  }

  Future<void> _refresh() async {
    if (_refreshInFlight) return;
    _lastOpWasLoadMore = false;
    if (mounted) {
      setState(() => _refreshInFlight = true);
    } else {
      _refreshInFlight = true;
    }
    if (_selectedDateKey != null && mounted) {
      _clearDateFilter();
    }
    try {
      await Future.wait([
        ref.read(paginatedWorkoutHistoryProvider.notifier).refresh(),
        ref
            .refresh(trainingHeatmapProvider.future)
            .then<void>((_) {}, onError: (_) {}),
      ]);
    } finally {
      if (mounted) {
        setState(() => _refreshInFlight = false);
      } else {
        _refreshInFlight = false;
      }
    }
  }

  Future<void> _loadMore() {
    final history = ref.read(paginatedWorkoutHistoryProvider);
    if (_refreshInFlight ||
        !history.hasMore ||
        history.loadingMore ||
        history.isLoading) {
      return Future.value();
    }
    _lastOpWasLoadMore = true;
    return ref.read(paginatedWorkoutHistoryProvider.notifier).loadMore();
  }

  static DateTime? _parseLocalDateTime(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final dt = DateTime.tryParse(raw.trim());
    return dt?.toLocal();
  }

  static bool _matchesDateKey(WorkoutSummary w, String selectedKey) {
    final finishedLocal = _parseLocalDateTime(w.finishedAt);
    if (finishedLocal != null &&
        formatHeatmapDateKey(finishedLocal) == selectedKey) {
      return true;
    }
    final startedLocal = _parseLocalDateTime(w.startedAt);
    return startedLocal != null &&
        formatHeatmapDateKey(startedLocal) == selectedKey;
  }

  static String _formatFilterDate(String key) {
    final dt = DateTime.tryParse(key);
    if (dt == null) return key;
    return '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year}';
  }

  Widget _buildWorkoutsListContent(
    BuildContext context,
    PaginatedHistoryState history,
    List<WorkoutSummary> filtered,
    BrandTheme brand,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_selectedDateKey != null) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                InputChip(
                  key: const Key('history_date_filter_chip'),
                  avatar: Icon(
                    Icons.filter_alt_rounded,
                    size: 16,
                    color: brand.secondary,
                  ),
                  label: Text(
                    'Fecha: ${_formatFilterDate(_selectedDateKey!)} (${filtered.length})',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  deleteIcon: const Icon(Icons.close_rounded, size: 16),
                  deleteButtonTooltipMessage: 'Quitar filtro de fecha',
                  onDeleted: _clearDateFilter,
                  backgroundColor: brand.primary.withValues(alpha: 0.14),
                  side: BorderSide(color: brand.primary.withValues(alpha: 0.45)),
                ),
              ],
            ),
          ),
        ],
        if (filtered.isEmpty && _selectedDateKey != null)
          AppCard(
            child: Column(
              children: [
                const Icon(
                  Icons.event_busy_rounded,
                  size: 28,
                  color: AppTheme.textSecondary,
                ),
                const SizedBox(height: 8),
                Text(
                  history.hasMore
                      ? 'No hay entrenos cargados el ${_formatFilterDate(_selectedDateKey!)}. Pulsa «Cargar más» para buscar en páginas anteriores.'
                      : 'No hay entrenos cargados el ${_formatFilterDate(_selectedDateKey!)}.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: AppTheme.textSecondary,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 10),
                TextButton.icon(
                  onPressed: _clearDateFilter,
                  icon: const Icon(Icons.clear_all_rounded, size: 18),
                  label: const Text('Ver todos los entrenos'),
                ),
              ],
            ),
          )
        else
          for (final w in filtered) _buildWorkoutCard(context, w, brand),

        // Pagination footer
        if (history.loadingMore || (_refreshInFlight && history.hasError))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AppSpinner(size: 18, strokeWidth: 2.2, color: brand.primary),
                const SizedBox(width: 10),
                Text(
                  history.loadingMore
                      ? 'Cargando más entrenos…'
                      : 'Reintentando…',
                  style: const TextStyle(
                    color: AppTheme.textSecondary,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          )
        else if (history.hasError && history.items.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Center(
              child: TextButton.icon(
                key: const Key('history_retry_btn'),
                onPressed: () {
                  AppTheme.tap();
                  if (_lastOpWasLoadMore && history.hasMore) {
                    _loadMore();
                  } else {
                    _refresh();
                  }
                },
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Error al cargar · Reintentar'),
              ),
            ),
          )
        else if (history.hasMore)
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 8),
            child: Center(
              child: OutlinedButton.icon(
                key: const Key('history_load_more_btn'),
                onPressed: _refreshInFlight
                    ? null
                    : () {
                        AppTheme.tap();
                        _loadMore();
                      },
                icon: const Icon(Icons.expand_more_rounded, size: 20),
                label: const Text('Cargar más'),
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final history = ref.watch(paginatedWorkoutHistoryProvider);
    final heatmap = ref.watch(trainingHeatmapProvider).valueOrNull;
    final brand = BrandTheme.of(context);
    final isDesktop =
        AppBreakpoints.isDesktop(MediaQuery.sizeOf(context).width);

    Widget body;
    if (history.isLoading && history.items.isEmpty) {
      body = const ResponsiveContainer(
        maxWidth: 920,
        child: ListCardsSkeleton(count: 6, height: 92),
      );
    } else if (history.hasError && history.items.isEmpty) {
      body = ErrorState(
        apiErrorMessage(history.error!),
        onRetry: _refresh,
      );
    } else if (history.isEmpty) {
      body = EmptyState(
        icon: Icons.history_rounded,
        title: 'Aún no hay entrenos',
        message: 'Tu historial aparecerá aquí en cuanto termines el primero.',
        actionLabel: 'Entrenar ahora',
        onAction: () => context.go('/workout'),
      );
    } else {
      final filtered = _selectedDateKey == null
          ? history.items
          : history.items
              .where((w) => _matchesDateKey(w, _selectedDateKey!))
              .toList();

      final heatmapWidget = heatmap == null
          ? null
          : WorkoutHeatmapCard(
              key: ValueKey('history-heatmap-$_heatmapResetNonce'),
              days: heatmap.toHeatmapDayItems(),
              totalWorkouts: heatmap.totalWorkouts,
              activeDays: heatmap.activeDays,
              longestStreak: heatmap.longestStreakInWindow,
              totalVolumeKg: heatmap.totalVolumeKg,
              weeks: heatmap.weeks,
              endDate: heatmap.parsedEndDate,
              onDaySelected: (day) {
                final key = day.dateKey;
                setState(() {
                  _selectedDateKey = _selectedDateKey == key ? null : key;
                });
              },
              onSelectionCleared: () => _clearDateFilter(resetHeatmap: false),
            );

      final listContent =
          _buildWorkoutsListContent(context, history, filtered, brand);

      body = RefreshIndicator(
        color: brand.primary,
        backgroundColor: AppTheme.card,
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
          children: [
            if (isDesktop && heatmapWidget != null)
              ResponsiveContainer.dashboard(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 5, child: heatmapWidget),
                    const SizedBox(width: 22),
                    Expanded(flex: 7, child: listContent),
                  ],
                ),
              )
            else
              ResponsiveContainer(
                maxWidth: 920,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (heatmapWidget != null) ...[
                      heatmapWidget,
                      const SizedBox(height: 6),
                    ],
                    listContent,
                  ],
                ),
              ),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Historial',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: body,
    );
  }

  Widget _buildWorkoutCard(
    BuildContext context,
    WorkoutSummary w,
    BrandTheme brand,
  ) {
    final date =
        _parseLocalDateTime(w.startedAt) ?? _parseLocalDateTime(w.finishedAt);
    final hasRoutine =
        w.routineName != null && w.routineName!.trim().isNotEmpty;
    final dateHeadline = date == null
        ? 'Entrenamiento'
        : toBeginningOfSentenceCase(DateFormat('EEEE · HH:mm').format(date));
    final setsLabel = w.warmupSetsCount > 0
        ? '${w.workingSetsCount} efect. + ${w.warmupSetsCount} W'
        : '${w.totalSets} series';

    return AppCard(
      padding: const EdgeInsets.all(14),
      onTap: () => _openDetail(context, w.id, date),
      child: Row(
        children: [
          Container(
            width: 58,
            height: 64,
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
            decoration: BoxDecoration(
              gradient: brand.brandGradient,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: date == null
                    ? Icon(
                        Icons.fitness_center_rounded,
                        color: brand.onBrandGradient,
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            '${date.day}',
                            style: AppTheme.display(
                              26,
                              color: brand.onBrandGradient,
                            ),
                          ),
                          Text(
                            DateFormat('MMM').format(date).toUpperCase(),
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: brand.onBrandGradient,
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (hasRoutine) ...[
                  Text(
                    w.routineName!.trim(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14.5,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    dateHeadline,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                ] else
                  Text(
                    dateHeadline,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 4,
                  children: [
                    _info(Icons.timer_outlined, '${w.durationMinutes ?? 0} min'),
                    _info(Icons.repeat_rounded, setsLabel),
                    _info(
                      Icons.fitness_center_rounded,
                      '${w.exerciseCount} ejercicios',
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                (w.totalVolume / 1000).toStringAsFixed(1),
                style: AppTheme.display(24),
              ),
              Text(
                'TONELADAS',
                style: AppTheme.label.copyWith(
                  fontSize: 8.5,
                  color: AppTheme.textSecondary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _info(IconData icon, String text) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: AppTheme.textSecondary),
          const SizedBox(width: 4),
          Text(
            text,
            style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
          ),
        ],
      );
}

class _GroupedExerciseSets {
  final int exerciseId;
  final String exerciseName;
  final String muscleGroup;
  final List<WorkoutSet> sets;

  _GroupedExerciseSets({
    required this.exerciseId,
    required this.exerciseName,
    required this.muscleGroup,
    required this.sets,
  });
}

class _WorkoutDetailSheet extends ConsumerStatefulWidget {
  final int workoutId;
  final DateTime? date;
  const _WorkoutDetailSheet({required this.workoutId, required this.date});

  @override
  ConsumerState<_WorkoutDetailSheet> createState() =>
      _WorkoutDetailSheetState();
}

class _WorkoutDetailSheetState extends ConsumerState<_WorkoutDetailSheet> {
  late Future<Workout> _future;

  @override
  void initState() {
    super.initState();
    _future = ref.read(workoutRepositoryProvider).getWorkout(widget.workoutId);
  }

  void _retry() => setState(() {
        _future =
            ref.read(workoutRepositoryProvider).getWorkout(widget.workoutId);
      });

  static String _fmtWeight(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  static Color _typeColor(SetType type) => switch (type) {
        SetType.warmup => AppTheme.warning,
        SetType.dropset => const Color(0xFFA78BFA),
        SetType.failure => AppTheme.error,
        SetType.normal => AppTheme.textSecondary,
      };

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final title = widget.date == null
        ? 'Entrenamiento'
        : toBeginningOfSentenceCase(
            DateFormat('EEEE d MMM · HH:mm').format(widget.date!),
          );

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.84,
        ),
        child: FutureBuilder<Workout>(
          future: _future,
          builder: (context, snap) {
            if (snap.connectionState == ConnectionState.waiting) {
              return const _WorkoutDetailSkeleton();
            }
            if (snap.hasError || !snap.hasData) {
              return Padding(
                padding: const EdgeInsets.all(16),
                child: ErrorState(
                  apiErrorMessage(snap.error ?? 'Error al cargar'),
                  onRetry: _retry,
                ),
              );
            }
            final w = snap.data!;
            final groupsByKey = <String, _GroupedExerciseSets>{};
            for (final s in w.sets) {
              final k = '${s.exerciseId}:${s.exerciseName}';
              groupsByKey
                  .putIfAbsent(
                    k,
                    () => _GroupedExerciseSets(
                      exerciseId: s.exerciseId,
                      exerciseName: s.exerciseName,
                      muscleGroup: s.muscleGroup,
                      sets: <WorkoutSet>[],
                    ),
                  )
                  .sets
                  .add(s);
            }
            final groups = groupsByKey.values.toList();
            final hasRoutine =
                w.routineName != null && w.routineName!.trim().isNotEmpty;
            final setsPill = w.warmupSetsCount > 0
                ? '${w.workingSetsCount} efectivas · ${w.warmupSetsCount} W'
                : '${w.sets.length} series';

            return ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              children: [
                if (hasRoutine) ...[
                  Text(
                    w.routineName!.trim(),
                    style: AppTheme.label.copyWith(
                      color: brand.secondary,
                      fontSize: 11,
                    ),
                  ),
                  const SizedBox(height: 2),
                ],
                Text(title, style: AppTheme.display(28)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 6,
                  children: [
                    _pill(
                      Icons.timer_outlined,
                      '${w.durationMinutes ?? 0} min',
                      brand.secondary,
                    ),
                    _pill(Icons.repeat_rounded, setsPill, brand.secondary),
                    _pill(
                      Icons.stacked_bar_chart_rounded,
                      '${w.totalVolume.toStringAsFixed(0)} kg',
                      brand.secondary,
                    ),
                  ],
                ),
                if (w.notes != null && w.notes!.trim().isNotEmpty) ...[
                  const SizedBox(height: 12),
                  AppCard(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      w.notes!.trim(),
                      style: const TextStyle(color: AppTheme.textSecondary),
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                if (groups.isEmpty)
                  const Text(
                    'Sin series registradas.',
                    style: TextStyle(color: AppTheme.textSecondary),
                  )
                else
                  for (final group in groups)
                    () {
                      var workingIdx = 0;
                      return AppCard(
                        padding: const EdgeInsets.all(14),
                        margin: const EdgeInsets.only(bottom: 10),
                        onTap: () => showTechniqueSheet(
                          context,
                          exerciseId: group.exerciseId,
                          name: group.exerciseName,
                          muscleGroup: group.muscleGroup,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        group.exerciseName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 15,
                                        ),
                                      ),
                                      if (group.muscleGroup.isNotEmpty)
                                        Text(
                                          muscleName(group.muscleGroup),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                            color: AppTheme.textSecondary,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Icon(
                                  Icons.info_outline_rounded,
                                  size: 17,
                                  color: brand.secondary,
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            for (final s in group.sets)
                              () {
                                if (s.isWorking) workingIdx++;
                                final tColor = _typeColor(s.setType);
                                final prefix = s.setType == SetType.normal
                                    ? '$workingIdx.'
                                    : s.setType.badge;
                                final hasMeta = s.rpe != null ||
                                    s.verified ||
                                    s.formScore != null ||
                                    s.setType != SetType.normal;
                                return Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 4),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          ConstrainedBox(
                                            constraints: const BoxConstraints(
                                              minWidth: 26,
                                            ),
                                            child: Text(
                                              prefix,
                                              style: TextStyle(
                                                color: tColor,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                          ),
                                          Expanded(
                                            child: Text(
                                              '${_fmtWeight(s.weight)} kg × ${s.reps}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontWeight: FontWeight.w600,
                                                color: s.isWorking
                                                    ? AppTheme.textPrimary
                                                    : AppTheme.textSecondary,
                                              ),
                                            ),
                                          ),
                                          if (s.estimated1RM != null &&
                                              s.isWorking)
                                            Text(
                                              '1RM ${s.estimated1RM!.toStringAsFixed(1)} kg',
                                              style: const TextStyle(
                                                color: AppTheme.textSecondary,
                                                fontSize: 12,
                                                fontFeatures: [
                                                  FontFeature.tabularFigures(),
                                                ],
                                              ),
                                            ),
                                        ],
                                      ),
                                      if (hasMeta) ...[
                                        const SizedBox(height: 4),
                                        Padding(
                                          padding:
                                              const EdgeInsets.only(left: 26),
                                          child: Wrap(
                                            spacing: 6,
                                            runSpacing: 4,
                                            children: [
                                              if (s.setType != SetType.normal)
                                                Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                    horizontal: 7,
                                                    vertical: 2,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: tColor.withValues(
                                                      alpha: 0.16,
                                                    ),
                                                    borderRadius:
                                                        BorderRadius.circular(7),
                                                    border: Border.all(
                                                      color: tColor.withValues(
                                                        alpha: 0.55,
                                                      ),
                                                    ),
                                                  ),
                                                  child: Text(
                                                    s.setType.label,
                                                    style: TextStyle(
                                                      fontSize: 10,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: tColor,
                                                    ),
                                                  ),
                                                ),
                                              if (s.verified ||
                                                  s.formScore != null)
                                                Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                    horizontal: 7,
                                                    vertical: 2,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: (s.verified
                                                            ? AppTheme.success
                                                            : AppTheme.accent)
                                                        .withValues(
                                                      alpha: 0.16,
                                                    ),
                                                    borderRadius:
                                                        BorderRadius.circular(7),
                                                    border: Border.all(
                                                      color: (s.verified
                                                              ? AppTheme.success
                                                              : AppTheme.accent)
                                                          .withValues(
                                                        alpha: 0.55,
                                                      ),
                                                    ),
                                                  ),
                                                  child: Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      if (s.verified) ...[
                                                        const Icon(
                                                          Icons
                                                              .verified_rounded,
                                                          size: 11,
                                                          color:
                                                              AppTheme.success,
                                                        ),
                                                        const SizedBox(width: 3),
                                                      ],
                                                      Text(
                                                        s.verified
                                                            ? (s.formScore !=
                                                                    null
                                                                ? 'Verificada ${s.formScore}%'
                                                                : 'VERIF.')
                                                            : 'Técnica ${s.formScore}%',
                                                        style: TextStyle(
                                                          fontSize: 10,
                                                          fontWeight:
                                                              FontWeight.w800,
                                                          color: s.verified
                                                              ? AppTheme.success
                                                              : AppTheme.accent,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              if (s.rpe != null)
                                                Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                    horizontal: 7,
                                                    vertical: 2,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: AppTheme.cardHigh,
                                                    borderRadius:
                                                        BorderRadius.circular(7),
                                                    border: Border.all(
                                                      color: AppTheme.border,
                                                    ),
                                                  ),
                                                  child: Text(
                                                    'RPE ${formatRpe(s.rpe!)}',
                                                    style: const TextStyle(
                                                      fontSize: 10,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: AppTheme
                                                          .textSecondary,
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                      ],
                                      if (s.notes != null &&
                                          s.notes!.trim().isNotEmpty)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            left: 26,
                                            top: 3,
                                          ),
                                          child: Text(
                                            s.notes!.trim(),
                                            style: const TextStyle(
                                              fontSize: 11.5,
                                              fontStyle: FontStyle.italic,
                                              color: AppTheme.textSecondary,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                );
                              }(),
                          ],
                        ),
                      );
                    }(),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _pill(IconData icon, String text, Color accent) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: AppTheme.cardHigh,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: accent),
            const SizedBox(width: 5),
            Text(
              text,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      );
}

class _WorkoutDetailSkeleton extends StatelessWidget {
  const _WorkoutDetailSkeleton();

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      key: const Key('workout_detail_shimmer'),
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const ShimmerBox(width: 190, height: 24, radius: 8),
          const SizedBox(height: 12),
          const Wrap(
            spacing: 10,
            runSpacing: 6,
            children: [
              ShimmerBox(width: 78, height: 28, radius: 12),
              ShimmerBox(width: 82, height: 28, radius: 12),
              ShimmerBox(width: 90, height: 28, radius: 12),
            ],
          ),
          const SizedBox(height: 18),
          for (var i = 0; i < 2; i++) ...[
            Container(
              padding: const EdgeInsets.all(14),
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(
                color: AppTheme.card.withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ShimmerBox(width: 150, height: 16, radius: 7),
                  SizedBox(height: 12),
                  ShimmerBox(height: 14, radius: 6),
                  SizedBox(height: 8),
                  ShimmerBox(width: 210, height: 14, radius: 6),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
