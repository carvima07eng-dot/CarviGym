import 'dart:async';

/// Polls [done] in real time until it returns true or [timeout] elapses.
///
/// Use inside [WidgetTester.runAsync] whenever a widget awaits real engine
/// work (e.g. `RepaintBoundary.toImage`) before calling an injected callback;
/// fixed delays are flaky on slow CI runners.
Future<void> waitUntil(
  bool Function() done, {
  Duration timeout = const Duration(seconds: 10),
  Duration interval = const Duration(milliseconds: 20),
}) async {
  final stopwatch = Stopwatch()..start();
  while (!done() && stopwatch.elapsed < timeout) {
    await Future<void>.delayed(interval);
  }
}
