import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/theme.dart';
import '../../models/routine.dart';
import '../../providers/routine_provider.dart';
import '../../providers/workout_provider.dart';
import '../../repositories/api_client.dart';
import '../../repositories/routine_repository.dart';
import '../../widgets/ui/ui.dart';
import '../coach/coach_screen.dart' show showCoachRoutineSheet;

class RoutinesScreen extends ConsumerStatefulWidget {
  const RoutinesScreen({super.key});
  @override
  ConsumerState<RoutinesScreen> createState() => _RoutinesScreenState();
}

class _RoutinesScreenState extends ConsumerState<RoutinesScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;
  final TextEditingController _mySearchCtrl = TextEditingController();
  final TextEditingController _publicSearchCtrl = TextEditingController();
  String _myQuery = '';
  String? _publicQuery;
  bool _hasPublicSearchText = false;
  Timer? _publicDebounce;

  // Extra pages loaded for public routines beyond page 0
  final List<Routine> _extraPublicPages = [];
  int _publicLoadedPage = 0;
  bool _publicLoadingMore = false;
  bool? _publicHasMoreOverride;
  int _publicSearchGen = 0;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _mySearchCtrl.dispose();
    _publicSearchCtrl.dispose();
    _publicDebounce?.cancel();
    super.dispose();
  }

  static String _norm(String raw) => raw
      .toLowerCase()
      .trim()
      .replaceAll('á', 'a')
      .replaceAll('é', 'e')
      .replaceAll('í', 'i')
      .replaceAll('ó', 'o')
      .replaceAll('ú', 'u')
      .replaceAll('ü', 'u')
      .replaceAll('ñ', 'n');

  void _startRoutine(Routine r) {
    AppTheme.impact();
    ref.read(activeWorkoutProvider.notifier).start(routine: r, routineId: r.id);
    context.go('/workout');
  }

  void _onPublicSearchChanged(String raw) {
    final nonEmpty = raw.isNotEmpty;
    if (nonEmpty != _hasPublicSearchText) {
      setState(() => _hasPublicSearchText = nonEmpty);
    }
    _publicDebounce?.cancel();
    _publicDebounce = Timer(const Duration(milliseconds: 280), () {
      if (!mounted) return;
      final trimmed = raw.trim();
      final next = trimmed.isEmpty ? null : trimmed;
      if (next == _publicQuery) return;
      setState(() {
        _publicSearchGen++;
        _publicQuery = next;
        _extraPublicPages.clear();
        _publicLoadedPage = 0;
        _publicLoadingMore = false;
        _publicHasMoreOverride = null;
      });
    });
  }

  Future<void> _safeRefreshMyRoutines() => ref
      .refresh(myRoutinesProvider.future)
      .then<void>((_) {}, onError: (_) {});

  Future<void> _safeRefreshPublicRoutines() {
    setState(() {
      _publicSearchGen++;
      _extraPublicPages.clear();
      _publicLoadedPage = 0;
      _publicLoadingMore = false;
      _publicHasMoreOverride = null;
    });
    return ref
        .refresh(publicRoutinesProvider(_publicQuery).future)
        .then<void>((_) {}, onError: (_) {});
  }

  Future<void> _loadMorePublicRoutines() async {
    if (_publicLoadingMore) return;
    final reqQuery = _publicQuery;
    final reqGen = _publicSearchGen;
    setState(() => _publicLoadingMore = true);
    try {
      final nextPage = _publicLoadedPage + 1;
      final res = await ref.read(routineRepositoryProvider).getPublicRoutines(
            search: reqQuery,
            page: nextPage,
          );
      if (!mounted || reqGen != _publicSearchGen || reqQuery != _publicQuery) {
        return;
      }
      setState(() {
        final existing = {for (final r in _extraPublicPages) r.id};
        for (final r in res.content) {
          if (existing.add(r.id)) _extraPublicPages.add(r);
        }
        _publicLoadedPage = res.page;
        _publicHasMoreOverride = !res.last;
      });
    } catch (e) {
      if (mounted && reqGen == _publicSearchGen && reqQuery == _publicQuery) {
        ScaffoldMessenger.of(context)
            .showSnackBar(errorSnackBar(apiErrorMessage(e)));
      }
    } finally {
      if (mounted && reqGen == _publicSearchGen) {
        setState(() => _publicLoadingMore = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final isMobileShell = width < 960;
    final twoColGrid = width >= 840;
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Rutinas',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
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
              label: const Text(
                'Crear con IA',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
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
        children: [
          _myRoutines(isMobileShell, twoColGrid),
          _publicRoutines(isMobileShell, twoColGrid),
        ],
      ),
    );
  }

  Widget _mesocycleBanner(BrandTheme brand) => ResponsiveContainer(
        maxWidth: 1040,
        child: AppCard(
          variant: AppCardVariant.hero,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          onTap: () => context.push('/programs'),
          child: Row(
            children: [
              IconBadge(
                Icons.calendar_month_rounded,
                size: 40,
                gradient: brand.brandGradient,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Planificador de Mesociclos IA',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Bloques periodizados de 4–12 semanas con progresión automática',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: brand.secondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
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

  Widget _buildMyRoutineCard(
    Routine r,
    BrandTheme brand,
    bool active, {
    EdgeInsetsGeometry margin = const EdgeInsets.only(bottom: 14),
  }) {
    if (r.isCoachAssigned) {
      return _CoachAssignedRoutineCard(
        routine: r,
        brand: brand,
        workoutActive: active,
        margin: margin,
        onOpen: () => context.push('/routines/${r.id}'),
        onPlay: active ? null : () => _startRoutine(r),
      );
    }
    return AppCard(
      margin: margin,
      padding: const EdgeInsets.all(14),
      onTap: () => context.push('/routines/${r.id}'),
      child: Row(
        children: [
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
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${r.exercises.length} ${r.exercises.length == 1 ? 'ejercicio' : 'ejercicios'}'
                  '${r.isPublic ? ' · Pública' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppTheme.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip:
                active ? 'Ya tienes un entreno en curso' : 'Empezar rutina',
            icon: Icon(
              Icons.play_circle_fill_rounded,
              color: active ? AppTheme.textMuted : brand.primary,
              size: 32,
            ),
            onPressed: active ? null : () => _startRoutine(r),
          ),
        ],
      ),
    );
  }

  Widget _myRoutines(bool isMobileShell, bool twoColGrid) {
    final routines = ref.watch(myRoutinesProvider);
    final active = ref.watch(activeWorkoutProvider).valueOrNull != null;
    final brand = BrandTheme.of(context);
    final bottomPad = isMobileShell ? 220.0 : 148.0;

    return routines.when(
      loading: () => const ResponsiveContainer(
        maxWidth: 1040,
        child: ListCardsSkeleton(count: 5, height: 84),
      ),
      error: (e, _) => ErrorState(
        apiErrorMessage(e),
        onRetry: () => ref.invalidate(myRoutinesProvider),
      ),
      data: (list) {
        if (list.isEmpty) {
          return RefreshIndicator(
            color: brand.primary,
            backgroundColor: AppTheme.card,
            onRefresh: _safeRefreshMyRoutines,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(16, 12, 16, bottomPad),
              children: [
                _mesocycleBanner(brand),
                const SizedBox(height: 12),
                EmptyState(
                  icon: Icons.list_alt_rounded,
                  title: 'No tienes rutinas',
                  message:
                      'Crea una rutina propia o pídele a tu Coach IA que diseñe una para ti.',
                  actionLabel: 'Crear rutina',
                  onAction: () => context.push('/routines/create'),
                ),
              ],
            ),
          );
        }

        final q = _norm(_myQuery);
        final filtered = q.isEmpty
            ? list
            : list.where((r) {
                if (_norm(r.name).contains(q)) return true;
                if (r.description != null && _norm(r.description!).contains(q)) {
                  return true;
                }
                return r.exercises.any((e) => _norm(e.exerciseName).contains(q));
              }).toList();

        final assigned = filtered.where((r) => r.isCoachAssigned).toList();
        final own = filtered.where((r) => !r.isCoachAssigned).toList();
        final ordered = [...assigned, ...own];

        return RefreshIndicator(
          color: brand.primary,
          backgroundColor: AppTheme.card,
          onRefresh: _safeRefreshMyRoutines,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(16, 12, 16, bottomPad),
            children: [
              _mesocycleBanner(brand),
              if (list.length >= 3 || _myQuery.isNotEmpty)
                ResponsiveContainer(
                  maxWidth: 1040,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: TextField(
                      key: const Key('my_routines_search'),
                      controller: _mySearchCtrl,
                      decoration: InputDecoration(
                        hintText: 'Filtrar mis rutinas...',
                        prefixIcon: const Icon(Icons.search_rounded),
                        isDense: true,
                        suffixIcon: _myQuery.isNotEmpty
                            ? IconButton(
                                tooltip: 'Limpiar búsqueda',
                                icon: const Icon(Icons.close_rounded),
                                onPressed: () {
                                  _mySearchCtrl.clear();
                                  setState(() => _myQuery = '');
                                },
                              )
                            : null,
                      ),
                      onChanged: (v) => setState(() => _myQuery = v),
                    ),
                  ),
                ),
              if (ordered.isEmpty)
                const ResponsiveContainer(
                  maxWidth: 1040,
                  child: EmptyState(
                    icon: Icons.search_off_rounded,
                    title: 'Sin coincidencias',
                    message: 'Ninguna de tus rutinas coincide con esa búsqueda.',
                  ),
                )
              else if (twoColGrid)
                ResponsiveContainer(
                  maxWidth: 1040,
                  child: LayoutBuilder(
                    builder: (ctx, c) {
                      final cardW = math.max(320.0, (c.maxWidth - 14) / 2);
                      return Wrap(
                        spacing: 14,
                        runSpacing: 14,
                        children: [
                          for (final r in ordered)
                            SizedBox(
                              width: cardW,
                              child: _buildMyRoutineCard(
                                r,
                                brand,
                                active,
                                margin: EdgeInsets.zero,
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                )
              else
                ResponsiveContainer(
                  maxWidth: 1040,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final r in ordered)
                        _buildMyRoutineCard(r, brand, active),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildPublicRoutineCard(
    Routine r, {
    EdgeInsetsGeometry margin = const EdgeInsets.only(bottom: 14),
  }) =>
      AppCard(
        margin: margin,
        padding: const EdgeInsets.all(14),
        onTap: () => context.push('/routines/${r.id}'),
        child: Row(
          children: [
            const IconBadge(
              Icons.public_rounded,
              gradient: AppTheme.successGradient,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    r.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'por @${r.creatorUsername} · ${r.exercises.length} ejercicios · '
                    '${r.timesImported} ${r.timesImported == 1 ? 'importación' : 'importaciones'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppTheme.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              color: AppTheme.textSecondary,
            ),
          ],
        ),
      );

  Widget _publicRoutines(bool isMobileShell, bool twoColGrid) {
    final routines = ref.watch(publicRoutinesProvider(_publicQuery));
    final brand = BrandTheme.of(context);
    final bottomPad = isMobileShell ? 220.0 : 148.0;

    return Column(
      children: [
        ResponsiveContainer(
          maxWidth: 1040,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: TextField(
              key: const Key('public_routines_search'),
              controller: _publicSearchCtrl,
              decoration: InputDecoration(
                hintText: 'Buscar rutinas públicas...',
                prefixIcon: const Icon(Icons.search_rounded),
                isDense: true,
                suffixIcon: _hasPublicSearchText
                    ? IconButton(
                        tooltip: 'Limpiar búsqueda',
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () {
                          _publicSearchCtrl.clear();
                          _publicDebounce?.cancel();
                          setState(() {
                            _publicSearchGen++;
                            _hasPublicSearchText = false;
                            _publicQuery = null;
                            _extraPublicPages.clear();
                            _publicLoadedPage = 0;
                            _publicLoadingMore = false;
                            _publicHasMoreOverride = null;
                          });
                        },
                      )
                    : null,
              ),
              onChanged: _onPublicSearchChanged,
            ),
          ),
        ),
        Expanded(
          child: routines.when(
            loading: () => const ResponsiveContainer(
              maxWidth: 1040,
              child: ListCardsSkeleton(count: 5, height: 84),
            ),
            error: (e, _) => ErrorState(
              apiErrorMessage(e),
              onRetry: () =>
                  ref.invalidate(publicRoutinesProvider(_publicQuery)),
            ),
            data: (result) {
              final seen = <int>{};
              final combined = <Routine>[
                for (final r in result.content)
                  if (seen.add(r.id)) r,
                for (final r in _extraPublicPages)
                  if (seen.add(r.id)) r,
              ];
              final hasMore = _publicHasMoreOverride ?? !result.last;

              if (combined.isEmpty) {
                return RefreshIndicator(
                  color: brand.primary,
                  backgroundColor: AppTheme.card,
                  onRefresh: _safeRefreshPublicRoutines,
                  child: const CustomScrollView(
                    physics: AlwaysScrollableScrollPhysics(),
                    slivers: [
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: EmptyState(
                          icon: Icons.public_rounded,
                          title: 'No hay rutinas públicas',
                          message:
                              'Cuando alguien comparta una rutina pública aparecerá aquí.',
                        ),
                      ),
                    ],
                  ),
                );
              }
              return RefreshIndicator(
                color: brand.primary,
                backgroundColor: AppTheme.card,
                onRefresh: _safeRefreshPublicRoutines,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(16, 8, 16, bottomPad),
                  children: [
                    ResponsiveContainer(
                      maxWidth: 1040,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (twoColGrid)
                            LayoutBuilder(
                              builder: (ctx, c) {
                                final cardW =
                                    math.max(320.0, (c.maxWidth - 14) / 2);
                                return Wrap(
                                  spacing: 14,
                                  runSpacing: 14,
                                  children: [
                                    for (final r in combined)
                                      SizedBox(
                                        width: cardW,
                                        child: _buildPublicRoutineCard(
                                          r,
                                          margin: EdgeInsets.zero,
                                        ),
                                      ),
                                  ],
                                );
                              },
                            )
                          else
                            for (final r in combined)
                              _buildPublicRoutineCard(r),
                          if (_publicLoadingMore)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              child: Center(
                                child: AppSpinner(
                                  size: 20,
                                  strokeWidth: 2.2,
                                  color: brand.primary,
                                ),
                              ),
                            )
                          else if (hasMore)
                            Padding(
                              padding: const EdgeInsets.only(top: 10),
                              child: Center(
                                child: OutlinedButton.icon(
                                  key: const Key('public_routines_load_more'),
                                  onPressed: _loadMorePublicRoutines,
                                  icon: const Icon(
                                    Icons.expand_more_rounded,
                                    size: 20,
                                  ),
                                  label: const Text('Cargar más'),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _CoachAssignedRoutineCard extends StatelessWidget {
  final Routine routine;
  final BrandTheme brand;
  final bool workoutActive;
  final EdgeInsetsGeometry margin;
  final VoidCallback onOpen;
  final VoidCallback? onPlay;

  const _CoachAssignedRoutineCard({
    required this.routine,
    required this.brand,
    required this.workoutActive,
    this.margin = const EdgeInsets.only(bottom: 14),
    required this.onOpen,
    required this.onPlay,
  });

  @override
  Widget build(BuildContext context) {
    final hasNote =
        routine.coachNote != null && routine.coachNote!.trim().isNotEmpty;
    final coachLabel = routine.assignedByName != null &&
            routine.assignedByName!.trim().isNotEmpty
        ? ' · ${routine.assignedByName!.trim()}'
        : '';

    return AppCard(
      margin: margin,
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
                  border:
                      Border.all(color: brand.primary.withValues(alpha: 0.55)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.verified_user_rounded,
                      size: 12,
                      color: brand.primary,
                    ),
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
              if (routine.targetDaysPerWeek != null &&
                  routine.targetDaysPerWeek! > 0)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: brand.secondary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: brand.secondary.withValues(alpha: 0.45),
                    ),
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
              IconBadge(
                Icons.fitness_center_rounded,
                gradient: brand.brandGradient,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      routine.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${routine.exercises.length} ${routine.exercises.length == 1 ? 'ejercicio' : 'ejercicios'}'
                      '${routine.assignedByOrgName != null && routine.assignedByOrgName!.isNotEmpty ? ' · ${routine.assignedByOrgName}' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppTheme.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: workoutActive
                    ? 'Ya tienes un entreno en curso'
                    : 'Empezar rutina asignada',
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
                  Icon(
                    Icons.format_quote_rounded,
                    size: 15,
                    color: brand.secondary,
                  ),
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
