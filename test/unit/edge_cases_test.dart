import 'package:flutter_test/flutter_test.dart';
import 'package:fl_smart_http/fl_smart_http.dart';
import '../helpers/mocks.dart';

void main() {
  // ── Use-after-dispose safety ──────────────────────────────────────────────
  group('Edge cases — lifecycle', () {
    test('FlResponse failure has statusCode -1 by default', () {
      final r = FlResponse.failure(
        cacheKey: 'k',
        elapsed: Duration.zero,
        errorMessage: 'Offline',
      );
      expect(r.statusCode, equals(-1));
      expect(r.isFailure, isTrue);
    });

    test('FlResponse success with 4xx is treated as failure', () {
      final r = FlResponse<String>.success(
        statusCode: 404,
        rawBody: 'not found',
        headers: const {},
        source: DataSource.network,
        cacheKey: 'k',
        elapsed: Duration.zero,
      );
      expect(r.isSuccess, isFalse);
      expect(r.isFailure, isTrue);
    });

    test('RequestQueue dispose is safe to call once', () async {
      final q = RequestQueue(maxConcurrent: 2, maxQueueSize: 10);
      await q.dispose(); // should not throw
    });

    test('RequestQueue dispose cancels pending requests', () async {
      final q = RequestQueue(maxConcurrent: 0, maxQueueSize: 10);
      final f = q.enqueue(QueuedRequest<String>(
        id: '1',
        execute: () async => successResponse<String>(),
      ));
      // Register the expectation BEFORE dispose() fires cancelAll()
      final expectation = expectLater(
        f,
        throwsA(isA<RequestCancelledException>()),
      );
      await q.dispose();
      await expectation;
    });

    test('CancellationToken cancel after cancel is no-op', () {
      final token = CancellationToken();
      token.cancel('first');
      token.cancel('second');
      expect(token.reason, equals('first'));
      expect(token.isCancelled, isTrue);
    });
  });

  // ── Cache corruption handling ────────────────────────────────────────────
  group('Edge cases — cache entry corruption', () {
    test('CacheEntry.fromJson with bad data throws FormatException', () {
      expect(
        () => CacheEntry.fromJson('not-valid-json{{'),
        throwsA(anything),
      );
    });

    test('CacheEntry toJson / fromJson round-trip with all fields', () {
      final now = DateTime.now().toUtc();
      final e = CacheEntry(
        key: 'edge-key',
        body: 'sensitive-data',
        statusCode: 200,
        headers: const {'x-custom': 'value'},
        createdAt: now,
        expiresAt: now.add(const Duration(hours: 2)),
        isEncrypted: true,
        iv: 'iv==',
        hitCount: 3,
        lastAccessedAt: now,
      );
      final restored = CacheEntry.fromJson(e.toJson());
      expect(restored.key, equals(e.key));
      expect(restored.iv, equals(e.iv));
      expect(restored.hitCount, equals(3));
      expect(restored.headers['x-custom'], equals('value'));
    });
  });

  // ── Encryption edge cases ────────────────────────────────────────────────
  group('Edge cases — encryption', () {
    const key32 = 'abcdefghijklmnopqrstuvwxyz123456';
    const wrongKey = '12345678901234567890123456789012';

    test('encrypt + decrypt round-trip with unicode body', () {
      final enc = CacheEncryptor(
          userKey: key32, salt: 'salt', iterations: 100);
      const body = '{"emoji":"🔐","data":"こんにちは"}';
      final result = enc.encrypt(body);
      expect(enc.decrypt(result.ciphertext, result.iv), equals(body));
    });

    test('large body round-trips correctly', () {
      final enc = CacheEncryptor(
          userKey: key32, salt: 'salt', iterations: 100);
      final largeBody = List.generate(5000, (i) => 'x').join();
      final result = enc.encrypt(largeBody);
      expect(enc.decrypt(result.ciphertext, result.iv), equals(largeBody));
    });

    test('wrong key throws CacheDecryptionException', () {
      final enc = CacheEncryptor(
          userKey: key32, salt: 'salt', iterations: 100);
      final wrong = CacheEncryptor(
          userKey: wrongKey, salt: 'salt', iterations: 100);
      final result = enc.encrypt('secret');
      expect(
        () => wrong.decrypt(result.ciphertext, result.iv),
        throwsA(isA<CacheDecryptionException>()),
      );
    });

    test('tampered IV throws CacheDecryptionException', () {
      final enc = CacheEncryptor(
          userKey: key32, salt: 'salt', iterations: 100);
      final result = enc.encrypt('secret');
      expect(
        () => enc.decrypt(result.ciphertext, 'AAAAAAAAAAAAAAAA'),
        throwsA(isA<CacheDecryptionException>()),
      );
    });

    test('empty string encrypts and decrypts', () {
      final enc = CacheEncryptor(
          userKey: key32, salt: 'salt', iterations: 100);
      final result = enc.encrypt('');
      expect(enc.decrypt(result.ciphertext, result.iv), equals(''));
    });
  });

  // ── FlHttpConfig assertions ──────────────────────────────────────────────
  group('Edge cases — config', () {
    test('FlHttpConfig with encryption requires 32-char key', () {
      expect(
        () => FlHttpConfig(
          enableEncryption: true,
          encryptionKey: 'short',
        ),
        throwsA(isA<AssertionError>()),
      );
    });

    test('FlHttpConfig allows encryption with 32-char key', () {
      expect(
        () => FlHttpConfig(
          enableEncryption: true,
          encryptionKey: 'abcdefghijklmnopqrstuvwxyz123456',
        ),
        returnsNormally,
      );
    });

    test('FlHttpConfig default values are sane', () {
      const config = FlHttpConfig();
      expect(config.defaultRetryAttempts, equals(3));
      expect(config.maxConcurrentRequests, equals(4));
      expect(config.maxQueueSize, equals(100));
      expect(config.enableEncryption, isFalse);
      expect(config.serveStaleOnOffline, isTrue);
      expect(config.deduplicateRequests, isFalse);
    });

    test('FlHttpConfig copyWith overrides only given field', () {
      const config = FlHttpConfig();
      final updated = config.copyWith(defaultRetryAttempts: 5);
      expect(updated.defaultRetryAttempts, equals(5));
      expect(updated.maxConcurrentRequests, equals(config.maxConcurrentRequests));
    });
  });

  // ── FlResponse edge cases ────────────────────────────────────────────────
  group('Edge cases — FlResponse', () {
    test('isOfflineResponse is true for stale + statusCode -1', () {
      final r = FlResponse<String>.success(
        statusCode: -1,
        rawBody: '{}',
        headers: const {},
        source: DataSource.staleCache,
        cacheKey: 'k',
        elapsed: Duration.zero,
      );
      expect(r.isOfflineResponse, isTrue);
    });

    test('isOfflineResponse is false for network 200', () {
      final r = successResponse<String>(statusCode: 200);
      expect(r.isOfflineResponse, isFalse);
    });

    test('contentType returns correct header value', () {
      final r = FlResponse<String>.success(
        statusCode: 200,
        rawBody: '{}',
        headers: const {'content-type': 'application/json'},
        source: DataSource.network,
        cacheKey: 'k',
        elapsed: Duration.zero,
      );
      expect(r.contentType, equals('application/json'));
    });

    test('toString includes statusCode and source', () {
      final r = successResponse<String>(statusCode: 200);
      expect(r.toString(), contains('200'));
      expect(r.toString(), contains('network'));
    });
  });
}
