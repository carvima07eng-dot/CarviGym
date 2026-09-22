import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../config/theme.dart';

class HomeScreen extends StatelessWidget {
  final Widget child;
  const HomeScreen({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final location = GoRouterState.of(context).matchedLocation;
    int currentIndex = 0;
    if (location == '/' || location == '/feed') {
      currentIndex = 0;
    } else if (location.startsWith('/workout') || location == '/history') {
      currentIndex = 1;
    } else if (location.startsWith('/ranking')) {
      currentIndex = 2;
    } else if (location.startsWith('/stats') || location.startsWith('/badges') ||
               location.startsWith('/challenges')) {
      currentIndex = 3;
    } else if (location.startsWith('/profile') || location.startsWith('/conversations') ||
               location.startsWith('/friends') || location.startsWith('/routines')) {
      currentIndex = 4;
    }

    return Scaffold(
      body: child,
      bottomNavigationBar: NavigationBar(
        backgroundColor: AppTheme.surface,
        indicatorColor: AppTheme.primary.withValues(alpha: 0.2),
        selectedIndex: currentIndex,
        onDestinationSelected: (i) {
          switch (i) {
            case 0: context.go('/feed');
            case 1: context.go('/workout');
            case 2: context.go('/ranking');
            case 3: context.go('/stats');
            case 4: context.go('/profile');
          }
        },
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home), label: 'Inicio'),
          NavigationDestination(icon: Icon(Icons.fitness_center_outlined),
            selectedIcon: Icon(Icons.fitness_center), label: 'Entreno'),
          NavigationDestination(icon: Icon(Icons.leaderboard_outlined),
            selectedIcon: Icon(Icons.leaderboard), label: 'Ranking'),
          NavigationDestination(icon: Icon(Icons.bar_chart_outlined),
            selectedIcon: Icon(Icons.bar_chart), label: 'Stats'),
          NavigationDestination(icon: Icon(Icons.person_outlined),
            selectedIcon: Icon(Icons.person), label: 'Perfil'),
        ],
      ),
    );
  }
}
