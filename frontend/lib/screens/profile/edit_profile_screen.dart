import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import '../../config/theme.dart';
import '../../providers/auth_provider.dart';
import '../../providers/boss_provider.dart';
import '../../providers/organization_provider.dart';
import '../../providers/user_provider.dart';
import '../../repositories/api_client.dart';
import '../../repositories/user_repository.dart';
import '../../widgets/common/avatar_widget.dart';
import '../../widgets/ui/ui.dart';

class EditProfileScreen extends ConsumerStatefulWidget {
  final ImagePicker? imagePicker;
  const EditProfileScreen({super.key, this.imagePicker});
  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends ConsumerState<EditProfileScreen> {
  final _displayNameCtrl = TextEditingController();
  final _bioCtrl = TextEditingController();
  bool _loaded = false;
  bool _saving = false;
  bool _uploadingAvatar = false;

  @override
  void dispose() { _displayNameCtrl.dispose(); _bioCtrl.dispose(); super.dispose(); }

  void _invalidateProfileDependents() {
    final myId = ref.read(currentUserIdProvider) ??
        ref.read(myProfileProvider).valueOrNull?.id;
    ref.invalidate(myProfileProvider);
    if (myId != null) {
      ref.invalidate(userProfileProvider(myId));
    }
    ref
      ..invalidate(organizationDetailProvider)
      ..invalidate(b2bDashboardProvider)
      ..invalidate(currentBossProvider);
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final profile = ref.watch(myProfileProvider);
    final canSave = !_saving && !_uploadingAvatar && profile.hasValue;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Editar Perfil', maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          TextButton(
            onPressed: canSave ? _save : null,
            child: _saving
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Guardar', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
      body: profile.when(
        loading: () => const ListCardsSkeleton(count: 3),
        error: (e, _) => ErrorState(apiErrorMessage(e), onRetry: () => ref.invalidate(myProfileProvider)),
        data: (user) {
          if (!_loaded) {
            _displayNameCtrl.text = user.displayName ?? '';
            _bioCtrl.text = user.bio ?? '';
            _loaded = true;
          }
          return ResponsiveContainer(
            maxWidth: 680,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
              child: Column(children: [
                Semantics(
                  button: true,
                  enabled: !_uploadingAvatar,
                  label: 'Cambiar foto de perfil',
                  child: MouseRegion(
                    cursor: _uploadingAvatar
                        ? SystemMouseCursors.basic
                        : SystemMouseCursors.click,
                    child: GestureDetector(
                      key: const Key('edit_profile_avatar_tap'),
                      onTap: _uploadingAvatar ? null : _pickAvatar,
                      child: Stack(alignment: Alignment.center, children: [
                        AvatarWidget(imageUrl: user.profileImageUrl,
                          name: user.name, radius: 50),
                        if (_uploadingAvatar)
                          Container(
                            key: const Key('avatar_upload_scrim'),
                            width: 100,
                            height: 100,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.black.withValues(alpha: 0.58),
                            ),
                            alignment: Alignment.center,
                            child: const SizedBox(
                              width: 28,
                              height: 28,
                              child: CircularProgressIndicator(
                                strokeWidth: 3,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        Positioned(bottom: 0, right: 0,
                          child: CircleAvatar(radius: 16, backgroundColor: brand.primary,
                            child: Icon(Icons.camera_alt_rounded, size: 16, color: brand.onPrimary))),
                      ]),
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                TextFormField(
                  controller: _displayNameCtrl,
                  maxLength: 50,
                  decoration: const InputDecoration(labelText: 'Nombre visible', counterText: ''),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _bioCtrl,
                  maxLines: 3,
                  maxLength: 300,
                  decoration: const InputDecoration(labelText: 'Biografía'),
                ),
              ]),
            ),
          );
        },
      ),
    );
  }

  Future<void> _pickAvatar() async {
    if (_uploadingAvatar) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final picker = widget.imagePicker ?? ImagePicker();
      final picked = await picker.pickImage(source: ImageSource.gallery, maxWidth: 500);
      if (picked == null || !mounted) return;
      setState(() => _uploadingAvatar = true);
      await ref.read(userRepositoryProvider).updateAvatar(picked);
      if (!mounted) return;
      _invalidateProfileDependents();
      messenger.showSnackBar(const SnackBar(content: Text('Foto de perfil actualizada')));
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(errorSnackBar(apiErrorMessage(e)));
      }
    }
    if (mounted) setState(() => _uploadingAvatar = false);
  }

  Future<void> _save() async {
    if (_saving || _uploadingAvatar || !ref.read(myProfileProvider).hasValue) return;
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(userRepositoryProvider).updateProfile({
        'displayName': _displayNameCtrl.text.trim(),
        'bio': _bioCtrl.text.trim(),
      });
      if (!mounted) return;
      _invalidateProfileDependents();
      final router = GoRouter.maybeOf(context);
      if (router != null) {
        if (router.canPop()) {
          router.pop();
        } else {
          router.go('/profile');
        }
      } else if (Navigator.canPop(context)) {
        Navigator.pop(context);
      }
    } catch (e) {
      messenger.showSnackBar(errorSnackBar(apiErrorMessage(e)));
    }
    if (mounted) setState(() => _saving = false);
  }
}
