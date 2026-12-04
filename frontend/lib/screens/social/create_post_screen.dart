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
          );
      if (!mounted) return;
      ref.invalidate(feedProvider(0));
      ref.invalidate(paginatedFeedProvider('friends'));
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
    return Scaffold(
      appBar: AppBar(
        title: const Text('Nueva Publicación', maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: ResponsiveContainer.narrow(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppCard(
                variant: AppCardVariant.glass,
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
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
                              style: TextStyle(color: brand.primary, fontWeight: FontWeight.w600),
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
    );
  }
}
