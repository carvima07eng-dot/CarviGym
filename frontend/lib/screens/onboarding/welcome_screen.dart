import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';
import '../../config/app_prefs.dart';
import '../../config/ranks.dart';
import '../../config/theme.dart';
import '../../widgets/body_map.dart';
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

  static const _slides = 4;

  @override
  void dispose() { _page.dispose(); super.dispose(); }

  Future<void> _finish(String route) async {
    await AppPrefs.markIntroSeen();
    if (mounted) context.go(route);
  }

  void _next() {
    if (_index < _slides - 1) {
      _page.nextPage(duration: 450.ms, curve: Curves.easeOutCubic);
    } else {
      widget.replay ? context.pop() : _finish('/register');
    }
  }

  @override
  Widget build(BuildContext context) {
    final last = _index == _slides - 1;
    return Scaffold(
      body: AuroraBackground(child: SafeArea(child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 12, 0),
          child: Row(children: [
            const GradientIcon(Icons.fitness_center, size: 26),
            const SizedBox(width: 8),
            Text('CARVIGYM', style: AppTheme.display(22)),
            const Spacer(),
            if (!last) TextButton(
              onPressed: () => widget.replay ? context.pop() : _finish('/login'),
              child: const Text('Saltar', style: TextStyle(color: AppTheme.textSecondary))),
          ]),
        ),
        Expanded(child: PageView(
          controller: _page,
          onPageChanged: (i) { AppTheme.tap(); setState(() => _index = i); },
          children: [
            _Slide(active: _index == 0, visual: const _RanksVisual(),
              title: 'Convierte el gimnasio\nen un videojuego',
              text: 'Cada serie te da puntos. Sube de Bronce a Élite y desbloquea insignias por el camino.'),
            _Slide(active: _index == 1, visual: const _BodyVisual(),
              title: 'Cada músculo\ntiene su rango',
              text: 'Tu mapa corporal se ilumina según entrenas. Descubre tus puntos fuertes y lo que te falta equilibrar.'),
            _Slide(active: _index == 2, visual: const _WorkoutVisual(),
              title: 'Registra, supera,\nrepite',
              text: 'Te sugerimos el peso de cada serie, controlamos tu descanso y celebramos cada récord personal.'),
            _Slide(active: _index == 3, visual: const _SocialVisual(),
              title: 'Entrena con\ntu gente',
              text: 'Mantén la racha, compite en retos semanales y reta a tus amigos músculo a músculo.'),
          ],
        )),
        _Dots(count: _slides, index: _index),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 12),
          child: GradientButton(
            label: last ? (widget.replay ? 'Entendido' : 'Crear mi cuenta') : 'Siguiente',
            icon: last ? Icons.rocket_launch_rounded : Icons.arrow_forward_rounded,
            onPressed: _next),
        ),
        SizedBox(height: 44, child: last && !widget.replay
          ? TextButton(onPressed: () => _finish('/login'),
              child: const Text('Ya tengo cuenta · Iniciar sesión'))
          : null),
      ]))),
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
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 28),
    child: Column(children: [
      // Visuals are laid out at a fixed design width and scaled down to fit small screens.
      Expanded(child: Center(child: FittedBox(fit: BoxFit.scaleDown,
          child: SizedBox(width: 340, child: visual))
        .animate(target: active ? 1 : 0)
        .fadeIn(duration: 500.ms).scale(begin: const Offset(0.85, 0.85), curve: Curves.easeOutBack))),
      Text(title, textAlign: TextAlign.center, style: AppTheme.display(38))
        .animate(target: active ? 1 : 0).fadeIn(delay: 120.ms).slideY(begin: 0.25, curve: Curves.easeOut),
      const SizedBox(height: 14),
      Text(text, textAlign: TextAlign.center,
        style: const TextStyle(color: AppTheme.textSecondary, fontSize: 15, height: 1.5))
        .animate(target: active ? 1 : 0).fadeIn(delay: 220.ms).slideY(begin: 0.3, curve: Curves.easeOut),
    ]),
  );
}

class _Dots extends StatelessWidget {
  final int count;
  final int index;
  const _Dots({required this.count, required this.index});

  @override
  Widget build(BuildContext context) => Row(mainAxisAlignment: MainAxisAlignment.center, children: [
    for (var i = 0; i < count; i++)
      AnimatedContainer(
        duration: 300.ms, curve: Curves.easeOut,
        margin: const EdgeInsets.symmetric(horizontal: 4),
        width: i == index ? 28 : 8, height: 8,
        decoration: BoxDecoration(
          gradient: i == index ? AppTheme.brandGradient : null,
          color: i == index ? null : AppTheme.border,
          borderRadius: BorderRadius.circular(8)),
      ),
  ]);
}

// ---- Slide visuals -------------------------------------------------------

class _RanksVisual extends StatelessWidget {
  const _RanksVisual();

