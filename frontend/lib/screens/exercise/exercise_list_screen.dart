import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../config/ranks.dart';
import '../../config/theme.dart';
import '../../features/anatomy3d/anatomy3d.dart';
import '../../models/exercise.dart';
import '../../providers/avatar_morphology_provider.dart';
import '../../providers/exercise_provider.dart';
import '../../repositories/api_client.dart';
import '../../repositories/exercise_repository.dart';
import '../../widgets/exercise_creator_sheet.dart';
import '../../widgets/exercise_photo.dart';
import '../../widgets/technique_sheet.dart';
import '../../widgets/ui/ui.dart';

class ExerciseListScreen extends ConsumerStatefulWidget {
  const ExerciseListScreen({super.key});
  @override
  ConsumerState<ExerciseListScreen> createState() => _ExerciseListScreenState();
}

class _ExerciseListScreenState extends ConsumerState<ExerciseListScreen> {
  String? _selectedMuscleGroup;
  String? _selectedEquipment;
  String? _selectedDifficulty;
  bool _favoritesOnly = false;
  bool _onlyCustom = false;
  String _search = '';
  bool _show3dMap = false;
  bool _mapBackView = false;
  final Set<int> _togglingFavoriteIds = {};
  final _searchCtrl = TextEditingController();

  static String _foldSpanish(String input) => input
      .toLowerCase()
      .trim()
      .replaceAll('á', 'a')
      .replaceAll('é', 'e')
      .replaceAll('í', 'i')
      .replaceAll('ó', 'o')
      .replaceAll('ú', 'u')
      .replaceAll('ü', 'u')
      .replaceAll('ñ', 'n');

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _safeRefresh() => ref
      .refresh(allExercisesProvider.future)
      .then<void>((_) {}, onError: (_) {});

  void _selectMuscle(String backendCode) {
    final next = _selectedMuscleGroup == backendCode ? null : backendCode;
    setState(() {
      _selectedMuscleGroup = next;
      if (next != null) {
        final norm = AnatomyMuscleGroups.fromBackendCode(next);
        _mapBackView = AnatomyMuscleGroups.posterior.contains(norm);
      }
    });
  }

