import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/ranks.dart';
import '../../config/theme.dart';
import '../../models/routine.dart';
import '../../providers/auth_provider.dart';
import '../../providers/program_provider.dart';
import '../../providers/routine_provider.dart';
import '../../providers/workout_provider.dart';
import '../../repositories/api_client.dart';
import '../../repositories/routine_repository.dart';
import '../../widgets/exercise_photo.dart';
import '../../widgets/technique_sheet.dart';
import '../../widgets/ui/ui.dart';
import 'create_routine_screen.dart';

class RoutineDetailScreen extends ConsumerStatefulWidget {
  final int routineId;
  const RoutineDetailScreen({super.key, required this.routineId});

  @override
  ConsumerState<RoutineDetailScreen> createState() =>
      _RoutineDetailScreenState();
}

class _RoutineDetailScreenState extends ConsumerState<RoutineDetailScreen> {
  bool _importing = false;
  bool _deleting = false;
  bool _duplicating = false;

  static Color _supersetColor(String group) {
    final g = group.trim().toUpperCase();
    if (g.startsWith('A')) return AppTheme.accent;
    if (g.startsWith('B')) return const Color(0xFFA78BFA);
    if (g.startsWith('C')) return AppTheme.warning;
    if (g.startsWith('D')) return const Color(0xFFFB7185);
    return AppTheme.accent;
  }

  Future<void> _safeRefresh() => ref
      .refresh(routineDetailProvider(widget.routineId).future)
      .then<void>((_) {}, onError: (_) {});

