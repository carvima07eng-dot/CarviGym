import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../../config/theme.dart';
import 'exercise_rig_3d.dart';
import 'math3d.dart';
import 'muscle_mesh_builder.dart';

typedef _ExerciseCameraFraming = ({
  Vec3 target,
  double distance,
  double defaultYaw,
});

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
/// Renders a sculpted cyber-athletic 3D mannequin performing any of 27 biomechanically
/// accurate looping gym movements with 3D barbells, hex dumbbells, flat/incline/transverse
/// benches, modular cable towers with rising weight stacks & taut live cables, dip station,
/// seated/prone leg machines, pull-up rig, live contraction glow, biomechanical depth/touch
/// planes, live `3·1·1·0` tempo clock, scrubbable rep timeline, 3D motion trajectory arcs,
/// interior X-Ray skeleton + joint torque rings, and 360° orbit camera.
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
  final AvatarMorphology morphology;
  final bool? showTargetPlane;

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
    this.morphology = AvatarMorphology.athletic,
    this.showTargetPlane,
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
    AvatarMorphology morphology = AvatarMorphology.athletic,
    bool? showTargetPlane,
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
        morphology: morphology,
        showTargetPlane: showTargetPlane,
      );

  @override
  State<ExerciseDemo3D> createState() => _ExerciseDemo3DState();
}

