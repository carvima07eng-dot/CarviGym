import 'package:flutter/material.dart';
import '../config/ranks.dart';
import '../config/theme.dart';
import '../features/anatomy3d/anatomy3d.dart';
import '../models/recovery.dart';
import 'ui/ui.dart';

/// Unified 4-tier recovery color aligned strictly to backend `RecoveryService`:
/// - `>= 85%`: emerald (`Listo`)
/// - `65..84%`: cyan (`Moderado`)
/// - `50..64%`: amber (`Fatigado`)
/// - `< 50%`: crimson (`Agotado`)
Color recoveryColor(int recovery) {
  if (recovery >= 85) return AppTheme.success;
  if (recovery >= 65) return AppTheme.accent;
  if (recovery >= 50) return AppTheme.warning;
  return AppTheme.error;
}

/// Glow intensity corresponding to recovery urgency (`< 50` glows strongest).
double recoveryIntensity(int recovery) {
  if (recovery >= 85) return 0.50;
  if (recovery >= 65) return 0.62;
  if (recovery >= 50) return 0.76;
  return 0.94;
}

/// Unified 4-tier recovery label matching [recoveryColor] and backend `RecoveryService`.
String recoveryTierLabel(int recovery) {
  if (recovery >= 85) return 'Listo';
  if (recovery >= 65) return 'Moderado';
  if (recovery >= 50) return 'Fatigado';
  return 'Agotado';
}

/// Non-redundant 4-tier status phrase for the muscle recovery detail sheet.
String recoveryDetailLabel(int recovery) {
  if (recovery >= 85) return 'Listo para entrenar';
  if (recovery >= 65) return 'Recuperación moderada';
  if (recovery >= 50) return 'Fatigado · Baja volumen';
  return 'Agotado · Descanso recomendado';
}

String _displayMuscleName(String muscle) {
  final upper = muscle.trim().toUpperCase().replaceAll(' ', '_');
  if (upper.isEmpty) return '';
  if (muscleNames.containsKey(upper)) return muscleNames[upper]!;
  if (upper == 'LOWER_BACK') return AnatomyMuscleGroups.label('LOWER_BACK');
  final backend = AnatomyMuscleGroups.toBackendCode(upper);
  return muscleNames[backend] ?? AnatomyMuscleGroups.label(upper);
}

String recoveryStatusLabel(String status) => switch (status.toUpperCase()) {
      'FRESH' || 'READY' => 'Listo para entrenar',
      'MODERATE' => 'Recuperación moderada',
      'RECOVERING' => 'Fatigado · Baja volumen',
      _ => 'Agotado · Descanso recomendado',
    };

String freshInLabel(int hours) {
  if (hours <= 0) return 'Ya está listo';
  if (hours < 24) return 'Listo en ${hours}h';
  final days = hours ~/ 24;
  final rest = hours % 24;
  return rest == 0 ? 'Listo en ${days}d' : 'Listo en ${days}d ${rest}h';
}

String _formatReadyAt(DateTime dt) {
  final local = dt.toLocal();
  final dd = local.day.toString().padLeft(2, '0');
  final mm = local.month.toString().padLeft(2, '0');
  final hh = local.hour.toString().padLeft(2, '0');
  final min = local.minute.toString().padLeft(2, '0');
  return '$dd/$mm · $hh:$min';
}

Future<void> showMuscleRecoverySheet(
  BuildContext context,
  String muscle,
  MuscleRecovery? r,
) {
  final recovery = (r?.recovery ?? 100).clamp(0, 100);
  final color = recoveryColor(recovery);
  final safePillText = ensureDarkSurfaceLegibility(
    color,
    surface: AppTheme.card,
    minContrast: 4.6,
  );
  final freshHours = r?.hoursUntilFresh ?? 0;
  final fullHours = r?.hoursUntilFull ?? 0;
  final readyAt = r?.parsedReadyAt;

  return showObsidianSheet<void>(
    context: context,
    useRootNavigator: true,
    maxWidth: 540,
    builder: (_) => SingleChildScrollView(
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
                : '${freshInLabel(freshHours)} · ${r.recentSets} series en las últimas 72 h',
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppTheme.textSecondary),
          ),
          if (readyAt != null && freshHours > 0) ...[
            const SizedBox(height: 6),
            Text(
              'Listo estimado: ${_formatReadyAt(readyAt)}',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppTheme.textMuted,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ] else if (fullHours > freshHours && fullHours > 0) ...[
            const SizedBox(height: 6),
            Text(
              'Recuperación 100% en ${fullHours}h',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppTheme.textMuted,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 16),
          const RecoveryLegend(),
        ],
      ),
    ),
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
          _dot(AppTheme.error, 'Agotado'),
          _dot(AppTheme.warning, 'Fatigado'),
          _dot(AppTheme.accent, 'Moderado'),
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

