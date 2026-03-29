import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:pointycastle/export.dart';

import '../config/fl_http_config.dart';
import '../di/fl_http_interface.dart';
import '../interceptors/http_interceptor.dart';
import '../models/cache_entry.dart';
import '../models/fl_response.dart';
import '../network/connectivity_monitor.dart';
import '../queue/cancellation_token.dart';
import '../queue/queued_request.dart';
import '../queue/request_queue.dart';
import '../registry/model_registry.dart';
import '../security/encryptor.dart';
import '../storage/fl_cache_store.dart';
import '../utils/rate_limiter.dart';

// ══════════════════════════════════════════════════════════════════════════════
//  FlSmartHttp
// ══════════════════════════════════════════════════════════════════════════════

/// A production-grade Flutter HTTP client with encrypted caching, interceptors,
/// request queue, offline support, retry with exponential back-off, and full
/// DI compatibility.
///
/// ─── Setup (once in main) ────────────────────────────────────────────────────
///
/// ```dart
/// void main() async {
///   WidgetsFlutterBinding.ensureInitialized();
///
///   await FlSmartHttp.init(
///     baseUrl: 'https://api.example.com',
///     config: FlHttpConfig(
///       defaultCacheDuration: Duration(hours: 1),
///       interceptors: [LoggingInterceptor()],
///     ),
///   );
///
///   FlSmartHttp.registerModel<User>(User.fromJson);
///   runApp(const MyApp());
/// }
/// ```
class FlSmartHttp implements IFlSmartHttp {
  // ── Singleton ─────────────────────────────────────────────────────────────

  static FlSmartHttp? _singleton;

  /// Global singleton. Only available after [FlSmartHttp.init] is called.
  static FlSmartHttp get instance {
    assert(
      _singleton != null,
      'FlSmartHttp is not initialised. Call FlSmartHttp.init() first.',
    );
    return _singleton!;
  }

  // ── Internal state ────────────────────────────────────────────────────────

  final String baseUrl;
  final FlHttpConfig config;
  final FlCacheStore _store;
  final ConnectivityMonitor _connectivity;
  final RequestQueue _queue;
  CacheEncryptor? _encryptor;
  RateLimiter? _rateLimiter;
  bool _ready = false;

  FlSmartHttp._({
    required this.baseUrl,
    required this.config,
  })  : _store = FlCacheStore(config),
        _connectivity = ConnectivityMonitor(),
        _queue = RequestQueue(
          maxConcurrent: config.maxConcurrentRequests,
          maxQueueSize: config.maxQueueSize,
          queueTimeout: config.queueTimeout,
          deduplicateRequests: config.deduplicateRequests,
        );

  // ── Initialisation ────────────────────────────────────────────────────────

  /// Initialise the global singleton. Call once in `main()` before `runApp()`.
  ///
  /// Safe to call multiple times — second call is a no-op unless
  /// [reinitialise] is `true`.
  static Future<FlSmartHttp> init({
    required String baseUrl,
    FlHttpConfig config = const FlHttpConfig(),
    bool reinitialise = false,
  }) async {
    if (_singleton != null && !reinitialise) return _singleton!;
    if (_singleton != null && reinitialise) {
      await _singleton!.dispose();
    }
    final inst =
        FlSmartHttp._(baseUrl: _strip(baseUrl), config: config);
    await inst._setup();
    _singleton = inst;
    return inst;
  }

  /// Create an **isolated** (non-singleton) instance — ideal for DI containers
  /// and multi-baseUrl setups.
  ///
  /// ```dart
  /// final authClient = await FlSmartHttp.create(
  ///   baseUrl: 'https://auth.example.com',
  ///   config: FlHttpConfig(hiveBoxName: 'auth_cache'),
  /// );
  /// ```
  static Future<FlSmartHttp> create({
    required String baseUrl,
    FlHttpConfig config = const FlHttpConfig(),
  }) async {
    final inst =
        FlSmartHttp._(baseUrl: _strip(baseUrl), config: config);
    await inst._setup();
    return inst;
  }

  Future<void> _setup() async {
    await _store.init();
    await _connectivity.init();
    if (config.enableEncryption) {
      _encryptor = CacheEncryptor(
        userKey: config.encryptionKey!,
        salt: config.pbkdf2Salt,
        iterations: config.pbkdf2Iterations,
      );
    }
    if (config.maxRequestsPerSecond != null ||
        config.maxRequestsPerMinute != null) {
      _rateLimiter = RateLimiter(
        maxPerSecond: config.maxRequestsPerSecond,
        maxPerMinute: config.maxRequestsPerMinute,
      );
    }
    _ready = true;
    _log(FlLogLevel.info, 'Initialised → $baseUrl');
    unawaited(_store.purgeExpired().then(
      (n) {
        if (n > 0) _log(FlLogLevel.info, 'Purged $n expired entries');
      },
    ));
  }

