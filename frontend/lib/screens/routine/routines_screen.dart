import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/theme.dart';
import '../../models/routine.dart';
import '../../providers/routine_provider.dart';
import '../../providers/workout_provider.dart';
import '../../repositories/api_client.dart';
import '../../widgets/ui/ui.dart';
import '../coach/coach_screen.dart' show showCoachRoutineSheet;

class RoutinesScreen extends ConsumerStatefulWidget {
  const RoutinesScreen({super.key});
  @override
  ConsumerState<RoutinesScreen> createState() => _RoutinesScreenState();
}

class _RoutinesScreenState extends ConsumerState<RoutinesScreen> with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  void _startRoutine(Routine r) {
    AppTheme.impact();
    ref.read(activeWorkoutProvider.notifier).start(routine: r, routineId: r.id);
    context.go('/workout');
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final isMobileShell = MediaQuery.sizeOf(context).width < 960;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Rutinas', maxLines: 1, overflow: TextOverflow.ellipsis),
        bottom: TabBar(
          controller: _tabCtrl,
          tabs: const [
            Tab(text: 'Mis Rutinas'),
            Tab(text: 'Públicas'),
          ],
        ),
      ),
      floatingActionButton: Padding(
        key: const Key('routines_fab_padding'),
        padding: EdgeInsets.only(bottom: isMobileShell ? 84 : 0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            FloatingActionButton.extended(
              heroTag: 'routine-ai',
              backgroundColor: brand.secondary,
              foregroundColor: pickOnColor(brand.secondary),
              onPressed: () => showCoachRoutineSheet(context),
              icon: const Icon(Icons.auto_awesome_rounded),
              label: const Text('Crear con IA', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
            const SizedBox(height: 12),
            FloatingActionButton(
              heroTag: 'routine-new',
              tooltip: 'Nueva rutina',
              backgroundColor: brand.primary,
              foregroundColor: brand.onPrimary,
              onPressed: () => context.push('/routines/create'),
              child: const Icon(Icons.add),
            ),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabCtrl,
        children: [_myRoutines(isMobileShell), _publicRoutines(isMobileShell)],
      ),
    );
  }

  Widget _mesocycleBanner(BrandTheme brand) => ResponsiveContainer(
        maxWidth: 960,
        child: AppCard(
          variant: AppCardVariant.hero,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          onTap: () => context.push('/programs'),
          child: Row(
            children: [
              IconBadge(Icons.calendar_month_rounded, size: 40, gradient: brand.brandGradient),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Planificador de Mesociclos IA',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Bloques periodizados de 4–12 semanas con progresión automática',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: brand.secondary, fontSize: 12, fontWeight: FontWeight.w500),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Icon(Icons.chevron_right_rounded, color: brand.primary),
            ],
          ),
        ),
      );

  Widget _myRoutines(bool isMobileShell) {
    final routines = ref.watch(myRoutinesProvider);
    final active = ref.watch(activeWorkoutProvider).valueOrNull != null;
    final brand = BrandTheme.of(context);
    final bottomPad = isMobileShell ? 220.0 : 148.0;

    return routines.when(
      loading: () => const ResponsiveContainer(
        maxWidth: 960,
        child: ListCardsSkeleton(count: 5, height: 84),
      ),
      error: (e, _) => ErrorState(apiErrorMessage(e), onRetry: () => ref.invalidate(myRoutinesProvider)),
      data: (list) {
        if (list.isEmpty) {
          return RefreshIndicator(
            color: brand.primary,
            backgroundColor: AppTheme.card,
            onRefresh: () => ref.refresh(myRoutinesProvider.future),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(16, 12, 16, bottomPad),
              children: [
                _mesocycleBanner(brand),
                const SizedBox(height: 12),
                EmptyState(
                  icon: Icons.list_alt_rounded,
                  title: 'No tienes rutinas',
                  message: 'Crea una rutina propia o pídele a tu Coach IA que diseñe una para ti.',
                  actionLabel: 'Crear rutina',
                  onAction: () => context.push('/routines/create'),
                ),
              ],
            ),
          );
        }

        final assigned = list.where((r) => r.isCoachAssigned).toList();
        final own = list.where((r) => !r.isCoachAssigned).toList();
        final ordered = [...assigned, ...own];

        return RefreshIndicator(
          color: brand.primary,
          backgroundColor: AppTheme.card,
          onRefresh: () => ref.refresh(myRoutinesProvider.future),
          child: ListView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(16, 12, 16, bottomPad),
            itemCount: ordered.length + 1,
            itemBuilder: (_, i) {
              if (i == 0) return _mesocycleBanner(brand);
              final r = ordered[i - 1];
              return ResponsiveContainer(
                maxWidth: 960,
                child: r.isCoachAssigned
                    ? _CoachAssignedRoutineCard(
                        routine: r,
                        brand: brand,
                        workoutActive: active,
                        onOpen: () => context.push('/routines/${r.id}'),
                        onPlay: active ? null : () => _startRoutine(r),
                      )
                    : AppCard(
                        padding: const EdgeInsets.all(14),
                        onTap: () => context.push('/routines/${r.id}'),
                        child: Row(children: [
                          const IconBadge(Icons.fitness_center_rounded),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  r.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${r.exercises.length} ${r.exercises.length == 1 ? 'ejercicio' : 'ejercicios'}'
                                  '${r.isPublic ? ' · Pública' : ''}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: active ? 'Ya tienes un entreno en curso' : 'Empezar rutina',
                            icon: Icon(
                              Icons.play_circle_fill_rounded,
                              color: active ? AppTheme.textMuted : brand.primary,
                              size: 32,
                            ),
                            onPressed: active ? null : () => _startRoutine(r),
                          ),
                        ]),
                      ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _publicRoutines(bool isMobileShell) {
    final routines = ref.watch(publicRoutinesProvider(null));
    final brand = BrandTheme.of(context);
    final bottomPad = isMobileShell ? 220.0 : 148.0;
    return routines.when(
      loading: () => const ResponsiveContainer(
        maxWidth: 960,
        child: ListCardsSkeleton(count: 5, height: 84),
      ),
      error: (e, _) => ErrorState(
        apiErrorMessage(e),
        onRetry: () => ref.invalidate(publicRoutinesProvider(null)),
      ),
      data: (result) {
        if (result.content.isEmpty) {
          return RefreshIndicator(
            color: brand.primary,
            backgroundColor: AppTheme.card,
            onRefresh: () => ref.refresh(publicRoutinesProvider(null).future),
            child: const CustomScrollView(
              physics: AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: EmptyState(
                    icon: Icons.public_rounded,
                    title: 'No hay rutinas públicas',
                    message: 'Cuando alguien comparta una rutina pública aparecerá aquí.',
                  ),
                ),
              ],
            ),
          );
        }
        return RefreshIndicator(
          color: brand.primary,
          backgroundColor: AppTheme.card,
          onRefresh: () => ref.refresh(publicRoutinesProvider(null).future),
          child: ListView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(16, 12, 16, bottomPad),
            itemCount: result.content.length,
            itemBuilder: (_, i) {
              final r = result.content[i];
              return ResponsiveContainer(
                maxWidth: 960,
                child: AppCard(
                  padding: const EdgeInsets.all(14),
                  onTap: () => context.push('/routines/${r.id}'),
                  child: Row(children: [
                    const IconBadge(Icons.public_rounded, gradient: AppTheme.successGradient),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            r.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'por @${r.creatorUsername} · ${r.exercises.length} ejercicios · '
                            '${r.timesImported} ${r.timesImported == 1 ? 'importación' : 'importaciones'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right_rounded, color: AppTheme.textSecondary),
                  ]),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class _CoachAssignedRoutineCard extends StatelessWidget {
  final Routine routine;
  final BrandTheme brand;
  final bool workoutActive;
  final VoidCallback onOpen;
  final VoidCallback? onPlay;

  const _CoachAssignedRoutineCard({
    required this.routine,
    required this.brand,
    required this.workoutActive,
    required this.onOpen,
    required this.onPlay,
  });

  @override
  Widget build(BuildContext context) {
    final hasNote = routine.coachNote != null && routine.coachNote!.trim().isNotEmpty;
    final coachLabel = routine.assignedByName != null && routine.assignedByName!.trim().isNotEmpty
        ? ' · ${routine.assignedByName!.trim()}'
        : '';

    return AppCard(
      padding: const EdgeInsets.all(15),
      glow: brand.primary,
      onTap: onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: brand.primary.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: brand.primary.withValues(alpha: 0.55)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.verified_user_rounded, size: 12, color: brand.primary),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        'Asignada por tu entrenador$coachLabel',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: brand.primary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (routine.targetDaysPerWeek != null && routine.targetDaysPerWeek! > 0)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: brand.secondary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: brand.secondary.withValues(alpha: 0.45)),
                  ),
                  child: Text(
                    routine.targetDaysPerWeek == 1
                        ? '1 día/semana'
                        : '${routine.targetDaysPerWeek} días/semana',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: brand.secondary,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              IconBadge(Icons.fitness_center_rounded, gradient: brand.brandGradient),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      routine.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${routine.exercises.length} ${routine.exercises.length == 1 ? 'ejercicio' : 'ejercicios'}'
                      '${routine.assignedByOrgName != null && routine.assignedByOrgName!.isNotEmpty ? ' · ${routine.assignedByOrgName}' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: workoutActive ? 'Ya tienes un entreno en curso' : 'Empezar rutina asignada',
                icon: Icon(
                  Icons.play_circle_fill_rounded,
                  color: workoutActive ? AppTheme.textMuted : brand.primary,
                  size: 38,
                ),
                onPressed: onPlay,
              ),
            ],
          ),
          if (hasNote) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.border),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.format_quote_rounded, size: 15, color: brand.secondary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      routine.coachNote!.trim(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppTheme.textSecondary,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
