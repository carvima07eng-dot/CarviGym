import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../config/ranks.dart';
import '../config/theme.dart';
import '../features/anatomy3d/anatomy3d.dart';
import '../models/exercise.dart';
import '../providers/avatar_morphology_provider.dart';
import '../providers/exercise_provider.dart';
import '../repositories/api_client.dart';
import '../repositories/exercise_repository.dart';
import 'ui/ui.dart';

sealed class ExerciseEditorResult {
  const ExerciseEditorResult();
}

class ExerciseSavedResult extends ExerciseEditorResult {
  final Exercise exercise;
  const ExerciseSavedResult(this.exercise);
}

class ExerciseDeletedResult extends ExerciseEditorResult {
  final int exerciseId;
  const ExerciseDeletedResult(this.exerciseId);
}

/// Opens the obsidian modal sheet to create a new custom exercise or edit/delete
/// an existing owner-created custom exercise.
Future<ExerciseEditorResult?> showExerciseCreatorSheet(
  BuildContext context, {
  Exercise? initial,
}) {
  return showObsidianSheet<ExerciseEditorResult>(
    context: context,
    maxWidth: 640,
    useRootNavigator: true,
    builder: (_) => _ExerciseCreatorSheetBody(initial: initial),
  );
}

class _ExerciseCreatorSheetBody extends ConsumerStatefulWidget {
  final Exercise? initial;
  const _ExerciseCreatorSheetBody({this.initial});

  @override
  ConsumerState<_ExerciseCreatorSheetBody> createState() =>
      _ExerciseCreatorSheetBodyState();
}