  Future<void> _openCreateSheet() async {
    final res = await showExerciseCreatorSheet(context);
    if (!mounted) return;
    if (res is ExerciseSavedResult) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Ejercicio "${res.exercise.name}" creado')),
      );
    }
  }

  Future<void> _toggleFavorite(Exercise exercise) async {
    if (_togglingFavoriteIds.contains(exercise.id)) return;
    _togglingFavoriteIds.add(exercise.id);
    try {
      final repo = ref.read(exerciseRepositoryProvider);
      if (exercise.isFavorite) {
        await repo.removeFavorite(exercise.id);
      } else {
        await repo.addFavorite(exercise.id);
      }
      if (mounted) ref.invalidate(allExercisesProvider);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          errorSnackBar(apiErrorMessage(e)),
        );
      }
    } finally {
      _togglingFavoriteIds.remove(exercise.id);
    }
  }

  Future<void> _pickEquipmentFilter() async {
    final picked = await showObsidianSheet<String>(
      context: context,
      maxWidth: 460,
      useRootNavigator: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Equipamiento',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('Todos'),
                  selected: _selectedEquipment == null,
                  onSelected: (_) => Navigator.of(ctx).pop(''),
                ),
                for (final entry in equipmentLabels.entries)
                  ChoiceChip(
                    label: Text(entry.value),
                    selected: _selectedEquipment == entry.key,
                    onSelected: (_) => Navigator.of(ctx).pop(entry.key),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
    if (picked != null && mounted) {
      setState(() => _selectedEquipment = picked.isEmpty ? null : picked);
    }
  }

  Future<void> _pickDifficultyFilter() async {
    final picked = await showObsidianSheet<String>(
      context: context,
      maxWidth: 460,
      useRootNavigator: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Nivel de dificultad',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('Todos'),
                  selected: _selectedDifficulty == null,
                  onSelected: (_) => Navigator.of(ctx).pop(''),
                ),
                for (final entry in difficultyLabels.entries)
                  ChoiceChip(
                    label: Text(entry.value),
                    selected: _selectedDifficulty == entry.key,
                    onSelected: (_) => Navigator.of(ctx).pop(entry.key),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
    if (picked != null && mounted) {
      setState(() => _selectedDifficulty = picked.isEmpty ? null : picked);
    }
  }

  Widget _build3dMapCard(BrandTheme brand, AvatarMorphology morphology) {
    final selected = _selectedMuscleGroup;
    final legiblePrimary = ensureDarkSurfaceLegibility(
      brand.primary,
      surface: AppTheme.cardHigh,
      minContrast: 4.8,
    );
    final colors = <String, Color>{
      if (selected != null)
        AnatomyMuscleGroups.fromBackendCode(selected): brand.primary,
    };
    final intensities = <String, double>{
      if (selected != null) AnatomyMuscleGroups.fromBackendCode(selected): 0.92,
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 0, 0, 12),
      child: AppCard(
        variant: AppCardVariant.glass,
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        margin: EdgeInsets.zero,
        borderColor:
            selected != null ? brand.primary.withValues(alpha: 0.45) : null,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(Icons.threesixty_rounded, size: 16, color: brand.secondary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    selected != null
                        ? 'Filtro 3D: ${muscleName(selected)}'
                        : 'Toca un músculo en 3D para filtrar',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Pressable(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => setState(() => _mapBackView = !_mapBackView),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppTheme.surface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppTheme.border),
                    ),
                    child: Text(
                      _mapBackView ? 'Espalda' : 'Frente',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                  ),
                ),
                if (selected != null) ...[
                  const SizedBox(width: 6),
                  Pressable(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => setState(() => _selectedMuscleGroup = null),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: brand.primary.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: brand.primary.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Text(
                        'Todos',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: legiblePrimary,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            AnatomyViewer3D(
              compact: true,
              height: 260,
              initialYaw: _mapBackView ? math.pi : 0.0,
              muscleColors: colors,
              muscleIntensity: intensities,
              selectedMuscle: selected,
              accentColor: brand.primary,
              morphology: morphology,
              onMuscleTap: (m) =>
                  _selectMuscle(AnatomyMuscleGroups.toBackendCode(m)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildShimmerGrid({required bool shrinkWrap, required double hPad}) =>
      GridView.builder(
        shrinkWrap: shrinkWrap,
        physics: shrinkWrap ? const NeverScrollableScrollPhysics() : null,
        padding: EdgeInsets.fromLTRB(hPad, 4, hPad, 120),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 220,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 0.82,
        ),
        itemCount: 8,
        itemBuilder: (_, __) => const ShimmerBox(radius: 18),
      );

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final exercises = ref.watch(allExercisesProvider);
    final morphology = ref.watch(avatarMorphologyProvider);
    final viewportWidth = MediaQuery.sizeOf(context).width;
    // Full-width scrollable area with centered maxWidth=1200 padding -> zero dead desktop scroll gutters!
    final double contentHPad = math.max(
      16.0,
      (viewportWidth - ResponsiveContainer.dashboardMaxWidth) / 2 + 16.0,
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Ejercicios',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: TextButton.icon(
              key: const Key('exercise_list_new_btn'),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              ),
              onPressed: _openCreateSheet,
              icon: const Icon(Icons.add_rounded, size: 17),
              label: const Text('Nuevo'),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Pressable(
              borderRadius: BorderRadius.circular(14),
              onTap: () => setState(() => _show3dMap = !_show3dMap),
              child: AnimatedContainer(
                duration: disableAnimations
                    ? Duration.zero
                    : const Duration(milliseconds: 200),
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                decoration: BoxDecoration(
                  color: _show3dMap ? brand.primary : AppTheme.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: _show3dMap ? brand.primary : AppTheme.border,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.view_in_ar_rounded,
                      size: 16,
                      color:
                          _show3dMap ? brand.onPrimary : AppTheme.textSecondary,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Mapa 3D',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color:
                            _show3dMap ? brand.onPrimary : AppTheme.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          ResponsiveContainer.dashboard(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: TextField(
                    controller: _searchCtrl,
                    decoration: InputDecoration(
                      hintText: 'Buscar ejercicio, músculo, equipo o tipo...',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: _search.isNotEmpty
                          ? IconButton(
                              tooltip: 'Limpiar búsqueda',
                              icon: const Icon(Icons.close_rounded),
                              onPressed: () {
                                _searchCtrl.clear();
                                setState(() => _search = '');
                              },
                            )
                          : null,
                    ),
                    onChanged: (v) => setState(() => _search = v.trim()),
                  ),
                ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
                  child: Row(
                    children: [
                      _filterChip('Todos', null),
                      for (final m in muscleNames.keys)
                        _filterChip(muscleName(m), m),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Expanded(
            child: exercises.when(
              loading: () => _show3dMap
                  ? ListView(
                      padding: EdgeInsets.zero,
                      children: [
                        Padding(
                          padding: EdgeInsets.symmetric(horizontal: contentHPad),
                          child: _build3dMapCard(brand, morphology),
                        ),
                        _buildShimmerGrid(shrinkWrap: true, hPad: contentHPad),
                      ],
                    )
                  : _buildShimmerGrid(shrinkWrap: false, hPad: contentHPad),
              error: (e, _) => ErrorState(
                apiErrorMessage(e),
                onRetry: () => ref.invalidate(allExercisesProvider),
              ),
              data: (all) {
                final tokens = _foldSpanish(_search)
                    .split(RegExp(r'[\s/]+'))
                    .where((t) => t.isNotEmpty)
                    .toList();
                final list = all.where((e) {
                  if (e.archived) return false;
                  if (_selectedMuscleGroup != null &&
                      e.muscleGroup != _selectedMuscleGroup) {
                    return false;
                  }
                  if (_favoritesOnly && !e.isFavorite) return false;
                  if (_onlyCustom && !e.isCustom) return false;
                  if (_selectedEquipment != null &&
                      e.equipment?.toUpperCase() != _selectedEquipment) {
                    return false;
                  }
                  if (_selectedDifficulty != null &&
                      e.difficulty?.toUpperCase() != _selectedDifficulty) {
                    return false;
                  }
                  if (tokens.isEmpty) return true;
                  final haystack = _foldSpanish(
                    '${e.name} ${muscleName(e.muscleGroup)} ${e.muscleGroup} '
                    '${AnatomyMuscleGroups.label(e.muscleGroup)} '
                    '${categoryName(e.category.trim().toUpperCase())} ${e.category} '
                    '${equipmentLabel(e.equipment)} ${e.equipment ?? ''} '
                    '${difficultyLabel(e.difficulty)} ${e.difficulty ?? ''}',
                  );
                  return tokens.every(haystack.contains);
                }).toList();

                list.sort((a, b) {
                  if (a.isFavorite != b.isFavorite) {
                    return a.isFavorite ? -1 : 1;
                  }
                  return 0;
                });

                return RefreshIndicator(
                  color: brand.primary,
                  backgroundColor: AppTheme.card,
                  onRefresh: _safeRefresh,
                  child: CustomScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      SliverToBoxAdapter(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          padding:
                              EdgeInsets.fromLTRB(contentHPad, 2, contentHPad, 8),
                          child: Row(
                            children: [
                              FilterChip(
                                key: const Key('exercise_list_filter_fav'),
                                label: const Text('★ Favoritos'),
                                selected: _favoritesOnly,
                                onSelected: (v) {
                                  AppTheme.tap();
                                  setState(() => _favoritesOnly = v);
                                },
                              ),
                              const SizedBox(width: 8),
                              FilterChip(
                                key: const Key('exercise_list_filter_custom'),
                                label: const Text('Propios'),
                                selected: _onlyCustom,
                                onSelected: (v) {
                                  AppTheme.tap();
                                  setState(() => _onlyCustom = v);
                                },
                              ),
                              const SizedBox(width: 8),
                              ActionChip(
                                key: const Key('exercise_list_filter_eq'),
                                label: Text(
                                  _selectedEquipment == null
                                      ? 'Equipo ▾'
                                      : '${equipmentLabel(_selectedEquipment)} ▾',
                                ),
                                backgroundColor: _selectedEquipment != null
                                    ? brand.primary.withValues(alpha: 0.18)
                                    : null,
                                onPressed: _pickEquipmentFilter,
                              ),
                              const SizedBox(width: 8),
                              ActionChip(
                                key: const Key('exercise_list_filter_diff'),
                                label: Text(
                                  _selectedDifficulty == null
                                      ? 'Nivel ▾'
                                      : '${difficultyLabel(_selectedDifficulty)} ▾',
                                ),
                                backgroundColor: _selectedDifficulty != null
                                    ? brand.secondary.withValues(alpha: 0.18)
                                    : null,
                                onPressed: _pickDifficultyFilter,
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (_show3dMap)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding:
                                EdgeInsets.symmetric(horizontal: contentHPad),
                            child: _build3dMapCard(brand, morphology),
                          ),
                        ),
                      if (list.isEmpty)
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: EmptyState(
                            icon: Icons.search_off_rounded,
                            title: 'Sin resultados',
                            message:
                                'Prueba otro nombre, músculo, equipo o crea tu propio ejercicio.',
                            actionLabel: '+ Nuevo ejercicio',
                            onAction: _openCreateSheet,
                          ),
                        )
                      else
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(
                            contentHPad,
                            4,
                            contentHPad,
                            120,
                          ),
                          sliver: SliverGrid(
                            gridDelegate:
                                const SliverGridDelegateWithMaxCrossAxisExtent(
                              maxCrossAxisExtent: 220,
                              mainAxisSpacing: 12,
                              crossAxisSpacing: 12,
                              childAspectRatio: 0.82,
                            ),
                            delegate: SliverChildBuilderDelegate(
                              (_, i) => _ExerciseTile(
                                exercise: list[i],
                                onToggleFavorite: () =>
                                    _toggleFavorite(list[i]),
                              ),
                              childCount: list.length,
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _filterChip(String label, String? value) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          selected: _selectedMuscleGroup == value,
          onSelected: (_) {
            AppTheme.tap();
            setState(() {
              _selectedMuscleGroup = value;
              if (value != null) {
                final norm = AnatomyMuscleGroups.fromBackendCode(value);
                _mapBackView = AnatomyMuscleGroups.posterior.contains(norm);
              }
            });
          },
        ),
      );
}

class _ExerciseTile extends StatelessWidget {
  final Exercise exercise;
  final VoidCallback onToggleFavorite;

  const _ExerciseTile({
    required this.exercise,
    required this.onToggleFavorite,
  });

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    return Pressable(
      borderRadius: BorderRadius.circular(18),
      onTap: () => showTechniqueSheet(
        context,
        exerciseId: exercise.id,
        name: exercise.name,
        muscleGroup: exercise.muscleGroup,
        category: exercise.category,
        description: exercise.description,
        exercise: exercise,
      ),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppTheme.border),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            ExercisePhoto(exercise.name, radius: 18),
            Positioned(
              top: 8,
              left: 8,
              child: Material(
                color: AppTheme.background.withValues(alpha: 0.72),
                shape: const CircleBorder(),
                child: InkWell(
                  key: Key('exercise_tile_fav_${exercise.id}'),
                  customBorder: const CircleBorder(),
                  onTap: onToggleFavorite,
                  child: Tooltip(
                    message: exercise.isFavorite
                        ? 'Quitar de favoritos'
                        : 'Marcar como favorito',
                    child: SizedBox(
                      width: 30,
                      height: 30,
                      child: Icon(
                        exercise.isFavorite
                            ? Icons.star_rounded
                            : Icons.star_border_rounded,
                        size: 16,
                        color: exercise.isFavorite
                            ? AppTheme.warning
                            : Colors.white.withValues(alpha: 0.85),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 10,
              right: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: AppTheme.background.withValues(alpha: 0.76),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: brand.secondary.withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.view_in_ar_rounded,
                      size: 11,
                      color: brand.secondary,
                    ),
                    const SizedBox(width: 3),
                    const Text(
                      '3D',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.textPrimary,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Positioned(
              left: 12,
              right: 12,
              bottom: 12,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    exercise.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      height: 1.2,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    [
                      muscleName(exercise.muscleGroup).toUpperCase(),
                      if (exercise.isCustom) 'PROPIO',
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.label.copyWith(
                      color: brand.secondary,
                      fontSize: 10,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
