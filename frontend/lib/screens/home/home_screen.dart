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

class _ShortcutItem {
  final String route;
  final IconData icon;
  final String label;
  final bool pushRoute;
  const _ShortcutItem(this.route, this.icon, this.label, {this.pushRoute = false});
}

const _shortcuts = [
  _ShortcutItem('/anatomy', Icons.accessibility_new_rounded, 'Estudio 3D'),
  _ShortcutItem('/programs', Icons.calendar_month_rounded, 'Mesociclos IA'),
  _ShortcutItem('/club', Icons.apartment_rounded, 'Clubs & B2B'),
  _ShortcutItem('/form-scanner', Icons.videocam_rounded, 'Spotter IA', pushRoute: true),
  _ShortcutItem('/wellness', Icons.favorite_rounded, 'Nutrición & Wellness'),
  _ShortcutItem('/boss', Icons.whatshot_rounded, 'Boss Fight'),
  _ShortcutItem('/coach', Icons.auto_awesome_rounded, 'Coach IA', pushRoute: true),
  _ShortcutItem('/card', Icons.style_rounded, 'Carta 3D', pushRoute: true),
];

class HomeScreen extends ConsumerWidget {
  final Widget child;
  const HomeScreen({super.key, required this.child});

  static const double desktopBreakpoint = 960;

  static bool _isImmersiveRoute(String location) =>
      location.endsWith('/kiosk') ||
      location.endsWith('/wallboard') ||
      location.startsWith('/form-scanner');

  static int? _tabFor(String location) {
    if (location.startsWith('/workout') ||
        location.startsWith('/chat/') ||
        location.startsWith('/wellness') ||
        location.startsWith('/anatomy') ||
        location.startsWith('/programs') ||
        location.endsWith('/b2b') ||
        location.contains('/coaching/') ||
        _isImmersiveRoute(location)) {
      return null;
    }
    if (location.startsWith('/feed') ||
        location.startsWith('/post') ||
        location.startsWith('/user') ||
        location.startsWith('/conversations') ||
        location.startsWith('/friends')) {
      return 1;
    }
    if (location.startsWith('/ranking') ||
        location.startsWith('/compare') ||
        location.startsWith('/boss')) {
      return 2;
    }
    if (location.startsWith('/profile') ||
        location.startsWith('/routines') ||
        location.startsWith('/history') ||
        location.startsWith('/stats') ||
        location.startsWith('/badges') ||
        location.startsWith('/challenges') ||
        location.startsWith('/exercises')) {
      return 3;
    }
    return 0;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final location = GoRouterState.of(context).matchedLocation;
    final workoutActive = ref.watch(activeWorkoutProvider).valueOrNull != null;
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= desktopBreakpoint;
    final immersive = _isImmersiveRoute(location);

    if (isDesktop) {
      return CommandPaletteShortcuts(
        child: Scaffold(
          body: Row(
            children: [
              if (!immersive)
                _DesktopSidebar(
                  location: location,
                  workoutActive: workoutActive,
                  onNavigate: (route, {bool push = false}) {
                    AppTheme.tap();
                    if (push) {
                      context.push(route);
                    } else {
                      context.go(route);
                    }
                  },
                  onWorkout: () {
                    AppTheme.impact();
                    context.go('/workout');
                  },
                  onSearch: () {
                    AppTheme.tap();
                    showCommandPalette(context, ref);
                  },
                ),
              Expanded(child: child),
            ],
          ),
        ),
      );
    }

    final index = _tabFor(location);
    return CommandPaletteShortcuts(
      child: Scaffold(
        extendBody: true,
        body: child,
        bottomNavigationBar: index == null
            ? null
            : _BottomBar(
                index: index,
                workoutActive: workoutActive,
                onTab: (i) => context.go(_tabs[i].route),
                onWorkout: () {
                  AppTheme.impact();
                  context.go('/workout');
                },
              ),
      ),
    );
  }
}

class _DesktopSidebar extends StatelessWidget {
  final String location;
  final bool workoutActive;
  final void Function(String route, {bool push}) onNavigate;
  final VoidCallback onWorkout;
  final VoidCallback onSearch;

