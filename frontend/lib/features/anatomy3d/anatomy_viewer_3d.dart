import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import '../../config/theme.dart';
import 'math3d.dart';
import 'muscle_mesh_builder.dart';

/// Interactive, 60fps pure-Flutter 3D Anatomical Muscle Avatar viewer.
///
/// Supports 360° drag orbit with inertial velocity decay, vertical pitch tilt,
/// pinch/wheel zoom, exact 3D screen-space muscle hit testing from front/side/back,
/// idle breathing, auto-turntable, rotating 3D holo-pedestal, and X-Ray wireframe mode.
class AnatomyViewer3D extends StatefulWidget {
  final Map<String, Color> muscleColors;
  final Map<String, double> muscleIntensity;
  final String? selectedMuscle;
  final ValueChanged<String>? onMuscleTap;
  final double height;
  final bool interactive;
  final bool autoRotate;
  final bool showControls;
  final bool compact;
  final Color? accentColor;
  final double initialYaw;
  final double initialPitch;
  final bool initialXray;
  final Set<String> pulsingMuscles;

  const AnatomyViewer3D({
    super.key,
    this.muscleColors = const {},
    this.muscleIntensity = const {},
    this.selectedMuscle,
    this.onMuscleTap,
    this.height = 340,
    this.interactive = true,
    this.autoRotate = false,
    this.showControls = true,
    this.compact = false,
    this.accentColor,
    this.initialYaw = 0.0,
    this.initialPitch = 0.08,
    this.initialXray = false,
    this.pulsingMuscles = const {},
  });

  /// Maps recovery percentage (`0..100`) to CarviGym's neon recovery palette:
  /// `>=80` emerald, `60..79` cyan, `40..59` amber, `<40` pulsing crimson.
  static Color recoveryColorFor(double pct) {
    if (pct >= 80.0) return AppTheme.success;
    if (pct >= 60.0) return AppTheme.accent;
    if (pct >= 40.0) return AppTheme.warning;
    return AppTheme.error;
  }

  /// Glow intensity corresponding to recovery urgency (`<40` fatigued glows strongest).
  static double recoveryIntensityFor(double pct) {
    if (pct >= 80.0) return 0.50;
    if (pct >= 60.0) return 0.62;
    if (pct >= 40.0) return 0.76;
    return 0.94;
  }

  /// Maps CarviGym rank tier names (Spanish, English, or backend codes like `GOLD_2`)
  /// to metallic neon tints.
  static Color rankColorFor(String tier) {
    final t = tier.trim().toUpperCase();
    if (t.contains('LEYENDA') || t.contains('LEGEND') || t.contains('ELITE') || t.contains('ÉLITE')) {
      return const Color(0xFFFF4D9E);
    }
    if (t.contains('MAESTRO') || t.contains('MASTER')) {
      return const Color(0xFFC05CFF);
    }
    if (t.contains('DIAMANTE') || t.contains('DIAMOND')) {
      return const Color(0xFF5B9BFF);
    }
    if (t.contains('PLATINO') || t.contains('PLATINUM')) {
      return const Color(0xFF3FE0CB);
    }
    if (t.contains('ORO') || t.contains('GOLD')) {
      return const Color(0xFFFFD24C);
    }
    if (t.contains('PLATA') || t.contains('SILVER')) {
      return const Color(0xFFDCE4F2);
    }
    if (t.contains('BRONCE') || t.contains('BRONZE')) {
      return const Color(0xFFE09152);
    }
    return const Color(0xFF6B6F99);
  }

  /// Glow intensity scaled by rank tier prestige.
  static double rankIntensityFor(String tier) {
    final t = tier.trim().toUpperCase();
    if (t.contains('LEYENDA') || t.contains('LEGEND') || t.contains('ELITE') || t.contains('ÉLITE')) {
      return 0.95;
    }
    if (t.contains('MAESTRO') || t.contains('MASTER')) return 0.88;
    if (t.contains('DIAMANTE') || t.contains('DIAMOND')) return 0.82;
    if (t.contains('PLATINO') || t.contains('PLATINUM')) return 0.74;
    if (t.contains('ORO') || t.contains('GOLD')) return 0.64;
    if (t.contains('PLATA') || t.contains('SILVER')) return 0.50;
    if (t.contains('BRONCE') || t.contains('BRONZE')) return 0.42;
    return 0.35;
  }

