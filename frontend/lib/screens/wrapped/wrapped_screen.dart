import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/ranks.dart';
import '../../config/theme.dart';
import '../../features/anatomy3d/anatomy3d.dart';
import '../../models/wrapped.dart';
import '../../providers/social_provider.dart';
import '../../providers/stats_provider.dart';
import '../../repositories/api_client.dart';
import '../../repositories/social_repository.dart';
import '../../services/report_exporter.dart';
import '../../widgets/exercise_photo.dart';
import '../../widgets/ui/ui.dart';

const monthNamesEs = [
  'enero',
  'febrero',
  'marzo',
  'abril',
  'mayo',
  'junio',
  'julio',
  'agosto',
  'septiembre',
  'octubre',
  'noviembre',
  'diciembre',
];

const _dayNames = {
  'MONDAY': 'lunes',
  'TUESDAY': 'martes',
  'WEDNESDAY': 'miércoles',
  'THURSDAY': 'jueves',
  'FRIDAY': 'viernes',
  'SATURDAY': 'sábados',
  'SUNDAY': 'domingos',
};

const _times = {
  'MORNING': ('Mañanas', Icons.wb_sunny_rounded),
  'AFTERNOON': ('Tardes', Icons.light_mode_rounded),
  'EVENING': ('Últimas horas de la tarde', Icons.wb_twilight_rounded),
  'NIGHT': ('Noches', Icons.nightlight_round),
};

String _weight(double kg) =>
    kg >= 1000 ? '${(kg / 1000).toStringAsFixed(1)} t' : '${kg.toStringAsFixed(0)} kg';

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

  void _close(BuildContext context) {
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      if (router.canPop()) {
        router.pop();
      } else {
        router.go('/');
      }
    } else {
      Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final brand = BrandTheme.of(context);
    final data = ref.watch(wrappedProvider((year: year, month: month)));
    final loadingColors = [
      Color.lerp(AppTheme.background, brand.primary, 0.34) ?? AppTheme.surface,
      brand.primary,
    ];

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: data.when(
        loading: () => _Frame(
          colors: loadingColors,
          child: const _WrappedStorySkeleton(),
        ),
        error: (e, _) => _Frame(
          colors: const [AppTheme.surface, AppTheme.card],
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ErrorState(
                apiErrorMessage(e),
                onRetry: () => ref.invalidate(wrappedProvider((year: year, month: month))),
              ),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: AppTheme.textSecondary),
                onPressed: () => _close(context),
                child: const Text('Cerrar'),
              ),
            ],
          ),
        ),
        data: (w) => _Stories(wrapped: w, onClose: () => _close(context)),
      ),
    );
  }
}

class _WrappedStorySkeleton extends StatelessWidget {
  const _WrappedStorySkeleton();

