import 'package:flutter/material.dart';
import 'pose_analyzer.dart';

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

/// Web / fallback pose feed: renders the dark biomechanical studio grid so the
/// interactive simulator runs smoothly on Web without native camera/ML Kit plugins.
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

class _CameraPoseFeedState extends State<CameraPoseFeed> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.onStatusChanged(
        false,
        'Simulador biomecánico en vivo · En Android/iOS se activa la cámara IA',
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const _CyberStudioBackdrop(),
        widget.overlayBuilder(context, false),
      ],
    );
  }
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
