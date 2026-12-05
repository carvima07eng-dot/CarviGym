import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';
import '../../config/app_prefs.dart';
import '../../config/theme.dart';
import '../../features/anatomy3d/anatomy_viewer_3d.dart';
import '../../widgets/ui/aurora_background.dart';
import '../../widgets/ui/ui.dart';

/// First-launch tutorial. Also reachable later from the profile ("Ver tutorial").
class WelcomeScreen extends StatefulWidget {
  final bool replay;
  const WelcomeScreen({super.key, this.replay = false});

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  final _page = PageController();
  int _index = 0;

  static const _slides = 5;

  @override
  void dispose() { _page.dispose(); super.dispose(); }

  Future<void> _finish(String route) async {
    await AppPrefs.markIntroSeen();
    if (mounted) context.go(route);
  }

  void _closeReplay() => context.canPop() ? context.pop() : context.go('/profile');

  void _next() {
    if (_index < _slides - 1) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _page.jumpToPage(_index + 1);
      } else {
        _page.nextPage(duration: 450.ms, curve: Curves.easeOutCubic);
      }
    } else {
      widget.replay ? _closeReplay() : _finish('/register');
    }
  }

  @override
  Widget build(BuildContext context) {
    final last = _index == _slides - 1;
    return Scaffold(
      body: AuroraBackground(
        child: SafeArea(
          child: ResponsiveContainer(
            maxWidth: 680,
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 12, 12, 0),
                child: Row(children: [
                  const GradientIcon(Icons.fitness_center, size: 26),
                  const SizedBox(width: 8),
                  Text('CARVIGYM', style: AppTheme.display(22)),
                  const Spacer(),
                  if (!last) TextButton(
                    onPressed: () => widget.replay ? _closeReplay() : _finish('/login'),
                    child: const Text('Saltar', style: TextStyle(color: AppTheme.textSecondary)),
                  ),
                ]),
              ),
              Expanded(child: PageView(
                controller: _page,
                onPageChanged: (i) { AppTheme.tap(); setState(() => _index = i); },
                children: [
                  _Slide(
                    active: _index == 0,
                    visual: const _SpotterVisual(),
                    title: 'Spotter IA:\nCámara y Voz Manos Libres',
                    text: 'Analiza tu técnica en tiempo real, cuenta repeticiones con VBT/RIR y controla el entreno con tu voz.',
                  ),
                  _Slide(
                    active: _index == 1,
                    visual: const _ClubB2bVisual(),
                    title: 'Clubs & Empresas B2B\nen un solo toque',
                    text: 'Accede con tu Pase QR, reserva clases, mide el aforo en vivo y compite en retos por departamentos.',
                  ),
                  _Slide(
                    active: _index == 2,
                    visual: const _WellnessVisual(),
                    title: 'Bienestar &\nRecuperación Inteligente',
                    text: 'Mapa muscular 3D en vivo, objetivos de proteína e hidratación y recomendaciones según tu descanso diario.',
                  ),
                  _Slide(
                    active: _index == 3,
                    visual: const _BossFightVisual(),
                    title: 'Boss Fight\nCooperativo Semanal',
                    text: 'Cada serie inflige daño al Boss de la comunidad. Los PRs activan críticos y la técnica verificada suma ×1,25.',
                  ),
                  _Slide(
                    active: _index == 4,
                    visual: const _AthleteCardVisual(),
                    title: 'Tu Carta 3D\nde Atleta Holográfica',
                    text: 'Sube de Bronce a Élite, mejora tus atributos FUE, VOL, CON y SIM y presume tu carta OVR en el feed.',
                  ),
                ],
              )),
              const SizedBox(height: 12),
              _Dots(count: _slides, index: _index),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
                child: GradientButton(
                  label: last ? (widget.replay ? 'Entendido' : 'Crear mi cuenta') : 'Siguiente',
                  icon: last ? Icons.rocket_launch_rounded : Icons.arrow_forward_rounded,
                  onPressed: _next,
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: last && !widget.replay
                    ? TextButton(
                        onPressed: () => _finish('/login'),
                        child: const Text(
                          'Ya tengo cuenta · Iniciar sesión',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _Slide extends StatelessWidget {
  final bool active;
  final Widget visual;
  final String title;
  final String text;
  const _Slide({required this.active, required this.visual, required this.title, required this.text});

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    Widget visualBox = FittedBox(
      fit: BoxFit.scaleDown,
      child: SizedBox(width: 340, child: visual),
    );
    Widget titleText = Text(title, textAlign: TextAlign.center, style: AppTheme.display(34));
    Widget bodyText = Text(
      text,
      textAlign: TextAlign.center,
      style: const TextStyle(color: AppTheme.textSecondary, fontSize: 14, height: 1.45),
    );
    if (!disableAnimations) {
      visualBox = visualBox
          .animate(target: active ? 1 : 0)
          .fadeIn(duration: 500.ms)
          .scale(begin: const Offset(0.88, 0.88), curve: Curves.easeOutBack);
      titleText = titleText
          .animate(target: active ? 1 : 0)
          .fadeIn(delay: 120.ms)
          .slideY(begin: 0.25, curve: Curves.easeOut);
      bodyText = bodyText
          .animate(target: active ? 1 : 0)
          .fadeIn(delay: 220.ms)
          .slideY(begin: 0.3, curve: Curves.easeOut);
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(children: [
        // Visuals are laid out at a fixed design width and scaled down to fit small screens.
        Expanded(
          flex: 5,
          child: Center(child: visualBox),
        ),
        const SizedBox(height: 8),
        Flexible(
          flex: 3,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              titleText,
              const SizedBox(height: 10),
              bodyText,
            ]),
          ),
        ),
      ]),
    );
  }
}

class _Dots extends StatelessWidget {
  final int count;
  final int index;
  const _Dots({required this.count, required this.index});

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    return Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      for (var i = 0; i < count; i++)
        AnimatedContainer(
          duration: disableAnimations ? Duration.zero : 300.ms,
          curve: Curves.easeOut,
          margin: const EdgeInsets.symmetric(horizontal: 4),
          width: i == index ? 28 : 8,
          height: 8,
          decoration: BoxDecoration(
            gradient: i == index ? brand.brandGradient : null,
            color: i == index ? null : AppTheme.border,
            borderRadius: BorderRadius.circular(8),
          ),
        ),
    ]);
  }
}