  /// Recovery heatmap preset (`>=80` emerald, `60..79` cyan, `40..59` amber, `<40` pulsing crimson).
  factory AnatomyViewer3D.recovery(
    Map<String, double> recoveryByMuscle, {
    Key? key,
    String? selectedMuscle,
    ValueChanged<String>? onMuscleTap,
    double height = 340,
    bool interactive = true,
    bool autoRotate = false,
    bool showControls = true,
    bool compact = false,
    Color? accentColor,
    double initialYaw = 0.0,
    double initialPitch = 0.08,
  }) {
    final colors = <String, Color>{};
    final intensities = <String, double>{};
    final pulsing = <String>{};
    for (final entry in recoveryByMuscle.entries) {
      final norm = AnatomyMuscleGroups.fromBackendCode(entry.key);
      final pct = entry.value.isFinite ? entry.value.clamp(0.0, 100.0).toDouble() : 100.0;
      colors[norm] = recoveryColorFor(pct);
      intensities[norm] = recoveryIntensityFor(pct);
      if (pct < 40.0) pulsing.add(norm);
    }
    final normSelected =
        selectedMuscle != null ? AnatomyMuscleGroups.fromBackendCode(selectedMuscle) : null;
    return AnatomyViewer3D(
      key: key,
      muscleColors: colors,
      muscleIntensity: intensities,
      selectedMuscle: normSelected,
      onMuscleTap: onMuscleTap,
      height: height,
      interactive: interactive,
      autoRotate: autoRotate,
      showControls: showControls,
      compact: compact,
      accentColor: accentColor,
      initialYaw: initialYaw,
      initialPitch: initialPitch,
      pulsingMuscles: pulsing,
    );
  }

  /// Muscle rank heatmap preset (Bronce/Plata/Oro/Platino/Diamante/Maestro/Leyenda/Élite).
  factory AnatomyViewer3D.ranks(
    Map<String, String> tierByMuscle, {
    Key? key,
    String? selectedMuscle,
    ValueChanged<String>? onMuscleTap,
    double height = 340,
    bool interactive = true,
    bool autoRotate = false,
    bool showControls = true,
    bool compact = false,
    Color? accentColor,
    double initialYaw = 0.0,
    double initialPitch = 0.08,
  }) {
    final colors = <String, Color>{};
    final intensities = <String, double>{};
    for (final entry in tierByMuscle.entries) {
      final norm = AnatomyMuscleGroups.fromBackendCode(entry.key);
      colors[norm] = rankColorFor(entry.value);
      intensities[norm] = rankIntensityFor(entry.value);
    }
    final normSelected =
        selectedMuscle != null ? AnatomyMuscleGroups.fromBackendCode(selectedMuscle) : null;
    return AnatomyViewer3D(
      key: key,
      muscleColors: colors,
      muscleIntensity: intensities,
      selectedMuscle: normSelected,
      onMuscleTap: onMuscleTap,
      height: height,
      interactive: interactive,
      autoRotate: autoRotate,
      showControls: showControls,
      compact: compact,
      accentColor: accentColor,
      initialYaw: initialYaw,
      initialPitch: initialPitch,
    );
  }

