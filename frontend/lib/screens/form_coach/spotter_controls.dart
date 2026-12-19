part of 'form_scanner_screen.dart';

class _SpotterAskSheet extends StatefulWidget {
  final String? hint;
  final List<String> quickQuestions;
  final ValueChanged<String> onSubmit;

  const _SpotterAskSheet({
    required this.hint,
    required this.quickQuestions,
    required this.onSubmit,
  });

  @override
  State<_SpotterAskSheet> createState() => _SpotterAskSheetState();
}

class _SpotterAskSheetState extends State<_SpotterAskSheet> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submitText() {
    final v = _controller.text.trim();
    if (v.isEmpty) return;
    widget.onSubmit(v);
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        8,
        20,
        MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.record_voice_over_rounded, color: brand.secondary),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Habla con tu Spotter IA',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                widget.hint ??
                    'Pregúntale sobre tu profundidad, espalda, velocidad, peso o di un comando ("pausa", "pon descanso de 90 segundos", "cambia a peso muerto").',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppTheme.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: widget.quickQuestions
                    .map(
                      (q) => ActionChip(
                        label: Text(q),
                        onPressed: () => widget.onSubmit(q),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      textInputAction: TextInputAction.send,
                      decoration: const InputDecoration(
                        hintText: 'Ej: ¿Estoy bajando bien o subo peso?',
                        isDense: true,
                      ),
                      onSubmitted: (value) {
                        if (value.trim().isEmpty) return;
                        widget.onSubmit(value.trim());
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: _submitText,
                    tooltip: 'Enviar pregunta',
                    icon: const Icon(Icons.send_rounded),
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

class _VoiceConversationCard extends StatelessWidget {
  final bool listening;
  final bool thinking;
  final String partialTranscript;
  final double soundLevel;
  final _SpotterTurn? turn;
  final VoidCallback? onReplay;
  final VoidCallback onDismiss;

  const _VoiceConversationCard({
    required this.listening,
    required this.thinking,
    required this.partialTranscript,
    required this.soundLevel,
    required this.turn,
    required this.onReplay,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      decoration: BoxDecoration(
        color: AppTheme.card.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: listening
              ? AppTheme.hot.withValues(alpha: 0.8)
              : AppTheme.accent.withValues(alpha: 0.55),
        ),
      ),
      child: listening
          ? Row(
              children: [
                const Icon(Icons.mic_rounded, color: AppTheme.hot, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'ESCUCHANDO TU VOZ…',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.hot,
                          letterSpacing: 0.8,
                        ),
                      ),
                      Text(
                        partialTranscript.isEmpty
                            ? 'Pregunta: "¿Cómo voy?", "¿Bajo el peso?", "Pon descanso de 90s"...'
                            : '"$partialTranscript"',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style:
                            const TextStyle(color: Colors.white, fontSize: 13),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                _SoundBars(level: soundLevel),
              ],
            )
          : thinking
              ? const Row(
                  children: [
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppTheme.accent,
                      ),
                    ),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Analizando tus ángulos y velocidad para responderte…',
                        style: TextStyle(color: Colors.white, fontSize: 12),
                      ),
                    ),
                  ],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 2),
                      child: Icon(
                        Icons.auto_awesome_rounded,
                        color: AppTheme.accent,
                        size: 18,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Tú: "${turn!.userText}"',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            turn!.coachReply,
                            maxLines: 4,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                              height: 1.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (onReplay != null)
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Repetir respuesta',
                        onPressed: onReplay,
                        icon: const Icon(
                          Icons.volume_up_rounded,
                          size: 18,
                          color: AppTheme.accent,
                        ),
                      ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Ocultar',
                      onPressed: onDismiss,
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
    );
  }
}

class _SoundBars extends StatelessWidget {
  final double level;
  const _SoundBars({required this.level});

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final norm = (level / 10.0).clamp(0.15, 1.0);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final factor in [0.55, 1.0, 0.72])
          AnimatedContainer(
            duration: disableAnimations
                ? Duration.zero
                : const Duration(milliseconds: 100),
            margin: const EdgeInsets.symmetric(horizontal: 1.5),
            width: 3.5,
            height: 8 + (16 * norm * factor),
            decoration: BoxDecoration(
              color: AppTheme.hot,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
      ],
    );
  }
}