  const _DesktopSidebar({
    required this.location,
    required this.workoutActive,
    required this.onNavigate,
    required this.onWorkout,
    required this.onSearch,
  });

  bool _isPrimaryActive(String route) {
    if (route == '/') return location == '/';
    if (route == '/feed') {
      return location.startsWith('/feed') ||
          location.startsWith('/post') ||
          location.startsWith('/user') ||
          location.startsWith('/conversations') ||
          location.startsWith('/friends') ||
          location.startsWith('/chat/');
    }
    if (route == '/ranking') {
      return location.startsWith('/ranking') ||
          location.startsWith('/compare') ||
          location.startsWith('/league');
    }
    if (route == '/profile') {
      return location.startsWith('/profile') ||
          location.startsWith('/routines') ||
          location.startsWith('/history') ||
          location.startsWith('/stats') ||
          location.startsWith('/badges') ||
          location.startsWith('/challenges') ||
          location.startsWith('/exercises');
    }
    return location.startsWith(route);
  }

  bool _isShortcutActive(String route) => location.startsWith(route);

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final ctaGradient = workoutActive ? AppTheme.fireGradient : brand.brandGradient;
    final ctaFg = workoutActive
        ? pickOnGradient(AppTheme.fireGradient.colors)
        : brand.onBrandGradient;
    final ctaGlow = workoutActive ? AppTheme.fire : brand.primary;

    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          width: 248,
          height: double.infinity,
          decoration: BoxDecoration(
            color: AppTheme.surface.withValues(alpha: 0.9),
            border: const Border(right: BorderSide(color: AppTheme.border)),
          ),
          child: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Brand / White-Label Club Header
                  Pressable(
                    onTap: () => onNavigate('/'),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            gradient: brand.brandGradient,
                            borderRadius: BorderRadius.circular(13),
                            boxShadow: [
                              BoxShadow(
                                color: brand.primary.withValues(alpha: 0.4),
                                blurRadius: 14,
                              ),
                            ],
                          ),
                          child: Icon(
                            brand.isWhiteLabeled
                                ? Icons.apartment_rounded
                                : Icons.fitness_center_rounded,
                            color: brand.onBrandGradient,
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                brand.isWhiteLabeled
                                    ? brand.clubName.toUpperCase()
                                    : 'CARVIGYM',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTheme.display(22).copyWith(letterSpacing: 1.0),
                              ),
                              Text(
                                brand.isWhiteLabeled
                                    ? (brand.clubTagline?.isNotEmpty == true
                                        ? brand.clubTagline!
                                        : 'Club · CarviGym')
                                    : 'PERFORMANCE OS',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 1.1,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),