  // ── Model Registration ────────────────────────────────────────────────────

  /// Register a global JSON factory for [T].
  ///
  /// After registration callers never need to pass [fromJson] at call sites.
  static void registerModel<T>(T Function(dynamic json) factory) {
    ModelRegistry.instance.register<T>(factory);
  }

  // ── Migrate cache ─────────────────────────────────────────────────────────

  /// Migrate entries from [oldBoxName] into the current Hive box.
  static Future<int> migrateCache(
          String oldBoxName, FlHttpConfig config) =>
      FlCacheStore.migrateFrom(oldBoxName, config);

  // ── Key rotation ──────────────────────────────────────────────────────────

  /// Re-encrypt all cached entries from [oldKey] to the current
  /// [config.encryptionKey].
  ///
  /// Use when rotating encryption keys without clearing the cache.
  /// Both [oldKey] and [config.encryptionKey] must be exactly 32 characters.
  ///
  /// Returns the number of entries successfully re-encrypted.
  /// Entries that fail decryption with [oldKey] are evicted.
  ///
  /// ```dart
  /// final migrated = await FlSmartHttp.instance.rotateEncryptionKey(
  ///   oldKey: 'old-32-character-secret-key!!!!!',
  /// );
  /// print('Re-encrypted $migrated entries');
  /// ```
  @override
  Future<int> rotateEncryptionKey({required String oldKey}) async {
    _assertReady();
    assert(
      config.enableEncryption && config.encryptionKey != null,
      'rotateEncryptionKey requires enableEncryption: true and a new encryptionKey set in config.',
    );
    assert(oldKey.length == 32, 'oldKey must be exactly 32 characters.');

    final oldEncryptor = CacheEncryptor(
      userKey: oldKey,
      salt: config.pbkdf2Salt,
      iterations: config.pbkdf2Iterations,
    );
    final newEncryptor = CacheEncryptor(
      userKey: config.encryptionKey!,
      salt: config.pbkdf2Salt,
      iterations: config.pbkdf2Iterations,
    );

    int rotated = 0;
    final allKeys = _store.allKeys();
    for (final key in allKeys) {
      final entry = _store.get(key);
      if (entry == null) continue;
      if (!entry.isEncrypted || entry.iv == null) continue;
      try {
        final plaintext = oldEncryptor.decrypt(entry.body, entry.iv!);
        final result = newEncryptor.encrypt(plaintext);
        final rotatedEntry = CacheEntry(
          key: entry.key,
          body: result.ciphertext,
          statusCode: entry.statusCode,
          headers: entry.headers,
          createdAt: entry.createdAt,
          expiresAt: entry.expiresAt,
          isEncrypted: true,
          iv: result.iv,
          hitCount: entry.hitCount,
          lastAccessedAt: entry.lastAccessedAt,
        );
        await _store.put(rotatedEntry);
        rotated++;
      } on CacheDecryptionException {
        _log(FlLogLevel.error,
            'Key rotation: evicting undecryptable entry ${entry.key}');
        await _store.delete(entry.key);
      }
    }
    _log(FlLogLevel.info,
        'Key rotation complete — $rotated entries re-encrypted');
    return rotated;
  }

  // ═══════════════════════════════════════════���══════════════════════════════
  //  Public HTTP API
  // ══════════════════════════════════════════════════════════════════════════

  @override
  Future<FlResponse<T>> get<T>({
    required String endpoint,
    String? token,
    Map<String, String>? queryParams,
    bool cacheResponse = true,
    int? retryPolicy,
    Duration? cacheDuration,
    CacheStrategy? strategy,
    Map<String, String>? extraHeaders,
    T Function(dynamic json)? fromJson,
    CancellationToken? cancelToken,
    String? tag,
    RequestPriority priority = RequestPriority.normal,
  }) =>
      _enqueue<T>(
        method: 'GET',
        endpoint: endpoint,
        token: token,
        queryParams: queryParams,
        cacheResponse: cacheResponse,
        retryPolicy: retryPolicy,
        cacheDuration: cacheDuration,
        strategy: strategy,
        extraHeaders: extraHeaders,
        fromJson: fromJson,
        cancelToken: cancelToken,
        tag: tag,
        priority: priority,
      );

  @override
  Future<FlResponse<T>> post<T>({
    required String endpoint,
    String? token,
    Object? body,
    bool cacheResponse = false,
    int? retryPolicy,
    Duration? cacheDuration,
    CacheStrategy? strategy,
    Map<String, String>? extraHeaders,
    T Function(dynamic json)? fromJson,
    CancellationToken? cancelToken,
    String? tag,
    RequestPriority priority = RequestPriority.normal,
  }) =>
      _enqueue<T>(
        method: 'POST',
        endpoint: endpoint,
        token: token,
        body: body,
        cacheResponse: cacheResponse,
        retryPolicy: retryPolicy,
        cacheDuration: cacheDuration,
        strategy: strategy,
        extraHeaders: extraHeaders,
        fromJson: fromJson,
        cancelToken: cancelToken,
        tag: tag,
        priority: priority,
      );

