import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/theme.dart';
import '../../providers/user_provider.dart';
import '../../repositories/api_client.dart';
import '../../repositories/user_repository.dart';
import '../../widgets/ui/aurora_background.dart';
import '../../widgets/ui/ui.dart';

class _Option {
  final String value;
  final IconData icon;
  final String title;
  final String subtitle;
  const _Option(this.value, this.icon, this.title, this.subtitle);
}

const _goals = [
  _Option('HYPERTROPHY', Icons.fitness_center_rounded, 'Ganar músculo', 'Más volumen y definición'),
  _Option('STRENGTH', Icons.bolt_rounded, 'Ganar fuerza', 'Mover más kilos en los básicos'),
  _Option('FAT_LOSS', Icons.local_fire_department_rounded, 'Perder grasa', 'Quemar calorías sin perder músculo'),
  _Option('ENDURANCE', Icons.directions_run_rounded, 'Resistencia', 'Aguantar más y recuperar antes'),
  _Option('GENERAL', Icons.favorite_rounded, 'Estar en forma', 'Salud y constancia ante todo'),
];

const _levels = [
  _Option('BEGINNER', Icons.spa_rounded, 'Principiante', 'Menos de 6 meses entrenando'),
  _Option('INTERMEDIATE', Icons.trending_up_rounded, 'Intermedio', 'Entre 6 meses y 2 años'),
  _Option('ADVANCED', Icons.military_tech_rounded, 'Avanzado', 'Más de 2 años de entrenamiento serio'),
];

class SetupScreen extends ConsumerStatefulWidget {
  const SetupScreen({super.key});

  @override
  ConsumerState<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends ConsumerState<SetupScreen> {
  int _step = 0;
  String? _goal;
  String? _level;
  int _days = 3;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final current = ref.read(myProfileProvider).valueOrNull;
    if (current != null) {
      _goal = current.fitnessGoal;
      _level = current.experienceLevel;
      _days = current.weeklyGoal;
    }
  }

  bool get _canContinue => switch (_step) { 0 => _goal != null, 1 => _level != null, _ => true };

  Future<void> _next() async {
    if (_step < 2) { setState(() => _step++); return; }
    setState(() => _saving = true);
    try {
      await ref.read(userRepositoryProvider).updateProfile({
        'fitnessGoal': _goal, 'experienceLevel': _level,
        'weeklyGoal': _days, 'onboardingCompleted': true,
      });
      ref.invalidate(myProfileProvider);
      AppTheme.celebrate();
      if (mounted) context.go('/');
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: AuroraBackground(child: SafeArea(child: Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          if (_step > 0) IconButton(onPressed: () => setState(() => _step--),
            icon: const Icon(Icons.arrow_back_rounded)),
          Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(8),
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: (_step + 1) / 3), duration: 400.ms, curve: Curves.easeOut,
              builder: (_, v, __) => LinearProgressIndicator(value: v, minHeight: 6)))),
          const SizedBox(width: 12),
          Text('${_step + 1}/3', style: AppTheme.label),
        ]),
        const SizedBox(height: 28),
        Expanded(child: AnimatedSwitcher(
          duration: 350.ms,
          transitionBuilder: (child, anim) => FadeTransition(opacity: anim,
            child: SlideTransition(position: Tween(begin: const Offset(0.08, 0), end: Offset.zero)
              .animate(anim), child: child)),
          child: KeyedSubtree(key: ValueKey(_step), child: switch (_step) {
            0 => _OptionStep(title: '¿Cuál es tu\nobjetivo?', subtitle: 'Adaptaremos tus retos y sugerencias.',
              options: _goals, selected: _goal, onSelect: (v) => setState(() => _goal = v)),
            1 => _OptionStep(title: '¿Cuál es tu\nnivel?', subtitle: 'Para ajustar la progresión de cargas.',
              options: _levels, selected: _level, onSelect: (v) => setState(() => _level = v)),
            _ => _DaysStep(days: _days, onChanged: (d) => setState(() => _days = d)),
          }),
        )),
        GradientButton(
          label: _step < 2 ? 'Continuar' : '¡Empezar a entrenar!',
          icon: _step < 2 ? Icons.arrow_forward_rounded : Icons.rocket_launch_rounded,
          loading: _saving, onPressed: _canContinue ? _next : null),
      ]),
    ))),
  );
}

