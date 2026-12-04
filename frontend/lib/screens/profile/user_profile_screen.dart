import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/theme.dart';
import '../../models/user.dart';
import '../../providers/auth_provider.dart';
import '../../providers/user_provider.dart';
import '../../repositories/api_client.dart';
import '../../repositories/friends_repository.dart';
import '../../repositories/social_repository.dart';
import '../../widgets/common/avatar_widget.dart';
import '../../widgets/ui/ui.dart';
import 'profile_screen.dart' show goalLabels, levelLabels;

class UserProfileScreen extends ConsumerWidget {
  final int userId;
  const UserProfileScreen({super.key, required this.userId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(userProfileProvider(userId));
    return Scaffold(
      appBar: AppBar(backgroundColor: Colors.transparent),
      extendBodyBehindAppBar: true,
      body: profile.when(
        loading: () => const SkeletonList(),
        error: (e, _) => ErrorState(apiErrorMessage(e), onRetry: () => ref.invalidate(userProfileProvider(userId))),
        data: (user) => ListView(padding: EdgeInsets.zero, children: [
          Container(
            padding: EdgeInsets.fromLTRB(20, MediaQuery.of(context).padding.top + 56, 20, 24),
            decoration: const BoxDecoration(gradient: LinearGradient(
              colors: [Color(0xFF3A1230), AppTheme.background],
              begin: Alignment.topCenter, end: Alignment.bottomCenter)),
            child: Column(children: [
              Container(
                padding: const EdgeInsets.all(3),
                decoration: const BoxDecoration(shape: BoxShape.circle, gradient: AppTheme.fireGradient),
                child: AvatarWidget(imageUrl: user.profileImageUrl, name: user.name, radius: 48),
              ).animate().scale(duration: 500.ms, curve: Curves.easeOutBack),
              const SizedBox(height: 12),
              Text(user.name, style: AppTheme.display(32)),
              Text('@${user.username}', style: const TextStyle(color: AppTheme.textSecondary)),
              if (user.bio != null && user.bio!.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(user.bio!, textAlign: TextAlign.center),
              ],
              if (user.fitnessGoal != null || user.experienceLevel != null) ...[
                const SizedBox(height: 10),
                Text([goalLabels[user.fitnessGoal], levelLabels[user.experienceLevel]]
                    .whereType<String>().join(' · '),
                  style: const TextStyle(color: AppTheme.accent, fontSize: 13)),
              ],
              const SizedBox(height: 18),
              Row(children: [
                _stat('Entrenos', user.totalWorkouts),
                _stat('Seguidores', user.followersCount),
                _stat('Siguiendo', user.followingCount),
              ]),
            ]),
          ),
          if (ref.watch(currentUserIdProvider) != user.id)
            Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 120),
              child: _Actions(user: user)),
        ]),
      ),
    );
  }

  Widget _stat(String label, int value) => Expanded(child: Column(children: [
    AnimatedCount(value.toDouble(), style: AppTheme.display(28)),
    Text(label.toUpperCase(), style: AppTheme.label.copyWith(fontSize: 10)),
  ]));
}

class _Actions extends ConsumerStatefulWidget {
  final UserProfile user;
  const _Actions({required this.user});

  @override
  ConsumerState<_Actions> createState() => _ActionsState();
}

class _ActionsState extends ConsumerState<_Actions> {
  late bool _following = widget.user.followedByMe;
  bool _busy = false;
  bool _addingFriend = false;

  @override
  void didUpdateWidget(covariant _Actions oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_busy && (oldWidget.user.id != widget.user.id ||
        oldWidget.user.followedByMe != widget.user.followedByMe)) {
      _following = widget.user.followedByMe;
    }
  }

  Future<void> _toggleFollow() async {
    if (_busy) return;
    setState(() { _busy = true; _following = !_following; });
    try {
      final repo = ref.read(socialRepositoryProvider);
      _following ? await repo.follow(widget.user.id) : await repo.unfollow(widget.user.id);
      if (!mounted) return;
      ref.invalidate(userProfileProvider(widget.user.id));
      ref.invalidate(myProfileProvider);
    } catch (e) {
      if (mounted) {
        setState(() => _following = !_following);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _addFriend() async {
    if (_addingFriend) return;
    setState(() => _addingFriend = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(friendsRepositoryProvider).sendFriendRequest(widget.user.id);
      if (!mounted) return;
      AppTheme.impact();
      messenger.showSnackBar(const SnackBar(content: Text('Solicitud de amistad enviada')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
    }
    if (mounted) setState(() => _addingFriend = false);
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    GradientButton(
      label: _following ? 'Siguiendo' : 'Seguir',
      icon: _following ? Icons.check_rounded : Icons.person_add_alt_1_rounded,
      gradient: _following ? const LinearGradient(colors: [AppTheme.cardHigh, AppTheme.cardHigh])
          : AppTheme.brandGradient,
      loading: _busy, onPressed: _busy ? null : _toggleFollow),
    const SizedBox(height: 12),
    Row(children: [
      Expanded(child: OutlinedButton.icon(onPressed: () => context.push('/chat/${widget.user.id}'),
        icon: const Icon(Icons.chat_bubble_outline_rounded), label: const Text('Mensaje'))),
      const SizedBox(width: 10),
      Expanded(child: OutlinedButton.icon(
        onPressed: _addingFriend ? null : _addFriend,
        icon: _addingFriend
            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.group_add_outlined),
        label: const Text('Amigo'),
      )),
    ]),
    const SizedBox(height: 16),
    AppCard(
      glow: AppTheme.hot,
      gradient: const LinearGradient(colors: [Color(0xFF3A1230), Color(0xFF1A1A2A)]),
      onTap: () => context.push('/compare/${widget.user.id}'),
      child: Row(children: [
        const IconBadge(Icons.sports_mma_rounded, gradient: AppTheme.fireGradient),
        const SizedBox(width: 14),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Duelo con ${widget.user.name}', style: const TextStyle(fontWeight: FontWeight.w700)),
          const Text('Comparad vuestros rangos músculo a músculo',
            style: TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
        ])),
        const Icon(Icons.chevron_right_rounded, color: AppTheme.textMuted),
      ]),
    ),
  ].animate(interval: 60.ms).fadeIn().slideY(begin: 0.1));
}
