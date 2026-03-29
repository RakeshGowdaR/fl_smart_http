import '../interceptors/http_interceptor.dart';

/// Log verbosity levels.
enum FlLogLevel { none, error, info, verbose }

/// The caching strategy applied per request (or globally as default).
enum CacheStrategy {
  /// Return cached data if fresh; fetch from network if expired or missing.
  cacheFirst,

  /// Always try the network first; fall back to cache on failure or offline.
  networkFirst,

  /// Return cached data immediately (even if stale); refresh cache in background.
  staleWhileRevalidate,

  /// Never read from or write to cache.
  networkOnly,

  /// Never hit the network — only serve from cache.
  cacheOnly,
}

/// Global configuration for [FlSmartHttp].
///
/// Passed once during [FlSmartHttp.init()]. Every field has a production-safe default.
///
/// ```dart
/// FlSmartHttp.init(
///   baseUrl: 'https://api.example.com',
///   config: FlHttpConfig(
///     defaultCacheDuration: Duration(hours: 2),
///     enableEncryption: true,
///     encryptionKey: 'your-32-character-secret-key!!!!',
///     defaultStrategy: CacheStrategy.networkFirst,
///     defaultRetryAttempts: 3,
///     interceptors: [LoggingInterceptor()],
///   ),
/// );
/// ```
class FlHttpConfig {
  // ── Base ──────────────────────────────────────────────────────────────────

  /// Default TTL for cached responses (overridable per-request).
  final Duration defaultCacheDuration;

  /// Default number of retry attempts (overridable per-request via [retryPolicy]).
  final int defaultRetryAttempts;

  /// Base delay between retries (doubles each attempt with jitter).
  final Duration retryBaseDelay;

  /// Maximum cap on retry delay.
  final Duration retryMaxDelay;

  /// Add ±20% random jitter to retry delays (prevents thundering-herd).
  final bool retryJitter;

  /// HTTP status codes that trigger a retry.
  final Set<int> retryOnStatusCodes;

  /// Also retry on socket / timeout exceptions.
  final bool retryOnException;

  // ── Strategy ──────────────────────────────────────────────────────────────

  /// Default caching strategy (overridable per-request).
  final CacheStrategy defaultStrategy;

  /// Headers whose values are factored into the cache key.
  final List<String> varyHeaders;

  /// HTTP methods whose responses are cached. Defaults to GET only.
  final Set<String> cacheableMethods;

  /// HTTP status codes whose responses are cached.
  final Set<int> cacheableStatusCodes;

  /// Honour `Cache-Control` / `Expires` headers from the server.
  final bool respectServerCacheHeaders;

  // ── Offline ───────────────────────────────────────────────────────────────

  /// Serve stale (expired) entries when the device is offline.
  final bool serveStaleOnOffline;

  /// Maximum age of a stale entry that may be served offline.
  /// Null = no limit (always serve stale when offline).
  final Duration? maxStaleAge;

  // ── Security ──────────────────────────────────────────────────────────────

  /// Encrypt all cached payloads with AES-256-GCM.
  final bool enableEncryption;

  /// Exactly 32-character encryption key (required when [enableEncryption] is true).
  /// ⚠️ Store in `flutter_secure_storage` — never hard-code in production.
  final String? encryptionKey;

  /// PBKDF2 salt for key derivation. Override per app/flavour.
  final String pbkdf2Salt;

  /// PBKDF2 iterations. Higher = more secure but slower key derivation.
  final int pbkdf2Iterations;

  // ── Performance ───────────────────────────────────────────────────────────

  /// Parse large response bodies in a Dart isolate (prevents UI jank).
  final bool useIsolates;

  /// Minimum response size (bytes) that triggers isolate parsing.
  final int isolateSizeThreshold;

  /// Maximum number of cache entries to keep. LRU eviction above this.
  final int maxCacheEntries;

  /// Maximum size (bytes) of a response that will be cached.
  final int maxResponseSizeBytes;

  /// Connection timeout.
  final Duration connectionTimeout;

  /// Response read timeout.
  final Duration receiveTimeout;

