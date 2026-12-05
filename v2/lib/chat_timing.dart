import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

/// Opt-in timing of Flutter frame completion. No identifiers or chat content.
class ChatTiming {
  static const enabled = bool.fromEnvironment('NEXCHAT_QA_TIMINGS');
  static Stopwatch? start() => enabled ? (Stopwatch()..start()) : null;

  static void painted(String stage, Stopwatch? clock) {
    if (clock == null) return;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      debugPrint('NEXCHAT_TIMING $stage ${clock.elapsedMicroseconds} us');
    });
  }
}
