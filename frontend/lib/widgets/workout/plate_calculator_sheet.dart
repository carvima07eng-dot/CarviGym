import 'package:flutter/material.dart';
import '../../config/theme.dart';

class PlateBreakdown {
  final double barWeight;
  final double targetWeight;
  final List<double> platesPerSide;
  final double achievedWeight;
  final double remainder;

  const PlateBreakdown({
    required this.barWeight,
    required this.targetWeight,
    required this.platesPerSide,
    required this.achievedWeight,
    required this.remainder,
  });

  static const List<double> standardPlates = [25, 20, 15, 10, 5, 2.5, 1.25];

  static PlateBreakdown calculate(double targetWeight, {double barWeight = 20.0}) {
    final safeTarget = targetWeight.clamp(0.0, 600.0);
    if (safeTarget <= barWeight) {
      return PlateBreakdown(
        barWeight: barWeight,
        targetWeight: safeTarget,
        platesPerSide: const [],
        achievedWeight: barWeight,
        remainder: 0,
      );
    }

    double remainingPerSide = (safeTarget - barWeight) / 2.0;
    final plates = <double>[];
    for (final p in standardPlates) {
      while (remainingPerSide + 1e-6 >= p) {
        plates.add(p);
        remainingPerSide -= p;
      }
    }
    final perSideSum = plates.fold(0.0, (a, b) => a + b);
    final achieved = barWeight + perSideSum * 2.0;
    final rem = (safeTarget - achieved).abs();
    return PlateBreakdown(
      barWeight: barWeight,
      targetWeight: safeTarget,
      platesPerSide: plates,
      achievedWeight: achieved,
      remainder: rem < 0.01 ? 0.0 : rem,
    );
  }
}

Color plateColor(double kg) {
  if (kg >= 25) return const Color(0xFFE53935); // Rojo IWF
  if (kg >= 20) return const Color(0xFF1E88E5); // Azul IWF
  if (kg >= 15) return const Color(0xFFFDD835); // Amarillo IWF
  if (kg >= 10) return const Color(0xFF43A047); // Verde IWF
  if (kg >= 5) return const Color(0xFFECEFF1); // Blanco IWF
  if (kg >= 2.5) return const Color(0xFF37474F); // Negro/Grafito
  return const Color(0xFFB0BEC5); // Plata 1.25
}

double plateHeight(double kg) {
  if (kg >= 25) return 86;
  if (kg >= 20) return 82;
  if (kg >= 15) return 74;
  if (kg >= 10) return 66;
  if (kg >= 5) return 54;
  if (kg >= 2.5) return 44;
  return 36;
}

double plateWidth(double kg) {
  if (kg >= 25) return 18;
  if (kg >= 20) return 16;
  if (kg >= 15) return 14;
  if (kg >= 10) return 13;
  if (kg >= 5) return 11;
  return 9;
}

Future<double?> showPlateCalculatorSheet(
  BuildContext context, {
  required double initialWeight,
}) {
  return showModalBottomSheet<double>(
    context: context,
    isScrollControlled: true,
    builder: (_) => PlateCalculatorSheet(initialWeight: initialWeight),
  );
}

class PlateCalculatorSheet extends StatefulWidget {
  final double initialWeight;

  const PlateCalculatorSheet({super.key, required this.initialWeight});

  @override
  State<PlateCalculatorSheet> createState() => _PlateCalculatorSheetState();
}

class _PlateCalculatorSheetState extends State<PlateCalculatorSheet> {
  late double _target;
  double _barWeight = 20.0;

  @override
  void initState() {
    super.initState();
    _target = widget.initialWeight > 0 ? widget.initialWeight : 60.0;
  }

