import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/theme.dart';
import '../../providers/gamification_provider.dart';
import '../../providers/organization_provider.dart';
import '../../providers/stats_provider.dart';
import '../../providers/user_provider.dart';
import '../../providers/wellness_provider.dart';
import '../../repositories/api_client.dart';
import '../../repositories/organization_repository.dart';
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
  final _clubCodeCtrl = TextEditingController();
  int _step = 0;
  String? _goal;
  String? _level;
  int _days = 3;
  bool _saving = false;
  String? _clubCodeError;

  @override
  void initState() {
    super.initState();
    final current = ref.read(myProfileProvider).valueOrNull;
    if (current != null) {
      _goal = current.fitnessGoal;
      _level = current.experienceLevel;
      _days = current.weeklyGoal.clamp(1, 7);
    }
  }

  @override
  void dispose() {
    _clubCodeCtrl.dispose();
    super.dispose();
  }

  bool get _canContinue => switch (_step) { 0 => _goal != null, 1 => _level != null, _ => true };

  Future<void> _next() async {
    if (_saving) return;
    if (_step < 2) { setState(() => _step++); return; }
    setState(() {
      _saving = true;
      _clubCodeError = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(userRepositoryProvider).updateProfile({
        'fitnessGoal': _goal, 'experienceLevel': _level,
        'weeklyGoal': _days, 'onboardingCompleted': true,
      });
      if (!mounted) return;
      ref
        ..invalidate(myProfileProvider)
        ..invalidate(recoveryProvider)
        ..invalidate(wellnessOverviewProvider);

      final inviteCode = _clubCodeCtrl.text.trim();
      if (inviteCode.isNotEmpty) {
        try {
          await ref.read(organizationRepositoryProvider).joinByCode(inviteCode);
          if (!mounted) return;
          ref
            ..invalidate(myOrganizationsProvider)
            ..invalidate(challengesProvider);
        } catch (clubError) {
          if (mounted) {
            setState(() {
              _saving = false;
              _clubCodeError =
                  'Objetivos guardados, pero el código no es válido: ${apiErrorMessage(clubError)}';
            });
          }
          return;
        }
      }

      AppTheme.celebrate();
      final router = GoRouter.maybeOf(context);
      if (router != null) {
        if (router.canPop()) {
          router.pop();
        } else {
          router.go('/');
        }
      } else if (Navigator.canPop(context)) {
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        messenger.showSnackBar(errorSnackBar(apiErrorMessage(e)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    return PopScope(
      canPop: _step == 0 && !_saving,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || _saving) return;
        if (_step > 0) {
          setState(() => _step--);
        }
      },
      child: Scaffold(
      body: AuroraBackground(
        child: SafeArea(
          child: ResponsiveContainer(
            maxWidth: 560,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  if (_step > 0) IconButton(
                    tooltip: 'Paso anterior',
                    onPressed: _saving ? null : () => setState(() => _step--),
                    icon: const Icon(Icons.arrow_back_rounded))
                  else if (GoRouter.maybeOf(context)?.canPop() ?? Navigator.canPop(context)) IconButton(
                    tooltip: 'Cancelar',
                    onPressed: _saving
                        ? null
                        : () {
                            final router = GoRouter.maybeOf(context);
                            if (router != null && router.canPop()) {
                              router.pop();
                            } else {
                              Navigator.maybePop(context);
                            }
                          },
                    icon: const Icon(Icons.close_rounded)),
                  Expanded(
                    child: AnimatedProgressBar(
                      value: (_step + 1) / 3,
                      height: 7,
                      gradient: brand.brandGradient,
                      showGlowDot: false,
                      duration: const Duration(milliseconds: 400),
                      semanticLabel: 'Paso ${_step + 1} de 3',
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    '${_step + 1}/3',
                    style: AppTheme.label.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ]),
                const SizedBox(height: 28),
                Expanded(child: AnimatedSwitcher(
                  duration: disableAnimations ? Duration.zero : 350.ms,
                  transitionBuilder: (child, anim) => FadeTransition(opacity: anim,
                    child: SlideTransition(position: Tween(begin: const Offset(0.08, 0), end: Offset.zero)
                      .animate(anim), child: child)),
                  child: KeyedSubtree(key: ValueKey(_step), child: switch (_step) {
                    0 => _OptionStep(title: '¿Cuál es tu\nobjetivo?', subtitle: 'Adaptaremos tus retos y sugerencias.',
                      options: _goals, selected: _goal, onSelect: (v) => setState(() => _goal = v)),
                    1 => _OptionStep(title: '¿Cuál es tu\nnivel?', subtitle: 'Para ajustar la progresión de cargas.',
                      options: _levels, selected: _level, onSelect: (v) => setState(() => _level = v)),
                    _ => _DaysStep(
                      days: _days,
                      clubCodeController: _clubCodeCtrl,
                      clubCodeError: _clubCodeError,
                      onClubCodeChanged: () {
                        if (_clubCodeError != null) setState(() => _clubCodeError = null);
                      },
                      onChanged: (d) => setState(() => _days = d),
                    ),
                  }),
                )),
                const SizedBox(height: 12),
                GradientButton(
                  label: _step < 2 ? 'Continuar' : '¡Empezar a entrenar!',
                  icon: _step < 2 ? Icons.arrow_forward_rounded : Icons.rocket_launch_rounded,
                  loading: _saving,
                  onPressed: (_canContinue && !_saving) ? _next : null,
                ),
              ]),
            ),
          ),
        ),
      ),
      ),
    );
  }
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
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    return ListView(children: [
      Text(title, style: AppTheme.display(40)),
      const SizedBox(height: 8),
      Text(subtitle, style: const TextStyle(color: AppTheme.textSecondary)),
      const SizedBox(height: 24),
      for (final (i, o) in options.indexed)
        if (disableAnimations)
          _OptionCard(option: o, selected: selected == o.value, onTap: () => onSelect(o.value))
        else
          _OptionCard(option: o, selected: selected == o.value, onTap: () => onSelect(o.value))
              .animate()
              .fadeIn(delay: (60 * i).ms)
              .slideY(begin: 0.2, curve: Curves.easeOut),
    ]);
  }
}

