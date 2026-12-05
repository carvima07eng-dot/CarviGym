import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:timeago/timeago.dart' as timeago;
import '../../config/theme.dart';
import '../../providers/chat_provider.dart';
import '../../providers/coaching_provider.dart';
import '../../providers/organization_provider.dart';
import '../../repositories/api_client.dart';
import '../../widgets/common/avatar_widget.dart';
import '../../widgets/ui/ui.dart';

class ConversationsScreen extends ConsumerWidget {
  const ConversationsScreen({super.key});

  Future<void> _refresh(WidgetRef ref) async {
    try {
      await ref.refresh(conversationsProvider.future).then<void>((_) {});
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final brand = BrandTheme.of(context);
    final conversations = ref.watch(conversationsProvider);
    final activeOrg = ref.watch(activeOrganizationProvider);
    final myOrgs = ref.watch(myOrganizationsProvider).valueOrNull ?? const [];

    final orgIds = <int>{
      if (activeOrg != null) activeOrg.id,
      for (final org in myOrgs) org.id,
    };

    final coachUserIds = <int>{};
    for (final orgId in orgIds) {
      final plan = ref.watch(myCoachingPlanProvider(orgId)).valueOrNull;
      if (plan?.coachUserId != null) {
        coachUserIds.add(plan!.coachUserId!);
      }
      final detail = ref.watch(organizationDetailProvider(orgId)).valueOrNull;
      if (detail?.myCoachingPlan?.coachUserId != null) {
        coachUserIds.add(detail!.myCoachingPlan!.coachUserId!);
      }
      if (detail != null) {
        for (final cls in detail.upcomingClasses) {
          if (cls.coachUserId != null) coachUserIds.add(cls.coachUserId!);
        }
      }
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Mensajes')),
      body: HeroAtmosphere(
        height: 200,
        intensity: 0.6,
        child: conversations.when(
          loading: () => const ResponsiveContainer(
            maxWidth: 820,
            child: SkeletonList(),
          ),
          error: (e, _) => ResponsiveContainer(
            maxWidth: 820,
            child: ErrorState(
              apiErrorMessage(e),
              onRetry: () => ref.invalidate(conversationsProvider),
            ),
          ),
          data: (list) {
            if (list.isEmpty) {
              return ResponsiveContainer(
                maxWidth: 820,
                child: EmptyState(
                  icon: Icons.chat_bubble_outline_rounded,
                  title: 'No hay conversaciones',
                  message: 'Envía un mensaje a alguno de tus amigos para empezar a chatear.',
                  actionLabel: 'Ir a amigos',
                  onAction: () => context.push('/friends'),
                ),
              );
            }
            return RefreshIndicator(
              color: brand.primary,
              backgroundColor: AppTheme.card,
              onRefresh: () => _refresh(ref),
              child: ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
                itemCount: list.length,
                itemBuilder: (_, i) {
                  final c = list[i];
                  final isCoach = coachUserIds.contains(c.userId);
                  final parsed =
                      c.lastMessageAt != null ? DateTime.tryParse(c.lastMessageAt!) : null;
                  final time = parsed != null ? timeago.format(parsed, locale: 'es') : '';
                  return ResponsiveContainer(
                    maxWidth: 820,
                    child: AppCard(
                      key: ValueKey('conv-${c.userId}'),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      margin: const EdgeInsets.only(bottom: 10),
                      onTap: () => context.push('/chat/${c.userId}'),
                      child: Row(
                        children: [
                          AvatarWidget(
                            imageUrl: c.profileImageUrl,
                            name: c.name,
                            isOnline: c.isOnline,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Row(
                                        children: [
                                          Flexible(
                                            child: Text(
                                              c.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(fontWeight: FontWeight.w700),
                                            ),
                                          ),
                                          if (isCoach) ...[
                                            const SizedBox(width: 6),
                                            Container(
                                              padding: const EdgeInsets.symmetric(
                                                horizontal: 6,
                                                vertical: 2,
                                              ),
                                              decoration: BoxDecoration(
                                                color: brand.primary.withValues(alpha: 0.16),
                                                borderRadius: BorderRadius.circular(6),
                                                border: Border.all(
                                                  color: brand.primary.withValues(alpha: 0.5),
                                                ),
                                              ),
                                              child: Text(
                                                'COACH',
                                                style: TextStyle(
                                                  fontSize: 9,
                                                  fontWeight: FontWeight.w800,
                                                  letterSpacing: 0.6,
                                                  color: brand.primary,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    if (time.isNotEmpty) ...[
                                      const SizedBox(width: 8),
                                      ConstrainedBox(
                                        constraints: const BoxConstraints(maxWidth: 112),
                                        child: Text(
                                          time,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          textAlign: TextAlign.right,
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: AppTheme.textMuted,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  c.lastMessage ?? '',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: AppTheme.textSecondary,
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (c.unreadCount > 0) ...[
                            const SizedBox(width: 10),
                            Container(
                              constraints: const BoxConstraints(minWidth: 22, minHeight: 22),
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: brand.primary,
                                borderRadius: BorderRadius.circular(11),
                              ),
                              child: Text(
                                c.unreadCount > 99 ? '99+' : '${c.unreadCount}',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: brand.onPrimary,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              ),
            );
          },
        ),
      ),
    );
  }
}
