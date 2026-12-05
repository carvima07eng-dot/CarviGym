import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../config/ranks.dart';
import '../config/theme.dart';
import '../features/anatomy3d/anatomy3d.dart';
import '../models/exercise.dart';
import '../providers/avatar_morphology_provider.dart';
import '../providers/exercise_provider.dart';
import 'exercise_creator_sheet.dart';
import 'exercise_photo.dart';
import 'technique_sheet.dart';
import 'ui/ui.dart';

Future<Exercise?> showExercisePicker(
  BuildContext context, {
  Set<int> exclude = const {},
}) {
  final width = MediaQuery.sizeOf(context).width;
  return showModalBottomSheet<Exercise>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    constraints: BoxConstraints(
      maxWidth: width >= 960 ? 720 : double.infinity,
    ),
    builder: (_) => _ExercisePicker(exclude: exclude),
  );
}

class _ExercisePicker extends ConsumerStatefulWidget {
  final Set<int> exclude;
  const _ExercisePicker({required this.exclude});

  @override
  ConsumerState<_ExercisePicker> createState() => _ExercisePickerState();
}

class _ExercisePickerState extends ConsumerState<_ExercisePicker> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';
  String? _muscle;
  String? _equipment;
  String? _difficulty;
  bool _favoritesOnly = false;
  bool _onlyCustom = false;
  bool _show3dMap = false;
  bool _mapBackView = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  static String _norm(String raw) {
    final lower = raw.toLowerCase().trim();
    const map = {
      'á': 'a',
      'é': 'e',
      'í': 'i',
      'ó': 'o',
      'ú': 'u',
      'ü': 'u',
      'ñ': 'n',
    };
    final out = StringBuffer();
    for (var i = 0; i < lower.length; i++) {
      out.write(map[lower[i]] ?? lower[i]);
    }
    return out.toString();
  }

  void _clearQuery() {
    _searchCtrl.clear();
    setState(() => _query = '');
  }

  void _selectMuscle(String? value) {
    setState(() {
      _muscle = value;
      if (value != null) {
        final norm = AnatomyMuscleGroups.fromBackendCode(value);
        _mapBackView = AnatomyMuscleGroups.posterior.contains(norm);
      }
    });
  }

  Future<void> _openCreateCustom() async {
    final res = await showExerciseCreatorSheet(context);
    if (!mounted) return;
    if (res is ExerciseSavedResult) {
      Navigator.of(context).pop(res.exercise);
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
              'Filtrar por equipamiento',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('Todos'),
                  selected: _equipment == null,
                  onSelected: (_) => Navigator.of(ctx).pop(''),
                ),
                for (final entry in equipmentLabels.entries)
                  ChoiceChip(
                    label: Text(entry.value),
                    selected: _equipment == entry.key,
                    onSelected: (_) => Navigator.of(ctx).pop(entry.key),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
    if (picked != null && mounted) {
      setState(() => _equipment = picked.isEmpty ? null : picked);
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
              'Filtrar por nivel',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('Todos'),
                  selected: _difficulty == null,
                  onSelected: (_) => Navigator.of(ctx).pop(''),
                ),
                for (final entry in difficultyLabels.entries)
                  ChoiceChip(
                    label: Text(entry.value),
                    selected: _difficulty == entry.key,
                    onSelected: (_) => Navigator.of(ctx).pop(entry.key),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
    if (picked != null && mounted) {
      setState(() => _difficulty = picked.isEmpty ? null : picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final all = ref.watch(allExercisesProvider);
    final morphology = ref.watch(avatarMorphologyProvider);
    final normQuery = _norm(_query);

    final tokens = normQuery
        .split(RegExp(r'[\s/]+'))
        .where((t) => t.isNotEmpty)
        .toList();

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      minChildSize: 0.5,
      builder: (context, scroll) {
        final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Column(
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Añadir ejercicio',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Pressable(
                        key: const Key('exercise_picker_create_btn'),
                        onTap: _openCreateCustom,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: brand.primary.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: brand.primary.withValues(alpha: 0.38),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.add_rounded,
                                size: 15,
                                color: brand.primary,
                              ),
                              const SizedBox(width: 2),
                              Text(
                                'Nuevo',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: brand.primary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      FilterChip(
                        key: const Key('exercise_picker_3d_toggle'),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        avatar: Icon(
                          Icons.accessibility_new_rounded,
                          size: 15,
                          color: _show3dMap
                              ? brand.onPrimary
                              : AppTheme.textSecondary,
                        ),
                        label: Text(
                          'Mapa 3D',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: _show3dMap
                                ? brand.onPrimary
                                : AppTheme.textPrimary,
                          ),
                        ),
                        selected: _show3dMap,
                        selectedColor: brand.primary,
                        onSelected: (v) {
                          AppTheme.tap();
                          setState(() => _show3dMap = v);
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _searchCtrl,
                    autofocus: false,
                    decoration: InputDecoration(
                      hintText: 'Buscar por ejercicio, músculo, equipo o tipo...',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: _query.isNotEmpty
                          ? IconButton(
                              tooltip: 'Limpiar búsqueda',
                              icon: const Icon(Icons.close_rounded),
                              onPressed: _clearQuery,
                            )
                          : null,
                    ),
                    onChanged: (v) => setState(() => _query = v.trim()),
                  ),
                ],
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 3),
              child: Row(
                children: [
                  _chip('Todos', null),
                  for (final m in muscleNames.keys) _chip(muscleName(m), m),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Expanded(
              child: CustomScrollView(
                controller: scroll,
                slivers: [
                  SliverToBoxAdapter(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                      child: Row(
                        children: [
                          FilterChip(
                            key: const Key('picker_filter_favorites'),
                            visualDensity: VisualDensity.compact,
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                            label: const Text('★ Favoritos'),
                            selected: _favoritesOnly,
                            onSelected: (v) {
                              AppTheme.tap();
                              setState(() => _favoritesOnly = v);
                            },
                          ),
                          const SizedBox(width: 6),
                          FilterChip(
                            key: const Key('picker_filter_custom'),
                            visualDensity: VisualDensity.compact,
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                            label: const Text('Propios'),
                            selected: _onlyCustom,
                            onSelected: (v) {
                              AppTheme.tap();
                              setState(() => _onlyCustom = v);
                            },
                          ),
                          const SizedBox(width: 6),
                          ActionChip(
                            key: const Key('picker_filter_equipment'),
                            visualDensity: VisualDensity.compact,
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                            label: Text(
                              _equipment == null
                                  ? 'Equipo ▾'
                                  : '${equipmentLabel(_equipment)} ▾',
                            ),
                            backgroundColor: _equipment != null
                                ? brand.primary.withValues(alpha: 0.18)
                                : null,
                            onPressed: _pickEquipmentFilter,
                          ),
                          const SizedBox(width: 6),
                          ActionChip(
                            key: const Key('picker_filter_difficulty'),
                            visualDensity: VisualDensity.compact,
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                            label: Text(
                              _difficulty == null
                                  ? 'Nivel ▾'
                                  : '${difficultyLabel(_difficulty)} ▾',
                            ),
                            backgroundColor: _difficulty != null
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
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
                          decoration: BoxDecoration(
                            color: AppTheme.surface,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: brand.primary.withValues(alpha: 0.35),
                            ),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AnatomyViewer3D(
                                compact: true,
                                height: 176,
                                initialYaw: _mapBackView ? math.pi : 0.0,
                                accentColor: brand.primary,
                                morphology: morphology,
                                selectedMuscle: _muscle == null
                                    ? null
                                    : AnatomyMuscleGroups.fromBackendCode(
                                        _muscle!,
                                      ),
                                muscleColors: _muscle == null
                                    ? const {}
                                    : {
                                        AnatomyMuscleGroups.fromBackendCode(
                                          _muscle!,
                                        ): brand.primary,
                                      },
                                onMuscleTap: (code) {
                                  final backend =
                                      AnatomyMuscleGroups.toBackendCode(code);
                                  _selectMuscle(
                                    _muscle == backend ? null : backend,
                                  );
                                },
                              ),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      _muscle == null
                                          ? 'Toca un músculo en el modelo 3D para filtrar'
                                          : 'Filtro 3D: ${muscleName(_muscle!)}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: AppTheme.textSecondary,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Pressable(
                                    key: const Key('picker_3d_flip_btn'),
                                    borderRadius: BorderRadius.circular(9),
                                    onTap: () => setState(
                                      () => _mapBackView = !_mapBackView,
                                    ),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AppTheme.cardHigh,
                                        borderRadius: BorderRadius.circular(9),
                                        border: Border.all(
                                          color: AppTheme.border,
                                        ),
                                      ),
                                      child: Text(
                                        _mapBackView ? 'Espalda' : 'Frente',
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: AppTheme.textPrimary,
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (_muscle != null)
                                    TextButton(
                                      style: TextButton.styleFrom(
                                        visualDensity: VisualDensity.compact,
                                        tapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 4,
                                        ),
                                      ),
                                      onPressed: () => _selectMuscle(null),
                                      child: const Text('Limpiar'),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ...all.when<List<Widget>>(
                    loading: () => const [
                      SliverToBoxAdapter(
                        child: ListCardsSkeleton(
                          count: 6,
                          height: 76,
                          padding:
                              EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                        ),
                      ),
                    ],
                    error: (_, __) => [
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.only(bottom: 24 + bottomInset),
                          child: ErrorState(
                            'No se pudieron cargar los ejercicios',
                            onRetry: () => ref.invalidate(allExercisesProvider),
                          ),
                        ),
                      ),
                    ],
                    data: (list) {
                      final filtered = list.where((e) {
                        if (e.archived) return false;
                        if (widget.exclude.contains(e.id)) return false;
                        if (_muscle != null && e.muscleGroup != _muscle) {
                          return false;
                        }
                        if (_favoritesOnly && !e.isFavorite) return false;
                        if (_onlyCustom && !e.isCustom) return false;
                        if (_equipment != null &&
                            e.equipment?.toUpperCase() != _equipment) {
                          return false;
                        }
                        if (_difficulty != null &&
                            e.difficulty?.toUpperCase() != _difficulty) {
                          return false;
                        }
                        if (tokens.isEmpty) return true;
                        final haystack = _norm(
                          '${e.name} ${muscleName(e.muscleGroup)} ${e.muscleGroup} '
                          '${AnatomyMuscleGroups.label(e.muscleGroup)} '
                          '${categoryName(e.category)} ${e.category} '
                          '${equipmentLabel(e.equipment)} ${e.equipment ?? ''} '
                          '${difficultyLabel(e.difficulty)} ${e.difficulty ?? ''}',
                        );
                        return tokens.every(haystack.contains);
                      }).toList();

                      // Pin favorites first within search results
                      filtered.sort((a, b) {
                        if (a.isFavorite != b.isFavorite) {
                          return a.isFavorite ? -1 : 1;
                        }
                        return 0;
                      });

                      if (filtered.isEmpty) {
                        return [
                          SliverToBoxAdapter(
                            child: Padding(
                              padding:
                                  EdgeInsets.only(bottom: 24 + bottomInset),
                              child: EmptyState(
                                icon: Icons.search_off_rounded,
                                title: 'Sin resultados',
                                message:
                                    'Prueba con otro filtro o crea tu propio ejercicio personalizado.',
                                actionLabel: '+ Crear ejercicio',
                                onAction: _openCreateCustom,
                              ),
                            ),
                          ),
                        ];
                      }

                      return [
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(
                            20,
                            4,
                            20,
                            24 + bottomInset,
                          ),
                          sliver: SliverList.builder(
                            itemCount: filtered.length,
                            itemBuilder: (_, i) {
                              final e = filtered[i];
                              final subtitleParts = [
                                muscleName(e.muscleGroup),
                                categoryName(e.category),
                                if (e.equipment != null &&
                                    e.equipment!.isNotEmpty)
                                  equipmentLabel(e.equipment),
                              ];
                              return AppCard(
                                margin: const EdgeInsets.only(bottom: 10),
                                padding: const EdgeInsets.all(12),
                                onTap: () => Navigator.pop(context, e),
                                child: Row(
                                  children: [
                                    ExercisePhoto(
                                      e.name,
                                      width: 56,
                                      height: 56,
                                      radius: 12,
                                      shade: false,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              if (e.isFavorite) ...[
                                                const Icon(
                                                  Icons.star_rounded,
                                                  size: 14,
                                                  color: AppTheme.warning,
                                                ),
                                                const SizedBox(width: 4),
                                              ],
                                              Expanded(
                                                child: Text(
                                                  e.name,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            subtitleParts.join(' · '),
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
                                      tooltip: 'Ver técnica',
                                      icon: const Icon(
                                        Icons.info_outline_rounded,
                                        color: AppTheme.textSecondary,
                                      ),
                                      onPressed: () => showTechniqueSheet(
                                        context,
                                        exerciseId: e.id,
                                        name: e.name,
                                        muscleGroup: e.muscleGroup,
                                        category: e.category,
                                        description: e.description,
                                        exercise: e,
                                      ),
                                    ),
                                    Icon(
                                      Icons.add_circle_outline_rounded,
                                      color: brand.primary,
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                      ];
                    },
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _chip(String label, String? value) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          label: Text(label),
          selected: _muscle == value,
          onSelected: (_) {
            AppTheme.tap();
            _selectMuscle(value);
          },
        ),
      );
}
