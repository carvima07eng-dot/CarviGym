import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/ranks.dart';
import '../../config/theme.dart';
import '../../models/ranking.dart';
import '../../models/stats.dart';
import '../../models/user.dart';
import '../../providers/auth_provider.dart';
import '../../providers/gamification_provider.dart';
import '../../providers/organization_provider.dart';
import '../../providers/progress_provider.dart';
import '../../providers/ranking_provider.dart';
import '../../providers/stats_provider.dart';
import '../../providers/user_provider.dart';
import '../../repositories/api_client.dart';
import '../../services/local_server.dart';
import '../../widgets/common/avatar_widget.dart';
import '../../widgets/common/server_settings.dart';
import '../../widgets/ui/ui.dart';
import 'athlete_card_screen.dart';

const goalLabels = {
  'HYPERTROPHY': 'Ganar músculo', 'STRENGTH': 'Ganar fuerza', 'FAT_LOSS': 'Perder grasa',
  'ENDURANCE': 'Resistencia', 'GENERAL': 'Estar en forma',
};
const levelLabels = {'BEGINNER': 'Principiante', 'INTERMEDIATE': 'Intermedio', 'ADVANCED': 'Avanzado'};

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(myProfileProvider);
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    return Scaffold(
      body: profile.when(
        loading: () => const ResponsiveContainer(
          maxWidth: 960,
          child: _ProfileSkeleton(),
        ),
        error: (e, _) => ErrorState(apiErrorMessage(e), onRetry: () => ref.invalidate(myProfileProvider)),
        data: (user) {
          final menuItems = <Widget>[
            const _BestRankCard(),
            const _Group('Experiencias CarviGym'),
            _item(context, brand, Icons.view_in_ar_rounded, 'Estudio 3D', '/anatomy'),
            _item(context, brand, Icons.calendar_month_rounded, 'Mesociclo IA', '/programs'),
            _item(context, brand, Icons.auto_awesome_rounded, 'Coach IA', '/coach'),
            _item(context, brand, Icons.business_center_rounded, 'CarviGym Clubs & Empresas B2B', '/club'),
            _item(context, brand, Icons.restaurant_rounded, 'Nutrición, Agua y Bienestar', '/wellness'),
            _item(context, brand, Icons.style_rounded, 'Mi Carta Holográfica 3D', '/card'),
            _item(context, brand, Icons.videocam_rounded, 'Spotter IA por Cámara y Voz', '/form-scanner'),
            _item(context, brand, Icons.whatshot_rounded, 'Boss Fight Semanal', '/boss'),
            const _Group('Actividad'),
            _item(context, brand, Icons.history_rounded, 'Historial de entrenos', '/history'),
            _item(context, brand, Icons.insights_rounded, 'Estadísticas', '/stats'),
            _item(context, brand, Icons.workspace_premium_rounded, 'Logros e insignias', '/badges'),
            _item(context, brand, Icons.flag_rounded, 'Desafíos', '/challenges'),
            _item(context, brand, Icons.list_alt_rounded, 'Mis rutinas', '/routines'),
            _item(context, brand, Icons.menu_book_rounded, 'Ejercicios y progresión', '/exercises'),
            const _Group('Social'),
            _item(context, brand, Icons.people_alt_rounded, 'Amigos', '/friends'),
            _item(context, brand, Icons.chat_bubble_rounded, 'Mensajes', '/conversations'),
            const _Group('Ajustes'),
            _item(context, brand, Icons.edit_rounded, 'Editar perfil', '/profile/edit'),
            _item(context, brand, Icons.tune_rounded, 'Cambiar objetivos', '/setup'),
            _action(brand, Icons.school_rounded, 'Ver tutorial', () => context.push('/tutorial')),
            LocalServer.isSupported
                ? _action(brand, Icons.phone_android_rounded, 'Conectar el móvil',
                    () => showServerSettingsDialog(context))
                : _action(brand, Icons.dns_rounded, 'Servidor', () => showServerSettingsDialog(context)),
            _action(brand, Icons.logout_rounded, 'Cerrar sesión', () async {
              final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
                title: const Text('¿Cerrar sesión?'),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.error,
                      foregroundColor: pickOnColor(AppTheme.error),
                    ),
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Cerrar sesión'),
                  ),
                ],
              ));
              if (ok == true && context.mounted) await ref.read(authStateProvider.notifier).logout();
            }, danger: true),
          ];

          return RefreshIndicator(
            color: brand.primary,
            backgroundColor: AppTheme.card,
            onRefresh: () async {
              await Future.wait([
                ref.refresh(myProfileProvider.future).then<void>((_) {}, onError: (_) {}),
                ref.refresh(myRanksProvider.future).then<void>((_) {}, onError: (_) {}),
                ref.refresh(personalRecordsProvider.future).then<void>((_) {}, onError: (_) {}),
                ref.refresh(progressProvider.future).then<void>((_) {}, onError: (_) {}),
                ref.refresh(streakProvider.future).then<void>((_) {}, onError: (_) {}),
                ref.refresh(myOrganizationsProvider.future).then<void>((_) {}, onError: (_) {}),
              ]);
            },
            child: ResponsiveContainer(
              maxWidth: 960,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.zero,
                children: [
                _ProfileHeader(user: user),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 120),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: disableAnimations
                        ? menuItems
                        : menuItems.animate(interval: 30.ms).fadeIn(duration: 250.ms),
                  ),
                ),
              ]),
            ),
          );
        },
      ),
    );
  }

  Widget _item(BuildContext context, BrandTheme brand, IconData icon, String title, String route) =>
      _action(brand, icon, title, () => context.push(route));

  Widget _action(BrandTheme brand, IconData icon, String title, VoidCallback onTap, {bool danger = false}) => AppCard(
    onTap: onTap, margin: const EdgeInsets.only(bottom: 8),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    child: Row(children: [
      Icon(icon, color: danger ? AppTheme.error : brand.primary, size: 22),
      const SizedBox(width: 14),
      Expanded(
        child: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: danger ? AppTheme.error : AppTheme.textPrimary,
          ),
        ),
      ),
      if (!danger) const Icon(Icons.chevron_right_rounded, color: AppTheme.textMuted),
    ]),
  );
}