  @override
  Widget build(BuildContext context) {
    return const Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ShimmerBox(width: 140, height: 14, radius: 7),
        SizedBox(height: 18),
        ShimmerBox(width: 240, height: 52, radius: 14),
        SizedBox(height: 24),
        ShimmerBox(height: 210, radius: 24),
        SizedBox(height: 22),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            ShimmerBox(width: 112, height: 34, radius: 18),
            SizedBox(width: 10),
            ShimmerBox(width: 112, height: 34, radius: 18),
          ],
        ),
      ],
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
  final _summaryCardKey = GlobalKey();
  late List<WidgetBuilder> _slides = _buildSlides();
  late final AnimationController _timer =
      AnimationController(vsync: this, duration: const Duration(seconds: 6))
        ..addStatusListener((s) {
          if (s == AnimationStatus.completed && !_reduceMotion && !_isSummarySlide) {
            _next();
          }
        });
  int _index = 0;
  bool _shared = false;
  bool _sharing = false;
  bool _exportingPng = false;
  bool _reduceMotion = false;
  bool _didInitTimer = false;

  bool get _isSummarySlide => _index == _slides.length - 1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disable = MediaQuery.disableAnimationsOf(context);
    _reduceMotion = disable;
    if (!_didInitTimer) {
      _didInitTimer = true;
      if (disable || _isSummarySlide) {
        _timer.value = 1.0;
      } else {
        _timer.forward();
      }
    } else if ((disable || _isSummarySlide) && _timer.isAnimating) {
      _timer.stop();
      _timer.value = 1.0;
    }
  }

  @override
  void didUpdateWidget(covariant _Stories oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.wrapped != oldWidget.wrapped) {
      _slides = _buildSlides();
      if (_index >= _slides.length) _index = _slides.length - 1;
      if (_isSummarySlide && _timer.isAnimating) {
        _timer.stop();
        _timer.value = 1.0;
      }
    }
  }

  @override
  void dispose() {
    _timer.dispose();
    super.dispose();
  }

  void _go(int i) {
    if (i < 0 || i >= _slides.length) return;
    AppTheme.tap();
    setState(() => _index = i);
    if (_reduceMotion || i == _slides.length - 1) {
      _timer.stop();
      _timer.value = 1.0;
    } else {
      _timer.forward(from: 0);
    }
  }

  void _next() {
    if (_index < _slides.length - 1) _go(_index + 1);
  }

  Future<void> _share() async {
    if (_sharing || _shared) return;
    final w = widget.wrapped;
    setState(() => _sharing = true);
    try {
      await ref.read(socialRepositoryProvider).createPost(
            content:
                'Mi ${w.monthLabel} en CarviGym Wrapped: ${w.workouts} entrenos · ${_weight(w.volume)} levantados · '
                '${w.records.length} ${w.records.length == 1 ? 'récord' : 'récords'} · Perfil: ${w.archetype}.',
            postType: 'ACHIEVEMENT',
          );
      if (!mounted) return;
      ref.invalidate(feedProvider(0));
      ref.invalidate(paginatedFeedProvider('friends'));
      AppTheme.celebrate();
      setState(() => _shared = true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(errorSnackBar(apiErrorMessage(e)));
      }
    }
    if (mounted) setState(() => _sharing = false);
  }

  Future<void> _exportSummaryPng() async {
    if (_exportingPng) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _exportingPng = true);
    try {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final boundary =
          _summaryCardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) {
        messenger.showSnackBar(
          errorSnackBar('No se pudo capturar la tarjeta de resumen'),
        );
        return;
      }
      final image = await boundary.toImage(pixelRatio: 3.0);
      try {
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        if (byteData == null) {
          if (mounted) {
            messenger.showSnackBar(
              errorSnackBar('Error al generar la imagen PNG HD'),
            );
          }
          return;
        }
        final bytes = byteData.buffer.asUint8List();
        final w = widget.wrapped;
        final path = await ReportExporter.exportPngBytes(
          bytes,
          'carvigym_wrapped_${w.year}_${w.month.toString().padLeft(2, '0')}.png',
        );
        if (!mounted) return;
        if (path != null && path.isNotEmpty) {
          AppTheme.celebrate();
          messenger.showSnackBar(
            SnackBar(content: Text('Resumen HD guardado en $path')),
          );
        } else if (kIsWeb) {
          AppTheme.celebrate();
          messenger.showSnackBar(
            SnackBar(
              content: Text('Imagen HD generada (${(bytes.length / 1024).round()} KB)'),
            ),
          );
        } else {
          messenger.showSnackBar(
            errorSnackBar('No se pudo guardar la imagen HD en el dispositivo'),
          );
        }
      } finally {
        image.dispose();
      }
    } catch (_) {
      if (mounted) {
        messenger.showSnackBar(
          errorSnackBar('No se pudo exportar la imagen HD'),
        );
      }
    } finally {
      if (mounted) setState(() => _exportingPng = false);
    }
  }

  List<WidgetBuilder> _buildSlides() {
    final w = widget.wrapped;
    if (w.workouts == 0) return [_intro, _archetype, _summary];
    return [
      _intro,
      _workouts,
      _volume,
      if (w.topExercise != null) _topExercise,
      if (w.topMuscles.isNotEmpty) _muscles,
      _records,
      _habits,
      _percentile,
      _archetype,
      _summary,
    ];
  }

  Widget _buildStoryViewport(BuildContext context, {required bool framed}) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final tapWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: _isSummarySlide
              ? null
              : (d) {
                  d.localPosition.dx < tapWidth * 0.3 ? _go(_index - 1) : _next();
                },
          onLongPressStart: _isSummarySlide ? null : (_) => _timer.stop(),
          onLongPressEnd: _isSummarySlide
              ? null
              : (_) {
                  if (!_reduceMotion) _timer.forward();
                },
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(
                child: AnimatedSwitcher(
                  duration: _reduceMotion ? Duration.zero : const Duration(milliseconds: 450),
                  transitionBuilder: (child, anim) => FadeTransition(
                    opacity: anim,
                    child: ScaleTransition(
                      scale: Tween(begin: 1.04, end: 1.0).animate(anim),
                      child: child,
                    ),
                  ),
                  child: KeyedSubtree(key: ValueKey(_index), child: Builder(builder: _slides[_index])),
                ),
              ),
              SafeArea(
                top: !framed,
                bottom: false,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(12, framed ? 14 : 8, 4, 0),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          for (var i = 0; i < _slides.length; i++)
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 2),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(2),
                                  child: SizedBox(
                                    height: 3,
                                    child: AnimatedBuilder(
                                      animation: _timer,
                                      builder: (_, __) => LinearProgressIndicator(
                                        value: i < _index
                                            ? 1
                                            : i == _index
                                                ? _timer.value
                                                : 0,
                                        backgroundColor: Colors.white24,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          const SizedBox(width: 8),
                        ],
                      ),
                      Row(
                        children: [
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              'CARVIGYM WRAPPED',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTheme.label.copyWith(color: Colors.white70),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Cerrar',
                            onPressed: widget.onClose,
                            icon: const Icon(Icons.close_rounded, color: Colors.white),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final size = MediaQuery.sizeOf(context);
    final isDesktop = size.width >= 760;

    final Widget body;
    if (!isDesktop) {
      body = _buildStoryViewport(context, framed: false);
    } else {
      body = Container(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: Alignment.center,
            radius: 1.1,
            colors: [
              brand.primary.withValues(alpha: 0.22),
              AppTheme.background,
            ],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _DesktopStoryNavButton(
                    icon: Icons.chevron_left_rounded,
                    tooltip: 'Anterior',
                    onPressed: _index > 0 ? () => _go(_index - 1) : null,
                  ),
                  const SizedBox(width: 20),
                  Flexible(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520, maxHeight: 820),
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(28),
                          border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
                          boxShadow: [
                            BoxShadow(
                              color: brand.primary.withValues(alpha: 0.28),
                              blurRadius: 48,
                              spreadRadius: -8,
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(27),
                          child: _buildStoryViewport(context, framed: true),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 20),
                  _DesktopStoryNavButton(
                    icon: Icons.chevron_right_rounded,
                    tooltip: 'Siguiente',
                    onPressed: _index < _slides.length - 1 ? _next : null,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _go(_index - 1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): _next,
        const SingleActivator(LogicalKeyboardKey.escape): widget.onClose,
      },
      child: Focus(autofocus: true, child: body),
    );
  }

  // ------------------------------------------------------------------ slides

  Widget _anim(Widget child, Widget Function(Widget c) fn) =>
      _reduceMotion ? child : fn(child);

  Widget _intro(BuildContext context) {
    final brand = BrandTheme.of(context);
    final w = widget.wrapped;
    final deepBrand = Color.lerp(AppTheme.background, brand.primary, 0.50) ?? brand.primary;
    return _Frame(
      colors: [deepBrand, Color.lerp(AppTheme.background, AppTheme.hot, 0.68) ?? AppTheme.hot],
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _anim(
            Text('TU', style: AppTheme.display(34, color: Colors.white70)),
            (c) => c.animate().fadeIn().slideY(begin: 0.4),
          ),
          _anim(
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(w.monthName.toUpperCase(), style: AppTheme.display(92)),
            ),
            (c) => c.animate().fadeIn(delay: 200.ms).scale(
                  begin: const Offset(0.6, 0.6),
                  curve: Curves.easeOutBack,
                ),
          ),
          _anim(
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text('EN CARVIGYM', style: AppTheme.display(40)),
            ),
            (c) => c.animate().fadeIn(delay: 450.ms).slideY(begin: 0.4),
          ),
          const SizedBox(height: 10),
          _anim(
            Text('${w.year}', style: AppTheme.display(24, color: Colors.white70)),
            (c) => c.animate().fadeIn(delay: 650.ms),
          ),
          const SizedBox(height: 52),
          if (_reduceMotion)
            const Text('Toca para empezar', style: TextStyle(color: Colors.white70))
          else
            const Text('Toca para empezar', style: TextStyle(color: Colors.white70))
                .animate(onPlay: (c) => c.repeat(reverse: true))
                .fadeIn(delay: 900.ms, duration: 900.ms),
        ],
      ),
    );
  }

  Widget _workouts(BuildContext context) {
    final brand = BrandTheme.of(context);
    final w = widget.wrapped;
    return _Frame(
      colors: [
        Color.lerp(AppTheme.background, brand.secondary, 0.25) ?? AppTheme.surface,
        Color.lerp(AppTheme.surface, brand.secondary, 0.56) ?? brand.secondary,
      ],
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const _Kicker('Este mes entrenaste'),
          _anim(
            FittedBox(
              fit: BoxFit.scaleDown,
              child: AnimatedCounter(
                value: w.workouts.toDouble(),
                style: AppTheme.display(150),
              ),
            ),
            (c) => c.animate().scale(
                  begin: const Offset(0.5, 0.5),
                  curve: Curves.easeOutBack,
                  duration: 700.ms,
                ),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(w.workouts == 1 ? 'VEZ' : 'VECES', style: AppTheme.display(36)),
          ),
          const SizedBox(height: 28),
          _anim(
            Wrap(
              spacing: 10,
              runSpacing: 10,
              alignment: WrapAlignment.center,
              children: [
                _Pill(
                  Icons.calendar_month_rounded,
                  '${w.activeDays} ${w.activeDays == 1 ? 'día activo' : 'días activos'}',
                ),
                _Pill(Icons.timer_rounded, '${w.minutes ~/ 60} h ${w.minutes % 60} min'),
                _Pill(Icons.repeat_rounded, '${w.sets} series · ${w.reps} reps'),
              ],
            ),
            (c) => c.animate().fadeIn(delay: 700.ms).slideY(begin: 0.3),
          ),
        ],
      ),
    );
  }

  Widget _volume(BuildContext context) {
    final brand = BrandTheme.of(context);
    final w = widget.wrapped;
    final (text, icon) = _equivalence(w.volume);
    final change = w.volumeChangePct;
    final prevMonth = monthNamesEs[(w.month + 10) % 12];
    return _Frame(
      colors: [
        Color.lerp(AppTheme.background, brand.primary, 0.45) ?? brand.primary,
        Color.lerp(AppTheme.background, AppTheme.fire, 0.72) ?? AppTheme.fire,
      ],
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const _Kicker('Levantaste en total'),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: AnimatedCounter(
              value: w.volume >= 1000 ? w.volume / 1000 : w.volume,
              decimals: w.volume >= 1000 ? 1 : 0,
              suffix: w.volume >= 1000 ? ' t' : ' kg',
              style: AppTheme.display(110),
            ),
          ),
          const SizedBox(height: 24),
          _anim(
            Icon(icon, size: 64, color: Colors.white),
            (c) => c.animate().scale(delay: 600.ms, duration: 600.ms, curve: Curves.elasticOut),
          ),
          const SizedBox(height: 10),
          _anim(
            Text(
              text,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
            (c) => c.animate().fadeIn(delay: 800.ms),
          ),
          if (change != null) ...[
            const SizedBox(height: 24),
            _anim(
              _Pill(
                change >= 0 ? Icons.trending_up_rounded : Icons.trending_down_rounded,
                '${change >= 0 ? '+' : ''}$change % que en $prevMonth',
                color: change >= 0 ? AppTheme.success : AppTheme.error,
              ),
              (c) => c.animate().fadeIn(delay: 1100.ms).slideY(begin: 0.4),
            ),
          ],
        ],
      ),
    );
  }

  Widget _topExercise(BuildContext context) {
    final w = widget.wrapped;
    return _Frame(
      colors: const [Color(0xFF052E25), Color(0xFF16A37A)],
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const _Kicker('Tu ejercicio estrella'),
          const SizedBox(height: 16),
          _anim(
            Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                boxShadow: [
                  BoxShadow(color: AppTheme.success.withValues(alpha: 0.42), blurRadius: 36),
                ],
              ),
              child: ExerciseDemo3D(
                exerciseName: w.topExercise!,
                height: 220,
                showControls: false,
                interactive: false,
                accentColor: AppTheme.success,
              ),
            ),
            (c) => c.animate().scale(
                  begin: const Offset(0.88, 0.88),
                  curve: Curves.easeOutBack,
                  duration: 700.ms,
                ),
          ),
          const SizedBox(height: 22),
          _anim(
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(w.topExercise!, textAlign: TextAlign.center, style: AppTheme.display(46)),
            ),
            (c) => c.animate().fadeIn(delay: 400.ms).slideY(begin: 0.3),
          ),
          const SizedBox(height: 8),
          _anim(
            Text(
              '${w.topExerciseSets} series · ${_weight(w.topExerciseVolume)} movidos',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16, color: Colors.white),
            ),
            (c) => c.animate().fadeIn(delay: 650.ms),
          ),
        ],
      ),
    );
  }

  Widget _muscles(BuildContext context) {
    final brand = BrandTheme.of(context);
    final w = widget.wrapped;
    final max = w.topMuscles.map((m) => m.sets).fold(0, math.max);

    final heatColors = <String, Color>{};
    final heatIntensity = <String, double>{};
    for (final (i, m) in w.topMuscles.indexed) {
      final norm = AnatomyMuscleGroups.fromBackendCode(m.muscleGroup);
      final ratio = max > 0 ? (m.sets / max).clamp(0.25, 1.0) : 0.5;
      heatColors[norm] = i == 0
          ? brand.secondary
          : (Color.lerp(brand.primary, brand.secondary, ratio) ?? brand.primary);
      heatIntensity[norm] = (0.48 + 0.48 * ratio).clamp(0.0, 1.0);
    }
    if (heatColors.containsKey('BACK') && !heatColors.containsKey('LOWER_BACK')) {
      heatColors['LOWER_BACK'] = heatColors['BACK']!;
      if (heatIntensity.containsKey('BACK')) {
        heatIntensity['LOWER_BACK'] = heatIntensity['BACK']!;
      }
    }

    return _Frame(
      colors: [
        Color.lerp(AppTheme.background, brand.primary, 0.45) ?? brand.primary,
        Color.lerp(AppTheme.surface, brand.secondary, 0.55) ?? brand.secondary,
      ],
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _Kicker('Los músculos que más trabajaste'),
          const SizedBox(height: 12),
          AnatomyViewer3D(
            height: 185,
            compact: true,
            autoRotate: true,
            showControls: false,
            interactive: false,
            muscleColors: heatColors,
            muscleIntensity: heatIntensity,
            accentColor: brand.secondary,
          ),
          const SizedBox(height: 14),
          for (final (i, m) in w.topMuscles.indexed)
            _anim(
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${i + 1}. ${muscleName(m.muscleGroup)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.display(26),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${m.sets} series',
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: SizedBox(
                        height: 12,
                        child: TweenAnimationBuilder<double>(
                          tween: Tween(begin: 0, end: max > 0 ? (m.sets / max).clamp(0.0, 1.0) : 0.0),
                          duration: _reduceMotion
                              ? Duration.zero
                              : Duration(milliseconds: 900 + 150 * i),
                          curve: Curves.easeOutCubic,
                          builder: (_, v, __) => Stack(
                            children: [
                              Container(color: Colors.white12),
                              FractionallySizedBox(
                                widthFactor: v,
                                child: Container(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(colors: [Colors.white, brand.secondary]),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              (c) => c.animate().fadeIn(delay: (150 * i).ms).slideX(begin: -0.15),
            ),
        ],
      ),
    );
  }

  Widget _records(BuildContext context) {
    final w = widget.wrapped;
    return _Frame(
      colors: const [Color(0xFF4A1500), Color(0xFFB87800)],
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _anim(
            const Icon(Icons.emoji_events_rounded, size: 80, color: Color(0xFFFFE27A)),
            (c) => c
                .animate()
                .scale(duration: 800.ms, curve: Curves.elasticOut)
                .then()
                .shimmer(duration: 1200.ms, color: Colors.white),
          ),
          const SizedBox(height: 12),
          if (w.records.isEmpty) ...[
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text('Sin récords nuevos', style: AppTheme.display(46)),
            ),
            const SizedBox(height: 8),
            const Text(
              'Los récords llegan con constancia. El mes que viene caen.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, color: Colors.white),
            ),
          ] else ...[
            FittedBox(
              fit: BoxFit.scaleDown,
              child: AnimatedCounter(
                value: w.records.length.toDouble(),
                style: AppTheme.display(104),
              ),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                w.records.length == 1 ? 'RÉCORD PERSONAL' : 'RÉCORDS PERSONALES',
                style: AppTheme.display(30),
              ),
            ),
            const SizedBox(height: 22),
            for (final (i, r) in w.records.take(4).indexed)
              _anim(
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    color: const Color(0xB80A0A12),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          r.exerciseName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '${r.previous.toStringAsFixed(1)} → ',
                                style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12.5),
                              ),
                              Text(
                                '${r.oneRM.toStringAsFixed(1)} kg',
                                style: AppTheme.display(20, color: const Color(0xFFFFE27A)),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                (c) => c.animate().fadeIn(delay: (500 + 150 * i).ms).slideX(begin: 0.2),
              ),
          ],
        ],
      ),
    );
  }

  Widget _habits(BuildContext context) {
    final brand = BrandTheme.of(context);
    final w = widget.wrapped;
    final time = _times[w.favoriteTime];
    return _Frame(
      colors: [
        AppTheme.background,
        Color.lerp(AppTheme.background, brand.primary, 0.56) ?? brand.primary,
      ],
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (w.favoriteDay != null) ...[
            const _Kicker('Tu día favorito para entrenar'),
            _anim(
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  'LOS ${(_dayNames[w.favoriteDay] ?? '').toUpperCase()}',
                  textAlign: TextAlign.center,
                  style: AppTheme.display(60),
                ),
              ),
              (c) => c.animate().fadeIn().scale(begin: const Offset(0.8, 0.8)),
            ),
            const SizedBox(height: 32),
          ],
          if (time != null) ...[
            _anim(
              Icon(time.$2, size: 54, color: AppTheme.warning),
              (c) => c.animate().fadeIn(delay: 400.ms).rotate(begin: -0.1),
            ),
            const SizedBox(height: 8),
            const _Kicker('Tu momento'),
            _anim(
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(time.$1, textAlign: TextAlign.center, style: AppTheme.display(40)),
              ),
              (c) => c.animate().fadeIn(delay: 550.ms),
            ),
            const SizedBox(height: 32),
          ],
          _anim(
            Wrap(
              spacing: 10,
              runSpacing: 10,
              alignment: WrapAlignment.center,
              children: [
                _Pill(Icons.hourglass_bottom_rounded, 'Entreno más largo: ${w.longestWorkoutMinutes} min'),
                _Pill(Icons.local_fire_department_rounded, 'Mejor racha: ${w.longestStreak} días'),
              ],
            ),
            (c) => c.animate().fadeIn(delay: 800.ms),
          ),
        ],
      ),
    );
  }

  Widget _percentile(BuildContext context) {
    final brand = BrandTheme.of(context);
    final w = widget.wrapped;
    return _Frame(
      colors: [
        Color.lerp(AppTheme.background, brand.primary, 0.32) ?? AppTheme.surface,
        Color.lerp(AppTheme.background, AppTheme.hot, 0.68) ?? AppTheme.hot,
      ],
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const _Kicker('Moviste más volumen que el'),
          _anim(
            FittedBox(
              fit: BoxFit.scaleDown,
              child: AnimatedCounter(
                value: w.volumePercentile.toDouble(),
                suffix: '%',
                style: AppTheme.display(140),
              ),
            ),
            (c) => c.animate().scale(
                  begin: const Offset(0.5, 0.5),
                  curve: Curves.easeOutBack,
                  duration: 700.ms,
                ),
          ),
          const Text(
            'de los atletas de CarviGym este mes',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 18, color: Colors.white),
          ),
          const SizedBox(height: 36),
          _anim(
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
              decoration: BoxDecoration(
                color: const Color(0xB80A0A12),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: brand.secondary.withValues(alpha: 0.45)),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.bolt_rounded, color: brand.secondary, size: 34),
                    const SizedBox(width: 8),
                    Text('+${w.xpEarned} XP', style: AppTheme.display(34)),
                    const SizedBox(width: 16),
                    Text(
                      'NIVEL ${w.level}',
                      style: AppTheme.label.copyWith(color: brand.secondary, fontSize: 14),
                    ),
                  ],
                ),
              ),
            ),
            (c) => c.animate().fadeIn(delay: 800.ms).slideY(begin: 0.3),
          ),
        ],
      ),
    );
  }

  Widget _archetype(BuildContext context) {
    final brand = BrandTheme.of(context);
    final w = widget.wrapped;
    return _Frame(
      colors: [
        Color.lerp(AppTheme.background, brand.primary, 0.54) ?? brand.primary,
        Color.lerp(AppTheme.surface, brand.secondary, 0.54) ?? brand.secondary,
      ],
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const _Kicker('Tu perfil del mes'),
          const SizedBox(height: 20),
          _anim(
            Container(
              width: 162,
              height: 162,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(colors: [Colors.white, Color(0xFFE3F8FF)]),
                boxShadow: [BoxShadow(color: Colors.white.withValues(alpha: 0.45), blurRadius: 56)],
              ),
              child: Icon(
                _archetypeIcon(w.archetype),
                size: 82,
                color: AppTheme.background,
              ),
            ),
            (c) => c
                .animate()
                .scale(duration: 900.ms, curve: Curves.elasticOut)
                .then()
                .shimmer(duration: 1400.ms, color: brand.secondary),
          ),
          const SizedBox(height: 26),
          _anim(
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                w.archetype.toUpperCase(),
                textAlign: TextAlign.center,
                style: AppTheme.display(54),
              ),
            ),
            (c) => c.animate().fadeIn(delay: 500.ms).slideY(begin: 0.3),
          ),
          const SizedBox(height: 10),
          _anim(
            Text(
              w.archetypeDescription,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 17.5, color: Colors.white, height: 1.4),
            ),
            (c) => c.animate().fadeIn(delay: 800.ms),
          ),
        ],
      ),
    );
  }

  Widget _summary(BuildContext context) {
    final brand = BrandTheme.of(context);
    final w = widget.wrapped;
    return _Frame(
      colors: const [AppTheme.background, AppTheme.card],
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _anim(
            RepaintBoundary(
              key: _summaryCardKey,
              child: Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(28),
                  gradient: brand.brandGradient,
                  boxShadow: [BoxShadow(color: brand.primary.withValues(alpha: 0.4), blurRadius: 40)],
                ),
                child: Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: AppTheme.surface,
                    borderRadius: BorderRadius.circular(26),
                  ),
                  child: Column(
                    children: [
                      Text(
                        'MI ${w.monthLabel.toUpperCase()}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.label.copyWith(color: brand.secondary),
                      ),
                      const SizedBox(height: 4),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(w.archetype, style: AppTheme.display(40)),
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          _stat('${w.workouts}', 'ENTRENOS'),
                          _stat('${(w.minutes / 60).toStringAsFixed(1)} h', 'TIEMPO'),
                          _stat(_weight(w.volume), 'VOLUMEN'),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          _stat('${w.sets}', 'SERIES'),
                          _stat('${w.records.length}', 'RÉCORDS'),
                          _stat('+${w.xpEarned}', 'XP'),
                        ],
                      ),
                      if (w.topExercise != null) ...[
                        const Divider(height: 28, color: AppTheme.border),
                        Row(
                          children: [
                            ExercisePhoto(w.topExercise!, width: 48, height: 48, radius: 12, shade: false),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('EJERCICIO ESTRELLA', style: AppTheme.label.copyWith(fontSize: 11)),
                                  Text(
                                    w.topExercise!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontWeight: FontWeight.w700),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            (c) => c.animate().fadeIn().scale(begin: const Offset(0.9, 0.9), curve: Curves.easeOutBack),
          ),
          const SizedBox(height: 20),
          if (w.workouts > 0) ...[
            GradientButton(
              label: _shared ? 'Compartido en tu feed' : 'Compartir en el feed',
              icon: _shared ? Icons.check_rounded : Icons.ios_share_rounded,
              loading: _sharing,
              onPressed: (_shared || _sharing) ? null : _share,
            ),
            const SizedBox(height: 10),
          ],
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              key: const Key('wrapped_export_png_button'),
              onPressed: _exportingPng ? null : _exportSummaryPng,
              icon: _exportingPng
                  ? AppSpinner(size: 18, strokeWidth: 2.2, color: brand.secondary)
                  : Icon(Icons.high_quality_rounded, color: brand.secondary),
              label: Text(
                _exportingPng
                    ? 'Generando imagen HD...'
                    : 'Guardar imagen HD (PNG)',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          const SizedBox(height: 8),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppTheme.textSecondary),
            onPressed: widget.onClose,
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );
  }

  Widget _stat(String value, String label) => Expanded(
        child: Column(
          children: [
            FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: AppTheme.display(28))),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(label, style: AppTheme.label.copyWith(fontSize: 11)),
            ),
          ],
        ),
      );
}