  // ── Queue ─────────────────────────────────────────────────────────────────

  /// Maximum simultaneous in-flight requests.
  final int maxConcurrentRequests;

  /// Maximum number of pending requests in the queue.
  final int maxQueueSize;

  /// Auto-cancel requests that wait longer than this in the queue.
  final Duration? queueTimeout;

  /// Coalesce identical pending requests into a single network call.
  final bool deduplicateRequests;

  // ── Rate Limiting ─────────────────────────────────────────────────────────

  /// Maximum requests per second (null = no limit).
  final int? maxRequestsPerSecond;

  /// Maximum requests per minute (null = no limit).
  final int? maxRequestsPerMinute;

  // ── Interceptors ──────────────────────────────────────────────────────────

  /// Interceptors executed in order for every request/response.
  final List<HttpInterceptor> interceptors;

  // ── Error Handling ────────────────────────────────────────────────────────

  /// Called when all retry attempts are exhausted.
  final void Function(String endpoint, int attempts, Object error)?
      onAllRetriesFailed;

  /// Called when the cache is approaching [maxCacheEntries].
  final void Function(int currentCount, int maxCount)? onCacheLimitWarning;

  // ── Developer Experience ──────────────────────────────────────────────────

  /// Log verbosity. Set to [FlLogLevel.none] in production.
  final FlLogLevel logLevel;

  /// Custom log handler. When null, uses `debugPrint`.
  final void Function(FlLogLevel level, String message)? onLog;

  /// Default headers merged into every request.
  final Map<String, String> defaultHeaders;

  /// Hive box name — override to namespace per app flavour.
  final String hiveBoxName;

  const FlHttpConfig({
    this.defaultCacheDuration = const Duration(hours: 1),
    this.defaultRetryAttempts = 3,
    this.retryBaseDelay = const Duration(milliseconds: 500),
    this.retryMaxDelay = const Duration(seconds: 30),
    this.retryJitter = true,
    this.retryOnStatusCodes = const {408, 429, 500, 502, 503, 504},
    this.retryOnException = true,
    this.defaultStrategy = CacheStrategy.cacheFirst,
    this.varyHeaders = const [],
    this.cacheableMethods = const {'GET'},
    this.cacheableStatusCodes = const {200, 203, 204, 206, 300, 301},
    this.respectServerCacheHeaders = true,
    this.serveStaleOnOffline = true,
    this.maxStaleAge,
    this.enableEncryption = false,
    this.encryptionKey,
    this.pbkdf2Salt = '_fl_http_salt_v1_',
    this.pbkdf2Iterations = 10000,
    this.useIsolates = true,
    this.isolateSizeThreshold = 50 * 1024,
    this.maxCacheEntries = 500,
    this.maxResponseSizeBytes = 5 * 1024 * 1024,
    this.connectionTimeout = const Duration(seconds: 15),
    this.receiveTimeout = const Duration(seconds: 30),
    this.maxConcurrentRequests = 4,
    this.maxQueueSize = 100,
    this.queueTimeout,
    this.deduplicateRequests = false,
    this.maxRequestsPerSecond,
    this.maxRequestsPerMinute,
    this.interceptors = const [],
    this.onAllRetriesFailed,
    this.onCacheLimitWarning,
    this.logLevel = FlLogLevel.error,
    this.onLog,
    this.defaultHeaders = const {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    },
    this.hiveBoxName = 'fl_smart_http_v1',
  }) : assert(
          !enableEncryption || (encryptionKey != null && encryptionKey.length == 32),
          'encryptionKey must be exactly 32 characters when enableEncryption is true.',
        );

