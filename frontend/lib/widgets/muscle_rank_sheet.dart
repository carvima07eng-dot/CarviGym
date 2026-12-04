import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';
import '../config/ranks.dart';
import '../config/theme.dart';
import '../features/anatomy3d/anatomy3d.dart';
import '../models/ranking.dart';
import 'ui/ui.dart';

Future<void> showMuscleRankSheet(
  BuildContext context,
  String muscle,
  UserRank? rank, {
  VoidCallback? onViewLeaderboard,
  VoidCallback? onViewExercises,
}) {
  final width = MediaQuery.sizeOf(context).width;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    constraints: BoxConstraints(
      maxWidth: width >= 960 ? 540 : double.infinity,
    ),
    builder: (_) => _MuscleRankSheet(
      muscle: muscle,
      rank: rank,
      onViewLeaderboard: onViewLeaderboard,
      onViewExercises: onViewExercises,
    ),
  );
}

class _MuscleRankSheet extends StatelessWidget {
  final String muscle;
  final UserRank? rank;
  final VoidCallback? onViewLeaderboard;
  final VoidCallback? onViewExercises;

  const _MuscleRankSheet({
    required this.muscle,
    required this.rank,
    this.onViewLeaderboard,
    this.onViewExercises,
  });

  static String _displayMuscleName(String raw) {
    final upper = raw.trim().toUpperCase().replaceAll(' ', '_');
    if (upper.isEmpty) return '';
    if (muscleNames.containsKey(upper)) return muscleNames[upper]!;
    if (upper == 'LOWER_BACK') return AnatomyMuscleGroups.label('LOWER_BACK');
    final backend = AnatomyMuscleGroups.toBackendCode(upper);
    return muscleNames[backend] ?? AnatomyMuscleGroups.label(upper);
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final r = rank;
    final label = _displayMuscleName(muscle);
    final rankInfo = r != null ? RankInfo.of(r.currentRank) : null;
    final targetColor = rankInfo?.style.main ?? brand.primary;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.88;

    Widget emblem = r == null
        ? const RankEmblem('BRONZE_1', size: 80, locked: true)
        : RankEmblem(r.currentRank, size: 88);
    if (r != null && !disableAnimations) {
      emblem = emblem.animate().scale(
            duration: 600.ms,
            curve: Curves.elasticOut,
          );
    }

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                decoration: BoxDecoration(
                  color: AppTheme.surface.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: targetColor.withValues(alpha: 0.35),
                  ),
                ),
                child: AnatomyViewer3D.target(
                  primaryMuscle: muscle,
                  primaryColor: targetColor,
                  accentColor: targetColor,
                  height: 150,
                  compact: true,
                  showControls: false,
                  autoRotate: true,
                ),
              ),
              const SizedBox(height: 16),
              Center(child: emblem),
              const SizedBox(height: 12),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.display(32),
              ),
              if (r == null) ...[
                const SizedBox(height: 8),
                const Text(
                  'Aún no has entrenado este músculo. Registra una serie para desbloquear su rango.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppTheme.textSecondary),
                ),
              ] else ...[
                const SizedBox(height: 4),
                Text(
                  rankInfo!.label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: rankInfo.style.main,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    _stat('Puntos', '${r.rankPoints}'),
                    const SizedBox(width: 10),
                    _stat('Mejor 1RM', '${r.best1RM.toStringAsFixed(1)} kg'),
                    const SizedBox(width: 10),
                    _stat(
                      'Volumen mes',
                      '${(r.totalVolume / 1000).toStringAsFixed(1)} t',
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                RankProgressBar(rankCode: r.currentRank, points: r.rankPoints),
              ],
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () {
                    final router = GoRouter.maybeOf(context);
                    Navigator.pop(context);
                    if (onViewExercises != null) {
                      onViewExercises!();
                    } else {
                      router?.go('/exercises');
                    }
                  },
                  icon: const Icon(Icons.fitness_center_rounded),
                  label: Text(
                    'Ver ejercicios de $label',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () {
                    final router = GoRouter.maybeOf(context);
                    Navigator.pop(context);
                    if (onViewLeaderboard != null) {
                      onViewLeaderboard!();
                    } else {
                      router?.go('/ranking');
                    }
                  },
                  icon: const Icon(Icons.leaderboard_rounded),
                  label: const Text(
                    'Ver clasificación',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _stat(String label, String value) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
          decoration: BoxDecoration(
            color: AppTheme.surface.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppTheme.border),
          ),
          child: Column(
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(value, style: AppTheme.display(24)),
              ),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label.toUpperCase(),
                  maxLines: 1,
                  style: AppTheme.label,
                ),
              ),
            ],
          ),
        ),
      );
}