class _DesktopStoryNavButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  const _DesktopStoryNavButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onPressed,
          customBorder: const CircleBorder(),
          child: AnimatedOpacity(
            duration: disableAnimations ? Duration.zero : const Duration(milliseconds: 180),
            opacity: enabled ? 1.0 : 0.3,
            child: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppTheme.card.withValues(alpha: 0.86),
                border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
              ),
              child: Icon(icon, color: AppTheme.textPrimary, size: 28),
            ),
          ),
        ),
      ),
    );
  }
}

/// Full-screen gradient backdrop with soft light blobs and WCAG dark veil.
class _Frame extends StatelessWidget {
  final List<Color> colors;
  final Widget child;
  const _Frame({required this.colors, required this.child});

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: colors,
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: Stack(
          children: [
            Positioned(top: -80, right: -60, child: _blob(260, Colors.white.withValues(alpha: 0.10))),
            Positioned(
              bottom: -100,
              left: -80,
              child: _blob(320, Colors.black.withValues(alpha: 0.18)),
            ),
            // Dark contrast veil guaranteeing >= 4.5:1 legibility over vibrant story gradients.
            const Positioned.fill(child: ColoredBox(color: Color(0x44000000))),
            const Positioned.fill(child: HeroAtmosphere(intensity: 0.65)),
            SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) => SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 68, 24, 24),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: math.max(0.0, constraints.maxHeight - 92),
                    ),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 460),
                        child: child,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );

  Widget _blob(double size, Color color) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(colors: [color, color.withValues(alpha: 0)]),
        ),
      );
}

class _Kicker extends StatelessWidget {
  final String text;
  const _Kicker(this.text);

  @override
  Widget build(BuildContext context) {
    final widget = Text(
      text.toUpperCase(),
      textAlign: TextAlign.center,
      style: AppTheme.label.copyWith(color: Colors.white, fontSize: 13, letterSpacing: 1.6),
    );
    return MediaQuery.disableAnimationsOf(context)
        ? widget
        : widget.animate().fadeIn(duration: 400.ms);
  }
}

class _Pill extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color color;
  const _Pill(this.icon, this.text, {this.color = Colors.white});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: const Color(0xB80A0A12),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: color.withValues(alpha: 0.55)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.w700, color: color),
              ),
            ),
          ],
        ),
      );
}
