import 'dart:convert';

/// Where the response data came from.
enum DataSource {
  /// Fresh from the network.
  network,

  /// Served from a valid (non-expired) cache entry.
  cache,

  /// Served from an expired cache entry because device was offline.
  staleCache,
}

/// The unified, **type-safe** response returned by every [FlSmartHttp] call.
///
/// When a model factory is registered (or passed inline), [data] holds
/// the parsed model instance. Otherwise [data] holds the raw decoded value.
///
/// ```dart
/// final res = await http.get<User>(endpoint: '/me', token: token);
///
/// if (res.isSuccess) {
///   final user = res.data!;   // type: User
/// } else {
///   print(res.errorMessage);
/// }
/// ```
class FlResponse<T> {
  /// HTTP status code. -1 for local errors (offline, timeout, etc.)
  final int statusCode;

  /// Parsed model [T] — or raw body when [T] is dynamic / unregistered.
  final T? data;

  /// Raw response body string (always available regardless of [T]).
  final String rawBody;

  /// Response headers from the server.
  final Map<String, String> headers;

  /// Where this response came from.
  final DataSource source;

  /// The cache key used (useful for manual invalidation).
  final String cacheKey;

  /// When this cache entry expires. Null for non-cached responses.
  final DateTime? expiresAt;

  /// Number of times this cache entry has been served (0 = network).
  final int cacheHitCount;

  /// Human-readable error message. Non-null only when [isSuccess] is false.
  final String? errorMessage;

  /// The original exception (if any).
  final Object? exception;

  /// How long the full operation took.
  final Duration elapsed;

  const FlResponse({
    required this.statusCode,
    required this.rawBody,
    required this.headers,
    required this.source,
    required this.cacheKey,
    required this.elapsed,
    this.data,
    this.expiresAt,
    this.cacheHitCount = 0,
    this.errorMessage,
    this.exception,
  });

  // ── Convenience ───────────────────────────────────────────────────────────

  bool get isSuccess => statusCode >= 200 && statusCode < 300;
  bool get isFailure => !isSuccess;
  bool get isFromCache =>
      source == DataSource.cache || source == DataSource.staleCache;
  bool get isStale => source == DataSource.staleCache;
  bool get isOfflineResponse => isStale && statusCode == -1;

  String? get contentType => headers['content-type'];

  /// Attempt to decode [rawBody] as JSON. Returns null on failure.
  dynamic get json {
    try {
      return jsonDecode(rawBody);
    } catch (_) {
      return null;
    }
  }

  // ── Factories ─────────────────────────────────────────────────────────────

  /// Create a typed response by applying [factory] to the decoded JSON.
  FlResponse<R> mapData<R>(R Function(dynamic json) factory) {
    try {
      final parsed = factory(jsonDecode(rawBody));
      return FlResponse<R>(
        statusCode: statusCode,
        rawBody: rawBody,
        headers: headers,
        source: source,
        cacheKey: cacheKey,
        elapsed: elapsed,
        data: parsed,
        expiresAt: expiresAt,
        cacheHitCount: cacheHitCount,
        errorMessage: errorMessage,
        exception: exception,
      );
    } catch (e) {
      return FlResponse<R>(
        statusCode: statusCode,
        rawBody: rawBody,
        headers: headers,
        source: source,
        cacheKey: cacheKey,
        elapsed: elapsed,
        errorMessage: 'Model parsing failed: $e',
        exception: e,
      );
    }
  }

  /// Internal: create a success response.
  factory FlResponse.success({
    required int statusCode,
    required String rawBody,
    required Map<String, String> headers,
    required DataSource source,
    required String cacheKey,
    required Duration elapsed,
    T? data,
    DateTime? expiresAt,
    int cacheHitCount = 0,
    String? errorMessage,
  }) =>
      FlResponse(
        statusCode: statusCode,
        rawBody: rawBody,
        headers: headers,
        source: source,
        cacheKey: cacheKey,
        elapsed: elapsed,
        data: data,
        expiresAt: expiresAt,
        cacheHitCount: cacheHitCount,
        errorMessage: errorMessage,
      );

  /// Internal: create a failure response.
  factory FlResponse.failure({
    required String cacheKey,
    required Duration elapsed,
    required String errorMessage,
    int statusCode = -1,
    Object? exception,
    String rawBody = '',
    Map<String, String> headers = const {},
    DataSource source = DataSource.network,
  }) =>
      FlResponse(
        statusCode: statusCode,
        rawBody: rawBody,
        headers: headers,
        source: source,
        cacheKey: cacheKey,
        elapsed: elapsed,
        errorMessage: errorMessage,
        exception: exception,
      );

  @override
  String toString() =>
      'FlResponse<$T>(status: $statusCode, source: ${source.name}, '
      'elapsed: ${elapsed.inMilliseconds}ms, hasData: ${data != null})';
}