class _OptionCard extends StatelessWidget {
  final _Option option;
  final bool selected;
  final VoidCallback onTap;
  const _OptionCard({required this.option, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Pressable(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: AnimatedContainer(
          duration: disableAnimations ? Duration.zero : 220.ms,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: selected ? brand.primary.withValues(alpha: 0.16) : AppTheme.card,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: selected ? brand.primary : AppTheme.border, width: selected ? 2 : 1),
          ),
          child: Row(children: [
            IconBadge(option.icon, size: 46,
              gradient: selected ? brand.brandGradient
                : const LinearGradient(colors: [AppTheme.cardHigh, AppTheme.cardHigh])),
            const SizedBox(width: 14),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(option.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(option.subtitle, style: const TextStyle(color: AppTheme.textSecondary, fontSize: 13)),
            ])),
            AnimatedScale(
              scale: selected ? 1 : 0,
              duration: disableAnimations ? Duration.zero : 200.ms,
              curve: Curves.easeOutBack,
              child: Icon(Icons.check_circle_rounded, color: brand.primary),
            ),
          ]),
        ),
      ),
    );
  }
}

class _DaysStep extends StatelessWidget {
  final int days;
  final TextEditingController clubCodeController;
  final String? clubCodeError;
  final VoidCallback onClubCodeChanged;
  final ValueChanged<int> onChanged;
  const _DaysStep({
    required this.days,
    required this.clubCodeController,
    this.clubCodeError,
    required this.onClubCodeChanged,
    required this.onChanged,
  });

  String get _hint => switch (days) {
    1 || 2 => 'Perfecto para empezar a crear el hábito.',
    3 || 4 => 'El punto dulce para progresar de forma constante.',
    5 => 'Ritmo serio. Cuida el descanso.',
    _ => 'Modo bestia. Tu racha te lo agradecerá.',
  };

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('¿Cuántos días\nquieres entrenar?', style: AppTheme.display(40)),
                const SizedBox(height: 8),
                const Text('Será tu objetivo semanal en la pantalla de inicio.',
                  style: TextStyle(color: AppTheme.textSecondary)),
              ]),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Column(children: [
                  Center(child: ProgressRing(value: days / 7, size: 178, stroke: 13,
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          AnimatedSwitcher(
                            duration: disableAnimations ? Duration.zero : 200.ms,
                            transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                            child: Text('$days', key: ValueKey(days), style: AppTheme.display(72)),
                          ),
                          Text(days == 1 ? 'día / semana' : 'días / semana', style: AppTheme.label),
                        ]),
                      ),
                    ))),
                  const SizedBox(height: 24),
                  Center(
                    child: Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (var d = 1; d <= 7; d++)
                          SizedBox(
                            width: 44,
                            height: 44,
                            child: Pressable(
                              onTap: () => onChanged(d),
                              borderRadius: BorderRadius.circular(22),
                              child: AnimatedContainer(
                                duration: disableAnimations ? Duration.zero : 200.ms,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: d <= days ? brand.brandGradient : null,
                                  color: d <= days ? null : AppTheme.card,
                                  border: Border.all(
                                    color: d <= days ? Colors.transparent : AppTheme.border,
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  '$d',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: d <= days ? brand.onBrandGradient : AppTheme.textPrimary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  Center(child: Text(_hint, textAlign: TextAlign.center,
                    style: const TextStyle(color: AppTheme.textSecondary))),
                  const SizedBox(height: 20),
                  AppCard(
                    margin: EdgeInsets.zero,
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Icon(Icons.apartment_rounded, size: 18, color: brand.secondary),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              '¿Tienes código de Club o Empresa?',
                              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                            ),
                          ),
                        ]),
                        const SizedBox(height: 4),
                        const Text(
                          'Opcional · Únete a tu gimnasio o empresa para activar tu pase QR y retos.',
                          style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: clubCodeController,
                          textCapitalization: TextCapitalization.characters,
                          maxLength: 32,
                          onChanged: (_) => onClubCodeChanged(),
                          decoration: InputDecoration(
                            hintText: 'Ej.: CARVI-2026 (opcional)',
                            counterText: '',
                            errorText: clubCodeError,
                            errorMaxLines: 3,
                            prefixIcon: const Icon(Icons.qr_code_rounded),
                          ),
                        ),
                      ],
                    ),
                  ),
                ]),
              ),
              const SizedBox.shrink(),
            ],
          ),
        ),
      ),
    );
  }
}
