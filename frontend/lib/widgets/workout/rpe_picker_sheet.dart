import 'package:flutter/material.dart';
import '../../config/theme.dart';
import '../../models/workout_set.dart';
import '../ui/obsidian_modal.dart';
import '../ui/pressable.dart';

/// Result returned by [showRpePickerSheet].
/// Distinguishes dismissing the sheet (`null`) from explicitly clearing RPE (`RpePickerResult(null)`).
class RpePickerResult {
  final double? rpe;
  const RpePickerResult(this.rpe);
}

const List<double> kRpeSteps = [
  6.0,
  6.5,
  7.0,
  7.5,
  8.0,
  8.5,
  9.0,
  9.5,
  10.0,
];

/// Opens the compact obsidian RPE 6.0–10.0 (0.5 step, 4→0 RIR) picker sheet.
Future<RpePickerResult?> showRpePickerSheet(
  BuildContext context, {
  double? currentRpe,
  double? targetRpe,
}) {
  return showObsidianSheet<RpePickerResult>(
    context: context,
    maxWidth: 560,
    useRootNavigator: true,
    builder: (ctx) => _RpePickerContent(
      currentRpe: currentRpe,
      targetRpe: targetRpe,
    ),
  );
}

class _RpePickerContent extends StatelessWidget {
  final double? currentRpe;
  final double? targetRpe;

  const _RpePickerContent({
    this.currentRpe,
    this.targetRpe,
  });

  static String _rirLabel(double rpe) {
    final rir = (10.0 - rpe).clamp(0.0, 4.0);
    final formatted =
        rir == rir.roundToDouble() ? rir.toStringAsFixed(0) : rir.toStringAsFixed(1);
    return '$formatted RIR';
  }

  static Color _chipAccent(double rpe, BrandTheme brand) {
    if (rpe >= 9.5) return AppTheme.error;
    if (rpe >= 8.5) return AppTheme.warning;
    if (rpe >= 7.5) return brand.primary;
    return AppTheme.success;
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Esfuerzo percibido (RPE)',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                    Text(
                      targetRpe != null
                          ? 'Escala 6–10 · Objetivo hoy: RPE ${formatRpe(targetRpe!)}'
                          : 'Escala 6–10 con repeticiones en reserva (RIR)',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton(
                key: const Key('rpe_clear_btn'),
                onPressed: () {
                  AppTheme.tap();
                  Navigator.of(context).pop(const RpePickerResult(null));
                },
                child: const Text('Quitar'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final rpe in kRpeSteps) ...[
                  _RpeChip(
                    rpe: rpe,
                    rirLabel: _rirLabel(rpe),
                    selected:
                        currentRpe != null && (currentRpe! - rpe).abs() < 0.05,
                    isTarget:
                        targetRpe != null && (targetRpe! - rpe).abs() < 0.05,
                    accent: _chipAccent(rpe, brand),
                    onTap: () => Navigator.of(context).pop(RpePickerResult(rpe)),
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RpeChip extends StatelessWidget {
  final double rpe;
  final String rirLabel;
  final bool selected;
  final bool isTarget;
  final Color accent;
  final VoidCallback onTap;

  const _RpeChip({
    required this.rpe,
    required this.rirLabel,
    required this.selected,
    required this.isTarget,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final rpeLabel = formatRpe(rpe);
    final selectedFg = pickOnColor(accent);
    return Pressable(
      key: Key('rpe_chip_$rpeLabel'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        constraints: const BoxConstraints(minWidth: 62),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? accent : AppTheme.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected
                ? accent
                : (isTarget
                    ? AppTheme.accent
                    : Colors.white.withValues(alpha: 0.12)),
            width: isTarget && !selected ? 1.8 : 1.0,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isTarget) ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                margin: const EdgeInsets.only(bottom: 3),
                decoration: BoxDecoration(
                  color: selected
                      ? selectedFg.withValues(alpha: 0.18)
                      : AppTheme.accent.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'Objetivo',
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    color: selected ? selectedFg : AppTheme.accent,
                  ),
                ),
              ),
            ],
            Text(
              rpeLabel,
              style: AppTheme.display(
                22,
                color: selected ? selectedFg : AppTheme.textPrimary,
              ).copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 1),
            Text(
              rirLabel,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: selected
                    ? selectedFg.withValues(alpha: 0.85)
                    : AppTheme.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
