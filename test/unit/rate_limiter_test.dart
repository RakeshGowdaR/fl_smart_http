import 'package:flutter_test/flutter_test.dart';
import 'package:fl_smart_http/fl_smart_http.dart';

void main() {
  group('RateLimiter', () {
    test('allows requests under per-second limit', () async {
      final limiter = RateLimiter(maxPerSecond: 5);
      // 3 throttles should complete immediately
      final sw = Stopwatch()..start();
      await limiter.throttle();
      await limiter.throttle();
      await limiter.throttle();
      sw.stop();
      expect(sw.elapsedMilliseconds, lessThan(200));
    });

    test('delays request when per-second limit reached', () async {
      final limiter = RateLimiter(maxPerSecond: 2);
      await limiter.throttle();
      await limiter.throttle();
      // 3rd should be delayed
      final sw = Stopwatch()..start();
      await limiter.throttle();
      sw.stop();
      expect(sw.elapsedMilliseconds, greaterThan(50));
    });

    test('allows requests under per-minute limit', () async {
      final limiter = RateLimiter(maxPerMinute: 100);
      for (var i = 0; i < 5; i++) {
        await limiter.throttle();
      }
      // Should complete without delay
    });

    test('reset clears counters', () async {
      final limiter = RateLimiter(maxPerSecond: 2);
      await limiter.throttle();
      await limiter.throttle();
      limiter.reset();
      // After reset, should allow 2 more without delay
      final sw = Stopwatch()..start();
      await limiter.throttle();
      await limiter.throttle();
      sw.stop();
      expect(sw.elapsedMilliseconds, lessThan(200));
    });

    test('no limits means no delay', () async {
      final limiter = RateLimiter();
      final sw = Stopwatch()..start();
      for (var i = 0; i < 10; i++) {
        await limiter.throttle();
      }
      sw.stop();
      expect(sw.elapsedMilliseconds, lessThan(500));
    });
  });
}
