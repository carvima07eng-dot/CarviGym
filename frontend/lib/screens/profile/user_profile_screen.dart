import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../repositories/api_client.dart';
import 'package:go_router/go_router.dart';
import '../../config/theme.dart';
import '../../providers/user_provider.dart';
import '../../repositories/friends_repository.dart';
import '../../widgets/common/avatar_widget.dart';
import '../../widgets/common/loading_widget.dart';

class UserProfileScreen extends ConsumerWidget {
  final int userId;
  const UserProfileScreen({super.key, required this.userId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(userProfileProvider(userId));

    return Scaffold(
      appBar: AppBar(title: const Text('Perfil')),
      body: profile.when(
        loading: () => const LoadingWidget(),
        error: (e, _) => Center(child: Text('$e')),
        data: (user) => SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            AvatarWidget(imageUrl: user.profileImageUrl,
              name: user.displayName ?? user.username, radius: 50),
            const SizedBox(height: 16),
            Text(user.displayName ?? user.username,
              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
            Text('@${user.username}', style: const TextStyle(color: AppTheme.textSecondary)),
            if (user.bio != null && user.bio!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(user.bio!, textAlign: TextAlign.center),
            ],
            const SizedBox(height: 24),
            Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
              _stat('Entrenos', '${user.totalWorkouts}'),
              _stat('Seguidores', '${user.followersCount}'),
              _stat('Siguiendo', '${user.followingCount}'),
            ]),
            const SizedBox(height: 24),
            Row(children: [
              Expanded(child: ElevatedButton.icon(
                onPressed: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  try {
                    await ref.read(friendsRepositoryProvider).sendFriendRequest(userId);
                    messenger.showSnackBar(const SnackBar(content: Text('Solicitud enviada')));
                  } on DioException catch (e) {
                    messenger.showSnackBar(SnackBar(
                      content: Text(apiErrorMessage(e)), backgroundColor: AppTheme.error));
                  }
                },
                icon: const Icon(Icons.person_add),
                label: const Text('Añadir Amigo'),
              )),
              const SizedBox(width: 12),
              Expanded(child: OutlinedButton.icon(
                onPressed: () => context.go('/chat/$userId'),
                icon: const Icon(Icons.chat),
                label: const Text('Mensaje'),
              )),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _stat(String label, String value) => Column(children: [
    Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
    Text(label, style: const TextStyle(color: AppTheme.textSecondary)),
  ]);
}
