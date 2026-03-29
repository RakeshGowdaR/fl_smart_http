/// fl_smart_http
///
/// A production-ready Flutter HTTP client with encrypted caching, interceptors,
/// request queue with cancellation, offline support, retry with exponential
/// back-off, and full DI compatibility.
///
/// ## Setup
/// ```dart
/// await FlSmartHttp.init(
///   baseUrl: 'https://api.example.com',
///   config: FlHttpConfig(
///     defaultCacheDuration: Duration(hours: 1),
///     interceptors: [LoggingInterceptor()],
///   ),
/// );
/// FlSmartHttp.registerModel<User>(User.fromJson);
/// ```
///
/// ## Usage
/// ```dart
/// final token = CancellationToken();
/// final res = await FlSmartHttp.instance.get<User>(
///   endpoint: '/me',
///   token: accessToken,
///   cancelToken: token,
///   cacheResponse: true,
///   retryPolicy: 3,
///   cacheDuration: Duration(minutes: 30),
/// );
/// if (res.isSuccess) print(res.data); // User
/// ```
library fl_smart_http;

// Core config & enums
export 'src/config/fl_http_config.dart';

// Models
export 'src/models/fl_response.dart';
export 'src/models/cache_entry.dart';

// Registry
export 'src/registry/model_registry.dart';

// Security
export 'src/security/encryptor.dart'
    show CacheDecryptionException, CacheEncryptor, EncryptionResult;

// Storage
export 'src/storage/fl_cache_store.dart';

// Network
export 'src/network/connectivity_monitor.dart';

// Utils
export 'src/utils/rate_limiter.dart';

// Queue & cancellation
export 'src/queue/cancellation_token.dart';
export 'src/queue/queued_request.dart'
    show RequestPriority, QueueStatus, QueuedRequestStatus, QueuedRequest;
export 'src/queue/request_queue.dart' show QueueFullException, RequestQueue;

// Interceptors
export 'src/interceptors/http_interceptor.dart';
export 'src/interceptors/logging_interceptor.dart';
export 'src/interceptors/auth_refresh_interceptor.dart';

// DI interface
export 'src/di/fl_http_interface.dart';

// Main client
export 'src/client/fl_smart_http.dart';