// ---- Slide visuals -------------------------------------------------------

class _SpotterVisual extends StatelessWidget {
  const _SpotterVisual();

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    return AppCard(
      glow: brand.secondary,
      padding: const EdgeInsets.all(20),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          const IconBadge(Icons.videocam_rounded, size: 42),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('SPOTTER IA · EN VIVO', style: AppTheme.label),
              Text('Sentadilla con barra', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ]),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              gradient: AppTheme.successGradient,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              '96% ✓',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: pickOnGradient(AppTheme.successGradient.colors),
              ),
            ),
          ),
        ]),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(child: _metricBox('REPS', '8', brand.secondary)),
          const SizedBox(width: 8),
          Expanded(child: _metricBox('VELOCIDAD', '0.62 m/s', brand.primary)),
          const SizedBox(width: 8),
          Expanded(child: _metricBox('RIR', '2', AppTheme.success)),
        ]),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: brand.primary.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: brand.primary.withValues(alpha: 0.5)),
          ),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(Icons.mic_rounded, size: 18, color: brand.secondary),
            const SizedBox(width: 8),
            const Flexible(
              child: Text(
                'Voz manos libres: "Serie completada"',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ),
          ]),
        ),
      ]),
    );
  }

  Widget _metricBox(String label, String value, Color color) => Container(
    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
    decoration: BoxDecoration(
      color: AppTheme.surface,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: color.withValues(alpha: 0.4)),
    ),
    child: Column(children: [
      FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: AppTheme.display(22, color: color))),
      const SizedBox(height: 2),
      Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.label.copyWith(fontSize: 9)),
    ]),
  );
}

class _ClubB2bVisual extends StatelessWidget {
  const _ClubB2bVisual();

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    return AppCard(
      glow: brand.primary,
      padding: const EdgeInsets.all(20),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              gradient: brand.brandGradient,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(
              Icons.qr_code_2_rounded,
              color: brand.onBrandGradient,
              size: 28,
            ),
          ),
          const SizedBox(width: 12),
          const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('PASE QR DE ACCESO', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.label),
            Text('CarviGym Club & B2B', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          ])),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: AppTheme.success.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Text('ACTIVO', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: AppTheme.success)),
          ),
        ]),
        const SizedBox(height: 16),
        _clubRow(Icons.groups_rounded, 'Aforo en directo', '34 / 80 socios', brand.secondary),
        const SizedBox(height: 8),
        _clubRow(Icons.event_available_rounded, 'HIIT & Fuerza · 19:00', 'Plaza reservada', AppTheme.success),
        const SizedBox(height: 8),
        _clubRow(Icons.emoji_events_rounded, 'Reto corporativo', 'Ingeniería #1', AppTheme.warning),
      ]),
    );
  }

  Widget _clubRow(IconData icon, String title, String trailing, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
    decoration: BoxDecoration(color: AppTheme.surface, borderRadius: BorderRadius.circular(12)),
    child: Row(children: [
      Icon(icon, size: 18, color: color),
      const SizedBox(width: 10),
      Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
      const SizedBox(width: 6),
      Flexible(child: Text(trailing, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color))),
    ]),
  );
}

class _WellnessVisual extends StatelessWidget {
  const _WellnessVisual();

