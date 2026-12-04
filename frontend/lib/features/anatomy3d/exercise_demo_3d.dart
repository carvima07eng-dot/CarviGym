import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../../config/theme.dart';
import 'exercise_rig_3d.dart';
import 'math3d.dart';
import 'muscle_mesh_builder.dart';

enum _DemoCameraPreset {
  threeQuarter('3/4', 0.62, 0.18),
  profile('Perfil', 1.52, 0.10),
  front('Frente', 0.0, 0.12);

  final String label;
  final double yaw;
  final double pitch;
  const _DemoCameraPreset(this.label, this.yaw, this.pitch);
}

/// Interactive, 60fps pure-Flutter 3D Articulated Animated Exercise Mannequin widget.
///
/// Renders a sculpted cyber-athletic 3D mannequin performing any of 15 biomechanically
/// accurate looping gym movements with 3D barbells, hex dumbbells, gym bench, or pull-up rig,
/// live contraction muscle glow, 360° orbit camera, playback speed & X-Ray wireframe controls.
class ExerciseDemo3D extends StatefulWidget {
  final String exerciseName;
  final String? muscleGroup;
  final ExerciseAnimationType? animationType;
  final double height;
  final bool autoPlay;
  final bool interactive;
  final bool showControls;
  final Color? accentColor;
  final double initialYaw;
  final double initialPitch;
  final bool initialXray;

  const ExerciseDemo3D({
    super.key,
    this.exerciseName = '',
    this.muscleGroup,
    this.animationType,
    this.height = 310,
    this.autoPlay = true,
    this.interactive = true,
    this.showControls = true,
    this.accentColor,
    this.initialYaw = 0.62,
    this.initialPitch = 0.18,
    this.initialXray = false,
  });

  factory ExerciseDemo3D.fromType(
    ExerciseAnimationType type, {
    Key? key,
    double height = 310,
    bool autoPlay = true,
    bool interactive = true,
    bool showControls = true,
    Color? accentColor,
    double initialYaw = 0.62,
    double initialPitch = 0.18,
  }) =>
      ExerciseDemo3D(
        key: key,
        exerciseName: type.displayName,
        animationType: type,
        height: height,
        autoPlay: autoPlay,
        interactive: interactive,
        showControls: showControls,
        accentColor: accentColor,
        initialYaw: initialYaw,
        initialPitch: initialPitch,
      );

  @override
  State<ExerciseDemo3D> createState() => _ExerciseDemo3DState();
}

