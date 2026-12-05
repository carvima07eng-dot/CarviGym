import 'dart:async';
import 'dart:io';
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'pose_analyzer.dart';
import 'yuv_nv21_converter.dart';

class CameraDiagnostics {
  final double fps;
  final int jointsVisible;
  final String formatLabel;
  final bool personDetected;

  const CameraDiagnostics({
    required this.fps,
    required this.jointsVisible,
    required this.formatLabel,
    required this.personDetected,
  });
}

/// Zero-copy plane view used internally & in deterministic camera tests.
@visibleForTesting
class CameraPlaneBuffer {
  final Uint8List bytes;
  final int bytesPerRow;
  final int? bytesPerPixel;

  const CameraPlaneBuffer({
    required this.bytes,
    required this.bytesPerRow,
    this.bytesPerPixel,
  });
}

/// Zero-copy frame view decoupled from `camera_platform_interface` internals.
@visibleForTesting
class CameraFrameBuffer {
  final int width;
  final int height;
  final dynamic rawFormat;
  final List<CameraPlaneBuffer> planes;

  const CameraFrameBuffer({
    required this.width,
    required this.height,
    required this.rawFormat,
    required this.planes,
  });

  factory CameraFrameBuffer.fromCameraImage(CameraImage image) {
    return CameraFrameBuffer(
      width: image.width,
      height: image.height,
      rawFormat: image.format.raw,
      planes: [
        for (final p in image.planes)
          CameraPlaneBuffer(
            bytes: p.bytes,
            bytesPerRow: p.bytesPerRow,
            bytesPerPixel: p.bytesPerPixel,
          ),
      ],
    );
  }
}

/// Testable abstraction over [CameraController] lifecycle & preview widget.
@visibleForTesting
abstract class CameraPoseSessionAdapter {
  ValueListenable<CameraValue> get valueListenable;
  CameraValue get value;
  Future<void> initialize();
  Future<void> startImageStream(void Function(CameraFrameBuffer frame) onFrame);
  Future<void> stopImageStream();
  Future<void> dispose();
  Widget buildPreview();
}

/// Testable abstraction over ML Kit [PoseDetector].
@visibleForTesting
abstract class PoseDetectorAdapter {
  Future<List<Pose>> processImage(InputImage inputImage);
  Future<void> close();
}

/// Optional deterministic overrides for unit/widget testing camera resilience
/// (permission denial, empty cameras, 12-frame circuit breaker, iOS rotation,
/// and pause/resume lifecycle teardown ordering).
@visibleForTesting
class CameraPoseFeedTestHooks {
  final bool forceMobileCameraSupport;
  final bool? isAndroidOverride;
  final bool? isIOSOverride;
  final int? minInferenceCooldownMs;
  final Future<List<CameraDescription>> Function()? availableCameras;
  final CameraPoseSessionAdapter Function(
    CameraDescription camera,
    ResolutionPreset preset, {
    required bool enableAudio,
    required ImageFormatGroup imageFormatGroup,
  })? createSession;
  final PoseDetectorAdapter Function()? createDetector;

  const CameraPoseFeedTestHooks({
    this.forceMobileCameraSupport = false,
    this.isAndroidOverride,
    this.isIOSOverride,
    this.minInferenceCooldownMs,
    this.availableCameras,
    this.createSession,
    this.createDetector,
  });
}

class _RealCameraSessionAdapter implements CameraPoseSessionAdapter {
  final CameraController _controller;

  _RealCameraSessionAdapter(this._controller);

  @override
  ValueListenable<CameraValue> get valueListenable => _controller;

  @override
  CameraValue get value => _controller.value;

  @override
  Future<void> initialize() => _controller.initialize();

  @override
  Future<void> startImageStream(
    void Function(CameraFrameBuffer frame) onFrame,
  ) {
    return _controller.startImageStream(
      (image) => onFrame(CameraFrameBuffer.fromCameraImage(image)),
    );
  }

  @override
  Future<void> stopImageStream() => _controller.stopImageStream();

  @override
  Future<void> dispose() => _controller.dispose();

  @override
  Widget buildPreview() => CameraPreview(_controller);
}

class _RealPoseDetectorAdapter implements PoseDetectorAdapter {
  final PoseDetector _detector;

