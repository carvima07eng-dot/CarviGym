import 'package:flutter/material.dart';
import '../config/ranks.dart';
import '../config/theme.dart';
import '../features/anatomy3d/anatomy3d.dart';
import '../models/recovery.dart';
import 'ui/ui.dart';

/// Unified 4-tier recovery color matching [AnatomyViewer3D.recoveryColorFor]:
/// `<40` red (fatigued), `40..59` amber (recovering), `60..79` cyan (almost ready), `>=80` emerald (ready).
Color recoveryColor(int recovery) =>
    AnatomyViewer3D.recoveryColorFor(recovery.toDouble());

/// Unified 4-tier recovery label matching [recoveryColor].
String recoveryTierLabel(int recovery) {
  if (recovery >= 80) return 'Listo';
  if (recovery >= 60) return 'Casi listo';
  if (recovery >= 40) return 'Recuperando';
  return 'Fatigado';
}

/// Non-redundant 4-tier status phrase for the muscle recovery detail sheet.
String recoveryDetailLabel(int recovery) {
  if (recovery >= 80) return 'Listo para entrenar';
  if (recovery >= 60) return 'Casi listo para entrenar';
  if (recovery >= 40) return 'Recuperándose';
  return 'Fatigado · Descanso recomendado';
}

String _displayMuscleName(String muscle) {
  final upper = muscle.trim().toUpperCase().replaceAll(' ', '_');
  if (upper.isEmpty) return '';
  if (muscleNames.containsKey(upper)) return muscleNames[upper]!;
  if (upper == 'LOWER_BACK') return AnatomyMuscleGroups.label('LOWER_BACK');
  final backend = AnatomyMuscleGroups.toBackendCode(upper);
  return muscleNames[backend] ?? AnatomyMuscleGroups.label(upper);
}

String recoveryStatusLabel(String status) => switch (status) {
      'FRESH' => 'Listo para entrenar',
      'RECOVERING' => 'Recuperándose',
      _ => 'Fatigado',
    };

String freshInLabel(int hours) {
  if (hours <= 0) return 'Ya está listo';
  if (hours < 24) return 'Listo en ${hours}h';
  final days = hours ~/ 24;
  final rest = hours % 24;
  return rest == 0 ? 'Listo en ${days}d' : 'Listo en ${days}d ${rest}h';
}

Future<void> showMuscleRecoverySheet(
  BuildContext context,
  String muscle,
  MuscleRecovery? r,
) {
  final width = MediaQuery.sizeOf(context).width;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    constraints: BoxConstraints(
      maxWidth: width >= 960 ? 540 : double.infinity,
    ),
    builder: (sheetContext) {
      final recovery = (r?.recovery ?? 100).clamp(0, 100);
      final color = recoveryColor(recovery);
      final safePillText = ensureDarkSurfaceLegibility(
        color,
        surface: AppTheme.card,
        minContrast: 4.6,
      );
      final maxHeight = MediaQuery.sizeOf(sheetContext).height * 0.88;
      return SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _displayMuscleName(muscle),
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.display(34),
                ),
                const SizedBox(height: 12),
                Container(
                  decoration: BoxDecoration(
                    color: AppTheme.surface.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: color.withValues(alpha: 0.32)),
                  ),
                  child: AnatomyViewer3D.target(
                    primaryMuscle: muscle,
                    primaryColor: color,
                    accentColor: color,
                    height: 140,
                    compact: true,
                    showControls: false,
                  ),
                ),
                const SizedBox(height: 16),
                ProgressRing(
                  value: recovery / 100,
                  size: 120,
                  stroke: 12,
                  gradient: LinearGradient(
                    colors: [color, Color.lerp(color, Colors.white, 0.25)!],
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('$recovery%', style: AppTheme.display(32)),
                          Text(
                            'RECUPERADO',
                            style: AppTheme.label.copyWith(fontSize: 9),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: color.withValues(alpha: 0.5)),
                  ),
                  child: Text(
                    r != null
                        ? recoveryDetailLabel(recovery)
                        : recoveryStatusLabel('FRESH'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13.5,
                      color: safePillText,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  r == null || r.lastTrainedAt == null
                      ? 'Aún no has entrenado este músculo.'
                      : '${freshInLabel(r.hoursUntilFresh)} · ${r.recentSets} series en las últimas 72 h',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppTheme.textSecondary),
                ),
                const SizedBox(height: 16),
                const RecoveryLegend(),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class RecoveryLegend extends StatelessWidget {
  const RecoveryLegend({super.key});

  @override
  Widget build(BuildContext context) => Wrap(
        alignment: WrapAlignment.center,
        spacing: 14,
        runSpacing: 6,
        children: [
          _dot(AppTheme.error, 'Fatigado'),
          _dot(AppTheme.warning, 'Recuperando'),
          _dot(AppTheme.accent, 'Casi listo'),
          _dot(AppTheme.success, 'Listo'),
        ],
      );

  Widget _dot(Color c, String text) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: c, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            text,
            style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
          ),
        ],
      );
}
