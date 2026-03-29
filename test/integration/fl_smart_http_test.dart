import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:fl_smart_http/fl_smart_http.dart';

// ── Lightweight model for tests ───────────────────────────────────────────────

class _User {
  final int id;
  final String name;
  const _User({required this.id, required this.name});
  factory _User.fromJson(dynamic json) =>
      _User(id: json['id'] as int, name: json['name'] as String);
  @override
  String toString() => '_User(id: $id, name: $name)';
}

// ── Helpers ───────────────────────────────────────────────────────────────────

FlResponse<T> _success<T>({T? data, String rawBody = '{}'}) =>
    FlResponse<T>.success(
      statusCode: 200,
      rawBody: rawBody,
      headers: const {},
      source: DataSource.network,
      cacheKey: 'test',
      elapsed: Duration.zero,
      data: data,
    );

FlResponse<T> _failure<T>({String msg = 'error', int code = -1}) =>
    FlResponse<T>.failure(
      cacheKey: 'test',
      elapsed: Duration.zero,
      errorMessage: msg,
      statusCode: code,
    );

// ══════════════════════════════════════════════════════════════════════════════
//  CancellationToken + RequestQueue integration
// ══════════════════════════════════════════════════════════════════════════════

void main() {
  // ── ModelRegistry ───────────────────────────────────────────────────────────
  group('ModelRegistry integration', () {
    setUp(() => ModelRegistry.instance.clear());
    tearDown(() => ModelRegistry.instance.clear());

    test('registered factory is used to parse model', () {
      ModelRegistry.instance.register<_User>(_User.fromJson);
      final parsed = ModelRegistry.instance.parse<_User>({'id': 1, 'name': 'Alice'});
      expect(parsed?.id, equals(1));
      expect(parsed?.name, equals('Alice'));
    });

    test('list factory works', () {
      ModelRegistry.instance.register<List<_User>>(
        (json) => (json as List).map((e) => _User.fromJson(e)).toList(),
      );
      final list = ModelRegistry.instance.parse<List<_User>>([
        {'id': 1, 'name': 'Alice'},
        {'id': 2, 'name': 'Bob'},
      ]);
      expect(list?.length, equals(2));
      expect(list?[0].name, equals('Alice'));
    });

    test('second register overwrites first', () {
      ModelRegistry.instance.register<String>((_) => 'first');
      ModelRegistry.instance.register<String>((_) => 'second');
      expect(ModelRegistry.instance.parse<String>(null), equals('second'));
    });
  });

  // ── FlResponse ──────────────────────────────────────────────────────────────
  group('FlResponse integration', () {
    test('success response has correct flags', () {
      final r = _success<_User>(
        data: const _User(id: 1, name: 'Alice'),
        rawBody: '{"id":1,"name":"Alice"}',
      );
      expect(r.isSuccess, isTrue);
      expect(r.isFromCache, isFalse);
      expect(r.isStale, isFalse);
      expect(r.data?.name, equals('Alice'));
      expect(r.json['id'], equals(1));
    });

    test('failure response has correct flags', () {
      final r = _failure<_User>(msg: 'Offline', code: -1);
      expect(r.isFailure, isTrue);
      expect(r.data, isNull);
      expect(r.errorMessage, equals('Offline'));
      expect(r.statusCode, equals(-1));
    });

    test('mapData transforms response type', () {
      final r = _success<dynamic>(rawBody: '{"id":7,"name":"Bob"}');
      final mapped = r.mapData<_User>(_User.fromJson);
      expect(mapped.data?.id, equals(7));
      expect(mapped.data?.name, equals('Bob'));
    });

    test('staleCache source flags are correct', () {
      final r = FlResponse<String>.success(
        statusCode: 200, rawBody: '{}', headers: const {},
        source: DataSource.staleCache, cacheKey: 'k', elapsed: Duration.zero,
      );
      expect(r.isFromCache, isTrue);
      expect(r.isStale, isTrue);
    });
  });

  // ── CancellationToken ───────────────────────────────────────────────────────
  group('CancellationToken integration', () {
    test('throwIfCancelled throws when already cancelled', () {
      final t = CancellationToken();
      t.cancel('done');
      expect(() => t.throwIfCancelled(), throwsA(isA<RequestCancelledException>()));
    });

    test('onCancelled stream emits and then closes', () async {
      final t = CancellationToken();
      final events = <void>[];
      t.onCancelled.listen((_) => events.add(null));
      t.cancel();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(events.length, equals(1));
    });

    test('second cancel is a no-op', () {
      final t = CancellationToken();
      t.cancel('first');
      t.cancel('second');
      expect(t.reason, equals('first'));
    });
  });

  // ── RequestQueue ────────────────────────────────────────────────────────────
  group('RequestQueue integration', () {
    late RequestQueue queue;
    setUp(() => queue = RequestQueue(maxConcurrent: 2, maxQueueSize: 10));
    tearDown(() async => queue.dispose());

    test('executes request and returns response', () async {
      final res = await queue.enqueue(QueuedRequest<String>(
        id: '1',
        execute: () async => _success<String>(rawBody: 'hello'),
      ));
      expect(res.rawBody, equals('hello'));
    });

    test('already-cancelled token fails immediately', () async {
      final token = CancellationToken()..cancel('pre-cancelled');
      await expectLater(
        queue.enqueue(QueuedRequest<String>(
          id: '1',
          cancelToken: token,
          execute: () async => _success<String>(),
        )),
        throwsA(isA<RequestCancelledException>()),
      );
    });

    test('priority high executes before normal', () async {
      final order = <String>[];
      final blocker = Completer<void>();
      final single = RequestQueue(maxConcurrent: 1, maxQueueSize: 10);

      unawaited(single.enqueue(QueuedRequest<String>(
        id: 'blocker',
        execute: () async { await blocker.future; return _success<String>(); },
      )));
      await Future<void>.delayed(const Duration(milliseconds: 10));

      unawaited(single.enqueue(QueuedRequest<String>(
        id: 'normal', priority: RequestPriority.normal,
        execute: () async { order.add('normal'); return _success<String>(); },
      )));
      unawaited(single.enqueue(QueuedRequest<String>(
        id: 'high', priority: RequestPriority.high,
        execute: () async { order.add('high'); return _success<String>(); },
      )));

      blocker.complete();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await single.dispose();
      expect(order.first, equals('high'));
    });

    test('pause stops new requests from starting', () async {
      queue.pause();
      var executed = false;
      final f = queue.enqueue(QueuedRequest<String>(
        id: '1',
        execute: () async { executed = true; return _success<String>(); },
      ));
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(executed, isFalse);
      queue.resume();
      await f;
      expect(executed, isTrue);
    });

    test('QueueFullException when queue is full', () {
      final full = RequestQueue(maxConcurrent: 0, maxQueueSize: 1);
      full.enqueue(QueuedRequest<String>(
        id: '1', execute: () async => _success<String>(),
      ));
      expect(
        () => full.enqueue(QueuedRequest<String>(
          id: '2', execute: () async => _success<String>(),
        )),
        throwsA(isA<QueueFullException>()),
      );
    });

    test('queueStatus stream emits on enqueue', () async {
      final statuses = <QueueStatus>[];
      final sub = queue.statusStream.listen(statuses.add);
      await queue.enqueue(QueuedRequest<String>(
        id: '1', execute: () async => _success<String>(),
      ));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await sub.cancel();
      expect(statuses, isNotEmpty);
    });
  });

  // ── RateLimiter ─────────────────────────────────────────────────────────────
  group('RateLimiter integration', () {
    test('does not delay when under per-second limit', () async {
      final limiter = RateLimiter(maxPerSecond: 5);
      final sw = Stopwatch()..start();
      for (var i = 0; i < 3; i++) await limiter.throttle();
      sw.stop();
      expect(sw.elapsedMilliseconds, lessThan(300));
    });

    test('resets counters correctly', () async {
      final limiter = RateLimiter(maxPerSecond: 2);
      await limiter.throttle();
      await limiter.throttle();
      limiter.reset();
      final sw = Stopwatch()..start();
      await limiter.throttle();
      await limiter.throttle();
      sw.stop();
      expect(sw.elapsedMilliseconds, lessThan(300));
    });
  });

  // ── CacheEntry ──────────────────────────────────────────────────────────────
  group('CacheEntry integration', () {
    test('isExpired false for fresh entry', () {
      final e = CacheEntry(
        key: 'k', body: '{}', statusCode: 200, headers: const {},
        createdAt: DateTime.now().toUtc(),
        expiresAt: DateTime.now().toUtc().add(const Duration(hours: 1)),
        isEncrypted: false,
      );
      expect(e.isExpired, isFalse);
    });

    test('isExpired true for past expiresAt', () {
      final e = CacheEntry(
        key: 'k', body: '{}', statusCode: 200, headers: const {},
        createdAt: DateTime.now().toUtc().subtract(const Duration(hours: 2)),
        expiresAt: DateTime.now().toUtc().subtract(const Duration(hours: 1)),
        isEncrypted: false,
      );
      expect(e.isExpired, isTrue);
    });

    test('staleFor is positive for expired entry', () {
      final e = CacheEntry(
        key: 'k', body: '{}', statusCode: 200, headers: const {},
        createdAt: DateTime.now().toUtc().subtract(const Duration(hours: 2)),
        expiresAt: DateTime.now().toUtc().subtract(const Duration(hours: 1)),
        isEncrypted: false,
      );
      expect(e.staleFor.inMinutes, greaterThan(0));
    });

    test('toMap / fromMap round-trip preserves all fields', () {
      final e = CacheEntry(
        key: 'test-key', body: '{"hello":"world"}', statusCode: 201,
        headers: const {'content-type': 'application/json'},
        createdAt: DateTime(2024, 1, 1).toUtc(),
        expiresAt: DateTime(2024, 1, 2).toUtc(),
        isEncrypted: true, iv: 'abc123',
        hitCount: 5,
      );
      final restored = CacheEntry.fromMap(e.toMap());
      expect(restored.key, equals(e.key));
      expect(restored.body, equals(e.body));
      expect(restored.statusCode, equals(e.statusCode));
      expect(restored.isEncrypted, equals(e.isEncrypted));
      expect(restored.iv, equals(e.iv));
      expect(restored.hitCount, equals(e.hitCount));
    });

    test('copyWith preserves unchanged fields', () {
      final e = CacheEntry(
        key: 'k', body: 'b', statusCode: 200, headers: const {},
        createdAt: DateTime.now().toUtc(),
        expiresAt: DateTime.now().toUtc().add(const Duration(hours: 1)),
        isEncrypted: false,
      );
      final updated = e.copyWith(hitCount: 10);
      expect(updated.hitCount, equals(10));
      expect(updated.key, equals(e.key));
      expect(updated.body, equals(e.body));
    });
  });

  // ── Encryption ──────────────────────────────────────────────────────────────
  group('CacheEncryptor integration', () {
    const key = 'abcdefghijklmnopqrstuvwxyz123456'; // 32 chars
    const salt = 'test_salt_v1';
    const iterations = 1000;

    late CacheEncryptor encryptor;
    setUp(() => encryptor = CacheEncryptor(
      userKey: key, salt: salt, iterations: iterations,
    ));

    test('encrypt returns non-empty ciphertext and iv', () {
      final r = encryptor.encrypt('hello world');
      expect(r.ciphertext, isNotEmpty);
      expect(r.iv, isNotEmpty);
    });

    test('decrypt recovers original plaintext', () {
      const plain = 'my secret {"data": 42}';
      final r = encryptor.encrypt(plain);
      expect(encryptor.decrypt(r.ciphertext, r.iv), equals(plain));
    });

    test('random IV produces different ciphertexts each time', () {
      final r1 = encryptor.encrypt('same');
      final r2 = encryptor.encrypt('same');
      expect(r1.ciphertext, isNot(equals(r2.ciphertext)));
    });

    test('tampered ciphertext throws CacheDecryptionException', () {
      final r = encryptor.encrypt('data');
      expect(
        () => encryptor.decrypt('AAAA${r.ciphertext}ZZZZ', r.iv),
        throwsA(isA<CacheDecryptionException>()),
      );
    });

    test('wrong key throws CacheDecryptionException', () {
      const wrongKey = '12345678901234567890123456789012';
      final r = encryptor.encrypt('secret');
      final wrong = CacheEncryptor(userKey: wrongKey, salt: salt, iterations: iterations);
      expect(
        () => wrong.decrypt(r.ciphertext, r.iv),
        throwsA(isA<CacheDecryptionException>()),
      );
    });
  });

  // ── Interceptors ────────────────────────────────────────────────────────────
  group('Interceptor integration', () {
    test('LoggingInterceptor passes through request unchanged', () async {
      final interceptor = LoggingInterceptor();
      final ctx = RequestContext(
        method: 'GET',
        uri: Uri.parse('https://api.example.com/users'),
        headers: {'Authorization': 'Bearer token'},
      );
      final result = await interceptor.onRequest(ctx);
      expect(result.method, equals('GET'));
      expect(result.headers['Authorization'], equals('Bearer token'));
    });

    test('LoggingInterceptor passes through response unchanged', () async {
      final interceptor = LoggingInterceptor();
      final reqCtx = RequestContext(
        method: 'GET',
        uri: Uri.parse('https://api.example.com'),
        headers: {},
      );
      final resCtx = ResponseContext(
        request: reqCtx,
        response: _fakeHttpResponse('{"ok":true}', statusCode: 200),
      );
      final result = await interceptor.onResponse(resCtx);
      expect(result.response.statusCode, equals(200));
    });

    test('AuthRefreshInterceptor does not refresh on 200', () async {
      var refreshCalled = false;
      final interceptor = AuthRefreshInterceptor(
        onRefresh: () async { refreshCalled = true; return 'new-token'; },
      );
      final reqCtx = RequestContext(
        method: 'GET', uri: Uri.parse('https://example.com'), headers: {},
      );
      await interceptor.onResponse(ResponseContext(
        request: reqCtx,
        response: _fakeHttpResponse('ok', statusCode: 200),
      ));
      expect(refreshCalled, isFalse);
    });

    test('AuthRefreshInterceptor calls onRefresh on 401 and updates header', () async {
      final interceptor = AuthRefreshInterceptor(
        onRefresh: () async => 'fresh-token',
      );
      final reqCtx = RequestContext(
        method: 'GET', uri: Uri.parse('https://example.com'),
        headers: {'Authorization': 'Bearer old-token'},
      );
      await interceptor.onResponse(ResponseContext(
        request: reqCtx,
        response: _fakeHttpResponse('Unauthorized', statusCode: 401),
      ));
      expect(reqCtx.headers['Authorization'], equals('Bearer fresh-token'));
    });

    test('custom interceptor can inject headers', () async {
      final interceptor = _VersionInterceptor();
      final ctx = RequestContext(
        method: 'GET', uri: Uri.parse('https://example.com'), headers: {},
      );
      final result = await interceptor.onRequest(ctx);
      expect(result.headers['X-App-Version'], equals('1.0.0'));
    });
  });
}

// ── Helper ────────────────────────────────────────────────────────────────────


http.Response _fakeHttpResponse(String body, {int statusCode = 200}) =>
    http.Response(body, statusCode,
        headers: const {'content-type': 'application/json'});

class _VersionInterceptor extends HttpInterceptor {
  @override
  Future<RequestContext> onRequest(RequestContext ctx) async {
    ctx.headers['X-App-Version'] = '1.0.0';
    return ctx;
  }
}