class _ProfileSkeleton extends StatelessWidget {
  const _ProfileSkeleton();

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.of(context).padding.top;
    return Semantics(
      label: 'Cargando perfil',
      child: ExcludeSemantics(
        child: SingleChildScrollView(
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(20, topPad + 20, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Center(child: ShimmerBox.circle(size: 98)),
              const SizedBox(height: 14),
              const Center(child: ShimmerBox(width: 170, height: 26, radius: 8)),
              const SizedBox(height: 8),
              const Center(child: ShimmerBox(width: 110, height: 14, radius: 6)),
              const SizedBox(height: 12),
              const Center(child: ShimmerBox(width: 156, height: 32, radius: 18)),
              const SizedBox(height: 18),
              const Row(
                children: [
                  Expanded(
                    child: Column(
                      children: [
                        ShimmerBox(width: 48, height: 24, radius: 7),
                        SizedBox(height: 6),
                        ShimmerBox(width: 64, height: 10, radius: 5),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        ShimmerBox(width: 48, height: 24, radius: 7),
                        SizedBox(height: 6),
                        ShimmerBox(width: 64, height: 10, radius: 5),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        ShimmerBox(width: 48, height: 24, radius: 7),
                        SizedBox(height: 6),
                        ShimmerBox(width: 64, height: 10, radius: 5),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              const ShimmerBox(height: 84, radius: 22),
              const SizedBox(height: 16),
              for (var i = 0; i < 4; i++) ...[
                const ShimmerBox(height: 52, radius: 18),
                const SizedBox(height: 10),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Group extends StatelessWidget {
  final String title;
  const _Group(this.title);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 10, left: 4),
    child: Text(title.toUpperCase(), style: AppTheme.label));
}

class _ProfileHeader extends ConsumerWidget {
  final UserProfile user;
  const _ProfileHeader({required this.user});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final brand = BrandTheme.of(context);
    final activeOrg = ref.watch(activeOrganizationProvider);
    final ranks = ref.watch(myRanksProvider).valueOrNull ?? const <UserRank>[];
    final prs = ref.watch(personalRecordsProvider).valueOrNull ?? const <PersonalRecord>[];
    final progress = ref.watch(progressProvider).valueOrNull;
    final streak = ref.watch(streakProvider).valueOrNull;
    final recovery = ref.watch(recoveryProvider).valueOrNull;
    final ratings = AthleteRatings.compute(
      user: user,
      ranks: ranks,
      prs: prs,
      progress: progress,
      streak: streak,
      recovery: recovery,
    );
    final clubName = activeOrg?.name ?? (brand.isWhiteLabeled ? brand.clubName : null);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final avatarRing = Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(shape: BoxShape.circle, gradient: brand.brandGradient),
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: const BoxDecoration(shape: BoxShape.circle, color: AppTheme.background),
        child: AvatarWidget(imageUrl: user.profileImageUrl, name: user.name, radius: 46),
      ),
    );

    return Container(
      padding: EdgeInsets.fromLTRB(20, MediaQuery.of(context).padding.top + 16, 20, 20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Color.lerp(AppTheme.background, brand.primary, 0.34) ?? const Color(0xFF2A1F6B),
            AppTheme.background,
          ],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: Column(children: [
        if (disableAnimations)
          avatarRing
        else
          avatarRing.animate().scale(duration: 500.ms, curve: Curves.easeOutBack),
        const SizedBox(height: 12),
        Text(
          user.name,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AppTheme.display(32),
        ),
        Text('@${user.username}', style: const TextStyle(color: AppTheme.textSecondary)),
        if (clubName != null && clubName.trim().isNotEmpty) ...[
          const SizedBox(height: 8),
          Pressable(
            onTap: () => context.push('/club'),
            borderRadius: BorderRadius.circular(20),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: brand.primary.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: brand.primary.withValues(alpha: 0.65)),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.apartment_rounded, size: 14, color: brand.primary),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    clubName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: brand.primary,
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ],
        const SizedBox(height: 10),
        Pressable(
          onTap: () => context.push('/card'),
          borderRadius: BorderRadius.circular(22),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              gradient: brand.brandGradient,
              borderRadius: BorderRadius.circular(22),
              boxShadow: [
                BoxShadow(
                  color: brand.primary.withValues(alpha: 0.42),
                  blurRadius: 18,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.auto_awesome_rounded, size: 15, color: brand.onBrandGradient),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  'Carta 3D · OVR ${ratings.ovr}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.4,
                    color: brand.onBrandGradient,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(Icons.chevron_right_rounded, size: 16, color: brand.onBrandGradient),
            ]),
          ),
        ),
        if (user.bio != null && user.bio!.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(user.bio!, textAlign: TextAlign.center, style: const TextStyle(color: AppTheme.textSecondary)),
        ],
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
          if (goalLabels.containsKey(user.fitnessGoal))
            _chip(brand, Icons.flag_rounded, goalLabels[user.fitnessGoal]!),
          if (levelLabels.containsKey(user.experienceLevel))
            _chip(brand, Icons.trending_up_rounded, levelLabels[user.experienceLevel]!),
          _chip(brand, Icons.calendar_month_rounded, '${user.weeklyGoal} días/semana'),
        ]),
        const SizedBox(height: 18),
        Row(children: [
          _stat('Entrenos', user.totalWorkouts),
          _stat('Seguidores', user.followersCount),
          _stat('Siguiendo', user.followingCount),
        ]),
      ]),
    );
  }

  Widget _chip(BrandTheme brand, IconData icon, String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: AppTheme.card.withValues(alpha: 0.8),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: brand.primary.withValues(alpha: 0.35)),
    ),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 14, color: brand.secondary),
      const SizedBox(width: 6),
      Flexible(
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
        ),
      ),
    ]),
  );

  Widget _stat(String label, int value) => Expanded(child: Column(children: [
    AnimatedCount(value.toDouble(), style: AppTheme.display(30)),
    FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(label.toUpperCase(), maxLines: 1, style: AppTheme.label.copyWith(fontSize: 10)),
    ),
  ]));
}

class _BestRankCard extends ConsumerWidget {
  const _BestRankCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ranks = ref.watch(myRanksProvider).valueOrNull ?? const [];
    final streak = ref.watch(streakProvider).valueOrNull;
    if (ranks.isEmpty) return const SizedBox.shrink();
    final best = ranks.reduce((a, b) => a.rankPoints >= b.rankPoints ? a : b);
    final info = RankInfo.of(best.currentRank);
    return AppCard(
      glow: info.style.glow, onTap: () => context.go('/ranking'),
      child: Row(children: [
        RankEmblem(best.currentRank, size: 58),
        const SizedBox(width: 14),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('MEJOR RANGO', style: AppTheme.label),
          Text(info.label, style: AppTheme.display(28, color: info.style.main)),
          Text(muscleName(best.muscleGroup), style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
        ])),
        if (streak != null) Column(children: [
          const GradientIcon(Icons.local_fire_department_rounded, size: 28, gradient: AppTheme.fireGradient),
          Text('${streak.longestStreak}', style: AppTheme.display(22)),
          Text('MEJOR RACHA', style: AppTheme.label.copyWith(fontSize: 8)),
        ]),
      ]),
    );
  }
}
