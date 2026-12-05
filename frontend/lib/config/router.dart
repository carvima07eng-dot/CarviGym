import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../providers/auth_provider.dart';
import '../providers/stats_provider.dart';
import '../providers/workout_provider.dart';
import '../screens/anatomy/anatomy_studio_screen.dart';
import '../screens/auth/login_screen.dart';
import '../screens/auth/register_screen.dart';
import '../screens/boss/boss_fight_screen.dart';
import '../screens/chat/chat_screen.dart';
import '../screens/chat/conversations_screen.dart';
import '../screens/club/b2b_dashboard_screen.dart';
import '../screens/club/client_dossier_screen.dart';
import '../screens/club/club_hub_screen.dart';
import '../screens/club/gym_wallboard_screen.dart';
import '../screens/club/reception_kiosk_screen.dart';
import '../screens/coach/coach_screen.dart';
import '../screens/exercise/exercise_list_screen.dart';
import '../screens/form_coach/form_scanner_screen.dart';
import '../screens/friends/friends_screen.dart';
import '../screens/gamification/badges_screen.dart';
import '../screens/gamification/challenges_screen.dart';
import '../screens/home/dashboard_screen.dart';
import '../screens/home/home_screen.dart';
import '../screens/onboarding/setup_screen.dart';
import '../screens/onboarding/welcome_screen.dart';
import '../screens/profile/athlete_card_screen.dart';
import '../screens/profile/edit_profile_screen.dart';
import '../screens/profile/profile_screen.dart';
import '../screens/profile/user_profile_screen.dart';
import '../screens/program/mesocycle_planner_screen.dart';
import '../screens/progress/league_screen.dart';
import '../screens/ranking/ranking_screen.dart';
import '../screens/routine/create_routine_screen.dart';
import '../screens/routine/routine_detail_screen.dart';
import '../screens/routine/routines_screen.dart';
import '../screens/social/compare_screen.dart';
import '../screens/social/create_post_screen.dart';
import '../screens/social/feed_screen.dart';
import '../screens/stats/stats_screen.dart';
import '../screens/wellness/wellness_screen.dart';
import '../screens/workout/active_workout_screen.dart';
import '../screens/workout/workout_history_screen.dart';
import '../screens/workout/workout_summary_screen.dart';
import '../screens/wrapped/wrapped_screen.dart';
import '../widgets/ui/ui.dart';
import 'app_prefs.dart';
import 'tokens.dart';

final _positiveIntPattern = RegExp(r'^[1-9]\d*$');

bool _isPositiveId(String? raw) {
  if (raw == null || !_positiveIntPattern.hasMatch(raw)) return false;
  final parsed = int.tryParse(raw);
  return parsed != null && parsed > 0;
}