class _ExerciseDemo3DState extends State<ExerciseDemo3D>
    with SingleTickerProviderStateMixin {
  static const Renderer3D _renderer = Renderer3D();
  static const List<double> _speeds = [0.5, 1.0, 1.5];
  static const int _baseCycleMs = 2800;

  late final AnimationController _controller;
  late double _yaw;
  late double _pitch;
  double _distance = 4.45;
  double _dragStartDistance = 4.45;
  int _speedIndex = 1; // 1× default
  late bool _isPlaying;
  late bool _xrayMode;
  _DemoCameraPreset? _activePreset;
  bool _didInitDeps = false;

  static _DemoCameraPreset? _matchPreset(double yaw) {
    for (final preset in _DemoCameraPreset.values) {
      if ((yaw - preset.yaw).abs() <= 0.05) return preset;
    }
    return null;
  }

  ExerciseAnimationType get _resolvedType =>
      widget.animationType ??
      ExerciseAnimationType.detect(
        widget.exerciseName,
        muscleGroup: widget.muscleGroup,
      );

  double get _speed => _speeds[_speedIndex];

  String get _speedLabel => switch (_speedIndex) {
        0 => '0.5×',
        1 => '1×',
        _ => '1.5×',
      };

  Duration _durationForSpeed(double speed) =>
      Duration(milliseconds: (_baseCycleMs / speed).round().clamp(800, 8000));

  @override
  void initState() {
    super.initState();
    _yaw = widget.initialYaw;
    _pitch = widget.initialPitch.clamp(Camera3D.minPitch, Camera3D.maxPitch);
    _activePreset = _matchPreset(_yaw);
    _xrayMode = widget.initialXray;
    _isPlaying = widget.autoPlay;
    _controller = AnimationController(
      vsync: this,
      duration: _durationForSpeed(_speed),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (!_didInitDeps) {
      _didInitDeps = true;
      if (disableAnimations) {
        _isPlaying = false;
        _controller.value = 0.48; // peak biomechanical showcase pose
      } else if (_isPlaying) {
        _controller.repeat();
      } else {
        _controller.value = 0.48;
      }
    } else if (disableAnimations && _controller.isAnimating) {
      _controller.stop();
      _isPlaying = false;
    }
  }

  @override
  void didUpdateWidget(covariant ExerciseDemo3D oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.autoPlay != widget.autoPlay) {
      final disableAnimations = MediaQuery.disableAnimationsOf(context);
      if (widget.autoPlay && !disableAnimations) {
        _isPlaying = true;
        _controller.repeat();
      } else {
        _isPlaying = false;
        _controller.stop();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _togglePlayPause() {
    AppTheme.tap();
    setState(() {
      if (_isPlaying) {
        _isPlaying = false;
        _controller.stop();
      } else {
        _isPlaying = true;
        _controller.repeat();
      }
    });
  }

  void _cycleSpeed() {
    AppTheme.tap();
    final currentProgress = _controller.value;
    setState(() {
      _speedIndex = (_speedIndex + 1) % _speeds.length;
      _controller.duration = _durationForSpeed(_speed);
      _controller.value = currentProgress;
      if (_isPlaying) {
        _controller.repeat();
      }
    });
  }

  void _selectPreset(_DemoCameraPreset preset) {
    AppTheme.tap();
    setState(() {
      _activePreset = preset;
      _yaw = preset.yaw;
      _pitch = preset.pitch;
    });
  }

  void _handleScaleStart(ScaleStartDetails details) {
    _dragStartDistance = _distance;
  }

  void _handleScaleUpdate(ScaleUpdateDetails details) {
    setState(() {
      _activePreset = null;
      if (details.pointerCount >= 2 && details.scale != 1.0 && details.scale.isFinite) {
        _distance = (_dragStartDistance / details.scale).clamp(2.8, 6.4);
      } else {
        _yaw -= details.focalPointDelta.dx * 0.012;
        _pitch = (_pitch + details.focalPointDelta.dy * 0.008)
            .clamp(Camera3D.minPitch, Camera3D.maxPitch);
      }
    });
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (!widget.interactive || event is! PointerScrollEvent) return;
    final dy = event.scrollDelta.dy;
    if (dy == 0) return;
    setState(() {
      _distance = (_distance + dy * 0.0025).clamp(2.8, 6.4);
    });
  }

  Color _phaseColor(ExercisePhase phase, Color accent) => switch (phase) {
        ExercisePhase.concentric => AppTheme.success,
        ExercisePhase.eccentric => accent,
        ExercisePhase.pause => AppTheme.warning,
      };

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final accent = widget.accentColor ?? brand.primary;
    final secondary = brand.secondary;
    final type = _resolvedType;

    return SizedBox(
      height: widget.height,
      width: double.infinity,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final frame = ExerciseRig3D.buildFrame(
              type,
              _controller.value,
              primaryAccent: AppTheme.accent,
              secondaryAccent: accent,
            );
            final camera = Camera3D(
              yaw: _yaw,
              pitch: _pitch,
              distance: _distance,
              target: const Vec3(0, -0.06, 0),
            );
            final phaseCol = _phaseColor(frame.phase, accent);

            final canvasArea = LayoutBuilder(
              builder: (context, constraints) {
                final size = Size(
                  constraints.maxWidth.isFinite ? constraints.maxWidth : 300,
                  constraints.maxHeight.isFinite ? constraints.maxHeight : widget.height,
                );
                final painter = CustomPaint(
                  size: size,
                  painter: _ExerciseCanvasPainter(
                    renderer: _renderer,
                    faces: frame.faces,
                    camera: camera,
                    xrayMode: _xrayMode,
                    accentColor: AppTheme.accent,
                    secondaryColor: secondary,
                    contraction: frame.contraction,
                  ),
                );
                if (!widget.interactive) return painter;
                return Listener(
                  onPointerSignal: _handlePointerSignal,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onScaleStart: _handleScaleStart,
                    onScaleUpdate: _handleScaleUpdate,
                    child: painter,
                  ),
                );
              },
            );

            return DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(0, -0.15),
                  radius: 1.08,
                  colors: [
                    Color.lerp(accent, AppTheme.accent, frame.contraction * 0.55)!
                        .withValues(alpha: 0.14 + 0.08 * frame.contraction),
                    AppTheme.surface,
                    AppTheme.background,
                  ],
                  stops: const [0.0, 0.56, 1.0],
                ),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: _xrayMode
                      ? AppTheme.accent.withValues(alpha: 0.45)
                      : AppTheme.border,
                ),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // 3D Articulated Mannequin & Equipment Viewport
                  canvasArea,

                  // Top HUD: Live Phase Pill + Contraction Bar (left) & Target Muscle Tags (right)
                  Positioned(
                    top: 10,
                    left: 10,
                    right: 10,
                    child: IgnorePointer(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Live Movement Phase Pill
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.background.withValues(alpha: 0.80),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: phaseCol.withValues(alpha: 0.55),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 7,
                                  height: 7,
                                  decoration: BoxDecoration(
                                    color: phaseCol,
                                    shape: BoxShape.circle,
                                    boxShadow: [
                                      BoxShadow(
                                        color: phaseCol.withValues(
                                          alpha: 0.4 + 0.5 * frame.contraction,
                                        ),
                                        blurRadius: 6,
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  frame.phase.label,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          // Target Muscle Chips (auto-scaled down so narrow padded cards never clip or overflow)
                          Expanded(
                            child: Align(
                              alignment: Alignment.topRight,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerRight,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    _MuscleTagPill(
                                      label: AnatomyMuscleGroups.label(
                                        frame.primaryMuscle,
                                      ),
                                      color: AppTheme.accent,
                                      isPrimary: true,
                                    ),
                                    for (final sec in frame.secondaryMuscles.take(2)) ...[
                                      const SizedBox(width: 4),
                                      _MuscleTagPill(
                                        label: AnatomyMuscleGroups.label(sec),
                                        color: accent,
                                        isPrimary: false,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Bottom Floating Glass Control Bar
                  if (widget.showControls)
                    Positioned(
                      left: 8,
                      right: 8,
                      bottom: 10,
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.background.withValues(alpha: 0.82),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: AppTheme.border.withValues(alpha: 0.9),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                // Play / Pause
                                _DemoControlChip(
                                  icon: _isPlaying
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                  tooltip: _isPlaying ? 'Pausar' : 'Reproducir',
                                  active: _isPlaying,
                                  activeColor: AppTheme.accent,
                                  onTap: _togglePlayPause,
                                ),
                                const SizedBox(width: 3),
                                // Speed Cycle (0.5× / 1× / 1.5×)
                                _DemoControlChip(
                                  label: _speedLabel,
                                  active: _speedIndex != 1,
                                  activeColor: AppTheme.warning,
                                  onTap: _cycleSpeed,
                                ),
                                const SizedBox(width: 4),
                                Container(
                                  width: 1,
                                  height: 15,
                                  color: AppTheme.border,
                                ),
                                const SizedBox(width: 4),
                                // Camera Angle Presets: 3/4, Perfil, Frente
                                for (final preset in _DemoCameraPreset.values) ...[
                                  _DemoControlChip(
                                    label: preset.label,
                                    active: _activePreset == preset,
                                    activeColor: accent,
                                    onTap: () => _selectPreset(preset),
                                  ),
                                  const SizedBox(width: 3),
                                ],
                                // X-Ray Wireframe Toggle
                                _DemoControlChip(
                                  icon: Icons.grid_4x4_rounded,
                                  label: 'Rayos X',
                                  active: _xrayMode,
                                  activeColor: AppTheme.accent,
                                  onTap: () {
                                    AppTheme.tap();
                                    setState(() => _xrayMode = !_xrayMode);
                                  },
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _ExerciseCanvasPainter extends CustomPainter {
  final Renderer3D renderer;
  final List<MeshFace3D> faces;
  final Camera3D camera;
  final bool xrayMode;
  final Color accentColor;
  final Color secondaryColor;
  final double contraction;

  _ExerciseCanvasPainter({
    required this.renderer,
    required this.faces,
    required this.camera,
    required this.xrayMode,
    required this.accentColor,
    required this.secondaryColor,
    required this.contraction,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    renderer.paintHoloPedestal(
      canvas,
      size,
      camera,
      floorY: ExerciseRig3D.floorY,
      accentColor: accentColor,
      secondaryColor: secondaryColor,
      pulse: contraction,
    );

    final sorted = renderer.prepareFaces(
      faces: faces,
      camera: camera,
      viewport: size,
      xrayMode: xrayMode,
      accentRimColor: xrayMode ? AppTheme.accent : null,
    );

    renderer.paintFaces(
      canvas,
      size,
      sorted,
      xrayMode: xrayMode,
      wireColor: AppTheme.accent,
    );
  }

  @override
  bool shouldRepaint(covariant _ExerciseCanvasPainter old) =>
      old.camera.yaw != camera.yaw ||
      old.camera.pitch != camera.pitch ||
      old.camera.distance != camera.distance ||
      old.xrayMode != xrayMode ||
      old.accentColor != accentColor ||
      old.secondaryColor != secondaryColor ||
      old.contraction != contraction ||
      old.faces != faces;
}

class _MuscleTagPill extends StatelessWidget {
  final String label;
  final Color color;
  final bool isPrimary;

  const _MuscleTagPill({
    required this.label,
    required this.color,
    required this.isPrimary,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: isPrimary
            ? color.withValues(alpha: 0.22)
            : AppTheme.background.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: color.withValues(alpha: isPrimary ? 0.75 : 0.40),
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: isPrimary ? FontWeight.w700 : FontWeight.w600,
          color: isPrimary ? AppTheme.textPrimary : AppTheme.textSecondary,
        ),
      ),
    );
  }
}

class _DemoControlChip extends StatelessWidget {
  final IconData? icon;
  final String? label;
  final String? tooltip;
  final bool active;
  final Color activeColor;
  final VoidCallback onTap;

  const _DemoControlChip({
    this.icon,
    this.label,
    this.tooltip,
    required this.active,
    required this.activeColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final child = Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
          decoration: BoxDecoration(
            color: active
                ? activeColor.withValues(alpha: 0.22)
                : AppTheme.surface.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: active
                  ? activeColor.withValues(alpha: 0.85)
                  : Colors.transparent,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null)
                Icon(
                  icon,
                  size: 13,
                  color: active ? activeColor : AppTheme.textSecondary,
                ),
              if (icon != null && label != null) const SizedBox(width: 3),
              if (label != null)
                Text(
                  label!,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                    color: active ? AppTheme.textPrimary : AppTheme.textSecondary,
                  ),
                ),
            ],
          ),
        ),
      ),
    );

    if (tooltip != null) {
      return Tooltip(message: tooltip!, child: child);
    }
    return child;
  }
}