class _ExerciseCreatorSheetBodyState
    extends ConsumerState<_ExerciseCreatorSheetBody> {
  static const _restPresets = [45, 60, 90, 120, 180];

  late final TextEditingController _nameCtrl;
  late final TextEditingController _descCtrl;
  late String _muscleGroup;
  late String _equipment;
  late String _category;
  late String _difficulty;
  late int _defaultRestSeconds;
  bool _saving = false;
  bool _deleting = false;
  String? _nameError;
  String? _apiError;

  bool get _isEdit => widget.initial != null;

  @override
  void initState() {
    super.initState();
    final init = widget.initial;
    _nameCtrl = TextEditingController(text: init?.name ?? '');
    _descCtrl = TextEditingController(text: init?.description ?? '');
    _muscleGroup =
        (init?.muscleGroup != null && muscleNames.containsKey(init!.muscleGroup))
            ? init.muscleGroup
            : 'CHEST';
    _equipment = (init?.equipment != null &&
            equipmentLabels.containsKey(init!.equipment!.toUpperCase()))
        ? init.equipment!.toUpperCase()
        : 'BARBELL';
    _category = (init?.category.toUpperCase() == 'ISOLATION')
        ? 'ISOLATION'
        : 'COMPOUND';
    _difficulty = (init?.difficulty != null &&
            difficultyLabels.containsKey(init!.difficulty!.toUpperCase()))
        ? init.difficulty!.toUpperCase()
        : 'INTERMEDIATE';
    _defaultRestSeconds = (init?.defaultRestSeconds ?? 90).clamp(15, 600);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  bool _validate() {
    final trimmed = _nameCtrl.text.trim();
    if (trimmed.isEmpty) {
      setState(() => _nameError = 'El nombre del ejercicio es obligatorio');
      return false;
    }
    if (trimmed.length < 2) {
      setState(() => _nameError = 'Usa al menos 2 caracteres');
      return false;
    }
    if (_nameError != null) setState(() => _nameError = null);
    return true;
  }

  Future<void> _submit() async {
    if (_saving || _deleting || !_validate()) return;
    setState(() {
      _saving = true;
      _apiError = null;
    });
    try {
      final repo = ref.read(exerciseRepositoryProvider);
      final desc = _descCtrl.text.trim();
      final payload = <String, dynamic>{
        'name': _nameCtrl.text.trim(),
        'muscleGroup': _muscleGroup,
        'category': _category,
        'equipment': _equipment,
        'difficulty': _difficulty,
        'defaultRestSeconds': _defaultRestSeconds,
        if (widget.initial?.movementPattern != null &&
            widget.initial!.movementPattern!.trim().isNotEmpty)
          'movementPattern': widget.initial!.movementPattern!.trim().toUpperCase(),
        if (desc.isNotEmpty) 'description': desc,
      };
      final saved = _isEdit
          ? await repo.updateExercise(widget.initial!.id, payload)
          : await repo.createExercise(payload);
      if (!mounted) return;
      ref.invalidate(allExercisesProvider);
      AppTheme.impact();
      Navigator.of(context).pop(ExerciseSavedResult(saved));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _apiError = apiErrorMessage(e);
      });
    }
  }

  Future<void> _delete() async {
    final target = widget.initial;
    if (target == null || _saving || _deleting) return;
    final confirmed = await showObsidianConfirmDialog(
      context: context,
      title: 'Eliminar ejercicio propio',
      message:
          'Se archivará o eliminará "${target.name}" de tu catálogo. Tus series ya registradas se conservan.',
      confirmLabel: 'Eliminar',
      cancelLabel: 'Cancelar',
      icon: Icons.delete_outline_rounded,
      destructive: true,
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _deleting = true;
      _apiError = null;
    });
    try {
      await ref.read(exerciseRepositoryProvider).deleteExercise(target.id);
      if (!mounted) return;
      ref.invalidate(allExercisesProvider);
      Navigator.of(context).pop(ExerciseDeletedResult(target.id));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _deleting = false;
        _apiError = apiErrorMessage(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final morphology = ref.watch(avatarMorphologyProvider);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconBadge(
                _isEdit ? Icons.edit_rounded : Icons.add_circle_rounded,
                gradient: brand.brandGradient,
                size: 40,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _isEdit ? 'Editar ejercicio propio' : 'Nuevo ejercicio propio',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 17.5,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                    const Text(
                      'Personaliza músculo, equipamiento y descanso por defecto',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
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
          const SizedBox(height: 14),
          TextField(
            key: const Key('exercise_creator_name_input'),
            controller: _nameCtrl,
            maxLength: 255,
            decoration: InputDecoration(
              labelText: 'Nombre del ejercicio',
              hintText: 'Ej. Press inclinado en máquina Hammer',
              errorText: _nameError,
              counterText: '',
            ),
            onChanged: (_) {
              if (_nameError != null) _validate();
            },
          ),
          const SizedBox(height: 14),
          const Text('MÚSCULO PRINCIPAL', style: AppTheme.label),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppTheme.surface.withValues(alpha: 0.85),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: brand.primary.withValues(alpha: 0.30)),
            ),
            child: AnatomyViewer3D.target(
              primaryMuscle: _muscleGroup,
              primaryColor: brand.primary,
              secondaryColor: brand.secondary,
              height: 148,
              compact: true,
              accentColor: brand.primary,
              morphology: morphology,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final entry in muscleNames.entries)
                ChoiceChip(
                  key: Key('exercise_creator_muscle_${entry.key}'),
                  label: Text(entry.value),
                  selected: _muscleGroup == entry.key,
                  onSelected: (_) {
                    AppTheme.tap();
                    setState(() => _muscleGroup = entry.key);
                  },
                ),
            ],
          ),
          const SizedBox(height: 14),
          const Text('EQUIPAMIENTO', style: AppTheme.label),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final entry in equipmentLabels.entries)
                ChoiceChip(
                  key: Key('exercise_creator_eq_${entry.key}'),
                  label: Text(entry.value),
                  selected: _equipment == entry.key,
                  onSelected: (_) {
                    AppTheme.tap();
                    setState(() => _equipment = entry.key);
                  },
                ),
            ],
          ),
          const SizedBox(height: 14),
          const Text('CATEGORÍA Y NIVEL', style: AppTheme.label),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final entry in categoryNames.entries)
                ChoiceChip(
                  key: Key('exercise_creator_cat_${entry.key}'),
                  label: Text(entry.value),
                  selected: _category == entry.key,
                  onSelected: (_) {
                    AppTheme.tap();
                    setState(() => _category = entry.key);
                  },
                ),
              for (final entry in difficultyLabels.entries)
                ChoiceChip(
                  key: Key('exercise_creator_diff_${entry.key}'),
                  label: Text(entry.value),
                  selected: _difficulty == entry.key,
                  onSelected: (_) {
                    AppTheme.tap();
                    setState(() => _difficulty = entry.key);
                  },
                ),
            ],
          ),
          const SizedBox(height: 14),
          const Text('DESCANSO POR DEFECTO', style: AppTheme.label),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final sec in _restPresets)
                ChoiceChip(
                  key: Key('exercise_creator_rest_$sec'),
                  label: Text(sec >= 120 ? '${sec ~/ 60}:00' : '${sec}s'),
                  selected: _defaultRestSeconds == sec,
                  onSelected: (_) {
                    AppTheme.tap();
                    setState(() => _defaultRestSeconds = sec);
                  },
                ),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            key: const Key('exercise_creator_desc_input'),
            controller: _descCtrl,
            maxLines: 2,
            maxLength: 255,
            decoration: const InputDecoration(
              labelText: 'Notas o indicaciones (opcional)',
              hintText: 'Ej. Asiento en punto 4, pausa de 1s abajo',
              counterText: '',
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
            key: const Key('exercise_creator_submit_btn'),
            label: _isEdit ? 'Guardar cambios' : 'Crear ejercicio',
            icon: _isEdit ? Icons.check_rounded : Icons.add_rounded,
            loading: _saving,
            onPressed: (_saving || _deleting) ? null : _submit,
          ),
          if (_isEdit && widget.initial!.isCustom) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              key: const Key('exercise_creator_delete_btn'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppTheme.error,
                side: BorderSide(color: AppTheme.error.withValues(alpha: 0.55)),
              ),
              onPressed: (_saving || _deleting) ? null : _delete,
              icon: _deleting
                  ? const AppSpinner(size: 16, strokeWidth: 2, color: AppTheme.error)
                  : const Icon(Icons.delete_outline_rounded, size: 18),
              label: const Text('Eliminar / Archivar ejercicio'),
            ),
          ],
        ],
      ),
    );
  }
}