  _RealPoseDetectorAdapter(this._detector);

  @override
  Future<List<Pose>> processImage(InputImage inputImage) =>
      _detector.processImage(inputImage);

  @override
  Future<void> close() => _detector.close();
}

/// IO pose feed: runs real on-device ML Kit Pose Detection over CameraController
/// on Android/iOS with serialized camera lifecycle, cached YUV_420_888 -> NV21
/// conversion, padded 1-plane NV21 stripping, accurate sensor+device rotation
/// compensation (with `rotation0deg` on upright iOS BGRA frames), safe
/// endOfFrame unmount barrier before controller disposal, and exact
/// Preview ↔ ImageAnalysis dimensions for 1:1 overlay lock.
/// Gracefully runs simulator backdrop on Desktop.
class CameraPoseFeed extends StatefulWidget {
  final bool useFrontCamera;
  final bool simulatorMode;
  final bool paused;
  final int retryNonce;
  final void Function(PoseFrame frame) onPoseFrame;
  final VoidCallback? onPoseLost;
  final void Function(CameraDiagnostics diagnostics)? onDiagnostics;
  final void Function(bool cameraAvailable, String? statusNote) onStatusChanged;
  final Widget Function(BuildContext context, bool isLiveCamera) overlayBuilder;

  @visibleForTesting
  final CameraPoseFeedTestHooks? testHooks;

  const CameraPoseFeed({
    super.key,
    required this.useFrontCamera,
    required this.simulatorMode,
    this.paused = false,
    this.retryNonce = 0,
    required this.onPoseFrame,
    this.onPoseLost,
    this.onDiagnostics,
    required this.onStatusChanged,
    required this.overlayBuilder,
    @visibleForTesting this.testHooks,
  });

  @visibleForTesting
  static InputImageRotation computeInputImageRotation({
    required CameraDescription camera,
    required DeviceOrientation deviceOrientation,
    required bool isIOS,
    required bool isAndroid,
  }) {
    // On iOS camera_avfoundation already delivers upright BGRA frames.
    if (isIOS) return InputImageRotation.rotation0deg;
    int rotationDeg = camera.sensorOrientation;
    if (isAndroid) {
      final deviceComp = _CameraPoseFeedState._orientations[deviceOrientation] ?? 0;
      if (camera.lensDirection == CameraLensDirection.front) {
        rotationDeg = (camera.sensorOrientation + deviceComp) % 360;
      } else {
        rotationDeg = (camera.sensorOrientation - deviceComp + 360) % 360;
      }
    }
    return InputImageRotationValue.fromRawValue(rotationDeg) ??
        InputImageRotation.rotation0deg;
  }

  @override
  State<CameraPoseFeed> createState() => _CameraPoseFeedState();
}

