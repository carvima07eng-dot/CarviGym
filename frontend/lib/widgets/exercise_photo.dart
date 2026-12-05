import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../config/exercise_media.dart';
import '../config/theme.dart';

/// Technique photo of an exercise. With [animate] it loops between the start and end
/// positions, giving a simple motion demo. Falls back to a brand-tinted icon tile.
///
/// When [shade] is true, a bottom dark scrim is layered over BOTH asset photos and
/// gradient fallbacks so white overlay text always meets WCAG AA/AAA contrast.
class ExercisePhoto extends StatefulWidget {
  final String exerciseName;
  final double? width;
  final double? height;
  final double radius;
  final bool animate;
  final bool shade;

  const ExercisePhoto(
    this.exerciseName, {
    super.key,
    this.width,
    this.height,
    this.radius = 14,
    this.animate = false,
    this.shade = true,
  });

  @override
  State<ExercisePhoto> createState() => _ExercisePhotoState();
}

class _ExercisePhotoState extends State<ExercisePhoto> {
  Timer? _timer;
  int _frame = 0;
  bool _disableAnimations = false;
  bool _didInitDeps = false;

  List<String> get _photos => exercisePhotos(widget.exerciseName);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disabled = MediaQuery.disableAnimationsOf(context);
    if (!_didInitDeps || disabled != _disableAnimations) {
      _didInitDeps = true;
      _disableAnimations = disabled;
      _syncTimer();
    }
  }

  @override
  void didUpdateWidget(covariant ExercisePhoto oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.exerciseName != widget.exerciseName ||
        oldWidget.animate != widget.animate) {
      _frame = 0;
      _syncTimer();
    }
  }

  void _syncTimer() {
    _timer?.cancel();
    _timer = null;
    if (widget.animate && !_disableAnimations && _photos.length > 1) {
      _timer = Timer.periodic(const Duration(milliseconds: 1300), (_) {
        if (!mounted || _photos.length <= 1) return;
        setState(() => _frame = (_frame + 1) % _photos.length);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Widget _buildFallbackTile(BrandTheme brand) => Container(
        decoration: BoxDecoration(gradient: brand.brandGradient),
        child: Center(
          child: Icon(
            Icons.fitness_center_rounded,
            color: brand.onBrandGradient,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final photos = _photos;
    final safeFrame = photos.isEmpty ? 0 : _frame % photos.length;

    final Widget baseContent = photos.isEmpty
        ? _buildFallbackTile(brand)
        : LayoutBuilder(
            builder: (context, constraints) {
              final rawDpr = MediaQuery.devicePixelRatioOf(context);
              final safeDpr = rawDpr.isFinite && rawDpr > 0 ? rawDpr : 1.0;
              final logicalW = (widget.width != null &&
                      widget.width!.isFinite &&
                      widget.width! > 0)
                  ? widget.width!
                  : (constraints.maxWidth.isFinite && constraints.maxWidth > 0
                      ? constraints.maxWidth
                      : 220.0);
              final cacheWidth = (logicalW * safeDpr).round().clamp(96, 640);
              return AnimatedSwitcher(
                duration: _disableAnimations
                    ? Duration.zero
                    : const Duration(milliseconds: 450),
                // The default layout centres children loosely, which letterboxes the photo.
                layoutBuilder: (current, previous) => Stack(
                  fit: StackFit.expand,
                  children: [...previous, if (current != null) current],
                ),
                child: Image.asset(
                  photos[safeFrame],
                  key: ValueKey('${widget.exerciseName}-$safeFrame'),
                  // Explicit scale uses ExactAssetImage (synchronous obtainKey),
                  // avoiding Flutter's ResizeImage.obtainKey unhandled-error bug
                  // when AssetManifest lookup fails while preserving cacheWidth.
                  scale: 1.0,
                  cacheWidth: cacheWidth,
                  fit: BoxFit.cover,
                  // Tone the bright gym photos down to sit well on the dark theme.
                  color: Colors.black.withValues(alpha: 0.12),
                  colorBlendMode: BlendMode.darken,
                  errorBuilder: (_, __, ___) => _buildFallbackTile(brand),
                ),
              );
            },
          );

    final safeRadius = widget.radius.isFinite ? math.max(0.0, widget.radius) : 14.0;
    return ClipRRect(
      borderRadius: BorderRadius.circular(safeRadius),
      child: SizedBox(
        width: widget.width,
        height: widget.height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            baseContent,
            if (widget.shade)
              const Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    key: Key('exercise_photo_shade_scrim'),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Color(0x000A0A12),
                          Color(0x550A0A12),
                          Color(0xDF0A0A12),
                        ],
                        stops: [0.0, 0.48, 1.0],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