final routerProvider = Provider<GoRouter>((ref) {
  // Created once; auth changes only trigger a redirect re-evaluation, so screens
  // awaiting a login request are not torn down mid-flight.
  final authChanges = ValueNotifier<int>(0);
  ref.listen(authStateProvider, (_, __) => authChanges.value++);
  ref.onDispose(authChanges.dispose);

  final router = GoRouter(
    initialLocation: AppPrefs.introSeen ? '/login' : '/welcome',
    refreshListenable: authChanges,
    errorPageBuilder: (context, state) => NoTransitionPage<void>(
      key: state.pageKey,
      child: Scaffold(
        body: HeroAtmosphere(
          child: SafeArea(
            child: EmptyState(
              icon: Icons.explore_off_rounded,
              scene: EmptyScene.searchLens,
              title: 'Ruta no encontrada',
              message:
                  'La pantalla que buscas no existe o el enlace ya no es válido.',
              actionLabel: 'Volver al inicio',
              onAction: () => context.go('/'),
            ),
          ),
        ),
      ),
    ),
    redirect: (context, state) {
      final authState = ref.read(authStateProvider);
      if (authState.isLoading) return null;
      final isLoggedIn = authState.valueOrNull != null;
      final loc = state.matchedLocation;
      final isPublicRoute = loc == '/login' || loc == '/register' || loc == '/welcome';

      if (!isLoggedIn && !isPublicRoute) return AppPrefs.introSeen ? '/login' : '/welcome';
      if (isLoggedIn && isPublicRoute) return '/';
      return null;
    },
    routes: [
      GoRoute(path: '/welcome', builder: (_, __) => const WelcomeScreen()),
      GoRoute(path: '/tutorial', builder: (_, __) => const WelcomeScreen(replay: true)),
      GoRoute(path: '/login', builder: (_, __) => const LoginScreen()),
      GoRoute(path: '/register', builder: (_, __) => const RegisterScreen()),
      GoRoute(path: '/setup', builder: (_, __) => const SetupScreen()),
      GoRoute(
        path: '/workout/summary',
        redirect: (_, state) => state.extra is WorkoutResult ? null : '/',
        pageBuilder: (context, state) => _fadeUp(
          context,
          state,
          WorkoutSummaryScreen(result: state.extra as WorkoutResult),
        ),
      ),
      GoRoute(
        path: '/coach',
        pageBuilder: (context, state) => _fadeUp(context, state, const CoachScreen()),
      ),
      GoRoute(
        path: '/form-scanner',
        pageBuilder: (context, state) => _fadeUp(
          context,
          state,
          FormScannerScreen(
            args: state.extra is FormScannerArgs
                ? state.extra as FormScannerArgs
                : const FormScannerArgs(),
          ),
        ),
      ),
      GoRoute(
        path: '/club/:orgId/kiosk',
        redirect: (_, state) =>
            !_isPositiveId(state.pathParameters['orgId']) ? '/club' : null,
        pageBuilder: (context, state) => _fadeUp(
          context,
          state,
          ReceptionKioskScreen(orgId: int.parse(state.pathParameters['orgId']!)),
        ),
      ),
      GoRoute(
        path: '/club/:orgId/wallboard',
        redirect: (_, state) =>
            !_isPositiveId(state.pathParameters['orgId']) ? '/club' : null,
        pageBuilder: (context, state) => _fadeUp(
          context,
          state,
          GymWallboardScreen(orgId: int.parse(state.pathParameters['orgId']!)),
        ),
      ),
      GoRoute(
        path: '/card',
        pageBuilder: (context, state) => _fadeUp(context, state, const AthleteCardScreen()),
      ),
      GoRoute(
        path: '/wrapped',
        pageBuilder: (context, state) {
          final fallback = wrappedPeriod();
          final q = state.uri.queryParameters;
          final rawY = int.tryParse(q['y'] ?? '');
          final rawM = int.tryParse(q['m'] ?? '');
          final year = (rawY != null && rawY >= 2020 && rawY <= 2100) ? rawY : fallback.year;
          final month = (rawM != null && rawM >= 1 && rawM <= 12) ? rawM : fallback.month;
          return _fadeUp(context, state, WrappedScreen(year: year, month: month));
        },
      ),
      ShellRoute(
        builder: (_, __, child) => HomeScreen(child: child),
        routes: [
          GoRoute(
            path: '/',
            pageBuilder: (context, state) => _tabFade(context, state, const DashboardScreen()),
          ),
          GoRoute(path: '/workout', builder: (_, __) => const ActiveWorkoutScreen()),
          GoRoute(
            path: '/compare/:userId',
            redirect: (_, state) =>
                !_isPositiveId(state.pathParameters['userId']) ? '/' : null,
            builder: (_, state) =>
                CompareScreen(userId: int.parse(state.pathParameters['userId']!)),
          ),
          GoRoute(path: '/history', builder: (_, __) => const WorkoutHistoryScreen()),
          GoRoute(path: '/exercises', builder: (_, __) => const ExerciseListScreen()),
          GoRoute(
            path: '/ranking',
            pageBuilder: (context, state) => _tabFade(context, state, const RankingScreen()),
          ),
          GoRoute(
            path: '/boss',
            pageBuilder: (context, state) => _fadeUp(context, state, const BossFightScreen()),
          ),
          GoRoute(
            path: '/league',
            pageBuilder: (context, state) => _fadeUp(context, state, const LeagueScreen()),
          ),
          GoRoute(
            path: '/club',
            pageBuilder: (context, state) => _fadeUp(context, state, const ClubHubScreen()),
          ),
          GoRoute(
            path: '/club/:orgId/b2b',
            redirect: (_, state) =>
                !_isPositiveId(state.pathParameters['orgId']) ? '/club' : null,
            pageBuilder: (context, state) => _fadeUp(
              context,
              state,
              B2bDashboardScreen(orgId: int.parse(state.pathParameters['orgId']!)),
            ),
          ),
          GoRoute(
            path: '/club/:orgId/coaching/client/:userId',
            redirect: (_, state) =>
                (!_isPositiveId(state.pathParameters['orgId']) ||
                        !_isPositiveId(state.pathParameters['userId']))
                    ? '/club'
                    : null,
            pageBuilder: (context, state) => _fadeUp(
              context,
              state,
              ClientDossierScreen(
                orgId: int.parse(state.pathParameters['orgId']!),
                userId: int.parse(state.pathParameters['userId']!),
              ),
            ),
          ),
          GoRoute(
            path: '/anatomy',
            pageBuilder: (context, state) =>
                _fadeUp(context, state, const AnatomyStudioScreen()),
          ),
          GoRoute(
            path: '/programs',
            pageBuilder: (context, state) =>
                _fadeUp(context, state, const MesocyclePlannerScreen()),
          ),
          GoRoute(
            path: '/wellness',
            pageBuilder: (context, state) => _fadeUp(context, state, const WellnessScreen()),
          ),
          GoRoute(path: '/stats', builder: (_, __) => const StatsScreen()),
          GoRoute(path: '/badges', builder: (_, __) => const BadgesScreen()),
          GoRoute(path: '/challenges', builder: (_, __) => const ChallengesScreen()),
          GoRoute(
            path: '/feed',
            pageBuilder: (context, state) => _tabFade(context, state, const FeedScreen()),
          ),
          GoRoute(path: '/post/create', builder: (_, __) => const CreatePostScreen()),
          GoRoute(
            path: '/profile',
            pageBuilder: (context, state) => _tabFade(context, state, const ProfileScreen()),
          ),
          GoRoute(path: '/profile/edit', builder: (_, __) => const EditProfileScreen()),
          GoRoute(
            path: '/user/:id',
            redirect: (_, state) =>
                !_isPositiveId(state.pathParameters['id']) ? '/' : null,
            builder: (_, state) => UserProfileScreen(
              userId: int.parse(state.pathParameters['id']!),
            ),
          ),
          GoRoute(path: '/conversations', builder: (_, __) => const ConversationsScreen()),
          GoRoute(
            path: '/chat/:userId',
            redirect: (_, state) =>
                !_isPositiveId(state.pathParameters['userId']) ? '/conversations' : null,
            builder: (_, state) => ChatScreen(
              otherUserId: int.parse(state.pathParameters['userId']!),
            ),
          ),
          GoRoute(path: '/friends', builder: (_, __) => const FriendsScreen()),
          GoRoute(path: '/routines', builder: (_, __) => const RoutinesScreen()),
          GoRoute(path: '/routines/create', builder: (_, __) => const CreateRoutineScreen()),
          GoRoute(
            path: '/routines/:id',
            redirect: (_, state) =>
                !_isPositiveId(state.pathParameters['id']) ? '/routines' : null,
            builder: (_, state) => RoutineDetailScreen(
              routineId: int.parse(state.pathParameters['id']!),
            ),
          ),
        ],
      ),
    ],
  );

  ref.onDispose(router.dispose);
  return router;
});