  static const _demoRanks = <String, String>{
    'CHEST': 'GOLD_2',
    'SHOULDERS': 'SILVER_3',
    'BICEPS': 'PLATINUM_1',
    'TRICEPS': 'GOLD_1',
    'ABS': 'SILVER_1',
    'QUADRICEPS': 'DIAMOND',
    'LATS': 'GOLD_3',
    'BACK': 'SILVER_2',
    'LOWER_BACK': 'SILVER_3',
    'GLUTES': 'PLATINUM_3',
    'HAMSTRINGS': 'BRONZE_3',
    'TRAPS': 'SILVER_2',
    'FOREARMS': 'BRONZE_2',
    'CALVES': 'GOLD_1',
  };

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      AnatomyViewer3D.ranks(
        _demoRanks,
        height: 220,
        compact: true,
        autoRotate: !disableAnimations,
        showControls: false,
        interactive: false,
      ),
      const SizedBox(height: 12),
      Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
        _pill(Icons.bolt_rounded, 'Recuperación 88%', AppTheme.success),
        _pill(Icons.water_drop_rounded, '2,4 L Agua', brand.secondary),
        _pill(Icons.restaurant_rounded, '165 g Prot', AppTheme.warning),
      ]),
    ]);
  }

  Widget _pill(IconData icon, String label, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: AppTheme.card,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: color.withValues(alpha: 0.5)),
    ),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 14, color: color),
      const SizedBox(width: 5),
      Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color))),
    ]),
  );
}

class _BossFightVisual extends StatelessWidget {
  const _BossFightVisual();

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    Widget badge = Container(
      width: 72,
      height: 72,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: AppTheme.fireGradient,
        boxShadow: [BoxShadow(color: AppTheme.fire.withValues(alpha: 0.55), blurRadius: 24)],
      ),
      child: Icon(
        Icons.local_fire_department_rounded,
        color: pickOnGradient(AppTheme.fireGradient.colors),
        size: 40,
      ),
    );
    if (!disableAnimations) {
      badge = badge
          .animate(onPlay: (c) => c.repeat(reverse: true))
          .scaleXY(end: 1.07, duration: 800.ms);
    }
    return AppCard(
      glow: AppTheme.fire,
      padding: const EdgeInsets.all(20),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [AppTheme.fire.withValues(alpha: 0.25), AppTheme.card, AppTheme.hot.withValues(alpha: 0.18)],
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        badge,
        const SizedBox(height: 12),
        FittedBox(fit: BoxFit.scaleDown, child: Text('TITÁN DE HIERRO', style: AppTheme.display(28))),
        const SizedBox(height: 4),
        const Text('HP 18.400 / 50.000 · +250 XP', textAlign: TextAlign.center, style: TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
        const SizedBox(height: 10),
        AnimatedProgressBar(
          value: 0.37,
          height: 10,
          borderRadius: 8,
          gradient: LinearGradient(
            colors: AppTheme.fireGradient.colors,
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
          ),
          trackColor: AppTheme.surface,
        ),
        const SizedBox(height: 12),
        const Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 6, children: [
          _MiniTag('CRÍTICO PR +1.500', AppTheme.fire),
          _MiniTag('TÉCNICA ×1,25', AppTheme.success),
        ]),
      ]),
    );
  }
}

class _AthleteCardVisual extends StatelessWidget {
  const _AthleteCardVisual();

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    return Container(
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(colors: [const Color(0xFFFFE27A), brand.primary, brand.secondary, AppTheme.hot]),
        boxShadow: [BoxShadow(color: brand.primary.withValues(alpha: 0.4), blurRadius: 28)],
      ),
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF1D173A), Color(0xFF0E1328)],
          ),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('91', style: AppTheme.display(46, color: AppTheme.warning)),
                const Text('OVR · LIGA ÉLITE', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: AppTheme.textSecondary)),
              ]),
            ),
            const SizedBox(width: 8),
            const RankEmblem('ELITE', size: 48),
          ]),
          const SizedBox(height: 10),
          FittedBox(fit: BoxFit.scaleDown, child: Text('TU CARTA 3D', style: AppTheme.display(26))),
          Text('TITÁN DE FUERZA', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 1.4, color: brand.secondary)),
          const SizedBox(height: 14),
          Row(children: [
            _stat('FUE', '94', AppTheme.fire),
            _stat('VOL', '89', brand.primary),
            _stat('CON', '92', AppTheme.success),
            _stat('SIM', '88', brand.secondary),
          ]),
        ]),
      ),
    );
  }

  Widget _stat(String k, String v, Color c) => Expanded(
    child: Column(children: [
      FittedBox(fit: BoxFit.scaleDown, child: Text(v, style: AppTheme.display(22, color: c))),
      Text(k, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: AppTheme.textSecondary)),
    ]),
  );
}

class _MiniTag extends StatelessWidget {
  final String text;
  final Color color;
  const _MiniTag(this.text, this.color);

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.16),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: color.withValues(alpha: 0.5)),
    ),
    child: Text(text, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: color)),
  );
}
