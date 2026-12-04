import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/ranks.dart';
import '../../config/theme.dart';
import '../../models/wrapped.dart';
import '../../providers/social_provider.dart';
import '../../providers/stats_provider.dart';
import '../../repositories/api_client.dart';
import '../../repositories/social_repository.dart';
import '../../widgets/exercise_photo.dart';
import '../../widgets/ui/ui.dart';

const monthNamesEs = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto',
  'septiembre', 'octubre', 'noviembre', 'diciembre'];

const _dayNames = {
  'MONDAY': 'lunes', 'TUESDAY': 'martes', 'WEDNESDAY': 'miércoles', 'THURSDAY': 'jueves',
  'FRIDAY': 'viernes', 'SATURDAY': 'sábados', 'SUNDAY': 'domingos',
};

const _times = {
  'MORNING': ('Mañanas', Icons.wb_sunny_rounded),
  'AFTERNOON': ('Tardes', Icons.light_mode_rounded),
  'EVENING': ('Últimas horas de la tarde', Icons.wb_twilight_rounded),
  'NIGHT': ('Noches', Icons.nightlight_round),
};

String _weight(double kg) => kg >= 1000 ? '${(kg / 1000).toStringAsFixed(1)} t' : '${kg.toStringAsFixed(0)} kg';

/// Volume told as something easier to picture.
(String, IconData) _equivalence(double kg) {
  const units = [
    (6000.0, 'elefante', 'elefantes', Icons.pets_rounded),
    (1500.0, 'coche', 'coches', Icons.directions_car_rounded),
    (300.0, 'piano', 'pianos', Icons.piano_rounded),
    (75.0, 'persona', 'personas', Icons.person_rounded),
  ];
  for (final (unit, one, many, icon) in units) {
    final n = kg / unit;
    if (n >= 1) {
      final text = n >= 10 ? n.toStringAsFixed(0) : n.toStringAsFixed(1).replaceAll('.0', '');
      return ('Es como levantar $text ${n < 1.05 ? one : many}', icon);
    }
  }
  return ('Cada kilo cuenta: el mes que viene, más', Icons.trending_up_rounded);
}

IconData _archetypeIcon(String archetype) => switch (archetype) {
  'Imparable' => Icons.rocket_launch_rounded,
  'Bestia de fuerza' => Icons.fitness_center_rounded,
  'Máquina de volumen' => Icons.stacked_bar_chart_rounded,
  'El Madrugador' => Icons.wb_sunny_rounded,
  'Búho nocturno' => Icons.nightlight_round,
  'Atleta completo' => Icons.accessibility_new_rounded,
  'En pausa' => Icons.pause_circle_filled_rounded,
  _ => Icons.construction_rounded,
};

class WrappedScreen extends ConsumerWidget {
  final int year;
  final int month;
  const WrappedScreen({super.key, required this.year, required this.month});

  void _close(BuildContext context) => context.canPop() ? context.pop() : context.go('/');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(wrappedProvider((year: year, month: month)));
    return Scaffold(
      backgroundColor: Colors.black,
      body: data.when(
        loading: () => const _Frame(colors: [Color(0xFF2A1F6B), Color(0xFF7C5CFF)],
          child: Center(child: CircularProgressIndicator(color: Colors.white))),
        error: (e, _) => _Frame(colors: const [AppTheme.surface, AppTheme.card], child: Column(
          mainAxisAlignment: MainAxisAlignment.center, children: [
            ErrorState(apiErrorMessage(e), onRetry: () => ref.invalidate(wrappedProvider((year: year, month: month)))),
            TextButton(onPressed: () => _close(context), child: const Text('Cerrar')),
          ])),
        data: (w) => _Stories(wrapped: w, onClose: () => _close(context)),
      ),
    );
  }
}

class _Stories extends ConsumerStatefulWidget {
  final Wrapped wrapped;
  final VoidCallback onClose;
  const _Stories({required this.wrapped, required this.onClose});

  @override
  ConsumerState<_Stories> createState() => _StoriesState();
}