/// Fade with a short rise, honoring platform reduced motion with zero leaked listeners.
CustomTransitionPage<void> _fadeUp(
  BuildContext context,
  GoRouterState state,
  Widget child,
) {
  final disableAnimations = MediaQuery.disableAnimationsOf(context);
  return CustomTransitionPage<void>(
    key: state.pageKey,
    child: child,
    transitionDuration: disableAnimations ? Duration.zero : AppMotion.medium,
    reverseTransitionDuration: disableAnimations ? Duration.zero : AppMotion.normal,
    transitionsBuilder: (ctx, animation, __, child) {
      if (disableAnimations || MediaQuery.disableAnimationsOf(ctx)) {
        return child;
      }
      final opacity = animation.drive(CurveTween(curve: AppMotion.curveStandard));
      final offset = animation.drive(
        Tween<Offset>(begin: const Offset(0, 0.05), end: Offset.zero)
            .chain(CurveTween(curve: AppMotion.curveStandard)),
      );
      return FadeTransition(
        opacity: opacity,
        child: SlideTransition(position: offset, child: child),
      );
    },
  );
}

/// Sleek 180ms peer-tab cross-fade for top-level shell tabs, honoring reduced motion.
CustomTransitionPage<void> _tabFade(
  BuildContext context,
  GoRouterState state,
  Widget child,
) {
  final disableAnimations = MediaQuery.disableAnimationsOf(context);
  final duration =
      disableAnimations ? Duration.zero : const Duration(milliseconds: 180);
  return CustomTransitionPage<void>(
    key: state.pageKey,
    child: child,
    transitionDuration: duration,
    reverseTransitionDuration: duration,
    transitionsBuilder: (ctx, animation, _, child) {
      if (disableAnimations || MediaQuery.disableAnimationsOf(ctx)) {
        return child;
      }
      return FadeTransition(
        opacity: animation.drive(CurveTween(curve: Curves.easeOutCubic)),
        child: child,
      );
    },
  );
}