class _HudIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool active;

  const _HudIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            // Keep active fill opaque so brand.onPrimary guarantees WCAG AA >= 4.5:1
            // over both dark gym backgrounds and bright camera frames.
            color: active
                ? brand.primary
                : Colors.black.withValues(alpha: 0.58),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: active
                  ? brand.secondary
                  : Colors.white.withValues(alpha: 0.18),
            ),
          ),
          child: Icon(
            icon,
            color: active ? brand.onPrimary : Colors.white,
            size: 20,
          ),
        ),
      ),
    );
  }
}

class _MiniPillButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool active;
  final Color activeColor;
  final VoidCallback onTap;

  const _MiniPillButton({
    super.key,
    required this.label,
    required this.icon,
    required this.active,
    required this.onTap,
    this.activeColor = AppTheme.accent,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: active
              ? activeColor.withValues(alpha: 0.25)
              : Colors.black.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: active ? activeColor : Colors.white.withValues(alpha: 0.22),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: active ? activeColor : Colors.white70),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: active ? Colors.white : Colors.white70,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  final String label;
  final String value;
  final String subtitle;
  final Color accent;

  const _MetricTile({
    required this.label,
    required this.value,
    required this.subtitle,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      decoration: BoxDecoration(
        color: AppTheme.card.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: AppTheme.textSecondary,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.display(25, color: accent),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 10, color: AppTheme.textSecondary),
          ),
        ],
      ),
    );
  }
}

/// Compact glassmorphic Live Tempo Pill (`3.1s ↓  0.3s ⏸  1.0s ↑`) highlighting
/// the currently active biomechanical rep phase.
class _LiveTempoPill extends StatelessWidget {
  final FormAnalysisSnapshot snapshot;

  const _LiveTempoPill({required this.snapshot});

  String _fmt(double? sec) {
    if (sec == null || sec <= 0.01) return '--';
    return '${sec.toStringAsFixed(1)}s';
  }

  @override
  Widget build(BuildContext context) {
    final phase = snapshot.phase;
    final eccActive = phase == RepPhase.eccentric;
    final pauseActive = phase == RepPhase.bottom;
    final concActive = phase == RepPhase.concentric;

    final eccVal = eccActive
        ? snapshot.currentPhaseElapsedSec
        : snapshot.lastEccentricSec;
    final pauseVal = pauseActive
        ? snapshot.currentPhaseElapsedSec
        : snapshot.lastPauseSec;
    final concVal = concActive
        ? snapshot.currentPhaseElapsedSec
        : snapshot.lastConcentricSec;

    Widget segment(String value, String arrow, bool active, Color activeColor) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
        decoration: BoxDecoration(
          color: active ? activeColor.withValues(alpha: 0.24) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          '$value $arrow',
          maxLines: 1,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: active ? FontWeight.w800 : FontWeight.w600,
            color: active ? activeColor : Colors.white.withValues(alpha: 0.78),
          ),
        ),
      );
    }

    return Container(
      key: const Key('spotter_live_tempo_pill'),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.64),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            segment(_fmt(eccVal), '↓', eccActive, AppTheme.accent),
            const SizedBox(width: 2),
            segment(_fmt(pauseVal), '⏸', pauseActive, AppTheme.warning),
            const SizedBox(width: 2),
            segment(_fmt(concVal), '↑', concActive, AppTheme.success),
          ],
        ),
      ),
    );
  }
}

/// Centered Bilateral L/R Symmetry HUD Bar (`L ━━●━━ R · 97%`) rendered when
/// both sides of the athlete are tracked with high confidence.
class _BilateralSymmetryBar extends StatelessWidget {
  final double symmetryPct;
  final double bias;

  const _BilateralSymmetryBar({
    required this.symmetryPct,
    required this.bias,
  });

  @override
  Widget build(BuildContext context) {
    final pct = symmetryPct.round().clamp(0, 100);
    final accent = pct >= 90
        ? AppTheme.success
        : pct >= 78
            ? AppTheme.warning
            : AppTheme.error;
    final clampedBias = bias.clamp(-1.0, 1.0);

    return Container(
      key: const Key('spotter_symmetry_hud_bar'),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.64),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accent.withValues(alpha: 0.45)),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'L',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                color: Colors.white70,
              ),
            ),
            const SizedBox(width: 5),
            SizedBox(
              width: 52,
              height: 12,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Container(
                    height: 3,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Container(
                    width: 1.5,
                    height: 8,
                    color: Colors.white.withValues(alpha: 0.45),
                  ),
                  Align(
                    alignment: Alignment(clampedBias, 0),
                    child: Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        color: accent,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 1.2),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 5),
            const Text(
              'R',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                color: Colors.white70,
              ),
            ),
            const SizedBox(width: 5),
            Text(
              '· $pct%',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                color: accent,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