class _ExerciseDemo3DState extends State<ExerciseDemo3D>
    with TickerProviderStateMixin {
  static const Renderer3D _renderer = Renderer3D();
  static const List<double> _speeds = [0.5, 1.0, 1.5];
  static const double _defaultInitialYaw = 0.62;

  late final AnimationController _controller;
  late final AnimationController _cameraTransitionController;
  final Map<String, TextPainter> _torqueTextCache = {};
  late double _yaw;
  late double _pitch;
  late double _distance;
  late Vec3 _target;
  double _dragStartDistance = 4.45;
  bool _didPinch = false;
  int _speedIndex = 1; // 1× default
  late bool _isPlaying;
  late bool _xrayMode;
  _DemoCameraPreset? _activePreset;
  bool _didInitDeps = false;

  // Smooth 280ms cubic ease-out camera transition snapshots
  double _camStartYaw = 0.62;
  double _camTargetYaw = 0.62;
  double _camStartPitch = 0.18;
  double _camTargetPitch = 0.18;
  double _camStartDistance = 4.45;
  double _camTargetDistance = 4.45;
  Vec3 _camStartTarget = const Vec3(0, -0.08, 0);
  Vec3 _camTargetTarget = const Vec3(0, -0.08, 0);

  static _ExerciseCameraFraming _framingFor(ExerciseAnimationType type) => switch (type) {
        ExerciseAnimationType.pushUp ||
        ExerciseAnimationType.corePlankCrunch =>
          (target: const Vec3(0, -0.68, -0.05), distance: 2.95, defaultYaw: 1.05),
        ExerciseAnimationType.benchPress ||
        ExerciseAnimationType.legCurl ||
        ExerciseAnimationType.legExtension ||
        ExerciseAnimationType.hipThrust =>
          (target: const Vec3(0, -0.44, 0.0), distance: 4.05, defaultYaw: 0.85),
        ExerciseAnimationType.inclineBenchPress =>
          (target: const Vec3(0, -0.18, -0.06), distance: 4.25, defaultYaw: 0.82),
        ExerciseAnimationType.overheadPress ||
        ExerciseAnimationType.pullUp ||
        ExerciseAnimationType.tricepExtension ||
        ExerciseAnimationType.hangingLegRaise =>
          (target: const Vec3(0, 0.14, 0.0), distance: 5.05, defaultYaw: 0.62),
        ExerciseAnimationType.latPulldown ||
        ExerciseAnimationType.cableTricepPushdown ||
        ExerciseAnimationType.facePull =>
          (target: const Vec3(0, 0.04, 0.16), distance: 4.85, defaultYaw: 0.84),
        ExerciseAnimationType.cableChestFly =>
          (target: const Vec3(0, -0.06, 0.08), distance: 4.95, defaultYaw: 0.72),
        ExerciseAnimationType.seatedCableRow =>
          (target: const Vec3(0, -0.10, 0.12), distance: 4.75, defaultYaw: 0.72),
        ExerciseAnimationType.parallelBarDips =>
          (target: const Vec3(0, 0.02, -0.04), distance: 4.55, defaultYaw: 0.78),
        _ => (target: const Vec3(0, -0.08, 0.0), distance: 4.45, defaultYaw: 0.62),
      };

  static ExerciseAnimationType _resolveTypeFor(ExerciseDemo3D w) =>
      w.animationType ??
      ExerciseAnimationType.detect(
        w.exerciseName,
        muscleGroup: w.muscleGroup,
      );

  static _DemoCameraPreset? _matchPreset(double yaw, _ExerciseCameraFraming framing) {
    if ((yaw - framing.defaultYaw).abs() <= 0.05) {
      return _DemoCameraPreset.threeQuarter;
    }
    for (final preset in _DemoCameraPreset.values) {
      if ((yaw - preset.yaw).abs() <= 0.05) return preset;
    }
    return null;
  }

  ExerciseAnimationType get _resolvedType => _resolveTypeFor(widget);

  double get _speed => _speeds[_speedIndex];

  String get _speedLabel => switch (_speedIndex) {
        0 => '0.5×',
        1 => '1×',
        _ => '1.5×',
      };

  Duration _durationForTypeAndSpeed(ExerciseAnimationType type, double speed) {
    final tempoSec = ExerciseRig3D.tempoFor(type).totalSeconds;
    final baseMs = (tempoSec * 580).clamp(2400, 4200);
    return Duration(milliseconds: (baseMs / speed).round().clamp(900, 8400));
  }

  @override
  void initState() {
    super.initState();
    final framing = _framingFor(_resolvedType);
    final useCustomYaw = (widget.initialYaw - _defaultInitialYaw).abs() > 1e-4;
    _yaw = useCustomYaw ? widget.initialYaw : framing.defaultYaw;
    _pitch = widget.initialPitch.clamp(Camera3D.minPitch, Camera3D.maxPitch);
    _distance = framing.distance;
    _target = framing.target;
    _dragStartDistance = _distance;
    _activePreset = _matchPreset(_yaw, framing);
    _xrayMode = widget.initialXray;
    _isPlaying = widget.autoPlay;

    _controller = AnimationController(
      vsync: this,
      duration: _durationForTypeAndSpeed(_resolvedType, _speed),
    );
    _cameraTransitionController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    )..addListener(_onCameraTransitionTick);
  }

  void _onCameraTransitionTick() {
    final t = Curves.easeOutCubic.transform(_cameraTransitionController.value);
    final deltaYaw = math.atan2(
      math.sin(_camTargetYaw - _camStartYaw),
      math.cos(_camTargetYaw - _camStartYaw),
    );
    _yaw = _camStartYaw + deltaYaw * t;
    _pitch = _camStartPitch + (_camTargetPitch - _camStartPitch) * t;
    _distance = _camStartDistance + (_camTargetDistance - _camStartDistance) * t;
    _target = _camStartTarget.lerp(_camTargetTarget, t);
  }

  void _transitionCameraTo({
    required double yaw,
    required double pitch,
    required double distance,
    required Vec3 target,
  }) {
    final safePitch = pitch.clamp(Camera3D.minPitch, Camera3D.maxPitch);
    final safeDist = distance.clamp(2.4, 6.6);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (disableAnimations) {
      _cameraTransitionController.stop();
      _yaw = yaw;
      _pitch = safePitch;
      _distance = safeDist;
      _target = target;
      return;
    }
    _camStartYaw = _yaw;
    _camTargetYaw = yaw;
    _camStartPitch = _pitch;
    _camTargetPitch = safePitch;
    _camStartDistance = _distance;
    _camTargetDistance = safeDist;
    _camStartTarget = _target;
    _camTargetTarget = target;
    _cameraTransitionController.forward(from: 0.0);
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
    } else if (disableAnimations) {
      if (_controller.isAnimating) {
        _controller.stop();
        _isPlaying = false;
      }
      if (_cameraTransitionController.isAnimating) {
        _cameraTransitionController.stop();
        _yaw = _camTargetYaw;
        _pitch = _camTargetPitch;
        _distance = _camTargetDistance;
        _target = _camTargetTarget;
      }
    }
  }

  @override
  void didUpdateWidget(covariant ExerciseDemo3D oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldType = _resolveTypeFor(oldWidget);
    final newType = _resolveTypeFor(widget);
    if (oldType != newType) {
      final currentProgress = _controller.value;
      _controller.duration = _durationForTypeAndSpeed(newType, _speed);
      _controller.value = currentProgress;
      if (_isPlaying && !MediaQuery.disableAnimationsOf(context)) {
        _controller.repeat();
      }
      final framing = _framingFor(newType);
      final useCustomYaw = (widget.initialYaw - _defaultInitialYaw).abs() > 1e-4;
      final targetYaw = useCustomYaw ? widget.initialYaw : framing.defaultYaw;
      _activePreset = _matchPreset(targetYaw, framing);
      _transitionCameraTo(
        yaw: targetYaw,
        pitch: widget.initialPitch,
        distance: framing.distance,
        target: framing.target,
      );
    } else if ((oldWidget.initialYaw - widget.initialYaw).abs() > 1e-4 ||
        (oldWidget.initialPitch - widget.initialPitch).abs() > 1e-4) {
      final framing = _framingFor(newType);
      final useCustomYaw = (widget.initialYaw - _defaultInitialYaw).abs() > 1e-4;
      final targetYaw = useCustomYaw ? widget.initialYaw : framing.defaultYaw;
      _activePreset = _matchPreset(targetYaw, framing);
      _transitionCameraTo(
        yaw: targetYaw,
        pitch: widget.initialPitch,
        distance: _distance,
        target: _target,
      );
    }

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
    _cameraTransitionController.removeListener(_onCameraTransitionTick);
    _cameraTransitionController.dispose();
    _controller.dispose();
    for (final tp in _torqueTextCache.values) {
      tp.dispose();
    }
    _torqueTextCache.clear();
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
      _controller.duration = _durationForTypeAndSpeed(_resolvedType, _speed);
      _controller.value = currentProgress;
      if (_isPlaying) {
        _controller.repeat();
      }
    });
  }

  void _selectPreset(_DemoCameraPreset preset) {
    AppTheme.tap();
    final framing = _framingFor(_resolvedType);
    final targetYaw = preset == _DemoCameraPreset.threeQuarter ? framing.defaultYaw : preset.yaw;
    setState(() {
      _activePreset = preset;
      _transitionCameraTo(
        yaw: targetYaw,
        pitch: preset.pitch,
        distance: framing.distance,
        target: framing.target,
      );
    });
  }

  void _handleScaleStart(ScaleStartDetails details) {
    _cameraTransitionController.stop();
    _didPinch = details.pointerCount >= 2;
    _dragStartDistance = _distance;
  }

  void _handleScaleUpdate(ScaleUpdateDetails details) {
    setState(() {
      _activePreset = null;
      if (details.pointerCount >= 2) {
        _didPinch = true;
        if (details.scale != 1.0 && details.scale.isFinite) {
          _distance = (_dragStartDistance / details.scale).clamp(2.4, 6.6);
        }
      } else if (!_didPinch) {
        _yaw -= details.focalPointDelta.dx * 0.012;
        _pitch = (_pitch + details.focalPointDelta.dy * 0.008)
            .clamp(Camera3D.minPitch, Camera3D.maxPitch);
      }
    });
  }

  void _handleScaleEnd(ScaleEndDetails details) {
    _didPinch = false;
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (!widget.interactive || event is! PointerScrollEvent) return;
    final dy = event.scrollDelta.dy;
    if (dy == 0) return;
    _cameraTransitionController.stop();
    setState(() {
      _distance = (_distance + dy * 0.0025).clamp(2.4, 6.6);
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
    final showTargetPlane = widget.showTargetPlane ?? widget.showControls;
    final showTempoClock = widget.showControls && widget.height >= 250;
    final showScrubBar = widget.showControls && widget.height >= 260;

    return SizedBox(
      height: widget.height,
      width: double.infinity,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: AnimatedBuilder(
          animation: Listenable.merge([_controller, _cameraTransitionController]),
          builder: (context, _) {
            final frame = ExerciseRig3D.buildFrame(
              type,
              _controller.value,
              primaryAccent: AppTheme.accent,
              secondaryAccent: accent,
              morphology: widget.morphology,
            );
            final camera = Camera3D(
              yaw: _yaw,
              pitch: _pitch,
              distance: _distance,
              target: _target,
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
                    type: type,
                    frame: frame,
                    camera: camera,
                    xrayMode: _xrayMode,
                    showTargetPlane: showTargetPlane,
                    morphology: widget.morphology,
                    accentColor: AppTheme.accent,
                    secondaryColor: secondary,
                    phaseColor: phaseCol,
                    torqueTextCache: _torqueTextCache,
                  ),
                );
                if (!widget.interactive) return painter;
                return Listener(
                  onPointerSignal: _handlePointerSignal,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onScaleStart: _handleScaleStart,
                    onScaleUpdate: _handleScaleUpdate,
                    onScaleEnd: _handleScaleEnd,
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
                  // 3D Articulated Mannequin, Equipment, Depth Plane & 3D Trajectory Arc Viewport
                  canvasArea,

                  // Top HUD: Live Phase Pill + Contraction Bar + Live Tempo Clock (left) & Target Muscle Tags (right)
                  Positioned(
                    top: 10,
                    left: 10,
                    right: 10,
                    child: IgnorePointer(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Live Movement Phase Pill + Live Contraction Bar + 3·1·1·0 Tempo Clock
                          Flexible(
                            flex: 5,
                            fit: FlexFit.loose,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Container(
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
                                    const SizedBox(width: 6),
                                    Container(
                                      width: 28,
                                      height: 3,
                                      decoration: BoxDecoration(
                                        color: AppTheme.surface.withValues(alpha: 0.90),
                                        borderRadius: BorderRadius.circular(999),
                                      ),
                                      alignment: Alignment.centerLeft,
                                      child: FractionallySizedBox(
                                        widthFactor: frame.contraction.clamp(0.08, 1.0),
                                        child: Container(
                                          decoration: BoxDecoration(
                                            color: phaseCol,
                                            borderRadius: BorderRadius.circular(999),
                                          ),
                                        ),
                                      ),
                                    ),
                                    if (showTempoClock) ...[
                                      const SizedBox(width: 7),
                                      Container(
                                        width: 1,
                                        height: 11,
                                        color: AppTheme.border,
                                      ),
                                      const SizedBox(width: 6),
                                      _TempoClockStrip(
                                        tempo: frame.tempo,
                                        activeSlot: frame.activeTempoSlot,
                                        activeColor: phaseCol,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          // Target Muscle Chips (auto-scaled down so narrow padded cards never clip or overflow)
                          Expanded(
                            flex: 5,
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

                  // Bottom Floating Frosted-Glass HUD + Compact Scrubbable Rep Timeline
                  if (widget.showControls)
                    Positioned(
                      left: 8,
                      right: 8,
                      bottom: 10,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (showScrubBar)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: SizedBox(
                                width: 220,
                                height: 18,
                                child: SliderTheme(
                                  data: SliderTheme.of(context).copyWith(
                                    trackHeight: 2.5,
                                    thumbShape: const RoundSliderThumbShape(
                                      enabledThumbRadius: 5.0,
                                    ),
                                    overlayShape: const RoundSliderOverlayShape(
                                      overlayRadius: 10.0,
                                    ),
                                    activeTrackColor: phaseCol,
                                    inactiveTrackColor: AppTheme.border.withValues(alpha: 0.75),
                                    thumbColor: Colors.white,
                                  ),
                                  child: Semantics(
                                    label: 'Progreso de la repetición',
                                    child: Slider(
                                      value: _controller.value.clamp(0.0, 1.0),
                                      onChangeStart: (_) {
                                        if (_isPlaying) {
                                          setState(() {
                                            _isPlaying = false;
                                            _controller.stop();
                                          });
                                        }
                                      },
                                      onChanged: (v) {
                                        _controller.value = v.clamp(0.0, 1.0);
                                      },
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          Center(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(999),
                                child: BackdropFilter(
                                  filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 5,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppTheme.background.withValues(alpha: 0.72),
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
                                        // X-Ray Wireframe + Interior Skeleton + Joint Torque Toggle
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
                          ),
                        ],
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

class _TempoClockStrip extends StatelessWidget {
  final ExerciseTempo tempo;
  final int activeSlot;
  final Color activeColor;

  const _TempoClockStrip({
    required this.tempo,
    required this.activeSlot,
    required this.activeColor,
  });

  @override
  Widget build(BuildContext context) {
    final values = [tempo.eccentric, tempo.bottomPause, tempo.concentric, tempo.topPause];
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < 4; i++) ...[
          if (i > 0)
            const Text(
              '·',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: AppTheme.textSecondary,
              ),
            ),
          Text(
            '${values[i]}',
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: i == activeSlot ? FontWeight.w800 : FontWeight.w600,
              color: i == activeSlot ? activeColor : AppTheme.textSecondary,
            ),
          ),
        ],
      ],
    );
  }
}

class _ExerciseCanvasPainter extends CustomPainter {
  final Renderer3D renderer;
  final ExerciseAnimationType type;
  final ExerciseFrame3D frame;
  final Camera3D camera;
  final bool xrayMode;
  final bool showTargetPlane;
  final AvatarMorphology morphology;
  final Color accentColor;
  final Color secondaryColor;
  final Color phaseColor;
  final Map<String, TextPainter> torqueTextCache;

  _ExerciseCanvasPainter({
    required this.renderer,
    required this.type,
    required this.frame,
    required this.camera,
    required this.xrayMode,
    required this.showTargetPlane,
    required this.morphology,
    required this.accentColor,
    required this.secondaryColor,
    required this.phaseColor,
    required this.torqueTextCache,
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
      pulse: frame.contraction,
      shadowAnchors: ExerciseRig3D.shadowAnchors(frame.pose, type),
    );

    final sorted = renderer.prepareFaces(
      faces: frame.faces,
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
      collectHitPolygons: false,
      onPaintXrayInterior: xrayMode
          ? () => Renderer3D.paintXraySkeleton(
                canvas,
                size,
                camera,
                skeleton: frame.pose.toXraySkeleton,
                jointColor: AppTheme.accent,
              )
          : null,
    );

    if (showTargetPlane && frame.guide != null) {
      Renderer3D.paintBiomechanicalGuide(
        canvas,
        size,
        camera,
        guide: frame.guide!,
        idleColor: accentColor,
        reachedColor: AppTheme.success,
      );
    }

    if (xrayMode && frame.torqueJoints.isNotEmpty) {
      Renderer3D.paintJointTorqueRings(
        canvas,
        size,
        camera,
        joints: frame.torqueJoints,
        textPainterCache: torqueTextCache,
      );
    }

    Renderer3D.paintTrajectoryGuide(
      canvas,
      size,
      camera,
      pathPoints: ExerciseRig3D.trajectoryPath(type, morphology: morphology),
      repProgress: frame.repProgress,
      isConcentric: frame.phase == ExercisePhase.concentric,
      forwardOnConcentric: ExerciseRig3D.startsConcentric(type),
      isPaused: frame.phase == ExercisePhase.pause,
      phaseColor: phaseColor,
    );
  }

  @override
  bool shouldRepaint(covariant _ExerciseCanvasPainter old) =>
      old.camera.yaw != camera.yaw ||
      old.camera.pitch != camera.pitch ||
      old.camera.distance != camera.distance ||
      old.camera.target != camera.target ||
      old.xrayMode != xrayMode ||
      old.showTargetPlane != showTargetPlane ||
      old.morphology != morphology ||
      old.accentColor != accentColor ||
      old.secondaryColor != secondaryColor ||
      old.phaseColor != phaseColor ||
      old.type != type ||
      old.frame.contraction != frame.contraction ||
      old.frame.repProgress != frame.repProgress ||
      old.frame.phase != frame.phase ||
      old.frame.faces != frame.faces;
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