class _OptionStep extends StatelessWidget {
  final String title;
  final String subtitle;
  final List<_Option> options;
  final String? selected;
  final ValueChanged<String> onSelect;
  const _OptionStep({required this.title, required this.subtitle, required this.options,
    required this.selected, required this.onSelect});

  @override
  Widget build(BuildContext context) => ListView(children: [
    Text(title, style: AppTheme.display(40)),
    const SizedBox(height: 8),
    Text(subtitle, style: const TextStyle(color: AppTheme.textSecondary)),
    const SizedBox(height: 24),
    for (final (i, o) in options.indexed)
      _OptionCard(option: o, selected: selected == o.value, onTap: () => onSelect(o.value))
        .animate().fadeIn(delay: (60 * i).ms).slideY(begin: 0.2, curve: Curves.easeOut),
  ]);
}

class _OptionCard extends StatelessWidget {
  final _Option option;
  final bool selected;
  final VoidCallback onTap;
  const _OptionCard({required this.option, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    child: AnimatedContainer(
      duration: 220.ms,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: selected ? AppTheme.primary.withValues(alpha: 0.16) : AppTheme.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: selected ? AppTheme.primary : AppTheme.border, width: selected ? 2 : 1),
      ),
      child: Row(children: [
        IconBadge(option.icon, size: 46,
          gradient: selected ? AppTheme.brandGradient
            : const LinearGradient(colors: [AppTheme.cardHigh, AppTheme.cardHigh])),
        const SizedBox(width: 14),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(option.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          Text(option.subtitle, style: const TextStyle(color: AppTheme.textSecondary, fontSize: 13)),
        ])),
        AnimatedScale(scale: selected ? 1 : 0, duration: 200.ms, curve: Curves.easeOutBack,
          child: const Icon(Icons.check_circle_rounded, color: AppTheme.primary)),
      ]),
    ),
  );
}

class _DaysStep extends StatelessWidget {
  final int days;
  final ValueChanged<int> onChanged;
  const _DaysStep({required this.days, required this.onChanged});

  String get _hint => switch (days) {
    1 || 2 => 'Perfecto para empezar a crear el hábito.',
    3 || 4 => 'El punto dulce para progresar de forma constante.',
    5 => 'Ritmo serio. Cuida el descanso.',
    _ => 'Modo bestia. Tu racha te lo agradecerá.',
  };

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Text('¿Cuántos días\nquieres entrenar?', style: AppTheme.display(40)),
    const SizedBox(height: 8),
    const Text('Será tu objetivo semanal en la pantalla de inicio.',
      style: TextStyle(color: AppTheme.textSecondary)),
    const Spacer(),
    Center(child: ProgressRing(value: days / 7, size: 190, stroke: 14,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        AnimatedSwitcher(duration: 200.ms,
          transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
          child: Text('$days', key: ValueKey(days), style: AppTheme.display(76))),
        Text(days == 1 ? 'día / semana' : 'días / semana', style: AppTheme.label),
      ]))),
    const SizedBox(height: 28),
    Row(children: [
      for (var d = 1; d <= 7; d++)
        Expanded(child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: AspectRatio(aspectRatio: 1, child: Pressable(onTap: () => onChanged(d), child: AnimatedContainer(
            duration: 200.ms,
            decoration: BoxDecoration(shape: BoxShape.circle,
              gradient: d <= days ? AppTheme.brandGradient : null,
              color: d <= days ? null : AppTheme.card,
              border: Border.all(color: d <= days ? Colors.transparent : AppTheme.border)),
            alignment: Alignment.center,
            child: Text('$d', style: const TextStyle(fontWeight: FontWeight.w700)),
          ))),
        )),
    ]),
    const SizedBox(height: 16),
    Center(child: Text(_hint, textAlign: TextAlign.center,
      style: const TextStyle(color: AppTheme.textSecondary))),
    const Spacer(),
  ]);
}