  /// Target / Synergist exercise highlight preset (auto-orients to back for posterior targets).
  factory AnatomyViewer3D.target({
    Key? key,
    required String primaryMuscle,
    List<String> secondaryMuscles = const [],
    Color primaryColor = AppTheme.accent,
    Color secondaryColor = AppTheme.primary,
    String? selectedMuscle,
    ValueChanged<String>? onMuscleTap,
    double height = 340,
    bool interactive = true,
    bool autoRotate = false,
    bool showControls = true,
    bool compact = false,
    Color? accentColor,
    double? initialYaw,
    double initialPitch = 0.08,
  }) {
    final normPrimary = AnatomyMuscleGroups.fromBackendCode(primaryMuscle);
    final colors = <String, Color>{normPrimary: primaryColor};
    final intensities = <String, double>{normPrimary: 0.96};
    for (final sec in secondaryMuscles) {
      final normSec = AnatomyMuscleGroups.fromBackendCode(sec);
      if (normSec == normPrimary) continue;
      colors[normSec] = secondaryColor;
      intensities[normSec] = 0.56;
    }
    final normSelected = selectedMuscle != null
        ? AnatomyMuscleGroups.fromBackendCode(selectedMuscle)
        : normPrimary;
    final resolvedYaw = initialYaw ??
        (AnatomyMuscleGroups.posterior.contains(normPrimary) ? math.pi : 0.0);

    return AnatomyViewer3D(
      key: key,
      muscleColors: colors,
      muscleIntensity: intensities,
      selectedMuscle: normSelected,
      onMuscleTap: onMuscleTap,
      height: height,
      interactive: interactive,
      autoRotate: autoRotate,
      showControls: showControls,
      compact: compact,
      accentColor: accentColor ?? primaryColor,
      initialYaw: resolvedYaw,
      initialPitch: initialPitch,
    );
  }

  @override
  State<AnatomyViewer3D> createState() => _AnatomyViewer3DState();
}

