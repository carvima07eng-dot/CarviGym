import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/theme.dart';
import '../../config/tokens.dart';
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

  static const double tabletBreakpoint = AppBreakpoints.tablet;
  static const double desktopBreakpoint = AppBreakpoints.desktop;

  static bool _isImmersiveRoute(String location) =>
      location.endsWith('/kiosk') ||
      location.endsWith('/wallboard') ||
      location.startsWith('/form-scanner');

  /// Single source of truth mapping a route location to a mobile bottom-dock tab
  /// index (`0..3`), or `null` when the dock should stay hidden.
  static int? tabForLocation(String location) {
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
        location.startsWith('/league') ||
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
    if (location == '/' || location.startsWith('/club')) {
      return 0;
    }
    return 0;
  }

  /// Unified active matcher for Desktop Sidebar & Tablet Rail primary items.
  /// Flagship shortcut destinations (`/club`, `/boss`) highlight their shortcut
  /// entry without double-highlighting a primary tab, while `/league` maps to
  /// `/ranking` consistently across all three viewport tiers.
  static bool isPrimaryNavActive(String location, String route) {
    if (location.startsWith('/club') || location.startsWith('/boss')) {
      return false;
    }
    if (location.startsWith('/chat/')) {
      return route == '/feed';
    }
    final tabIdx = tabForLocation(location);
    if (tabIdx == null) return false;
    return _tabs[tabIdx].route == route;
  }

  static bool isShortcutNavActive(String location, String route) =>
      location.startsWith(route);

  static bool _safeCanPop(BuildContext context) {
    final router = GoRouter.maybeOf(context);
    if (router == null) return false;
    if (router.routerDelegate.currentConfiguration.matches.isEmpty) {
      return false;
    }
    try {
      return router.canPop();
    } catch (_) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final location = GoRouterState.of(context).matchedLocation;
    final workoutActive =
        ref.watch(activeWorkoutProvider.select((s) => s.valueOrNull != null));
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = AppBreakpoints.isDesktop(width);
    final isTablet = AppBreakpoints.isTablet(width);
    final immersive = _isImmersiveRoute(location);
    final canSystemPop = location == '/' || _safeCanPop(context);

    void navigate(String route, {bool push = false}) {
      if (push) {
        context.push(route);
      } else {
        context.go(route);
      }
    }

    void openWorkout() {
      AppTheme.impact();
      context.go('/workout');
    }

    void openSearch() {
      showCommandPalette(context, ref);
    }

    Widget shell;
    if (isDesktop) {
      shell = Scaffold(
        body: Row(
          children: [
            if (!immersive)
              _DesktopSidebar(
                location: location,
                workoutActive: workoutActive,
                onNavigate: navigate,
                onWorkout: openWorkout,
                onSearch: openSearch,
              ),
            Expanded(child: child),
          ],
        ),
      );
    } else if (isTablet) {
      shell = Scaffold(
        body: Row(
          children: [
            if (!immersive)
              _TabletRail(
                location: location,
                workoutActive: workoutActive,
                onNavigate: navigate,
                onWorkout: openWorkout,
                onSearch: openSearch,
              ),
            Expanded(child: child),
          ],
        ),
      );
    } else {
      final index = tabForLocation(location);
      shell = Scaffold(
        extendBody: true,
        body: child,
        bottomNavigationBar: index == null
            ? null
            : _FloatingGlassDock(
                index: index,
                workoutActive: workoutActive,
                onTab: (i) => context.go(_tabs[i].route),
                onWorkout: openWorkout,
              ),
      );
    }

    Widget root = PopScope(
      key: const Key('home_pop_scope'),
      canPop: canSystemPop,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && location != '/') {
          context.go('/');
        }
      },
      child: CommandPaletteShortcuts(child: shell),
    );

    if (Router.maybeOf(context)?.backButtonDispatcher != null) {
      root = BackButtonListener(
        onBackButtonPressed: () async {
          if (location == '/' || _safeCanPop(context)) {
            return false;
          }
          final rootNav = Navigator.maybeOf(context, rootNavigator: true);
          if (rootNav != null && rootNav.canPop()) {
            return false;
          }
          context.go('/');
          return true;
        },
        child: root,
      );
    }

    return root;
  }
}