  @override
  Widget build(BuildContext context) {
    const codes = ['BRONZE_2', 'SILVER_3', 'GOLD_1', 'PLATINUM_2', 'DIAMOND', 'ELITE'];
    return Wrap(alignment: WrapAlignment.center, spacing: 18, runSpacing: 18, children: [
      for (var i = 0; i < codes.length; i++)
        Column(mainAxisSize: MainAxisSize.min, children: [
          RankEmblem(codes[i], size: 72),
          const SizedBox(height: 8),
          Text(RankInfo.of(codes[i]).label, style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
        ]).animate(onPlay: (c) => c.repeat(reverse: true))
          .moveY(begin: 0, end: -8, delay: (i * 180).ms, duration: 1400.ms, curve: Curves.easeInOut),
    ]);
  }
}

class _BodyVisual extends StatelessWidget {
  const _BodyVisual();

  @override
  Widget build(BuildContext context) => const BodyMap(height: 300, ranks: {
    'CHEST': 'GOLD_2', 'SHOULDERS': 'SILVER_3', 'BICEPS': 'PLATINUM_1', 'TRICEPS': 'GOLD_1',
    'ABS': 'SILVER_1', 'QUADRICEPS': 'DIAMOND', 'LATS': 'GOLD_3', 'BACK': 'SILVER_2',
    'GLUTES': 'PLATINUM_3', 'HAMSTRINGS': 'BRONZE_3', 'TRAPS': 'SILVER_2', 'FOREARMS': 'BRONZE_2',
  });
}

class _WorkoutVisual extends StatelessWidget {
  const _WorkoutVisual();

  @override
  Widget build(BuildContext context) => AppCard(
    padding: const EdgeInsets.all(20),
    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        const IconBadge(Icons.fitness_center, size: 40),
        const SizedBox(width: 12),
        const Expanded(child: Text('Press Banca', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700))),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(gradient: AppTheme.fireGradient, borderRadius: BorderRadius.circular(20)),
          child: const Text('NUEVO PR', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
        ).animate(onPlay: (c) => c.repeat(reverse: true)).scaleXY(end: 1.08, duration: 700.ms),
      ]),
      const SizedBox(height: 16),
      for (final (i, row) in const [('80 kg', '10'), ('90 kg', '8'), ('100 kg', '6')].indexed)
        Padding(padding: const EdgeInsets.only(bottom: 10), child: Row(children: [
          Text('${i + 1}', style: AppTheme.display(20, color: AppTheme.textMuted)),
          const SizedBox(width: 16),
          Expanded(child: Text('${row.$1} × ${row.$2}', style: const TextStyle(fontSize: 16))),
          const Icon(Icons.check_circle_rounded, color: AppTheme.success),
        ]).animate().fadeIn(delay: (200 + i * 250).ms).slideX(begin: 0.2)),
      const Divider(height: 20),
      const Row(children: [
        Icon(Icons.lightbulb_outline_rounded, color: AppTheme.warning, size: 18),
        SizedBox(width: 8),
        Text('Siguiente serie sugerida: 102,5 kg × 6',
          style: TextStyle(color: AppTheme.textSecondary, fontSize: 13)),
      ]),
    ]),
  );
}

class _SocialVisual extends StatelessWidget {
  const _SocialVisual();

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
    Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      _avatar('A', const [Color(0xFF7C5CFF), Color(0xFF00D9FF)], crown: true),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 18),
        child: Text('VS', style: AppTheme.display(34, color: AppTheme.textMuted))),
      _avatar('L', const [Color(0xFFFF4D8D), Color(0xFFFF8A00)]),
    ]),
    const SizedBox(height: 28),
    Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      decoration: BoxDecoration(color: AppTheme.card, borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.fire.withValues(alpha: 0.5))),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        const GradientIcon(Icons.local_fire_department_rounded, size: 34, gradient: AppTheme.fireGradient)
          .animate(onPlay: (c) => c.repeat(reverse: true)).scaleXY(end: 1.15, duration: 600.ms),
        const SizedBox(width: 10),
        Text('12', style: AppTheme.display(34)),
        const SizedBox(width: 6),
        const Text('días de racha', style: TextStyle(color: AppTheme.textSecondary)),
      ]),
    ),
  ]);

  Widget _avatar(String letter, List<Color> colors, {bool crown = false}) => Column(children: [
    SizedBox(height: 30, child: crown
      ? const Icon(Icons.emoji_events_rounded, color: AppTheme.warning, size: 30)
          .animate(onPlay: (c) => c.repeat(reverse: true)).moveY(end: -4, duration: 800.ms)
      : null),
    Container(width: 92, height: 92,
      decoration: BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: colors),
        boxShadow: [BoxShadow(color: colors.first.withValues(alpha: 0.45), blurRadius: 24)]),
      alignment: Alignment.center,
      child: Text(letter, style: AppTheme.display(40))),
  ]);
}