class _StoriesState extends ConsumerState<_Stories> with SingleTickerProviderStateMixin {
  late List<WidgetBuilder> _slides = _buildSlides();
  late final AnimationController _timer = AnimationController(vsync: this, duration: const Duration(seconds: 6))
    ..addStatusListener((s) { if (s == AnimationStatus.completed) _next(); })
    ..forward();
  int _index = 0;
  bool _shared = false;
  bool _sharing = false;

  @override
  void didUpdateWidget(covariant _Stories oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.wrapped != oldWidget.wrapped) {
      _slides = _buildSlides();
      if (_index >= _slides.length) _index = _slides.length - 1;
    }
  }

  @override
  void dispose() { _timer.dispose(); super.dispose(); }

  void _go(int i) {
    if (i < 0 || i >= _slides.length) return;
    AppTheme.tap();
    setState(() => _index = i);
    _timer.forward(from: 0);
  }

  void _next() {
    if (_index < _slides.length - 1) _go(_index + 1);
  }

  Future<void> _share() async {
    final w = widget.wrapped;
    setState(() => _sharing = true);
    try {
      await ref.read(socialRepositoryProvider).createPost(content:
        'Mi ${w.monthLabel} en CarviGym Wrapped: ${w.workouts} entrenos · ${_weight(w.volume)} levantados · '
        '${w.records.length} ${w.records.length == 1 ? 'récord' : 'récords'} · Perfil: ${w.archetype}.');
      if (!mounted) return;
      ref.invalidate(feedProvider(0));
      AppTheme.celebrate();
      setState(() => _shared = true);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
    }
    if (mounted) setState(() => _sharing = false);
  }

  List<WidgetBuilder> _buildSlides() {
    final w = widget.wrapped;
    if (w.workouts == 0) return [_intro, _archetype, _summary];
    return [
      _intro, _workouts, _volume,
      if (w.topExercise != null) _topExercise,
      if (w.topMuscles.isNotEmpty) _muscles,
      _records, _habits, _percentile, _archetype, _summary,
    ];
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _go(_index - 1),
      const SingleActivator(LogicalKeyboardKey.arrowRight): _next,
      const SingleActivator(LogicalKeyboardKey.escape): widget.onClose,
    },
    child: Focus(
      autofocus: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) {
          final width = MediaQuery.sizeOf(context).width;
          d.localPosition.dx < width * 0.3 ? _go(_index - 1) : _next();
        },
        onLongPressStart: (_) => _timer.stop(),
        onLongPressEnd: (_) => _timer.forward(),
        child: Stack(children: [
          Positioned.fill(child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 450),
            transitionBuilder: (child, anim) => FadeTransition(opacity: anim,
              child: ScaleTransition(scale: Tween(begin: 1.04, end: 1.0).animate(anim), child: child)),
            child: KeyedSubtree(key: ValueKey(_index), child: Builder(builder: _slides[_index])),
          )),
          SafeArea(child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 4, 0),
            child: Column(children: [
              Row(children: [
                for (var i = 0; i < _slides.length; i++)
                  Expanded(child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: ClipRRect(borderRadius: BorderRadius.circular(2), child: SizedBox(height: 3,
                      child: AnimatedBuilder(animation: _timer, builder: (_, __) => LinearProgressIndicator(
                        value: i < _index ? 1 : i == _index ? _timer.value : 0,
                        backgroundColor: Colors.white24, color: Colors.white)))),
                  )),
                const SizedBox(width: 8),
              ]),
              Row(children: [
                const SizedBox(width: 4),
                Text('CARVIGYM WRAPPED', style: AppTheme.label.copyWith(color: Colors.white70)),
                const Spacer(),
                IconButton(
                  tooltip: 'Cerrar',
                  onPressed: widget.onClose,
                  icon: const Icon(Icons.close_rounded, color: Colors.white),
                ),
              ]),
            ]),
          )),
        ]),
      ),
    ),
  );

  // ------------------------------------------------------------------ slides

  Widget _intro(BuildContext context) {
    final w = widget.wrapped;
    return _Frame(colors: const [Color(0xFF3B1E9E), Color(0xFFFF4D8D)], child: Column(
      mainAxisAlignment: MainAxisAlignment.center, children: [
        Text('TU', style: AppTheme.display(34, color: Colors.white70)).animate().fadeIn().slideY(begin: 0.4),
        FittedBox(child: Text(w.monthName.toUpperCase(), style: AppTheme.display(92)))
          .animate().fadeIn(delay: 200.ms).scale(begin: const Offset(0.6, 0.6), curve: Curves.easeOutBack),
        Text('EN CARVIGYM', style: AppTheme.display(40)).animate().fadeIn(delay: 450.ms).slideY(begin: 0.4),
        const SizedBox(height: 10),
        Text('${w.year}', style: AppTheme.display(24, color: Colors.white60)).animate().fadeIn(delay: 650.ms),
        const SizedBox(height: 60),
        const Text('Toca para empezar', style: TextStyle(color: Colors.white70))
          .animate(onPlay: (c) => c.repeat(reverse: true)).fadeIn(delay: 900.ms, duration: 900.ms),
      ]));
  }

  Widget _workouts(BuildContext context) {
    final w = widget.wrapped;
    return _Frame(colors: const [Color(0xFF0B1E4A), Color(0xFF00A3FF)], child: Column(
      mainAxisAlignment: MainAxisAlignment.center, children: [
        const _Kicker('Este mes entrenaste'),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: AnimatedCount(w.workouts.toDouble(), style: AppTheme.display(150)),
        ).animate().scale(begin: const Offset(0.5, 0.5), curve: Curves.easeOutBack, duration: 700.ms),
        Text(w.workouts == 1 ? 'VEZ' : 'VECES', style: AppTheme.display(36)),
        const SizedBox(height: 30),
        Wrap(spacing: 10, runSpacing: 10, alignment: WrapAlignment.center, children: [
          _Pill(Icons.calendar_month_rounded, '${w.activeDays} ${w.activeDays == 1 ? 'día activo' : 'días activos'}'),
          _Pill(Icons.timer_rounded, '${w.minutes ~/ 60} h ${w.minutes % 60} min'),
          _Pill(Icons.repeat_rounded, '${w.sets} series · ${w.reps} reps'),
        ]).animate().fadeIn(delay: 700.ms).slideY(begin: 0.3),
      ]));
  }

  Widget _volume(BuildContext context) {
    final w = widget.wrapped;
    final (text, icon) = _equivalence(w.volume);
    final change = w.volumeChangePct;
    final prevMonth = monthNamesEs[(w.month + 10) % 12];
    return _Frame(colors: const [Color(0xFF3A0CA3), Color(0xFFFF8A00)], child: Column(
      mainAxisAlignment: MainAxisAlignment.center, children: [
        const _Kicker('Levantaste en total'),
        FittedBox(child: AnimatedCount(w.volume >= 1000 ? w.volume / 1000 : w.volume,
          decimals: w.volume >= 1000 ? 1 : 0, suffix: w.volume >= 1000 ? ' t' : ' kg',
          style: AppTheme.display(110))),
        const SizedBox(height: 24),
        Icon(icon, size: 64, color: Colors.white)
          .animate().scale(delay: 600.ms, duration: 600.ms, curve: Curves.elasticOut),
        const SizedBox(height: 10),
        Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700))
          .animate().fadeIn(delay: 800.ms),
        if (change != null) ...[
          const SizedBox(height: 24),
          _Pill(change >= 0 ? Icons.trending_up_rounded : Icons.trending_down_rounded,
            '${change >= 0 ? '+' : ''}$change % que en $prevMonth',
            color: change >= 0 ? AppTheme.success : AppTheme.error)
            .animate().fadeIn(delay: 1100.ms).slideY(begin: 0.4),
        ],
      ]));
  }

  Widget _topExercise(BuildContext context) {
    final w = widget.wrapped;
    return _Frame(colors: const [Color(0xFF052E25), Color(0xFF16A37A)], child: Column(
      mainAxisAlignment: MainAxisAlignment.center, children: [
        const _Kicker('Tu ejercicio estrella'),
        const SizedBox(height: 16),
        Container(
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(30),
            boxShadow: [BoxShadow(color: AppTheme.success.withValues(alpha: 0.5), blurRadius: 40)]),
          child: ExercisePhoto(w.topExercise!, width: 280, height: 210, radius: 30, animate: true, shade: false),
        ).animate().scale(begin: const Offset(0.8, 0.8), curve: Curves.easeOutBack, duration: 700.ms),
        const SizedBox(height: 24),
        Text(w.topExercise!, textAlign: TextAlign.center, style: AppTheme.display(46))
          .animate().fadeIn(delay: 400.ms).slideY(begin: 0.3),
        const SizedBox(height: 8),
        Text('${w.topExerciseSets} series · ${_weight(w.topExerciseVolume)} movidos',
          style: const TextStyle(fontSize: 17, color: Colors.white70)).animate().fadeIn(delay: 650.ms),
      ]));
  }

  Widget _muscles(BuildContext context) {
    final w = widget.wrapped;
    final max = w.topMuscles.first.sets;
    return _Frame(colors: const [Color(0xFF1B1464), Color(0xFF0097B2)], child: Column(
      mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const _Kicker('Los músculos que más trabajaste'),
        const SizedBox(height: 24),
        for (final (i, m) in w.topMuscles.indexed) Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text('${i + 1}. ${muscleName(m.muscleGroup)}', style: AppTheme.display(28)),
              const Spacer(),
              Text('${m.sets} series', style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w600)),
            ]),
            const SizedBox(height: 6),
            ClipRRect(borderRadius: BorderRadius.circular(8), child: SizedBox(height: 14,
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: max > 0 ? (m.sets / max).clamp(0.0, 1.0) : 0.0),
                duration: Duration(milliseconds: 900 + 150 * i), curve: Curves.easeOutCubic,
                builder: (_, v, __) => Stack(children: [
                  Container(color: Colors.white12),
                  FractionallySizedBox(widthFactor: v, child: Container(
                    decoration: const BoxDecoration(gradient: LinearGradient(colors: [Colors.white, AppTheme.accent])))),
                ]),
              ))),
          ]),
        ).animate().fadeIn(delay: (150 * i).ms).slideX(begin: -0.15),
      ]));
  }

  Widget _records(BuildContext context) {
    final w = widget.wrapped;
    return _Frame(colors: const [Color(0xFF4A1500), Color(0xFFE09A00)], child: Column(
      mainAxisAlignment: MainAxisAlignment.center, children: [
        const Icon(Icons.emoji_events_rounded, size: 84, color: Color(0xFFFFE27A))
          .animate().scale(duration: 800.ms, curve: Curves.elasticOut)
          .then().shimmer(duration: 1200.ms, color: Colors.white),
        const SizedBox(height: 12),
        if (w.records.isEmpty) ...[
          Text('Sin récords nuevos', style: AppTheme.display(46)),
          const SizedBox(height: 8),
          const Text('Los récords llegan con constancia. El mes que viene caen.',
            textAlign: TextAlign.center, style: TextStyle(fontSize: 17, color: Colors.white70)),
        ] else ...[
          AnimatedCount(w.records.length.toDouble(), style: AppTheme.display(110)),
          Text(w.records.length == 1 ? 'RÉCORD PERSONAL' : 'RÉCORDS PERSONALES', style: AppTheme.display(30)),
          const SizedBox(height: 24),
          for (final (i, r) in w.records.take(4).indexed) Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(16)),
            child: Row(children: [
              Expanded(child: Text(r.exerciseName, style: const TextStyle(fontWeight: FontWeight.w700))),
              Text('${r.previous.toStringAsFixed(1)} → ', style: const TextStyle(color: Colors.white60)),
              Text('${r.oneRM.toStringAsFixed(1)} kg', style: AppTheme.display(20, color: const Color(0xFFFFE27A))),
            ]),
          ).animate().fadeIn(delay: (500 + 150 * i).ms).slideX(begin: 0.2),
        ],
      ]));
  }

  Widget _habits(BuildContext context) {
    final w = widget.wrapped;
    final time = _times[w.favoriteTime];
    return _Frame(colors: const [Color(0xFF0F0C29), Color(0xFF5B3FE0)], child: Column(
      mainAxisAlignment: MainAxisAlignment.center, children: [
        if (w.favoriteDay != null) ...[
          const _Kicker('Tu día favorito para entrenar'),
          Text('LOS ${(_dayNames[w.favoriteDay] ?? '').toUpperCase()}', textAlign: TextAlign.center,
            style: AppTheme.display(60)).animate().fadeIn().scale(begin: const Offset(0.8, 0.8)),
          const SizedBox(height: 36),
        ],
        if (time != null) ...[
          Icon(time.$2, size: 56, color: AppTheme.warning).animate().fadeIn(delay: 400.ms).rotate(begin: -0.1),
          const SizedBox(height: 8),
          const _Kicker('Tu momento'),
          Text(time.$1, textAlign: TextAlign.center, style: AppTheme.display(40)).animate().fadeIn(delay: 550.ms),
          const SizedBox(height: 36),
        ],
        Wrap(spacing: 10, runSpacing: 10, alignment: WrapAlignment.center, children: [
          _Pill(Icons.hourglass_bottom_rounded, 'Entreno más largo: ${w.longestWorkoutMinutes} min'),
          _Pill(Icons.local_fire_department_rounded, 'Mejor racha: ${w.longestStreak} días'),
        ]).animate().fadeIn(delay: 800.ms),
      ]));
  }

  Widget _percentile(BuildContext context) {
    final w = widget.wrapped;
    return _Frame(colors: const [Color(0xFF2B0A3D), Color(0xFFFF4D8D)], child: Column(
      mainAxisAlignment: MainAxisAlignment.center, children: [
        const _Kicker('Moviste más volumen que el'),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: AnimatedCount(w.volumePercentile.toDouble(), suffix: '%', style: AppTheme.display(140)),
        ).animate().scale(begin: const Offset(0.5, 0.5), curve: Curves.easeOutBack, duration: 700.ms),
        const Text('de los atletas de CarviGym este mes', textAlign: TextAlign.center,
          style: TextStyle(fontSize: 18, color: Colors.white70)),
        const SizedBox(height: 40),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
          decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(22)),
          child: FittedBox(fit: BoxFit.scaleDown, child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.bolt_rounded, color: AppTheme.accent, size: 34),
            const SizedBox(width: 8),
            Text('+${w.xpEarned} XP', style: AppTheme.display(34)),
            const SizedBox(width: 16),
            Text('NIVEL ${w.level}', style: AppTheme.label.copyWith(color: AppTheme.accent, fontSize: 14)),
          ])),
        ).animate().fadeIn(delay: 800.ms).slideY(begin: 0.3),
      ]));
  }

  Widget _archetype(BuildContext context) {
    final w = widget.wrapped;
    return _Frame(colors: const [Color(0xFF5B3FE0), Color(0xFF00B4D8)], child: Column(
      mainAxisAlignment: MainAxisAlignment.center, children: [
        const _Kicker('Tu perfil del mes'),
        const SizedBox(height: 20),
        Container(
          width: 170, height: 170,
          decoration: BoxDecoration(shape: BoxShape.circle,
            gradient: const LinearGradient(colors: [Colors.white, Color(0xFFB9F3FF)]),
            boxShadow: [BoxShadow(color: Colors.white.withValues(alpha: 0.5), blurRadius: 60)]),
          child: Icon(_archetypeIcon(w.archetype), size: 86, color: AppTheme.primaryDark),
        ).animate().scale(duration: 900.ms, curve: Curves.elasticOut)
          .then().shimmer(duration: 1400.ms, color: AppTheme.accent),
        const SizedBox(height: 28),
        Text(w.archetype.toUpperCase(), textAlign: TextAlign.center, style: AppTheme.display(54))
          .animate().fadeIn(delay: 500.ms).slideY(begin: 0.3),
        const SizedBox(height: 10),
        Text(w.archetypeDescription, textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 18, color: Colors.white, height: 1.4))
          .animate().fadeIn(delay: 800.ms),
      ]));
  }

  Widget _summary(BuildContext context) {
    final w = widget.wrapped;
    return _Frame(colors: const [Color(0xFF0A0A12), Color(0xFF1A1A2A)], child: Column(
      mainAxisAlignment: MainAxisAlignment.center, children: [
        Container(
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(28), gradient: AppTheme.brandGradient,
            boxShadow: [BoxShadow(color: AppTheme.primary.withValues(alpha: 0.4), blurRadius: 40)]),
          child: Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(color: AppTheme.surface, borderRadius: BorderRadius.circular(26)),
            child: Column(children: [
              Text('MI ${w.monthLabel.toUpperCase()}', style: AppTheme.label.copyWith(color: AppTheme.accent)),
              const SizedBox(height: 4),
              Text(w.archetype, style: AppTheme.display(40)),
              const SizedBox(height: 18),
              Row(children: [
                _stat('${w.workouts}', 'ENTRENOS'),
                _stat('${(w.minutes / 60).toStringAsFixed(1)} h', 'TIEMPO'),
                _stat(_weight(w.volume), 'VOLUMEN'),
              ]),
              const SizedBox(height: 14),
              Row(children: [
                _stat('${w.sets}', 'SERIES'),
                _stat('${w.records.length}', 'RÉCORDS'),
                _stat('+${w.xpEarned}', 'XP'),
              ]),
              if (w.topExercise != null) ...[
                const Divider(height: 30, color: AppTheme.border),
                Row(children: [
                  ExercisePhoto(w.topExercise!, width: 48, height: 48, radius: 12, shade: false),
                  const SizedBox(width: 12),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('EJERCICIO ESTRELLA', style: AppTheme.label.copyWith(fontSize: 9)),
                    Text(w.topExercise!, style: const TextStyle(fontWeight: FontWeight.w700)),
                  ])),
                ]),
              ],
            ]),
          ),
        ).animate().fadeIn().scale(begin: const Offset(0.9, 0.9), curve: Curves.easeOutBack),
        const SizedBox(height: 26),
        if (w.workouts > 0) GradientButton(
          label: _shared ? 'Compartido en tu feed' : 'Compartir en el feed',
          icon: _shared ? Icons.check_rounded : Icons.ios_share_rounded,
          loading: _sharing,
          onPressed: _shared ? null : _share),
        const SizedBox(height: 8),
        TextButton(onPressed: widget.onClose, child: const Text('Cerrar')),
      ]));
  }

  Widget _stat(String value, String label) => Expanded(child: Column(children: [
    FittedBox(child: Text(value, style: AppTheme.display(28))),
    Text(label, style: AppTheme.label.copyWith(fontSize: 9)),
  ]));
}

