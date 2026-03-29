import 'dart:async';
import 'dart:collection';

/// Enforces per-second and per-minute request rate limits.
///
/// When the limit is reached, subsequent requests are automatically delayed
/// until a slot is available — no requests are dropped.
///
/// ```dart
/// final limiter = RateLimiter(maxPerSecond: 10, maxPerMinute: 100);
/// await limiter.throttle(); // waits if needed
/// ```
class RateLimiter {
  final int? maxPerSecond;
  final int? maxPerMinute;

  final Queue<DateTime> _secondWindow = Queue();
  final Queue<DateTime> _minuteWindow = Queue();

  RateLimiter({this.maxPerSecond, this.maxPerMinute});

  /// Wait until a request slot is available, then proceed.
  Future<void> throttle() async {
    while (true) {
      final now = DateTime.now();
      _evict(now);

      final waitMs = _requiredWaitMs(now);
      if (waitMs <= 0) break;
      await Future<void>.delayed(Duration(milliseconds: waitMs));
    }

    final ts = DateTime.now();
    if (maxPerSecond != null) _secondWindow.add(ts);
    if (maxPerMinute != null) _minuteWindow.add(ts);
  }

  int _requiredWaitMs(DateTime now) {
    if (maxPerSecond != null && _secondWindow.length >= maxPerSecond!) {
      final oldest = _secondWindow.first;
      final windowEnd = oldest.add(const Duration(seconds: 1));
      if (now.isBefore(windowEnd)) {
        return windowEnd.difference(now).inMilliseconds + 1;
      }
    }
    if (maxPerMinute != null && _minuteWindow.length >= maxPerMinute!) {
      final oldest = _minuteWindow.first;
      final windowEnd = oldest.add(const Duration(minutes: 1));
      if (now.isBefore(windowEnd)) {
        return windowEnd.difference(now).inMilliseconds + 1;
      }
    }
    return 0;
  }

  void _evict(DateTime now) {
    final secondCutoff = now.subtract(const Duration(seconds: 1));
    while (_secondWindow.isNotEmpty &&
        _secondWindow.first.isBefore(secondCutoff)) {
      _secondWindow.removeFirst();
    }
    final minuteCutoff = now.subtract(const Duration(minutes: 1));
    while (_minuteWindow.isNotEmpty &&
        _minuteWindow.first.isBefore(minuteCutoff)) {
      _minuteWindow.removeFirst();
    }
  }

  /// Reset all counters (useful in tests).
  void reset() {
    _secondWindow.clear();
    _minuteWindow.clear();
  }
}