/// Layered obsidian sidebar surface with subtle top brand radial wash (zero no-op BackdropFilter).
class _ObsidianRailSurface extends StatelessWidget {
  final double width;
  final Widget child;

  const _ObsidianRailSurface({
    super.key,
    required this.width,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    return Container(
      width: width,
      height: double.infinity,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF171728),
            AppTheme.surface,
            Color(0xFF0E0E1A),
          ],
        ),
        border: Border(right: BorderSide(color: AppTheme.border)),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 220,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(-0.55, -0.75),
                    radius: 1.35,
                    colors: [
                      brand.primary.withValues(alpha: 0.14),
                      brand.secondary.withValues(alpha: 0.05),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),
          child,
        ],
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

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final ctaGradient = workoutActive ? AppTheme.fireGradient : brand.brandGradient;
    final ctaFg = workoutActive
        ? pickOnGradient(AppTheme.fireGradient.colors)
        : brand.onBrandGradient;
    final ctaGlow = workoutActive ? AppTheme.fire : brand.primary;

    return _ObsidianRailSurface(
      key: const Key('home_desktop_sidebar'),
      width: 248,
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Brand / White-Label Club Header
              Pressable(
                onTap: () => onNavigate('/'),
                borderRadius: BorderRadius.circular(13),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 2),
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
              ),
              const SizedBox(height: 18),

              // Prominent Workout CTA (single impact haptic + pulsing live dot when active)
              Pressable(
                onTap: onWorkout,
                haptic: false,
                borderRadius: BorderRadius.circular(15),
                child: Container(
                  height: 48,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: BoxDecoration(
                    gradient: ctaGradient,
                    borderRadius: BorderRadius.circular(15),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.20),
                      width: 0.9,
                    ),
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
                      if (workoutActive) ...[
                        const SizedBox(width: 8),
                        _LiveStatusDot(
                          key: const Key('sidebar_workout_live_dot'),
                          color: ctaFg,
                          animate: !disableAnimations,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Quick Command Palette Trigger Pill (Ctrl+K)
              Pressable(
                key: const Key('sidebar_command_palette_trigger'),
                onTap: onSearch,
                pressedScale: 0.98,
                semanticLabel: 'Buscar · Ctrl+K',
                borderRadius: BorderRadius.circular(13),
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
                          border: Border.all(
                            color: brand.primary.withValues(alpha: 0.28),
                          ),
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
              const SizedBox(height: 18),

              // Primary Navigation
              const Padding(
                padding: EdgeInsets.only(left: 10, bottom: 8),
                child: Text('NAVEGACIÓN', style: AppTheme.label),
              ),
              for (final tab in _tabs)
                _SidebarNavTile(
                  icon: HomeScreen.isPrimaryNavActive(location, tab.route)
                      ? tab.activeIcon
                      : tab.icon,
                  label: tab.label,
                  selected: HomeScreen.isPrimaryNavActive(location, tab.route),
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
                  selected: HomeScreen.isShortcutNavActive(location, item.route),
                  onTap: () => onNavigate(item.route, push: item.pushRoute),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Sleek 76px obsidian icon rail for tablet viewports (`680..1023px`).
class _TabletRail extends StatelessWidget {
  final String location;
  final bool workoutActive;
  final void Function(String route, {bool push}) onNavigate;
  final VoidCallback onWorkout;
  final VoidCallback onSearch;

  const _TabletRail({
    required this.location,
    required this.workoutActive,
    required this.onNavigate,
    required this.onWorkout,
    required this.onSearch,
  });

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final ctaGradient = workoutActive ? AppTheme.fireGradient : brand.brandGradient;
    final ctaFg = workoutActive
        ? pickOnGradient(AppTheme.fireGradient.colors)
        : brand.onBrandGradient;
    final ctaGlow = workoutActive ? AppTheme.fire : brand.primary;

    Widget workoutOrb = Pressable(
      key: const Key('tablet_rail_workout_button'),
      onTap: onWorkout,
      haptic: false,
      tooltip: workoutActive ? 'Entreno activo' : 'Entrenar',
      semanticLabel: workoutActive ? 'Ir al entrenamiento activo' : 'Empezar entrenamiento',
      borderRadius: BorderRadius.circular(16),
      child: Container(
        width: 46,
        height: 46,
        decoration: BoxDecoration(
          gradient: ctaGradient,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.22),
            width: 0.9,
          ),
          boxShadow: [
            BoxShadow(
              color: ctaGlow.withValues(alpha: 0.42),
              blurRadius: 14,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Icon(
              workoutActive ? Icons.timer_rounded : Icons.add_rounded,
              color: ctaFg,
              size: 24,
            ),
            if (workoutActive)
              Positioned(
                top: 6,
                right: 6,
                child: _LiveStatusDot(
                  color: ctaFg,
                  animate: !disableAnimations,
                ),
              ),
          ],
        ),
      ),
    );

    return _ObsidianRailSurface(
      key: const Key('home_tablet_rail'),
      width: 76,
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
          child: Column(
            children: [
              // Brand crest
              Pressable(
                onTap: () => onNavigate('/'),
                tooltip: brand.isWhiteLabeled ? brand.clubName : 'CarviGym',
                semanticLabel: 'Inicio',
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    gradient: brand.brandGradient,
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: [
                      BoxShadow(
                        color: brand.primary.withValues(alpha: 0.38),
                        blurRadius: 12,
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
              ),
              const SizedBox(height: 14),

              // Workout orb
              workoutOrb,
              const SizedBox(height: 10),

              // Ctrl+K search trigger
              Pressable(
                key: const Key('tablet_rail_search_button'),
                onTap: onSearch,
                tooltip: 'Buscar · Ctrl+K',
                semanticLabel: 'Buscar · Ctrl+K',
                borderRadius: BorderRadius.circular(13),
                child: Container(
                  width: 44,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppTheme.card.withValues(alpha: 0.85),
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: const Icon(
                    Icons.search_rounded,
                    size: 19,
                    color: AppTheme.textSecondary,
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // Primary icons
              for (final tab in _tabs)
                _RailIconTile(
                  icon: HomeScreen.isPrimaryNavActive(location, tab.route)
                      ? tab.activeIcon
                      : tab.icon,
                  tooltip: tab.label,
                  selected: HomeScreen.isPrimaryNavActive(location, tab.route),
                  onTap: () => onNavigate(tab.route),
                ),

              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12, horizontal: 6),
                child: Divider(height: 1),
              ),

              // Flagship shortcut icons
              for (final item in _shortcuts)
                _RailIconTile(
                  icon: item.icon,
                  tooltip: item.label,
                  selected: HomeScreen.isShortcutNavActive(location, item.route),
                  onTap: () => onNavigate(item.route, push: item.pushRoute),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RailIconTile extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool selected;
  final VoidCallback onTap;

  const _RailIconTile({
    required this.icon,
    required this.tooltip,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final duration =
        disableAnimations ? Duration.zero : const Duration(milliseconds: 180);

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Pressable(
        onTap: onTap,
        tooltip: tooltip,
        semanticLabel: tooltip,
        borderRadius: BorderRadius.circular(14),
        child: AnimatedContainer(
          duration: duration,
          curve: Curves.easeOut,
          width: 48,
          height: 44,
          decoration: BoxDecoration(
            color: selected ? brand.primary.withValues(alpha: 0.18) : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? brand.primary.withValues(alpha: 0.42)
                  : Colors.transparent,
            ),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (selected)
                Positioned(
                  left: 3,
                  child: Container(
                    width: 3,
                    height: 18,
                    decoration: BoxDecoration(
                      gradient: brand.brandGradient,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              Icon(
                icon,
                size: 21,
                color: selected ? brand.primary : AppTheme.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LiveStatusDot extends StatelessWidget {
  final Color color;
  final bool animate;

  const _LiveStatusDot({
    super.key,
    required this.color,
    required this.animate,
  });

  @override
  Widget build(BuildContext context) {
    final isDarkCore = color.computeLuminance() < 0.2;
    final dot = Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color,
        border: isDarkCore
            ? Border.all(
                color: Colors.white.withValues(alpha: 0.45),
                width: 1.0,
              )
            : null,
        boxShadow: [
          BoxShadow(
            color: (isDarkCore ? Colors.white : color)
                .withValues(alpha: isDarkCore ? 0.35 : 0.65),
            blurRadius: 6,
            spreadRadius: 1,
          ),
        ],
      ),
    );
    if (!animate) return dot;
    return dot
        .animate(onPlay: (c) => c.repeat(reverse: true))
        .scaleXY(begin: 0.85, end: 1.25, duration: 900.ms, curve: Curves.easeInOut)
        .fade(begin: 0.65, end: 1.0, duration: 900.ms, curve: Curves.easeInOut);
  }
}

class _SidebarNavTile extends StatefulWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _SidebarNavTile({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  State<_SidebarNavTile> createState() => _SidebarNavTileState();
}

class _SidebarNavTileState extends State<_SidebarNavTile> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final accent = brand.primary;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final duration =
        disableAnimations ? Duration.zero : const Duration(milliseconds: 180);
    final borderRadius = BorderRadius.circular(13);

    final Color bgColor;
    if (widget.selected) {
      bgColor = accent.withValues(alpha: _hovered ? 0.20 : 0.16);
    } else if (_hovered || _focused) {
      bgColor = Colors.white.withValues(alpha: 0.045);
    } else {
      bgColor = Colors.transparent;
    }

    final Color borderColor;
    if (widget.selected) {
      borderColor = accent.withValues(alpha: _hovered ? 0.48 : 0.36);
    } else if (_hovered) {
      borderColor = Colors.white.withValues(alpha: 0.09);
    } else {
      borderColor = Colors.transparent;
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Pressable(
        onTap: widget.onTap,
        pressedScale: 0.98,
        borderRadius: borderRadius,
        showHoverOverlay: false,
        onHoverChanged: (v) {
          if (_hovered != v) setState(() => _hovered = v);
        },
        onFocusChanged: (v) {
          if (_focused != v) setState(() => _focused = v);
        },
        child: AnimatedContainer(
          duration: duration,
          curve: Curves.easeOut,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: borderRadius,
            border: Border.all(color: borderColor),
          ),
          child: Row(
            children: [
              AnimatedContainer(
                duration: duration,
                curve: Curves.easeOut,
                width: 3,
                height: widget.selected ? 18 : 0,
                decoration: BoxDecoration(
                  gradient: brand.brandGradient,
                  borderRadius: BorderRadius.circular(2),
                  boxShadow: widget.selected
                      ? [
                          BoxShadow(
                            color: accent.withValues(alpha: 0.5),
                            blurRadius: 6,
                          ),
                        ]
                      : null,
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                widget.icon,
                size: 20,
                color: widget.selected
                    ? accent
                    : (_hovered ? AppTheme.textPrimary : AppTheme.textSecondary),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: widget.selected ? FontWeight.w700 : FontWeight.w500,
                    color: (widget.selected || _hovered)
                        ? AppTheme.textPrimary
                        : AppTheme.textSecondary,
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

/// Floating Obsidian Glass Dock for mobile viewports (`< 680px`) with a
/// protruding center [_WorkoutButton] that remains 100% hit-testable inside
/// the dock's layout bounds.
class _FloatingGlassDock extends StatelessWidget {
  final int index;
  final bool workoutActive;
  final ValueChanged<int> onTab;
  final VoidCallback onWorkout;

  const _FloatingGlassDock({
    required this.index,
    required this.workoutActive,
    required this.onTab,
    required this.onWorkout,
  });

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final brand = BrandTheme.of(context);
    final dockRadius = BorderRadius.circular(AppRadii.dock);

    return Padding(
      padding: EdgeInsets.fromLTRB(14, 0, 14, 10 + bottom),
      child: Align(
        alignment: Alignment.bottomCenter,
        heightFactor: 1.0,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Stack(
            key: const Key('home_floating_dock'),
            clipBehavior: Clip.none,
            alignment: Alignment.bottomCenter,
            children: [
              // Top 12px clearance keeps the protruding WorkoutButton fully inside hit-test bounds
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: dockRadius,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.48),
                        blurRadius: 28,
                        offset: const Offset(0, 12),
                      ),
                      BoxShadow(
                        color: brand.primary.withValues(alpha: 0.14),
                        blurRadius: 24,
                        spreadRadius: -6,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: dockRadius,
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: dockRadius,
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              AppTheme.cardHigh.withValues(alpha: 0.84),
                              AppTheme.surface.withValues(alpha: 0.90),
                            ],
                          ),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.12),
                            width: 1.0,
                          ),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Top specular hairline
                            Container(
                              height: 1.0,
                              margin: const EdgeInsets.symmetric(horizontal: 24),
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    Colors.transparent,
                                    brand.primary.withValues(alpha: 0.50),
                                    Colors.white.withValues(alpha: 0.32),
                                    brand.secondary.withValues(alpha: 0.36),
                                    Colors.transparent,
                                  ],
                                ),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(6, 6, 6, 7),
                              child: Row(
                                children: [
                                  _item(0, brand, disableAnimations),
                                  _item(1, brand, disableAnimations),
                                  const SizedBox(width: 68),
                                  _item(2, brand, disableAnimations),
                                  _item(3, brand, disableAnimations),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              // Protruding center Workout CTA floating cleanly over the dock rim
              Positioned(
                top: 0,
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(23),
                    color: AppTheme.background.withValues(alpha: 0.72),
                  ),
                  child: _WorkoutButton(active: workoutActive, onTap: onWorkout),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _item(int i, BrandTheme brand, bool disableAnimations) {
    final t = _tabs[i];
    final selected = i == index;
    return Expanded(
      child: Pressable(
        onTap: () => onTab(i),
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: disableAnimations ? Duration.zero : 220.ms,
                curve: Curves.easeOut,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  gradient: selected
                      ? LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            brand.primary.withValues(alpha: 0.26),
                            brand.secondary.withValues(alpha: 0.14),
                          ],
                        )
                      : null,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: selected
                        ? brand.primary.withValues(alpha: 0.42)
                        : Colors.transparent,
                    width: 0.9,
                  ),
                ),
                child: Icon(
                  selected ? t.activeIcon : t.icon,
                  size: 22,
                  color: selected
                      ? brand.primary
                      : AppTheme.textSecondary.withValues(alpha: 0.90),
                ),
              ),
              const SizedBox(height: 3),
              Text(
                t.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? AppTheme.textPrimary : AppTheme.textSecondary,
                ),
              ),
            ],
          ),
        ),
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
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final button = Pressable(
      onTap: onTap,
      haptic: false,
      tooltip: active ? 'Ir al entrenamiento activo' : 'Empezar entrenamiento',
      borderRadius: BorderRadius.circular(20),
      child: Container(
        width: 58,
        height: 58,
        decoration: BoxDecoration(
          gradient: active ? AppTheme.fireGradient : brand.brandGradient,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.24),
            width: 1.0,
          ),
          boxShadow: [
            BoxShadow(
              color: (active ? AppTheme.fire : brand.primary).withValues(alpha: 0.52),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Icon(
          active ? Icons.timer_rounded : Icons.add_rounded,
          color: active
              ? pickOnGradient(AppTheme.fireGradient.colors)
              : brand.onBrandGradient,
          size: 32,
        ),
      ),
    );
    return (active && !disableAnimations)
        ? button
            .animate(onPlay: (c) => c.repeat(reverse: true))
            .scaleXY(end: 1.06, duration: 900.ms)
        : button;
  }
}
