part of 'form_scanner_screen.dart';

/// Interactive Post-Set Pro Form Report Card featuring grade badge (`S/A/B/C`),
/// custom Form Score ring, tempo/symmetry/VBT metrics, anti-cheat demo banner,
/// and tap-to-inspect rep-by-rep bar breakdown.
class _PostSetReportSheet extends StatefulWidget {
  final String exerciseName;
  final FormScanResult result;
  final List<String> issues;
  final VoidCallback onNewSet;
  final VoidCallback onClose;

  const _PostSetReportSheet({
    required this.exerciseName,
    required this.result,
    required this.issues,
    required this.onNewSet,
    required this.onClose,
  });

  @override
  State<_PostSetReportSheet> createState() => _PostSetReportSheetState();
}

class _PostSetReportSheetState extends State<_PostSetReportSheet> {
  int _selectedRepIndex = 0;

  String get _grade {
    final score = widget.result.formScore;
    if (score >= 94) return 'S';
    if (score >= 86) return 'A';
    if (score >= 75) return 'B';
    return 'C';
  }

  Color get _gradeColor {
    switch (_grade) {
      case 'S':
        return AppTheme.accent;
      case 'A':
        return AppTheme.success;
      case 'B':
        return AppTheme.warning;
      default:
        return AppTheme.error;
    }
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final res = widget.result;
    final reps = res.repHistory;
    final safeIdx =
        reps.isEmpty ? 0 : _selectedRepIndex.clamp(0, reps.length - 1);
    final selectedRep = reps.isNotEmpty ? reps[safeIdx] : null;

    double? avgEcc;
    double? avgConc;
    double? avgSym;
    if (reps.isNotEmpty) {
      final eccs = reps.where((r) => r.eccentricSec > 0.05).map((r) => r.eccentricSec).toList();
      final concs = reps.where((r) => r.concentricSec > 0.05).map((r) => r.concentricSec).toList();
      final syms = reps.where((r) => r.symmetryPct != null).map((r) => r.symmetryPct!).toList();
      if (eccs.isNotEmpty) {
        avgEcc = eccs.reduce((a, b) => a + b) / eccs.length;
      }
      if (concs.isNotEmpty) {
        avgConc = concs.reduce((a, b) => a + b) / concs.length;
      }
      if (syms.isNotEmpty) {
        avgSym = syms.reduce((a, b) => a + b) / syms.length;
      }
    }

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.88,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header: Form Score Ring + Grade Badge + Exercise Title
              Row(
                children: [
                  SizedBox(
                    width: 58,
                    height: 58,
                    child: CustomPaint(
                      painter: _ScoreRingPainter(
                        progress: (res.formScore / 100.0).clamp(0.0, 1.0),
                        color: _gradeColor,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            '${res.formScore}',
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: _gradeColor,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          res.verified
                              ? 'Serie verificada ✓'
                              : res.isSimulated
                                  ? 'Resumen Demo IA'
                                  : 'Resumen de la serie',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${widget.exerciseName} · ${res.profile.shortLabel}',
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
                  const SizedBox(width: 8),
                  Container(
                    key: const Key('report_grade_badge'),
                    width: 44,
                    height: 44,
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: _gradeColor.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: _gradeColor.withValues(alpha: 0.78),
                        width: 1.5,
                      ),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        _grade,
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          color: _gradeColor,
                        ),
                      ),
                    ),
                  ),
                ],
              ),

