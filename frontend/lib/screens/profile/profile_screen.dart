import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/ranks.dart';
import '../../config/theme.dart';
import '../../models/user.dart';
import '../../providers/auth_provider.dart';
import '../../providers/gamification_provider.dart';
import '../../providers/ranking_provider.dart';
import '../../providers/user_provider.dart';
import '../../repositories/api_client.dart';
import '../../services/local_server.dart';
import '../../widgets/common/avatar_widget.dart';
import '../../widgets/common/server_settings.dart';
import '../../widgets/ui/ui.dart';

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
    return Scaffold(
      body: profile.when(
        loading: () => const SkeletonList(),
        error: (e, _) => ErrorState(apiErrorMessage(e), onRetry: () => ref.invalidate(myProfileProvider)),
        data: (user) => RefreshIndicator(
          onRefresh: () async { ref.invalidate(myProfileProvider); ref.invalidate(myRanksProvider); },
          child: ListView(padding: EdgeInsets.zero, children: [
            _ProfileHeader(user: user),
            Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 120), child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _BestRankCard(),
                const _Group('Actividad'),
                _item(context, Icons.history_rounded, 'Historial de entrenos', '/history'),
                _item(context, Icons.insights_rounded, 'Estadísticas', '/stats'),
                _item(context, Icons.workspace_premium_rounded, 'Logros e insignias', '/badges'),
                _item(context, Icons.flag_rounded, 'Desafíos', '/challenges'),
                _item(context, Icons.list_alt_rounded, 'Mis rutinas', '/routines'),
                _item(context, Icons.menu_book_rounded, 'Ejercicios y progresión', '/exercises'),
                const _Group('Social'),
                _item(context, Icons.people_alt_rounded, 'Amigos', '/friends'),
                _item(context, Icons.chat_bubble_rounded, 'Mensajes', '/conversations'),
                const _Group('Ajustes'),
                _item(context, Icons.edit_rounded, 'Editar perfil', '/profile/edit'),
                _item(context, Icons.tune_rounded, 'Cambiar objetivos', '/setup'),
                _action(Icons.school_rounded, 'Ver tutorial', () => context.push('/tutorial')),
                LocalServer.isSupported
                  ? _action(Icons.phone_android_rounded, 'Conectar el móvil',
                      () => showServerSettingsDialog(context))
                  : _action(Icons.dns_rounded, 'Servidor', () => showServerSettingsDialog(context)),
                _action(Icons.logout_rounded, 'Cerrar sesión', () async {
                  final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
                    title: const Text('¿Cerrar sesión?'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
                      ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Cerrar sesión')),
                    ],
                  ));
                  if (ok == true) await ref.read(authStateProvider.notifier).logout();
                }, danger: true),
              ].animate(interval: 30.ms).fadeIn(duration: 250.ms),
            )),
          ]),
        ),
      ),
    );
  }

  Widget _item(BuildContext context, IconData icon, String title, String route) =>
      _action(icon, title, () => context.go(route));

  Widget _action(IconData icon, String title, VoidCallback onTap, {bool danger = false}) => AppCard(
    onTap: onTap, margin: const EdgeInsets.only(bottom: 8),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    child: Row(children: [
      Icon(icon, color: danger ? AppTheme.error : AppTheme.primary, size: 22),
      const SizedBox(width: 14),
      Expanded(child: Text(title, style: TextStyle(fontWeight: FontWeight.w600,
        color: danger ? AppTheme.error : AppTheme.textPrimary))),
      if (!danger) const Icon(Icons.chevron_right_rounded, color: AppTheme.textMuted),
    ]),
  );
}

class _Group extends StatelessWidget {
  final String title;
  const _Group(this.title);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 10, left: 4),
    child: Text(title.toUpperCase(), style: AppTheme.label));
}

class _ProfileHeader extends StatelessWidget {
  final UserProfile user;
  const _ProfileHeader({required this.user});

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.fromLTRB(20, MediaQuery.of(context).padding.top + 16, 20, 20),
    decoration: const BoxDecoration(gradient: LinearGradient(
      colors: [Color(0xFF2A1F6B), AppTheme.background],
      begin: Alignment.topCenter, end: Alignment.bottomCenter)),
    child: Column(children: [
      Container(
        padding: const EdgeInsets.all(3),
        decoration: const BoxDecoration(shape: BoxShape.circle, gradient: AppTheme.brandGradient),
        child: Container(padding: const EdgeInsets.all(3),
          decoration: const BoxDecoration(shape: BoxShape.circle, color: AppTheme.background),
          child: AvatarWidget(imageUrl: user.profileImageUrl, name: user.name, radius: 46)),
      ).animate().scale(duration: 500.ms, curve: Curves.easeOutBack),
      const SizedBox(height: 12),
      Text(user.name, style: AppTheme.display(32)),
      Text('@${user.username}', style: const TextStyle(color: AppTheme.textSecondary)),
      if (user.bio != null && user.bio!.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text(user.bio!, textAlign: TextAlign.center, style: const TextStyle(color: AppTheme.textSecondary)),
      ],
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
        if (user.fitnessGoal != null) _chip(Icons.flag_rounded, goalLabels[user.fitnessGoal] ?? ''),
        if (user.experienceLevel != null) _chip(Icons.trending_up_rounded, levelLabels[user.experienceLevel] ?? ''),
        _chip(Icons.calendar_month_rounded, '${user.weeklyGoal} días/semana'),
      ]),
      const SizedBox(height: 18),
      Row(children: [
        _stat('Entrenos', user.totalWorkouts),
        _stat('Seguidores', user.followersCount),
        _stat('Siguiendo', user.followingCount),
      ]),
    ]),
  );

  Widget _chip(IconData icon, String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(color: AppTheme.card.withValues(alpha: 0.8),
      borderRadius: BorderRadius.circular(12), border: Border.all(color: AppTheme.border)),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 14, color: AppTheme.accent),
      const SizedBox(width: 6),
      Text(text, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500)),
    ]),
  );

  Widget _stat(String label, int value) => Expanded(child: Column(children: [
    AnimatedCount(value.toDouble(), style: AppTheme.display(30)),
    Text(label.toUpperCase(), style: AppTheme.label.copyWith(fontSize: 10)),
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
