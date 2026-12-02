import 'dart:async';

import 'package:flutter/foundation.dart';

/// Runs one launch step from `main()`. A throw (or, with [timeout], a hang) is logged and
/// launch goes on: the native splash is held until every step is done, so a step that
/// failed unguarded would leave the app on the splash for good (Google Play rejected a
/// build for "doesn't open or load", 1 Dec 2026).
Future<void> runStartupStep(
  String name,
  Future<void> Function() run, {
  Duration? timeout,
}) async {
  try {
    final step = run();
    await (timeout == null ? step : step.timeout(timeout));
  } catch (e) {
    debugPrint('Startup step "$name" failed: $e');
  }
}