  @override
  Future<FlResponse<T>> put<T>({
    required String endpoint,
    String? token,
    Object? body,
    bool cacheResponse = false,
    int? retryPolicy,
    Duration? cacheDuration,
    CacheStrategy? strategy,
    Map<String, String>? extraHeaders,
    T Function(dynamic json)? fromJson,
    CancellationToken? cancelToken,
    String? tag,
    RequestPriority priority = RequestPriority.normal,
  }) =>
      _enqueue<T>(
        method: 'PUT',
        endpoint: endpoint,
        token: token,
        body: body,
        cacheResponse: cacheResponse,
        retryPolicy: retryPolicy,
        cacheDuration: cacheDuration,
        strategy: strategy,
        extraHeaders: extraHeaders,
        fromJson: fromJson,
        cancelToken: cancelToken,
        tag: tag,
        priority: priority,
      );

  @override
  Future<FlResponse<T>> patch<T>({
    required String endpoint,
    String? token,
    Object? body,
    bool cacheResponse = false,
    int? retryPolicy,
    Duration? cacheDuration,
    Map<String, String>? extraHeaders,
    T Function(dynamic json)? fromJson,
    CancellationToken? cancelToken,
    String? tag,
    RequestPriority priority = RequestPriority.normal,
  }) =>
      _enqueue<T>(
        method: 'PATCH',
        endpoint: endpoint,
        token: token,
        body: body,
        cacheResponse: cacheResponse,
        retryPolicy: retryPolicy,
        cacheDuration: cacheDuration,
        extraHeaders: extraHeaders,
        fromJson: fromJson,
        cancelToken: cancelToken,
        tag: tag,
        priority: priority,
      );

  @override
  Future<FlResponse<T>> delete<T>({
    required String endpoint,
    String? token,
    Map<String, String>? queryParams,
    Map<String, String>? extraHeaders,
    int? retryPolicy,
    T Function(dynamic json)? fromJson,
    CancellationToken? cancelToken,
    String? tag,
    RequestPriority priority = RequestPriority.normal,
  }) =>
      _enqueue<T>(
        method: 'DELETE',
        endpoint: endpoint,
        token: token,
        queryParams: queryParams,
        cacheResponse: false,
        retryPolicy: retryPolicy,
        extraHeaders: extraHeaders,
        fromJson: fromJson,
        cancelToken: cancelToken,
        tag: tag,
        priority: priority,
      );

  // ── Cache Management ──────────────────────────────────────────────────────

  @override
  Future<void> invalidate(String endpoint, {String method = 'GET'}) async {
    _assertReady();
    final key = _buildCacheKey(method, _buildUri(endpoint, null), {});
    await _store.delete(key);
    _log(FlLogLevel.info, 'Invalidated: $endpoint');
  }

  @override
  Future<int> invalidateByPrefix(String prefix) async {
    _assertReady();
    final count = await _store.deleteByPrefix(prefix);
    _log(FlLogLevel.info, 'Invalidated $count entries with prefix: $prefix');
    return count;
  }

  @override
  Future<void> clearCache() async {
    _assertReady();
    await _store.clearAll();
    _log(FlLogLevel.info, 'Cache cleared');
  }

  @override
  Future<void> prewarm(
    String endpoint,
    String responseBody, {
    int statusCode = 200,
    Map<String, String> headers = const {},
    Duration? duration,
  }) async {
    _assertReady();
    final uri = _buildUri(endpoint, null);
    final key = _buildCacheKey('GET', uri, headers);
    final ttl = duration ?? config.defaultCacheDuration;
    final entry = await _buildEntry(
      key: key,
      body: responseBody,
      statusCode: statusCode,
      headers: headers,
      ttl: ttl,
    );
    await _store.put(entry);
    _log(FlLogLevel.info, 'Prewarmed: $endpoint');
  }

  // ── Queue Control ─────────────────────────────────────────────────────────

  @override
  void cancelGroup(String tag) {
    _assertReady();
    _queue.cancelGroup(tag);
    _log(FlLogLevel.info, 'Cancelled group: $tag');
  }

  @override
  void cancelAll() {
    _assertReady();
    _queue.cancelAll();
    _log(FlLogLevel.info, 'Cancelled all queued requests');
  }

  @override
  void pauseQueue() {
    _assertReady();
    _queue.pause();
    _log(FlLogLevel.info, 'Queue paused');
  }

  @override
  void resumeQueue() {
    _assertReady();
    _queue.resume();
    _log(FlLogLevel.info, 'Queue resumed');
  }

  @override
  Stream<QueueStatus> get queueStatus => _queue.statusStream;