class _CameraPoseFeedState extends State<CameraPoseFeed>
    with WidgetsBindingObserver {
  static const Map<DeviceOrientation, int> _orientations = {
    DeviceOrientation.portraitUp: 0,
    DeviceOrientation.landscapeLeft: 90,
    DeviceOrientation.portraitDown: 180,
    DeviceOrientation.landscapeRight: 270,
  };

  // Post-inference cooldown (~70 ms -> ~14 FPS) to keep mid-range phones cool & UI 60 FPS
  static const int _defaultMinInferenceCooldownMs = 70;
  static const int _poseLostDebounceMs = 900;
  static const int _diagIntervalMs = 1000;

  CameraPoseSessionAdapter? _controller;
  ValueListenable<CameraValue>? _attachedValueListenable;
  final ValueNotifier<CameraValue?> _cameraValueNotifier = ValueNotifier(null);
  CameraDescription? _camera;
  PoseDetectorAdapter? _detector;

  // Serialized lifecycle state machine
  Future<void> _opChain = Future<void>.value();
  int _sessionEpoch = 0;
  bool _isAppActive = true;
  bool _initializing = false;
  bool _pendingReinit = false;
  bool _cameraReady = false;
  bool _previewPendingUnmount = false;
  bool _disposed = false;
  bool _processing = false;
  Completer<void>? _inFlightInference;

  // Reusable NV21 conversion scratch buffer (zero per-frame allocations)
  Uint8List? _nv21Scratch;

  // Inference throttling, FPS & diagnostics telemetry
  int _lastInferenceDoneMs = 0;
  int _lastPoseSeenMs = 0;
  int _lastDiagEmitMs = 0;
  bool? _lastDiagPersonDetected;
  bool _notifiedPoseLost = false;
  int _frameCountWindow = 0;
  int _fpsWindowStartMs = 0;
  double _currentFps = 0.0;
  int _consecutiveFrameErrors = 0;
  bool _reportedFrameFailure = false;

  bool get _isAndroid =>
      widget.testHooks?.isAndroidOverride ?? (!kIsWeb && Platform.isAndroid);

  bool get _isIOS =>
      widget.testHooks?.isIOSOverride ?? (!kIsWeb && Platform.isIOS);

  bool get _supportsMobileCamera =>
      (widget.testHooks?.forceMobileCameraSupport ?? false) ||
      (!kIsWeb && (_isAndroid || _isIOS));

  int get _minInferenceCooldownMs =>
      widget.testHooks?.minInferenceCooldownMs ?? _defaultMinInferenceCooldownMs;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _enqueueOp(() => _initIfNeeded(_sessionEpoch));
  }

  Future<void> _enqueueOp(Future<void> Function() task) {
    final next = _opChain.then((_) => task()).catchError((_) {});
    _opChain = next;
    return next;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_supportsMobileCamera || _disposed) return;

    // NEVER tear down camera/detector on `inactive` (fixes black flash & aborted
    // mic/camera permission dialogs on Android/iOS!). Only tear down on real
    // backgrounding (`paused`, `hidden`, `detached`).
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      _isAppActive = false;
      _sessionEpoch++;
      if (!widget.simulatorMode) {
        _pendingReinit = true;
      }
      // Mark CameraPreview for unmount synchronously so the very next frame
      // detaches the texture before _teardownCamera disposes the controller.
      if (_cameraReady && mounted && !_disposed) {
        _previewPendingUnmount = true;
        setState(() => _cameraReady = false);
      }
      _enqueueOp(() => _teardownCamera(closeDetector: true));
    } else if (state == AppLifecycleState.resumed) {
      _isAppActive = true;
      // Do NOT abort an in-flight camera initialization when returning from a
      // transient permission popup (`inactive -> resumed` while `_initializing`).
      if (!widget.simulatorMode &&
          (_pendingReinit || (_controller == null && !_initializing))) {
        _pendingReinit = false;
        final epoch = ++_sessionEpoch;
        _enqueueOp(() => _initIfNeeded(epoch));
      }
    }
  }

  @override
  void didUpdateWidget(covariant CameraPoseFeed oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.paused && !widget.paused) {
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      _lastPoseSeenMs = nowMs;
      _fpsWindowStartMs = nowMs;
      _frameCountWindow = 0;
    }
    final modeChanged = oldWidget.simulatorMode != widget.simulatorMode;
    final lensChanged = oldWidget.useFrontCamera != widget.useFrontCamera;
    final retried = oldWidget.retryNonce != widget.retryNonce;
    if (!modeChanged && !lensChanged && !retried) return;

    final epoch = ++_sessionEpoch;

    if (widget.simulatorMode) {
      _pendingReinit = false;
      if (_controller != null || _detector != null) {
        _enqueueOp(() => _teardownCamera(closeDetector: true));
      }
      return;
    }

    if (!_isAppActive) {
      _pendingReinit = true;
      _enqueueOp(() => _teardownCamera(closeDetector: true));
      return;
    }

    // Keep ML Kit PoseDetector alive across quick lens flips for zero-jank switching
    final keepDetector = lensChanged && !modeChanged && !retried;
    _enqueueOp(() async {
      await _teardownCamera(closeDetector: !keepDetector);
      if (_disposed || !mounted || widget.simulatorMode || !_isAppActive) return;
      if (epoch != _sessionEpoch) return;
      await _initIfNeeded(epoch);
    });
  }

  bool _isStale(int epoch) =>
      _disposed ||
      !mounted ||
      widget.simulatorMode ||
      !_isAppActive ||
      epoch != _sessionEpoch;

  Future<void> _initIfNeeded(int epoch) async {
    if (_disposed || !mounted) return;
    if (widget.simulatorMode || !_supportsMobileCamera) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _disposed) return;
        widget.onStatusChanged(
          false,
          _supportsMobileCamera
              ? 'Modo Simulador IA activo'
              : 'Simulador biomecánico en vivo · En Android/iOS usa tu cámara real',
        );
      });
      return;
    }

    if (!_isAppActive || epoch != _sessionEpoch) {
      _pendingReinit = true;
      return;
    }

    _initializing = true;
    CameraPoseSessionAdapter? controller;
    try {
      final cameras = await (widget.testHooks?.availableCameras?.call() ??
          availableCameras());
      if (_isStale(epoch)) return;

      if (cameras.isEmpty) {
        await _teardownCamera(closeDetector: true);
        _notifyFallback('Sin cámara detectada · Usando Simulador IA');
        return;
      }

      final preferredLens = widget.useFrontCamera
          ? CameraLensDirection.front
          : CameraLensDirection.back;
      final selected = cameras.firstWhere(
        (c) => c.lensDirection == preferredLens,
        orElse: () => cameras.first,
      );

      final imgGroup = _isAndroid
          ? ImageFormatGroup.yuv420
          : ImageFormatGroup.bgra8888;
      controller = widget.testHooks?.createSession?.call(
            selected,
            ResolutionPreset.medium,
            enableAudio: false,
            imageFormatGroup: imgGroup,
          ) ??
          _RealCameraSessionAdapter(
            CameraController(
              selected,
              ResolutionPreset.medium,
              enableAudio: false,
              imageFormatGroup: imgGroup,
            ),
          );

      await controller.initialize();
      if (_isStale(epoch)) {
        await _disposeControllerSafely(controller);
        return;
      }

      // Reuse existing detector across lens flips when safe
      _detector ??= widget.testHooks?.createDetector?.call() ??
          _RealPoseDetectorAdapter(
            PoseDetector(
              options: PoseDetectorOptions(
                mode: PoseDetectionMode.stream,
                model: PoseDetectionModel.base,
              ),
            ),
          );

      _camera = selected;
      _controller = controller;
      _attachCameraValueListener(controller);
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      _lastPoseSeenMs = nowMs;
      _fpsWindowStartMs = nowMs;
      _lastDiagEmitMs = 0;
      _lastDiagPersonDetected = null;
      _frameCountWindow = 0;
      _notifiedPoseLost = false;
      _consecutiveFrameErrors = 0;
      _reportedFrameFailure = false;

      // Start image stream BEFORE announcing camera ready so stream errors tear down cleanly
      await controller.startImageStream(_handleCameraFrame);
      if (_isStale(epoch)) {
        await _teardownCamera(closeDetector: true);
        return;
      }

      if (mounted && !_disposed) {
        setState(() => _cameraReady = true);
      }
      widget.onStatusChanged(true, 'Cámara IA en vivo activa');
    } on CameraException catch (e) {
      if (controller != null && !identical(controller, _controller)) {
        await _disposeControllerSafely(controller);
      }
      await _teardownCamera(closeDetector: true);
      _notifyFallback(_describeCameraException(e));
    } catch (e) {
      if (controller != null && !identical(controller, _controller)) {
        await _disposeControllerSafely(controller);
      }
      await _teardownCamera(closeDetector: true);
      final detail = e.runtimeType.toString();
      _notifyFallback(
        'Error al iniciar la cámara ($detail) · Usando Simulador IA',
      );
    } finally {
      _initializing = false;
    }
  }

  void _syncCameraValue() {
    final src = _attachedValueListenable;
    if (src != null && !_disposed) {
      _cameraValueNotifier.value = src.value;
    }
  }

  void _attachCameraValueListener(CameraPoseSessionAdapter controller) {
    _detachCameraValueListener();
    final listenable = controller.valueListenable;
    _attachedValueListenable = listenable;
    if (!_disposed) {
      _cameraValueNotifier.value = listenable.value;
    }
    listenable.addListener(_syncCameraValue);
  }

  void _detachCameraValueListener() {
    final listenable = _attachedValueListenable;
    _attachedValueListenable = null;
    if (listenable != null) {
      try {
        listenable.removeListener(_syncCameraValue);
      } catch (_) {}
    }
  }

  String _describeCameraException(CameraException e) {
    final code = e.code.toLowerCase();
    if (code.contains('accessdenied') || code.contains('permission')) {
      return 'Permiso de cámara denegado · Actívalo en Ajustes o usa Simulador IA';
    }
    if (code.contains('restricted')) {
      return 'Cámara restringida por el sistema · Usando Simulador IA';
    }
    if (code.contains('inuse') || code.contains('busy')) {
      return 'Cámara ocupada por otra app · Cierra la otra app y reintenta';
    }
    final desc = (e.description ?? '').trim();
    if (desc.isNotEmpty && desc.length <= 70) {
      return 'Cámara no disponible (${e.code}: $desc) · Simulador IA';
    }
    return 'Cámara no disponible (${e.code}) · Revisa permisos o usa Simulador IA';
  }

  void _notifyFallback(String note) {
    if (!mounted || _disposed) return;
    setState(() => _cameraReady = false);
    widget.onStatusChanged(false, note);
  }

  void _maybeEmitDiagnostics({
    required int nowMs,
    required int jointsVisible,
    required String formatLabel,
    required bool personDetected,
  }) {
    final cb = widget.onDiagnostics;
    if (cb == null) return;
    final stateChanged = _lastDiagPersonDetected != personDetected;
    if (!stateChanged && (nowMs - _lastDiagEmitMs) < _diagIntervalMs) return;
    _lastDiagEmitMs = nowMs;
    _lastDiagPersonDetected = personDetected;
    cb(CameraDiagnostics(
      fps: _currentFps,
      jointsVisible: jointsVisible,
      formatLabel: formatLabel,
      personDetected: personDetected,
    ));
  }

  Future<void> _handleCameraFrame(CameraFrameBuffer image) async {
    if (_processing ||
        _disposed ||
        widget.paused ||
        widget.simulatorMode ||
        !_isAppActive ||
        _detector == null ||
        _camera == null ||
        _controller == null) {
      return;
    }

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final cooldown = _minInferenceCooldownMs;
    if (cooldown > 0 && nowMs - _lastInferenceDoneMs < cooldown) return;
    _processing = true;
    final frameEpoch = _sessionEpoch;
    final inferenceDone = Completer<void>();
    _inFlightInference = inferenceDone;

    try {
      final ctrl = _controller;
      final cam = _camera;
      final det = _detector;
      if (ctrl == null || cam == null || det == null) return;

      final prepared = _toInputImage(image, cam, ctrl);
      if (prepared == null) return;

      final poses = await det.processImage(prepared.inputImage);
      if (_disposed ||
          !mounted ||
          widget.paused ||
          widget.simulatorMode ||
          !_isAppActive ||
          frameEpoch != _sessionEpoch) {
        return;
      }
      _consecutiveFrameErrors = 0;

      final doneMs = DateTime.now().millisecondsSinceEpoch;

      // Update FPS meter
      _frameCountWindow++;
      final fpsElapsed = doneMs - _fpsWindowStartMs;
      if (fpsElapsed >= 1000) {
        _currentFps = (_frameCountWindow * 1000.0) / fpsElapsed;
        _frameCountWindow = 0;
        _fpsWindowStartMs = doneMs;
      }

      if (poses.isEmpty) {
        if (!_notifiedPoseLost &&
            (doneMs - _lastPoseSeenMs) > _poseLostDebounceMs) {
          _notifiedPoseLost = true;
          widget.onPoseLost?.call();
        }
        _maybeEmitDiagnostics(
          nowMs: doneMs,
          jointsVisible: 0,
          formatLabel: prepared.formatLabel,
          personDetected: false,
        );
        return;
      }

      final pose = poses.first;
      // On Android ML Kit rotates raw landscape buffers using InputImageMetadata.rotation;
      // on iOS camera_avfoundation already delivers upright BGRA frames (rotation0deg).
      final isRotated = _isAndroid &&
          (prepared.rotationDegrees == 90 || prepared.rotationDegrees == 270);
      final imgW = (isRotated ? image.height : image.width).toDouble();
      final imgH = (isRotated ? image.width : image.height).toDouble();
      if (imgW <= 0 || imgH <= 0) return;

      // Exact oriented CameraPreview dimensions matching CameraPreview._getApplicableOrientation()
      final previewSize = ctrl.value.previewSize;
      final devOri = _applicableOrientation(ctrl.value);
      final isLandscape = devOri == DeviceOrientation.landscapeLeft ||
          devOri == DeviceOrientation.landscapeRight;
      final previewW = previewSize == null
          ? imgW
          : (isLandscape ? previewSize.width : previewSize.height);
      final previewH = previewSize == null
          ? imgH
          : (isLandscape ? previewSize.height : previewSize.width);

      // Android/iOS CameraPreview visually mirrors the front camera; mirror X so skeleton overlays body 1:1.
      final mirrorX = cam.lensDirection == CameraLensDirection.front;
      final joints = <JointId, PosePoint>{};

      void mapLandmark(
        PoseLandmarkType type,
        JointId id, {
        double minConfidence = 0.60,
      }) {
        final lm = pose.landmarks[type];
        if (lm == null || lm.likelihood < minConfidence) return;
        final rawNx = lm.x / imgW;
        final rawNy = lm.y / imgH;
        if (!rawNx.isFinite ||
            !rawNy.isFinite ||
            rawNx < -0.04 ||
            rawNx > 1.04 ||
            rawNy < -0.04 ||
            rawNy > 1.04) {
          return;
        }
        final nx = rawNx.clamp(0.0, 1.0);
        final ny = rawNy.clamp(0.0, 1.0);
        joints[id] = PosePoint(
          mirrorX ? (1.0 - nx) : nx,
          ny,
          likelihood: lm.likelihood,
        );
      }

      mapLandmark(PoseLandmarkType.nose, JointId.nose, minConfidence: 0.55);
      mapLandmark(PoseLandmarkType.leftShoulder, JointId.leftShoulder);
      mapLandmark(PoseLandmarkType.rightShoulder, JointId.rightShoulder);
      mapLandmark(PoseLandmarkType.leftElbow, JointId.leftElbow);
      mapLandmark(PoseLandmarkType.rightElbow, JointId.rightElbow);
      mapLandmark(PoseLandmarkType.leftWrist, JointId.leftWrist,
          minConfidence: 0.50);
      mapLandmark(PoseLandmarkType.rightWrist, JointId.rightWrist,
          minConfidence: 0.50);
      mapLandmark(PoseLandmarkType.leftHip, JointId.leftHip);
      mapLandmark(PoseLandmarkType.rightHip, JointId.rightHip);
      mapLandmark(PoseLandmarkType.leftKnee, JointId.leftKnee);
      mapLandmark(PoseLandmarkType.rightKnee, JointId.rightKnee);
      mapLandmark(PoseLandmarkType.leftAnkle, JointId.leftAnkle,
          minConfidence: 0.50);
      mapLandmark(PoseLandmarkType.rightAnkle, JointId.rightAnkle,
          minConfidence: 0.50);

      if (joints.length >= 4) {
        _lastPoseSeenMs = doneMs;
        _notifiedPoseLost = false;
        if (_reportedFrameFailure) {
          _reportedFrameFailure = false;
          widget.onStatusChanged(true, 'Cámara IA en vivo activa');
        }
        widget.onPoseFrame(PoseFrame(
          joints: joints,
          timestampMs: doneMs,
          imageWidth: imgW,
          imageHeight: imgH,
          previewWidth: previewW,
          previewHeight: previewH,
        ));
        _maybeEmitDiagnostics(
          nowMs: doneMs,
          jointsVisible: joints.length,
          formatLabel: prepared.formatLabel,
          personDetected: true,
        );
      } else {
        if (!_notifiedPoseLost &&
            (doneMs - _lastPoseSeenMs) > _poseLostDebounceMs) {
          _notifiedPoseLost = true;
          widget.onPoseLost?.call();
        }
        _maybeEmitDiagnostics(
          nowMs: doneMs,
          jointsVisible: joints.length,
          formatLabel: prepared.formatLabel,
          personDetected: false,
        );
      }
    } catch (_) {
      _consecutiveFrameErrors++;
      if (_consecutiveFrameErrors >= 12 &&
          !_reportedFrameFailure &&
          mounted &&
          !_disposed) {
        _reportedFrameFailure = true;
        widget.onStatusChanged(
          true,
          'Reajusta la iluminación o gira el móvil si el esqueleto tarda en aparecer',
        );
      }
    } finally {
      _lastInferenceDoneMs = DateTime.now().millisecondsSinceEpoch;
      _processing = false;
      if (!inferenceDone.isCompleted) {
        inferenceDone.complete();
      }
      if (identical(_inFlightInference, inferenceDone)) {
        _inFlightInference = null;
      }
    }
  }

  static DeviceOrientation _applicableOrientation(CameraValue value) {
    return value.previewPauseOrientation ??
        value.lockedCaptureOrientation ??
        value.deviceOrientation;
  }

  _PreparedInputImage? _toInputImage(
    CameraFrameBuffer image,
    CameraDescription camera,
    CameraPoseSessionAdapter controller,
  ) {
    if (image.planes.isEmpty) return null;

    // 1. On iOS camera_avfoundation delivers upright BGRA frames -> ALWAYS rotation0deg!
    if (_isIOS) {
      if (image.planes.length != 1) return null;
      return _PreparedInputImage(
        inputImage: InputImage.fromBytes(
          bytes: image.planes.first.bytes,
          metadata: InputImageMetadata(
            size: Size(image.width.toDouble(), image.height.toDouble()),
            rotation: InputImageRotation.rotation0deg,
            format: InputImageFormat.bgra8888,
            bytesPerRow: image.planes.first.bytesPerRow,
          ),
        ),
        rotationDegrees: 0,
        formatLabel: 'BGRA',
      );
    }

    if (!_isAndroid) return null;

    // 2. Compute true Android rotation combining sensorOrientation & applicable orientation
    final rotation = CameraPoseFeed.computeInputImageRotation(
      camera: camera,
      deviceOrientation: _applicableOrientation(controller.value),
      isIOS: false,
      isAndroid: true,
    );
    final rotationDeg = rotation.rawValue;

    // Android 1-plane NV21 (raw 17): strip row padding if bytesPerRow > width
    if (image.planes.length == 1 && image.rawFormat == 17) {
      final plane = image.planes.first;
      final packed = plane.bytesPerRow > image.width
          ? (_nv21Scratch = stripNv21RowPadding(
              width: image.width,
              height: image.height,
              bytes: plane.bytes,
              bytesPerRow: plane.bytesPerRow,
              scratchBuffer: _nv21Scratch,
            ))
          : plane.bytes;
      return _PreparedInputImage(
        inputImage: InputImage.fromBytes(
          bytes: packed,
          metadata: InputImageMetadata(
            size: Size(image.width.toDouble(), image.height.toDouble()),
            rotation: rotation,
            format: InputImageFormat.nv21,
            bytesPerRow: image.width,
          ),
        ),
        rotationDegrees: rotationDeg,
        formatLabel: 'NV21',
      );
    }

    // Android 3-plane YUV_420_888 (raw 35): convert into cached scratch NV21 buffer
    if (image.planes.length >= 3) {
      final nv21 = _convertYuv420ToNv21Cached(image);
      return _PreparedInputImage(
        inputImage: InputImage.fromBytes(
          bytes: nv21,
          metadata: InputImageMetadata(
            size: Size(image.width.toDouble(), image.height.toDouble()),
            rotation: rotation,
            format: InputImageFormat.nv21,
            bytesPerRow: image.width,
          ),
        ),
        rotationDegrees: rotationDeg,
        formatLabel: 'YUV->NV21',
      );
    }

    return null;
  }

  Uint8List _convertYuv420ToNv21Cached(CameraFrameBuffer image) {
    final yPlane = image.planes[0];
    final uPlane = image.planes[1];
    final vPlane = image.planes[2];
    final nv21 = packYuv420PlanesToNv21(
      width: image.width,
      height: image.height,
      yBytes: yPlane.bytes,
      yRowStride: yPlane.bytesPerRow,
      yPixelStride: yPlane.bytesPerPixel ?? 1,
      uBytes: uPlane.bytes,
      uRowStride: uPlane.bytesPerRow,
      uPixelStride: uPlane.bytesPerPixel ?? 1,
      vBytes: vPlane.bytes,
      vRowStride: vPlane.bytesPerRow,
      vPixelStride: vPlane.bytesPerPixel ?? 1,
      scratchBuffer: _nv21Scratch,
    );
    _nv21Scratch = nv21;
    return nv21;
  }

  Future<void> _disposeControllerSafely(CameraPoseSessionAdapter ctrl) async {
    try {
      if (ctrl.value.isStreamingImages) {
        await ctrl.stopImageStream();
      }
    } catch (_) {}
    try {
      await ctrl.dispose();
    } catch (_) {}
  }

  Future<void> _teardownCamera({required bool closeDetector}) async {
    final ctrl = _controller;
    _controller = null;
    _camera = null;
    _detachCameraValueListener();

    // Unmount CameraPreview AND wait for the frame barrier BEFORE disposing
    // controller when Flutter frames are active (lens flip, mode switch, retry),
    // preventing `CameraController was used after being disposed`. When the app
    // is already paused (`framesEnabled == false`), release hardware immediately.
    final needsFrameWait = _cameraReady || _previewPendingUnmount;
    _previewPendingUnmount = false;
    if (needsFrameWait) {
      if (mounted && !_disposed) {
        if (_cameraReady) {
          setState(() => _cameraReady = false);
        }
        if (WidgetsBinding.instance.framesEnabled) {
          try {
            WidgetsBinding.instance.scheduleFrame();
            await WidgetsBinding.instance.endOfFrame
                .timeout(const Duration(milliseconds: 120));
          } catch (_) {}
        }
      } else {
        _cameraReady = false;
      }
    }

    if (ctrl != null) {
      await _disposeControllerSafely(ctrl);
    }

    if (closeDetector) {
      final pending = _inFlightInference;
      if (pending != null && !pending.isCompleted) {
        try {
          await pending.future.timeout(const Duration(milliseconds: 500));
        } catch (_) {}
      }
      final det = _detector;
      _detector = null;
      if (det != null) {
        try {
          await det.close();
        } catch (_) {}
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _isAppActive = false;
    _sessionEpoch++;
    _detachCameraValueListener();
    WidgetsBinding.instance.removeObserver(this);
    _cameraValueNotifier.dispose();
    _enqueueOp(() => _teardownCamera(closeDetector: true));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final liveCamera =
        _cameraReady && controller != null && !widget.simulatorMode;

    return Stack(
      fit: StackFit.expand,
      children: [
        if (liveCamera)
          RepaintBoundary(
            child: ValueListenableBuilder<CameraValue?>(
              valueListenable: _cameraValueNotifier,
              builder: (context, value, _) {
                final effectiveVal = value ?? controller.value;
                final previewSize = effectiveVal.previewSize;
                final ori = _applicableOrientation(effectiveVal);
                final isLandscape = ori == DeviceOrientation.landscapeLeft ||
                    ori == DeviceOrientation.landscapeRight;
                final displayW = previewSize == null
                    ? 720.0
                    : (isLandscape ? previewSize.width : previewSize.height);
                final displayH = previewSize == null
                    ? 1280.0
                    : (isLandscape ? previewSize.height : previewSize.width);
                return ClipRect(
                  child: FittedBox(
                    fit: BoxFit.cover,
                    child: SizedBox(
                      width: displayW,
                      height: displayH,
                      child: controller.buildPreview(),
                    ),
                  ),
                );
              },
            ),
          )
        else
          const _CyberStudioBackdrop(),
        widget.overlayBuilder(context, liveCamera),
      ],
    );
  }
}

class _PreparedInputImage {
  final InputImage inputImage;
  final int rotationDegrees;
  final String formatLabel;

  const _PreparedInputImage({
    required this.inputImage,
    required this.rotationDegrees,
    required this.formatLabel,
  });
}

class _CyberStudioBackdrop extends StatelessWidget {
  const _CyberStudioBackdrop();

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(
        painter: _GridPainter(),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _GridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final bg = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF0A0D1A), Color(0xFF10152A), Color(0xFF070912)],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, bg);

    final grid = Paint()
      ..color = const Color(0xFF00D9FF).withValues(alpha: 0.08)
      ..strokeWidth = 1;
    const step = 36.0;
    for (double x = 0; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    for (double y = 0; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
