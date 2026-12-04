import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../config/ranks.dart';
import '../../config/theme.dart';
import '../../features/anatomy3d/anatomy3d.dart';
import '../../models/exercise.dart';
import '../../providers/exercise_provider.dart';
import '../../repositories/api_client.dart';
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
  String _search = '';
  bool _show3dMap = false;
  bool _mapBackView = false;
  final _searchCtrl = TextEditingController();

  static String _foldSpanish(String input) => input
      .toLowerCase()
      .replaceAll('á', 'a')
      .replaceAll('é', 'e')
      .replaceAll('í', 'i')
      .replaceAll('ó', 'o')
      .replaceAll('ú', 'u')
      .replaceAll('ü', 'u');

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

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

  Widget _build3dMapCard(BrandTheme brand) {
    final selected = _selectedMuscleGroup;
    final legiblePrimary = ensureDarkSurfaceLegibility(
      brand.primary,
      surface: AppTheme.cardHigh,
      minContrast: 4.8,
    );
    final colors = <String, Color>{
      if (selected != null) AnatomyMuscleGroups.fromBackendCode(selected): brand.primary,
    };
    final intensities = <String, double>{
      if (selected != null) AnatomyMuscleGroups.fromBackendCode(selected): 0.92,
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: AppCard(
        variant: AppCardVariant.glass,
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        margin: EdgeInsets.zero,
        borderColor: selected != null ? brand.primary.withValues(alpha: 0.45) : null,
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
                  onTap: () {
                    AppTheme.tap();
                    setState(() => _mapBackView = !_mapBackView);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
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
                    onTap: () {
                      AppTheme.tap();
                      setState(() => _selectedMuscleGroup = null);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: brand.primary.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: brand.primary.withValues(alpha: 0.45)),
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
              onMuscleTap: (m) => _selectMuscle(AnatomyMuscleGroups.toBackendCode(m)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildShimmerGrid({required bool shrinkWrap}) => GridView.builder(
        shrinkWrap: shrinkWrap,
        physics: shrinkWrap ? const NeverScrollableScrollPhysics() : null,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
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

    return Scaffold(
      appBar: AppBar(
        title: const Text('Ejercicios', maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Pressable(
              onTap: () {
                AppTheme.tap();
                setState(() => _show3dMap = !_show3dMap);
              },
              child: AnimatedContainer(
                duration: disableAnimations ? Duration.zero : const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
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
                      color: _show3dMap ? brand.onPrimary : AppTheme.textSecondary,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Mapa 3D',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: _show3dMap ? brand.onPrimary : AppTheme.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
      body: ResponsiveContainer.dashboard(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
              child: TextField(
                controller: _searchCtrl,
                decoration: InputDecoration(
                  hintText: 'Buscar ejercicio, músculo o tipo...',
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
            SizedBox(
              height: 52,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                children: [
                  _filterChip('Todos', null),
                  for (final m in muscleNames.keys) _filterChip(muscleName(m), m),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: exercises.when(
                loading: () => _show3dMap
                    ? ListView(
                        padding: EdgeInsets.zero,
                        children: [
                          _build3dMapCard(brand),
                          _buildShimmerGrid(shrinkWrap: true),
                        ],
                      )
                    : _buildShimmerGrid(shrinkWrap: false),
                error: (e, _) => ErrorState(
                  apiErrorMessage(e),
                  onRetry: () => ref.invalidate(allExercisesProvider),
                ),
                data: (all) {
                  final q = _foldSpanish(_search);
                  final list = all.where((e) {
                    if (_selectedMuscleGroup != null && e.muscleGroup != _selectedMuscleGroup) {
                      return false;
                    }
                    if (q.isEmpty) return true;
                    return _foldSpanish(e.name).contains(q) ||
                        _foldSpanish(muscleName(e.muscleGroup)).contains(q) ||
                        _foldSpanish(categoryName(e.category.trim().toUpperCase())).contains(q);
                  }).toList();

                  return RefreshIndicator(
                    color: brand.primary,
                    backgroundColor: AppTheme.card,
                    onRefresh: () => ref.refresh(allExercisesProvider.future),
                    child: CustomScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      slivers: [
                        if (_show3dMap) SliverToBoxAdapter(child: _build3dMapCard(brand)),
                        if (list.isEmpty)
                          const SliverFillRemaining(
                            hasScrollBody: false,
                            child: EmptyState(
                              icon: Icons.search_off_rounded,
                              title: 'Sin resultados',
                              message: 'Prueba otro nombre, músculo o categoría (Compuesto / Aislamiento).',
                            ),
                          )
                        else
                          SliverPadding(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
                            sliver: SliverGrid(
                              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: 220,
                                mainAxisSpacing: 12,
                                crossAxisSpacing: 12,
                                childAspectRatio: 0.82,
                              ),
                              delegate: SliverChildBuilderDelegate(
                                (_, i) => _ExerciseTile(exercise: list[i]),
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
  const _ExerciseTile({required this.exercise});

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    return Pressable(
      onTap: () => showTechniqueSheet(
        context,
        exerciseId: exercise.id,
        name: exercise.name,
        muscleGroup: exercise.muscleGroup,
        category: exercise.category,
        description: exercise.description,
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
              top: 10,
              right: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: AppTheme.background.withValues(alpha: 0.76),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: brand.secondary.withValues(alpha: 0.45)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.view_in_ar_rounded, size: 11, color: brand.secondary),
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
                    style: const TextStyle(fontWeight: FontWeight.w700, height: 1.2),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    muscleName(exercise.muscleGroup).toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.label.copyWith(color: brand.secondary, fontSize: 10),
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
