import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../config/app_prefs.dart';
import '../../config/theme.dart';
import '../ui/obsidian_modal.dart';

class RestPresetResult {
  final int seconds;
  const RestPresetResult(this.seconds);
}

const List<(int seconds, String label)> kRestPresets = [
  (0, 'Off'),
  (30, '30s'),
  (45, '45s'),
  (60, '60s'),
  (90, '90s'),
  (120, '2:00'),
  (150, '2:30'),
  (180, '3:00'),
  (240, '4:00'),
];

String formatRestPresetLabel(int seconds) {
  if (seconds <= 0) return 'Off';
  if (seconds < 120) return '${seconds}s';
  final m = seconds ~/ 60;
  final s = seconds % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

/// Opens the obsidian rest preset sheet (`Off · 30s · 45s · 60s · 90s · 2:00 · 2:30 · 3:00 · 4:00`)
/// plus the persisted `"Auto-iniciar tras serie"` switch.
Future<RestPresetResult?> showRestPresetSheet(
  BuildContext context, {
  required int currentSeconds,
  required String exerciseName,
}) {
  return showObsidianSheet<RestPresetResult>(
    context: context,
    maxWidth: 520,
    useRootNavigator: true,
    builder: (ctx) => _RestPresetContent(
      currentSeconds: currentSeconds,
      exerciseName: exerciseName,
    ),
  );
}

class _RestPresetContent extends ConsumerWidget {
  final int currentSeconds;
  final String exerciseName;

  const _RestPresetContent({
    required this.currentSeconds,
    required this.exerciseName,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final brand = BrandTheme.of(context);
    final autoStart = ref.watch(restAutoStartProvider);

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.timer_rounded, color: brand.secondary, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Tiempo de descanso',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                    Text(
                      exerciseName,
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
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final preset in kRestPresets)
                ChoiceChip(
                  key: Key('rest_preset_${preset.$1}'),
                  label: Text(preset.$2),
                  selected: currentSeconds == preset.$1,
                  onSelected: (_) {
                    AppTheme.tap();
                    Navigator.of(context).pop(RestPresetResult(preset.$1));
                  },
                ),
            ],
          ),
          const SizedBox(height: 12),
          Material(
            color: AppTheme.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: AppTheme.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: SwitchListTile(
              key: const Key('rest_auto_start_switch'),
              contentPadding: const EdgeInsets.symmetric(horizontal: 12),
              title: const Text(
                'Auto-iniciar tras serie',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
              ),
              subtitle: const Text(
                'Arranca el cronómetro al registrar cada serie efectiva',
                style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
              ),
              value: autoStart,
              activeTrackColor: brand.primary,
              onChanged: (v) {
                AppTheme.tap();
                ref.read(restAutoStartProvider.notifier).setEnabled(v);
              },
            ),
          ),
        ],
      ),
    );
  }
}
