import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/theme.dart';
import '../../providers/auth_provider.dart';
import '../../providers/user_provider.dart';
import '../../services/local_server.dart';
import '../../widgets/common/avatar_widget.dart';
import '../../widgets/common/server_settings.dart';
import '../../widgets/common/loading_widget.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(myProfileProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Mi Perfil'),
        actions: [
          IconButton(icon: const Icon(Icons.edit), onPressed: () => context.go('/profile/edit')),
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () async {
              await ref.read(authStateProvider.notifier).logout();
            },
          ),
        ],
      ),
      body: profile.when(
        loading: () => const LoadingWidget(),
        error: (e, _) => Center(child: Text('$e')),
        data: (user) => SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            AvatarWidget(imageUrl: user.profileImageUrl, name: user.displayName ?? user.username, radius: 50),
            const SizedBox(height: 16),
            Text(user.displayName ?? user.username,
              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
            Text('@${user.username}', style: const TextStyle(color: AppTheme.textSecondary)),
            if (user.bio != null && user.bio!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(user.bio!, textAlign: TextAlign.center, style: const TextStyle(color: AppTheme.textSecondary)),
            ],
            const SizedBox(height: 24),
            Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
              _stat('Entrenos', '${user.totalWorkouts}'),
              _stat('Seguidores', '${user.followersCount}'),
              _stat('Siguiendo', '${user.followingCount}'),
            ]),
            const SizedBox(height: 24),
            _menuItem(context, Icons.fitness_center, 'Historial', '/history'),
            _menuItem(context, Icons.list_alt, 'Mis Rutinas', '/routines'),
            _menuItem(context, Icons.menu_book, 'Ejercicios y progresión', '/exercises'),
            _menuItem(context, Icons.emoji_events, 'Logros', '/badges'),
            _menuItem(context, Icons.flag, 'Desafíos', '/challenges'),
            _menuItem(context, Icons.people, 'Amigos', '/friends'),
            _menuItem(context, Icons.chat, 'Mensajes', '/conversations'),
            if (LocalServer.isSupported)
              Card(child: ListTile(
                leading: const Icon(Icons.phone_android, color: AppTheme.primary),
                title: const Text('Conectar el móvil'),
                trailing: const Icon(Icons.chevron_right, color: AppTheme.textSecondary),
                onTap: () => showServerSettingsDialog(context),
              )),
          ]),
        ),
      ),
    );
  }

  Widget _stat(String label, String value) => Column(children: [
    Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
    Text(label, style: const TextStyle(color: AppTheme.textSecondary)),
  ]);

  Widget _menuItem(BuildContext ctx, IconData icon, String title, String route) =>
    Card(child: ListTile(
      leading: Icon(icon, color: AppTheme.primary),
      title: Text(title),
      trailing: const Icon(Icons.chevron_right, color: AppTheme.textSecondary),
      onTap: () => ctx.go(route),
    ));
}
