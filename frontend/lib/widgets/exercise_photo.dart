import 'dart:async';
import 'package:flutter/material.dart';
import '../config/exercise_media.dart';
import '../config/theme.dart';

/// Technique photo of an exercise. With [animate] it loops between the start and end
/// positions, giving a simple motion demo. Falls back to a gradient icon tile.
class ExercisePhoto extends StatefulWidget {
  final String exerciseName;
  final double? width;
  final double? height;
  final double radius;
  final bool animate;
  final bool shade;

  const ExercisePhoto(this.exerciseName, {super.key, this.width, this.height, this.radius = 14,
    this.animate = false, this.shade = true});

  @override
  State<ExercisePhoto> createState() => _ExercisePhotoState();
}

class _ExercisePhotoState extends State<ExercisePhoto> {
  Timer? _timer;
  int _frame = 0;

  List<String> get _photos => exercisePhotos(widget.exerciseName);

  @override
  void initState() {
    super.initState();
    _syncTimer();
  }

  @override
  void didUpdateWidget(covariant ExercisePhoto oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.exerciseName != widget.exerciseName || oldWidget.animate != widget.animate) {
      _frame = 0;
      _syncTimer();
    }
  }

  void _syncTimer() {
    _timer?.cancel();
    _timer = null;
    if (widget.animate && _photos.length > 1) {
      _timer = Timer.periodic(const Duration(milliseconds: 1300), (_) {
        if (!mounted || _photos.length <= 1) return;
        setState(() => _frame = (_frame + 1) % _photos.length);
      });
    }
  }

  @override
  void dispose() { _timer?.cancel(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final photos = _photos;
    final safeFrame = photos.isEmpty ? 0 : _frame % photos.length;
    final child = photos.isEmpty
      ? Container(
          decoration: const BoxDecoration(gradient: AppTheme.brandGradient),
          child: const Center(child: Icon(Icons.fitness_center_rounded, color: Colors.white)))
      : Stack(fit: StackFit.expand, children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 450),
            // The default layout centres children loosely, which letterboxes the photo.
            layoutBuilder: (current, previous) => Stack(fit: StackFit.expand,
              children: [...previous, if (current != null) current]),
            child: Image.asset(photos[safeFrame], key: ValueKey('${widget.exerciseName}-$safeFrame'),
              fit: BoxFit.cover,
              // Tone the bright gym photos down to sit well on the dark theme.
              color: Colors.black.withValues(alpha: 0.12), colorBlendMode: BlendMode.darken,
              errorBuilder: (_, __, ___) => const ColoredBox(color: AppTheme.cardHigh)),
          ),
          if (widget.shade) const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
            colors: [Colors.transparent, Color(0xCC0A0A12)],
            begin: Alignment.center, end: Alignment.bottomCenter))),
        ]);
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.radius),
      child: SizedBox(width: widget.width, height: widget.height, child: child),
    );
  }
}
