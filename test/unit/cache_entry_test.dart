import 'package:flutter_test/flutter_test.dart';
import 'package:fl_smart_http/fl_smart_http.dart';

void main() {
  group('CacheEntry', () {
    late CacheEntry entry;

    setUp(() {
      entry = CacheEntry(
        key: 'test',
        body: '{"id":1}',
        statusCode: 200,
        headers: const {'content-type': 'application/json'},
        createdAt: DateTime.now().toUtc(),
        expiresAt: DateTime.now().toUtc().add(const Duration(hours: 1)),
        isEncrypted: false,
      );
    });

    test('isExpired returns false for fresh entry', () {
      expect(entry.isExpired, isFalse);
    });

    test('isExpired returns true for past expiresAt', () {
      final expired = CacheEntry(
        key: 'k',
        body: 'b',
        statusCode: 200,
        headers: const {},
        createdAt: DateTime.now().toUtc().subtract(const Duration(hours: 2)),
        expiresAt: DateTime.now().toUtc().subtract(const Duration(hours: 1)),
        isEncrypted: false,
      );
      expect(expired.isExpired, isTrue);
    });

    test('staleFor returns zero for fresh entry', () {
      expect(entry.staleFor, equals(Duration.zero));
    });

    test('staleFor returns positive duration for expired entry', () {
      final expired = CacheEntry(
        key: 'k',
        body: 'b',
        statusCode: 200,
        headers: const {},
        createdAt: DateTime.now().toUtc().subtract(const Duration(hours: 2)),
        expiresAt: DateTime.now().toUtc().subtract(const Duration(hours: 1)),
        isEncrypted: false,
      );
      expect(expired.staleFor.inMinutes, greaterThan(0));
    });

    test('copyWith updates hitCount and lastAccessedAt', () {
      final updated = entry.copyWith(hitCount: 5);
      expect(updated.hitCount, equals(5));
      expect(updated.key, equals(entry.key));
    });

    test('toMap / fromMap round-trip', () {
      final map = entry.toMap();
      final restored = CacheEntry.fromMap(map);
      expect(restored.key, equals(entry.key));
      expect(restored.body, equals(entry.body));
      expect(restored.statusCode, equals(entry.statusCode));
      expect(restored.isEncrypted, equals(entry.isEncrypted));
    });
  });
}
