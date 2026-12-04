import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../config/ranks.dart';
import '../config/theme.dart';
import '../features/anatomy3d/anatomy3d.dart';
import '../models/exercise.dart';
import '../providers/exercise_provider.dart';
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
  bool _show3dMap = false;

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

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final all = ref.watch(allExercisesProvider);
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
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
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
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilterChip(
                        key: const Key('exercise_picker_3d_toggle'),
                        avatar: Icon(
                          Icons.accessibility_new_rounded,
                          size: 16,
                          color: _show3dMap
                              ? brand.onPrimary
                              : AppTheme.textSecondary,
                        ),
                        label: Text(
                          'Mapa 3D',
                          style: TextStyle(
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
                  const SizedBox(height: 10),
                  TextField(
                    controller: _searchCtrl,
                    autofocus: false,
                    decoration: InputDecoration(
                      hintText: 'Buscar por ejercicio, músculo o tipo...',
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
            SizedBox(
              height: 52,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                children: [
                  _chip('Todos', null),
                  for (final m in muscleNames.keys) _chip(muscleName(m), m),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: CustomScrollView(
                controller: scroll,
                slivers: [
                  if (_show3dMap)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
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
                                height: 220,
                                accentColor: brand.primary,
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
                                  setState(() {
                                    _muscle =
                                        _muscle == backend ? null : backend;
                                  });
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
                                      onPressed: () =>
                                          setState(() => _muscle = null),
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
                        if (widget.exclude.contains(e.id)) return false;
                        if (_muscle != null && e.muscleGroup != _muscle) {
                          return false;
                        }
                        if (tokens.isEmpty) return true;
                        final haystack = _norm(
                          '${e.name} ${muscleName(e.muscleGroup)} ${e.muscleGroup} '
                          '${AnatomyMuscleGroups.label(e.muscleGroup)} '
                          '${categoryName(e.category)} ${e.category}',
                        );
                        return tokens.every(haystack.contains);
                      }).toList();

                      if (filtered.isEmpty) {
                        return [
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: EdgeInsets.only(bottom: 24 + bottomInset),
                              child: const EmptyState(
                                icon: Icons.search_off_rounded,
                                title: 'Sin resultados',
                                message:
                                    'Prueba con otro nombre, músculo o categoría.',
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
                                          Text(
                                            e.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${muscleName(e.muscleGroup)} · ${categoryName(e.category)}',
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
            setState(() => _muscle = value);
          },
        ),
      );
}
