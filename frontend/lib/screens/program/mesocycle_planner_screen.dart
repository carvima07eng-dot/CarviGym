import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/ranks.dart';
import '../../config/theme.dart';
import '../../features/anatomy3d/anatomy3d.dart';
import '../../models/program.dart';
import '../../providers/program_provider.dart';
import '../../providers/progress_provider.dart';
import '../../providers/routine_provider.dart';
import '../../repositories/api_client.dart';
import '../../repositories/program_repository.dart';
import '../../widgets/ui/ui.dart';

class MesocyclePlannerScreen extends ConsumerStatefulWidget {
  const MesocyclePlannerScreen({super.key});

  @override
  ConsumerState<MesocyclePlannerScreen> createState() =>
      _MesocyclePlannerScreenState();
}

class _MesocyclePlannerScreenState
    extends ConsumerState<MesocyclePlannerScreen> {
  int? _selectedWeekProgramId;
  int _selectedWeek = 1;
  int? _completingDayId;
  int? _deletingProgramId;

  List<ProgramWeek> _resolveWeeks(TrainingProgram program) {
    if (program.weeks.isNotEmpty) {
      return program.weeks;
    }
    if (program.days.isEmpty) return const [];
    final grouped = <int, List<ProgramDay>>{};
    for (final d in program.days) {
      grouped.putIfAbsent(d.weekNumber, () => []).add(d);
    }
    final weekNums = grouped.keys.toList()..sort();
    return [
      for (final wk in weekNums)
        () {
          final days = grouped[wk]!
            ..sort((a, b) => a.dayNumber.compareTo(b.dayNumber));
          final done = days.where((d) => d.completed).length;
          final isDeload =
              program.deloadWeek == wk || days.any((d) => d.isDeload);
          return ProgramWeek(
            weekNumber: wk,
            isDeload: isDeload,
            intensityRpeTarget: days.first.intensityRpeTarget,
            volumeMultiplier: days.first.volumeMultiplier,
            completedDays: done,
            totalDays: days.length,
            completed: days.isNotEmpty && done >= days.length,
            days: days,
          );
        }(),
    ];
  }

  int _effectiveSelectedWeek(
    TrainingProgram program,
    List<ProgramWeek> weeks,
  ) {
    if (_selectedWeekProgramId != program.id) {
      _selectedWeekProgramId = program.id;
      _selectedWeek = program.currentWeek;
    }
    if (weeks.isEmpty) return program.currentWeek;
    final hasMatch = weeks.any((w) => w.weekNumber == _selectedWeek);
    if (hasMatch) return _selectedWeek;
    return weeks.first.weekNumber;
  }

  static String _displayMuscleName(String raw) {
    final upper = raw.trim().toUpperCase().replaceAll(' ', '_');
    if (upper.isEmpty) return '';
    if (muscleNames.containsKey(upper)) return muscleNames[upper]!;
    if (upper == 'LOWER_BACK') return AnatomyMuscleGroups.label('LOWER_BACK');
    final backend = AnatomyMuscleGroups.toBackendCode(upper);
    return muscleNames[backend] ?? AnatomyMuscleGroups.label(upper);
  }

  Future<void> _refreshAll() async {
    await Future.wait([
      ref.refresh(activeProgramProvider.future).then<void>((_) {}, onError: (_) {}),
      ref.refresh(programsProvider.future).then<void>((_) {}, onError: (_) {}),
    ]);
  }

  Future<void> _completeDay(TrainingProgram program, ProgramDay day) async {
    if (_completingDayId != null || _deletingProgramId != null) return;
    setState(() => _completingDayId = day.id);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final updated = await ref
          .read(programRepositoryProvider)
          .completeDay(program.id, day.id);
      if (!mounted) return;
      if (updated.currentWeek > 0) {
        _selectedWeek = updated.currentWeek;
      }
      ref.invalidate(activeProgramProvider);
      ref.invalidate(programsProvider);
      ref.invalidate(programDetailProvider(program.id));
      ref.invalidate(progressProvider);
      ref.invalidate(leagueProvider);
      AppTheme.celebrate();
      final xp = updated.xpAwarded ?? 30;
      final msg = updated.isCompleted && xp >= 200
          ? '¡Mesociclo completado! +$xp XP ganados'
          : (xp > 0
              ? 'Sesión completada · +$xp XP ganados'
              : 'Sesión marcada como completada');
      messenger.showSnackBar(SnackBar(content: Text(msg)));
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(errorSnackBar(apiErrorMessage(e)));
    } finally {
      if (mounted) setState(() => _completingDayId = null);
    }
  }

  void _startDayWorkout(ProgramDay day, {bool withHaptic = false}) {
    if (withHaptic) AppTheme.impact();
    final router = GoRouter.maybeOf(context);
    if (router == null) return;
    if (day.routineId != null) {
      router.push('/routines/${day.routineId}');
    } else {
      router.go('/workout');
    }
  }

  Future<void> _openGeneratorSheet() async {
    final width = MediaQuery.sizeOf(context).width;
    final created = await showModalBottomSheet<TrainingProgram>(
      context: context,
      isScrollControlled: true,
      useRootNavigator: true,
      constraints: BoxConstraints(
        maxWidth: width >= 960 ? 640 : double.infinity,
      ),
      builder: (_) => const _GenerateMesocycleSheet(),
    );
    if (created == null || !mounted) return;
    ref.invalidate(activeProgramProvider);
    ref.invalidate(programsProvider);
    ref.invalidate(myRoutinesProvider);
    setState(() {
      _selectedWeekProgramId = created.id;
      _selectedWeek = created.currentWeek;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Mesociclo "${created.name}" creado')),
    );
  }

  Future<void> _confirmDeleteProgram(TrainingProgram program) async {
    if (_deletingProgramId != null || _completingDayId != null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Eliminar mesociclo'),
        content: Text(
          '¿Seguro que quieres eliminar "${program.name}"? Esta acción no se puede deshacer.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.error,
              foregroundColor: pickOnColor(AppTheme.error),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _deletingProgramId = program.id);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(programRepositoryProvider).deleteProgram(program.id);
      if (!mounted) return;
      if (_selectedWeekProgramId == program.id) {
        _selectedWeekProgramId = null;
        _selectedWeek = 1;
      }
      ref.invalidate(activeProgramProvider);
      ref.invalidate(programsProvider);
      ref.invalidate(programDetailProvider(program.id));
      messenger.showSnackBar(
        SnackBar(content: Text('Mesociclo "${program.name}" eliminado')),
      );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(errorSnackBar(apiErrorMessage(e)));
    } finally {
      if (mounted) setState(() => _deletingProgramId = null);
    }
  }

  static String _shortGoalBadge(String goal) => switch (goal.trim().toUpperCase()) {
        'HYPERTROPHY' => 'Hipertrofia',
        'STRENGTH' => 'Fuerza',
        'FAT_LOSS' => 'Definición',
        'ATHLETIC' => 'Atlético',
        'POWERBUILDING' => 'Powerbuilding',
        _ => programGoalLabel(goal),
      };

  static Color _goalColor(String goal, BrandTheme brand) =>
      switch (goal.trim().toUpperCase()) {
        'STRENGTH' => AppTheme.fire,
        'FAT_LOSS' => AppTheme.success,
        'ATHLETIC' => AppTheme.accent,
        'POWERBUILDING' => AppTheme.warning,
        _ => brand.primary,
      };

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final activeAsync = ref.watch(activeProgramProvider);
    final programsAsync = ref.watch(programsProvider);
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= 960;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Volver',
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () {
            if (Navigator.canPop(context)) {
              Navigator.pop(context);
            } else {
              GoRouter.maybeOf(context)?.go('/');
            }
          },
        ),
        title: const Text(
          'Mesociclos IA',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: TextButton.icon(
              key: const Key('mesocycle_appbar_new_btn'),
              onPressed: _openGeneratorSheet,
              icon: const Icon(Icons.auto_awesome_rounded, size: 18),
              label: const Text('Nuevo IA'),
            ),
          ),
        ],
      ),
      body: ResponsiveContainer.dashboard(
        child: activeAsync.when(
          loading: () => const ListCardsSkeleton(
            count: 4,
            height: 92,
            padding: EdgeInsets.fromLTRB(16, 16, 16, 32),
          ),
          error: (e, _) => ErrorState(
            apiErrorMessage(e),
            onRetry: () {
              ref.invalidate(activeProgramProvider);
              ref.invalidate(programsProvider);
            },
          ),
          data: (active) {
            final history = programsAsync.valueOrNull ?? const <TrainingProgram>[];
            final historyError = programsAsync.hasError ? programsAsync.error : null;

            if (active == null) {
              return RefreshIndicator(
                color: brand.primary,
                backgroundColor: AppTheme.card,
                onRefresh: _refreshAll,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
                  children: [
                    _buildEmptyHero(brand),
                    if (historyError != null)
                      ErrorState(
                        apiErrorMessage(historyError),
                        onRetry: () => ref.invalidate(programsProvider),
                      )
                    else if (history.isNotEmpty)
                      _buildHistorySection(history, brand),
                  ],
                ),
              );
            }

            final weeks = _resolveWeeks(active);
            final currentSelectedWeekNum = _effectiveSelectedWeek(active, weeks);
            final selectedWeekObj = weeks.isEmpty
                ? null
                : weeks.firstWhere(
                    (w) => w.weekNumber == currentSelectedWeekNum,
                    orElse: () => weeks.first,
                  );

            final showCompletedCard =
                active.nextDay == null && (active.isCompleted || active.totalDays > 0);

            final leftColumn = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildExecutiveHero(
                  active,
                  brand,
                  showCreateButton: !showCompletedCard,
                ),
                if (active.nextDay != null)
                  _buildNextSessionCard(active, active.nextDay!, brand)
                else if (showCompletedCard)
                  _buildCompletedMesocycleCard(active, brand),
                if (isDesktop && history.isNotEmpty)
                  _buildHistorySection(history, brand),
                if (isDesktop && historyError != null)
                  ErrorState(
                    apiErrorMessage(historyError),
                    onRetry: () => ref.invalidate(programsProvider),
                  ),
              ],
            );

            final rightColumn = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildTimelineSection(
                  program: active,
                  weeks: weeks,
                  selectedWeek: selectedWeekObj,
                  brand: brand,
                ),
                if (!isDesktop && history.isNotEmpty)
                  _buildHistorySection(history, brand),
                if (!isDesktop && historyError != null)
                  ErrorState(
                    apiErrorMessage(historyError),
                    onRetry: () => ref.invalidate(programsProvider),
                  ),
              ],
            );

            if (isDesktop) {
              return RefreshIndicator(
                color: brand.primary,
                backgroundColor: AppTheme.card,
                onRefresh: _refreshAll,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 5, child: leftColumn),
                        const SizedBox(width: 20),
                        Expanded(flex: 7, child: rightColumn),
                      ],
                    ),
                  ],
                ),
              );
            }

            return RefreshIndicator(
              color: brand.primary,
              backgroundColor: AppTheme.card,
              onRefresh: _refreshAll,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
                children: [
                  leftColumn,
                  rightColumn,
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildEmptyHero(BrandTheme brand) {
    return AppCard(
      variant: AppCardVariant.hero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconBadge(
                Icons.calendar_month_rounded,
                gradient: brand.brandGradient,
                size: 48,
              ),
              const SizedBox(width: 14),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Planificador de Mesociclos IA',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                    SizedBox(height: 3),
                    Text(
                      'Periodización por bloques, sobrecarga progresiva por RPE y semana de descarga automática.',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppTheme.textSecondary,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppTheme.surface.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppTheme.border),
            ),
            child: const Text(
              'Aún no tienes un mesociclo activo. Genera un bloque personalizado según tu objetivo, frecuencia semanal y nivel de experiencia.',
              style: TextStyle(
                fontSize: 13,
                color: AppTheme.textSecondary,
                height: 1.4,
              ),
            ),
          ),
          const SizedBox(height: 16),
          GradientButton(
            key: const Key('mesocycle_create_cta'),
            label: '+ Nuevo Mesociclo IA',
            icon: Icons.auto_awesome_rounded,
            onPressed: _openGeneratorSheet,
          ),
        ],
      ),
    );
  }

  Widget _buildExecutiveHero(
    TrainingProgram program,
    BrandTheme brand, {
    bool showCreateButton = true,
  }) {
    final goalColor = _goalColor(program.goal, brand);
    final pct = (program.progress * 100).round();
    final isInDeloadWeek =
        program.deloadWeek != null && program.currentWeek == program.deloadWeek;

    return AppCard(
      variant: AppCardVariant.hero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              ProgressRing(
                value: program.progress,
                size: 86,
                stroke: 8,
                gradient: program.isCompleted
                    ? AppTheme.successGradient
                    : brand.brandGradient,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('$pct%', style: AppTheme.display(24)),
                        Text(
                          '${program.completedDays}/${program.totalDays}',
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textSecondary,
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
                    const Text(
                      'Planificador de Mesociclos IA',
                      style: AppTheme.label,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      program.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textPrimary,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        _InfoPill(
                          label: _shortGoalBadge(program.goal),
                          color: goalColor,
                          solid: true,
                        ),
                        if (program.isCompleted)
                          const _InfoPill(
                            label: 'Completado',
                            color: AppTheme.success,
                            solid: true,
                          )
                        else
                          _InfoPill(
                            label:
                                'Semana ${program.currentWeek} de ${program.durationWeeks}',
                            color: brand.secondary,
                          ),
                        _InfoPill(
                          label: '${program.daysPerWeek} días/sem',
                          color: AppTheme.textSecondary,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (program.description != null &&
              program.description!.trim().isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              program.description!,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12.5,
                color: AppTheme.textSecondary,
                height: 1.4,
              ),
            ),
          ],
          if (program.deloadWeek != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: (isInDeloadWeek ? AppTheme.warning : AppTheme.accent)
                    .withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: (isInDeloadWeek ? AppTheme.warning : AppTheme.accent)
                      .withValues(alpha: 0.45),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.shield_rounded,
                    size: 18,
                    color: isInDeloadWeek ? AppTheme.warning : AppTheme.accent,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isInDeloadWeek
                          ? 'Semana de descarga activa (Sem ${program.deloadWeek}) · Reduce volumen al 65%'
                          : 'Semana de descarga programada · Semana ${program.deloadWeek}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (program.isAssignedByCoach && program.assignedByName != null) ...[
            const SizedBox(height: 8),
            Text(
              'Asignado por ${program.assignedByName}',
              style: const TextStyle(
                fontSize: 11.5,
                color: AppTheme.textSecondary,
              ),
            ),
          ],
          if (showCreateButton) ...[
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                key: const Key('mesocycle_create_cta'),
                onPressed: _openGeneratorSheet,
                icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                label: const Text('+ Nuevo Mesociclo IA'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCompletedMesocycleCard(
    TrainingProgram program,
    BrandTheme brand,
  ) {
    return AppCard(
      key: const Key('mesocycle_completed_card'),
      variant: AppCardVariant.glass,
      glow: AppTheme.success,
      borderColor: AppTheme.success.withValues(alpha: 0.45),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const IconBadge(
                Icons.emoji_events_rounded,
                gradient: AppTheme.successGradient,
                size: 42,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'MESOCICLO COMPLETADO',
                      style: AppTheme.label,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '¡${program.completedDays}/${program.totalDays} sesiones logradas!',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const Text(
            'Has completado todas las semanas planificadas. Genera tu siguiente bloque periodizado para seguir progresando.',
            style: TextStyle(
              fontSize: 12.5,
              color: AppTheme.textSecondary,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 14),
          GradientButton(
            key: const Key('mesocycle_create_cta'),
            label: '+ Nuevo Mesociclo IA',
            icon: Icons.auto_awesome_rounded,
            height: 48,
            onPressed: _openGeneratorSheet,
          ),
        ],
      ),
    );
  }

  Widget _buildNextSessionCard(
    TrainingProgram program,
    ProgramDay nextDay,
    BrandTheme brand,
  ) {
    final busy = _completingDayId == nextDay.id;
    final volPct = (nextDay.volumeMultiplier * 100).round();

    return AppCard(
      key: const Key('mesocycle_next_session_card'),
      variant: AppCardVariant.glass,
      glow: brand.primary,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconBadge(
                Icons.bolt_rounded,
                gradient: brand.brandGradient,
                size: 40,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'SIGUIENTE SESIÓN · SEM ${nextDay.weekNumber} DÍA ${nextDay.dayNumber}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.label,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Siguiente sesión: ${nextDay.title}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _InfoPill(
                label: 'RPE ${nextDay.intensityRpeTarget.toStringAsFixed(1)}',
                color: AppTheme.warning,
              ),
              _InfoPill(
                label: nextDay.isDeload ? '$volPct% Descarga' : '$volPct% vol',
                color: nextDay.isDeload ? AppTheme.accent : brand.secondary,
              ),
              for (final m in nextDay.focusMuscleList)
                _InfoPill(
                  label: _displayMuscleName(m),
                  color: AppTheme.textSecondary,
                ),
            ],
          ),
          const SizedBox(height: 14),
          GradientButton(
            key: const Key('mesocycle_start_next_btn'),
            label: 'Iniciar entreno',
            icon: Icons.play_arrow_rounded,
            height: 48,
            onPressed: () => _startDayWorkout(nextDay),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              key: const Key('mesocycle_complete_next_btn'),
              onPressed: busy ? null : () => _completeDay(program, nextDay),
              icon: busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(
                      Icons.check_circle_outline_rounded,
                      color: AppTheme.success,
                    ),
              label: const Text(
                'Marcar completada (+30 XP)',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTimelineSection({
    required TrainingProgram program,
    required List<ProgramWeek> weeks,
    required ProgramWeek? selectedWeek,
    required BrandTheme brand,
  }) {
    if (weeks.isEmpty) {
      return const AppCard(
        variant: AppCardVariant.subtle,
        child: Text(
          'Este mesociclo no tiene sesiones programadas todavía.',
          style: TextStyle(color: AppTheme.textSecondary),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          'Calendario por semanas',
          subtitle:
              '${program.durationWeeks} semanas · Sobrecarga progresiva y control de volumen',
        ),
        SizedBox(
          height: 52,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(vertical: 4),
            children: [
              for (final w in weeks)
                () {
                  final isSelected = selectedWeek?.weekNumber == w.weekNumber;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      key: Key('mesocycle_week_chip_${w.weekNumber}'),
                      avatar: w.completed
                          ? Icon(
                              Icons.check_circle_rounded,
                              size: 16,
                              color: isSelected
                                  ? brand.onPrimary
                                  : AppTheme.success,
                            )
                          : (w.isDeload
                              ? Icon(
                                  Icons.shield_rounded,
                                  size: 15,
                                  color: isSelected
                                      ? brand.onPrimary
                                      : AppTheme.accent,
                                )
                              : null),
                      label: Text(
                        w.isDeload
                            ? 'Sem ${w.weekNumber} (Descarga)'
                            : 'Sem ${w.weekNumber}',
                      ),
                      selected: isSelected,
                      onSelected: (_) {
                        AppTheme.tap();
                        setState(() => _selectedWeek = w.weekNumber);
                      },
                    ),
                  );
                }(),
            ],
          ),
        ),
        if (selectedWeek != null) ...[
          const SizedBox(height: 10),
          AppCard(
            variant: AppCardVariant.subtle,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  selectedWeek.isDeload
                      ? 'Semana ${selectedWeek.weekNumber} · Descarga'
                      : 'Semana ${selectedWeek.weekNumber}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary,
                  ),
                ),
                _InfoPill(
                  label:
                      'RPE ${selectedWeek.intensityRpeTarget.toStringAsFixed(1)}',
                  color: AppTheme.warning,
                ),
                _InfoPill(
                  label: selectedWeek.isDeload
                      ? '${(selectedWeek.volumeMultiplier * 100).round()}% Descarga'
                      : '${(selectedWeek.volumeMultiplier * 100).round()}% vol',
                  color: selectedWeek.isDeload
                      ? AppTheme.accent
                      : brand.secondary,
                ),
                _InfoPill(
                  label:
                      '${selectedWeek.completedDays}/${selectedWeek.totalDays} hechas',
                  color: selectedWeek.completed
                      ? AppTheme.success
                      : AppTheme.textSecondary,
                ),
              ],
            ),
          ),
          for (final day in selectedWeek.days)
            _buildDayCard(program, day, brand),
        ],
      ],
    );
  }

  Widget _buildDayCard(
    TrainingProgram program,
    ProgramDay day,
    BrandTheme brand,
  ) {
    final busy = _completingDayId == day.id;
    final volPct = (day.volumeMultiplier * 100).round();

    return AppCard(
      key: Key('mesocycle_day_card_${day.id}'),
      variant: day.completed ? AppCardVariant.subtle : AppCardVariant.standard,
      borderColor: day.completed
          ? AppTheme.success.withValues(alpha: 0.45)
          : (day.isDeload ? AppTheme.accent.withValues(alpha: 0.4) : null),
      padding: const EdgeInsets.all(14),
      onTap: (!day.completed || day.routineId != null)
          ? () => _startDayWorkout(day)
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: (day.completed ? AppTheme.success : brand.primary)
                      .withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: (day.completed ? AppTheme.success : brand.primary)
                        .withValues(alpha: 0.5),
                  ),
                ),
                child: day.completed
                    ? const Icon(
                        Icons.check_rounded,
                        size: 18,
                        color: AppTheme.success,
                      )
                    : FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          'D${day.dayNumber}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: brand.primary,
                          ),
                        ),
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      day.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        _InfoPill(
                          label: 'RPE ${day.intensityRpeTarget.toStringAsFixed(1)}',
                          color: AppTheme.warning,
                        ),
                        _InfoPill(
                          label: day.isDeload
                              ? '$volPct% Descarga'
                              : '$volPct%',
                          color: day.isDeload
                              ? AppTheme.accent
                              : brand.secondary,
                        ),
                        if (day.completed)
                          const _InfoPill(
                            label: 'Completada',
                            color: AppTheme.success,
                          ),
                        for (final m in day.focusMuscleList)
                          _InfoPill(
                            label: _displayMuscleName(m),
                            color: AppTheme.textSecondary,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (!day.completed) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: () => _startDayWorkout(day, withHaptic: true),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: const Icon(Icons.play_arrow_rounded, size: 17),
                  label: const Text('Iniciar'),
                ),
                TextButton.icon(
                  key: Key('mesocycle_complete_day_${day.id}'),
                  onPressed: busy ? null : () => _completeDay(program, day),
                  icon: busy
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(
                          Icons.check_circle_outline_rounded,
                          size: 17,
                          color: AppTheme.success,
                        ),
                  label: const Text(
                    'Completar (+30 XP)',
                    style: TextStyle(color: AppTheme.success),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildHistorySection(List<TrainingProgram> programs, BrandTheme brand) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader('Historial de programas (${programs.length})'),
        for (final p in programs)
          AppCard(
            key: Key('mesocycle_history_card_${p.id}'),
            variant: AppCardVariant.standard,
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            p.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              _InfoPill(
                                label: _shortGoalBadge(p.goal),
                                color: _goalColor(p.goal, brand),
                              ),
                              if (p.active)
                                const _InfoPill(
                                  label: 'Activo',
                                  color: AppTheme.success,
                                ),
                              if (p.isCompleted)
                                const _InfoPill(
                                  label: 'Completado',
                                  color: AppTheme.accent,
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      key: Key('mesocycle_delete_${p.id}'),
                      tooltip: 'Eliminar programa',
                      icon: _deletingProgramId == p.id
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(
                              Icons.delete_outline_rounded,
                              color: AppTheme.error,
                            ),
                      onPressed: _deletingProgramId != null
                          ? null
                          : () => _confirmDeleteProgram(p),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${p.durationWeeks} sem · ${p.daysPerWeek} días/sem',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${p.completedDays}/${p.totalDays} sesiones',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: brand.primary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                AnimatedProgressBar(
                  value: p.progress,
                  height: 6,
                  gradient: p.isCompleted ? AppTheme.successGradient : brand.brandGradient,
                  trackColor: AppTheme.surface,
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _GenerateMesocycleSheet extends ConsumerStatefulWidget {
  const _GenerateMesocycleSheet();

  @override
  ConsumerState<_GenerateMesocycleSheet> createState() =>
      _GenerateMesocycleSheetState();
}

class _GenerateMesocycleSheetState
    extends ConsumerState<_GenerateMesocycleSheet> {
  final TextEditingController _nameCtrl = TextEditingController();
  String _goal = 'HYPERTROPHY';
  int _durationWeeks = 6;
  int _daysPerWeek = 4;
  String _experienceLevel = 'INTERMEDIATE';
  bool _includeDeload = true;
  bool _submitting = false;
  String? _nameError;
  String? _apiError;

  static const _goals = <(String, String)>[
    ('HYPERTROPHY', 'Hipertrofia'),
    ('STRENGTH', 'Fuerza'),
    ('FAT_LOSS', 'Definición'),
    ('ATHLETIC', 'Atlético'),
    ('POWERBUILDING', 'Powerbuilding'),
  ];

  static const _durations = [4, 6, 8, 12];
  static const _frequencies = [3, 4, 5, 6];
  static const _levels = <(String, String)>[
    ('BEGINNER', 'Principiante'),
    ('INTERMEDIATE', 'Intermedio'),
    ('ADVANCED', 'Avanzado'),
  ];

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  bool _validate() {
    final trimmed = _nameCtrl.text.trim();
    if (trimmed.isNotEmpty && trimmed.length < 3) {
      setState(() {
        _nameError =
            'Usa al menos 3 caracteres (o déjalo vacío para nombre automático)';
      });
      return false;
    }
    if (trimmed.length > 120) {
      setState(() => _nameError = 'El nombre no puede superar 120 caracteres');
      return false;
    }
    if (_nameError != null) setState(() => _nameError = null);
    return true;
  }

  String _splitPreview(int days) => switch (days) {
        3 => 'Full Body A/B/C',
        4 => 'Torso / Pierna',
        5 => 'PPL + Torso / Pierna',
        _ => 'Empuje / Tirón / Pierna ×2',
      };

  Future<void> _submit() async {
    if (_submitting || !_validate()) return;
    setState(() {
      _submitting = true;
      _apiError = null;
    });
    try {
      final rawName = _nameCtrl.text.trim();
      final created = await ref.read(programRepositoryProvider).generateProgram(
            goal: _goal,
            name: rawName.isEmpty ? null : rawName,
            durationWeeks: _durationWeeks,
            daysPerWeek: _daysPerWeek,
            experienceLevel: _experienceLevel,
            includeDeloadWeek: _includeDeload,
          );
      if (!mounted) return;
      AppTheme.celebrate();
      Navigator.of(context).pop(created);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _apiError = apiErrorMessage(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final maxHeight = MediaQuery.sizeOf(context).height * 0.90;

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            20,
            6,
            20,
            MediaQuery.viewInsetsOf(context).bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  IconBadge(
                    Icons.auto_awesome_rounded,
                    gradient: brand.brandGradient,
                    size: 42,
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Nuevo Mesociclo IA',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                        Text(
                          'Diseña tu bloque periodizado con rutinas enlazadas',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              TextField(
                key: const Key('mesocycle_gen_name_input'),
                controller: _nameCtrl,
                maxLength: 120,
                decoration: InputDecoration(
                  labelText: 'Nombre del mesociclo (opcional)',
                  hintText: 'Ej. Hipertrofia Otoño',
                  errorText: _nameError,
                  counterText: '',
                ),
                onChanged: (_) {
                  if (_nameError != null) _validate();
                },
              ),
              const SizedBox(height: 14),
              const Text('OBJETIVO PRINCIPAL', style: AppTheme.label),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final g in _goals)
                    ChoiceChip(
                      key: Key('mesocycle_goal_${g.$1}'),
                      label: Text(g.$2),
                      selected: _goal == g.$1,
                      onSelected: (_) {
                        AppTheme.tap();
                        setState(() => _goal = g.$1);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 14),
              const Text('DURACIÓN DEL MESOCICLO', style: AppTheme.label),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final w in _durations)
                    ChoiceChip(
                      key: Key('mesocycle_duration_$w'),
                      label: Text('$w semanas'),
                      selected: _durationWeeks == w,
                      onSelected: (_) {
                        AppTheme.tap();
                        setState(() => _durationWeeks = w);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 14),
              const Text('FRECUENCIA SEMANAL', style: AppTheme.label),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final d in _frequencies)
                    ChoiceChip(
                      key: Key('mesocycle_freq_$d'),
                      label: Text('$d días/sem'),
                      selected: _daysPerWeek == d,
                      onSelected: (_) {
                        AppTheme.tap();
                        setState(() => _daysPerWeek = d);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 14),
              const Text('NIVEL DE EXPERIENCIA', style: AppTheme.label),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final lvl in _levels)
                    ChoiceChip(
                      key: Key('mesocycle_exp_${lvl.$1}'),
                      label: Text(lvl.$2),
                      selected: _experienceLevel == lvl.$1,
                      onSelected: (_) {
                        AppTheme.tap();
                        setState(() => _experienceLevel = lvl.$1);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 10),
              SwitchListTile(
                key: const Key('mesocycle_deload_switch'),
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Incluir semana de descarga automática',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  _includeDeload
                      ? 'La semana $_durationWeeks bajará el volumen al 65% para supercompensar'
                      : 'Sin semana de descarga programada',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppTheme.textSecondary,
                  ),
                ),
                value: _includeDeload,
                onChanged: (v) {
                  AppTheme.tap();
                  setState(() => _includeDeload = v);
                },
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: brand.primary.withValues(alpha: 0.3),
                  ),
                ),
                child: Text(
                  'Split sugerido: ${_splitPreview(_daysPerWeek)} · ${_durationWeeks * _daysPerWeek} sesiones totales',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textPrimary,
                  ),
                ),
              ),
              if (_apiError != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppTheme.error.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppTheme.error),
                  ),
                  child: Text(
                    _apiError!,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppTheme.error,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              GradientButton(
                key: const Key('mesocycle_gen_submit_btn'),
                label: 'Generar Mesociclo IA',
                icon: Icons.auto_awesome_rounded,
                loading: _submitting,
                onPressed: _submit,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoPill extends StatelessWidget {
  final String label;
  final Color color;
  final bool solid;

  const _InfoPill({
    required this.label,
    required this.color,
    this.solid = false,
  });

  @override
  Widget build(BuildContext context) {
    final fg = solid
        ? pickOnColor(color)
        : ensureDarkSurfaceLegibility(
            color,
            surface: AppTheme.card,
            minContrast: 4.6,
          );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(
        color: solid ? color : color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(8),
        border: solid ? null : Border.all(color: color.withValues(alpha: 0.42)),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
    );
  }
}