              if (res.isSimulated) ...[
                const SizedBox(height: 12),
                Container(
                  key: const Key('report_demo_warning'),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  decoration: BoxDecoration(
                    color: AppTheme.warning.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppTheme.warning.withValues(alpha: 0.55),
                    ),
                  ),
                  child: const Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.shield_outlined,
                        size: 16,
                        color: AppTheme.warning,
                      ),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Demo · No verificable — Graba con cámara real para verificar tu serie y desbloquear XP bonus.',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: AppTheme.warning,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: _MetricTile(
                      label: 'REPS',
                      value: '${res.reps}',
                      subtitle: 'Completadas',
                      accent: brand.secondary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _MetricTile(
                      label: 'TÉCNICA',
                      value: '${res.formScore}%',
                      subtitle: res.verified
                          ? 'Verificada'
                          : res.isSimulated
                              ? 'Demo'
                              : 'Mejorable',
                      accent: res.formScore >= 85
                          ? AppTheme.success
                          : AppTheme.warning,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _MetricTile(
                      label: 'VBT / RIR',
                      value: res.avgVelocity > 0
                          ? res.avgVelocity.toStringAsFixed(2)
                          : '--',
                      subtitle: res.estimatedRir != null
                          ? 'm/s · RIR ~${res.estimatedRir}'
                          : 'm/s',
                      accent: brand.primary,
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 8),
              // Secondary Pro Telemetry Strip: Avg Tempo · Avg L/R Symmetry · Speed Loss
              Row(
                children: [
                  Expanded(
                    child: _CompactReportStat(
                      label: 'TEMPO MEDIO',
                      value: (avgEcc != null || avgConc != null)
                          ? '${avgEcc?.toStringAsFixed(1) ?? '--'}↓ · ${avgConc?.toStringAsFixed(1) ?? '--'}↑'
                          : '--',
                      accent: AppTheme.accent,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _CompactReportStat(
                      label: 'SIMETRÍA L/R',
                      value: avgSym != null ? '${avgSym.round()}%' : 'Perfil',
                      accent: (avgSym ?? 95) >= 90
                          ? AppTheme.success
                          : AppTheme.warning,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _CompactReportStat(
                      label: 'PÉRDIDA VBT',
                      value: '-${res.velocityLossPct.round()}%',
                      accent: res.velocityLossPct >= 25
                          ? AppTheme.warning
                          : AppTheme.success,
                    ),
                  ),
                ],
              ),

              if (reps.isNotEmpty) ...[
                const SizedBox(height: 14),
                Container(
                  key: const Key('report_rep_breakdown'),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'DESGLOSE POR REPETICIÓN',
                        style: AppTheme.label,
                      ),
                      const SizedBox(height: 8),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            for (int i = 0; i < reps.length; i++) ...[
                              _RepBarChip(
                                key: Key('report_rep_chip_${reps[i].repNumber}'),
                                rep: reps[i],
                                selected: i == safeIdx,
                                onTap: () =>
                                    setState(() => _selectedRepIndex = i),
                              ),
                              if (i < reps.length - 1) const SizedBox(width: 8),
                            ],
                          ],
                        ),
                      ),
                      if (selectedRep != null) ...[
                        const SizedBox(height: 10),
                        Container(
                          key: const Key('report_selected_rep_detail'),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: AppTheme.card,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: AppTheme.accent.withValues(alpha: 0.35),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 10,
                                runSpacing: 4,
                                children: [
                                  Text(
                                    'Rep ${selectedRep.repNumber} · ${selectedRep.score}%',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                  Text(
                                    'Ángulo ${selectedRep.minAngle.round()}°',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: AppTheme.accent,
                                    ),
                                  ),
                                  Text(
                                    '${selectedRep.eccentricSec.toStringAsFixed(1)}s↓ ${selectedRep.pauseSec.toStringAsFixed(1)}s⏸ ${selectedRep.concentricSec.toStringAsFixed(1)}s↑',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: AppTheme.textSecondary,
                                    ),
                                  ),
                                  if (selectedRep.velocityMs > 0)
                                    Text(
                                      '${selectedRep.velocityMs.toStringAsFixed(2)} m/s',
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        color: AppTheme.success,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  if (selectedRep.symmetryPct != null)
                                    Text(
                                      'L/R ${selectedRep.symmetryPct!.round()}%',
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        color: AppTheme.textSecondary,
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                selectedRep.flags.isEmpty
                                    ? '✓ Repetición limpia y controlada'
                                    : selectedRep.flags.join(' · '),
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: selectedRep.flags.isEmpty
                                      ? AppTheme.success
                                      : AppTheme.warning,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppTheme.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppTheme.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'DIAGNÓSTICO BIOMECÁNICO',
                      style: AppTheme.label,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      res.feedback,
                      style: const TextStyle(fontSize: 13.5, height: 1.35),
                    ),
                    if (widget.issues.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      ...widget.issues.map(
                        (item) => Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(
                                Icons.tips_and_updates_rounded,
                                size: 15,
                                color: AppTheme.warning,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  item,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppTheme.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: widget.onNewSet,
                      icon: const Icon(Icons.replay_rounded, size: 18),
                      label: const Text(
                        'Nueva serie',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: widget.onClose,
                      icon: const Icon(Icons.check_rounded, size: 18),
                      label: const Text(
                        'Guardar y cerrar',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CompactReportStat extends StatelessWidget {
  final String label;
  final String value;
  final Color accent;

  const _CompactReportStat({
    required this.label,
    required this.value,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
              color: AppTheme.textSecondary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: accent,
            ),
          ),
        ],
      ),
    );
  }
}

class _RepBarChip extends StatelessWidget {
  final RepReport rep;
  final bool selected;
  final VoidCallback onTap;

  const _RepBarChip({
    super.key,
    required this.rep,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = rep.score >= 88
        ? AppTheme.success
        : rep.score >= 75
            ? AppTheme.warning
            : AppTheme.error;
    final barHeight = (16.0 + (rep.score / 100.0) * 32.0).clamp(16.0, 48.0);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: 44,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? color.withValues(alpha: 0.2) : AppTheme.card,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? color : AppTheme.border,
            width: selected ? 1.5 : 1.0,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 48,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Container(
                  width: 14,
                  height: barHeight,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(5),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                'R${rep.repNumber}',
                maxLines: 1,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  color: selected ? Colors.white : AppTheme.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ScoreRingPainter extends CustomPainter {
  final double progress;
  final Color color;

  const _ScoreRingPainter({required this.progress, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.5, size.height * 0.5);
    final radius = math.min(size.width, size.height) * 0.5 - 4.0;
    final track = Paint()
      ..color = Colors.white.withValues(alpha: 0.12)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5.0;
    final arc = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 5.5;
    canvas.drawCircle(center, radius, track);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi * 0.5,
      2.0 * math.pi * progress,
      false,
      arc,
    );
  }

  @override
  bool shouldRepaint(covariant _ScoreRingPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}
