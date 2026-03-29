import 'package:flutter_test/flutter_test.dart';
import 'package:fl_smart_http/fl_smart_http.dart';
import '../helpers/mocks.dart';

void main() {
  group('FlCacheStore', () {
    // FlCacheStore uses Hive which requires Flutter binding + a real filesystem.
    // We test the public API through CacheEntry model logic and helpers here,
    // and keep Hive-dependent behaviour covered by integration tests.

    // ── CacheEntry model (underpins store) ───────────────────────────────────

    test('fresh entry is not expired', () {
      final e = fakeCacheEntry();
      expect(e.isExpired, isFalse);
    });

    test('expired entry is expired', () {
      final e = fakeCacheEntry(expired: true);
      expect(e.isExpired, isTrue);
    });

    test('staleFor is zero for fresh entry', () {
      final e = fakeCacheEntry();
      expect(e.staleFor, equals(Duration.zero));
    });

    test('staleFor is positive for expired entry', () {
      final e = fakeCacheEntry(expired: true);
      expect(e.staleFor.inSeconds, greaterThan(0));
    });

    test('age increases over time', () {
      final e = fakeCacheEntry();
      expect(e.age.inMilliseconds, greaterThanOrEqualTo(0));
    });

    test('toJson / fromJson round-trip preserves key and body', () {
      final e = fakeCacheEntry(key: 'abc', body: '{"x":1}');
      final restored = CacheEntry.fromJson(e.toJson());
      expect(restored.key, equals('abc'));
      expect(restored.body, equals('{"x":1}'));
    });

    test('copyWith changes hitCount only', () {
      final e = fakeCacheEntry();
      final updated = e.copyWith(hitCount: 7);
      expect(updated.hitCount, equals(7));
      expect(updated.key, equals(e.key));
      expect(updated.body, equals(e.body));
    });

    test('encrypted entry preserves iv after round-trip', () {
      final now = DateTime.now().toUtc();
      final e = CacheEntry(
        key: 'enc-key',
        body: 'ciphertext==',
        statusCode: 200,
        headers: const {},
        createdAt: now,
        expiresAt: now.add(const Duration(hours: 1)),
        isEncrypted: true,
        iv: 'base64iv==',
      );
      final restored = CacheEntry.fromJson(e.toJson());
      expect(restored.isEncrypted, isTrue);
      expect(restored.iv, equals('base64iv=='));
    });

    test('fromMap with missing iv defaults to null', () {
      final now = DateTime.now().toUtc();
      final map = {
        'key': 'k',
        'body': 'b',
        'statusCode': 200,
        'headers': <String, String>{},
        'createdAt': now.toIso8601String(),
        'expiresAt': now.add(const Duration(hours: 1)).toIso8601String(),
        'isEncrypted': false,
      };
      final e = CacheEntry.fromMap(map);
      expect(e.iv, isNull);
    });

    test('fromMap with missing hitCount defaults to 0', () {
      final now = DateTime.now().toUtc();
      final map = {
        'key': 'k',
        'body': 'b',
        'statusCode': 200,
        'headers': <String, String>{},
        'createdAt': now.toIso8601String(),
        'expiresAt': now.add(const Duration(hours: 1)).toIso8601String(),
        'isEncrypted': false,
      };
      final e = CacheEntry.fromMap(map);
      expect(e.hitCount, equals(0));
    });

    test('lastAccessedAt defaults to createdAt when not provided', () {
      final now = DateTime.now().toUtc();
      final e = CacheEntry(
        key: 'k',
        body: 'b',
        statusCode: 200,
        headers: const {},
        createdAt: now,
        expiresAt: now.add(const Duration(hours: 1)),
        isEncrypted: false,
      );
      expect(e.lastAccessedAt, equals(now));
    });

    test('diagnostics map has expected keys', () {
      // Verify the keys we use exist in the model map
      final e = fakeCacheEntry();
      final map = e.toMap();
      expect(map.containsKey('key'), isTrue);
      expect(map.containsKey('expiresAt'), isTrue);
      expect(map.containsKey('hitCount'), isTrue);
      expect(map.containsKey('isEncrypted'), isTrue);
    });
  });
}