  Future<void> _import() async {
    if (_importing) return;
    setState(() => _importing = true);
    try {
      await ref.read(routineRepositoryProvider).importRoutine(widget.routineId);
      if (!mounted) return;
      ref.invalidate(myRoutinesProvider);
      ref.invalidate(routineDetailProvider(widget.routineId));
      ref.invalidate(publicRoutinesProvider(null));
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Rutina importada a tus rutinas')),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(errorSnackBar(apiErrorMessage(e)));
      }
    }
    if (mounted) setState(() => _importing = false);
  }

  Future<void> _edit(Routine routine) async {
    final updated = await Navigator.of(context).push<Routine>(
      MaterialPageRoute(
        builder: (_) => CreateRoutineScreen(initialRoutine: routine),
      ),
    );
    if (updated != null && mounted) {
      ref.invalidate(routineDetailProvider(widget.routineId));
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Rutina actualizada')),
      );
    }
  }

  Future<void> _duplicate(Routine routine) async {
    if (_duplicating || _deleting) return;
    setState(() => _duplicating = true);
    try {
      final copyName = routine.name.length > 90
          ? '${routine.name.substring(0, 90)} (Copia)'
          : '${routine.name} (Copia)';
      await ref.read(routineRepositoryProvider).createRoutine({
        'name': copyName,
        'description': routine.description ?? '',
        'isPublic': false,
        'exercises': [
          for (final ex in routine.exercises)
            {
              'exerciseId': ex.exerciseId,
              'targetSets': ex.targetSets,
              'targetReps': ex.targetReps,
              if (ex.targetWeight != null) 'targetWeight': ex.targetWeight,
              'restSeconds': ex.restSeconds,
              if (ex.supersetGroup != null &&
                  ex.supersetGroup!.trim().isNotEmpty)
                'supersetGroup': ex.supersetGroup!.trim().toUpperCase(),
              if (ex.notes != null && ex.notes!.trim().isNotEmpty)
                'notes': ex.notes!.trim(),
            },
        ],
      });
      if (!mounted) return;
      ref.invalidate(myRoutinesProvider);
      AppTheme.impact();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Rutina duplicada como "$copyName"')),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(errorSnackBar(apiErrorMessage(e)));
      }
    } finally {
      if (mounted) setState(() => _duplicating = false);
    }
  }

  Future<void> _delete(String name) async {
    if (_deleting) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: AppTheme.error.withValues(alpha: 0.35)),
        ),
        icon: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: AppTheme.error.withValues(alpha: 0.16),
            shape: BoxShape.circle,
            border: Border.all(color: AppTheme.error.withValues(alpha: 0.45)),
          ),
          child: const Icon(
            Icons.delete_outline_rounded,
            color: AppTheme.error,
          ),
        ),
        title: const Text('Eliminar rutina'),
        content: Text(
          'Se eliminará "$name". Esta acción no se puede deshacer.',
          textAlign: TextAlign.center,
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
    setState(() => _deleting = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(routineRepositoryProvider).deleteRoutine(widget.routineId);
      if (!mounted) return;
      ref.invalidate(myRoutinesProvider);
      ref.invalidate(publicRoutinesProvider);
      ref.invalidate(activeProgramProvider);
      ref.invalidate(programsProvider);
      ref.invalidate(programDetailProvider);
      final router = GoRouter.maybeOf(context);
      if (router != null) {
        if (router.canPop()) {
          router.pop();
        } else {
          router.go('/routines');
        }
      } else if (Navigator.canPop(context)) {
        Navigator.pop(context);
      }
      messenger.showSnackBar(const SnackBar(content: Text('Rutina eliminada')));
    } catch (e) {
      if (mounted) {
        setState(() => _deleting = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(errorSnackBar(apiErrorMessage(e)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final routine = ref.watch(routineDetailProvider(widget.routineId));
    final myId = ref.watch(currentUserIdProvider);
    final active = ref.watch(activeWorkoutProvider).valueOrNull != null;
    final loaded = routine.valueOrNull;
    final isOwner = loaded != null && myId != null && loaded.creatorId == myId;
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    return Scaffold(
      appBar: AppBar(
        leading: Navigator.canPop(context)
            ? null
            : IconButton(
                tooltip: 'Volver a rutinas',
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: () => GoRouter.maybeOf(context)?.go('/routines'),
              ),
        title: const Text(
          'Rutina',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (isOwner) ...[
            IconButton(
              key: const Key('routine_detail_edit_btn'),
              tooltip: 'Editar rutina',
              icon: const Icon(Icons.edit_outlined),
              onPressed: (_deleting || _duplicating)
                  ? null
                  : () => _edit(loaded),
            ),
            IconButton(
              key: const Key('routine_detail_duplicate_btn'),
              tooltip: 'Duplicar rutina',
              icon: _duplicating
                  ? AppSpinner(size: 18, strokeWidth: 2, color: brand.secondary)
                  : const Icon(Icons.copy_rounded),
              onPressed: (_deleting || _duplicating)
                  ? null
                  : () => _duplicate(loaded),
            ),
            IconButton(
              tooltip: 'Eliminar rutina',
              icon: _deleting
                  ? const AppSpinner(
                      size: 18,
                      strokeWidth: 2,
                      color: AppTheme.error,
                    )
                  : const Icon(
                      Icons.delete_outline_rounded,
                      color: AppTheme.error,
                    ),
              onPressed:
                  (_deleting || _duplicating) ? null : () => _delete(loaded.name),
            ),
          ],
        ],
      ),
      body: routine.when(
        loading: () => const ResponsiveContainer(
          maxWidth: 880,
          child: ListCardsSkeleton(count: 4, height: 84),
        ),
        error: (e, _) => ErrorState(
          apiErrorMessage(e),
          onRetry: () => ref.invalidate(routineDetailProvider(widget.routineId)),
        ),
        data: (r) {
          final muscles = r.exercises.map((e) => e.muscleGroup).toSet();
          final totalSets = r.exercises.fold<int>(0, (s, e) => s + e.targetSets);
          final canStart = myId != null && r.creatorId == myId;

          return RefreshIndicator(
            color: brand.primary,
            backgroundColor: AppTheme.card,
            onRefresh: _safeRefresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
              children: [
                ResponsiveContainer(
                  maxWidth: 880,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(r.name, style: AppTheme.display(40)),
                      if (r.description != null &&
                          r.description!.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          r.description!,
                          style: const TextStyle(color: AppTheme.textSecondary),
                        ),
                      ],
                      const SizedBox(height: 10),
                      if (r.isCoachAssigned)
                        _CoachAssignmentCard(
                          routine: r,
                          brand: brand,
                          currentUserId: myId,
                        )
                      else
                        Text(
                          'Creada por @${r.creatorUsername}${r.timesImported > 0 ? ' · importada ${r.timesImported} veces' : ''}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppTheme.textMuted,
                          ),
                        ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final m in muscles)
                            Chip(label: Text(muscleName(m))),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          _stat('${r.exercises.length}', 'EJERCICIOS'),
                          _stat('$totalSets', 'SERIES'),
                          _stat('~${(totalSets * 2.5).round()}', 'MINUTOS'),
                        ],
                      ),
                      const SectionHeader('Ejercicios'),
                      for (final (i, ex) in r.exercises.indexed)
                        if (disableAnimations)
                          _buildExerciseCard(context, brand, i, ex)
                        else
                          _buildExerciseCard(context, brand, i, ex)
                              .animate()
                              .fadeIn(delay: (35 * i.clamp(0, 6)).ms)
                              .slideX(begin: 0.05),
                      const SizedBox(height: 16),
                      if (canStart)
                        GradientButton(
                          label: active
                              ? 'Ya tienes un entreno en curso'
                              : 'Empezar esta rutina',
                          icon: Icons.play_arrow_rounded,
                          onPressed: active
                              ? null
                              : () {
                                  ref
                                      .read(activeWorkoutProvider.notifier)
                                      .start(
                                        routine: r,
                                        routineId: r.id,
                                      );
                                  GoRouter.maybeOf(context)?.go('/workout');
                                },
                        )
                      else if (r.isCoachAssigned)
                        Builder(
                          builder: (_) {
                            final previewAccent = ensureDarkSurfaceLegibility(
                              brand.secondary,
                              surface: AppTheme.surface,
                            );
                            final clientHandle = r.creatorUsername.trim();
                            final previewSubtitle = clientHandle.isNotEmpty
                                ? 'Asignada a @$clientHandle · Solo el cliente puede iniciar esta sesión'
                                : 'Solo el cliente puede iniciar esta sesión';
                            return AppCard(
                              key: const Key('coach_routine_preview_banner'),
                              margin: EdgeInsets.zero,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 14,
                              ),
                              variant: AppCardVariant.subtle,
                              borderColor: previewAccent,
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.visibility_rounded,
                                    size: 20,
                                    color: previewAccent,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        const Text(
                                          'Vista previa de rutina asignada al cliente',
                                          style: TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 13.5,
                                            color: AppTheme.textPrimary,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          previewSubtitle,
                                          style: const TextStyle(
                                            fontSize: 12,
                                            color: AppTheme.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        )
                      else
                        GradientButton(
                          label: 'Importar a mis rutinas',
                          icon: Icons.download_rounded,
                          loading: _importing,
                          onPressed: _importing ? null : _import,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildExerciseCard(
    BuildContext context,
    BrandTheme brand,
    int i,
    RoutineExercise ex,
  ) {
    final hasSuperset =
        ex.supersetGroup != null && ex.supersetGroup!.trim().isNotEmpty;
    final ssColor =
        hasSuperset ? _supersetColor(ex.supersetGroup!) : brand.primary;
    return AppCard(
      padding: const EdgeInsets.all(12),
      borderColor: hasSuperset ? ssColor.withValues(alpha: 0.45) : null,
      onTap: () => showTechniqueSheet(
        context,
        exerciseId: ex.exerciseId,
        name: ex.exerciseName,
        muscleGroup: ex.muscleGroup,
      ),
      child: Row(
        children: [
          Stack(
            children: [
              ExercisePhoto(
                ex.exerciseName,
                width: 60,
                height: 60,
                radius: 14,
                shade: false,
              ),
              Positioned(
                left: 4,
                top: 4,
                child: Container(
                  width: 22,
                  height: 22,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    gradient: brand.brandGradient,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '${i + 1}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: brand.onBrandGradient,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (hasSuperset) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        margin: const EdgeInsets.only(right: 6),
                        decoration: BoxDecoration(
                          color: ssColor.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: ssColor.withValues(alpha: 0.65),
                          ),
                        ),
                        child: Text(
                          'SS ${ex.supersetGroup!.trim().toUpperCase()}',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: ensureDarkSurfaceLegibility(
                              ssColor,
                              surface: AppTheme.card,
                              minContrast: 4.5,
                            ),
                          ),
                        ),
                      ),
                    ],
                    Expanded(
                      child: Text(
                        ex.exerciseName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
                Text(
                  '${ex.targetSets} × ${ex.targetReps}'
                  '${ex.targetWeight != null ? ' · ${ex.targetWeight} kg' : ''} · descanso ${ex.restSeconds}s',
                  style: const TextStyle(
                    color: AppTheme.textSecondary,
                    fontSize: 12,
                  ),
                ),
                if (ex.notes != null && ex.notes!.trim().isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    ex.notes!.trim(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppTheme.textMuted,
                      fontSize: 11.5,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _stat(String value, String label) => Expanded(
        child: AppCard(
          margin: const EdgeInsets.symmetric(horizontal: 4),
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
          child: Column(
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(value, style: AppTheme.display(26)),
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: AppTheme.label.copyWith(fontSize: 9),
                ),
              ),
            ],
          ),
        ),
      );
}

class _CoachAssignmentCard extends StatelessWidget {
  final Routine routine;
  final BrandTheme brand;
  final int? currentUserId;

  const _CoachAssignmentCard({
    required this.routine,
    required this.brand,
    this.currentUserId,
  });

  @override
  Widget build(BuildContext context) {
    final isAssignedByMe =
        currentUserId != null && routine.assignedByUserId == currentUserId;
    final isClientViewer =
        currentUserId != null && routine.creatorId == currentUserId;
    final rawCoachName = routine.assignedByName?.trim();
    final hasCoachName = rawCoachName != null && rawCoachName.isNotEmpty;
    final orgSuffix = (routine.assignedByOrgName != null &&
            routine.assignedByOrgName!.trim().isNotEmpty)
        ? ' (${routine.assignedByOrgName!.trim()})'
        : '';
    final attribution = isAssignedByMe
        ? 'Asignada por ti como entrenador$orgSuffix'
        : isClientViewer
            ? (hasCoachName
                ? 'Asignada por tu entrenador · $rawCoachName$orgSuffix'
                : 'Asignada por tu entrenador$orgSuffix')
            : (hasCoachName
                ? 'Asignada por el entrenador · $rawCoachName$orgSuffix'
                : 'Asignada por un entrenador$orgSuffix');
    final chatLabel = hasCoachName
        ? 'Chatear con $rawCoachName'
        : (isClientViewer
            ? 'Chatear con tu entrenador'
            : 'Chatear con el entrenador');
    final canChatWithCoach = currentUserId != null &&
        routine.assignedByUserId != null &&
        !isAssignedByMe;
    final hasNote =
        routine.coachNote != null && routine.coachNote!.trim().isNotEmpty;

    return AppCard(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.all(16),
      glow: brand.primary,
      gradient: brand.heroGradient,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconBadge(
                Icons.verified_user_rounded,
                size: 40,
                gradient: brand.brandGradient,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'PLAN DE ENTRENAMIENTO PERSONALIZADO',
                      style: AppTheme.label
                          .copyWith(color: brand.secondary, fontSize: 10),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      attribution,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (routine.targetDaysPerWeek != null &&
              routine.targetDaysPerWeek! > 0) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: brand.secondary.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(10),
                border:
                    Border.all(color: brand.secondary.withValues(alpha: 0.5)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.calendar_today_rounded,
                    size: 13,
                    color: brand.secondary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    routine.targetDaysPerWeek == 1
                        ? '1 día/semana'
                        : '${routine.targetDaysPerWeek} días/semana',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: brand.secondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (hasNote) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.surface.withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: brand.primary.withValues(alpha: 0.35)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.format_quote_rounded,
                    size: 18,
                    color: brand.secondary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      routine.coachNote!.trim(),
                      style: const TextStyle(
                        fontSize: 12.5,
                        height: 1.4,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (canChatWithCoach) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.textPrimary,
                  side: BorderSide(color: brand.primary.withValues(alpha: 0.65)),
                ),
                onPressed: () {
                  AppTheme.tap();
                  GoRouter.maybeOf(context)
                      ?.push('/chat/${routine.assignedByUserId}');
                },
                icon: Icon(
                  Icons.chat_bubble_rounded,
                  size: 17,
                  color: brand.primary,
                ),
                label: Text(chatLabel),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