  static String _fmt(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

  void _adjust(double delta) {
    AppTheme.tap();
    setState(() => _target = (_target + delta).clamp(_barWeight, 600.0));
  }

  @override
  Widget build(BuildContext context) {
    final breakdown = PlateBreakdown.calculate(_target, barWeight: _barWeight);
    final grouped = <double, int>{};
    for (final p in breakdown.platesPerSide) {
      grouped[p] = (grouped[p] ?? 0) + 1;
    }

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          4,
          20,
          MediaQuery.of(context).viewInsets.bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.fitness_center_rounded, color: AppTheme.accent),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Calculadora visual de discos',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  flex: 0,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '${_fmt(breakdown.achievedWeight)} kg',
                      style: AppTheme.display(30, color: AppTheme.accent),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Bar weight selector
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final bar in const [(20.0, 'Barra 20 kg'), (15.0, 'Barra 15 kg'), (10.0, 'Barra EZ 10 kg')])
                  ChoiceChip(
                    label: Text(bar.$2),
                    selected: _barWeight == bar.$1,
                    onSelected: (_) {
                      AppTheme.tap();
                      setState(() {
                        _barWeight = bar.$1;
                        if (_target < _barWeight) _target = _barWeight;
                      });
                    },
                  ),
              ],
            ),
            const SizedBox(height: 16),

            // Visual Olympic barbell graphic
            Container(
              height: 112,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppTheme.border),
              ),
              child: _BarbellVisual(platesPerSide: breakdown.platesPerSide),
            ),
            const SizedBox(height: 14),

            // Per-side plate pills
            if (grouped.isEmpty)
              const Text(
                'Solo barra vacía (0 discos por lado)',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.textSecondary, fontSize: 13),
              )
            else
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final entry in grouped.entries)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: plateColor(entry.key).withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: plateColor(entry.key), width: 1.4),
                      ),
                      child: Text(
                        '${entry.value}× ${_fmt(entry.key)} kg / lado',
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
                      ),
                    ),
                ],
              ),
            if (breakdown.remainder > 0) ...[
              const SizedBox(height: 6),
              Text(
                'Peso más cercano con discos estándar: ${_fmt(breakdown.achievedWeight)} kg',
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppTheme.warning, fontSize: 11),
              ),
            ],
            const SizedBox(height: 16),

            // Quick +/- controls
            Row(
              children: [
                for (final delta in const [-10.0, -2.5, 2.5, 10.0])
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: OutlinedButton(
                        onPressed: () => _adjust(delta),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            delta > 0 ? '+${_fmt(delta)}' : _fmt(delta),
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),

            ElevatedButton.icon(
              onPressed: () => Navigator.of(context).pop(breakdown.achievedWeight),
              icon: const Icon(Icons.check_rounded),
              label: Text('Aplicar ${_fmt(breakdown.achievedWeight)} kg'),
            ),
          ],
        ),
      ),
    );
  }
}

class _BarbellVisual extends StatelessWidget {
  final List<double> platesPerSide;

  const _BarbellVisual({required this.platesPerSide});

  @override
  Widget build(BuildContext context) {
    final visible = platesPerSide.take(6).toList();
    final extraCount = platesPerSide.length - visible.length;

    return Stack(
      alignment: Alignment.center,
      children: [
        // Bar shaft
        Container(
          height: 10,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF607D8B), Color(0xFFCFD8DC), Color(0xFF607D8B)],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
            borderRadius: BorderRadius.circular(5),
          ),
        ),
        Row(
          children: [
            // Left sleeve plates (reversed so heaviest sits inside near collar)
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(width: 4),
                      if (extraCount > 0) _extraBadge(extraCount),
                      for (final kg in visible.reversed) _PlateChip(kg: kg),
                      _collar(),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 18),
            // Right sleeve plates
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _collar(),
                      for (final kg in visible) _PlateChip(kg: kg),
                      if (extraCount > 0) _extraBadge(extraCount),
                      const SizedBox(width: 4),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _extraBadge(int count) => Container(
        margin: const EdgeInsets.symmetric(horizontal: 2),
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
        decoration: BoxDecoration(
          color: AppTheme.cardHigh,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: AppTheme.accent.withValues(alpha: 0.7)),
        ),
        child: Text(
          '+$count',
          style: const TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w800,
            color: AppTheme.accent,
          ),
        ),
      );

  Widget _collar() => Container(
        width: 8,
        height: 22,
        margin: const EdgeInsets.symmetric(horizontal: 2),
        decoration: BoxDecoration(
          color: const Color(0xFF90A4AE),
          borderRadius: BorderRadius.circular(3),
        ),
      );
}

class _PlateChip extends StatelessWidget {
  final double kg;
  const _PlateChip({required this.kg});

  @override
  Widget build(BuildContext context) {
    final color = plateColor(kg);
    final isLight = kg == 5.0 || kg == 15.0 || kg == 1.25;
    return Container(
      width: plateWidth(kg),
      height: plateHeight(kg),
      margin: const EdgeInsets.symmetric(horizontal: 1.5),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: Colors.black.withValues(alpha: 0.45), width: 1),
        boxShadow: [
          BoxShadow(color: color.withValues(alpha: 0.35), blurRadius: 6),
        ],
      ),
      alignment: Alignment.center,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: RotatedBox(
          quarterTurns: 3,
          child: Text(
            kg == kg.roundToDouble()
                ? kg.toStringAsFixed(0)
                : (kg == 1.25 ? '1.25' : kg.toStringAsFixed(1)),
            style: TextStyle(
              fontSize: 8,
              fontWeight: FontWeight.w800,
              color: isLight ? Colors.black87 : Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}
