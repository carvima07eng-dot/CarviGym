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

/// IO pose feed: runs real on-device ML Kit Pose Detection over CameraController
/// on Android/iOS with serialized camera lifecycle, cached YUV_420_888 -> NV21
/// conversion, padded 1-plane NV21 stripping, accurate sensor+device rotation
/// compensation, and exact Preview ↔ ImageAnalysis dimensions for 1:1 overlay lock.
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
  });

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
  static const int _minInferenceCooldownMs = 70;
  static const int _poseLostDebounceMs = 900;
  static const int _diagIntervalMs = 1000;

  CameraController? _controller;
  CameraDescription? _camera;
  PoseDetector? _detector;

  // Serialized lifecycle state machine
  Future<void> _opChain = Future<void>.value();
  int _sessionEpoch = 0;
  bool _isAppActive = true;
  bool _pendingReinit = false;
  bool _cameraReady = false;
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

  bool get _supportsMobileCamera =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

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

    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      _isAppActive = false;
      _sessionEpoch++;
      if (!widget.simulatorMode) {
        _pendingReinit = true;
      }
      _enqueueOp(() => _teardownCamera(closeDetector: true));
    } else if (state == AppLifecycleState.resumed) {
      _isAppActive = true;
      if (!widget.simulatorMode && (_pendingReinit || _controller == null)) {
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

    CameraController? controller;
    try {
      final cameras = await availableCameras();
      if (_isStale(epoch)) return;

      if (cameras.isEmpty) {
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

      // Android CameraX streams yuv420 reliably across hardware; we convert
      // cleanly to packed NV21 for ML Kit. iOS natively streams bgra8888.
      controller = CameraController(
        selected,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: Platform.isAndroid
            ? ImageFormatGroup.yuv420
            : ImageFormatGroup.bgra8888,
      );

      await controller.initialize();
      if (_isStale(epoch)) {
        await _disposeControllerSafely(controller);
        return;
      }

      // Reuse existing detector across lens flips when safe
      _detector ??= PoseDetector(
        options: PoseDetectorOptions(
          mode: PoseDetectionMode.stream,
          model: PoseDetectionModel.base,
        ),
      );

      _camera = selected;
      _controller = controller;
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
      await controller.startImageStream(_handleCameraImage);
      if (_isStale(epoch)) {
        await _teardownCamera(closeDetector: false);
        return;
      }

      if (mounted && !_disposed) {
        setState(() => _cameraReady = true);
      }
      widget.onStatusChanged(true, 'Cámara IA en vivo activa');
    } on CameraException catch (e) {
      if (controller != null && _controller == null) {
        await _disposeControllerSafely(controller);
      } else {
        await _teardownCamera(closeDetector: false);
      }
      _notifyFallback(_describeCameraException(e));
    } catch (e) {
      if (controller != null && _controller == null) {
        await _disposeControllerSafely(controller);
      } else {
        await _teardownCamera(closeDetector: false);
      }
      final detail = e.runtimeType.toString();
      _notifyFallback(
        'Error al iniciar la cámara ($detail) · Usando Simulador IA',
      );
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

  Future<void> _handleCameraImage(CameraImage image) async {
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
    // Post-inference cooldown (~70 ms -> ~14 FPS)
    if (nowMs - _lastInferenceDoneMs < _minInferenceCooldownMs) return;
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
      // on iOS camera_avfoundation already delivers upright BGRA frames and MLKVisionImage
      // ignores metadata rotation.
      final isRotated = Platform.isAndroid &&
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
        // Reject NaN/non-finite and out-of-frame landmarks outside [-0.04, 1.04]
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
    CameraImage image,
    CameraDescription camera,
    CameraController controller,
  ) {
    if (image.planes.isEmpty) return null;

    // 1. Compute true rotation combining sensorOrientation & current device orientation
    int rotationDeg = camera.sensorOrientation;
    if (Platform.isAndroid) {
      final deviceComp = _orientations[controller.value.deviceOrientation] ?? 0;
      if (camera.lensDirection == CameraLensDirection.front) {
        rotationDeg = (camera.sensorOrientation + deviceComp) % 360;
      } else {
        rotationDeg = (camera.sensorOrientation - deviceComp + 360) % 360;
      }
    }
    final rotation = InputImageRotationValue.fromRawValue(rotationDeg) ??
        InputImageRotation.rotation0deg;

    // 2. Build ML Kit-accepted byte layout with strict platform guards
    if (Platform.isIOS) {
      if (image.planes.length != 1) return null;
      return _PreparedInputImage(
        inputImage: InputImage.fromBytes(
          bytes: image.planes.first.bytes,
          metadata: InputImageMetadata(
            size: Size(image.width.toDouble(), image.height.toDouble()),
            rotation: rotation,
            format: InputImageFormat.bgra8888,
            bytesPerRow: image.planes.first.bytesPerRow,
          ),
        ),
        rotationDegrees: rotationDeg,
        formatLabel: 'BGRA',
      );
    }

    if (!Platform.isAndroid) return null;

    // Android 1-plane NV21 (raw 17): strip row padding if bytesPerRow > width
    if (image.planes.length == 1 && image.format.raw == 17) {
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

  Uint8List _convertYuv420ToNv21Cached(CameraImage image) {
    final Plane yPlane = image.planes[0];
    final Plane uPlane = image.planes[1];
    final Plane vPlane = image.planes[2];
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

  Future<void> _disposeControllerSafely(CameraController ctrl) async {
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

    // Unmount CameraPreview BEFORE disposing controller so Flutter never paints a disposed texture
    if (_cameraReady) {
      if (mounted && !_disposed) {
        setState(() => _cameraReady = false);
      } else {
        _cameraReady = false;
      }
    }

    if (ctrl != null) {
      await _disposeControllerSafely(ctrl);
    }

    if (closeDetector) {
      // Wait briefly for any in-flight native ML Kit inference to unwind before closing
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
    WidgetsBinding.instance.removeObserver(this);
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
            child: ValueListenableBuilder<CameraValue>(
              valueListenable: controller,
              builder: (context, value, _) {
                final previewSize = value.previewSize;
                final ori = _applicableOrientation(value);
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
                      child: CameraPreview(controller),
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
