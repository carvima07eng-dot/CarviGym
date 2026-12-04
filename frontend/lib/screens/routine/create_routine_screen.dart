import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/ranks.dart';
import '../../config/theme.dart';
import '../../features/anatomy3d/anatomy3d.dart';
import '../../providers/routine_provider.dart';
import '../../repositories/api_client.dart';
import '../../repositories/routine_repository.dart';
import '../../widgets/exercise_picker.dart';
import '../../widgets/ui/ui.dart';

class CreateRoutineScreen extends ConsumerStatefulWidget {
  const CreateRoutineScreen({super.key});
  @override
  ConsumerState<CreateRoutineScreen> createState() => _CreateRoutineScreenState();
}

class _CreateRoutineScreenState extends ConsumerState<CreateRoutineScreen> {
  final _nameCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  bool _isPublic = false;
  bool _showMusclePreview = true;
  bool _previewBackView = false;
  final List<_RoutineExEntry> _exercises = [];
  int _nextUid = 0;
  bool _loading = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Widget _buildLiveMusclesCard(BrandTheme brand) {
    final setsByMuscle = <String, int>{};
    for (final ex in _exercises) {
      final norm = AnatomyMuscleGroups.fromBackendCode(ex.muscleGroup);
      setsByMuscle[norm] = (setsByMuscle[norm] ?? 0) + ex.targetSets;
    }
    final maxSets = setsByMuscle.values.fold(0, math.max);
    final colors = <String, Color>{};
    final intensities = <String, double>{};
    for (final entry in setsByMuscle.entries) {
      final ratio = maxSets > 0 ? (entry.value / maxSets).clamp(0.25, 1.0) : 0.5;
      colors[entry.key] = Color.lerp(brand.secondary, brand.primary, ratio) ?? brand.primary;
      intensities[entry.key] = (0.42 + 0.54 * ratio).clamp(0.0, 1.0);
    }

    final totalSets = _exercises.fold<int>(0, (s, e) => s + e.targetSets);

    return AppCard(
      variant: AppCardVariant.glass,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () {
                AppTheme.tap();
                setState(() => _showMusclePreview = !_showMusclePreview);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Icon(Icons.view_in_ar_rounded, size: 18, color: brand.secondary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Músculos trabajados (3D)',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
                          ),
                          Text(
                            totalSets > 0
                                ? '$totalSets series repartidas en ${setsByMuscle.length} ${setsByMuscle.length == 1 ? 'grupo' : 'grupos'}'
                                : 'Se ilumina en directo según las series que añadas',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: AppTheme.textSecondary, fontSize: 11.5),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    if (_showMusclePreview)
                      Pressable(
                        onTap: () {
                          AppTheme.tap();
                          setState(() => _previewBackView = !_previewBackView);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: AppTheme.surface,
                            borderRadius: BorderRadius.circular(9),
                            border: Border.all(color: AppTheme.border),
                          ),
                          child: Text(
                            _previewBackView ? 'Espalda' : 'Frente',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(width: 4),
                    Icon(
                      _showMusclePreview
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      color: AppTheme.textSecondary,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_showMusclePreview) ...[
            const SizedBox(height: 10),
            AnatomyViewer3D(
              compact: true,
              height: 230,
              initialYaw: _previewBackView ? math.pi : 0.0,
              muscleColors: colors,
              muscleIntensity: intensities,
              accentColor: brand.primary,
            ),
            if (setsByMuscle.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final entry in setsByMuscle.entries)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: (colors[entry.key] ?? brand.primary).withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: (colors[entry.key] ?? brand.primary).withValues(alpha: 0.45),
                        ),
                      ),
                      child: Text(
                        '${AnatomyMuscleGroups.label(entry.key)} · ${entry.value} s',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    const compactInputPadding = EdgeInsets.symmetric(horizontal: 10, vertical: 12);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Crear Rutina', maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: ResponsiveContainer.narrow(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // AI Mesocycle Planner CTA Banner
              AppCard(
                variant: AppCardVariant.hero,
                padding: const EdgeInsets.all(14),
                onTap: () => context.push('/programs'),
                child: Row(
                  children: [
                    IconBadge(Icons.auto_awesome_rounded, size: 42, gradient: brand.brandGradient),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            '¿Prefieres un plan periodizado?',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Generar Mesociclo IA (4–12 sem.)',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: brand.secondary,
                              fontWeight: FontWeight.w600,
                              fontSize: 12.5,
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

              TextFormField(
                controller: _nameCtrl,
                maxLength: 100,
                decoration: const InputDecoration(labelText: 'Nombre de la rutina', counterText: ''),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _descCtrl,
                maxLines: 2,
                maxLength: 255,
                decoration: const InputDecoration(labelText: 'Descripción', counterText: ''),
              ),
              const SizedBox(height: 10),
              AppCard(
                variant: AppCardVariant.subtle,
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: Material(
                  type: MaterialType.transparency,
                  child: SwitchListTile(
                    title: const Text('Rutina pública', maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: const Text(
                      'Otros atletas podrán verla e importarla',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    value: _isPublic,
                    onChanged: (v) => setState(() => _isPublic = v),
                    activeTrackColor: brand.primary,
                  ),
                ),
              ),
              const SizedBox(height: 6),

              // Live 3D worked muscles preview
              _buildLiveMusclesCard(brand),

              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Expanded(
                    child: Text(
                      'Ejercicios',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Añadir ejercicio',
                    icon: Icon(Icons.add_circle, color: brand.primary, size: 32),
                    onPressed: _addExercise,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (_exercises.isEmpty)
                AppCard(
                  onTap: _addExercise,
                  child: const Row(
                    children: [
                      IconBadge(Icons.add_rounded),
                      SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          'Toca para añadir el primer ejercicio a tu rutina.',
                          style: TextStyle(color: AppTheme.textSecondary),
                        ),
                      ),
                    ],
                  ),
                ),
              for (final ex in _exercises)
                AppCard(
                  key: ValueKey(ex.uid),
                  padding: const EdgeInsets.all(12),
                  margin: const EdgeInsets.only(bottom: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  ex.exerciseName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontWeight: FontWeight.w600),
                                ),
                                Text(
                                  muscleName(ex.muscleGroup),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: brand.secondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Eliminar ejercicio',
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              color: AppTheme.error,
                              size: 20,
                            ),
                            onPressed: () =>
                                setState(() => _exercises.removeWhere((e) => e.uid == ex.uid)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              initialValue: '${ex.targetSets}',
                              decoration: const InputDecoration(
                                labelText: 'Series',
                                isDense: true,
                                contentPadding: compactInputPadding,
                              ),
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                                LengthLimitingTextInputFormatter(2),
                              ],
                              onChanged: (v) => setState(
                                () => ex.targetSets = (int.tryParse(v) ?? 3).clamp(1, 30),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextFormField(
                              initialValue: ex.targetReps,
                              maxLength: 20,
                              decoration: const InputDecoration(
                                labelText: 'Reps',
                                isDense: true,
                                counterText: '',
                                contentPadding: compactInputPadding,
                              ),
                              onChanged: (v) => ex.targetReps = v.trim().isEmpty ? '10' : v.trim(),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextFormField(
                              initialValue: ex.restSeconds.toString(),
                              decoration: const InputDecoration(
                                labelText: 'Desc.(s)',
                                isDense: true,
                                contentPadding: compactInputPadding,
                              ),
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                                LengthLimitingTextInputFormatter(3),
                              ],
                              onChanged: (v) =>
                                  ex.restSeconds = (int.tryParse(v) ?? 90).clamp(0, 600),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 18),
              GradientButton(
                label: 'Guardar rutina',
                icon: Icons.check_rounded,
                loading: _loading,
                onPressed: _loading ? null : _save,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _addExercise() async {
    final picked = await showExercisePicker(context);
    if (picked == null || !mounted) return;
    setState(() {
      _exercises.add(
        _RoutineExEntry(
          uid: _nextUid++,
          exerciseId: picked.id,
          exerciseName: picked.name,
          muscleGroup: picked.muscleGroup,
          targetSets: 3,
          targetReps: '10',
          restSeconds: 90,
        ),
      );
      if (_exercises.length == 1) {
        final norm = AnatomyMuscleGroups.fromBackendCode(picked.muscleGroup);
        _previewBackView = AnatomyMuscleGroups.posterior.contains(norm);
      }
    });
  }

  Future<void> _save() async {
    if (_loading) return;
    final name = _nameCtrl.text.trim();
    if (name.isEmpty || _exercises.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        errorSnackBar('Nombre y al menos un ejercicio requeridos'),
      );
      return;
    }
    setState(() => _loading = true);
    try {
      await ref.read(routineRepositoryProvider).createRoutine({
        'name': name,
        'description': _descCtrl.text.trim(),
        'isPublic': _isPublic,
        'exercises': _exercises
            .map((e) => {
                  'exerciseId': e.exerciseId,
                  'targetSets': e.targetSets.clamp(1, 30),
                  'targetReps': e.targetReps.trim().isEmpty ? '10' : e.targetReps.trim(),
                  'restSeconds': e.restSeconds.clamp(0, 600),
                })
            .toList(),
      });
      if (!mounted) return;
      ref.invalidate(myRoutinesProvider);
      if (_isPublic) ref.invalidate(publicRoutinesProvider(null));
      final router = GoRouter.maybeOf(context);
      if (router != null) {
        if (router.canPop()) {
          router.pop();
        } else {
          router.go('/routines');
        }
      } else {
        Navigator.of(context).maybePop();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(errorSnackBar(apiErrorMessage(e)));
      }
    }
    if (mounted) setState(() => _loading = false);
  }
}

class _RoutineExEntry {
  final int uid;
  final int exerciseId;
  final String exerciseName;
  final String muscleGroup;
  int targetSets;
  String targetReps;
  int restSeconds;

  _RoutineExEntry({
    required this.uid,
    required this.exerciseId,
    required this.exerciseName,
    required this.muscleGroup,
    this.targetSets = 3,
    this.targetReps = '10',
    this.restSeconds = 90,
  });
}
