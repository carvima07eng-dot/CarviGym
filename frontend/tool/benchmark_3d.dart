// flutter run -d windows --profile -t tool/benchmark_3d.dart
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show FramePhase, FrameTiming;

import 'package:carvigym/features/anatomy3d/exercise_demo_3d.dart';
import 'package:carvigym/features/anatomy3d/exercise_rig_3d.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

Future<void> main() async {
  final binding = WidgetsFlutterBinding.ensureInitialized();
  final frames = <FrameTiming>[];
  final finished = Completer<void>();
  const warmup = Duration(seconds: 3);
  const sample = Duration(seconds: 15);
  int? start;

  void record(List<FrameTiming> batch) {
    for (final frame in batch) {
      final time = frame.timestampInMicroseconds(FramePhase.vsyncStart);
      start ??= time + warmup.inMicroseconds;
      if (time < start!) continue;
      if (time >= start! + sample.inMicroseconds) {
        if (!finished.isCompleted) finished.complete();
        return;
      }
      frames.add(frame);
    }
  }

  SchedulerBinding.instance.addTimingsCallback(record);
  runApp(MaterialApp(
    home: Scaffold(
      backgroundColor: const Color(0xff101322),
      body: Center(
        child: SizedBox(
          width: 360,
          child: ExerciseDemo3D.fromType(ExerciseAnimationType.benchPress,
              showControls: false, interactive: false),
        ),
      ),
    ),
  ));
  await finished.future.timeout(const Duration(seconds: 60));
  SchedulerBinding.instance.removeTimingsCallback(record);
  if (frames.length < 2) throw StateError('Muestra de fotogramas insuficiente');
  double p95(Duration Function(FrameTiming) read) {
    final times = frames.map((f) => read(f).inMicroseconds).toList()..sort();
    return times[(times.length * .95).ceil() - 1] / 1000;
  }

  final result = jsonEncode({
    'platform': Platform.operatingSystem,
    'mode': kProfileMode ? 'profile' : (kReleaseMode ? 'release' : 'debug'),
    'scene': 'benchPress',
    'devicePixelRatio': binding.platformDispatcher.views.first.devicePixelRatio,
    'seconds': sample.inSeconds,
    'frames': frames.length,
    'fps': frames.length / sample.inSeconds,
    'p95BuildMs': p95((f) => f.buildDuration),
    'p95RasterMs': p95((f) => f.rasterDuration),
    'p95TotalMs': p95((f) => f.totalSpan),
  });
  debugPrintSynchronously(result);
  if (Platform.isWindows) {
    final file = File('${Directory.systemTemp.path}/carvigym-benchmark.json');
    await file.writeAsString(result, flush: true);
  }
  exit(0);
}
