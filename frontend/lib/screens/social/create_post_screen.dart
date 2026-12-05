import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import '../../config/theme.dart';
import '../../providers/social_provider.dart';
import '../../repositories/api_client.dart';
import '../../repositories/social_repository.dart';
import '../../widgets/ui/ui.dart';

class CreatePostScreen extends ConsumerStatefulWidget {
  final ImagePicker? imagePicker;
  const CreatePostScreen({super.key, this.imagePicker});
  @override
  ConsumerState<CreatePostScreen> createState() => _CreatePostScreenState();
}

class _CreatePostScreenState extends ConsumerState<CreatePostScreen> {
  final _contentCtrl = TextEditingController();
  XFile? _image;
  Uint8List? _imageBytes;
  String _visibility = 'PUBLIC';
  bool _loading = false;

  @override
  void dispose() {
    _contentCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    if (_loading) return;
    try {
      final picker = widget.imagePicker ?? ImagePicker();
      final picked = await picker.pickImage(source: ImageSource.gallery, maxWidth: 1200);
      if (picked == null || !mounted) return;
      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      setState(() {
        _image = picked;
        _imageBytes = bytes;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          errorSnackBar('No se pudo cargar la imagen: ${apiErrorMessage(e)}'),
        );
      }
    }
  }

  Future<void> _post() async {
    if (_loading) return;
    if (_contentCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        errorSnackBar('Escribe algo para publicar'),
      );
      return;
    }
    setState(() => _loading = true);
    try {
      await ref.read(socialRepositoryProvider).createPost(
            content: _contentCtrl.text.trim(),
            image: _image,
            visibility: _visibility,
          );
      if (!mounted) return;
      invalidateAllFeeds(ref);
      final router = GoRouter.maybeOf(context);
      if (router != null) {
        if (router.canPop()) {
          router.pop();
        } else {
          router.go('/feed');
        }
      } else {
        Navigator.of(context).maybePop();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(errorSnackBar(apiErrorMessage(e)));
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final rawDpr = MediaQuery.devicePixelRatioOf(context);
    final safeDpr = rawDpr.isFinite && rawDpr > 0 ? rawDpr : 1.0;
    final previewCacheWidth =
        (MediaQuery.sizeOf(context).width.clamp(320.0, 760.0) * safeDpr).round();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Nueva Publicación', maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: HeroAtmosphere(
        height: 220,
        intensity: 0.65,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
          child: ResponsiveContainer.narrow(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppCard(
                  variant: AppCardVariant.glass,
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          _VisibilityPill(
                            key: const Key('create_post_visibility_public'),
                            icon: Icons.public_rounded,
                            label: 'Público',
                            selected: _visibility == 'PUBLIC',
                            brand: brand,
                            onTap: _loading ? null : () => setState(() => _visibility = 'PUBLIC'),
                          ),
                          _VisibilityPill(
                            key: const Key('create_post_visibility_friends'),
                            icon: Icons.people_alt_rounded,
                            label: 'Solo amigos',
                            selected: _visibility == 'FRIENDS_ONLY',
                            brand: brand,
                            onTap: _loading
                                ? null
                                : () => setState(() => _visibility = 'FRIENDS_ONLY'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _contentCtrl,
                        maxLines: 6,
                        minLines: 4,
                        maxLength: 1000,
                        decoration: const InputDecoration(
                          hintText: '¿Qué quieres compartir?',
                          hintStyle: TextStyle(color: AppTheme.textSecondary),
                          filled: false,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          errorBorder: InputBorder.none,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                      if (_imageBytes != null) ...[
                        const SizedBox(height: 12),
                        Stack(
                          children: [
                            ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 72, maxHeight: 340),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(14),
                                child: Image.memory(
                                  _imageBytes!,
                                  width: double.infinity,
                                  cacheWidth: previewCacheWidth,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => Container(
                                    height: 120,
                                    color: AppTheme.surface,
                                    alignment: Alignment.center,
                                    child: const Icon(
                                      Icons.broken_image_outlined,
                                      color: AppTheme.textSecondary,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Positioned(
                              top: 8,
                              right: 8,
                              child: IconButton(
                                tooltip: 'Quitar imagen',
                                icon: const Icon(Icons.close_rounded, color: Colors.white),
                                onPressed: _loading
                                    ? null
                                    : () => setState(() {
                                          _image = null;
                                          _imageBytes = null;
                                        }),
                                style: IconButton.styleFrom(
                                  backgroundColor: Colors.black.withValues(alpha: 0.72),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 10),
                      const Divider(height: 1),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Flexible(
                            child: TextButton.icon(
                              onPressed: _loading ? null : _pickImage,
                              icon: Icon(Icons.image_rounded, color: brand.primary),
                              label: Text(
                                _imageBytes == null ? 'Añadir foto' : 'Cambiar foto',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: brand.primary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                GradientButton(
                  label: 'Publicar',
                  icon: Icons.send_rounded,
                  loading: _loading,
                  onPressed: _loading ? null : _post,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _VisibilityPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final BrandTheme brand;
  final VoidCallback? onTap;

  const _VisibilityPill({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.brand,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          gradient: selected ? brand.brandGradient : null,
          color: selected ? null : AppTheme.surface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected ? Colors.transparent : AppTheme.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 14,
              color: selected ? brand.onBrandGradient : AppTheme.textSecondary,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: selected ? brand.onBrandGradient : AppTheme.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
