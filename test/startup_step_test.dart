import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:studio3/utils/startup_step.dart';

// 1 Dec 2026: Play rejected a build for "doesn't open or load". Launch holds the splash until
// every step in main() is done, so no step may stop launch by throwing or hanging.
void main() {
  test('a step that throws is skipped and launch goes on', () async {
    final ran = <String>[];
    await runStartupStep('broken', () async => throw StateError('no box'));
    await runStartupStep('next', () async => ran.add('next'));
    expect(ran, ['next']);
  });

  test('a step that never finishes is given up on after its time limit', () async {
    final never = Completer<void>();
    final watch = Stopwatch()..start();
    await runStartupStep('hangs', () => never.future, timeout: const Duration(milliseconds: 50));
    expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
  });

  test('a step that finishes in time runs to the end', () async {
    var done = false;
    await runStartupStep('quick', () async => done = true, timeout: const Duration(seconds: 1));
    expect(done, isTrue);
  });
}