  // ── Diagnostics ───────────────────────────────────────────────────────────

  @override
  Map<String, dynamic> diagnostics() {
    _assertReady();
    return {
      'baseUrl': baseUrl,
      ..._store.diagnostics(),
      'strategy': config.defaultStrategy.name,
      'encryptionEnabled': config.enableEncryption,
      'useIsolates': config.useIsolates,
      'defaultTtlSeconds': config.defaultCacheDuration.inSeconds,
      'isOnline': _connectivity.isOnline,
      'serveStaleOnOffline': config.serveStaleOnOffline,
      'registeredModels': ModelRegistry.instance.registeredTypes
          .map((t) => t.toString())
          .toList(),
      'queue': _queue.status.toString(),
      'rateLimiting': _rateLimiter != null,
    };
  }

  @override
  Stream<bool> get connectivityStream => _connectivity.onChanged;

  @override
  bool get isOnline => _connectivity.isOnline;

  // ── Dispose ───────────────────────────────────────────────────────────────

  @override
  Future<void> dispose() async {
    if (!_ready) return;
    _queue.cancelAll();
    await _queue.dispose();
    _connectivity.dispose();
    await _store.close();
    _ready = false;
    if (_singleton == this) _singleton = null;
    _log(FlLogLevel.info, 'Disposed');
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  Enqueue → Execute pipeline
  // ══════════════════════════════════════════════════════════════════════════

  Future<FlResponse<T>> _enqueue<T>({
    required String method,
    required String endpoint,
    String? token,
    Map<String, String>? queryParams,
    Object? body,
    bool cacheResponse = true,
    int? retryPolicy,
    Duration? cacheDuration,
    CacheStrategy? strategy,
    Map<String, String>? extraHeaders,
    T Function(dynamic json)? fromJson,
    CancellationToken? cancelToken,
    String? tag,
    RequestPriority priority = RequestPriority.normal,
  }) {
    _assertReady();

    final request = QueuedRequest<T>(
      id: '$method:$endpoint:${DateTime.now().microsecondsSinceEpoch}',
      tag: tag,
      priority: priority,
      cancelToken: cancelToken,
      execute: () => _execute<T>(
        method: method,
        endpoint: endpoint,
        token: token,
        queryParams: queryParams,
        body: body,
        cacheResponse: cacheResponse,
        retryPolicy: retryPolicy,
        cacheDuration: cacheDuration,
        strategy: strategy,
        extraHeaders: extraHeaders,
        fromJson: fromJson,
        cancelToken: cancelToken,
      ),
    );

    return _queue.enqueue(request);
  }

  // ── Core Execution ────────────────────────────────────────────────────────

  Future<FlResponse<T>> _execute<T>({
    required String method,
    required String endpoint,
    String? token,
    Map<String, String>? queryParams,
    Object? body,
    bool cacheResponse = true,
    int? retryPolicy,
    Duration? cacheDuration,
    CacheStrategy? strategy,
    Map<String, String>? extraHeaders,
    T Function(dynamic json)? fromJson,
    CancellationToken? cancelToken,
  }) async {
    // Apply rate limiting
    await _rateLimiter?.throttle();

    // Check cancellation before doing any work
    cancelToken?.throwIfCancelled();

    final stopwatch = Stopwatch()..start();
    final uri = _buildUri(endpoint, queryParams);
    final headers = _buildHeaders(token, extraHeaders);
    final cacheKey = _buildCacheKey(method, uri, headers);
    final effectiveStrategy = strategy ?? config.defaultStrategy;
    final shouldCache =
        cacheResponse && config.cacheableMethods.contains(method.toUpperCase());
    final ttl = cacheDuration ?? config.defaultCacheDuration;
    final maxAttempts = retryPolicy ?? config.defaultRetryAttempts;

    _log(FlLogLevel.verbose,
        '$method $uri | strategy: ${effectiveStrategy.name}');

    switch (effectiveStrategy) {
      case CacheStrategy.networkOnly:
        return _fetch<T>(
          method: method, uri: uri, headers: headers, body: body,
          cacheKey: cacheKey, ttl: ttl, shouldCache: false,
          maxAttempts: maxAttempts, stopwatch: stopwatch, fromJson: fromJson,
          cancelToken: cancelToken,
        );

      case CacheStrategy.cacheOnly:
        return _fromCacheOnly<T>(cacheKey, stopwatch, fromJson);

      case CacheStrategy.cacheFirst:
        return _cacheFirst<T>(
          method: method, uri: uri, headers: headers, body: body,
          cacheKey: cacheKey, ttl: ttl, shouldCache: shouldCache,
          maxAttempts: maxAttempts, stopwatch: stopwatch, fromJson: fromJson,
          cancelToken: cancelToken,
        );

      case CacheStrategy.networkFirst:
        return _networkFirst<T>(
          method: method, uri: uri, headers: headers, body: body,
          cacheKey: cacheKey, ttl: ttl, shouldCache: shouldCache,
          maxAttempts: maxAttempts, stopwatch: stopwatch, fromJson: fromJson,
          cancelToken: cancelToken,
        );

      case CacheStrategy.staleWhileRevalidate:
        return _staleWhileRevalidate<T>(
          method: method, uri: uri, headers: headers, body: body,
          cacheKey: cacheKey, ttl: ttl, shouldCache: shouldCache,
          maxAttempts: maxAttempts, stopwatch: stopwatch, fromJson: fromJson,
          cancelToken: cancelToken,
        );
    }
  }

  // ── Strategies ────────────────────────────────────────────────────────────

  Future<FlResponse<T>> _cacheFirst<T>({
    required String method, required Uri uri,
    required Map<String, String> headers, Object? body,
    required String cacheKey, required Duration ttl,
    required bool shouldCache, required int maxAttempts,
    required Stopwatch stopwatch, T Function(dynamic)? fromJson,
    CancellationToken? cancelToken,
  }) async {
    final entry = _store.get(cacheKey);
    if (entry != null && !entry.isExpired) {
      _log(FlLogLevel.verbose, 'Cache HIT: $cacheKey');
      unawaited(_store.touch(cacheKey));
      return _entryToResponse<T>(entry, stopwatch, DataSource.cache, fromJson);
    }
    if (!_connectivity.isOnline && entry != null && _isStaleOk(entry)) {
      _log(FlLogLevel.info, 'Stale (offline): $cacheKey');
      unawaited(_store.touch(cacheKey));
      return _entryToResponse<T>(
          entry, stopwatch, DataSource.staleCache, fromJson);
    }
    return _fetch<T>(
      method: method, uri: uri, headers: headers, body: body,
      cacheKey: cacheKey, ttl: ttl, shouldCache: shouldCache,
      maxAttempts: maxAttempts, stopwatch: stopwatch, fromJson: fromJson,
      cancelToken: cancelToken,
    );
  }

  Future<FlResponse<T>> _networkFirst<T>({
    required String method, required Uri uri,
    required Map<String, String> headers, Object? body,
    required String cacheKey, required Duration ttl,
    required bool shouldCache, required int maxAttempts,
    required Stopwatch stopwatch, T Function(dynamic)? fromJson,
    CancellationToken? cancelToken,
  }) async {
    if (!_connectivity.isOnline) {
      return _serveFallback<T>(cacheKey, stopwatch, fromJson);
    }
    try {
      return await _fetch<T>(
        method: method, uri: uri, headers: headers, body: body,
        cacheKey: cacheKey, ttl: ttl, shouldCache: shouldCache,
        maxAttempts: maxAttempts, stopwatch: stopwatch, fromJson: fromJson,
        cancelToken: cancelToken,
      );
    } on RequestCancelledException {
      rethrow;
    } catch (_) {
      return _serveFallback<T>(cacheKey, stopwatch, fromJson);
    }
  }

  Future<FlResponse<T>> _staleWhileRevalidate<T>({
    required String method, required Uri uri,
    required Map<String, String> headers, Object? body,
    required String cacheKey, required Duration ttl,
    required bool shouldCache, required int maxAttempts,
    required Stopwatch stopwatch, T Function(dynamic)? fromJson,
    CancellationToken? cancelToken,
  }) async {
    final entry = _store.get(cacheKey);
    if (entry != null) {
      final source =
          entry.isExpired ? DataSource.staleCache : DataSource.cache;
      unawaited(_store.touch(cacheKey));
      if (_connectivity.isOnline) {
        unawaited(_fetch<T>(
          method: method, uri: uri, headers: headers, body: body,
          cacheKey: cacheKey, ttl: ttl, shouldCache: shouldCache,
          maxAttempts: maxAttempts, stopwatch: Stopwatch()..start(),
          fromJson: fromJson, cancelToken: null, // background — not cancellable
        ).catchError((Object _) => FlResponse<T>.failure(
              cacheKey: cacheKey,
              elapsed: Duration.zero,
              errorMessage: 'Background revalidation failed',
            )));
      }
      return _entryToResponse<T>(entry, stopwatch, source, fromJson);
    }
    return _fetch<T>(
      method: method, uri: uri, headers: headers, body: body,
      cacheKey: cacheKey, ttl: ttl, shouldCache: shouldCache,
      maxAttempts: maxAttempts, stopwatch: stopwatch, fromJson: fromJson,
      cancelToken: cancelToken,
    );
  }

  Future<FlResponse<T>> _fromCacheOnly<T>(
    String cacheKey, Stopwatch stopwatch, T Function(dynamic)? fromJson,
  ) async {
    final entry = _store.get(cacheKey);
    if (entry == null) {
      stopwatch.stop();
      return FlResponse.failure(
        cacheKey: cacheKey,
        elapsed: stopwatch.elapsed,
        errorMessage: 'No cache entry found for: $cacheKey',
      );
    }
    unawaited(_store.touch(cacheKey));
    return _entryToResponse<T>(
      entry, stopwatch,
      entry.isExpired ? DataSource.staleCache : DataSource.cache,
      fromJson,
    );
  }

  Future<FlResponse<T>> _serveFallback<T>(
    String cacheKey, Stopwatch stopwatch, T Function(dynamic)? fromJson,
  ) async {
    final entry = _store.get(cacheKey);
    if (entry == null) {
      stopwatch.stop();
      return FlResponse.failure(
        cacheKey: cacheKey,
        elapsed: stopwatch.elapsed,
        errorMessage: 'Offline and no cache available.',
      );
    }
    if (!_isStaleOk(entry)) {
      stopwatch.stop();
      return FlResponse.failure(
        cacheKey: cacheKey,
        elapsed: stopwatch.elapsed,
        errorMessage: 'Offline and stale cache exceeded maxStaleAge.',
      );
    }
    unawaited(_store.touch(cacheKey));
    return _entryToResponse<T>(entry, stopwatch, DataSource.staleCache, fromJson);
  }

  // ── Network Fetch ─────────────────────────────────────────────────────────

  Future<FlResponse<T>> _fetch<T>({
    required String method,
    required Uri uri,
    required Map<String, String> headers,
    Object? body,
    required String cacheKey,
    required Duration ttl,
    required bool shouldCache,
    required int maxAttempts,
    required Stopwatch stopwatch,
    T Function(dynamic)? fromJson,
    CancellationToken? cancelToken,
  }) async {
    // Run request through interceptor onRequest chain
    var reqCtx = RequestContext(
      method: method, uri: uri,
      headers: Map<String, String>.from(headers), body: body,
    );
    for (final interceptor in config.interceptors) {
      reqCtx = await interceptor.onRequest(reqCtx);
    }

    try {
      http.Response httpResponse = await _executeWithRetry(
        method: reqCtx.method,
        uri: reqCtx.uri,
        headers: reqCtx.headers,
        body: reqCtx.body,
        maxAttempts: maxAttempts,
        cancelToken: cancelToken,
      );

      // Run through interceptor onResponse chain
      var resCtx = ResponseContext(request: reqCtx, response: httpResponse);
      for (final interceptor in config.interceptors) {
        resCtx = await interceptor.onResponse(resCtx);
      }
      httpResponse = resCtx.response;

      final responseBody = httpResponse.body;
      Duration effectiveTtl = ttl;
      if (config.respectServerCacheHeaders) {
        effectiveTtl = _serverTtl(httpResponse.headers) ?? ttl;
      }

      if (shouldCache && _isCacheableStatus(httpResponse.statusCode)) {
        final size = utf8.encode(responseBody).length;
        if (size <= config.maxResponseSizeBytes) {
          final entry = await _buildEntry(
            key: cacheKey,
            body: responseBody,
            statusCode: httpResponse.statusCode,
            headers: Map<String, String>.from(httpResponse.headers),
            ttl: effectiveTtl,
          );
          await _store.put(entry);
          _log(FlLogLevel.verbose,
              'Cached ${size}B for ${effectiveTtl.inSeconds}s');
        }
      }

      stopwatch.stop();
      final res = FlResponse<T>.success(
        statusCode: httpResponse.statusCode,
        rawBody: responseBody,
        headers: Map<String, String>.from(httpResponse.headers),
        source: DataSource.network,
        cacheKey: cacheKey,
        elapsed: stopwatch.elapsed,
        expiresAt: shouldCache
            ? DateTime.now().toUtc().add(effectiveTtl)
            : null,
      );

      return _parseModel<T>(res, fromJson);
    } catch (e, st) {
      if (e is RequestCancelledException) rethrow;

      // Run through interceptor onError chain
      for (final interceptor in config.interceptors) {
        final recovery =
            await interceptor.onError<T>(reqCtx, e, st);
        if (recovery != null) return recovery;
      }

      stopwatch.stop();
      _log(FlLogLevel.error, 'Request failed: $e');
      return FlResponse.failure(
        cacheKey: cacheKey,
        elapsed: stopwatch.elapsed,
        errorMessage: e.toString(),
        exception: e,
      );
    }
  }

  // ── Retry Logic ───────────────────────────────────────────────────────────

  Future<http.Response> _executeWithRetry({
    required String method,
    required Uri uri,
    required Map<String, String> headers,
    Object? body,
    required int maxAttempts,
    CancellationToken? cancelToken,
  }) async {
    int attempt = 1;
    Object? lastError;

    while (attempt <= maxAttempts) {
      // Check cancellation before each attempt
      cancelToken?.throwIfCancelled();

      try {
        final client = http.Client();
        try {
          final req = http.Request(method, uri)
            ..headers.addAll(headers);
          if (body != null) {
            req.body = body is String ? body : jsonEncode(body);
          }
          final streamed = await client
              .send(req)
              .timeout(config.receiveTimeout);
          final response = await http.Response.fromStream(streamed);

          if (config.retryOnStatusCodes.contains(response.statusCode) &&
              attempt < maxAttempts) {
            _log(FlLogLevel.info,
                'Retry $attempt/$maxAttempts: HTTP ${response.statusCode}');
            await _retryDelay(attempt, cancelToken);
            attempt++;
            continue;
          }
          return response;
        } finally {
          client.close();
        }
      } catch (e) {
        if (e is RequestCancelledException) rethrow;
        lastError = e;
        if (!config.retryOnException || attempt >= maxAttempts) {
          config.onAllRetriesFailed
              ?.call(uri.toString(), attempt, e);
          rethrow;
        }
        _log(FlLogLevel.info, 'Retry $attempt/$maxAttempts after: $e');
        await _retryDelay(attempt, cancelToken);
        attempt++;
      }
    }
    throw lastError ?? Exception('All retry attempts exhausted');
  }

  Future<void> _retryDelay(int attempt, CancellationToken? cancelToken) async {
    double ms = config.retryBaseDelay.inMilliseconds * _pow(2.0, attempt - 1);
    final maxMs = config.retryMaxDelay.inMilliseconds.toDouble();
    if (ms > maxMs) ms = maxMs;
    if (config.retryJitter) {
      ms += ms * 0.2 * (DateTime.now().microsecondsSinceEpoch % 100) / 100;
    }
    final delay = Duration(milliseconds: ms.round());

    // Allow cancellation to interrupt the retry delay
    if (cancelToken != null) {
      await Future.any([
        Future<void>.delayed(delay),
        cancelToken.onCancelled.first
            .then((_) => throw RequestCancelledException(
                cancelToken.reason ?? 'Cancelled during retry')),
      ]);
    } else {
      await Future<void>.delayed(delay);
    }
  }

  // ── Model Parsing ─────────────────────────────────────────────────────────

  FlResponse<T> _parseModel<T>(
    FlResponse<T> response,
    T Function(dynamic)? inlineFactory,
  ) {
    if (T == dynamic || T == Object) return response;
    if (!response.isSuccess || response.rawBody.isEmpty) return response;

    final factory = inlineFactory ?? ModelRegistry.instance.factoryFor<T>();
    if (factory == null) {
      _log(FlLogLevel.info,
          'No factory for $T — returning raw body. '
          'Call FlSmartHttp.registerModel<$T>() or pass fromJson inline.');
      return response;
    }

    try {
      final decoded = jsonDecode(response.rawBody);
      final parsed = factory(decoded);
      return FlResponse<T>.success(
        statusCode: response.statusCode,
        rawBody: response.rawBody,
        headers: response.headers,
        source: response.source,
        cacheKey: response.cacheKey,
        elapsed: response.elapsed,
        data: parsed,
        expiresAt: response.expiresAt,
        cacheHitCount: response.cacheHitCount,
      );
    } catch (e) {
      _log(FlLogLevel.error, 'Model parsing failed for $T: $e');
      return FlResponse<T>.success(
        statusCode: response.statusCode,
        rawBody: response.rawBody,
        headers: response.headers,
        source: response.source,
        cacheKey: response.cacheKey,
        elapsed: response.elapsed,
        expiresAt: response.expiresAt,
        errorMessage: 'Model parsing failed: $e',
      );
    }
  }

  // ── Entry → Response ──────────────────────────────────────────────────────

  Future<FlResponse<T>> _entryToResponse<T>(
    CacheEntry entry,
    Stopwatch stopwatch,
    DataSource source,
    T Function(dynamic)? fromJson,
  ) async {
    stopwatch.stop();
    String body;

    if (entry.isEncrypted && _encryptor != null && entry.iv != null) {
      try {
        body = await compute(
          _decryptIsolate,
          _DecryptPayload(
            ciphertext: entry.body,
            iv: entry.iv!,
            userKey: config.encryptionKey!,
            salt: config.pbkdf2Salt,
            iterations: config.pbkdf2Iterations,
          ),
        );
      } on CacheDecryptionException catch (e) {
        _log(FlLogLevel.error,
            'Decryption failed — evicting ${entry.key}: $e');
        await _store.delete(entry.key);
        return FlResponse.failure(
          cacheKey: entry.key,
          elapsed: stopwatch.elapsed,
          errorMessage: e.message,
          exception: e,
        );
      }
    } else {
      body = entry.body;
    }

    final base = FlResponse<T>.success(
      statusCode: entry.statusCode,
      rawBody: body,
      headers: entry.headers,
      source: source,
      cacheKey: entry.key,
      elapsed: stopwatch.elapsed,
      expiresAt: entry.expiresAt,
      cacheHitCount: entry.hitCount,
    );

    return _parseModel<T>(base, fromJson);
  }

  // ── Cache Entry Building ──────────────────────────────────────────────────

  Future<CacheEntry> _buildEntry({
    required String key,
    required String body,
    required int statusCode,
    required Map<String, String> headers,
    required Duration ttl,
  }) async {
    final now = DateTime.now().toUtc();

    if (config.enableEncryption && _encryptor != null) {
      final result = await compute(
        _encryptIsolate,
        _EncryptPayload(
          plaintext: body,
          userKey: config.encryptionKey!,
          salt: config.pbkdf2Salt,
          iterations: config.pbkdf2Iterations,
        ),
      );
      return CacheEntry(
        key: key, body: result.ciphertext,
        statusCode: statusCode, headers: headers,
        createdAt: now, expiresAt: now.add(ttl),
        isEncrypted: true, iv: result.iv,
      );
    }

    return CacheEntry(
      key: key, body: body,
      statusCode: statusCode, headers: headers,
      createdAt: now, expiresAt: now.add(ttl),
      isEncrypted: false,
    );
  }

  // ── URI & Header Helpers ──────────────────────────────────────────────────

  Uri _buildUri(String endpoint, Map<String, String>? queryParams) {
    final path = endpoint.startsWith('/') ? endpoint : '/$endpoint';
    final uri = Uri.parse('$baseUrl$path');
    if (queryParams == null || queryParams.isEmpty) return uri;
    return uri.replace(queryParameters: {
      ...uri.queryParameters,
      ...queryParams,
    });
  }

  Map<String, String> _buildHeaders(
      String? token, Map<String, String>? extras) {
    return {
      ...config.defaultHeaders,
      if (token != null && token.isNotEmpty)
        'Authorization':
            token.startsWith('Bearer ') ? token : 'Bearer $token',
      ...?extras,
    };
  }

  String _buildCacheKey(
      String method, Uri uri, Map<String, String> headers) {
    final buffer = StringBuffer('${method.toUpperCase()}:$uri');
    for (final h in config.varyHeaders) {
      final v = headers[h.toLowerCase()] ?? headers[h] ?? '';
      buffer.write(':$h=$v');
    }
    // Use PointyCastle SHA-256 (already a dependency — no need for crypto pkg)
    final digest = SHA256Digest();
    final bytes = Uint8List.fromList(utf8.encode(buffer.toString()));
    final hash = digest.process(bytes);
    return hash.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  bool _isCacheableStatus(int code) =>
      config.cacheableStatusCodes.contains(code);

  bool _isStaleOk(CacheEntry entry) {
    if (!config.serveStaleOnOffline) return false;
    if (config.maxStaleAge == null) return true;
    return entry.staleFor <= config.maxStaleAge!;
  }

  Duration? _serverTtl(Map<String, String> headers) {
    final cc = headers['cache-control'];
    if (cc != null) {
      if (cc.contains('no-store') || cc.contains('no-cache')) {
        return Duration.zero;
      }
      final match = RegExp(r'max-age=(\d+)').firstMatch(cc);
      if (match != null) {
        final s = int.tryParse(match.group(1)!);
        if (s != null) return Duration(seconds: s);
      }
    }
    return null;
  }

  void _assertReady() {
    if (!_ready) throw StateError('FlSmartHttp is not initialised.');
  }

  void _log(FlLogLevel level, String message) {
    if (level.index > config.logLevel.index) return;
    final msg = '[FlSmartHttp] $message';
    if (config.onLog != null) {
      config.onLog!(level, msg);
    } else {
      debugPrint(msg);
    }
  }

  static String _strip(String url) =>
      url.endsWith('/') ? url.substring(0, url.length - 1) : url;

  static double _pow(double base, int exp) {
    double r = 1;
    for (int i = 0; i < exp; i++) {
      r *= base;
    }
    return r;
  }
}

// ── Isolate payloads (top-level for compute()) ────────────────────────────────

class _EncryptPayload {
  final String plaintext, userKey, salt;
  final int iterations;
  const _EncryptPayload({
    required this.plaintext, required this.userKey,
    required this.salt, required this.iterations,
  });
}

class _DecryptPayload {
  final String ciphertext, iv, userKey, salt;
  final int iterations;
  const _DecryptPayload({
    required this.ciphertext, required this.iv,
    required this.userKey, required this.salt, required this.iterations,
  });
}

EncryptionResult _encryptIsolate(_EncryptPayload p) =>
    CacheEncryptor(userKey: p.userKey, salt: p.salt, iterations: p.iterations)
        .encrypt(p.plaintext);

String _decryptIsolate(_DecryptPayload p) =>
    CacheEncryptor(userKey: p.userKey, salt: p.salt, iterations: p.iterations)
        .decrypt(p.ciphertext, p.iv);
