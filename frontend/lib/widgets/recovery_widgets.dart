import 'package:flutter/material.dart';
import '../config/ranks.dart';
import '../config/theme.dart';
import '../models/recovery.dart';
import 'ui/ui.dart';

/// Red when fatigued, amber while recovering, green when fresh.
Color recoveryColor(int recovery) {
  if (recovery >= 85) return AppTheme.success;
  if (recovery >= 50) return Color.lerp(AppTheme.warning, AppTheme.success, (recovery - 50) / 35)!;
  return Color.lerp(AppTheme.error, AppTheme.warning, recovery / 50)!;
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

Future<void> showMuscleRecoverySheet(BuildContext context, String muscle, MuscleRecovery? r) =>
  showModalBottomSheet<void>(
    context: context, useRootNavigator: true,
    builder: (_) {
      final recovery = r?.recovery ?? 100;
      final color = recoveryColor(recovery);
      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(muscleName(muscle), style: AppTheme.display(34)),
            const SizedBox(height: 16),
            ProgressRing(value: recovery / 100, size: 120, stroke: 12,
              gradient: LinearGradient(colors: [color, Color.lerp(color, Colors.white, 0.25)!]),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('$recovery%', style: AppTheme.display(32)),
                Text('RECUPERADO', style: AppTheme.label.copyWith(fontSize: 9)),
              ])),
            const SizedBox(height: 16),
            Text(recoveryStatusLabel(r?.status ?? 'FRESH'),
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: color)),
            const SizedBox(height: 6),
            Text(
              r == null || r.lastTrainedAt == null
                ? 'Aún no has entrenado este músculo.'
                : '${freshInLabel(r.hoursUntilFresh)} · ${r.recentSets} series en las últimas 72 h',
              textAlign: TextAlign.center, style: const TextStyle(color: AppTheme.textSecondary)),
          ]),
        ),
      );
    },
  );

class RecoveryLegend extends StatelessWidget {
  const RecoveryLegend({super.key});

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.center,
    spacing: 16,
    runSpacing: 6,
    children: [
      _dot(AppTheme.error, 'Fatigado'),
      _dot(AppTheme.warning, 'Recuperando'),
      _dot(AppTheme.success, 'Listo'),
    ],
  );

  Widget _dot(Color c, String text) => Row(mainAxisSize: MainAxisSize.min, children: [
    Container(width: 10, height: 10, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
    const SizedBox(width: 6),
    Text(text, style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
  ]);
}
