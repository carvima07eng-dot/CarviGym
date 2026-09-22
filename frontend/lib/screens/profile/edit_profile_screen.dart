import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import '../../config/theme.dart';
import '../../providers/user_provider.dart';
import '../../repositories/user_repository.dart';
import '../../widgets/common/avatar_widget.dart';
import '../../widgets/common/loading_widget.dart';

class EditProfileScreen extends ConsumerStatefulWidget {
  const EditProfileScreen({super.key});
  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends ConsumerState<EditProfileScreen> {
  final _displayNameCtrl = TextEditingController();
  final _bioCtrl = TextEditingController();
  bool _loaded = false;

  @override
  void dispose() { _displayNameCtrl.dispose(); _bioCtrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(myProfileProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Editar Perfil'),
        actions: [
          TextButton(onPressed: _save, child: const Text('Guardar',
            style: TextStyle(fontWeight: FontWeight.bold))),
        ],
      ),
      body: profile.when(
        loading: () => const LoadingWidget(),
        error: (e, _) => Center(child: Text('$e')),
        data: (user) {
          if (!_loaded) {
            _displayNameCtrl.text = user.displayName ?? '';
            _bioCtrl.text = user.bio ?? '';
            _loaded = true;
          }
          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(children: [
              GestureDetector(
                onTap: _pickAvatar,
                child: Stack(children: [
                  AvatarWidget(imageUrl: user.profileImageUrl,
                    name: user.displayName ?? user.username, radius: 50),
                  Positioned(bottom: 0, right: 0,
                    child: CircleAvatar(radius: 16, backgroundColor: AppTheme.primary,
                      child: const Icon(Icons.camera_alt, size: 16, color: Colors.white))),
                ]),
              ),
              const SizedBox(height: 24),
              TextFormField(controller: _displayNameCtrl,
                decoration: const InputDecoration(labelText: 'Nombre visible')),
              const SizedBox(height: 16),
              TextFormField(controller: _bioCtrl, maxLines: 3,
                decoration: const InputDecoration(labelText: 'Biografía')),
            ]),
          );
        },
      ),
    );
  }

  Future<void> _pickAvatar() async {
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 500);
    if (picked != null) {
      await ref.read(userRepositoryProvider).updateAvatar(File(picked.path));
      ref.invalidate(myProfileProvider);
    }
  }

  Future<void> _save() async {
    await ref.read(userRepositoryProvider).updateProfile({
      'displayName': _displayNameCtrl.text,
      'bio': _bioCtrl.text,
    });
    ref.invalidate(myProfileProvider);
    if (mounted) context.go('/profile');
  }
}
