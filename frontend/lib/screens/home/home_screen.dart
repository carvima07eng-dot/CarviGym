import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/theme.dart';
import '../../providers/workout_provider.dart';
import '../../widgets/ui/ui.dart';

class _Tab {
  final String route;
  final IconData icon;
  final IconData activeIcon;
  final String label;
  const _Tab(this.route, this.icon, this.activeIcon, this.label);
}

const _tabs = [
  _Tab('/', Icons.home_outlined, Icons.home_rounded, 'Inicio'),
  _Tab('/feed', Icons.people_alt_outlined, Icons.people_alt_rounded, 'Social'),
  _Tab('/ranking', Icons.military_tech_outlined, Icons.military_tech_rounded, 'Ranking'),
  _Tab('/profile', Icons.person_outline_rounded, Icons.person_rounded, 'Perfil'),
];

class HomeScreen extends ConsumerWidget {
  final Widget child;
  const HomeScreen({super.key, required this.child});

  static int? _tabFor(String location) {
    if (location.startsWith('/workout') || location.startsWith('/chat/')) return null;
    if (location.startsWith('/feed') || location.startsWith('/post') || location.startsWith('/user') ||
        location.startsWith('/conversations') || location.startsWith('/friends')) {
      return 1;
    }
    if (location.startsWith('/ranking') || location.startsWith('/compare')) return 2;
    if (location.startsWith('/profile') || location.startsWith('/routines') ||
        location.startsWith('/history')) {
      return 3;
    }
    return 0;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final location = GoRouterState.of(context).matchedLocation;
    final index = _tabFor(location);
    final workoutActive = ref.watch(activeWorkoutProvider).valueOrNull != null;

    return Scaffold(
      extendBody: true,
      body: child,
      bottomNavigationBar: index == null ? null : _BottomBar(
        index: index, workoutActive: workoutActive,
        onTab: (i) => context.go(_tabs[i].route),
        onWorkout: () { AppTheme.impact(); context.go('/workout'); },
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  final int index;
  final bool workoutActive;
  final ValueChanged<int> onTab;
  final VoidCallback onWorkout;
  const _BottomBar({required this.index, required this.workoutActive,
    required this.onTab, required this.onWorkout});

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).padding.bottom;
    return ClipRect(child: BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
      child: Container(
        padding: EdgeInsets.fromLTRB(8, 8, 8, 8 + bottom),
        decoration: BoxDecoration(
          color: AppTheme.surface.withValues(alpha: 0.82),
          border: const Border(top: BorderSide(color: AppTheme.border)),
        ),
        child: Row(children: [
          _item(0), _item(1),
          // heightFactor keeps Center from expanding the bar to the whole screen height
          Expanded(child: Center(heightFactor: 1,
            child: _WorkoutButton(active: workoutActive, onTap: onWorkout))),
          _item(2), _item(3),
        ]),
      ),
    ));
  }

  Widget _item(int i) {
    final t = _tabs[i];
    final selected = i == index;
    return Expanded(child: Pressable(
      onTap: () => onTab(i),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        AnimatedContainer(
          duration: 250.ms, curve: Curves.easeOut,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? AppTheme.primary.withValues(alpha: 0.18) : Colors.transparent,
            borderRadius: BorderRadius.circular(16)),
          child: Icon(selected ? t.activeIcon : t.icon, size: 24,
            color: selected ? AppTheme.textPrimary : AppTheme.textMuted),
        ),
        const SizedBox(height: 4),
        Text(t.label, style: TextStyle(fontSize: 11,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          color: selected ? AppTheme.textPrimary : AppTheme.textMuted)),
      ]),
    ));
  }
}

class _WorkoutButton extends StatelessWidget {
  final bool active;
  final VoidCallback onTap;
  const _WorkoutButton({required this.active, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final button = Pressable(
      onTap: onTap,
      child: Container(
        width: 58, height: 58,
        decoration: BoxDecoration(
          gradient: active ? AppTheme.fireGradient : AppTheme.brandGradient,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [BoxShadow(
            color: (active ? AppTheme.fire : AppTheme.primary).withValues(alpha: 0.5),
            blurRadius: 18, offset: const Offset(0, 6))],
        ),
        child: Icon(active ? Icons.timer_rounded : Icons.add_rounded, color: Colors.white, size: 32),
      ),
    );
    return active
      ? button.animate(onPlay: (c) => c.repeat(reverse: true)).scaleXY(end: 1.06, duration: 900.ms)
      : button;
  }
}