  FlHttpConfig copyWith({
    Duration? defaultCacheDuration,
    int? defaultRetryAttempts,
    Duration? retryBaseDelay,
    Duration? retryMaxDelay,
    bool? retryJitter,
    Set<int>? retryOnStatusCodes,
    bool? retryOnException,
    CacheStrategy? defaultStrategy,
    List<String>? varyHeaders,
    Set<String>? cacheableMethods,
    Set<int>? cacheableStatusCodes,
    bool? respectServerCacheHeaders,
    bool? serveStaleOnOffline,
    Duration? maxStaleAge,
    bool? enableEncryption,
    String? encryptionKey,
    String? pbkdf2Salt,
    int? pbkdf2Iterations,
    bool? useIsolates,
    int? isolateSizeThreshold,
    int? maxCacheEntries,
    int? maxResponseSizeBytes,
    Duration? connectionTimeout,
    Duration? receiveTimeout,
    int? maxConcurrentRequests,
    int? maxQueueSize,
    Duration? queueTimeout,
    bool? deduplicateRequests,
    int? maxRequestsPerSecond,
    int? maxRequestsPerMinute,
    List<HttpInterceptor>? interceptors,
    void Function(String, int, Object)? onAllRetriesFailed,
    void Function(int, int)? onCacheLimitWarning,
    FlLogLevel? logLevel,
    void Function(FlLogLevel, String)? onLog,
    Map<String, String>? defaultHeaders,
    String? hiveBoxName,
  }) =>
      FlHttpConfig(
        defaultCacheDuration: defaultCacheDuration ?? this.defaultCacheDuration,
        defaultRetryAttempts: defaultRetryAttempts ?? this.defaultRetryAttempts,
        retryBaseDelay: retryBaseDelay ?? this.retryBaseDelay,
        retryMaxDelay: retryMaxDelay ?? this.retryMaxDelay,
        retryJitter: retryJitter ?? this.retryJitter,
        retryOnStatusCodes: retryOnStatusCodes ?? this.retryOnStatusCodes,
        retryOnException: retryOnException ?? this.retryOnException,
        defaultStrategy: defaultStrategy ?? this.defaultStrategy,
        varyHeaders: varyHeaders ?? this.varyHeaders,
        cacheableMethods: cacheableMethods ?? this.cacheableMethods,
        cacheableStatusCodes: cacheableStatusCodes ?? this.cacheableStatusCodes,
        respectServerCacheHeaders:
            respectServerCacheHeaders ?? this.respectServerCacheHeaders,
        serveStaleOnOffline: serveStaleOnOffline ?? this.serveStaleOnOffline,
        maxStaleAge: maxStaleAge ?? this.maxStaleAge,
        enableEncryption: enableEncryption ?? this.enableEncryption,
        encryptionKey: encryptionKey ?? this.encryptionKey,
        pbkdf2Salt: pbkdf2Salt ?? this.pbkdf2Salt,
        pbkdf2Iterations: pbkdf2Iterations ?? this.pbkdf2Iterations,
        useIsolates: useIsolates ?? this.useIsolates,
        isolateSizeThreshold: isolateSizeThreshold ?? this.isolateSizeThreshold,
        maxCacheEntries: maxCacheEntries ?? this.maxCacheEntries,
        maxResponseSizeBytes: maxResponseSizeBytes ?? this.maxResponseSizeBytes,
        connectionTimeout: connectionTimeout ?? this.connectionTimeout,
        receiveTimeout: receiveTimeout ?? this.receiveTimeout,
        maxConcurrentRequests:
            maxConcurrentRequests ?? this.maxConcurrentRequests,
        maxQueueSize: maxQueueSize ?? this.maxQueueSize,
        queueTimeout: queueTimeout ?? this.queueTimeout,
        deduplicateRequests: deduplicateRequests ?? this.deduplicateRequests,
        maxRequestsPerSecond: maxRequestsPerSecond ?? this.maxRequestsPerSecond,
        maxRequestsPerMinute: maxRequestsPerMinute ?? this.maxRequestsPerMinute,
        interceptors: interceptors ?? this.interceptors,
        onAllRetriesFailed: onAllRetriesFailed ?? this.onAllRetriesFailed,
        onCacheLimitWarning: onCacheLimitWarning ?? this.onCacheLimitWarning,
        logLevel: logLevel ?? this.logLevel,
        onLog: onLog ?? this.onLog,
        defaultHeaders: defaultHeaders ?? this.defaultHeaders,
        hiveBoxName: hiveBoxName ?? this.hiveBoxName,
      );
}