/// Smart 24h / 48h / 72h Muscle Readiness Countdown Timeline derived from
/// [Recovery.muscles] (`hoursUntilFull` / `hoursUntilFresh` / `recovery`)
/// and [Recovery.readinessSummary].
class MuscleReadinessCountdownTimeline extends StatelessWidget {
  final Recovery recovery;
  final ValueChanged<MuscleRecovery>? onMuscleTap;

  const MuscleReadinessCountdownTimeline({
    super.key,
    required this.recovery,
    this.onMuscleTap,
  });

  static int _hoursToTrainable(MuscleRecovery m) {
    if (m.recovery >= 85) return 0;
    if (m.hoursUntilFresh > 0) return m.hoursUntilFresh;
    return m.hoursUntilFull ?? 0;
  }

  @override
  Widget build(BuildContext context) {
    final muscles = recovery.muscles;
    if (muscles.isEmpty) return const SizedBox.shrink();

    final readyToday = <MuscleRecovery>[];
    final in24h = <MuscleRecovery>[];
    final in48h = <MuscleRecovery>[];
    final in72h = <MuscleRecovery>[];

    for (final m in muscles) {
      final h = _hoursToTrainable(m);
      if (m.recovery >= 85 || h <= 0) {
        readyToday.add(m);
      } else if (h <= 24) {
        in24h.add(m);
      } else if (h <= 48) {
        in48h.add(m);
      } else {
        in72h.add(m);
      }
    }

    readyToday.sort((a, b) => b.recovery.compareTo(a.recovery));
    in24h.sort((a, b) => _hoursToTrainable(a).compareTo(_hoursToTrainable(b)));
    in48h.sort((a, b) => _hoursToTrainable(a).compareTo(_hoursToTrainable(b)));
    in72h.sort((a, b) => _hoursToTrainable(a).compareTo(_hoursToTrainable(b)));

    final summary = recovery.readinessSummary;
    final readyCount = summary?.readyMuscles ?? readyToday.length;
    final recoveringCount =
        summary?.recoveringSoonMuscles ?? (in24h.length + in48h.length);
    final fatiguedCount = summary?.fatiguedMuscles ?? in72h.length;

    return Container(
      key: const Key('muscle_readiness_countdown_timeline'),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.surface.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _summaryPill(
                label: '$readyCount listos',
                color: AppTheme.success,
              ),
              _summaryPill(
                label: '$recoveringCount recuperando',
                color: AppTheme.accent,
              ),
              _summaryPill(
                label: '$fatiguedCount fatigados',
                color: fatiguedCount > 0 ? AppTheme.warning : AppTheme.textMuted,
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (readyToday.isNotEmpty)
            _bucketRow(
              context,
              bucketKey: const Key('readiness_bucket_ready'),
              title: 'Músculos listos hoy',
              dotColor: AppTheme.success,
              muscles: readyToday,
              showHours: false,
            ),
          if (in24h.isNotEmpty)
            _bucketRow(
              context,
              bucketKey: const Key('readiness_bucket_24h'),
              title: 'En 24h',
              dotColor: AppTheme.accent,
              muscles: in24h,
              showHours: true,
            ),
          if (in48h.isNotEmpty)
            _bucketRow(
              context,
              bucketKey: const Key('readiness_bucket_48h'),
              title: 'En 48h',
              dotColor: AppTheme.warning,
              muscles: in48h,
              showHours: true,
            ),
          if (in72h.isNotEmpty)
            _bucketRow(
              context,
              bucketKey: const Key('readiness_bucket_72h'),
              title: 'En 72h',
              dotColor: AppTheme.error,
              muscles: in72h,
              showHours: true,
            ),
        ],
      ),
    );
  }

  Widget _summaryPill({required String label, required Color color}) {
    final safeColor = ensureDarkSurfaceLegibility(
      color,
      surface: AppTheme.surface,
      minContrast: 4.5,
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.42)),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: safeColor,
        ),
      ),
    );
  }

  Widget _bucketRow(
    BuildContext context, {
    required Key bucketKey,
    required String title,
    required Color dotColor,
    required List<MuscleRecovery> muscles,
    required bool showHours,
  }) {
    final safeTitleColor = ensureDarkSurfaceLegibility(
      dotColor,
      surface: AppTheme.surface,
      minContrast: 4.5,
    );
    return Padding(
      key: bucketKey,
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.2,
                    color: safeTitleColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final m in muscles) _muscleChip(context, m, showHours),
            ],
          ),
        ],
      ),
    );
  }

  Widget _muscleChip(BuildContext context, MuscleRecovery m, bool showHours) {
    final color = recoveryColor(m.recovery);
    final hours = _hoursToTrainable(m);
    final label = showHours && hours > 0
        ? '${_displayMuscleName(m.muscleGroup)} · ${m.recovery}% (${hours}h)'
        : '${_displayMuscleName(m.muscleGroup)} · ${m.recovery}%';
    return Pressable(
      borderRadius: BorderRadius.circular(10),
      onTap: () {
        if (onMuscleTap != null) {
          onMuscleTap!(m);
        } else {
          showMuscleRecoverySheet(context, m.muscleGroup, m);
        }
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: AppTheme.card,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.42)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