                  // Prominent Workout CTA
                  Pressable(
                    onTap: onWorkout,
                    child: Container(
                      height: 48,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      decoration: BoxDecoration(
                        gradient: ctaGradient,
                        borderRadius: BorderRadius.circular(15),
                        boxShadow: [
                          BoxShadow(
                            color: ctaGlow.withValues(alpha: 0.35),
                            blurRadius: 18,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            workoutActive ? Icons.timer_rounded : Icons.add_rounded,
                            color: ctaFg,
                            size: 22,
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              workoutActive ? 'Entreno activo' : 'Entrenar',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: ctaFg,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Quick Command Palette Trigger Pill (Ctrl+K)
                  Semantics(
                    button: true,
                    label: 'Buscar · Ctrl+K',
                    child: Pressable(
                      key: const Key('sidebar_command_palette_trigger'),
                      onTap: onSearch,
                      pressedScale: 0.98,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                        decoration: BoxDecoration(
                          color: AppTheme.card.withValues(alpha: 0.85),
                          borderRadius: BorderRadius.circular(13),
                          border: Border.all(
                            color: AppTheme.border.withValues(alpha: 0.95),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.search_rounded,
                              size: 16,
                              color: AppTheme.textSecondary,
                            ),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                'Buscar',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: AppTheme.surface,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: AppTheme.border),
                              ),
                              child: const Text(
                                'Ctrl+K',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.textSecondary,
                                  letterSpacing: 0.3,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),

                  // Primary Navigation
                  const Padding(
                    padding: EdgeInsets.only(left: 10, bottom: 8),
                    child: Text('NAVEGACIÓN', style: AppTheme.label),
                  ),
                  for (final tab in _tabs)
                    _SidebarNavTile(
                      icon: _isPrimaryActive(tab.route) ? tab.activeIcon : tab.icon,
                      label: tab.label,
                      selected: _isPrimaryActive(tab.route),
                      accent: brand.primary,
                      onTap: () => onNavigate(tab.route),
                    ),

                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 14),
                    child: Divider(height: 1),
                  ),

                  // Flagship Shortcuts
                  const Padding(
                    padding: EdgeInsets.only(left: 10, bottom: 8),
                    child: Text('ACCESOS DIRECTOS', style: AppTheme.label),
                  ),
                  for (final item in _shortcuts)
                    _SidebarNavTile(
                      icon: item.icon,
                      label: item.label,
                      selected: _isShortcutActive(item.route),
                      accent: brand.primary,
                      onTap: () => onNavigate(item.route, push: item.pushRoute),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SidebarNavTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  const _SidebarNavTile({
    required this.icon,
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Pressable(
        onTap: onTap,
        pressedScale: 0.98,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: selected ? accent.withValues(alpha: 0.16) : Colors.transparent,
            borderRadius: BorderRadius.circular(13),
            border: selected ? Border.all(color: accent.withValues(alpha: 0.35)) : null,
          ),
          child: Row(
            children: [
              Icon(
                icon,
                size: 20,
                color: selected ? accent : AppTheme.textSecondary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? AppTheme.textPrimary : AppTheme.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  final int index;
  final bool workoutActive;
  final ValueChanged<int> onTab;
  final VoidCallback onWorkout;
  const _BottomBar({
    required this.index,
    required this.workoutActive,
    required this.onTab,
    required this.onWorkout,
  });

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).padding.bottom;
    final brand = BrandTheme.of(context);
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          padding: EdgeInsets.fromLTRB(8, 8, 8, 8 + bottom),
          decoration: BoxDecoration(
            color: AppTheme.surface.withValues(alpha: 0.82),
            border: const Border(top: BorderSide(color: AppTheme.border)),
          ),
          child: Row(children: [
            _item(0, brand.primary),
            _item(1, brand.primary),
            // heightFactor keeps Center from expanding the bar to the whole screen height
            Expanded(
              child: Center(
                heightFactor: 1,
                child: _WorkoutButton(active: workoutActive, onTap: onWorkout),
              ),
            ),
            _item(2, brand.primary),
            _item(3, brand.primary),
          ]),
        ),
      ),
    );
  }

  Widget _item(int i, Color accent) {
    final t = _tabs[i];
    final selected = i == index;
    return Expanded(
      child: Pressable(
        onTap: () => onTab(i),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          AnimatedContainer(
            duration: 250.ms,
            curve: Curves.easeOut,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            decoration: BoxDecoration(
              color: selected ? accent.withValues(alpha: 0.18) : Colors.transparent,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(
              selected ? t.activeIcon : t.icon,
              size: 24,
              color: selected ? AppTheme.textPrimary : AppTheme.textMuted,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            t.label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? AppTheme.textPrimary : AppTheme.textMuted,
            ),
          ),
        ]),
      ),
    );
  }
}

class _WorkoutButton extends StatelessWidget {
  final bool active;
  final VoidCallback onTap;
  const _WorkoutButton({required this.active, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final button = Tooltip(
      message: active ? 'Ir al entrenamiento activo' : 'Empezar entrenamiento',
      child: Pressable(
        onTap: onTap,
        child: Container(
          width: 58,
          height: 58,
          decoration: BoxDecoration(
            gradient: active ? AppTheme.fireGradient : brand.brandGradient,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: (active ? AppTheme.fire : brand.primary).withValues(alpha: 0.5),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Icon(
            active ? Icons.timer_rounded : Icons.add_rounded,
            color: active ? pickOnGradient(AppTheme.fireGradient.colors) : brand.onBrandGradient,
            size: 32,
          ),
        ),
      ),
    );
    return active
        ? button.animate(onPlay: (c) => c.repeat(reverse: true)).scaleXY(end: 1.06, duration: 900.ms)
        : button;
  }
}