/// Full-screen gradient backdrop with soft light blobs.
class _Frame extends StatelessWidget {
  final List<Color> colors;
  final Widget child;
  const _Frame({required this.colors, required this.child});

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(gradient: LinearGradient(colors: colors,
      begin: Alignment.topLeft, end: Alignment.bottomRight)),
    child: Stack(children: [
      Positioned(top: -80, right: -60, child: _blob(260, Colors.white.withValues(alpha: 0.10))),
      Positioned(bottom: -100, left: -80, child: _blob(320, Colors.black.withValues(alpha: 0.18))),
      SafeArea(child: Padding(
        padding: const EdgeInsets.fromLTRB(28, 70, 28, 28),
        child: Center(child: SingleChildScrollView(child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460), child: child))),
      )),
    ]),
  );

  Widget _blob(double size, Color color) => Container(width: size, height: size,
    decoration: BoxDecoration(shape: BoxShape.circle,
      gradient: RadialGradient(colors: [color, color.withValues(alpha: 0)])));
}

class _Kicker extends StatelessWidget {
  final String text;
  const _Kicker(this.text);

  @override
  Widget build(BuildContext context) => Text(text.toUpperCase(), textAlign: TextAlign.center,
    style: AppTheme.label.copyWith(color: Colors.white70, fontSize: 13, letterSpacing: 1.6))
    .animate().fadeIn(duration: 400.ms);
}

class _Pill extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color color;
  const _Pill(this.icon, this.text, {this.color = Colors.white});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
    decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(20),
      border: Border.all(color: color.withValues(alpha: 0.4))),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 16, color: color),
      const SizedBox(width: 6),
      Text(text, style: TextStyle(fontWeight: FontWeight.w700, color: color)),
    ]),
  );
}