class _AnatomyViewer3DState extends State<AnatomyViewer3D>
    with SingleTickerProviderStateMixin {
  static const Renderer3D _renderer = Renderer3D();

  late double _yaw;
  late double _pitch;
  double _distance = 4.25;
  late bool _autoRotate;
  late bool _xrayMode;

  bool _isDragging = false;
  bool _didPinch = false;
  double _dragStartDistance = 4.25;
  double _angularVelocity = 0.0; // rad/s

  // Smooth camera preset transition state
  bool _presetAnimating = false;
  double _presetStartYaw = 0.0;
  double _presetTargetYaw = 0.0;
  double _presetStartPitch = 0.08;
  double _presetTargetPitch = 0.08;
  double _presetProgress = 0.0;

  // Time accumulator for breathing & crimson pulse when ticker runs
  double _animSeconds = 0.0;
  Duration? _lastTick;
  Ticker? _ticker;

  // Retained projected screen polygons from latest paint for instant 3D hit testing
  List<HitPolygon3D> _lastHitPolygons = const [];
  Size _lastViewport = Size.zero;

  // Static drag mesh cache: avoids rebuilding 680+ faces during static orbit drag/zoom/X-Ray toggles.
  List<MeshFace3D>? _cachedFaces;
  Map<String, Color>? _cacheMuscleColors;
  Map<String, double>? _cacheMuscleIntensity;
  String? _cacheSelectedMuscle;
  Set<String>? _cachePulsingMuscles;
  Color? _cacheAccentColor;
  double _cacheAnimSeconds = double.nan;

  bool _animationsDisabled = false;

  @override
  void initState() {
    super.initState();
    _yaw = widget.initialYaw;
    _pitch = widget.initialPitch.clamp(Camera3D.minPitch, Camera3D.maxPitch);
    _autoRotate = widget.autoRotate;
    _xrayMode = widget.initialXray;
    _ticker = createTicker(_onTick);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _animationsDisabled = MediaQuery.disableAnimationsOf(context);
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant AnatomyViewer3D oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.autoRotate != widget.autoRotate) {
      _autoRotate = widget.autoRotate;
    }
    if (oldWidget.initialYaw != widget.initialYaw) {
      _yaw = widget.initialYaw;
      _presetAnimating = false;
      _angularVelocity = 0.0;
    }
    _syncTicker();
  }

  @override
  void dispose() {
    _ticker?.dispose();
    super.dispose();
  }

  bool get _needsTicker {
    if (_animationsDisabled) return false;
    return (_autoRotate && !_isDragging) ||
        _angularVelocity.abs() > 0.01 ||
        _presetAnimating;
  }

  void _syncTicker() {
    final t = _ticker;
    if (t == null) return;
    if (_needsTicker) {
      if (!t.isActive) {
        _lastTick = null;
        t.start();
      }
    } else {
      if (t.isActive) {
        t.stop();
        _lastTick = null;
      }
    }
  }

  void _onTick(Duration elapsed) {
    final prev = _lastTick;
    _lastTick = elapsed;
    final dt = prev == null
        ? 1.0 / 60.0
        : ((elapsed - prev).inMicroseconds / 1e6).clamp(0.001, 0.05);

    var changed = false;

    // 1. Camera preset smooth shortest-arc transition
    if (_presetAnimating) {
      _presetProgress = (_presetProgress + dt / 0.36).clamp(0.0, 1.0);
      final ease = 1.0 - math.pow(1.0 - _presetProgress, 3).toDouble();
      final deltaYaw = math.atan2(
        math.sin(_presetTargetYaw - _presetStartYaw),
        math.cos(_presetTargetYaw - _presetStartYaw),
      );
      _yaw = _presetStartYaw + deltaYaw * ease;
      _pitch = _presetStartPitch + (_presetTargetPitch - _presetStartPitch) * ease;
      changed = true;
      if (_presetProgress >= 1.0) {
        _yaw = _presetTargetYaw;
        _pitch = _presetTargetPitch;
        _presetAnimating = false;
      }
    }

    // 2. Inertial velocity decay after drag release
    if (!_isDragging && _angularVelocity.abs() > 0.01) {
      _yaw += _angularVelocity * dt;
      _angularVelocity *= math.pow(0.90, dt * 60.0).toDouble();
      if (_angularVelocity.abs() <= 0.01) _angularVelocity = 0.0;
      changed = true;
    }

    // 3. Auto-turntable + continuous breathing & crimson pulse (skip rebuilding static faces during fling/preset flips)
    if (_autoRotate || widget.pulsingMuscles.isNotEmpty) {
      _animSeconds += dt;
    }
    if (_autoRotate && !_isDragging && !_presetAnimating) {
      _yaw += 0.48 * dt;
      changed = true;
    }

    if (changed && mounted) {
      setState(() {});
    }

    if (!_needsTicker) {
      _ticker?.stop();
      _lastTick = null;
    }
  }

  void _animateToPreset(double targetYaw, {double targetPitch = 0.08}) {
    AppTheme.tap();
    _angularVelocity = 0.0;
    if (_animationsDisabled) {
      setState(() {
        _autoRotate = false;
        _yaw = targetYaw;
        _pitch = targetPitch.clamp(Camera3D.minPitch, Camera3D.maxPitch);
        _presetAnimating = false;
      });
      _syncTicker();
      return;
    }
    setState(() {
      _autoRotate = false;
      _presetStartYaw = _yaw;
      _presetTargetYaw = targetYaw;
      _presetStartPitch = _pitch;
      _presetTargetPitch = targetPitch.clamp(Camera3D.minPitch, Camera3D.maxPitch);
      _presetProgress = 0.0;
      _presetAnimating = true;
    });
    _syncTicker();
  }

  void _handleScaleStart(ScaleStartDetails details) {
    _isDragging = true;
    _didPinch = details.pointerCount >= 2;
    _presetAnimating = false;
    _angularVelocity = 0.0;
    _dragStartDistance = _distance;
    _syncTicker();
  }

  void _handleScaleUpdate(ScaleUpdateDetails details) {
    setState(() {
      if (details.pointerCount >= 2) {
        _didPinch = true;
        if (details.scale != 1.0 && details.scale.isFinite) {
          _distance = (_dragStartDistance / details.scale).clamp(2.6, 6.2);
        }
      } else if (!_didPinch) {
        final dx = details.focalPointDelta.dx;
        final dy = details.focalPointDelta.dy;
        _yaw -= dx * 0.012;
        _pitch = (_pitch + dy * 0.008).clamp(Camera3D.minPitch, Camera3D.maxPitch);
      }
    });
  }

  void _handleScaleEnd(ScaleEndDetails details) {
    final wasPinch = _didPinch;
    _isDragging = false;
    _didPinch = false;
    if (!_animationsDisabled && !wasPinch) {
      final vx = details.velocity.pixelsPerSecond.dx;
      final velRad = (-vx * 0.0055).clamp(-5.5, 5.5);
      if (velRad.abs() > 0.12) {
        _angularVelocity = velRad;
      }
    }
    _syncTicker();
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (!widget.interactive || event is! PointerScrollEvent) return;
    final dy = event.scrollDelta.dy;
    if (dy == 0) return;
    setState(() {
      _distance = (_distance + dy * 0.0025).clamp(2.6, 6.2);
    });
  }

  void _handleTapUp(TapUpDetails details, Color accentColor) {
    if (widget.onMuscleTap == null) return;
    final local = details.localPosition;
    String? hit = Renderer3D.hitTestPolygons(local, _lastHitPolygons);
    if (hit == null && _lastHitPolygons.isEmpty && _lastViewport != Size.zero) {
      final faces = _buildCurrentFaces(accentColor);
      hit = _renderer.hitTestScene(
        point: local,
        faces: faces,
        camera: _currentCamera,
        viewport: _lastViewport,
      );
    }
    if (hit != null) {
      AppTheme.tap();
      widget.onMuscleTap!(hit);
    }
  }

  Camera3D get _currentCamera => Camera3D(
        yaw: _yaw,
        pitch: _pitch,
        distance: _distance,
      );

  static bool _mapsEqual<V>(Map<String, V>? a, Map<String, V> b) {
    if (identical(a, b)) return true;
    if (a == null || a.length != b.length) return false;
    for (final entry in b.entries) {
      if (a[entry.key] != entry.value) return false;
    }
    return true;
  }

  static bool _setsEqual(Set<String>? a, Set<String> b) {
    if (identical(a, b)) return true;
    if (a == null || a.length != b.length) return false;
    for (final item in b) {
      if (!a.contains(item)) return false;
    }
    return true;
  }

  List<MeshFace3D> _buildCurrentFaces(Color accentColor) {
    final cached = _cachedFaces;
    if (cached != null &&
        _cacheAnimSeconds == _animSeconds &&
        _cacheSelectedMuscle == widget.selectedMuscle &&
        _cacheAccentColor == accentColor &&
        _mapsEqual(_cacheMuscleColors, widget.muscleColors) &&
        _mapsEqual(_cacheMuscleIntensity, widget.muscleIntensity) &&
        _setsEqual(_cachePulsingMuscles, widget.pulsingMuscles)) {
      return cached;
    }

    Map<String, double> effectiveIntensity = widget.muscleIntensity;
    if (widget.pulsingMuscles.isNotEmpty && _animSeconds > 0) {
      final pulseWave = 0.5 + 0.5 * math.sin(_animSeconds * 4.2);
      effectiveIntensity = <String, double>{
        for (final e in widget.muscleIntensity.entries)
          AnatomyMuscleGroups.fromBackendCode(e.key): e.value,
      };
      for (final m in widget.pulsingMuscles) {
        final norm = AnatomyMuscleGroups.fromBackendCode(m);
        final base = effectiveIntensity[norm] ?? 0.85;
        effectiveIntensity[norm] = (base * (0.72 + 0.28 * pulseWave)).clamp(0.0, 1.0);
      }
    }
    final built = MuscleMeshBuilder.build(
      muscleColors: widget.muscleColors,
      muscleIntensity: effectiveIntensity,
      selectedMuscle: widget.selectedMuscle,
      breathPhase: _animSeconds * 2.1,
      accentColor: accentColor,
    );

    _cachedFaces = built;
    _cacheMuscleColors = Map<String, Color>.of(widget.muscleColors);
    _cacheMuscleIntensity = Map<String, double>.of(widget.muscleIntensity);
    _cacheSelectedMuscle = widget.selectedMuscle;
    _cachePulsingMuscles = Set<String>.of(widget.pulsingMuscles);
    _cacheAccentColor = accentColor;
    _cacheAnimSeconds = _animSeconds;
    return built;
  }

  bool get _isFrontFacing => math.cos(_yaw) >= 0;

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final accent = widget.accentColor ?? brand.primary;
    final secondary = brand.secondary;
    final faces = _buildCurrentFaces(accent);
    final camera = _currentCamera;
    final pulse = 0.5 + 0.5 * math.sin(_animSeconds * 2.4);

    final selectedNorm = widget.selectedMuscle != null
        ? AnatomyMuscleGroups.normalize(widget.selectedMuscle!)
        : null;
    final selectedColor = selectedNorm != null
        ? (AnatomyMuscleGroups.lookup(widget.muscleColors, selectedNorm) ?? accent)
        : accent;

    final canvasWidget = LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(
          constraints.maxWidth.isFinite ? constraints.maxWidth : 300,
          constraints.maxHeight.isFinite ? constraints.maxHeight : widget.height,
        );
        _lastViewport = size;

        final painter = CustomPaint(
          size: size,
          painter: _AnatomyCanvasPainter(
            renderer: _renderer,
            faces: faces,
            camera: camera,
            xrayMode: _xrayMode,
            accentColor: accent,
            secondaryColor: secondary,
            pulse: pulse,
            onHitPolygonsReady: (polys) => _lastHitPolygons = polys,
          ),
        );

        if (!widget.interactive && widget.onMuscleTap == null) {
          return painter;
        }

        return Listener(
          onPointerSignal: _handlePointerSignal,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onScaleStart: widget.interactive ? _handleScaleStart : null,
            onScaleUpdate: widget.interactive ? _handleScaleUpdate : null,
            onScaleEnd: widget.interactive ? _handleScaleEnd : null,
            onTapUp: widget.onMuscleTap != null
                ? (d) => _handleTapUp(d, accent)
                : null,
            child: painter,
          ),
        );
      },
    );

    return SizedBox(
      height: widget.height,
      width: double.infinity,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(widget.compact ? 14 : 22),
        child: DecoratedBox(
          decoration: widget.compact
              ? const BoxDecoration(color: Colors.transparent)
              : BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(0, -0.15),
                    radius: 1.05,
                    colors: [
                      accent.withValues(alpha: 0.14),
                      AppTheme.surface,
                      AppTheme.background,
                    ],
                    stops: const [0.0, 0.58, 1.0],
                  ),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: _xrayMode
                        ? AppTheme.accent.withValues(alpha: 0.42)
                        : AppTheme.border,
                  ),
                ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // 3D Anatomical Canvas
              canvasWidget,

              // Top HUD Row: Selected muscle pill (left) + 3D interactive badge (right), overflow-safe
              if (!widget.compact && (selectedNorm != null || widget.interactive))
                Positioned(
                  top: 12,
                  left: 12,
                  right: 12,
                  child: IgnorePointer(
                    child: Row(
                      children: [
                        if (selectedNorm != null)
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                color: AppTheme.background.withValues(alpha: 0.78),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: selectedColor.withValues(alpha: 0.55),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 7,
                                    height: 7,
                                    decoration: BoxDecoration(
                                      color: selectedColor,
                                      shape: BoxShape.circle,
                                      boxShadow: [
                                        BoxShadow(
                                          color: selectedColor.withValues(alpha: 0.75),
                                          blurRadius: 6,
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      AnatomyMuscleGroups.label(selectedNorm),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: AppTheme.textPrimary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        const Spacer(),
                        if (widget.interactive) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: AppTheme.background.withValues(alpha: 0.65),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: AppTheme.border),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.threesixty_rounded,
                                  size: 13,
                                  color: accent,
                                ),
                                const SizedBox(width: 4),
                                const Text(
                                  '3D',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.textSecondary,
                                    letterSpacing: 0.8,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),

              // Floating Glass Controls Pill Bar (bottom-center)
              if (widget.showControls && !widget.compact)
                Positioned(
                  left: 8,
                  right: 8,
                  bottom: 10,
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
                        decoration: BoxDecoration(
                          color: AppTheme.background.withValues(alpha: 0.80),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: AppTheme.border.withValues(alpha: 0.9),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _GlassPillButton(
                              label: 'Frente',
                              icon: Icons.accessibility_new_rounded,
                              active: _isFrontFacing && !_autoRotate,
                              activeColor: accent,
                              onTap: () => _animateToPreset(0.0),
                            ),
                            const SizedBox(width: 3),
                            _GlassPillButton(
                              label: 'Espalda',
                              icon: Icons.flip_camera_android_rounded,
                              active: !_isFrontFacing && !_autoRotate,
                              activeColor: accent,
                              onTap: () => _animateToPreset(math.pi),
                            ),
                            const SizedBox(width: 3),
                            _GlassPillButton(
                              label: '360°',
                              icon: Icons.autorenew_rounded,
                              active: _autoRotate,
                              activeColor: AppTheme.accent,
                              onTap: () {
                                AppTheme.tap();
                                setState(() {
                                  _autoRotate = !_autoRotate;
                                  _presetAnimating = false;
                                });
                                _syncTicker();
                              },
                            ),
                            const SizedBox(width: 3),
                            _GlassPillButton(
                              label: 'Rayos X',
                              icon: Icons.grid_4x4_rounded,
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
        ),
      ),
    );
  }
}

class _AnatomyCanvasPainter extends CustomPainter {
  final Renderer3D renderer;
  final List<MeshFace3D> faces;
  final Camera3D camera;
  final bool xrayMode;
  final Color accentColor;
  final Color secondaryColor;
  final double pulse;
  final ValueChanged<List<HitPolygon3D>> onHitPolygonsReady;

  _AnatomyCanvasPainter({
    required this.renderer,
    required this.faces,
    required this.camera,
    required this.xrayMode,
    required this.accentColor,
    required this.secondaryColor,
    required this.pulse,
    required this.onHitPolygonsReady,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    // 1. Rotating 3D perspective holo-pedestal, grounded boot shadows & floor reflection grid.
    renderer.paintHoloPedestal(
      canvas,
      size,
      camera,
      floorY: -1.04,
      accentColor: accentColor,
      secondaryColor: secondaryColor,
      pulse: pulse,
      shadowAnchors: const [
        Vec3(0.132, -1.04, 0.036),
        Vec3(-0.132, -1.04, 0.036),
      ],
    );

    // 2. Project, backface-cull, studio-shade, and Z-sort all 3D anatomical faces.
    final sorted = renderer.prepareFaces(
      faces: faces,
      camera: camera,
      viewport: size,
      xrayMode: xrayMode,
      accentRimColor: xrayMode ? AppTheme.accent : null,
    );

    // 3. Rasterize faces + volumetric neon glow halos + retain screen polygons for hit testing.
    final hits = renderer.paintFaces(
      canvas,
      size,
      sorted,
      xrayMode: xrayMode,
      wireColor: AppTheme.accent,
    );
    onHitPolygonsReady(hits);
  }

  @override
  bool shouldRepaint(covariant _AnatomyCanvasPainter old) =>
      old.camera.yaw != camera.yaw ||
      old.camera.pitch != camera.pitch ||
      old.camera.distance != camera.distance ||
      old.xrayMode != xrayMode ||
      old.accentColor != accentColor ||
      old.secondaryColor != secondaryColor ||
      old.pulse != pulse ||
      old.faces != faces;
}

class _GlassPillButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool active;
  final Color activeColor;
  final VoidCallback onTap;

  const _GlassPillButton({
    required this.label,
    required this.icon,
    required this.active,
    required this.activeColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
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
              Icon(
                icon,
                size: 12,
                color: active ? activeColor : AppTheme.textSecondary,
              ),
              const SizedBox(width: 3),
              Text(
                label,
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
  }
}
