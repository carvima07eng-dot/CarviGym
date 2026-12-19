import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../config/theme.dart';
import '../../models/workout.dart';
import '../../models/workout_set.dart';
import '../ui/obsidian_modal.dart';
import '../ui/pressable.dart';

/// Opens an instant (0ms network) obsidian sheet showing the cached last 3 sessions
/// of an exercise with 1-tap "Copiar" into the active workout steppers.
Future<void> showExerciseHistorySheet(
  BuildContext context, {
  required String exerciseName,
  required List<ExerciseSessionHistory> sessions,
  void Function(double weight, int reps, double? rpe)? onCopySet,
}) {
  return showObsidianSheet<void>(
    context: context,
    maxWidth: 620,
    useRootNavigator: true,
    builder: (ctx) => _ExerciseHistorySheetContent(
      exerciseName: exerciseName,
      sessions: sessions,
      onCopySet: onCopySet == null
          ? null
          : (w, r, rpe) {
              onCopySet(w, r, rpe);
              Navigator.of(ctx).pop();
            },
    ),
  );
}

class _ExerciseHistorySheetContent extends StatelessWidget {
  final String exerciseName;
  final List<ExerciseSessionHistory> sessions;
  final void Function(double weight, int reps, double? rpe)? onCopySet;

  const _ExerciseHistorySheetContent({
    required this.exerciseName,
    required this.sessions,
    this.onCopySet,
  });

  static String _fmtWeight(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  static String _formatDate(DateTime? dt) {
    if (dt == null) return 'Sesión anterior';
    final local = dt.toLocal();
    return DateFormat('d MMM yyyy').format(local);
  }

  static Color _typeColor(SetType type) => switch (type) {
        SetType.warmup => AppTheme.warning,
        SetType.dropset => const Color(0xFFA78BFA),
        SetType.failure => AppTheme.error,
        SetType.normal => AppTheme.textSecondary,
      };

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 22),
      children: [
        Row(
          children: [
            Icon(Icons.history_rounded, color: brand.secondary, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    exerciseName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                  const Text(
                    'Últimas 3 sesiones · Toca «Copiar» para rellenar',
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
            IconButton(
              tooltip: 'Cerrar historial',
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.close_rounded, size: 20),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (sessions.isEmpty)
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppTheme.border),
            ),
            child: const Text(
              'Aún no hay sesiones previas registradas para este ejercicio.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppTheme.textSecondary, fontSize: 13),
            ),
          )
        else
          for (final session in sessions.take(3))
            _SessionCard(
              session: session,
              brand: brand,
              onCopySet: onCopySet,
            ),
      ],
    );
  }
}

class _SessionCard extends StatelessWidget {
  final ExerciseSessionHistory session;
  final BrandTheme brand;
  final void Function(double weight, int reps, double? rpe)? onCopySet;

  const _SessionCard({
    required this.session,
    required this.brand,
    this.onCopySet,
  });

  @override
  Widget build(BuildContext context) {
    var workingCounter = 0;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: AppTheme.surface.withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _ExerciseHistorySheetContent._formatDate(session.date),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                    color: AppTheme.textPrimary,
                  ),
                ),
              ),
              if (session.bestWorking1RM != null && session.bestWorking1RM! > 0)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                  decoration: BoxDecoration(
                    color: brand.primary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Text(
                    session.sets.any((s) => s.isWorking && s.weight <= 0)
                        ? '${session.bestWorking1RM!.toStringAsFixed(0)} reps'
                        : '1RM ${session.bestWorking1RM!.toStringAsFixed(1)}',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: ensureDarkSurfaceLegibility(
                        brand.primary,
                        surface: AppTheme.surface,
                        minContrast: 4.5,
                      ),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
            ],
          ),
          if (session.workoutNotes != null &&
              session.workoutNotes!.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              session.workoutNotes!.trim(),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11.5,
                fontStyle: FontStyle.italic,
                color: AppTheme.textSecondary,
              ),
            ),
          ],
          const SizedBox(height: 8),
          for (final set in session.sets) ...[
            () {
              if (set.isWorking) workingCounter++;
              final badgeText = set.setType == SetType.normal
                  ? '$workingCounter'
                  : set.setType.badge;
              final badgeColor =
                  _ExerciseHistorySheetContent._typeColor(set.setType);
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 3.5),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 24,
                          height: 24,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: set.setType == SetType.normal
                                ? AppTheme.cardHigh
                                : badgeColor.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(7),
                            border: Border.all(
                              color: set.setType == SetType.normal
                                  ? AppTheme.border
                                  : badgeColor.withValues(alpha: 0.65),
                            ),
                          ),
                          child: Text(
                            badgeText,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: badgeColor,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 3,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                set.weight > 0
                                    ? '${_ExerciseHistorySheetContent._fmtWeight(set.weight)} kg × ${set.reps}'
                                    : '${set.reps} reps (peso corporal)',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13.5,
                                  color: set.isWorking
                                      ? AppTheme.textPrimary
                                      : AppTheme.textSecondary,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                              if (set.rpe != null)
                                Text(
                                  'RPE ${formatRpe(set.rpe!)}',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: AppTheme.textSecondary,
                                  ),
                                ),
                              if (set.estimated1RM != null && set.isWorking && set.estimated1RM! > 0)
                                Text(
                                  set.weight > 0
                                      ? '· 1RM ${set.estimated1RM!.toStringAsFixed(1)}'
                                      : '· ${set.estimated1RM!.toStringAsFixed(0)} reps',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: AppTheme.textMuted,
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (onCopySet != null)
                          Pressable(
                            key: Key('history_copy_set_${set.id}'),
                            onTap: () =>
                                onCopySet!(set.weight, set.reps, set.rpe),
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: brand.primary.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: brand.primary.withValues(alpha: 0.45),
                                ),
                              ),
                              child: Text(
                                'Copiar',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: ensureDarkSurfaceLegibility(
                                    brand.primary,
                                    surface: AppTheme.surface,
                                    minContrast: 4.5,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (set.notes != null && set.notes!.trim().isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(left: 32, top: 2),
                        child: Text(
                          set.notes!.trim(),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ),
                  ],
                ),
              );
            }(),
          ],
        ],
      ),
    );
  }
}
