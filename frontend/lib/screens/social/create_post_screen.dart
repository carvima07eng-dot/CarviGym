import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import '../../config/theme.dart';
import '../../repositories/social_repository.dart';
import '../../providers/social_provider.dart';

class CreatePostScreen extends ConsumerStatefulWidget {
  const CreatePostScreen({super.key});
  @override
  ConsumerState<CreatePostScreen> createState() => _CreatePostScreenState();
}

class _CreatePostScreenState extends ConsumerState<CreatePostScreen> {
  final _contentCtrl = TextEditingController();
  XFile? _image;
  Uint8List? _imageBytes;
  bool _loading = false;

  @override
  void dispose() { _contentCtrl.dispose(); super.dispose(); }

  Future<void> _pickImage() async {
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1200);
    if (picked == null) return;
    final bytes = await picked.readAsBytes();
    setState(() {
      _image = picked;
      _imageBytes = bytes;
    });
  }

  Future<void> _post() async {
    if (_contentCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Escribe algo para publicar')));
      return;
    }
    setState(() => _loading = true);
    try {
      await ref.read(socialRepositoryProvider).createPost(
        content: _contentCtrl.text.trim(), image: _image,
      );
      ref.invalidate(feedProvider(0));
      if (mounted) {
        context.go('/feed');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: AppTheme.error));
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Nueva Publicación'),
      actions: [
        TextButton(onPressed: _loading ? null : _post,
          child: _loading ? const SizedBox(height: 20, width: 20,
            child: CircularProgressIndicator(strokeWidth: 2))
            : const Text('Publicar', style: TextStyle(fontWeight: FontWeight.bold))),
      ],
    ),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(children: [
        TextField(
          controller: _contentCtrl, maxLines: 5,
          decoration: const InputDecoration(hintText: '¿Qué quieres compartir?', border: InputBorder.none),
        ),
        if (_imageBytes != null) ...[
          const SizedBox(height: 12),
          Stack(children: [
            ClipRRect(borderRadius: BorderRadius.circular(12),
              child: Image.memory(_imageBytes!, height: 200, width: double.infinity, fit: BoxFit.cover)),
            Positioned(top: 8, right: 8,
              child: IconButton(icon: const Icon(Icons.close, color: Colors.white),
                onPressed: () => setState(() {
                  _image = null;
                  _imageBytes = null;
                }),
                style: IconButton.styleFrom(backgroundColor: Colors.black54))),
          ]),
        ],
        const SizedBox(height: 16),
        Row(children: [
          IconButton(icon: const Icon(Icons.image, color: AppTheme.primary), onPressed: _pickImage),
        ]),
      ]),
    ),
  );
}
