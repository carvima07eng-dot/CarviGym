import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/ranks.dart';
import '../../config/theme.dart';
import '../../features/anatomy3d/anatomy3d.dart';
import '../../models/ranking.dart';
import '../../models/user.dart';
import '../../providers/auth_provider.dart';
import '../../providers/social_provider.dart';
import '../../providers/user_provider.dart';
import '../../repositories/api_client.dart';
import '../../repositories/friends_repository.dart';
import '../../repositories/ranking_repository.dart';
import '../../repositories/social_repository.dart';
import '../../widgets/common/avatar_widget.dart';
import '../../widgets/ui/ui.dart';
import 'profile_screen.dart' show goalLabels, levelLabels;

final _userRanksPreviewProvider =
    FutureProvider.autoDispose.family<List<UserRank>, int>((ref, userId) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null || uid == userId) return const [];
  try {
    return await ref.read(rankingRepositoryProvider).compareRanks(userId);
  } catch (_) {
    return const [];
  }
});

class UserProfileScreen extends ConsumerWidget {
  final int userId;
  const UserProfileScreen({super.key, required this.userId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final profile = ref.watch(userProfileProvider(userId));
    final userRanks = ref.watch(_userRanksPreviewProvider(userId)).valueOrNull;

    return Scaffold(
      appBar: AppBar(backgroundColor: Colors.transparent),
      extendBodyBehindAppBar: true,
      body: HeroAtmosphere(
        height: 360,
        child: profile.when(
          loading: () => const _UserProfileSkeleton(),
          error: (e, _) => SafeArea(
            child: ResponsiveContainer(
              maxWidth: 960,
              child: ErrorState(
                apiErrorMessage(e),
                onRetry: () => ref.invalidate(userProfileProvider(userId)),
              ),
            ),
          ),
          data: (user) {
            final isOther = ref.watch(currentUserIdProvider) != user.id;
            final avatarRing = Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(shape: BoxShape.circle, gradient: brand.brandGradient),
              child: AvatarWidget(
                imageUrl: user.profileImageUrl,
                name: user.name,
                radius: 48,
                isOnline: user.isOnline,
              ),
            );

            return RefreshIndicator(
              color: brand.primary,
              backgroundColor: AppTheme.card,
              onRefresh: () async {
                await Future.wait([
                  ref.refresh(userProfileProvider(userId).future).then<void>((_) {}, onError: (_) {}),
                  ref.refresh(_userRanksPreviewProvider(userId).future).then<void>((_) {}, onError: (_) {}),
                ]);
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.only(bottom: 120),
                children: [
                  Container(
                    padding: EdgeInsets.fromLTRB(
                      20,
                      MediaQuery.paddingOf(context).top + 56,
                      20,
                      24,
                    ),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Color.lerp(AppTheme.background, brand.primary, 0.30) ?? AppTheme.surface,
                          Colors.transparent,
                        ],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ),
                    ),
                    child: ResponsiveContainer(
                      maxWidth: 960,
                      child: Column(
                        children: [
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
                          Text(
                            '@${user.username}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: AppTheme.textSecondary),
                          ),
                          if (user.bio != null && user.bio!.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text(user.bio!, textAlign: TextAlign.center),
                          ],
                          if ([goalLabels[user.fitnessGoal], levelLabels[user.experienceLevel]]
                              .whereType<String>()
                              .isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Text(
                              [goalLabels[user.fitnessGoal], levelLabels[user.experienceLevel]]
                                  .whereType<String>()
                                  .join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: brand.secondary, fontSize: 13),
                            ),
                          ],
                          const SizedBox(height: 18),
                          Row(
                            children: [
                              _stat('Entrenos', user.totalWorkouts),
                              _stat('Seguidores', user.followersCount),
                              _stat('Siguiendo', user.followingCount),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (isOther)
                    ResponsiveContainer(
                      maxWidth: 960,
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: _Actions(user: user, ranks: userRanks),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _stat(String label, int value) => Expanded(
        child: Column(
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: AnimatedCounter(value: value.toDouble(), style: AppTheme.display(28)),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(label.toUpperCase(), style: AppTheme.label.copyWith(fontSize: 11)),
            ),
          ],
        ),
      );
}

class _UserProfileSkeleton extends StatelessWidget {
  const _UserProfileSkeleton();

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ResponsiveContainer(
        maxWidth: 960,
        child: SingleChildScrollView(
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 40),
          child: Column(
            children: [
              const ShimmerBox.circle(size: 98),
              const SizedBox(height: 14),
              const ShimmerBox(width: 170, height: 26, radius: 8),
              const SizedBox(height: 8),
              const ShimmerBox(width: 110, height: 14, radius: 6),
              const SizedBox(height: 22),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (var i = 0; i < 3; i++)
                    const Column(
                      children: [
                        ShimmerBox(width: 48, height: 24, radius: 7),
                        SizedBox(height: 6),
                        ShimmerBox(width: 64, height: 10, radius: 5),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: 24),
              const ListCardsSkeleton(count: 3, height: 84, padding: EdgeInsets.zero),
            ],
          ),
        ),
      ),
    );
  }
}

class _Actions extends ConsumerStatefulWidget {
  final UserProfile user;
  final List<UserRank>? ranks;
  const _Actions({required this.user, this.ranks});

  @override
  ConsumerState<_Actions> createState() => _ActionsState();
}

class _ActionsState extends ConsumerState<_Actions> {
  late bool _following = widget.user.followedByMe;
  bool _busy = false;
  bool _addingFriend = false;
  bool _friendRequested = false;

  @override
  void didUpdateWidget(covariant _Actions oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.user.id != widget.user.id) {
      _friendRequested = false;
    }
    if (!_busy &&
        (oldWidget.user.id != widget.user.id ||
            oldWidget.user.followedByMe != widget.user.followedByMe)) {
      _following = widget.user.followedByMe;
    }
  }

  Future<void> _toggleFollow() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _following = !_following;
    });
    try {
      final repo = ref.read(socialRepositoryProvider);
      _following ? await repo.follow(widget.user.id) : await repo.unfollow(widget.user.id);
      if (!mounted) return;
      ref.invalidate(userProfileProvider(widget.user.id));
      ref.invalidate(myProfileProvider);
      ref.invalidate(feedProvider(0));
      ref.invalidate(paginatedFeedProvider('friends'));
    } catch (e) {
      if (mounted) {
        setState(() => _following = !_following);
        ScaffoldMessenger.of(context).showSnackBar(errorSnackBar(apiErrorMessage(e)));
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _addFriend() async {
    if (_addingFriend || _friendRequested) return;
    setState(() => _addingFriend = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(friendsRepositoryProvider).sendFriendRequest(widget.user.id);
      if (!mounted) return;
      AppTheme.impact();
      setState(() => _friendRequested = true);
      messenger.showSnackBar(const SnackBar(content: Text('Solicitud de amistad enviada')));
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(errorSnackBar(apiErrorMessage(e)));
      }
    }
    if (mounted) setState(() => _addingFriend = false);
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final ranksList = widget.ranks ?? const <UserRank>[];
    final bestRank = ranksList.isEmpty
        ? null
        : ranksList.reduce((a, b) => a.rankPoints >= b.rankPoints ? a : b);

    final children = <Widget>[
      GradientButton(
        label: _following ? 'Siguiendo' : 'Seguir',
        icon: _following ? Icons.check_rounded : Icons.person_add_alt_1_rounded,
        gradient: _following
            ? const LinearGradient(colors: [AppTheme.cardHigh, AppTheme.cardHigh])
            : brand.brandGradient,
        loading: _busy,
        onPressed: _busy ? null : _toggleFollow,
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => context.push('/chat/${widget.user.id}'),
              icon: const Icon(Icons.chat_bubble_outline_rounded),
              label: const Text('Mensaje', maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: (_addingFriend || _friendRequested) ? null : _addFriend,
              icon: _addingFriend
                  ? AppSpinner(size: 16, strokeWidth: 2, color: brand.primary)
                  : Icon(_friendRequested ? Icons.check_rounded : Icons.group_add_outlined),
              label: Text(
                _friendRequested ? 'Enviada' : 'Amigo',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 16),
      AppCard(
        variant: AppCardVariant.glass,
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.view_in_ar_rounded, size: 17, color: brand.secondary),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Mapa Muscular 3D',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
                  ),
                ),
                if (bestRank != null) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: RankInfo.of(bestRank.currentRank).style.main.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: RankInfo.of(bestRank.currentRank).style.main.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Text(
                      RankInfo.of(bestRank.currentRank).label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: RankInfo.of(bestRank.currentRank).style.main,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            AnatomyViewer3D.ranks(
              {for (final r in ranksList) r.muscleGroup: r.currentRank},
              height: 230,
              compact: true,
              interactive: false,
              autoRotate: true,
              showControls: false,
              accentColor: brand.primary,
            ),
          ],
        ),
      ),
      AppCard(
        glow: AppTheme.hot,
        gradient: const LinearGradient(colors: [Color(0xFF3A1230), AppTheme.card]),
        onTap: () => context.push('/compare/${widget.user.id}'),
        child: Row(
          children: [
            const IconBadge(Icons.sports_mma_rounded, gradient: AppTheme.fireGradient),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Duelo con ${widget.user.name}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const Text(
                    'Comparad vuestros rangos músculo a músculo en 3D',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: AppTheme.textSecondary, fontSize: 12),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: AppTheme.textSecondary),
          ],
        ),
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: disableAnimations
          ? children
          : children.animate(interval: 60.ms).fadeIn().slideY(begin: 0.1),
    );
  }
}
